// Pure ArkTS parsers and validators for upstream v2026.12.07 - v2026.12.13.3 protocols.
// Zero framework/network dependencies so Node unit tests exercise the exact runtime logic.
import {
  AutomationSuggestionAcceptResult,
  BotContextCompactResult,
  BotContextSnapshot,
  CanvasPageMetadata,
  ContextBreakdownInfo,
  ContextCompactionInfo,
  ContextPromptCacheInfo,
  ContextWindowItem,
  DeletableMessageItem,
  MessageDeleteResult,
  PluginDescriptorItem,
  PluginMachineSummary,
  PluginMarketplaceItem,
  PluginMarketplaceResult,
  PluginRegistrySource,
  PluginUiLinkRef,
  PluginUiTicketResult,
  PublishedAppItem,
  PublishProposalItem,
  ReplySuggestionItem,
  ReplySuggestionsResult,
  SkillDetailItem,
  SkillRevisionItem
} from '../types/RokUpstreamTypes';
import { Fields, fieldRows, fields, flag, list, num, str, strings, timestamp } from './Wire';

const PLUGIN_ID_RE: RegExp = /^[a-z0-9][a-z0-9_-]{0,63}$/;
const MACHINE_ID_RE: RegExp = /^[^\s/\\]{1,160}$/;
const SESSION_ID_RE: RegExp = /^[A-Za-z0-9._:-]{1,160}$/;
const PAGE_SLUG_RE: RegExp = /^[a-z0-9](?:[a-z0-9-]{0,60}[a-z0-9])?$/;
const ENTRY_ID_RE: RegExp = /^[^\x00\r\n]{1,128}$/;

export const QUICK_REACTION_PRESETS: Array<string> = [
  String.fromCodePoint(0x1F44D),
  String.fromCodePoint(0x2764, 0xFE0F),
  String.fromCodePoint(0x1F604),
  String.fromCodePoint(0x1F389),
  String.fromCodePoint(0x1F914),
  String.fromCodePoint(0x1F525)
];

function localizedText(raw: Object | undefined, lang: string, fallback: string): string {
  if (typeof raw === 'string') return raw.trim() || fallback;
  const obj = fields(raw);
  const picked = str(obj[lang]).trim() || str(obj['zh']).trim() || str(obj['en']).trim();
  return picked || fallback;
}

export function isValidPageSlug(raw: string): boolean {
  return PAGE_SLUG_RE.test(raw.trim().toLowerCase());
}

export function normalizeDeleteEntryIds(rawIds: Array<string>): Array<string> {
  const seen = new Set<string>();
  const out: Array<string> = [];
  for (let i = 0; i < rawIds.length && out.length < 500; i++) {
    const clean = rawIds[i].trim();
    if (!clean || !ENTRY_ID_RE.test(clean) || seen.has(clean)) continue;
    seen.add(clean);
    out.push(clean);
  }
  return out;
}

