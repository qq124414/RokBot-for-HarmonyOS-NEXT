import { curves, UIContext } from '@kit.ArkUI';
import { QUICK_REACTION_PRESETS } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';

export async function sendQuickMessageReaction(
  uiContext: UIContext,
  store: RokAppStore,
  agentId: string,
  entryId: string,
  glyph: string
): Promise<void> {
  if (agentId.length === 0 || entryId.length === 0) return;
  try {
    const ok = await store.requireCore().sendMessageReaction(agentId, entryId, glyph);
    if (ok) {
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(uiContext, RBL($r('app.string.msgdel_react_sent_toast')));
      void store.refreshTranscript(agentId);
    }
  } catch {}
}

interface PopoverActionItem {
  id: string;
  icon: string;
  label: string;
  danger: boolean;
}

@ComponentV2
export struct MessageActionPopover {
  @Param visible: boolean = false;
  @Param hasText: boolean = false;
  @Param canQuickReply: boolean = false;
  @Param canReadAloud: boolean = false;
  @Param canReadPanel: boolean = false;
  @Param canDelete: boolean = false;
  @Param canReact: boolean = false;
  @Event onAction: (actionId: string) => void = () => {};
  @Event onReact: (glyph: string) => void = () => {};

  @Local private waveShown: boolean = false;
  private waveTimer: number = -1;

  aboutToAppear(): void {
    this.syncWave(this.visible);
  }

  aboutToDisappear(): void {
    if (this.waveTimer !== -1) {
      clearTimeout(this.waveTimer);
      this.waveTimer = -1;
    }
  }

  @Monitor('visible')
  onVisibleChanged(): void {
    this.syncWave(this.visible);
  }

  private syncWave(show: boolean): void {
    if (this.waveTimer !== -1) {
      clearTimeout(this.waveTimer);
      this.waveTimer = -1;
    }
    if (!show) {
      this.waveShown = false;
      return;
    }
    this.waveShown = false;
    this.waveTimer = setTimeout(() => {
      this.waveTimer = -1;
      if (this.visible) {
        this.waveShown = true;
      }
    }, 24);
  }

  private buildActions(): Array<PopoverActionItem> {
    const out: Array<PopoverActionItem> = [];
    out.push({ id: 'reply', icon: 'reply', label: RBL($r('app.string.reply_2')), danger: false });
    if (this.hasText) {
      out.push({ id: 'copy', icon: 'copy', label: RBL($r('app.string.copy')), danger: false });
      out.push({ id: 'selectText', icon: 'doc', label: RBL($r('app.string.msgact_select')), danger: false });
    }
    if (this.canQuickReply) {
      out.push({ id: 'quickReply', icon: 'sparkles', label: RBL($r('app.string.msgact_suggest')), danger: false });
    }
    if (this.canReadAloud) {
      out.push({ id: 'readAloud', icon: 'speaker', label: RBL($r('app.string.msgact_read')), danger: false });
    }
    if (this.canReadPanel) {
      out.push({ id: 'readPanel', icon: 'waveform', label: RBL($r('app.string.msgact_player')), danger: false });
    }
    if (this.canDelete) {
      out.push({ id: 'multiSelect', icon: 'tasks', label: RBL($r('app.string.msgact_multi')), danger: false });
      out.push({ id: 'delete', icon: 'trash', label: RBL($r('app.string.delete')), danger: true });
    }
    return out;
  }

  build() {
    Column({ space: 6 }) {
      if (this.canReact) {
        Row({ space: 4 }) {
          Repeat<string>(QUICK_REACTION_PRESETS)
            .each((ri: RepeatItem<string>) => {
              Button(ri.item, { type: ButtonType.Circle, stateEffect: true })
                .width(34)
                .height(34)
                .fontSize(17)
                .backgroundColor(Color.Transparent)
                .scale({ x: this.waveShown ? 1 : 0.45, y: this.waveShown ? 1 : 0.45 })
                .opacity(this.waveShown ? 1 : 0)
                .translate({ y: this.waveShown ? 0 : 8 })
                .animation({ curve: curves.springMotion(0.30, 0.68), delay: ri.index * 24 })
                .clickEffect(RokHarmonyEffects.tactileFirm())
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  this.onReact(ri.item);
                })
            })
            .key((g: string, idx: number) => 'pr_' + String(idx) + '_' + g)
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .padding({ left: 2, right: 2 })

        Divider()
          .color(RokColor.divider)
          .strokeWidth(0.6)
      }

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        Repeat<PopoverActionItem>(this.buildActions())
          .each((ri: RepeatItem<PopoverActionItem>) => {
            Column({ space: 4 }) {
              RokIcon({
                name: ri.item.icon,
                iconSize: 18,
                color: ri.item.danger ? RokColor.danger : RokColor.textPrimary
              })
              Text(ri.item.label)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(ri.item.danger ? RokColor.danger : RokColor.textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('25%')
            .height(50)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .borderRadius(10)
            .scale({ x: this.waveShown ? 1 : 0.86, y: this.waveShown ? 1 : 0.86 })
            .opacity(this.waveShown ? 1 : 0)
            .translate({ y: this.waveShown ? 0 : 6 })
            .animation({ curve: curves.springMotion(0.28, 0.78), delay: 24 + ri.index * 16 })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              RokHarmonyEffects.hapticTap();
              this.onAction(ri.item.id);
            })
          })
          .key((item: PopoverActionItem) => item.id)
      }
      .width('100%')
    }
    .width(248)
    .padding({ left: 8, right: 8, top: 8, bottom: 6 })
  }
}
