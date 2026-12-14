import { webview } from '@kit.ArkWeb';
import { buildPluginWorkbenchUrl } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import {
  RokCircleIconButton,
  RokEmptyStateCard,
  RokStatusBadge
} from '../../components/common/RokSurfaceKit';

@Builder
export function PluginWorkbenchRouteBuilder(): void {
  RokRouteDestination({ routeName: 'pluginWorkbench' }) {
    PluginWorkbenchRouteView()
  }
}

@ComponentV2
struct PluginWorkbenchRouteView {
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    PluginWorkbenchSheet({
      pluginId: this.ws.activePluginId,
      sessionId: this.ws.activePluginSessionId,
      machineId: this.ws.activePluginMachineId,
      isModalDrawer: false,
      onClose: () => this.ws.popRoute()
    })
  }
}

function originOfUrl(rawUrl: string): string {
  const m = /^(https?:\/\/[^/?#]+)/i.exec(rawUrl.trim());
  return m ? m[1].toLowerCase() : '';
}

@ComponentV2({ freezeWhenInactive: true })
export struct PluginWorkbenchSheet {
  @Param pluginId: string = 'coding-agents';
  @Param sessionId: string = '';
  @Param machineId: string = '';
  @Param isModalDrawer: boolean = false;
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local loading: boolean = true;
  @Local errorMsg: string = '';
  @Local workbenchUrl: string = '';
  @Local allowedOrigin: string = '';

  private readonly store: RokAppStore = RokAppStore.getInstance();
  private readonly webController: webview.WebviewController = new webview.WebviewController();

  private get isDark(): boolean { return this.ui.effectiveDark; }

  private isZhLocale(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  aboutToAppear(): void {
    void this.loadTicketAndOpen();
  }

  @Monitor('pluginId', 'sessionId', 'machineId')
  onTargetChanged(): void {
    void this.loadTicketAndOpen();
  }

  private async loadTicketAndOpen(): Promise<void> {
    const targetPlugin = this.pluginId.trim() || 'coding-agents';
    this.loading = true;
    this.errorMsg = '';
    this.workbenchUrl = '';
    try {
      const ticket = await this.store.requireCore().issuePluginUiTicket(targetPlugin);
      if (!ticket.ok || ticket.viewerUrl.length === 0) {
        throw new Error(RBL($r('app.string.plg_workbench_error')));
      }
      this.allowedOrigin = originOfUrl(ticket.viewerUrl);
      this.workbenchUrl = buildPluginWorkbenchUrl(
        ticket.viewerUrl,
        this.sessionId,
        this.machineId,
        this.isDark,
        this.isZhLocale(),
        true
      );
    } catch (err) {
      this.errorMsg = (err as Error).message || RBL($r('app.string.plg_workbench_error'));
    } finally {
      this.loading = false;
    }
  }

  private titleText(): string {
    return this.pluginId === 'coding-agents'
      ? RBL($r('app.string.plg_coding_card_title'))
      : (this.pluginId || RBL($r('app.string.plg_workbench_title')));
  }

  build() {
    Column() {
      if (!this.isModalDrawer) {
        RokPageHeader({ title: this.titleText(), onBack: () => this.onClose() }) {
          Row({ space: 8 }) {
            RokStatusBadge({
              text: RBL($r('app.string.plg_experimental_tag')),
              tone: 'neutral',
              compact: true
            })
            RokCircleIconButton({
              iconName: 'refresh',
              buttonSize: 36,
              iconSize: 16,
              loading: this.loading,
              onTap: () => {
                void this.loadTicketAndOpen();
              }
            })
          }
        }
      } else {
        Row({ space: 8 }) {
          RokStatusBadge({
            text: RBL($r('app.string.plg_experimental_tag')),
            tone: 'neutral',
            compact: true
          })
          if (this.sessionId.length > 0) {
            Text('#' + this.sessionId.slice(0, 14))
              .fontSize(12)
              .fontColor(RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          } else {
            Blank()
          }
          RokCircleIconButton({
            iconName: 'refresh',
            buttonSize: 32,
            iconSize: 15,
            loading: this.loading,
            onTap: () => {
              void this.loadTicketAndOpen();
            }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 8 })
      }

      if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress().width(32).height(32)
          Text(RBL($r('app.string.plg_workbench_loading')))
            .fontSize(13)
            .fontColor(RokColor.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.errorMsg.length > 0 || this.workbenchUrl.length === 0) {
        Column() {
          RokEmptyStateCard({
            iconName: 'alert',
            iconColor: RokColor.danger,
            title: this.errorMsg || RBL($r('app.string.plg_workbench_error')),
            actionLabel: RBL($r('app.string.retry_2')),
            onAction: () => { void this.loadTicketAndOpen(); }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16 })
        .justifyContent(FlexAlign.Center)
      } else {
        Web({ src: this.workbenchUrl, controller: this.webController })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .mixedMode(MixedMode.Compatible)
          .darkMode(this.isDark ? WebDarkMode.On : WebDarkMode.Off)
          .backgroundColor(RokColor.bgPrimary)
          .onSslErrorEventReceive((ev) => {
            if (this.store.connection !== null && this.store.connection.allowInsecure) {
              ev.handler.handleConfirm();
            } else {
              ev.handler.handleCancel();
            }
          })
          .onLoadIntercept((event): boolean => {
            const target = event?.data?.getRequestUrl() ?? '';
            if (!target || target === 'about:blank' || target.startsWith('blob:') || target.startsWith('data:')) {
              return false;
            }
            const nextOrigin = originOfUrl(target);
            if (this.allowedOrigin.length > 0 && nextOrigin === this.allowedOrigin) {
              return false;
            }
            return true;
          })
          .width('100%')
          .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
