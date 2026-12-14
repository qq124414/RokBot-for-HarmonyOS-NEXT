import {
  attachmentMime,
  cloneEntry,
  IRokCoreServices,
  RokAgentSummary,
  TranscriptAttachment,
  TranscriptEntry,
  VoiceCallRecord,
  VoiceCallTurnItem
} from '@rokbot/core';
import {
  normalizeMarkdownPreviewLine,
  parseInlineMarkdown,
  stripMarkdownToPlainText
} from '../components/markdown/RokMarkdownParser';
import { RBL } from '../theme/RokLocalize';

export interface DerivedTranscriptSummary {
  preview: string;
  updatedAtMs: number;
}

export interface AttentionScanResult {
  hasPendingApproval: boolean;
  hasPendingHandoff: boolean;
}

export interface WindowMergeCallbacks {
  noteHostBoxResolution: (agentId: string, entry: TranscriptEntry) => void;
  applyLocalResolutions: (agentId: string, entry: TranscriptEntry, prev?: TranscriptEntry) => void;
  notifyEntryUpdated: (agentId: string, entry: TranscriptEntry) => void;
}

export function computeEntryRenderKey(entry: TranscriptEntry): string {
  if (entry.renderKey !== undefined && entry.renderKey.length > 0) {
    return entry.renderKey;
  }
  if (entry.id.length > 0) {
    return 'rk_' + entry.id;
  }
  return 'rk_seq_' + String(entry.seq);
}

export function formatEntrySummaryPreviewText(entry: TranscriptEntry): string {
  let raw = entry.text.trim();
  if (raw.length === 0) {
    raw = (entry.widgetPrompt ?? '').trim() ||
      (entry.cardTitle ?? '').trim() ||
      (entry.boxInstruction ?? '').trim() ||
      (entry.secretLabel ?? '').trim();
  }
  if (raw.length === 0 && entry.cardKind === 'voice-call') {
    const durMs = entry.voiceCallDurationMs ?? 0;
    const label = RBL($r('app.string.b2_voice_call_card_title'));
    if (durMs > 0) {
      const s = Math.max(0, Math.round(durMs / 1000));
      const h = Math.floor(s / 3600); const m = Math.floor((s % 3600) / 60); const r = s % 60;
      const mm = (m < 10 ? '0' : '') + String(m); const ss = (r < 10 ? '0' : '') + String(r);
      raw = label + ' ' + (h > 0 ? (String(h) + ':' + mm + ':' + ss) : (mm + ':' + ss));
    } else { raw = label; }
  }
  if (raw.length === 0 && entry.attachments.length > 0) {
    const first = entry.attachments[0];
    const mime = (first.mimeType || attachmentMime(first.name || first.path || first.url)).toLowerCase();
    const prefix = mime.startsWith('image/') ? RBL($r('app.string.image')) : RBL($r('app.string.attachment_3'));
    const leaf = (first.name ?? '').trim();
    raw = leaf.length > 0 ? (prefix + ' ' + leaf) : prefix;
  }
  const singleLine = raw.replace(/\s+/g, ' ').trim();
  return singleLine.length > 160 ? singleLine.slice(0, 160) : singleLine;
}

export function deriveTranscriptSummaryFromEntries(entries: Array<TranscriptEntry> | undefined): DerivedTranscriptSummary | null {
  if (entries === undefined || entries.length === 0) {
    return null;
  }
  for (let i = entries.length - 1; i >= 0; i--) {
    const ent = entries[i];
    if (ent.isInternalActivity || ent.role === 'tool' || ent.role === 'system') {
      continue;
    }
    const preview = formatEntrySummaryPreviewText(ent);
    if (preview.length === 0) {
      continue;
    }
    return {
      preview: preview,
      updatedAtMs: ent.timestampMs > 0 ? ent.timestampMs : 0
    };
  }
  return null;
}

function hasTrailingEllipsis(text: string): boolean {
  return /(?:\.\.\.|…)+$/.test(text.trim());
}

function normalizePreviewForMatch(raw: string, stripMd: boolean): string {
  const base = stripMd ? stripMarkdownToPlainText(raw) : raw;
  return base.trim().replace(/\s+/g, ' ').replace(/(?:\.\.\.|…)+$/, '').trim();
}

