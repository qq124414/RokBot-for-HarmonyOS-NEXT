import { display, FrameCallback } from '@kit.ArkUI';
import { RokAgentSummary, TranscriptEntry, TranscriptToolCall } from '@rokbot/core';
import { normalizeAvatarMoodState } from '../../components/common/RokAvatar';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';

export function initialListViewportHeightVp(): number {
  try {
    const screen = display.getDefaultDisplaySync();
    const h = screen.height / screen.densityPixels;
    return h > 240 ? h : 640;
  } catch {
    return 640;
  }
}

export function initialHeaderPillSlotWidthVp(): number {
  try {
    const screen = display.getDefaultDisplaySync();
    const w = screen.width / screen.densityPixels;
    if (w > 240) {
      return Math.max(96, Math.floor(w - 216));
    }
  } catch {}
  return 140;
}

export class BottomPinFrameCallback extends FrameCallback {
  private readonly action: () => void;

  constructor(action: () => void) {
    super();
    this.action = action;
  }

  override onFrame(_frameTimeInNano: number): void {
    this.action();
  }
}

export function isMergeableActivityEntry(item: TranscriptEntry): boolean {
  if (item.role === 'user') {
    return false;
  }
  for (let i = 0; i < item.toolCalls.length; i++) {
    if (item.toolCalls[i].status === 'awaiting_approval') {
      return false;
    }
  }
  const kind = item.cardKind ?? '';
  if (kind.length > 0 || (item.boxRequestId !== undefined && item.boxRequestId.length > 0)) {
    return false;
  }
  if (item.isInternalActivity === true) {
    return true;
  }
  return item.role === 'tool' && item.text.trim().length === 0 &&
    item.attachments.length === 0 && item.canvases.length === 0;
}

export function mergeTranscriptDisplayEntries(
  entries: Array<TranscriptEntry>,
  pendingGroupRevealKeys: Array<string>,
  entryKeyOf: (entry: TranscriptEntry) => string
): Array<TranscriptEntry> {
  let pendingSet: Set<string> | null = null;
  if (pendingGroupRevealKeys.length > 0) {
    pendingSet = new Set<string>();
    for (let p = 0; p < pendingGroupRevealKeys.length; p++) {
      pendingSet.add(pendingGroupRevealKeys[p]);
    }
  }
  const out: Array<TranscriptEntry> = [];
  let idx = 0;
  while (idx < entries.length) {
    const current = entries[idx];
    if (pendingSet !== null && pendingSet.has(entryKeyOf(current))) {
      idx += 1;
      continue;
    }
    if (!isMergeableActivityEntry(current)) {
      out.push(current);
      idx += 1;
      continue;
    }
    const mergedTools: Array<TranscriptToolCall> = [];
    const reasoningParts: Array<string> = [];
    let anyStreaming = current.streaming;
    for (let t = 0; t < current.toolCalls.length; t++) {
      mergedTools.push(current.toolCalls[t]);
    }
    if (current.reasoningText.trim().length > 0) {
      reasoningParts.push(current.reasoningText.trim());
    }
    let nextIdx = idx + 1;
    while (nextIdx < entries.length &&
      (pendingSet === null || !pendingSet.has(entryKeyOf(entries[nextIdx]))) &&
      isMergeableActivityEntry(entries[nextIdx])) {
      const step = entries[nextIdx];
      if (step.streaming) {
        anyStreaming = true;
      }
      for (let t = 0; t < step.toolCalls.length; t++) {
        mergedTools.push(step.toolCalls[t]);
      }
      if (step.reasoningText.trim().length > 0) {
        reasoningParts.push(step.reasoningText.trim());
      }
      nextIdx += 1;
    }
    if (mergedTools.length === 0 && reasoningParts.length === 0) {
      idx = nextIdx;
      continue;
    }
    const grouped: TranscriptEntry = {
      id: current.id,
      seq: current.seq,
      agentId: current.agentId,
      senderName: current.senderName,
      senderAgentId: current.senderAgentId,
      role: 'tool',
      text: '',
      reasoningText: reasoningParts.join('\n\n'),
      streaming: anyStreaming,
      status: current.status,
      replyToId: '',
      replyPreview: '',
      timestampMs: current.timestampMs,
      attachments: [],
      toolCalls: mergedTools,
      canvases: [],
      automations: [],
      renderKey: entryKeyOf(current) + '_grp_' + String(mergedTools.length),
      isInternalActivity: true
    };
    out.push(grouped);
    idx = nextIdx;
  }
  return out;
}

