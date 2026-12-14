import { AccessibilitySelectedType, Chip, ChipSize, LengthMetrics } from '@kit.ArkUI';
import {
  normalizeFormResolution,
  TranscriptAutomationRef,
  TranscriptEntry,
  UserFormFieldSpec
} from '@rokbot/core';
import { RokHandBackButton } from '../../../components/common/RokHandBackButton';
import { RokIcon } from '../../../components/common/RokIcon';
import { ActiveSheetKind } from '../../../state/RokAppStore';
import { RokUiStateV2 } from '../../../state/RokUiStateV2';
import { RBL } from '../../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../../theme/RokHarmonyEffects';
import { RokColor } from '../../../theme/RokTheme';

export function resolveStructuredCardBadgeText(cardKind: string): string {
  if (cardKind === 'email-draft') return RBL($r('app.string.email_draft'));
  if (cardKind === 'slack-draft' || cardKind === 'imessage-draft' || cardKind === 'meeting-chat-draft') {
    return RBL($r('app.string.message_draft'));
  }
  if (cardKind === 'widget') return RBL($r('app.string.question'));
  if (cardKind === 'cursor-agent') return RBL($r('app.string.cloud_agent'));
  if (cardKind === 'user-form') {
    return RBL($r('app.string.form_request'));
  }
  if (cardKind === 'secret-request' || cardKind === 'credential-request') {
    return RBL($r('app.string.vault_credential'));
  }
  if (cardKind === 'box-handoff') {
    return RBL($r('app.string.screen_handoff'));
  }
  if (cardKind.includes('connector')) return RBL($r('app.string.connector_2'));
  return '';
}

@ComponentV2
export struct MessageStructuredHeaderCard {
  @Param badgeText: string = '';
  @Param cardTitle: string = '';
  @Param cardMeta: string = '';
  @Param maxInnerWidthVp: number = 260;

  build() {
    Column({ space: 3 }) {
      Text(this.badgeText)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.blueAccent)
      if (this.cardTitle.length > 0) {
        Text(this.cardTitle)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.textPrimary)
          .wordBreak(WordBreak.BREAK_WORD)
      }
      if (this.cardMeta.length > 0) {
        Text(this.cardMeta)
          .fontSize(12)
          .fontColor(RokColor.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width(this.maxInnerWidthVp)
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor(RokColor.cardBg)
    .borderRadius(12)
    .border({ width: 0.6, color: RokColor.cardBorder })
  }
}

@ComponentV2
export struct MessageQuestionWidgetCard {
  @Param options: Array<string> = [];
  @Param respondedValue: string = '';
  @Param maxInnerWidthVp: number = 260;
  @Event onSelectOption: (answerText: string) => void = () => {};

  build() {
    Column({ space: 6 }) {
      if (this.respondedValue.length > 0) {
        Row({ space: 6 }) {
          RokIcon({ name: 'check', iconSize: 13, color: RokColor.success })
          Text(RBL($r('app.string.selected')) + this.respondedValue)
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(RokColor.success)
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(RokColor.successSoft)
        .borderRadius(12)
        .transition(RokHarmonyEffects.inlineCardTransition())
      } else {
        // Native Button (press state, font scaling, two-line labels) in the card's own colors and type size,
        // so options read like the rest of the card instead of the system's blue default.
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
          Repeat<string>(this.options)
            .each((optItem: RepeatItem<string>) => {
              Button(optItem.item, {
                type: ButtonType.ROUNDED_RECTANGLE,
                buttonStyle: ButtonStyleMode.NORMAL,
                controlSize: ControlSize.SMALL
              })
                .labelStyle({ maxLines: 2, overflow: TextOverflow.Ellipsis })
                .fontSize(14)
                .fontWeight(FontWeight.Regular)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .height('auto')
                .constraintSize({ minHeight: 34, maxWidth: this.maxInnerWidthVp })
                .onClick(() => {
                  this.onSelectOption(optItem.item);
                })
            })
            .key((opt: string, optIdx: number) => String(optIdx) + '_' + opt + '_' + this.respondedValue)
        }
        .width(this.maxInnerWidthVp)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width(this.maxInnerWidthVp)
  }
}

@ComponentV2
export struct MessageSecretRequestCard {
  @Param entry: TranscriptEntry = {
    id: '', seq: 0, agentId: '', senderName: '', senderAgentId: '', role: 'assistant',
    text: '', reasoningText: '', streaming: false, status: 'sent', replyToId: '',
    replyPreview: '', timestampMs: 0, attachments: [], toolCalls: [], canvases: [], automations: []
  };
  @Param secretDraftValue: string = '';
  @Param submittingSecret: boolean = false;
  @Param maxInnerWidthVp: number = 260;
  @Event onDraftChange: (val: string) => void = () => {};
  @Event onSubmitSecret: (approved: boolean) => void = () => {};
  @Event onOpenSheet: (sheet: ActiveSheetKind) => void = () => {};

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        RokIcon({
          name: (this.entry.secretProvided || this.entry.credentialResolved) ? 'check' : 'lock',
          iconSize: 16,
          color: (this.entry.secretProvided || this.entry.credentialResolved)
            ? RokColor.success
            : RokColor.blueAccent
        })
        Text(
          this.entry.secretLabel ||
          this.entry.secretName ||
          this.entry.cardTitle ||
          RBL($r('app.string.credential_requested'))
        )
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.textPrimary)
          .layoutWeight(1)

        Text(RBL($r('app.string.vault')))
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(RokColor.blueAccent)
          .onClick(() => this.onOpenSheet('vault'))
      }
      .width('100%')

