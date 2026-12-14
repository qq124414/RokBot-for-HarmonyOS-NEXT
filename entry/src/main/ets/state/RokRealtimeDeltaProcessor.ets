import {
  AgentTaskProgressSnapshot,
  cloneAgent,
  ForeverBoxStatus,
  IRokCoreServices,
  RealtimeStreamDelta,
  RokAgentSummary,
  SseFrame,
  TranscriptEntry
} from '@rokbot/core';
import {
  computeEntryRenderKey,
  findMatchingExistingEntryIndex,
  formatEntrySummaryPreviewText,
  mergePreservedVoiceCallState,
  sortAgentRoster,
  transcriptEntriesContainPreview
} from './RokTranscriptMergeHelper';

export interface IRokRealtimeStoreHost {
  readonly transcriptsByAgent: Map<string, Array<TranscriptEntry>>;
  readonly syncedTranscriptAgents: Set<string>;
  readonly hasMoreByAgent: Map<string, boolean>;
  readonly nextSeqByAgent: Map<string, number>;
  readonly localPinnedByAgent: Map<string, boolean>;
  readonly activityByAgent: Map<string, string>;
  readonly activityLabelByAgent: Map<string, string>;
  readonly pendingTurnUntilByAgent: Map<string, number>;
  readonly happyUntilByAgent: Map<string, number>;
  readonly completedUntilByAgent: Map<string, number>;
  readonly errorUntilByAgent: Map<string, number>;
  readonly pokeAtMsByAgent: Map<string, number>;
  readonly readAtMsByAgent: Map<string, number>;
  readonly readSigByAgent: Map<string, string>;
  readonly localUnreadByAgent: Map<string, number>;
  readonly countedUnreadEntryIds: Set<string>;

  getCore(): IRokCoreServices | null;
  getActiveAgentId(): string;
  getViewingChatAgentId(): string;
  getAgents(): Array<RokAgentSummary>;
  setAgents(next: Array<RokAgentSummary>): void;
  mergeAgentAvatars(incoming: Array<RokAgentSummary>): Array<RokAgentSummary>;
  recordAsyncTurnError(agentId: string, combined: string): void;
  isActivelyReadingAgent(agentId: string): boolean;
  noteHostBoxResolution(agentId: string, entry: TranscriptEntry): void;
  applyLocalResolutionsToEntry(agentId: string, entry: TranscriptEntry, prev?: TranscriptEntry): void;
  notifyEntryUpdated(agentId: string, entry: TranscriptEntry): void;
  inferStreamingPhaseFromEntry(entry: TranscriptEntry): string;
  entryNeedsUserAttention(entry: TranscriptEntry): boolean;
  hasActiveBackgroundState(agentId: string): boolean;
  applyTranscriptSummaryToAgent(target: RokAgentSummary, prev?: RokAgentSummary): void;
  applyBackgroundStateToAgent(target: RokAgentSummary, prev?: RokAgentSummary): void;
  computeAgentUnreadSig(agentId: string, previewText: string): string;
  persistReadState(): Promise<void>;
  persistTranscriptSnapshot(agentId: string): void;
  schedulePersistAgentsCache(): void;
  scheduleMoodExpiry(delayMs: number): void;
  bumpAvatarMoodRev(): void;
  bumpBotMeta(): void;
  notify(): void;
  syncGenerationCapsule(force: boolean): void;
  ensureBackgroundWatchdog(): void;
  scheduleTranscriptReconcile(agentId: string, delayMs: number): void;
  probeBackgroundTasksForAgent(agentId: string, force?: boolean): void;
  schedulePostTurnBackgroundProbes(agentId: string): void;
  syncWidgetCards(): Promise<void>;
  warmAllBotTranscriptsInBackground(): Promise<void>;
  refreshAgents(): Promise<void>;
  recordLocalApprovalResolution(agentId: string, entryId: string, approvalId: string, resolution: string): void;
  ingestBoxStatus(agentId: string, status: ForeverBoxStatus): void;
  onTaskProgressDelta(agentId: string, snapshot: AgentTaskProgressSnapshot | null): void;
  recordLiveToolStep(agentId: string, rawLabel: string): void;
  clearLiveToolSteps(agentId: string): void;
  mergeWindowWithLiveState(agentId: string, existing: Array<TranscriptEntry>, pageEntries: Array<TranscriptEntry>): Array<TranscriptEntry>;
  syncAgentRowWithTranscript(agentId: string, clearIfEmpty?: boolean): boolean;
}

