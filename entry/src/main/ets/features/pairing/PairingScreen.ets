import { common } from '@kit.AbilityKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { DiscoveredHost, SavedAccountItem } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokAccountAndPermissionStore } from '../../state/RokAccountAndPermissionStore';
import { RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokIcon } from '../../components/common/RokIcon';
import { RokLogoMark } from '../../components/common/RokLogoMark';

@ComponentV2({ freezeWhenInactive: true })
export struct PairingScreen {
  @Event onPairedSuccess: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private acctStore: RokAccountAndPermissionStore = RokAccountAndPermissionStore.connect();
  private readonly ws: RokWorkspaceController = RokWorkspaceController.connect();

  @Local serverInput: string = '';
  @Local usernameInput: string = '';
  @Local passwordInput: string = '';
  @Local pairingCodeInput: string = '';
  @Local usePairingCode: boolean = false;
  @Local pendingInviteUrl: string = '';
  @Local allowInsecure: boolean = false;
  @Local busy: boolean = false;
  @Local errorText: string = '';
  @Local discoveredHosts: Array<DiscoveredHost> = [];

  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get keyboardHeightVp(): number { return this.ui.keyboardHeightVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    this.serverInput = this.store.connection.displayServer || this.store.connection.serverUrl;
    this.allowInsecure = this.store.connection.allowInsecure;
    this.consumePendingPairUri();
    this.startMdns();
    void this.acctStore.refreshAccounts(this.store.getCore());
  }

  private savedAccountTitle(acct: SavedAccountItem): string {
    const u = acct.userName.trim() || acct.userId.trim();
    const h = acct.hostName.trim();
    if (u.length > 0 && h.length > 0) {
      return u + ' · ' + h;
    }
    return u || h || acct.displayServer || acct.serverUrl;
  }

  private async quickSwitchAccount(acct: SavedAccountItem): Promise<void> {
    if (this.busy || this.acctStore.switchingAccountId.length > 0) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    const ok = await this.acctStore.switchAccount(this.store, this.ws, acct.accountId);
    this.busy = false;
    if (ok) {
      this.onPairedSuccess();
    } else {
      this.errorText = RBL($r('app.string.b3_account_switch_failed_toast'));
    }
  }

  @Monitor('ui.pendingPairUri')
  onPendingPairUriArrival(): void {
    this.consumePendingPairUri();
  }

  private consumePendingPairUri(): void {
    const uri = this.ui.pendingPairUri.trim();
    if (uri.length > 0) {
      this.ui.pendingPairUri = '';
      this.applyScanOrInviteText(uri);
    }
  }

  aboutToDisappear(): void {
    try {
      this.store.requireCore().stopMdnsDiscovery();
    } catch {
      // Ignore
    }
  }


  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private startMdns(): void {
    this.discoveredHosts = [];
    try {
      this.store.requireCore().startMdnsDiscovery(this.getUiContext(), (found: DiscoveredHost) => {
        for (let i = 0; i < this.discoveredHosts.length; i++) {
          if (this.discoveredHosts[i].url === found.url) {
            return;
          }
        }
        this.discoveredHosts = this.discoveredHosts.concat([found]);
      });
    } catch {
      // mDNS unavailable
    }
  }