function previewTextPairMatches(a: string, b: string, aTruncated: boolean, bTruncated: boolean): boolean {
  if (a.length === 0 || b.length === 0) {
    return false;
  }
  if (a === b) {
    return true;
  }
  const headA = a.length > 48 ? a.slice(0, 48) : a;
  const headB = b.length > 48 ? b.slice(0, 48) : b;
  const minPrefixA = aTruncated ? 4 : 12;
  const minPrefixB = bTruncated ? 4 : 12;
  if (headA.length >= minPrefixA && b.startsWith(headA)) {
    return true;
  }
  if (headB.length >= minPrefixB && a.startsWith(headB)) {
    return true;
  }
  return false;
}

export function hasInlineMarkdownFormatting(raw: string): boolean {
  const normalized = normalizeMarkdownPreviewLine(raw);
  if (normalized.length === 0) {
    return false;
  }
  const spans = parseInlineMarkdown(normalized);
  for (let i = 0; i < spans.length; i++) {
    const sp = spans[i];
    if (sp.bold || sp.italic || sp.code || sp.strike) {
      return true;
    }
  }
  return false;
}

export function previewsRepresentSameMessage(a: string, b: string): boolean {
  const aTrunc = hasTrailingEllipsis(a);
  const bTrunc = hasTrailingEllipsis(b);
  const rawA = normalizePreviewForMatch(a, false);
  const rawB = normalizePreviewForMatch(b, false);
  if (previewTextPairMatches(rawA, rawB, aTrunc, bTrunc)) {
    return true;
  }
  const plainA = normalizePreviewForMatch(a, true);
  const plainB = normalizePreviewForMatch(b, true);
  return previewTextPairMatches(plainA, plainB, aTrunc, bTrunc);
}

export function transcriptEntriesContainPreview(
  entries: Array<TranscriptEntry> | undefined,
  candidatePreview: string
): boolean {
  if (candidatePreview.trim().length === 0 || entries === undefined || entries.length === 0) {
    return false;
  }
  for (let i = 0; i < entries.length; i++) {
    const ep = formatEntrySummaryPreviewText(entries[i]);
    if (ep.length === 0) {
      continue;
    }
    if (previewsRepresentSameMessage(ep, candidatePreview)) {
      return true;
    }
  }
  return false;
}

export function findMatchingExistingEntryIndex(
  existing: Array<TranscriptEntry>,
  incoming: TranscriptEntry,
  usedIndices: Set<number>
): number {
  if (incoming.id.length > 0) {
    for (let i = 0; i < existing.length; i++) {
      if (!usedIndices.has(i) && existing[i].id === incoming.id) {
        return i;
      }
    }
  }
  if (incoming.clientNonce !== undefined && incoming.clientNonce.length > 0) {
    for (let i = 0; i < existing.length; i++) {
      if (!usedIndices.has(i) && existing[i].clientNonce === incoming.clientNonce && existing[i].role === incoming.role) {
        return i;
      }
    }
  }
  if (incoming.role === 'user' && incoming.text.trim().length > 0) {
    for (let i = 0; i < existing.length; i++) {
      if (!usedIndices.has(i) && existing[i].id.startsWith('local_') && existing[i].role === 'user' &&
        existing[i].text.trim() === incoming.text.trim()) {
        return i;
      }
    }
  }
  return -1;
}

export function stampTranscriptEntriesRenderKeys(
  agentId: string,
  existing: Array<TranscriptEntry>,
  incoming: Array<TranscriptEntry>
): Array<TranscriptEntry> {
  const used: Set<number> = new Set<number>();
  const out: Array<TranscriptEntry> = [];
  for (let i = 0; i < incoming.length; i++) {
    const entry = incoming[i];
    const matchIdx = findMatchingExistingEntryIndex(existing, entry, used);
    if (matchIdx >= 0) {
      used.add(matchIdx);
      const prev = existing[matchIdx];
      entry.renderKey = computeEntryRenderKey(prev);
      if (entry.replyPreview.length === 0 && prev.replyPreview.length > 0) {
        entry.replyPreview = prev.replyPreview;
      }
    } else if (entry.renderKey === undefined || entry.renderKey.length === 0) {
      entry.renderKey = entry.id.length > 0
        ? 'rk_' + entry.id
        : 'rk_' + agentId + '_' + String(entry.timestampMs) + '_' + String(i);
    }
    out.push(entry);
  }
  return out;
}