export function upsertRealtimeTranscriptEntry(host: IRokRealtimeStoreHost, agentId: string, incoming: TranscriptEntry): void {
  if (agentId.length === 0) {
    return;
  }
  host.noteHostBoxResolution(agentId, incoming);
  const existing = host.transcriptsByAgent.get(agentId) ?? [];
  const next: Array<TranscriptEntry> = existing.slice();
  const emptyUsed: Set<number> = new Set<number>();
  const matchIdx = findMatchingExistingEntryIndex(next, incoming, emptyUsed);
  if (matchIdx >= 0) {
    const prev = next[matchIdx];
    incoming.renderKey = computeEntryRenderKey(prev);
    if (incoming.seq <= 0 && prev.seq > 0) {
      incoming.seq = prev.seq;
    }
    if (incoming.replyPreview.length === 0 && prev.replyPreview.length > 0) {
      incoming.replyPreview = prev.replyPreview;
    }
    if (incoming.attachments.length === 0 && prev.attachments.length > 0) {
      incoming.attachments = prev.attachments;
    }
    if (incoming.text.length === 0 && prev.text.length > 0 && !incoming.streaming) {
      incoming.text = prev.text;
    }
    if ((incoming.reactions === undefined || incoming.reactions.length === 0) &&
      prev.reactions !== undefined && prev.reactions.length > 0) {
      incoming.reactions = prev.reactions;
    }
    mergePreservedVoiceCallState(incoming, prev);
    host.applyLocalResolutionsToEntry(agentId, incoming, prev);
    next[matchIdx] = incoming;
  } else {
    let maxSeq = 0;
    for (let i = 0; i < next.length; i++) {
      if (next[i].seq > maxSeq) {
        maxSeq = next[i].seq;
      }
    }
    if (incoming.seq <= 0) {
      incoming.seq = maxSeq + 1;
    }
    incoming.renderKey = incoming.id.length > 0
      ? 'rk_' + incoming.id
      : 'rk_live_' + String(Date.now()) + '_' + String(next.length);
    host.applyLocalResolutionsToEntry(agentId, incoming);
    next.push(incoming);
  }
  host.transcriptsByAgent.set(agentId, next);
  host.syncedTranscriptAgents.add(agentId);
  host.notifyEntryUpdated(agentId, incoming);

  const isFreshAddition = matchIdx < 0;
  const prevWasStreaming = matchIdx >= 0 ? existing[matchIdx].streaming : false;
  const now = incoming.timestampMs > 0 ? incoming.timestampMs : Date.now();
  if (incoming.role === 'user') {
    host.clearLiveToolSteps(agentId);
    if ((host.activityByAgent.get(agentId) ?? '') === 'waiting') {
      host.activityByAgent.delete(agentId);
    }
  } else if (incoming.streaming) {
    host.pendingTurnUntilByAgent.delete(agentId);
    const livePhase = host.inferStreamingPhaseFromEntry(incoming);
    host.activityByAgent.set(agentId, livePhase);
    for (let t = incoming.toolCalls.length - 1; t >= 0; t--) {
      if (incoming.toolCalls[t].status === 'running') {
        const tLabel = incoming.toolCalls[t].summary || incoming.toolCalls[t].name;
        if (tLabel.length > 0) {
          host.recordLiveToolStep(agentId, tLabel);
        }
        break;
      }
    }
    host.happyUntilByAgent.delete(agentId);
    host.completedUntilByAgent.delete(agentId);
    host.errorUntilByAgent.delete(agentId);
  } else if (!incoming.isInternalActivity && (isFreshAddition || prevWasStreaming)) {
    host.pendingTurnUntilByAgent.delete(agentId);
    host.activityLabelByAgent.delete(agentId);
    host.clearLiveToolSteps(agentId);
    host.onTaskProgressDelta(agentId, null);
    if (incoming.status === 'failed' || incoming.status === 'error') {
      host.activityByAgent.delete(agentId);
      host.errorUntilByAgent.set(agentId, Date.now() + 6000);
      host.scheduleMoodExpiry(6100);
    } else if (host.entryNeedsUserAttention(incoming)) {
      host.activityByAgent.set(agentId, 'waiting');
    } else if (host.hasActiveBackgroundState(agentId)) {
      host.activityByAgent.set(agentId, 'working');
      host.happyUntilByAgent.delete(agentId);
      host.completedUntilByAgent.delete(agentId);
    } else {
      host.activityByAgent.delete(agentId);
      host.happyUntilByAgent.set(agentId, Date.now() + 4000);
      host.completedUntilByAgent.set(agentId, Date.now() + 2800);
      host.pokeAtMsByAgent.set(agentId, Date.now());
      host.scheduleMoodExpiry(2900);
    }
  }

  const isCountableUserFacingReply = !incoming.isInternalActivity &&
    incoming.role === 'assistant' &&
    !incoming.streaming &&
    (incoming.text.trim().length > 0 || incoming.attachments.length > 0 || (incoming.cardKind ?? '').length > 0);
  const unreadDedupKey = agentId + '::' + (incoming.id || String(incoming.seq));

  const curAgents = host.getAgents();
  const nextAgents: Array<RokAgentSummary> = [];
  const incomingPreview = !incoming.isInternalActivity && incoming.role !== 'tool' && incoming.role !== 'system'
    ? formatEntrySummaryPreviewText(incoming)
    : '';
  const core = host.getCore();
  for (let i = 0; i < curAgents.length; i++) {
    const cur = curAgents[i];
    if (cur.id !== agentId) {
      nextAgents.push(cur);
      continue;
    }
    const copy = cloneAgent(cur);
    if (incomingPreview.length > 0) {
      copy.lastMessagePreview = incomingPreview;
    } else {
      host.applyTranscriptSummaryToAgent(copy, cur);
    }
    copy.updatedAtMs = Math.max(copy.updatedAtMs, now);
    if (incoming.streaming) {
      copy.running = true;
    }
    host.applyBackgroundStateToAgent(copy, cur);
    if (isCountableUserFacingReply && (isFreshAddition || prevWasStreaming)) {
      if (host.isActivelyReadingAgent(agentId)) {
        host.countedUnreadEntryIds.add(unreadDedupKey);
        copy.unreadCount = 0;
        host.readAtMsByAgent.set(agentId, Math.max(Date.now(), now));
        host.localUnreadByAgent.set(agentId, 0);
        const sig = host.computeAgentUnreadSig(agentId, copy.lastMessagePreview);
        if (sig.length > 0) {
          host.readSigByAgent.set(agentId, sig);
        }
        void host.persistReadState();
        if (core !== null) {
          void core.markAgentRead(agentId);
        }
      } else if (!host.countedUnreadEntryIds.has(unreadDedupKey)) {
        const readAt = host.readAtMsByAgent.get(agentId) ?? 0;
        if (now > readAt + 500) {
          host.countedUnreadEntryIds.add(unreadDedupKey);
          if (host.countedUnreadEntryIds.size > 512) {
            const oldest = Array.from(host.countedUnreadEntryIds)[0];
            host.countedUnreadEntryIds.delete(oldest);
          }
          const nextUnread = (host.localUnreadByAgent.get(agentId) ?? 0) + 1;
          host.localUnreadByAgent.set(agentId, nextUnread);
          copy.unreadCount = nextUnread;
        }
      }
    }
    nextAgents.push(copy);
  }
  host.setAgents(sortAgentRoster(nextAgents));
  if (!incoming.streaming) {
    host.persistTranscriptSnapshot(agentId);
    host.schedulePersistAgentsCache();
  }
  host.bumpAvatarMoodRev();
  host.notify();
  host.syncGenerationCapsule(false);
  host.ensureBackgroundWatchdog();

  if (!incoming.streaming && (isFreshAddition || prevWasStreaming)) {
    host.scheduleTranscriptReconcile(agentId, 280);
    if (incoming.role === 'assistant') {
      host.probeBackgroundTasksForAgent(agentId, true);
      host.schedulePostTurnBackgroundProbes(agentId);
    }
    void host.syncWidgetCards();
  }
}