export function parseBotContextSnapshot(raw: Object): BotContextSnapshot {
  const root = fields(raw);
  const pcObj = fields(root['promptCache']);
  const promptCache: ContextPromptCacheInfo = {
    supported: flag(pcObj['supported']),
    hitRatePercent: num(pcObj['hitRatePercent']),
    cacheReadTokens: Math.max(0, num(pcObj['cacheReadTokens'])),
    cacheWriteTokens: Math.max(0, num(pcObj['cacheWriteTokens'])),
    uncachedInputTokens: Math.max(0, num(pcObj['uncachedInputTokens']))
  };

  const cObj = fields(root['compaction']);
  const last = fields(cObj['lastCompacted']);
  const compaction: ContextCompactionInfo = {
    enabled: cObj['enabled'] !== undefined ? flag(cObj['enabled'], true) : true,
    thresholdTokens: Math.max(0, num(cObj['thresholdTokens'])),
    rawThresholdTokens: Math.max(0, num(cObj['rawThresholdTokens'])),
    thresholdPercentOfWindow: Math.max(0, num(cObj['thresholdPercentOfWindow'])),
    thresholdSource: str(cObj['thresholdSource'], 'none'),
    capTokens: Math.max(0, num(cObj['capTokens'])),
    capSource: str(cObj['capSource'], 'none'),
    capped: flag(cObj['capped']),
    outputReserve: Math.max(0, num(cObj['outputReserve'])),
    inputBudget: Math.max(0, num(cObj['inputBudget'])),
    idleMs: Math.max(0, num(cObj['idleMs'])),
    minGrowthTokens: Math.max(0, num(cObj['minGrowthTokens'])),
    compacting: flag(cObj['compacting']),
    lastCompactedAtMs: timestamp(last['at'] ?? cObj['lastCompactedAt']),
    lastCompactedBeforeTokens: Math.max(0, num(last['inputTokensAtCompaction'])),
    lastCompactedSource: str(last['source'])
  };

  const bObj = fields(root['breakdown']);
  const breakdown: ContextBreakdownInfo = {
    systemTokens: Math.max(0, num(bObj['systemTokens'])),
    toolsTokens: Math.max(0, num(bObj['toolsTokens'])),
    toolResultsTokens: Math.max(0, num(bObj['toolResultsTokens'])),
    conversationTokens: Math.max(0, num(bObj['conversationTokens'])),
    remainingTokens: Math.max(0, num(bObj['remainingTokens'])),
    systemCount: Math.max(0, num(bObj['systemCount'])),
    toolsCount: Math.max(0, num(bObj['toolsCount'])),
    toolResultsCount: Math.max(0, num(bObj['toolResultsCount'])),
    conversationCount: Math.max(0, num(bObj['conversationCount']))
  };

  const items: Array<ContextWindowItem> = fieldRows(root['items']).map((it: Fields): ContextWindowItem => {
    const item: ContextWindowItem = {
      id: str(it['id']),
      category: str(it['category'], 'conversation'),
      title: str(it['title']),
      subtitle: str(it['subtitle']),
      tokens: Math.max(0, num(it['tokens'])),
      charCount: Math.max(0, num(it['charCount'])),
      truncated: flag(it['truncated']),
      preview: str(it['preview']),
      content: str(it['content'])
    };
    return item;
  });

  const estRaw = root['estimatedRemainingRequests'];
  const est = (estRaw !== undefined && estRaw !== null) ? num(estRaw, -1) : -1;
  const snapshot: BotContextSnapshot = {
    ok: root['ok'] !== false,
    agentId: str(root['agentId']),
    agentName: str(root['agentName']),
    isRunning: flag(root['isRunning']),
    inFlight: flag(root['inFlight']),
    source: str(root['source'], 'empty'),
    observedAtMs: timestamp(root['observedAt']),
    model: str(root['model']),
    reportedModel: str(root['reportedModel']),
    providerName: str(root['providerName']),
    apiFormat: str(root['apiFormat']),
    usedTokens: Math.max(0, num(root['usedTokens'])),
    contextWindowTokens: Math.max(0, num(root['contextWindowTokens'])),
    usagePercent: Math.max(0, Math.min(100, num(root['usagePercent']))),
    remainingTokens: Math.max(0, num(root['remainingTokens'])),
    estimatedRemainingRequests: est,
    health: str(root['health'], 'unknown'),
    promptCache: promptCache,
    compaction: compaction,
    breakdown: breakdown,
    items: items
  };
  return snapshot;
}

export function parseBotContextOverview(raw: Object): Array<BotContextSnapshot> {
  const root = fields(raw);
  return fieldRows(root['items']).map((row: Fields): BotContextSnapshot => parseBotContextSnapshot(row));
}

export function parseBotContextCompactResult(raw: Object): BotContextCompactResult {
  const root = fields(raw);
  const res: BotContextCompactResult = {
    ok: root['ok'] !== false && !root['error'],
    interruptedActiveRun: flag(root['interruptedActiveRun']),
    message: str(root['message'], str(root['error']))
  };
  if (root['snapshot'] !== undefined && root['snapshot'] !== null) {
    res.snapshot = parseBotContextSnapshot(root['snapshot']);
  }
  return res;
}

