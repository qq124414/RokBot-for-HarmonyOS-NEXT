import { AppStorageV2 } from '@kit.ArkUI';
import {
  AgentRun,
  AgentRunStep,
  AgentTaskActiveProgress,
  AgentTaskProgressSnapshot,
  AgentTaskStepItem,
  AgentTaskWorkerItem,
  computeRunCapsuleSummary,
  computeTaskCapsuleSummary,
  filterCurrentAgentTasks,
  filterVisibleTaskWorkers,
  IRokCoreServices,
  runTodoSteps,
  stripToolCallSummarySuffix,
  TaskCapsuleSummary,
  TaskOverviewBotItem
} from '@rokbot/core';

const EMPTY_CAPSULE: TaskCapsuleSummary = {
  visible: false,
  ratioText: '',
  headline: '',
  phase: 'idle',
  openCount: 0,
  doneCount: 0,
  totalCount: 0,
  blockedCount: 0,
  runningWorkerCount: 0
};

const POLL_SHEET_ACTIVE_MS: number = 1200;
// A tap within this window after opening the task drawer is treated as part of the same multi-tap.
const DRAWER_REOPEN_GUARD_MS: number = 600;
// Mask touches / slide-downs this soon after the drawer starts appearing come from the same multi-tap.
const DRAWER_DISMISS_GUARD_MS: number = 680;
const POLL_LIST_ACTIVE_MS: number = 2200;
const POLL_SHEET_IDLE_MS: number = 5000;
const POLL_LIST_IDLE_MS: number = 15000;
const RECENT_DONE_HOLD_MS: number = 90000;
// How long a run that just ended stays in the capsule (design 8.3), timed on this device's clock.
const RUN_DONE_HOLD_MS: number = 6000;
const RUN_UNFINISHED_HOLD_MS: number = 30000;

export interface GlobalTaskProgressState {
  hasActiveTask: boolean;
  hasRunningTask: boolean;
  hasBlockedTask: boolean;
  hasStalledWorker: boolean;
  runningBotCount: number;
  openTaskCount: number;
  doneTaskCount: number;
  totalTaskCount: number;
  blockedTaskCount: number;
  runningWorkerCount: number;
  activeBadgeCount: number;
  preferredAgentId: string;
  activeAgentIds: Array<string>;
  headline: string;
}

interface LiveSyncOwnerEntry {
  core: IRokCoreServices | null;
  focusAgentId: string;
}

@ObservedV2
export class RokTaskAndProactiveStore {
  @Trace overviewItems: Array<TaskOverviewBotItem> = [];
  @Trace snapshotRev: number = 0;
  @Trace taskDrawerOpen: boolean = false;
  @Trace scopedTasksAgentId: string = '';
  @Trace scopedProactiveAgentId: string = '';

  private drawerOpenSeq: number = 0;
  private drawerAppearedSeq: number = 0;
  private drawerClosingSeqs: Array<number> = [];
  private drawerOpenedAtMs: number = 0;

  readonly snapshotsByAgent: Map<string, AgentTaskProgressSnapshot> = new Map<string, AgentTaskProgressSnapshot>();
  private readonly planStepsByAgent: Map<string, Array<AgentTaskStepItem>> = new Map<string, Array<AgentTaskStepItem>>();
  private readonly planCompletedAtByAgent: Map<string, number> = new Map<string, number>();
  private readonly inFlightAgents: Set<string> = new Set<string>();
  // Runs seen while still open, and when this device first saw each of them ended.
  private readonly openRunIds: Set<string> = new Set<string>();
  private readonly runEndSeenAt: Map<string, number> = new Map<string, number>();
  private readonly recentRunsByAgent: Map<string, Array<AgentRun>> = new Map<string, Array<AgentRun>>();
  private inFlightOverview: boolean = false;
  private readonly liveSyncOwners: Map<string, LiveSyncOwnerEntry> = new Map<string, LiveSyncOwnerEntry>();
  private pollTimerId: number = -1;

