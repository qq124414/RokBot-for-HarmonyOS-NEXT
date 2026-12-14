import { PluginUiLinkRef, TranscriptAutomationRef } from '@rokbot/core';
import { RokAppStore } from '../../../state/RokAppStore';
import { RBL } from '../../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../../theme/RokHarmonyEffects';
import { RokColor } from '../../../theme/RokTheme';
import { RokIcon } from '../../../components/common/RokIcon';
import { RokStatusBadge } from '../../../components/common/RokSurfaceKit';

@ComponentV2
export struct MessageAutomationSuggestionCard {
  @Param agentId: string = '';
  @Param entryId: string = '';
  @Param automations: Array<TranscriptAutomationRef> = [];
  @Param fallbackTitle: string = '';
  @Param maxInnerWidthVp: number = 260;

  @Local accepting: boolean = false;
  @Local resultStatus: string = ''; // '' | 'added' | 'already_added' | 'not_offered'

  private readonly store: RokAppStore = RokAppStore.getInstance();

  private titleText(): string {
    if (this.automations.length > 0 && this.automations[0].title.length > 0) {
      return this.automations[0].title;
    }
    return this.fallbackTitle || RBL($r('app.string.u131_auto_suggest_title'));
  }

  private scheduleText(): string {
    return this.automations.length > 0 ? this.automations[0].scheduleText : '';
  }

  private async handleAccept(): Promise<void> {
    if (this.accepting || this.agentId.length === 0 || this.entryId.length === 0) {
      return;
    }
    this.accepting = true;
    RokHarmonyEffects.hapticTap();
    try {
      const res = await this.store.requireCore().acceptAutomationSuggestion(this.agentId, this.entryId);
      this.resultStatus = res.status;
      if (res.status === 'added') {
        RokHarmonyEffects.hapticSuccess();
        this.store.bumpBotMeta();
      }
      const msg = res.status === 'added'
        ? RBL($r('app.string.u131_auto_suggest_added'))
        : (res.status === 'already_added'
          ? RBL($r('app.string.u131_auto_suggest_already'))
          : RBL($r('app.string.u131_auto_suggest_unavailable')));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, res.status === 'not_offered');
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.u131_auto_suggest_unavailable')),
        true
      );
    } finally {
      this.accepting = false;
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        RokIcon({ name: 'clock', iconSize: 16, color: RokColor.blueAccent })
        Text(RBL($r('app.string.u131_auto_suggest_title')))
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.blueAccent)
          .layoutWeight(1)
      }
      .width('100%')

      Text(this.titleText())
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.textPrimary)
        .wordBreak(WordBreak.BREAK_WORD)

      if (this.scheduleText().length > 0) {
        Text(this.scheduleText())
          .fontSize(12)
          .fontColor(RokColor.textSecondary)
      }

      if (this.resultStatus.length > 0) {
        Row({ space: 6 }) {
          RokIcon({
            name: this.resultStatus === 'not_offered' ? 'alert' : 'check',
            iconSize: 13,
            color: this.resultStatus === 'not_offered' ? RokColor.textTertiary : RokColor.success
          })
          Text(
            this.resultStatus === 'added'
              ? RBL($r('app.string.u131_auto_suggest_added'))
              : (this.resultStatus === 'already_added'
                ? RBL($r('app.string.u131_auto_suggest_already'))
                : RBL($r('app.string.u131_auto_suggest_unavailable')))
          )
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.resultStatus === 'not_offered' ? RokColor.textTertiary : RokColor.success)
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(this.resultStatus === 'not_offered' ? RokColor.inputBg : RokColor.successSoft)
        .borderRadius(12)
        .transition(RokHarmonyEffects.inlineCardTransition())
      } else {
        Button({ type: ButtonType.Capsule, stateEffect: true }) {
          Row({ space: 6 }) {
            if (this.accepting) {
              LoadingProgress().width(14).height(14).color(RokColor.accentText)
            } else {
              RokIcon({ name: 'plus', iconSize: 13, color: RokColor.accentText, weight: FontWeight.Bold })
            }
            Text(RBL($r('app.string.u131_auto_suggest_accept')))
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
          }
        }
        .width('100%')
        .height(36)
        .backgroundColor(RokColor.accent)
        .enabled(!this.accepting)
        .clickEffect(RokHarmonyEffects.tactileFirm())
        .onClick(() => {
          void this.handleAccept();
        })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width(this.maxInnerWidthVp)
    .padding(12)
    .backgroundColor(RokColor.cardBg)
    .borderRadius(15)
    .border({ width: 0.8, color: RokColor.cardBorder })
  }
}

@ComponentV2
export struct MessagePluginLinkCards {
  @Param links: Array<PluginUiLinkRef> = [];
  @Param maxInnerWidthVp: number = 260;
  @Event onOpenPluginLink: (ref: PluginUiLinkRef) => void = () => {};

  build() {
    Column({ space: 8 }) {
      Repeat<PluginUiLinkRef>(this.links)
        .each((ri: RepeatItem<PluginUiLinkRef>) => {
          Row({ space: 10 }) {
            Stack({ alignContent: Alignment.Center }) {
              RokIcon({
                name: ri.item.pluginId === 'coding-agents' ? 'terminal' : 'grid',
                iconSize: 18,
                color: RokColor.textPrimary
              })
            }
            .width(36)
            .height(36)
            .borderRadius(10)
            .backgroundColor(RokColor.inputBg)

            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(ri.item.pluginId === 'coding-agents'
                  ? RBL($r('app.string.plg_coding_card_title'))
                  : ri.item.pluginId)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                RokStatusBadge({
                  text: RBL($r('app.string.plg_experimental_tag')),
                  tone: 'neutral',
                  compact: true
                })
              }
              Text(
                ri.item.sessionId.length > 0
                  ? ('#' + ri.item.sessionId.slice(0, 14) + (ri.item.machineId.length > 0 ? (' · ' + ri.item.machineId) : ''))
                  : RBL($r('app.string.plg_coding_card_subtitle'))
              )
                .fontSize(11.5)
                .fontColor(RokColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
          }
          .width(this.maxInnerWidthVp)
          .padding(11)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(14)
          .border({ width: 0.8, color: RokColor.cardBorder })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.onOpenPluginLink(ri.item);
          })
        })
        .key((link: PluginUiLinkRef) => link.pluginId + ':' + link.sessionId + ':' + link.machineId)
    }
    .width(this.maxInnerWidthVp)
  }
}
