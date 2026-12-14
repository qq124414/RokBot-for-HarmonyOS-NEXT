import { curves, LengthMetrics } from '@kit.ArkUI';
import { BotContextSnapshot } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatCompactTokens, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';
import {
  contextHealthLabel,
  contextHealthTone,
  CTX_COLOR_CHAT,
  CTX_COLOR_RESULTS,
  CTX_COLOR_SYSTEM,
  CTX_COLOR_TOOLS
} from './ContextFormatHelper';

@ComponentV2({ freezeWhenInactive: true })
export struct ContextRingPill {
  @Param agentId: string = '';
  @Param agentRunning: boolean = false;
  @Param entryCount: number = 0;
  @Event onOpenFullContext: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private snapshot: BotContextSnapshot | null = null;
  @Local private supported: boolean = true;
  @Local private popoverOpen: boolean = false;
  @Local private barRevealed: boolean = false;
  @Local private refreshSpinDeg: number = 0;
  @Local private refreshing: boolean = false;
  @Local private compacting: boolean = false;

  private readonly store: RokAppStore = RokAppStore.getInstance();
  private prevRunning: boolean = false;
  private prevEntryCount: number = 0;
  private refreshTimer: number = -1;
  private barRevealTimer: number = -1;
  private fetchSeq: number = 0;

  private get isDark(): boolean { return this.ui.effectiveDark; }

  aboutToAppear(): void {
    this.prevRunning = this.agentRunning;
    this.prevEntryCount = this.entryCount;
    void this.fetchSnapshot(false);
  }

  aboutToDisappear(): void {
    this.clearRefreshTimer();
    this.clearBarRevealTimer();
    this.popoverOpen = false;
    this.barRevealed = false;
    this.fetchSeq += 1;
  }

  @Monitor('agentId')
  onAgentChanged(): void {
    this.clearRefreshTimer();
    this.clearBarRevealTimer();
    this.popoverOpen = false;
    this.barRevealed = false;
    this.snapshot = null;
    this.supported = true;
    this.prevRunning = this.agentRunning;
    this.prevEntryCount = this.entryCount;
    void this.fetchSnapshot(false);
  }

  @Monitor('agentRunning')
  onRunningChanged(): void {
    const finishedTurn = this.prevRunning && !this.agentRunning;
    this.prevRunning = this.agentRunning;
    if (finishedTurn) {
      this.scheduleRefresh(450);
    }
  }

  @Monitor('entryCount')
  onEntryCountChanged(): void {
    const changed = this.entryCount !== this.prevEntryCount;
    this.prevEntryCount = this.entryCount;
    if (changed && !this.agentRunning) {
      this.scheduleRefresh(650);
    }
  }

  private clearRefreshTimer(): void {
    if (this.refreshTimer !== -1) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
  }

  private clearBarRevealTimer(): void {
    if (this.barRevealTimer !== -1) {
      clearTimeout(this.barRevealTimer);
      this.barRevealTimer = -1;
    }
  }

  private triggerBarReveal(): void {
    this.clearBarRevealTimer();
    this.barRevealed = false;
    this.barRevealTimer = setTimeout(() => {
      this.barRevealTimer = -1;
      if (this.popoverOpen) {
        this.barRevealed = true;
      }
    }, 36);
  }

  private scheduleRefresh(delayMs: number): void {
    this.clearRefreshTimer();
    this.refreshTimer = setTimeout(() => {
      this.refreshTimer = -1;
      void this.fetchSnapshot(false);
    }, delayMs);
  }

  private async fetchSnapshot(showSpinner: boolean): Promise<void> {
    const aid = this.agentId.trim();
    if (aid.length === 0) return;
    const seq = ++this.fetchSeq;
    if (showSpinner) this.refreshing = true;
    try {
      const snap = await this.store.requireCore().getBotContextSnapshot(aid, false, 'all');
      if (seq !== this.fetchSeq || aid !== this.agentId.trim()) return;
      this.snapshot = snap;
      this.supported = true;
    } catch {
      if (seq !== this.fetchSeq) return;
      if (this.snapshot === null) {
        this.supported = false;
      }
    } finally {
      if (seq === this.fetchSeq && showSpinner) {
        this.refreshing = false;
      }
    }
  }

