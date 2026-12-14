import { IRokModelSuggestionServices } from '../types/RokBackendContracts';
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { CustomPhraseItem, ModelCatalogItem, ModelConfigState, ModelSaveResult, ModelTestResult, SuggestionCandidate, SuggestionSettings, SuggestionsFetchResult } from '../types/RokTypes';
import { HostHttp, HostError } from '../network/HostHttp';
import { Fields, argument, fields, flag, list, messageOf, num, str, strings } from './Wire';
import { memberModelBody, modelBody, modelState } from './ModelProtocol';
import { parseModelReloadStatus } from './TenantAndReloadProtocol';
import { habitMatches } from './ConversationProtocol';

export function isAssistantOfferPhrase(raw: string): boolean {
  const text = raw.replace(/\s+/g, ' ').trim();
  if (!text) return false;
  if (/^(?:要不要我|需要我|要我帮你|我可以帮你|我来帮你|让我来|要不要我先|我可以先|需要我先)/.test(text)) {
    return true;
  }
  const low = text.toLowerCase();
  return /^(?:would you like me to|do you want me to|shall i |should i |let me |i can help you |want me to )/.test(low);
}

function modelRequestError(result: ModelSaveResult | ModelTestResult, error: Error): void {
  result.error = messageOf(error);
  if (error instanceof HostError && error.code === 403) {
    result.requiresAdminPassword = /管理员密码|提供管理密码|admin\s*password/i.test(result.error);
    result.forbiddenForMember = !result.requiresAdminPassword;
  }
}

