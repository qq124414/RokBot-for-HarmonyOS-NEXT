import { UserProfileData } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import { pickAvatarDataUrl } from '../../components/common/RokAvatarPhoto';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokPageHeader } from '../../components/common/RokPageHeader';

@Builder
export function ProfileRouteBuilder(): void {
  RokRouteDestination({ routeName: 'profile' }) {
    ProfileSheet({
      onSaved: () => {
        RokAppStore.getInstance().notify();
      },
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct ProfileSheet {
  @Event onSaved: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local userName: string = '';
  @Local hostName: string = '';
  @Local avatarDataUrl: string = '';
  @Local saving: boolean = false;
  @Local statusMessage: string = '';
  @Local passwordExpanded: boolean = false;
  @Local currentPassword: string = '';
  @Local newPassword: string = '';
  @Local changingPassword: boolean = false;
  @Local passwordError: string = '';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    this.userName = this.store.profile.userName;
    this.hostName = this.store.profile.hostName;
    this.avatarDataUrl = this.store.profile.avatarDataUrl;
  }


  private async pickAvatarPhoto(): Promise<void> {
    const picked = await pickAvatarDataUrl();
    if (picked.length > 0) {
      this.avatarDataUrl = picked;
    }
  }

  private async saveProfile(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    const next: UserProfileData = {
      userName: this.userName.trim() || 'RokBot User',
      hostName: this.hostName.trim() || 'RokBot Host',
      avatarStyle: this.store.settings.avatarStyle,
      avatarDataUrl: this.avatarDataUrl
    };
    const ok = await this.store.requireCore().saveUserProfile(next);
    this.saving = false;
    if (ok) {
      this.store.updateUserProfileOptimistic(next);
      this.onSaved();
      this.onClose();
    } else {
      this.statusMessage = RBL($r('app.string.could_not_save_profile'));
    }
  }

  private async submitPasswordChange(): Promise<void> {
    if (this.changingPassword) {
      return;
    }
    if (this.currentPassword.length === 0 || this.newPassword.length < 8) {
      this.passwordError = RBL($r('app.string.password_too_short_error'));
      return;
    }
    this.changingPassword = true;
    this.passwordError = '';
    try {
      const ok = await this.store.requireCore().changeAccountPassword(this.currentPassword, this.newPassword);
      if (!ok) {
        this.passwordError = RBL($r('app.string.password_too_short_error'));
      } else {
        this.currentPassword = '';
        this.newPassword = '';
        this.passwordExpanded = false;
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.password_updated_toast')));
      }
    } catch (err) {
      this.passwordError = (err as Error).message || RBL($r('app.string.password_too_short_error'));
    } finally {
      this.changingPassword = false;
    }
  }

  build() {
    Column() {
      RokPageHeader({ title: RBL($r('app.string.profile')), bottomPadding: 10, onBack: () => this.onClose() })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 12 }) {
            Column({ space: 10 }) {
              RokAvatar({
                name: this.userName,
                avatarDataUrl: this.avatarDataUrl,
                isUser: true,
                avatarSize: 84
              })
              Text(RBL($r('app.string.tap_avatar_to_change')))
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .onClick(() => {
              void this.pickAvatarPhoto();
            })

            Column({ space: 6 }) {
              Text(RBL($r('app.string.display_name')))
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textSecondary)
              TextInput({ placeholder: RBL($r('app.string.display_name')), text: this.userName })
                .height(46)
                .fontSize(15)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(14)
                .onChange((v: string) => { this.userName = v; })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 6 }) {
              Text(RBL($r('app.string.host_title')))
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textSecondary)
              TextInput({ placeholder: 'RokBot Host', text: this.hostName })
                .height(46)
                .fontSize(15)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(14)
                .onChange((v: string) => { this.hostName = v; })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.8, color: RokColor.cardBorder })

          if (this.statusMessage.length > 0) {
            Text(this.statusMessage)
              .fontSize(13)
              .fontColor(RokColor.danger)
          }

          Button(this.saving ? RBL($r('app.string.saving_3')) : RBL($r('app.string.save_profile')))
            .width('100%')
            .height(46)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .borderRadius(23)
            .onClick(() => {
              void this.saveProfile();
            })

          if (this.avatarDataUrl.length > 0) {
            Button(RBL($r('app.string.remove_photo')))
              .width('100%')
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(22)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .onClick(() => {
                this.avatarDataUrl = '';
              })
          }

          Column({ space: 10 }) {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.lock_shield'))
                .fontSize(18)
                .fontColor([RokColor.textSecondary])
              Text(RBL($r('app.string.change_password_title')))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
              SymbolGlyph(this.passwordExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .fontSize(15)
                .fontColor([RokColor.textTertiary])
            }
            .width('100%')
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.passwordExpanded = !this.passwordExpanded;
              this.passwordError = '';
            })

            if (this.passwordExpanded) {
              Column({ space: 10 }) {
                TextInput({
                  placeholder: RBL($r('app.string.current_password_placeholder')),
                  text: this.currentPassword
                })
                  .type(InputType.Password)
                  .height(44)
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(12)
                  .onChange((v: string) => { this.currentPassword = v; })

                TextInput({
                  placeholder: RBL($r('app.string.new_password_placeholder')),
                  text: this.newPassword
                })
                  .type(InputType.Password)
                  .height(44)
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(12)
                  .onChange((v: string) => { this.newPassword = v; })

                if (this.passwordError.length > 0) {
                  Text(this.passwordError)
                    .fontSize(12)
                    .fontColor(RokColor.danger)
                }

                Button(this.changingPassword ? RBL($r('app.string.saving_3')) : RBL($r('app.string.update_password_btn')))
                  .width('100%')
                  .height(42)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.accentText)
                  .backgroundColor(RokColor.accent)
                  .borderRadius(21)
                  .enabled(!this.changingPassword)
                  .onClick(() => {
                    void this.submitPasswordChange();
                  })
              }
              .width('100%')
              .transition(RokHarmonyEffects.inlineCardTransition())
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.8, color: RokColor.cardBorder })

          Text(RBL($r('app.string.your_profile_is_stored_on_the_paired_host_an')))
            .fontSize(12)
            .fontColor(RokColor.textTertiary)
            .lineHeight(18)
            .padding({ left: 4, right: 4, top: 4 })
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