export function processRealtimeSseFrame(host: IRokRealtimeStoreHost, frame: SseFrame): void {
  const core = host.getCore();
  if (core === null) {
    return;
  }
  const activeAgentId = host.getActiveAgentId();
  let delta: RealtimeStreamDelta;
  try {
    delta = core.parseRealtimeFrame(frame);
  } catch {
    const fallbackAgent = frame.agentId.length > 0 ? frame.agentId : activeAgentId;
    if (fallbackAgent.length > 0) {
      host.scheduleTranscriptReconcile(fallbackAgent, 180);
    }
    return;
  }

  const targetAgent = delta.agentId.length > 0 ? delta.agentId : activeAgentId;

  if (delta.kind === 'approval_status_updated') {
    if (targetAgent.length > 0 && (delta.statusUpdateValue ?? '').length > 0) {
      host.recordLocalApprovalResolution(
        targetAgent,
        delta.statusUpdateEntryId ?? '',
        delta.statusUpdateRequestId ?? '',
        delta.statusUpdateValue ?? ''
      );
    }
    return;
  }

  if (delta.kind === 'forever_box_updated') {
    if (targetAgent.length > 0 && delta.boxStatus !== undefined) {
      host.ingestBoxStatus(targetAgent, delta.boxStatus);
      host.notify();
    }
    return;
  }

  if (delta.kind === 'task_progress_updated') {
    if (targetAgent.length > 0) {
      host.onTaskProgressDelta(targetAgent, delta.taskSnapshot ?? null);
    }
    return;
  }

  if (delta.kind === 'transcript_appended' || delta.kind === 'transcript_updated') {
    if (delta.entry !== null && targetAgent.length > 0) {
      upsertRealtimeTranscriptEntry(host, targetAgent, delta.entry);
      if (delta.entry.cardKind === 'automation-event') {
        host.bumpBotMeta();
      }
    }
    return;
  }

  if (delta.kind === 'transcript_snapshot') {
    if (targetAgent.length > 0) {
      const existing = host.transcriptsByAgent.get(targetAgent) ?? [];
      const merged = host.mergeWindowWithLiveState(targetAgent, existing, delta.entries);
      host.transcriptsByAgent.set(targetAgent, merged);
      host.syncedTranscriptAgents.add(targetAgent);
      host.syncAgentRowWithTranscript(targetAgent);
      host.persistTranscriptSnapshot(targetAgent);
      host.notify();
      void host.syncWidgetCards();
    }
    return;
  }

  if (delta.kind === 'transcript_removed') {
    if (targetAgent.length > 0 && delta.removedEntryId.length > 0) {
      const existing = host.transcriptsByAgent.get(targetAgent) ?? [];
      const remaining: Array<TranscriptEntry> = [];
      for (let i = 0; i < existing.length; i++) {
        if (existing[i].id !== delta.removedEntryId) {
          remaining.push(existing[i]);
        }
      }
      host.transcriptsByAgent.set(targetAgent, remaining);
      host.syncedTranscriptAgents.add(targetAgent);
      host.syncAgentRowWithTranscript(targetAgent, true);
      host.persistTranscriptSnapshot(targetAgent);
      host.notify();
      void host.syncWidgetCards();
    }
    return;
  }

  if (delta.kind === 'transcript_cleared') {
    if (targetAgent.length > 0) {
      host.transcriptsByAgent.set(targetAgent, []);
      host.syncedTranscriptAgents.add(targetAgent);
      host.hasMoreByAgent.set(targetAgent, false);
      host.nextSeqByAgent.set(targetAgent, 0);
      host.syncAgentRowWithTranscript(targetAgent, true);
      host.persistTranscriptSnapshot(targetAgent);
      host.notify();
      void host.syncWidgetCards();
    }
    return;
  }

  if (delta.kind === 'agents_snapshot') {
    if (delta.agents.length > 0) {
      host.setAgents(host.mergeAgentAvatars(delta.agents));
      host.schedulePersistAgentsCache();
      host.notify();
      void host.syncWidgetCards();
      void host.warmAllBotTranscriptsInBackground();
    }
    return;
  }

  if (delta.kind === 'agent_upserted' && delta.upsertedAgent !== null) {
    const upserted = delta.upsertedAgent;
    const incomingRawPreview = upserted.lastMessagePreview;
    const incomingRawUpdatedAt = upserted.updatedAtMs;
    let found = false;
    let wasRunning = false;
    let wasBgRunning = false;
    let prevUpdatedAtMs = 0;
    let prevPreview = '';
    const curAgents = host.getAgents();
    const updatedList: Array<RokAgentSummary> = [];
    for (let i = 0; i < curAgents.length; i++) {
      const cur = curAgents[i];
      if (cur.id === upserted.id) {
        found = true;
        wasRunning = cur.running;
        wasBgRunning = cur.backgroundRunning === true;
        prevUpdatedAtMs = cur.updatedAtMs;
        prevPreview = cur.lastMessagePreview;
        if (upserted.avatarDataUrl.length === 0 && cur.avatarDataUrl.length > 0 &&
          (upserted.avatarUrl.length === 0 || upserted.avatarUrl === cur.avatarUrl)) {
          upserted.avatarDataUrl = cur.avatarDataUrl;
        }
        if (upserted.isGroup && upserted.memberIds.length === 0 && cur.memberIds.length > 0) {
          upserted.memberIds = cur.memberIds.slice();
        }
        if (host.localPinnedByAgent.has(upserted.id)) {
          upserted.pinned = host.localPinnedByAgent.get(upserted.id) ?? upserted.pinned;
        }
        host.applyTranscriptSummaryToAgent(upserted, cur);
        if (host.isActivelyReadingAgent(upserted.id)) {
          upserted.unreadCount = 0;
          host.localUnreadByAgent.set(upserted.id, 0);
          if (wasRunning && !upserted.running) {
            void core.markAgentRead(upserted.id);
          }
        } else if (host.readAtMsByAgent.has(upserted.id)) {
          const tracked = host.localUnreadByAgent.get(upserted.id) ?? 0;
          if (wasRunning && !upserted.running && tracked === 0 && upserted.unreadCount > 0) {
            host.localUnreadByAgent.set(upserted.id, 1);
            upserted.unreadCount = 1;
          } else {
            upserted.unreadCount = tracked;
          }
        }
        updatedList.push(upserted);
      } else {
        updatedList.push(cur);
      }
    }
    if (!found) {
      host.applyTranscriptSummaryToAgent(upserted);
      updatedList.push(upserted);
    }
    const serverReportedRunning = upserted.running;
    if (!serverReportedRunning && (host.pendingTurnUntilByAgent.get(upserted.id) ?? 0) > Date.now()) {
      upserted.running = true;
    } else if (serverReportedRunning) {
      host.pendingTurnUntilByAgent.delete(upserted.id);
    }
    if (upserted.awaitingApproval) {
      host.activityByAgent.set(upserted.id, 'waiting');
    } else if (!upserted.running) {
      if (upserted.backgroundRunning === true) {
        host.activityByAgent.set(upserted.id, 'working');
        host.happyUntilByAgent.delete(upserted.id);
        host.completedUntilByAgent.delete(upserted.id);
        host.probeBackgroundTasksForAgent(upserted.id);
      } else {
        host.activityByAgent.delete(upserted.id);
        if (wasRunning && (host.errorUntilByAgent.get(upserted.id) ?? 0) <= Date.now()) {
          const curEntries = host.transcriptsByAgent.get(upserted.id);
          const needsWait = curEntries !== undefined && curEntries.length > 0 &&
            host.entryNeedsUserAttention(curEntries[curEntries.length - 1]);
          if (needsWait) {
            host.activityByAgent.set(upserted.id, 'waiting');
          } else {
            host.happyUntilByAgent.set(upserted.id, Date.now() + 4000);
            host.completedUntilByAgent.set(upserted.id, Date.now() + 2800);
            if ((host.pokeAtMsByAgent.get(upserted.id) ?? 0) < Date.now() - 1500) {
              host.pokeAtMsByAgent.set(upserted.id, Date.now());
            }
            host.scheduleMoodExpiry(2900);
          }
        }
      }
    } else if (!host.activityByAgent.has(upserted.id)) {
      host.activityByAgent.set(upserted.id, 'thinking');
    }
    host.setAgents(sortAgentRoster(updatedList));
    host.schedulePersistAgentsCache();
    host.bumpAvatarMoodRev();
    host.notify();
    host.syncGenerationCapsule(true);
    host.ensureBackgroundWatchdog();

    const hasNewerServerActivity = incomingRawUpdatedAt > prevUpdatedAtMs + 200 ||
      (incomingRawPreview.length > 0 && incomingRawPreview !== prevPreview &&
        !transcriptEntriesContainPreview(host.transcriptsByAgent.get(upserted.id), incomingRawPreview));
    if (wasRunning && !upserted.running) {
      host.clearLiveToolSteps(upserted.id);
      host.onTaskProgressDelta(upserted.id, null);
    }
    if (upserted.id === activeAgentId || upserted.id === host.getViewingChatAgentId()) {
      if ((wasRunning && !upserted.running) || (wasBgRunning && upserted.backgroundRunning !== true) || hasNewerServerActivity) {
        host.scheduleTranscriptReconcile(upserted.id, 80);
        host.probeBackgroundTasksForAgent(upserted.id, true);
        if (wasRunning && !upserted.running) {
          host.schedulePostTurnBackgroundProbes(upserted.id);
        }
      }
    }
    void host.syncWidgetCards();
    return;
  }

  if (delta.kind === 'agent_activity') {
    if (targetAgent.length > 0) {
      const phaseLower = delta.activityPhase.trim().toLowerCase();
      const actLabel = (delta.activityLabel ?? '').trim();
      const holdingPendingResume = (host.pendingTurnUntilByAgent.get(targetAgent) ?? 0) > Date.now();
      if (actLabel.length > 0) {
        host.recordLiveToolStep(targetAgent, actLabel);
      } else if (!delta.isRunning && delta.hasRunningFlag && !holdingPendingResume) {
        host.activityLabelByAgent.delete(targetAgent);
        host.clearLiveToolSteps(targetAgent);
      }
      if (phaseLower === 'failed' || phaseLower === 'error') {
        host.pendingTurnUntilByAgent.delete(targetAgent);
        host.activityByAgent.delete(targetAgent);
        host.happyUntilByAgent.delete(targetAgent);
        host.errorUntilByAgent.set(targetAgent, Date.now() + 6000);
        const errDetail = (delta.errorDetail ?? '').trim();
        const errTitle = (delta.errorTitle ?? '').trim();
        if (errDetail.length > 0 || errTitle.length > 0) {
          const combined = errTitle.length > 0 && errDetail.length > 0 && errDetail !== errTitle
            ? (errTitle + ': ' + errDetail)
            : (errDetail.length > 0 ? errDetail : errTitle);
          host.recordAsyncTurnError(targetAgent, combined);
        }
        host.scheduleMoodExpiry(6100);
        let changedErr = false;
        const curAgents = host.getAgents();
        const nextErrAgents: Array<RokAgentSummary> = [];
        for (let i = 0; i < curAgents.length; i++) {
          const cur = curAgents[i];
          if (cur.id === targetAgent && cur.running) {
            const copy = cloneAgent(cur);
            copy.running = false;
            nextErrAgents.push(copy);
            changedErr = true;
          } else {
            nextErrAgents.push(cur);
          }
        }
        if (changedErr) {
          host.setAgents(nextErrAgents);
        }
        if (targetAgent === activeAgentId) {
          host.scheduleTranscriptReconcile(targetAgent, 120);
        }
      } else if (delta.hasRunningFlag && !delta.isRunning) {
        if (holdingPendingResume) {
          return;
        }
        host.pendingTurnUntilByAgent.delete(targetAgent);
        host.clearLiveToolSteps(targetAgent);
        host.onTaskProgressDelta(targetAgent, null);
        let hadRunning = (host.activityByAgent.get(targetAgent) ?? '').length > 0;
        host.activityByAgent.delete(targetAgent);
        let changedDone = false;
        const curAgents = host.getAgents();
        const nextDoneAgents: Array<RokAgentSummary> = [];
        for (let i = 0; i < curAgents.length; i++) {
          const cur = curAgents[i];
          if (cur.id === targetAgent) {
            if (cur.running) {
              hadRunning = true;
              const copy = cloneAgent(cur);
              copy.running = false;
              nextDoneAgents.push(copy);
              changedDone = true;
            } else {
              nextDoneAgents.push(cur);
            }
          } else {
            nextDoneAgents.push(cur);
          }
        }
        if (changedDone) {
          host.setAgents(nextDoneAgents);
        }
        if (hadRunning && (host.errorUntilByAgent.get(targetAgent) ?? 0) <= Date.now()) {
          const curEntries = host.transcriptsByAgent.get(targetAgent);
          const needsWait = curEntries !== undefined && curEntries.length > 0 &&
            host.entryNeedsUserAttention(curEntries[curEntries.length - 1]);
          if (needsWait) {
            host.activityByAgent.set(targetAgent, 'waiting');
          } else if (host.hasActiveBackgroundState(targetAgent)) {
            host.activityByAgent.set(targetAgent, 'working');
            host.syncAgentRowWithTranscript(targetAgent);
          } else {
            host.happyUntilByAgent.set(targetAgent, Date.now() + 4000);
            host.completedUntilByAgent.set(targetAgent, Date.now() + 2800);
            if ((host.pokeAtMsByAgent.get(targetAgent) ?? 0) < Date.now() - 1500) {
              host.pokeAtMsByAgent.set(targetAgent, Date.now());
            }
            host.scheduleMoodExpiry(2900);
          }
        }
        if (targetAgent === activeAgentId) {
          host.scheduleTranscriptReconcile(targetAgent, 120);
        }
      } else if (phaseLower.length > 0) {
        host.pendingTurnUntilByAgent.delete(targetAgent);
        host.activityByAgent.set(targetAgent, phaseLower);
        if (delta.hasRunningFlag && delta.isRunning) {
          let changedRun = false;
          const curAgents = host.getAgents();
          const nextRunAgents: Array<RokAgentSummary> = [];
          for (let i = 0; i < curAgents.length; i++) {
            const cur = curAgents[i];
            if (cur.id === targetAgent && !cur.running) {
              const copy = cloneAgent(cur);
              copy.running = true;
              nextRunAgents.push(copy);
              changedRun = true;
            } else {
              nextRunAgents.push(cur);
            }
          }
          if (changedRun) {
            host.setAgents(nextRunAgents);
          }
        }
      }
      host.bumpAvatarMoodRev();
      host.notify();
      host.syncGenerationCapsule(false);
    }
    return;
  }

  if (frame.channel === 'transcript' && targetAgent.length > 0 && targetAgent === activeAgentId) {
    host.scheduleTranscriptReconcile(targetAgent, 120);
  } else if (frame.channel === 'server-roster-changed' || frame.channel === 'agents') {
    void host.refreshAgents();
  }
}
