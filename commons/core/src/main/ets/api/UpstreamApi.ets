// Modular HTTP/RPC delegate for upstream v2026.12.07 - v2026.12.13.3 capabilities:
// Context Window Inspector, Message Delete, Plugin Marketplace & Workbench,
// Skills CRUD/Revisions, Reply Suggestions, Automation Suggestion Accept, Canvas Slug, Published Apps.
import { http } from '@kit.NetworkKit';
import { HostHttp } from '../network/HostHttp';
import { SearchMatchItem, SearchResultBundle } from '../types/RokTypes';
import {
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
} from '../types/RokUpstreamTypes';
import {
  normalizeDeleteEntryIds,
  parseAutomationSuggestionAccept,
  parseBotContextCompactResult,
  parseBotContextOverview,
  parseBotContextSnapshot,
  parseCanvasPageMetadata,
  parseDeletableMessages,
  parseMessageDeleteResult,
  parsePluginMachines,
  parsePluginMarketplaceResult,
  parsePluginRegistries,
  parsePluginUiTicket,
  parsePublishedApps,
  parsePublishProposals,
  parseReplySuggestions,
  parseSkillDetailList,
  parseSkillRevisions
} from './UpstreamProtocol';
import { Fields, argument, fieldRows, fields, flag, num, str, timestamp } from './Wire';

const GROK_SERVICE_PREFIX: string = '/aiserver.v1.GrokBotService/';
const DASHBOARD_SERVICE_PREFIX: string = '/aiserver.v1.DashboardService/';
const APP_PUBLISH_SERVICE_PREFIX: string = '/aiserver.v1.AppPublishService/';

export interface ReplyContextTurn {
  role: string;
  text: string;
}

export class UpstreamApi {
  private readonly http: HostHttp;
  private readonly viewerOrigin: () => Promise<string>;

  constructor(client: HostHttp, viewerOrigin: () => Promise<string>) {
    this.http = client;
    this.viewerOrigin = viewerOrigin;
  }

  // -------------------- Bot Context Window Inspector (#277) --------------------

  async getContextOverview(): Promise<Array<BotContextSnapshot>> {
    return parseBotContextOverview(await this.http.json('/local/context/overview'));
  }

  async getBotContextSnapshot(agentId: string, includeItems: boolean = true, category: string = 'all'): Promise<BotContextSnapshot> {
    const query = '?includeItems=' + (includeItems ? '1' : '0') + '&category=' + encodeURIComponent(category || 'all');
    const path = '/local/context/' + encodeURIComponent(agentId.trim()) + query;
    return parseBotContextSnapshot(await this.http.json(path));
  }

  async forceCompactBotContext(agentId: string, force: boolean = true): Promise<BotContextCompactResult> {
    const path = '/local/context/' + encodeURIComponent(agentId.trim()) + '/compact';
    return parseBotContextCompactResult(
      await this.http.json(path, http.RequestMethod.POST, argument('force', force), 300000)
    );
  }

  // -------------------- In-Chat Message Delete (#285-#289) --------------------

  async listDeletableMessages(agentId: string, limit: number = 200): Promise<Array<DeletableMessageItem>> {
    const path = '/local/messages?agentId=' + encodeURIComponent(agentId.trim()) + '&limit=' + String(Math.max(1, Math.min(500, limit)));
    return parseDeletableMessages(await this.http.json(path));
  }

  async deleteTranscriptMessages(agentId: string, entryIds: Array<string>): Promise<MessageDeleteResult> {
    const ids = normalizeDeleteEntryIds(entryIds);
    const body = argument('agentId', agentId.trim());
    body['ids'] = ids;
    return parseMessageDeleteResult(
      await this.http.json('/local/messages/delete', http.RequestMethod.POST, body),
      agentId.trim()
    );
  }

  // -------------------- Experimental Plugin Marketplace & Workbench (#255/#263/#266) --------------------

  async listDesktopPlugins(): Promise<Array<PluginMachineSummary>> {
    return parsePluginMachines(await this.http.json('/local/plugins'));
  }