export function parseDeletableMessages(raw: Object): Array<DeletableMessageItem> {
  return fieldRows(fields(raw)['messages']).map((row: Fields): DeletableMessageItem => {
    const item: DeletableMessageItem = {
      id: str(row['id']),
      kind: str(row['kind'], 'message'),
      role: str(row['role'], 'assistant'),
      text: str(row['text']),
      timestampMs: timestamp(row['timestampMs']),
      senderName: str(row['senderName'])
    };
    return item;
  }).filter((item: DeletableMessageItem): boolean => item.id.length > 0);
}

export function parseMessageDeleteResult(raw: Object, fallbackAgentId: string): MessageDeleteResult {
  const root = fields(raw);
  const res: MessageDeleteResult = {
    ok: root['ok'] !== false,
    agentId: str(root['agentId'], fallbackAgentId),
    deletedIds: strings(root['deletedIds']),
    remainingCount: Math.max(0, num(root['remainingCount']))
  };
  return res;
}

export function parsePluginMachines(raw: Object): Array<PluginMachineSummary> {
  return fieldRows(fields(raw)['machines']).map((m: Fields): PluginMachineSummary => {
    const plugins: Array<PluginDescriptorItem> = fieldRows(m['plugins']).map((p: Fields): PluginDescriptorItem => {
      const id = str(p['id'], str(p['pluginId'])).trim().toLowerCase();
      const item: PluginDescriptorItem = {
        id: id,
        name: localizedText(p['name'] ?? p['displayName'], 'zh', id),
        description: localizedText(p['description'], 'zh', ''),
        version: str(p['version'], '1.0.0'),
        enabled: p['enabled'] !== false,
        builtin: flag(p['builtin']),
        experimental: flag(p['experimental']),
        hasUi: Boolean(p['hasUi'] || p['ui']),
        status: str(p['status'], p['enabled'] !== false ? 'running' : 'disabled'),
        icon: str(p['icon'], 'puzzle'),
        category: str(p['category'], 'other'),
        author: str(p['author'])
      };
      return item;
    }).filter((p: PluginDescriptorItem): boolean => p.id.length > 0);
    const machine: PluginMachineSummary = {
      machineId: str(m['machineId'], str(m['id'])),
      label: str(m['label'], str(m['hostname'], str(m['machineId']))),
      platform: str(m['platform'], 'darwin'),
      connected: m['connected'] !== false,
      plugins: plugins
    };
    return machine;
  }).filter((m: PluginMachineSummary): boolean => m.machineId.length > 0);
}

export function parsePluginRegistries(raw: Object): Array<PluginRegistrySource> {
  const rows = Array.isArray(raw) ? fieldRows(raw) : fieldRows(fields(raw)['registries']);
  return rows.map((r: Fields): PluginRegistrySource => {
    const src: PluginRegistrySource = {
      id: str(r['id'], str(r['url'])),
      name: str(r['name'], str(r['url'])),
      url: str(r['url']),
      builtin: flag(r['builtin'])
    };
    return src;
  }).filter((r: PluginRegistrySource): boolean => r.url.length > 0);
}