  static connect(): RokTaskAndProactiveStore {
    return AppStorageV2.connect(
      RokTaskAndProactiveStore,
      'RokTaskAndProactiveStore',
      (): RokTaskAndProactiveStore => new RokTaskAndProactiveStore()
    )!;
  }

  resetAll(): void {
    this.clearPollTimer();
    this.liveSyncOwners.clear();
    this.snapshotsByAgent.clear();
    this.planStepsByAgent.clear();
    this.planCompletedAtByAgent.clear();
    this.overviewItems = [];
    this.taskDrawerOpen = false;
    this.scopedTasksAgentId = '';
    this.scopedProactiveAgentId = '';
    this.snapshotRev += 1;
  }

  openDrawerForAgent(agentId: string = ''): boolean {
    const now = Date.now();
    // Rapid repeated taps (or a tap landing while the drawer is still animating in) must not re-trigger:
    // only the first tap opens the drawer.
    if (this.taskDrawerOpen || now - this.drawerOpenedAtMs < DRAWER_REOPEN_GUARD_MS) {
      return false;
    }
    const target = agentId.trim().length > 0 ? agentId.trim() : this.getGlobalTaskState().preferredAgentId;
    this.drawerOpenSeq += 1;
    this.drawerOpenedAtMs = now;
    this.scopedTasksAgentId = target;
    this.taskDrawerOpen = true;
    return true;
  }

  openDrawerOverview(): boolean {
    return this.openDrawerForAgent('');
  }

  closeDrawer(): void {
    this.taskDrawerOpen = false;
  }

  onDrawerWillAppear(): void {
    this.drawerAppearedSeq = this.drawerOpenSeq;
    this.drawerOpenedAtMs = Date.now();
  }

  handleDrawerWillDismiss(dismissAction: DismissSheetAction): void {
    // Extra taps from a rapid multi-tap land on the mask while the drawer is still rising: ignore them.
    if ((dismissAction.reason === DismissReason.TOUCH_OUTSIDE ||
      dismissAction.reason === DismissReason.SLIDE_DOWN) &&
      Date.now() - this.drawerOpenedAtMs < DRAWER_DISMISS_GUARD_MS) {
      return;
    }
    this.taskDrawerOpen = false;
    dismissAction.dismiss();
  }

  onDrawerWillDisappear(): void {
    this.drawerClosingSeqs.push(this.drawerAppearedSeq);
    if (this.drawerClosingSeqs.length > 8) {
      this.drawerClosingSeqs.shift();
    }
  }

  onDrawerDisappear(): void {
    const closingSeq = this.drawerClosingSeqs.length > 0
      ? (this.drawerClosingSeqs.shift() as number)
      : this.drawerAppearedSeq;
    // ArkUI reports onDisappear only after the ~600ms exit animation; a late callback from an older drawer
    // must not close one that was reopened during that window.
    if (closingSeq !== this.drawerOpenSeq) {
      return;
    }
    this.taskDrawerOpen = false;
  }

  getSnapshot(agentId: string): AgentTaskProgressSnapshot | null {
    const _rev = this.snapshotRev;
    if (agentId.length === 0) {
      return null;
    }
    return this.snapshotsByAgent.get(agentId) ?? null;
  }

  getDisplayPlanSteps(agentId: string): Array<AgentTaskStepItem> {
    const _rev = this.snapshotRev;
    if (agentId.length === 0) {
      return [];
    }
    const snap = this.snapshotsByAgent.get(agentId) ?? null;
    if (snap !== null && snap.run !== undefined) {
      // Host with runs: the batch's tracked tasks with finished ones checked off; once all are closed
      // they stay until the run's end window (same as the capsule) has passed.
      const list = snap.runTasks ?? snap.tasks;
      const run = snap.run;
      const open = list.some((t: AgentTaskStepItem): boolean => t.status !== 'done' && t.status !== 'canceled');
      return open || (run !== null && (run.state !== 'ended' || this.isRunEndShown(run))) ? list : [];
    }
    if (snap !== null && snap.planTasks !== undefined && snap.planTasks.length > 0) {
      return snap.planTasks;
    }
    const remembered = this.planStepsByAgent.get(agentId);
    if (remembered !== undefined && remembered.length > 0) {
      const doneAt = this.planCompletedAtByAgent.get(agentId) ?? 0;
      if (doneAt > 0 && (Date.now() - doneAt) > RECENT_DONE_HOLD_MS) {
        this.planStepsByAgent.delete(agentId);
        this.planCompletedAtByAgent.delete(agentId);
        return snap !== null ? filterCurrentAgentTasks(snap, Date.now()) : [];
      }
      return remembered;
    }
    return snap !== null ? filterCurrentAgentTasks(snap, Date.now()) : [];
  }

