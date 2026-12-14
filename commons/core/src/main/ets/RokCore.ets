import { bundleManager, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { connection, http } from '@kit.NetworkKit';
import { ModelSuggestionApi } from './api/ModelSuggestionApi';
import { WorkspaceApi } from './api/WorkspaceApi';
import { TasksProactiveApi } from './api/TasksProactiveApi';
import { normalizeBotVoicePreference, VoiceOptionsApi } from './api/VoiceOptionsApi';
import { RokHostApi, setActiveBundleName } from './api/RokHostApi';
import { ReplyContextTurn, UpstreamApi } from './api/UpstreamApi';
import { Fields, argument, fields, num } from './api/Wire';
import { computePingStats, computeSpeedMbps } from './api/BoxSpeedAuditProtocol';
import { PushBridge } from './media/PushBridge';
import { SpeechService } from './media/SpeechService';
import { UpdaterService } from './media/UpdaterService';
import { VoiceCallManager } from './media/VoiceCallManager';
import { Endpoint, HostHttp } from './network/HostHttp';
import { HostPairer } from './network/HostPairer';
import { NetworkBoostMonitor, NetworkBoostSink } from './network/NetworkBoostMonitor';
import { loopbackPort, parseQrPairPayload } from './network/PairProtocol';
import { RokGatewayClient } from './network/RokGatewayClient';
import { hasTailcatRoute, publicFallback, TailcatManager } from './network/TailcatManager';
import { deriveAccountId } from './store/AccountVaultProtocol';
import { RokLocalStore } from './store/RokLocalStore';
import { CoreLogger } from './store/CoreLogger';
import { clearWidgetSnapshot, readWidgetSnapshotSync, writeWidgetSnapshot } from './store/FormSnapshotBridge';
import { emptyConnection, SecureStorage } from './store/SecureStorage';
import { IRokCoreServices, StreamCallbacks, VoiceSessionCallbacks } from './types/RokBackendContracts';
import {
  AgentAutomationDraft,
  AgentAutomationItem,
  AgentSkillWorkflowItem,
  AgentTaskProgressSnapshot,
  TaskOverviewBotItem,
  ProactiveBotRuleDraft,
  ProactiveDefaultsConfig,
  ProactiveSettingsBundle,
  ProactiveHistoryItem,
  ProactiveTriggerResult,
  AppSettingsData,
  AttachmentTextPreview,
  AutoApproveRuleItem,
  AutoApproveAuditItem,
  ExecutionBoxesState,
  ConnectionSpeedtestResult,
  AutomationWebhookCredential,
  BackgroundTaskInfo,
  BotNotificationRule,
  BotVoicePreference,
  VoiceCallOptions,
  VoiceCallRecord,
  BotUsageQuickSummary,
  CanvasShareState,
  CanvasSummaryItem,
  ConnectedComputerItem,
  ConnectionRecord,
  SavedAccountItem,
  SidebarSectionItem,
  ConnectorPluginItem,
  CreateGroupDraft,
  CreateGroupResult,
  CustomPhraseItem,
  DiagnosticEventItem,
  DiscoveredHost,
  ForeverBoxStatus,
  HarmonyUpdateManifest,
  HostLocalStatus,
  LibraryFileItem,
  MigrationJobReport,
  ModelCatalogItem,
  ModelConfigState,
  ModelSaveResult,
  ModelTestResult,
  PairResult,
  PushConfigData,
  QrPairPayload,
  RealtimeStreamDelta,
  RokAgentSummary,
  SearchResultBundle,
  SendPromptInput,
  SendPromptResult,
  SseFrame,
  SuggestionSettings,
  SuggestionsFetchResult,
  TailcatTunnelStatus,
  TranscriptWindowPage,
  TranscriptAttachment,
  TransportState,
  UpdateDownloadProgress,
  UploadedAttachmentRef,
  UsageDashboardData,
  UserProfileData,
  VaultSecretItem,
  WidgetSnapshotData,
  AutomationSuggestionAcceptResult,
  BotContextCompactResult,
  BotContextSnapshot,
  CanvasPageMetadata,
  DeletableMessageItem,
  MessageDeleteResult,
  PluginMachineSummary,
  PluginMarketplaceResult,
  PluginRegistrySource,
  PluginUiTicketResult,
  PublishedAppItem,
  PublishProposalItem,
  ReplySuggestionsResult,
  SkillDetailItem,
  SkillRevisionItem
} from './types/RokTypes';

function ensureDirectory(path: string): void {
  if (typeof fileIo.accessSync === 'function' && fileIo.accessSync(path)) return;
  try { fileIo.mkdirSync(path, true); }
  catch (error) {
    if ((error as BusinessError)?.code !== 13900015) CoreLogger.warn('RokCore', 'mkdirSync', error as Error);
  }
}

class HostSession {
  readonly storage: SecureStorage = new SecureStorage();
  readonly tunnel: TailcatManager = new TailcatManager(this.storage);
  record: ConnectionRecord = emptyConnection('');
  httpOrigin: string = '';

  async endpoint(): Promise<Endpoint> {
    const record = this.record;
    if (!record.token || !record.serverUrl) throw new Error('Not paired with a Host');
    const origin = await this.tunnel.ensure(record);
    if (record !== this.record) throw new Error('Connection replaced');
    record.activeRouteKind = this.tunnel.routeKind();
    this.httpOrigin = origin.replace(/\/+$/, '');
    const endpoint: Endpoint = { origin: this.httpOrigin, token: record.token, insecure: record.allowInsecure };
    return endpoint;
  }

  async viewerOrigin(): Promise<string> {
    const record = this.record;
    const endpoint = await this.endpoint();
    if (record !== this.record) throw new Error('Connection replaced');
    return this.tunnel.viewerOrigin(record, endpoint.origin);
  }
}

export class RokCore implements IRokCoreServices {
  private readonly http: HostHttp;
  private readonly secure: SecureStorage;
  private readonly local: RokLocalStore = new RokLocalStore();
  private readonly models: ModelSuggestionApi;
  private readonly workspace: WorkspaceApi;
  private readonly tasksProactive: TasksProactiveApi;
  private readonly upstream: UpstreamApi;
  private readonly host: RokHostApi;
  private readonly session: HostSession;
  private readonly pairer: HostPairer;
  private readonly gateway: RokGatewayClient;
  private readonly push: PushBridge;
  private readonly updater: UpdaterService;
  private readonly voice: VoiceCallManager;
  private readonly voiceOptions: VoiceOptionsApi;
  private readonly speech: SpeechService;
  private context?: common.Context;
  private viewingChat: string = '';
  private networkMonitor?: connection.NetConnection;
  private networkBoost?: NetworkBoostMonitor;
  private streamCallbacks: StreamCallbacks | null = null;
  private lastQualityReconnect?: number;
  private sharedInitialization?: Promise<void>;
  private localReady: boolean = false;
  private initialization?: Promise<void>;
  private changes: Promise<void> = Promise.resolve();

  constructor() {
    const session = new HostSession();
    this.http = new HostHttp((): Promise<Endpoint> => session.endpoint());
    this.secure = session.storage;
    this.models = new ModelSuggestionApi(this.http);
    this.tasksProactive = new TasksProactiveApi(this.http);
    this.workspace = new WorkspaceApi(this.http, (): Promise<string> => session.viewerOrigin());
    this.upstream = new UpstreamApi(this.http, async (): Promise<string> => (await session.endpoint()).origin);
    this.host = new RokHostApi(this.http, this.local, this.secure, this.workspace, (): string => session.httpOrigin,
      (): string => deriveAccountId(session.record));
    this.session = session;
    this.pairer = new HostPairer(this.secure, session.tunnel);
    this.gateway = new RokGatewayClient(this.http.endpoint, (): boolean => this.http.inForeground,
      (): Array<string> => this.local.loadNotificationHistory(), (history: Array<string>): void => this.local.saveNotificationHistory(history));
    this.http.onNetworkError = (): void => { this.session.tunnel.noteTransportFailure(); this.gateway.noteTransportFailure(); };
    this.push = new PushBridge(this.secure, this.http);
    this.updater = new UpdaterService(this.secure, this.http);
    this.speech = new SpeechService(this.http, (click: string): void => this.recordDiagnostic('speech', 'readerPanel', click));
    const loadPreference = (agentId: string): Promise<BotVoicePreference> => this.secure.loadBotVoicePreference(agentId);
    this.voice = new VoiceCallManager(this.http, this.speech, loadPreference);
    this.voiceOptions = new VoiceOptionsApi(this.http, this.speech, loadPreference);
  }

  init(context: common.Context): Promise<void> {
    if (!this.initialization) {
      this.initialization = this.initExtension(context).then(async (): Promise<void> => {
        await this.local.init(context);
        this.localReady = true;
        this.session.tunnel.setExtensionMode(false);
        this.speech.attachReaderContext(context);
        this.watchNetwork();
      }).catch((error: Error): void => {
        this.initialization = undefined;
        throw error;
      });
    }
    return this.initialization;
  }

  initExtension(context: common.Context): Promise<void> {
    if (!this.sharedInitialization) {
      this.sharedInitialization = this.open(context).catch((error: Error): void => {
        this.sharedInitialization = undefined;
        throw error;
      });
    }
    return this.sharedInitialization;
  }

  async refreshExtensionState(context: common.Context): Promise<void> {
    await this.initExtension(context);
    await this.secure.refreshPreferences(context);
    const latest = await this.secure.loadConnection();
    const cur = this.session.record;
    if (
      latest.token !== cur.token ||
      latest.serverUrl !== cur.serverUrl ||
      latest.displayServer !== cur.displayServer ||
      latest.tailcat !== cur.tailcat ||
      latest.publicServerUrl !== cur.publicServerUrl ||
      latest.tailcatLink !== cur.tailcatLink ||
      latest.preferTailcat !== cur.preferTailcat ||
      latest.tailcatTarget !== cur.tailcatTarget ||
      latest.tailcatPort !== cur.tailcatPort ||
      latest.deviceId !== cur.deviceId
    ) {
      this.session.tunnel.stop();
      await this.replace(latest, true);
    }
  }

  private async open(context: common.Context): Promise<void> {
    this.session.tunnel.setExtensionMode(true);
    try {
      setActiveBundleName(bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).name);
    } catch (error) { CoreLogger.warn('lifecycle', 'bundleName', error as Error); }
    await this.secure.init(context);
    const mediaDir = context.filesDir + '/rok_media_cache';
    const stagingDir = context.filesDir + '/preview_staging';
    ensureDirectory(mediaDir);
    ensureDirectory(stagingDir);
    this.workspace.configurePaths(context.cacheDir, stagingDir);
    this.host.configurePaths(context.cacheDir, mediaDir);
    this.activate(await this.secure.loadConnection());
    this.context = context.getApplicationContext();
    this.updater.init(this.context);
  }

  private watchNetwork(): void {
    this.watchNetworkBoost();
    if (this.networkMonitor) return;
    try {
      const monitor = connection.createNetConnection();
      const lost = (): void => this.gateway.noteTransportFailure();
      this.networkMonitor = monitor;
      monitor.register((error): void => {
        if (error) { CoreLogger.warn('network', 'register', error); this.networkMonitor = undefined; }
      });
      monitor.on('netLost', lost); monitor.on('netUnavailable', (): void => this.gateway.noteTransportFailure(true));
      monitor.on('netAvailable', (): void => { this.session.tunnel.noteTransportFailure(); this.reconnectRealtimeStreams(0); });
    } catch (error) { CoreLogger.warn('RokCore', 'watchNetwork', error as Error);
      try { this.networkMonitor?.unregister((): void => {}); } catch (error) { CoreLogger.warn('network', 'unregister', error as Error); }
      this.networkMonitor = undefined;
    }
  }

  private watchNetworkBoost(): void {
    if (!this.localReady || this.networkBoost) return;
    const sink: NetworkBoostSink = {
      diagnostic: (name: string, detail: string): void => this.recordDiagnostic('network', name, detail),
      recovered: (): void => {
        const now = Date.now();
        if (this.streamCallbacks === null || (this.lastQualityReconnect !== undefined && now - this.lastQualityReconnect < 3000)) return;
        this.lastQualityReconnect = now;
        this.reconnectRealtimeStreams(0);
      },
      handover: (): void => {
        this.session.tunnel.noteTransportFailure(); this.reconnectRealtimeStreams(0);
      }
    };
    this.networkBoost = NetworkBoostMonitor.subscribe(sink);
  }

  private activate(record: ConnectionRecord): void {
    this.session.record = JSON.parse(JSON.stringify(record)) as ConnectionRecord;
    this.session.tunnel.bindRecord(record);
    this.session.httpOrigin = record.serverUrl.replace(/\/+$/, '');
    this.local.scope = this.accountScope(record);
  }

  private accountScope(record: ConnectionRecord): string {
    return record.token ? JSON.stringify([record.displayServer || record.publicServerUrl || record.serverUrl, record.deviceId || deriveAccountId(record)]) : '';
  }

  private changeConnection<T>(operation: () => Promise<T>): Promise<T> {
    const result = this.changes.then(operation);
    this.changes = result.then((): void => {}, (): void => {});
    return result;
  }

  private async replace(record: ConnectionRecord, preserveCache: boolean = false): Promise<void> {
    const previous = this.local.scope;
    this.activate(record);
    this.http.closeSessions();
    this.models.resetModels();
    this.host.resetHostState();
    this.stopRealtimeStreams();
    this.pairer.stop();
    this.stopVoicePreviewOrReplay();
    await this.speech.stopSystemReader();
    await this.voice.stop();
    if (previous && previous !== this.local.scope) {
      if (this.localReady && !preserveCache) await this.local.forget(previous);
      await this.host.clearDiskMediaAll();
      await this.secure.write('notificationRules', '');
      if (this.context) await clearWidgetSnapshot(this.context);
      else await this.secure.write('widgetSnapshot', '');
    }
  }

  loadConnection(): Promise<ConnectionRecord> { return this.secure.loadConnection(); }

  listSavedAccounts(): Promise<Array<SavedAccountItem>> {
    return this.secure.listSavedAccounts(deriveAccountId(this.session.record));
  }

  private async activateSavedRecord(record: ConnectionRecord, preserveCache: boolean): Promise<void> {
    await this.secure.saveConnection(record);
    this.session.tunnel.stop();
    await this.replace(record, preserveCache);
  }

  prepareAddNewAccount(): Promise<void> {
    return this.changeConnection(async (): Promise<void> => {
      await this.activateSavedRecord(emptyConnection(this.session.record.clientDeviceId), true);
    });
  }

  switchSavedAccount(accountId: string): Promise<ConnectionRecord | null> {
    return this.changeConnection(async (): Promise<ConnectionRecord | null> => {
      const target = await this.secure.readSavedAccount(accountId);
      if (target) await this.activateSavedRecord(target, true);
      return target;
    });
  }

  private async revokeSavedDevice(target: ConnectionRecord, active: boolean): Promise<void> {
    let temporary: TailcatManager | undefined = undefined;
    try {
      let origin = target.publicServerUrl || target.serverUrl;
      if (hasTailcatRoute(target) && !publicFallback(target)) {
        if (!active) temporary = new TailcatManager(this.secure, true, loopbackPort(target.serverUrl));
        origin = await (temporary ?? this.session.tunnel).ensure(target);
      }
      const endpoint: Endpoint = { origin: origin, token: target.token, insecure: target.allowInsecure };
      const client = new HostHttp(async (): Promise<Endpoint> => endpoint);
      await client.json('/local/device/revoke', http.RequestMethod.POST, undefined, 6000);
    } catch { this.recordDiagnostic('connection', 'revoke', 'Host revocation could not be confirmed'); }
    finally { temporary?.stop(); }
  }

  removeSavedAccount(accountId: string, revokeOnHost: boolean): Promise<boolean> {
    return this.changeConnection(async (): Promise<boolean> => {
      const target = await this.secure.readSavedAccount(accountId);
      const active = accountId === deriveAccountId(this.session.record);
      if (revokeOnHost && target?.token) await this.revokeSavedDevice(target, active);
      if (!await this.secure.removeAccount(accountId)) return false;
      if (active) {
        let next: ConnectionRecord | null = null;
        for (const item of await this.secure.listSavedAccounts('')) {
          next = await this.secure.readSavedAccount(item.accountId);
          if (next) break;
        }
        await this.activateSavedRecord(next ?? emptyConnection(this.session.record.clientDeviceId), false);
      } else if (target && this.localReady) await this.local.forget(this.accountScope(target));
      return true;
    });
  }

  setPreferTailcat(preferTailcat: boolean): Promise<ConnectionRecord> {
    return this.changeConnection(async (): Promise<ConnectionRecord> => {
      const updated = JSON.parse(JSON.stringify(this.session.record)) as ConnectionRecord;
      updated.preferTailcat = preferTailcat;
      updated.activeRouteKind = hasTailcatRoute(updated) && (preferTailcat || !publicFallback(updated)) ? 'tailcat' : 'direct';
      await this.secure.saveConnection(updated);
      this.session.tunnel.stop(); this.http.closeSessions();
      this.activate(updated);
      try {
        if (updated.token) {
          try { await this.session.endpoint(); }
          catch (error) { CoreLogger.warn('RokCore', 'preferred route unavailable', error as Error); }
          if (updated.activeRouteKind !== this.session.record.activeRouteKind) {
            updated.activeRouteKind = this.session.record.activeRouteKind;
            await this.secure.saveConnection(updated);
          }
        }
        return updated;
      } finally { this.reconnectRealtimeStreams(0); }
    });
  }

  saveConnection(record: ConnectionRecord): Promise<void> {
    return this.changeConnection(async (): Promise<void> => {
      await this.activateSavedRecord(record, true);
    });
  }

  disconnectAndRevoke(revokeOnHost: boolean): Promise<void> {
    return this.changeConnection(async (): Promise<void> => {
      const record = this.session.record;
      if (revokeOnHost && record.token) {
        try { await this.http.json('/local/device/revoke', http.RequestMethod.POST, undefined, 10000); }
        catch { this.recordDiagnostic('connection', 'revoke', 'Host revocation could not be confirmed'); }
      }
      if (!record.token || !await this.secure.removeAccount(deriveAccountId(record))) await this.secure.write('connection', '');
      this.session.tunnel.stop();
      await this.replace(emptyConnection(record.clientDeviceId));
    });
  }

  loadAppSettings(): Promise<AppSettingsData> { return this.secure.loadAppSettings(); }
  saveAppSettings(settings: AppSettingsData): Promise<void> { return this.secure.saveAppSettings(settings); }

  parseQrPairPayload(rawScanText: string): QrPairPayload | null { return parseQrPairPayload(rawScanText); }
  startMdnsDiscovery(context: common.Context, onFound: (host: DiscoveredHost) => void): void {
    this.pairer.start(context, onFound);
  }
  stopMdnsDiscovery(): void { this.pairer.stop(); }

  pairWithHost(rawAddress: string, secret: string, useAdminPassword: boolean, deviceName: string,
    allowInsecure: boolean, username?: string): Promise<PairResult> {
    return this.changeConnection(async (): Promise<PairResult> => {
      const result = await this.pairer.pair(rawAddress, secret, useAdminPassword, deviceName, allowInsecure, username);
      if (result.ok && result.record) await this.replace(result.record, true);
      return result;
    });
  }

  async ensureTransportReady(): Promise<string> { return (await this.session.endpoint()).origin; }
  getTailcatStatus(): TailcatTunnelStatus { return this.session.tunnel.status(); }

  startRealtimeStreams(callbacks: StreamCallbacks): void {
    this.streamCallbacks = callbacks;
    this.watchNetworkBoost();
    const sink: StreamCallbacks = {
      onStateChanged: (state: TransportState): void => {
        this.networkBoost?.reportTransport(state);
        callbacks.onStateChanged(state);
      },
      onEventFrame: callbacks.onEventFrame,
      onUnauthorized: (): void => { this.stopNetworkBoost(); callbacks.onUnauthorized(); },
      onNotificationFrame: (title: string, body: string, agentId: string, eventId: string): void => {
        if (!this.http.inForeground || (agentId.length > 0 && agentId !== this.viewingChat)) {
          this.publishLocalNotification(title, body, agentId, eventId).catch((error: Error): void => {
            this.recordDiagnostic('push', 'publish', error.message);
          });
        }
        callbacks.onNotificationFrame(title, body, agentId, eventId);
      }
    };
    this.gateway.start(sink);
  }

  /** The chat on screen: its own messages need no local notification while the app is in front. */
  setViewingChat(agentId: string): void { this.viewingChat = agentId; }
  reconnectRealtimeStreams(onlyIfStaleMs: number): void { this.gateway.reconnect(onlyIfStaleMs); }
  async setAppForeground(inForeground: boolean): Promise<void> {
    this.http.setForeground(inForeground);
    this.gateway.reconnect(0);
    try { await this.http.json('/local/device', http.RequestMethod.PUT, argument('foreground', inForeground)); } catch (error) { CoreLogger.warn('RokCore', 'setAppForeground', error as Error); }
  }
  private stopNetworkBoost(): void {
    this.streamCallbacks = null;
    this.networkBoost?.stop(); this.networkBoost = undefined;
  }
  stopRealtimeStreams(): void { this.stopNetworkBoost(); this.gateway.stop(); }
  getTransportState(): TransportState { return this.gateway.state; }

  getPushConfig(): Promise<PushConfigData> { return this.push.config(); }
  async publishLocalNotification(title: string, body: string, agentId: string, eventId: string): Promise<void> {
    if (this.context) await this.push.publish(this.context, title, body, agentId, eventId);
  }
  savePushConfig(config: PushConfigData): Promise<PushConfigData> { return this.push.register(config); }
  testPushNotification(agentId: string): Promise<boolean> { return this.push.test(agentId); }

  checkHarmonyUpdate(force: boolean): Promise<HarmonyUpdateManifest> { return this.updater.check(force); }
  downloadHarmonyUpdate(manifest: HarmonyUpdateManifest, destFilePath: string,
    onProgress: (progress: UpdateDownloadProgress) => void): Promise<UpdateDownloadProgress> {
    return this.updater.download(manifest, destFilePath, onProgress);
  }

  startVoiceCall(context: common.UIAbilityContext, agentId: string, callbacks: VoiceSessionCallbacks): Promise<boolean> {
    this.stopVoicePreviewOrReplay();
    return this.voice.start(context, agentId, callbacks);
  }
  stopVoiceCall(): Promise<void> { return this.voice.stop(); }
  setVoiceMuted(muted: boolean): void { this.voice.setMuted(muted); }
  isVoiceMuted(): boolean { return this.voice.isMuted(); }
  setVoiceSpeakerOn(speakerOn: boolean): void { this.voice.setSpeakerOn(speakerOn); }
  isVoiceSpeakerOn(): boolean { return this.voice.isSpeakerOn(); }
  isVoiceRunning(): boolean { return this.voice.isRunning(); }
  getVoiceOptions(): Promise<VoiceCallOptions> { return this.voiceOptions.getVoiceOptions(); }
  loadBotVoicePreference(agentId: string): Promise<BotVoicePreference> { return this.secure.loadBotVoicePreference(agentId); }
  async saveBotVoicePreference(agentId: string, preference: BotVoicePreference): Promise<boolean> {
    const norm = normalizeBotVoicePreference(preference);
    await this.secure.saveBotVoicePreferenceLocal(agentId, norm);
    this.voice.setLiveVoicePreference(agentId, norm);
    return this.voiceOptions.applyPreference(agentId, norm);
  }
  previewVoiceSample(agentId: string, sampleText: string, preference: BotVoicePreference): Promise<boolean> {
    return this.voiceOptions.play(agentId, 'assistant', sampleText, this.context?.cacheDir ?? '', preference);
  }
  replayVoiceCallTurn(agentId: string, speaker: string, text: string): Promise<boolean> {
    return this.voiceOptions.play(agentId, speaker, text, this.context?.cacheDir ?? '');
  }
  stopVoicePreviewOrReplay(): void { this.voiceOptions.stopVoicePreviewOrReplay(); }
  isVoicePreviewOrReplayActive(): boolean { return this.voiceOptions.isVoicePreviewOrReplayActive(); }
  getVoiceCallRecord(agentId: string, callId: string): Promise<VoiceCallRecord | null> {
    return this.voiceOptions.getVoiceCallRecord(agentId, callId);
  }
  transcribeAudioFile(audioFilePath: string): Promise<string> { return this.speech.transcribeAudioFile(audioFilePath); }
  readAloudWithSystemPanel(entryId: string, title: string, author: string, text: string): Promise<boolean> {
    return this.speech.readAloudWithSystemPanel(entryId, title, author, text);
  }
  synthesizeSpeechToFile(text: string, destFilePath: string): Promise<string> {
    return this.speech.synthesizeSpeechToFile(text, destFilePath);
  }

  async saveWidgetSnapshot(snapshot: WidgetSnapshotData): Promise<void> {
    if (this.context) await writeWidgetSnapshot(this.context, snapshot);
    else await this.secure.saveWidgetSnapshot(snapshot);
  }
  async loadWidgetSnapshot(): Promise<WidgetSnapshotData> {
    return this.context ? readWidgetSnapshotSync(this.context) : this.secure.loadWidgetSnapshot();
  }

  changeAccountPassword(currentPassword: string, newPassword: string): Promise<boolean> {
    return this.host.changeAccountPassword(currentPassword, newPassword);
  }
  parseRealtimeFrame(frame: SseFrame): RealtimeStreamDelta {
    return this.host.parseRealtimeFrame(frame);
  }
  getLocalStatus(): Promise<HostLocalStatus> {
    return this.host.getLocalStatus();
  }
  getSidebarSections(): Promise<Array<SidebarSectionItem>> { return this.host.getSidebarSections(); }
  saveSidebarSections(sections: Array<SidebarSectionItem>): Promise<boolean> { return this.host.saveSidebarSections(sections); }
  listAgents(): Promise<Array<RokAgentSummary>> {
    return this.host.listAgents();
  }
  loadCachedAgents(): Promise<Array<RokAgentSummary>> {
    return this.host.loadCachedAgents();
  }
  saveCachedAgents(agents: Array<RokAgentSummary>): Promise<void> {
    return this.host.saveCachedAgents(agents);
  }
  hydrateCachedAgentsMedia(agents: Array<RokAgentSummary>): void {
    return this.host.hydrateCachedAgentsMedia(agents);
  }
  getTranscriptWindow(agentId: string, limit: number, beforeSeq: number): Promise<TranscriptWindowPage> {
    return this.host.getTranscriptWindow(agentId, limit, beforeSeq);
  }
  loadCachedTranscript(agentId: string): Promise<TranscriptWindowPage> {
    return this.host.loadCachedTranscript(agentId);
  }
  saveCachedTranscript(agentId: string, page: TranscriptWindowPage): Promise<void> {
    return this.host.saveCachedTranscript(agentId, page);
  }
  markAgentRead(agentId: string): Promise<void> {
    return this.host.markAgentRead(agentId);
  }
  activateAgentSession(agentId: string): Promise<void> {
    return this.host.activateAgentSession(agentId);
  }
  sendPrompt(input: SendPromptInput): Promise<SendPromptResult> {
    return this.host.sendPrompt(input);
  }
  cancelPrompt(agentId: string): Promise<boolean> {
    return this.host.cancelPrompt(agentId);
  }
  respondApproval(agentId: string, approvalId: string, approved: boolean, resolution?: string): Promise<boolean> {
    return this.host.respondApproval(agentId, approvalId, approved, resolution);
  }
  listAutoApproveRules(): Promise<Array<AutoApproveRuleItem>> {
    return this.workspace.listAutoApproveRules();
  }
  listAutoApproveAudit(limit: number): Promise<Array<AutoApproveAuditItem>> {
    return this.host.listAutoApproveAudit(limit);
  }
  saveAutoApproveRule(ruleText: string): Promise<boolean> {
    return this.workspace.saveAutoApproveRule(ruleText);
  }
  deleteAutoApproveRule(ruleId: string): Promise<boolean> {
    return this.workspace.deleteAutoApproveRule(ruleId);
  }
  submitSecretRequest(agentId: string, entryId: string, secretValue: string): Promise<boolean> {
    return this.host.submitSecretRequest(agentId, entryId, secretValue);
  }
  resolveCredentialCard(agentId: string, entryId: string, approved: boolean, secretValue: string): Promise<boolean> {
    return this.host.resolveCredentialCard(agentId, entryId, approved, secretValue);
  }
  submitUserFormCard(agentId: string, entryId: string, values: Record<string, string>): Promise<boolean> {
    return this.host.submitUserFormCard(agentId, entryId, values);
  }
  dismissUserFormCard(agentId: string, entryId: string): Promise<boolean> {
    return this.host.dismissUserFormCard(agentId, entryId);
  }
  listVaultSecrets(): Promise<Array<VaultSecretItem>> {
    return this.workspace.listVaultSecrets();
  }
  saveVaultSecret(name: string, value: string): Promise<boolean> {
    return this.workspace.saveVaultSecret(name, value);
  }
  deleteVaultSecret(name: string): Promise<boolean> {
    return this.workspace.deleteVaultSecret(name);
  }
  createBot(name: string, description: string, avatarColor: string, avatarShape: string): Promise<RokAgentSummary | null> {
    return this.host.createBot(name, description, avatarColor, avatarShape);
  }
  createGroupWithRollback(draft: CreateGroupDraft): Promise<CreateGroupResult> {
    return this.host.createGroupWithRollback(draft);
  }
  setGroupMembers(groupId: string, memberAgentIds: Array<string>): Promise<boolean> {
    return this.host.setGroupMembers(groupId, memberAgentIds);
  }
  startFreshConversation(agentId: string): Promise<boolean> {
    return this.host.startFreshConversation(agentId);
  }
  updateAgentProfile(agentId: string, name: string, title: string, description: string, avatarShape: string, avatarColor: string, avatarBase64Png: string, clearAvatar: boolean): Promise<boolean> {
    return this.host.updateAgentProfile(agentId, name, title, description, avatarShape, avatarColor, avatarBase64Png, clearAvatar);
  }
  generateAvatarImage(subject: string): Promise<string> {
    return this.host.generateAvatarImage(subject);
  }
  deleteAgents(ids: Array<string>): Promise<boolean> {
    return this.host.deleteAgents(ids);
  }
  uploadAttachmentFile(localFilePath: string, fileName: string, mimeType: string): Promise<UploadedAttachmentRef> {
    return this.host.uploadAttachmentFile(localFilePath, fileName, mimeType);
  }
  peekAttachmentDataUrl(rawUrlOrPath: string, agentId: string): string {
    return this.host.peekAttachmentDataUrl(rawUrlOrPath, agentId);
  }
  resolveAttachmentDataUrl(rawUrlOrPath: string, agentId: string): Promise<string> {
    return this.host.resolveAttachmentDataUrl(rawUrlOrPath, agentId);
  }
  fetchAuthenticatedBinary(rawUrlOrPath: string): Promise<ArrayBuffer> { return this.host.fetchAuthenticatedBinary(rawUrlOrPath); }
  downloadMessageAttachmentToTemp(agentId: string, attachment: TranscriptAttachment): Promise<string> {
    return this.host.downloadMessageAttachmentToTemp(agentId, attachment);
  }
  readAttachmentTextPreview(agentId: string, attachment: TranscriptAttachment): Promise<AttachmentTextPreview> {
    return this.host.readAttachmentTextPreview(agentId, attachment);
  }
  searchGlobal(query: string, mediaOnly: boolean): Promise<SearchResultBundle> {
    return this.host.searchGlobal(query, mediaOnly);
  }
  searchConversation(agentId: string, query: string, beforeSeq: number): Promise<SearchResultBundle> {
    return this.host.searchConversation(agentId, query, beforeSeq);
  }
  rerunAutomation(agentId: string, automationId: string): Promise<boolean> {
    return this.host.rerunAutomation(agentId, automationId);
  }
  getModelConfig(): Promise<ModelConfigState> {
    return this.models.getModelConfig();
  }
  forceReloadModelConfig(adminPassword: string = ''): Promise<ModelSaveResult> { return this.models.forceReloadModelConfig(adminPassword); }
  saveModelConfig(state: ModelConfigState, adminPassword: string): Promise<ModelSaveResult> {
    return this.models.saveModelConfig(state, adminPassword);
  }
  fetchModelCatalog(apiFormat: string, baseUrl: string, apiKey: string, providerId: string, adminPassword: string): Promise<Array<ModelCatalogItem>> {
    return this.models.fetchModelCatalog(apiFormat, baseUrl, apiKey, providerId, adminPassword);
  }
  testModelProfile(profileId: string, state: ModelConfigState, adminPassword: string): Promise<ModelTestResult> {
    return this.models.testModelProfile(profileId, state, adminPassword);
  }
  getSuggestionSettings(): Promise<SuggestionSettings> {
    return this.models.getSuggestionSettings();
  }
  saveSuggestionSettings(settings: SuggestionSettings): Promise<boolean> {
    return this.models.saveSuggestionSettings(settings);
  }
  listCustomPhrases(): Promise<Array<CustomPhraseItem>> {
    return this.models.listCustomPhrases();
  }
  saveCustomPhrase(id: string, text: string): Promise<Array<CustomPhraseItem>> {
    return this.models.saveCustomPhrase(id, text);
  }
  deleteCustomPhrase(id: string): Promise<Array<CustomPhraseItem>> {
    return this.models.deleteCustomPhrase(id);
  }
  reorderCustomPhrases(orderedIds: Array<string>): Promise<Array<CustomPhraseItem>> {
    return this.models.reorderCustomPhrases(orderedIds);
  }
  clearLearnedHabits(): Promise<boolean> {
    return this.models.clearLearnedHabits();
  }
  fetchConversationSuggestions(agentId: string, draftText: string, locale?: string, quotes?: Array<string>): Promise<SuggestionsFetchResult> {
    return this.models.fetchConversationSuggestions(agentId, draftText, locale, quotes);
  }
  completeSuggestion(agentId: string, draftText: string, locale?: string): Promise<string> {
    return this.models.completeSuggestion(agentId, draftText, locale);
  }
  sendSuggestionFeedback(agentId: string, text: string, source: string, action: string, shown?: Array<string>): Promise<void> {
    return this.models.sendSuggestionFeedback(agentId, text, source, action, shown);
  }
  getTasksOverview(): Promise<Array<TaskOverviewBotItem>> {
    return this.tasksProactive.getTasksOverview();
  }
  getAgentTaskProgress(agentId: string, history: boolean = false): Promise<AgentTaskProgressSnapshot | null> {
    return this.tasksProactive.getAgentTaskProgress(agentId, history);
  }
  mutateAgentTask(agentId: string, op: string, key: string, status: string, title: string, notes?: string): Promise<AgentTaskProgressSnapshot | null> {
    return this.tasksProactive.mutateAgentTask(agentId, op, key, status, title, notes);
  }
  nudgeAgentTask(agentId: string, kind: string, workId?: string): Promise<AgentTaskProgressSnapshot | null> {
    return this.tasksProactive.nudgeAgentTask(agentId, kind, workId);
  }
  getProactiveSettings(): Promise<ProactiveSettingsBundle> {
    return this.tasksProactive.getProactiveSettings();
  }
  saveProactiveDefaults(bundle: ProactiveSettingsBundle, defaults: ProactiveDefaultsConfig): Promise<ProactiveSettingsBundle> {
    return this.tasksProactive.saveProactiveDefaults(bundle, defaults);
  }
  saveBotProactiveRule(bundle: ProactiveSettingsBundle, agentId: string, rule: ProactiveBotRuleDraft): Promise<ProactiveSettingsBundle> {
    return this.tasksProactive.saveBotProactiveRule(bundle, agentId, rule);
  }
  getProactiveHistory(agentId: string, limit: number): Promise<Array<ProactiveHistoryItem>> {
    return this.tasksProactive.getProactiveHistory(agentId, limit);
  }
  triggerProactiveTest(agentId: string, hint?: string): Promise<ProactiveTriggerResult> {
    return this.tasksProactive.triggerProactiveTest(agentId, hint);
  }
  listLibraryFiles(agentId: string): Promise<Array<LibraryFileItem>> {
    return this.workspace.listLibraryFiles(agentId);
  }
  uploadLibraryFile(agentId: string, localFilePath: string, fileName: string): Promise<boolean> {
    return this.workspace.uploadLibraryFile(agentId, localFilePath, fileName);
  }
  downloadLibraryFileToTemp(agentId: string, remotePath: string, fileName: string): Promise<string> {
    return this.workspace.downloadLibraryFileToTemp(agentId, remotePath, fileName);
  }
  deleteLibraryFile(agentId: string, remotePath: string): Promise<boolean> {
    return this.workspace.deleteLibraryFile(agentId, remotePath);
  }
  listCanvases(agentId: string): Promise<Array<CanvasSummaryItem>> {
    return this.workspace.listCanvases(agentId);
  }
  fetchCanvasOfflineHtml(canvasId: string): Promise<string> {
    return this.workspace.fetchCanvasOfflineHtml(canvasId);
  }
  getCanvasShareState(canvasId: string): Promise<CanvasShareState> {
    return this.workspace.getCanvasShareState(canvasId);
  }
  setCanvasVisibility(canvasId: string, makePublic: boolean, regenerateToken: boolean): Promise<CanvasShareState> {
    return this.workspace.setCanvasVisibility(canvasId, makePublic, regenerateToken);
  }
  listComputers(): Promise<Array<ConnectedComputerItem>> {
    return this.workspace.listComputers();
  }
  getForeverBoxViewer(agentId: string, ensureRunning: boolean): Promise<ForeverBoxStatus> {
    return this.workspace.getForeverBoxViewer(agentId, ensureRunning);
  }
  getExecutionBoxesState(agentId: string): Promise<ExecutionBoxesState> {
    return this.workspace.getExecutionBoxesState(agentId);
  }
  setBotExecutionBox(agentId: string, executionBoxId: string): Promise<ExecutionBoxesState> {
    return this.workspace.setBotExecutionBox(agentId, executionBoxId);
  }
  completeBoxHandoff(agentId: string, requestId: string): Promise<boolean> {
    return this.workspace.completeBoxHandoff(agentId, requestId);
  }
  ensureBotResumedAfterHandoff(agentId: string, requestId: string): Promise<boolean> {
    return this.host.ensureBotResumedAfterHandoff(agentId, requestId);
  }
  probeAgentBackgroundTasks(agentId: string): Promise<Array<BackgroundTaskInfo>> {
    return this.workspace.probeAgentBackgroundTasks(agentId);
  }
  listConnectorPlugins(): Promise<Array<ConnectorPluginItem>> {
    return this.workspace.listConnectorPlugins();
  }
  installOrUpdateConnector(pluginId: string, variables: Record<string, string>): Promise<boolean> {
    return this.workspace.installOrUpdateConnector(pluginId, variables);
  }
  uninstallConnector(pluginId: string): Promise<boolean> {
    return this.workspace.uninstallConnector(pluginId);
  }
  setConnectorToolPermission(pluginNumericId: string, toolName: string, permission: string): Promise<boolean> {
    return this.workspace.setConnectorToolPermission(pluginNumericId, toolName, permission);
  }
  listAgentSkills(agentId: string): Promise<Array<AgentSkillWorkflowItem>> {
    return this.workspace.listAgentSkills(agentId);
  }
  setSkillPublished(workflowId: string, action: string): Promise<boolean> {
    return this.workspace.setSkillPublished(workflowId, action);
  }
  listAgentAutomations(agentId: string): Promise<Array<AgentAutomationItem>> {
    return this.workspace.listAgentAutomations(agentId);
  }
  createAgentAutomation(agentId: string, draft: AgentAutomationDraft): Promise<Array<AgentAutomationItem>> {
    return this.workspace.createAgentAutomation(agentId, draft);
  }
  updateAgentAutomation(agentId: string, automationId: string, draft: AgentAutomationDraft): Promise<Array<AgentAutomationItem>> {
    return this.workspace.updateAgentAutomation(agentId, automationId, draft);
  }
  setAgentAutomationEnabled(agentId: string, automationId: string, isEnabled: boolean): Promise<Array<AgentAutomationItem>> {
    return this.workspace.setAgentAutomationEnabled(agentId, automationId, isEnabled);
  }
  deleteAgentAutomation(agentId: string, automationId: string): Promise<Array<AgentAutomationItem>> {
    return this.workspace.deleteAgentAutomation(agentId, automationId);
  }
  runAgentAutomationNow(agentId: string, automationId: string): Promise<boolean> {
    return this.workspace.runAgentAutomationNow(agentId, automationId);
  }
  getAutomationWebhookCredential(agentId: string, automationId: string): Promise<AutomationWebhookCredential> {
    return this.workspace.getAutomationWebhookCredential(agentId, automationId);
  }
  getUsageDashboard(period: string, scope?: string): Promise<UsageDashboardData> {
    return this.host.getUsageDashboard(period, scope);
  }
  getBotUsageQuickSummary(agentId: string): Promise<BotUsageQuickSummary> {
    return this.workspace.getBotUsageQuickSummary(agentId);
  }
  getUserProfile(): Promise<UserProfileData> {
    return this.host.getUserProfile();
  }
  saveUserProfile(profile: UserProfileData): Promise<boolean> {
    return this.host.saveUserProfile(profile);
  }
  getBotNotificationRules(): Promise<Array<BotNotificationRule>> {
    return this.host.getBotNotificationRules();
  }
  saveBotNotificationRules(rules: Array<BotNotificationRule>): Promise<boolean> {
    return this.host.saveBotNotificationRules(rules);
  }
  exportMigrationArchive(destFilePath: string): Promise<MigrationJobReport> {
    return this.host.exportMigrationArchive(destFilePath);
  }
  importMigrationArchive(srcFilePath: string): Promise<MigrationJobReport> {
    return this.host.importMigrationArchive(srcFilePath);
  }
  sendQuickIntentMessage(agentId: string, text: string, attachmentPaths: Array<string>, attachmentNames: Array<string>): Promise<boolean> {
    return this.host.sendQuickIntentMessage(agentId, text, attachmentPaths, attachmentNames);
  }

  async runConnectionSpeedtest(onProgress?: (state: ConnectionSpeedtestResult) => void): Promise<ConnectionSpeedtestResult> {
    const samples: Array<number> = [];
    let downloadMbps = 0;
    let uploadMbps = 0;
    const report = (phase: string, percent: number): ConnectionSpeedtestResult => {
      const ping = computePingStats(samples);
      const state: ConnectionSpeedtestResult = { phase: phase, progressPercent: percent, pingMs: ping.pingMs,
        jitterMs: ping.jitterMs, downloadMbps: downloadMbps, uploadMbps: uploadMbps, routeLabel: this.session.tunnel.routeKind(),
        testedAtMs: Date.now(), error: '' };
      onProgress?.(state);
      return state;
    };
    report('ping', 10);
    for (let probe = 0; probe < 4; probe++) {
      const start = Date.now();
      await this.http.json('/local/speedtest/ping');
      samples.push(Math.max(0, Date.now() - start));
      report('ping', 15 + probe * 5);
    }
    report('download', 40);
    const downloadStart = Date.now();
    const downloaded = await this.http.getBinary('/local/speedtest/download?bytes=2097152');
    downloadMbps = computeSpeedMbps(downloaded.byteLength, Date.now() - downloadStart);
    report('download', 70);

    report('upload', 75);
    const upload = new ArrayBuffer(1048576);
    const bytes = new Uint8Array(upload);
    const tile = cryptoFramework.createRandom().generateRandomSync(4096).data;
    for (let offset = 0; offset < bytes.length; offset += tile.length) bytes.set(tile, offset);
    const uploadStart = Date.now();
    const reply = fields(await this.http.postBinaryJson('/local/speedtest/upload', upload));
    const serverMs = num(reply['ms']);
    uploadMbps = computeSpeedMbps(num(reply['bytes']), serverMs > 0 ? serverMs : Date.now() - uploadStart);
    report('upload', 95);
    return report('done', 100);
  }

  recordDiagnostic(category: string, name: string, detail: string): void {
    if (this.localReady) this.local.recordDiagnostic(category, name, detail);
    else CoreLogger.warn(category, name, detail);
  }
  listDiagnostics(): Promise<Array<DiagnosticEventItem>> { return this.local.listDiagnostics(); }
  async exportDiagnosticsJson(): Promise<string> { return JSON.stringify(await this.listDiagnostics()); }

  // -------------------- Upstream v2026.12.07 - v2026.12.13.3 Delegation --------------------

  getContextOverview(): Promise<Array<BotContextSnapshot>> { return this.upstream.getContextOverview(); }
  getBotContextSnapshot(agentId: string, includeItems: boolean = true, category: string = 'all'): Promise<BotContextSnapshot> {
    return this.upstream.getBotContextSnapshot(agentId, includeItems, category);
  }
  forceCompactBotContext(agentId: string, force: boolean = true): Promise<BotContextCompactResult> {
    return this.upstream.forceCompactBotContext(agentId, force);
  }
  listDeletableMessages(agentId: string, limit: number = 200): Promise<Array<DeletableMessageItem>> {
    return this.upstream.listDeletableMessages(agentId, limit);
  }
  deleteTranscriptMessages(agentId: string, entryIds: Array<string>): Promise<MessageDeleteResult> {
    return this.upstream.deleteTranscriptMessages(agentId, entryIds);
  }
  listDesktopPlugins(): Promise<Array<PluginMachineSummary>> { return this.upstream.listDesktopPlugins(); }
  searchPluginMarketplace(query: string = '', category: string = 'all', source: string = 'all'): Promise<PluginMarketplaceResult> {
    return this.upstream.searchPluginMarketplace(query, category, source);
  }
  listPluginRegistries(): Promise<Array<PluginRegistrySource>> { return this.upstream.listPluginRegistries(); }
  addPluginRegistry(registryUrl: string, name: string = ''): Promise<Array<PluginRegistrySource>> {
    return this.upstream.addPluginRegistry(registryUrl, name);
  }
  removePluginRegistry(registryUrl: string): Promise<Array<PluginRegistrySource>> {
    return this.upstream.removePluginRegistry(registryUrl);
  }
  installMarketplacePlugin(pluginId: string, machineId: string = '', registryUrl: string = ''): Promise<boolean> {
    return this.upstream.installMarketplacePlugin(pluginId, machineId, registryUrl);
  }
  uninstallMarketplacePlugin(pluginId: string, machineId: string = ''): Promise<boolean> {
    return this.upstream.uninstallMarketplacePlugin(pluginId, machineId);
  }
  toggleMarketplacePlugin(pluginId: string, enabled: boolean, machineId: string = ''): Promise<boolean> {
    return this.upstream.toggleMarketplacePlugin(pluginId, enabled, machineId);
  }
  issuePluginUiTicket(pluginId: string): Promise<PluginUiTicketResult> { return this.upstream.issuePluginUiTicket(pluginId); }
  sendPluginCommand(machineId: string, pluginId: string, command: string, args?: Fields): Promise<Object> {
    return this.upstream.sendPluginCommand(machineId, pluginId, command, args);
  }
  suggestMessageReplies(agentId: string, subjectText: string, subjectRole: string, context: Array<ReplyContextTurn>): Promise<ReplySuggestionsResult> {
    return this.upstream.suggestMessageReplies(agentId, subjectText, subjectRole, context);
  }
  acceptAutomationSuggestion(agentId: string, entryId: string): Promise<AutomationSuggestionAcceptResult> {
    return this.upstream.acceptAutomationSuggestion(agentId, entryId);
  }
  sendMessageReaction(agentId: string, entryId: string, emoji: string): Promise<boolean> {
    return this.upstream.sendMessageReaction(agentId, entryId, emoji);
  }
  searchTranscriptsFullHistory(query: string, agentId: string = '', beforeSeq: number = 0): Promise<SearchResultBundle> {
    return this.upstream.searchTranscriptsFullHistory(query, agentId, beforeSeq);
  }
  listAgentSkillsDetail(agentId: string): Promise<Array<SkillDetailItem>> { return this.upstream.listAgentSkillsDetail(agentId); }
  addAgentSkill(agentId: string, name: string, description: string, content: string): Promise<boolean> {
    return this.upstream.addAgentSkill(agentId, name, description, content);
  }
  updateAgentSkill(agentId: string, name: string, description: string, content: string): Promise<boolean> {
    return this.upstream.updateAgentSkill(agentId, name, description, content);
  }
  removeAgentSkill(agentId: string, name: string): Promise<boolean> {
    return this.upstream.removeAgentSkill(agentId, name);
  }
  listSkillRevisions(agentId: string, skillName: string): Promise<Array<SkillRevisionItem>> {
    return this.upstream.listSkillRevisions(agentId, skillName);
  }
  revertAgentSkill(agentId: string, skillName: string, revisionId: string): Promise<boolean> {
    return this.upstream.revertAgentSkill(agentId, skillName, revisionId);
  }
  getCanvasPageMetadata(canvasId: string): Promise<CanvasPageMetadata> { return this.upstream.getCanvasPageMetadata(canvasId); }
  setCanvasPageSlug(canvasId: string, slug: string): Promise<CanvasPageMetadata> { return this.upstream.setCanvasPageSlug(canvasId, slug); }
  listPublishedApps(bcId: string = ''): Promise<Array<PublishedAppItem>> { return this.upstream.listPublishedApps(bcId); }
  updatePublishedApp(slug: string, visibility: string, newSlug: string = ''): Promise<boolean> {
    return this.upstream.updatePublishedApp(slug, visibility, newSlug);
  }
  listPublishProposals(bcId: string = ''): Promise<Array<PublishProposalItem>> { return this.upstream.listPublishProposals(bcId); }
  confirmPublishProposal(proposalId: string, slug: string, visibility: string): Promise<boolean> {
    return this.upstream.confirmPublishProposal(proposalId, slug, visibility);
  }
  dismissPublishProposal(proposalId: string): Promise<boolean> { return this.upstream.dismissPublishProposal(proposalId); }
}

let instance: IRokCoreServices | undefined;

export function getRokCore(): IRokCoreServices {
  if (!instance) instance = new RokCore();
  return instance;
}
