import { common } from '@kit.AbilityKit';
import {
  AgentTaskProgressSnapshot,
  AppSettingsData,
  AttachmentTextPreview,
  BackgroundTaskInfo,
  BotUsageQuickSummary,
  BoxHandoffView,
  cloneAgent,
  cloneEntry,
  cloneToolCall,
  ConnectionRecord,
  CustomPhraseItem,
  ForeverBoxStatus,
  HostLocalStatus,
  IRokCoreServices,
  isSettledApprovalStatus,
  ModelConfigState,
  normalizeApprovalStatus,
  parsePluginLinkUrl,
  parseRokSettingsDeepLink,
  RokAgentSummary,
  SseFrame,
  StreamCallbacks,
  SuggestionCandidate,
  SuggestionSettings,
  TranscriptAttachment,
  TranscriptEntry,
  TranscriptToolCall,
  TranscriptWindowPage,
  TransportState,
  UserProfileData,
  VoiceCallRecord
} from '@rokbot/core';
import { normalizeAvatarStyle } from '../components/common/RokBotAvatarData';
import { warmInlineWebCardsForEntries } from '../components/common/RokInlineWebCard';
import { LiveViewController } from '../features/voice/LiveViewController';
import { RokLocaleManager } from '../theme/RokLocalize';
import {
  IRokBackgroundTrackerHost,
  RokBackgroundAndBoxTracker
} from './RokBackgroundAndBoxTracker';
import {
  IRokAvatarHost,
  IRokHandBackHost,
  IRokInlineWebHost,
  registerRokComponentHosts
} from './RokComponentHostBridge';
import { applyRunPlanToCapsule, LiveCapsuleSnapshot, RokMoodAndCapsuleEngine } from './RokMoodAndCapsuleEngine';
import {
  LOCAL_ANSWERS_PREF,
  READ_STATE_PREF,
  RokReadAndResolutionStore
} from './RokReadAndResolutionStore';
import {
  IRokRealtimeStoreHost,
  processRealtimeSseFrame
} from './RokRealtimeDeltaProcessor';
import {
  buildOptimisticUserEntry,
  computeEntryRenderKey,
  DerivedTranscriptSummary,
  deriveTranscriptSummaryFromEntries,
  formatEntrySummaryPreviewText,
  hasInlineMarkdownFormatting,
  mergeOlderTranscriptWindow,
  mergeWindowEntriesWithLiveState,
  previewsRepresentSameMessage,
  resolveManagedTranscriptAttachment,
  scanTranscriptAttentionFlags,
  sortAgentRoster,
  stampTranscriptEntriesRenderKeys,
  transcriptEntriesContainPreview,
  VoiceCallHydrationController
} from './RokTranscriptMergeHelper';
import { RokUiStateV2 } from './RokUiStateV2';
import {
  isHostModelAdminStatus,
  isMemberModelScopeStatus,
  isMemberRoleStatus,
  RokAccountAndPermissionStore
} from './RokAccountAndPermissionStore';
import { RokTaskAndProactiveStore } from './RokTaskAndProactiveStore';
import { RokWorkspaceController } from './RokWorkspaceController';
import {
  RokReplyNotificationDeduper,
  syncHomeScreenWidgetCards
} from './RokWidgetAndNotificationHelper';

export { LiveCapsuleSnapshot } from './RokMoodAndCapsuleEngine';
export { LOCAL_ANSWERS_PREF, READ_STATE_PREF } from './RokReadAndResolutionStore';

export type ActiveSheetKind =
  | 'none'
  | 'botProfile'
  | 'avatarStyle'
  | 'connection'
  | 'models'
  | 'newChat'
  | 'groupCreate'
  | 'suggestions'
  | 'automations'
  | 'library'
  | 'computers'
  | 'vault'
  | 'connectors'
  | 'skills'
  | 'usage'
  | 'profile'
  | 'push'
  | 'migrate'
  | 'updater'
  | 'diagnostics'
  | 'search'
  | 'tasks'
  | 'proactive'
  | 'context'
  | 'plugins'
  | 'pluginWorkbench'
  | 'about';

export interface RokEntryStreamListener {
  onEntryUpdated: (entry: TranscriptEntry) => void;
}

