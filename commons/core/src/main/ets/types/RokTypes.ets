// Strict ArkTS shared data models for RokBot HarmonyOS NEXT Native Edition.
// Shared contract between Frontend (ets/theme, state, components, features, extensions)
// and Backend (ets/core/* implemented by Codex 6.2 Astra).
// IMPORTANT: Keep 100% compliant with ArkTS strict rules (no any/unknown, no index signatures).

export type TransportState = 'disconnected' | 'connecting' | 'online' | 'reconnecting' | 'offline' | 'unauthorized';
export type BreakpointTier = 'sm' | 'md' | 'lg';
export type SecondaryStageKind = 'none' | 'canvas' | 'library' | 'computer' | 'skills' | 'automations';

export interface ConnectionRecord {
  serverUrl: string;
  displayServer: string;
  token: string;
  tailcat: boolean;
  tailcatTarget: string;
  tailcatPort: number;
  allowInsecure: boolean;
  deviceId: string;
  clientDeviceId: string;
}

export interface DiscoveredHost {
  name: string;
  url: string;
  host: string;
  port: number;
}

export interface QrPairPayload {
  server: string;
  pairingKey: string;
  allowInsecure: boolean;
  hostName: string;
  inviteUrl?: string;
}

export interface PairResult {
  ok: boolean;
  record?: ConnectionRecord;
  error?: string;
}

export interface HostLocalStatus {
  ok: boolean;
  connected: boolean;
  needsModel: boolean;
  hostName: string;
  version: string;
  role: string;
  userId?: string;
  isAdmin?: boolean;
  canConfigureModel?: boolean;
  hostConfigReadOnly?: boolean;
}

export interface TailcatTunnelStatus {
  state: string;
  healthy: boolean;
  listen: string;
  peer: string;
  error: string;
}

// -------------------- Agents, Groups & Transcripts --------------------

export interface BackgroundTaskInfo {
  id: string;
  kind: string; // 'subagent' | 'shell' | 'task' | 'cloud'
  subagentType: string;
  title: string;
  startedAtMs: number;
}

