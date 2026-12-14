import { ModelConfigState, ModelProfileItem, ModelProviderItem, BotModelRoute, ScenarioRoutesConfig } from '../types/RokTypes';
import { Fields, fields, flag, list, num, str, strings } from './Wire';

function profileId(route?: Object): string { return str(route, str(fields(route)['profileId'])); }
function fallbackIds(route?: Object): Array<string> {
  return list(fields(route)['fallbacks']).map((item: Object): string => profileId(item));
}
export function modelState(raw: Object): ModelConfigState {
  const config = fields(raw); const routes = fields(config['scenarioRoutes']); const bots = fields(config['botRoutes']);
  const primary = fields(config['defaultRoute']);
  const scenarios: ScenarioRoutesConfig = { suggestions: profileId(routes['suggestions']), compaction: profileId(routes['summarization']),
    memory: profileId(routes['memoryExtraction']), autoReview: profileId(routes['autoReview']), subagent: profileId(routes['subagent']),
    automation: profileId(routes['automation']), proactive: profileId(routes['proactive']) };
  const state: ModelConfigState = { providers: [], profiles: [], botRoutes: [], scenarioRoutes: scenarios,
    defaultPrimaryProfileId: profileId(primary), defaultFallbackProfileIds: fallbackIds(primary),
    rawAdaptiveRoutingJson: config['adaptiveRouting'] ? JSON.stringify(config['adaptiveRouting']) : '' };
  for (const value of list(config['providers'])) {
    const item = fields(value);
    const provider: ModelProviderItem = { id: str(item['id']), name: str(item['name']), apiFormat: str(item['apiFormat']), baseUrl: str(item['baseUrl']),
      apiKey: '', hasSavedKey: flag(item['hasApiKey']) };
    state.providers.push(provider);
  }
  for (const value of list(config['profiles'])) {
    const item = fields(value); const id = str(item['id']);
    const profile: ModelProfileItem = { id: id, name: str(item['name']), modelId: str(item['model']), providerId: str(item['providerId']),
      reasoningEffort: profileId(primary) === id ? str(primary['effort'], 'default') : 'default',
      contextWindow: num(item['contextWindowTokens']), compactionThreshold: num(item['summaryThresholdTokens']) };
    state.profiles.push(profile);
  }
  for (const id of Object.keys(bots)) {
    const route: BotModelRoute = { agentId: id, primaryProfileId: profileId(bots[id]), fallbackProfileIds: fallbackIds(bots[id]) };
    state.botRoutes.push(route);
  }
  return state;
}
function routeFor(id: string, prior?: Object): Fields {
  const result: Fields = {};
  result['profileId'] = id; result['effort'] = profileId(prior) === id ? str(fields(prior)['effort'], 'default') : 'default';
  return result;
}
function withFallbacks(id: string, ids: Array<string>, prior?: Object): Fields {
  const route = routeFor(id, prior); const fallbacks: Array<Fields> = []; const seen = new Set<string>([id]);
  for (const next of ids) {
    if (!next || seen.has(next) || fallbacks.length === 8) continue;
    const saved = list(fields(prior)['fallbacks']).find((item: Object): boolean => profileId(item) === next);
    const item = routeFor(next, saved); item['order'] = fallbacks.length; fallbacks.push(item); seen.add(next);
  }
  route['fallbacks'] = fallbacks; return route;
}
export function modelBody(state: ModelConfigState, previous: Fields, migrated: boolean): Fields {
  const body: Fields = {}; body['version'] = 1;
  const providers: Array<Fields> = []; const profiles: Array<Fields> = [];
  for (const provider of state.providers) {
    const row: Fields = {}; row['id'] = provider.id; row['name'] = provider.name; row['apiFormat'] = provider.apiFormat;
    row['baseUrl'] = provider.baseUrl; row['apiKey'] = provider.apiKey.trim(); providers.push(row);
  }
  for (const profile of state.profiles) {
    const old = list(previous['profiles']).find((item: Object): boolean => fields(item)['id'] === profile.id);
    const row = fields(old ? JSON.parse(JSON.stringify(old)) as Object : undefined);
    const efforts = strings(row['efforts']).slice();
    if (profile.reasoningEffort && profile.reasoningEffort !== 'default' && !efforts.includes(profile.reasoningEffort)) efforts.push(profile.reasoningEffort);
    row['id'] = profile.id; row['name'] = profile.name; row['model'] = profile.modelId; row['providerId'] = profile.providerId; row['efforts'] = efforts;
    row['contextWindowTokens'] = Math.max(0, profile.contextWindow);
    row['summaryThresholdTokens'] = profile.contextWindow > 0 && profile.compactionThreshold >= profile.contextWindow ? 0 : Math.max(0, profile.compactionThreshold);
    profiles.push(row);
  }
  body['providers'] = providers; body['profiles'] = profiles;
  const primary = withFallbacks(state.defaultPrimaryProfileId, state.defaultFallbackProfileIds, previous['defaultRoute']);
  const selected = state.profiles.find((item: ModelProfileItem): boolean => item.id === state.defaultPrimaryProfileId);
  if (selected) primary['effort'] = selected.reasoningEffort || 'default';
  body['defaultRoute'] = primary;
  const bots: Fields = {}; const previousBots = fields(previous['botRoutes']);
  for (const bot of state.botRoutes) bots[bot.agentId] = withFallbacks(bot.primaryProfileId, bot.fallbackProfileIds, previousBots[bot.agentId]);
  body['botRoutes'] = bots;
  const scenarios: Fields = {}; const old = fields(previous['scenarioRoutes']); const next = state.scenarioRoutes;
  const keys = ['suggestions', 'summarization', 'memoryExtraction', 'autoReview', 'subagent', 'automation', 'proactive'];
  const ids = [next.suggestions, next.compaction, next.memory, next.autoReview, next.subagent, next.automation, next.proactive];
  for (let index = 0; index < keys.length; index++) if (ids[index]) scenarios[keys[index]] = routeFor(ids[index], old[keys[index]]);
  body['scenarioRoutes'] = scenarios;
  if (state.rawAdaptiveRoutingJson.trim()) body['adaptiveRouting'] = JSON.parse(state.rawAdaptiveRoutingJson) as Object;
  if (migrated) body['migrateLegacyRouting'] = true;
  return body;
}
export function memberModelBody(state: ModelConfigState, previous: Fields): Fields {
  const body: Fields = {};
  const previousBots = fields(previous['botRoutes']);
  const bots: Fields = {};
  for (const bot of state.botRoutes) {
    if (!bot.primaryProfileId) continue;
    bots[bot.agentId] = withFallbacks(bot.primaryProfileId, bot.fallbackProfileIds, previousBots[bot.agentId]);
  }
  body['botRoutes'] = bots;
  const hostDefaultId = state.hostDefaultPrimaryProfileId ?? '';
  if (!state.defaultPrimaryProfileId || (hostDefaultId.length > 0 && state.defaultPrimaryProfileId === hostDefaultId)) {
    const clearRoute: Fields = {};
    clearRoute['profileId'] = '';
    body['userDefaultRoute'] = clearRoute;
  } else {
    const selected = state.profiles.find((item: ModelProfileItem): boolean => item.id === state.defaultPrimaryProfileId);
    const defaultRoute: Fields = {};
    defaultRoute['profileId'] = state.defaultPrimaryProfileId;
    defaultRoute['effort'] = selected && selected.reasoningEffort ? selected.reasoningEffort : 'default';
    body['userDefaultRoute'] = defaultRoute;
  }
  return body;
}
