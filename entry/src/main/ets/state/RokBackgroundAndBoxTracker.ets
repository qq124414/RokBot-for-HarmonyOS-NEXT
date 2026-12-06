import {
  BackgroundTaskInfo,
  BoxHandoffLive,
  BoxHandoffView,
  derivePendingBackgroundTask,
  ForeverBoxStatus,
  IRokCoreServices,
  pendingBoxHandoff,
  RokAgentSummary,
  TranscriptEntry
} from '@rokbot/core';
import { RokUiStateV2 } from './RokUiStateV2';

export interface IRokBackgroundTrackerHost {
  getCore(): IRokCoreServices | null;
  hasAuthToken(): boolean;
  getAgents(): Array<RokAgentSummary>;
  getActiveAgentId(): string;
  getViewingChatAgentId(): string;
  getTranscriptEntries(agentId: string): Array<TranscriptEntry> | undefined;
  isTranscriptSynced(agentId: string): boolean;
  getBoxHandoffsMap(): Map<string, BoxHandoffView>;
  hasEndedBoxRequest(agentId: string, requestId: string): boolean;
  onSettleBoxHandoffConfirmed(agentId: string, requestId: string): void;
  onBackgroundTasksChanged(agentId: string, hadPrevTasks: boolean, hasTasksNow: boolean): void;
  refreshTranscript(agentId: string): Promise<void>;
  refreshAgents(): Promise<void>;
}

export class RokBackgroundAndBoxTracker {
  readonly liveBoxHandoffs: Map<string, BoxHandoffLive> = new Map<string, BoxHandoffLive>();
  readonly handBackTasks: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  readonly liveBackgroundTasksByAgent: Map<string, Array<BackgroundTaskInfo>> = new Map<string, Array<BackgroundTaskInfo>>();
  readonly foreverBoxByAgent: Map<string, ForeverBoxStatus> = new Map<string, ForeverBoxStatus>();

  private readonly boxProbeAtMs: Map<string, number> = new Map<string, number>();
  private readonly bgProbeAtMs: Map<string, number> = new Map<string, number>();
  private readonly postTurnProbeTimers: Map<string, Array<number>> = new Map<string, Array<number>>();
  private bgWatchdogTimer: number = -1;

  stopWatchdog(): void {
    if (this.bgWatchdogTimer !== -1) {
      clearTimeout(this.bgWatchdogTimer);
      this.bgWatchdogTimer = -1;
    }
  }

  syncBoxHandoffs(host: IRokBackgroundTrackerHost): void {
    const boxHandoffs = host.getBoxHandoffsMap();
    const agents = host.getAgents();
    const ids: Set<string> = new Set<string>();
    const agentsById: Map<string, RokAgentSummary> = new Map<string, RokAgentSummary>();
    for (let i = 0; i < agents.length; i++) {
      agentsById.set(agents[i].id, agents[i]);
      if (agents[i].pendingActionKind === 'handoff') {
        ids.add(agents[i].id);
      }
    }
    const activeId = host.getActiveAgentId();
    const viewingId = host.getViewingChatAgentId();
    if (activeId.length > 0) {
      ids.add(activeId);
    }
    if (viewingId.length > 0) {
      ids.add(viewingId);
    }
    boxHandoffs.forEach((_view: BoxHandoffView, id: string): void => { ids.add(id); });
    this.liveBoxHandoffs.forEach((_live: BoxHandoffLive, id: string): void => { ids.add(id); });
    this.handBackTasks.forEach((_task: Promise<void>, id: string): void => { ids.add(id); });
    ids.forEach((agentId: string): void => {
      const agent = agentsById.get(agentId) ?? null;
      const next = pendingBoxHandoff(
        agentId,
        host.getTranscriptEntries(agentId) ?? [],
        agent,
        this.liveBoxHandoffs.get(agentId) ?? null,
        (requestId: string): boolean => host.hasEndedBoxRequest(agentId, requestId)
      );
      const prev = boxHandoffs.get(agentId);
      if (next === null) {
        if (prev !== undefined) {
          boxHandoffs.delete(agentId);
        }
        if (agent !== null && agent.pendingActionKind === 'handoff') {
          this.probeBoxHandoff(host, agentId);
        }
        return;
      }
      next.returning = this.handBackTasks.has(agentId);
      if (prev === undefined || prev.requestId !== next.requestId || prev.instruction !== next.instruction ||
        prev.entryId !== next.entryId || prev.returning !== next.returning) {
        boxHandoffs.set(agentId, next);
      }
    });
  }

