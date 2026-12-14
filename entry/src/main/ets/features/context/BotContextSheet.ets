import { curves } from '@kit.ArkUI';
import { BotContextSnapshot, ContextWindowItem } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatCompactTokens, formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import {
  RokCircleIconButton,
  RokEmptyStateCard,
  RokStatusBadge
} from '../../components/common/RokSurfaceKit';
import {
  contextBudgetDetail,
  contextHealthLabel,
  contextHealthTone,
  contextIdleDetail,
  contextSourceLabel,
  contextThresholdDetail,
  CTX_COLOR_CHAT,
  CTX_COLOR_RESULTS,
  CTX_COLOR_SYSTEM,
  CTX_COLOR_TOOLS
} from './ContextFormatHelper';

@Builder
export function BotContextRouteBuilder(): void {
  RokRouteDestination({ routeName: 'context' }) {
    BotContextRouteView()
  }
}

@ComponentV2
struct BotContextRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    BotContextSheet({
      agentId: this.store.activeAgentId,
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct BotContextSheet {
  @Param agentId: string = '';
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local loading: boolean = true;
  @Local compacting: boolean = false;
  @Local loadError: string = '';
  @Local category: string = 'all';
  @Local expandedItemId: string = '';
  @Local snapshot: BotContextSnapshot | null = null;

  private readonly store: RokAppStore = RokAppStore.getInstance();

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  aboutToAppear(): void {
    void this.reloadSnapshot('all');
  }

  @Monitor('agentId')
  onAgentChanged(): void {
    void this.reloadSnapshot(this.category);
  }

  private categorySegments(): Array<RokSegmentItem> {
    return [
      { id: 'all', label: RBL($r('app.string.ctx_cat_all')) },
      { id: 'system', label: RBL($r('app.string.ctx_cat_system')) },
      { id: 'tools', label: RBL($r('app.string.ctx_cat_tools')) },
      { id: 'tool_results', label: RBL($r('app.string.ctx_cat_results')) },
      { id: 'conversation', label: RBL($r('app.string.ctx_cat_chat')) }
    ];
  }

  private async reloadSnapshot(cat: string): Promise<void> {
    if (this.agentId.length === 0) {
      this.loading = false;
      return;
    }
    this.category = cat;
    this.loading = true;
    this.loadError = '';
    try {
      this.snapshot = await this.store.requireCore().getBotContextSnapshot(this.agentId, true, cat);
    } catch (err) {
      this.loadError = (err as Error).message || RBL($r('app.string.ctx_load_failed'));
    } finally {
      this.loading = false;
    }
  }

  private barWeight(tokens: number): number {
    if (tokens <= 0) return 0;
    return Math.max(1, Math.round(tokens));
  }

  private promptForceCompact(): void {
    if (this.compacting || this.agentId.length === 0) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.ctx_compact_confirm_title')),
      message: RBL($r('app.string.ctx_compact_confirm_msg')),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.ctx_force_compact_btn')),
        fontColor: RokColor.warning,
        action: () => {
          void this.executeForceCompact();
        }
      }
    });
  }

  private async executeForceCompact(): Promise<void> {
    if (this.compacting || this.agentId.length === 0) {
      return;
    }
    this.compacting = true;
    try {
      const res = await this.store.requireCore().forceCompactBotContext(this.agentId, true);
      if (res.snapshot !== undefined) {
        this.snapshot = res.snapshot;
      } else {
        await this.reloadSnapshot(this.category);
      }
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        res.message.length > 0 ? res.message : RBL($r('app.string.ctx_compact_done_toast'))
      );
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.ctx_compact_failed_toast')),
        true
      );
    } finally {
      this.compacting = false;
    }
  }

  @Builder
  private buildPolicyRow(label: string, value: string) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(13)
        .fontColor(RokColor.textSecondary)
      Text(value)
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(RokColor.textPrimary)
        .fontFeature('"tnum" 1')
        .textAlign(TextAlign.End)
        .wordBreak(WordBreak.BREAK_WORD)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  private buildKpiTile(label: string, value: string, sub: string) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(12)
        .fontColor(RokColor.textSecondary)
      Text(value)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.textPrimary)
        .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
      if (sub.length > 0) {
        Text(sub)
          .fontSize(11)
          .fontColor(RokColor.textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding(13)
    .backgroundColor(RokColor.cardBg)
    .borderRadius(16)
    .border({ width: 0.8, color: RokColor.cardBorder })
  }

  @Builder
  private buildLegendDot(color: ResourceColor, label: string, tokens: number) {
    Row({ space: 5 }) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(4)
        .backgroundColor(color)
      Text(label + ' ' + formatCompactTokens(tokens))
        .fontSize(11.5)
        .fontColor(RokColor.textSecondary)
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private buildContextBody(snap: BotContextSnapshot) {
    Scroll() {
      Column({ space: 14 }) {
        // Overview & Segmented Usage Bar
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(snap.model || this.store.findAgentName(this.agentId) || 'RokBot')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (snap.providerName.length > 0 || contextSourceLabel(snap).length > 0) {
                Text([snap.providerName, snap.apiFormat, contextSourceLabel(snap)]
                  .filter((p: string): boolean => p.length > 0).join(' · '))
                  .fontSize(11.5)
                  .fontColor(RokColor.textTertiary)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            RokStatusBadge({
              text: contextHealthLabel(snap.health),
              tone: contextHealthTone(snap.health),
              pulse: snap.isRunning || snap.compaction.compacting,
              compact: true
            })
          }
          .width('100%')

          // Animated Segmented Progress Bar
          Row({ space: 2 }) {
            if (snap.breakdown.systemTokens > 0) {
              Row()
                .layoutWeight(this.barWeight(snap.breakdown.systemTokens))
                .height(10)
                .borderRadius(5)
                .backgroundColor('#6366F1')
                .animation({ curve: curves.springMotion(0.32, 0.84) })
            }
            if (snap.breakdown.toolsTokens > 0) {
              Row()
                .layoutWeight(this.barWeight(snap.breakdown.toolsTokens))
                .height(10)
                .borderRadius(5)
                .backgroundColor('#F59E0B')
                .animation({ curve: curves.springMotion(0.32, 0.84) })
            }
            if (snap.breakdown.toolResultsTokens > 0) {
              Row()
                .layoutWeight(this.barWeight(snap.breakdown.toolResultsTokens))
                .height(10)
                .borderRadius(5)
                .backgroundColor('#10B981')
                .animation({ curve: curves.springMotion(0.32, 0.84) })
            }
            if (snap.breakdown.conversationTokens > 0) {
              Row()
                .layoutWeight(this.barWeight(snap.breakdown.conversationTokens))
                .height(10)
                .borderRadius(5)
                .backgroundColor(RokColor.blueAccent)
                .animation({ curve: curves.springMotion(0.32, 0.84) })
            }
            if (snap.remainingTokens > 0) {
              Row()
                .layoutWeight(this.barWeight(snap.remainingTokens))
                .height(10)
                .borderRadius(5)
                .backgroundColor(RokColor.inputBg)
                .animation({ curve: curves.springMotion(0.32, 0.84) })
            }
          }
          .width('100%')
          .height(10)
          .borderRadius(5)
          .backgroundColor(RokColor.inputBg)
          .clip(true)

          Row() {
            Text(formatCompactTokens(snap.usedTokens) + ' / ' + formatCompactTokens(snap.contextWindowTokens))
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.textPrimary)
              .layoutWeight(1)
            Text(snap.usagePercent.toFixed(1) + '%')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(snap.health === 'over_threshold' ? RokColor.danger : RokColor.blueAccent)
              .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
          }
          .width('100%')

          Row({ space: 12 }) {
            this.buildLegendDot(CTX_COLOR_SYSTEM, RBL($r('app.string.ctx_cat_system')), snap.breakdown.systemTokens)
            this.buildLegendDot(CTX_COLOR_TOOLS, RBL($r('app.string.ctx_cat_tools')), snap.breakdown.toolsTokens)
          }
          .width('100%')

          Row({ space: 12 }) {
            this.buildLegendDot(CTX_COLOR_RESULTS, RBL($r('app.string.ctx_cat_results')), snap.breakdown.toolResultsTokens)
            this.buildLegendDot(CTX_COLOR_CHAT, RBL($r('app.string.ctx_cat_chat')), snap.breakdown.conversationTokens)
          }
          .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(16)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(18)
        .border({ width: 0.8, color: RokColor.cardBorder })

        // KPI Row 1 & 2
        Row({ space: 10 }) {
          this.buildKpiTile(
            RBL($r('app.string.ctx_used_label')),
            formatCompactTokens(snap.usedTokens),
            snap.usagePercent.toFixed(1) + '%'
          )
          this.buildKpiTile(
            RBL($r('app.string.ctx_remaining_label')),
            formatCompactTokens(snap.remainingTokens),
            snap.estimatedRemainingRequests >= 0
              ? RBL($r('app.string.ctx_est_turns_fmt'), String(snap.estimatedRemainingRequests))
              : ''
          )
        }
        .width('100%')

        Row({ space: 10 }) {
          this.buildKpiTile(
            RBL($r('app.string.ctx_cache_hit_label')),
            snap.promptCache.supported ? (snap.promptCache.hitRatePercent.toFixed(1) + '%') : '--',
            snap.promptCache.supported
              ? ('Read ' + formatCompactTokens(snap.promptCache.cacheReadTokens))
              : ''
          )
          this.buildKpiTile(
            RBL($r('app.string.ctx_threshold_label')),
            snap.compaction.thresholdTokens > 0 ? formatCompactTokens(snap.compaction.thresholdTokens) : '--',
            snap.compaction.thresholdPercentOfWindow > 0
              ? (snap.compaction.thresholdPercentOfWindow.toFixed(1) + '%')
              : ''
          )
        }
        .width('100%')

        // Compaction Policy & Action Card
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Text(RBL($r('app.string.ctx_compaction_section')))
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
              .layoutWeight(1)
            RokStatusBadge({
              text: snap.compaction.enabled ? RBL($r('app.string.ctx_auto_on')) : RBL($r('app.string.ctx_auto_off')),
              tone: snap.compaction.enabled ? 'success' : 'neutral',
              compact: true
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          this.buildPolicyRow(RBL($r('app.string.ctx_threshold_label')), contextThresholdDetail(snap))
          this.buildPolicyRow(RBL($r('app.string.ctx_trigger_rule_label')), contextIdleDetail(snap))
          if (snap.compaction.inputBudget > 0 || snap.contextWindowTokens > 0) {
            this.buildPolicyRow(RBL($r('app.string.ctx_input_budget_label')), contextBudgetDetail(snap))
          }
          this.buildPolicyRow(
            RBL($r('app.string.ctx_last_compacted_label')),
            snap.compaction.lastCompactedAtMs > 0
              ? (formatShortTime(snap.compaction.lastCompactedAtMs) +
                (snap.compaction.lastCompactedBeforeTokens > 0
                  ? (' · ' + formatCompactTokens(snap.compaction.lastCompactedBeforeTokens))
                  : ''))
              : RBL($r('app.string.ctx_never_compacted'))
          )

          Button({ type: ButtonType.Capsule, stateEffect: true }) {
            Row({ space: 6 }) {
              if (this.compacting) {
                LoadingProgress().width(15).height(15).color(RokColor.accentText)
              } else {
                RokIcon({ name: 'layers', iconSize: 15, color: RokColor.accentText })
              }
              Text(this.compacting
                ? RBL($r('app.string.ctx_compacting_btn'))
                : RBL($r('app.string.ctx_force_compact_btn')))
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.accentText)
            }
          }
          .width('100%')
          .height(42)
          .backgroundColor(snap.health === 'over_threshold' ? RokColor.warning : RokColor.accent)
          .enabled(!this.compacting)
          .clickEffect(RokHarmonyEffects.tactileFirm())
          .onClick(() => this.promptForceCompact())
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(16)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(18)
        .border({ width: 0.8, color: RokColor.cardBorder })

        // Category Filter + Expandable Context Items
        RokSegmentControl({
          items: this.categorySegments(),
          selectedId: this.category,
          onChange: (nextCat: string) => {
            this.expandedItemId = '';
            void this.reloadSnapshot(nextCat);
          }
        })

        if (snap.items.length === 0) {
          RokEmptyStateCard({
            iconName: 'layers',
            iconColor: RokColor.textTertiary,
            title: RBL($r('app.string.ctx_items_empty'))
          })
        } else {
          Column({ space: 8 }) {
            Repeat<ContextWindowItem>(snap.items)
              .each((ri: RepeatItem<ContextWindowItem>) => {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(ri.item.title || ri.item.category)
                        .fontSize(13.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(RokColor.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (ri.item.subtitle.length > 0) {
                        Text(ri.item.subtitle)
                          .fontSize(11.5)
                          .fontColor(RokColor.textTertiary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Text(formatCompactTokens(ri.item.tokens))
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.blueAccent)
                    RokIcon({
                      name: this.expandedItemId === ri.item.id ? 'chevronDown' : 'chevronRight',
                      iconSize: 13,
                      color: RokColor.textTertiary
                    })
                  }
                  .width('100%')

                  if (this.expandedItemId === ri.item.id) {
                    Text(ri.item.content || ri.item.preview)
                      .fontSize(12)
                      .lineHeight(17)
                      .fontColor(RokColor.textSecondary)
                      .width('100%')
                      .padding(10)
                      .backgroundColor(RokColor.inputBg)
                      .borderRadius(10)
                      .transition(RokHarmonyEffects.expandRevealTransition())
                  } else if (ri.item.preview.length > 0) {
                    Text(ri.item.preview)
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(13)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(14)
                .border({ width: 0.6, color: RokColor.cardBorder })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  this.expandedItemId = this.expandedItemId === ri.item.id ? '' : ri.item.id;
                })
              })
              .key((item: ContextWindowItem, idx: number) =>
                item.id + '_' + String(idx) + '_' + (this.expandedItemId === item.id ? '1' : '0'))
          }
          .width('100%')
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

  build() {
    Column({ space: 10 }) {
      RokPageHeader({ title: RBL($r('app.string.ctx_window_title')), onBack: () => this.onClose() }) {
        RokCircleIconButton({
          iconName: 'refresh',
          buttonSize: 36,
          iconSize: 16,
          loading: this.loading,
          onTap: () => {
            void this.reloadSnapshot(this.category);
          }
        })
      }

      if (this.loading && this.snapshot === null) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.loadError.length > 0 && this.snapshot === null) {
        Column() {
          RokEmptyStateCard({
            iconName: 'alert',
            iconColor: RokColor.danger,
            title: this.loadError,
            actionLabel: RBL($r('app.string.retry_2')),
            onAction: () => { void this.reloadSnapshot(this.category); }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      } else if (this.snapshot !== null) {
        this.buildContextBody(this.snapshot)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
