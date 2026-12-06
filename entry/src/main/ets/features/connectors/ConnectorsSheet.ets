import { common } from '@kit.AbilityKit';
import {
  ConnectorPluginItem,
  ConnectorToolPermissionItem,
  ConnectorVariableField
} from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokChoiceOption, RokChoiceSheet } from '../../components/common/RokChoiceSheet';
import { RokIcon } from '../../components/common/RokIcon';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokPageHeader } from '../../components/common/RokPageHeader';

@Builder
export function ConnectorsRouteBuilder(): void {
  RokRouteDestination({ routeName: 'connectors' }) {
    ConnectorsSheet({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct ConnectorsSheet {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local tab: string = 'installed'; // 'installed' | 'marketplace'
  @Local plugins: Array<ConnectorPluginItem> = [];
  @Local loading: boolean = true;
  @Local activePluginId: string = '';
  @Local fieldInputs: Map<string, string> = new Map<string, string>();
  @Local busyPluginId: string = '';

  // Tool permission choice sheet
  @Local permSheetOpen: boolean = false;
  @Local permTargetNumericId: string = '';
  @Local permTargetToolName: string = '';
  @Local permCurrentVal: string = 'NEEDS_APPROVAL';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadPlugins();
  }


  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private tabs(): Array<RokSegmentItem> {
    return [
      { id: 'installed', label: RBL($r('app.string.installed')) },
      { id: 'marketplace', label: RBL($r('app.string.directory')) }
    ];
  }

  private permOptions(): Array<RokChoiceOption> {
    return [
      { id: 'ALWAYS_ALLOW', title: RBL($r('app.string.always_allow')), subtitle: RBL($r('app.string.run_without_approval_prompts')) },
      { id: 'NEEDS_APPROVAL', title: RBL($r('app.string.needs_approval')), subtitle: RBL($r('app.string.ask_before_running')) },
      { id: 'BLOCKED', title: RBL($r('app.string.blocked')), subtitle: RBL($r('app.string.disallow_this_tool')) }
    ];
  }

  private async reloadPlugins(): Promise<void> {
    this.loading = true;
    try {
      this.plugins = await this.store.requireCore().listConnectorPlugins();
    } catch {
      this.plugins = [];
    }
    this.loading = false;
  }

  private visiblePlugins(): Array<ConnectorPluginItem> {
    const out: Array<ConnectorPluginItem> = [];
    for (let i = 0; i < this.plugins.length; i++) {
      if (this.tab === 'installed' ? this.plugins[i].installed : true) {
        out.push(this.plugins[i]);
      }
    }
    return out;
  }

  private async installPlugin(item: ConnectorPluginItem): Promise<void> {
    this.busyPluginId = item.id;
    try {
      const vars: Record<string, string> = {};
      for (let i = 0; i < item.fields.length; i++) {
        const k = item.fields[i].key;
        const val = this.fieldInputs.get(item.id + ':' + k) ?? '';
        if (val.trim().length > 0) {
          vars[k] = val.trim();
        }
      }
      await this.store.requireCore().installOrUpdateConnector(item.id, vars);
      if (item.authType === 'oauth' && item.oauthAuthorizeUrl.length > 0 && !item.oauthConnected) {
        try {
          void this.getUiContext().openLink(item.oauthAuthorizeUrl, { appLinkingOnly: false });
        } catch {}
      }
      this.activePluginId = '';
      await this.reloadPlugins();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.failed_to_configure_connector')),
        true
      );
    } finally {
      this.busyPluginId = '';
    }
  }

  private toolsPermissionSignature(item: ConnectorPluginItem): string {
    const parts: Array<string> = [];
    for (let i = 0; i < item.tools.length; i++) {
      parts.push(item.tools[i].toolName + '=' + item.tools[i].permission);
    }
    return parts.join(',');
  }

  private applyOptimisticToolPermission(numericId: string, toolName: string, permission: string): void {
    const nextPlugins: Array<ConnectorPluginItem> = [];
    for (let i = 0; i < this.plugins.length; i++) {
      const p = this.plugins[i];
      if (p.numericId === numericId) {
        const nextTools: Array<ConnectorToolPermissionItem> = [];
        for (let t = 0; t < p.tools.length; t++) {
          const tl = p.tools[t];
          nextTools.push({
            toolName: tl.toolName,
            permission: tl.toolName === toolName ? permission : tl.permission
          });
        }
        nextPlugins.push({
          id: p.id,
          numericId: p.numericId,
          name: p.name,
          description: p.description,
          logoUrl: p.logoUrl,
          installed: p.installed,
          authType: p.authType,
          oauthAuthorizeUrl: p.oauthAuthorizeUrl,
          oauthConnected: p.oauthConnected,
          oauthAdded: p.oauthAdded,
          fields: p.fields,
          tools: nextTools
        });
      } else {
        nextPlugins.push(p);
      }
    }
    this.plugins = nextPlugins;
  }

  @Builder
  private buildPermSheet() {
    RokChoiceSheet({
      subtitle: RBL($r('app.string.mcp_tool_execution_policy')),
      multiSelect: false,
      options: this.permOptions(),
      selectedIds: [this.permCurrentVal],
      onSelectSingle: (picked: string) => {
        this.permCurrentVal = picked;
        this.applyOptimisticToolPermission(this.permTargetNumericId, this.permTargetToolName, picked);
        void this.store.requireCore().setConnectorToolPermission(
          this.permTargetNumericId,
          this.permTargetToolName,
          picked
        ).then(() => {
          void this.reloadPlugins();
        });
      },
      onClose: () => {
        this.permSheetOpen = false;
      }
    })
  }

  private promptUninstallPlugin(item: ConnectorPluginItem): void {
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.remove_connector')),
      message: RBL($r('app.string.disable_and_remove_x'), item.name),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.remove')),
        fontColor: RokColor.danger,
        action: () => {
          void this.uninstallConfirmed(item.id);
        }
      }
    });
  }

  private async uninstallConfirmed(pluginId: string): Promise<void> {
    await this.store.requireCore().uninstallConnector(pluginId);
    await this.reloadPlugins();
  }

  build() {
    Column({ space: 12 }) {
      RokPageHeader({ title: RBL($r('app.string.connected_apps')), onBack: () => this.onClose() })

      Row() {
        RokSegmentControl({
          items: this.tabs(),
          selectedId: this.tab,
          onChange: (id: string) => { this.tab = id; }
        })
      }
      .width('100%')
      .padding({ left: 20, right: 20 })

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.visiblePlugins().length === 0) {
        Column({ space: 8 }) {
          RokIcon({ name: 'layers', iconSize: 34, color: RokColor.textTertiary })
          Text(RBL($r('app.string.no_connectors_configured_on_host_yet')))
            .fontSize(13)
            .fontColor(RokColor.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ left: 32, right: 32 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 10 }) {
          Repeat<ConnectorPluginItem>(this.visiblePlugins())
            .each((ri: RepeatItem<ConnectorPluginItem>) => {
              ListItem() {
                Column({ space: 10 }) {
                  Row({ space: 10 }) {
                    Row() {
                      RokIcon({ name: 'layers', iconSize: 18, color: RokColor.textPrimary })
                    }
                    .width(38)
                    .height(38)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor(RokColor.accentSoft)
                    .borderRadius(10)

                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        Text(ri.item.name)
                          .fontSize(15)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: '72%' })

                        if (ri.item.authType === 'oauth' && ri.item.oauthConnected) {
                          Text(RBL($r('app.string.oauth_connected_badge')))
                            .fontSize(10.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor('#16A34A')
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .backgroundColor('#1A16A34A')
                            .borderRadius(99)
                        } else if (ri.item.authType === 'oauth' && (ri.item.oauthAdded === true || ri.item.installed)) {
                          Text(RBL($r('app.string.oauth_added_badge')))
                            .fontSize(10.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(RokColor.warning)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .backgroundColor(RokColor.warningSoft)
                            .borderRadius(99)
                        }
                      }
                      Text(ri.item.description)
                        .fontSize(12)
                        .fontColor(RokColor.textSecondary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    if (!this.store.isMemberRole()) {
                      if (ri.item.installed) {
                        Button(RBL($r('app.string.remove')))
                          .height(30)
                          .fontSize(12)
                          .fontColor(RokColor.danger)
                          .backgroundColor(RokColor.dangerSoft)
                          .borderRadius(15)
                          .onClick(() => {
                            this.promptUninstallPlugin(ri.item);
                          })
                      } else {
                        Button(RBL($r('app.string.install')))
                          .height(30)
                          .fontSize(12)
                          .fontColor(RokColor.accentText)
                          .backgroundColor(RokColor.accent)
                          .borderRadius(15)
                          .onClick(() => {
                            if (ri.item.fields.length > 0) {
                              this.activePluginId = this.activePluginId === ri.item.id ? '' : ri.item.id;
                            } else {
                              void this.installPlugin(ri.item);
                            }
                          })
                      }
                    }
                  }
                  .width('100%')
                  .onClick(() => {
                    this.activePluginId = this.activePluginId === ri.item.id ? '' : ri.item.id;
                  })

                  // Variable Configuration + Tool Permissions
                  if (this.activePluginId === ri.item.id && !this.store.isMemberRole()) {
                    if (ri.item.fields.length > 0) {
                      Repeat<ConnectorVariableField>(ri.item.fields)
                        .each((fldItem: RepeatItem<ConnectorVariableField>) => {
                          TextInput({
                            placeholder: fldItem.item.title + (fldItem.item.configured ? RBL($r('app.string.configured')) : ''),
                            text: this.fieldInputs.get(ri.item.id + ':' + fldItem.item.key) ?? ''
                          })
                            .type(fldItem.item.secret ? InputType.Password : InputType.Normal)
                            .height(40)
                            .fontSize(13)
                            .backgroundColor(RokColor.inputBg)
                            .borderRadius(10)
                            .onChange((val: string) => {
                              this.fieldInputs.set(ri.item.id + ':' + fldItem.item.key, val);
                            })
                        })
                        .key((fld: ConnectorVariableField) => fld.key)

                      Button(this.busyPluginId === ri.item.id ? RBL($r('app.string.saving')) : RBL($r('app.string.save_enable')))
                        .width('100%')
                        .height(36)
                        .fontSize(13)
                        .fontColor(RokColor.accentText)
                        .backgroundColor(RokColor.accent)
                        .borderRadius(10)
                        .onClick(() => {
                          void this.installPlugin(ri.item);
                        })
                    }

                    if (ri.item.tools.length > 0) {
                      Column({ space: 6 }) {
                        Text(RBL($r('app.string.tool_permissions')))
                          .fontSize(12)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.textSecondary)

                        Repeat<ConnectorToolPermissionItem>(ri.item.tools)
                          .each((tlItem: RepeatItem<ConnectorToolPermissionItem>) => {
                            Row() {
                              Text(tlItem.item.toolName)
                                .fontSize(13)
                                .fontFamily('monospace')
                                .fontColor(RokColor.textPrimary)
                                .layoutWeight(1)
                              Text(tlItem.item.permission)
                                .fontSize(11)
                                .fontColor(RokColor.textSecondary)
                                .margin({ right: 4 })
                              RokIcon({ name: 'chevronRight', iconSize: 13, color: RokColor.textTertiary })
                            }
                            .width('100%')
                            .padding(8)
                            .backgroundColor(RokColor.bgPrimary)
                            .borderRadius(8)
                            .onClick(() => {
                              this.permTargetNumericId = ri.item.numericId;
                              this.permTargetToolName = tlItem.item.toolName;
                              this.permCurrentVal = tlItem.item.permission;
                              this.permSheetOpen = true;
                            })
                          })
                          .key((tl: ConnectorToolPermissionItem) => tl.toolName + '_' + tl.permission)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .width('100%')
                    }
                  }
                }
                .width('100%')
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(18)
                .border({ width: 1, color: RokColor.cardBorder })
              }
            })
            .key((item: ConnectorPluginItem) =>
              item.id + '_' + (item.installed ? '1' : '0') + '_' + (item.oauthConnected ? '1' : '0') + '_' +
              (item.oauthAdded ? '1' : '0') + '_' +
              (this.activePluginId === item.id ? 'open' : 'closed') + '_' + this.toolsPermissionSignature(item))
            .virtualScroll({
              totalCount: this.visiblePlugins().length,
              reusable: true,
              memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
            })
        }
        .cachedCount(8)
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, bottom: Math.max(24, this.avoidBottomVp + 14) })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet(this.permSheetOpen, this.buildPermSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      title: { title: RBL($r('app.string.tool_permission')), subtitle: this.permTargetToolName },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgElevated,
      onDisappear: () => {
        this.permSheetOpen = false;
      }
    })
  }
}
