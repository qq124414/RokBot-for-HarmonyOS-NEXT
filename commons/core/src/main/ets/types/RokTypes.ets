// Strict ArkTS shared data models for RokBot HarmonyOS NEXT Native Edition.
// Shared contract between Frontend (ets/theme, state, components, features, extensions)
// and Backend (ets/core/* implemented by Codex 6.2 Astra).
// IMPORTANT: Keep 100% compliant with ArkTS strict rules (no any/unknown, no index signatures).

export type TransportState = 'disconnected' | 'connecting' | 'online' | 'reconnecting' | 'offline' | 'unauthorized';
export type BreakpointTier = 'sm' | 'md' | 'lg';
export type SecondaryStageKind = 'none' | 'canvas' | 'library' | 'computer' | 'skills' | 'automations' | 'context' | 'pluginWorkbench';

export interface ConnectionRecord {
  publicServerUrl?: string;
  tailcatLink?: string;
  preferTailcat?: boolean;
  activeRouteKind?: string;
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
  permissions?: UserGranularPermissions;
  modelPolicy?: UserModelPolicy;
  reload?: ModelReloadStatus;
  ok: boolean;
  connected: boolean;
  needsModel: boolean;
  hostName: string;
  version: string;
  role: string;
  userId?: string;
  isAdmin?: boolean;
  canConfigureModel?: boolean;
  modelConfigScope?: string; // 'host' | 'member' | 'readonly'
  hostConfigReadOnly?: boolean;
}

export interface TailcatTunnelStatus {
  routeKind?: string;
  fallbackActive?: boolean;
  publicOrigin?: string;
  state: string;
  healthy: boolean;
  listen: string;
  peer: string;
  error: string;
}

export interface SavedAccountItem {
  accountId: string;
  hostName: string;
  userName: string;
  userId: string;
  role: string;
  displayServer: string;
  serverUrl: string;
  tailcat: boolean;
  deviceId: string;
  lastActiveAtMs: number;
  isActive: boolean;
}

export interface SidebarSectionItem {
  id: string;
  name: string;
  collapsed: boolean;
  agentIds: Array<string>;
}

export interface UserGranularPermissions {
  virtualComputer: boolean;
  createBots: boolean;
  maxBots: number;
  automations: boolean;
  voice: boolean;
  sharing: boolean;
  allowModelSwitch: boolean;
}

export interface UserModelPolicy {
  profileId: string;
  effort: string;
  allowedProfileIds: Array<string>;
}

