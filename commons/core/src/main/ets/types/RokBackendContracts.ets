// Strict ArkTS service contracts between Frontend (UI/State/Extensions)
// and Backend (ets/core/* implemented by Codex 6.2 Astra).

import { common } from '@kit.AbilityKit';
import {
  AgentAutomationDraft,
  AgentAutomationItem,
  AgentSkillWorkflowItem,
  AppSettingsData,
  AttachmentTextPreview,
  AutoApproveRuleItem,
  AutomationWebhookCredential,
  BackgroundTaskInfo,
  BotNotificationRule,
  BotUsageQuickSummary,
  CanvasShareState,
  CanvasSummaryItem,
  ConnectedComputerItem,
  ConnectionRecord,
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
  WidgetSnapshotData
} from './RokTypes';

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

}

export interface IRokModelSuggestionServices {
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
  getUsageDashboard(period: string): Promise<UsageDashboardData>;
  getBotUsageQuickSummary(agentId: string): Promise<BotUsageQuickSummary>;
  getUserProfile(): Promise<UserProfileData>;
  saveUserProfile(profile: UserProfileData): Promise<boolean>;
  getBotNotificationRules(): Promise<Array<BotNotificationRule>>;
  saveBotNotificationRules(rules: Array<BotNotificationRule>): Promise<boolean>;
  exportMigrationArchive(destFilePath: string): Promise<MigrationJobReport>;
  importMigrationArchive(srcFilePath: string): Promise<MigrationJobReport>;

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
  transcribeAudioFile(audioFilePath: string): Promise<string>;
  synthesizeSpeechToFile(text: string, destFilePath: string): Promise<string>;
  readAloudWithSystemPanel(entryId: string, title: string, author: string, text: string): Promise<boolean>;

}

export type IRokMediaVoiceServices = IRokSpeechAndVoiceServices;

export interface IRokExtensionServices {
  // System Extensions & Intents Support (/local/app-intents/* & Form Snapshot)
  initExtension(context: common.Context): Promise<void>;
  saveWidgetSnapshot(snapshot: WidgetSnapshotData): Promise<void>;
  loadWidgetSnapshot(): Promise<WidgetSnapshotData>;
  sendQuickIntentMessage(agentId: string, text: string, attachmentPaths: Array<string>, attachmentNames: Array<string>): Promise<boolean>;

}

export interface IRokDiagnosticsServices {
  // Diagnostics
  recordDiagnostic(category: string, name: string, detail: string): void;
  listDiagnostics(): Promise<Array<DiagnosticEventItem>>;
  exportDiagnosticsJson(): Promise<string>;
}

export interface IRokCoreServices extends IRokLifecycleServices, IRokPairingServices, IRokStreamServices,
  IRokConversationServices, IRokModelSuggestionServices, IRokWorkspaceServices, IRokSpeechAndVoiceServices,
  IRokExtensionServices, IRokDiagnosticsServices {}
