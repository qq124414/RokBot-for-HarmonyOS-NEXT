import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { BotNotificationRule, PushConfigData } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokBotListRow } from '../../components/common/RokBotComponents';
import { RokChoiceOption, RokChoiceSheet } from '../../components/common/RokChoiceSheet';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';

@Builder
export function PushSettingsRouteBuilder(): void {
  RokRouteDestination({ routeName: 'push' }) {
    PushSettingsRouteView()
  }
}

@ComponentV2
struct PushSettingsRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    PushSettingsSheet({
      activeAgentId: this.store.activeAgentId,
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct PushSettingsSheet {
  @Param activeAgentId: string = '';
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local cfg: PushConfigData = {
    provider: 'huawei',
    huaweiToken: '',
    barkUrl: '',
    ntfyUrl: '',
    webhookUrl: '',
    notificationAuthorized: false,
    registrationError: ''
  };
  @Local rules: Array<BotNotificationRule> = [];
  @Local providerSheetOpen: boolean = false;
  @Local saving: boolean = false;
  @Local testing: boolean = false;
  @Local notice: string = '';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.loadAll();
  }


  private providerOptions(): Array<RokChoiceOption> {
    return [
      { id: 'huawei', title: 'Huawei Push Kit', subtitle: RBL($r('app.string.system_level_harmonyos_push_kit')) },
      { id: 'bark', title: 'Bark', subtitle: RBL($r('app.string.custom_bark_push_url')) },
      { id: 'ntfy', title: 'ntfy', subtitle: RBL($r('app.string.ntfy_topic_endpoint')) },
      { id: 'webhook', title: 'Webhook', subtitle: RBL($r('app.string.custom_http_post_webhook')) },
      { id: 'none', title: RBL($r('app.string.foreground_only')), subtitle: RBL($r('app.string.disable_background_push')) }
    ];
  }

  private async loadAll(): Promise<void> {
    try {
      const core = this.store.requireCore();
      this.cfg = await core.getPushConfig();
      this.rules = await core.getBotNotificationRules();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.could_not_load_push_settings')),
        true
      );
    }
  }

  private updateCfg(
    provider: string,
    barkUrl: string,
    ntfyUrl: string,
    webhookUrl: string
  ): void {
    this.cfg = {
      provider: provider,
      huaweiToken: this.cfg.huaweiToken,
      barkUrl: barkUrl,
      ntfyUrl: ntfyUrl,
      webhookUrl: webhookUrl,
      notificationAuthorized: this.cfg.notificationAuthorized,
      registrationError: this.cfg.registrationError
    };
  }

  private setRuleMuted(index: number, muted: boolean): void {
    const next: Array<BotNotificationRule> = [];
    for (let i = 0; i < this.rules.length; i++) {
      const r = this.rules[i];
      if (i === index) {
        next.push({
          agentId: r.agentId,
          agentName: r.agentName,
          muted: muted,
          notifyApprovalsOnly: r.notifyApprovalsOnly
        });
      } else {
        next.push(r);
      }
    }
    this.rules = next;
  }

  private async saveConfig(): Promise<void> {
    this.saving = true;
    this.cfg = await this.store.requireCore().savePushConfig(this.cfg);
    await this.store.requireCore().saveBotNotificationRules(this.rules);
    this.saving = false;
    this.notice = RBL($r('app.string.push_settings_synced_to_host'));
  }

  private async sendTest(): Promise<void> {
    this.testing = true;
    const ok = await this.store.requireCore().testPushNotification(this.activeAgentId);
    this.testing = false;
    this.notice = ok
      ? RBL($r('app.string.test_push_dispatched'))
      : RBL($r('app.string.test_push_failed'));
  }

  @Builder
  private buildProviderSheet() {
    RokChoiceSheet({
      multiSelect: false,
      options: this.providerOptions(),
      selectedIds: [this.cfg.provider],
      onSelectSingle: (picked: string) => {
        this.updateCfg(picked, this.cfg.barkUrl, this.cfg.ntfyUrl, this.cfg.webhookUrl);
      },
      onClose: () => {
        this.providerSheetOpen = false;
      }
    })
  }

  build() {
    Column({ space: 12 }) {
      RokPageHeader({ title: RBL($r('app.string.push_notifications_2')), onBack: () => this.onClose() }) {
        Button(this.saving ? RBL($r('app.string.saving')) : RBL($r('app.string.save_2')))
          .height(36)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.accentText)
          .backgroundColor(RokColor.accent)
          .borderRadius(18)
          .onClick(() => { void this.saveConfig(); })
      }

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            Text(RBL($r('app.string.live_capsule_local_sync_active')))
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
            Text(
              RBL($r('app.string.n_1_live_capsule_works_without_huawei_push_swi'))
            )
              .fontSize(12.5)
              .lineHeight(18.5)
              .fontColor(RokColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(14)
          .backgroundColor(RokColor.accentSoft)
          .borderRadius(16)

          Column({ space: 12 }) {
            Row() {
              Text(RBL($r('app.string.push_provider')))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
              Text(this.cfg.provider.toUpperCase())
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
                .margin({ right: 4 })
              RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
            }
            .width('100%')
            .onClick(() => { this.providerSheetOpen = true; })

            if (this.cfg.provider === 'huawei') {
              Text(
                this.cfg.huaweiToken.length > 0
                  ? RBL($r('app.string.push_token_ready')) + this.cfg.huaweiToken.substring(0, Math.min(18, this.cfg.huaweiToken.length)) + '…'
                  : (this.cfg.registrationError || RBL($r('app.string.requires_signed_hap_with_agc_push_kit_enable')))
              )
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            } else if (this.cfg.provider === 'bark') {
              TextInput({ placeholder: 'https://api.day.app/<your-key>', text: this.cfg.barkUrl })
                .height(42)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(10)
                .onChange((v: string) => {
                  this.updateCfg(this.cfg.provider, v, this.cfg.ntfyUrl, this.cfg.webhookUrl);
                })
            } else if (this.cfg.provider === 'ntfy') {
              TextInput({ placeholder: 'https://ntfy.sh/<topic>', text: this.cfg.ntfyUrl })
                .height(42)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(10)
                .onChange((v: string) => {
                  this.updateCfg(this.cfg.provider, this.cfg.barkUrl, v, this.cfg.webhookUrl);
                })
            } else if (this.cfg.provider === 'webhook') {
              TextInput({ placeholder: 'https://example.com/push-hook', text: this.cfg.webhookUrl })
                .height(42)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(10)
                .onChange((v: string) => {
                  this.updateCfg(this.cfg.provider, this.cfg.barkUrl, this.cfg.ntfyUrl, v);
                })
            }

            Button(this.testing ? RBL($r('app.string.sending')) : RBL($r('app.string.send_test_notification')))
              .width('100%')
              .height(38)
              .fontSize(13)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.accentSoft)
              .borderRadius(12)
              .onClick(() => { void this.sendTest(); })

            if (this.notice.length > 0) {
              Text(this.notice)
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

          if (this.rules.length > 0) {
            Column({ space: 6 }) {
              SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.per_bot_notification_rules')) }) })

              Column() {
                Repeat<BotNotificationRule>(this.rules)
                  .each((ri: RepeatItem<BotNotificationRule>) => {
                    RokBotListRow({
                      agentId: ri.item.agentId,
                      name: ri.item.agentName,
                      avatarSize: 34,
                      showChevron: false,
                      clickable: false,
                      showDivider: ri.index < this.rules.length - 1
                    }) {
                      Row({ space: 6 }) {
                        Text(RBL($r('app.string.mute')))
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                        Toggle({ type: ToggleType.Switch, isOn: ri.item.muted })
                          .selectedColor(RokColor.accent)
                          .onChange((isOn: boolean) => {
                            RokHarmonyEffects.hapticTap();
                            this.setRuleMuted(ri.index, isOn);
                          })
                      }
                      .alignItems(VerticalAlign.Center)
                    }
                  })
                  .key((rule: BotNotificationRule) => rule.agentId + '_' + (rule.muted ? '1' : '0'))
              }
              .width('100%')
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .clip(true)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .transition(RokHarmonyEffects.inlineCardTransition())
          }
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
    .bindSheet(this.providerSheetOpen, this.buildProviderSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      title: { title: RBL($r('app.string.select_push_transport')) },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgElevated,
      onDisappear: () => {
        this.providerSheetOpen = false;
      }
    })
  }
}