      if (this.entry.secretDescription && this.entry.secretDescription.length > 0) {
        Text(this.entry.secretDescription)
          .fontSize(12.5)
          .fontColor(RokColor.textSecondary)
          .wordBreak(WordBreak.BREAK_WORD)
      }

      if (this.entry.secretProvided || this.entry.credentialResolved) {
        Text(RBL($r('app.string.encrypted_in_vault_and_provided_to_bot')))
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(RokColor.success)
      } else {
        TextInput({
          placeholder: RBL($r('app.string.enter_password_token_or_secret')),
          text: this.secretDraftValue
        })
          .type(InputType.Password)
          .height(42)
          .fontSize(14)
          .fontColor(RokColor.textPrimary)
          .backgroundColor(RokColor.inputBg)
          .borderRadius(12)
          .onChange((val: string) => {
            this.onDraftChange(val);
          })

        Row({ space: 8 }) {
          if (this.entry.cardKind === 'credential-request') {
            Button(RBL($r('app.string.deny')))
              .height(36)
              .fontSize(13)
              .fontColor(RokColor.danger)
              .backgroundColor(RokColor.dangerSoft)
              .borderRadius(18)
              .enabled(!this.submittingSecret)
              .onClick(() => {
                this.onSubmitSecret(false);
              })
          }
          Button(this.submittingSecret ? RBL($r('app.string.saving_2')) : RBL($r('app.string.save_to_vault')))
            .layoutWeight(1)
            .height(36)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .borderRadius(18)
            .enabled(!this.submittingSecret &&
              (this.entry.cardKind === 'credential-request' || this.secretDraftValue.trim().length > 0))
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .onClick(() => {
              this.onSubmitSecret(true);
            })
        }
        .width('100%')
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
export struct MessageUserFormCard {
  @Param fields: Array<UserFormFieldSpec> = [];
  @Param formResolution: string = '';
  @Param formDraftValues: Record<string, string> = {};
  @Param submittingForm: boolean = false;
  @Param maxInnerWidthVp: number = 260;
  @Event onFieldChange: (fieldId: string, val: string) => void = () => {};
  @Event onResolveForm: (resolution: string) => void = () => {};
  @Event onOpenComputer: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  private resolvedState(): string {
    return normalizeFormResolution(this.formResolution);
  }

  private resolveFormInputType(field: UserFormFieldSpec): InputType {
    const ft = field.fieldType.trim().toLowerCase();
    if (field.secret || ft === 'password') return InputType.Password;
    if (ft === 'email') return InputType.Email;
    if (ft === 'tel' || ft === 'phone') return InputType.PhoneNumber;
    if (ft === 'number') return InputType.Number;
    if (ft === 'url') return InputType.URL;
    return InputType.Normal;
  }

  build() {
    Column({ space: 10 }) {
      if (this.resolvedState().length > 0) {
        Row({ space: 8 }) {
          SymbolGlyph(
            this.resolvedState() === 'submitted'
              ? $r('sys.symbol.checkmark_circle_fill')
              : (this.resolvedState() === 'fill_failed'
                ? $r('sys.symbol.exclamationmark_circle_fill')
                : (this.resolvedState() === 'escalated'
                  ? $r('sys.symbol.display')
                  : (this.resolvedState() === 'dismissed'
                    ? $r('sys.symbol.xmark')
                    : $r('sys.symbol.checkmark_circle_fill'))))
          )
            .fontSize(15)
            .fontColor([
              this.resolvedState() === 'submitted'
                ? RokColor.success
                : (this.resolvedState() === 'fill_failed'
                  ? RokColor.warning
                  : (this.resolvedState() === 'escalated'
                    ? RokColor.blueAccent
                    : RokColor.textSecondary))
            ])
          Text(
            this.resolvedState() === 'submitted'
              ? RBL($r('app.string.form_submitted'))
              : (this.resolvedState() === 'fill_failed'
                ? RBL($r('app.string.form_submitted_verifying'))
                : (this.resolvedState() === 'escalated'
                  ? RBL($r('app.string.form_escalated_to_desktop'))
                  : (this.resolvedState() === 'dismissed'
                    ? RBL($r('app.string.form_dismissed'))
                    : RBL($r('app.string.form_handled')))))
          )
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(
              this.resolvedState() === 'submitted'
                ? RokColor.success
                : (this.resolvedState() === 'fill_failed'
                  ? RokColor.warning
                  : (this.resolvedState() === 'escalated'
                    ? RokColor.blueAccent
                    : RokColor.textSecondary))
            )
            .layoutWeight(1)
            .wordBreak(WordBreak.BREAK_WORD)

          if (this.resolvedState() === 'fill_failed') {
            Button({ type: ButtonType.Capsule, stateEffect: true }) {
              Text(RBL($r('app.string.view_remote_screen_short')))
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.blueAccent)
            }
            .height(26)
            .padding({ left: 10, right: 10 })
            .backgroundColor(RokColor.blueTint)
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.ui.autoOpenComputerViewer = true;
              this.onOpenComputer();
            })
          }
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .backgroundColor(
          this.resolvedState() === 'submitted'
            ? RokColor.successSoft
            : (this.resolvedState() === 'fill_failed'
              ? RokColor.warningSoft
              : (this.resolvedState() === 'escalated'
                ? RokColor.blueTint
                : RokColor.inputBg))
        )
        .borderRadius(12)
      } else {
        Repeat<UserFormFieldSpec>(this.fields)
          .each((fItem: RepeatItem<UserFormFieldSpec>) => {
            Column({ space: 5 }) {
              Text(fItem.item.label + (fItem.item.required ? ' *' : ''))
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textSecondary)

              if (fItem.item.fieldType === 'select' && fItem.item.options.length > 0) {
                // Native selection chips: the system draws the selected state.
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                  Repeat<string>(fItem.item.options)
                    .each((oItem: RepeatItem<string>) => {
                      Chip({
                        label: {
                          text: oItem.item,
                          fontSize: 13,
                          fontColor: RokColor.textPrimary,
                          activatedFontColor: RokColor.accentText
                        },
                        backgroundColor: RokColor.inputBg,
                        activatedBackgroundColor: RokColor.accent,
                        size: ChipSize.SMALL,
                        allowClose: false,
                        enabled: !this.submittingForm,
                        activated: this.formDraftValues[fItem.item.id] === oItem.item,
                        accessibilitySelectedType: AccessibilitySelectedType.CHECKED,
                        onClicked: () => {
                          this.onFieldChange(fItem.item.id, oItem.item);
                        }
                      })
                    })
                    .key((opt: string) => fItem.item.id + '_' + opt + '_' + (this.formDraftValues[fItem.item.id] === opt ? '1' : '0'))
                }
              } else if (fItem.item.fieldType === 'boolean') {
                Row() {
                  Text(fItem.item.placeholder || fItem.item.label)
                    .fontSize(13)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.formDraftValues[fItem.item.id] === 'true' })
                    .selectedColor(RokColor.accent)
                    .enabled(!this.submittingForm)
                    .onChange((isOn: boolean) => {
                      this.onFieldChange(fItem.item.id, isOn ? 'true' : 'false');
                    })
                }
                .width('100%')
              } else if (fItem.item.fieldType === 'textarea') {
                TextArea({
                  placeholder: fItem.item.placeholder.length > 0 ? fItem.item.placeholder : fItem.item.label,
                  text: this.formDraftValues[fItem.item.id] ?? ''
                })
                  .height(78)
                  .fontSize(13.5)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(10)
                  .enabled(!this.submittingForm)
                  .onChange((val: string) => {
                    this.onFieldChange(fItem.item.id, val);
                  })
              } else {
                TextInput({
                  placeholder: fItem.item.placeholder.length > 0 ? fItem.item.placeholder : fItem.item.label,
                  text: this.formDraftValues[fItem.item.id] ?? ''
                })
                  .type(this.resolveFormInputType(fItem.item))
                  .showPasswordIcon(fItem.item.secret || fItem.item.fieldType === 'password')
                  .enableAutoFill(true)
                  .enterKeyType(
                    fItem.index === (this.fields.length - 1)
                      ? EnterKeyType.Send
                      : EnterKeyType.Next
                  )
                  .height(40)
                  .fontSize(13.5)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(10)
                  .enabled(!this.submittingForm)
                  .onChange((val: string) => {
                    this.onFieldChange(fItem.item.id, val);
                  })
                  .onSubmit(() => {
                    if (fItem.index === (this.fields.length - 1)) {
                      this.onResolveForm('submitted');
                    }
                  })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          })
          .key((field: UserFormFieldSpec) => field.id)

        Row({ space: 8 }) {
          Button(RBL($r('app.string.skip')), { type: ButtonType.Capsule, stateEffect: true })
            .height(36)
            .fontSize(13)
            .fontColor(RokColor.textSecondary)
            .backgroundColor(RokColor.inputBg)
            .enabled(!this.submittingForm)
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.onResolveForm('dismissed');
            })