  async searchPluginMarketplace(query: string = '', category: string = 'all', source: string = 'all'): Promise<PluginMarketplaceResult> {
    const path = '/local/plugins/marketplace?q=' + encodeURIComponent(query.trim()) +
      '&category=' + encodeURIComponent(category || 'all') +
      '&source=' + encodeURIComponent(source || 'all');
    return parsePluginMarketplaceResult(await this.http.json(path));
  }

  async listPluginRegistries(): Promise<Array<PluginRegistrySource>> {
    return parsePluginRegistries(await this.http.json('/local/plugins/marketplace/registries'));
  }

  async addPluginRegistry(registryUrl: string, name: string = ''): Promise<Array<PluginRegistrySource>> {
    const body = argument('url', registryUrl.trim());
    if (name.trim().length > 0) body['name'] = name.trim();
    return parsePluginRegistries(await this.http.json('/local/plugins/marketplace/registries', http.RequestMethod.POST, body));
  }

  async removePluginRegistry(registryUrl: string): Promise<Array<PluginRegistrySource>> {
    return parsePluginRegistries(
      await this.http.json('/local/plugins/marketplace/registries/remove', http.RequestMethod.POST, argument('url', registryUrl.trim()))
    );
  }

  async installMarketplacePlugin(pluginId: string, machineId: string = '', registryUrl: string = ''): Promise<boolean> {
    const body = argument('pluginId', pluginId.trim().toLowerCase());
    if (machineId.trim().length > 0) body['machineId'] = machineId.trim();
    if (registryUrl.trim().length > 0) body['registryUrl'] = registryUrl.trim();
    const res = fields(await this.http.json('/local/plugins/marketplace/install', http.RequestMethod.POST, body, 60000));
    return res['ok'] !== false;
  }

  async uninstallMarketplacePlugin(pluginId: string, machineId: string = ''): Promise<boolean> {
    const body = argument('pluginId', pluginId.trim().toLowerCase());
    if (machineId.trim().length > 0) body['machineId'] = machineId.trim();
    const res = fields(await this.http.json('/local/plugins/marketplace/uninstall', http.RequestMethod.POST, body, 30000));
    return res['ok'] !== false;
  }

  async toggleMarketplacePlugin(pluginId: string, enabled: boolean, machineId: string = ''): Promise<boolean> {
    const body = argument('pluginId', pluginId.trim().toLowerCase());
    body['enabled'] = enabled;
    if (machineId.trim().length > 0) body['machineId'] = machineId.trim();
    const res = fields(await this.http.json('/local/plugins/marketplace/toggle', http.RequestMethod.POST, body, 30000));
    return res['ok'] !== false;
  }

  async issuePluginUiTicket(pluginId: string): Promise<PluginUiTicketResult> {
    const raw = await this.http.json('/local/plugins/ui-ticket', http.RequestMethod.POST, argument('pluginId', pluginId.trim().toLowerCase()));
    const origin = await this.viewerOrigin();
    return parsePluginUiTicket(raw, origin);
  }

  async sendPluginCommand(machineId: string, pluginId: string, command: string, args?: Fields): Promise<Object> {
    const path = '/local/plugins/' + encodeURIComponent(machineId.trim()) + '/' + encodeURIComponent(pluginId.trim().toLowerCase()) + '/command';
    const body = argument('command', command.trim());
    if (args !== undefined) body['args'] = args;
    return this.http.json(path, http.RequestMethod.POST, body, 30000);
  }

  // -------------------- Upstream 1.31.0 Mobile RPCs --------------------

  async suggestMessageReplies(
    agentId: string,
    subjectText: string,
    subjectRole: string,
    context: Array<ReplyContextTurn>
  ): Promise<ReplySuggestionsResult> {
    const body: Fields = {};
    if (agentId.trim().length > 0) body['agentId'] = agentId.trim();
    const subject: Fields = {};
    subject['text'] = subjectText;
    subject['kind'] = subjectRole === 'user' ? 'user' : 'assistant';
    body['subject'] = subject;
    const turns: Array<Fields> = [];
    for (let i = 0; i < context.length; i++) {
      const t: Fields = {};
      t['role'] = context[i].role === 'user' ? 'user' : 'assistant';
      t['text'] = context[i].text;
      turns.push(t);
    }
    body['context'] = turns;
    return parseReplySuggestions(
      await this.http.json(GROK_SERVICE_PREFIX + 'SuggestGrokBotReplies', http.RequestMethod.POST, body, 15000)
    );
  }

