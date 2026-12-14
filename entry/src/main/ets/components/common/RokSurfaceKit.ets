// Reusable HarmonyOS SDK 26 native ArkUI V2 surface primitives:
// circular icon buttons, left-aligned section headers, semantic status badges, and empty-state cards.
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { resolveSystemSymbol, RokIcon } from './RokIcon';

export type RokBadgeTone = 'neutral' | 'accent' | 'info' | 'success' | 'warning' | 'danger';

function badgeForegroundColor(tone: RokBadgeTone): ResourceColor {
  if (tone === 'accent') {
    return RokColor.accentText;
  }
  if (tone === 'info') {
    return RokColor.blueAccent;
  }
  if (tone === 'success') {
    return RokColor.success;
  }
  if (tone === 'warning') {
    return RokColor.warning;
  }
  if (tone === 'danger') {
    return RokColor.danger;
  }
  return RokColor.textSecondary;
}

function badgeBackgroundColor(tone: RokBadgeTone): ResourceColor {
  if (tone === 'accent') {
    return RokColor.accent;
  }
  if (tone === 'info') {
    return RokColor.blueTint;
  }
  if (tone === 'success') {
    return RokColor.successSoft;
  }
  if (tone === 'warning') {
    return RokColor.warningSoft;
  }
  if (tone === 'danger') {
    return RokColor.dangerSoft;
  }
  return RokColor.inputBg;
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokCircleIconButton {
  @Param iconName: string = 'refresh';
  @Param symbolRes: Resource | null = null;
  @Param buttonSize: number = 38;
  @Param iconSize: number = 17;
  @Param iconWeight: FontWeight = FontWeight.Medium;
  @Param iconColor: ResourceColor | null = null;
  @Param bgColor: ResourceColor | null = null;
  @Param strokeColor: ResourceColor | null = null;
  @Param highlighted: boolean = false;
  @Param glass: boolean = false;
  @Param loading: boolean = false;
  @Param pulse: boolean = false;
  @Param buttonEnabled: boolean = true;
  @Param badgeCount: number = 0;
  @Param badgeColor: ResourceColor | null = null;
  @Param showLiveDot: boolean = false;
  @Param liveDotColor: ResourceColor = '#10B981';
  @Event onTap: () => void = () => {};

  private resolvedSymbol(): Resource {
    return this.symbolRes !== null ? this.symbolRes : resolveSystemSymbol(this.iconName);
  }

  private resolvedIconColor(): ResourceColor {
    if (this.iconColor !== null) {
      return this.iconColor;
    }
    return this.highlighted ? RokColor.blueAccent : RokColor.textPrimary;
  }

  private resolvedBgColor(): ResourceColor {
    if (this.bgColor !== null) {
      return this.bgColor;
    }
    if (this.highlighted) {
      return RokColor.blueTint;
    }
    return this.glass ? RokColor.glassFloating : RokColor.cardBg;
  }

  private resolvedBorderColor(): ResourceColor {
    if (this.strokeColor !== null) {
      return this.strokeColor;
    }
    if (this.highlighted) {
      return RokColor.blueAccent;
    }
    return this.glass ? RokColor.glassBorder : RokColor.cardBorder;
  }

  private resolvedShadow(): ShadowOptions {
    if (this.glass) {
      return { radius: 18, color: RokColor.glassShadow, offsetX: 0, offsetY: 4 };
    }
    return { radius: 0, color: Color.Transparent };
  }

  @Builder
  private buildIconBody() {
    if (this.loading) {
      LoadingProgress()
        .width(this.iconSize)
        .height(this.iconSize)
        .color(this.highlighted ? RokColor.blueAccent : RokColor.textSecondary)
    } else {
      SymbolGlyph(this.resolvedSymbol())
        .fontSize(this.iconSize)
        .fontColor([this.resolvedIconColor()])
        .fontWeight(this.iconWeight)
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .symbolEffect(new PulseSymbolEffect(), this.pulse)
    }
  }

  @Builder
  private buildButton() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      this.buildIconBody()
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .backgroundColor(this.resolvedBgColor())
    .backdropBlur(this.glass ? 36 : 0)
    .border({
      width: this.highlighted ? 1.0 : (this.glass ? 0.6 : 0.8),
      color: this.resolvedBorderColor()
    })
    .shadow(this.resolvedShadow())
    .enabled(this.buttonEnabled && !this.loading)
    .opacity(this.buttonEnabled ? 1.0 : 0.48)
    .animation({ duration: 200, curve: Curve.EaseInOut })
    .clickEffect(RokHarmonyEffects.tactileLight())
    .onClick(() => {
      this.onTap();
    })
  }

  build() {
    // Native ArkUI Badge for count / live-dot overlays.
    if (this.badgeCount > 0) {
      Badge({
        count: this.badgeCount,
        maxCount: 99,
        position: BadgePosition.RightTop,
        style: {
          badgeSize: 16,
          fontSize: 10,
          fontWeight: FontWeight.Bold,
          color: '#FFFFFF',
          badgeColor: this.badgeColor !== null ? this.badgeColor : RokColor.blueAccent,
          borderWidth: 0,
          borderColor: Color.Transparent
        }
      }) {
        this.buildButton()
      }
    } else if (this.showLiveDot) {
      Badge({
        value: '',
        position: BadgePosition.RightTop,
        style: {
          badgeSize: 9,
          badgeColor: this.liveDotColor,
          borderWidth: 0,
          borderColor: Color.Transparent
        }
      }) {
        this.buildButton()
      }
    } else {
      this.buildButton()
    }
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokStatusBadge {
  @Param text: string = '';
  @Param iconName: string = '';
  @Param tone: RokBadgeTone = 'neutral';
  @Param pulse: boolean = false;
  @Param compact: boolean = false;

  build() {
    Row({ space: 4 }) {
      if (this.iconName.length > 0) {
        RokIcon({
          name: this.iconName,
          iconSize: this.compact ? 11 : 12,
          color: badgeForegroundColor(this.tone),
          weight: FontWeight.Medium,
          pulse: this.pulse
        })
      }
      if (this.text.length > 0) {
        Text(this.text)
          .fontSize(this.compact ? 11 : 11.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(badgeForegroundColor(this.tone))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .padding({
      left: this.compact ? 7 : 9,
      right: this.compact ? 7 : 9,
      top: this.compact ? 2 : 3.5,
      bottom: this.compact ? 2 : 3.5
    })
    .backgroundColor(badgeBackgroundColor(this.tone))
    .borderRadius(99)
    .animation({ duration: 180, curve: Curve.EaseInOut })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokEmptyStateCard {
  @Param iconName: string = 'sparkles';
  @Param iconColor: ResourceColor = RokColor.textSecondary;
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param actionLabel: string = '';
  @Event onAction: () => void = () => {};


  build() {
    Column({ space: 10 }) {
      Row() {
        RokIcon({ name: this.iconName, iconSize: 24, color: this.iconColor })
      }
      .width(48)
      .height(48)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.inputBg)
      .borderRadius(24)

      if (this.title.length > 0) {
        Text(this.title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.textPrimary)
          .textAlign(TextAlign.Center)
      }

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(13)
          .fontColor(RokColor.textSecondary)
          .textAlign(TextAlign.Center)
          .lineHeight(19)
      }

      if (this.actionLabel.length > 0) {
        Button(this.actionLabel, { type: ButtonType.Capsule, stateEffect: true })
          .height(36)
          .padding({ left: 18, right: 18 })
          .fontSize(13.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.accentText)
          .backgroundColor(RokColor.accent)
          .margin({ top: 4 })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 20, right: 20, top: 24, bottom: 24 })
    .backgroundColor(RokColor.cardBg)
    .borderRadius(18)
    .border({ width: 0.8, color: RokColor.cardBorder })
    .transition(RokHarmonyEffects.inlineCardTransition())
  }
}