export function parsePluginMarketplaceResult(raw: Object): PluginMarketplaceResult {
  const root = fields(raw);
  const items: Array<PluginMarketplaceItem> = fieldRows(root['items']).map((e: Fields): PluginMarketplaceItem => {
    const id = str(e['id']).trim().toLowerCase();
    const item: PluginMarketplaceItem = {
      id: id,
      nameZh: localizedText(e['name'], 'zh', id),
      nameEn: localizedText(e['name'], 'en', id),
      descriptionZh: localizedText(e['description'], 'zh', ''),
      descriptionEn: localizedText(e['description'], 'en', ''),
      version: str(e['version'], '1.0.0'),
      author: str(e['author'], 'Community'),
      category: str(e['category'], 'other').toLowerCase(),
      tags: strings(e['tags']),
      icon: str(e['icon'], 'puzzle'),
      experimental: flag(e['experimental']),
      builtin: flag(e['builtin']),
      thirdParty: e['thirdParty'] !== undefined ? flag(e['thirdParty']) : !flag(e['builtin']),
      hasUi: Boolean(e['hasUi'] || e['ui']),
      source: str(e['source'], flag(e['builtin']) ? 'official' : 'community'),
      registryUrl: str(e['registryUrl']),
      installed: flag(e['installed']),
      installedOn: strings(e['installedOn'])
    };
    return item;
  }).filter((item: PluginMarketplaceItem): boolean => item.id.length > 0);
  const errors: Array<string> = fieldRows(root['errors']).map((err: Fields): string => {
    const u = str(err['url']);
    const msg = str(err['error']);
    return u ? (u + ': ' + msg) : msg;
  }).filter((s: string): boolean => s.length > 0);
  const categories = strings(root['categories']);
  const res: PluginMarketplaceResult = {
    items: items,
    categories: categories.length > 0 ? categories : ['all', 'development', 'automation', 'productivity', 'utilities'],
    registries: parsePluginRegistries(root['registries']),
    errors: errors
  };
  return res;
}

export function parsePluginUiTicket(raw: Object, viewerOrigin: string): PluginUiTicketResult {
  const root = fields(raw);
  const relativeUrl = str(root['url']);
  const cleanOrigin = viewerOrigin.replace(/\/+$/, '');
  const res: PluginUiTicketResult = {
    ok: flag(root['ok'], relativeUrl.length > 0),
    ticket: str(root['ticket']),
    relativeUrl: relativeUrl,
    viewerUrl: relativeUrl && cleanOrigin ? (cleanOrigin + relativeUrl) : '',
    expiresAtMs: timestamp(root['expiresAt'])
  };
  return res;
}

function decodeParam(raw: string): string {
  try { return decodeURIComponent(raw.replace(/\+/g, ' ')); } catch { return raw; }
}

export function parsePluginLinkUrl(rawUrl: string): PluginUiLinkRef | null {
  const trimmed = rawUrl.trim();
  if (!trimmed || trimmed.length > 2048) return null;
  const parts = /^([a-z-]+):\/\/([^/?#]+)(\/[^?#]*)?(?:\?([^#]*))?(?:#.*)?$/i.exec(trimmed);
  if (!parts) return null;
  const scheme = parts[1].toLowerCase();
  const host = parts[2].toLowerCase();
  const path = parts[3] || '';
  const query = parts[4] || '';
  let pluginId = '';
  if (scheme === 'rokbot-local' || scheme === 'grokbot-local') {
    if (host !== 'plugin-ui') return null;
    const clean = path.replace(/^\/+/, '').split('/')[0].toLowerCase();
    if (!PLUGIN_ID_RE.test(clean)) return null;
    pluginId = clean;
  } else if (scheme === 'http' || scheme === 'https') {
    if (host.includes('@')) return null;
    const match = /^\/plugin-ui\/([a-z0-9][a-z0-9_-]{0,63})(?:\/.*)?$/i.exec(path);
    if (!match) return null;
    pluginId = match[1].toLowerCase();
  } else {
    return null;
  }
  let sessionId = '';
  let machineId = '';
  if (query.length > 0) {
    for (const pair of query.split('&')) {
      const eq = pair.indexOf('=');
      const k = eq >= 0 ? pair.slice(0, eq) : pair;
      const v = eq >= 0 ? decodeParam(pair.slice(eq + 1)).trim() : '';
      if ((k === 'session' || k === 'sessionId') && !sessionId && SESSION_ID_RE.test(v)) sessionId = v;
      if ((k === 'machine' || k === 'machineId') && !machineId && MACHINE_ID_RE.test(v)) machineId = v;
    }
  }
  const ref: PluginUiLinkRef = { pluginId: pluginId, sessionId: sessionId, machineId: machineId, rawUrl: trimmed };
  return ref;
}

export function extractPluginLinksFromText(text: string): Array<PluginUiLinkRef> {
  if (!text || (!text.includes('/plugin-ui/') && !text.includes('plugin-ui/'))) return [];
  const pattern = /(?:https?:\/\/[^\s<>)\]"']+\/plugin-ui\/[a-z0-9][a-z0-9_-]{0,63}[^\s<>)\]"']*|(?:rokbot-local|grokbot-local):\/\/plugin-ui\/[a-z0-9][a-z0-9_-]{0,63}[^\s<>)\]"']*)/gi;
  const out: Array<PluginUiLinkRef> = [];
  const seen = new Set<string>();
  let match: RegExpExecArray | null = pattern.exec(text);
  while (match !== null) {
    const cleaned = match[0].replace(/[.,;!?]+$/, '');
    const parsed = parsePluginLinkUrl(cleaned);
    if (parsed) {
      const key = parsed.pluginId + '|' + parsed.sessionId + '|' + parsed.machineId;
      if (!seen.has(key)) {
        seen.add(key);
        out.push(parsed);
      }
    }
    match = pattern.exec(text);
  }
  return out;
}