  async acceptAutomationSuggestion(agentId: string, entryId: string): Promise<AutomationSuggestionAcceptResult> {
    const body = argument('agentId', agentId.trim());
    body['entryId'] = entryId.trim();
    return parseAutomationSuggestionAccept(
      await this.http.json(GROK_SERVICE_PREFIX + 'AcceptGrokBotAutomationSuggestion', http.RequestMethod.POST, body)
    );
  }

  async sendMessageReaction(agentId: string, entryId: string, emoji: string): Promise<boolean> {
    const body = argument('id', agentId.trim());
    body['agentId'] = agentId.trim();
    body['entryId'] = entryId.trim();
    body['messageId'] = entryId.trim();
    body['emoji'] = emoji;
    const res = fields(await this.http.rpc('reactToMessage', body));
    return res['ok'] !== false && res['accepted'] !== false && !res['error'];
  }

  async searchTranscriptsFullHistory(query: string, agentId: string = '', beforeSeq: number = 0): Promise<SearchResultBundle> {
    const body = argument('query', query.trim());
    if (agentId.trim().length > 0) body['agentId'] = agentId.trim();
    if (beforeSeq > 0) body['beforeSeq'] = beforeSeq;
    body['limit'] = 40;
    const raw = fields(await this.http.json(GROK_SERVICE_PREFIX + 'SearchGrokBotTranscripts', http.RequestMethod.POST, body));
    const rows = fieldRows(raw['messageMatches']);
    const matches: Array<SearchMatchItem> = [];
    let lastSeq = 0;
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      const seq = num(row['seq']);
      if (seq > 0) lastSeq = seq;
      const eid = str(row['entryId'], 'seq_' + String(seq || i));
      const aid = str(row['agentId'], agentId);
      const item: SearchMatchItem = {
        id: aid + ':' + eid,
        agentId: aid,
        agentName: str(row['agentName']),
        entryId: eid,
        title: str(row['title']),
        snippet: str(row['snippet']),
        role: str(row['role'], 'assistant'),
        timestampMs: timestamp(row['timestampMs']),
        mediaUrl: ''
      };
      matches.push(item);
    }
    const bundle: SearchResultBundle = {
      matches: matches,
      coverageKind: flag(raw['complete'], true) ? 'complete' : 'resumable',
      nextBeforeSeq: lastSeq
    };
    return bundle;
  }

  async listAgentSkillsDetail(agentId: string): Promise<Array<SkillDetailItem>> {
    return parseSkillDetailList(
      await this.http.json(GROK_SERVICE_PREFIX + 'ListGrokBotAgentSkills', http.RequestMethod.POST, argument('agentId', agentId.trim()))
    );
  }

  async addAgentSkill(agentId: string, name: string, description: string, content: string): Promise<boolean> {
    const body = argument('agentId', agentId.trim());
    body['name'] = name.trim();
    body['description'] = description.trim();
    body['content'] = content;
    await this.http.json(GROK_SERVICE_PREFIX + 'AddGrokBotAgentSkill', http.RequestMethod.POST, body);
    return true;
  }

  async updateAgentSkill(agentId: string, name: string, description: string, content: string): Promise<boolean> {
    const body = argument('agentId', agentId.trim());
    body['name'] = name.trim();
    body['description'] = description.trim();
    body['content'] = content;
    await this.http.json(GROK_SERVICE_PREFIX + 'UpdateGrokBotAgentSkill', http.RequestMethod.POST, body);
    return true;
  }

  async removeAgentSkill(agentId: string, name: string): Promise<boolean> {
    const body = argument('agentId', agentId.trim());
    body['name'] = name.trim();
    await this.http.json(GROK_SERVICE_PREFIX + 'RemoveGrokBotAgentSkill', http.RequestMethod.POST, body);
    return true;
  }

  async listSkillRevisions(agentId: string, skillName: string): Promise<Array<SkillRevisionItem>> {
    const body = argument('agentId', agentId.trim());
    body['name'] = skillName.trim();
    return parseSkillRevisions(
      await this.http.json(GROK_SERVICE_PREFIX + 'ListGrokBotSkillRevisions', http.RequestMethod.POST, body)
    );
  }

  async revertAgentSkill(agentId: string, skillName: string, revisionId: string): Promise<boolean> {
    const body = argument('agentId', agentId.trim());
    body['name'] = skillName.trim();
    body['revisionId'] = revisionId.trim();
    await this.http.json(GROK_SERVICE_PREFIX + 'RevertGrokBotSkill', http.RequestMethod.POST, body);
    return true;
  }

  async getCanvasPageMetadata(canvasId: string): Promise<CanvasPageMetadata> {
    return parseCanvasPageMetadata(
      await this.http.json(DASHBOARD_SERVICE_PREFIX + 'GetCanvasMetadata', http.RequestMethod.POST, argument('canvasId', canvasId.trim()))
    );
  }

  async setCanvasPageSlug(canvasId: string, slug: string): Promise<CanvasPageMetadata> {
    const body = argument('canvasId', canvasId.trim());
    body['slug'] = slug.trim().toLowerCase();
    const res = fields(await this.http.json(DASHBOARD_SERVICE_PREFIX + 'SetPageAddress', http.RequestMethod.POST, body));
    const meta: CanvasPageMetadata = {
      canvasId: canvasId.trim(),
      title: '',
      isPublic: true,
      pageSlug: str(res['slug'], slug.trim().toLowerCase()),
      pageUrl: str(res['pageUrl']),
      createdAtMs: 0,
      updatedAtMs: Date.now()
    };
    return meta;
  }

  async listPublishedApps(bcId: string = ''): Promise<Array<PublishedAppItem>> {
    const body: Fields = {};
    if (bcId.trim().length > 0) body['bcId'] = bcId.trim();
    return parsePublishedApps(
      await this.http.json(APP_PUBLISH_SERVICE_PREFIX + 'ListApps', http.RequestMethod.POST, body)
    );
  }

  async updatePublishedApp(slug: string, visibility: string, newSlug: string = ''): Promise<boolean> {
    const body = argument('slug', slug.trim());
    if (visibility.trim().length > 0) body['visibility'] = visibility.trim();
    if (newSlug.trim().length > 0) body['newSlug'] = newSlug.trim().toLowerCase();
    await this.http.json(APP_PUBLISH_SERVICE_PREFIX + 'UpdateApp', http.RequestMethod.POST, body);
    return true;
  }

  async listPublishProposals(bcId: string = ''): Promise<Array<PublishProposalItem>> {
    const body: Fields = {};
    if (bcId.trim().length > 0) body['bcId'] = bcId.trim();
    return parsePublishProposals(
      await this.http.json(APP_PUBLISH_SERVICE_PREFIX + 'ListPublishProposals', http.RequestMethod.POST, body)
    );
  }

  async confirmPublishProposal(proposalId: string, slug: string, visibility: string): Promise<boolean> {
    const body = argument('proposalId', proposalId.trim());
    if (slug.trim().length > 0) body['slug'] = slug.trim().toLowerCase();
    if (visibility.trim().length > 0) body['visibility'] = visibility.trim();
    await this.http.json(APP_PUBLISH_SERVICE_PREFIX + 'ConfirmPublishProposal', http.RequestMethod.POST, body);
    return true;
  }

  async dismissPublishProposal(proposalId: string): Promise<boolean> {
    await this.http.json(
      APP_PUBLISH_SERVICE_PREFIX + 'DismissPublishProposal',
      http.RequestMethod.POST,
      argument('proposalId', proposalId.trim())
    );
    return true;
  }
}