  clearRememberedPlan(agentId: string): void {
    if (agentId.length === 0) {
      return;
    }
    this.planStepsByAgent.delete(agentId);
    this.planCompletedAtByAgent.delete(agentId);
    this.snapshotRev += 1;
  }

  /** The Host's current or latest run for this Bot; null on older Hosts or before the first run. */
  runForAgent(agentId: string): AgentRun | null {
    const _rev = this.snapshotRev;
    const snap = this.snapshotsByAgent.get(agentId);
    return snap !== undefined && snap.run !== undefined ? snap.run : null;
  }

  /**
   * The run's to-do (plan, else the batch's tracked tasks) for the capsule, the Live View and the
   * drawer's summary. Like the task list, an all-finished to-do is gone once the run's end window passed.
   */
  runTodoForAgent(agentId: string): Array<AgentRunStep> {
    const _rev = this.snapshotRev;
    const snap = this.snapshotsByAgent.get(agentId) ?? null;
    const steps = runTodoSteps(snap);
    const run = snap?.run ?? null;
    const open = steps.some((s: AgentRunStep): boolean => s.status !== 'completed');
    return open || run === null || run.state !== 'ended' || this.isRunEndShown(run) ? steps : [];
  }

  /** True when the Host reports runs (snapshot carries the `run` key). */
  hostHasRuns(agentId: string): boolean {
    const _rev = this.snapshotRev;
    const snap = this.snapshotsByAgent.get(agentId);
    return snap !== undefined && snap.run !== undefined;
  }

  recentRuns(agentId: string): Array<AgentRun> {
    const _rev = this.snapshotRev;
    return this.recentRunsByAgent.get(agentId) ?? [];
  }

  async refreshRunHistory(core: IRokCoreServices | null, agentId: string): Promise<void> {
    if (core === null || agentId.length === 0) {
      return;
    }
    try {
      const snap = await core.getAgentTaskProgress(agentId, true);
      this.ingestSnapshot(agentId, snap);
    } catch {
      // Keep the last history on transient errors.
    }
  }

  private isRunEndShown(run: AgentRun): boolean {
    const seenAt = this.runEndSeenAt.get(run.runId);
    if (seenAt === undefined) {
      return false;
    }
    const hold = run.outcome === 'completed' ? RUN_DONE_HOLD_MS : RUN_UNFINISHED_HOLD_MS;
    return Date.now() - seenAt <= hold;
  }

  private trackRun(agentId: string, snapshot: AgentTaskProgressSnapshot | null): void {
    if (snapshot === null) {
      return;
    }
    if (snapshot.recentRuns !== undefined) {
      this.recentRunsByAgent.set(agentId, snapshot.recentRuns);
    }
    const run = snapshot.run ?? null;
    if (run === null) {
      return;
    }
    if (run.state !== 'ended') {
      this.openRunIds.add(run.runId);
      return;
    }
    if (!this.openRunIds.has(run.runId)) {
      return;
    }
    // Seen open, now ended: show the ending briefly and put it on top of the loaded history.
    this.openRunIds.delete(run.runId);
    this.runEndSeenAt.set(run.runId, Date.now());
    const history = this.recentRunsByAgent.get(agentId);
    if (history !== undefined && (history.length === 0 || history[0].runId !== run.runId)) {
      this.recentRunsByAgent.set(agentId, [run].concat(history));
    }
    const hold = run.outcome === 'completed' ? RUN_DONE_HOLD_MS : RUN_UNFINISHED_HOLD_MS;
    setTimeout(() => {
      this.runEndSeenAt.delete(run.runId);
      this.snapshotRev += 1;
    }, hold + 60);
  }

