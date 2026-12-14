// Strict ArkTS service contracts between Frontend (UI/State/Extensions)
// and Backend (ets/core/* implemented by Codex 6.2 Astra).

import { common } from '@kit.AbilityKit';
import {
  AgentAutomationDraft,
  BotVoicePreference,
  VoiceCallOptions,
  VoiceCallRecord,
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
} from './RokTypes';
import { ReplyContextTurn } from '../api/UpstreamApi';
import { Fields } from '../api/Wire';

export interface StreamCallbacks {
  onStateChanged: (state: TransportState) => void;
  onEventFrame: (frame: SseFrame) => void;
  onNotificationFrame: (title: string, body: string, agentId: string, eventId: string) => void;
  onUnauthorized: () => void;
}

export interface VoiceSessionCallbacks {
  onStateChanged: (state: string, detail: string) => void;
  onTranscript: (role: string, text: string) => void;
  onAudioLevel?: (level: number) => void;
}

export interface IRokLifecycleServices {
  listSavedAccounts(): Promise<Array<SavedAccountItem>>;
  switchSavedAccount(accountId: string): Promise<ConnectionRecord | null>;
  removeSavedAccount(accountId: string, revokeOnHost: boolean): Promise<boolean>;
  prepareAddNewAccount(): Promise<void>;
  setPreferTailcat(preferTailcat: boolean): Promise<ConnectionRecord>;
  // Lifecycle & Persistence
  init(context: common.Context): Promise<void>;
  loadConnection(): Promise<ConnectionRecord>;
  saveConnection(record: ConnectionRecord): Promise<void>;
  disconnectAndRevoke(revokeOnHost: boolean): Promise<void>;
  loadAppSettings(): Promise<AppSettingsData>;
  saveAppSettings(settings: AppSettingsData): Promise<void>;

  getPushConfig(): Promise<PushConfigData>;
  savePushConfig(config: PushConfigData): Promise<PushConfigData>;
  testPushNotification(agentId: string): Promise<boolean>;
  publishLocalNotification(title: string, body: string, agentId: string, eventId: string): Promise<void>;
  checkHarmonyUpdate(force: boolean): Promise<HarmonyUpdateManifest>;
  downloadHarmonyUpdate(manifest: HarmonyUpdateManifest, destFilePath: string, onProgress: (p: UpdateDownloadProgress) => void): Promise<UpdateDownloadProgress>;
}

export interface IRokPairingServices {
  // Pairing, QR Parse, mDNS & Tailcat
  parseQrPairPayload(rawScanText: string): QrPairPayload | null;
  startMdnsDiscovery(context: common.Context, onFound: (host: DiscoveredHost) => void): void;
  stopMdnsDiscovery(): void;
  pairWithHost(
    rawAddress: string,
    secret: string,
    useAdminPassword: boolean,
    deviceName: string,
    allowInsecure: boolean,
    username?: string
  ): Promise<PairResult>;
  changeAccountPassword(currentPassword: string, newPassword: string): Promise<boolean>;
  ensureTransportReady(): Promise<string>;
  getTailcatStatus(): TailcatTunnelStatus;

}

export interface IRokStreamServices {
  // Realtime SSE Streams (/events & /notifications/events)
  startRealtimeStreams(callbacks: StreamCallbacks): void;
  reconnectRealtimeStreams(onlyIfStaleMs: number): void;
  stopRealtimeStreams(): void;
  setAppForeground(inForeground: boolean): Promise<void>;
  setViewingChat(agentId: string): void;
  getTransportState(): TransportState;
  parseRealtimeFrame(frame: SseFrame): RealtimeStreamDelta;

}

