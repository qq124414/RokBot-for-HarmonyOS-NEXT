import { curves } from '@kit.ArkUI';
import { TranscriptEntry, VoiceCallRecord, VoiceCallTurnItem } from '@rokbot/core';
import { RokBotAvatar } from '../../../components/common/RokBotComponents';
import { RokStatusBadge } from '../../../components/common/RokSurfaceKit';
import { RokAppStore } from '../../../state/RokAppStore';
import { RBL } from '../../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../../theme/RokHarmonyEffects';
import { RokColor } from '../../../theme/RokTheme';

export function formatVoiceCallDuration(durationMs: number): string {
  const totalSec = Math.max(0, Math.round((Number.isFinite(durationMs) ? durationMs : 0) / 1000));
  const hrs = Math.floor(totalSec / 3600);
  const mins = Math.floor((totalSec % 3600) / 60);
  const secs = totalSec % 60;
  const mm = mins < 10 ? '0' + String(mins) : String(mins);
  const ss = secs < 10 ? '0' + String(secs) : String(secs);
  return hrs > 0 ? (String(hrs) + ':' + mm + ':' + ss) : (mm + ':' + ss);
}

@ComponentV2({ freezeWhenInactive: true })
export struct MessageVoiceCallCard {
  @Param entry: TranscriptEntry = {
    id: '',
    seq: 0,
    agentId: '',
    senderName: '',
    senderAgentId: '',
    role: 'system',
    text: '',
    reasoningText: '',
    streaming: false,
    status: 'sent',
    replyToId: '',
    replyPreview: '',
    timestampMs: 0,
    attachments: [],
    toolCalls: [],
    canvases: [],
    automations: []
  };
  @Param agentId: string = '';
  @Param agentName: string = 'RokBot';
  @Param maxBubbleWidthVp: number = 300;

  @Local private expanded: boolean = false;
  @Local private loadingTurns: boolean = false;
  @Local private hydratedTurns: Array<VoiceCallTurnItem> = [];
  @Local private hydratedDurationMs: number = -1;
  @Local private hydratedEnding: string = '';
  @Local private playingTurnKey: string = '';

  private readonly store: RokAppStore = RokAppStore.getInstance();
  private lastCallKey: string = '';
  private activeComponent: boolean = true;

  @Computed
  get resolvedTurns(): Array<VoiceCallTurnItem> {
    const inlineTurns = this.entry.voiceCallTurns ?? [];
    if (inlineTurns.length > 0) {
      return inlineTurns;
    }
    return this.hydratedTurns;
  }

  @Computed
  get resolvedDurationMs(): number {
    if (this.hydratedDurationMs > 0) {
      return this.hydratedDurationMs;
    }
    const inlineDur = this.entry.voiceCallDurationMs ?? 0;
    if (inlineDur > 0) {
      return inlineDur;
    }
    return this.hydratedDurationMs >= 0 ? this.hydratedDurationMs : 0;
  }

  @Computed
  get resolvedEnding(): string {
    return (this.hydratedEnding.length > 0 ? this.hydratedEnding : (this.entry.voiceCallEnding ?? 'hung-up')).toLowerCase();
  }

  @Computed
  get resolvedEndingText(): string {
    const ending = this.resolvedEnding;
    if (ending === 'failed') {
      return RBL($r('app.string.b2_voice_call_failed_label'));
    }
    if (ending === 'disconnected') {
      return RBL($r('app.string.b2_voice_call_disconnected_label'));
    }
    return RBL($r('app.string.b2_voice_call_ended_label'));
  }

  @Computed
  get hideZeroDuration(): boolean {
    return this.resolvedEnding === 'failed' && this.resolvedDurationMs === 0;
  }

  @Computed
  get resolvedDescription(): string {
    return (this.entry.cardTitle ?? '').trim();
  }

