import {
  curves,
  SubHeaderV2,
  SubHeaderV2OperationItem,
  SubHeaderV2OperationType,
  SubHeaderV2Title
} from '@kit.ArkUI';
import {
  BotVoicePreference,
  VoiceCallOptions,
  VoiceOptionCandidate
} from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { resolveRosterAgent, RokBotAvatar } from '../../components/common/RokBotComponents';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';

interface VoiceChoiceRow {
  rowKey: string;
  voiceId: string;
  title: string;
  subtitle: string;
}

export function formatVoiceSpeedLabel(speed: number): string {
  const clamped = Math.min(2.0, Math.max(0.5, Number.isFinite(speed) ? speed : 1.0));
  const rounded = Math.round(clamped * 100) / 100;
  const fixed2 = rounded.toFixed(2);
  if (fixed2.endsWith('0')) {
    return rounded.toFixed(1) + 'x';
  }
  return fixed2 + 'x';
}

export function formatVoicePrefSummary(pref: BotVoicePreference, voices: Array<VoiceOptionCandidate>): string {
  const speedText = formatVoiceSpeedLabel(pref.speed);
  const vid = pref.voiceId.trim();
  if (vid.length === 0) {
    return RBL($r('app.string.b2_voice_auto_title')) + ' · ' + speedText;
  }
  for (let i = 0; i < voices.length; i++) {
    if (voices[i].id === vid) {
      return voices[i].name + ' · ' + speedText;
    }
  }
  return vid + ' · ' + speedText;
}

@ComponentV2({ freezeWhenInactive: true })
export struct VoicePreferenceSheet {
  @Param agentId: string = '';
  @Param inActiveCall: boolean = false;
  @Event onPreferenceChanged: (summary: string) => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private loading: boolean = true;
  @Local private saving: boolean = false;
  @Local private voiceServiceEnabled: boolean = false;
  @Local private speedMin: number = 0.5;
  @Local private speedMax: number = 2.0;
  @Local private speedDefault: number = 1.0;
  @Local private voices: Array<VoiceOptionCandidate> = [];
  @Local private draftVoiceId: string = '';
  @Local private draftSpeed: number = 1.0;
  @Local private previewingKey: string = '';

  private readonly store: RokAppStore = RokAppStore.getInstance();
  private lastTickHundredths: number = 100;

  @Computed
  get speedPresetItems(): Array<RokSegmentItem> {
    const candidates: Array<number> = [0.75, 1.0, 1.25, 1.5, 2.0];
    const items: Array<RokSegmentItem> = [];
    for (let i = 0; i < candidates.length; i++) {
      const v = candidates[i];
      if (v >= this.speedMin - 0.001 && v <= this.speedMax + 0.001) {
        const preset: RokSegmentItem = { id: String(v), label: formatVoiceSpeedLabel(v) };
        items.push(preset);
      }
    }
    if (items.length < 2) {
      const minItem: RokSegmentItem = { id: String(this.speedMin), label: formatVoiceSpeedLabel(this.speedMin) };
      const defItem: RokSegmentItem = { id: String(this.speedDefault), label: formatVoiceSpeedLabel(this.speedDefault) };
      const maxItem: RokSegmentItem = { id: String(this.speedMax), label: formatVoiceSpeedLabel(this.speedMax) };
      return [minItem, defItem, maxItem];
    }
    return items;
  }

  @Computed
  get selectedPresetId(): string {
    const rounded = Math.round(this.draftSpeed * 100) / 100;
    const items = this.speedPresetItems;
    for (let i = 0; i < items.length; i++) {
      const val = Number(items[i].id);
      if (Number.isFinite(val) && Math.abs(rounded - val) < 0.02) {
        return items[i].id;
      }
    }
    return '';
  }

  @Computed
  get currentSummaryText(): string {
    const pref: BotVoicePreference = { voiceId: this.draftVoiceId, speed: this.draftSpeed };
    return formatVoicePrefSummary(pref, this.voices);
  }

