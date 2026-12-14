import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import {
  PluginDescriptorItem,
  PluginMachineSummary,
  PluginMarketplaceItem,
  PluginRegistrySource,
  PluginUiLinkRef
} from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import {
  RokBadgeTone,
  RokCircleIconButton,
  RokEmptyStateCard,
  RokStatusBadge
} from '../../components/common/RokSurfaceKit';

@Builder
export function PluginsMarketplaceRouteBuilder(): void {
  RokRouteDestination({ routeName: 'plugins' }) {
    PluginsMarketplaceSheet({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct PluginsMarketplaceSheet {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();
  @Local tab: string = 'installed'; // 'installed' | 'marketplace'
  @Local loading: boolean = true;
  @Local busyPluginId: string = '';
  @Local searchQuery: string = '';
  @Local category: string = 'all';
  @Local machines: Array<PluginMachineSummary> = [];
  @Local catalog: Array<PluginMarketplaceItem> = [];
  @Local registries: Array<PluginRegistrySource> = [];
  @Local registrySheetOpen: boolean = false;
  @Local draftRegistryUrl: string = '';
  @Local draftRegistryName: string = '';
  @Local savingRegistry: boolean = false;

  private readonly store: RokAppStore = RokAppStore.getInstance();

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private isZh(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  aboutToAppear(): void {
    void this.reloadAll();
  }

  private tabSegments(): Array<RokSegmentItem> {
    return [
      { id: 'installed', label: RBL($r('app.string.plg_tab_installed')) },
      { id: 'marketplace', label: RBL($r('app.string.plg_tab_marketplace')) }
    ];
  }

  private categorySegments(): Array<RokSegmentItem> {
    return [
      { id: 'all', label: RBL($r('app.string.plg_cat_all')) },
      { id: 'development', label: RBL($r('app.string.plg_cat_dev')) },
      { id: 'automation', label: RBL($r('app.string.plg_cat_auto')) },
      { id: 'productivity', label: RBL($r('app.string.plg_cat_prod')) },
      { id: 'utilities', label: RBL($r('app.string.plg_cat_util')) }
    ];
  }

  private defaultMachineId(): string {
    return this.machines.length > 0 ? this.machines[0].machineId : '';
  }

  private async reloadAll(): Promise<void> {
    this.loading = true;
    try {
      const core = this.store.requireCore();
      const loadedMachines = await core.listDesktopPlugins();
      this.machines = loadedMachines;
      const mp = await core.searchPluginMarketplace(this.searchQuery, this.category, 'all');
      this.catalog = mp.items;
      this.registries = mp.registries;
    } catch {
      this.machines = [];
      this.catalog = [];
    } finally {
      this.loading = false;
    }
  }

  private async reloadMarketplace(): Promise<void> {
    try {
      const mp = await this.store.requireCore().searchPluginMarketplace(this.searchQuery, this.category, 'all');
      this.catalog = mp.items;
      this.registries = mp.registries;
    } catch {}
  }

  private openWorkbench(pluginId: string, machineId: string): void {
    const ref: PluginUiLinkRef = {
      pluginId: pluginId,
      sessionId: '',
      machineId: machineId,
      rawUrl: ''
    };
    this.ws.openPluginWorkbench(ref);
  }

  private async handleTogglePlugin(machineId: string, pluginId: string, enabled: boolean): Promise<void> {
    this.busyPluginId = pluginId;
    try {
      await this.store.requireCore().toggleMarketplacePlugin(pluginId, enabled, machineId);
      await this.reloadAll();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Error', true);
    } finally {
      this.busyPluginId = '';
    }
  }

  private async handleInstall(item: PluginMarketplaceItem): Promise<void> {
    this.busyPluginId = item.id;
    try {
      await this.store.requireCore().installMarketplacePlugin(item.id, this.defaultMachineId(), item.registryUrl);
      RokHarmonyEffects.hapticSuccess();
      await this.reloadAll();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Install failed', true);
    } finally {
      this.busyPluginId = '';
    }
  }

  private async handleUninstall(pluginId: string, machineId: string): Promise<void> {
    this.busyPluginId = pluginId;
    try {
      await this.store.requireCore().uninstallMarketplacePlugin(pluginId, machineId);
      await this.reloadAll();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Uninstall failed', true);
    } finally {
      this.busyPluginId = '';
    }
  }

  private async handleAddRegistry(): Promise<void> {
    const cleanUrl = this.draftRegistryUrl.trim();
    if (cleanUrl.length === 0 || this.savingRegistry) return;
    this.savingRegistry = true;
    try {
      this.registries = await this.store.requireCore().addPluginRegistry(cleanUrl, this.draftRegistryName.trim());
      this.draftRegistryUrl = '';
      this.draftRegistryName = '';
      RokHarmonyEffects.hapticSuccess();
      await this.reloadMarketplace();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Invalid registry URL', true);
    } finally {
      this.savingRegistry = false;
    }
  }

  private async handleRemoveRegistry(url: string): Promise<void> {
    this.savingRegistry = true;
    try {
      this.registries = await this.store.requireCore().removePluginRegistry(url);
      await this.reloadMarketplace();
    } catch {} finally {
      this.savingRegistry = false;
    }
  }

  private sourceLabel(source: string): string {
    if (source === 'official') return RBL($r('app.string.plg_source_official'));
    if (source === 'community') return RBL($r('app.string.plg_source_community'));
    return RBL($r('app.string.plg_source_third_party'));
  }

  private sourceTone(source: string): RokBadgeTone {
    if (source === 'official') return 'info';
    if (source === 'community') return 'success';
    return 'warning';
  }

  @Builder
  private buildRegistriesSheet() {
    Column({ space: 12 }) {
      TextInput({
        placeholder: RBL($r('app.string.plg_registry_url_placeholder')),
        text: this.draftRegistryUrl
      })
        .height(42)
        .fontSize(14)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(12)
        .onChange((val: string) => { this.draftRegistryUrl = val; })

      TextInput({
        placeholder: RBL($r('app.string.plg_registry_name_placeholder')),
        text: this.draftRegistryName
      })
        .height(42)
        .fontSize(14)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(12)
        .onChange((val: string) => { this.draftRegistryName = val; })

      Button(RBL($r('app.string.plg_registry_add')), { type: ButtonType.Capsule, stateEffect: true })
        .width('100%')
        .height(40)
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.accentText)
        .backgroundColor(RokColor.accent)
        .enabled(!this.savingRegistry && this.draftRegistryUrl.trim().length > 0)
        .onClick(() => { void this.handleAddRegistry(); })

      Column({ space: 8 }) {
        Repeat<PluginRegistrySource>(this.registries)
          .each((ri: RepeatItem<PluginRegistrySource>) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(ri.item.name)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textPrimary)
                Text(ri.item.url)
                  .fontSize(11.5)
                  .fontColor(RokColor.textTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (!ri.item.builtin) {
                RokCircleIconButton({
                  iconName: 'trash',
                  buttonSize: 32,
                  iconSize: 14,
                  iconColor: RokColor.danger,
                  onTap: () => { void this.handleRemoveRegistry(ri.item.url); }
                })
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(14)
            .border({ width: 0.6, color: RokColor.cardBorder })
          })
          .key((r: PluginRegistrySource) => r.id + '_' + r.url)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: Math.max(24, this.avoidBottomVp + 14) })
  }

  build() {
    Column({ space: 10 }) {
      RokPageHeader({ title: RBL($r('app.string.plg_title')), onBack: () => this.onClose() }) {
        Row({ space: 8 }) {
          RokCircleIconButton({
            iconName: 'link',
            buttonSize: 36,
            iconSize: 16,
            onTap: () => { this.registrySheetOpen = true; }
          })
          RokCircleIconButton({
            iconName: 'refresh',
            buttonSize: 36,
            iconSize: 16,
            loading: this.loading,
            onTap: () => { void this.reloadAll(); }
          })
        }
      }

      Row() {
        RokSegmentControl({
          items: this.tabSegments(),
          selectedId: this.tab,
          onChange: (next: string) => { this.tab = next; }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 12 }) {
            if (this.tab === 'installed') {
              if (this.machines.length === 0) {
                RokEmptyStateCard({
                  iconName: 'grid',
                  iconColor: RokColor.textTertiary,
                  title: RBL($r('app.string.plg_no_online_machine')),
                  actionLabel: RBL($r('app.string.plg_open_workbench')),
                  onAction: () => { this.openWorkbench('coding-agents', ''); }
                })
              } else {
                Repeat<PluginMachineSummary>(this.machines)
                  .each((mItem: RepeatItem<PluginMachineSummary>) => {
                    Column({ space: 8 }) {
                      SubHeaderV2({
                        title: new SubHeaderV2Title({
                          primaryTitle: mItem.item.label + ' (' + mItem.item.platform + ')'
                        })
                      })

                      Repeat<PluginDescriptorItem>(mItem.item.plugins)
                        .each((pItem: RepeatItem<PluginDescriptorItem>) => {
                          Column({ space: 8 }) {
                            Row({ space: 8 }) {
                              RokIcon({
                                name: pItem.item.id === 'coding-agents' ? 'terminal' : 'grid',
                                iconSize: 18,
                                color: RokColor.blueAccent
                              })
                              Column({ space: 2 }) {
                                Row({ space: 6 }) {
                                  Text(pItem.item.name)
                                    .fontSize(14.5)
                                    .fontWeight(FontWeight.Bold)
                                    .fontColor(RokColor.textPrimary)
                                  Text('v' + pItem.item.version)
                                    .fontSize(11)
                                    .fontColor(RokColor.textTertiary)
                                  if (pItem.item.experimental) {
                                    RokStatusBadge({
                                      text: RBL($r('app.string.plg_experimental_tag')),
                                      tone: 'warning',
                                      compact: true
                                    })
                                  }
                                }
                                if (pItem.item.description.length > 0) {
                                  Text(pItem.item.description)
                                    .fontSize(12.5)
                                    .fontColor(RokColor.textSecondary)
                                    .maxLines(2)
                                }
                              }
                              .alignItems(HorizontalAlign.Start)
                              .layoutWeight(1)

                              Toggle({ type: ToggleType.Switch, isOn: pItem.item.enabled })
                                .selectedColor(RokColor.blueAccent)
                                .enabled(this.busyPluginId !== pItem.item.id)
                                .onChange((isOn: boolean) => {
                                  if (isOn !== pItem.item.enabled) {
                                    void this.handleTogglePlugin(mItem.item.machineId, pItem.item.id, isOn);
                                  }
                                })
                            }
                            .width('100%')

                            Row({ space: 8 }) {
                              if (pItem.item.hasUi || pItem.item.id === 'coding-agents') {
                                Button(RBL($r('app.string.plg_open_workbench')), { type: ButtonType.Capsule, stateEffect: true })
                                  .height(32)
                                  .fontSize(12)
                                  .fontWeight(FontWeight.Medium)
                                  .fontColor(RokColor.accentText)
                                  .backgroundColor(RokColor.accent)
                                  .padding({ left: 14, right: 14 })
                                  .clickEffect(RokHarmonyEffects.tactileLight())
                                  .onClick(() => { this.openWorkbench(pItem.item.id, mItem.item.machineId); })
                              }
                              if (!pItem.item.builtin) {
                                Button(RBL($r('app.string.plg_uninstall')), { type: ButtonType.Capsule, stateEffect: true })
                                  .height(32)
                                  .fontSize(12)
                                  .fontColor(RokColor.danger)
                                  .backgroundColor(RokColor.dangerSoft)
                                  .padding({ left: 12, right: 12 })
                                  .enabled(this.busyPluginId !== pItem.item.id)
                                  .onClick(() => { void this.handleUninstall(pItem.item.id, mItem.item.machineId); })
                              }
                            }
                          }
                          .alignItems(HorizontalAlign.Start)
                          .width('100%')
                          .padding(14)
                          .backgroundColor(RokColor.cardBg)
                          .borderRadius(16)
                          .border({ width: 0.8, color: RokColor.cardBorder })
                        })
                        .key((p: PluginDescriptorItem) => mItem.item.machineId + ':' + p.id + ':' + (p.enabled ? '1' : '0'))
                    }
                    .width('100%')
                  })
                  .key((m: PluginMachineSummary) => m.machineId + '_' + String(m.plugins.length))
              }
            } else {
              TextInput({
                placeholder: RBL($r('app.string.plg_search_placeholder')),
                text: this.searchQuery
              })
                .height(42)
                .fontSize(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(14)
                .border({ width: 0.6, color: RokColor.cardBorder })
                .onChange((val: string) => {
                  this.searchQuery = val;
                  void this.reloadMarketplace();
                })

              RokSegmentControl({
                items: this.categorySegments(),
                selectedId: this.category,
                onChange: (nextCat: string) => {
                  this.category = nextCat;
                  void this.reloadMarketplace();
                }
              })

              Repeat<PluginMarketplaceItem>(this.catalog)
                .each((ri: RepeatItem<PluginMarketplaceItem>) => {
                  Column({ space: 8 }) {
                    Row({ space: 8 }) {
                      Column({ space: 3 }) {
                        Row({ space: 6 }) {
                          Text(this.isZh() ? ri.item.nameZh : ri.item.nameEn)
                            .fontSize(14.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(RokColor.textPrimary)
                          RokStatusBadge({
                            text: this.sourceLabel(ri.item.source),
                            tone: this.sourceTone(ri.item.source),
                            compact: true
                          })
                          if (ri.item.experimental) {
                            RokStatusBadge({
                              text: RBL($r('app.string.plg_experimental_tag')),
                              tone: 'warning',
                              compact: true
                            })
                          }
                        }
                        Text(ri.item.author + ' · v' + ri.item.version)
                          .fontSize(11.5)
                          .fontColor(RokColor.textTertiary)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      if (ri.item.installed || ri.item.builtin) {
                        RokStatusBadge({
                          text: RBL($r('app.string.plg_installed')),
                          tone: 'success',
                          compact: true
                        })
                      } else {
                        Button(RBL($r('app.string.plg_install')), { type: ButtonType.Capsule, stateEffect: true })
                          .height(32)
                          .fontSize(12.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.accentText)
                          .backgroundColor(RokColor.accent)
                          .padding({ left: 14, right: 14 })
                          .enabled(this.busyPluginId !== ri.item.id && this.machines.length > 0)
                          .onClick(() => { void this.handleInstall(ri.item); })
                      }
                    }
                    .width('100%')

                    Text(this.isZh() ? ri.item.descriptionZh : ri.item.descriptionEn)
                      .fontSize(12.5)
                      .lineHeight(18)
                      .fontColor(RokColor.textSecondary)
                      .maxLines(3)

                    if (ri.item.hasUi && (ri.item.installed || ri.item.builtin)) {
                      Button(RBL($r('app.string.plg_open_workbench')), { type: ButtonType.Capsule, stateEffect: true })
                        .height(30)
                        .fontSize(12)
                        .fontColor(RokColor.blueAccent)
                        .backgroundColor(RokColor.blueTint)
                        .padding({ left: 12, right: 12 })
                        .onClick(() => { this.openWorkbench(ri.item.id, this.defaultMachineId()); })
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                  .padding(14)
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(16)
                  .border({ width: 0.8, color: RokColor.cardBorder })
                })
                .key((item: PluginMarketplaceItem) => item.id + '_' + (item.installed ? '1' : '0') + '_' + this.busyPluginId)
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

      Column()
        .width(0)
        .height(0)
        .bindSheet(this.registrySheetOpen, this.buildRegistriesSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: true,
          title: { title: RBL($r('app.string.plg_registries_title')) },
          preferType: SheetType.CENTER,
          backgroundColor: RokColor.bgSecondary,
          onDisappear: () => { this.registrySheetOpen = false; }
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