  @Computed
  get resolvedTurnCount(): number {
    if (this.resolvedTurns.length > 0) {
      return this.resolvedTurns.length;
    }
    const meta = (this.entry.cardMeta ?? '').trim();
    if (/^\d+$/.test(meta)) {
      const parsed = Number(meta);
      if (Number.isFinite(parsed) && parsed > 0) {
        return Math.floor(parsed);
      }
    }
    return 0;
  }

  aboutToAppear(): void {
    this.activeComponent = true;
    this.syncForCurrentEntry();
  }

  @Monitor('entry')
  onEntryChanged(): void {
    this.syncForCurrentEntry();
  }

  aboutToDisappear(): void {
    this.activeComponent = false;
    if (this.playingTurnKey.length > 0) {
      this.playingTurnKey = '';
      try {
        this.store.requireCore().stopVoicePreviewOrReplay();
      } catch {}
    }
  }

  private effectiveAgentId(): string {
    if (this.agentId.trim().length > 0) {
      return this.agentId.trim();
    }
    if (this.entry.agentId.trim().length > 0) {
      return this.entry.agentId.trim();
    }
    return this.store.activeAgentId;
  }

  private applyRecordToLocal(record: VoiceCallRecord | null): void {
    if (record === null || !this.activeComponent) {
      return;
    }
    if (record.turns.length > 0) {
      this.hydratedTurns = record.turns;
    }
    if (record.durationMs > 0) {
      this.hydratedDurationMs = record.durationMs;
    }
    if (record.ending.length > 0) {
      this.hydratedEnding = record.ending;
    }
  }

  private syncForCurrentEntry(): void {
    const aid = this.effectiveAgentId();
    const callId = (this.entry.voiceCallId ?? '').trim();
    const nextKey = aid + '::' + callId;
    if (nextKey !== this.lastCallKey) {
      this.lastCallKey = nextKey;
      this.hydratedTurns = [];
      this.hydratedDurationMs = -1;
      this.hydratedEnding = '';
      if (aid.length > 0 && callId.length > 0) {
        const cached = this.store.getCachedVoiceCallRecord(aid, callId);
        this.applyRecordToLocal(cached);
        const inlineTurns = this.entry.voiceCallTurns ?? [];
        if (inlineTurns.length === 0 && this.hydratedTurns.length === 0) {
          void this.hydrateTurns(false);
        }
      }
    }
  }

  private async hydrateTurns(forceRefresh: boolean): Promise<void> {
    const aid = this.effectiveAgentId();
    const callId = (this.entry.voiceCallId ?? '').trim();
    if (aid.length === 0 || callId.length === 0 || this.loadingTurns) {
      return;
    }
    const targetKey = aid + '::' + callId;
    this.loadingTurns = true;
    try {
      let record: VoiceCallRecord | null = await this.store.hydrateVoiceCallRecord(
        aid,
        callId,
        forceRefresh,
        this.entry.timestampMs
      );
      if (record === null && forceRefresh) {
        record = await this.store.requireCore().getVoiceCallRecord(aid, callId);
      }
      if (this.activeComponent && this.lastCallKey === targetKey) {
        this.applyRecordToLocal(record);
      }
    } catch {}
    if (this.activeComponent && this.lastCallKey === targetKey) {
      this.loadingTurns = false;
    }
  }

  private async toggleExpanded(): Promise<void> {
    RokHarmonyEffects.hapticTap();
    const next = !this.expanded;
    this.expanded = next;
    const callId = (this.entry.voiceCallId ?? '').trim();
    if (next && this.resolvedTurns.length === 0 && callId.length > 0 && !this.loadingTurns) {
      await this.hydrateTurns(true);
    }
  }

