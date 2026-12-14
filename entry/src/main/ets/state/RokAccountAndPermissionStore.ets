import { AppStorageV2 } from '@kit.ArkUI';
import {
  HostLocalStatus,
  IRokCoreServices,
  RokAgentSummary,
  SavedAccountItem,
  SidebarSectionItem
} from '@rokbot/core';
import { RokAppStore } from './RokAppStore';
import { RokTaskAndProactiveStore } from './RokTaskAndProactiveStore';
import { RokWorkspaceController } from './RokWorkspaceController';

export function canUseVoicePermission(status: HostLocalStatus): boolean {
  if (status.isAdmin === true || status.role === 'admin') {
    return true;
  }
  if (status.permissions === undefined) {
    return true;
  }
  return status.permissions.voice !== false;
}

export function canUseVirtualComputerPermission(status: HostLocalStatus): boolean {
  if (status.isAdmin === true || status.role === 'admin') {
    return true;
  }
  if (status.permissions === undefined) {
    return true;
  }
  return status.permissions.virtualComputer !== false;
}

export function canCreateBotsPermission(status: HostLocalStatus): boolean {
  if (status.isAdmin === true || status.role === 'admin') {
    return true;
  }
  if (status.permissions === undefined) {
    return true;
  }
  return status.permissions.createBots !== false;
}

export function maxBotsQuota(status: HostLocalStatus): number {
  if (status.isAdmin === true || status.role === 'admin' || status.permissions === undefined) {
    return 0;
  }
  return status.permissions.maxBots > 0 ? status.permissions.maxBots : 0;
}

export function countNonGroupBots(agents: Array<RokAgentSummary>): number {
  let count = 0;
  for (let i = 0; i < agents.length; i++) {
    if (!agents[i].isGroup) {
      count += 1;
    }
  }
  return count;
}

export function canManageAutomationsPermission(status: HostLocalStatus): boolean {
  if (status.isAdmin === true || status.role === 'admin') {
    return true;
  }
  if (status.permissions === undefined) {
    return true;
  }
  return status.permissions.automations !== false;
}

export function canSharePublicCanvasPermission(status: HostLocalStatus): boolean {
  if (status.isAdmin === true || status.role === 'admin') {
    return true;
  }
  if (status.permissions === undefined) {
    return true;
  }
  return status.permissions.sharing !== false;
}

export function canMemberSwitchModelInChat(status: HostLocalStatus): boolean {
  if (status.isAdmin === true || status.role === 'admin') {
    return true;
  }
  return status.permissions !== undefined && status.permissions.allowModelSwitch === true;
}

export function isMemberRoleStatus(status: HostLocalStatus): boolean {
  return status.role === 'member' || status.hostConfigReadOnly === true;
}

export function isHostModelAdminStatus(status: HostLocalStatus): boolean {
  return status.canConfigureModel !== false && !isMemberRoleStatus(status);
}

export function isMemberModelScopeStatus(status: HostLocalStatus): boolean {
  if (!isMemberRoleStatus(status)) return false;
  if (status.modelConfigScope === 'member') return true;
  return status.canConfigureModel === true && status.permissions !== undefined && status.permissions.allowModelSwitch === true;
}

export function allowedModelProfileIds(status: HostLocalStatus): Array<string> {
  if (status.modelPolicy === undefined) {
    return [];
  }
  return status.modelPolicy.allowedProfileIds;
}

export function formatTtftDuration(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '--';
  }
  if (ms >= 1000) {
    return (ms / 1000).toFixed(2) + ' s';
  }
  return String(Math.round(ms)) + ' ms';
}

export function formatThroughputTps(tps: number): string {
  if (!Number.isFinite(tps) || tps <= 0) {
    return '--';
  }
  return tps.toFixed(1) + ' tok/s';
}

@ObservedV2
export class RokAccountAndPermissionStore {
  @Trace savedAccounts: Array<SavedAccountItem> = [];
  @Trace sidebarSections: Array<SidebarSectionItem> = [];
  @Trace switchingAccountId: string = '';

  static connect(): RokAccountAndPermissionStore {
    return AppStorageV2.connect(
      RokAccountAndPermissionStore,
      'RokAccountAndPermissionStore',
      (): RokAccountAndPermissionStore => new RokAccountAndPermissionStore()
    )!;
  }

  async refreshAccounts(core: IRokCoreServices | null): Promise<void> {
    if (core === null) {
      return;
    }
    try {
      this.savedAccounts = await core.listSavedAccounts();
    } catch {}
  }

  async refreshSidebarSections(core: IRokCoreServices | null): Promise<void> {
    if (core === null) {
      return;
    }
    try {
      this.sidebarSections = await core.getSidebarSections();
    } catch {}
  }

  async toggleSidebarSectionCollapsed(core: IRokCoreServices | null, sectionId: string): Promise<void> {
    const next: Array<SidebarSectionItem> = [];
    let changed = false;
    for (let i = 0; i < this.sidebarSections.length; i++) {
      const s = this.sidebarSections[i];
      if (s.id === sectionId) {
        changed = true;
        const copy: SidebarSectionItem = {
          id: s.id,
          name: s.name,
          collapsed: !s.collapsed,
          agentIds: s.agentIds.slice()
        };
        next.push(copy);
      } else {
        next.push(s);
      }
    }
    if (!changed) {
      return;
    }
    this.sidebarSections = next;
    if (core !== null) {
      try {
        await core.saveSidebarSections(next);
      } catch {}
    }
  }

  async switchAccount(
    store: RokAppStore,
    ws: RokWorkspaceController,
    accountId: string
  ): Promise<boolean> {
    if (this.switchingAccountId.length > 0) {
      return false;
    }
    this.switchingAccountId = accountId;
    try {
      const core = store.requireCore();
      const nextConn = await core.switchSavedAccount(accountId);
      if (nextConn === null || nextConn.token.length === 0) {
        this.switchingAccountId = '';
        return false;
      }
      RokTaskAndProactiveStore.connect().resetAll();
      store.resetForAccountSwitch(nextConn);
      ws.navStack.clear(false);
      const ok = await store.connectSession();
      await this.refreshAccounts(core);
      await this.refreshSidebarSections(core);
      this.switchingAccountId = '';
      return ok;
    } catch {
      this.switchingAccountId = '';
      return false;
    }
  }

  async prepareAddAccount(store: RokAppStore, ws: RokWorkspaceController): Promise<void> {
    const core = store.requireCore();
    await core.prepareAddNewAccount();
    const emptyConn = await core.loadConnection();
    RokTaskAndProactiveStore.connect().resetAll();
    store.resetForAccountSwitch(emptyConn);
    await this.refreshAccounts(core);
    ws.notifyDisconnected();
  }

  async removeAccount(
    store: RokAppStore,
    ws: RokWorkspaceController,
    accountId: string,
    revokeOnHost: boolean
  ): Promise<void> {
    const core = store.requireCore();
    const prevToken = store.connection.token;
    await core.removeSavedAccount(accountId, revokeOnHost);
    const latestConn = await core.loadConnection();
    await this.refreshAccounts(core);
    if (latestConn.token.length === 0) {
      RokTaskAndProactiveStore.connect().resetAll();
      store.resetForAccountSwitch(latestConn);
      ws.notifyDisconnected();
    } else if (latestConn.token !== prevToken) {
      RokTaskAndProactiveStore.connect().resetAll();
      store.resetForAccountSwitch(latestConn);
      ws.navStack.clear(false);
      await store.connectSession();
      await this.refreshSidebarSections(core);
    }
  }
}
