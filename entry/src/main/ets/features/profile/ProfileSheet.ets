import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { SavedAccountItem, UserProfileData } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import {
  allowedModelProfileIds,
  canCreateBotsPermission,
  canManageAutomationsPermission,
  canMemberSwitchModelInChat,
  canUseVirtualComputerPermission,
  canUseVoicePermission,
  maxBotsQuota,
  RokAccountAndPermissionStore
} from '../../state/RokAccountAndPermissionStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import { pickAvatarDataUrl } from '../../components/common/RokAvatarPhoto';
import { RokIcon } from '../../components/common/RokIcon';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';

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
  @Local private acctStore: RokAccountAndPermissionStore = RokAccountAndPermissionStore.connect();
  private readonly ws: RokWorkspaceController = RokWorkspaceController.connect();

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
    void this.acctStore.refreshAccounts(this.store.getCore());
  }

  private accountTitle(item: SavedAccountItem): string {
    const u = item.userName.trim() || item.userId.trim();
    const h = item.hostName.trim();
    if (u.length > 0 && h.length > 0) {
      return u + ' · ' + h;
    }
    return u || h || item.displayServer || item.serverUrl;
  }

  private promptRemoveSavedAccount(item: SavedAccountItem): void {
    const label = this.accountTitle(item);
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.b3_remove_account_title')),
      message: RBL($r('app.string.b3_remove_account_msg_fmt'), label),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.delete')),
        fontColor: RokColor.danger,
        action: () => {
          void this.acctStore.removeAccount(this.store, this.ws, item.accountId, true);
        }
      }
    });
  }

  private async handleSwitchSavedAccount(item: SavedAccountItem): Promise<void> {
    if (item.isActive || this.acctStore.switchingAccountId.length > 0) {
      return;
    }
    RokHarmonyEffects.hapticTap();
    const ok = await this.acctStore.switchAccount(this.store, this.ws, item.accountId);
    if (ok) {
      this.userName = this.store.profile.userName;
      this.hostName = this.store.profile.hostName;
      this.avatarDataUrl = this.store.profile.avatarDataUrl;
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        RBL($r('app.string.b3_account_switched_toast'), this.accountTitle(item))
      );
      this.onClose();
    } else {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        RBL($r('app.string.b3_account_switch_failed_toast')),
        true
      );
    }
  }

  @Builder
  private buildAccountSwipeRemove(item: SavedAccountItem): void {
    Row() {
      Row() {
        RokIcon({ name: 'trash', iconSize: 16, color: '#FFFFFF' })
      }
      .width(46)
      .height(52)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.danger)
      .borderRadius(14)
      .onClick(() => {
        this.promptRemoveSavedAccount(item);
      })
    }
    .padding({ left: 8, right: 4 })
  }

  @Builder
  private buildPermissionLine(label: string, allowed: boolean, detail: string = ''): void {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(13.5)
        .fontColor(RokColor.textPrimary)
        .layoutWeight(1)
      RokStatusBadge({
        text: detail.length > 0 ? detail : (allowed ? RBL($r('app.string.b3_perm_enabled')) : RBL($r('app.string.b3_perm_restricted'))),
        tone: allowed ? 'success' : 'neutral',
        compact: true
      })
    }
    .width('100%')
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

          // Hardware-Backed Multi-Account & Multi-Host Switcher Card
          Column({ space: 10 }) {
            SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b3_saved_accounts_section')) }) })

            if (this.acctStore.savedAccounts.length > 0) {
              List({ space: 6 }) {
                Repeat<SavedAccountItem>(this.acctStore.savedAccounts)
                  .each((ri: RepeatItem<SavedAccountItem>) => {
                    ListItem() {
                      Row({ space: 12 }) {
                        RokAvatar({
                          name: ri.item.userName || ri.item.hostName || 'Host',
                          isUser: true,
                          avatarSize: 38
                        })

                        Column({ space: 3 }) {
                          Row({ space: 6 }) {
                            Text(this.accountTitle(ri.item))
                              .fontSize(14.5)
                              .fontWeight(ri.item.isActive ? FontWeight.Bold : FontWeight.Medium)
                              .fontColor(RokColor.textPrimary)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .constraintSize({ maxWidth: '72%' })

                            RokStatusBadge({
                              text: ri.item.role === 'member' ? RBL($r('app.string.role_member')) : RBL($r('app.string.role_admin')),
                              tone: ri.item.role === 'member' ? 'neutral' : 'info',
                              compact: true
                            })
                          }

                          Text((ri.item.tailcat ? 'Tailcat · ' : '') + (ri.item.displayServer || ri.item.serverUrl))
                            .fontSize(12)
                            .fontColor(RokColor.textSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        if (this.acctStore.switchingAccountId === ri.item.accountId) {
                          LoadingProgress()
                            .width(18)
                            .height(18)
                            .color(RokColor.blueAccent)
                        } else if (ri.item.isActive) {
                          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                            .fontSize(19)
                            .fontColor([RokColor.blueAccent])
                        } else {
                          RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                        }
                      }
                      .width('100%')
                      .height(60)
                      .padding({ left: 12, right: 12 })
                      .alignItems(VerticalAlign.Center)
                      .backgroundColor(ri.item.isActive ? RokColor.accentSoft : RokColor.inputBg)
                      .borderRadius(14)
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        void this.handleSwitchSavedAccount(ri.item);
                      })
                    }
                    .swipeAction({
                      end: {
                        builder: () => {
                          this.buildAccountSwipeRemove(ri.item);
                        }
                      }
                    })
                  })
                  .key((acct: SavedAccountItem) => acct.accountId + '_' + (acct.isActive ? '1' : '0') + '_' + acct.hostName + '_' + acct.userName)
              }
              .width('100%')
              .height(this.acctStore.savedAccounts.length * 60 + Math.max(0, this.acctStore.savedAccounts.length - 1) * 6)
              .enableScrollInteraction(false)
              .scrollBar(BarState.Off)
            }

            Button() {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.person_badge_plus'))
                  .fontSize(16)
                  .fontColor([RokColor.blueAccent])
                Text(RBL($r('app.string.b3_add_account_btn')))
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.blueAccent)
              }
            }
            .width('100%')
            .height(42)
            .backgroundColor(RokColor.inputBg)
            .borderRadius(21)
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              RokHarmonyEffects.hapticTap();
              void this.acctStore.prepareAddAccount(this.store, this.ws);
            })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.8, color: RokColor.cardBorder })

          // Member Granular Permissions & Allowed Model Policy Summary Card
          if (this.store.isMemberRole()) {
            Column({ space: 10 }) {
              Text(RBL($r('app.string.b3_permissions_card_title')))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textSecondary)
                .width('100%')

              this.buildPermissionLine(
                RBL($r('app.string.b2_voice_call_card_title')),
                canUseVoicePermission(this.store.hostStatus)
              )
              this.buildPermissionLine(
                RBL($r('app.string.computer')),
                canUseVirtualComputerPermission(this.store.hostStatus)
              )
              this.buildPermissionLine(
                RBL($r('app.string.new_chat')),
                canCreateBotsPermission(this.store.hostStatus),
                canCreateBotsPermission(this.store.hostStatus)
                  ? (maxBotsQuota(this.store.hostStatus) > 0
                    ? RBL($r('app.string.b3_perm_max_bots_fmt'), String(maxBotsQuota(this.store.hostStatus)))
                    : RBL($r('app.string.b3_perm_unlimited_bots')))
                  : ''
              )
              this.buildPermissionLine(
                RBL($r('app.string.routines')),
                canManageAutomationsPermission(this.store.hostStatus)
              )
              this.buildPermissionLine(
                RBL($r('app.string.b3_perm_model_switch_label')),
                canMemberSwitchModelInChat(this.store.hostStatus)
              )

              Text(
                allowedModelProfileIds(this.store.hostStatus).length > 0
                  ? RBL($r('app.string.b3_perm_allowed_models_fmt'), allowedModelProfileIds(this.store.hostStatus).join(', '))
                  : RBL($r('app.string.b3_perm_all_models_allowed'))
              )
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
                .lineHeight(17)
                .width('100%')
                .padding({ top: 2 })
            }
            .width('100%')
            .padding(16)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          }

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