  private async handleReplayTurn(turn: VoiceCallTurnItem, idx: number): Promise<void> {
    const core = this.store.requireCore();
    const key = (turn.id.length > 0 ? turn.id : String(idx)) + '_' + turn.speaker;
    if (this.playingTurnKey === key && core.isVoicePreviewOrReplayActive()) {
      core.stopVoicePreviewOrReplay();
      this.playingTurnKey = '';
      return;
    }
    RokHarmonyEffects.hapticTap();
    this.playingTurnKey = key;
    try {
      const ok = await core.replayVoiceCallTurn(this.effectiveAgentId(), turn.speaker, turn.text);
      if (!ok && this.playingTurnKey === key) {
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b2_voice_replay_failed_toast')));
      }
    } catch {
      if (this.playingTurnKey === key) {
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b2_voice_replay_failed_toast')));
      }
    }
    if (this.playingTurnKey === key) {
      this.playingTurnKey = '';
    }
  }

  private turnKey(turn: VoiceCallTurnItem, idx: number): string {
    return (turn.id.length > 0 ? turn.id : String(idx)) + '_' + turn.speaker;
  }

  private headerAccentColor(): ResourceColor {
    if (this.resolvedEnding === 'failed') {
      return RokColor.danger;
    }
    if (this.resolvedEnding === 'disconnected') {
      return RokColor.warning;
    }
    return RokColor.blueAccent;
  }

  private headerTintBg(): ResourceColor {
    if (this.resolvedEnding === 'failed') {
      return RokColor.dangerSoft;
    }
    if (this.resolvedEnding === 'disconnected') {
      return RokColor.warningSoft;
    }
    return RokColor.blueTint;
  }