  private reconcilePlanMemory(agentId: string, snapshot: AgentTaskProgressSnapshot | null): void {
    if (snapshot !== null && snapshot.run !== undefined) {
      // Host with runs: no client-side plan memory.
      this.planStepsByAgent.delete(agentId);
      this.planCompletedAtByAgent.delete(agentId);
      return;
    }
    if (snapshot === null) {
      this.planStepsByAgent.delete(agentId);
      this.planCompletedAtByAgent.delete(agentId);
      return;
    }
    if (snapshot.planTasks !== undefined && snapshot.planTasks.length > 0) {
      this.planStepsByAgent.set(agentId, snapshot.planTasks.slice());
      const allDone = snapshot.planTasks.every((t: AgentTaskStepItem): boolean => t.status === 'done');
      if (allDone) {
        if (!this.planCompletedAtByAgent.has(agentId)) {
          this.planCompletedAtByAgent.set(agentId, Date.now());
        }
      } else {
        this.planCompletedAtByAgent.delete(agentId);
      }
      return;
    }
    const openNow = filterCurrentAgentTasks(snapshot, Date.now());
    const openMap: Map<string, AgentTaskStepItem> = new Map<string, AgentTaskStepItem>();
    for (let i = 0; i < openNow.length; i++) {
      openMap.set(openNow[i].key, openNow[i]);
    }
    const prev = this.planStepsByAgent.get(agentId) ?? [];
    if (openNow.length > 0) {
      this.planCompletedAtByAgent.delete(agentId);
      const merged: Array<AgentTaskStepItem> = [];
      const seenKeys: Set<string> = new Set<string>();
      const prevHadOverlap = prev.some((p: AgentTaskStepItem): boolean => openMap.has(p.key));
      if (prevHadOverlap) {
        for (let i = 0; i < prev.length; i++) {
          const oldStep = prev[i];
          const live = openMap.get(oldStep.key);
          if (live !== undefined) {
            merged.push(live);
          } else if (oldStep.status === 'done' || (snapshot.activeProgress !== null && snapshot.activeProgress.done > 0)) {
            const doneStep: AgentTaskStepItem = {
              key: oldStep.key,
              title: oldStep.title,
              status: 'done',
              notes: oldStep.notes,
              updatedAtMs: Date.now()
            };
            merged.push(doneStep);
          }
          seenKeys.add(oldStep.key);
        }
      }
      for (let i = 0; i < openNow.length; i++) {
        if (!seenKeys.has(openNow[i].key)) {
          merged.push(openNow[i]);
          seenKeys.add(openNow[i].key);
        }
      }
      this.planStepsByAgent.set(agentId, merged);
    } else if (prev.length > 0) {
      // All open tasks just cleared on Host — mark remembered steps done and hold briefly so user sees completion.
      const finished: Array<AgentTaskStepItem> = [];
      for (let i = 0; i < prev.length; i++) {
        const s = prev[i];
        const doneStep: AgentTaskStepItem = {
          key: s.key,
          title: s.title,
          status: 'done',
          notes: s.notes,
          updatedAtMs: s.status === 'done' ? s.updatedAtMs : Date.now()
        };
        finished.push(doneStep);
      }
      this.planStepsByAgent.set(agentId, finished);
      if (!this.planCompletedAtByAgent.has(agentId)) {
        this.planCompletedAtByAgent.set(agentId, Date.now());
      }
    }
  }