  @Computed
  get choiceRows(): Array<VoiceChoiceRow> {
    const rows: Array<VoiceChoiceRow> = [];
    const autoRow: VoiceChoiceRow = {
      rowKey: '__auto__',
      voiceId: '',
      title: RBL($r('app.string.b2_voice_auto_title')),
      subtitle: RBL($r('app.string.b2_voice_auto_desc'))
    };
    rows.push(autoRow);
    for (let i = 0; i < this.voices.length; i++) {
      const v = this.voices[i];
      const langs = v.languages.length > 0 ? v.languages.join(', ') : v.id;
      const item: VoiceChoiceRow = {
        rowKey: 'v_' + v.id,
        voiceId: v.id,
        title: v.name.length > 0 ? v.name : v.id,
        subtitle: langs
      };
      rows.push(item);
    }
    return rows;
  }

  aboutToAppear(): void {
    void this.loadOptionsAndPreference();
  }

  aboutToDisappear(): void {
    this.previewingKey = '';
    try {
      this.store.requireCore().stopVoicePreviewOrReplay();
    } catch {}
  }

  private resolvedAgentId(): string {
    if (this.agentId.trim().length > 0) {
      return this.agentId.trim();
    }
    return this.store.activeAgentId;
  }

  private async loadOptionsAndPreference(): Promise<void> {
    this.loading = true;
    const aid = this.resolvedAgentId();
    try {
      const core = this.store.requireCore();
      const opts: VoiceCallOptions = await core.getVoiceOptions();
      this.voiceServiceEnabled = opts.enabled;
      this.speedMin = opts.speedMin > 0 ? opts.speedMin : 0.5;
      this.speedMax = opts.speedMax >= this.speedMin ? opts.speedMax : 2.0;
      this.speedDefault = opts.speedDefault >= this.speedMin && opts.speedDefault <= this.speedMax
        ? opts.speedDefault
        : 1.0;
      this.voices = opts.voices;
      if (aid.length > 0) {
        const pref: BotVoicePreference = await core.loadBotVoicePreference(aid);
        this.draftVoiceId = pref.voiceId;
        this.draftSpeed = pref.speed;
        this.lastTickHundredths = Math.round(pref.speed * 100);
        this.onPreferenceChanged(formatVoicePrefSummary(pref, this.voices));
      }
    } catch {
      this.voices = [];
    }
    this.loading = false;
  }

  private async persistPreference(showToast: boolean): Promise<void> {
    const aid = this.resolvedAgentId();
    if (aid.length === 0) {
      return;
    }
    this.saving = true;
    const nextPref: BotVoicePreference = {
      voiceId: this.draftVoiceId.trim(),
      speed: Math.round(Math.min(this.speedMax, Math.max(this.speedMin, this.draftSpeed)) * 100) / 100
    };
    try {
      await this.store.requireCore().saveBotVoicePreference(aid, nextPref);
      this.onPreferenceChanged(formatVoicePrefSummary(nextPref, this.voices));
      if (showToast) {
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b2_voice_pref_saved_toast')));
      }
    } catch {}
    this.saving = false;
  }

  private async handlePreviewRow(row: VoiceChoiceRow): Promise<void> {
    const core = this.store.requireCore();
    if (this.previewingKey === row.rowKey && core.isVoicePreviewOrReplayActive()) {
      core.stopVoicePreviewOrReplay();
      this.previewingKey = '';
      return;
    }
    RokHarmonyEffects.hapticTap();
    const key = row.rowKey;
    this.previewingKey = key;
    const pref: BotVoicePreference = {
      voiceId: row.voiceId,
      speed: this.draftSpeed
    };
    try {
      const ok = await core.previewVoiceSample(
        this.resolvedAgentId(),
        RBL($r('app.string.b2_voice_sample_sentence')),
        pref
      );
      if (!ok && this.previewingKey === key) {
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b2_voice_preview_failed_toast')));
      }
    } catch {
      if (this.previewingKey === key) {
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b2_voice_preview_failed_toast')));
      }
    }
    if (this.previewingKey === key) {
      this.previewingKey = '';
    }
  }

  private resolvedBotName(): string {
    void this.ui.agentsRev;
    const aid = this.resolvedAgentId();
    const ag = resolveRosterAgent(aid);
    if (ag !== null && ag.name.trim().length > 0) {
      return ag.name.trim();
    }
    const fallback = this.store.findAgentName(aid);
    return fallback.length > 0 ? fallback : 'RokBot';
  }

