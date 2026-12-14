import {
  AgentRun,
  AgentRunStep,
  AgentTaskProgressSnapshot,
  extractToolActivityLabels,
  humanizeTaskActivity,
  isBookkeepingActivity,
  RokAgentSummary,
  runDisplayTitle,
  stripInlineMarkdown,
  TranscriptEntry,
  TransportState
} from '@rokbot/core';
import { RBL } from '../theme/RokLocalize';

export interface LiveCapsuleSnapshot {
  agentId: string;
  agentName: string;
  avatarColor: string;
  avatarShape: string;
  avatarDataUrl: string;
  avatarUrl: string;
  isGroup: boolean;
  mood: string;
  tag: string;
  detail: string;
  progress: number;
  accentHex: string;
}

/**
 * A Host that reports runs: while the run is going (in front or in the background), the Live View
 * shows its real to-do progress (plan, else the batch's tracked tasks) instead of the phase estimate. Waiting / error / done keep their own text.
 */
export function applyRunPlanToCapsule(
  snap: LiveCapsuleSnapshot,
  run: AgentRun | null,
  steps: Array<AgentRunStep>
): LiveCapsuleSnapshot {
  if (run === null || (run.state !== 'running' && run.state !== 'background') ||
    snap.mood === 'waiting' || snap.mood === 'error' || snap.mood === 'happy') {
    return snap;
  }
  if (run.source === 'routine') {
    snap.tag = RBL($r('app.string.routine'));
  }
  const total = steps.length;
  if (total === 0) {
    return snap;
  }
  const done = steps.filter((step: AgentRunStep): boolean => step.status === 'completed').length;
  const current = steps.find((step: AgentRunStep): boolean => step.status === 'in_progress');
  const label = current !== undefined ? stripInlineMarkdown(current.title).trim() : runDisplayTitle(run);
  snap.progress = Math.max(4, Math.round(done * 100 / total));
  snap.detail = `${done}/${total}` + (label.length > 0 ? ` · ${label}` : '');
  return snap;
}

export class RokMoodAndCapsuleEngine {
  readonly activityByAgent: Map<string, string> = new Map<string, string>();
  readonly activityLabelByAgent: Map<string, string> = new Map<string, string>();
  readonly liveToolStepsByAgent: Map<string, Array<string>> = new Map<string, Array<string>>();
  readonly pendingTurnUntilByAgent: Map<string, number> = new Map<string, number>();
  readonly happyUntilByAgent: Map<string, number> = new Map<string, number>();
  readonly completedUntilByAgent: Map<string, number> = new Map<string, number>();
  readonly errorUntilByAgent: Map<string, number> = new Map<string, number>();
  readonly pokeAtMsByAgent: Map<string, number> = new Map<string, number>();
  private moodExpiryTimer: number = -1;

  resetAll(): void {
    if (this.moodExpiryTimer !== -1) {
      clearTimeout(this.moodExpiryTimer);
      this.moodExpiryTimer = -1;
    }
    this.activityByAgent.clear();
    this.activityLabelByAgent.clear();
    this.liveToolStepsByAgent.clear();
    this.pendingTurnUntilByAgent.clear();
    this.happyUntilByAgent.clear();
    this.completedUntilByAgent.clear();
    this.errorUntilByAgent.clear();
    this.pokeAtMsByAgent.clear();
  }

  recordLiveToolStep(agentId: string, rawLabel: string): void {
    const cleanRaw = rawLabel.trim();
    if (agentId.length === 0 || cleanRaw.length === 0 || isBookkeepingActivity(cleanRaw)) {
      return;
    }
    const label = humanizeTaskActivity(cleanRaw, true);
    if (label.length === 0) {
      return;
    }
    this.activityLabelByAgent.set(agentId, label);
    const prev = this.liveToolStepsByAgent.get(agentId) ?? [];
    if (prev.length > 0 && prev[prev.length - 1] === label) {
      return;
    }
    const next = prev.slice();
    next.push(label);
    this.liveToolStepsByAgent.set(agentId, next.length > 8 ? next.slice(next.length - 8) : next);
  }