function cloneVoiceTurns(turns: Array<VoiceCallTurnItem>): Array<VoiceCallTurnItem> {
  return turns.map((t: VoiceCallTurnItem): VoiceCallTurnItem => {
    const copy: VoiceCallTurnItem = { id: t.id, speaker: t.speaker, text: t.text, atMs: t.atMs };
    return copy;
  });
}

export function mergePreservedVoiceCallState(entry: TranscriptEntry, prev: TranscriptEntry): void {
  if (entry.cardKind !== 'voice-call' || prev.cardKind !== 'voice-call') return;
  const prevCallId = (prev.voiceCallId ?? '').trim();
  const nextCallId = (entry.voiceCallId ?? '').trim();
  if (nextCallId.length === 0 && prevCallId.length > 0) entry.voiceCallId = prevCallId;
  if (prevCallId.length === 0 || (nextCallId.length > 0 && prevCallId !== nextCallId)) return;
  if ((entry.voiceCallDurationMs ?? 0) <= 0 && (prev.voiceCallDurationMs ?? 0) > 0) entry.voiceCallDurationMs = prev.voiceCallDurationMs;
  if ((entry.voiceCallEnding ?? '').length === 0 && (prev.voiceCallEnding ?? '').length > 0) entry.voiceCallEnding = prev.voiceCallEnding;
  if ((entry.voiceCallTurns === undefined || entry.voiceCallTurns.length === 0) && prev.voiceCallTurns !== undefined && prev.voiceCallTurns.length > 0) {
    entry.voiceCallTurns = cloneVoiceTurns(prev.voiceCallTurns);
  }
  if ((entry.cardTitle ?? '').length === 0 && (prev.cardTitle ?? '').length > 0) entry.cardTitle = prev.cardTitle;
  if ((entry.cardMeta ?? '').length === 0 && (prev.cardMeta ?? '').length > 0) entry.cardMeta = prev.cardMeta;
}

