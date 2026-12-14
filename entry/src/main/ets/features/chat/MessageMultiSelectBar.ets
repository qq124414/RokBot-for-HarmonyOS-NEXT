import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';

@ComponentV2
export struct MessageMultiSelectBar {
  @Param selectedCount: number = 0;
  @Param totalDeletable: number = 0;
  @Param deleting: boolean = false;
  @Event onToggleSelectAll: () => void = () => {};
  @Event onCancel: () => void = () => {};
  @Event onDeleteSelected: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  private get isDark(): boolean { return this.ui.effectiveDark; }

  private allSelected(): boolean {
    return this.totalDeletable > 0 && this.selectedCount >= this.totalDeletable;
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button(RBL($r('app.string.cancel')), { type: ButtonType.Capsule, stateEffect: true })
          .height(34)
          .fontSize(13)
          .fontColor(RokColor.textSecondary)
          .backgroundColor(RokColor.inputBg)
          .padding({ left: 12, right: 12 })
          .enabled(!this.deleting)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.onCancel();
          })

        Button(
          this.allSelected()
            ? RBL($r('app.string.msgdel_clear_selection'))
            : RBL($r('app.string.msgdel_select_all')),
          { type: ButtonType.Capsule, stateEffect: true }
        )
          .height(34)
          .fontSize(13)
          .fontColor(RokColor.blueAccent)
          .backgroundColor(RokColor.blueTint)
          .padding({ left: 12, right: 12 })
          .enabled(!this.deleting && this.totalDeletable > 0)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.onToggleSelectAll();
          })

        Text(RBL($r('app.string.msgdel_selected_count_fmt'), String(this.selectedCount)))
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(RokColor.textPrimary)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .maxLines(1)
          .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))

        Button({ type: ButtonType.Capsule, stateEffect: true }) {
          Row({ space: 5 }) {
            if (this.deleting) {
              LoadingProgress().width(14).height(14).color('#FFFFFF')
            } else {
              RokIcon({ name: 'trash', iconSize: 14, color: '#FFFFFF' })
            }
            Text(RBL($r('app.string.msgdel_delete_btn_fmt'), String(this.selectedCount)))
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
        }
        .height(36)
        .padding({ left: 14, right: 14 })
        .backgroundColor(this.selectedCount > 0 ? RokColor.danger : RokColor.textTertiary)
        .enabled(!this.deleting && this.selectedCount > 0)
        .clickEffect(RokHarmonyEffects.tactileFirm())
        .onClick(() => {
          RokHarmonyEffects.hapticWarning();
          this.onDeleteSelected();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .backgroundColor(Color.Transparent)
      .backgroundEffect(RokHarmonyEffects.composerGlassEffect(this.isDark))
      .borderRadius(24)
      .border({ width: 0.6, color: RokColor.glassBorder })
      .shadow({ radius: 18, color: RokColor.glassShadow, offsetX: 0, offsetY: 4 })
    }
    .width('100%')
    .padding({
      left: 12,
      right: 12,
      top: 4,
      bottom: Math.max(10, this.ui.avoidBottomVp + 6)
    })
    .transition(RokHarmonyEffects.suggestionStripTransition())
  }
}