  ingestToolCallsFromTaskSnapshot(agentId: string, snapshot: AgentTaskProgressSnapshot | null): boolean {
    if (agentId.length === 0 || snapshot === null) {
      return false;
    }
    if (!snapshot.isRunning) {
      const had = this.liveToolStepsByAgent.has(agentId);
      this.liveToolStepsByAgent.delete(agentId);
      return had;
    }
    const labels = extractToolActivityLabels(snapshot.activity, true, 8);
    if (labels.length === 0) {
      return false;
    }
    const prev = this.liveToolStepsByAgent.get(agentId) ?? [];
    const merged: Array<string> = prev.slice();
    let changed = false;
    for (let i = 0; i < labels.length; i++) {
      const lbl = labels[i];
      if (merged.length === 0 || merged[merged.length - 1] !== lbl) {
        if (!merged.includes(lbl)) {
          merged.push(lbl);
          changed = true;
        }
      }
    }
    const trimmed = merged.length > 8 ? merged.slice(merged.length - 8) : merged;
    this.liveToolStepsByAgent.set(agentId, trimmed);
    const latest = trimmed[trimmed.length - 1];
    if (latest.length > 0 && this.activityLabelByAgent.get(agentId) !== latest) {
      this.activityLabelByAgent.set(agentId, latest);
      changed = true;
    }
    return changed;
  }

  getLiveToolSteps(agentId: string): Array<string> {
    return this.liveToolStepsByAgent.get(agentId) ?? [];
  }

  clearLiveToolSteps(agentId: string): void {
    this.liveToolStepsByAgent.delete(agentId);
  }

  scheduleMoodExpiry(delayMs: number, onExpired: () => void): void {
    if (this.moodExpiryTimer !== -1) {
      clearTimeout(this.moodExpiryTimer);
      this.moodExpiryTimer = -1;
    }
    const waitMs = Math.max(120, delayMs);
    this.moodExpiryTimer = setTimeout(() => {
      this.moodExpiryTimer = -1;
      const now = Date.now();
      let nextRemain = 0;
      this.happyUntilByAgent.forEach((until: number, key: string) => {
        if (until <= now) {
          this.happyUntilByAgent.delete(key);
        } else {
          const rem = until - now;
          if (nextRemain === 0 || rem < nextRemain) {
            nextRemain = rem;
          }
        }
      });
      this.completedUntilByAgent.forEach((until: number, key: string) => {
        if (until <= now) {
          this.completedUntilByAgent.delete(key);
        } else {
          const rem = until - now;
          if (nextRemain === 0 || rem < nextRemain) {
            nextRemain = rem;
          }
        }
      });
      this.errorUntilByAgent.forEach((until: number, key: string) => {
        if (until <= now) {
          this.errorUntilByAgent.delete(key);
        } else {
          const rem = until - now;
          if (nextRemain === 0 || rem < nextRemain) {
            nextRemain = rem;
          }
        }
      });
      onExpired();
      if (nextRemain > 0) {
        this.scheduleMoodExpiry(nextRemain + 60, onExpired);
      }
    }, waitMs);
  }

  inferStreamingPhaseFromEntry(entry: TranscriptEntry): string {
    for (let i = entry.toolCalls.length - 1; i >= 0; i--) {
      const tc = entry.toolCalls[i];
      if (tc.status === 'awaiting_approval') {
        return 'waiting';
      }
      if (tc.status === 'running') {
        const probe = (tc.name + ' ' + tc.summary).toLowerCase();
        if (probe.includes('search') || probe.includes('read') || probe.includes('fetch') ||
          probe.includes('web') || probe.includes('grep') || probe.includes('find') ||
          probe.includes('list') || probe.includes('browse') || probe.includes('inspect')) {
          return 'searching';
        }
        return 'working';
      }
    }
    if (entry.reasoningText.trim().length > 0 && entry.text.trim().length === 0) {
      return 'thinking';
    }
    if (entry.text.trim().length > 0) {
      return 'streaming';
    }
    return 'thinking';
  }

  entryNeedsUserAttention(entry: TranscriptEntry): boolean {
    if (entry.role === 'user') {
      return false;
    }
    for (let i = 0; i < entry.toolCalls.length; i++) {
      if (entry.toolCalls[i].status === 'awaiting_approval') {
        return true;
      }
    }
    const kind = entry.cardKind ?? '';
    if (kind === 'user-form' && !(entry.formResolution && entry.formResolution.length > 0)) {
      return true;
    }
    if (kind === 'secret-request' && !entry.secretProvided) {
      return true;
    }
    if (kind === 'credential-request' && !entry.credentialResolved) {
      return true;
    }
    if (kind === 'box-handoff' && !(entry.boxResolution && entry.boxResolution.length > 0)) {
      return true;
    }
    if (kind === 'widget' && entry.widgetOptions !== undefined && entry.widgetOptions.length > 0 &&
      !(entry.widgetRespondedValue && entry.widgetRespondedValue.length > 0) && !entry.widgetDismissed) {
      return true;
    }
    return false;
  }