export interface IRokConversationServices {
  getSidebarSections(): Promise<Array<SidebarSectionItem>>;
  saveSidebarSections(sections: Array<SidebarSectionItem>): Promise<boolean>;
  // Core Host & Conversation RPCs (/api/*)
  getLocalStatus(): Promise<HostLocalStatus>;
  listAgents(): Promise<Array<RokAgentSummary>>;
  loadCachedAgents(): Promise<Array<RokAgentSummary>>;
  saveCachedAgents(agents: Array<RokAgentSummary>): Promise<void>;
  hydrateCachedAgentsMedia(agents: Array<RokAgentSummary>): void;
  getTranscriptWindow(agentId: string, limit: number, beforeSeq: number): Promise<TranscriptWindowPage>;
  loadCachedTranscript(agentId: string): Promise<TranscriptWindowPage>;
  saveCachedTranscript(agentId: string, page: TranscriptWindowPage): Promise<void>;
  markAgentRead(agentId: string): Promise<void>;
  activateAgentSession(agentId: string): Promise<void>;
  sendPrompt(input: SendPromptInput): Promise<SendPromptResult>;
  cancelPrompt(agentId: string): Promise<boolean>;
  respondApproval(agentId: string, approvalId: string, approved: boolean, resolution?: string): Promise<boolean>;
  listAutoApproveRules(): Promise<Array<AutoApproveRuleItem>>;
  listAutoApproveAudit(limit: number): Promise<Array<AutoApproveAuditItem>>;
  saveAutoApproveRule(ruleText: string): Promise<boolean>;
  deleteAutoApproveRule(ruleId: string): Promise<boolean>;
  submitSecretRequest(agentId: string, entryId: string, secretValue: string): Promise<boolean>;
  resolveCredentialCard(agentId: string, entryId: string, approved: boolean, secretValue: string): Promise<boolean>;
  submitUserFormCard(agentId: string, entryId: string, values: Record<string, string>): Promise<boolean>;
  dismissUserFormCard(agentId: string, entryId: string): Promise<boolean>;
  listVaultSecrets(): Promise<Array<VaultSecretItem>>;
  saveVaultSecret(name: string, value: string): Promise<boolean>;
  deleteVaultSecret(name: string): Promise<boolean>;
  createBot(name: string, description: string, avatarColor: string, avatarShape: string): Promise<RokAgentSummary | null>;
  createGroupWithRollback(draft: CreateGroupDraft): Promise<CreateGroupResult>;
  setGroupMembers(groupId: string, memberAgentIds: Array<string>): Promise<boolean>;
  startFreshConversation(agentId: string): Promise<boolean>;
  updateAgentProfile(
    agentId: string,
    name: string,
    title: string,
    description: string,
    avatarShape: string,
    avatarColor: string,
    avatarBase64Png: string,
    clearAvatar: boolean
  ): Promise<boolean>;
  generateAvatarImage(subject: string): Promise<string>;
  deleteAgents(ids: Array<string>): Promise<boolean>;
  uploadAttachmentFile(localFilePath: string, fileName: string, mimeType: string): Promise<UploadedAttachmentRef>;
  fetchAuthenticatedBinary(rawUrlOrPath: string): Promise<ArrayBuffer>;
  peekAttachmentDataUrl(rawUrlOrPath: string, agentId: string): string;
  resolveAttachmentDataUrl(rawUrlOrPath: string, agentId: string): Promise<string>;
  downloadMessageAttachmentToTemp(agentId: string, attachment: TranscriptAttachment): Promise<string>;
  readAttachmentTextPreview(agentId: string, attachment: TranscriptAttachment): Promise<AttachmentTextPreview>;
  searchGlobal(query: string, mediaOnly: boolean): Promise<SearchResultBundle>;
  searchConversation(agentId: string, query: string, beforeSeq: number): Promise<SearchResultBundle>;
  rerunAutomation(agentId: string, automationId: string): Promise<boolean>;
  // In-Chat Message Delete, Reactions, Reply Suggestions & Full-History Search (v2026.12.11 - 1.31.0)
  listDeletableMessages(agentId: string, limit?: number): Promise<Array<DeletableMessageItem>>;
  deleteTranscriptMessages(agentId: string, entryIds: Array<string>): Promise<MessageDeleteResult>;
  suggestMessageReplies(agentId: string, subjectText: string, subjectRole: string, context: Array<ReplyContextTurn>): Promise<ReplySuggestionsResult>;
  acceptAutomationSuggestion(agentId: string, entryId: string): Promise<AutomationSuggestionAcceptResult>;
  sendMessageReaction(agentId: string, entryId: string, emoji: string): Promise<boolean>;
  searchTranscriptsFullHistory(query: string, agentId?: string, beforeSeq?: number): Promise<SearchResultBundle>;

}