export function isSameTranscriptEntryState(a: TranscriptEntry, b: TranscriptEntry): boolean {
  if (a.id !== b.id || a.seq !== b.seq || a.role !== b.role || a.status !== b.status ||
    a.streaming !== b.streaming || a.text !== b.text || a.reasoningText !== b.reasoningText ||
    a.replyToId !== b.replyToId || a.replyPreview !== b.replyPreview ||
    a.senderName !== b.senderName || a.senderAgentId !== b.senderAgentId ||
    (a.cardKind ?? '') !== (b.cardKind ?? '') || (a.cardTitle ?? '') !== (b.cardTitle ?? '') ||
    (a.cardMeta ?? '') !== (b.cardMeta ?? '') || Boolean(a.isInternalActivity) !== Boolean(b.isInternalActivity) ||
    (a.voiceCallId ?? '') !== (b.voiceCallId ?? '') ||
    (a.voiceCallDurationMs ?? 0) !== (b.voiceCallDurationMs ?? 0) ||
    (a.voiceCallEnding ?? '') !== (b.voiceCallEnding ?? '') ||
    (a.voiceCallTurns?.length ?? 0) !== (b.voiceCallTurns?.length ?? 0) ||
    (a.widgetRespondedValue ?? '') !== (b.widgetRespondedValue ?? '') ||
    Boolean(a.widgetDismissed) !== Boolean(b.widgetDismissed) ||
    Boolean(a.secretProvided) !== Boolean(b.secretProvided) ||
    Boolean(a.credentialResolved) !== Boolean(b.credentialResolved) ||
    (a.formResolution ?? '') !== (b.formResolution ?? '') ||
    (a.boxRequestId ?? '') !== (b.boxRequestId ?? '') ||
    (a.boxResolution ?? '') !== (b.boxResolution ?? '') ||
    a.attachments.length !== b.attachments.length ||
    a.toolCalls.length !== b.toolCalls.length ||
    a.canvases.length !== b.canvases.length ||
    a.automations.length !== b.automations.length ||
    (a.reactions?.length ?? 0) !== (b.reactions?.length ?? 0)) {
    return false;
  }
  const avt = a.voiceCallTurns ?? [];
  const bvt = b.voiceCallTurns ?? [];
  for (let i = 0; i < avt.length; i++) {
    if (avt[i].id !== bvt[i].id || avt[i].speaker !== bvt[i].speaker ||
      avt[i].text !== bvt[i].text || avt[i].atMs !== bvt[i].atMs) {
      return false;
    }
  }
  const ar = a.reactions ?? [];
  const br = b.reactions ?? [];
  for (let i = 0; i < ar.length; i++) {
    if (ar[i].emoji !== br[i].emoji || ar[i].by !== br[i].by) {
      return false;
    }
  }
  for (let i = 0; i < a.attachments.length; i++) {
    const aa = a.attachments[i];
    const ba = b.attachments[i];
    if (aa.name !== ba.name || aa.path !== ba.path || aa.url !== ba.url ||
      aa.localUri !== ba.localUri || aa.mimeType !== ba.mimeType || aa.sizeBytes !== ba.sizeBytes) {
      return false;
    }
  }
  for (let i = 0; i < a.toolCalls.length; i++) {
    const at = a.toolCalls[i];
    const bt = b.toolCalls[i];
    if (at.id !== bt.id || at.status !== bt.status || at.summary !== bt.summary ||
      at.outputText !== bt.outputText || at.approvalId !== bt.approvalId) {
      return false;
    }
  }
  for (let i = 0; i < a.canvases.length; i++) {
    if (a.canvases[i].canvasId !== b.canvases[i].canvasId || a.canvases[i].title !== b.canvases[i].title) {
      return false;
    }
  }
  return true;
}

export function mergeWindowEntriesWithLiveState(
  agentId: string,
  existing: Array<TranscriptEntry>,
  pageEntries: Array<TranscriptEntry>,
  cb: WindowMergeCallbacks
): Array<TranscriptEntry> {
  const used: Set<number> = new Set<number>();
  const out: Array<TranscriptEntry> = [];
  for (let i = 0; i < pageEntries.length; i++) {
    const entry = pageEntries[i];
    cb.noteHostBoxResolution(agentId, entry);
    const matchIdx = findMatchingExistingEntryIndex(existing, entry, used);
    if (matchIdx >= 0) {
      used.add(matchIdx);
      const prev = existing[matchIdx];
      entry.renderKey = computeEntryRenderKey(prev);
      if (entry.replyPreview.length === 0 && prev.replyPreview.length > 0) {
        entry.replyPreview = prev.replyPreview;
      }
      if (prev.streaming && entry.streaming && prev.text.length > entry.text.length) {
        entry.text = prev.text;
        entry.reasoningText = prev.reasoningText.length > entry.reasoningText.length ? prev.reasoningText : entry.reasoningText;
      }
      mergePreservedVoiceCallState(entry, prev);
      cb.applyLocalResolutions(agentId, entry, prev);
      if (isSameTranscriptEntryState(prev, entry)) {
        out.push(prev);
        continue;
      }
    } else {
      if (entry.renderKey === undefined || entry.renderKey.length === 0) {
        entry.renderKey = entry.id.length > 0
          ? 'rk_' + entry.id
          : 'rk_' + agentId + '_' + String(entry.timestampMs) + '_' + String(i);
      }
      cb.applyLocalResolutions(agentId, entry);
    }
    out.push(entry);
    cb.notifyEntryUpdated(agentId, entry);
  }

  const now = Date.now();
  for (let i = 0; i < existing.length; i++) {
    if (used.has(i)) {
      continue;
    }
    const rem = existing[i];
    const isFreshOptimistic = rem.id.startsWith('local_') && (now - rem.timestampMs < 15000);
    if (rem.streaming || isFreshOptimistic) {
      if (rem.renderKey === undefined || rem.renderKey.length === 0) {
        rem.renderKey = computeEntryRenderKey(rem);
      }
      out.push(rem);
    }
  }
  return out;
}