  capsuleForAgent(agentId: string, capsuleSettingEnabled: boolean, isZh: boolean = true): TaskCapsuleSummary {
    const _rev = this.snapshotRev;
    if (!capsuleSettingEnabled || agentId.length === 0 || this.taskDrawerOpen) {
      return EMPTY_CAPSULE;
    }
    const snap = this.snapshotsByAgent.get(agentId) ?? null;
    if (snap === null) {
      return EMPTY_CAPSULE;
    }
    if (snap.run !== undefined) {
      return computeRunCapsuleSummary(snap, snap.run !== null && this.isRunEndShown(snap.run), isZh);
    }
    return computeTaskCapsuleSummary(snap, Date.now(), isZh);
  }

  private buildOverviewFromSnapshot(
    snapshot: AgentTaskProgressSnapshot,
    prior: TaskOverviewBotItem | null
  ): TaskOverviewBotItem {
    const current = filterCurrentAgentTasks(snapshot, Date.now());
    const visibleRunning = filterVisibleTaskWorkers(snapshot.workers)
      .filter((w: AgentTaskWorkerItem): boolean => w.status === 'running').length;
    const anyRunning = snapshot.isRunning ||
      snapshot.workers.some((w: AgentTaskWorkerItem): boolean => w.status === 'running');
    const openCount = current.length;
    const blockedFromTasks = current.filter((t: AgentTaskStepItem): boolean => t.status === 'for_review').length;
    const progress = snapshot.activeProgress;
    const blockedCount = progress !== null ? Math.max(blockedFromTasks, progress.blocked) : blockedFromTasks;
    const runningWorkers = progress !== null ? Math.max(visibleRunning, progress.runningWorkers) : visibleRunning;
    const item: TaskOverviewBotItem = {
      agentId: snapshot.agentId,
      name: snapshot.name.length > 0 ? snapshot.name : (prior !== null ? prior.name : snapshot.agentId),
      isRunning: anyRunning,
      isGroup: prior !== null ? prior.isGroup : false,
      openTaskCount: openCount,
      blockedTaskCount: blockedCount,
      runningWorkerCount: runningWorkers,
      activeProgress: progress
    };
    return item;
  }

  private syncOverviewEntry(agentId: string, snapshot: AgentTaskProgressSnapshot | null): void {
    if (agentId.length === 0) {
      return;
    }
    let foundIdx = -1;
    for (let i = 0; i < this.overviewItems.length; i++) {
      if (this.overviewItems[i].agentId === agentId) {
        foundIdx = i;
        break;
      }
    }
    if (snapshot === null) {
      if (foundIdx >= 0) {
        const next: Array<TaskOverviewBotItem> = [];
        for (let i = 0; i < this.overviewItems.length; i++) {
          if (i !== foundIdx) {
            next.push(this.overviewItems[i]);
          }
        }
        this.overviewItems = next;
      }
      return;
    }
    const prior = foundIdx >= 0 ? this.overviewItems[foundIdx] : null;
    const updated = this.buildOverviewFromSnapshot(snapshot, prior);
    if (foundIdx >= 0) {
      const next: Array<TaskOverviewBotItem> = this.overviewItems.slice();
      next[foundIdx] = updated;
      this.overviewItems = next;
    } else if (
      updated.isRunning ||
      updated.openTaskCount > 0 ||
      updated.blockedTaskCount > 0 ||
      updated.runningWorkerCount > 0
    ) {
      const next: Array<TaskOverviewBotItem> = this.overviewItems.slice();
      next.push(updated);
      this.overviewItems = next;
    }
  }

  private snapshotHasStalledWorker(agentId: string, progress: AgentTaskActiveProgress | null): boolean {
    if (progress !== null && progress.phase === 'stalled') {
      return true;
    }
    const snap = this.snapshotsByAgent.get(agentId);
    if (snap === undefined) {
      return false;
    }
    const visible = filterVisibleTaskWorkers(snap.workers);
    for (let i = 0; i < visible.length; i++) {
      if (visible[i].status === 'running' && visible[i].stalled) {
        return true;
      }
    }
    return false;
  }