export interface IRokModelSuggestionServices {
  forceReloadModelConfig(adminPassword?: string): Promise<ModelSaveResult>;
  // Models & Routing (/local/model/*)
  getModelConfig(): Promise<ModelConfigState>;
  saveModelConfig(state: ModelConfigState, adminPassword: string): Promise<ModelSaveResult>;
  fetchModelCatalog(apiFormat: string, baseUrl: string, apiKey: string, providerId: string, adminPassword: string): Promise<Array<ModelCatalogItem>>;
  testModelProfile(profileId: string, state: ModelConfigState, adminPassword: string): Promise<ModelTestResult>;

  // Suggestions v2 (/local/suggestions/*)
  getSuggestionSettings(): Promise<SuggestionSettings>;
  saveSuggestionSettings(settings: SuggestionSettings): Promise<boolean>;
  listCustomPhrases(): Promise<Array<CustomPhraseItem>>;
  saveCustomPhrase(id: string, text: string): Promise<Array<CustomPhraseItem>>;
  deleteCustomPhrase(id: string): Promise<Array<CustomPhraseItem>>;
  reorderCustomPhrases(orderedIds: Array<string>): Promise<Array<CustomPhraseItem>>;
  clearLearnedHabits(): Promise<boolean>;
  fetchConversationSuggestions(agentId: string, draftText: string, locale?: string, quotes?: Array<string>): Promise<SuggestionsFetchResult>;
  completeSuggestion(agentId: string, draftText: string, locale?: string): Promise<string>;
  sendSuggestionFeedback(agentId: string, text: string, source: string, action: string, shown?: Array<string>): Promise<void>;

}

export interface IRokWorkspaceServices {
  getTasksOverview(): Promise<Array<TaskOverviewBotItem>>;
  getAgentTaskProgress(agentId: string, history?: boolean): Promise<AgentTaskProgressSnapshot | null>;
  mutateAgentTask(agentId: string, op: string, key: string, status: string, title: string, notes?: string): Promise<AgentTaskProgressSnapshot | null>;
  nudgeAgentTask(agentId: string, kind: string, workId?: string): Promise<AgentTaskProgressSnapshot | null>;
  getProactiveSettings(): Promise<ProactiveSettingsBundle>;
  saveProactiveDefaults(bundle: ProactiveSettingsBundle, defaults: ProactiveDefaultsConfig): Promise<ProactiveSettingsBundle>;
  saveBotProactiveRule(bundle: ProactiveSettingsBundle, agentId: string, rule: ProactiveBotRuleDraft): Promise<ProactiveSettingsBundle>;
  getProactiveHistory(agentId: string, limit: number): Promise<Array<ProactiveHistoryItem>>;
  triggerProactiveTest(agentId: string, hint?: string): Promise<ProactiveTriggerResult>;

  // Library & Canvas (/local/files*, /local/canvases, /local/mobile-rpc/*)
  listLibraryFiles(agentId: string): Promise<Array<LibraryFileItem>>;
  uploadLibraryFile(agentId: string, localFilePath: string, fileName: string): Promise<boolean>;
  downloadLibraryFileToTemp(agentId: string, remotePath: string, fileName: string): Promise<string>;
  deleteLibraryFile(agentId: string, remotePath: string): Promise<boolean>;
  listCanvases(agentId: string): Promise<Array<CanvasSummaryItem>>;
  fetchCanvasOfflineHtml(canvasId: string): Promise<string>;
  getCanvasShareState(canvasId: string): Promise<CanvasShareState>;
  setCanvasVisibility(canvasId: string, makePublic: boolean, regenerateToken: boolean): Promise<CanvasShareState>;

  // Computers & VNC (/local/computers, /api/getForeverBoxStatus, /api/handBackForeverBox)
  listComputers(): Promise<Array<ConnectedComputerItem>>;
  getForeverBoxViewer(agentId: string, ensureRunning: boolean): Promise<ForeverBoxStatus>;
  getExecutionBoxesState(agentId: string): Promise<ExecutionBoxesState>;
  setBotExecutionBox(agentId: string, executionBoxId: string): Promise<ExecutionBoxesState>;
  completeBoxHandoff(agentId: string, requestId: string): Promise<boolean>;
  ensureBotResumedAfterHandoff(agentId: string, requestId: string): Promise<boolean>;
  probeAgentBackgroundTasks(agentId: string): Promise<Array<BackgroundTaskInfo>>;