export function buildPluginWorkbenchUrl(
  baseTicketUrl: string,
  sessionId: string,
  machineId: string,
  dark: boolean,
  chinese: boolean,
  embed: boolean = true
): string {
  if (!baseTicketUrl) return '';
  const sep = baseTicketUrl.includes('?') ? '&' : '?';
  const params: Array<string> = [
    'theme=' + (dark ? 'dark' : 'light'),
    'lang=' + (chinese ? 'zh' : 'en')
  ];
  if (embed) params.push('embed=1');
  if (sessionId && SESSION_ID_RE.test(sessionId)) params.push('session=' + encodeURIComponent(sessionId));
  if (machineId && MACHINE_ID_RE.test(machineId)) params.push('machine=' + encodeURIComponent(machineId));
  return baseTicketUrl + sep + params.join('&');
}

export function parseReplySuggestions(raw: Object): ReplySuggestionsResult {
  const root = fields(raw);
  const outcome = str(root['outcome']).toUpperCase();
  const rows = list(root['suggestions']);
  const suggestions: Array<ReplySuggestionItem> = [];
  for (const row of rows) {
    if (typeof row === 'string') {
      const clean = (row as string).trim();
      if (clean) {
        const s: ReplySuggestionItem = { label: clean, prompt: clean };
        suggestions.push(s);
      }
      continue;
    }
    const item = fields(row);
    const prompt = str(item['prompt'], str(item['text'], str(item['label']))).trim();
    const label = str(item['label'], prompt).trim();
    if (prompt) {
      const s: ReplySuggestionItem = { label: label, prompt: prompt };
      suggestions.push(s);
    }
  }
  const available = suggestions.length > 0 && !outcome.includes('UNAVAILABLE');
  const res: ReplySuggestionsResult = { available: available, suggestions: suggestions };
  return res;
}

export function parseAutomationSuggestionAccept(raw: Object): AutomationSuggestionAcceptResult {
  const root = fields(raw);
  const rawRes = str(root['result']).toUpperCase();
  let status = 'added';
  if (rawRes.includes('ALREADY_ADDED')) status = 'already_added';
  else if (rawRes.includes('NOT_OFFERED')) status = 'not_offered';
  const res: AutomationSuggestionAcceptResult = {
    status: status,
    automationId: str(root['automationId']),
    message: str(root['message'])
  };
  return res;
}

export function parseSkillDetailList(raw: Object): Array<SkillDetailItem> {
  const root = fields(raw);
  const rows = Array.isArray(raw) ? fieldRows(raw) : fieldRows(root['skills'] ?? root['workflows']);
  return rows.map((row: Fields): SkillDetailItem => {
    const item: SkillDetailItem = {
      id: str(row['id'], str(row['name'])),
      name: str(row['name']),
      description: str(row['description']),
      content: str(row['content'], str(row['body'])),
      updatedAtMs: timestamp(row['updatedAtMs'] ?? row['updatedAt']),
      lastUsedAtMs: timestamp(row['lastUsedAtMs'])
    };
    return item;
  }).filter((item: SkillDetailItem): boolean => item.name.length > 0 || item.id.length > 0);
}