          Button({ type: ButtonType.Capsule, stateEffect: true }) {
            Row({ space: 6 }) {
              if (this.submittingForm) {
                LoadingProgress()
                  .width(14)
                  .height(14)
                  .color(RokColor.accentText)
              }
              Text(this.submittingForm ? RBL($r('app.string.submitting')) : RBL($r('app.string.submit')))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.accentText)
            }
          }
          .layoutWeight(1)
          .height(36)
          .backgroundColor(RokColor.accent)
          .enabled(!this.submittingForm)
          .clickEffect(RokHarmonyEffects.tactileFirm())
          .onClick(() => {
            this.onResolveForm('submitted');
          })
        }
        .width('100%')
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
export struct MessageBoxHandoffCard {
  @Param agentId: string = '';
  @Param instruction: string = '';
  @Param pending: boolean = false;
  @Param maxInnerWidthVp: number = 260;
  @Event onOpenComputer: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        RokIcon({
          name: 'monitor',
          iconSize: 17,
          color: this.pending ? RokColor.warning : RokColor.success
        })
        Text(
          this.pending
            ? RBL($r('app.string.remote_desktop_handoff'))
            : RBL($r('app.string.screen_handed_back'))
        )
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.textPrimary)
          .layoutWeight(1)
      }
      .width('100%')

      if (this.instruction.length > 0) {
        Text(this.instruction)
          .fontSize(13)
          .lineHeight(18.5)
          .fontColor(RokColor.textSecondary)
          .wordBreak(WordBreak.BREAK_WORD)
      }

      if (this.pending) {
        Row({ space: 8 }) {
          Button(RBL($r('app.string.open_remote_screen')))
            .layoutWeight(1)
            .height(38)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .borderRadius(19)
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .onClick(() => {
              this.ui.autoOpenComputerViewer = true;
              this.onOpenComputer();
            })

          RokHandBackButton({ agentId: this.agentId })
        }
        .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width(this.maxInnerWidthVp)
    .padding(12)
    .backgroundColor(RokColor.cardBg)
    .borderRadius(15)
    .border({
      width: 1,
      color: this.pending ? RokColor.warning : RokColor.cardBorder
    })
  }
}

