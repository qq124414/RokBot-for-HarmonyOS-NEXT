import { common, Want, wantAgent } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { image } from '@kit.ImageKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { getActiveBundleName } from '@rokbot/core';
import {
  RokDataTransferProgress,
  RokTransferProgressInfo,
  updateDataTransferProgressIfSupported
} from './BackgroundProgressBridge';

const ROKBOT_LIVE_VIEW_ID = 20261201;
const LEGACY_TASK_NOTIFY_ID = 20261202;

interface RgbaTuple {
  r: number;
  g: number;
  b: number;
}

function parseHexRgb(hex: string): RgbaTuple {
  const clean = hex.trim().replace(/^#/, '');
  const six = clean.length === 8 ? clean.substring(2) : clean;
  if (six.length === 6) {
    const val = parseInt(six, 16);
    if (!Number.isNaN(val)) {
      return {
        r: (val >> 16) & 0xff,
        g: (val >> 8) & 0xff,
        b: val & 0xff
      };
    }
  }
  return { r: 22, g: 119, b: 255 };
}

function toArgbHex(rgbHex: string): string {
  const rgb = parseHexRgb(rgbHex);
  const to2 = (n: number): string => Math.max(0, Math.min(255, n)).toString(16).padStart(2, '0').toUpperCase();
  return '#FF' + to2(rgb.r) + to2(rgb.g) + to2(rgb.b);
}

function toRgbHex(rgbHex: string): string {
  const rgb = parseHexRgb(rgbHex);
  const to2 = (n: number): string => Math.max(0, Math.min(255, n)).toString(16).padStart(2, '0').toUpperCase();
  return '#' + to2(rgb.r) + to2(rgb.g) + to2(rgb.b);
}

export class LiveViewController {
  private static liveKitActive: boolean = false;
  private static sysLiveActive: boolean = false;
  private static sysLiveStarting: boolean = false;
  private static sysCancelWatched: boolean = false;
  private static sysLiveNotificationId: number = -1;
  private static sysContinuousTaskId: number = -1;
  private static sysLiveSlotType: notificationManager.SlotType = notificationManager.SlotType.LIVE_VIEW;
  private static stopGraceTimer: number = -1;
  private static legacyCleaned: boolean = false;
  private static seq: number = 1;
  private static lastTitle: string = 'RokBot';
  private static lastPublishAtMs: number = 0;
  private static cachedIcons: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();

  private static ensureCancelListener(): void {
    if (LiveViewController.sysCancelWatched) {
      return;
    }
    LiveViewController.sysCancelWatched = true;
    try {
      backgroundTaskManager.on('continuousTaskCancel', (info: backgroundTaskManager.ContinuousTaskCancelInfo) => {
        if (LiveViewController.sysContinuousTaskId < 0 || info.id === LiveViewController.sysContinuousTaskId) {
          LiveViewController.sysLiveActive = false;
          LiveViewController.sysLiveNotificationId = -1;
          LiveViewController.sysContinuousTaskId = -1;
        }
      });
    } catch {}
  }

  private static resolveUiAbilityContext(passed: common.Context | null): common.UIAbilityContext | null {
    return passed !== null ? (passed as common.UIAbilityContext) : null;
  }

  private static getOrCreateCapsuleIcon(accentHex: string, context: common.Context | null = null): image.PixelMap | undefined {
    const key = toRgbHex(accentHex);
    const hit = LiveViewController.cachedIcons.get(key);
    if (hit !== undefined) {
      return hit;
    }
    try {
      const svgXml =
        '<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">' +
        '<circle cx="64" cy="64" r="58" fill="' + key + '"/>' +
        '<g transform="rotate(-26 50 68)"><rect x="43" y="53" width="14" height="30" rx="7" fill="#FFFFFF"/></g>' +
        '<g transform="rotate(-26 78 62)"><rect x="71" y="49" width="14" height="26" rx="7" fill="#FFFFFF"/></g>' +
        '</svg>';
      const svgBytes = new util.TextEncoder().encodeInto(svgXml);
      const rawBuf = svgBytes.buffer.slice(svgBytes.byteOffset, svgBytes.byteOffset + svgBytes.byteLength) as ArrayBuffer;
      const imgSource = image.createImageSource(rawBuf);
      try {
        const pm = imgSource.createPixelMapSync({
          desiredSize: { width: 128, height: 128 },
          desiredPixelFormat: image.PixelMapFormat.RGBA_8888
        });
        LiveViewController.cachedIcons.set(key, pm);
        return pm;
      } finally {
        try { void imgSource.release(); } catch {}
      }
    } catch {
      if (context !== null) {
        try {
          const fallbackPm = context.resourceManager.getDrawableDescriptor($r('app.media.rok_logo').id)?.getPixelMap();
          if (fallbackPm) {
            LiveViewController.cachedIcons.set(key, fallbackPm);
            return fallbackPm;
          }
        } catch {}
      }
      return undefined;
    }
  }

  private static async buildAgentClickAction(agentId: string, reqCode: number): Promise<object | undefined> {
    try {
      const wantObj: Want = {
        bundleName: getActiveBundleName(),
        abilityName: 'EntryAbility',
        action: 'ohos.want.action.viewData',
        uri: agentId.length > 0 ? 'rokbot-local://agent/' + encodeURIComponent(agentId) : 'rokbot-local://open'
      };
      const wantInfo: wantAgent.WantAgentInfo = {
        wants: [wantObj],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: reqCode,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      return await wantAgent.getWantAgent(wantInfo);
    } catch {
      return undefined;
    }
  }

  static async publishVoiceOrTaskCapsule(
    context: common.Context | null,
    title: string,
    subtitle: string,
    agentId: string,
    progressValue: number = 45,
    forceUpdate: boolean = true,
    capsuleTag: string = '',
    accentHex: string = '#1677FF'
  ): Promise<void> {
    const now = Date.now();
    if (LiveViewController.stopGraceTimer !== -1) {
      clearTimeout(LiveViewController.stopGraceTimer);
      LiveViewController.stopGraceTimer = -1;
    }
    if (!forceUpdate && now - LiveViewController.lastPublishAtMs < 650) {
      return;
    }
    LiveViewController.lastPublishAtMs = now;

    if (!LiveViewController.legacyCleaned) {
      LiveViewController.legacyCleaned = true;
      try {
        await notificationManager.cancel(LEGACY_TASK_NOTIFY_ID);
      } catch {}
    }

    LiveViewController.seq += 1;
    LiveViewController.lastTitle = title.trim().length > 0 ? title.trim() : 'RokBot';
    const cleanSub = subtitle.trim().length > 0 ? subtitle.trim() : '正在运行…';
    const shortTag = capsuleTag.trim().length > 0
      ? capsuleTag.trim()
      : (cleanSub.length > 10 ? cleanSub.substring(0, 10) : cleanSub);
    const clamped = Math.max(8, Math.min(96, Math.floor(progressValue)));
    const argbHex = toArgbHex(accentHex);
    const rgbHex = toRgbHex(accentHex);
    const iconPm = LiveViewController.getOrCreateCapsuleIcon(rgbHex, context);
    const clickAgent = await LiveViewController.buildAgentClickAction(agentId, 3001);

    // 1. Primary: HarmonyOS LiveViewKit Status-Bar Dynamic Capsule & Lock-Screen Live View
    try {
      const enabled = await liveViewManager.isLiveViewEnabled();
      if (enabled) {
        const capsule: liveViewManager.TextCapsule = {
          type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
          status: 1,
          icon: iconPm,
          title: LiveViewController.lastTitle,
          content: shortTag,
          isContentDisplayed: true,
          backgroundColor: argbHex
        };
        const progressLayout: liveViewManager.ProgressLayout = {
          layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_PROGRESS,
          progress: clamped,
          color: argbHex
        };
        const viewObj: liveViewManager.LiveView = {
          id: ROKBOT_LIVE_VIEW_ID,
          event: 'PROGRESS',
          subEvent: 'DOWNLOAD',
          sequence: LiveViewController.seq,
          isMute: true,
          liveViewData: {
            primary: {
              title: LiveViewController.lastTitle,
              content: [{ text: cleanSub }],
              keepTime: 0,
              clickAction: clickAgent,
              layoutData: progressLayout
            },
            capsule: capsule
          }
        };
        if (!LiveViewController.liveKitActive) {
          try {
            await liveViewManager.startLiveView(viewObj);
          } catch {
            await liveViewManager.updateLiveView(viewObj);
          }
          LiveViewController.liveKitActive = true;
        } else {
          try {
            await liveViewManager.updateLiveView(viewObj);
          } catch {
            await liveViewManager.startLiveView(viewObj);
          }
        }
        return;
      }
    } catch {
      // Fall through to HarmonyOS System Proxy Live View Capsule (SUBMODE_LIVE_VIEW_NOTIFICATION)
    }

    // 2. Universal HarmonyOS System Proxy Live View Capsule (works on dev & release certs without AGC whitelist,
    //    using BackgroundTasksKit SUBMODE_LIVE_VIEW_NOTIFICATION + SlotType.LIVE_VIEW — NEVER normal notifications)
    const uiCtx = LiveViewController.resolveUiAbilityContext(context);
    if (uiCtx === null) {
      return;
    }
    LiveViewController.ensureCancelListener();
    const fullTitle = LiveViewController.lastTitle + ' · ' + shortTag;

    if (!LiveViewController.sysLiveActive && !LiveViewController.sysLiveStarting) {
      LiveViewController.sysLiveStarting = true;
      try {
        // HarmonyOS 7 (API 26.0.1+): initialize ContinuousTaskRequest with native progressInfo so the status-bar
        // capsule & progress ring appear immediately at startBackgroundRunning time; fall back cleanly if needed.
        let taskRes: backgroundTaskManager.ContinuousTaskNotification | null = null;
        try {
          const req26 = new backgroundTaskManager.ContinuousTaskRequest();
          req26.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_DATA_TRANSFER];
          req26.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_LIVE_VIEW_NOTIFICATION];
          if (clickAgent !== undefined) {
            req26.wantAgent = clickAgent;
          }
          const initialProgress: RokTransferProgressInfo = {
            title: fullTitle,
            fileName: cleanSub,
            progressValue: clamped,
            isMute: true
          };
          ((req26 as Object) as Record<string, Object>)['progressInfo'] = initialProgress as Object;
          taskRes = await backgroundTaskManager.startBackgroundRunning(uiCtx, req26);
        } catch {
          const reqBase = new backgroundTaskManager.ContinuousTaskRequest();
          reqBase.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_DATA_TRANSFER];
          reqBase.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_LIVE_VIEW_NOTIFICATION];
          if (clickAgent !== undefined) {
            reqBase.wantAgent = clickAgent;
          }
          taskRes = await backgroundTaskManager.startBackgroundRunning(uiCtx, reqBase);
        }
        if (taskRes !== null) {
          LiveViewController.sysLiveNotificationId = taskRes.notificationId;
          LiveViewController.sysContinuousTaskId = taskRes.continuousTaskId ?? -1;
          LiveViewController.sysLiveSlotType = taskRes.slotType;
          LiveViewController.sysLiveActive = true;
          hilog.info(0x0000, 'RokLiveView', 'Started SUBMODE_LIVE_VIEW_NOTIFICATION id=%{public}d task=%{public}d',
            taskRes.notificationId, LiveViewController.sysContinuousTaskId);
        }
      } catch (err) {
        try {
          if (clickAgent !== undefined) {
            const fallbackRes = await backgroundTaskManager.startBackgroundRunning(uiCtx, ['dataTransfer'], clickAgent);
            LiveViewController.sysLiveNotificationId = fallbackRes.notificationId;
            LiveViewController.sysContinuousTaskId = fallbackRes.continuousTaskId ?? -1;
            LiveViewController.sysLiveSlotType = fallbackRes.slotType;
            LiveViewController.sysLiveActive = true;
          }
        } catch {
          LiveViewController.sysLiveActive = false;
          hilog.warn(0x0000, 'RokLiveView', 'startBackgroundRunning failed: %{public}s', String((err as Error)?.message ?? err));
        }
      } finally {
        LiveViewController.sysLiveStarting = false;
      }
    }

    if (LiveViewController.sysContinuousTaskId >= 0) {
      try {
        const nextProgressInfo: RokTransferProgressInfo = {
          title: fullTitle,
          fileName: cleanSub,
          progressValue: clamped,
          isMute: true
        };
        const dtProgress: RokDataTransferProgress = {
          continuousTaskId: LiveViewController.sysContinuousTaskId,
          wantAgent: clickAgent,
          progressInfo: nextProgressInfo
        };
        updateDataTransferProgressIfSupported(uiCtx, dtProgress);
      } catch {
        // NotificationSystemLiveViewContent + downloadTemplate below also updates the live view
      }
    }

    const targetNotifyId = (LiveViewController.sysLiveActive && LiveViewController.sysLiveNotificationId >= 0)
      ? LiveViewController.sysLiveNotificationId
      : ROKBOT_LIVE_VIEW_ID;

    const tplData: Record<string, Object> = {
      'title': fullTitle,
      'fileName': cleanSub,
      'progressValue': clamped
    };
    const tpl: notificationManager.NotificationTemplate = {
      name: 'downloadTemplate',
      data: tplData
    };

    try {
      const sysLiveContent: notificationManager.NotificationSystemLiveViewContent = {
        title: fullTitle,
        text: cleanSub,
        typeCode: 8,
        capsule: {
          title: shortTag,
          icon: iconPm,
          backgroundColor: argbHex
        },
        progress: {
          maxValue: 100,
          currentValue: clamped,
          isPercentage: true
        }
      };
      const sysLiveReq: notificationManager.NotificationRequest = {
        id: targetNotifyId,
        notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
          systemLiveView: sysLiveContent
        },
        template: tpl,
        tapDismissed: false,
        wantAgent: clickAgent
      };
      await notificationManager.publish(sysLiveReq);
    } catch {
      try {
        const basic: notificationManager.NotificationBasicContent = {
          title: fullTitle,
          text: cleanSub
        };
        const fallbackReq: notificationManager.NotificationRequest = {
          id: targetNotifyId,
          notificationSlotType: LiveViewController.sysLiveSlotType,
          content: {
            notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
            normal: basic
          },
          template: tpl,
          tapDismissed: false,
          wantAgent: clickAgent
        };
        await notificationManager.publish(fallbackReq);
      } catch {}
    }
  }

  static async stopCapsule(context: common.Context | null = null, immediate: boolean = false): Promise<void> {
    if (!immediate) {
      if (LiveViewController.stopGraceTimer !== -1) {
        return;
      }
      LiveViewController.stopGraceTimer = setTimeout(() => {
        LiveViewController.stopGraceTimer = -1;
        void LiveViewController.stopCapsuleNow(context);
      }, 1800);
      return;
    }
    if (LiveViewController.stopGraceTimer !== -1) {
      clearTimeout(LiveViewController.stopGraceTimer);
      LiveViewController.stopGraceTimer = -1;
    }
    await LiveViewController.stopCapsuleNow(context);
  }

  private static async stopCapsuleNow(context: common.Context | null = null): Promise<void> {
    LiveViewController.lastPublishAtMs = 0;

    if (LiveViewController.sysLiveActive) {
      const notifyId = LiveViewController.sysLiveNotificationId;
      const taskId = LiveViewController.sysContinuousTaskId;
      LiveViewController.sysLiveActive = false;
      LiveViewController.sysLiveNotificationId = -1;
      LiveViewController.sysContinuousTaskId = -1;
      const uiCtx = LiveViewController.resolveUiAbilityContext(context);
      if (uiCtx !== null) {
        try {
          if (taskId >= 0) {
            await backgroundTaskManager.stopBackgroundRunning(uiCtx, taskId);
          } else {
            await backgroundTaskManager.stopBackgroundRunning(uiCtx);
          }
        } catch {}
      }
      if (notifyId >= 0) {
        try {
          await notificationManager.cancel(notifyId);
        } catch {}
      }
    }
    try {
      await notificationManager.cancel(ROKBOT_LIVE_VIEW_ID);
    } catch {}

    if (!LiveViewController.liveKitActive) {
      return;
    }
    LiveViewController.liveKitActive = false;
    try {
      LiveViewController.seq += 1;
      const endCapsule: liveViewManager.TextCapsule = {
        type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
        status: -1,
        title: LiveViewController.lastTitle,
        content: '已完成'
      };
      const stopObj: liveViewManager.LiveView = {
        id: ROKBOT_LIVE_VIEW_ID,
        event: 'PROGRESS',
        subEvent: 'DOWNLOAD',
        sequence: LiveViewController.seq,
        isMute: true,
        liveViewData: {
          primary: {
            title: LiveViewController.lastTitle,
            content: [{ text: '已完成' }],
            keepTime: 0
          },
          capsule: endCapsule
        }
      };
      await liveViewManager.stopLiveView(stopObj);
    } catch {}
  }

  static async syncAppBadge(unreadCount: number): Promise<void> {
    try {
      await notificationManager.setBadgeNumber(Math.max(0, Math.floor(unreadCount)));
    } catch {}
  }
}
