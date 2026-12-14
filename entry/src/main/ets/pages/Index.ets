import { common } from '@kit.AbilityKit';
import { curves, window } from '@kit.ArkUI';
import { syncMainWindowSystemBars, syncSystemColorMode } from '../entryability/EntryAbility';
import { ActiveSheetKind, RokAppStore } from '../state/RokAppStore';
import { RokUiStateV2 } from '../state/RokUiStateV2';
import { RokWorkspaceController } from '../state/RokWorkspaceController';
import { RBL, RokLocaleManager } from '../theme/RokLocalize';
import { RokColor } from '../theme/RokTheme';
import { AboutRokBotSheet } from '../features/about/AboutRokBotSheet';
import { PairingScreen } from '../features/pairing/PairingScreen';
import { WorkspaceShell } from '../features/chat/WorkspaceShell';
import { AppLockOverlay } from '../features/privacy/AppLockOverlay';

@Entry
@ComponentV2
struct Index {
  @Local phase: string = 'booting'; // 'booting' | 'pair' | 'workspace'
  @Local pairAboutOpen: boolean = false;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local store: RokAppStore = RokAppStore.getInstance();

  @Monitor('store.transportState')
  onTransportStateChanged(): void {
    if (this.store.transportState === 'unauthorized') {
      this.phase = 'pair';
    }
  }

  @Monitor('ui.systemColorDark', 'ui.themeMode')
  onAppearanceChanged(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    syncSystemColorMode(ctx, this.ui.themeMode);
    this.syncCurrentWindowBars(ctx);
  }

  @Monitor('ui.pendingAgentSeq', 'store.appUnlocked')
  onPendingAgentArrival(): void {
    const aid = this.ui.pendingAgentId;
    if (aid.length > 0 && this.phase === 'workspace' && this.store.appUnlocked) {
      this.ui.pendingAgentId = '';
      void this.store.selectAgent(aid);
    }
  }

  @Monitor('ui.pendingSettingsSeq', 'store.appUnlocked')
  onPendingSettingsRouteArrival(): void {
    const route = this.ui.pendingSettingsRoute;
    if (route.length === 0 || !this.store.appUnlocked || this.phase === 'booting') {
      return;
    }
    this.ui.pendingSettingsRoute = '';
    if (this.phase === 'workspace') {
      RokWorkspaceController.connect().openPageOrSheet(route as ActiveSheetKind);
    } else if (this.phase === 'pair' && route === 'about') {
      this.pairAboutOpen = true;
    }
  }

  private syncCurrentWindowBars(ctx: common.UIAbilityContext): void {
    const isDark = this.ui.recomputeEffectiveDark();
    window.getLastWindow(ctx).then((win: window.Window) => {
      syncMainWindowSystemBars(isDark, win);
    }).catch(() => {
      syncMainWindowSystemBars(isDark);
    });
  }

  aboutToAppear(): void {
    void this.initApp();
  }

  onBackPress(): boolean {
    if (this.phase === 'workspace' && this.store.appUnlocked) {
      return this.store.dispatchBackPress();
    }
    return false;
  }

  private async initApp(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const connected = await this.store.bootstrap(ctx);
    syncSystemColorMode(ctx, this.ui.themeMode);
    this.syncCurrentWindowBars(ctx);
    this.phase = connected ? 'workspace' : 'pair';
    this.onPendingSettingsRouteArrival();
  }

  @Builder
  private buildPairAboutSheet() {
    AboutRokBotSheet({
      isModalSheet: true,
      onClose: () => {
        this.pairAboutOpen = false;
      }
    })
  }

  build() {
    Stack() {
      if (this.phase === 'booting') {
        Column({ space: 14 }) {
          LoadingProgress()
            .width(36)
            .height(36)
            .color(RokColor.textPrimary)
          Text(RBL($r('app.string.starting_rokbot_native_workspace')))
            .fontSize(14)
            .fontColor(RokColor.textSecondary)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.bgPrimary)
        .transition(TransitionEffect.OPACITY.animation({ curve: curves.springMotion(0.28, 0.90) }))
      } else if (!this.store.appUnlocked) {
        AppLockOverlay({
          onUnlocked: () => {
            this.store.appUnlocked = true;
          }
        })
          .transition(TransitionEffect.OPACITY.animation({ curve: curves.springMotion(0.28, 0.90) }))
      } else if (this.phase === 'pair') {
        PairingScreen({
          onPairedSuccess: () => {
            this.phase = 'workspace';
          }
        })
          .transition(TransitionEffect.OPACITY.animation({ curve: curves.springMotion(0.28, 0.90) }))
      } else {
        WorkspaceShell({
          onDisconnected: () => {
            this.phase = 'pair';
          },
          onAppearanceChanged: () => {
            RokLocaleManager.setLanguageMode(this.store.settings.language);
          }
        })
          .transition(TransitionEffect.OPACITY.animation({ curve: curves.springMotion(0.28, 0.90) }))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet(this.pairAboutOpen, this.buildPairAboutSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: true,
      title: { title: RBL($r('app.string.b1_about_and_disclaimer')) },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgPrimary,
      onDisappear: () => {
        this.pairAboutOpen = false;
      }
    })
  }
}