  build() {
    Column({ space: 10 }) {
      // Voice-Call Receipt Header Row
      Row({ space: 12 }) {
        Row() {
          SymbolGlyph($r('sys.symbol.waveform'))
            .fontSize(17)
            .fontColor([this.headerAccentColor()])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.headerTintBg())

        Column({ space: 3 }) {
          Row({ space: 8 }) {
            Text(RBL($r('app.string.b2_voice_call_card_title')))
              .fontSize(14.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)

            if (!this.hideZeroDuration) {
              Text(formatVoiceCallDuration(this.resolvedDurationMs))
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.headerAccentColor())
                .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
            }
          }

          if (this.resolvedDescription.length > 0) {
            Text(this.resolvedDescription)
              .fontSize(12.5)
              .lineHeight(17)
              .fontColor(RokColor.textPrimary)
              .maxLines(this.expanded ? 4 : 1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }

          Row({ space: 6 }) {
            if (this.resolvedEnding === 'failed' || this.resolvedEnding === 'disconnected') {
              RokStatusBadge({
                text: this.resolvedEndingText,
                tone: this.resolvedEnding === 'failed' ? 'danger' : 'warning',
                compact: true
              })
            } else {
              Text(this.resolvedEndingText)
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            }

            if (this.resolvedTurnCount > 0) {
              Text('·')
                .fontSize(12)
                .fontColor(RokColor.textTertiary)
              Text(RBL($r('app.string.b2_voice_call_turns_fmt'), String(this.resolvedTurnCount)))
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 4 }) {
          Text(
            this.expanded
              ? RBL($r('app.string.b2_voice_call_collapse'))
              : RBL($r('app.string.b2_voice_call_expand'))
          )
            .fontSize(12)
            .fontColor(RokColor.textSecondary)

          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(13)
            .fontColor([RokColor.textTertiary])
            .rotate({ angle: this.expanded ? 180 : 0 })
            .animation({ curve: curves.springMotion(0.26, 0.86) })
        }
      }
      .width('100%')
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => {
        void this.toggleExpanded();
      })

      // Expandable Spoken Turns with Bot Avatar & Circular Native Play / Stop Replay Buttons
      if (this.expanded) {
        Column({ space: 8 }) {
          Row()
            .width('100%')
            .height(0.6)
            .backgroundColor(RokColor.divider)

          if (this.loadingTurns) {
            Row({ space: 8 }) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color(RokColor.blueAccent)
              Text(RBL($r('app.string.loading_2')))
                .fontSize(12.5)
                .fontColor(RokColor.textSecondary)
            }
            .padding({ top: 6, bottom: 6 })
          } else if (this.resolvedTurns.length === 0) {
            Text(RBL($r('app.string.b2_voice_call_no_turns')))
              .fontSize(12.5)
              .fontColor(RokColor.textTertiary)
              .padding({ top: 4, bottom: 4 })
          } else {
            Repeat<VoiceCallTurnItem>(this.resolvedTurns)
              .each((item: RepeatItem<VoiceCallTurnItem>) => {
                Row({ space: 8 }) {
                  if (item.item.speaker === 'user') {
                    Blank()
                  } else {
                    RokBotAvatar({
                      agentId: this.effectiveAgentId(),
                      fallbackName: this.agentName.length > 0 ? this.agentName : 'RokBot',
                      avatarSize: 22,
                      hideStatusBadge: true
                    })
                      .margin({ top: 4 })
                  }

                  Row({ space: 10 }) {
                    Column({ space: 3 }) {
                      Row({ space: 4 }) {
                        if (item.item.speaker === 'user') {
                          SymbolGlyph($r('sys.symbol.person_fill'))
                            .fontSize(11)
                            .fontColor([RokColor.blueAccent])
                        }
                        Text(
                          item.item.speaker === 'user'
                            ? RBL($r('app.string.you'))
                            : (this.agentName.length > 0 ? this.agentName : 'RokBot')
                        )
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(item.item.speaker === 'user' ? RokColor.blueAccent : RokColor.textSecondary)
                      }
                      .alignItems(VerticalAlign.Center)

                      Text(item.item.text)
                        .fontSize(14)
                        .lineHeight(20)
                        .fontColor(RokColor.textPrimary)
                        .wordBreak(WordBreak.BREAK_WORD)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    // Circular Native Turn Audio Replay Button
                    Button({ type: ButtonType.Circle, stateEffect: true }) {
                      SymbolGlyph(
                        this.playingTurnKey === this.turnKey(item.item, item.index)
                          ? $r('sys.symbol.stop_circle_fill')
                          : $r('sys.symbol.play_fill')
                      )
                        .fontSize(14)
                        .fontColor([
                          this.playingTurnKey === this.turnKey(item.item, item.index)
                            ? '#FFFFFF'
                            : RokColor.blueAccent
                        ])
                        .symbolEffect(
                          new ReplaceSymbolEffect(EffectScope.WHOLE),
                          this.playingTurnKey === this.turnKey(item.item, item.index) ? 1 : 0
                        )
                        .symbolEffect(
                          new PulseSymbolEffect(),
                          this.playingTurnKey === this.turnKey(item.item, item.index)
                        )
                    }
                    .width(32)
                    .height(32)
                    .backgroundColor(
                      this.playingTurnKey === this.turnKey(item.item, item.index)
                        ? RokColor.blueAccent
                        : RokColor.bgElevated
                    )
                    .border({ width: 0.6, color: RokColor.cardBorder })
                    .animation({ curve: curves.springMotion(0.24, 0.86) })
                    .clickEffect(RokHarmonyEffects.tactileLight())
                    .onClick(() => {
                      void this.handleReplayTurn(item.item, item.index);
                    })
                  }
                  .constraintSize({ maxWidth: Math.max(180, this.maxBubbleWidthVp - (item.item.speaker === 'user' ? 36 : 58)) })
                  .padding({ left: 12, right: 10, top: 9, bottom: 9 })
                  .backgroundColor(item.item.speaker === 'user' ? RokColor.blueTint : RokColor.inputBg)
                  .borderRadius(15)

                  if (item.item.speaker !== 'user') {
                    Blank()
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              })
              .key((t: VoiceCallTurnItem, idx: number) => (t.id.length > 0 ? t.id : String(idx)) + '_' + t.speaker)
          }
        }
        .width('100%')
        .transition(RokHarmonyEffects.expandRevealTransition())
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: Math.max(240, this.maxBubbleWidthVp) })
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor(RokColor.cardBg)
    .borderRadius(18)
    .border({ width: 0.6, color: RokColor.cardBorder })
  }
}
