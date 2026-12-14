import { pasteboard } from '@kit.BasicServicesKit';
import {
  QUICK_REACTION_PRESETS,
  ReplyContextTurn,
  ReplySuggestionItem,
  TranscriptEntry
} from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';

@ComponentV2
export struct MessageQuickReplySheet {
  @Param agentId: string = '';
  @Param mode: string = 'replies';
  @Param targetEntry: TranscriptEntry | null = null;
  @Param recentEntries: Array<TranscriptEntry> = [];
  @Event onPickReply: (promptText: string) => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local loading: boolean = true;
  @Local sendingReact: string = '';
  @Local suggestions: Array<ReplySuggestionItem> = [];

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    if (this.mode === 'replies') {
      void this.loadSuggestions();
    } else {
      this.loading = false;
    }
  }

  private copyAllTargetText(): void {
    const raw = this.targetEntry !== null ? this.targetEntry.text : '';
    if (raw.length === 0) return;
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, raw);
      void pasteboard.getSystemPasteboard().setData(data);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.copied')));
    } catch {}
  }

  private buildContextTurns(): Array<ReplyContextTurn> {
    const out: Array<ReplyContextTurn> = [];
    const start = Math.max(0, this.recentEntries.length - 8);
    for (let i = start; i < this.recentEntries.length; i++) {
      const e = this.recentEntries[i];
      const text = e.text.trim();
      if (text.length === 0 || (e.role !== 'user' && e.role !== 'assistant')) {
        continue;
      }
      const turn: ReplyContextTurn = { role: e.role, text: text.slice(0, 600) };
      out.push(turn);
    }
    return out;
  }

  private async loadSuggestions(): Promise<void> {
    if (this.targetEntry === null || this.agentId.length === 0) {
      this.loading = false;
      return;
    }
    this.loading = true;
    try {
      const res = await this.store.requireCore().suggestMessageReplies(
        this.agentId,
        this.targetEntry.text.slice(0, 800),
        this.targetEntry.role,
        this.buildContextTurns()
      );
      this.suggestions = res.available ? res.suggestions : [];
    } catch {
      this.suggestions = [];
    } finally {
      this.loading = false;
    }
  }

  private async handleReact(glyph: string): Promise<void> {
    if (this.targetEntry === null || this.targetEntry.id.length === 0 || this.sendingReact.length > 0) {
      return;
    }
    this.sendingReact = glyph;
    RokHarmonyEffects.hapticTap();
    try {
      const ok = await this.store.requireCore().sendMessageReaction(this.agentId, this.targetEntry.id, glyph);
      if (ok) {
        RokHarmonyEffects.hapticSuccess();
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.msgdel_react_sent_toast')));
        void this.store.refreshTranscript(this.agentId);
        this.onClose();
      }
    } catch {}
    this.sendingReact = '';
  }

  build() {
    if (this.mode === 'selectText') {
      Column({ space: 12 }) {
        Row({ space: 10 }) {
          Text(RBL($r('app.string.msgdel_select_text_hint')))
            .fontSize(12.5)
            .fontColor(RokColor.textSecondary)
            .layoutWeight(1)
          Button(RBL($r('app.string.copy_text')), { type: ButtonType.Capsule, stateEffect: true })
            .height(30)
            .fontSize(12.5)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .onClick(() => this.copyAllTargetText())
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Text(this.targetEntry !== null ? this.targetEntry.text : '')
            .fontSize(16)
            .lineHeight(25)
            .fontColor(RokColor.textPrimary)
            .wordBreak(WordBreak.BREAK_WORD)
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
            .padding({ top: 4, bottom: 16 })
        }
        .align(Alignment.TopStart)
        .edgeEffect(EdgeEffect.Spring)
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.ui.avoidBottomVp + 14) })
    } else {
      Column({ space: 14 }) {
      // Quick Reaction Bar
      if (this.targetEntry !== null && this.targetEntry.id.length > 0) {
        Column({ space: 8 }) {
          Text(RBL($r('app.string.msgdel_quick_react_label')))
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textSecondary)

          Row({ space: 8 }) {
            Repeat<string>(QUICK_REACTION_PRESETS)
              .each((ri: RepeatItem<string>) => {
                Button(ri.item, { type: ButtonType.Circle, stateEffect: true })
                  .width(42)
                  .height(42)
                  .fontSize(18)
                  .backgroundColor(RokColor.cardBg)
                  .border({ width: 0.8, color: RokColor.cardBorder })
                  .enabled(this.sendingReact.length === 0)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    void this.handleReact(ri.item);
                  })
              })
              .key((g: string, idx: number) => 'qr_' + String(idx) + '_' + g)
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
      }

      // AI Quick Reply Suggestions
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          RokIcon({ name: 'sparkles', iconSize: 15, color: RokColor.blueAccent })
          Text(RBL($r('app.string.msgdel_quick_replies')))
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
        }
        .alignItems(VerticalAlign.Center)

        if (this.loading) {
          Row({ space: 8 }) {
            LoadingProgress().width(18).height(18).color(RokColor.blueAccent)
            Text(RBL($r('app.string.msgdel_loading_replies')))
              .fontSize(13)
              .fontColor(RokColor.textSecondary)
          }
          .width('100%')
          .padding({ top: 12, bottom: 12 })
        } else if (this.suggestions.length === 0) {
          Text(RBL($r('app.string.msgdel_no_replies')))
            .fontSize(13)
            .fontColor(RokColor.textTertiary)
            .padding({ top: 8, bottom: 8 })
        } else {
          Column({ space: 8 }) {
            Repeat<ReplySuggestionItem>(this.suggestions)
              .each((ri: RepeatItem<ReplySuggestionItem>) => {
                Row({ space: 10 }) {
                  Text(ri.item.label)
                    .fontSize(14.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                    .wordBreak(WordBreak.BREAK_WORD)
                  RokIcon({ name: 'send', iconSize: 14, color: RokColor.blueAccent })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .backgroundColor(RokColor.cardBg)
                .borderRadius(14)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .transition(RokHarmonyEffects.inlineCardTransition())
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  this.onPickReply(ri.item.prompt);
                  this.onClose();
                })
              })
              .key((item: ReplySuggestionItem, idx: number) => 'rs_' + String(idx) + '_' + item.prompt)
          }
          .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: Math.max(24, this.ui.avoidBottomVp + 14) })
    }
  }
}
