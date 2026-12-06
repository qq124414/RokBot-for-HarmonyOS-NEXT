import { common } from '@kit.AbilityKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import {
  IRokCoreServices,
  readTrackedFormIdsSync,
  RokAgentSummary,
  WidgetSnapshotAgent,
  WidgetSnapshotData
} from '@rokbot/core';
import { LiveViewController } from '../features/voice/LiveViewController';
import { RBL } from '../theme/RokLocalize';

export class RokReplyNotificationDeduper {
  private readonly notifiedEvents: Set<string> = new Set<string>();

  maybePublish(
    core: IRokCoreServices | null,
    agentId: string,
    title: string,
    body: string,
    dedupeKey: string,
    activelyReading: boolean,
    lockedMaskRequired: boolean
  ): void {
    if (core === null || agentId.length === 0 || body.trim().length === 0 || activelyReading) {
      return;
    }
    if (dedupeKey.length > 0) {
      if (this.notifiedEvents.has(dedupeKey)) {
        return;
      }
      this.notifiedEvents.add(dedupeKey);
      if (this.notifiedEvents.size > 256) {
        const first = Array.from(this.notifiedEvents)[0];
        this.notifiedEvents.delete(first);
      }
    }
    const safeBody = lockedMaskRequired
      ? RBL($r('app.string.rokbot_locked'))
      : body.trim();
    void core.publishLocalNotification(title || 'RokBot', safeBody, agentId, dedupeKey);
  }
}

export async function syncHomeScreenWidgetCards(
  core: IRokCoreServices | null,
  appContext: common.Context | null,
  agents: Array<RokAgentSummary>,
  paired: boolean,
  hostName: string,
  online: boolean
): Promise<void> {
  if (core === null || appContext === null) {
    return;
  }
  let totalUnread = 0;
  const recent: Array<WidgetSnapshotAgent> = [];
  for (let i = 0; i < agents.length; i++) {
    const ag = agents[i];
    totalUnread += ag.unreadCount;
    if (recent.length < 4) {
      recent.push({
        id: ag.id,
        name: ag.name,
        avatarColor: ag.avatarColor,
        statusText: ag.awaitingApproval
          ? '待审批'
          : (ag.running ? '运行中' : (ag.backgroundRunning === true ? '后台运行中' : ag.lastMessagePreview)),
        unreadCount: ag.unreadCount,
        running: ag.running || ag.backgroundRunning === true
      });
    }
  }
  const snap: WidgetSnapshotData = {
    paired: paired,
    hostName: hostName || 'RokBot',
    online: online,
    totalUnread: totalUnread,
    recentAgents: recent,
    updatedAtMs: Date.now()
  };
  void LiveViewController.syncAppBadge(totalUnread);
  await core.saveWidgetSnapshot(snap);
  try {
    const ids = readTrackedFormIdsSync(appContext);
    const binding = formBindingData.createFormBindingData(JSON.stringify(snap));
    for (let i = 0; i < ids.length; i++) {
      try {
        await formProvider.updateForm(ids[i], binding);
      } catch {}
    }
  } catch {}
}
