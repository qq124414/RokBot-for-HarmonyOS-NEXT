import type { AutoApproveAuditItem, ExecutionBoxCatalogItem, ExecutionBoxesState, TranscriptReactionItem } from '../types/RokTypes';

type Payload = Record<string, Object>;

function record(value?: Object | null): Payload | undefined {
  return value !== null && typeof value === 'object' && !Array.isArray(value) ? value as Payload : undefined;
}

function text(value?: Object): string {
  return typeof value === 'string' ? (value as string).trim() : '';
}

export function parseTranscriptReactions(raw: Object | null | undefined): Array<TranscriptReactionItem> {
  const result: Array<TranscriptReactionItem> = [];
  if (!Array.isArray(raw)) return result;
  for (const row of raw as Array<Object>) {
    const item = record(row);
    if (!item) continue;
    const emoji = text(item['emoji']);
    if (emoji) result.push({ emoji: emoji, by: text(item['by']) });
  }
  return result;
}

export interface InstaboxCooldownInfo {
  isCooling: boolean;
  retryAfterSeconds: number;
  retryAt: string;
}

export function detectInstaboxCooldown(raw: Payload | null | undefined): InstaboxCooldownInfo {
  const result: InstaboxCooldownInfo = { isCooling: false, retryAfterSeconds: 0, retryAt: '' };
  if (!raw) return result;
  const pending: Array<Payload> = [raw];
  const marker = /冷却中|machine_cooldown|E_INSTABOX_MACHINE_COOLDOWN/i;
  let hasSeconds = false;
  for (let index = 0; index < pending.length; index++) {
    const item = pending[index];
    if (text(item['code']) === 'E_INSTABOX_MACHINE_COOLDOWN' || text(item['code']) === 'machine_cooldown' ||
      item['isCooling'] === true || ['error', 'lastError', 'reason'].some((key: string): boolean => marker.test(text(item[key])))) {
      result.isCooling = true;
    }
    const seconds = item['retryAfterSeconds'];
    if (!hasSeconds && (typeof seconds === 'number' || text(seconds) !== '') && Number.isFinite(Number(seconds))) {
      result.retryAfterSeconds = Math.max(0, Math.floor(Number(seconds)));
      hasSeconds = true;
    }
    if (!result.retryAt) result.retryAt = text(item['retryAt']);
    for (const key of ['detail', 'boxStatus']) {
      const child = record(item[key]);
      if (child && !pending.includes(child)) pending.push(child);
    }
  }
  return result;
}

export function parseExecutionBoxesState(boxesPayload: Object | null | undefined, botBoxPayload: Object | null | undefined,
  agentId: string): ExecutionBoxesState {
  const catalog = record(boxesPayload);
  const state: ExecutionBoxesState = { available: false, defaultBoxId: '', boundExecutionBoxId: 'default', boxes: [] };
  if (!catalog || catalog['available'] === false || !Array.isArray(catalog['boxes'])) return state;
  state.available = true;
  state.defaultBoxId = text(catalog['defaultBoxId']);
  const bot = record(botBoxPayload);
  const bindings = record(catalog['bindings']);
  state.boundExecutionBoxId = text(bot?.['binding']) || (bot?.['mode'] === 'none' ? 'none' : text(bindings?.[agentId])) || 'default';
  for (const row of catalog['boxes'] as Array<Object>) {
    const box = record(row);
    if (!box) continue;
    const id = text(box['id']);
    if (!id) continue;
    const cooling = detectInstaboxCooldown(box);
    const item: ExecutionBoxCatalogItem = { id: id, name: text(box['name']) || id, kind: text(box['kind']),
      status: text(box['status']), isDefault: box['isDefault'] === true || id === state.defaultBoxId, lastError: text(box['lastError']),
      isCooling: cooling.isCooling, retryAfterSeconds: cooling.retryAfterSeconds, retryAt: cooling.retryAt };
    state.boxes.push(item);
    if (item.isDefault && !state.defaultBoxId) state.defaultBoxId = id;
  }
  return state;
}

export function parseAutoApproveAuditList(raw: Object | null | undefined): Array<AutoApproveAuditItem> {
  const result: Array<AutoApproveAuditItem> = [];
  const rows = Array.isArray(raw) ? raw : record(raw)?.['records'];
  if (!Array.isArray(rows)) return result;
  const records = rows as Array<Object>;
  for (let index = 0; index < records.length; index++) {
    const item = record(records[index]);
    if (!item || item['malformed'] === true) continue;
    const millis = item['atMs'];
    const parsed = typeof millis === 'number' && Number.isFinite(millis as number) ? millis as number : Date.parse(String(item['at']));
    const atMs = Number.isFinite(parsed) ? parsed : 0;
    const decision = text(item['decision']);
    result.push({ id: text(item['requestId']) || 'audit-' + String(atMs) + '-' + String(index), atMs: atMs,
      agentId: text(item['agentId']), surface: text(item['surface']), tool: text(item['tool']), target: text(item['target']),
      decision: decision === 'grant' ? 'approved' : decision === 'held_for_user' ? 'log' : decision,
      mode: text(item['mode']), ruleId: text(item['ruleId']), applied: item['applied'] === true });
  }
  return result;
}

export function computeSpeedMbps(byteCount: number, elapsedMs: number): number {
  return Number.isFinite(byteCount) && byteCount > 0 && Number.isFinite(elapsedMs) && elapsedMs > 0 ?
    byteCount * 8 / (elapsedMs * 1000) : 0;
}

export interface PingStatsSummary {
  pingMs: number;
  jitterMs: number;
}

export function computePingStats(samplesMs: Array<number>): PingStatsSummary {
  let count = 0;
  let total = 0;
  let difference = 0;
  let previous = 0;
  for (const sample of samplesMs) {
    if (!Number.isFinite(sample) || sample < 0) continue;
    if (count > 0) difference += Math.abs(sample - previous);
    total += sample;
    count++;
    previous = sample;
  }
  return { pingMs: count ? total / count : 0, jitterMs: count > 1 ? difference / (count - 1) : 0 };
}