export interface ModelReloadStatus {
  status: string;
  runningTurns: number;
  forceable: boolean;
  forceRequestedAt: string;
  revision: string;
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

export interface AutoApproveAuditItem {
  id: string;
  atMs: number;
  agentId: string;
  surface: string;
  tool: string;
  target: string;
  decision: string;
  mode: string;
  ruleId: string;
  applied: boolean;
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

export interface VoiceOptionCandidate {
  id: string;
  name: string;
  languages: Array<string>;
}

export interface VoiceCallOptions {
  enabled: boolean;
  automatic: boolean;
  speedMin: number;
  speedMax: number;
  speedDefault: number;
  voices: Array<VoiceOptionCandidate>;
}

export interface BotVoicePreference {
  voiceId: string;
  speed: number;
}

export interface VoiceCallTurnItem {
  id: string;
  speaker: string;
  text: string;
  atMs: number;
}

export interface VoiceCallRecord {
  callId: string;
  agentId: string;
  model: string;
  startedAtMs: number;
  endedAtMs: number;
  durationMs: number;
  ending: string;
  turns: Array<VoiceCallTurnItem>;
}

export interface TranscriptReactionItem {
  emoji: string;
  by: string;
}

export interface TranscriptEntry {
  reactions?: Array<TranscriptReactionItem>;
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
  voiceCallId?: string;
  voiceCallDurationMs?: number;
  voiceCallEnding?: string;
  voiceCallTurns?: Array<VoiceCallTurnItem>;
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

export interface AgentTaskStepItem {
  key: string;
  title: string;
  status: string;
  notes: string;
  updatedAtMs: number;
}

export interface AgentTaskWorkerItem {
  kind: string;
  workId: string;
  title: string;
  status: string;
  elapsedMs: number;
  toolCallCount: number;
  lastActivity: string;
  stalled: boolean;
}

export interface AgentTaskActivityItem {
  kind: string;
  label: string;
  atMs: number;
}

export interface AgentTaskActiveProgress {
  summary: string;
  phase: string;
  done: number;
  total: number;
  open: number;
  blocked: number;
  runningWorkers: number;
}

export interface AgentTaskProgressSnapshot {
  agentId: string;
  name: string;
  isRunning: boolean;
  activeProgress: AgentTaskActiveProgress | null;
  tasks: Array<AgentTaskStepItem>;
  planTasks?: Array<AgentTaskStepItem>;
  workers: Array<AgentTaskWorkerItem>;
  activity: Array<AgentTaskActivityItem>;
  // Host 1.2.0+ (run-ledger): the current or latest run; undefined on older Hosts, null when there is none yet.
  run?: AgentRun | null;
  recentRuns?: Array<AgentRun>;
  // Host 1.2.1+: the tracked tasks of the batch in hand in file order, finished ones included.
  runTasks?: Array<AgentTaskStepItem>;
}
export interface AgentRunStep {
  title: string;
  status: string; // 'pending' | 'in_progress' | 'completed'
}
export interface AgentRun {
  runId: string;
  source: string; // 'user' | 'routine' | 'other'
  routineId: string;
  routineName: string;
  title: string;
  startedAtMs: number;
  endedAtMs: number;
  state: string; // 'running' | 'background' | 'needs_input' | 'ended'
  outcome: string; // '' | 'completed' | 'incomplete' | 'interrupted' | 'failed'
  steps: Array<AgentRunStep>;
}

export interface TaskOverviewBotItem {
  agentId: string;
  name: string;
  isRunning: boolean;
  isGroup: boolean;
  openTaskCount: number;
  blockedTaskCount: number;
  runningWorkerCount: number;
  activeProgress: AgentTaskActiveProgress | null;
}

export interface TaskCapsuleSummary {
  visible: boolean;
  ratioText: string;
  headline: string;
  phase: string;
  openCount: number;
  doneCount: number;
  totalCount: number;
  blockedCount: number;
  runningWorkerCount: number;
  // Set only when the capsule comes from a run: 'user' | 'routine' | 'other'.
  source?: string;
}

export interface ProactivePersonaProfile {
  archetype: string;
  labelZh: string;
  labelEn: string;
  toneZh: string;
  toneEn: string;
}

export interface ProactiveBotRuleDraft {
  mode: string;
  styleOverride: string;
  customHint: string;
  quietMode: string;
  quietStart: string;
  quietEnd: string;
}

export interface ProactiveBotConfigItem extends ProactiveBotRuleDraft {
  agentId: string;
  name: string;
  persona: ProactivePersonaProfile;
  dailySentCount: number;
  maxDaily: number;
  unansweredCount: number;
  inQuietHours: boolean;
  backedOff: boolean;
}

export interface ProactiveDefaultsConfig {
  enabled: boolean;
  mode: string;
  personaAdapt: boolean;
  quietEnabled: boolean;
  quietStart: string;
  quietEnd: string;
  maxDailyPerBot: number;
  minIntervalMinutes: number;
  checkInIntervalMinutes: number;
  milestoneReportMinutes: number;
  backoffAfterUnanswered: number;
}

export interface ProactiveSettingsBundle {
  defaults: ProactiveDefaultsConfig;
  bots: Array<ProactiveBotConfigItem>;
  rawSettingsJson: string;
}

export interface ProactiveHistoryItem {
  agentId: string;
  botName: string;
  trigger: string;
  archetype: string;
  decision: string;
  preview: string;
  manualTest: boolean;
  atMs: number;
}

export interface ProactiveTriggerResult {
  ok: boolean;
  decision: string;
  preview: string;
  error: string;
}

export interface RealtimeStreamDelta {
  kind: string; // 'transcript_snapshot' | 'transcript_appended' | 'transcript_updated' | 'transcript_removed' | 'transcript_cleared' | 'approval_status_updated' | 'agents_snapshot' | 'agent_upserted' | 'agent_activity' | 'forever_box_updated' | 'task_progress_updated' | 'other'
  boxStatus?: ForeverBoxStatus;
  taskSnapshot?: AgentTaskProgressSnapshot;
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
  proactive: string;
}

export interface ModelCatalogItem {
  id: string;
  contextWindow: number;
  reasoningEfforts: Array<string>;
}

export interface ModelConfigState {
  reload?: ModelReloadStatus;
  scope?: string; // 'host' | 'member'
  hostDefaultPrimaryProfileId?: string;
  providers: Array<ModelProviderItem>;
  profiles: Array<ModelProfileItem>;
  defaultPrimaryProfileId: string;
  defaultFallbackProfileIds: Array<string>;
  scenarioRoutes: ScenarioRoutesConfig;
  botRoutes: Array<BotModelRoute>;
  rawAdaptiveRoutingJson: string; // Preserved verbatim on PUT /local/model
}

export interface ModelSaveResult {
  reload?: ModelReloadStatus;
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

export interface ExecutionBoxCatalogItem {
  id: string;
  name: string;
  kind: string;
  status: string;
  isDefault: boolean;
  isCooling: boolean;
  retryAfterSeconds: number;
  retryAt: string;
  lastError: string;
}

export interface ExecutionBoxesState {
  available: boolean;
  defaultBoxId: string;
  boundExecutionBoxId: string;
  boxes: Array<ExecutionBoxCatalogItem>;
}

export interface ConnectionSpeedtestResult {
  phase: string;
  progressPercent: number;
  pingMs: number;
  jitterMs: number;
  downloadMbps: number;
  uploadMbps: number;
  routeLabel: string;
  testedAtMs: number;
  error: string;
}

export interface ForeverBoxStatus {
  isCooling?: boolean;
  retryAfterSeconds?: number;
  retryAt?: string;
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
  outputTokensPerSec?: number;
  avgTtftMs?: number;
  dateLabel: string;
  inputTokens: number;
  outputTokens: number;
  totalTokens: number;
  requests: number;
  costUsd: number;
}

export interface UsageBreakdownRow {
  outputTokensPerSec?: number;
  avgTtftMs?: number;
  key: string;
  label: string;
  requests: number;
  totalTokens: number;
  costUsd: number;
}

export interface UsageDashboardData {
  avgTtftMs?: number;
  p50TtftMs?: number;
  outputTokensPerSec?: number;
  scope?: string; // 'self' | 'all'
  canViewAllUsers?: boolean;
  multiUser?: boolean;
  period: string; // '7d' | '30d' | 'all'
  totalRequests: number;
  totalInputTokens: number;
  totalOutputTokens: number;
  totalCostUsd: number;
  dailySeries: Array<UsageDailyPoint>;
  byModel: Array<UsageBreakdownRow>;
  byAgent: Array<UsageBreakdownRow>;
  byUser?: Array<UsageBreakdownRow>;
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
  showTaskProgressCapsule?: boolean;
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

export * from './RokUpstreamTypes';
