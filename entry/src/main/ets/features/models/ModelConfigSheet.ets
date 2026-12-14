import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  BotModelRoute,
  ModelCatalogItem,
  ModelConfigState,
  ModelProfileItem,
  ModelProviderItem,
  ModelReloadStatus,
  RokAgentSummary,
  ScenarioRoutesConfig
} from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokBotListRow } from '../../components/common/RokBotComponents';
import { RokChoiceOption, RokChoiceSheet } from '../../components/common/RokChoiceSheet';
import { RokIcon } from '../../components/common/RokIcon';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokPageHeader } from '../../components/common/RokPageHeader';

interface ScenarioDescriptor {
  key: string;
  title: string;
  subtitle: string;
}

@Builder
export function ModelConfigRouteBuilder(): void {
  RokRouteDestination({ routeName: 'models' }) {
    ModelConfigRouteView()
  }
}

@ComponentV2
struct ModelConfigRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    ModelConfigSheet({
      agents: this.store.agents,
      onSaved: () => {
        this.store.needsModelBannerVisible = false;
        this.store.bumpBotMeta();
        void this.store.refreshStatusAndProfile();
      },
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct ModelConfigSheet {
  @Param agents: Array<RokAgentSummary> = [];
  @Event onSaved: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local tab: string = 'routes'; // 'routes' | 'providers' | 'profiles'
  @Local loading: boolean = true;
  @Local saving: boolean = false;
  @Local forcingReload: boolean = false;
  @Local pendingForceAfterPassword: boolean = false;
  @Local reloadState: ModelReloadStatus = {
    status: '',
    runningTurns: 0,
    forceable: false,
    forceRequestedAt: '',
    revision: ''
  };
  @Local testingProfileId: string = '';
  @Local statusMessage: string = '';
  @Local isError: boolean = false;
  @Local configRev: number = 0;

  // Ephemeral admin password (memory-only, never persisted)
  @Local adminPasswordModalOpen: boolean = false;
  @Local ephemeralAdminPassword: string = '';

  @Local config: ModelConfigState = {
    providers: [],
    profiles: [],
    defaultPrimaryProfileId: '',
    defaultFallbackProfileIds: [],
    scenarioRoutes: {
      suggestions: '',
      compaction: '',
      memory: '',
      autoReview: '',
      subagent: '',
      automation: '',
      proactive: ''
    },
    botRoutes: [],
    rawAdaptiveRoutingJson: ''
  };

  // Choice Sheet state
  @Local pickerOpen: boolean = false;
  @Local pickerTitle: string = '';
  @Local pickerMulti: boolean = false;
  @Local pickerOptions: Array<RokChoiceOption> = [];
  @Local pickerSelected: Array<string> = [];
  private pickerCallback: (ids: Array<string>) => void = () => {};

  // Inline Provider form
  @Local editingProviderId: string = '';
  @Local provName: string = '';
  @Local provFormat: string = 'openai';
  @Local provBaseUrl: string = '';
  @Local provApiKey: string = '';

  // Inline Profile form
  @Local editingProfileId: string = '';
  @Local profName: string = '';
  @Local profProviderId: string = '';
  @Local profModelId: string = '';
  @Local profEffort: string = 'default';
  @Local profCtxWindow: string = '0';
  @Local catalogLoading: boolean = false;

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.loadConfig();
  }


  private tabs(): Array<RokSegmentItem> {
    return [
      { id: 'routes', label: RBL($r('app.string.routes')) },
      { id: 'profiles', label: RBL($r('app.string.profiles')) },
      { id: 'providers', label: RBL($r('app.string.providers')) }
    ];
  }

  private scenarios(): Array<ScenarioDescriptor> {
    return [
      { key: 'suggestions', title: RBL($r('app.string.input_suggestions')), subtitle: RBL($r('app.string.prompt_suggestions')) },
      { key: 'summarization', title: RBL($r('app.string.context_compaction')), subtitle: RBL($r('app.string.conversation_summarization')) },
      { key: 'memoryExtraction', title: RBL($r('app.string.memory_extraction')), subtitle: RBL($r('app.string.long_term_memory')) },
      { key: 'autoReview', title: RBL($r('app.string.auto_review_2')), subtitle: RBL($r('app.string.risk_classification')) },
      { key: 'subagent', title: RBL($r('app.string.subagent')), subtitle: RBL($r('app.string.delegated_subagents')) },
      { key: 'automation', title: RBL($r('app.string.automations')), subtitle: RBL($r('app.string.scheduled_automations')) },
      { key: 'proactive', title: RBL($r('app.string.b1_proactive_interactions')), subtitle: RBL($r('app.string.b1_proactive_enable_global_desc')) }
    ];
  }

  private async loadConfig(): Promise<void> {
    if (!this.store.canConfigureModels()) {
      this.isError = true;
      this.statusMessage = RBL($r('app.string.member_model_readonly_notice'));
      this.loading = false;
      return;
    }
    this.loading = true;
    try {
      const loaded = await this.store.requireCore().getModelConfig();
      this.config = loaded;
      if (loaded.reload !== undefined) {
        this.reloadState = loaded.reload;
      } else if (this.store.hostStatus.reload !== undefined) {
        this.reloadState = this.store.hostStatus.reload;
      }
    } catch {
      this.isError = true;
      this.statusMessage = !this.store.canConfigureModels()
        ? RBL($r('app.string.member_model_readonly_notice'))
        : RBL($r('app.string.failed_to_load_model_settings'));
    }
    this.loading = false;
  }

  private profileNameById(id: string): string {
    if (id.length === 0) {
      return RBL($r('app.string.follow_default_route'));
    }
    for (let i = 0; i < this.config.profiles.length; i++) {
      if (this.config.profiles[i].id === id) {
        return this.config.profiles[i].name + ' (' + this.config.profiles[i].modelId + ')';
      }
    }
    return id;
  }

  private providerNameById(id: string): string {
    for (let i = 0; i < this.config.providers.length; i++) {
      if (this.config.providers[i].id === id) {
        return this.config.providers[i].name;
      }
    }
    return RBL($r('app.string.select_provider'));
  }

  private buildProfileOptions(includeFollowDefault: boolean): Array<RokChoiceOption> {
    const opts: Array<RokChoiceOption> = [];
    if (includeFollowDefault) {
      opts.push({
        id: '',
        title: RBL($r('app.string.follow_default_route')),
        subtitle: RBL($r('app.string.use_the_global_primary_fallback_route'))
      });
    }
    for (let i = 0; i < this.config.profiles.length; i++) {
      const p = this.config.profiles[i];
      opts.push({
        id: p.id,
        title: p.name,
        subtitle: p.modelId + ' | ' + this.providerNameById(p.providerId),
        badgeText: p.reasoningEffort !== 'default' ? p.reasoningEffort : ''
      });
    }
    return opts;
  }

  private openSingleChoice(title: string, options: Array<RokChoiceOption>, current: string, onPick: (val: string) => void): void {
    this.pickerTitle = title;
    this.pickerMulti = false;
    this.pickerOptions = options;
    this.pickerSelected = [current];
    this.pickerCallback = (ids: Array<string>) => {
      onPick(ids.length > 0 ? ids[0] : '');
    };
    this.pickerOpen = true;
  }

  private openMultiChoice(title: string, options: Array<RokChoiceOption>, current: Array<string>, onPick: (vals: Array<string>) => void): void {
    this.pickerTitle = title;
    this.pickerMulti = true;
    this.pickerOptions = options;
    this.pickerSelected = current;
    this.pickerCallback = (ids: Array<string>) => {
      const clamped: Array<string> = [];
      for (let i = 0; i < ids.length && i < 8; i++) {
        clamped.push(ids[i]);
      }
      onPick(clamped);
    };
    this.pickerOpen = true;
  }

  private scenarioValue(key: string): string {
    const sr = this.config.scenarioRoutes;
    if (key === 'suggestions') return sr.suggestions;
    if (key === 'summarization') return sr.compaction;
    if (key === 'memoryExtraction') return sr.memory;
    if (key === 'autoReview') return sr.autoReview;
    if (key === 'subagent') return sr.subagent;
    if (key === 'automation') return sr.automation;
    if (key === 'proactive') return sr.proactive;
    return '';
  }

  private isMemberScope(): boolean {
    return this.config.scope === 'member' || this.store.isMemberModelScope();
  }

  private commitConfig(next: ModelConfigState): void {
    this.config = {
      scope: this.config.scope,
      hostDefaultPrimaryProfileId: this.config.hostDefaultPrimaryProfileId,
      reload: this.config.reload,
      providers: next.providers,
      profiles: next.profiles,
      defaultPrimaryProfileId: next.defaultPrimaryProfileId,
      defaultFallbackProfileIds: next.defaultFallbackProfileIds,
      scenarioRoutes: {
        suggestions: next.scenarioRoutes.suggestions,
        compaction: next.scenarioRoutes.compaction,
        memory: next.scenarioRoutes.memory,
        autoReview: next.scenarioRoutes.autoReview,
        subagent: next.scenarioRoutes.subagent,
        automation: next.scenarioRoutes.automation,
        proactive: next.scenarioRoutes.proactive
      },
      botRoutes: next.botRoutes,
      rawAdaptiveRoutingJson: next.rawAdaptiveRoutingJson
    };
    this.configRev += 1;
  }

  private setScenarioValue(key: string, profileId: string): void {
    const sr = this.config.scenarioRoutes;
    const nextSr: ScenarioRoutesConfig = {
      suggestions: key === 'suggestions' ? profileId : sr.suggestions,
      compaction: key === 'summarization' ? profileId : sr.compaction,
      memory: key === 'memoryExtraction' ? profileId : sr.memory,
      autoReview: key === 'autoReview' ? profileId : sr.autoReview,
      subagent: key === 'subagent' ? profileId : sr.subagent,
      automation: key === 'automation' ? profileId : sr.automation,
      proactive: key === 'proactive' ? profileId : sr.proactive
    };
    this.commitConfig({
      providers: this.config.providers,
      profiles: this.config.profiles,
      defaultPrimaryProfileId: this.config.defaultPrimaryProfileId,
      defaultFallbackProfileIds: this.config.defaultFallbackProfileIds,
      scenarioRoutes: nextSr,
      botRoutes: this.config.botRoutes,
      rawAdaptiveRoutingJson: this.config.rawAdaptiveRoutingJson
    });
  }

  private botRoutePrimary(agentId: string): string {
    for (let i = 0; i < this.config.botRoutes.length; i++) {
      if (this.config.botRoutes[i].agentId === agentId) {
        return this.config.botRoutes[i].primaryProfileId;
      }
    }
    return '';
  }

  private setBotRoutePrimary(agentId: string, profileId: string): void {
    const next: Array<BotModelRoute> = [];
    let updated = false;
    for (let i = 0; i < this.config.botRoutes.length; i++) {
      const r = this.config.botRoutes[i];
      if (r.agentId === agentId) {
        updated = true;
        if (profileId.length > 0) {
          next.push({
            agentId: agentId,
            primaryProfileId: profileId,
            fallbackProfileIds: r.fallbackProfileIds
          });
        }
      } else {
        next.push(r);
      }
    }
    if (!updated && profileId.length > 0) {
      next.push({
        agentId: agentId,
        primaryProfileId: profileId,
        fallbackProfileIds: []
      });
    }
    this.commitConfig({
      providers: this.config.providers,
      profiles: this.config.profiles,
      defaultPrimaryProfileId: this.config.defaultPrimaryProfileId,
      defaultFallbackProfileIds: this.config.defaultFallbackProfileIds,
      scenarioRoutes: this.config.scenarioRoutes,
      botRoutes: next,
      rawAdaptiveRoutingJson: this.config.rawAdaptiveRoutingJson
    });
  }

  private saveInlineProvider(): void {
    if (this.provName.trim().length === 0 || this.provBaseUrl.trim().length === 0) {
      this.isError = true;
      this.statusMessage = RBL($r('app.string.enter_provider_name_and_base_url'));
      return;
    }
    const id = this.editingProviderId.length > 0 && this.editingProviderId !== '__new__'
      ? this.editingProviderId
      : 'prov_' + util.generateRandomUUID(true).substring(0, 8);
    const next: Array<ModelProviderItem> = [];
    let replaced = false;
    for (let i = 0; i < this.config.providers.length; i++) {
      if (this.config.providers[i].id === id) {
        replaced = true;
        next.push({
          id: id,
          name: this.provName.trim(),
          apiFormat: this.provFormat,
          baseUrl: this.provBaseUrl.trim(),
          apiKey: this.provApiKey.trim(),
          hasSavedKey: this.provApiKey.trim().length > 0 || this.config.providers[i].hasSavedKey
        });
      } else {
        next.push(this.config.providers[i]);
      }
    }
    if (!replaced) {
      next.push({
        id: id,
        name: this.provName.trim(),
        apiFormat: this.provFormat,
        baseUrl: this.provBaseUrl.trim(),
        apiKey: this.provApiKey.trim(),
        hasSavedKey: this.provApiKey.trim().length > 0
      });
    }
    this.commitConfig({
      providers: next,
      profiles: this.config.profiles,
      defaultPrimaryProfileId: this.config.defaultPrimaryProfileId,
      defaultFallbackProfileIds: this.config.defaultFallbackProfileIds,
      scenarioRoutes: this.config.scenarioRoutes,
      botRoutes: this.config.botRoutes,
      rawAdaptiveRoutingJson: this.config.rawAdaptiveRoutingJson
    });
    this.editingProviderId = '';
  }

  private saveInlineProfile(): void {
    if (this.profName.trim().length === 0 || this.profProviderId.length === 0 || this.profModelId.trim().length === 0) {
      this.isError = true;
      this.statusMessage = RBL($r('app.string.complete_profile_name_provider_and_model_id'));
      return;
    }
    const id = this.editingProfileId.length > 0 && this.editingProfileId !== '__new__'
      ? this.editingProfileId
      : 'prof_' + util.generateRandomUUID(true).substring(0, 8);
    const ctxNum = Number.parseInt(this.profCtxWindow, 10);
    const item: ModelProfileItem = {
      id: id,
      name: this.profName.trim(),
      providerId: this.profProviderId,
      modelId: this.profModelId.trim(),
      reasoningEffort: this.profEffort,
      contextWindow: Number.isFinite(ctxNum) && ctxNum > 0 ? ctxNum : 0,
      compactionThreshold: 0
    };
    const next: Array<ModelProfileItem> = [];
    let replaced = false;
    for (let i = 0; i < this.config.profiles.length; i++) {
      if (this.config.profiles[i].id === id) {
        replaced = true;
        next.push(item);
      } else {
        next.push(this.config.profiles[i]);
      }
    }
    if (!replaced) {
      next.push(item);
    }
    this.commitConfig({
      providers: this.config.providers,
      profiles: next,
      defaultPrimaryProfileId: this.config.defaultPrimaryProfileId.length === 0 ? id : this.config.defaultPrimaryProfileId,
      defaultFallbackProfileIds: this.config.defaultFallbackProfileIds,
      scenarioRoutes: this.config.scenarioRoutes,
      botRoutes: this.config.botRoutes,
      rawAdaptiveRoutingJson: this.config.rawAdaptiveRoutingJson
    });
    this.editingProfileId = '';
  }

  private async pullRemoteCatalog(): Promise<void> {
    let prov: ModelProviderItem | null = null;
    for (let i = 0; i < this.config.providers.length; i++) {
      if (this.config.providers[i].id === this.profProviderId) {
        prov = this.config.providers[i];
        break;
      }
    }
    if (prov === null) {
      return;
    }
    this.catalogLoading = true;
    const list: Array<ModelCatalogItem> = await this.store.requireCore().fetchModelCatalog(
      prov.apiFormat,
      prov.baseUrl,
      prov.apiKey,
      prov.id,
      this.ephemeralAdminPassword
    );
    this.catalogLoading = false;
    if (list.length === 0) {
      this.isError = true;
      this.statusMessage = RBL($r('app.string.catalog_unavailable_enter_model_id_manually'));
      return;
    }
    const opts: Array<RokChoiceOption> = [];
    for (let i = 0; i < list.length; i++) {
      opts.push({
        id: list[i].id,
        title: list[i].id,
        subtitle: list[i].contextWindow > 0 ? 'Context: ' + String(list[i].contextWindow) : '',
        badgeText: list[i].reasoningEfforts.length > 0 ? list[i].reasoningEfforts.join('/') : ''
      });
    }
    this.openSingleChoice(RBL($r('app.string.select_remote_model')), opts, this.profModelId, (picked: string) => {
      if (picked.length > 0) {
        this.profModelId = picked;
        for (let i = 0; i < list.length; i++) {
          if (list[i].id === picked && list[i].contextWindow > 0) {
            this.profCtxWindow = String(list[i].contextWindow);
          }
        }
      }
    });
  }

  private async runProfileTest(profileId: string): Promise<void> {
    this.testingProfileId = profileId;
    this.statusMessage = RBL($r('app.string.running_live_model_test_up_to_125s'));
    this.isError = false;
    const res = await this.store.requireCore().testModelProfile(profileId, this.config, this.ephemeralAdminPassword);
    this.testingProfileId = '';
    if (res.forbiddenForMember === true || !this.store.canConfigureModels()) {
      this.isError = true;
      this.statusMessage = RBL($r('app.string.member_model_readonly_notice'));
      return;
    }
    if (res.requiresAdminPassword) {
      this.adminPasswordModalOpen = true;
      return;
    }
    this.isError = !res.ok;
    this.statusMessage = res.ok
      ? RBL($r('app.string.test_passed_x_ms'), String(res.latencyMs)) + res.replyPreview
      : (res.error || RBL($r('app.string.model_test_failed')));
  }

  private async saveAllToHost(): Promise<void> {
    if (!this.store.canConfigureModels()) {
      this.isError = true;
      this.statusMessage = RBL($r('app.string.member_model_readonly_notice'));
      return;
    }
    this.saving = true;
    this.statusMessage = '';
    const res = await this.store.requireCore().saveModelConfig(this.config, this.ephemeralAdminPassword);
    this.saving = false;
    if (res.forbiddenForMember === true) {
      this.isError = true;
      this.statusMessage = RBL($r('app.string.member_model_readonly_notice'));
      return;
    }
    if (res.requiresAdminPassword) {
      this.adminPasswordModalOpen = true;
      return;
    }
    if (!res.ok) {
      this.isError = true;
      this.statusMessage = res.error || RBL($r('app.string.failed_to_save_model_configuration'));
      return;
    }
    if (res.reload !== undefined) {
      this.reloadState = res.reload;
    }
    this.isError = false;
    this.statusMessage = RBL($r('app.string.models_and_scenario_routes_saved'));
    this.onSaved();
  }

  private promptForceReload(): void {
    if (this.forcingReload || !this.store.canConfigureModels()) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.b3_reload_force_confirm_title')),
      message: RBL($r('app.string.b3_reload_force_confirm_msg')),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.b3_reload_force_btn')),
        fontColor: RokColor.warning,
        action: () => {
          void this.executeForceReload();
        }
      }
    });
  }

  private async executeForceReload(): Promise<void> {
    if (this.forcingReload) {
      return;
    }
    this.forcingReload = true;
    this.pendingForceAfterPassword = false;
    const res = await this.store.requireCore().forceReloadModelConfig(this.ephemeralAdminPassword);
    this.forcingReload = false;
    if (res.requiresAdminPassword) {
      this.pendingForceAfterPassword = true;
      this.adminPasswordModalOpen = true;
      return;
    }
    if (!res.ok) {
      this.isError = true;
      this.statusMessage = res.error || RBL($r('app.string.failed_to_save_model_configuration'));
      return;
    }
    if (res.reload !== undefined) {
      this.reloadState = res.reload;
    }
    this.isError = false;
    this.statusMessage = RBL($r('app.string.b3_reload_force_requested_toast'));
    RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b3_reload_force_requested_toast')));
    this.onSaved();
  }

  @Builder
  private buildChoiceSheet() {
    RokChoiceSheet({
      multiSelect: this.pickerMulti,
      options: this.pickerOptions,
      selectedIds: this.pickerSelected,
      onSelectSingle: (val: string) => {
        this.pickerCallback([val]);
      },
      onConfirmMulti: (vals: Array<string>) => {
        this.pickerCallback(vals);
      },
      onClose: () => {
        this.pickerOpen = false;
      }
    })
  }

  build() {
    Column() {
      // Header
      RokPageHeader({
        title: this.isMemberScope()
          ? RBL($r('app.string.mt_member_model_scope_title'))
          : RBL($r('app.string.model_configuration')),
        bottomPadding: 10,
        onBack: () => this.onClose()
      }) {
        if (this.store.canConfigureModels()) {
          Button(this.saving ? RBL($r('app.string.saving')) : RBL($r('app.string.save_2')))
            .height(36)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .borderRadius(18)
            .enabled(!this.saving)
            .onClick(() => {
              void this.saveAllToHost();
            })
        }
      }

      if (!this.isMemberScope()) {
        Row() {
          RokSegmentControl({
            items: this.tabs(),
            selectedId: this.tab,
            onChange: (next: string) => {
              this.tab = next;
            }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })
      } else {
        Column() {
          Text(RBL($r('app.string.mt_member_model_scope_hint')))
            .width('100%')
            .fontSize(12)
            .lineHeight(17)
            .fontColor(RokColor.textSecondary)
            .padding(11)
            .backgroundColor(RokColor.blueTint)
            .borderRadius(12)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      if (this.statusMessage.length > 0) {
        Column() {
          Text(this.statusMessage)
            .width('100%')
            .fontSize(12)
            .fontColor(this.isError ? RokColor.danger : RokColor.success)
            .padding(10)
            .backgroundColor(this.isError ? RokColor.dangerSoft : RokColor.successSoft)
            .borderRadius(12)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 8 })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      if (this.store.isHostModelAdmin() && this.reloadState.status === 'waiting') {
        Column() {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              RokIcon({ name: 'bolt', iconSize: 16, color: RokColor.warning, pulse: true })
              Text(RBL($r('app.string.b3_reload_waiting_title')))
                .fontSize(13.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)
            }
            Text(RBL($r('app.string.b3_reload_waiting_desc_fmt'), String(Math.max(1, this.reloadState.runningTurns))))
              .fontSize(12)
              .lineHeight(17)
              .fontColor(RokColor.textSecondary)
              .width('100%')

            if (this.reloadState.forceable || this.reloadState.forceRequestedAt.length === 0) {
              Button(
                this.forcingReload || this.reloadState.forceRequestedAt.length > 0
                  ? RBL($r('app.string.b3_reload_forcing_btn'))
                  : RBL($r('app.string.b3_reload_force_btn'))
              )
                .width('100%')
                .height(36)
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.accentText)
                .backgroundColor(RokColor.warning)
                .borderRadius(18)
                .enabled(!this.forcingReload && this.reloadState.forceRequestedAt.length === 0)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  this.promptForceReload();
                })
            }
          }
          .width('100%')
          .padding(12)
          .backgroundColor(RokColor.warningSoft)
          .borderRadius(14)
          .border({ width: 0.8, color: RokColor.warning })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 8 })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      if (this.adminPasswordModalOpen) {
        Column() {
          Column({ space: 10 }) {
            Text(RBL($r('app.string.admin_password_required_memory_only')))
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
            TextInput({
              placeholder: RBL($r('app.string.enter_host_admin_password')),
              text: this.ephemeralAdminPassword
            })
              .type(InputType.Password)
              .height(42)
              .backgroundColor(RokColor.inputBg)
              .borderRadius(10)
              .onChange((val: string) => {
                this.ephemeralAdminPassword = val;
              })
            Row({ space: 10 }) {
              Button(RBL($r('app.string.cancel')))
                .layoutWeight(1)
                .height(36)
                .fontColor(RokColor.textSecondary)
                .backgroundColor(RokColor.accentSoft)
                .borderRadius(10)
                .onClick(() => {
                  this.adminPasswordModalOpen = false;
                })
              Button(RBL($r('app.string.confirm')))
                .layoutWeight(1)
                .height(36)
                .fontColor(RokColor.accentText)
                .backgroundColor(RokColor.accent)
                .borderRadius(10)
                .onClick(() => {
                  this.adminPasswordModalOpen = false;
                  if (this.pendingForceAfterPassword) {
                    void this.executeForceReload();
                  } else {
                    void this.saveAllToHost();
                  }
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(16)
          .border({ width: 1, color: RokColor.warning })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 14 }) {
            if (this.tab === 'routes' || this.isMemberScope()) {
              // Default Route Card
              Column({ space: 10 }) {
                Text(this.isMemberScope()
                  ? RBL($r('app.string.mt_account_default_model'))
                  : RBL($r('app.string.default_global_route')))
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)

                Row() {
                  Text(RBL($r('app.string.primary_profile')))
                    .fontSize(14)
                    .fontColor(RokColor.textSecondary)
                    .layoutWeight(1)
                  Text(this.profileNameById(this.config.defaultPrimaryProfileId))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textPrimary)
                    .maxLines(1)
                  RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                }
                .width('100%')
                .padding({ top: 8, bottom: 8 })
                .onClick(() => {
                  this.openSingleChoice(
                    RBL($r('app.string.select_primary_profile')),
                    this.buildProfileOptions(this.isMemberScope()),
                    this.config.defaultPrimaryProfileId,
                    (picked: string) => {
                      this.commitConfig({
                        providers: this.config.providers,
                        profiles: this.config.profiles,
                        defaultPrimaryProfileId: picked,
                        defaultFallbackProfileIds: this.config.defaultFallbackProfileIds,
                        scenarioRoutes: this.config.scenarioRoutes,
                        botRoutes: this.config.botRoutes,
                        rawAdaptiveRoutingJson: this.config.rawAdaptiveRoutingJson
                      });
                    }
                  );
                })

                if (!this.isMemberScope()) {
                  Row() {
                    Text(RBL($r('app.string.fallback_chain_max_8')))
                      .fontSize(14)
                      .fontColor(RokColor.textSecondary)
                      .layoutWeight(1)
                    Text(String(this.config.defaultFallbackProfileIds.length) + RBL($r('app.string.selected_2')))
                      .fontSize(13)
                      .fontColor(RokColor.textPrimary)
                    RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                  .onClick(() => {
                    this.openMultiChoice(
                      RBL($r('app.string.select_fallback_profiles')),
                      this.buildProfileOptions(false),
                      this.config.defaultFallbackProfileIds,
                      (vals: Array<string>) => {
                        this.commitConfig({
                          providers: this.config.providers,
                          profiles: this.config.profiles,
                          defaultPrimaryProfileId: this.config.defaultPrimaryProfileId,
                          defaultFallbackProfileIds: vals,
                          scenarioRoutes: this.config.scenarioRoutes,
                          botRoutes: this.config.botRoutes,
                          rawAdaptiveRoutingJson: this.config.rawAdaptiveRoutingJson
                        });
                      }
                    );
                  })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 1, color: RokColor.cardBorder })

              // Scenario Models (Host admin only; 7 keys matching host/runtime/model-routing.mjs)
              if (!this.isMemberScope()) {
              Column({ space: 10 }) {
                Text(RBL($r('app.string.scenario_models')))
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)

                Repeat<ScenarioDescriptor>(this.scenarios())
                  .each((ri: RepeatItem<ScenarioDescriptor>) => {
                  Row() {
                    Column({ space: 2 }) {
                      Text(ri.item.title)
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(RokColor.textPrimary)
                      Text(ri.item.subtitle)
                        .fontSize(11)
                        .fontColor(RokColor.textSecondary)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Text(this.profileNameById(this.scenarioValue(ri.item.key)))
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                      .constraintSize({ maxWidth: 150 })
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                  .onClick(() => {
                    this.openSingleChoice(
                      ri.item.title,
                      this.buildProfileOptions(true),
                      this.scenarioValue(ri.item.key),
                      (picked: string) => {
                        this.setScenarioValue(ri.item.key, picked);
                      }
                    );
                  })
                })
                  .key((sc: ScenarioDescriptor) => sc.key + '_' + this.scenarioValue(sc.key) + '_' + String(this.configRev))
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 1, color: RokColor.cardBorder })
              }

              // Per-Bot Model Routes (with real RokBotAvatar via RokBotListRow)
              if (this.agents.length > 0) {
                Column({ space: 6 }) {
                  SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.per_bot_routes')) }) })

                  Column() {
                    Repeat<RokAgentSummary>(this.agents)
                      .each((ri: RepeatItem<RokAgentSummary>) => {
                        RokBotListRow({
                          agentId: ri.item.id,
                          agent: ri.item,
                          name: ri.item.name,
                          subtitle: this.profileNameById(this.botRoutePrimary(ri.item.id)),
                          avatarSize: 34,
                          showChevron: true,
                          showDivider: ri.index < this.agents.length - 1,
                          onTap: () => {
                            this.openSingleChoice(
                              ri.item.name,
                              this.buildProfileOptions(true),
                              this.botRoutePrimary(ri.item.id),
                              (picked: string) => {
                                this.setBotRoutePrimary(ri.item.id, picked);
                              }
                            );
                          }
                        })
                      })
                      .key((ag: RokAgentSummary) => ag.id + '_' + ag.name + '_' + this.botRoutePrimary(ag.id) + '_' + String(this.configRev))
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
            } else if (this.tab === 'profiles') {
              Button(RBL($r('app.string.new_model_profile')))
                .width('100%')
                .height(40)
                .fontSize(14)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.accentSoft)
                .borderRadius(14)
                .onClick(() => {
                  this.editingProfileId = '__new__';
                  this.profName = '';
                  this.profProviderId = this.config.providers.length > 0 ? this.config.providers[0].id : '';
                  this.profModelId = '';
                  this.profEffort = 'default';
                  this.profCtxWindow = '0';
                })

              if (this.editingProfileId.length > 0) {
                Column({ space: 10 }) {
                  TextInput({ placeholder: RBL($r('app.string.profile_name')), text: this.profName })
                    .height(42)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(10)
                    .onChange((v: string) => { this.profName = v; })

                  Row() {
                    Text(RBL($r('app.string.provider')))
                      .fontSize(14)
                      .fontColor(RokColor.textSecondary)
                      .layoutWeight(1)
                    Text(this.providerNameById(this.profProviderId))
                      .fontSize(13)
                      .fontColor(RokColor.textPrimary)
                    RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                  }
                  .width('100%')
                  .padding({ top: 6, bottom: 6 })
                  .onClick(() => {
                    const opts: Array<RokChoiceOption> = [];
                    for (let i = 0; i < this.config.providers.length; i++) {
                      const pv = this.config.providers[i];
                      opts.push({ id: pv.id, title: pv.name, subtitle: pv.apiFormat + ' · ' + pv.baseUrl });
                    }
                    this.openSingleChoice(RBL($r('app.string.select_provider_2')), opts, this.profProviderId, (id: string) => {
                      this.profProviderId = id;
                    });
                  })

                  Row({ space: 8 }) {
                    TextInput({ placeholder: RBL($r('app.string.model_id')), text: this.profModelId })
                      .layoutWeight(1)
                      .height(42)
                      .backgroundColor(RokColor.inputBg)
                      .borderRadius(10)
                      .onChange((v: string) => { this.profModelId = v; })

                    Button(this.catalogLoading ? '…' : RBL($r('app.string.catalog')))
                      .height(42)
                      .fontSize(12)
                      .fontColor(RokColor.textPrimary)
                      .backgroundColor(RokColor.accentSoft)
                      .borderRadius(10)
                      .onClick(() => {
                        void this.pullRemoteCatalog();
                      })
                  }
                  .width('100%')

                  Row() {
                    Text(RBL($r('app.string.reasoning_effort')))
                      .fontSize(14)
                      .fontColor(RokColor.textSecondary)
                      .layoutWeight(1)
                    Text(this.profEffort)
                      .fontSize(13)
                      .fontColor(RokColor.textPrimary)
                    RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                  }
                  .width('100%')
                  .padding({ top: 6, bottom: 6 })
                  .onClick(() => {
                    const efforts: Array<string> = ['default', 'none', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max'];
                    const opts: Array<RokChoiceOption> = [];
                    for (let i = 0; i < efforts.length; i++) {
                      opts.push({ id: efforts[i], title: efforts[i], subtitle: '' });
                    }
                    this.openSingleChoice(RBL($r('app.string.reasoning_effort_2')), opts, this.profEffort, (val: string) => {
                      this.profEffort = val;
                    });
                  })

                  Row({ space: 10 }) {
                    Button(RBL($r('app.string.cancel')))
                      .layoutWeight(1)
                      .height(38)
                      .fontColor(RokColor.textSecondary)
                      .backgroundColor(RokColor.accentSoft)
                      .borderRadius(10)
                      .onClick(() => { this.editingProfileId = ''; })
                    Button(RBL($r('app.string.apply')))
                      .layoutWeight(1)
                      .height(38)
                      .fontColor(RokColor.accentText)
                      .backgroundColor(RokColor.accent)
                      .borderRadius(10)
                      .onClick(() => this.saveInlineProfile())
                  }
                  .width('100%')
                }
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 1, color: RokColor.accent })
              }

              Repeat<ModelProfileItem>(this.config.profiles)
                .each((ri: RepeatItem<ModelProfileItem>) => {
                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Text(ri.item.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textPrimary)
                    Text(ri.item.modelId + ' · ' + ri.item.reasoningEffort)
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.editingProfileId = ri.item.id;
                    this.profName = ri.item.name;
                    this.profProviderId = ri.item.providerId;
                    this.profModelId = ri.item.modelId;
                    this.profEffort = ri.item.reasoningEffort;
                    this.profCtxWindow = String(ri.item.contextWindow);
                  })

                  Button(this.testingProfileId === ri.item.id ? RBL($r('app.string.testing')) : RBL($r('app.string.test')))
                    .height(32)
                    .fontSize(12)
                    .fontColor(RokColor.textPrimary)
                    .backgroundColor(RokColor.accentSoft)
                    .borderRadius(16)
                    .enabled(this.testingProfileId.length === 0)
                    .onClick(() => {
                      void this.runProfileTest(ri.item.id);
                    })
                }
                .width('100%')
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 1, color: RokColor.cardBorder })
              })
                .key((prof: ModelProfileItem) => prof.id + '_' + prof.name + '_' + prof.modelId + '_' + prof.reasoningEffort + '_' + String(this.configRev))
            } else {
              Button(RBL($r('app.string.new_model_provider')))
                .width('100%')
                .height(40)
                .fontSize(14)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.accentSoft)
                .borderRadius(14)
                .onClick(() => {
                  this.editingProviderId = '__new__';
                  this.provName = '';
                  this.provFormat = 'openai';
                  this.provBaseUrl = '';
                  this.provApiKey = '';
                })

              if (this.editingProviderId.length > 0) {
                Column({ space: 10 }) {
                  TextInput({ placeholder: RBL($r('app.string.provider_name')), text: this.provName })
                    .height(42)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(10)
                    .onChange((v: string) => { this.provName = v; })

                  Row() {
                    Text(RBL($r('app.string.api_format')))
                      .fontSize(14)
                      .fontColor(RokColor.textSecondary)
                      .layoutWeight(1)
                    Text(this.provFormat)
                      .fontSize(13)
                      .fontColor(RokColor.textPrimary)
                    RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                  }
                  .width('100%')
                  .padding({ top: 6, bottom: 6 })
                  .onClick(() => {
                    const fmts: Array<RokChoiceOption> = [
                      { id: 'openai', title: 'OpenAI Chat (/chat/completions)', subtitle: RBL($r('app.string.chat_completions')) },
                      { id: 'openai-responses', title: 'OpenAI Responses (/responses)', subtitle: RBL($r('app.string.responses_api')) },
                      { id: 'anthropic', title: 'Anthropic Messages (/v1/messages)', subtitle: RBL($r('app.string.claude_messages_api')) }
                    ];
                    this.openSingleChoice(RBL($r('app.string.select_api_format')), fmts, this.provFormat, (val: string) => {
                      this.provFormat = val;
                    });
                  })

                  TextInput({ placeholder: 'https://api.example.com/v1', text: this.provBaseUrl })
                    .height(42)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(10)
                    .onChange((v: string) => { this.provBaseUrl = v; })

                  Row({ space: 8 }) {
                    TextInput({
                      placeholder: RBL($r('app.string.api_key_leave_blank_to_keep_existing')),
                      text: this.provApiKey
                    })
                      .type(InputType.Password)
                      .layoutWeight(1)
                      .height(42)
                      .backgroundColor(RokColor.inputBg)
                      .borderRadius(10)
                      .onChange((v: string) => { this.provApiKey = v; })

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
                              this.provApiKey = txt;
                            }
                          }).catch(() => {});
                        }
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 10 }) {
                    Button(RBL($r('app.string.cancel')))
                      .layoutWeight(1)
                      .height(38)
                      .fontColor(RokColor.textSecondary)
                      .backgroundColor(RokColor.accentSoft)
                      .borderRadius(10)
                      .onClick(() => { this.editingProviderId = ''; })
                    Button(RBL($r('app.string.apply')))
                      .layoutWeight(1)
                      .height(38)
                      .fontColor(RokColor.accentText)
                      .backgroundColor(RokColor.accent)
                      .borderRadius(10)
                      .onClick(() => this.saveInlineProvider())
                  }
                  .width('100%')
                }
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 1, color: RokColor.accent })
              }

              Repeat<ModelProviderItem>(this.config.providers)
                .each((ri: RepeatItem<ModelProviderItem>) => {
                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Text(ri.item.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textPrimary)
                    Text(ri.item.apiFormat + ' · ' + ri.item.baseUrl)
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Text(ri.item.hasSavedKey ? RBL($r('app.string.key_set')) : RBL($r('app.string.no_key')))
                    .fontSize(11)
                    .fontColor(RokColor.textSecondary)
                }
                .width('100%')
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 1, color: RokColor.cardBorder })
                .onClick(() => {
                  this.editingProviderId = ri.item.id;
                  this.provName = ri.item.name;
                  this.provFormat = ri.item.apiFormat;
                  this.provBaseUrl = ri.item.baseUrl;
                  this.provApiKey = '';
                })
              })
                .key((pv: ModelProviderItem) => pv.id + '_' + pv.name + '_' + pv.baseUrl + '_' + (pv.hasSavedKey ? '1' : '0') + '_' + String(this.configRev))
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
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet(this.pickerOpen, this.buildChoiceSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      title: { title: this.pickerTitle },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgElevated,
      onDisappear: () => {
        this.pickerOpen = false;
      }
    })
  }
}
