import { ConnectionRecord, SavedAccountItem } from '../types/RokTypes';

export function deriveAccountId(record: ConnectionRecord): string {
  if (!record.token) return '';
  const key = (record.displayServer || record.publicServerUrl || record.serverUrl) + '|' + (record.deviceId || record.token.slice(0, 12));
  let hash: number = 2166136261;
  for (let index = 0; index < key.length; index++) hash = Math.imul(hash ^ key.charCodeAt(index), 16777619);
  return 'acct_' + (hash >>> 0).toString(16).padStart(8, '0');
}

export function removeAccountItem(items: Array<SavedAccountItem>, accountId: string): Array<SavedAccountItem> {
  return items.filter((item: SavedAccountItem): boolean => item.accountId !== accountId);
}

export function upsertAccountItem(items: Array<SavedAccountItem>, record: ConnectionRecord, now: number): Array<SavedAccountItem> {
  const accountId = deriveAccountId(record);
  if (!accountId) return items.slice();
  const old = items.find((item: SavedAccountItem): boolean => item.accountId === accountId);
  const item: SavedAccountItem = { accountId: accountId, hostName: old?.hostName ?? '', userName: old?.userName ?? '',
    userId: old?.userId ?? '', role: old?.role ?? '', displayServer: record.displayServer, serverUrl: record.serverUrl,
    tailcat: record.tailcat, deviceId: record.deviceId, lastActiveAtMs: now, isActive: false };
  const remaining = removeAccountItem(items, accountId);
  remaining.unshift(item);
  return remaining.sort((left: SavedAccountItem, right: SavedAccountItem): number => right.lastActiveAtMs - left.lastActiveAtMs).slice(0, 16);
}

export function markActiveAccount(items: Array<SavedAccountItem>, activeId: string): Array<SavedAccountItem> {
  return items.map((item: SavedAccountItem): SavedAccountItem => {
    const copy: SavedAccountItem = { accountId: item.accountId, hostName: item.hostName, userName: item.userName,
      userId: item.userId, role: item.role, displayServer: item.displayServer, serverUrl: item.serverUrl,
      tailcat: item.tailcat, deviceId: item.deviceId, lastActiveAtMs: item.lastActiveAtMs, isActive: item.accountId === activeId };
    return copy;
  });
}