  getGlobalTaskState(isZh: boolean = true): GlobalTaskProgressState {
    const _rev = this.snapshotRev;
    const merged: Array<TaskOverviewBotItem> = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < this.overviewItems.length; i++) {
      const item = this.overviewItems[i];
      if (item.agentId.length === 0 || seen.has(item.agentId)) {
        continue;
      }
      seen.add(item.agentId);
      merged.push(item);
    }
    this.snapshotsByAgent.forEach((snap: AgentTaskProgressSnapshot, id: string) => {
      if (id.length > 0 && !seen.has(id)) {
        seen.add(id);
        merged.push(this.buildOverviewFromSnapshot(snap, null));
      }
    });

    let runningBotCount = 0;
    let openTaskCount = 0;
    let doneTaskCount = 0;
    let totalTaskCount = 0;
    let blockedTaskCount = 0;
    let runningWorkerCount = 0;
    let hasStalledWorker = false;
    let blockedAgentId = '';
    let blockedHeadline = '';
    let runningAgentId = '';
    let runningHeadline = '';
    let openAgentId = '';
    let openHeadline = '';
    const blockedAgentIds: Array<string> = [];
    const runningAgentIds: Array<string> = [];
    const openAgentIds: Array<string> = [];

    for (let i = 0; i < merged.length; i++) {
      const item = merged[i];
      const phase = item.activeProgress !== null ? item.activeProgress.phase : '';
      const stalled = this.snapshotHasStalledWorker(item.agentId, item.activeProgress);
      if (stalled) {
        hasStalledWorker = true;
      }
      const isBotRunning = item.isRunning || item.runningWorkerCount > 0 || phase === 'working';
      const isBotBlocked = item.blockedTaskCount > 0 || phase === 'blocked' || stalled;
      const isBotOpen = item.openTaskCount > 0;
      const isBotActive = isBotRunning || isBotBlocked || isBotOpen;
      if (isBotRunning) {
        runningBotCount += 1;
      }
      openTaskCount += Math.max(0, item.openTaskCount);
      blockedTaskCount += Math.max(0, item.blockedTaskCount);
      runningWorkerCount += Math.max(0, item.runningWorkerCount);

      if (isBotActive) {
        if (item.activeProgress !== null && item.activeProgress.total > 0) {
          const itemDone = Math.max(0, item.activeProgress.done);
          const itemTotal = Math.max(itemDone, item.activeProgress.total);
          doneTaskCount += itemDone;
          totalTaskCount += itemTotal;
        } else if (item.openTaskCount > 0) {
          totalTaskCount += item.openTaskCount;
        }
        if (isBotBlocked) {
          blockedAgentIds.push(item.agentId);
        } else if (isBotRunning) {
          runningAgentIds.push(item.agentId);
        } else {
          openAgentIds.push(item.agentId);
        }
      }

      const rawSummary = item.activeProgress !== null ? item.activeProgress.summary : '';
      const cleanSummary = rawSummary.length > 0 ? stripToolCallSummarySuffix(rawSummary, isZh) : '';

      if (isBotBlocked && blockedAgentId.length === 0) {
        blockedAgentId = item.agentId;
        blockedHeadline = cleanSummary;
      }
      if (isBotRunning && runningAgentId.length === 0) {
        runningAgentId = item.agentId;
        runningHeadline = cleanSummary;
      }
      if (item.openTaskCount > 0 && openAgentId.length === 0) {
        openAgentId = item.agentId;
        openHeadline = cleanSummary;
      }
    }

    const activeAgentIds: Array<string> = blockedAgentIds.concat(runningAgentIds, openAgentIds);
    const clampedDone = Math.min(doneTaskCount, totalTaskCount);
    const hasRunningTask = runningBotCount > 0 || runningWorkerCount > 0;
    const hasBlockedTask = blockedTaskCount > 0 || blockedAgentId.length > 0;
    const hasActiveTask = hasRunningTask || hasBlockedTask || hasStalledWorker || openTaskCount > 0;
    const activeBadgeCount = openTaskCount > 0
      ? openTaskCount
      : (runningWorkerCount > 0 ? runningWorkerCount : runningBotCount);

