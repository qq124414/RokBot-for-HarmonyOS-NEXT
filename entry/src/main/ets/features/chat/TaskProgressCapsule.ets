import { curves } from '@kit.ArkUI';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';

/**
 * Chat-header task progress capsule: the native Progress capsule (fill = finished steps, scan effect
 * while working, border and text in the state colour). Fields come from TaskCapsuleSummary.
 */
@ComponentV2
export struct MuseTaskProgressCapsule {
  @Param ratioText: string = '';
  @Param headline: string = '';
  @Param phase: string = 'working';
  @Param openCount: number = 0;
  @Param doneCount: number = 0;
  @Param totalCount: number = 0;
  @Param blockedCount: number = 0;
  @Param runningWorkerCount: number = 0;
  @Param source: string = '';
  @Param compact: boolean = true;
  @Param maxWidthVp: number = 0;
  @Param liveDark: boolean = false;
  @Event onTap: () => void = () => {};

  private isAttention(): boolean {
    return this.phase === 'stalled' || this.phase === 'blocked' || this.blockedCount > 0;
  }

  private isDone(): boolean {
    return this.phase === 'done' && this.openCount === 0 && this.runningWorkerCount === 0 && !this.isAttention();
  }

  private isUnfinished(): boolean {
    return this.phase === 'incomplete' || this.phase === 'interrupted';
  }

  private accentColor(): ResourceColor {
    if (this.isAttention()) {
      return RokColor.warning;
    }
    if (this.phase === 'failed') {
      return RokColor.danger;
    }
    if (this.isUnfinished()) {
      return RokColor.textSecondary;
    }
    if (this.isDone()) {
      return RokColor.success;
    }
    return RokColor.blueAccent;
  }

  private fillColor(): ResourceColor {
    if (this.isAttention()) {
      return RokColor.warningSoft;
    }
    if (this.phase === 'failed') {
      return RokColor.dangerSoft;
    }
    if (this.isUnfinished()) {
      return RokColor.groupedFill;
    }
    if (this.isDone()) {
      return RokColor.successSoft;
    }
    return RokColor.blueTint;
  }

  private isScanning(): boolean {
    return !this.isAttention() && (this.phase === 'working' || this.phase === 'background' || this.runningWorkerCount > 0);
  }

  private percent(): number {
    if (this.totalCount > 0) {
      return Math.min(100, Math.round(this.doneCount * 100 / this.totalCount));
    }
    return this.isDone() ? 100 : 0;
  }

  /** Words for the run state; empty while working (the step or activity says it). */
  private stateLabel(): string {
    if (this.phase === 'stalled') {
      return RBL($r('app.string.b1_worker_stalled'));
    }
    if (this.phase === 'blocked' || this.blockedCount > 0) {
      return RBL($r('app.string.b1_status_for_review'));
    }
    if (this.phase === 'background') {
      return RBL($r('app.string.b1_run_background'));
    }
    if (this.phase === 'done') {
      return RBL($r('app.string.b1_status_done'));
    }
    if (this.phase === 'incomplete') {
      return RBL($r('app.string.b1_run_incomplete'));
    }
    if (this.phase === 'interrupted') {
      return RBL($r('app.string.interrupted'));
    }
    if (this.phase === 'failed') {
      return RBL($r('app.string.failed'));
    }
    return '';
  }

  private fallbackLabel(): string {
    const active = this.openCount + this.runningWorkerCount;
    if (this.compact) {
      return active > 0 ? String(active) : RBL($r('app.string.b1_task_progress_title'));
    }
    return active > 0 ? RBL($r('app.string.b1_tasks_open_fmt'), String(active)) : RBL($r('app.string.b1_task_progress_title'));
  }

  private contentText(): string {
    const state = this.stateLabel();
    if (this.compact) {
      return this.ratioText.length > 0 ? this.ratioText : (state.length > 0 ? state : this.fallbackLabel());
    }
    const parts: Array<string> = [];
    if (this.source === 'routine') {
      parts.push(RBL($r('app.string.routine')));
    }
    if (this.ratioText.length > 0) {
      parts.push(this.ratioText);
    }
    if (state.length > 0) {
      parts.push(state);
    } else if (this.headline.length > 0) {
      parts.push(this.headline);
    }
    return parts.length > 0 ? parts.join(' · ') : this.fallbackLabel();
  }

  private maxCapsuleWidthVp(): number {
    return this.maxWidthVp > 0 ? this.maxWidthVp : 260;
  }

  private textWidthVp(text: string): number {
    const ctx = this.getUIContext();
    return ctx.px2vp(ctx.getMeasureUtils().measureText({ textContent: text, fontSize: 12, fontWeight: FontWeight.Bold }));
  }

  /** The content cut to the widest capsule; Progress draws its text unclipped, so it must fit. */
  private fittedContent(): string {
    const text = this.contentText();
    const room = this.maxCapsuleWidthVp() - 26;
    if (this.textWidthVp(text) <= room) {
      return text;
    }
    let low = 0;
    let high = text.length;
    while (low < high) {
      const mid = Math.ceil((low + high) / 2);
      if (this.textWidthVp(text.slice(0, mid) + '…') <= room) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return text.slice(0, low).trimEnd() + '…';
  }

  private capsuleWidthVp(content: string): number {
    return Math.min(this.maxCapsuleWidthVp(), Math.max(46, Math.ceil(this.textWidthVp(content)) + 26));
  }

  build() {
    Progress({ value: this.percent(), total: 100, type: ProgressType.Capsule })
      .width(this.capsuleWidthVp(this.fittedContent()))
      .height(34)
      .color(this.fillColor())
      .backgroundColor(Color.Transparent)
      .style({
        content: this.fittedContent(),
        showDefaultPercentage: false,
        enableScanEffect: this.isScanning(),
        enableSmoothEffect: true,
        borderColor: this.accentColor(),
        borderWidth: 0.9,
        font: { size: 12, weight: FontWeight.Bold },
        fontColor: this.accentColor()
      })
      .backgroundEffect(RokHarmonyEffects.headerGlassEffect(this.liveDark))
      .systemMaterial(RokHarmonyEffects.suggestionGlassMaterial(this.liveDark, !this.isAttention()))
      .borderRadius(17)
      .shadow({ radius: 14, color: RokColor.glassShadow, offsetX: 0, offsetY: 2 })
      .animation({ curve: curves.springMotion(0.28, 0.84) })
      .transition(RokHarmonyEffects.dynamicCapsuleTransition())
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => {
        RokHarmonyEffects.hapticTap();
        this.onTap();
      })
  }
}
