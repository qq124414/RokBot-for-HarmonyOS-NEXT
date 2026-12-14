import { ModelReloadStatus, SidebarSectionItem, UsageBreakdownRow, UsageDailyPoint, UsageDashboardData,
  UserGranularPermissions, UserModelPolicy } from '../types/RokTypes';
import { Fields, fieldRows, fields, flag, num, str, strings } from './Wire';

export function parseUserGranularPermissions(raw: Object, isAdmin: boolean): UserGranularPermissions {
  const perms = fields(raw);
  const result: UserGranularPermissions = {
    virtualComputer: isAdmin || flag(perms['virtualComputer'], true), createBots: isAdmin || flag(perms['createBots'], true),
    maxBots: isAdmin ? 0 : Math.max(0, num(perms['maxBots'])), automations: isAdmin || flag(perms['automations'], true),
    voice: isAdmin || flag(perms['voice'], true), sharing: isAdmin || flag(perms['sharing'], true),
    allowModelSwitch: isAdmin || flag(perms['allowModelSwitch']) };
  return result;
}

export function parseUserModelPolicy(raw: Object): UserModelPolicy {
  const policy = fields(raw);
  const result: UserModelPolicy = { profileId: str(policy['profileId']), effort: str(policy['effort']) || 'default',
    allowedProfileIds: strings(policy['allowedProfileIds']) };
  return result;
}

export function parseModelReloadStatus(raw: Object): ModelReloadStatus {
  const reload = fields(raw);
  const result: ModelReloadStatus = { status: str(reload['status']), runningTurns: Math.max(0, num(reload['runningTurns'])),
    forceable: flag(reload['forceable']), forceRequestedAt: str(reload['forceRequestedAt']), revision: str(reload['revision']) };
  return result;
}

export function parseSidebarSections(raw: Object): Array<SidebarSectionItem> {
  return fieldRows(raw).map((section: Fields): SidebarSectionItem => {
    const item: SidebarSectionItem = { id: str(section['id']), name: str(section['name']),
      collapsed: flag(section['collapsed']), agentIds: strings(section['agentIds']) };
    return item;
  });
}

function usageRows(raw: Object): Array<UsageBreakdownRow> {
  return fieldRows(raw).map((item: Fields): UsageBreakdownRow => {
    const row: UsageBreakdownRow = { key: str(item['key']), label: str(item['label'], str(item['key'])),
      requests: num(item['requests']), totalTokens: num(item['total']), costUsd: num(item['cost']),
      outputTokensPerSec: num(item['outputTokensPerSec']), avgTtftMs: num(item['avgTtftMs']) };
    return row;
  });
}

export function parseUsageDashboardPayload(raw: Object, period: string): UsageDashboardData {
  const data = fields(raw);
  const totals = fields(data['totals'] ?? data);
  const dimensions = fields(data['dimensions']);
  const daily = fieldRows(data['buckets']).map((bucket: Fields): UsageDailyPoint => {
    const point: UsageDailyPoint = { dateLabel: str(bucket['start']), inputTokens: num(bucket['input']),
      outputTokens: num(bucket['output']), totalTokens: num(bucket['total']), requests: num(bucket['requests']),
      costUsd: num(bucket['cost']), outputTokensPerSec: num(bucket['outputTokensPerSec']), avgTtftMs: num(bucket['avgTtftMs']) };
    return point;
  });
  const result: UsageDashboardData = { period: period, totalRequests: num(totals['requests']), totalInputTokens: num(totals['input']),
    totalOutputTokens: num(totals['output']), totalCostUsd: num(totals['cost']), dailySeries: daily,
    byModel: usageRows(dimensions['model']), byAgent: usageRows(dimensions['agent']), byUser: usageRows(dimensions['user']),
    avgTtftMs: num(totals['avgTtftMs']), p50TtftMs: num(totals['p50TtftMs']), outputTokensPerSec: num(totals['outputTokensPerSec']),
    scope: str(data['scope'], 'self'), canViewAllUsers: flag(data['canViewAllUsers']), multiUser: flag(data['multiUser']) };
  return result;
}
