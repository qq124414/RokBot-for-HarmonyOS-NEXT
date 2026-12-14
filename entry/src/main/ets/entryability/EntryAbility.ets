import { AbilityConstant, common, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { FrameCallback, KeyboardAvoidMode, window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { notificationManager } from '@kit.NotificationKit';
import { getRokCore, parseRokSettingsDeepLink } from '@rokbot/core';
import { initRokImageCache } from '../components/common/RokCachedImage';
import { initRokInlineWebCache } from '../components/common/RokInlineWebCard';
import { RokAppStore } from '../state/RokAppStore';
import { RokUiStateV2 } from '../state/RokUiStateV2';
import { RokResources } from '../theme/RokResources';
import { RokColor, RokTheme } from '../theme/RokTheme';

const AGENT_LINK_RE = /^(?:(?:rokbot-local|rblocal):\/\/agent\/|https:\/\/[^/?#]+\/agent\/)([A-Za-z0-9_-]{1,128})/i;
const PAIR_APP_LINK_RE = /^(?:(?:rokbot-local|rblocal):\/\/pair|https:\/\/[^/?#]+\/(?:pair|invite\/))/i;
const ABILITY_LOG_DOMAIN = 0x0D00;

let activeMainWindow: window.Window | null = null;
let mainContext: common.UIAbilityContext | undefined = undefined;
let webEngineLoaded: boolean = false;
let mainWindowContentLoaded: boolean = false;

/** The main ability context, for callers that start inside this process without one of their own. */
export function mainAbilityContext(): common.UIAbilityContext | undefined {
  return mainContext;
}

export function isMainWindowContentLoaded(): boolean {
  return mainWindowContentLoaded;
}

export function syncSystemColorMode(ctx: common.Context | null, themeMode: string): void {
  if (!ctx) {
    return;
  }
  try {
    const targetMode = themeMode === 'dark'
      ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
      : (themeMode === 'light'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
        : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    ctx.getApplicationContext().setColorMode(targetMode);
  } catch (err) {
    hilog.warn(ABILITY_LOG_DOMAIN, 'EntryAbility', 'setColorMode failed: %{public}s', (err as Error).message);
  }
}

export function syncMainWindowSystemBars(isDark: boolean, explicitWindow?: window.Window | null): void {
  const targetWindow = explicitWindow ?? activeMainWindow;
  if (!targetWindow) {
    return;
  }
  try {
    targetWindow.setWindowBackgroundColor(RokTheme.hex(RokColor.bgPrimary, isDark));
    void targetWindow.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: RokTheme.hex(RokColor.textPrimary, isDark),
      navigationBarContentColor: RokTheme.hex(RokColor.textPrimary, isDark)
    });
  } catch (err) {
    hilog.warn(ABILITY_LOG_DOMAIN, 'EntryAbility', 'syncMainWindowSystemBars failed: %{public}s', (err as Error).message);
  }
}

class WebEnginePrewarmFrameCallback extends FrameCallback {
  override onFrame(_frameTimeInNano: number): void {
    try {
      webview.WebviewController.enableWholeWebPageDrawing();
    } catch {}
    try {
      webview.WebviewController.initializeWebEngine();
    } catch {}
  }
}

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private bgSuspendDelayId: number = -1;
  private bufferedAgentId: string = '';
  private bufferedPairUri: string = '';
  private bufferedSettingsRoute: string = '';

  private releaseSuspendDelay(): void {
    if (this.bgSuspendDelayId >= 0) {
      const id = this.bgSuspendDelayId;
      this.bgSuspendDelayId = -1;
      try {
        backgroundTaskManager.cancelSuspendDelay(id);
      } catch {}
    }
  }

  private bufferIncomingWant(want: Want): void {
    const uri = want.uri ?? '';
    if (uri.length > 0) {
      const m = AGENT_LINK_RE.exec(uri);
      if (m && m.length > 1) {
        this.bufferedAgentId = m[1];
      } else {
        const settingsRoute = parseRokSettingsDeepLink(uri);
        if (settingsRoute.length > 0) {
          this.bufferedSettingsRoute = settingsRoute;
        } else if (PAIR_APP_LINK_RE.test(uri)) {
          this.bufferedPairUri = uri;
        }
      }
    }
    const rawAgent = want.parameters?.['agentId'];
    if (typeof rawAgent === 'string' && rawAgent.length > 0) {
      this.bufferedAgentId = rawAgent;
    }
  }

  private flushBufferedRoutesToUi(): void {
    const ui = RokUiStateV2.connect();
    if (this.bufferedAgentId.length > 0) {
      ui.pendingAgentId = this.bufferedAgentId;
      ui.pendingAgentSeq = Date.now();
      this.bufferedAgentId = '';
    }
    if (this.bufferedPairUri.length > 0) {
      ui.pendingPairUri = this.bufferedPairUri;
      this.bufferedPairUri = '';
    }
    if (this.bufferedSettingsRoute.length > 0) {
      ui.pendingSettingsRoute = this.bufferedSettingsRoute;
      ui.pendingSettingsSeq = Date.now();
      this.bufferedSettingsRoute = '';
    }
  }

  private refreshAvoidAreas(win: window.Window): void {
    try {
      const sysArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const cutArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      const navArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const kbArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD);
      const ui = RokUiStateV2.connect();
      const context = win.getUIContext();
      ui.avoidTopVp = context.px2vp(Math.max(sysArea.topRect.height, cutArea.topRect.height));
      ui.avoidBottomVp = context.px2vp(navArea.bottomRect.height);
      ui.keyboardHeightVp = context.px2vp(kbArea.bottomRect.height);
    } catch {}
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    RokResources.attach(this.context);
    mainContext = this.context;
    const core = getRokCore();
    RokAppStore.getInstance().attachCore(core);
    initRokImageCache(this.context, (src: string): Promise<ArrayBuffer> => core.fetchAuthenticatedBinary(src));
    initRokInlineWebCache(this.context);
    this.bufferIncomingWant(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.bufferIncomingWant(want);
    if (this.mainWindow !== null) {
      this.flushBufferedRoutesToUi();
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (this.mainWindow === null) {
      return;
    }
    const ui = RokUiStateV2.connect();
    ui.resourceRev += 1;
    const mode = RokAppStore.getInstance().settings.themeMode;
    if (mode === 'system' && newConfig.colorMode !== undefined) {
      ui.systemColorDark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    if (newConfig.language !== undefined) {
      ui.systemLanguage = newConfig.language;
    }
    ui.themeMode = mode;
    syncMainWindowSystemBars(ui.recomputeEffectiveDark());
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    try {
      const mainWin = windowStage.getMainWindowSync();
      this.mainWindow = mainWin;
      activeMainWindow = mainWin;
      void mainWin.setWindowLayoutFullScreen(true);
    } catch (err) {
      hilog.error(ABILITY_LOG_DOMAIN, 'EntryAbility', 'getMainWindowSync failed: %{public}s', (err as Error).message);
    }

    windowStage.loadContent('pages/Index', () => {
      mainWindowContentLoaded = true;
      const ui = RokUiStateV2.connect();
      const isSysDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      const mode = RokAppStore.getInstance().settings.themeMode;
      ui.systemColorDark = isSysDark;
      ui.systemLanguage = this.context.config.language ?? '';
      ui.themeMode = mode;
      ui.appInForeground = true;
      this.flushBufferedRoutesToUi();
      syncSystemColorMode(this.context, mode);
      syncMainWindowSystemBars(ui.recomputeEffectiveDark());

      if (this.mainWindow !== null) {
        const win = this.mainWindow;
        try {
          const uiCtx = win.getUIContext();
          uiCtx.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE_WITH_CARET);
          uiCtx.setImageCacheCount(128);
          uiCtx.setImageRawDataCacheSize(64 * 1024 * 1024);
        } catch {}
        this.refreshAvoidAreas(win);
        win.on('avoidAreaChange', (opts: window.AvoidAreaOptions) => {
          if (opts.type === window.AvoidAreaType.TYPE_SYSTEM || opts.type === window.AvoidAreaType.TYPE_CUTOUT) {
            this.refreshAvoidAreas(win);
          } else if (opts.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
            RokUiStateV2.connect().avoidBottomVp = win.getUIContext().px2vp(opts.area.bottomRect.height);
          } else if (opts.type === window.AvoidAreaType.TYPE_KEYBOARD) {
            RokUiStateV2.connect().keyboardHeightVp = win.getUIContext().px2vp(opts.area.bottomRect.height);
          }
        });
      }
      void this.ensureSystemNotificationReady();
      void getRokCore().setAppForeground(true);
      // Prewarm the ArkWeb engine on the very next frame after Index mounts (instead of waiting 400ms),
      // so entering a Bot chat immediately has a warm Chromium engine ready.
      if (!webEngineLoaded) {
        webEngineLoaded = true;
        if (this.mainWindow !== null) {
          try {
            this.mainWindow.getUIContext().postFrameCallback(new WebEnginePrewarmFrameCallback());
          } catch {
            setTimeout(() => {
              try { webview.WebviewController.enableWholeWebPageDrawing(); } catch {}
              try { webview.WebviewController.initializeWebEngine(); } catch {}
            }, 32);
          }
        } else {
          setTimeout(() => {
            try { webview.WebviewController.enableWholeWebPageDrawing(); } catch {}
            try { webview.WebviewController.initializeWebEngine(); } catch {}
          }, 32);
        }
      }
    });
  }

  private async ensureSystemNotificationReady(): Promise<void> {
    try {
      await notificationManager.addSlot(notificationManager.SlotType.SOCIAL_COMMUNICATION);
      await notificationManager.addSlot(notificationManager.SlotType.LIVE_VIEW);
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        await notificationManager.requestEnableNotification(this.context);
        void RokAppStore.getInstance().syncPushRegistrationOnConnect();
      }
    } catch {}
  }

  onForeground(): void {
    this.releaseSuspendDelay();
    void getRokCore().setAppForeground(true);
    RokAppStore.getInstance().onAppResumed();
    if (this.mainWindow !== null) {
      RokUiStateV2.connect().appInForeground = true;
    }
  }

  onBackground(): void {
    // 1. Flip appInForeground=false FIRST so AppLockOverlay masks the Recent-Apps snapshot silently without firing userAuth while leaving foreground
    if (this.mainWindow !== null) {
      RokUiStateV2.connect().appInForeground = false;
    }
    // 2. Ensure any active/starting Bot turn acquires its Live Capsule ContinuousTask BEFORE background freeze
    RokAppStore.getInstance().onAppEnteringBackground();
    // 3. Request native HarmonyOS TransientTask so in-flight turn / foreground=false PUT finishes cleanly
    this.releaseSuspendDelay();
    try {
      const delayInfo = backgroundTaskManager.requestSuspendDelay('RokBot realtime notification sync', () => {
        this.releaseSuspendDelay();
      });
      this.bgSuspendDelayId = delayInfo.requestId;
    } catch {}
    // 3. Immediately report foreground=false so Host dispatches Huawei Push without 60s suppression
    void getRokCore().setAppForeground(false);
  }

  onDestroy(): void {
    this.releaseSuspendDelay();
    if (this.mainWindow !== null) {
      try { this.mainWindow.off('avoidAreaChange'); } catch {}
      this.mainWindow = null;
    }
    activeMainWindow = null;
    mainWindowContentLoaded = false;
    getRokCore().stopRealtimeStreams();
    void getRokCore().stopVoiceCall();
  }
}
