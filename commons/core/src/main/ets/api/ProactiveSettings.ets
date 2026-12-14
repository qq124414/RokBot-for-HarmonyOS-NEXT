import { ProactiveBotConfigItem, ProactiveBotRuleDraft, ProactiveDefaultsConfig, ProactiveHistoryItem,
  ProactivePersonaProfile, ProactiveSettingsBundle } from '../types/RokTypes';
import { Fields, fieldRows, fields, flag, isFields, num, wireText } from './Wire';

function parseDefaults(raw?: Object): ProactiveDefaultsConfig {
  const row = fields(raw);
  const quiet = fields(row['quietHours']);
  const defaults: ProactiveDefaultsConfig = {
    enabled: flag(row['enabled'], true), mode: wireText(row['mode'], 'full'), personaAdapt: flag(row['personaAdapt'], true),
    quietEnabled: flag(quiet['enabled'], true), quietStart: wireText(quiet['start'], '22:30'), quietEnd: wireText(quiet['end'], '08:00'),
    maxDailyPerBot: num(row['maxDailyPerBot'], 3), minIntervalMinutes: num(row['minIntervalMinutes'], 60),
    checkInIntervalMinutes: num(row['checkInIntervalMinutes'], 120), milestoneReportMinutes: num(row['milestoneReportMinutes'], 5),
    backoffAfterUnanswered: num(row['backoffAfterUnanswered'], 2)
  };
  return defaults;
}

function personaProfile(raw?: Object): ProactivePersonaProfile {
  const row = fields(raw);
  const persona: ProactivePersonaProfile = {
    archetype: wireText(row['archetype'], 'executive'), labelZh: wireText(row['labelZh'], '执行助理'),
    labelEn: wireText(row['labelEn'], 'Executive Assistant'), toneZh: wireText(row['toneZh']), toneEn: wireText(row['toneEn'])
  };
  return persona;
}

export function parseProactiveSettings(raw: Object): ProactiveSettingsBundle {
  const response = fields(raw);
  const settings = fields(response['settings']);
  const defaults = parseDefaults(settings['defaults']);
  const rules = fields(settings['bots']);
  const bots: Array<ProactiveBotConfigItem> = [];
  for (const row of fieldRows(response['bots'])) {
    const agentId = wireText(row['agentId']);
    if (!agentId) continue;
    const rule = fields(rules[agentId]);
    const quiet = fields(rule['quietHours']);
    const effective = fields(row['effective']);
    const state = fields(row['state']);
    const bot: ProactiveBotConfigItem = {
      agentId: agentId, name: wireText(row['name'], agentId), mode: wireText(rule['mode'], 'inherit'),
      styleOverride: wireText(rule['styleOverride'], 'auto'), customHint: wireText(rule['customHint']),
      quietMode: !isFields(rule['quietHours']) ? 'inherit' : (flag(quiet['enabled'], true) ? 'custom' : 'off'),
      quietStart: wireText(quiet['start'], defaults.quietStart), quietEnd: wireText(quiet['end'], defaults.quietEnd),
      persona: personaProfile(row['persona']), dailySentCount: num(state['dailySentCount']),
      maxDaily: num(effective['maxDaily'], defaults.maxDailyPerBot), unansweredCount: num(state['unansweredCount']),
      inQuietHours: flag(state['inQuietHours']), backedOff: flag(state['backedOff'])
    };
    bots.push(bot);
  }
  const bundle: ProactiveSettingsBundle = { defaults: defaults, bots: bots, rawSettingsJson: JSON.stringify(settings) };
  return bundle;
}

function rawSettings(bundle: ProactiveSettingsBundle): Fields {
  const raw = JSON.parse(bundle.rawSettingsJson) as Object;
  if (!isFields(raw)) throw new Error('Invalid proactive settings');
  return fields(raw);
}

function quietHours(raw: Object, enabled: boolean, start: string, end: string): Fields {
  const quiet = fields(raw);
  quiet['enabled'] = enabled;
  quiet['start'] = start;
  quiet['end'] = end;
  return quiet;
}

export function proactiveDefaultsBody(bundle: ProactiveSettingsBundle, defaults: ProactiveDefaultsConfig): Fields {
  const settings = rawSettings(bundle);
  const row = fields(settings['defaults']);
  row['enabled'] = defaults.enabled;
  row['mode'] = defaults.mode;
  row['personaAdapt'] = defaults.personaAdapt;
  row['quietHours'] = quietHours(row['quietHours'], defaults.quietEnabled, defaults.quietStart, defaults.quietEnd);
  row['maxDailyPerBot'] = defaults.maxDailyPerBot;
  row['minIntervalMinutes'] = defaults.minIntervalMinutes;
  row['checkInIntervalMinutes'] = defaults.checkInIntervalMinutes;
  row['milestoneReportMinutes'] = defaults.milestoneReportMinutes;
  row['backoffAfterUnanswered'] = defaults.backoffAfterUnanswered;
  settings['defaults'] = row;
  return settings;
}

export function proactiveBotRuleBody(bundle: ProactiveSettingsBundle, agentId: string, draft: ProactiveBotRuleDraft): Fields {
  const settings = rawSettings(bundle);
  const bots = fields(settings['bots']);
  const prior = fields(bots[agentId]);
  const rule: Fields = {};
  for (const key of Object.keys(prior)) {
    if (key !== 'quietHours') rule[key] = prior[key];
  }
  rule['mode'] = draft.mode;
  rule['styleOverride'] = draft.styleOverride;
  rule['customHint'] = draft.customHint;
  if (draft.quietMode !== 'inherit') {
    rule['quietHours'] = quietHours(prior['quietHours'], draft.quietMode !== 'off', draft.quietStart, draft.quietEnd);
  }
  bots[agentId] = rule;
  settings['bots'] = bots;
  return settings;
}

export function proactiveHistoryItem(row: Fields): ProactiveHistoryItem {
  const item: ProactiveHistoryItem = {
    agentId: wireText(row['agentId']), botName: wireText(row['botName']), trigger: wireText(row['trigger'], 'checkin'),
    archetype: wireText(row['archetype'], 'executive'), decision: wireText(row['decision'], 'silent'),
    preview: wireText(row['preview']), manualTest: flag(row['manualTest']), atMs: num(row['atMs'])
  };
  return item;
}