  // Connectors & Skills (/local/mobile-rpc/*, /api/getAgentWorkflows, /api/publishSkill)
  listConnectorPlugins(): Promise<Array<ConnectorPluginItem>>;
  installOrUpdateConnector(pluginId: string, variables: Record<string, string>): Promise<boolean>;
  uninstallConnector(pluginId: string): Promise<boolean>;
  setConnectorToolPermission(pluginNumericId: string, toolName: string, permission: string): Promise<boolean>;
  listAgentSkills(agentId: string): Promise<Array<AgentSkillWorkflowItem>>;
  setSkillPublished(workflowId: string, action: string): Promise<boolean>; // 'publish' | 'sync' | 'unpublish'

  // Per-Bot Routines / Automations (/api/*AgentAutomation* & /api/getAutomationWebhookCredential)
  listAgentAutomations(agentId: string): Promise<Array<AgentAutomationItem>>;
  createAgentAutomation(agentId: string, draft: AgentAutomationDraft): Promise<Array<AgentAutomationItem>>;
  updateAgentAutomation(agentId: string, automationId: string, draft: AgentAutomationDraft): Promise<Array<AgentAutomationItem>>;
  setAgentAutomationEnabled(agentId: string, automationId: string, isEnabled: boolean): Promise<Array<AgentAutomationItem>>;
  deleteAgentAutomation(agentId: string, automationId: string): Promise<Array<AgentAutomationItem>>;
  runAgentAutomationNow(agentId: string, automationId: string): Promise<boolean>;
  getAutomationWebhookCredential(agentId: string, automationId: string): Promise<AutomationWebhookCredential>;

  // Usage, Profile & Migration
  getUsageDashboard(period: string, scope?: string): Promise<UsageDashboardData>;
  getBotUsageQuickSummary(agentId: string): Promise<BotUsageQuickSummary>;
  getUserProfile(): Promise<UserProfileData>;
  saveUserProfile(profile: UserProfileData): Promise<boolean>;
  getBotNotificationRules(): Promise<Array<BotNotificationRule>>;
  saveBotNotificationRules(rules: Array<BotNotificationRule>): Promise<boolean>;
  exportMigrationArchive(destFilePath: string): Promise<MigrationJobReport>;
  importMigrationArchive(srcFilePath: string): Promise<MigrationJobReport>;

  // Bot Context Window Inspector (#277)
  getContextOverview(): Promise<Array<BotContextSnapshot>>;
  getBotContextSnapshot(agentId: string, includeItems?: boolean, category?: string): Promise<BotContextSnapshot>;
  forceCompactBotContext(agentId: string, force?: boolean): Promise<BotContextCompactResult>;

  // Experimental Plugin Marketplace & Workbench (#255/#263/#266)
  listDesktopPlugins(): Promise<Array<PluginMachineSummary>>;
  searchPluginMarketplace(query?: string, category?: string, source?: string): Promise<PluginMarketplaceResult>;
  listPluginRegistries(): Promise<Array<PluginRegistrySource>>;
  addPluginRegistry(registryUrl: string, name?: string): Promise<Array<PluginRegistrySource>>;
  removePluginRegistry(registryUrl: string): Promise<Array<PluginRegistrySource>>;
  installMarketplacePlugin(pluginId: string, machineId?: string, registryUrl?: string): Promise<boolean>;
  uninstallMarketplacePlugin(pluginId: string, machineId?: string): Promise<boolean>;
  toggleMarketplacePlugin(pluginId: string, enabled: boolean, machineId?: string): Promise<boolean>;
  issuePluginUiTicket(pluginId: string): Promise<PluginUiTicketResult>;
  sendPluginCommand(machineId: string, pluginId: string, command: string, args?: Fields): Promise<Object>;

