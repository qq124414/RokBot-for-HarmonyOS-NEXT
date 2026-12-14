import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { AppSettingsData } from '@rokbot/core';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import {
  canUseVirtualComputerPermission,
  RokAccountAndPermissionStore
} from '../../state/RokAccountAndPermissionStore';
import { RokTaskAndProactiveStore } from '../../state/RokTaskAndProactiveStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import { findAvatarStyleInfo } from '../../components/common/RokBotAvatarData';
import { RokIcon } from '../../components/common/RokIcon';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';

interface SettingsGroupItem {
  sheet: ActiveSheetKind;
  icon: string;
  title: string;
}

@Builder
export function ConnectionSettingsRouteBuilder(): void {
  RokRouteDestination({ routeName: 'connection' }) {
    ConnectionSettingsRouteView()
  }
}

@ComponentV2
struct ConnectionSettingsRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    ConnectionSettingsSheet({
      userName: this.store.profile.userName,
      userAvatarDataUrl: this.store.profile.avatarDataUrl,
      avatarStyle: this.store.settings.avatarStyle,
      onNavigateSheet: (target: ActiveSheetKind) => {
        if (target === 'proactive') {
          RokTaskAndProactiveStore.connect().scopedProactiveAgentId = '';
        }
        this.ws.openPageOrSheet(target);
      },
      onDisconnected: () => {
        this.ws.notifyDisconnected();
      },
      onSettingsUpdated: () => {
        this.ws.notifyAppearanceChanged();
      },
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2
struct SettingsSectionGroup {
  @Param label: string = '';
  @Param items: Array<SettingsGroupItem> = [];
  @Event onNavigateSheet: (sheet: ActiveSheetKind) => void = () => {};

  build() {
    Column({ space: 6 }) {
      SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: this.label }) })

      Column() {
        Repeat<SettingsGroupItem>(this.items)
          .each((ri: RepeatItem<SettingsGroupItem>) => {
          Column() {
            Row({ space: 14 }) {
              RokIcon({ name: ri.item.icon, iconSize: 19, color: RokColor.textSecondary })
              Text(ri.item.title)
                .fontSize(16)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
              RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: 16, right: 14, top: 12, bottom: 12 })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => this.onNavigateSheet(ri.item.sheet))

            if (ri.index < this.items.length - 1) {
              Row()
                .width('100%')
                .height(0.6)
                .backgroundColor(RokColor.divider)
                .margin({ left: 49 })
            }
          }
          .width('100%')
        })
          .key((row: SettingsGroupItem) => row.sheet + '_' + row.title)
      }
      .width('100%')
      .backgroundColor(RokColor.cardBg)
      .borderRadius(18)
      .border({ width: 0.8, color: RokColor.cardBorder })
      .clip(true)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct ConnectionSettingsSheet {
  @Param userName: string = '';
  @Param userAvatarDataUrl: string = '';
  @Param avatarStyle: string = 'chassis';
  @Event onNavigateSheet: (target: ActiveSheetKind) => void = () => {};
  @Event onDisconnected: () => void = () => {};
  @Event onSettingsUpdated: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private acctStore: RokAccountAndPermissionStore = RokAccountAndPermissionStore.connect();

  @Local disconnecting: boolean = false;
  @Local biometricEnabled: boolean = false;
  @Local liveViewEnabled: boolean = true;
  @Local taskCapsuleEnabled: boolean = true;
  @Local preferTailcat: boolean = true;
  @Local themeMode: string = 'system';
  @Local languageMode: string = 'system';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get globalAvatarStyle(): string { return this.ui.avatarStyle; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    this.biometricEnabled = this.store.settings.biometricLockEnabled;
    this.liveViewEnabled = this.store.settings.liveViewEnabled;
    this.taskCapsuleEnabled = this.store.settings.showTaskProgressCapsule !== false;
    this.preferTailcat = this.store.connection.preferTailcat !== false;
    this.themeMode = this.store.settings.themeMode;
    this.languageMode = this.store.settings.language;
    void this.acctStore.refreshAccounts(this.store.getCore());
  }

  private hasDualOrTailcatCapability(): boolean {
    const conn = this.store.connection;
    return (conn.tailcat || (conn.tailcatLink ?? '').length > 0 || conn.tailcatTarget.length > 0) &&
      (conn.publicServerUrl ?? '').length > 0;
  }

  private activeRouteBadgeText(): string {
    try {
      const st = this.store.requireCore().getTailcatStatus();
      if (st.fallbackActive === true || st.routeKind === 'public-fallback') {
        return RBL($r('app.string.b3_route_public_fallback'));
      }
      if (st.routeKind === 'tailcat' || (this.store.connection.tailcat && this.store.connection.preferTailcat !== false)) {
        return RBL($r('app.string.b3_route_tailcat_direct'));
      }
    } catch {}
    return this.store.connection.tailcat
      ? RBL($r('app.string.b3_route_tailcat_direct'))
      : RBL($r('app.string.b3_route_direct_url'));
  }

  private async handleTogglePreferTailcat(next: boolean): Promise<void> {
    this.preferTailcat = next;
    try {
      const updated = await this.store.requireCore().setPreferTailcat(next);
      this.store.connection = updated;
      this.store.notify();
    } catch {}
  }


  private modelsAndUsageGroup(): Array<SettingsGroupItem> {
    const items: Array<SettingsGroupItem> = [];
    if (this.store.canConfigureModels()) {
      items.push({ sheet: 'models', icon: 'cpu', title: RBL($r('app.string.model_settings')) });
    }
    items.push({ sheet: 'usage', icon: 'chart', title: RBL($r('app.string.usage_tokens')) });
    items.push({ sheet: 'suggestions', icon: 'sparkles', title: RBL($r('app.string.input_suggestions')) });
    return items;
  }

  private computerAndNotifyGroup(): Array<SettingsGroupItem> {
    const items: Array<SettingsGroupItem> = [
      { sheet: 'push', icon: 'bell', title: RBL($r('app.string.push_notifications')) },
      { sheet: 'proactive', icon: 'sparkles', title: RBL($r('app.string.b1_proactive_interactions')) },
      { sheet: 'vault', icon: 'lock', title: RBL($r('app.string.password_vault_rules')) },
      { sheet: 'connectors', icon: 'grid', title: RBL($r('app.string.connected_apps')) },
      { sheet: 'plugins', icon: 'terminal', title: RBL($r('app.string.plg_title')) }
    ];
    if (canUseVirtualComputerPermission(this.store.hostStatus)) {
      items.push({ sheet: 'computers', icon: 'monitor', title: RBL($r('app.string.computers')) });
    }
    return items;
  }

  private dataAndAboutGroup(): Array<SettingsGroupItem> {
    return [
      { sheet: 'migrate', icon: 'folder', title: RBL($r('app.string.data_migration')) },
      { sheet: 'updater', icon: 'download', title: RBL($r('app.string.app_updates')) },
      { sheet: 'diagnostics', icon: 'code', title: RBL($r('app.string.connection_diagnostics')) },
      { sheet: 'about', icon: 'shield', title: RBL($r('app.string.b1_about_and_disclaimer')) }
    ];
  }

  private themeSegments(): Array<RokSegmentItem> {
    return [
      { id: 'system', label: RBL($r('app.string.system')) },
      { id: 'light', label: RBL($r('app.string.light')) },
      { id: 'dark', label: RBL($r('app.string.dark')) }
    ];
  }

  private langSegments(): Array<RokSegmentItem> {
    return [
      { id: 'system', label: RBL($r('app.string.auto')) },
      { id: 'zh', label: '中文' },
      { id: 'en', label: 'English' }
    ];
  }

  private effectiveStyleId(): string {
    if (this.globalAvatarStyle.length > 0) {
      return this.globalAvatarStyle;
    }
    if (this.avatarStyle.length > 0) {
      return this.avatarStyle;
    }
    return this.store.settings.avatarStyle;
  }

  private currentStyleLabel(): string {
    const info = findAvatarStyleInfo(this.effectiveStyleId());
    return RBL(info.label);
  }

  private async persistSettings(): Promise<void> {
    const next: AppSettingsData = {
      language: this.languageMode,
      themeMode: this.themeMode,
      avatarStyle: this.effectiveStyleId(),
      biometricLockEnabled: this.biometricEnabled,
      liveViewEnabled: this.liveViewEnabled,
      voiceAutoPlayTts: this.store.settings.voiceAutoPlayTts,
      lastCheckedUpdateAtMs: this.store.settings.lastCheckedUpdateAtMs,
      showTaskProgressCapsule: this.taskCapsuleEnabled
    };
    const savePromise = this.store.applyAppSettings(next);
    this.onSettingsUpdated();
    await savePromise;
  }

  private promptDisconnect(): void {
    if (this.disconnecting) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.disconnect_revoke')),
      message: RBL($r('app.string.disconnect_from_this_host_and_revoke_this_de')),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.disconnect')),
        fontColor: RokColor.danger,
        action: () => {
          void this.handleDisconnect();
        }
      }
    });
  }

  private async handleDisconnect(): Promise<void> {
    if (this.disconnecting) {
      return;
    }
    this.disconnecting = true;
    await this.store.requireCore().disconnectAndRevoke(true);
    this.disconnecting = false;
    this.onDisconnected();
  }

  build() {
    Column() {
      // Official UiChrome.makeHeaderBar Top Bar (40vp round Back circle + 19fp Bold Title; reactive via RokUiStateV2.appLanguage)
      RokPageHeader({ title: RBL($r('app.string.settings')), bottomPadding: 10, onBack: () => this.onClose() })

      Scroll() {
        Column({ space: 16 }) {
          // Account & Paired Host Card (tapping opens ProfileActivity equivalent)
          Row({ space: 14 }) {
            RokAvatar({
              name: this.userName.length > 0 ? this.userName : this.store.profile.userName,
              avatarDataUrl: this.userAvatarDataUrl.length > 0 ? this.userAvatarDataUrl : this.store.profile.avatarDataUrl,
              isUser: true,
              avatarSize: 52
            })
            Column({ space: 4 }) {
              Row({ space: 8 }) {
                Text(this.userName.length > 0 ? this.userName : this.store.profile.userName)
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: '72%' })

                RokStatusBadge({
                  text: this.store.isMemberRole() ? RBL($r('app.string.role_member')) : RBL($r('app.string.role_admin')),
                  tone: this.store.isMemberRole() ? 'neutral' : 'info',
                  compact: true
                })
              }
              Text(
                this.activeRouteBadgeText() + ' | ' +
                (this.store.connection.displayServer || this.store.connection.serverUrl)
              )
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              if (this.acctStore.savedAccounts.length > 1) {
                Text(RBL($r('app.string.b3_accounts_count_fmt'), String(this.acctStore.savedAccounts.length)))
                  .fontSize(11.5)
                  .fontColor(RokColor.blueAccent)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.8, color: RokColor.cardBorder })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => this.onNavigateSheet('profile'))

          // Grouped Functional Sections (matching settings-nav.js & Android Settings menu)
          Column({ space: 6 }) {
            SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.general_appearance')) }) })

            Column({ space: 12 }) {
            Row() {
              Text(RBL($r('app.string.appearance')))
                .fontSize(15)
                .fontColor(RokColor.textPrimary)
                .width(76)
              RokSegmentControl({
                items: this.themeSegments(),
                selectedId: this.themeMode,
                onChange: (id: string) => {
                  this.themeMode = id;
                  void this.persistSettings();
                }
              })
                .layoutWeight(1)
            }
            .width('100%')

            Row() {
              Text(RBL($r('app.string.language')))
                .fontSize(15)
                .fontColor(RokColor.textPrimary)
                .width(76)
              RokSegmentControl({
                items: this.langSegments(),
                selectedId: this.languageMode,
                onChange: (id: string) => {
                  this.languageMode = id;
                  void this.persistSettings();
                }
              })
                .layoutWeight(1)
            }
            .width('100%')

            Row()
              .width('100%')
              .height(0.6)
              .backgroundColor(RokColor.divider)

            Row({ space: 10 }) {
              RokAvatar({
                name: 'Bot',
                avatarShape: findAvatarStyleInfo(this.effectiveStyleId()).previewShape,
                avatarColor: findAvatarStyleInfo(this.effectiveStyleId()).previewColor,
                avatarSize: 28
              })
              Text(RBL($r('app.string.bot_icon_style')))
                .fontSize(16)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
              Text(this.currentStyleLabel())
                .fontSize(14)
                .fontColor(RokColor.textSecondary)
                .margin({ right: 4 })
              RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
            }
            .width('100%')
            .padding({ top: 4, bottom: 4 })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.onNavigateSheet('avatarStyle');
            })

            Row()
              .width('100%')
              .height(0.6)
              .backgroundColor(RokColor.divider)

            Row() {
              Column({ space: 2 }) {
                Text(RBL($r('app.string.live_view_capsule')))
                  .fontSize(16)
                  .fontColor(RokColor.textPrimary)
                Text(RBL($r('app.string.live_progress_voice_status_on_capsule')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.liveViewEnabled })
                .selectedColor(RokColor.purpleSwitch)
                .onChange((isOn: boolean) => {
                  this.liveViewEnabled = isOn;
                  void this.persistSettings();
                })
            }
            .width('100%')

            Row()
              .width('100%')
              .height(0.6)
              .backgroundColor(RokColor.divider)

            Row() {
              Column({ space: 2 }) {
                Text(RBL($r('app.string.b1_show_task_capsule')))
                  .fontSize(16)
                  .fontColor(RokColor.textPrimary)
                Text(RBL($r('app.string.b1_show_task_capsule_desc')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.taskCapsuleEnabled })
                .selectedColor(RokColor.purpleSwitch)
                .onChange((isOn: boolean) => {
                  this.taskCapsuleEnabled = isOn;
                  void this.persistSettings();
                })
            }
            .width('100%')

            Row()
              .width('100%')
              .height(0.6)
              .backgroundColor(RokColor.divider)

            Row() {
              Column({ space: 2 }) {
                Text(RBL($r('app.string.biometric_app_lock')))
                  .fontSize(16)
                  .fontColor(RokColor.textPrimary)
                Text(RBL($r('app.string.require_face_or_fingerprint_on_launch')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.biometricEnabled })
                .selectedColor(RokColor.purpleSwitch)
                .onChange((isOn: boolean) => {
                  this.biometricEnabled = isOn;
                  void this.persistSettings();
                })
            }
            .width('100%')

            if (this.hasDualOrTailcatCapability()) {
              Row()
                .width('100%')
                .height(0.6)
                .backgroundColor(RokColor.divider)

              Row() {
                Column({ space: 2 }) {
                  Text(RBL($r('app.string.b3_prefer_tailcat_title')))
                    .fontSize(16)
                    .fontColor(RokColor.textPrimary)
                  Text(RBL($r('app.string.b3_prefer_tailcat_desc')))
                    .fontSize(12)
                    .fontColor(RokColor.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.preferTailcat })
                  .selectedColor(RokColor.purpleSwitch)
                  .onChange((isOn: boolean) => {
                    void this.handleTogglePreferTailcat(isOn);
                  })
              }
              .width('100%')
            }
          }
            .width('100%')
            .padding(16)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          SettingsSectionGroup({
            label: RBL($r('app.string.models_usage')),
            items: this.modelsAndUsageGroup(),
            onNavigateSheet: (sheet: ActiveSheetKind) => this.onNavigateSheet(sheet)
          })
          SettingsSectionGroup({
            label: RBL($r('app.string.computers_notifications')),
            items: this.computerAndNotifyGroup(),
            onNavigateSheet: (sheet: ActiveSheetKind) => this.onNavigateSheet(sheet)
          })
          SettingsSectionGroup({
            label: RBL($r('app.string.data_about')),
            items: this.dataAndAboutGroup(),
            onNavigateSheet: (sheet: ActiveSheetKind) => this.onNavigateSheet(sheet)
          })

          Button(this.disconnecting ? RBL($r('app.string.disconnecting')) : RBL($r('app.string.disconnect_revoke_device')))
            .width('100%')
            .height(48)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.danger)
            .backgroundColor(RokColor.dangerSoft)
            .borderRadius(24)
            .onClick(() => {
              this.promptDisconnect();
            })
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