export function predictNextSpeakingGroupMember(
  agent: RokAgentSummary | null,
  agents: Array<RokAgentSummary>,
  entries: Array<TranscriptEntry>,
  pendingGroupRevealKeys: Array<string>,
  entryKeyOf: (entry: TranscriptEntry) => string
): RokAgentSummary | null {
  if (agent === null || !agent.isGroup) {
    return null;
  }
  const byId: Map<string, RokAgentSummary> = new Map<string, RokAgentSummary>();
  for (let i = 0; i < agents.length; i++) {
    byId.set(agents[i].id, agents[i]);
  }
  if (pendingGroupRevealKeys.length > 0) {
    const nextRevealKey = pendingGroupRevealKeys[0];
    for (let i = 0; i < entries.length; i++) {
      const ent = entries[i];
      if (entryKeyOf(ent) === nextRevealKey) {
        const sid = ent.senderAgentId.trim();
        if (sid.length > 0) {
          const queuedMember = byId.get(sid);
          if (queuedMember !== undefined && !queuedMember.isGroup) {
            return queuedMember;
          }
        }
        const sName = ent.senderName.trim().toLowerCase();
        if (sName.length > 0) {
          for (let j = 0; j < agent.memberIds.length; j++) {
            const m = byId.get(agent.memberIds[j]);
            if (m !== undefined && !m.isGroup && m.name.trim().toLowerCase() === sName) {
              return m;
            }
          }
        }
        break;
      }
    }
  }
  const activeId = agent.activeGroupMemberId ?? '';
  if (activeId.length > 0) {
    const activeMember = byId.get(activeId);
    if (activeMember !== undefined && !activeMember.isGroup) {
      return activeMember;
    }
  }
  const orderedMembers: Array<RokAgentSummary> = [];
  for (let i = 0; i < agent.memberIds.length; i++) {
    const member = byId.get(agent.memberIds[i]);
    if (member !== undefined && !member.isGroup) {
      orderedMembers.push(member);
      if (member.running) {
        return member;
      }
    }
  }
  if (orderedMembers.length === 0) {
    return null;
  }
  let lastEntry: TranscriptEntry | null = null;
  for (let i = entries.length - 1; i >= 0; i--) {
    const ent = entries[i];
    if (!ent.isInternalActivity && (ent.role === 'user' || ent.role === 'assistant')) {
      lastEntry = ent;
      break;
    }
  }
  if (lastEntry !== null) {
    const lowerText = lastEntry.text.toLowerCase();
    if (lowerText.indexOf('@') >= 0) {
      for (let i = 0; i < orderedMembers.length; i++) {
        const m = orderedMembers[i];
        if (m.id === lastEntry.senderAgentId) {
          continue;
        }
        const nameLower = m.name.trim().toLowerCase();
        if (nameLower.length > 0 && lowerText.indexOf('@' + nameLower) >= 0) {
          return m;
        }
      }
    }
    if (lastEntry.role === 'assistant' && lastEntry.senderAgentId.length > 0 && orderedMembers.length > 1) {
      for (let i = 0; i < orderedMembers.length; i++) {
        if (orderedMembers[i].id === lastEntry.senderAgentId) {
          return orderedMembers[(i + 1) % orderedMembers.length];
        }
      }
    }
  }
  return orderedMembers[0];
}

export function resolveLiveThinkingLabel(
  agent: RokAgentSummary | null,
  nextBot: RokAgentSummary | null,
  pendingGroupRevealCount: number,
  getActivityLabel: (agentId: string) => string,
  getAvatarState: (agentId: string) => string
): string {
  if (agent === null) {
    return RBL($r('app.string.thinking_2'));
  }
  if (agent.isGroup && nextBot !== null) {
    const mDetail = getActivityLabel(nextBot.id);
    const defaultSuffix = pendingGroupRevealCount > 0
      ? RBL($r('app.string.typing'))
      : RBL($r('app.string.thinking_2'));
    const suffix = mDetail.length > 0 ? mDetail : defaultSuffix;
    return (nextBot.name || 'Bot') + ' ' + suffix;
  }
  const detail = getActivityLabel(agent.id);
  if (detail.length > 0) {
    return detail;
  }
  const phase = getAvatarState(agent.id);
  if (phase === 'waiting') return RBL($r('app.string.waiting_for_confirmation'));
  if (phase === 'searching' || phase === 'reading') return RBL($r('app.string.searching'));
  if (phase === 'coding' || phase === 'computing' || phase === 'running' || phase === 'working' || phase === 'executing') {
    return RBL($r('app.string.running_tools'));
  }
  if (phase === 'streaming') return RBL($r('app.string.typing'));
  return RBL($r('app.string.thinking_2'));
}

export function resolveHeaderMoodDotColor(
  agent: RokAgentSummary | null,
  getAvatarState: (agentId: string) => string
): ResourceColor | null {
  if (agent === null) {
    return null;
  }
  const st = normalizeAvatarMoodState(getAvatarState(agent.id));
  if (st === 'error') return RokColor.danger;
  if (st === 'waiting') return RokColor.warning;
  if (st === 'working') return RokColor.blueAccent;
  if (st === 'thinking' || st === 'happy') return RokColor.success;
  return null;
}

export function resolveLiveThinkingToolSteps(
  agent: RokAgentSummary | null,
  nextBot: RokAgentSummary | null,
  getToolSteps: (agentId: string) => Array<string>
): Array<string> {
  if (agent === null) {
    return [];
  }
  if (nextBot !== null) {
    const speakerSteps = getToolSteps(nextBot.id);
    if (speakerSteps.length > 0) {
      return speakerSteps;
    }
  }
  return getToolSteps(agent.id);
}

export function resolveBackgroundTaskHeadline(agent: RokAgentSummary | null): string {
  if (agent === null) {
    return RBL($r('app.string.background_task_running'));
  }
  const subType = agent.backgroundSubagentType ?? '';
  if (subType === 'computerUse') return RBL($r('app.string.background_screen_task_running'));
  if (subType === 'browserUse') return RBL($r('app.string.background_browser_task_running'));
  return RBL($r('app.string.background_task_running'));
}