  // Skills Revisions, Shared Pages Custom Slug & Published Apps (1.31.0)
  listAgentSkillsDetail(agentId: string): Promise<Array<SkillDetailItem>>;
  addAgentSkill(agentId: string, name: string, description: string, content: string): Promise<boolean>;
  updateAgentSkill(agentId: string, name: string, description: string, content: string): Promise<boolean>;
  removeAgentSkill(agentId: string, name: string): Promise<boolean>;
  listSkillRevisions(agentId: string, skillName: string): Promise<Array<SkillRevisionItem>>;
  revertAgentSkill(agentId: string, skillName: string, revisionId: string): Promise<boolean>;
  getCanvasPageMetadata(canvasId: string): Promise<CanvasPageMetadata>;
  setCanvasPageSlug(canvasId: string, slug: string): Promise<CanvasPageMetadata>;
  listPublishedApps(bcId?: string): Promise<Array<PublishedAppItem>>;
  updatePublishedApp(slug: string, visibility: string, newSlug?: string): Promise<boolean>;
  listPublishProposals(bcId?: string): Promise<Array<PublishProposalItem>>;
  confirmPublishProposal(proposalId: string, slug: string, visibility: string): Promise<boolean>;
  dismissPublishProposal(proposalId: string): Promise<boolean>;

}

export interface IRokSpeechAndVoiceServices {
  // Voice Call, Dictation STT & Read-Aloud TTS
  startVoiceCall(context: common.UIAbilityContext, agentId: string, callbacks: VoiceSessionCallbacks): Promise<boolean>;
  stopVoiceCall(): Promise<void>;
  setVoiceMuted(muted: boolean): void;
  isVoiceMuted(): boolean;
  setVoiceSpeakerOn(speakerOn: boolean): void;
  isVoiceSpeakerOn(): boolean;
  isVoiceRunning(): boolean;
  getVoiceOptions(): Promise<VoiceCallOptions>;
  loadBotVoicePreference(agentId: string): Promise<BotVoicePreference>;
  saveBotVoicePreference(agentId: string, preference: BotVoicePreference): Promise<boolean>;
  previewVoiceSample(agentId: string, sampleText: string, preference: BotVoicePreference): Promise<boolean>;
  replayVoiceCallTurn(agentId: string, speaker: string, text: string): Promise<boolean>;
  stopVoicePreviewOrReplay(): void;
  isVoicePreviewOrReplayActive(): boolean;
  getVoiceCallRecord(agentId: string, callId: string): Promise<VoiceCallRecord | null>;
  transcribeAudioFile(audioFilePath: string): Promise<string>;
  synthesizeSpeechToFile(text: string, destFilePath: string): Promise<string>;
  readAloudWithSystemPanel(entryId: string, title: string, author: string, text: string): Promise<boolean>;

}

export type IRokMediaVoiceServices = IRokSpeechAndVoiceServices;

export interface IRokExtensionServices {
  // System Extensions & Intents Support (/local/app-intents/* & Form Snapshot)
  initExtension(context: common.Context): Promise<void>;
  refreshExtensionState(context: common.Context): Promise<void>;
  saveWidgetSnapshot(snapshot: WidgetSnapshotData): Promise<void>;
  loadWidgetSnapshot(): Promise<WidgetSnapshotData>;
  sendQuickIntentMessage(agentId: string, text: string, attachmentPaths: Array<string>, attachmentNames: Array<string>): Promise<boolean>;

}

export interface IRokDiagnosticsServices {
  runConnectionSpeedtest(onProgress?: (state: ConnectionSpeedtestResult) => void): Promise<ConnectionSpeedtestResult>;
  // Diagnostics
  recordDiagnostic(category: string, name: string, detail: string): void;
  listDiagnostics(): Promise<Array<DiagnosticEventItem>>;
  exportDiagnosticsJson(): Promise<string>;
}

export interface IRokCoreServices extends IRokLifecycleServices, IRokPairingServices, IRokStreamServices,
  IRokConversationServices, IRokModelSuggestionServices, IRokWorkspaceServices, IRokSpeechAndVoiceServices,
  IRokExtensionServices, IRokDiagnosticsServices {}

export type IRokCoreContract = IRokCoreServices;