  build() {
    Column({ space: 12 }) {
      if (this.resolvedAgentId().length > 0) {
        Row({ space: 12 }) {
          RokBotAvatar({
            agentId: this.resolvedAgentId(),
            fallbackName: this.resolvedBotName(),
            avatarSize: 36,
            animate: this.inActiveCall,
            hideStatusBadge: true
          })

          Column({ space: 2 }) {
            Text(this.resolvedBotName())
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(this.currentSummaryText)
              .fontSize(12.5)
              .fontColor(RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.saving) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color(RokColor.blueAccent)
          }
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .backgroundColor(RokColor.cardBg)
        .borderRadius(16)
        .border({ width: 0.6, color: RokColor.cardBorder })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      if (this.inActiveCall) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.waveform'))
            .fontSize(16)
            .fontColor([RokColor.blueAccent])
            .symbolEffect(new PulseSymbolEffect(), true)
          Text(RBL($r('app.string.b2_voice_live_apply_hint')))
            .fontSize(12.5)
            .fontColor(RokColor.textSecondary)
            .lineHeight(18)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .backgroundColor(RokColor.blueTint)
        .borderRadius(14)
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      Scroll() {
        Column({ space: 16 }) {
          // Native Speech Speed Card (Slider + CapsuleSegmentButtonV2 + NumericTextTransition)
          Column({ space: 10 }) {
            SubHeaderV2({
              title: new SubHeaderV2Title({
                primaryTitle: RBL($r('app.string.b2_voice_speed_section')) + ' · ' + formatVoiceSpeedLabel(this.draftSpeed)
              }),
              operationType: SubHeaderV2OperationType.BUTTON,
              operationItems: Math.abs(this.draftSpeed - this.speedDefault) >= 0.03
                ? [new SubHeaderV2OperationItem({
                  content: RBL($r('app.string.b2_voice_speed_reset')),
                  action: () => {
                    RokHarmonyEffects.hapticTap();
                    this.draftSpeed = this.speedDefault;
                    this.lastTickHundredths = Math.round(this.speedDefault * 100);
                    void this.persistPreference(false);
                  }
                })]
                : []
            })

            Column({ space: 10 }) {
              if (this.speedPresetItems.length >= 2) {
                RokSegmentControl({
                  items: this.speedPresetItems,
                  selectedId: this.selectedPresetId,
                  onChange: (presetId: string) => {
                    const parsed = Number(presetId);
                    if (Number.isFinite(parsed) && parsed >= this.speedMin && parsed <= this.speedMax) {
                      RokHarmonyEffects.hapticTap();
                      this.draftSpeed = parsed;
                      this.lastTickHundredths = Math.round(parsed * 100);
                      void this.persistPreference(false);
                    }
                  }
                })
              }

              Row({ space: 10 }) {
                Text(formatVoiceSpeedLabel(this.speedMin))
                  .fontSize(11.5)
                  .fontColor(RokColor.textTertiary)

                Slider({
                  value: Math.round(this.draftSpeed * 100),
                  min: Math.round(this.speedMin * 100),
                  max: Math.round(this.speedMax * 100),
                  step: 5,
                  style: SliderStyle.OutSet
                })
                  .selectedColor(RokColor.blueAccent)
                  .trackColor(RokColor.inputBg)
                  .blockColor('#FFFFFF')
                  .showSteps(false)
                  .layoutWeight(1)
                  .onChange((val: number, mode: SliderChangeMode) => {
                    const nextHundredths = Math.round(val / 5) * 5;
                    this.draftSpeed = Math.min(this.speedMax, Math.max(this.speedMin, nextHundredths / 100));
                    if (nextHundredths !== this.lastTickHundredths) {
                      this.lastTickHundredths = nextHundredths;
                      RokHarmonyEffects.hapticTap();
                    }
                    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                      void this.persistPreference(false);
                    }
                  })

                Text(formatVoiceSpeedLabel(this.speedMax))
                  .fontSize(11.5)
                  .fontColor(RokColor.textTertiary)
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 14, bottom: 12 })
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.6, color: RokColor.cardBorder })
          }
          .width('100%')

          // Native Voice Catalog List Card (Radio + Repeat + Native Capsule WAV Preview Button)
          Column({ space: 8 }) {
            SubHeaderV2({
              title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b2_voice_catalog_section')) }),
              operationType: this.loading ? SubHeaderV2OperationType.LOADING : undefined
            })

            Column() {
              Repeat<VoiceChoiceRow>(this.choiceRows)
                .each((item: RepeatItem<VoiceChoiceRow>) => {
                  Column() {
                    Row({ space: 12 }) {
                      Radio({
                        value: item.item.rowKey,
                        group: 'rok_voice_pref_' + this.resolvedAgentId()
                      })
                        .checked(this.draftVoiceId === item.item.voiceId)
                        .radioStyle({
                          checkedBackgroundColor: RokColor.blueAccent
                        })
                        .width(20)
                        .height(20)
                        .onChange((isChecked: boolean) => {
                          if (isChecked && this.draftVoiceId !== item.item.voiceId) {
                            RokHarmonyEffects.hapticTap();
                            this.draftVoiceId = item.item.voiceId;
                            void this.persistPreference(true);
                          }
                        })

                      Column({ space: 3 }) {
                        Text(item.item.title)
                          .fontSize(15)
                          .fontWeight(this.draftVoiceId === item.item.voiceId ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(RokColor.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })

                        Text(item.item.subtitle)
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                          .maxLines(2)
                          .lineHeight(17)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        if (this.draftVoiceId !== item.item.voiceId) {
                          RokHarmonyEffects.hapticTap();
                          this.draftVoiceId = item.item.voiceId;
                          void this.persistPreference(true);
                        }
                      })

                      // Native Capsule WAV Preview / Stop Button
                      Button({ type: ButtonType.Capsule, stateEffect: true }) {
                        Row({ space: 4 }) {
                          SymbolGlyph(
                            this.previewingKey === item.item.rowKey
                              ? $r('sys.symbol.stop_circle_fill')
                              : $r('sys.symbol.play_fill')
                          )
                            .fontSize(14)
                            .fontColor([
                              this.previewingKey === item.item.rowKey
                                ? '#FFFFFF'
                                : RokColor.blueAccent
                            ])
                            .symbolEffect(
                              new ReplaceSymbolEffect(EffectScope.WHOLE),
                              this.previewingKey === item.item.rowKey ? 1 : 0
                            )
                            .symbolEffect(new PulseSymbolEffect(), this.previewingKey === item.item.rowKey)

                          Text(
                            this.previewingKey === item.item.rowKey
                              ? RBL($r('app.string.b2_voice_stop_btn'))
                              : RBL($r('app.string.b2_voice_preview_btn'))
                          )
                            .fontSize(12)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(
                              this.previewingKey === item.item.rowKey
                                ? '#FFFFFF'
                                : RokColor.blueAccent
                            )
                        }
                        .padding({ left: 10, right: 11 })
                      }
                      .height(32)
                      .backgroundColor(
                        this.previewingKey === item.item.rowKey
                          ? RokColor.blueAccent
                          : RokColor.inputBg
                      )
                      .animation({ curve: curves.springMotion(0.24, 0.86) })
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        void this.handlePreviewRow(item.item);
                      })
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 58 })
                    .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                    if (item.index < this.choiceRows.length - 1) {
                      Row()
                        .width('100%')
                        .height(0.6)
                        .backgroundColor(RokColor.divider)
                        .margin({ left: 46 })
                    }
                  }
                  .width('100%')
                })
                .key((row: VoiceChoiceRow) => row.rowKey)
            }
            .width('100%')
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.6, color: RokColor.cardBorder })
            .clip(true)

            if (!this.loading && !this.voiceServiceEnabled && this.voices.length === 0) {
              Text(RBL($r('app.string.b2_voice_service_unavailable_hint')))
                .fontSize(12)
                .fontColor(RokColor.textTertiary)
                .lineHeight(17)
                .width('100%')
                .padding({ left: 4, right: 4, top: 2 })
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding({ bottom: Math.max(24, this.ui.avoidBottomVp + 12) })
      }
      .layoutWeight(1)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 8 })
  }
}
