import { http } from '@kit.NetworkKit';
import { HostHttp } from '../network/HostHttp';
import { AgentTaskProgressSnapshot, ProactiveBotRuleDraft, ProactiveDefaultsConfig, ProactiveHistoryItem,
  ProactiveSettingsBundle, ProactiveTriggerResult, TaskOverviewBotItem } from '../types/RokTypes';
import { parseProactiveSettings, proactiveBotRuleBody, proactiveDefaultsBody, proactiveHistoryItem } from './ProactiveSettings';
import { parseTaskSnapshot, parseTasksOverview } from './TaskProgress';
import { Fields, argument, fieldRows, fields, flag, isFields, isList, wireText } from './Wire';

const SETTINGS_PATH: string = '/local/proactive/settings';
const WAKE_TIMEOUT_MS: number = 90000;

function taskPath(agentId: string): string { return '/local/tasks/' + encodeURIComponent(agentId); }

export class TasksProactiveApi {
  private readonly client: HostHttp;
  constructor(client: HostHttp) { this.client = client; }

  async getTasksOverview(): Promise<Array<TaskOverviewBotItem>> {
    return parseTasksOverview(await this.client.json('/local/tasks/overview', http.RequestMethod.GET));
  }

  async getAgentTaskProgress(agentId: string, history: boolean = false): Promise<AgentTaskProgressSnapshot | null> {
    return parseTaskSnapshot(await this.client.json(taskPath(agentId) + (history ? '?history=1' : ''), http.RequestMethod.GET));
  }

  async mutateAgentTask(agentId: string, op: string, key: string, status: string, title: string, notes?: string): Promise<AgentTaskProgressSnapshot | null> {
    const body = argument('op', op);
    if (key) body['key'] = key;
    if (status) body['status'] = status;
    if (title) body['title'] = title;
    if (notes !== undefined) body['notes'] = notes;
    return parseTaskSnapshot(await this.client.json(taskPath(agentId) + '/mutate', http.RequestMethod.POST, body));
  }

  async nudgeAgentTask(agentId: string, kind: string, workId?: string): Promise<AgentTaskProgressSnapshot | null> {
    const body = argument('kind', kind);
    if (workId) body['workId'] = workId;
    return parseTaskSnapshot(await this.client.json(taskPath(agentId) + '/nudge', http.RequestMethod.POST, body, WAKE_TIMEOUT_MS));
  }

  async getProactiveSettings(): Promise<ProactiveSettingsBundle> {
    return parseProactiveSettings(await this.client.json(SETTINGS_PATH, http.RequestMethod.GET));
  }

  private async putSettings(prior: ProactiveSettingsBundle, settings: Fields): Promise<ProactiveSettingsBundle> {
    const response = fields(await this.client.json(SETTINGS_PATH, http.RequestMethod.PUT, settings));
    const complete = new Set<string>();
    for (const bot of fieldRows(response['bots'])) {
      if (!isFields(bot['effective'])) return this.getProactiveSettings();
      complete.add(wireText(bot['agentId']));
    }
    if (!isFields(response['settings']) || !isList(response['bots'])) return this.getProactiveSettings();
    for (const bot of prior.bots) {
      if (!complete.has(bot.agentId)) return this.getProactiveSettings();
    }
    return parseProactiveSettings(response);
  }

  async saveProactiveDefaults(bundle: ProactiveSettingsBundle, defaults: ProactiveDefaultsConfig): Promise<ProactiveSettingsBundle> {
    return this.putSettings(bundle, proactiveDefaultsBody(bundle, defaults));
  }

  async saveBotProactiveRule(bundle: ProactiveSettingsBundle, agentId: string, rule: ProactiveBotRuleDraft): Promise<ProactiveSettingsBundle> {
    return this.putSettings(bundle, proactiveBotRuleBody(bundle, agentId, rule));
  }

  async getProactiveHistory(agentId: string, limit: number): Promise<Array<ProactiveHistoryItem>> {
    const id = agentId.trim();
    const path = '/local/proactive/history?limit=' + limit + (id ? '&agentId=' + encodeURIComponent(id) : '');
    const response = fields(await this.client.json(path, http.RequestMethod.GET));
    return fieldRows(response['items']).map(proactiveHistoryItem);
  }

  async triggerProactiveTest(agentId: string, hint?: string): Promise<ProactiveTriggerResult> {
    const body: Fields = {};
    if (hint && hint.trim()) {
      body['hint'] = hint;
      body['promptHint'] = hint;
    }
    const path = '/local/proactive/' + encodeURIComponent(agentId) + '/trigger';
    const row = fields(await this.client.json(path, http.RequestMethod.POST, body, WAKE_TIMEOUT_MS));
    const result: ProactiveTriggerResult = {
      ok: flag(row['ok']), decision: wireText(row['decision']), error: wireText(row['error']),
      preview: wireText(row['preview']) || wireText(row['message']) || wireText(row['reply'])
    };
    return result;
  }
}
