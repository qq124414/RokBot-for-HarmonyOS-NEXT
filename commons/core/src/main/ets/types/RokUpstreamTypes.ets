// Upstream v2026.12.07 - v2026.12.13.3 domain contracts:
// Bot Context Window Inspector, Message Delete, Plugin Marketplace & Workbench,
// Skills Revisions, Reply Suggestions, Automation Suggestion Accept, Canvas Slug, Published Apps.

export interface ContextPromptCacheInfo {
  supported: boolean;
  hitRatePercent: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
  uncachedInputTokens: number;
}

export interface ContextCompactionInfo {
  enabled: boolean;
  thresholdTokens: number;
  rawThresholdTokens: number;
  thresholdPercentOfWindow: number;
  thresholdSource: string;
  capTokens: number;
  capSource: string;
  capped: boolean;
  outputReserve: number;
  inputBudget: number;
  idleMs: number;
  minGrowthTokens: number;
  compacting: boolean;
  lastCompactedAtMs: number;
  lastCompactedBeforeTokens: number;
  lastCompactedSource: string;
}

export interface ContextBreakdownInfo {
  systemTokens: number;
  toolsTokens: number;
  toolResultsTokens: number;
  conversationTokens: number;
  remainingTokens: number;
  systemCount: number;
  toolsCount: number;
  toolResultsCount: number;
  conversationCount: number;
}

export interface ContextWindowItem {
  id: string;
  category: string; // 'system' | 'tools' | 'tool_results' | 'conversation'
  title: string;
  subtitle: string;
  tokens: number;
  charCount: number;
  truncated: boolean;
  preview: string;
  content: string;
}

export interface BotContextSnapshot {
  ok: boolean;
  agentId: string;
  agentName: string;
  isRunning: boolean;
  inFlight: boolean;
  source: string;
  observedAtMs: number;
  model: string;
  reportedModel: string;
  providerName: string;
  apiFormat: string;
  usedTokens: number;
  contextWindowTokens: number;
  usagePercent: number;
  remainingTokens: number;
  estimatedRemainingRequests: number;
  health: string; // 'healthy' | 'elevated' | 'near_threshold' | 'over_threshold' | 'unknown'
  promptCache: ContextPromptCacheInfo;
  compaction: ContextCompactionInfo;
  breakdown: ContextBreakdownInfo;
  items: Array<ContextWindowItem>;
}

export interface BotContextCompactResult {
  ok: boolean;
  interruptedActiveRun: boolean;
  message: string;
  snapshot?: BotContextSnapshot;
}

export interface DeletableMessageItem {
  id: string;
  kind: string;
  role: string;
  text: string;
  timestampMs: number;
  senderName: string;
}

export interface MessageDeleteResult {
  ok: boolean;
  agentId: string;
  deletedIds: Array<string>;
  remainingCount: number;
}

export interface PluginDescriptorItem {
  id: string;
  name: string;
  description: string;
  version: string;
  enabled: boolean;
  builtin: boolean;
  experimental: boolean;
  hasUi: boolean;
  status: string;
  icon: string;
  category: string;
  author: string;
}

export interface PluginMachineSummary {
  machineId: string;
  label: string;
  platform: string;
  connected: boolean;
  plugins: Array<PluginDescriptorItem>;
}

export interface PluginRegistrySource {
  id: string;
  name: string;
  url: string;
  builtin: boolean;
}

export interface PluginMarketplaceItem {
  id: string;
  nameZh: string;
  nameEn: string;
  descriptionZh: string;
  descriptionEn: string;
  version: string;
  author: string;
  category: string;
  tags: Array<string>;
  icon: string;
  experimental: boolean;
  builtin: boolean;
  thirdParty: boolean;
  hasUi: boolean;
  source: string; // 'official' | 'community' | 'third-party'
  registryUrl: string;
  installed: boolean;
  installedOn: Array<string>;
}

export interface PluginMarketplaceResult {
  items: Array<PluginMarketplaceItem>;
  categories: Array<string>;
  registries: Array<PluginRegistrySource>;
  errors: Array<string>;
}

export interface PluginUiTicketResult {
  ok: boolean;
  ticket: string;
  relativeUrl: string;
  viewerUrl: string;
  expiresAtMs: number;
}

export interface PluginUiLinkRef {
  pluginId: string;
  sessionId: string;
  machineId: string;
  rawUrl: string;
}

export interface ReplySuggestionItem {
  label: string;
  prompt: string;
}

export interface ReplySuggestionsResult {
  available: boolean;
  suggestions: Array<ReplySuggestionItem>;
}

export interface AutomationSuggestionAcceptResult {
  status: string; // 'added' | 'already_added' | 'not_offered'
  automationId: string;
  message: string;
}

export interface SkillRevisionItem {
  id: string;
  createdAtMs: number;
  author: string;
  created: boolean;
  rolledBack: boolean;
  deleted: boolean;
  description: string;
  contentPreview: string;
}

export interface SkillDetailItem {
  id: string;
  name: string;
  description: string;
  content: string;
  updatedAtMs: number;
  lastUsedAtMs: number;
}

export interface CanvasPageMetadata {
  canvasId: string;
  title: string;
  isPublic: boolean;
  pageSlug: string;
  pageUrl: string;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface PublishedAppItem {
  slug: string;
  url: string;
  visibility: string; // 'public' | 'private'
  bcId: string;
  projectDir: string;
  commitSha: string;
  dirty: boolean;
  updatedAtMs: number;
  createdAtMs: number;
}

export interface PublishProposalItem {
  id: string;
  slug: string;
  bcId: string;
  projectDir: string;
  visibility: string;
  summary: string;
  createdAtMs: number;
}
