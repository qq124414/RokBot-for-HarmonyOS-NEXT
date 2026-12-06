import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WidgetSnapshotAgent, WidgetSnapshotData } from '../types/RokTypes';

const snapshotStore = 'rokbot_harmony_store';
const snapshotKey = 'widgetSnapshotJson';
const idsStore = 'rokbot_form_ids_store';
const idsKey = 'formIds';
const legacyIdsKey = 'formIdsJson';

function fresh(context: common.Context, name: string): preferences.Preferences {
  if (typeof preferences.removePreferencesFromCacheSync === 'function') {
    preferences.removePreferencesFromCacheSync(context, name);
  }
  const options: preferences.Options = { name: name };
  return preferences.getPreferencesSync(context, options);
}

function warn(operation: string): void {
  if (typeof hilog?.warn === 'function') hilog.warn(0x0D00, 'RokForm', 'Failed to %{public}s', operation);
}

function record(value?: Object | null): Record<string, Object> {
  const empty: Record<string, Object> = {};
  return value !== null && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, Object> : empty;
}

function text(value?: Object): string { return typeof value === 'string' ? value as string : ''; }
function count(value?: Object): number {
  return typeof value === 'number' && Number.isFinite(value) ? Math.max(0, Math.floor(value as number)) : 0;
}

export function normalizeWidgetSnapshot(raw?: Object | null): WidgetSnapshotData {
  const data = record(raw);
  const result: WidgetSnapshotData = { paired: data['paired'] === true, hostName: text(data['hostName']),
    online: data['online'] === true, totalUnread: count(data['totalUnread']), recentAgents: [], updatedAtMs: count(data['updatedAtMs']) };
  const rows = data['recentAgents'];
  if (Array.isArray(rows)) {
    for (const value of rows as Array<Object>) {
      const row = record(value);
      const id = text(row['id']);
      if (!id.trim()) continue;
      const agent: WidgetSnapshotAgent = { id: id, name: text(row['name']), avatarColor: text(row['avatarColor']),
        statusText: text(row['statusText']), unreadCount: count(row['unreadCount']), running: row['running'] === true };
      result.recentAgents.push(agent);
    }
  }
  return result;
}

export function readWidgetSnapshotSync(context: common.Context): WidgetSnapshotData {
  try {
    const raw = fresh(context, snapshotStore).getSync(snapshotKey, '');
    if (typeof raw === 'string' && raw.length > 0) return normalizeWidgetSnapshot(JSON.parse(raw) as Object);
  } catch { warn('read widget snapshot'); }
  return normalizeWidgetSnapshot();
}

export function readWidgetSnapshotJsonSync(context: common.Context): string {
  return JSON.stringify(readWidgetSnapshotSync(context));
}

export async function writeWidgetSnapshot(context: common.Context, snapshot: WidgetSnapshotData): Promise<void> {
  const store = fresh(context, snapshotStore);
  store.putSync(snapshotKey, JSON.stringify(normalizeWidgetSnapshot(snapshot)));
  await store.flush();
}

export async function clearWidgetSnapshot(context: common.Context): Promise<void> {
  const store = fresh(context, snapshotStore);
  store.deleteSync(snapshotKey);
  await store.flush();
}

function trackedIds(store: preferences.Preferences): Array<string> {
  let raw = store.getSync(idsKey, '');
  if (raw === '') raw = store.getSync(legacyIdsKey, '');
  let values: Object = raw;
  if (typeof raw === 'string' && raw) {
    try { values = JSON.parse(raw) as Object; }
    catch { warn('parse tracked form IDs'); return []; }
  }
  const ids: Array<string> = [];
  if (Array.isArray(values)) {
    for (const value of values as Array<Object>) {
      const id = text(value).trim();
      if (id && !ids.includes(id)) ids.push(id);
    }
  }
  return ids;
}

export function readTrackedFormIdsSync(context: common.Context): Array<string> {
  try { return trackedIds(fresh(context, idsStore)); } catch { warn('read tracked form IDs'); return []; }
}

export function rememberTrackedFormIdSync(context: common.Context, formId: string, remove: boolean): void {
  const id = formId.trim();
  if (!id) return;
  try {
    const store = fresh(context, idsStore);
    const ids = trackedIds(store);
    const index = ids.indexOf(id);
    if (remove && index >= 0) ids.splice(index, 1);
    else if (!remove && index < 0) ids.push(id);
    else if (store.getSync(legacyIdsKey, '') === '') return;
    store.putSync(idsKey, JSON.stringify(ids));
    store.deleteSync(legacyIdsKey);
    store.flushSync();
  } catch { warn('update tracked form IDs'); }
}
