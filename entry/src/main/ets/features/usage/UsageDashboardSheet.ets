import { SubHeaderV2, SubHeaderV2Title, curves } from '@kit.ArkUI';
import { UsageBreakdownRow, UsageDailyPoint, UsageDashboardData } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import {
  formatThroughputTps,
  formatTtftDuration
} from '../../state/RokAccountAndPermissionStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatCompactTokens, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokBotAvatar } from '../../components/common/RokBotComponents';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokCircleIconButton, RokEmptyStateCard } from '../../components/common/RokSurfaceKit';

@Builder
export function UsageDashboardRouteBuilder(): void {
  RokRouteDestination({ routeName: 'usage' }) {
    UsageDashboardSheet({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct UsageDashboardSheet {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local period: string = 'today';
  @Local usageScope: string = 'self'; // 'self' | 'all'
  @Local loading: boolean = true;
  @Local loadError: string = '';
  @Local selectedBarIndex: number = -1;
  @Local data: UsageDashboardData = {
    period: 'today',
    totalRequests: 0,
    totalInputTokens: 0,
    totalOutputTokens: 0,
    totalCostUsd: 0,
    dailySeries: [],
    byModel: [],
    byAgent: []
  };

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadUsage('today');
  }


  private periodSegments(): Array<RokSegmentItem> {
    return [
      { id: 'today', label: RBL($r('app.string.today_period')) },
      { id: '7d', label: RBL($r('app.string.n_7_days_2')) },
      { id: '30d', label: RBL($r('app.string.n_30_days')) },
      { id: 'all', label: RBL($r('app.string.all_time')) }
    ];
  }

  private formatSeriesLabel(raw: string, forPopup: boolean): string {
    const hourMatch = /^\d{4}-\d{2}-\d{2}T(\d{2})/i.exec(raw);
    if (hourMatch !== null) {
      return hourMatch[1] + ':00';
    }
    if (!forPopup) {
      const dayMatch = /^\d{4}-(\d{2}-\d{2})$/.exec(raw);
      if (dayMatch !== null) {
        return dayMatch[1];
      }
    }
    return raw;
  }

  @Computed
  get maxDailyTokens(): number {
    let maxVal = 1;
    for (let i = 0; i < this.data.dailySeries.length; i++) {
      if (this.data.dailySeries[i].totalTokens > maxVal) {
        maxVal = this.data.dailySeries[i].totalTokens;
      }
    }
    return maxVal;
  }

  private scopeSegments(): Array<RokSegmentItem> {
    return [
      { id: 'self', label: RBL($r('app.string.mt_usage_scope_self')) },
      { id: 'all', label: RBL($r('app.string.mt_usage_scope_all')) }
    ];
  }

  private async reloadUsage(nextPeriod: string, nextScope: string = this.usageScope): Promise<void> {
    this.period = nextPeriod;
    this.usageScope = nextScope;
    this.selectedBarIndex = -1;
    this.loading = true;
    this.loadError = '';
    try {
      this.data = await this.store.requireCore().getUsageDashboard(nextPeriod, nextScope);
      if (this.data.scope === 'all' || this.data.scope === 'self') {
        this.usageScope = this.data.scope;
      }
    } catch (err) {
      this.loadError = (err as Error).message || RBL($r('app.string.could_not_load_usage_statistics'));
    } finally {
      this.loading = false;
    }
  }

  private shouldShowAxisLabel(idx: number, total: number): boolean {
    if (total <= 9) {
      return true;
    }
    const step = Math.max(1, Math.ceil(total / 6));
    return idx % step === 0 || idx === total - 1;
  }

  @Builder
  private buildBarPopup(pt: UsageDailyPoint) {
    Column({ space: 3 }) {
      Text(this.formatSeriesLabel(pt.dateLabel, true))
        .fontSize(11.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.textPrimary)
      Text(formatCompactTokens(pt.totalTokens) + ' tokens | ' + String(pt.requests) + RBL($r('app.string.reqs')))
        .fontSize(11.5)
        .fontColor(RokColor.textSecondary)
      if ((pt.outputTokensPerSec ?? 0) > 0) {
        Text(formatThroughputTps(pt.outputTokensPerSec ?? 0))
          .fontSize(11)
          .fontColor(RokColor.blueAccent)
      }
    }
    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
  }

  build() {
    Column({ space: 12 }) {
      RokPageHeader({ title: RBL($r('app.string.usage_dashboard')), onBack: () => this.onClose() }) {
        RokCircleIconButton({
          iconName: 'refresh',
          buttonSize: 36,
          iconSize: 16,
          loading: this.loading,
          onTap: () => {
            void this.reloadUsage(this.period);
          }
        })
      }

      Row() {
        RokSegmentControl({
          items: this.periodSegments(),
          selectedId: this.period,
          onChange: (id: string) => {
            void this.reloadUsage(id, this.usageScope);
          }
        })
      }
      .width('100%')
      .padding({ left: 20, right: 20 })

      if (this.data.canViewAllUsers === true) {
        Row() {
          RokSegmentControl({
            items: this.scopeSegments(),
            selectedId: this.usageScope,
            onChange: (id: string) => {
              void this.reloadUsage(this.period, id);
            }
          })
        }
        .width('100%')
        .padding({ left: 20, right: 20 })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 14 }) {
            // Summary KPI Row with native NumericTextTransition flip animation
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text(RBL($r('app.string.requests')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
                Text(String(this.data.totalRequests))
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .padding(14)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(16)
              .border({ width: 1, color: RokColor.cardBorder })

              Column({ space: 4 }) {
                Text(RBL($r('app.string.in_out_tokens')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
                Text(
                  formatCompactTokens(this.data.totalInputTokens) + ' / ' +
                  formatCompactTokens(this.data.totalOutputTokens)
                )
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .padding(14)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(16)
              .border({ width: 1, color: RokColor.cardBorder })
            }
            .width('100%')

            // Upstream 1.7.x Latency & Throughput Row: Avg TTFT + Decode-Only tok/s
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text(RBL($r('app.string.b3_usage_ttft_label')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
                Text(formatTtftDuration(this.data.avgTtftMs ?? 0))
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
                if ((this.data.p50TtftMs ?? 0) > 0) {
                  Text(RBL($r('app.string.b3_usage_p50_fmt'), formatTtftDuration(this.data.p50TtftMs ?? 0)))
                    .fontSize(11)
                    .fontColor(RokColor.textTertiary)
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .padding(14)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(16)
              .border({ width: 1, color: RokColor.cardBorder })

              Column({ space: 4 }) {
                Text(RBL($r('app.string.b3_usage_tps_label')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
                Text(formatThroughputTps(this.data.outputTokensPerSec ?? 0))
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
                Text(RBL($r('app.string.b3_usage_decode_only_hint')))
                  .fontSize(11)
                  .fontColor(RokColor.textTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .padding(14)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(16)
              .border({ width: 1, color: RokColor.cardBorder })
            }
            .width('100%')

            // Declarative Spring-Animated Interactive Bar Chart (replaces Canvas + setTimeout)
            Column({ space: 8 }) {
              Row() {
                Text(
                  this.period === 'today'
                    ? RBL($r('app.string.hourly_token_trend'))
                    : RBL($r('app.string.daily_token_trend'))
                )
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textSecondary)
                  .layoutWeight(1)
                Text(RBL($r('app.string.tap_bar_for_details')))
                  .fontSize(11)
                  .fontColor(RokColor.textTertiary)
              }
              .width('100%')

              if (this.loadError.length > 0) {
                RokEmptyStateCard({
                  iconName: 'alert',
                  iconColor: RokColor.danger,
                  title: this.loadError,
                  actionLabel: RBL($r('app.string.retry_2')),
                  onAction: () => { void this.reloadUsage(this.period); }
                })
              } else if (this.data.dailySeries.length === 0) {
                RokEmptyStateCard({
                  iconName: 'chart',
                  iconColor: RokColor.textTertiary,
                  title: RBL($r('app.string.no_usage_activity_in_this_range'))
                })
              } else {
                Column({ space: 6 }) {
                  Row({ space: 4 }) {
                    Repeat<UsageDailyPoint>(this.data.dailySeries)
                      .each((ri: RepeatItem<UsageDailyPoint>) => {
                        Column() {
                          Blank()
                          Row()
                            .width('72%')
                            .constraintSize({ minWidth: 5, maxWidth: 24 })
                            .height(Math.max(4, Math.round((ri.item.totalTokens / this.maxDailyTokens) * 118)))
                            .borderRadius({ topLeft: 6, topRight: 6, bottomLeft: 2, bottomRight: 2 })
                            .backgroundColor(
                              this.selectedBarIndex === ri.index
                                ? RokColor.chartBarActive
                                : RokColor.chartBar
                            )
                            .animation({ curve: curves.springMotion(0.34, 0.84) })
                        }
                        .layoutWeight(1)
                        .height(124)
                        .justifyContent(FlexAlign.End)
                        .alignItems(HorizontalAlign.Center)
                        .bindPopup(this.selectedBarIndex === ri.index, {
                          builder: this.buildBarPopup(ri.item),
                          placement: Placement.Top,
                          enableArrow: true,
                          popupColor: RokColor.bgElevated,
                          backgroundBlurStyle: BlurStyle.COMPONENT_REGULAR,
                          onStateChange: (ev) => {
                            if (!ev.isVisible && this.selectedBarIndex === ri.index) {
                              this.selectedBarIndex = -1;
                            }
                          }
                        })
                        .onClick(() => {
                          this.selectedBarIndex = this.selectedBarIndex === ri.index ? -1 : ri.index;
                        })
                      })
                      .key((pt: UsageDailyPoint, idx: number) => this.period + '_' + pt.dateLabel + '_' + String(idx))
                  }
                  .width('100%')
                  .height(124)
                  .border({ width: { bottom: 1 }, color: RokColor.cardBorder })

                  Row() {
                    Repeat<UsageDailyPoint>(this.data.dailySeries)
                      .each((ri: RepeatItem<UsageDailyPoint>) => {
                        Text(this.shouldShowAxisLabel(ri.index, this.data.dailySeries.length) ? this.formatSeriesLabel(ri.item.dateLabel, false) : '')
                          .layoutWeight(1)
                          .fontSize(9.5)
                          .maxLines(1)
                          .textAlign(TextAlign.Center)
                          .fontColor(RokColor.textTertiary)
                      })
                      .key((pt: UsageDailyPoint, idx: number) => 'lbl_' + pt.dateLabel + '_' + String(idx))
                  }
                  .width('100%')
                }
                .width('100%')
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 1, color: RokColor.cardBorder })

            // Breakdown by Model
            if (this.data.byModel.length > 0) {
              Column({ space: 8 }) {
                SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.by_model')) }) })

                Repeat<UsageBreakdownRow>(this.data.byModel)
                  .each((ri: RepeatItem<UsageBreakdownRow>) => {
                    Column() {
                      Row({ space: 10 }) {
                        Text(ri.item.label)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(RokColor.textPrimary)
                          .layoutWeight(1)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(
                          formatCompactTokens(ri.item.totalTokens) + ' · ' +
                          String(ri.item.requests) + RBL($r('app.string.req')) +
                          ((ri.item.outputTokensPerSec ?? 0) > 0 ? (' · ' + formatThroughputTps(ri.item.outputTokensPerSec ?? 0)) : '')
                        )
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                      }
                      .width('100%')
                      .padding({ top: 7, bottom: 7 })
                      if (ri.index < this.data.byModel.length - 1) {
                        Divider().color(RokColor.divider).strokeWidth(0.5)
                      }
                    }
                    .width('100%')
                  })
                  .key((row: UsageBreakdownRow) => 'm_' + row.key)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 1, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())
            }

            // Breakdown by Bot (with real RokBotAvatar instead of text-only rows)
            if (this.data.byAgent.length > 0) {
              Column({ space: 8 }) {
                SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.by_bot')) }) })

                Repeat<UsageBreakdownRow>(this.data.byAgent)
                  .each((ri: RepeatItem<UsageBreakdownRow>) => {
                    Column() {
                      Row({ space: 10 }) {
                        RokBotAvatar({
                          agentId: ri.item.key,
                          fallbackName: ri.item.label,
                          avatarSize: 28,
                          animate: false,
                          hideStatusBadge: true
                        })
                        Text(ri.item.label)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(RokColor.textPrimary)
                          .layoutWeight(1)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(
                          formatCompactTokens(ri.item.totalTokens) + ' · ' +
                          String(ri.item.requests) + RBL($r('app.string.req')) +
                          ((ri.item.outputTokensPerSec ?? 0) > 0 ? (' · ' + formatThroughputTps(ri.item.outputTokensPerSec ?? 0)) : '')
                        )
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                      .padding({ top: 7, bottom: 7 })
                      if (ri.index < this.data.byAgent.length - 1) {
                        Divider().color(RokColor.divider).strokeWidth(0.5).margin({ left: 38 })
                      }
                    }
                    .width('100%')
                  })
                  .key((row: UsageBreakdownRow) => 'a_' + row.key)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 1, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())
            }

            // Breakdown by User (Admin multi-user all-users scope)
            if (this.usageScope === 'all' && (this.data.byUser ?? []).length > 0) {
              Column({ space: 8 }) {
                SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.mt_by_user')) }) })

                Repeat<UsageBreakdownRow>(this.data.byUser ?? [])
                  .each((ri: RepeatItem<UsageBreakdownRow>) => {
                    Column() {
                      Row({ space: 10 }) {
                        Text(ri.item.label)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(RokColor.textPrimary)
                          .layoutWeight(1)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(
                          formatCompactTokens(ri.item.totalTokens) + ' · ' +
                          String(ri.item.requests) + RBL($r('app.string.req'))
                        )
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                      }
                      .width('100%')
                      .padding({ top: 7, bottom: 7 })
                      if (ri.index < (this.data.byUser ?? []).length - 1) {
                        Divider().color(RokColor.divider).strokeWidth(0.5)
                      }
                    }
                    .width('100%')
                  })
                  .key((row: UsageBreakdownRow) => 'u_' + row.key)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 1, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: Math.max(28, this.avoidBottomVp + 16) })
        }
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring)
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