  resolveAgentAvatarState(
    agentId: string,
    agents: Array<RokAgentSummary>,
    entries: Array<TranscriptEntry> | undefined,
    hasBackgroundTask: boolean,
    hasToken: boolean,
    transportState: TransportState
  ): string {
    if (agentId.length === 0) {
      return 'idle';
    }
    const now = Date.now();
    let agent: RokAgentSummary | null = null;
    for (let i = 0; i < agents.length; i++) {
      if (agents[i].id === agentId) {
        agent = agents[i];
        break;
      }
    }
    if (agent !== null && agent.awaitingApproval) {
      return 'waiting';
    }
    const errUntil = this.errorUntilByAgent.get(agentId) ?? 0;
    if (errUntil > now) {
      return 'error';
    }
    if (errUntil > 0) {
      this.errorUntilByAgent.delete(agentId);
    }

    const rawPhase = (this.activityByAgent.get(agentId) ?? '').trim().toLowerCase();
    if (rawPhase === 'failed' || rawPhase === 'error') {
      return 'error';
    }
    if (rawPhase === 'waiting' || rawPhase === 'blocked' || rawPhase === 'attention' ||
      rawPhase === 'alert' || rawPhase === 'needs-attention' || rawPhase === 'approval') {
      return 'waiting';
    }
    if (rawPhase.length > 0 && rawPhase !== 'idle') {
      return rawPhase;
    }

    if (entries !== undefined && entries.length > 0) {
      const minIdx = Math.max(0, entries.length - 4);
      for (let i = entries.length - 1; i >= minIdx; i--) {
        if (entries[i].role !== 'user' && entries[i].streaming) {
          return this.inferStreamingPhaseFromEntry(entries[i]);
        }
      }
    }

    if (agent !== null && agent.running) {
      return 'thinking';
    }

    if ((agent !== null && agent.backgroundRunning === true) || hasBackgroundTask) {
      return 'working';
    }

    if (entries !== undefined && entries.length > 0) {
      const lastEntry = entries[entries.length - 1];
      if (this.entryNeedsUserAttention(lastEntry)) {
        return 'waiting';
      }
    }

    const happyUntil = this.happyUntilByAgent.get(agentId) ?? 0;
    if (happyUntil > now) {
      return 'happy';
    }
    if (happyUntil > 0) {
      this.happyUntilByAgent.delete(agentId);
    }

    if (hasToken && (transportState === 'disconnected' || transportState === 'unauthorized')) {
      return 'sleeping';
    }
    if (transportState === 'connecting' || transportState === 'reconnecting') {
      return 'waking';
    }
    return 'idle';
  }