  private usagePct(): number {
    if (this.snapshot === null) return 0;
    return Math.max(0, Math.min(100, this.snapshot.usagePercent));
  }

  private formattedPercent(): string {
    if (this.snapshot === null) return '--%';
    const pct = this.usagePct();
    return pct >= 99.95 ? '100%' : pct.toFixed(1) + '%';
  }

  private ringColor(): ResourceColor {
    if (this.snapshot === null) return RokColor.textTertiary;
    const h = this.snapshot.health;
    const pct = this.usagePct();
    if (h === 'over_threshold' || pct >= 85) return RokColor.danger;
    if (h === 'near_threshold' || h === 'elevated' || pct >= 65) return RokColor.warning;
    return RokColor.textSecondary;
  }

  private ringTrackColor(): ResourceColor {
    return this.isDark ? '#2EFFFFFF' : '#1F000000';
  }

  private ratioOf(part: number, total: number): string {
    if (!this.barRevealed || total <= 0 || part <= 0) return '0%';
    return String(Math.min(100, Math.max(2, (part / total) * 100)).toFixed(1)) + '%';
  }

  private promptForceCompact(): void {
    if (this.compacting || this.agentId.length === 0) return;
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
        action: () => { void this.executeCompact(); }
      }
    });
  }

  private async executeCompact(): Promise<void> {
    if (this.compacting || this.agentId.length === 0) return;
    this.compacting = true;
    try {
      const res = await this.store.requireCore().forceCompactBotContext(this.agentId, true);
      if (res.snapshot !== undefined) {
        this.snapshot = res.snapshot;
      } else {
        await this.fetchSnapshot(false);
      }
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), res.message || RBL($r('app.string.ctx_compact_done_toast')));
      void this.store.refreshTranscript(this.agentId);
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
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
  private buildLegendItem(colorHex: string, label: string, tokens: number) {
    Row({ space: 5 }) {
      Row()
        .width(7)
        .height(7)
        .borderRadius(3.5)
        .backgroundColor(colorHex)
      Text(label)
        .fontSize(11.5)
        .fontColor(RokColor.textSecondary)
        .maxLines(1)
        .layoutWeight(1)
      Text(formatCompactTokens(tokens))
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(RokColor.textPrimary)
        .fontFeature('"tnum" 1')
    }
    .width('48%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private buildContextDetailPopover() {
    Column({ space: 10 }) {
      // Header: Ring + Percent + Tokens + Health Badge + Refresh
      Row({ space: 8 }) {
        Progress({ value: this.usagePct(), total: 100, type: ProgressType.Ring })
          .width(22)
          .height(22)
          .color(this.ringColor())
          .backgroundColor(this.ringTrackColor())
          .style({ strokeWidth: 3.2, enableSmoothEffect: true })

        Column({ space: 2 }) {
          Flex({
            wrap: FlexWrap.Wrap,
            alignItems: ItemAlign.Baseline,
            space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(2) }
          }) {
            Text(this.formattedPercent())
              .fontSize(15.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
              .fontFeature('"tnum" 1')
              .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
            if (this.snapshot !== null && this.snapshot.contextWindowTokens > 0) {
              Text(formatCompactTokens(this.snapshot.usedTokens) + ' / ' + formatCompactTokens(this.snapshot.contextWindowTokens))
                .fontSize(11.5)
                .fontColor(RokColor.textSecondary)
                .fontFeature('"tnum" 1')
                .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
            }
          }

          if (this.snapshot !== null && this.snapshot.model.length > 0) {
            Text(this.snapshot.model)
              .fontSize(11)
              .fontColor(RokColor.textTertiary)
              .wordBreak(WordBreak.BREAK_WORD)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.snapshot !== null) {
          RokStatusBadge({
            text: contextHealthLabel(this.snapshot.health),
            tone: contextHealthTone(this.snapshot.health),
            compact: true
          })
        }

        Row() {
          if (this.refreshing) {
            LoadingProgress().width(14).height(14).color(RokColor.textSecondary)
          } else {
            RokIcon({ name: 'refresh', iconSize: 14, color: RokColor.textSecondary })
              .rotate({ angle: this.refreshSpinDeg })
              .animation({ curve: curves.springMotion(0.38, 0.78) })
          }
        }
        .width(26)
        .height(26)
        .justifyContent(FlexAlign.Center)
        .borderRadius(13)
        .backgroundColor(RokColor.inputBg)
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          RokHarmonyEffects.hapticTap();
          this.refreshSpinDeg += 360;
          void this.fetchSnapshot(true);
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.snapshot !== null) {
        // 4-Segment Context Bar (unified colors with BotContextSheet)
        Row() {
          if (this.snapshot.breakdown.systemTokens > 0) {
            Row()
              .height('100%')
              .width(this.ratioOf(this.snapshot.breakdown.systemTokens, this.snapshot.contextWindowTokens))
              .backgroundColor(CTX_COLOR_SYSTEM)
              .animation({ curve: curves.springMotion(0.36, 0.84) })
          }
          if (this.snapshot.breakdown.toolsTokens > 0) {
            Row()
              .height('100%')
              .width(this.ratioOf(this.snapshot.breakdown.toolsTokens, this.snapshot.contextWindowTokens))
              .backgroundColor(CTX_COLOR_TOOLS)
              .animation({ curve: curves.springMotion(0.36, 0.84) })
          }
          if (this.snapshot.breakdown.toolResultsTokens > 0) {
            Row()
              .height('100%')
              .width(this.ratioOf(this.snapshot.breakdown.toolResultsTokens, this.snapshot.contextWindowTokens))
              .backgroundColor(CTX_COLOR_RESULTS)
              .animation({ curve: curves.springMotion(0.36, 0.84) })
          }
          if (this.snapshot.breakdown.conversationTokens > 0) {
            Row()
              .height('100%')
              .width(this.ratioOf(this.snapshot.breakdown.conversationTokens, this.snapshot.contextWindowTokens))
              .backgroundColor(CTX_COLOR_CHAT)
              .animation({ curve: curves.springMotion(0.36, 0.84) })
          }
        }
        .width('100%')
        .height(7)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(4)
        .clip(true)

        // 2x2 Breakdown Legend
        Column({ space: 5 }) {
          Row() {
            this.buildLegendItem(CTX_COLOR_SYSTEM, RBL($r('app.string.ctx_cat_system')), this.snapshot.breakdown.systemTokens)
            Blank()
            this.buildLegendItem(CTX_COLOR_TOOLS, RBL($r('app.string.ctx_cat_tools')), this.snapshot.breakdown.toolsTokens)
          }
          .width('100%')

          Row() {
            this.buildLegendItem(CTX_COLOR_RESULTS, RBL($r('app.string.ctx_cat_results')), this.snapshot.breakdown.toolResultsTokens)
            Blank()
            this.buildLegendItem(CTX_COLOR_CHAT, RBL($r('app.string.ctx_cat_chat')), this.snapshot.breakdown.conversationTokens)
          }
          .width('100%')
        }
        .width('100%')

        // Cache & Compaction Threshold Strip (adaptive wrap, zero truncation)
        Flex({
          wrap: FlexWrap.Wrap,
          alignItems: ItemAlign.Center,
          space: { main: LengthMetrics.vp(10), cross: LengthMetrics.vp(4) }
        }) {
          Text(RBL($r('app.string.ctx_cache_hit_label')) + ' ' +
            (this.snapshot.promptCache.supported ? String(Math.round(this.snapshot.promptCache.hitRatePercent)) + '%' : '--'))
            .fontSize(11)
            .fontColor(RokColor.textSecondary)
            .fontFeature('"tnum" 1')
          Text(RBL($r('app.string.ctx_threshold_label')) + ' ' +
            (this.snapshot.compaction.thresholdTokens > 0 ? formatCompactTokens(this.snapshot.compaction.thresholdTokens) : '--'))
            .fontSize(11)
            .fontColor(RokColor.textSecondary)
            .fontFeature('"tnum" 1')
          if (this.snapshot.estimatedRemainingRequests >= 0) {
            Text(RBL($r('app.string.ctx_est_turns_fmt'), String(this.snapshot.estimatedRemainingRequests)))
              .fontSize(11)
              .fontColor(RokColor.textSecondary)
              .fontFeature('"tnum" 1')
          }
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .backgroundColor(RokColor.inputBg)
        .borderRadius(10)
      }

      // Action Row: Compact Now + Full Details
      Row({ space: 8 }) {
        Button(this.compacting ? RBL($r('app.string.ctx_compacting_btn')) : RBL($r('app.string.ctx_force_compact_btn')),
          { type: ButtonType.Capsule, stateEffect: true })
          .layoutWeight(1)
          .height(34)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .backgroundColor(this.usagePct() >= 65 ? RokColor.warning : RokColor.accent)
          .enabled(!this.compacting)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.promptForceCompact();
          })

        Button(RBL($r('app.string.ctx_detail_more')), { type: ButtonType.Capsule, stateEffect: true })
          .height(34)
          .padding({ left: 12, right: 12 })
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(RokColor.textPrimary)
          .backgroundColor(RokColor.inputBg)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.popoverOpen = false;
            this.onOpenFullContext();
          })
      }
      .width('100%')
    }
    .width(312)
    .constraintSize({ minWidth: 292, maxWidth: 328 })
    .padding(14)
  }

  build() {
    if (this.supported && this.agentId.length > 0) {
      Row({ space: 5 }) {
        if (this.compacting) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(RokColor.warning)
        } else {
          Progress({ value: this.usagePct(), total: 100, type: ProgressType.Ring })
            .width(15)
            .height(15)
            .color(this.ringColor())
            .backgroundColor(this.ringTrackColor())
            .style({ strokeWidth: 2.3, enableSmoothEffect: true })
        }

        Text(this.formattedPercent())
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.usagePct() >= 65 ? this.ringColor() : RokColor.textSecondary)
          .fontFeature('"tnum" 1')
          .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
          .maxLines(1)
      }
      .height(46)
      .padding({ left: 10, right: 11 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(Color.Transparent)
      .backgroundEffect(RokHarmonyEffects.composerGlassEffect(this.isDark))
      .borderRadius(23)
      .border({ width: 0.6, color: RokColor.glassBorder })
      .shadow({ radius: 18, color: RokColor.glassShadow, offsetX: 0, offsetY: 4 })
      .scale({ x: this.popoverOpen ? 0.94 : 1, y: this.popoverOpen ? 0.94 : 1 })
      .animation({ curve: curves.springMotion(0.28, 0.74) })
      .clickEffect(RokHarmonyEffects.tactileLight())
      .transition(RokHarmonyEffects.inlineCardTransition())
      .onClick(() => {
        RokHarmonyEffects.hapticTap();
        const next = !this.popoverOpen;
        this.popoverOpen = next;
        if (next) {
          this.triggerBarReveal();
          void this.fetchSnapshot(this.snapshot === null);
        } else {
          this.clearBarRevealTimer();
          this.barRevealed = false;
        }
      })
      .bindPopup(this.popoverOpen, {
        builder: this.buildContextDetailPopover(),
        placement: Placement.Top,
        enableArrow: true,
        autoCancel: true,
        mask: false,
        radius: 18,
        popupColor: RokColor.bgElevated,
        backgroundBlurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
        shadow: ShadowStyle.OUTER_DEFAULT_SM,
        transition: RokHarmonyEffects.contextPopoverTransition(),
        onStateChange: (ev) => {
          if (ev.isVisible) {
            this.triggerBarReveal();
          } else if (this.popoverOpen) {
            this.popoverOpen = false;
            this.clearBarRevealTimer();
            this.barRevealed = false;
          }
        }
      })
    }
  }
}
