import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { pasteboard } from '@kit.BasicServicesKit';
import { AutoApproveAuditItem, AutoApproveRuleItem, VaultSecretItem } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatActivityTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokBotAvatar } from '../../components/common/RokBotComponents';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokBadgeTone, RokCircleIconButton, RokEmptyStateCard, RokStatusBadge } from '../../components/common/RokSurfaceKit';

@Builder
export function VaultRouteBuilder(): void {
  RokRouteDestination({ routeName: 'vault' }) {
    VaultSheet({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct VaultSheet {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local secrets: Array<VaultSecretItem> = [];
  @Local rules: Array<AutoApproveRuleItem> = [];
  @Local auditRecords: Array<AutoApproveAuditItem> = [];
  @Local activeTab: string = 'secrets_rules';
  @Local loading: boolean = true;
  @Local refreshing: boolean = false;
  @Local saving: boolean = false;
  @Local addPanelOpen: boolean = false;
  @Local addRuleOpen: boolean = false;
  @Local draftKey: string = '';
  @Local draftValue: string = '';
  @Local draftRuleText: string = '';
  @Local savingRule: boolean = false;
  @Local statusNotice: string = '';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get appLanguage(): string { return this.ui.appLanguage; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadAll();
  }


  private loadRevokedRuleSet(): Set<string> {
    const out = new Set<string>();
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = preferences.getPreferencesSync(ctx, { name: 'rokbot_revoked_allow_rules_v1' });
      const raw = String(pref.getSync('items', '[]'));
      const arr = JSON.parse(raw) as Array<string>;
      if (Array.isArray(arr)) {
        for (let i = 0; i < arr.length; i++) {
          if (typeof arr[i] === 'string' && arr[i].trim().length > 0) {
            out.add(arr[i].trim());
          }
        }
      }
    } catch {}
    return out;
  }

  private markRuleRevoked(ruleText: string, revoked: boolean): void {
    const clean = ruleText.trim();
    if (clean.length === 0) {
      return;
    }
    try {
      const set = this.loadRevokedRuleSet();
      if (revoked) {
        set.add(clean);
      } else {
        set.delete(clean);
      }
      const listOut: Array<string> = [];
      set.forEach((v: string): void => { listOut.push(v); });
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = preferences.getPreferencesSync(ctx, { name: 'rokbot_revoked_allow_rules_v1' });
      pref.putSync('items', JSON.stringify(listOut));
      void pref.flush();
    } catch {}
  }

  private collectHistoricalAlwaysRules(): Array<AutoApproveRuleItem> {
    const revoked = this.loadRevokedRuleSet();
    const seen = new Set<string>();
    const discovered: Array<AutoApproveRuleItem> = [];
    this.store.transcriptsByAgent.forEach((entries): void => {
      for (let i = 0; i < entries.length; i++) {
        const entry = entries[i];
        for (let j = 0; j < entry.toolCalls.length; j++) {
          const tc = entry.toolCalls[j];
          const prop = (tc.proposedRule ?? '').trim();
          if (tc.status === 'always' && prop.length > 0 && !revoked.has(prop) && !seen.has(prop)) {
            seen.add(prop);
            const item: AutoApproveRuleItem = {
              id: 'host-allow:' + prop,
              rule: prop,
              createdAtMs: entry.timestampMs
            };
            discovered.push(item);
          }
        }
      }
    });
    return discovered;
  }

  private async reloadAll(): Promise<void> {
    const core = this.store.requireCore();
    const secretsTask = core.listVaultSecrets().then((loadedSecrets: Array<VaultSecretItem>): void => {
      this.secrets = loadedSecrets;
    }).catch((): void => {});

    const rulesTask = core.listAutoApproveRules().then(async (loadedRules: Array<AutoApproveRuleItem>): Promise<void> => {
      const merged: Array<AutoApproveRuleItem> = [];
      const existingTexts = new Set<string>();
      for (let i = 0; i < loadedRules.length; i++) {
        merged.push(loadedRules[i]);
        existingTexts.add(loadedRules[i].rule.trim());
      }
      const historical = this.collectHistoricalAlwaysRules();
      for (let i = 0; i < historical.length; i++) {
        const cand = historical[i];
        if (!existingTexts.has(cand.rule.trim())) {
          existingTexts.add(cand.rule.trim());
          merged.push(cand);
          void core.saveAutoApproveRule(cand.rule).catch((): void => {});
        }
      }
      this.rules = merged;
    }).catch((): void => {
      this.rules = this.collectHistoricalAlwaysRules();
    });

    const auditTask = core.listAutoApproveAudit(100).then((loadedAudit: Array<AutoApproveAuditItem>): void => {
      this.auditRecords = loadedAudit;
    }).catch((): void => {
      this.auditRecords = [];
    });

    await Promise.all([secretsTask, rulesTask, auditTask]);
    this.loading = false;
    this.refreshing = false;
  }

  private vaultTabItems(): Array<RokSegmentItem> {
    return [
      { id: 'secrets_rules', label: RBL($r('app.string.b4_vault_tab_secrets_rules')) },
      { id: 'audit_log', label: RBL($r('app.string.b4_vault_tab_audit_log')) }
    ];
  }

  private auditDecisionLabel(decision: string): string {
    const low = decision.toLowerCase();
    if (low === 'approve' || low === 'approved' || low === 'always') {
      return RBL($r('app.string.b4_audit_decision_approve'));
    }
    if (low === 'log' || low === 'logged') {
      return RBL($r('app.string.b4_audit_decision_log'));
    }
    if (low === 'refuse' || low === 'refused' || low === 'deny' || low === 'denied') {
      return RBL($r('app.string.b4_audit_decision_refuse'));
    }
    return RBL($r('app.string.b4_audit_decision_hold'));
  }

  private auditDecisionTone(decision: string): RokBadgeTone {
    const low = decision.toLowerCase();
    if (low === 'approve' || low === 'approved' || low === 'always') {
      return 'success';
    }
    if (low === 'refuse' || low === 'refused' || low === 'deny' || low === 'denied') {
      return 'danger';
    }
    if (low === 'log' || low === 'logged') {
      return 'info';
    }
    return 'warning';
  }

  private auditAgentLabel(agentId: string): string {
    if (agentId.length === 0) {
      return '';
    }
    for (let i = 0; i < this.store.agents.length; i++) {
      if (this.store.agents[i].id === agentId) {
        return this.store.agents[i].name;
      }
    }
    return agentId;
  }

  private async handleSaveCustomRule(): Promise<void> {
    const clean = this.draftRuleText.trim();
    if (clean.length === 0 || this.savingRule) {
      return;
    }
    this.savingRule = true;
    try {
      this.markRuleRevoked(clean, false);
      const ok = await this.store.requireCore().saveAutoApproveRule(clean);
      if (ok) {
        this.draftRuleText = '';
        this.addRuleOpen = false;
        RokHarmonyEffects.hapticSuccess();
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.allow_rule_saved')), false);
        await this.reloadAll();
      }
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
      const msg = (err as Error).message || RBL($r('app.string.could_not_save_rule'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    }
    this.savingRule = false;
  }

  private async handleSaveSecret(): Promise<void> {
    const key = this.draftKey.trim();
    const val = this.draftValue;
    if (key.length === 0 || val.length === 0 || this.saving) {
      return;
    }
    this.saving = true;
    this.statusNotice = '';
    try {
      const ok = await this.store.requireCore().saveVaultSecret(key, val);
      if (ok) {
        this.draftKey = '';
        this.draftValue = '';
        this.addPanelOpen = false;
        this.statusNotice = RBL($r('app.string.secret_saved_to_host_vault'));
        await this.reloadAll();
      } else {
        this.statusNotice = RBL($r('app.string.invalid_secret_name_or_host_rejected_write'));
      }
    } catch (err) {
      this.statusNotice = (err as Error).message || RBL($r('app.string.failed_to_save_secret'));
    } finally {
      this.saving = false;
    }
  }

  private promptDeleteSecret(item: VaultSecretItem): void {
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.remove_secret')),
      message: RBL($r('app.string.remove_x_from_the_vault'), item.name),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.remove_2')),
        fontColor: RokColor.danger,
        action: () => {
          void this.deleteSecretNow(item.name);
        }
      }
    });
  }

  private async deleteSecretNow(name: string): Promise<void> {
    try {
      await this.store.requireCore().deleteVaultSecret(name);
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.could_not_remove_the_secret')),
        true
      );
    }
    await this.reloadAll();
  }

  private promptDeleteRule(rule: AutoApproveRuleItem): void {
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.revoke_auto_approve_rule')),
      message: RBL($r('app.string.revoke_always_allow_rule_x'), rule.rule),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.revoke')),
        fontColor: RokColor.danger,
        action: () => {
          void this.deleteRuleNow(rule);
        }
      }
    });
  }

  private async deleteRuleNow(rule: AutoApproveRuleItem): Promise<void> {
    try {
      await this.store.requireCore().deleteAutoApproveRule(rule.id);
      this.markRuleRevoked(rule.rule, true);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.allow_rule_revoked')), false);
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.could_not_revoke_the_rule')),
        true
      );
    }
    await this.reloadAll();
  }

  build() {
    Column({ space: 0 }) {
      // Top Navigation Bar
      RokPageHeader({ title: RBL($r('app.string.password_vault_rules')), bottomPadding: 10, onBack: () => this.onClose() }) {
        if (this.activeTab === 'secrets_rules') {
          Button(this.addPanelOpen ? RBL($r('app.string.cancel_3')) : RBL($r('app.string.add_secret')))
            .height(36)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.addPanelOpen ? RokColor.textPrimary : RokColor.accentText)
            .backgroundColor(this.addPanelOpen ? RokColor.cardBg : RokColor.accent)
            .borderRadius(18)
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.addPanelOpen = !this.addPanelOpen;
              this.statusNotice = '';
            })
        }
      }

      Row() {
        RokSegmentControl({
          items: this.vaultTabItems(),
          selectedId: this.activeTab,
          onChange: (id: string) => {
            RokHarmonyEffects.hapticTap();
            this.activeTab = id;
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 10 })

      Refresh({ refreshing: this.refreshing }) {
        Scroll() {
          if (this.activeTab === 'audit_log') {
            Column({ space: 10 }) {
              if (this.auditRecords.length === 0) {
                RokEmptyStateCard({
                  iconName: 'shield',
                  iconColor: RokColor.textTertiary,
                  title: RBL($r('app.string.b4_audit_empty_title')),
                  subtitle: RBL($r('app.string.b4_audit_empty_desc'))
                })
              } else {
                Column() {
                  Repeat<AutoApproveAuditItem>(this.auditRecords)
                    .each((ri: RepeatItem<AutoApproveAuditItem>) => {
                      Column() {
                        Column({ space: 6 }) {
                          Row({ space: 8 }) {
                            RokStatusBadge({
                              text: this.auditDecisionLabel(ri.item.decision),
                              tone: this.auditDecisionTone(ri.item.decision),
                              compact: true
                            })

                            if (ri.item.tool.length > 0 || ri.item.surface.length > 0) {
                              Text((ri.item.tool.length > 0 ? ri.item.tool : ri.item.surface) +
                                (ri.item.tool.length > 0 && ri.item.surface.length > 0 ? (' · ' + ri.item.surface) : ''))
                                .fontSize(12)
                                .fontFamily('monospace')
                                .fontColor(RokColor.textSecondary)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .layoutWeight(1)
                            } else {
                              Blank()
                            }

                            if (ri.item.atMs > 0) {
                              Text(formatActivityTime(ri.item.atMs))
                                .fontSize(11)
                                .fontColor(RokColor.textTertiary)
                            }
                          }
                          .width('100%')

                          if (ri.item.target.length > 0) {
                            Text(ri.item.target)
                              .fontSize(13)
                              .lineHeight(18)
                              .fontFamily('monospace')
                              .fontColor(RokColor.textPrimary)
                              .maxLines(3)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                          }

                          if (ri.item.agentId.length > 0 || ri.item.ruleId.length > 0) {
                            Row({ space: 6 }) {
                              if (ri.item.agentId.length > 0) {
                                RokBotAvatar({
                                  agentId: ri.item.agentId,
                                  fallbackName: this.auditAgentLabel(ri.item.agentId),
                                  avatarSize: 18,
                                  animate: false,
                                  hideStatusBadge: true
                                })
                              }
                              Text(
                                (ri.item.agentId.length > 0 ? this.auditAgentLabel(ri.item.agentId) : '') +
                                (ri.item.agentId.length > 0 && ri.item.ruleId.length > 0 ? ' · ' : '') +
                                (ri.item.ruleId.length > 0 ? ('Rule ' + ri.item.ruleId.slice(0, 8)) : '')
                              )
                                .fontSize(11.5)
                                .fontColor(RokColor.textTertiary)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .layoutWeight(1)
                            }
                            .width('100%')
                            .alignItems(VerticalAlign.Center)
                          }
                        }
                        .width('100%')
                        .padding({ left: 14, right: 14, top: 12, bottom: 12 })

                        if (ri.index < this.auditRecords.length - 1) {
                          Row()
                            .width('100%')
                            .height(0.6)
                            .backgroundColor(RokColor.divider)
                            .margin({ left: 14 })
                        }
                      }
                    })
                    .key((rec: AutoApproveAuditItem, idx: number) => rec.id + '_' + String(rec.atMs) + '_' + String(idx))
                }
                .width('100%')
                .backgroundColor(RokColor.cardBg)
                .borderRadius(18)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .clip(true)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: Math.max(28, this.avoidBottomVp + 18) })
          } else {
          Column({ space: 16 }) {
            // Security Explanation Banner
            Row({ space: 10 }) {
              RokIcon({ name: 'shield', iconSize: 18, color: RokColor.blueAccent })
              Text(
                RBL($r('app.string.secrets_are_stored_encrypted_on_your_private'))
              )
                .fontSize(12.5)
                .lineHeight(18)
                .fontColor(RokColor.textSecondary)
                .layoutWeight(1)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(RokColor.accentSoft)
            .borderRadius(16)

            if (this.addPanelOpen) {
              Column({ space: 12 }) {
                Text(RBL($r('app.string.add_or_update_vault_secret')))
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)

                TextInput({
                  placeholder: RBL($r('app.string.secret_key_e_g_api_token')),
                  text: this.draftKey
                })
                  .height(44)
                  .fontSize(14.5)
                  .fontFamily('monospace')
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(12)
                  .onChange((val: string) => {
                    this.draftKey = val;
                  })

                Row({ space: 8 }) {
                  TextInput({
                    placeholder: RBL($r('app.string.enter_password_or_secret_value')),
                    text: this.draftValue
                  })
                    .type(InputType.Password)
                    .layoutWeight(1)
                    .height(44)
                    .fontSize(14.5)
                    .fontColor(RokColor.textPrimary)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(12)
                    .onChange((val: string) => {
                      this.draftValue = val;
                    })

                  PasteButton({
                    icon: PasteIconStyle.LINES,
                    text: PasteDescription.PASTE,
                    buttonType: ButtonType.Capsule
                  })
                    .fontSize(12)
                    .fontColor(RokColor.accentText)
                    .iconColor(RokColor.accentText)
                    .backgroundColor(RokColor.accent)
                    .height(34)
                    .padding({ left: 10, right: 10 })
                    .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                      if (result === PasteButtonOnClickResult.SUCCESS) {
                        void pasteboard.getSystemPasteboard().getData().then((data: pasteboard.PasteData) => {
                          const txt = (data.getPrimaryText() ?? '').trim();
                          if (txt.length > 0) {
                            RokHarmonyEffects.hapticTap();
                            this.draftValue = txt;
                          }
                        }).catch(() => {});
                      }
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Button(this.saving ? RBL($r('app.string.encrypting')) : RBL($r('app.string.save_to_vault_2')))
                  .width('100%')
                  .height(42)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.accentText)
                  .backgroundColor(RokColor.accent)
                  .borderRadius(21)
                  .enabled(!this.saving && this.draftKey.trim().length > 0 && this.draftValue.length > 0)
                  .clickEffect(RokHarmonyEffects.tactileFirm())
                  .onClick(() => {
                    void this.handleSaveSecret();
                  })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())
            }

            if (this.statusNotice.length > 0) {
              Text(this.statusNotice)
                .fontSize(12.5)
                .fontColor(RokColor.blueAccent)
                .padding({ left: 6, right: 6 })
            }

            // Section 1: Saved Vault Secrets
            Column({ space: 6 }) {
              SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.saved_vault_secrets')) }) })

              Column() {
                if (this.loading) {
                  Row({ space: 8 }) {
                    LoadingProgress().width(18).height(18).color(RokColor.textSecondary)
                    Text(RBL($r('app.string.loading_vault')))
                      .fontSize(14)
                      .fontColor(RokColor.textSecondary)
                  }
                  .width('100%')
                  .height(64)
                  .justifyContent(FlexAlign.Center)
                } else if (this.secrets.length === 0) {
                  Column({ space: 6 }) {
                    RokIcon({ name: 'lock', iconSize: 22, color: RokColor.textTertiary })
                    Text(RBL($r('app.string.no_secrets_stored_in_vault_yet')))
                      .fontSize(14)
                      .fontColor(RokColor.textSecondary)
                    Text(RBL($r('app.string.secrets_submitted_via_chat_cards_appear_here')))
                      .fontSize(12)
                      .fontColor(RokColor.textTertiary)
                      .textAlign(TextAlign.Center)
                      .padding({ left: 20, right: 20 })
                  }
                  .width('100%')
                  .padding({ top: 24, bottom: 24 })
                  .alignItems(HorizontalAlign.Center)
                } else {
                  Repeat<VaultSecretItem>(this.secrets)
                    .each((ri: RepeatItem<VaultSecretItem>) => {
                      Column() {
                        Row({ space: 12 }) {
                          Row() {
                            RokIcon({ name: 'lock', iconSize: 16, color: RokColor.blueAccent })
                          }
                          .width(34)
                          .height(34)
                          .justifyContent(FlexAlign.Center)
                          .backgroundColor(RokColor.accentSoft)
                          .borderRadius(10)

                          Column({ space: 2 }) {
                            Text(ri.item.name)
                              .fontSize(14.5)
                              .fontWeight(FontWeight.Bold)
                              .fontFamily('monospace')
                              .fontColor(RokColor.textPrimary)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            Text(
                              (ri.item.maskedHint.length > 0 ? ri.item.maskedHint : '********') +
                              (ri.item.updatedAtMs > 0 ? (' · ' + formatActivityTime(ri.item.updatedAtMs)) : '')
                            )
                              .fontSize(12)
                              .fontColor(RokColor.textSecondary)
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)

                          RokCircleIconButton({
                            iconName: 'pencil',
                            buttonSize: 34,
                            iconSize: 15,
                            iconColor: RokColor.textSecondary,
                            bgColor: RokColor.inputBg,
                            strokeColor: Color.Transparent,
                            onTap: () => {
                              this.draftKey = ri.item.name;
                              this.draftValue = '';
                              this.addPanelOpen = true;
                            }
                          })

                          RokCircleIconButton({
                            iconName: 'trash',
                            buttonSize: 34,
                            iconSize: 15,
                            iconColor: RokColor.danger,
                            bgColor: RokColor.dangerSoft,
                            strokeColor: Color.Transparent,
                            onTap: () => {
                              this.promptDeleteSecret(ri.item);
                            }
                          })
                        }
                        .width('100%')
                        .padding({ left: 14, right: 14, top: 12, bottom: 12 })

                        if (ri.index < this.secrets.length - 1) {
                          Row()
                            .width('100%')
                            .height(0.6)
                            .backgroundColor(RokColor.divider)
                            .margin({ left: 60 })
                        }
                      }
                    })
                    .key((sec: VaultSecretItem) => sec.name + '_' + String(sec.updatedAtMs) + '_' + this.appLanguage)
                }
              }
              .width('100%')
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .clip(true)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            // Section 2: Auto-Approve Rules (Remote Desktop & Sensitive Tool Rules)
            Column({ space: 8 }) {
              Row() {
                Text(RBL($r('app.string.always_allow_authorization_rules')))
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textSecondary)
                  .padding({ left: 6 })
                  .layoutWeight(1)

                Text(this.addRuleOpen ? RBL($r('app.string.cancel_3')) : RBL($r('app.string.add_rule')))
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.blueAccent)
                  .padding({ left: 8, right: 6 })
                  .onClick(() => {
                    RokHarmonyEffects.hapticTap();
                    this.addRuleOpen = !this.addRuleOpen;
                  })
              }
              .width('100%')

              if (this.addRuleOpen) {
                Column({ space: 10 }) {
                  TextArea({
                    placeholder: RBL($r('app.string.describe_actions_auto_review_should_always_a')),
                    text: this.draftRuleText
                  })
                    .constraintSize({ minHeight: 76, maxHeight: 140 })
                    .fontSize(14)
                    .fontColor(RokColor.textPrimary)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(12)
                    .onChange((val: string) => {
                      this.draftRuleText = val;
                    })

                  Button(this.savingRule ? RBL($r('app.string.saving')) : RBL($r('app.string.save_allow_rule')))
                    .width('100%')
                    .height(38)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.accentText)
                    .backgroundColor(RokColor.accent)
                    .borderRadius(19)
                    .enabled(!this.savingRule && this.draftRuleText.trim().length > 0)
                    .clickEffect(RokHarmonyEffects.tactileFirm())
                    .onClick(() => {
                      void this.handleSaveCustomRule();
                    })
                }
                .width('100%')
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .transition(RokHarmonyEffects.inlineCardTransition())
              }

              Column() {
                if (this.rules.length === 0) {
                  Text(RBL($r('app.string.no_always_allow_rules_saved_yet')))
                    .fontSize(13)
                    .fontColor(RokColor.textSecondary)
                    .textAlign(TextAlign.Center)
                    .width('100%')
                    .padding({ left: 18, right: 18, top: 20, bottom: 20 })
                } else {
                  Repeat<AutoApproveRuleItem>(this.rules)
                    .each((ri: RepeatItem<AutoApproveRuleItem>) => {
                      Column() {
                        Row({ space: 12 }) {
                          RokIcon({ name: 'shield', iconSize: 17, color: RokColor.success })
                          Column({ space: 3 }) {
                            Text(ri.item.rule)
                              .fontSize(13.5)
                              .lineHeight(19)
                              .fontColor(RokColor.textPrimary)
                              .wordBreak(WordBreak.BREAK_WORD)
                            Text(
                              ri.item.createdAtMs > 0
                                ? formatActivityTime(ri.item.createdAtMs)
                                : RBL($r('app.string.auto_review_always_allow_rule'))
                            )
                              .fontSize(11.5)
                              .fontColor(RokColor.textTertiary)
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)

                          Button(RBL($r('app.string.revoke_2')))
                            .height(30)
                            .fontSize(12)
                            .fontColor(RokColor.danger)
                            .backgroundColor(RokColor.dangerSoft)
                            .borderRadius(15)
                            .clickEffect(RokHarmonyEffects.tactileLight())
                            .onClick(() => {
                              this.promptDeleteRule(ri.item);
                            })
                        }
                        .width('100%')
                        .padding({ left: 14, right: 14, top: 11, bottom: 11 })

                        if (ri.index < this.rules.length - 1) {
                          Row()
                            .width('100%')
                            .height(0.6)
                            .backgroundColor(RokColor.divider)
                            .margin({ left: 44 })
                        }
                      }
                    })
                    .key((rule: AutoApproveRuleItem) => rule.id + '_' + rule.rule)
                }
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
          .width('100%')
          .padding({
            left: 16,
            right: 16,
            bottom: Math.max(28, this.avoidBottomVp + 18)
          })
          }
        }
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
      }
      .onRefreshing(() => {
        this.refreshing = true;
        void this.reloadAll();
      })
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
