import { ConnectionSpeedtestResult } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';

@ComponentV2({ freezeWhenInactive: true })
export struct ConnectionSpeedtestCard {
  @Local private running: boolean = false;
  @Local private result: ConnectionSpeedtestResult = {
    phase: 'idle',
    progressPercent: 0,
    pingMs: 0,
    jitterMs: 0,
    downloadMbps: 0,
    uploadMbps: 0,
    routeLabel: '',
    testedAtMs: 0,
    error: ''
  };

  private readonly store: RokAppStore = RokAppStore.getInstance();

  private phaseHintText(): string {
    if (this.result.phase === 'ping') {
      return RBL($r('app.string.b4_speedtest_phase_ping'));
    }
    if (this.result.phase === 'download') {
      return RBL($r('app.string.b4_speedtest_phase_download'));
    }
    if (this.result.phase === 'upload') {
      return RBL($r('app.string.b4_speedtest_phase_upload'));
    }
    return '';
  }

  private routeBadgeText(): string {
    if (this.result.routeLabel === 'public-fallback') {
      return RBL($r('app.string.b3_route_public_fallback'));
    }
    if (this.result.routeLabel === 'tailcat') {
      return RBL($r('app.string.b3_route_tailcat_direct'));
    }
    if (this.result.routeLabel === 'direct') {
      return RBL($r('app.string.b3_route_direct_url'));
    }
    return this.store.connection.tailcat
      ? RBL($r('app.string.b3_route_tailcat_direct'))
      : RBL($r('app.string.b3_route_direct_url'));
  }

  private formatMetric(val: number, unit: string, decimals: number): string {
    if (!Number.isFinite(val) || val <= 0) {
      return '--';
    }
    return val.toFixed(decimals) + ' ' + unit;
  }

  private async startSpeedtest(): Promise<void> {
    if (this.running) {
      return;
    }
    RokHarmonyEffects.hapticTap();
    this.running = true;
    try {
      const finalRes = await this.store.requireCore().runConnectionSpeedtest((live: ConnectionSpeedtestResult) => {
        this.result = live;
      });
      this.result = finalRes;
      if (finalRes.phase === 'done') {
        RokHarmonyEffects.hapticSuccess();
      }
    } catch (err) {
      this.result = {
        phase: 'error',
        progressPercent: 0,
        pingMs: this.result.pingMs,
        jitterMs: this.result.jitterMs,
        downloadMbps: this.result.downloadMbps,
        uploadMbps: this.result.uploadMbps,
        routeLabel: this.result.routeLabel,
        testedAtMs: Date.now(),
        error: (err as Error).message || 'Speedtest failed'
      };
    }
    this.running = false;
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        if (this.running) {
          Progress({
            value: this.result.progressPercent,
            total: 100,
            type: ProgressType.Ring
          })
            .width(24)
            .height(24)
            .color(RokColor.blueAccent)
            .backgroundColor(RokColor.inputBg)
            .style({ strokeWidth: 3.5, enableSmoothEffect: true })
        } else {
          RokIcon({ name: 'bolt', iconSize: 18, color: RokColor.blueAccent })
        }

        Column({ space: 2 }) {
          Text(RBL($r('app.string.b4_speedtest_card_title')))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)

          Row({ space: 6 }) {
            RokStatusBadge({
              text: this.routeBadgeText(),
              tone: 'info',
              compact: true
            })
            if (this.result.testedAtMs > 0 && !this.running) {
              Text(formatShortTime(this.result.testedAtMs))
                .fontSize(11.5)
                .fontColor(RokColor.textTertiary)
            }
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button(this.running ? RBL($r('app.string.b4_speedtest_running_btn')) : RBL($r('app.string.b4_speedtest_run_btn')))
          .height(34)
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.accentText)
          .backgroundColor(RokColor.accent)
          .borderRadius(17)
          .enabled(!this.running)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            void this.startSpeedtest();
          })
      }
      .width('100%')

      if (this.running && this.phaseHintText().length > 0) {
        Text(this.phaseHintText())
          .fontSize(12)
          .fontColor(RokColor.textSecondary)
          .width('100%')
          .transition(RokHarmonyEffects.expandRevealTransition())
      }

      if (this.result.error.length > 0 && !this.running) {
        Text(this.result.error)
          .fontSize(12)
          .fontColor(RokColor.danger)
          .width('100%')
          .transition(RokHarmonyEffects.expandRevealTransition())
      }

      Row({ space: 8 }) {
        // Ping RTT Tile
        Column({ space: 3 }) {
          Text(RBL($r('app.string.b4_speedtest_ping_label')))
            .fontSize(11)
            .fontColor(RokColor.textSecondary)
          Text(this.formatMetric(this.result.pingMs, 'ms', 0))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
          if (this.result.jitterMs > 0) {
            Text(RBL($r('app.string.b4_speedtest_jitter_fmt'), String(Math.round(this.result.jitterMs))))
              .fontSize(10.5)
              .fontColor(RokColor.textTertiary)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .padding(10)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(12)

        // Download Tile
        Column({ space: 3 }) {
          Text(RBL($r('app.string.b4_speedtest_download_label')))
            .fontSize(11)
            .fontColor(RokColor.textSecondary)
          Text(this.formatMetric(this.result.downloadMbps, 'Mbps', 1))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .padding(10)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(12)

        // Upload Tile
        Column({ space: 3 }) {
          Text(RBL($r('app.string.b4_speedtest_upload_label')))
            .fontSize(11)
            .fontColor(RokColor.textSecondary)
          Text(this.formatMetric(this.result.uploadMbps, 'Mbps', 1))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .padding(10)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(12)
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(RokColor.cardBg)
    .borderRadius(16)
    .border({ width: 0.8, color: RokColor.cardBorder })
  }
}