  buildLiveCapsuleSnapshot(
    agents: Array<RokAgentSummary>,
    activeAgentId: string,
    transcriptsByAgent: Map<string, Array<TranscriptEntry>>
  ): LiveCapsuleSnapshot | null {
    const now = Date.now();
    for (let i = 0; i < agents.length; i++) {
      const ag = agents[i];
      const pKind = ag.pendingActionKind ?? '';
      if (ag.awaitingApproval || pKind === 'handoff' || pKind === 'approval' || pKind === 'question') {
        if (pKind === 'handoff') {
          const reasonText = (ag.handoffReason ?? '').trim();
          return {
            agentId: ag.id,
            agentName: ag.name || 'RokBot',
            avatarColor: ag.avatarColor,
            avatarShape: ag.avatarShape,
            avatarDataUrl: ag.avatarDataUrl,
            avatarUrl: ag.avatarUrl,
            isGroup: ag.isGroup,
            mood: 'waiting',
            tag: RBL($r('app.string.screen_2')),
            detail: reasonText.length > 0 ? reasonText : RBL($r('app.string.tap_to_open_remote_screen')),
            progress: 86,
            accentHex: '#F59E0B'
          };
        }
        let toolLabel = '';
        const entries = transcriptsByAgent.get(ag.id) ?? [];
        for (let e = entries.length - 1; e >= 0; e--) {
          const tcs = entries[e].toolCalls;
          for (let t = tcs.length - 1; t >= 0; t--) {
            if (tcs[t].status === 'awaiting_approval') {
              toolLabel = tcs[t].summary || tcs[t].name;
              break;
            }
          }
          if (toolLabel.length > 0) {
            break;
          }
        }
        return {
          agentId: ag.id,
          agentName: ag.name || 'RokBot',
          avatarColor: ag.avatarColor,
          avatarShape: ag.avatarShape,
          avatarDataUrl: ag.avatarDataUrl,
          avatarUrl: ag.avatarUrl,
          isGroup: ag.isGroup,
          mood: 'waiting',
          tag: pKind === 'question' ? RBL($r('app.string.reply')) : RBL($r('app.string.approval')),
          detail: toolLabel.length > 0
            ? RBL($r('app.string.approve_x'), toolLabel)
            : (pKind === 'question' ? RBL($r('app.string.waiting_for_your_input')) : RBL($r('app.string.awaiting_action_approval'))),
          progress: 82,
          accentHex: '#F59E0B'
        };
      }
    }

    let runningTarget: RokAgentSummary | null = null;
    for (let i = 0; i < agents.length; i++) {
      const item = agents[i];
      const pendingStart = (this.pendingTurnUntilByAgent.get(item.id) ?? 0) > now;
      if (item.id === activeAgentId && (item.running || pendingStart)) {
        runningTarget = item;
        break;
      }
    }
    if (runningTarget === null) {
      for (let i = 0; i < agents.length; i++) {
        const item = agents[i];
        const pendingStart = (this.pendingTurnUntilByAgent.get(item.id) ?? 0) > now;
        if (item.running || pendingStart) {
          runningTarget = item;
          break;
        }
      }
    }
    if (runningTarget !== null) {
      const entries = transcriptsByAgent.get(runningTarget.id) ?? [];
      const rawPhase = (this.activityByAgent.get(runningTarget.id) ?? '').trim().toLowerCase();
      let mood = 'thinking';
      let tag = RBL($r('app.string.thinking_3'));
      let detail = RBL($r('app.string.thinking_and_planning'));
      let progress = 28;
      let accentHex = '#38BDF8';

      if (rawPhase === 'searching' || rawPhase === 'reading') {
        tag = RBL($r('app.string.searching_2'));
        detail = RBL($r('app.string.searching_context'));
        progress = 44;
      } else if (rawPhase === 'coding' || rawPhase === 'computing' || rawPhase === 'working' || rawPhase === 'executing') {
        mood = 'working';
        tag = RBL($r('app.string.working_2'));
        detail = RBL($r('app.string.running_tools_2'));
        progress = 60;
        accentHex = '#0EA5E9';
      }

      for (let e = entries.length - 1; e >= 0; e--) {
        const entry = entries[e];
        if (entry.role !== 'user' && entry.streaming) {
          let foundRunningTool = false;
          for (let t = entry.toolCalls.length - 1; t >= 0; t--) {
            const tc = entry.toolCalls[t];
            if (tc.status === 'awaiting_approval') {
              const tName = tc.summary || tc.name || '操作';
              mood = 'waiting';
              tag = RBL($r('app.string.approval'));
              detail = RBL($r('app.string.approve_x'), tName);
              progress = 82;
              accentHex = '#F59E0B';
              foundRunningTool = true;
              break;
            }
            if (tc.status === 'running') {
              const label = (tc.summary.length > 0 ? tc.summary : tc.name).trim();
              const shortLabel = label.length > 26 ? label.substring(0, 26) + '…' : (label || 'tool');
              const probe = (tc.name + ' ' + tc.summary).toLowerCase();
              if (probe.includes('search') || probe.includes('read') || probe.includes('fetch') ||
                probe.includes('web') || probe.includes('grep') || probe.includes('find') ||
                probe.includes('list') || probe.includes('browse')) {
                mood = 'thinking';
                tag = RBL($r('app.string.searching_3'));
                detail = RBL($r('app.string.search_x'), shortLabel);
                progress = 50;
                accentHex = '#38BDF8';
              } else {
                mood = 'working';
                tag = RBL($r('app.string.working_3'));
                detail = RBL($r('app.string.run_x'), shortLabel);
                progress = 66;
                accentHex = '#0EA5E9';
              }
              foundRunningTool = true;
              break;
            }
          }
          if (!foundRunningTool) {
            const cleanText = entry.text.trim().replace(/\s+/g, ' ');
            const cleanReason = entry.reasoningText.trim().replace(/\s+/g, ' ');
            if (cleanText.length > 0) {
              const snippet = cleanText.length > 30 ? cleanText.substring(0, 30) + '…' : cleanText;
              mood = 'working';
              tag = RBL($r('app.string.replying'));
              detail = snippet;
              progress = Math.min(92, 50 + Math.floor(cleanText.length / 10));
              accentHex = '#1677FF';
            } else if (cleanReason.length > 0) {
              const rSnippet = cleanReason.length > 28 ? cleanReason.substring(0, 28) + '…' : cleanReason;
              mood = 'thinking';
              tag = RBL($r('app.string.thinking_4'));
              detail = rSnippet;
              progress = 40;
              accentHex = '#38BDF8';
            }
          }
          break;
        }
      }

      return {
        agentId: runningTarget.id,
        agentName: runningTarget.name || 'RokBot',
        avatarColor: runningTarget.avatarColor,
        avatarShape: runningTarget.avatarShape,
        avatarDataUrl: runningTarget.avatarDataUrl,
        avatarUrl: runningTarget.avatarUrl,
        isGroup: runningTarget.isGroup,
        mood: mood,
        tag: tag,
        detail: detail,
        progress: progress,
        accentHex: accentHex
      };
    }

    let bgTarget: RokAgentSummary | null = null;
    for (let i = 0; i < agents.length; i++) {
      const item = agents[i];
      if (item.id === activeAgentId && item.backgroundRunning === true) {
        bgTarget = item;
        break;
      }
    }
    if (bgTarget === null) {
      for (let i = 0; i < agents.length; i++) {
        if (agents[i].backgroundRunning === true) {
          bgTarget = agents[i];
          break;
        }
      }
    }
    if (bgTarget !== null) {
      const subType = bgTarget.backgroundSubagentType ?? '';
      const bgDetail = subType === 'computerUse'
        ? RBL($r('app.string.background_screen_task_running'))
        : (subType === 'browserUse'
          ? RBL($r('app.string.background_browser_task_running'))
          : RBL($r('app.string.background_task_running_detail')));
      return {
        agentId: bgTarget.id,
        agentName: bgTarget.name || 'RokBot',
        avatarColor: bgTarget.avatarColor,
        avatarShape: bgTarget.avatarShape,
        avatarDataUrl: bgTarget.avatarDataUrl,
        avatarUrl: bgTarget.avatarUrl,
        isGroup: bgTarget.isGroup,
        mood: 'working',
        tag: RBL($r('app.string.background_badge')),
        detail: bgDetail,
        progress: 56,
        accentHex: '#0EA5E9'
      };
    }

    for (let i = 0; i < agents.length; i++) {
      const ag = agents[i];
      if ((this.errorUntilByAgent.get(ag.id) ?? 0) > now) {
        return {
          agentId: ag.id,
          agentName: ag.name || 'RokBot',
          avatarColor: ag.avatarColor,
          avatarShape: ag.avatarShape,
          avatarDataUrl: ag.avatarDataUrl,
          avatarUrl: ag.avatarUrl,
          isGroup: ag.isGroup,
          mood: 'error',
          tag: RBL($r('app.string.error')),
          detail: RBL($r('app.string.turn_failed_tap_to_inspect')),
          progress: 100,
          accentHex: '#EF4444'
        };
      }
    }

    for (let i = 0; i < agents.length; i++) {
      const ag = agents[i];
      if ((this.completedUntilByAgent.get(ag.id) ?? 0) > now) {
        const preview = ag.lastMessagePreview.trim().replace(/\s+/g, ' ');
        const shortPreview = preview.length > 28 ? preview.substring(0, 28) + '…' : (preview || '已完成回复');
        return {
          agentId: ag.id,
          agentName: ag.name || 'RokBot',
          avatarColor: ag.avatarColor,
          avatarShape: ag.avatarShape,
          avatarDataUrl: ag.avatarDataUrl,
          avatarUrl: ag.avatarUrl,
          isGroup: ag.isGroup,
          mood: 'happy',
          tag: RBL($r('app.string.done_2')),
          detail: shortPreview,
          progress: 100,
          accentHex: '#22C55E'
        };
      }
    }

    return null;
  }
}
