import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { CustomPhraseItem, SuggestionSettings } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokCircleIconButton } from '../../components/common/RokSurfaceKit';

@Builder
export function SuggestionSettingsRouteBuilder(): void {
  RokRouteDestination({ routeName: 'suggestions' }) {
    SuggestionSettingsSheet({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct SuggestionSettingsSheet {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local settings: SuggestionSettings = {
    enabled: true,
    aiEnabled: true,
    completionEnabled: true,
    learningEnabled: true,
    localCompletionEnabled: true
  };
  @Local phrases: Array<CustomPhraseItem> = [];
  @Local newPhraseText: string = '';
  @Local editingPhraseId: string = '';
  @Local statusNotice: string = '';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadAll();
  }


  private async reloadAll(): Promise<void> {
    try {
      const core = this.store.requireCore();
      this.settings = await core.getSuggestionSettings();
      this.phrases = await core.listCustomPhrases();
    } catch {
      // Keep defaults
    }
  }

  private bumpSuggestionSettingsRev(): void {
    this.ui.suggestionSettingsRev = this.ui.suggestionSettingsRev + 1;
  }

  private updateSettingsImmutable(
    enabled: boolean,
    aiEnabled: boolean,
    completionEnabled: boolean,
    learningEnabled: boolean,
    localCompletionEnabled: boolean
  ): void {
    this.settings = {
      enabled: enabled,
      aiEnabled: aiEnabled,
      completionEnabled: completionEnabled,
      learningEnabled: learningEnabled,
      localCompletionEnabled: localCompletionEnabled
    };
    void this.persistToggle();
  }

  private async persistToggle(): Promise<void> {
    await this.store.requireCore().saveSuggestionSettings(this.settings);
    this.bumpSuggestionSettingsRev();
  }

  private async submitPhrase(): Promise<void> {
    const trimmed = this.newPhraseText.trim();
    if (trimmed.length === 0) {
      return;
    }
    this.phrases = await this.store.requireCore().saveCustomPhrase(this.editingPhraseId, trimmed);
    this.newPhraseText = '';
    this.editingPhraseId = '';
    this.bumpSuggestionSettingsRev();
  }

  private async movePhrase(index: number, delta: number): Promise<void> {
    const target = index + delta;
    if (target < 0 || target >= this.phrases.length) {
      return;
    }
    const copy: Array<CustomPhraseItem> = [];
    for (let i = 0; i < this.phrases.length; i++) {
      copy.push(this.phrases[i]);
    }
    const tmp = copy[index];
    copy[index] = copy[target];
    copy[target] = tmp;
    this.phrases = copy;

    const orderedIds: Array<string> = [];
    for (let i = 0; i < copy.length; i++) {
      orderedIds.push(copy[i].id);
    }
    this.phrases = await this.store.requireCore().reorderCustomPhrases(orderedIds);
    this.bumpSuggestionSettingsRev();
  }

  private promptClearHabits(): void {
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.clear_learned_habits')),
      message: RBL($r('app.string.clear_all_learned_input_habits_across_bots_y')),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.clear')),
        fontColor: RokColor.danger,
        action: () => {
          void this.clearHabits();
        }
      }
    });
  }

  private async clearHabits(): Promise<void> {
    const ok = await this.store.requireCore().clearLearnedHabits();
    if (ok) {
      this.bumpSuggestionSettingsRev();
    }
    this.statusNotice = ok
      ? RBL($r('app.string.cleared_learned_habit_history'))
      : RBL($r('app.string.could_not_clear_learned_habits'));
  }

  build() {
    Column({ space: 12 }) {
      RokPageHeader({ title: RBL($r('app.string.input_suggestions')), onBack: () => this.onClose() })

      Scroll() {
        Column({ space: 14 }) {
          // Core Switches
          Column({ space: 12 }) {
            Row() {
              Text(RBL($r('app.string.enable_suggestion_bar')))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.enabled })
                .selectedColor(RokColor.accent)
                .onChange((v: boolean) => {
                  this.updateSettingsImmutable(
                    v,
                    this.settings.aiEnabled,
                    this.settings.completionEnabled,
                    this.settings.learningEnabled,
                    this.settings.localCompletionEnabled
                  );
                })
            }
            .width('100%')

            Row() {
              Text(RBL($r('app.string.ai_generated_suggestions')))
                .fontSize(15)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.aiEnabled })
                .selectedColor(RokColor.accent)
                .onChange((v: boolean) => {
                  this.updateSettingsImmutable(
                    this.settings.enabled,
                    v,
                    this.settings.completionEnabled,
                    this.settings.learningEnabled,
                    this.settings.localCompletionEnabled
                  );
                })
            }
            .width('100%')

            Row() {
              Text(RBL($r('app.string.inline_completion')))
                .fontSize(15)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.completionEnabled })
                .selectedColor(RokColor.accent)
                .onChange((v: boolean) => {
                  this.updateSettingsImmutable(
                    this.settings.enabled,
                    this.settings.aiEnabled,
                    v,
                    this.settings.learningEnabled,
                    this.settings.localCompletionEnabled
                  );
                })
            }
            .width('100%')
          }
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 1, color: RokColor.cardBorder })

          // Personalization Section (iOS parity)
          Column({ space: 12 }) {
            SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.personalization')) }) })

            Row() {
              Column({ space: 2 }) {
                Text(RBL($r('app.string.learn_from_my_habits')))
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                Text(RBL($r('app.string.surface_frequent_prompts_per_bot')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.learningEnabled })
                .selectedColor(RokColor.accent)
                .onChange((v: boolean) => {
                  this.updateSettingsImmutable(
                    this.settings.enabled,
                    this.settings.aiEnabled,
                    this.settings.completionEnabled,
                    v,
                    this.settings.localCompletionEnabled
                  );
                })
            }
            .width('100%')

            Row() {
              Column({ space: 2 }) {
                Text(RBL($r('app.string.local_completion')))
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                Text(RBL($r('app.string.offline_draft_matching_without_network_calls')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.localCompletionEnabled })
                .selectedColor(RokColor.accent)
                .onChange((v: boolean) => {
                  this.updateSettingsImmutable(
                    this.settings.enabled,
                    this.settings.aiEnabled,
                    this.settings.completionEnabled,
                    this.settings.learningEnabled,
                    v
                  );
                })
            }
            .width('100%')

            Button(RBL($r('app.string.clear_learned_habits')))
              .width('100%')
              .height(38)
              .fontSize(13)
              .fontColor(RokColor.danger)
              .backgroundColor(RokColor.dangerSoft)
              .borderRadius(12)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                this.promptClearHabits();
              })

            if (this.statusNotice.length > 0) {
              Text(this.statusNotice)
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 1, color: RokColor.cardBorder })

          // Custom Phrases CRUD + Reorder
          Column({ space: 10 }) {
            SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.custom_phrases_synced_with_host')) }) })

            Row({ space: 8 }) {
              TextInput({
                placeholder: RBL($r('app.string.add_a_custom_phrase')),
                text: this.newPhraseText
              })
                .layoutWeight(1)
                .height(40)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(10)
                .onChange((v: string) => { this.newPhraseText = v; })

              Button(this.editingPhraseId.length > 0 ? RBL($r('app.string.update')) : RBL($r('app.string.add')))
                .height(40)
                .fontSize(13)
                .fontColor(RokColor.accentText)
                .backgroundColor(RokColor.accent)
                .borderRadius(10)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  void this.submitPhrase();
                })
            }
            .width('100%')

            Repeat<CustomPhraseItem>(this.phrases)
              .each((ri: RepeatItem<CustomPhraseItem>) => {
              Row({ space: 8 }) {
                Text(ri.item.text)
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                  .layoutWeight(1)
                  .maxLines(2)
                  .onClick(() => {
                    this.editingPhraseId = ri.item.id;
                    this.newPhraseText = ri.item.text;
                  })

                RokCircleIconButton({
                  iconName: 'arrowUp',
                  buttonSize: 30,
                  iconSize: 14,
                  iconColor: RokColor.textSecondary,
                  bgColor: RokColor.inputBg,
                  strokeColor: Color.Transparent,
                  buttonEnabled: ri.index > 0,
                  onTap: () => { void this.movePhrase(ri.index, -1); }
                })

                RokCircleIconButton({
                  iconName: 'arrowDown',
                  buttonSize: 30,
                  iconSize: 14,
                  iconColor: RokColor.textSecondary,
                  bgColor: RokColor.inputBg,
                  strokeColor: Color.Transparent,
                  buttonEnabled: ri.index < this.phrases.length - 1,
                  onTap: () => { void this.movePhrase(ri.index, 1); }
                })

                RokCircleIconButton({
                  iconName: 'trash',
                  buttonSize: 30,
                  iconSize: 14,
                  iconColor: RokColor.danger,
                  bgColor: RokColor.dangerSoft,
                  strokeColor: Color.Transparent,
                  onTap: () => {
                    void this.store.requireCore().deleteCustomPhrase(ri.item.id).then((next) => {
                      this.phrases = next;
                      this.bumpSuggestionSettingsRev();
                    });
                  }
                })
              }
              .width('100%')
              .padding(10)
              .backgroundColor(RokColor.bgPrimary)
              .borderRadius(12)
              .border({ width: 1, color: RokColor.cardBorder })
            })
              .key((ph: CustomPhraseItem, idx: number) => ph.id + '_' + ph.text + '_' + String(idx))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 1, color: RokColor.cardBorder })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: Math.max(28, this.avoidBottomVp + 16) })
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
