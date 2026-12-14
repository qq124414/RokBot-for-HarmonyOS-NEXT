import {
  SubHeaderV2,
  SubHeaderV2OperationItem,
  SubHeaderV2OperationType,
  SubHeaderV2Title,
  SymbolGlyphModifier
} from '@kit.ArkUI';
import {
  AgentAutomationItem,
  AgentRun,
  AgentRunStep,
  AgentTaskProgressSnapshot,
  AgentTaskStepItem,
  AgentTaskWorkerItem,
  extractToolActivityLabels,
  filterVisibleTaskWorkers,
  humanizeWorkerKind,
  humanizeWorkerTitle,
  runDisplayTitle,
  runStepsDone,
  stripInlineMarkdown,
  stripToolCallSummarySuffix,
  TaskOverviewBotItem
} from '@rokbot/core';
import { automationNextRunMs } from '../automations/AutomationScheduleHelper';
import { RokBotAvatar } from '../../components/common/RokBotComponents';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokAppStore } from '../../state/RokAppStore';
import { RokTaskAndProactiveStore } from '../../state/RokTaskAndProactiveStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';

function formatElapsedDuration(ms: number, isZh: boolean): string {
  const sec = Math.max(0, Math.round(ms / 1000));
  if (sec < 60) {
    return isZh ? (String(sec) + '秒') : (String(sec) + 's');
  }
  const min = Math.floor(sec / 60);
  const remSec = sec % 60;
  if (min < 60) {
    if (isZh) {
      return String(min) + '分' + (remSec > 0 ? (String(remSec) + '秒') : '');
    }
    return String(min) + 'm ' + String(remSec) + 's';
  }
  const hr = Math.floor(min / 60);
  const remMin = min % 60;
  return isZh ? (String(hr) + '小时' + String(remMin) + '分') : (String(hr) + 'h ' + String(remMin) + 'm');
}

function localizeTaskStepStatus(status: string): string {
  if (status === 'queued') {
    return RBL($r('app.string.b1_status_queued'));
  }
  if (status === 'in_progress') {
    return RBL($r('app.string.b1_status_in_progress'));
  }
  if (status === 'for_review') {
    return RBL($r('app.string.b1_status_for_review'));
  }
  if (status === 'done') {
    return RBL($r('app.string.b1_status_done'));
  }
  if (status === 'canceled') {
    return RBL($r('app.string.b1_status_canceled'));
  }
  return status;
}

function taskStepStatusColor(status: string): ResourceColor {
  if (status === 'in_progress') {
    return RokColor.blueAccent;
  }
  if (status === 'for_review') {
    return RokColor.warning;
  }
  if (status === 'done') {
    return RokColor.success;
  }
  return RokColor.textTertiary;
}

/** Words for where a run stands (Host run-ledger state / outcome). */
function localizeRunState(run: AgentRun): string {
  if (run.state === 'running') {
    return RBL($r('app.string.b1_status_in_progress'));
  }
  if (run.state === 'background') {
    return RBL($r('app.string.b1_run_background'));
  }
  if (run.state === 'needs_input') {
    return RBL($r('app.string.b1_status_for_review'));
  }
  if (run.outcome === 'incomplete') {
    return RBL($r('app.string.b1_run_incomplete'));
  }
  if (run.outcome === 'interrupted') {
    return RBL($r('app.string.interrupted'));
  }
  if (run.outcome === 'failed') {
    return RBL($r('app.string.failed'));
  }
  return RBL($r('app.string.b1_status_done'));
}

function runStateColor(run: AgentRun): ResourceColor {
  if (run.state === 'needs_input') {
    return RokColor.warning;
  }
  if (run.state === 'running' || run.state === 'background') {
    return RokColor.blueAccent;
  }
  if (run.outcome === 'failed') {
    return RokColor.danger;
  }
  if (run.outcome === 'incomplete' || run.outcome === 'interrupted') {
    return RokColor.textSecondary;
  }
  return RokColor.success;
}

function runStepSymbol(status: string): Resource {
  if (status === 'completed') {
    return $r('sys.symbol.checkmark_circle_fill');
  }
  if (status === 'in_progress') {
    return $r('sys.symbol.record_circle');
  }
  return $r('sys.symbol.circle');
}

function runStepColor(status: string): ResourceColor {
  if (status === 'completed') {
    return RokColor.success;
  }
  if (status === 'in_progress') {
    return RokColor.blueAccent;
  }
  return RokColor.textTertiary;
}

@Builder
export function TaskProgressRouteBuilder(): void {
  RokRouteDestination({ routeName: 'tasks' }) {
    TaskProgressRouteView()
  }
}

@ComponentV2
struct TaskProgressRouteView {
  private readonly ws: RokWorkspaceController = RokWorkspaceController.connect();
  private readonly taskStore: RokTaskAndProactiveStore = RokTaskAndProactiveStore.connect();