export class ModelSuggestionApi implements IRokModelSuggestionServices {
  private readonly http: HostHttp;
  private previous: Fields = {};
  private migrated: boolean = false;
  constructor(client: HostHttp) { this.http = client; }
  resetModels(): void { this.previous = fields(); this.migrated = false; }
  async getModelConfig(): Promise<ModelConfigState> {
    const response = fields(await this.http.json('/local/model'));
    this.previous = fields(response['config']); this.migrated = flag(response['routingMigrated']);
    const state = modelState(this.previous);
    state.scope = str(response['scope'], 'host');
    state.hostDefaultPrimaryProfileId = str(fields(response['hostDefaultRoute'])['profileId']);
    state.reload = parseModelReloadStatus(response['reload']);
    return state;
  }
  async saveModelConfig(state: ModelConfigState, adminPassword: string): Promise<ModelSaveResult> {
    const result: ModelSaveResult = { ok: false, requiresAdminPassword: false, error: '' };
    try {
      const body = state.scope === 'member'
        ? memberModelBody(state, this.previous)
        : modelBody(state, this.previous, this.migrated);
      const response = fields(await this.http.json('/local/model', http.RequestMethod.PUT, body, 30000, adminPassword));
      result.ok = flag(response['ok']); result.error = str(response['error']);
      result.reload = parseModelReloadStatus(response['reload']);
      if (result.ok) { this.previous = fields(response['config']); this.migrated = false; }
    } catch (error) { modelRequestError(result, error as Error); }
    return result;
  }
  async forceReloadModelConfig(adminPassword: string = ''): Promise<ModelSaveResult> {
    const result: ModelSaveResult = { ok: false, requiresAdminPassword: false, error: '' };
    try {
      const res = fields(await this.http.json('/local/model/reload/force', http.RequestMethod.POST, fields(), 30000, adminPassword));
      result.ok = flag(res['ok'], true); result.error = str(res['error']); result.reload = parseModelReloadStatus(res['reload']);
    } catch (error) { modelRequestError(result, error as Error); }
    return result;
  }
  async fetchModelCatalog(apiFormat: string, baseUrl: string, apiKey: string, providerId: string, adminPassword: string): Promise<Array<ModelCatalogItem>> {
    const provider: Fields = {}; provider['id'] = providerId || 'preview'; provider['name'] = 'Provider'; provider['apiFormat'] = apiFormat;
    provider['baseUrl'] = baseUrl; provider['apiKey'] = apiKey;
    const response = fields(await this.http.json('/local/model/catalog', http.RequestMethod.POST, argument('provider', provider), 20000, adminPassword));
    return list(response['models']).map((raw: Object): ModelCatalogItem => {
      const item = fields(raw);
      const model: ModelCatalogItem = { id: str(item['id'], str(raw)), contextWindow: num(item['contextWindowTokens']), reasoningEfforts: strings(item['efforts']) };
      return model;
    });
  }
  async testModelProfile(profileId: string, state: ModelConfigState, adminPassword: string): Promise<ModelTestResult> {
    const result: ModelTestResult = { ok: false, latencyMs: 0, replyPreview: '', requiresAdminPassword: false, error: '' };
    try {
      const body = modelBody(state, this.previous, this.migrated); if (profileId) body['profileId'] = profileId;
      const response = fields(await this.http.json('/local/model/test', http.RequestMethod.POST, body, 125000, adminPassword));
      result.ok = flag(response['ok']); result.replyPreview = str(response['reply']); result.latencyMs = num(response['latencyMs']); result.error = str(response['error']);
    } catch (error) { modelRequestError(result, error as Error); }
    return result;
  }
  async getSuggestionSettings(): Promise<SuggestionSettings> {
    const item = fields(await this.http.json('/local/suggestions/settings'));
    const settings: SuggestionSettings = { enabled: flag(item['enabled'], true), aiEnabled: flag(item['aiEnabled'], true),
      completionEnabled: flag(item['completionEnabled'], true), learningEnabled: flag(item['learningEnabled'], true), localCompletionEnabled: flag(item['localCompletionEnabled'], true) };
    return settings;
  }
  async saveSuggestionSettings(value: SuggestionSettings): Promise<boolean> { await this.http.json('/local/suggestions/settings', http.RequestMethod.PUT, value); return true; }
  private phrases(raw: Object): Array<CustomPhraseItem> {
    return list(fields(raw)['quickPhrases']).map((entry: Object, index: number): CustomPhraseItem => {
      const item = fields(entry); const value: CustomPhraseItem = { id: str(item['id']), text: str(item['text']), order: index }; return value;
    });
  }
  async listCustomPhrases(): Promise<Array<CustomPhraseItem>> { return this.phrases(await this.http.json('/local/suggestions/phrases')); }
  async saveCustomPhrase(id: string, text: string): Promise<Array<CustomPhraseItem>> {
    return this.phrases(await this.http.json('/local/suggestions/phrases' + (id ? '/' + encodeURIComponent(id) : ''),
      id ? http.RequestMethod.PUT : http.RequestMethod.POST, argument('text', text)));
  }
  async deleteCustomPhrase(id: string): Promise<Array<CustomPhraseItem>> {
    return this.phrases(await this.http.json('/local/suggestions/phrases/' + encodeURIComponent(id), http.RequestMethod.DELETE));
  }
  async reorderCustomPhrases(ids: Array<string>): Promise<Array<CustomPhraseItem>> {
    return this.phrases(await this.http.json('/local/suggestions/phrases/reorder', http.RequestMethod.PUT, argument('ids', ids)));
  }
  async clearLearnedHabits(): Promise<boolean> { await this.http.json('/local/suggestions/habits', http.RequestMethod.DELETE); return true; }
  async fetchConversationSuggestions(agentId: string, draft: string, locale: string = '', quotes: Array<string> = []): Promise<SuggestionsFetchResult> {
    const result: SuggestionsFetchResult = { ok: false, items: [], frequentSuggestions: [], completionCandidates: [] };
    const body = argument('agentId', agentId);
    body['requestId'] = util.generateRandomUUID(true);
    if (locale) body['locale'] = locale;
    if (quotes.length > 0) body['quotes'] = quotes;
    try {
      const response = fields(await this.http.json('/local/suggestions', http.RequestMethod.POST, body));
      if (str(response['agentId'], agentId) !== agentId) return result;
      result.ok = !['model-error', 'model-unavailable', 'busy'].includes(str(response['source']));
      result.frequentSuggestions = strings(response['frequentSuggestions']);
      const pool: Array<string> = [];
      for (const raw of list(response['items'])) {
        const item = fields(raw); const type = str(item['type']);
        const text = str(item['text']).trim();
        if (!text) continue;
        if (type !== 'phrase' && isAssistantOfferPhrase(text)) continue;
        const candidate: SuggestionCandidate = { id: str(item['id'], type + ':' + text), text: text,
          source: type === 'ai' ? 'model' : type === 'frequent' ? 'habit' : 'phrase', score: num(item['score']) };
        result.items.push(candidate); if (type === 'phrase') pool.push(candidate.text);
      }
      const candidates = strings(response['completionCandidates']).filter((c: string): boolean => !isAssistantOfferPhrase(c));
      result.completionCandidates = !flag(response['localCompletionEnabled'], true) ? [] : draft ? habitMatches(draft, pool.concat(candidates), 3) : candidates;
    } catch { result.ok = false; }
    return result;
  }
  async completeSuggestion(agentId: string, draft: string, locale: string = ''): Promise<string> {
    const trimmed = draft.trim();
    if (!agentId || trimmed.length < 2) return '';
    const body = argument('agentId', agentId);
    body['text'] = draft;
    if (locale) body['locale'] = locale;
    try {
      const response = fields(await this.http.json('/local/suggestions/complete', http.RequestMethod.POST, body, 12000));
      const completion = str(response['completion']);
      if (!completion || isAssistantOfferPhrase(draft + completion)) return '';
      return completion;
    } catch { return ''; }
  }
  async sendSuggestionFeedback(agentId: string, text: string, source: string, action: string, shown?: Array<string>): Promise<void> {
    const normalizedAction = action === 'accept' ? 'tap' : action;
    const body = argument('agentId', agentId);
    body['action'] = normalizedAction;
    body['text'] = normalizedAction === 'dismiss' ? '' : text;
    if (shown && shown.length > 0) {
      body['shown'] = shown;
    } else {
      body['shown'] = source !== 'phrase' && text ? [text] : [];
    }
    await this.http.json('/local/suggestions/feedback', http.RequestMethod.POST, body);
  }
}
