import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokIcon } from './RokIcon';

/**
 * The header of a pushed page: round back button, title, optional trailing action. These pages are
 * mounted both as navigation destinations and in the side stage of the split layout, so the header
 * belongs to the page instead of the NavDestination title bar. Modal sheets use the native
 * bindSheet `title` / `showClose` options instead of this header.
 */
@ComponentV2
export struct RokPageHeader {
  @Param title: string = '';
  @Param bottomPadding: number = 0;
  @Event onBack: () => void = () => {};
  @BuilderParam trailing: () => void = this.noTrailing;

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Builder
  private noTrailing() {
  }

  build() {
    Row({ space: 12 }) {
      Button({ type: ButtonType.Circle, stateEffect: true }) {
        RokIcon({ name: 'chevronLeft', iconSize: 20, color: RokColor.textPrimary, weight: FontWeight.Medium })
      }
      .width(40)
      .height(40)
      .backgroundColor(RokColor.cardBg)
      .border({ width: 0.8, color: RokColor.cardBorder })
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => this.onBack())

      Text(this.title)
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      this.trailing()
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 16, right: 16, top: Math.max(10, this.ui.avoidTopVp + 6), bottom: this.bottomPadding })
  }
}