  probeBoxHandoff(host: IRokBackgroundTrackerHost, agentId: string): void {
    const core = host.getCore();
    if (core === null || (agentId !== host.getActiveAgentId() && agentId !== host.getViewingChatAgentId())) {
      return;
    }
    const now = Date.now();
    if (now - (this.boxProbeAtMs.get(agentId) ?? 0) < 10000) {
      return;
    }
    this.boxProbeAtMs.set(agentId, now);
    core.getForeverBoxViewer(agentId, false).then((status: ForeverBoxStatus): void => {
      this.ingestBoxStatus(host, agentId, status);
    }).catch((): void => {});
  }

  ingestBoxStatus(host: IRokBackgroundTrackerHost, agentId: string, status: ForeverBoxStatus): void {
    if (agentId.length === 0) {
      return;
    }
    this.foreverBoxByAgent.set(agentId, status);
    const requestId = status.handoffRequestId ?? '';
    if (requestId.length > 0) {
      const live: BoxHandoffLive = { requestId: requestId, instruction: status.handoffInstruction ?? '' };
      this.liveBoxHandoffs.set(agentId, live);
    } else {
      this.liveBoxHandoffs.delete(agentId);
    }
    this.syncBoxHandoffs(host);
  }

  handBackBox(host: IRokBackgroundTrackerHost, agentId: string): Promise<void> {
    const active = this.handBackTasks.get(agentId);
    if (active !== undefined) {
      return active;
    }
    const task = this.performHandBack(host, agentId);
    this.handBackTasks.set(agentId, task);
    this.syncBoxHandoffs(host);
    const finish = (): void => {
      if (this.handBackTasks.get(agentId) === task) {
        this.handBackTasks.delete(agentId);
        this.syncBoxHandoffs(host);
      }
    };
    task.then(finish, finish);
    return task;
  }

  private async performHandBack(host: IRokBackgroundTrackerHost, agentId: string): Promise<void> {
    const requestId = host.getBoxHandoffsMap().get(agentId)?.requestId ?? '';
    const core = host.getCore();
    if (core === null) {
      throw new Error('RokCoreServices not attached');
    }
    await core.completeBoxHandoff(agentId, requestId);
    this.liveBoxHandoffs.delete(agentId);
    host.onSettleBoxHandoffConfirmed(agentId, requestId);
    try {
      await core.ensureBotResumedAfterHandoff(agentId, requestId);
    } catch {}
    void host.refreshTranscript(agentId);
    void host.refreshAgents();
  }

  resolveAgentBackgroundState(
    host: IRokBackgroundTrackerHost,
    agentId: string,
    hostFlag: boolean = false
  ): BackgroundTaskInfo | null {
    if (agentId.length === 0) {
      return null;
    }
    const entries = host.getTranscriptEntries(agentId);
    const liveTasks = this.liveBackgroundTasksByAgent.get(agentId);
    if (liveTasks !== undefined && liveTasks.length > 0) {
      const primary = liveTasks[0];
      if (primary.subagentType.length > 0 && primary.title.length > 0) {
        return primary;
      }
      const hint = (entries !== undefined && entries.length > 0) ? derivePendingBackgroundTask(entries, 0) : null;
      const box = this.foreverBoxByAgent.get(agentId);
      const inferredSubType = primary.subagentType ||
        (hint !== null ? hint.subagentType : '') ||
        (box !== undefined && box.running && box.slot.length > 0 ? 'computerUse' : '');
      return {
        id: primary.id,
        kind: primary.kind,
        subagentType: inferredSubType,
        title: primary.title || (hint !== null ? hint.title : ''),
        startedAtMs: primary.startedAtMs
      };
    }
    if (entries !== undefined && entries.length > 0) {
      const fromTranscript = derivePendingBackgroundTask(entries, Date.now());
      if (fromTranscript !== null) {
        return fromTranscript;
      }
    }
    if (hostFlag) {
      return {
        id: 'host:' + agentId,
        kind: 'task',
        subagentType: '',
        title: '',
        startedAtMs: 0
      };
    }
    return null;
  }