export function parseSkillRevisions(raw: Object): Array<SkillRevisionItem> {
  const root = fields(raw);
  const rows = Array.isArray(raw) ? fieldRows(raw) : fieldRows(root['revisions']);
  return rows.map((row: Fields): SkillRevisionItem => {
    const content = str(row['content'], str(fields(row['after'])['content']));
    const preview = content.replace(/\s+/g, ' ').trim().slice(0, 140);
    const item: SkillRevisionItem = {
      id: str(row['id'], str(row['revisionId'])),
      createdAtMs: timestamp(row['createdAtMs'] ?? row['createdAt'] ?? row['at']),
      author: str(row['author'], 'user'),
      created: flag(row['created']),
      rolledBack: flag(row['rolledBack']),
      deleted: flag(row['deleted']) || (row['after'] === null && !flag(row['created'])),
      description: str(row['description'], str(fields(row['after'])['description'])),
      contentPreview: preview
    };
    return item;
  }).filter((item: SkillRevisionItem): boolean => item.id.length > 0);
}

export function parseCanvasPageMetadata(raw: Object): CanvasPageMetadata {
  const root = fields(raw);
  const md = root['metadata'] !== undefined ? fields(root['metadata']) : root;
  const vis = str(md['visibility']).toUpperCase();
  const res: CanvasPageMetadata = {
    canvasId: str(md['canvasId'], str(md['id'])),
    title: str(md['title'], 'Canvas'),
    isPublic: vis.includes('PUBLIC'),
    pageSlug: str(md['pageSlug'], str(md['slug'])),
    pageUrl: str(md['pageUrl'], str(md['publicUrl'])),
    createdAtMs: timestamp(md['createdAtMs']),
    updatedAtMs: timestamp(md['updatedAtMs'])
  };
  return res;
}

export function parsePublishedApps(raw: Object): Array<PublishedAppItem> {
  const root = fields(raw);
  const rows = Array.isArray(raw) ? fieldRows(raw) : fieldRows(root['apps'] ?? root['items']);
  return rows.map((row: Fields): PublishedAppItem => {
    const vis = str(row['visibility'], 'private').toLowerCase();
    const item: PublishedAppItem = {
      slug: str(row['slug']),
      url: str(row['url'], str(row['appUrl'])),
      visibility: vis.includes('public') ? 'public' : 'private',
      bcId: str(row['bcId']),
      projectDir: str(row['projectDir']),
      commitSha: str(row['commitSha']),
      dirty: flag(row['dirty']),
      updatedAtMs: timestamp(row['updatedAtMs'] ?? row['updatedAt']),
      createdAtMs: timestamp(row['createdAtMs'] ?? row['createdAt'])
    };
    return item;
  }).filter((item: PublishedAppItem): boolean => item.slug.length > 0);
}

export function parsePublishProposals(raw: Object): Array<PublishProposalItem> {
  const root = fields(raw);
  const rows = Array.isArray(raw) ? fieldRows(raw) : fieldRows(root['proposals'] ?? root['items']);
  return rows.map((row: Fields): PublishProposalItem => {
    const vis = str(row['visibility'], 'private').toLowerCase();
    const item: PublishProposalItem = {
      id: str(row['id'], str(row['proposalId'])),
      slug: str(row['slug']),
      bcId: str(row['bcId']),
      projectDir: str(row['projectDir']),
      visibility: vis.includes('public') ? 'public' : 'private',
      summary: str(row['summary'], str(row['description'], str(row['projectDir']))),
      createdAtMs: timestamp(row['createdAtMs'] ?? row['createdAt'])
    };
    return item;
  }).filter((item: PublishProposalItem): boolean => item.id.length > 0);
}
