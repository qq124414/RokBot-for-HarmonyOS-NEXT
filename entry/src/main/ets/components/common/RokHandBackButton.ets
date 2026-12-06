import { getRokHandBackHost, IRokHandBackHost } from '../../state/RokComponentHostBridge';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';

/**
 * The one "hand the screen back" control. The chat card, the chat banner and the desktop page all
 * mount it, so they share the Store's handoff state and its single hand-back request: a tap on any
 * of them disables and then removes the others, and a rejected hand-back is reported, never hidden.
 */
@ComponentV2
export struct RokHandBackButton {
  @Param agentId: string = '';
  @Param label: string = '';
  @Param buttonHeight: number = 38;
  @Param textSize: number = 13;
  @Param stretch: boolean = false;
  @Event onHandedBack: () => void = () => {};

  private get store(): IRokHandBackHost { return getRokHandBackHost(); }

  private returning(): boolean {
    return this.store.boxHandoffs.get(this.agentId)?.returning === true;
  }

  private async handBack(): Promise<void> {
    if (this.agentId.length === 0) {
      return;
    }
    const uiContext = this.getUIContext();
    try {
      await this.store.handBackBox(this.agentId);
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
      RokHarmonyEffects.showSnackBar(
        uiContext,
        (err as Error).message || RBL($r('app.string.could_not_hand_back_the_screen')),
        true
      );
      return;
    }
    RokHarmonyEffects.hapticSuccess();
    RokHarmonyEffects.showSnackBar(uiContext, RBL($r('app.string.handed_back_bot_resuming')));
    this.onHandedBack();
  }

  build() {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
      Row({ space: 6 }) {
        if (this.returning()) {
          LoadingProgress()
            .width(this.textSize + 2)
            .height(this.textSize + 2)
            .color(Color.White)
        }
        Text(this.returning() ? RBL($r('app.string.returning')) : (this.label || RBL($r('app.string.hand_back_2'))))
          .fontSize(this.textSize)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .maxLines(1)
      }
      .justifyContent(FlexAlign.Center)
      .padding({ left: 12, right: 12 })
    }
    .width(this.stretch ? '100%' : 'auto')
    .height(this.buttonHeight)
    .backgroundColor('#16A34A')
    .enabled(!this.returning())
    .clickEffect(RokHarmonyEffects.tactileFirm())
    .onClick(() => {
      void this.handBack();
    })
  }
}