  applyBackgroundStateToAgent(
    host: IRokBackgroundTrackerHost,
    target: RokAgentSummary,
    prev?: RokAgentSummary
  ): void {
    const pKind = target.pendingActionKind ?? '';
    if (target.awaitingApproval || pKind === 'handoff' || pKind === 'approval' || pKind === 'question') {
      target.backgroundRunning = false;
      target.backgroundTaskLabel = '';
      target.backgroundSubagentType = '';
      return;
    }
    const preserveHostFlag = target.backgroundRunning === true ||
      (prev?.backgroundRunning === true && !host.isTranscriptSynced(target.id));
    const bg = this.resolveAgentBackgroundState(host, target.id, preserveHostFlag);
    if (bg !== null) {
      target.backgroundRunning = true;
      target.backgroundTaskLabel = bg.title;
      target.backgroundSubagentType = bg.subagentType;
    } else {
      target.backgroundRunning = false;
      target.backgroundTaskLabel = '';
      target.backgroundSubagentType = '';
    }
  }

  schedulePostTurnBackgroundProbes(host: IRokBackgroundTrackerHost, agentId: string): void {
    if (agentId.length === 0) {
      return;
    }
    const prevTimers = this.postTurnProbeTimers.get(agentId);
    if (prevTimers !== undefined) {
      for (let i = 0; i < prevTimers.length; i++) {
        clearTimeout(prevTimers[i]);
      }
    }
    const delays: Array<number> = [5000, 14000];
    const timers: Array<number> = [];
    for (let i = 0; i < delays.length; i++) {
      const tid = setTimeout((): void => {
        if (RokUiStateV2.connect().appInForeground && host.getCore() !== null) {
          this.probeBackgroundTasksForAgent(host, agentId, true);
        }
      }, delays[i]);
      timers.push(tid);
    }
    this.postTurnProbeTimers.set(agentId, timers);
  }

  probeBackgroundTasksForAgent(host: IRokBackgroundTrackerHost, agentId: string, force: boolean = false): void {
    const core = host.getCore();
    if (core === null || agentId.length === 0 || !host.hasAuthToken()) {
      return;
    }
    const now = Date.now();
    if (!force && now - (this.bgProbeAtMs.get(agentId) ?? 0) < 5000) {
      return;
    }
    this.bgProbeAtMs.set(agentId, now);
    core.probeAgentBackgroundTasks(agentId).then((tasks: Array<BackgroundTaskInfo>): void => {
      const prevTasks = this.liveBackgroundTasksByAgent.get(agentId) ?? [];
      const prevSig = prevTasks.length > 0 ? (prevTasks[0].id + ':' + prevTasks[0].subagentType + ':' + String(prevTasks.length)) : '';
      const nextSig = tasks.length > 0 ? (tasks[0].id + ':' + tasks[0].subagentType + ':' + String(tasks.length)) : '';
      if (tasks.length > 0) {
        this.liveBackgroundTasksByAgent.set(agentId, tasks);
      } else {
        this.liveBackgroundTasksByAgent.delete(agentId);
      }
      if (nextSig !== prevSig) {
        host.onBackgroundTasksChanged(agentId, prevTasks.length > 0, tasks.length > 0);
      }
    }).catch((): void => {});
  }

  ensureBackgroundWatchdog(host: IRokBackgroundTrackerHost): void {
    const agents = host.getAgents();
    let anyBg = false;
    for (let i = 0; i < agents.length; i++) {
      if (agents[i].backgroundRunning === true) {
        anyBg = true;
        break;
      }
    }
    if (!anyBg || !RokUiStateV2.connect().appInForeground || host.getCore() === null || !host.hasAuthToken()) {
      this.stopWatchdog();
      return;
    }
    if (this.bgWatchdogTimer !== -1) {
      return;
    }
    this.bgWatchdogTimer = setTimeout((): void => {
      this.bgWatchdogTimer = -1;
      if (!RokUiStateV2.connect().appInForeground || host.getCore() === null) {
        return;
      }
      const curAgents = host.getAgents();
      const idsToRefresh: Array<string> = [];
      for (let i = 0; i < curAgents.length; i++) {
        if (curAgents[i].backgroundRunning === true) {
          idsToRefresh.push(curAgents[i].id);
        }
      }
      const activeId = host.getActiveAgentId();
      const viewingId = host.getViewingChatAgentId();
      for (let i = 0; i < idsToRefresh.length; i++) {
        const aid = idsToRefresh[i];
        this.probeBackgroundTasksForAgent(host, aid, true);
        if (aid === activeId || aid === viewingId || i === 0) {
          void host.refreshTranscript(aid);
        }
      }
      if (idsToRefresh.length > 0) {
        void host.refreshAgents();
        this.ensureBackgroundWatchdog(host);
      }
    }, 3600);
  }
}