@ObservedV2
export class RokAppStore implements
  IRokAvatarHost,
  IRokHandBackHost,
  IRokInlineWebHost,
  IRokBackgroundTrackerHost,
  IRokRealtimeStoreHost {
  private static instance: RokAppStore | null = null;

  static getInstance(): RokAppStore {
    if (RokAppStore.instance === null) {
      RokAppStore.instance = new RokAppStore();
    }
    return RokAppStore.instance;
  }

  constructor() {
    registerRokComponentHosts(this, this, this);
  }

  private core: IRokCoreServices | null = null;
  private readonly readStore: RokReadAndResolutionStore = new RokReadAndResolutionStore();
  private readonly moodEngine: RokMoodAndCapsuleEngine = new RokMoodAndCapsuleEngine();
  private readonly bgTracker: RokBackgroundAndBoxTracker = new RokBackgroundAndBoxTracker();
  private readonly notificationDeduper: RokReplyNotificationDeduper = new RokReplyNotificationDeduper();
  private entryListeners: Map<string, Array<RokEntryStreamListener>> = new Map<string, Array<RokEntryStreamListener>>();
  private reconcileTimers: Map<string, number> = new Map<string, number>();
  private readonly voiceHydrator: VoiceCallHydrationController = new VoiceCallHydrationController();
  private inFlightTranscript: Set<string> = new Set<string>();
  private queuedTranscript: Set<string> = new Set<string>();
  private inFlightRoster: boolean = false;
  private queuedRoster: boolean = false;
  private warmingTranscripts: boolean = false;
  private inFlightPushSync: boolean = false;
  private rosterPersistTimer: number = -1;
  readonly localPinnedByAgent: Map<string, boolean> = new Map<string, boolean>();
  get readAtMsByAgent(): Map<string, number> { return this.readStore.readAtMsByAgent; }
  get readSigByAgent(): Map<string, string> { return this.readStore.readSigByAgent; }
  get localUnreadByAgent(): Map<string, number> { return this.readStore.localUnreadByAgent; }
  get countedUnreadEntryIds(): Set<string> { return this.readStore.countedUnreadEntryIds; }
  private get localApprovalAnswers(): Map<string, string> { return this.readStore.localApprovalAnswers; }
  private get localCardAnswers(): Map<string, string> { return this.readStore.localCardAnswers; }
  private get endedBoxRequests(): Map<string, string> { return this.readStore.endedBoxRequests; }
  readonly syncedTranscriptAgents: Set<string> = new Set<string>();
  private appContext: common.Context | null = null;
  private backHandler: (() => boolean) | null = null;
  private backgroundEnteredAtMs: number = 0;

  viewingChatAgentId: string = '';

  registerBackHandler(handler: (() => boolean) | null): void {
    this.backHandler = handler;
  }

  dispatchBackPress(): boolean {
    if (this.backHandler !== null) {
      return this.backHandler();
    }
    return false;
  }

  connection: ConnectionRecord = {
    serverUrl: '',
    displayServer: '',
    token: '',
    tailcat: false,
    tailcatTarget: '',
    tailcatPort: 18080,
    allowInsecure: false,
    deviceId: '',
    clientDeviceId: ''
  };

  @Trace settings: AppSettingsData = {
    language: 'system',
    themeMode: 'system',
    avatarStyle: 'chassis',
    biometricLockEnabled: false,
    liveViewEnabled: true,
    voiceAutoPlayTts: false,
    lastCheckedUpdateAtMs: 0,
    showTaskProgressCapsule: true
  };

  @Trace hostStatus: HostLocalStatus = {
    ok: false,
    connected: false,
    needsModel: false,
    hostName: 'RokBot Host',
    version: '',
    role: 'primary'
  };

  @Trace profile: UserProfileData = {
    userName: 'RokBot User',
    hostName: 'RokBot Host',
    avatarStyle: 'chassis',
    avatarDataUrl: ''
  };

  @Trace transportState: TransportState = 'disconnected';
  @Trace agents: Array<RokAgentSummary> = [];
  @Trace activeAgentId: string = '';
  @Trace activeAgentSnapshot: RokAgentSummary | null = null;
  @Trace activeTranscriptEntries: Array<TranscriptEntry> = [];
  @Trace activeHasMore: boolean = false;
  /** Pending screen handoff per Bot: the only state the card, the chat banner and the desktop page read. */
  @Trace boxHandoffs: Map<string, BoxHandoffView> = new Map<string, BoxHandoffView>();
  cachedModelConfig: ModelConfigState | null = null;
  cachedUsageSummary: BotUsageQuickSummary | null = null;
  cachedSuggestionSettings: SuggestionSettings | null = null;
  cachedPhrases: Array<CustomPhraseItem> = [];
  cachedSuggestionsByAgent: Map<string, Array<SuggestionCandidate>> = new Map<string, Array<SuggestionCandidate>>();
  cachedCompletionPoolByAgent: Map<string, Array<string>> = new Map<string, Array<string>>();

  bumpBotMeta(): void {
    this.cachedModelConfig = null;
    RokUiStateV2.connect().botMetaRev += 1;
  }

  readonly transcriptsByAgent: Map<string, Array<TranscriptEntry>> = new Map<string, Array<TranscriptEntry>>();
  readonly hasMoreByAgent: Map<string, boolean> = new Map<string, boolean>();
  readonly nextSeqByAgent: Map<string, number> = new Map<string, number>();
  get activityByAgent(): Map<string, string> { return this.moodEngine.activityByAgent; }
  get activityLabelByAgent(): Map<string, string> { return this.moodEngine.activityLabelByAgent; }
  get pendingTurnUntilByAgent(): Map<string, number> { return this.moodEngine.pendingTurnUntilByAgent; }
  get happyUntilByAgent(): Map<string, number> { return this.moodEngine.happyUntilByAgent; }
  get completedUntilByAgent(): Map<string, number> { return this.moodEngine.completedUntilByAgent; }
  get errorUntilByAgent(): Map<string, number> { return this.moodEngine.errorUntilByAgent; }
  get pokeAtMsByAgent(): Map<string, number> { return this.moodEngine.pokeAtMsByAgent; }
  get liveBackgroundTasksByAgent(): Map<string, Array<BackgroundTaskInfo>> { return this.bgTracker.liveBackgroundTasksByAgent; }
  get foreverBoxByAgent(): Map<string, ForeverBoxStatus> { return this.bgTracker.foreverBoxByAgent; }
  asyncTurnErrorByAgent: Map<string, string> = new Map<string, string>();
  @Trace asyncTurnErrorRev: number = 0;
  private pendingTurnReconcileTimers: Map<string, number> = new Map<string, number>();
  @Trace needsModelBannerVisible: boolean = false;
  @Trace appUnlocked: boolean = false;

  // --- Host Interface Bridges ---
  getCore(): IRokCoreServices | null { return this.core; }
  hasAuthToken(): boolean { return this.connection.token.length > 0; }
  getAgents(): Array<RokAgentSummary> { return this.agents; }
  setAgents(next: Array<RokAgentSummary>): void { this.agents = next; }
  getActiveAgentId(): string { return this.activeAgentId; }
  getViewingChatAgentId(): string { return this.viewingChatAgentId; }
  getTranscriptEntries(agentId: string): Array<TranscriptEntry> | undefined { return this.transcriptsByAgent.get(agentId); }
  isTranscriptSynced(agentId: string): boolean { return this.syncedTranscriptAgents.has(agentId); }
  getBoxHandoffsMap(): Map<string, BoxHandoffView> { return this.boxHandoffs; }
  hasEndedBoxRequest(agentId: string, requestId: string): boolean { return this.endedBoxRequests.has(agentId + '::' + requestId); }
  getProfile(): UserProfileData { return this.profile; }
  fetchCanvasOfflineHtml(canvasId: string): Promise<string> { return this.requireCore().fetchCanvasOfflineHtml(canvasId); }
  readResolvedAttachmentTextPreview(agentId: string, attachment: TranscriptAttachment): Promise<AttachmentTextPreview> {
    const resolved = this.resolveTranscriptAttachment(agentId, attachment);
    return this.requireCore().readAttachmentTextPreview(agentId, resolved);
  }
  tryOpenSettingsLink(rawUrl: string): boolean {
    const pluginRef = parsePluginLinkUrl(rawUrl);
    if (pluginRef !== null) {
      RokWorkspaceController.connect().openPluginWorkbench(pluginRef);
      return true;
    }
    const targetRoute = parseRokSettingsDeepLink(rawUrl);
    if (targetRoute.length === 0) {
      return false;
    }
    const ui = RokUiStateV2.connect();
    ui.pendingSettingsRoute = targetRoute;
    ui.pendingSettingsSeq = Date.now();
    return true;
  }
  onTaskProgressDelta(agentId: string, snapshot: AgentTaskProgressSnapshot | null): void {
    const taskStore = RokTaskAndProactiveStore.connect();
    if (snapshot !== null) {
      taskStore.ingestSnapshot(agentId, snapshot);
      if (this.moodEngine.ingestToolCallsFromTaskSnapshot(agentId, snapshot)) { this.bumpAvatarMoodRev(); }
      if (snapshot.run !== undefined && snapshot.run !== null) { this.syncGenerationCapsule(false); }
    } else if (agentId.length > 0) {
      void taskStore.refreshAgentTasks(this.core, agentId);
    }
  }
  recordAsyncTurnError(agentId: string, combined: string): void {
    this.asyncTurnErrorByAgent.set(agentId, combined);
    this.asyncTurnErrorRev += 1;
  }
  hasActiveBackgroundState(agentId: string): boolean {
    return this.bgTracker.resolveAgentBackgroundState(this, agentId) !== null;
  }
  onBackgroundTasksChanged(agentId: string, hadPrevTasks: boolean, hasTasksNow: boolean): void {
    if (hadPrevTasks && !hasTasksNow) {
      this.scheduleTranscriptReconcile(agentId, 40);
    }
    if (this.syncAgentRowWithTranscript(agentId)) {
      this.bumpAvatarMoodRev();
      this.notify();
      this.syncGenerationCapsule(false);
    }
  }

  attachCore(core: IRokCoreServices): void {
    this.core = core;
  }

  requireCore(): IRokCoreServices {
    if (this.core === null) {
      throw new Error('RokCoreServices not attached');
    }
    return this.core;
  }

  syncReactiveSlices(): void {
    const active = this.getActiveAgent();
    this.activeAgentSnapshot = active !== null ? cloneAgent(active) : null;
    const rawEntries = this.transcriptsByAgent.get(this.activeAgentId) ?? [];
    if (rawEntries.length !== this.activeTranscriptEntries.length ||
      (rawEntries.length > 0 && rawEntries[rawEntries.length - 1] !== this.activeTranscriptEntries[this.activeTranscriptEntries.length - 1]) ||
      (rawEntries.length > 0 && rawEntries[0] !== this.activeTranscriptEntries[0])) {
      this.activeTranscriptEntries = rawEntries.slice();
    } else {
      let differs = false;
      for (let i = 0; i < rawEntries.length; i++) {
        if (rawEntries[i] !== this.activeTranscriptEntries[i]) {
          differs = true;
          break;
        }
      }
      if (differs) {
        this.activeTranscriptEntries = rawEntries.slice();
      }
    }
    this.activeHasMore = this.hasMoreByAgent.get(this.activeAgentId) ?? false;
    this.bgTracker.syncBoxHandoffs(this);
  }

  ingestBoxStatus(agentId: string, status: ForeverBoxStatus): void { this.bgTracker.ingestBoxStatus(this, agentId, status); }
  isMemberRole(): boolean { return isMemberRoleStatus(this.hostStatus); }
  isHostModelAdmin(): boolean { return isHostModelAdminStatus(this.hostStatus); }
  isMemberModelScope(): boolean { return isMemberModelScopeStatus(this.hostStatus); }
  canConfigureModels(): boolean { return this.isHostModelAdmin() || this.isMemberModelScope(); }
  getAsyncTurnError(agentId: string): string { void this.asyncTurnErrorRev; return agentId.length > 0 ? (this.asyncTurnErrorByAgent.get(agentId) ?? '') : ''; }
  dismissAsyncTurnError(agentId: string): void { if (agentId.length > 0 && this.asyncTurnErrorByAgent.delete(agentId)) this.asyncTurnErrorRev += 1; }
  handBackBox(agentId: string): Promise<void> { return this.bgTracker.handBackBox(this, agentId); }

  onSettleBoxHandoffConfirmed(agentId: string, requestId: string): void {
    const now = Date.now();
    if (requestId.length > 0) {
      this.endedBoxRequests.set(agentId + '::' + requestId, 'handed_back');
    }
    const entries = this.transcriptsByAgent.get(agentId) ?? [];
    let touched = false;
    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i];
      const request = entry.boxRequestId ?? '';
      if (request.length > 0 && !(entry.boxResolution && entry.boxResolution.length > 0)) {
        this.endedBoxRequests.set(agentId + '::' + request, 'handed_back');
        entry.boxResolution = 'handed_back';
        this.notifyEntryUpdated(agentId, entry);
        touched = true;
      }
    }
    if (touched) {
      this.transcriptsByAgent.set(agentId, entries.slice());
      this.persistTranscriptSnapshot(agentId);
    }
    this.activityByAgent.set(agentId, 'thinking');
    this.pendingTurnUntilByAgent.set(agentId, now + 10000);
    this.happyUntilByAgent.delete(agentId);
    this.completedUntilByAgent.delete(agentId);
    this.errorUntilByAgent.delete(agentId);
    let changed = false;
    const nextAgents: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      if (cur.id === agentId) {
        const copy = cloneAgent(cur);
        copy.pendingActionKind = '';
        copy.handoffReason = '';
        copy.awaitingApproval = false;
        copy.running = true;
        nextAgents.push(copy);
        changed = true;
      } else {
        nextAgents.push(cur);
      }
    }
    if (changed) {
      this.agents = sortAgentRoster(nextAgents);
    }
    this.recomputeAgentAttentionFromTranscript(agentId);
    this.bumpAvatarMoodRev();
    this.notify();
    this.syncGenerationCapsule(true);
  }

  notify(): void {
    this.syncReactiveSlices();
  }

  entryKeyOf(entry: TranscriptEntry): string {
    return computeEntryRenderKey(entry);
  }

  subscribeEntry(agentId: string, entryKey: string, listener: RokEntryStreamListener): void {
    if (agentId.length === 0 || entryKey.length === 0) {
      return;
    }
    const mapKey = agentId + '::' + entryKey;
    const list = this.entryListeners.get(mapKey) ?? [];
    for (let i = 0; i < list.length; i++) {
      if (list[i] === listener) {
        return;
      }
    }
    list.push(listener);
    this.entryListeners.set(mapKey, list);
  }

  unsubscribeEntry(agentId: string, entryKey: string, listener: RokEntryStreamListener): void {
    if (agentId.length === 0 || entryKey.length === 0) {
      return;
    }
    const mapKey = agentId + '::' + entryKey;
    const list = this.entryListeners.get(mapKey);
    if (list === undefined) {
      return;
    }
    const next: Array<RokEntryStreamListener> = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i] !== listener) {
        next.push(list[i]);
      }
    }
    if (next.length === 0) {
      this.entryListeners.delete(mapKey);
    } else {
      this.entryListeners.set(mapKey, next);
    }
  }

  notifyEntryUpdated(agentId: string, entry: TranscriptEntry): void {
    const key = this.entryKeyOf(entry);
    const list = this.entryListeners.get(agentId + '::' + key);
    if (list !== undefined) {
      for (let i = 0; i < list.length; i++) {
        try {
          list[i].onEntryUpdated(entry);
        } catch {}
      }
    }
  }

  getAgentActivityLabel(agentId: string): string { return this.activityLabelByAgent.get(agentId) ?? ''; }
  getAgentLiveToolSteps(agentId: string): Array<string> { return this.moodEngine.getLiveToolSteps(agentId); }
  recordLiveToolStep(agentId: string, rawLabel: string): void { this.moodEngine.recordLiveToolStep(agentId, rawLabel); }
  clearLiveToolSteps(agentId: string): void { this.moodEngine.clearLiveToolSteps(agentId); }

  bumpAvatarMoodRev(): void {
    RokUiStateV2.connect().avatarMoodRev += 1;
  }

  scheduleMoodExpiry(delayMs: number): void {
    this.moodEngine.scheduleMoodExpiry(delayMs, () => {
      this.bumpAvatarMoodRev();
      this.notify();
      this.syncGenerationCapsule(false);
    });
  }

  triggerAgentPoke(agentId: string, happyDurationMs: number = 2600): void {
    if (agentId.length === 0) {
      return;
    }
    const now = Date.now();
    this.pokeAtMsByAgent.set(agentId, now);
    const curState = this.getAgentAvatarState(agentId);
    if (curState !== 'error' && curState !== 'waiting') {
      this.happyUntilByAgent.set(agentId, now + happyDurationMs);
      this.scheduleMoodExpiry(happyDurationMs + 80);
    }
    this.bumpAvatarMoodRev();
  }

  getAgentPokeStartSec(agentId: string): number {
    if (agentId.length === 0) {
      return -10.0;
    }
    const ms = this.pokeAtMsByAgent.get(agentId) ?? 0;
    return ms > 0 ? (ms / 1000.0) : -10.0;
  }

  inferStreamingPhaseFromEntry(entry: TranscriptEntry): string {
    return this.moodEngine.inferStreamingPhaseFromEntry(entry);
  }

  entryNeedsUserAttention(entry: TranscriptEntry): boolean {
    return this.moodEngine.entryNeedsUserAttention(entry);
  }

  getAgentAvatarState(agentId: string): string {
    return this.moodEngine.resolveAgentAvatarState(
      agentId,
      this.agents,
      this.transcriptsByAgent.get(agentId),
      this.hasActiveBackgroundState(agentId),
      this.connection.token.length > 0,
      this.transportState
    );
  }

  setViewingChatAgent(agentId: string): void {
    const prevViewing = this.viewingChatAgentId;
    this.viewingChatAgentId = agentId;
    this.core?.setViewingChat(agentId);
    if (agentId.length > 0) {
      this.markConversationReadNow(agentId);
      if (this.core !== null) {
        void this.core.activateAgentSession(agentId);
      }
      this.probeBackgroundTasksForAgent(agentId, true);
    } else if (prevViewing.length > 0) {
      if (this.syncAgentRowWithTranscript(prevViewing)) {
        this.notify();
      }
    }
  }

  computeAgentUnreadSig(agentId: string, previewText: string): string {
    return this.readStore.computeAgentUnreadSig(this.transcriptsByAgent.get(agentId), previewText);
  }

  markConversationReadNow(agentId: string): void {
    if (agentId.length === 0) {
      return;
    }
    let stampMs = Date.now();
    let previewText = '';
    this.localUnreadByAgent.set(agentId, 0);
    let changed = false;
    const nextAgents: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      if (cur.id === agentId) {
        previewText = cur.lastMessagePreview;
        if (cur.updatedAtMs > stampMs) {
          stampMs = cur.updatedAtMs;
        }
        if (cur.unreadCount !== 0) {
          const copy = cloneAgent(cur);
          copy.unreadCount = 0;
          nextAgents.push(copy);
          changed = true;
        } else {
          nextAgents.push(cur);
        }
      } else {
        nextAgents.push(cur);
      }
    }
    if (changed) {
      this.agents = nextAgents;
    }
    this.readAtMsByAgent.set(agentId, stampMs);
    const sig = this.computeAgentUnreadSig(agentId, previewText);
    if (sig.length > 0) {
      this.readSigByAgent.set(agentId, sig);
    }
    void this.persistReadState();
    this.schedulePersistAgentsCache();
    if (this.core !== null) {
      void this.core.markAgentRead(agentId);
    }
    if (changed) {
      this.notify();
    }
    void this.syncWidgetCards();
  }

  private loadPersistedReadState(): Promise<void> { return this.readStore.loadPersistedReadState(this.appContext); }
  persistReadState(): Promise<void> { return this.readStore.persistReadState(this.appContext); }
  private loadPersistedLocalAnswers(): Promise<void> { return this.readStore.loadPersistedLocalAnswers(this.appContext); }
  private persistLocalAnswers(): Promise<void> { return this.readStore.persistLocalAnswers(this.appContext); }
  applyLocalResolutionsToEntry(agentId: string, entry: TranscriptEntry, prev?: TranscriptEntry): void { this.readStore.applyLocalResolutionsToEntry(agentId, entry, prev); }
  noteHostBoxResolution(agentId: string, entry: TranscriptEntry): void { this.readStore.noteHostBoxResolution(agentId, entry); }

  private recomputeAgentAttentionFromTranscript(agentId: string): void {
    const entries = this.transcriptsByAgent.get(agentId) ?? [];
    const flags = scanTranscriptAttentionFlags(entries);
    if (!flags.hasPendingApproval && !flags.hasPendingHandoff) {
      if ((this.activityByAgent.get(agentId) ?? '') === 'waiting') {
        this.activityByAgent.delete(agentId);
      }
      const nextAgents: Array<RokAgentSummary> = [];
      let changed = false;
      for (let i = 0; i < this.agents.length; i++) {
        const cur = this.agents[i];
        if (cur.id === agentId && (cur.awaitingApproval || (cur.pendingActionKind ?? '').length > 0)) {
          const copy = cloneAgent(cur);
          copy.awaitingApproval = false;
          copy.pendingActionKind = '';
          copy.handoffReason = '';
          nextAgents.push(copy);
          changed = true;
        } else {
          nextAgents.push(cur);
        }
      }
      if (changed) {
        this.agents = nextAgents;
      }
    }
  }

  recordLocalApprovalResolution(agentId: string, entryId: string, approvalId: string, resolution: string): void {
    if (agentId.length === 0) {
      return;
    }
    const settled = normalizeApprovalStatus(resolution);
    if (!isSettledApprovalStatus(settled)) {
      return;
    }
    if (approvalId.length > 0) {
      this.localApprovalAnswers.set(agentId + '::req::' + approvalId, settled);
    }
    if (entryId.length > 0) {
      this.localApprovalAnswers.set(agentId + '::entry::' + entryId, settled);
    }
    void this.persistLocalAnswers();

    const existing = this.transcriptsByAgent.get(agentId);
    if (existing !== undefined && existing.length > 0) {
      const next: Array<TranscriptEntry> = [];
      let updatedEntry: TranscriptEntry | null = null;
      for (let i = 0; i < existing.length; i++) {
        const item = existing[i];
        let matched = false;
        if (entryId.length > 0 && item.id === entryId) {
          matched = true;
        } else if (approvalId.length > 0) {
          for (let t = 0; t < item.toolCalls.length; t++) {
            if (item.toolCalls[t].approvalId === approvalId) {
              matched = true;
              break;
            }
          }
        }
        if (matched && item.toolCalls.length > 0) {
          const nextCalls: Array<TranscriptToolCall> = [];
          for (let t = 0; t < item.toolCalls.length; t++) {
            const tc = item.toolCalls[t];
            const hit = (approvalId.length > 0 && tc.approvalId === approvalId) ||
              (approvalId.length === 0 && tc.status === 'awaiting_approval') ||
              (entryId.length > 0 && item.id === entryId && tc.status === 'awaiting_approval');
            if (hit) {
              if (tc.approvalId.length > 0) {
                this.localApprovalAnswers.set(agentId + '::req::' + tc.approvalId, settled);
              }
              const clonedTc = cloneToolCall(tc);
              clonedTc.status = settled;
              nextCalls.push(clonedTc);
            } else {
              nextCalls.push(tc);
            }
          }
          const clonedEntry = cloneEntry(item);
          clonedEntry.toolCalls = nextCalls;
          next.push(clonedEntry);
          updatedEntry = clonedEntry;
        } else {
          next.push(item);
        }
      }
      if (updatedEntry !== null) {
        this.transcriptsByAgent.set(agentId, next);
        this.notifyEntryUpdated(agentId, updatedEntry);
        this.persistTranscriptSnapshot(agentId);
      }
    }

    this.recomputeAgentAttentionFromTranscript(agentId);
    this.bumpAvatarMoodRev();
    this.notify();
    this.syncGenerationCapsule(false);
  }

  markAgentResumingAfterCard(agentId: string, activityLabel: string = '', holdMs: number = 25000): void {
    if (agentId.length === 0) {
      return;
    }
    const now = Date.now();
    const until = now + Math.max(4000, holdMs);
    this.pendingTurnUntilByAgent.set(agentId, until);
    this.activityByAgent.set(agentId, 'thinking');
    if (activityLabel.length > 0) {
      this.activityLabelByAgent.set(agentId, activityLabel);
    }
    this.happyUntilByAgent.delete(agentId);
    this.completedUntilByAgent.delete(agentId);
    this.errorUntilByAgent.delete(agentId);

    let changed = false;
    const nextAgents: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      if (cur.id === agentId) {
        const copy = cloneAgent(cur);
        copy.running = true;
        copy.awaitingApproval = false;
        copy.pendingActionKind = '';
        copy.handoffReason = '';
        nextAgents.push(copy);
        changed = true;
      } else {
        nextAgents.push(cur);
      }
    }
    if (changed) {
      this.agents = sortAgentRoster(nextAgents);
    }
    this.bumpAvatarMoodRev();
    this.notify();
    this.syncGenerationCapsule(true);
    this.schedulePostTurnBackgroundProbes(agentId);

    const prevTimer = this.pendingTurnReconcileTimers.get(agentId);
    if (prevTimer !== undefined) {
      clearTimeout(prevTimer);
    }
    const tid = setTimeout(() => {
      this.pendingTurnReconcileTimers.delete(agentId);
      if ((this.pendingTurnUntilByAgent.get(agentId) ?? 0) === until) {
        this.pendingTurnUntilByAgent.delete(agentId);
        if (this.activityLabelByAgent.get(agentId) === activityLabel) {
          this.activityLabelByAgent.delete(agentId);
        }
        void this.refreshAgents();
        void this.refreshTranscript(agentId);
      }
    }, Math.max(4000, holdMs) + 600);
    this.pendingTurnReconcileTimers.set(agentId, tid);
  }

  clearCardActionProgress(agentId: string): void {
    if (agentId.length === 0) {
      return;
    }
    const prevTimer = this.pendingTurnReconcileTimers.get(agentId);
    if (prevTimer !== undefined) {
      clearTimeout(prevTimer);
      this.pendingTurnReconcileTimers.delete(agentId);
    }
    this.pendingTurnUntilByAgent.delete(agentId);
    this.activityLabelByAgent.delete(agentId);
    this.activityByAgent.delete(agentId);
    let changed = false;
    const nextAgents: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      if (cur.id === agentId && cur.running) {
        const copy = cloneAgent(cur);
        copy.running = false;
        nextAgents.push(copy);
        changed = true;
      } else {
        nextAgents.push(cur);
      }
    }
    if (changed) {
      this.agents = sortAgentRoster(nextAgents);
    }
    this.recomputeAgentAttentionFromTranscript(agentId);
    this.bumpAvatarMoodRev();
    this.notify();
    this.syncGenerationCapsule(true);
  }

  recordLocalCardResolution(agentId: string, entryId: string, kind: string, value: string): void {
    if (agentId.length === 0 || entryId.length === 0 || kind.length === 0) {
      return;
    }
    this.localCardAnswers.set(agentId + '::' + entryId + '::' + kind, value.length > 0 ? value : 'resolved');
    void this.persistLocalAnswers();
    const existing = this.transcriptsByAgent.get(agentId);
    if (existing !== undefined) {
      const next: Array<TranscriptEntry> = [];
      let updated: TranscriptEntry | null = null;
      for (let i = 0; i < existing.length; i++) {
        const item = existing[i];
        if (item.id === entryId) {
          this.applyLocalResolutionsToEntry(agentId, item);
          updated = item;
        }
        next.push(item);
      }
      if (updated !== null) {
        this.transcriptsByAgent.set(agentId, next);
        this.notifyEntryUpdated(agentId, updated);
        this.persistTranscriptSnapshot(agentId);
      }
    }
    this.recomputeAgentAttentionFromTranscript(agentId);
    this.bumpAvatarMoodRev();
    this.notify();
    this.syncGenerationCapsule(false);
  }

  onAppResumed(): void {
    if (this.settings.biometricLockEnabled && this.backgroundEnteredAtMs > 0) {
      const graceMs = this.settings.autoLockGraceMs ?? 0;
      if (Date.now() - this.backgroundEnteredAtMs >= graceMs) {
        this.appUnlocked = false;
      }
    }
    this.backgroundEnteredAtMs = 0;
    if (this.core === null || this.connection.token.length === 0) {
      return;
    }
    this.inFlightRoster = false;
    this.inFlightTranscript.clear();
    void this.refreshAgents();
    if (this.activeAgentId.length > 0) {
      void this.refreshTranscript(this.activeAgentId);
      this.probeBackgroundTasksForAgent(this.activeAgentId, true);
      void RokTaskAndProactiveStore.connect().refreshAgentTasks(this.core, this.activeAgentId);
    }
    if (this.viewingChatAgentId.length > 0 && this.appUnlocked) {
      this.markConversationReadNow(this.viewingChatAgentId);
    }
    this.ensureBackgroundWatchdog();
  }

  onAppEnteringBackground(): void {
    this.backgroundEnteredAtMs = Date.now();
    if (this.settings.biometricLockEnabled && (this.settings.autoLockGraceMs ?? 0) <= 0) {
      this.appUnlocked = false;
    }
    this.bgTracker.stopWatchdog();
    this.syncGenerationCapsule(true);
  }

  manualReconnectNow(): void {
    if (this.core === null || this.connection.token.length === 0) {
      return;
    }
    this.transportState = 'reconnecting';
    this.inFlightRoster = false;
    this.inFlightTranscript.clear();
    this.bumpAvatarMoodRev();
    this.notify();
    this.core.reconnectRealtimeStreams(0);
    void this.refreshAgents();
    if (this.activeAgentId.length > 0) {
      void this.refreshTranscript(this.activeAgentId);
    }
    void this.refreshStatusAndProfile();
  }

  isActivelyReadingAgent(agentId: string): boolean {
    if (agentId.length === 0) {
      return false;
    }
    return RokUiStateV2.connect().appInForeground && this.viewingChatAgentId === agentId;
  }

  getLiveCapsuleSnapshot(): LiveCapsuleSnapshot | null {
    const snap = this.moodEngine.buildLiveCapsuleSnapshot(this.agents, this.activeAgentId, this.transcriptsByAgent);
    const ts = RokTaskAndProactiveStore.connect();
    return snap === null ? null : applyRunPlanToCapsule(snap, ts.runForAgent(snap.agentId), ts.runTodoForAgent(snap.agentId));
  }

  syncGenerationCapsule(force: boolean): void {
    if (this.core === null) {
      return;
    }
    if (!this.settings.liveViewEnabled) {
      if (!this.core.isVoiceRunning()) {
        void LiveViewController.stopCapsule(this.appContext);
      }
      return;
    }
    if (this.core.isVoiceRunning()) {
      return;
    }
    const snap = this.getLiveCapsuleSnapshot();
    if (snap === null) {
      void LiveViewController.stopCapsule(this.appContext);
      return;
    }
    void LiveViewController.publishVoiceOrTaskCapsule(
      this.appContext,
      snap.agentName || 'RokBot',
      snap.detail,
      snap.agentId,
      snap.progress,
      force || snap.mood === 'happy' || snap.mood === 'error',
      snap.tag,
      snap.accentHex
    );
  }

  private maybePublishReplyNotification(
    agentId: string,
    title: string,
    body: string,
    dedupeKey: string
  ): void {
    this.notificationDeduper.maybePublish(
      this.core,
      agentId,
      title,
      body,
      dedupeKey,
      this.isActivelyReadingAgent(agentId),
      this.settings.biometricLockEnabled && !this.appUnlocked
    );
  }

  peekCachedAttachmentDataUrl(rawUrlOrPath: string, agentId: string): string {
    if (this.core === null || rawUrlOrPath.length === 0) {
      return '';
    }
    try {
      return this.core.peekAttachmentDataUrl(rawUrlOrPath, agentId);
    } catch {
      return '';
    }
  }

  schedulePersistAgentsCache(): void {
    if (this.core === null || this.agents.length === 0) {
      return;
    }
    if (this.rosterPersistTimer !== -1) {
      clearTimeout(this.rosterPersistTimer);
    }
    this.rosterPersistTimer = setTimeout(() => {
      this.rosterPersistTimer = -1;
      if (this.core !== null && this.agents.length > 0) {
        void this.core.saveCachedAgents(this.agents);
      }
    }, 180);
  }

  persistTranscriptSnapshot(agentId: string): void {
    if (this.core === null || agentId.length === 0) {
      return;
    }
    const existing = this.transcriptsByAgent.get(agentId);
    if (existing === undefined) {
      return;
    }
    const settled: Array<TranscriptEntry> = [];
    for (let i = 0; i < existing.length; i++) {
      if (!existing[i].streaming) {
        settled.push(existing[i]);
      }
    }
    const windowEntries = settled.length > 60 ? settled.slice(settled.length - 60) : settled;
    const page: TranscriptWindowPage = {
      entries: windowEntries,
      nextBeforeSeq: this.nextSeqByAgent.get(agentId) ?? (windowEntries.length > 0 ? windowEntries[0].seq : 0),
      hasMore: (this.hasMoreByAgent.get(agentId) ?? false) || settled.length > 60
    };
    void this.core.saveCachedTranscript(agentId, page);
  }

  private async preloadCachedTranscriptForAgent(agentId: string): Promise<boolean> {
    if (agentId.length === 0 || this.core === null) {
      return false;
    }
    if (this.transcriptsByAgent.has(agentId)) {
      return true;
    }
    try {
      const cachedPage = await this.core.loadCachedTranscript(agentId);
      if (cachedPage.entries.length > 0 && !this.transcriptsByAgent.has(agentId)) {
        const stamped = stampTranscriptEntriesRenderKeys(agentId, [], cachedPage.entries);
        for (let i = 0; i < stamped.length; i++) {
          this.applyLocalResolutionsToEntry(agentId, stamped[i]);
        }
        this.transcriptsByAgent.set(agentId, stamped);
        this.hasMoreByAgent.set(agentId, cachedPage.hasMore);
        this.nextSeqByAgent.set(agentId, cachedPage.nextBeforeSeq);
        return true;
      }
    } catch {}
    return false;
  }

  private async preloadAllCachedTranscripts(list: Array<RokAgentSummary>): Promise<void> {
    const tasks: Array<Promise<boolean>> = [];
    const count = Math.min(list.length, 24);
    for (let i = 0; i < count; i++) {
      tasks.push(this.preloadCachedTranscriptForAgent(list[i].id));
    }
    if (tasks.length > 0) {
      await Promise.all(tasks);
    }
    const warmCount = Math.min(list.length, 3);
    for (let j = 0; j < warmCount; j++) {
      const aid = list[j].id;
      const entries = this.transcriptsByAgent.get(aid);
      if (entries !== undefined && entries.length > 0) {
        warmInlineWebCardsForEntries(aid, entries, 8);
      }
    }
  }

  async warmAllBotTranscriptsInBackground(): Promise<void> {
    if (this.warmingTranscripts || this.core === null) {
      return;
    }
    this.warmingTranscripts = true;
    try {
      const snapshot: Array<string> = [];
      const count = Math.min(this.agents.length, 15);
      for (let i = 0; i < count; i++) {
        snapshot.push(this.agents[i].id);
      }
      for (let i = 0; i < snapshot.length; i++) {
        const aid = snapshot[i];
        if (!this.transcriptsByAgent.has(aid)) {
          const hit = await this.preloadCachedTranscriptForAgent(aid);
          if (hit) {
            if (this.syncAgentRowWithTranscript(aid) || aid === this.activeAgentId) {
              this.notify();
            }
            continue;
          }
          if (this.transportState === 'online') {
            await this.refreshTranscript(aid);
          }
        }
      }
    } catch {} finally {
      this.warmingTranscripts = false;
    }
  }

  async bootstrap(context: common.Context): Promise<boolean> {
    this.appContext = context;
    const core = this.requireCore();
    await core.init(context);
    this.settings = await core.loadAppSettings();
    this.settings.avatarStyle = normalizeAvatarStyle(this.settings.avatarStyle);
    const ui = RokUiStateV2.connect();
    ui.avatarStyle = this.settings.avatarStyle;
    ui.themeMode = this.settings.themeMode;
    ui.appLanguage = this.settings.language;
    ui.recomputeEffectiveDark();
    RokLocaleManager.setLanguageMode(this.settings.language);
    this.appUnlocked = !this.settings.biometricLockEnabled;

    this.connection = await core.loadConnection();
    await this.loadPersistedReadState();
    await this.loadPersistedLocalAnswers();
    const cached = await core.loadCachedAgents();
    if (cached.length > 0) {
      for (let i = 0; i < cached.length; i++) {
        if (cached[i].pinned) {
          this.localPinnedByAgent.set(cached[i].id, true);
        }
        const readAt = this.readAtMsByAgent.get(cached[i].id) ?? 0;
        if (readAt > 0 && cached[i].updatedAtMs <= readAt + 1500) {
          cached[i].unreadCount = 0;
        }
      }
      this.agents = sortAgentRoster(cached);
      if (this.activeAgentId.length === 0) {
        this.activeAgentId = this.agents[0].id;
      }
      await this.preloadAllCachedTranscripts(this.agents);
      this.syncAllAgentsWithTranscripts();
    }
    this.notify();

    if (this.connection.token.length === 0) {
      return false;
    }
    void this.connectSession();
    return true;
  }

  async connectSession(): Promise<boolean> {
    const core = this.requireCore();
    try {
      this.transportState = 'connecting';
      this.notify();
      await core.ensureTransportReady();
      this.connection = await core.loadConnection();

      const streamCb: StreamCallbacks = {
        onStateChanged: (st: TransportState) => {
          const prev = this.transportState;
          this.transportState = st;
          this.bumpAvatarMoodRev();
          this.notify();
          if (st === 'online' && prev !== 'online') {
            RokUiStateV2.connect().onlineSeq += 1;
            this.inFlightRoster = false;
            this.inFlightTranscript.clear();
            void this.refreshAgents();
            if (this.activeAgentId.length > 0) {
              if (this.core !== null) {
                void this.core.activateAgentSession(this.activeAgentId);
              }
              this.scheduleTranscriptReconcile(this.activeAgentId, 60);
              this.probeBackgroundTasksForAgent(this.activeAgentId, true);
              void RokTaskAndProactiveStore.connect().refreshAgentTasks(this.core, this.activeAgentId);
            }
            void this.refreshStatusAndProfile();
            void this.syncPushRegistrationOnConnect();
          }
          void this.syncWidgetCards();
        },
        onEventFrame: (frame: SseFrame) => {
          processRealtimeSseFrame(this, frame);
        },
        onNotificationFrame: (title: string, body: string, agentId: string, eventId: string) => {
          this.maybePublishReplyNotification(agentId, title, body, eventId);
          if (agentId.length > 0) {
            if (agentId === this.activeAgentId || agentId === this.viewingChatAgentId) {
              this.scheduleTranscriptReconcile(agentId, 60);
              this.probeBackgroundTasksForAgent(agentId, true);
            } else {
              void this.refreshAgents();
              if (this.transcriptsByAgent.has(agentId)) {
                this.scheduleTranscriptReconcile(agentId, 180);
              }
            }
          }
        },
        onUnauthorized: () => {
          this.transportState = 'unauthorized';
          this.bumpAvatarMoodRev();
          this.notify();
        }
      };
      core.startRealtimeStreams(streamCb);

      await this.refreshAgents();
      if (this.activeAgentId.length > 0 && !(this.getActiveAgent()?.isGroup ?? false)) {
        void core.getForeverBoxViewer(this.activeAgentId, false)
          .then((boxSt: ForeverBoxStatus): void => { this.ingestBoxStatus(this.activeAgentId, boxSt); })
          .catch((): void => {});
      }
      void this.refreshStatusAndProfile();
      void this.syncPushRegistrationOnConnect();
      return true;
    } catch {
      this.transportState = 'disconnected';
      this.bumpAvatarMoodRev();
      this.notify();
      return false;
    }
  }

  async refreshStatusAndProfile(): Promise<void> {
    const core = this.requireCore();
    try {
      const st = await core.getLocalStatus();
      if (st.ok) {
        this.hostStatus = st;
        this.needsModelBannerVisible = st.needsModel && this.canConfigureModels();
      }
    } catch {}
    try {
      const nextProfile = await core.getUserProfile();
      const profileVisualChanged = nextProfile.userName !== this.profile.userName ||
        nextProfile.avatarDataUrl !== this.profile.avatarDataUrl;
      this.profile = nextProfile;
      if (profileVisualChanged) {
        RokUiStateV2.connect().agentsRev += 1;
      }
    } catch {}
    this.notify();
    void RokAccountAndPermissionStore.connect().refreshAccounts(core);
    void RokAccountAndPermissionStore.connect().refreshSidebarSections(core);
    void this.syncWidgetCards();
  }

  resetForAccountSwitch(nextConn: ConnectionRecord): void {
    this.connection = nextConn;
    this.agents = [];
    this.activeAgentId = '';
    this.viewingChatAgentId = '';
    this.transcriptsByAgent.clear();
    this.syncedTranscriptAgents.clear();
    this.voiceHydrator.clear();
    this.boxHandoffs.clear();
    this.foreverBoxByAgent.clear();
    this.cachedModelConfig = null;
    this.cachedUsageSummary = null;
    this.transportState = nextConn.token.length > 0 ? 'connecting' : 'disconnected';
    this.notify();
  }

  async syncPushRegistrationOnConnect(): Promise<void> {
    if (this.inFlightPushSync || this.core === null || this.connection.token.length === 0) {
      return;
    }
    this.inFlightPushSync = true;
    try {
      const cfg = await this.core.getPushConfig();
      await this.core.savePushConfig(cfg);
    } catch {} finally {
      this.inFlightPushSync = false;
    }
  }

  async refreshAgents(): Promise<void> {
    if (this.inFlightRoster) {
      this.queuedRoster = true;
      return;
    }
    this.inFlightRoster = true;
    const core = this.requireCore();
    try {
      const list = await core.listAgents();
      this.agents = this.mergeAgentAvatars(list);
      await this.preloadAllCachedTranscripts(this.agents);
      this.syncAllAgentsWithTranscripts();
      this.schedulePersistAgentsCache();
      if (this.activeAgentId.length === 0 && this.agents.length > 0) {
        if (this.viewingChatAgentId.length > 0) {
          await this.selectAgent(this.agents[0].id);
        } else {
          this.activeAgentId = this.agents[0].id;
          void this.refreshTranscript(this.agents[0].id);
        }
      } else if (this.activeAgentId.length > 0) {
        void this.refreshTranscript(this.activeAgentId);
      }
      this.notify();
      void this.syncWidgetCards();
      void this.warmAllBotTranscriptsInBackground();
    } catch {
      this.notify();
    } finally {
      this.inFlightRoster = false;
      if (this.queuedRoster) {
        this.queuedRoster = false;
        void this.refreshAgents();
      }
    }
  }

  private deriveTranscriptSummary(agentId: string): DerivedTranscriptSummary | null {
    return deriveTranscriptSummaryFromEntries(this.transcriptsByAgent.get(agentId));
  }

  applyBackgroundStateToAgent(target: RokAgentSummary, prev?: RokAgentSummary): void {
    this.bgTracker.applyBackgroundStateToAgent(this, target, prev);
  }

  schedulePostTurnBackgroundProbes(agentId: string): void {
    this.bgTracker.schedulePostTurnBackgroundProbes(this, agentId);
  }

  probeBackgroundTasksForAgent(agentId: string, force: boolean = false): void {
    this.bgTracker.probeBackgroundTasksForAgent(this, agentId, force);
  }

  ensureBackgroundWatchdog(): void {
    this.bgTracker.ensureBackgroundWatchdog(this);
  }

  applyTranscriptSummaryToAgent(target: RokAgentSummary, prev?: RokAgentSummary): void {
    this.applyBackgroundStateToAgent(target, prev);
    if (prev !== undefined) {
      if (target.lastMessagePreview.length === 0 && prev.lastMessagePreview.length > 0) {
        target.lastMessagePreview = prev.lastMessagePreview;
      } else if (prev.updatedAtMs > target.updatedAtMs && prev.lastMessagePreview.length > 0) {
        target.lastMessagePreview = prev.lastMessagePreview;
        target.updatedAtMs = prev.updatedAtMs;
      } else if (prev.lastMessagePreview.length > 0 &&
        target.lastMessagePreview.length > 0 &&
        previewsRepresentSameMessage(prev.lastMessagePreview, target.lastMessagePreview) &&
        hasInlineMarkdownFormatting(prev.lastMessagePreview) &&
        !hasInlineMarkdownFormatting(target.lastMessagePreview)) {
        target.lastMessagePreview = prev.lastMessagePreview;
      }
    }
    const entries = this.transcriptsByAgent.get(target.id);
    const derived = deriveTranscriptSummaryFromEntries(entries);
    if (derived === null) {
      return;
    }
    const isLiveSynced = this.syncedTranscriptAgents.has(target.id);
    const isCurrentOrRunning = target.id === this.activeAgentId ||
      target.id === this.viewingChatAgentId ||
      target.running;
    const hostHasNewerUnseen = !target.running &&
      target.updatedAtMs > derived.updatedAtMs + 500 &&
      target.lastMessagePreview.length > 0 &&
      !transcriptEntriesContainPreview(entries, target.lastMessagePreview);
    if (hostHasNewerUnseen) {
      if (isLiveSynced || this.transportState === 'online') {
        this.scheduleTranscriptReconcile(target.id, 80);
      }
    } else if (derived.updatedAtMs >= target.updatedAtMs ||
      target.lastMessagePreview.length === 0 ||
      transcriptEntriesContainPreview(entries, target.lastMessagePreview) ||
      (isLiveSynced && isCurrentOrRunning)) {
      target.lastMessagePreview = derived.preview;
      if (derived.updatedAtMs > target.updatedAtMs) {
        target.updatedAtMs = derived.updatedAtMs;
      }
    } else if (isLiveSynced && target.updatedAtMs > derived.updatedAtMs) {
      this.scheduleTranscriptReconcile(target.id, 120);
    }
  }

  syncAgentRowWithTranscript(agentId: string, clearIfEmpty: boolean = false): boolean {
    if (agentId.length === 0 || this.agents.length === 0) {
      return false;
    }
    const entries = this.transcriptsByAgent.get(agentId);
    const derived = deriveTranscriptSummaryFromEntries(entries);
    const readingNow = this.isActivelyReadingAgent(agentId);
    let changed = false;
    const nextList: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      if (cur.id !== agentId) {
        nextList.push(cur);
        continue;
      }
      let nextPreview = cur.lastMessagePreview;
      let nextUpdated = cur.updatedAtMs;
      const nextUnread = readingNow ? 0 : cur.unreadCount;
      if (clearIfEmpty && derived === null) {
        nextPreview = '';
      } else if (derived !== null) {
        if (derived.updatedAtMs >= cur.updatedAtMs ||
          cur.lastMessagePreview.length === 0 ||
          this.syncedTranscriptAgents.has(agentId) ||
          transcriptEntriesContainPreview(entries, cur.lastMessagePreview)) {
          nextPreview = derived.preview;
          if (derived.updatedAtMs > nextUpdated) {
            nextUpdated = derived.updatedAtMs;
          }
        }
      }
      const nextCopy = cloneAgent(cur);
      this.applyBackgroundStateToAgent(nextCopy, cur);
      const bgChanged = (nextCopy.backgroundRunning === true) !== (cur.backgroundRunning === true) ||
        (nextCopy.backgroundTaskLabel ?? '') !== (cur.backgroundTaskLabel ?? '') ||
        (nextCopy.backgroundSubagentType ?? '') !== (cur.backgroundSubagentType ?? '');
      if (nextPreview !== cur.lastMessagePreview || nextUpdated !== cur.updatedAtMs || nextUnread !== cur.unreadCount || bgChanged) {
        nextCopy.lastMessagePreview = nextPreview;
        nextCopy.updatedAtMs = nextUpdated;
        nextCopy.unreadCount = nextUnread;
        if (!nextCopy.running && nextCopy.backgroundRunning !== true && (this.activityByAgent.get(agentId) ?? '') === 'working') {
          this.activityByAgent.delete(agentId);
        }
        nextList.push(nextCopy);
        changed = true;
      } else {
        nextList.push(cur);
      }
    }
    if (changed) {
      this.agents = sortAgentRoster(nextList);
      this.schedulePersistAgentsCache();
      this.ensureBackgroundWatchdog();
    }
    return changed;
  }

  private syncAllAgentsWithTranscripts(): void {
    if (this.agents.length === 0) {
      return;
    }
    let changed = false;
    const nextList: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      const copy = cloneAgent(cur);
      this.applyTranscriptSummaryToAgent(copy, cur);
      const bgDiff = (copy.backgroundRunning === true) !== (cur.backgroundRunning === true) ||
        (copy.backgroundSubagentType ?? '') !== (cur.backgroundSubagentType ?? '');
      if (copy.lastMessagePreview !== cur.lastMessagePreview || copy.updatedAtMs !== cur.updatedAtMs || bgDiff) {
        nextList.push(copy);
        changed = true;
      } else {
        nextList.push(cur);
      }
    }
    if (changed) {
      this.agents = sortAgentRoster(nextList);
    }
    this.ensureBackgroundWatchdog();
  }

  mergeAgentAvatars(incoming: Array<RokAgentSummary>): Array<RokAgentSummary> {
    const prevById: Map<string, RokAgentSummary> = new Map<string, RokAgentSummary>();
    for (let i = 0; i < this.agents.length; i++) {
      prevById.set(this.agents[i].id, this.agents[i]);
    }
    const merged: Array<RokAgentSummary> = [];
    for (let i = 0; i < incoming.length; i++) {
      const item = incoming[i];
      const prev = prevById.get(item.id);
      if (prev !== undefined && item.avatarDataUrl.length === 0 && prev.avatarDataUrl.length > 0 &&
        (item.avatarUrl.length === 0 || item.avatarUrl === prev.avatarUrl)) {
        item.avatarDataUrl = prev.avatarDataUrl;
      }
      if (prev !== undefined && item.isGroup && item.memberIds.length === 0 && prev.memberIds.length > 0) {
        item.memberIds = prev.memberIds.slice();
      }
      if ((this.pendingTurnUntilByAgent.get(item.id) ?? 0) > Date.now()) {
        item.running = true;
      }
      if (this.localPinnedByAgent.has(item.id)) {
        item.pinned = this.localPinnedByAgent.get(item.id) ?? item.pinned;
      }
      this.applyTranscriptSummaryToAgent(item, prev);
      if (this.isActivelyReadingAgent(item.id)) {
        item.unreadCount = 0;
        this.localUnreadByAgent.set(item.id, 0);
      } else if (item.unreadCount === 0) {
        this.localUnreadByAgent.set(item.id, 0);
      } else if (this.readAtMsByAgent.has(item.id)) {
        const readAt = this.readAtMsByAgent.get(item.id) ?? 0;
        const readSig = this.readSigByAgent.get(item.id) ?? '';
        const currentSig = this.computeAgentUnreadSig(item.id, item.lastMessagePreview);
        const trackedUnread = this.localUnreadByAgent.get(item.id) ?? 0;
        if (item.updatedAtMs <= readAt + 1500 || (readSig.length > 0 && currentSig.length > 0 && readSig === currentSig && trackedUnread === 0)) {
          item.unreadCount = 0;
          this.localUnreadByAgent.set(item.id, 0);
        } else {
          item.unreadCount = trackedUnread > 0 ? trackedUnread : Math.min(item.unreadCount, 1);
        }
      }
      merged.push(item);
    }
    return sortAgentRoster(merged);
  }

  async selectAgent(agentId: string): Promise<void> {
    if (agentId.length === 0) {
      return;
    }
    this.activeAgentId = agentId;
    this.markConversationReadNow(agentId);
    if (this.core !== null) {
      void this.core.activateAgentSession(agentId);
    }
    this.notify();
    if (!this.transcriptsByAgent.has(agentId)) {
      const hit = await this.preloadCachedTranscriptForAgent(agentId);
      if (hit) {
        this.notify();
      }
    }
    const currentEntries = this.transcriptsByAgent.get(agentId);
    if (currentEntries !== undefined && currentEntries.length > 0) {
      warmInlineWebCardsForEntries(agentId, currentEntries, 12);
    }
    void this.refreshTranscript(agentId);
    this.probeBackgroundTasksForAgent(agentId, true);
    this.schedulePostTurnBackgroundProbes(agentId);
    void RokTaskAndProactiveStore.connect().refreshAgentTasks(this.core, agentId);
  }

  async refreshTranscript(agentId: string): Promise<void> {
    if (agentId.length === 0) {
      return;
    }
    if (this.inFlightTranscript.has(agentId)) {
      this.queuedTranscript.add(agentId);
      return;
    }
    this.inFlightTranscript.add(agentId);
    const core = this.requireCore();
    try {
      const page = await core.getTranscriptWindow(agentId, 60, 0);
      const existing = this.transcriptsByAgent.get(agentId) ?? [];
      const merged = this.mergeWindowWithLiveState(agentId, existing, page.entries);
      this.transcriptsByAgent.set(agentId, merged);
      if (agentId === this.activeAgentId || agentId === this.viewingChatAgentId) {
        warmInlineWebCardsForEntries(agentId, merged, 12);
      } else if (merged.length > 0) {
        warmInlineWebCardsForEntries(agentId, merged, 4);
      }
      this.syncedTranscriptAgents.add(agentId);
      this.hasMoreByAgent.set(agentId, page.hasMore);
      this.nextSeqByAgent.set(agentId, page.nextBeforeSeq);
      this.syncAgentRowWithTranscript(agentId);
      this.probeBackgroundTasksForAgent(agentId);
      this.persistTranscriptSnapshot(agentId);
      if (this.isActivelyReadingAgent(agentId)) {
        let previewText = '';
        for (let i = 0; i < this.agents.length; i++) {
          if (this.agents[i].id === agentId) {
            previewText = this.agents[i].lastMessagePreview;
            break;
          }
        }
        this.localUnreadByAgent.set(agentId, 0);
        const sig = this.computeAgentUnreadSig(agentId, previewText);
        if (sig.length > 0) {
          this.readSigByAgent.set(agentId, sig);
        }
        this.readAtMsByAgent.set(agentId, Date.now());
        void this.persistReadState();
      }
      this.notify();
    } catch {} finally {
      this.inFlightTranscript.delete(agentId);
      if (this.queuedTranscript.has(agentId)) {
        this.queuedTranscript.delete(agentId);
        void this.refreshTranscript(agentId);
      }
    }
  }

  removeTranscriptEntriesLocally(agentId: string, deletedIds: Array<string>): void {
    if (agentId.length === 0 || deletedIds.length === 0) {
      return;
    }
    const drop = new Set<string>(deletedIds);
    const existing = this.transcriptsByAgent.get(agentId) ?? [];
    const next = existing.filter((item: TranscriptEntry): boolean => !drop.has(item.id));
    if (next.length !== existing.length) {
      this.transcriptsByAgent.set(agentId, next);
      this.syncAgentRowWithTranscript(agentId);
      this.persistTranscriptSnapshot(agentId);
      this.notify();
    }
  }

  scheduleTranscriptReconcile(agentId: string, delayMs: number): void {
    if (agentId.length === 0) return;
    const prevTimer = this.reconcileTimers.get(agentId);
    if (prevTimer !== undefined) clearTimeout(prevTimer);
    this.reconcileTimers.set(agentId, setTimeout(() => { this.reconcileTimers.delete(agentId); void this.refreshTranscript(agentId); }, delayMs));
  }

  schedulePostVoiceCallReconcile(agentId: string): void { this.voiceHydrator.schedulePostHangupReconcile(agentId, (aid: string): void => { void this.refreshTranscript(aid); }); }
  getCachedVoiceCallRecord(agentId: string, callId: string): VoiceCallRecord | null { return this.voiceHydrator.getCached(agentId, callId); }
  hydrateVoiceCallRecord(agentId: string, callId: string, forceRefresh: boolean = false, endedAtMs: number = 0): Promise<VoiceCallRecord | null> {
    return this.voiceHydrator.hydrate(this.core, this.transcriptsByAgent, agentId, callId, forceRefresh, endedAtMs, (aid: string, updated: Array<TranscriptEntry>): void => {
      for (let i = 0; i < updated.length; i++) this.notifyEntryUpdated(aid, updated[i]);
      this.syncAgentRowWithTranscript(aid); this.persistTranscriptSnapshot(aid); this.notify();
    });
  }

  mergeWindowWithLiveState(
    agentId: string,
    existing: Array<TranscriptEntry>,
    pageEntries: Array<TranscriptEntry>
  ): Array<TranscriptEntry> {
    return mergeWindowEntriesWithLiveState(agentId, existing, pageEntries, {
      noteHostBoxResolution: (aid: string, entry: TranscriptEntry): void => this.noteHostBoxResolution(aid, entry),
      applyLocalResolutions: (aid: string, entry: TranscriptEntry, prev?: TranscriptEntry): void =>
        this.applyLocalResolutionsToEntry(aid, entry, prev),
      notifyEntryUpdated: (aid: string, entry: TranscriptEntry): void => this.notifyEntryUpdated(aid, entry)
    });
  }

  async loadOlderTranscript(agentId: string): Promise<void> {
    const hasMore = this.hasMoreByAgent.get(agentId) ?? false;
    const beforeSeq = this.nextSeqByAgent.get(agentId) ?? 0;
    if (!hasMore || beforeSeq <= 0) {
      return;
    }
    const core = this.requireCore();
    const older = await core.getTranscriptWindow(agentId, 60, beforeSeq);
    const existing = this.transcriptsByAgent.get(agentId) ?? [];
    const merged = mergeOlderTranscriptWindow(
      agentId,
      older.entries,
      existing,
      (aid: string, entry: TranscriptEntry): void => this.applyLocalResolutionsToEntry(aid, entry)
    );
    this.transcriptsByAgent.set(agentId, merged);
    this.hasMoreByAgent.set(agentId, older.hasMore);
    this.nextSeqByAgent.set(agentId, older.nextBeforeSeq);
    this.notify();
  }

  findAgentName(agentId: string): string {
    if (agentId.length === 0) {
      return '';
    }
    for (let i = 0; i < this.agents.length; i++) {
      if (this.agents[i].id === agentId) {
        return this.agents[i].name;
      }
    }
    return '';
  }

  getActiveAgent(): RokAgentSummary | null {
    for (let i = 0; i < this.agents.length; i++) {
      if (this.agents[i].id === this.activeAgentId) {
        return this.agents[i];
      }
    }
    return null;
  }

  resolveTranscriptAttachment(agentId: string, att: TranscriptAttachment): TranscriptAttachment {
    return resolveManagedTranscriptAttachment(this.transcriptsByAgent.get(agentId) ?? [], att);
  }

  async applyAppSettings(next: AppSettingsData): Promise<void> {
    const normalizedStyle = normalizeAvatarStyle(next.avatarStyle);
    const updated: AppSettingsData = {
      language: next.language,
      themeMode: next.themeMode,
      avatarStyle: normalizedStyle,
      biometricLockEnabled: next.biometricLockEnabled,
      liveViewEnabled: next.liveViewEnabled,
      voiceAutoPlayTts: next.voiceAutoPlayTts,
      lastCheckedUpdateAtMs: next.lastCheckedUpdateAtMs,
      autoLockGraceMs: next.autoLockGraceMs ?? this.settings.autoLockGraceMs ?? 0,
      showTaskProgressCapsule: next.showTaskProgressCapsule ?? this.settings.showTaskProgressCapsule ?? true
    };
    if (!updated.biometricLockEnabled) {
      this.appUnlocked = true;
    }
    this.settings = updated;
    this.profile = {
      userName: this.profile.userName,
      hostName: this.profile.hostName,
      avatarStyle: normalizedStyle,
      avatarDataUrl: this.profile.avatarDataUrl
    };
    RokLocaleManager.setLanguageMode(updated.language);
    const ui = RokUiStateV2.connect();
    ui.appLanguage = updated.language;
    ui.themeMode = updated.themeMode;
    ui.avatarStyle = normalizedStyle;
    ui.recomputeEffectiveDark();
    this.notify();
    if (this.core !== null) {
      await this.core.saveAppSettings(updated);
    }
  }

  updateUserProfileOptimistic(next: UserProfileData): void {
    this.profile = {
      userName: next.userName,
      hostName: next.hostName,
      avatarStyle: normalizeAvatarStyle(next.avatarStyle || this.settings.avatarStyle),
      avatarDataUrl: next.avatarDataUrl
    };
    this.notify();
  }

  updateAgentProfileOptimistic(
    agentId: string,
    name: string,
    description: string,
    avatarShape: string,
    avatarColor: string,
    nextAvatarDataUrl: string,
    clearAvatar: boolean
  ): void {
    if (agentId.length === 0) {
      return;
    }
    const nextList: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const copy = cloneAgent(this.agents[i]);
      if (copy.id === agentId) {
        copy.name = name;
        copy.description = description;
        copy.avatarShape = avatarShape;
        copy.avatarColor = avatarColor;
        if (clearAvatar) {
          copy.avatarDataUrl = '';
          copy.avatarUrl = '';
        } else if (nextAvatarDataUrl.length > 0) {
          copy.avatarDataUrl = nextAvatarDataUrl;
        }
      }
      nextList.push(copy);
    }
    this.agents = sortAgentRoster(nextList);
    this.schedulePersistAgentsCache();
    RokUiStateV2.connect().agentsRev += 1;
    this.notify();
    void this.syncWidgetCards();
  }

  async setAvatarStyle(styleId: string): Promise<void> {
    const normalized = normalizeAvatarStyle(styleId);
    const next: AppSettingsData = {
      language: this.settings.language,
      themeMode: this.settings.themeMode,
      avatarStyle: normalized,
      biometricLockEnabled: this.settings.biometricLockEnabled,
      liveViewEnabled: this.settings.liveViewEnabled,
      voiceAutoPlayTts: this.settings.voiceAutoPlayTts,
      lastCheckedUpdateAtMs: this.settings.lastCheckedUpdateAtMs,
      showTaskProgressCapsule: this.settings.showTaskProgressCapsule ?? true
    };
    await this.applyAppSettings(next);
  }

  toggleAgentPin(agentId: string): void {
    const updated: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const item = cloneAgent(this.agents[i]);
      if (item.id === agentId) {
        item.pinned = !item.pinned;
        this.localPinnedByAgent.set(agentId, item.pinned);
      }
      updated.push(item);
    }
    this.agents = sortAgentRoster(updated);
    this.schedulePersistAgentsCache();
    RokUiStateV2.connect().agentsRev += 1;
    this.notify();
  }

  async deleteAgentOptimistic(agentId: string): Promise<void> {
    if (agentId.length === 0) {
      return;
    }
    const remaining: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      if (this.agents[i].id !== agentId) {
        remaining.push(this.agents[i]);
      }
    }
    this.agents = remaining;
    this.transcriptsByAgent.delete(agentId);
    this.syncedTranscriptAgents.delete(agentId);
    this.hasMoreByAgent.delete(agentId);
    this.nextSeqByAgent.delete(agentId);
    this.activityByAgent.delete(agentId);
    this.pendingTurnUntilByAgent.delete(agentId);
    this.happyUntilByAgent.delete(agentId);
    this.completedUntilByAgent.delete(agentId);
    this.errorUntilByAgent.delete(agentId);
    this.pokeAtMsByAgent.delete(agentId);
    if (this.activeAgentId === agentId) {
      this.activeAgentId = remaining.length > 0 ? remaining[0].id : '';
    }
    this.notify();
    void this.syncWidgetCards();
    try {
      await this.requireCore().deleteAgents([agentId]);
      await this.refreshAgents();
    } catch {
      await this.refreshAgents();
    }
  }

  async cancelAgentTurn(agentId: string): Promise<boolean> {
    if (agentId.length === 0 || this.core === null) {
      return false;
    }
    this.pendingTurnUntilByAgent.delete(agentId);
    let stopped = false;
    try {
      stopped = await this.core.cancelPrompt(agentId);
    } catch {
      stopped = false;
    }
    this.activityByAgent.delete(agentId);
    this.activityLabelByAgent.delete(agentId);
    const nextAgents: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      if (cur.id === agentId) {
        const copy = cloneAgent(cur);
        copy.running = false;
        copy.activeGroupMemberId = undefined;
        nextAgents.push(copy);
      } else {
        nextAgents.push(cur);
      }
    }
    this.agents = sortAgentRoster(nextAgents);
    this.bumpAvatarMoodRev();
    this.notify();
    this.syncGenerationCapsule(true);
    this.scheduleTranscriptReconcile(agentId, 120);
    RokTaskAndProactiveStore.connect().onTurnStoppedCleanup(this.core, agentId);
    return stopped;
  }

  optimisticAppendUserMessage(
    agentId: string,
    text: string,
    replyToId: string,
    replyPreview: string,
    clientNonce: string = '',
    attachmentPaths: Array<string> = [],
    attachmentNames: Array<string> = []
  ): void {
    const trimmed = text.trim();
    if (agentId.length === 0 || (trimmed.length === 0 && attachmentPaths.length === 0 && attachmentNames.length === 0)) {
      return;
    }
    if (this.asyncTurnErrorByAgent.delete(agentId)) {
      this.asyncTurnErrorRev += 1;
    }
    const existing = this.transcriptsByAgent.get(agentId) ?? [];
    const nextEntries: Array<TranscriptEntry> = existing.slice();
    let maxSeq = 0;
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].seq > maxSeq) {
        maxSeq = existing[i].seq;
      }
    }
    const now = Date.now();
    const optimistic = buildOptimisticUserEntry(
      agentId,
      this.profile.userName,
      trimmed,
      replyToId,
      replyPreview,
      clientNonce,
      attachmentPaths,
      attachmentNames,
      maxSeq,
      now
    );
    nextEntries.push(optimistic);
    this.transcriptsByAgent.set(agentId, nextEntries);
    this.syncedTranscriptAgents.add(agentId);
    this.activityByAgent.set(agentId, 'thinking');
    this.pendingTurnUntilByAgent.set(agentId, now + 8000);
    this.happyUntilByAgent.delete(agentId);
    this.completedUntilByAgent.delete(agentId);
    this.errorUntilByAgent.delete(agentId);
    this.bumpAvatarMoodRev();
    const previewLine = formatEntrySummaryPreviewText(optimistic);
    const nextAgents: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const cur = this.agents[i];
      if (cur.id === agentId) {
        const copy = cloneAgent(cur);
        if (previewLine.length > 0) {
          copy.lastMessagePreview = previewLine;
        }
        copy.updatedAtMs = now;
        copy.running = true;
        nextAgents.push(copy);
      } else {
        nextAgents.push(cur);
      }
    }
    this.agents = sortAgentRoster(nextAgents);
    this.persistTranscriptSnapshot(agentId);
    this.schedulePersistAgentsCache();
    this.notify();
    this.syncGenerationCapsule(true);
  }

  confirmOptimisticSend(agentId: string, clientNonce: string, echoEntryId: string): void {
    const existing = this.transcriptsByAgent.get(agentId);
    if (existing === undefined) {
      return;
    }
    for (let i = 0; i < existing.length; i++) {
      const item = existing[i];
      if (item.id.startsWith('local_') &&
        ((clientNonce.length > 0 && item.clientNonce === clientNonce) || item.status === 'sending')) {
        item.status = 'sent';
        if (echoEntryId.length > 0) {
          item.id = echoEntryId;
        }
        this.notifyEntryUpdated(agentId, item);
        break;
      }
    }
    this.persistTranscriptSnapshot(agentId);
    this.notify();
  }

  removeOptimisticSend(agentId: string, clientNonce: string): void {
    const existing = this.transcriptsByAgent.get(agentId);
    const filtered: Array<TranscriptEntry> = [];
    let stillStreaming = false;
    if (existing !== undefined) {
      for (let i = 0; i < existing.length; i++) {
        const item = existing[i];
        if (item.id.startsWith('local_') && clientNonce.length > 0 && item.clientNonce === clientNonce) {
          continue;
        }
        if (item.streaming) {
          stillStreaming = true;
        }
        filtered.push(item);
      }
      this.transcriptsByAgent.set(agentId, filtered);
      this.persistTranscriptSnapshot(agentId);
    }
    if (!stillStreaming) {
      this.activityByAgent.delete(agentId);
      this.pendingTurnUntilByAgent.delete(agentId);
      this.errorUntilByAgent.set(agentId, Date.now() + 5500);
      this.scheduleMoodExpiry(5600);
      const derived = this.deriveTranscriptSummary(agentId);
      const nextAgents: Array<RokAgentSummary> = [];
      for (let i = 0; i < this.agents.length; i++) {
        const cur = this.agents[i];
        if (cur.id === agentId) {
          const copy = cloneAgent(cur);
          copy.running = false;
          copy.lastMessagePreview = derived !== null ? derived.preview : '';
          if (derived !== null && derived.updatedAtMs > 0) {
            copy.updatedAtMs = derived.updatedAtMs;
          }
          nextAgents.push(copy);
        } else {
          nextAgents.push(cur);
        }
      }
      this.agents = sortAgentRoster(nextAgents);
      this.schedulePersistAgentsCache();
      this.bumpAvatarMoodRev();
    } else {
      this.syncAgentRowWithTranscript(agentId, true);
    }
    this.notify();
    this.syncGenerationCapsule(true);
  }

  async syncWidgetCards(): Promise<void> {
    await syncHomeScreenWidgetCards(
      this.core,
      this.appContext,
      this.agents,
      this.connection.token.length > 0,
      this.profile.hostName || this.hostStatus.hostName || 'RokBot',
      this.transportState === 'online'
    );
  }
}