export function mergeOlderTranscriptWindow(
  agentId: string,
  olderEntries: Array<TranscriptEntry>,
  existing: Array<TranscriptEntry>,
  applyLocalResolutions: (agentId: string, entry: TranscriptEntry) => void
): Array<TranscriptEntry> {
  const merged: Array<TranscriptEntry> = [];
  const seenIds: Set<string> = new Set<string>();
  for (let i = 0; i < olderEntries.length; i++) {
    const e = olderEntries[i];
    applyLocalResolutions(agentId, e);
    if (e.renderKey === undefined || e.renderKey.length === 0) {
      e.renderKey = e.id.length > 0 ? 'rk_' + e.id : 'rk_old_' + String(i) + '_' + String(e.seq);
    }
    if (e.id.length === 0 || !seenIds.has(e.id)) {
      if (e.id.length > 0) {
        seenIds.add(e.id);
      }
      merged.push(e);
    }
  }
  for (let i = 0; i < existing.length; i++) {
    const e = existing[i];
    if (e.id.length === 0 || !seenIds.has(e.id)) {
      if (e.id.length > 0) {
        seenIds.add(e.id);
      }
      merged.push(e);
    }
  }
  return merged;
}

function attachmentLeafName(raw: string): string {
  if (!raw || /^data:/i.test(raw)) {
    return '';
  }
  const clean = raw.split(/[?#]/)[0];
  const parts = clean.split(/[\\/]/);
  return (parts.length > 0 ? parts[parts.length - 1] : '').toLowerCase();
}

function isManagedAttachmentRef(att: TranscriptAttachment): boolean {
  const u = att.url ?? '';
  const p = att.path ?? '';
  return /^data:/i.test(u) || /\/agents\/[a-f0-9-]+\/attachments\//i.test(u) || /\/agents\/[a-f0-9-]+\/attachments\//i.test(p);
}

export function resolveManagedTranscriptAttachment(
  entries: Array<TranscriptEntry>,
  att: TranscriptAttachment
): TranscriptAttachment {
  if (isManagedAttachmentRef(att) || entries.length === 0) {
    return att;
  }
  const wantSource = (att.sourcePath || att.path || '').replace(/^file:\/\//i, '').trim();
  const wantName = (attachmentLeafName(att.name) || attachmentLeafName(wantSource)).toLowerCase();
  let nameMatch: TranscriptAttachment | null = null;
  for (let i = entries.length - 1; i >= 0; i--) {
    const list = entries[i].attachments;
    for (let j = list.length - 1; j >= 0; j--) {
      const cand = list[j];
      if (!isManagedAttachmentRef(cand)) {
        continue;
      }
      const candSource = (cand.sourcePath || '').replace(/^file:\/\//i, '').trim();
      if (wantSource.length > 0 && candSource.length > 0 && candSource === wantSource) {
        return {
          name: att.name || cand.name,
          path: cand.path || att.path,
          mimeType: att.mimeType || cand.mimeType,
          sizeBytes: cand.sizeBytes > 0 ? cand.sizeBytes : att.sizeBytes,
          url: cand.url || att.url,
          localUri: cand.localUri || att.localUri,
          sourcePath: att.sourcePath || cand.sourcePath || att.path
        };
      }
      if (nameMatch === null && wantName.length > 0) {
        const candName = (attachmentLeafName(cand.name) || attachmentLeafName(candSource) ||
          attachmentLeafName(cand.path) || attachmentLeafName(cand.url)).toLowerCase();
        if (candName === wantName) {
          nameMatch = cand;
        }
      }
    }
  }
  if (nameMatch !== null) {
    return {
      name: att.name || nameMatch.name,
      path: nameMatch.path || att.path,
      mimeType: att.mimeType || nameMatch.mimeType,
      sizeBytes: nameMatch.sizeBytes > 0 ? nameMatch.sizeBytes : att.sizeBytes,
      url: nameMatch.url || att.url,
      localUri: nameMatch.localUri || att.localUri,
      sourcePath: att.sourcePath || nameMatch.sourcePath || att.path
    };
  }
  return att;
}

export function sortAgentRoster(input: Array<RokAgentSummary>): Array<RokAgentSummary> {
  const copy: Array<RokAgentSummary> = input.slice();
  copy.sort((a: RokAgentSummary, b: RokAgentSummary): number => {
    if (a.pinned !== b.pinned) {
      return a.pinned ? -1 : 1;
    }
    return b.updatedAtMs - a.updatedAtMs;
  });
  return copy;
}

export function scanTranscriptAttentionFlags(entries: Array<TranscriptEntry>): AttentionScanResult {
  let hasPendingApproval = false;
  let hasPendingHandoff = false;
  let seenLaterUserTurn = false;
  for (let i = entries.length - 1; i >= 0; i--) {
    const e = entries[i];
    if (e.role === 'user') {
      seenLaterUserTurn = true;
    }
    for (let t = 0; t < e.toolCalls.length; t++) {
      if (e.toolCalls[t].status === 'awaiting_approval') {
        hasPendingApproval = true;
        break;
      }
    }
    if (e.boxRequestId && e.boxRequestId.length > 0 && !(e.boxResolution && e.boxResolution.length > 0)) {
      hasPendingHandoff = true;
    }
    if (!seenLaterUserTurn && e.cardKind === 'user-form' && !(e.formResolution && e.formResolution.length > 0)) {
      hasPendingApproval = true;
    }
    if (hasPendingApproval && hasPendingHandoff) {
      break;
    }
  }
  return { hasPendingApproval: hasPendingApproval, hasPendingHandoff: hasPendingHandoff };
}

export function buildOptimisticUserEntry(
  agentId: string,
  userName: string,
  trimmedText: string,
  replyToId: string,
  replyPreview: string,
  clientNonce: string,
  attachmentPaths: Array<string>,
  attachmentNames: Array<string>,
  maxSeq: number,
  now: number
): TranscriptEntry {
  const optimisticAttachments: Array<TranscriptAttachment> = [];
  const attCount = Math.max(attachmentPaths.length, attachmentNames.length);
  for (let i = 0; i < attCount; i++) {
    const p = i < attachmentPaths.length ? attachmentPaths[i] : '';
    const n = i < attachmentNames.length ? attachmentNames[i] : '';
    optimisticAttachments.push({
      path: p,
      name: n,
      mimeType: attachmentMime(n || p),
      sizeBytes: 0,
      url: '',
      localUri: p
    });
  }
  const tokenKey = clientNonce.length > 0 ? clientNonce : String(now);
  return {
    id: 'local_' + tokenKey,
    seq: maxSeq + 1,
    agentId: agentId,
    senderName: userName,
    senderAgentId: 'user',
    role: 'user',
    text: trimmedText,
    reasoningText: '',
    streaming: false,
    status: 'sending',
    replyToId: replyToId,
    replyPreview: replyPreview,
    timestampMs: now,
    attachments: optimisticAttachments,
    toolCalls: [],
    canvases: [],
    automations: [],
    clientNonce: clientNonce,
    renderKey: 'rk_u_' + tokenKey
  };
}

export interface VoiceCallApplyResult { changed: boolean; entries: Array<TranscriptEntry>; updated: Array<TranscriptEntry>; }

export function applyHydratedVoiceCallRecordToEntries(existing: Array<TranscriptEntry> | undefined, record: VoiceCallRecord): VoiceCallApplyResult {
  if (existing === undefined || existing.length === 0 || record.callId.length === 0) return { changed: false, entries: existing ?? [], updated: [] };
  let changed = false; const next: Array<TranscriptEntry> = []; const updated: Array<TranscriptEntry> = [];
  for (let i = 0; i < existing.length; i++) {
    const item = existing[i];
    if (item.cardKind !== 'voice-call' || (item.voiceCallId ?? '') !== record.callId) { next.push(item); continue; }
    const cloned = cloneEntry(item); let touched = false;
    if (record.durationMs > 0 && (cloned.voiceCallDurationMs ?? 0) !== record.durationMs) { cloned.voiceCallDurationMs = record.durationMs; touched = true; }
    if (record.ending.length > 0 && (cloned.voiceCallEnding ?? '') !== record.ending) { cloned.voiceCallEnding = record.ending; touched = true; }
    if (record.turns.length > 0) {
      const prevTurns = cloned.voiceCallTurns ?? []; let differs = prevTurns.length !== record.turns.length;
      for (let t = 0; !differs && t < prevTurns.length; t++) { if (prevTurns[t].text !== record.turns[t].text || prevTurns[t].speaker !== record.turns[t].speaker) differs = true; }
      if (differs) { cloned.voiceCallTurns = cloneVoiceTurns(record.turns); touched = true; }
    }
    if (touched) { changed = true; next.push(cloned); updated.push(cloned); } else { next.push(item); }
  }
  return { changed: changed, entries: next, updated: updated };
}

export class VoiceCallHydrationController {
  private readonly cache: Map<string, VoiceCallRecord> = new Map<string, VoiceCallRecord>();
  private readonly inflight: Map<string, Promise<VoiceCallRecord | null>> = new Map<string, Promise<VoiceCallRecord | null>>();
  private readonly postHangupTimers: Map<string, Array<number>> = new Map<string, Array<number>>();
  clear(): void {
    this.cache.clear(); this.inflight.clear();
    this.postHangupTimers.forEach((timers: Array<number>): void => { for (let i = 0; i < timers.length; i++) clearTimeout(timers[i]); });
    this.postHangupTimers.clear();
  }
  getCached(agentId: string, callId: string): VoiceCallRecord | null {
    const aid = agentId.trim(); const cid = callId.trim();
    return aid.length > 0 && cid.length > 0 ? (this.cache.get(aid + '::' + cid) ?? null) : null;
  }
  schedulePostHangupReconcile(agentId: string, onReconcile: (aid: string) => void): void {
    const aid = agentId.trim(); if (aid.length === 0) return;
    const prev = this.postHangupTimers.get(aid);
    if (prev !== undefined) { for (let i = 0; i < prev.length; i++) clearTimeout(prev[i]); }
    this.postHangupTimers.set(aid, [setTimeout((): void => { onReconcile(aid); }, 450), setTimeout((): void => { onReconcile(aid); }, 1500)]);
  }
  async hydrate(core: IRokCoreServices | null, transcriptsByAgent: Map<string, Array<TranscriptEntry>>, agentId: string, callId: string, forceRefresh: boolean, endedAtMs: number, onApplied: (aid: string, updated: Array<TranscriptEntry>) => void): Promise<VoiceCallRecord | null> {
    const aid = agentId.trim(); const cid = callId.trim();
    if (aid.length === 0 || cid.length === 0 || core === null) return null;
    const apply = (record: VoiceCallRecord): void => {
      const applied = applyHydratedVoiceCallRecordToEntries(transcriptsByAgent.get(aid), record);
      if (applied.changed) { transcriptsByAgent.set(aid, applied.entries); onApplied(aid, applied.updated); }
    };
    const key = aid + '::' + cid; const cached = this.cache.get(key); const isRecent = endedAtMs > 0 && (Date.now() - endedAtMs < 25000);
    if (!forceRefresh && cached !== undefined && (cached.turns.length > 0 || !isRecent)) { apply(cached); return cached; }
    const pending = this.inflight.get(key); if (pending !== undefined) return pending;
    const task: Promise<VoiceCallRecord | null> = (async (): Promise<VoiceCallRecord | null> => {
      try {
        let record = await core.getVoiceCallRecord(aid, cid);
        if ((record === null || record.turns.length === 0) && (forceRefresh || isRecent)) {
          await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 850); });
          const retry = await core.getVoiceCallRecord(aid, cid);
          if (retry !== null && (record === null || retry.turns.length > record.turns.length || retry.durationMs > record.durationMs)) record = retry;
        }
        if (record !== null) { if (record.turns.length > 0 || record.durationMs > 0 || !isRecent) this.cache.set(key, record); apply(record); }
        return record;
      } catch { return cached ?? null; }
    })();
    this.inflight.set(key, task);
    void task.finally((): void => { if (this.inflight.get(key) === task) this.inflight.delete(key); });
    return task;
  }
}
