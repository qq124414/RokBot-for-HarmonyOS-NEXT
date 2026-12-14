import { LengthMetrics } from '@kit.ArkUI';
import { TranscriptReactionItem } from '@rokbot/core';
import { RokAppStore } from '../../../state/RokAppStore';
import { RBL } from '../../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../../theme/RokHarmonyEffects';
import { RokColor } from '../../../theme/RokTheme';

interface AggregatedReactionPill {
  glyph: string;
  count: number;
  reactorIds: Array<string>;
}

@ComponentV2({ freezeWhenInactive: true })
export struct MessageReactionBadgesRow {
  @Param reactions: Array<TranscriptReactionItem> = [];
  @Param isUserBubble: boolean = false;
  @Param maxBubbleWidthVp: number = 300;

  private readonly store: RokAppStore = RokAppStore.getInstance();

  @Computed
  get aggregatedPills(): Array<AggregatedReactionPill> {
    const pills: Array<AggregatedReactionPill> = [];
    for (let i = 0; i < this.reactions.length; i++) {
      const r = this.reactions[i];
      const g = r.emoji.trim();
      if (g.length === 0) {
        continue;
      }
      let foundIdx = -1;
      for (let j = 0; j < pills.length; j++) {
        if (pills[j].glyph === g) {
          foundIdx = j;
          break;
        }
      }
      if (foundIdx >= 0) {
        pills[foundIdx].count += 1;
        if (r.by.trim().length > 0 && !pills[foundIdx].reactorIds.includes(r.by.trim())) {
          pills[foundIdx].reactorIds.push(r.by.trim());
        }
      } else {
        const ids: Array<string> = r.by.trim().length > 0 ? [r.by.trim()] : [];
        const pill: AggregatedReactionPill = {
          glyph: g,
          count: 1,
          reactorIds: ids
        };
        pills.push(pill);
      }
    }
    return pills;
  }

  private resolveReactorNames(ids: Array<string>): string {
    if (ids.length === 0) {
      return 'RokBot';
    }
    const names: Array<string> = [];
    const roster = this.store.agents;
    for (let i = 0; i < ids.length; i++) {
      const target = ids[i];
      let matched = '';
      for (let j = 0; j < roster.length; j++) {
        if (roster[j].id === target) {
          matched = roster[j].name;
          break;
        }
      }
      names.push(matched.length > 0 ? matched : target);
    }
    return names.join(', ');
  }

  @Builder
  private buildReactionBadge(item: AggregatedReactionPill) {
    Row({ space: 3 }) {
      Text(item.glyph)
        .fontSize(item.count > 1 ? 14 : 15)
        .textAlign(TextAlign.Center)

      if (item.count > 1) {
        Text(String(item.count))
          .fontSize(11.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.textSecondary)
          .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
      }
    }
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .height(30)
    .width(item.count > 1 ? undefined : 30)
    .padding(item.count > 1 ? { left: 8, right: 9 } : 0)
    .backgroundColor(RokColor.bubbleBotBg)
    .borderRadius(15)
    .border({ width: 2, color: RokColor.bgPrimary })
    .shadow({ radius: 6, color: RokColor.glassShadow, offsetX: 0, offsetY: 2 })
    .transition(RokHarmonyEffects.dynamicCapsuleTransition())
    .clickEffect(RokHarmonyEffects.tactileLight())
    .onClick(() => {
      RokHarmonyEffects.hapticTap();
      const who = this.resolveReactorNames(item.reactorIds);
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        RBL($r('app.string.b4_reaction_by_fmt'), who)
      );
    })
  }

  build() {
    if (this.aggregatedPills.length > 0) {
      if (this.aggregatedPills.length <= 4) {
        Row({ space: 4 }) {
          Repeat<AggregatedReactionPill>(this.aggregatedPills)
            .each((ri: RepeatItem<AggregatedReactionPill>) => {
              this.buildReactionBadge(ri.item);
            })
            .key((p: AggregatedReactionPill) => p.glyph + '_' + String(p.count))
        }
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      } else {
        Flex({
          wrap: FlexWrap.Wrap,
          justifyContent: this.isUserBubble ? FlexAlign.End : FlexAlign.Start,
          space: { main: LengthMetrics.vp(4), cross: LengthMetrics.vp(4) }
        }) {
          Repeat<AggregatedReactionPill>(this.aggregatedPills)
            .each((ri: RepeatItem<AggregatedReactionPill>) => {
              this.buildReactionBadge(ri.item);
            })
            .key((p: AggregatedReactionPill) => p.glyph + '_' + String(p.count))
        }
        .constraintSize({ maxWidth: this.maxBubbleWidthVp })
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
  }
}