@ComponentV2
export struct MessageAutomationRerunList {
  @Param automations: Array<TranscriptAutomationRef> = [];
  @Param maxInnerWidthVp: number = 260;
  @Event onOpenAutomations: () => void = () => {};
  @Event onRerunAutomation: (automationId: string) => void = () => {};

  build() {
    Column({ space: 8 }) {
      Repeat<TranscriptAutomationRef>(this.automations)
        .each((autoRef: RepeatItem<TranscriptAutomationRef>) => {
          Row({ space: 10 }) {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.clock'))
                .fontSize(17)
                .fontColor([RokColor.blueAccent])
              Column({ space: 2 }) {
                Text(autoRef.item.title || RBL($r('app.string.automation')))
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (autoRef.item.scheduleText.length > 0) {
                  Text(autoRef.item.scheduleText)
                    .fontSize(11.5)
                    .fontColor(RokColor.textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .layoutWeight(1)
            .onClick(() => {
              RokHarmonyEffects.hapticTap();
              this.onOpenAutomations();
            })

            Button(RBL($r('app.string.run_now')))
              .height(32)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.inputBg)
              .borderRadius(16)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => this.onRerunAutomation(autoRef.item.automationId))
          }
          .width(this.maxInnerWidthVp)
          .padding(10)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(14)
          .border({ width: 0.6, color: RokColor.cardBorder })
        })
        .key((autoItem: TranscriptAutomationRef) => autoItem.automationId + '::' + autoItem.title + '::' + autoItem.scheduleText)
    }
    .width(this.maxInnerWidthVp)
  }
}