  private applyScanOrInviteText(raw: string): void {
    const parsed = this.store.requireCore().parseQrPairPayload(raw);
    if (parsed !== null) {
      if (parsed.server.length > 0) {
        this.serverInput = parsed.server;
      }
      if (parsed.allowInsecure) {
        this.allowInsecure = true;
      }
      if (parsed.inviteUrl !== undefined && parsed.inviteUrl.length > 0) {
        this.pendingInviteUrl = parsed.inviteUrl;
        this.usePairingCode = false;
        return;
      }
      this.pendingInviteUrl = '';
      if (parsed.pairingKey.length > 0) {
        this.usePairingCode = true;
        this.pairingCodeInput = parsed.pairingKey;
      }
      if (this.serverInput.length > 0 && this.usePairingCode && this.pairingCodeInput.length > 0) {
        void this.submitPair();
      }
      return;
    }
    const trimmed = raw.trim();
    if (/^https?:\/\/[^\s]+\/invite\/[A-Za-z0-9_-]+/i.test(trimmed)) {
      this.pendingInviteUrl = trimmed;
      const originMatch = /^(https?:\/\/[^/?#]+)/i.exec(trimmed);
      if (originMatch) {
        this.serverInput = originMatch[1];
      }
      this.usePairingCode = false;
      return;
    }
    this.serverInput = trimmed;
  }

  private async triggerQrScan(): Promise<void> {
    this.errorText = '';
    try {
      const opts: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(this.getUiContext(), opts);
      if (result.originalValue && result.originalValue.trim().length > 0) {
        this.applyScanOrInviteText(result.originalValue.trim());
      }
    } catch {
      // Canceled or unsupported on emulator
    }
  }

  private async submitPair(): Promise<void> {
    if (this.busy) {
      return;
    }
    const addr = this.serverInput.trim();
    const sec = this.usePairingCode ? this.pairingCodeInput.trim() : this.passwordInput;
    if (addr.length === 0) {
      this.errorText = RBL($r('app.string.enter_your_host_address_http_https_or_tailca'));
      return;
    }
    if (sec.trim().length === 0) {
      this.errorText = this.usePairingCode
        ? RBL($r('app.string.enter_the_6_digit_pairing_code'))
        : RBL($r('app.string.enter_the_administrator_password'));
      return;
    }
    this.busy = true;
    this.errorText = '';
    const res = await this.store.requireCore().pairWithHost(
      addr,
      sec,
      !this.usePairingCode,
      'HarmonyOS NEXT',
      this.allowInsecure,
      !this.usePairingCode ? this.usernameInput.trim() : ''
    );
    if (!res.ok) {
      this.busy = false;
      this.errorText = res.error ?? RBL($r('app.string.could_not_pair_with_host'));
      return;
    }
    this.passwordInput = '';
    this.pairingCodeInput = '';
    const launched = await this.store.connectSession();
    this.busy = false;
    if (launched) {
      this.onPairedSuccess();
    } else {
      this.errorText = RBL($r('app.string.paired_but_failed_to_open_workspace_stream'));
    }
  }

  build() {
    Scroll() {
      Column() {
        Column({ space: 18 }) {
          // Brand Header + Official RokBot Master Logo + Scan button
          Row({ space: 12 }) {
            RokLogoMark({ logoSize: 52 })

            Column({ space: 6 }) {
              Text(RBL($r('app.string.connect_your_rokbot')))
                .fontSize(24)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .maxLines(1)
              Text(RBL($r('app.string.pair_with_your_self_hosted_host_via_lan_http')))
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
                .lineHeight(19)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Row({ space: 6 }) {
              RokIcon({ name: 'scan', iconSize: 16, color: RokColor.accentText, weight: FontWeight.Medium })
              Text(RBL($r('app.string.scan_qr')))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.accentText)
                .maxLines(1)
            }
            .height(36)
            .padding({ left: 13, right: 14 })
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .backgroundColor(RokColor.accent)
            .visualEffect(RokHarmonyEffects.featherBorderLight())
            .borderRadius(18)
            .margin({ top: 2 })
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .onClick(() => {
              void this.triggerQrScan();
            })
          }
          .alignItems(VerticalAlign.Top)
          .width('100%')

          // Quick-Switch Saved Hardware Vault Accounts (when adding a 2nd account/Host)
          if (this.acctStore.savedAccounts.length > 0) {
            Column({ space: 8 }) {
              Text(RBL($r('app.string.b3_saved_accounts_quick_switch')))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textSecondary)

              Repeat<SavedAccountItem>(this.acctStore.savedAccounts)
                .each((ri: RepeatItem<SavedAccountItem>) => {
                  Row({ space: 10 }) {
                    RokIcon({ name: 'lock', iconSize: 16, color: RokColor.blueAccent })
                    Column({ space: 2 }) {
                      Text(this.savedAccountTitle(ri.item))
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(RokColor.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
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
                        .width(16)
                        .height(16)
                        .color(RokColor.blueAccent)
                    } else {
                      RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
                    }
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(14)
                  .border({ width: 1, color: RokColor.cardBorder })
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    void this.quickSwitchAccount(ri.item);
                  })
                })
                .key((acct: SavedAccountItem) => 'pair_acct_' + acct.accountId)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }

          // Discovered LAN Hosts via mDNS
          if (this.discoveredHosts.length > 0) {
            Column({ space: 8 }) {
              Text(RBL($r('app.string.discovered_on_local_network')))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textSecondary)
              Repeat<DiscoveredHost>(this.discoveredHosts)
                .each((ri: RepeatItem<DiscoveredHost>) => {
                Row({ space: 10 }) {
                  RokIcon({ name: 'globe', iconSize: 16, color: RokColor.textSecondary })
                  Column({ space: 2 }) {
                    Text(ri.item.name)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(RokColor.textPrimary)
                    Text(ri.item.url)
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .backgroundColor(RokColor.cardBg)
                .borderRadius(14)
                .border({ width: 1, color: RokColor.cardBorder })
                .onClick(() => {
                  this.serverInput = ri.item.url;
                })
              })
                .key((item: DiscoveredHost) => item.url)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }

          // Main Form Card
          Column({ space: 14 }) {
            Column({ space: 6 }) {
              Row() {
                Text(RBL($r('app.string.host_address')))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textSecondary)
                  .layoutWeight(1)

                PasteButton({
                  icon: PasteIconStyle.LINES,
                  text: PasteDescription.PASTE,
                  buttonType: ButtonType.Capsule
                })
                  .fontSize(12)
                  .fontColor(RokColor.accentText)
                  .iconColor(RokColor.accentText)
                  .backgroundColor(RokColor.accent)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                  .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                    if (result === PasteButtonOnClickResult.SUCCESS) {
                      void pasteboard.getSystemPasteboard().getData().then((data: pasteboard.PasteData) => {
                        const txt = (data.getPrimaryText() ?? '').trim();
                        if (txt.length > 0) {
                          RokHarmonyEffects.hapticTap();
                          this.applyScanOrInviteText(txt);
                        }
                      }).catch(() => {});
                    }
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              TextInput({
                placeholder: 'http://192.168.1.10:18080  /  tailcat://connect/...',
                text: this.serverInput
              })
                .height(46)
                .fontSize(15)
                .fontColor(RokColor.textPrimary)
                .placeholderColor(RokColor.textTertiary)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(12)
                .onChange((val: string) => {
                  this.serverInput = val;
                })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            if (this.pendingInviteUrl.length > 0) {
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.person_badge_plus'))
                    .fontSize(17)
                    .fontColor([RokColor.blueAccent])
                  Text(RBL($r('app.string.invite_link_detected_title')))
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                }
                Text(RBL($r('app.string.invite_link_detected_desc')))
                  .fontSize(12)
                  .lineHeight(17)
                  .fontColor(RokColor.textSecondary)
                Button(RBL($r('app.string.open_invite_page')))
                  .width('100%')
                  .height(38)
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.accentText)
                  .backgroundColor(RokColor.blueAccent)
                  .borderRadius(19)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    try {
                      void this.getUiContext().openLink(this.pendingInviteUrl, { appLinkingOnly: false });
                    } catch {}
                  })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(12)
              .backgroundColor(RokColor.blueTint)
              .borderRadius(14)
              .border({ width: 0.8, color: RokColor.blueAccent })
              .transition(RokHarmonyEffects.inlineCardTransition())
            }

            if (!this.usePairingCode) {
              Column({ space: 12 }) {
                Text(RBL($r('app.string.account_sign_in_hint')))
                  .fontSize(12)
                  .lineHeight(17)
                  .fontColor(RokColor.textSecondary)
                  .width('100%')

                Column({ space: 6 }) {
                  Text(RBL($r('app.string.username_label')))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textSecondary)
                  TextInput({
                    placeholder: RBL($r('app.string.username_optional_placeholder')),
                    text: this.usernameInput
                  })
                    .type(InputType.USER_NAME)
                    .height(46)
                    .fontSize(15)
                    .fontColor(RokColor.textPrimary)
                    .placeholderColor(RokColor.textTertiary)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(12)
                    .onChange((val: string) => {
                      this.usernameInput = val;
                    })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')

                Column({ space: 6 }) {
                  Text(RBL($r('app.string.password_label')))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textSecondary)
                  TextInput({
                    placeholder: RBL($r('app.string.enter_account_password')),
                    text: this.passwordInput
                  })
                    .type(InputType.Password)
                    .height(46)
                    .fontSize(15)
                    .fontColor(RokColor.textPrimary)
                    .placeholderColor(RokColor.textTertiary)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(12)
                    .onChange((val: string) => {
                      this.passwordInput = val;
                    })
                    .onSubmit(() => {
                      void this.submitPair();
                    })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
              }
              .width('100%')
              .transition(RokHarmonyEffects.inlineCardTransition())
            } else {
              Column({ space: 6 }) {
                Text(RBL($r('app.string.one_time_pairing_code')))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textSecondary)
                TextInput({
                  placeholder: RBL($r('app.string.n_6_digit_code_from_host_admin_devices')),
                  text: this.pairingCodeInput
                })
                  .type(InputType.Normal)
                  .height(46)
                  .fontSize(15)
                  .fontColor(RokColor.textPrimary)
                  .placeholderColor(RokColor.textTertiary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(12)
                  .onChange((val: string) => {
                    this.pairingCodeInput = val;
                  })
                  .onSubmit(() => {
                    void this.submitPair();
                  })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .transition(RokHarmonyEffects.inlineCardTransition())
            }

            Row({ space: 6 }) {
              SymbolGlyph(this.usePairingCode ? $r('sys.symbol.person_shield') : $r('sys.symbol.key_horizontal'))
                .fontSize(14)
                .fontColor([RokColor.blueAccent])
              Text(this.usePairingCode
                ? RBL($r('app.string.use_account_signin_instead'))
                : RBL($r('app.string.use_pairing_code_instead')))
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.blueAccent)
            }
            .padding({ top: 4, bottom: 4 })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              RokHarmonyEffects.hapticTap();
              this.usePairingCode = !this.usePairingCode;
              this.errorText = '';
            })

            Row() {
              Column({ space: 2 }) {
                Text(RBL($r('app.string.allow_self_signed_tls_certificate')))
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                Text(RBL($r('app.string.enable_only_for_trusted_lan_self_signed_cert')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.allowInsecure })
                .selectedColor(RokColor.accent)
                .onChange((isOn: boolean) => {
                  this.allowInsecure = isOn;
                })
            }
            .width('100%')
            .padding({ top: 4 })

            if (this.errorText.length > 0) {
              Text(this.errorText)
                .width('100%')
                .fontSize(13)
                .fontColor(RokColor.danger)
                .padding(12)
                .backgroundColor(RokColor.dangerSoft)
                .borderRadius(12)
            }

            Button(this.busy ? RBL($r('app.string.connecting')) : RBL($r('app.string.connect_to_host')))
              .width('100%')
              .height(48)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
              .backgroundColor(RokColor.accent)
              .borderRadius(14)
              .enabled(!this.busy)
              .opacity(this.busy ? 0.65 : 1.0)
              .onClick(() => {
                void this.submitPair();
              })
          }
          .width('100%')
          .padding(20)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(22)
          .border({ width: 1, color: RokColor.cardBorder })
        }
        .width('100%')
        .constraintSize({ maxWidth: 500 })
        .padding({
          left: 22,
          right: 22,
          top: Math.max(24, this.avoidTopVp + 14),
          bottom: Math.max(32, this.avoidBottomVp + this.keyboardHeightVp + 20)
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .align(Alignment.Top)
    .edgeEffect(EdgeEffect.Spring)
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
