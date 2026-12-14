import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { DiagnosticEventItem, TailcatTunnelStatus } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokCircleIconButton, RokEmptyStateCard, RokStatusBadge } from '../../components/common/RokSurfaceKit';
import { ConnectionSpeedtestCard } from './ConnectionSpeedtestCard';

@Builder
export function DiagnosticsRouteBuilder(): void {
  RokRouteDestination({ routeName: 'diagnostics' }) {
    DiagnosticsSheet({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct DiagnosticsSheet {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local tunnel: TailcatTunnelStatus = {
    state: 'direct',
    healthy: true,
    listen: '',
    peer: '',
    error: ''
  };
  @Local events: Array<DiagnosticEventItem> = [];
  @Local refreshing: boolean = false;
  @Local copied: boolean = false;

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadDiagnostics();
  }


  private async reloadDiagnostics(): Promise<void> {
    this.refreshing = true;
    try {
      const core = this.store.requireCore();
      this.tunnel = core.getTailcatStatus();
      this.events = await core.listDiagnostics();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.could_not_load_diagnostics')),
        true
      );
    } finally {
      this.refreshing = false;
    }
  }

  private async copyJsonReport(): Promise<void> {
    try {
      const jsonText = await this.store.requireCore().exportDiagnosticsJson();
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, jsonText);
      await pasteboard.getSystemPasteboard().setData(data);
      this.copied = true;
      setTimeout(() => { this.copied = false; }, 1500);
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.failed_to_copy_diagnostics_json')),
        true
      );
    }
  }

  build() {
    Column({ space: 12 }) {
      RokPageHeader({ title: RBL($r('app.string.diagnostics')), onBack: () => this.onClose() }) {
        RokCircleIconButton({
          iconName: 'refresh',
          buttonSize: 34,
          iconSize: 15,
          loading: this.refreshing,
          onTap: () => {
            void this.reloadDiagnostics();
          }
        })
        Button(this.copied ? RBL($r('app.string.copied')) : RBL($r('app.string.copy_json')))
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.accentText)
          .backgroundColor(RokColor.accent)
          .borderRadius(17)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => { void this.copyJsonReport(); })
      }

      Column({ space: 12 }) {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text(RBL($r('app.string.transport')) + this.tunnel.state)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
              .layoutWeight(1)
            RokStatusBadge({
              text: this.tunnel.healthy ? 'Healthy' : 'Degraded',
              iconName: this.tunnel.healthy ? 'checkCircle' : 'alertCircle',
              tone: this.tunnel.healthy ? 'success' : 'warning',
              compact: true
            })
          }
          .width('100%')

          if (this.tunnel.listen.length > 0) {
            Text('Local Listener: ' + this.tunnel.listen)
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(RokColor.textSecondary)
          }
          if (this.tunnel.error.length > 0) {
            Text('Error: ' + this.tunnel.error)
              .fontSize(12)
              .fontColor(RokColor.danger)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(14)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(16)
        .border({ width: 0.8, color: RokColor.cardBorder })

        ConnectionSpeedtestCard()

        SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.diagnostics')) }) })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      if (this.events.length === 0) {
        Column() {
          RokEmptyStateCard({
            iconName: 'terminal',
            iconColor: RokColor.textTertiary,
            title: RBL($r('app.string.diagnostics')),
            subtitle: this.tunnel.healthy ? this.tunnel.state : this.tunnel.error
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .layoutWeight(1)
      } else {
        List({ space: 6 }) {
          Repeat<DiagnosticEventItem>(this.events)
            .each((ri: RepeatItem<DiagnosticEventItem>) => {
              ListItem() {
                Column({ space: 3 }) {
                  Row() {
                    Text(ri.item.category + '.' + ri.item.name)
                      .fontSize(12)
                      .fontFamily('monospace')
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textPrimary)
                      .layoutWeight(1)
                    Text(formatShortTime(ri.item.timestampMs))
                      .fontSize(11)
                      .fontColor(RokColor.textTertiary)
                  }
                  .width('100%')
                  if (ri.item.detail.length > 0) {
                    Text(ri.item.detail)
                      .fontSize(11)
                      .fontFamily('monospace')
                      .fontColor(RokColor.textSecondary)
                      .maxLines(3)
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(10)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(12)
                .border({ width: 0.6, color: RokColor.cardBorder })
              }
            })
            .key((ev: DiagnosticEventItem, idx: number) => String(ev.timestampMs) + '_' + String(idx))
            .virtualScroll({
              totalCount: this.events.length,
              reusable: true,
              memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
            })
        }
        .cachedCount(10)
        .width('100%')
        .layoutWeight(1)
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
        .padding({ left: 16, right: 16, bottom: Math.max(24, this.avoidBottomVp + 14) })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