export interface RokAgentSummary {
  id: string;
  name: string;
  title: string;
  description: string;
  role: string;
  avatarShape: string;
  avatarColor: string;
  avatarUrl: string;
  avatarDataUrl: string;
  isGroup: boolean;
  memberIds: Array<string>;
  activeGroupMemberId?: string;
  pinned: boolean;
  muted: boolean;
  unreadCount: number;
  running: boolean;
  backgroundRunning?: boolean;
  backgroundTaskLabel?: string;
  backgroundSubagentType?: string;
  awaitingApproval: boolean;
  pendingActionKind?: string;
  handoffReason?: string;
  hasCustomAvatar?: boolean;
  lastMessagePreview: string;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface TranscriptAttachment {
  name: string;
  path: string;
  mimeType: string;
  sizeBytes: number;
  url: string;
  localUri: string;
  sourcePath?: string;
}

export interface AttachmentTextPreview {
  ok: boolean;
  kind: string; // 'html' | 'markdown' | 'json' | 'csv' | 'text'
  title: string;
  mimeType: string;
  text: string;
  sizeBytes: number;
  truncated: boolean;
  error: string;
}

export interface TranscriptToolCall {
  id: string;
  name: string;
  status: string; // 'running' | 'completed' | 'failed' | 'awaiting_approval' | 'approved' | 'always' | 'denied' | 'expired'
  summary: string;
  inputJson: string;
  outputText: string;
  approvalId: string;
  riskReason: string;
  surface?: string;
  command?: string;
  fullRequest?: string;
  cardTarget?: string;
  cardDescription?: string;
  actionDescription?: string;
  cautionNote?: string;
  proposedRule?: string;
  expiresAtMs?: number;
  approvalKind?: string;
}

export interface UserFormFieldSpec {
  id: string;
  label: string;
  fieldType: string; // 'text' | 'password' | 'select' | 'textarea' | 'boolean'
  placeholder: string;
  required: boolean;
  secret: boolean;
  defaultValue: string;
  options: Array<string>;
}

export interface VaultSecretItem {
  name: string;
  maskedHint: string;
  updatedAtMs: number;
}

export interface AutoApproveRuleItem {
  id: string;
  rule: string;
  createdAtMs: number;
}

export interface TranscriptCanvasRef {
  canvasId: string;
  title: string;
  url: string;
  isPublic: boolean;
}

export interface TranscriptAutomationRef {
  automationId: string;
  title: string;
  scheduleText: string;
}

export interface TranscriptEntry {
  id: string;
  seq: number;
  agentId: string;
  senderName: string;
  senderAgentId: string;
  role: string; // 'user' | 'assistant' | 'system' | 'tool'
  text: string;
  reasoningText: string;
  streaming: boolean;
  status: string; // 'sending' | 'sent' | 'failed'
  replyToId: string;
  replyPreview: string;
  timestampMs: number;
  attachments: Array<TranscriptAttachment>;
  toolCalls: Array<TranscriptToolCall>;
  canvases: Array<TranscriptCanvasRef>;
  automations: Array<TranscriptAutomationRef>;
  clientNonce?: string;
  renderKey?: string;
  widgetPrompt?: string;
  widgetOptions?: Array<string>;
  widgetMultiSelect?: boolean;
  widgetRespondedValue?: string;
  widgetDismissed?: boolean;
  cardKind?: string;
  cardTitle?: string;
  cardMeta?: string;
  isInternalActivity?: boolean;
  secretLabel?: string;
  secretName?: string;
  secretDescription?: string;
  secretProvided?: boolean;
  credentialExpiresAtMs?: number;
  credentialResolved?: boolean;
  formRequestId?: string;
  formFields?: Array<UserFormFieldSpec>;
  formResolution?: string;
  boxRequestId?: string;
  boxInstruction?: string;
  boxReason?: string;
  boxResolution?: string;
}

export interface TranscriptWindowPage {
  entries: Array<TranscriptEntry>;
  nextBeforeSeq: number;
  hasMore: boolean;
}

export interface SendPromptInput {
  agentId: string;
  clientNonce: string;
  prompt: string;
  replyToId: string;
  attachmentPaths: Array<string>;
  attachmentNames: Array<string>;
  isFork: boolean;
}

export interface SendPromptResult {
  accepted: boolean;
  echoEntryId: string;
  error: string;
}

export interface UploadedAttachmentRef {
  ok: boolean;
  path: string;
  name: string;
  sizeBytes: number;
  mimeType: string;
  error: string;
}

export interface SearchMatchItem {
  id: string;
  agentId: string;
  agentName: string;
  entryId: string;
  title: string;
  snippet: string;
  role: string;
  timestampMs: number;
  mediaUrl: string;
}

export interface SearchResultBundle {
  matches: Array<SearchMatchItem>;
  coverageKind: string; // 'complete' | 'recent' | 'resumable'
  nextBeforeSeq: number;
}

// -------------------- SSE Event Stream --------------------

export interface SseFrame {
  id: string;
  event: string;
  channel: string;
  rawJson: string;
  agentId: string;
}

export interface RealtimeStreamDelta {
  kind: string; // 'transcript_snapshot' | 'transcript_appended' | 'transcript_updated' | 'transcript_removed' | 'transcript_cleared' | 'approval_status_updated' | 'agents_snapshot' | 'agent_upserted' | 'agent_activity' | 'forever_box_updated' | 'other'
  boxStatus?: ForeverBoxStatus;
  agentId: string;
  entry: TranscriptEntry | null;
  entries: Array<TranscriptEntry>;
  removedEntryId: string;
  agents: Array<RokAgentSummary>;
  upsertedAgent: RokAgentSummary | null;
  activityPhase: string;
  activityLabel?: string;
  isRunning: boolean;
  hasRunningFlag: boolean;
  statusUpdateEntryId?: string;
  statusUpdateRequestId?: string;
  statusUpdateValue?: string;
  errorTitle?: string;
  errorDetail?: string;
  errorKind?: string;
}

// -------------------- Group Creation (RBGroupCreate parity) --------------------

export interface CreateGroupDraft {
  selectedAgentIds: Array<string>;
  inlineNewBotNames: Array<string>;
  initialPrompt: string;
}

export interface CreateGroupResult {
  ok: boolean;
  groupId: string;
  createdTempBotIds: Array<string>;
  error: string;
}

// -------------------- Models & Routing (RBModels parity) --------------------

export interface ModelProviderItem {
  id: string;
  name: string;
  apiFormat: string; // 'openai' | 'openai-responses' | 'anthropic'
  baseUrl: string;
  apiKey: string; // Empty string preserves existing Host secret
  hasSavedKey: boolean;
}

export interface ModelProfileItem {
  id: string;
  name: string;
  providerId: string;
  modelId: string;
  reasoningEffort: string; // 'default' | 'none' | 'minimal' | 'low' | 'medium' | 'high' | 'xhigh' | 'max'
  contextWindow: number;
  compactionThreshold: number;
}

export interface BotModelRoute {
  agentId: string;
  primaryProfileId: string;
  fallbackProfileIds: Array<string>; // Up to 8 fallbacks
}

export interface ScenarioRoutesConfig {
  suggestions: string;
  compaction: string;
  memory: string;
  autoReview: string;
  subagent: string;
  automation: string;
}

export interface ModelCatalogItem {
  id: string;
  contextWindow: number;
  reasoningEfforts: Array<string>;
}

export interface ModelConfigState {
  providers: Array<ModelProviderItem>;
  profiles: Array<ModelProfileItem>;
  defaultPrimaryProfileId: string;
  defaultFallbackProfileIds: Array<string>;
  scenarioRoutes: ScenarioRoutesConfig;
  botRoutes: Array<BotModelRoute>;
  rawAdaptiveRoutingJson: string; // Preserved verbatim on PUT /local/model
}

export interface ModelSaveResult {
  ok: boolean;
  requiresAdminPassword: boolean;
  forbiddenForMember?: boolean;
  error: string;
}

export interface ModelTestResult {
  ok: boolean;
  latencyMs: number;
  replyPreview: string;
  requiresAdminPassword: boolean;
  forbiddenForMember?: boolean;
  error: string;
}

// -------------------- Suggestions v2 (RBSuggestions parity) --------------------

export interface SuggestionSettings {
  enabled: boolean;
  aiEnabled: boolean;
  completionEnabled: boolean;
  learningEnabled: boolean;
  localCompletionEnabled: boolean;
}

export interface CustomPhraseItem {
  id: string;
  text: string;
  order: number;
}

export interface SuggestionCandidate {
  id: string;
  text: string;
  source: string; // 'phrase' | 'model' | 'habit'
  score: number;
}

export interface SuggestionsFetchResult {
  ok: boolean;
  items: Array<SuggestionCandidate>;
  frequentSuggestions: Array<string>;
  completionCandidates: Array<string>;
}

// -------------------- Library & Canvas (RBLibrary & RBCanvas parity) --------------------

export interface LibraryFileItem {
  name: string;
  path: string;
  sizeBytes: number;
  mimeType: string;
  updatedAtMs: number;
  sha256?: string;
}

export interface CanvasSummaryItem {
  id: string;
  agentId: string;
  title: string;
  visibility: string; // 'PRIVATE' | 'PUBLIC'
  publicUrl: string;
  appUrl: string;
  updatedAtMs: number;
}

export interface CanvasShareState {
  canvasId: string;
  title: string;
  isPublic: boolean;
  publicUrl: string;
  updatedAtMs: number;
}

// -------------------- Computers & Remote Desktop (RBComputers parity) --------------------

export interface ConnectedComputerItem {
  id: string;
  label: string;
  platform: string;
  connected: boolean;
  capabilitiesText: string;
}

export interface ForeverBoxStatus {
  available: boolean;
  running: boolean;
  slot: string; // 'desktop' | 'fork' | custom box path
  vncUrl: string;
  localViewerUrl: string;
  mode?: string; // 'box' | 'none' | 'unavailable'
  boxId?: string;
  boxName?: string;
  boxKind?: string; // 'local' | 'instabox' | 'remote' | 'none'
  httpCode?: number;
  state?: string;
  error?: string;
  handoffRequestId?: string;
  handoffInstruction?: string;
}

/** The handoff request the Host itself reports as live for a Bot's box. */
export interface BoxHandoffLive {
  requestId: string;
  instruction: string;
}

/** The one pending screen handoff of a Bot that every surface renders and hands back. */
export interface BoxHandoffView {
  agentId: string;
  requestId: string;
  instruction: string;
  entryId: string;
  returning: boolean;
}

// -------------------- Connectors & Skills (RBConnectors & RBSharing parity) --------------------

export interface ConnectorVariableField {
  key: string;
  title: string;
  secret: boolean;
  required: boolean;
  configured: boolean;
}

export interface ConnectorToolPermissionItem {
  toolName: string;
  permission: string; // 'ALWAYS_ALLOW' | 'NEEDS_APPROVAL' | 'BLOCKED' | 'UNSPECIFIED'
}

export interface ConnectorPluginItem {
  id: string;
  numericId: string;
  name: string;
  description: string;
  logoUrl: string;
  installed: boolean;
  authType: string; // 'none' | 'api-key' | 'bearer' | 'oauth'
  oauthAdded?: boolean;
  oauthConnected: boolean;
  oauthAuthorizeUrl: string;
  fields: Array<ConnectorVariableField>;
  tools: Array<ConnectorToolPermissionItem>;
}

export interface AgentSkillWorkflowItem {
  id: string;
  name: string;
  description: string;
  version: number;
  publishedByCurrentUser: boolean;
  updatedAtMs: number;
}

export interface AgentAutomationRunItem {
  id: string;
  trigger: string; // 'cron' | 'webhook' | 'manual' | 'event'
  status: string; // 'ok' | 'running' | 'error' | 'interrupted' | 'skipped'
  startedAtMs: number;
  finishedAtMs: number;
  detail: string;
}

export interface AgentAutomationItem {
  id: string;
  name: string;
  prompt: string;
  isEnabled: boolean;
  triggerType: string; // 'cron' | 'webhook'
  schedule: string;
  timeZone: string;
  createdAtMs: number;
  updatedAtMs: number;
  lastRunAtMs: number;
  nextRunAtMs: number;
  lastRunStatus: string;
  runCount: number;
  runs: Array<AgentAutomationRunItem>;
}

export interface AgentAutomationDraft {
  name: string;
  prompt: string;
  triggerType: string; // 'cron' | 'webhook'
  schedule: string;
  timeZone: string;
  isEnabled: boolean;
}

export interface AutomationWebhookCredential {
  url: string;
  key: string;
}

export interface BotUsageQuickSummary {
  loaded: boolean;
  hasUsage: boolean;
  todayTokens: number;
  todayRequests: number;
  weekTokens: number;
}

// -------------------- Usage Dashboard (RBUsage parity) --------------------

export interface UsageDailyPoint {
  dateLabel: string;
  inputTokens: number;
  outputTokens: number;
  totalTokens: number;
  requests: number;
  costUsd: number;
}

export interface UsageBreakdownRow {
  key: string;
  label: string;
  requests: number;
  totalTokens: number;
  costUsd: number;
}

export interface UsageDashboardData {
  period: string; // '7d' | '30d' | 'all'
  totalRequests: number;
  totalInputTokens: number;
  totalOutputTokens: number;
  totalCostUsd: number;
  dailySeries: Array<UsageDailyPoint>;
  byModel: Array<UsageBreakdownRow>;
  byAgent: Array<UsageBreakdownRow>;
}

// -------------------- Profile, Push, Notification, Migrate, Updater, Diagnostics --------------------

export interface UserProfileData {
  userName: string;
  hostName: string;
  avatarStyle: string;
  avatarDataUrl: string;
}

export interface PushConfigData {
  provider: string; // 'huawei' | 'bark' | 'ntfy' | 'webhook' | 'none'
  huaweiToken: string;
  barkUrl: string;
  ntfyUrl: string;
  webhookUrl: string;
  notificationAuthorized: boolean;
  registrationError: string;
}

export interface BotNotificationRule {
  agentId: string;
  agentName: string;
  muted: boolean;
  notifyApprovalsOnly: boolean;
}

export interface MigrationJobReport {
  ok: boolean;
  importedBots: number;
  importedMemories: number;
  archiveSizeBytes: number;
  summaryText: string;
  error: string;
}

export interface HarmonyUpdateManifest {
  available: boolean;
  schema: string; // 'rokbot-harmony-update/v1'
  versionName: string;
  versionCode: number;
  bundleName: string;
  sizeBytes: number;
  sha256: string;
  releaseNotes: string;
  downloadUrl: string;
  appGalleryUrl: string;
  enterpriseInstallUrl: string;
  publishedAt: string;
}

export interface UpdateDownloadProgress {
  downloadedBytes: number;
  totalBytes: number;
  verified: boolean;
  localFilePath: string;
  error: string;
}

export interface DiagnosticEventItem {
  timestampMs: number;
  category: string;
  name: string;
  detail: string;
}

export interface AppSettingsData {
  language: string; // 'system' | 'zh' | 'en'
  themeMode: string; // 'system' | 'light' | 'dark'
  avatarStyle: string;
  biometricLockEnabled: boolean;
  autoLockGraceMs?: number;
  liveViewEnabled: boolean;
  voiceAutoPlayTts: boolean;
  lastCheckedUpdateAtMs: number;
}

export interface WidgetSnapshotAgent {
  id: string;
  name: string;
  avatarColor: string;
  statusText: string;
  unreadCount: number;
  running: boolean;
}

export interface WidgetSnapshotData {
  paired: boolean;
  hostName: string;
  online: boolean;
  totalUnread: number;
  recentAgents: Array<WidgetSnapshotAgent>;
  updatedAtMs: number;
}