    let preferredAgentId = '';
    let headline = '';
    if (blockedAgentId.length > 0) {
      preferredAgentId = blockedAgentId;
      headline = blockedHeadline;
    } else if (runningAgentId.length > 0) {
      preferredAgentId = runningAgentId;
      headline = runningHeadline;
    } else if (openAgentId.length > 0) {
      preferredAgentId = openAgentId;
      headline = openHeadline;
    } else if (merged.length > 0) {
      preferredAgentId = merged[0].agentId;
    }

    const state: GlobalTaskProgressState = {
      hasActiveTask: hasActiveTask,
      hasRunningTask: hasRunningTask,
      hasBlockedTask: hasBlockedTask,
      hasStalledWorker: hasStalledWorker,
      runningBotCount: runningBotCount,
      openTaskCount: openTaskCount,
      doneTaskCount: clampedDone,
      totalTaskCount: totalTaskCount,
      blockedTaskCount: blockedTaskCount,
      runningWorkerCount: runningWorkerCount,
      activeBadgeCount: activeBadgeCount,
      preferredAgentId: preferredAgentId,
      activeAgentIds: activeAgentIds,
      headline: headline
    };
    return state;
  }

  isBotTaskActive(agentId: string): boolean {
    const _rev = this.snapshotRev;
    if (agentId.length === 0) {
      return false;
    }
    for (let i = 0; i < this.overviewItems.length; i++) {
      const item = this.overviewItems[i];
      if (item.agentId === agentId) {
        return item.isRunning || item.openTaskCount > 0 || item.blockedTaskCount > 0 || item.runningWorkerCount > 0;
      }
    }
    const snap = this.snapshotsByAgent.get(agentId);
    if (snap === undefined) {
      return false;
    }
    return snap.isRunning ||
      filterCurrentAgentTasks(snap, Date.now()).length > 0 ||
      filterVisibleTaskWorkers(snap.workers).some((w: AgentTaskWorkerItem): boolean => w.status === 'running');
  }

  botActiveTaskCount(agentId: string): number {
    const _rev = this.snapshotRev;
    if (agentId.length === 0) {
      return 0;
    }
    for (let i = 0; i < this.overviewItems.length; i++) {
      const item = this.overviewItems[i];
      if (item.agentId === agentId) {
        return Math.max(0, item.openTaskCount) + Math.max(0, item.runningWorkerCount);
      }
    }
    const snap = this.snapshotsByAgent.get(agentId);
    if (snap === undefined) {
      return 0;
    }
    const openCount = filterCurrentAgentTasks(snap, Date.now()).length;
    const workerCount = filterVisibleTaskWorkers(snap.workers)
      .filter((w: AgentTaskWorkerItem): boolean => w.status === 'running').length;
    return openCount + workerCount;
  }

  setLiveSyncOwner(
    ownerKey: string,
    active: boolean,
    core: IRokCoreServices | null,
    focusAgentId: string = ''
  ): void {
    if (ownerKey.length === 0) {
      return;
    }
    if (!active) {
      this.liveSyncOwners.delete(ownerKey);
      if (this.liveSyncOwners.size === 0) {
        this.clearPollTimer();
      }
      return;
    }
    const entry: LiveSyncOwnerEntry = {
      core: core,
      focusAgentId: focusAgentId.trim()
    };
    const isNew = !this.liveSyncOwners.has(ownerKey);
    this.liveSyncOwners.set(ownerKey, entry);
    if (isNew && core !== null) {
      void this.refreshOverview(core);
      if (entry.focusAgentId.length > 0) {
        void this.refreshAgentTasks(core, entry.focusAgentId);
      }
    }
    this.scheduleNextPoll();
  }

  private clearPollTimer(): void {
    if (this.pollTimerId >= 0) {
      clearTimeout(this.pollTimerId);
      this.pollTimerId = -1;
    }
  }

  private scheduleNextPoll(): void {
    this.clearPollTimer();
    if (this.liveSyncOwners.size === 0) {
      return;
    }
    const hasSheetOwner = this.liveSyncOwners.has('sheet') || this.taskDrawerOpen;
    const globalState = this.getGlobalTaskState();
    const delayMs = hasSheetOwner
      ? (globalState.hasActiveTask ? POLL_SHEET_ACTIVE_MS : POLL_SHEET_IDLE_MS)
      : (globalState.hasActiveTask ? POLL_LIST_ACTIVE_MS : POLL_LIST_IDLE_MS);

    this.pollTimerId = setTimeout(() => {
      this.pollTimerId = -1;
      void this.runLiveSyncTick();
    }, delayMs);
  }

  private async runLiveSyncTick(): Promise<void> {
    if (this.liveSyncOwners.size === 0) {
      return;
    }
    let primaryCore: IRokCoreServices | null = null;
    const focusIds: Set<string> = new Set<string>();
    this.liveSyncOwners.forEach((entry: LiveSyncOwnerEntry) => {
      if (primaryCore === null && entry.core !== null) {
        primaryCore = entry.core;
      }
      if (entry.focusAgentId.length > 0) {
        focusIds.add(entry.focusAgentId);
      }
    });
    if (primaryCore !== null) {
      await this.refreshOverview(primaryCore);
      focusIds.forEach((aid: string) => {
        void this.refreshAgentTasks(primaryCore, aid);
      });
    }
    this.scheduleNextPoll();
  }

  ingestSnapshot(agentId: string, snapshot: AgentTaskProgressSnapshot | null): void {
    if (agentId.length === 0) {
      return;
    }
    if (snapshot !== null) {
      this.snapshotsByAgent.set(agentId, snapshot);
    } else {
      this.snapshotsByAgent.delete(agentId);
    }
    this.trackRun(agentId, snapshot);
    this.reconcilePlanMemory(agentId, snapshot);
    this.syncOverviewEntry(agentId, snapshot);
    this.snapshotRev += 1;
  }

  async refreshOverview(core: IRokCoreServices | null): Promise<void> {
    if (core === null || this.inFlightOverview) {
      return;
    }
    this.inFlightOverview = true;
    try {
      const items = await core.getTasksOverview();
      this.overviewItems = items;
      this.snapshotRev += 1;
    } catch {
      // Ignore transient errors
    } finally {
      this.inFlightOverview = false;
    }
  }

  async refreshAgentTasks(core: IRokCoreServices | null, agentId: string): Promise<AgentTaskProgressSnapshot | null> {
    if (core === null || agentId.length === 0) {
      return null;
    }
    if (this.inFlightAgents.has(agentId)) {
      return this.snapshotsByAgent.get(agentId) ?? null;
    }
    this.inFlightAgents.add(agentId);
    try {
      const snap = await core.getAgentTaskProgress(agentId);
      this.ingestSnapshot(agentId, snap);
      return snap;
    } catch {
      return this.snapshotsByAgent.get(agentId) ?? null;
    } finally {
      this.inFlightAgents.delete(agentId);
    }
  }

  onTurnStoppedCleanup(core: IRokCoreServices | null, agentId: string): void {
    if (agentId.length === 0) {
      return;
    }
    const prev = this.snapshotsByAgent.get(agentId);
    if (prev !== undefined) {
      const cleaned: AgentTaskProgressSnapshot = {
        agentId: prev.agentId,
        name: prev.name,
        isRunning: false,
        activeProgress: prev.activeProgress,
        tasks: prev.tasks,
        workers: prev.workers,
        activity: prev.activity
      };
      if (prev.run !== undefined) {
        cleaned.run = prev.run;
      }
      this.ingestSnapshot(agentId, cleaned);
    }
    if (core !== null) {
      setTimeout(() => {
        void this.refreshAgentTasks(core, agentId);
        void this.refreshOverview(core);
      }, 240);
    }
  }
}