  build() {
    TaskProgressSheet({
      initialAgentId: this.taskStore.scopedTasksAgentId,
      isModalDrawer: false,
      onClose: () => {
        this.taskStore.scopedTasksAgentId = '';
        this.ws.popRoute();
      }
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct TaskProgressSheet {
  @Param initialAgentId: string = '';
  @Param isModalDrawer: boolean = false;
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private taskStore: RokTaskAndProactiveStore = RokTaskAndProactiveStore.connect();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();
  @Local private store: RokAppStore = RokAppStore.getInstance();

  @Local selectedAgentId: string = '';
  @Local activeTab: string = 'todo'; // 'todo' (run summary, to-do, background jobs) | 'history' (Hosts with runs)
  @Local expandedRunIds: Array<string> = [];
  @Local nextRoutineName: string = '';
  @Local nextRoutineAtMs: number = 0;
  @Local loading: boolean = false;
  @Local mutating: boolean = false;
  @Local newStepTitle: string = '';
  @Local showAddComposer: boolean = false;

  private get isZhLocale(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  private get hasMultipleBots(): boolean {
    return this.taskStore.overviewItems.length > 1;
  }

  private surfaceBg(): ResourceColor {
    return this.isModalDrawer ? RokColor.glassFloating : RokColor.cardBg;
  }

  private surfaceBorder(): ResourceColor {
    return this.isModalDrawer ? RokColor.glassBorder : RokColor.cardBorder;
  }

  aboutToAppear(): void {
    const preferred = this.taskStore.getGlobalTaskState(this.isZhLocale).preferredAgentId;
    const startId = this.initialAgentId.length > 0
      ? this.initialAgentId
      : (this.taskStore.scopedTasksAgentId.length > 0
        ? this.taskStore.scopedTasksAgentId
        : (preferred.length > 0 ? preferred : this.store.activeAgentId));
    this.selectedAgentId = startId;
    this.taskStore.setLiveSyncOwner('sheet', true, this.store.getCore(), this.selectedAgentId);
    void this.reloadAll();
  }

  aboutToDisappear(): void {
    this.taskStore.setLiveSyncOwner('sheet', false, null);
  }

  @Monitor('initialAgentId')
  onInitialAgentChanged(): void {
    if (this.initialAgentId.length > 0 && this.initialAgentId !== this.selectedAgentId) {
      this.selectBot(this.initialAgentId);
    }
  }

  private selectBot(agentId: string): void {
    if (agentId.length === 0 || agentId === this.selectedAgentId) {
      return;
    }
    this.selectedAgentId = agentId;
    this.showAddComposer = false;
    this.expandedRunIds = [];
    this.taskStore.setLiveSyncOwner('sheet', true, this.store.getCore(), agentId);
    void this.reloadAgentSnapshot(agentId);
  }

  private currentRun(): AgentRun | null {
    return this.taskStore.runForAgent(this.selectedAgentId);
  }

  private isRunEnded(): boolean {
    const run = this.currentRun();
    return run !== null && run.state === 'ended';
  }

  private hostHasRuns(): boolean {
    return this.taskStore.hostHasRuns(this.selectedAgentId);
  }

  private runSteps(): Array<AgentRunStep> {
    const run = this.currentRun();
    return run !== null ? run.steps : [];
  }

  /** The run's to-do as the capsule counts it: the plan, else the batch's tracked tasks. */
  private todoSteps(): Array<AgentRunStep> {
    return this.taskStore.runTodoForAgent(this.selectedAgentId);
  }

  /** Runs worth a record: those with a plan, and routine runs. Plain chat turns are already in the chat. */
  private recentRuns(): Array<AgentRun> {
    return this.taskStore.recentRuns(this.selectedAgentId)
      .filter((run: AgentRun): boolean => run.steps.length > 0 || run.source === 'routine');
  }

  private runMetaText(run: AgentRun): string {
    const parts: Array<string> = [];
    if (run.source === 'routine') {
      parts.push(RBL($r('app.string.routine')));
    }
    parts.push(localizeRunState(run));
    if (run.steps.length > 0) {
      parts.push(String(runStepsDone(run)) + '/' + String(run.steps.length));
    }
    const at = run.endedAtMs > 0 ? run.endedAtMs : run.startedAtMs;
    if (at > 0) {
      parts.push(formatShortTime(at));
    }
    return parts.join(' · ');
  }

  private runTitle(run: AgentRun): string {
    const title = runDisplayTitle(run);
    return title.length > 0 ? title : RBL($r('app.string.b1_task_progress_title'));
  }

  private isRunExpanded(runId: string): boolean {
    return this.expandedRunIds.includes(runId);
  }

  private toggleRunExpanded(runId: string): void {
    RokHarmonyEffects.hapticTap();
    if (this.expandedRunIds.includes(runId)) {
      this.expandedRunIds = this.expandedRunIds.filter((id: string): boolean => id !== runId);
    } else {
      this.expandedRunIds = this.expandedRunIds.concat([runId]);
    }
  }

  /** The routine list belongs to the open chat's Bot, so the row only shows for that Bot. */
  private showNextRoutine(): boolean {
    return this.nextRoutineAtMs > 0 && this.selectedAgentId === this.store.activeAgentId;
  }

  private async loadNextRoutine(agentId: string): Promise<void> {
    if (agentId.length === 0 || agentId !== this.store.activeAgentId) {
      this.nextRoutineAtMs = 0;
      return;
    }
    try {
      const list: Array<AgentAutomationItem> = await this.store.requireCore().listAgentAutomations(agentId);
      const nowMs = Date.now();
      let bestMs = 0;
      let bestName = '';
      for (let i = 0; i < list.length; i++) {
        const at = automationNextRunMs(list[i], nowMs);
        if (at > 0 && (bestMs === 0 || at < bestMs)) {
          bestMs = at;
          bestName = list[i].name;
        }
      }
      if (agentId === this.selectedAgentId) {
        this.nextRoutineAtMs = bestMs;
        this.nextRoutineName = bestName;
      }
    } catch {
      // Routines are optional here; keep the drawer usable.
    }
  }

  private openRoutines(): void {
    RokHarmonyEffects.hapticTap();
    if (this.isModalDrawer) {
      this.onClose();
    }
    this.ws.handleOpenSecondary('automations', '');
  }

  private selectTab(id: string): void {
    RokHarmonyEffects.hapticTap();
    this.activeTab = id;
    if (id === 'history') {
      void this.taskStore.refreshRunHistory(this.store.getCore(), this.selectedAgentId);
    }
  }

  private currentSnapshot(): AgentTaskProgressSnapshot | null {
    return this.taskStore.getSnapshot(this.selectedAgentId);
  }

  private visibleSteps(): Array<AgentTaskStepItem> {
    const steps = this.taskStore.getDisplayPlanSteps(this.selectedAgentId);
    if (steps.length > 0) {
      return steps;
    }
    const snap = this.currentSnapshot();
    return snap !== null ? snap.tasks.slice(0, 16) : [];
  }

  private visibleWorkers(): Array<AgentTaskWorkerItem> {
    const snap = this.currentSnapshot();
    if (snap === null || snap.workers.length === 0) {
      return [];
    }
    return filterVisibleTaskWorkers(snap.workers);
  }

  private hasDoneSteps(): boolean {
    const steps = this.visibleSteps();
    for (let i = 0; i < steps.length; i++) {
      if (steps[i].status === 'done' || steps[i].status === 'canceled') {
        return true;
      }
    }
    const snap = this.currentSnapshot();
    if (snap === null) {
      return false;
    }
    for (let i = 0; i < snap.tasks.length; i++) {
      if (snap.tasks[i].status === 'done' || snap.tasks[i].status === 'canceled') {
        return true;
      }
    }
    return false;
  }

  /** What the Bot is doing right now (its latest step), shown under the to-do that is in progress. */
  private currentActivityText(): string {
    const snap = this.currentSnapshot();
    if (snap === null || !this.isCurrentBotRunning()) {
      return '';
    }
    const labels = extractToolActivityLabels(snap.activity, this.isZhLocale, 1);
    return labels.length > 0 ? labels[0] : '';
  }

  /** Only the first in-progress tracked task carries the live line. */
  private liveTaskKey(): string {
    const step = this.visibleSteps().find((t: AgentTaskStepItem): boolean => t.status === 'in_progress');
    return step !== undefined ? step.key : '';
  }

  private activeSummaryText(): string {
    const snap = this.currentSnapshot();
    if (snap === null) {
      return '';
    }
    const run = this.currentRun();
    if (run !== null) {
      const step = this.todoSteps().find((s: AgentRunStep): boolean => s.status === 'in_progress');
      return step !== undefined ? stripInlineMarkdown(step.title) : this.runTitle(run);
    }
    const steps = this.visibleSteps();
    if (steps.length > 0) {
      const activeStep = steps.find((s: AgentTaskStepItem): boolean => s.status === 'in_progress')
        ?? steps.find((s: AgentTaskStepItem): boolean => s.status === 'for_review')
        ?? steps.find((s: AgentTaskStepItem): boolean => s.status === 'queued')
        ?? null;
      if (activeStep !== null) {
        return stripInlineMarkdown(activeStep.title.length > 0 ? activeStep.title : activeStep.key);
      }
      if (steps.every((s: AgentTaskStepItem): boolean => s.status === 'done')) {
        return RBL($r('app.string.b1_status_done'));
      }
    }
    if (snap.activeProgress !== null && snap.activeProgress.summary.trim().length > 0) {
      const cleaned = stripToolCallSummarySuffix(snap.activeProgress.summary, this.isZhLocale);
      if (cleaned.length > 0) {
        return cleaned;
      }
    }
    const workers = this.visibleWorkers();
    if (workers.length > 0) {
      return humanizeWorkerTitle(workers[0], this.isZhLocale);
    }
    return this.currentActivityText();
  }

  private activeProgressDone(): number {
    if (this.hostHasRuns()) {
      return this.todoSteps().filter((st: AgentRunStep): boolean => st.status === 'completed').length;
    }
    const steps = this.visibleSteps();
    if (steps.length > 0) {
      let doneCount = 0;
      for (let i = 0; i < steps.length; i++) {
        if (steps[i].status === 'done') {
          doneCount += 1;
        }
      }
      const snap = this.currentSnapshot();
      const hostDone = (snap !== null && snap.activeProgress !== null) ? Math.max(0, snap.activeProgress.done) : 0;
      return Math.max(doneCount, Math.min(hostDone, this.activeProgressTotal()));
    }
    const snap = this.currentSnapshot();
    if (snap === null || snap.activeProgress === null) {
      return 0;
    }
    return Math.max(0, snap.activeProgress.done);
  }

  private activeProgressTotal(): number {
    if (this.hostHasRuns()) {
      return this.todoSteps().length;
    }
    const steps = this.visibleSteps();
    const snap = this.currentSnapshot();
    const hostTotal = (snap !== null && snap.activeProgress !== null) ? Math.max(0, snap.activeProgress.total) : 0;
    if (steps.length > 0) {
      return Math.max(steps.length, hostTotal);
    }
    return hostTotal;
  }

  private isCurrentBotRunning(): boolean {
    const snap = this.currentSnapshot();
    if (snap === null) {
      return false;
    }
    return snap.isRunning || this.visibleWorkers().some((w: AgentTaskWorkerItem): boolean => w.status === 'running');
  }

  private activePhaseTone(): string {
    const snap = this.currentSnapshot();
    if (snap === null) {
      return 'neutral';
    }
    const phase = snap.activeProgress !== null ? snap.activeProgress.phase : '';
    if (phase === 'blocked' || phase === 'stalled') {
      return 'warning';
    }
    const steps = this.visibleSteps();
    const allStepsDone = steps.length > 0 && steps.every((s: AgentTaskStepItem): boolean => s.status === 'done');
    if (phase === 'done' || (allStepsDone && !this.isCurrentBotRunning())) {
      return 'success';
    }
    if (this.isCurrentBotRunning() || phase === 'working') {
      return 'info';
    }
    return 'neutral';
  }

  private activeRingColor(): ResourceColor {
    const run = this.currentRun();
    if (run !== null) {
      return runStateColor(run);
    }
    const tone = this.activePhaseTone();
    if (tone === 'warning') {
      return RokColor.warning;
    }
    if (tone === 'success') {
      return RokColor.success;
    }
    return RokColor.blueAccent;
  }

  private headerTitleText(): string {
    if (!this.hasMultipleBots && this.selectedAgentId.length > 0) {
      const name = this.store.findAgentName(this.selectedAgentId);
      if (name.length > 0) {
        return name + ' · ' + RBL($r('app.string.b1_task_progress_title'));
      }
    }
    return RBL($r('app.string.b1_task_progress_title'));
  }

  private workerMetaText(w: AgentTaskWorkerItem): string {
    const status = w.stalled
      ? RBL($r('app.string.b1_worker_stalled'))
      : (w.status === 'running' ? RBL($r('app.string.running')) : RBL($r('app.string.b1_worker_settled')));
    const last = stripToolCallSummarySuffix(w.lastActivity, this.isZhLocale);
    return humanizeWorkerKind(w.kind, this.isZhLocale) + ' · ' + status + ' · ' +
      formatElapsedDuration(w.elapsedMs, this.isZhLocale) + ' · ' +
      RBL($r('app.string.b1_worker_calls_fmt'), String(w.toolCallCount)) +
      (last.length > 0 ? (' · ' + last) : '');
  }

  private tabSegments(): Array<RokSegmentItem> {
    const count = this.runSteps().length > 0 ? this.runSteps().length : this.visibleSteps().length;
    const label = RBL($r('app.string.b1_tab_todo')) + (count > 0 ? ' · ' + String(count) : '');
    const items: Array<RokSegmentItem> = [{ id: 'todo', label: label }];
    if (this.hostHasRuns()) {
      items.push({ id: 'history', label: RBL($r('app.string.b1_tab_history')) });
    }
    return items;
  }

  private async reloadAll(): Promise<void> {
    if (this.loading) {
      return;
    }
    this.loading = true;
    try {
      const core = this.store.getCore();
      await this.taskStore.refreshOverview(core);
      if (this.selectedAgentId.length === 0 && this.taskStore.overviewItems.length > 0) {
        const preferred = this.taskStore.getGlobalTaskState(this.isZhLocale).preferredAgentId;
        this.selectedAgentId = preferred.length > 0 ? preferred : this.taskStore.overviewItems[0].agentId;
        this.taskStore.setLiveSyncOwner('sheet', true, core, this.selectedAgentId);
      }
      if (this.selectedAgentId.length > 0) {
        if (this.activeTab === 'history') {
          await this.taskStore.refreshRunHistory(core, this.selectedAgentId);
        } else {
          await this.taskStore.refreshAgentTasks(core, this.selectedAgentId);
        }
        void this.loadNextRoutine(this.selectedAgentId);
      }
    } finally {
      this.loading = false;
    }
  }

  private async reloadAgentSnapshot(agentId: string): Promise<void> {
    if (agentId.length === 0) {
      return;
    }
    this.loading = true;
    try {
      if (this.activeTab === 'history') {
        await this.taskStore.refreshRunHistory(this.store.getCore(), agentId);
      } else {
        await this.taskStore.refreshAgentTasks(this.store.getCore(), agentId);
      }
      if (this.activeTab === 'history' && !this.taskStore.hostHasRuns(agentId)) {
        this.activeTab = 'todo';
      }
      void this.loadNextRoutine(agentId);
    } finally {
      this.loading = false;
    }
  }

  private async handleCreateStep(): Promise<void> {
    const title = this.newStepTitle.trim();
    if (title.length === 0 || this.selectedAgentId.length === 0 || this.mutating) {
      return;
    }
    this.mutating = true;
    try {
      const snap = await this.store.requireCore().mutateAgentTask(
        this.selectedAgentId,
        'create',
        '',
        'queued',
        title
      );
      if (snap !== null) {
        this.taskStore.ingestSnapshot(this.selectedAgentId, snap);
      }
      this.newStepTitle = '';
      this.showAddComposer = false;
      void this.taskStore.refreshOverview(this.store.getCore());
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    } finally {
      this.mutating = false;
    }
  }

  private async handleToggleStep(step: AgentTaskStepItem): Promise<void> {
    if (this.selectedAgentId.length === 0 || this.mutating) {
      return;
    }
    const nextStatus = step.status === 'done' ? 'in_progress' : 'done';
    this.mutating = true;
    try {
      const snap = await this.store.requireCore().mutateAgentTask(
        this.selectedAgentId,
        'update',
        step.key,
        nextStatus,
        ''
      );
      if (snap !== null) {
        this.taskStore.ingestSnapshot(this.selectedAgentId, snap);
      } else {
        await this.taskStore.refreshAgentTasks(this.store.getCore(), this.selectedAgentId);
      }
      void this.taskStore.refreshOverview(this.store.getCore());
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    } finally {
      this.mutating = false;
    }
  }

  private async handleCancelStep(step: AgentTaskStepItem): Promise<void> {
    if (this.selectedAgentId.length === 0 || this.mutating) {
      return;
    }
    this.mutating = true;
    try {
      const snap = await this.store.requireCore().mutateAgentTask(
        this.selectedAgentId,
        'cancel',
        step.key,
        '',
        ''
      );
      this.taskStore.clearRememberedPlan(this.selectedAgentId);
      if (snap !== null) {
        this.taskStore.ingestSnapshot(this.selectedAgentId, snap);
      } else {
        await this.taskStore.refreshAgentTasks(this.store.getCore(), this.selectedAgentId);
      }
      void this.taskStore.refreshOverview(this.store.getCore());
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    } finally {
      this.mutating = false;
    }
  }

  private async handleClearDone(): Promise<void> {
    if (this.selectedAgentId.length === 0 || this.mutating) {
      return;
    }
    this.mutating = true;
    try {
      const snap = await this.store.requireCore().mutateAgentTask(
        this.selectedAgentId,
        'clear_closed',
        '',
        '',
        ''
      );
      this.taskStore.clearRememberedPlan(this.selectedAgentId);
      if (snap !== null) {
        this.taskStore.ingestSnapshot(this.selectedAgentId, snap);
      } else {
        await this.taskStore.refreshAgentTasks(this.store.getCore(), this.selectedAgentId);
      }
      void this.taskStore.refreshOverview(this.store.getCore());
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b1_tasks_updated_notice')));
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
      await this.taskStore.refreshAgentTasks(this.store.getCore(), this.selectedAgentId);
    } finally {
      this.mutating = false;
    }
  }

  private async handleNudge(kind: string, workId: string = ''): Promise<void> {
    if (this.selectedAgentId.length === 0 || this.mutating) {
      return;
    }
    this.mutating = true;
    RokHarmonyEffects.hapticTap();
    RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b1_nudging_bot')));
    try {
      const snap = await this.store.requireCore().nudgeAgentTask(this.selectedAgentId, kind, workId);
      if (snap !== null) {
        this.taskStore.ingestSnapshot(this.selectedAgentId, snap);
      } else {
        await this.taskStore.refreshAgentTasks(this.store.getCore(), this.selectedAgentId);
      }
      void this.taskStore.refreshOverview(this.store.getCore());
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b1_tasks_updated_notice')));
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    } finally {
      this.mutating = false;
    }
  }

  private openProactiveForCurrentBot(): void {
    RokHarmonyEffects.hapticTap();
    this.taskStore.scopedProactiveAgentId = this.selectedAgentId;
    if (this.isModalDrawer) {
      this.onClose();
    }
    this.ws.openPageOrSheet('proactive');
  }

  @Builder
  private buildMoreActionsMenu() {
    Menu() {
      if (this.selectedAgentId.length > 0) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.bolt')).fontSize(17),
          content: RBL($r('app.string.b1_ask_status_update'))
        })
          .enabled(!this.mutating)
          .onClick(() => {
            void this.handleNudge('status');
          })

        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.play_fill')).fontSize(16),
          content: RBL($r('app.string.b1_nudge_bot'))
        })
          .enabled(!this.mutating)
          .onClick(() => {
            void this.handleNudge('resume');
          })

        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.wand_and_stars')).fontSize(17),
          content: RBL($r('app.string.b1_proactive_interactions'))
        })
          .onClick(() => {
            this.openProactiveForCurrentBot();
          })

        if (this.hasDoneSteps()) {
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash')).fontSize(17),
            content: RBL($r('app.string.b1_clear_completed_tasks'))
          })
            .enabled(!this.mutating)
            .onClick(() => {
              void this.handleClearDone();
            })
        }
      }

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_clockwise')).fontSize(17),
        content: RBL($r('app.string.b1_refresh_progress'))
      })
        .enabled(!this.loading)
        .onClick(() => {
          RokHarmonyEffects.hapticTap();
          void this.reloadAll();
        })
    }
  }

  @Builder
  private buildStepSwipeDelete(step: AgentTaskStepItem) {
    Row() {
      RokIcon({ name: 'trash', iconSize: 16, color: '#FFFFFF' })
    }
    .width(48)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(RokColor.danger)
    .borderRadius(14)
    .margin({ left: 6, right: 12 })
    .clickEffect(RokHarmonyEffects.tactileFirm())
    .onClick(() => {
      RokHarmonyEffects.hapticWarning();
      void this.handleCancelStep(step);
    })
  }

  @Builder
  private buildBotSwitcher() {
    Scroll() {
      Row({ space: 8 }) {
        Repeat<TaskOverviewBotItem>(this.taskStore.overviewItems)
          .each((ri: RepeatItem<TaskOverviewBotItem>) => {
            Badge({
              count: ri.item.openTaskCount + ri.item.runningWorkerCount,
              maxCount: 99,
              position: BadgePosition.RightTop,
              style: {
                badgeSize: 16,
                fontSize: 10,
                fontWeight: FontWeight.Bold,
                color: '#FFFFFF',
                badgeColor: ri.item.blockedTaskCount > 0 ? RokColor.warning : RokColor.blueAccent,
                borderWidth: 0,
                borderColor: Color.Transparent
              }
            }) {
              Button({
                type: ButtonType.Capsule,
                stateEffect: true,
                buttonStyle: ButtonStyleMode.NORMAL
              }) {
                Row({ space: 6 }) {
                  RokBotAvatar({
                    agentId: ri.item.agentId,
                    fallbackName: ri.item.name,
                    avatarSize: 24,
                    runningOverride: ri.item.isRunning || ri.item.runningWorkerCount > 0
                  })
                  Text(ri.item.name)
                    .fontSize(14)
                    .fontWeight(this.selectedAgentId === ri.item.agentId ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.selectedAgentId === ri.item.agentId ? RokColor.blueAccent : RokColor.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 140 })
                }
                .padding({ left: 6, right: 12 })
              }
              .height(36)
              .backgroundColor(this.selectedAgentId === ri.item.agentId
                ? RokColor.blueTint
                : this.surfaceBg())
              .border({
                width: this.selectedAgentId === ri.item.agentId ? 1.0 : 0.6,
                color: this.selectedAgentId === ri.item.agentId ? RokColor.blueAccent : this.surfaceBorder()
              })
              .onClick(() => {
                RokHarmonyEffects.hapticTap();
                this.selectBot(ri.item.agentId);
              })
            }
          })
          .key((item: TaskOverviewBotItem) =>
            item.agentId + '_' + String(item.openTaskCount) + '_' + String(item.blockedTaskCount) + '_' +
            String(item.runningWorkerCount) + '_' + (item.isRunning ? 'r' : 'i') + '_' +
            (this.selectedAgentId === item.agentId ? '1' : '0')
          )
      }
      .padding({ left: 16, right: 16, top: 6, bottom: 4 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }

  @Builder
  private buildStepsHeader() {
    SubHeaderV2({
      title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b1_task_steps_heading')) }),
      operationType: SubHeaderV2OperationType.BUTTON,
      operationItems: this.selectedAgentId.length > 0
        ? [new SubHeaderV2OperationItem({
          content: this.showAddComposer ? RBL($r('app.string.cancel')) : RBL($r('app.string.b1_add_task_step')),
          action: () => {
            RokHarmonyEffects.hapticTap();
            this.showAddComposer = !this.showAddComposer;
          }
        })]
        : []
    })
  }

  @Builder
  private buildWorkersHeader() {
    SubHeaderV2({
      title: new SubHeaderV2Title({
        primaryTitle: RBL($r('app.string.b1_live_workers_heading')) + ' · ' + String(this.visibleWorkers().length)
      })
    })
  }

  @Builder
  private buildPlanHeader() {
    SubHeaderV2({
      title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b1_run_plan_heading')) })
    })
  }


  @Builder
  private buildPlanGroup() {
    ListItemGroup() {
      Repeat<AgentRunStep>(this.runSteps())
        .each((ri: RepeatItem<AgentRunStep>) => {
          ListItem() {
            Row({ space: 12 }) {
              SymbolGlyph(runStepSymbol(ri.item.status))
                .fontSize(19)
                .fontColor([runStepColor(ri.item.status)])
                .symbolEffect(new PulseSymbolEffect(), ri.item.status === 'in_progress')
              Column({ space: 2 }) {
                Text(stripInlineMarkdown(ri.item.title))
                  .fontSize(15)
                  .fontColor(RokColor.textPrimary)
                  .opacity(ri.item.status === 'completed' ? 0.55 : 1.0)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (ri.item.status === 'in_progress' && this.currentActivityText().length > 0) {
                  Text(this.currentActivityText())
                    .fontSize(12.5)
                    .fontColor(RokColor.blueAccent)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          }
        })
        .key((st: AgentRunStep, idx: number) => String(idx) + '_' + st.status + '_' + st.title +
          (st.status === 'in_progress' ? '_' + this.currentActivityText() : ''))
    }
    .divider({ strokeWidth: 0.5, color: RokColor.divider, startMargin: 45, endMargin: 14 })
    .backgroundColor(this.surfaceBg())
    .borderRadius(18)
    .border({ width: 0.6, color: this.surfaceBorder() })
    .clip(true)
  }

  @Builder
  private buildNextRoutineRow() {
    ListItem() {
      Row({ space: 12 }) {
        SymbolGlyph($r('sys.symbol.clock'))
          .fontSize(19)
          .fontColor([RokColor.blueAccent])
        Column({ space: 2 }) {
          Text(RBL($r('app.string.b1_next_routine')))
            .fontSize(12)
            .fontColor(RokColor.textSecondary)
          Text(this.nextRoutineName + ' · ' + formatShortTime(this.nextRoutineAtMs))
            .fontSize(15)
            .fontColor(RokColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(15)
          .fontColor([RokColor.textTertiary])
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor(this.surfaceBg())
      .borderRadius(18)
      .border({ width: 0.6, color: this.surfaceBorder() })
    }
    .clickEffect(RokHarmonyEffects.tactileLight())
    .onClick(() => {
      this.openRoutines();
    })
  }

  @Builder
  private buildRunHistory() {
    ListItemGroup() {
      if (this.recentRuns().length === 0) {
        this.buildEmptyRow(
          'clock',
          this.loading ? RBL($r('app.string.b1_tasks_syncing')) : RBL($r('app.string.b1_no_run_history'))
        )
      } else {
        Repeat<AgentRun>(this.recentRuns())
          .each((ri: RepeatItem<AgentRun>) => {
            ListItem() {
              Column({ space: 4 }) {
                Text(this.runTitle(ri.item))
                  .fontSize(15)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.runMetaText(ri.item))
                  .fontSize(12)
                  .fontColor(runStateColor(ri.item))
                if (this.isRunExpanded(ri.item.runId) && ri.item.steps.length > 0) {
                  Column({ space: 6 }) {
                    Repeat<AgentRunStep>(ri.item.steps)
                      .each((si: RepeatItem<AgentRunStep>) => {
                        Row({ space: 8 }) {
                          SymbolGlyph(runStepSymbol(si.item.status))
                            .fontSize(15)
                            .fontColor([runStepColor(si.item.status)])
                          Text(stripInlineMarkdown(si.item.title))
                            .fontSize(13.5)
                            .fontColor(RokColor.textSecondary)
                            .layoutWeight(1)
                        }
                        .width('100%')
                      })
                      .key((step: AgentRunStep, idx: number) => String(idx) + '_' + step.status + '_' + step.title)
                  }
                  .width('100%')
                  .padding({ top: 6 })
                  .transition(RokHarmonyEffects.expandRevealTransition())
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            }
            .onClick(() => {
              if (ri.item.steps.length > 0) {
                this.toggleRunExpanded(ri.item.runId);
              }
            })
          })
          .key((run: AgentRun) => run.runId + '_' + run.state + '_' + run.outcome + '_' +
            String(runStepsDone(run)) + '_' + (this.isRunExpanded(run.runId) ? '1' : '0'))
      }
    }
    .divider({ strokeWidth: 0.5, color: RokColor.divider, startMargin: 14, endMargin: 14 })
    .backgroundColor(this.surfaceBg())
    .borderRadius(18)
    .border({ width: 0.6, color: this.surfaceBorder() })
    .clip(true)
  }

  @Builder
  private buildLiveSummaryCard() {
    ListItem() {
      Row({ space: 12 }) {
        if (this.activeProgressTotal() > 0 || this.isRunEnded()) {
          Progress({
            value: this.activeProgressTotal() > 0 ? this.activeProgressDone() : 1,
            total: Math.max(1, this.activeProgressTotal()),
            type: ProgressType.Ring
          })
            .width(28)
            .height(28)
            .color(this.activeRingColor())
            .style({ strokeWidth: 3, enableSmoothEffect: true })
        } else {
          LoadingProgress()
            .width(26)
            .height(26)
            .color(this.activeRingColor())
        }

        Column({ space: 2 }) {
          Text(this.activeSummaryText().length > 0 ? this.activeSummaryText() : RBL($r('app.string.b1_status_in_progress')))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(RokColor.textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.activeProgressTotal() > 0) {
            Text(String(this.activeProgressDone()) + ' / ' + String(this.activeProgressTotal()))
              .fontSize(12)
              .fontColor(this.activeRingColor())
              .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
          }
          if (this.currentRun() !== null) {
            Text(this.runMetaText(this.currentRun() as AgentRun))
              .fontSize(12)
              .fontColor(RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor(this.surfaceBg())
      .borderRadius(18)
      .border({ width: 0.6, color: this.surfaceBorder() })
    }
  }

  @Builder
  private buildEmptyRow(iconName: string, text: string) {
    ListItem() {
      Column({ space: 8 }) {
        RokIcon({ name: iconName, iconSize: 26, color: RokColor.textTertiary })
        Text(text)
          .fontSize(14)
          .fontColor(RokColor.textSecondary)
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 14, right: 14, top: 22, bottom: 22 })
    }
  }

  build() {
    Column() {
      // Pushed page uses the shared page header; the modal drawer relies on the native bindSheet title + close button.
      if (!this.isModalDrawer) {
        RokPageHeader({
          title: this.headerTitleText(),
          bottomPadding: 8,
          onBack: () => this.onClose()
        })
      }

      if (this.hasMultipleBots) {
        this.buildBotSwitcher()
      }

      Row({ space: 8 }) {
        RokSegmentControl({
          items: this.tabSegments(),
          selectedId: this.activeTab,
          glass: this.isModalDrawer,
          onChange: (id: string) => {
            this.selectTab(id);
          }
        })
          .layoutWeight(1)

        Button({ type: ButtonType.Circle, stateEffect: true, buttonStyle: ButtonStyleMode.NORMAL }) {
          if (this.loading) {
            LoadingProgress()
              .width(16)
              .height(16)
          } else {
            RokIcon({ name: 'more', iconSize: 18, color: RokColor.textPrimary })
          }
        }
        .width(38)
        .height(38)
        .backgroundColor(this.surfaceBg())
        .border({ width: 0.6, color: this.surfaceBorder() })
        .bindMenu(this.buildMoreActionsMenu())
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 4 })

      Refresh({ refreshing: this.loading }) {
        List({ space: 10 }) {
          if (this.activeTab === 'history') {
            this.buildRunHistory()
          } else {
            if (this.isCurrentBotRunning() || this.activeProgressTotal() > 0) {
              this.buildLiveSummaryCard()
            }

            if (this.runSteps().length > 0) {
              ListItem() {
                this.buildPlanHeader()
              }
              this.buildPlanGroup()
            }

            if (this.runSteps().length === 0 || this.visibleSteps().length > 0) {
              ListItem() {
                this.buildStepsHeader()
              }

              ListItemGroup() {
                if (this.showAddComposer) {
                  ListItem() {
                    Row({ space: 8 }) {
                      TextInput({
                        text: this.newStepTitle,
                        placeholder: RBL($r('app.string.b1_task_step_placeholder'))
                      })
                        .layoutWeight(1)
                        .onChange((val: string) => {
                          this.newStepTitle = val;
                        })
                        .onSubmit(() => {
                          void this.handleCreateStep();
                        })

                      Button(RBL($r('app.string.b1_add_task_step')), {
                        type: ButtonType.Capsule,
                        buttonStyle: ButtonStyleMode.EMPHASIZED,
                        controlSize: ControlSize.SMALL
                      })
                        .enabled(!this.mutating && this.newStepTitle.trim().length > 0)
                        .onClick(() => {
                          RokHarmonyEffects.hapticTap();
                          void this.handleCreateStep();
                        })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  }
                  .transition(RokHarmonyEffects.expandRevealTransition())
                }

                if (this.visibleSteps().length === 0) {
                  this.buildEmptyRow(
                    'checkCircle',
                    this.loading ? RBL($r('app.string.b1_tasks_syncing')) : RBL($r('app.string.b1_no_active_tasks'))
                  )
                } else {
                  Repeat<AgentTaskStepItem>(this.visibleSteps())
                    .each((ri: RepeatItem<AgentTaskStepItem>) => {
                      ListItem() {
                        Row({ space: 12 }) {
                          Checkbox({ name: ri.item.key, group: 'taskProgressSteps' })
                            .select(ri.item.status === 'done')
                            .shape(CheckBoxShape.CIRCLE)
                            .width(20)
                            .height(20)
                            .hitTestBehavior(HitTestMode.None)

                          Column({ space: 2 }) {
                            Text(stripInlineMarkdown(ri.item.title.length > 0 ? ri.item.title : ri.item.key))
                              .fontSize(15)
                              .fontColor(RokColor.textPrimary)
                              .opacity(ri.item.status === 'done' || ri.item.status === 'canceled' ? 0.55 : 1.0)
                            if (ri.item.notes.length > 0) {
                              Text(stripInlineMarkdown(ri.item.notes))
                                .fontSize(12.5)
                                .fontColor(RokColor.textSecondary)
                                .maxLines(2)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                            }
                            if (ri.item.key === this.liveTaskKey() && this.currentActivityText().length > 0) {
                              Text(this.currentActivityText())
                                .fontSize(12.5)
                                .fontColor(RokColor.blueAccent)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                            }
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)

                          Text(localizeTaskStepStatus(ri.item.status))
                            .fontSize(12)
                            .fontColor(taskStepStatusColor(ri.item.status))
                        }
                        .width('100%')
                        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                      }
                      .swipeAction({
                        end: {
                          builder: () => {
                            this.buildStepSwipeDelete(ri.item);
                          }
                        }
                      })
                      .onClick(() => {
                        RokHarmonyEffects.hapticTap();
                        void this.handleToggleStep(ri.item);
                      })
                    })
                    .key((st: AgentTaskStepItem) => st.key + '_' + st.status + '_' + st.title + '_' + st.notes +
                      (st.key === this.liveTaskKey() ? '_' + this.currentActivityText() : ''))
                }
              }
              .divider({ strokeWidth: 0.5, color: RokColor.divider, startMargin: 46, endMargin: 14 })
              .backgroundColor(this.surfaceBg())
              .borderRadius(18)
              .border({ width: 0.6, color: this.surfaceBorder() })
              .clip(true)
            }

            if (this.visibleWorkers().length > 0) {
              ListItem() {
                this.buildWorkersHeader()
              }

              ListItemGroup() {
                Repeat<AgentTaskWorkerItem>(this.visibleWorkers())
                  .each((ri: RepeatItem<AgentTaskWorkerItem>) => {
                    ListItem() {
                      Row({ space: 12 }) {
                        Column({ space: 3 }) {
                          Text(humanizeWorkerTitle(ri.item, this.isZhLocale))
                            .fontSize(15)
                            .fontColor(RokColor.textPrimary)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(this.workerMetaText(ri.item))
                            .fontSize(12)
                            .fontColor(ri.item.stalled ? RokColor.warning : RokColor.textSecondary)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        if (ri.item.status === 'running') {
                          Button(RBL($r('app.string.b1_abort_worker')), {
                            type: ButtonType.Capsule,
                            buttonStyle: ButtonStyleMode.NORMAL,
                            controlSize: ControlSize.SMALL,
                            role: ButtonRole.ERROR
                          })
                            .enabled(!this.mutating)
                            .onClick(() => {
                              RokHarmonyEffects.hapticWarning();
                              void this.handleNudge('cancel_worker', ri.item.workId);
                            })
                        }
                      }
                      .width('100%')
                      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                    }
                  })
                  .key((w: AgentTaskWorkerItem) => w.workId + '_' + w.status + '_' + String(w.toolCallCount) + '_' + w.lastActivity)
              }
              .divider({ strokeWidth: 0.5, color: RokColor.divider, startMargin: 14, endMargin: 14 })
              .backgroundColor(this.surfaceBg())
              .borderRadius(18)
              .border({ width: 0.6, color: this.surfaceBorder() })
              .clip(true)
            }

            if (this.showNextRoutine()) {
              this.buildNextRoutineRow()
            }
          }
        }
        .width('100%')
        .height('100%')
        .padding({ left: 16, right: 16 })
        .contentStartOffset(6)
        .contentEndOffset(Math.max(24, this.ui.avoidBottomVp + 16))
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
      }
      .onRefreshing(() => {
        void this.reloadAll();
      })
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isModalDrawer ? Color.Transparent : RokColor.bgSecondary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
