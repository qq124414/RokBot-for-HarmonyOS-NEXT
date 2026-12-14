import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
// Full-screen "Bot 图标样式 / Bot Icon Style" page, 1:1 port of AvatarStyleActivity.java & RBAvatarStyle.m
// enhanced with HarmonyOS SDK 26 native ImmersiveMaterial, hdsEffect pointLight, and tactile physics.

import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import {
  findAvatarStyleInfo,
  normalizeAvatarStyle,
  ROKBOT_AVATAR_STYLES,
  RokBotStyleInfo
} from '../../components/common/RokBotAvatarData';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';

interface PreviewBotSpec {
  shape: string;
  color: string;
  mood: string;
  label: Resource;
}

const PREVIEW_BOTS: Array<PreviewBotSpec> = [
  { shape: 'blob', color: '#1084FE', mood: 'idle', label: $r('app.string.avatar_mood_idle') },
  { shape: 'cloud', color: '#9159FE', mood: 'thinking', label: $r('app.string.avatar_mood_thinking') },
  { shape: 'hex', color: '#FF6700', mood: 'working', label: $r('app.string.avatar_mood_working') },
  { shape: 'heart', color: '#FF309B', mood: 'happy', label: $r('app.string.avatar_mood_happy') }
];

@Builder
export function AvatarStyleRouteBuilder(): void {
  RokRouteDestination({ routeName: 'avatarStyle' }) {
    AvatarStylePage({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct AvatarStylePage {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local selectedStyle: string = 'chassis';

  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get appLanguage(): string { return this.ui.appLanguage; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    this.selectedStyle = normalizeAvatarStyle(this.store.settings.avatarStyle);
  }


  private currentInfo(): RokBotStyleInfo {
    return findAvatarStyleInfo(this.selectedStyle);
  }

  private selectStyle(styleId: string): void {
    const next = normalizeAvatarStyle(styleId);
    if (next === this.selectedStyle) {
      return;
    }
    this.selectedStyle = next;
    void this.store.setAvatarStyle(next);
  }

  build() {
    Column() {
      RokPageHeader({
        title: RBL($r('app.string.bot_icon_style')),
        bottomPadding: 10,
        onBack: () => this.onClose()
      })

      Scroll() {
        Column({ space: 16 }) {
          // 4-Bot Live Animated Preview Card (exact AvatarStyleActivity.java parity)
          Column({ space: 12 }) {
            Row({ space: 16 }) {
              Repeat<PreviewBotSpec>(PREVIEW_BOTS)
                .each((ri: RepeatItem<PreviewBotSpec>) => {
                Column({ space: 5 }) {
                  RokAvatar({
                    name: 'Bot' + String(ri.index),
                    avatarShape: ri.item.shape,
                    avatarColor: ri.item.color,
                    styleOverride: this.selectedStyle,
                    moodState: ri.item.mood,
                    interactivePoke: true,
                    avatarSize: 54
                  })
                  Text(RBL(ri.item.label))
                    .fontSize(11)
                    .fontColor(RokColor.textTertiary)
                }
                .alignItems(HorizontalAlign.Center)
              })
                .key((spec: PreviewBotSpec) => spec.shape + '_' + this.appLanguage)
            }
            .justifyContent(FlexAlign.Center)
            .width('100%')

            Column({ space: 3 }) {
              Text(RBL(this.currentInfo().label))
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .textAlign(TextAlign.Center)

              Text(RBL(this.currentInfo().desc))
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
                .textAlign(TextAlign.Center)
            }
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 22, bottom: 18 })
          .backgroundColor(RokColor.cardBg)
          .borderRadius(20)
          .border({ width: 0.8, color: RokColor.cardBorder })

          // Style Selection List
          Column({ space: 6 }) {
            SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.style')) }) })

            Column() {
              Repeat<RokBotStyleInfo>(ROKBOT_AVATAR_STYLES)
                .each((ri: RepeatItem<RokBotStyleInfo>) => {
                Column() {
                  Row({ space: 14 }) {
                    RokAvatar({
                      name: ri.item.id,
                      avatarShape: ri.item.previewShape,
                      avatarColor: ri.item.previewColor,
                      styleOverride: ri.item.id,
                      moodState: this.selectedStyle === ri.item.id ? 'happy' : 'idle',
                      running: this.selectedStyle === ri.item.id,
                      avatarSize: 42
                    })

                    Column({ space: 3 }) {
                      Text(
                        RBL(ri.item.label) +
                        (ri.item.id === 'chassis' ? RBL($r('app.string.default')) : '')
                      )
                        .fontSize(16)
                        .fontWeight(this.selectedStyle === ri.item.id ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor(RokColor.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })

                      Text(RBL(ri.item.desc))
                        .fontSize(13)
                        .fontColor(RokColor.textSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    if (this.selectedStyle === ri.item.id) {
                      RokIcon({
                        name: 'check',
                        iconSize: 20,
                        color: RokColor.accent, weight: FontWeight.Bold
                      })
                    } else {
                      Row().width(20).height(20)
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 68 })
                  .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                  .backgroundColor(
                    this.selectedStyle === ri.item.id ? RokColor.accentSoft : Color.Transparent
                  )
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    this.selectStyle(ri.item.id);
                  })

                  if (ri.index < ROKBOT_AVATAR_STYLES.length - 1) {
                    Row()
                      .width('100%')
                      .height(0.6)
                      .backgroundColor(RokColor.divider)
                      .margin({ left: 72 })
                  }
                }
                .width('100%')
              })
                .key((info: RokBotStyleInfo) => info.id + '_' + this.appLanguage + '_' + (this.selectedStyle === info.id ? '1' : '0'))
            }
            .width('100%')
            .backgroundColor(RokColor.cardBg)
            .borderRadius(20)
            .border({ width: 0.8, color: RokColor.cardBorder })
            .clip(true)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          Text(RBL($r('app.string.applies_to_every_bot_icon_in_the_app_the_bot')))
            .fontSize(12)
            .fontColor(RokColor.textTertiary)
            .lineHeight(18)
            .padding({ left: 4, right: 4 })
        }
        .width('100%')
        .padding({
          left: 16,
          right: 16,
          bottom: Math.max(28, this.avoidBottomVp + 16)
        })
      }
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
