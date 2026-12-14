import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { HdsColorPicker, HdsColorPickerTabType } from '@kit.UIDesignKit';
import {
  AgentAutomationItem,
  BotNotificationRule,
  BotUsageQuickSummary,
  ModelConfigState,
  ModelProfileItem,
  RokAgentSummary,
  SendPromptInput
} from '@rokbot/core';
import { countActiveAutomations } from '../automations/AutomationScheduleHelper';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import {
  allowedModelProfileIds,
  canManageAutomationsPermission,
  canMemberSwitchModelInChat,
  canUseVirtualComputerPermission,
  canUseVoicePermission
} from '../../state/RokAccountAndPermissionStore';
import { RokTaskAndProactiveStore } from '../../state/RokTaskAndProactiveStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor, RokTheme } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import { pickAvatarDataUrl } from '../../components/common/RokAvatarPhoto';
import {
  normalizeBotShape,
  normalizeColorIdForHost,
  resolveBotColorHex,
  ROKBOT_COLOR_SWATCHES,
  ROKBOT_SHAPE_LIST,
  RokBotColorSwatch,
  RokBotShapeItem
} from '../../components/common/RokBotAvatarData';
import { RokIcon } from '../../components/common/RokIcon';
import { RokChoiceOption, RokChoiceSheet } from '../../components/common/RokChoiceSheet';
import { RokBotListRow } from '../../components/common/RokBotComponents';
import { RokBadgeTone, RokCircleIconButton, RokStatusBadge } from '../../components/common/RokSurfaceKit';
import { formatVoicePrefSummary, formatVoiceSpeedLabel, VoicePreferenceSheet } from '../voice/VoicePreferenceSheet';

@Builder
export function BotProfileRouteBuilder(): void {
  RokRouteDestination({ routeName: 'botProfile' }) {
    BotProfileRouteView()
  }
}

@ComponentV2
struct BotProfileRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    BotProfilePage({
      agent: this.store.activeAgentSnapshot,
      onNavigatePage: (target: ActiveSheetKind) => {
        this.ws.openPageOrSheet(target);
      },
      onOpenAgent: (aid: string) => {
        this.ws.popRoute();
        void this.store.selectAgent(aid);
      },
      onTogglePin: (ag: RokAgentSummary) => {
        this.store.toggleAgentPin(ag.id);
      },
      onDeleteBot: (ag: RokAgentSummary) => {
        const deletedId = ag.id;
        this.ws.navStack.clear(true);
        void this.store.deleteAgentOptimistic(deletedId);
      },
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2
struct BotProfileFactRow {
  @Param icon: string = '';
  @Param label: string = '';
  @Param valueText: string = '';
  @Param showDivider: boolean = true;
  @Event onTap: () => void = () => {};

  build() {
    Column() {
      Row({ space: 14 }) {
        RokIcon({ name: this.icon, iconSize: 19, color: RokColor.textSecondary })
        Column({ space: 2 }) {
          Text(this.label)
            .fontSize(11.5)
            .fontColor(RokColor.textSecondary)
          Text(this.valueText)
            .fontSize(13.5)
            .fontColor(RokColor.textPrimary)
            .lineHeight(19)
            .wordBreak(WordBreak.BREAK_WORD)
            .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 56 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => this.onTap())

      if (this.showDivider) {
        Row()
          .width('100%')
          .height(0.6)
          .backgroundColor(RokColor.divider)
          .margin({ left: 49 })
      }
    }
    .width('100%')
  }
}

@ComponentV2
struct BotProfileHubRow {
  @Param icon: string = '';
  @Param label: string = '';
  @Param meta: string = '';
  @Param metaTone: RokBadgeTone | null = null;
  @Param activePulse: boolean = false;
  @Param showDivider: boolean = true;
  @Event onTap: () => void = () => {};

  private iconTintColor(): ResourceColor {
    if (this.metaTone === 'warning') {
      return RokColor.warning;
    }
    if (this.metaTone === 'info') {
      return RokColor.blueAccent;
    }
    if (this.metaTone === 'success') {
      return RokColor.success;
    }
    return RokColor.textSecondary;
  }

  build() {
    Column() {
      Row({ space: 14 }) {
        RokIcon({
          name: this.icon,
          iconSize: 20,
          color: this.iconTintColor(),
          pulse: this.activePulse
        })
        Text(this.label)
          .fontSize(15.5)
          .fontColor(RokColor.textPrimary)
          .layoutWeight(1)
        if (this.meta.length > 0) {
          if (this.metaTone !== null) {
            RokStatusBadge({
              text: this.meta,
              tone: this.metaTone,
              pulse: this.activePulse,
              compact: true
            })
          } else {
            Text(this.meta)
              .fontSize(13.5)
              .fontColor(RokColor.textSecondary)
              .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
          }
        }
        RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 11, bottom: 11 })
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => this.onTap())

      if (this.showDivider) {
        Row()
          .width('100%')
          .height(0.6)
          .backgroundColor(RokColor.divider)
          .margin({ left: 50 })
      }
    }
    .width('100%')
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct BotProfilePage {
  @Param agent: RokAgentSummary | null = null;

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private taskStore: RokTaskAndProactiveStore = RokTaskAndProactiveStore.connect();

  @Event onClose: () => void = () => {};
  @Event onNavigatePage: (target: ActiveSheetKind) => void = () => {};
  @Event onOpenAgent: (agentId: string) => void = () => {};
  @Event onTogglePin: (agent: RokAgentSummary) => void = () => {};
  @Event onDeleteBot: (agent: RokAgentSummary) => void = () => {};

  @Local editingProfile: boolean = false;
  @Local editingMembers: boolean = false;
  @Local draftMemberIds: Array<string> = [];
  @Local savingMembers: boolean = false;
  @Local resettingConversation: boolean = false;
  @Local draftName: string = '';
  @Local draftDesc: string = '';
  @Local draftShape: string = 'blob';
  @Local draftColor: string = 'blue';
  @Local draftAvatarDataUrl: string = '';
  @Local clearCustomAvatar: boolean = false;
  @Local aiPrompt: string = '';
  @Local generatingAvatar: boolean = false;
  @Local savingProfile: boolean = false;
  @Local editError: string = '';
  @Local customColorSheetOpen: boolean = false;
  @Local voicePrefSheetOpen: boolean = false;
  @Local voicePrefSummary: string = '';
  @Local memberModelSheetOpen: boolean = false;

  @Local notifyEnabled: boolean = true;
  @Local pinnedLocal: boolean = false;
  @Local skillCount: number = 0;
  @Local activeRoutineCount: number = 0;
  @Local routinesLoaded: boolean = false;
  @Local computerStatusKind: string = 'idle'; // 'idle' | 'running'
  @Local modelRouteSummary: string = '';
  @Local modelLoaded: boolean = false;
  @Local usageSummaryState: BotUsageQuickSummary = {
    loaded: false,
    hasUsage: false,
    todayTokens: 0,
    todayRequests: 0,
    weekTokens: 0
  };
  @Local tailcatActive: boolean = false;

  private metaLoadSeq: number = 0;
  private loadedMetaAgentId: string = '';
  private readonly store: RokAppStore = RokAppStore.getInstance();

  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get liveDark(): boolean { return this.ui.effectiveDark; }

  aboutToAppear(): void {
    if (this.agent !== null) {
      this.syncDraftFromAgent(this.agent);
      this.primeFromStoreCache(this.agent.id);
      void this.loadBotMeta(this.agent.id);
    }
  }

  @Monitor('agent')
  onAgentPropChanged(): void {
    if (!this.editingProfile && this.agent !== null) {
      this.syncDraftFromAgent(this.agent);
      if (this.agent.id !== this.loadedMetaAgentId) {
        this.primeFromStoreCache(this.agent.id);
        void this.loadBotMeta(this.agent.id);
      }
    }
  }

  @Monitor('ui.botMetaRev')
  onBotMetaRevChanged(): void {
    if (this.agent !== null) {
      void this.loadBotMeta(this.agent.id);
    }
  }

  private primeFromStoreCache(agentId: string): void {
    if (this.store.cachedModelConfig !== null) {
      this.modelRouteSummary = this.computeModelSummaryText(this.store.cachedModelConfig, agentId);
      this.modelLoaded = true;
    }
    if (this.store.cachedUsageSummary !== null) {
      this.usageSummaryState = this.store.cachedUsageSummary;
    }
  }

  private syncDraftFromAgent(ag: RokAgentSummary): void {
    this.draftName = ag.name;
    this.draftDesc = ag.description;
    this.draftShape = normalizeBotShape(ag.avatarShape);
    this.draftColor = normalizeColorIdForHost(ag.avatarColor);
    this.draftAvatarDataUrl = ag.avatarDataUrl;
    this.draftMemberIds = ag.memberIds.slice();
    this.pinnedLocal = ag.pinned;
    this.notifyEnabled = !ag.muted;
    this.clearCustomAvatar = false;
    this.editError = '';
  }

  private resolvedGroupMembers(): Array<RokAgentSummary> {
    void this.ui.agentsRev;
    if (this.agent === null || !this.agent.isGroup) {
      return [];
    }
    const out: Array<RokAgentSummary> = [];
    const agents = this.store.agents;
    for (let i = 0; i < this.agent.memberIds.length; i++) {
      const mid = this.agent.memberIds[i];
      for (let j = 0; j < agents.length; j++) {
        if (agents[j].id === mid && !agents[j].isGroup) {
          out.push(agents[j]);
          break;
        }
      }
    }
    return out;
  }

  private candidateGroupBots(): Array<RokAgentSummary> {
    void this.ui.agentsRev;
    const out: Array<RokAgentSummary> = [];
    const agents = this.store.agents;
    for (let i = 0; i < agents.length; i++) {
      if (!agents[i].isGroup) {
        out.push(agents[i]);
      }
    }
    return out;
  }

  private isDraftMemberSelected(id: string): boolean {
    for (let i = 0; i < this.draftMemberIds.length; i++) {
      if (this.draftMemberIds[i] === id) {
        return true;
      }
    }
    return false;
  }

  private toggleDraftMember(id: string): void {
    const next: Array<string> = [];
    let removed = false;
    for (let i = 0; i < this.draftMemberIds.length; i++) {
      if (this.draftMemberIds[i] === id) {
        removed = true;
      } else {
        next.push(this.draftMemberIds[i]);
      }
    }
    if (removed) {
      if (next.length === 0) {
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.group_min_members_hint')));
        return;
      }
    } else if (next.length < 6) {
      next.push(id);
    }
    this.draftMemberIds = next;
  }

  private async saveGroupMemberChanges(): Promise<void> {
    if (this.agent === null || this.savingMembers || this.draftMemberIds.length === 0) {
      return;
    }
    this.savingMembers = true;
    try {
      const ok = await this.store.requireCore().setGroupMembers(this.agent.id, this.draftMemberIds);
      if (ok) {
        await this.store.refreshAgents();
        this.editingMembers = false;
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.members_saved_notice')));
      } else {
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.members_save_failed')));
      }
    } catch {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.members_save_failed')));
    }
    this.savingMembers = false;
  }

  private promptStartFreshConversation(): void {
    const target = this.agent;
    if (target === null || this.resettingConversation) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.start_fresh_conversation')),
      message: RBL($r('app.string.start_fresh_conversation_desc')),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.start_fresh_conversation')),
        fontColor: RokColor.blueAccent,
        action: () => {
          void this.performStartFreshConversation(target.id);
        }
      }
    });
  }

  private async performStartFreshConversation(agentId: string): Promise<void> {
    if (this.resettingConversation) {
      return;
    }
    this.resettingConversation = true;
    try {
      const ok = await this.store.requireCore().startFreshConversation(agentId);
      if (ok) {
        await this.store.refreshTranscript(agentId);
        void this.store.refreshAgents();
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.fresh_conversation_started')));
      }
    } catch {
      // Ignore transient errors
    }
    this.resettingConversation = false;
  }


  private formatTokenCount(n: number): string {
    if (!Number.isFinite(n) || n <= 0) {
      return '0';
    }
    if (n >= 1000000) {
      return (n / 1000000).toFixed(n >= 10000000 ? 0 : 1) + 'M';
    }
    if (n >= 1000) {
      return (n / 1000).toFixed(n >= 10000 ? 0 : 1) + 'k';
    }
    return String(Math.round(n));
  }

  private resolveProfileDisplayName(profiles: Array<ModelProfileItem>, profileId: string): string {
    for (let i = 0; i < profiles.length; i++) {
      if (profiles[i].id === profileId) {
        if (profiles[i].name.trim().length > 0) {
          return profiles[i].name.trim();
        }
        if (profiles[i].modelId.trim().length > 0) {
          return profiles[i].modelId.trim();
        }
        return profileId;
      }
    }
    return profileId;
  }

  private resolveProfileEffort(profiles: Array<ModelProfileItem>, profileId: string): string {
    for (let i = 0; i < profiles.length; i++) {
      if (profiles[i].id === profileId) {
        const eff = profiles[i].reasoningEffort.trim();
        return eff.length > 0 && eff !== 'default' ? eff : '';
      }
    }
    return '';
  }

  private computeModelSummaryText(cfg: ModelConfigState, botId: string): string {
    for (let i = 0; i < cfg.botRoutes.length; i++) {
      const route = cfg.botRoutes[i];
      if (route.agentId === botId && route.primaryProfileId.trim().length > 0) {
        const name = this.resolveProfileDisplayName(cfg.profiles, route.primaryProfileId);
        const eff = this.resolveProfileEffort(cfg.profiles, route.primaryProfileId);
        return eff.length > 0 ? (name + ' · ' + eff) : name;
      }
    }
    if (cfg.defaultPrimaryProfileId.trim().length > 0) {
      const defName = this.resolveProfileDisplayName(cfg.profiles, cfg.defaultPrimaryProfileId);
      if (defName.length > 0) {
        return RBL($r('app.string.follows_default_x'), defName);
      }
    }
    if (cfg.profiles.length > 0) {
      const fallbackName = cfg.profiles[0].name.trim().length > 0
        ? cfg.profiles[0].name.trim()
        : cfg.profiles[0].modelId.trim();
      if (fallbackName.length > 0) {
        return RBL($r('app.string.follows_default_x'), fallbackName);
      }
    }
    return RBL($r('app.string.follows_default_model'));
  }

  private connectionFactText(): string {
    const tState = this.store.transportState;
    const stateLabel = tState === 'online'
      ? RBL($r('app.string.connected'))
      : (tState === 'connecting' || tState === 'reconnecting'
        ? RBL($r('app.string.connecting_2'))
        : RBL($r('app.string.disconnected_2')));
    const pairedLabel = this.store.connection.token.trim().length > 0 || tState === 'online'
      ? RBL($r('app.string.paired'))
      : RBL($r('app.string.not_paired'));
    const viaLabel = (this.tailcatActive || this.store.connection.tailcat)
      ? 'Tailcat'
      : RBL($r('app.string.direct'));
    const hostLabel = this.store.profile.hostName.trim().length > 0
      ? this.store.profile.hostName.trim()
      : (this.store.hostStatus.hostName.trim().length > 0
        ? this.store.hostStatus.hostName.trim()
        : this.store.connection.displayServer.trim());
    const parts: Array<string> = [stateLabel, pairedLabel, viaLabel];
    if (hostLabel.length > 0) {
      parts.push(hostLabel);
    }
    return parts.join(' · ');
  }

  private usageFactText(): string {
    if (!this.usageSummaryState.loaded) {
      return RBL($r('app.string.loading_2'));
    }
    if (!this.usageSummaryState.hasUsage) {
      return RBL($r('app.string.no_usage_recorded_yet'));
    }
    const parts: Array<string> = [
      RBL($r('app.string.today')) + this.formatTokenCount(this.usageSummaryState.todayTokens) + ' tokens',
      RBL($r('app.string.x_requests'), String(this.usageSummaryState.todayRequests))
    ];
    if (this.usageSummaryState.weekTokens > this.usageSummaryState.todayTokens) {
      parts.push(RBL($r('app.string.n_7_days')) + this.formatTokenCount(this.usageSummaryState.weekTokens) + ' tokens');
    }
    return parts.join(' | ');
  }

  private routineBadgeText(): string {
    if (!this.routinesLoaded) {
      return '';
    }
    return String(this.activeRoutineCount) + RBL($r('app.string.active'));
  }

  private isZhLocale(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  private taskProgressBadgeText(): string {
    if (this.agent === null) {
      return '';
    }
    const cap = this.taskStore.capsuleForAgent(this.agent.id, true, this.isZhLocale());
    if (!cap.visible) {
      return '';
    }
    if (cap.phase === 'stalled') {
      return RBL($r('app.string.b1_worker_stalled'));
    }
    if (cap.blockedCount > 0 || cap.phase === 'blocked') {
      return RBL($r('app.string.b1_status_for_review'));
    }
    if (cap.ratioText.length > 0) {
      return cap.ratioText;
    }
    const count = cap.openCount + cap.runningWorkerCount;
    return count > 0 ? RBL($r('app.string.b1_tasks_open_fmt'), String(count)) : '';
  }

  private taskProgressTone(): RokBadgeTone | null {
    if (this.agent === null) {
      return null;
    }
    const cap = this.taskStore.capsuleForAgent(this.agent.id, true, this.isZhLocale());
    if (!cap.visible) {
      return null;
    }
    if (cap.phase === 'stalled' || cap.phase === 'blocked' || cap.blockedCount > 0) {
      return 'warning';
    }
    if (cap.runningWorkerCount > 0 || cap.phase === 'working') {
      return 'info';
    }
    if (cap.phase === 'done') {
      return 'success';
    }
    return null;
  }

  private isTaskProgressPulsing(): boolean {
    if (this.agent === null) {
      return false;
    }
    const cap = this.taskStore.capsuleForAgent(this.agent.id, true, this.isZhLocale());
    return cap.visible && (cap.runningWorkerCount > 0 || cap.phase === 'working' || cap.phase === 'stalled' || cap.blockedCount > 0);
  }

  private computerTone(): RokBadgeTone | null {
    if (this.agent !== null && this.store.boxHandoffs.has(this.agent.id)) {
      return 'warning';
    }
    if (this.agent !== null && this.agent.backgroundRunning === true &&
      (this.agent.backgroundSubagentType === 'computerUse' || this.agent.backgroundSubagentType === 'browserUse')) {
      return 'info';
    }
    if (this.computerStatusKind === 'running') {
      return 'info';
    }
    return null;
  }

  private isComputerPulsing(): boolean {
    if (this.agent === null) {
      return false;
    }
    if (this.store.boxHandoffs.has(this.agent.id)) {
      return true;
    }
    return this.agent.backgroundRunning === true &&
      (this.agent.backgroundSubagentType === 'computerUse' || this.agent.backgroundSubagentType === 'browserUse');
  }

  private computerBadgeText(): string {
    if (this.agent !== null && this.store.foreverBoxByAgent.get(this.agent.id)?.mode === 'none') {
      return 'No-Box';
    }
    if (this.agent !== null && this.store.boxHandoffs.has(this.agent.id)) {
      return RBL($r('app.string.handoff'));
    }
    if (this.agent !== null && this.agent.backgroundRunning === true &&
      (this.agent.backgroundSubagentType === 'computerUse' || this.agent.backgroundSubagentType === 'browserUse')) {
      return RBL($r('app.string.background_badge'));
    }
    if (this.computerStatusKind === 'running') {
      return RBL($r('app.string.running'));
    }
    return RBL($r('app.string.idle'));
  }

  private isCurrentMetaLoad(seq: number, agentId: string): boolean {
    return seq === this.metaLoadSeq && this.agent !== null && this.agent.id === agentId;
  }

  private async fetchModelSummary(agentId: string, seq: number): Promise<void> {
    if (!this.store.canConfigureModels()) {
      if (this.isCurrentMetaLoad(seq, agentId)) {
        this.modelRouteSummary = RBL($r('app.string.follows_default_model'));
        this.modelLoaded = true;
      }
      return;
    }
    try {
      const cfg = await this.store.requireCore().getModelConfig();
      this.store.cachedModelConfig = cfg;
      if (!this.isCurrentMetaLoad(seq, agentId)) {
        return;
      }
      this.modelRouteSummary = this.computeModelSummaryText(cfg, agentId);
      this.modelLoaded = true;
    } catch {
      if (this.isCurrentMetaLoad(seq, agentId)) {
        if (!this.modelLoaded) {
          this.modelRouteSummary = RBL($r('app.string.follows_default_model'));
          this.modelLoaded = true;
        }
      }
    }
  }

  private async fetchAutomationsCount(agentId: string, seq: number): Promise<void> {
    try {
      const autos: Array<AgentAutomationItem> = await this.store.requireCore().listAgentAutomations(agentId);
      if (!this.isCurrentMetaLoad(seq, agentId)) {
        return;
      }
      this.activeRoutineCount = countActiveAutomations(autos);
      this.routinesLoaded = true;
    } catch {
      if (this.isCurrentMetaLoad(seq, agentId)) {
        this.routinesLoaded = true;
      }
    }
  }

  private async fetchUsageSummary(agentId: string, seq: number): Promise<void> {
    try {
      const usage = await this.store.requireCore().getBotUsageQuickSummary(agentId);
      this.store.cachedUsageSummary = usage;
      if (!this.isCurrentMetaLoad(seq, agentId)) {
        return;
      }
      this.usageSummaryState = usage;
    } catch {
      if (this.isCurrentMetaLoad(seq, agentId) && !this.usageSummaryState.loaded) {
        this.usageSummaryState = {
          loaded: true,
          hasUsage: false,
          todayTokens: 0,
          todayRequests: 0,
          weekTokens: 0
        };
      }
    }
  }

  private async fetchSecondaryMeta(agentId: string, isGroup: boolean, seq: number): Promise<void> {
    const core = this.store.requireCore();
    void core.listAgentSkills(agentId).then((skills): void => {
      if (this.isCurrentMetaLoad(seq, agentId)) {
        this.skillCount = skills.length;
      }
    }).catch((): void => {});

    void core.getBotNotificationRules().then((rules: Array<BotNotificationRule>): void => {
      if (!this.isCurrentMetaLoad(seq, agentId)) {
        return;
      }
      for (let i = 0; i < rules.length; i++) {
        if (rules[i].agentId === agentId) {
          this.notifyEnabled = !rules[i].muted;
          break;
        }
      }
    }).catch((): void => {});

    void core.getForeverBoxViewer(agentId, false).then((box): void => {
      if (this.isCurrentMetaLoad(seq, agentId) && box !== null) {
        this.store.ingestBoxStatus(agentId, box);
        this.computerStatusKind = box.running ? 'running' : 'idle';
      }
    }).catch((): void => {});

    void this.taskStore.refreshAgentTasks(core, agentId);

    if (!isGroup) {
      void Promise.all([
        core.loadBotVoicePreference(agentId),
        core.getVoiceOptions()
      ]).then((pair): void => {
        if (this.isCurrentMetaLoad(seq, agentId)) {
          const pref = pair[0];
          const opts = pair[1];
          this.voicePrefSummary = pref.voiceId.trim().length > 0
            ? formatVoicePrefSummary(pref, opts.voices)
            : formatVoiceSpeedLabel(pref.speed);
        }
      }).catch((): void => {});
    }
  }

  private async loadBotMeta(agentId: string): Promise<void> {
    const seq = ++this.metaLoadSeq;
    this.loadedMetaAgentId = agentId;
    try {
      const core = this.store.requireCore();
      this.tailcatActive = core.getTailcatStatus().healthy || this.store.connection.tailcat;
      const isGroup = this.agent !== null && this.agent.isGroup;

      // Wave 1: Fire fast visible cards independently for both Bots and Groups (1:1 parity with Web Bot details)
      const pModel = this.fetchModelSummary(agentId, seq);
      const pAutos = this.fetchAutomationsCount(agentId, seq);
      const pUsage = this.fetchUsageSummary(agentId, seq);
      await Promise.all([pModel, pAutos, pUsage]);

      if (this.isCurrentMetaLoad(seq, agentId)) {
        void this.fetchSecondaryMeta(agentId, isGroup, seq);
      }
    } catch {
      // Ignore transient errors
    }
  }

  private async pickCustomPhoto(): Promise<void> {
    const picked = await pickAvatarDataUrl();
    if (picked.length > 0) {
      this.draftAvatarDataUrl = picked;
      this.clearCustomAvatar = false;
      this.editError = '';
    }
  }

  private async handleGenerateAiAvatar(): Promise<void> {
    if (this.generatingAvatar) {
      return;
    }
    const prompt = this.aiPrompt.trim();
    if (prompt.length === 0) {
      this.editError = RBL($r('app.string.describe_the_avatar_first'));
      return;
    }
    this.generatingAvatar = true;
    this.editError = '';
    try {
      const generated = await this.store.requireCore().generateAvatarImage(prompt);
      this.draftAvatarDataUrl = generated;
      this.clearCustomAvatar = false;
    } catch (err) {
      const msg = (err as Error).message || '';
      this.editError = msg.length > 0 ? msg : RBL($r('app.string.avatar_generation_failed'));
    }
    this.generatingAvatar = false;
  }

  private async saveProfileEdits(): Promise<void> {
    if (this.agent === null || this.savingProfile) {
      return;
    }
    const cleanName = this.draftName.trim();
    if (cleanName.length === 0) {
      return;
    }
    this.savingProfile = true;
    this.editError = '';
    try {
      const hasNewImage = !this.clearCustomAvatar &&
        this.draftAvatarDataUrl.length > 0 &&
        this.draftAvatarDataUrl !== this.agent.avatarDataUrl;
      const cleanDesc = this.draftDesc.trim();
      const targetId = this.agent.id;
      await this.store.requireCore().updateAgentProfile(
        targetId,
        cleanName,
        this.agent.title,
        cleanDesc,
        this.draftShape,
        this.draftColor,
        hasNewImage ? this.draftAvatarDataUrl : '',
        this.clearCustomAvatar
      );
      this.store.updateAgentProfileOptimistic(
        targetId,
        cleanName,
        cleanDesc,
        this.draftShape,
        this.draftColor,
        hasNewImage ? this.draftAvatarDataUrl : '',
        this.clearCustomAvatar
      );
      void this.store.refreshAgents();
      this.editingProfile = false;
    } catch (err) {
      const msg = (err as Error).message || '';
      this.editError = msg.length > 0 ? msg : RBL($r('app.string.could_not_save_bot_profile'));
    }
    this.savingProfile = false;
  }

  private promptDeleteBot(): void {
    const target = this.agent;
    if (target === null) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: target.isGroup ? RBL($r('app.string.delete_group_chat')) : RBL($r('app.string.delete_bot')),
      message: RBL($r('app.string.delete_x_and_its_conversation_this_cannot_be'), target.name),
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
          this.onDeleteBot(target);
        }
      }
    });
  }

  private async toggleNotify(nextVal: boolean): Promise<void> {
    if (this.agent === null) {
      return;
    }
    this.notifyEnabled = nextVal;
    try {
      const core = this.store.requireCore();
      const rules = await core.getBotNotificationRules();
      const updated: Array<BotNotificationRule> = [];
      let found = false;
      for (let i = 0; i < rules.length; i++) {
        if (rules[i].agentId === this.agent.id) {
          found = true;
          updated.push({
            agentId: rules[i].agentId,
            agentName: rules[i].agentName,
            muted: !nextVal,
            notifyApprovalsOnly: !nextVal
          });
        } else {
          updated.push(rules[i]);
        }
      }
      if (!found) {
        updated.push({
          agentId: this.agent.id,
          agentName: this.agent.name,
          muted: !nextVal,
          notifyApprovalsOnly: false
        });
      }
      await core.saveBotNotificationRules(updated);
    } catch {
      // Ignore
    }
  }

  @Builder
  private buildCustomColorPickerSheet() {
    Column({ space: 12 }) {
      HdsColorPicker({
        initialColor: resolveBotColorHex(this.draftColor),
        options: {
          tabs: [
            HdsColorPickerTabType.GRID,
            HdsColorPickerTabType.SPECTRUM,
            HdsColorPickerTabType.SLIDERS
          ]
        },
        onColorSelected: (selectedColor: string) => {
          if (selectedColor && selectedColor.length > 0) {
            this.draftColor = selectedColor;
            this.draftAvatarDataUrl = '';
            this.clearCustomAvatar = true;
          }
        }
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: Math.max(20, this.avoidBottomVp + 12) })
  }

  private memberAllowedModelOptions(): Array<RokChoiceOption> {
    const ids = allowedModelProfileIds(this.store.hostStatus);
    const out: Array<RokChoiceOption> = [];
    for (let i = 0; i < ids.length; i++) {
      out.push({
        id: ids[i],
        title: ids[i],
        subtitle: ''
      });
    }
    return out;
  }

  private async handleMemberSwitchModel(profileId: string): Promise<void> {
    if (this.agent === null || profileId.trim().length === 0) {
      return;
    }
    const promptText = RBL($r('app.string.b3_member_switch_model_prompt_fmt'), profileId.trim());
    const input: SendPromptInput = {
      agentId: this.agent.id,
      clientNonce: 'msw_' + util.generateRandomUUID(true),
      prompt: promptText,
      replyToId: '',
      attachmentPaths: [],
      attachmentNames: [],
      isFork: false
    };
    try {
      const res = await this.store.requireCore().sendPrompt(input);
      if (res.accepted) {
        this.modelRouteSummary = profileId.trim();
        RokHarmonyEffects.showSnackBar(
          this.getUIContext(),
          RBL($r('app.string.b3_member_switch_sent_toast'), profileId.trim())
        );
      }
    } catch {}
  }

  @Builder
  private buildMemberModelSheet(): void {
    RokChoiceSheet({
      multiSelect: false,
      options: this.memberAllowedModelOptions(),
      selectedIds: [this.store.hostStatus.modelPolicy?.profileId ?? ''],
      onSelectSingle: (picked: string) => {
        this.memberModelSheetOpen = false;
        void this.handleMemberSwitchModel(picked);
      },
      onConfirmMulti: () => {},
      onClose: () => {
        this.memberModelSheetOpen = false;
      }
    })
  }

  @Builder
  private buildVoicePrefSheet(): void {
    VoicePreferenceSheet({
      agentId: this.agent !== null ? this.agent.id : '',
      inActiveCall: false,
      onPreferenceChanged: (summary: string) => {
        this.voicePrefSummary = summary;
      }
    })
  }

  build() {
    Column() {
      // Official Phone Bot Profile Topbar using shared native RokCircleIconButton
      Row() {
        Row({ space: 10 }) {
          RokCircleIconButton({
            iconName: 'chevronLeft',
            buttonSize: 42,
            iconSize: 22,
            iconWeight: FontWeight.Medium,
            iconColor: RokColor.textPrimary,
            glass: true,
            onTap: () => this.onClose()
          })

          Text(
            this.agent !== null && this.agent.isGroup
              ? RBL($r('app.string.group_details'))
              : RBL($r('app.string.bot_details'))
          )
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(RokColor.textSecondary)
        }

        Blank()

        if (this.agent !== null) {
          Row({ space: 8 }) {
            RokCircleIconButton({
              iconName: 'pin',
              buttonSize: 44,
              iconSize: 19,
              iconWeight: this.pinnedLocal ? FontWeight.Medium : FontWeight.Regular,
              iconColor: this.pinnedLocal ? RokColor.blueAccent : RokColor.textPrimary,
              highlighted: this.pinnedLocal,
              glass: true,
              onTap: () => {
                if (this.agent !== null) {
                  this.pinnedLocal = !this.pinnedLocal;
                  this.onTogglePin(this.agent);
                }
              }
            })

            RokCircleIconButton({
              iconName: 'trash',
              buttonSize: 44,
              iconSize: 19,
              iconWeight: FontWeight.Regular,
              iconColor: RokColor.danger,
              glass: true,
              onTap: () => {
                this.promptDeleteBot();
              }
            })
          }
        }
      }
      .width('100%')
      .padding({
        left: 14,
        right: 14,
        top: Math.max(8, this.avoidTopVp + 6),
        bottom: 6
      })

      if (this.agent !== null) {
        Scroll() {
          Column({ space: 14 }) {
            // Centered 88vp Hero Avatar
            Column({ space: 12 }) {
              RokAvatar({
                agentId: this.editingProfile ? '' : this.agent.id,
                name: this.editingProfile ? (this.draftName || 'Bot') : this.agent.name,
                avatarDataUrl: this.editingProfile
                  ? (this.clearCustomAvatar ? '' : this.draftAvatarDataUrl)
                  : this.agent.avatarDataUrl,
                avatarUrl: (this.editingProfile && this.clearCustomAvatar) ? '' : this.agent.avatarUrl,
                avatarColor: this.editingProfile ? this.draftColor : this.agent.avatarColor,
                avatarShape: this.editingProfile ? this.draftShape : this.agent.avatarShape,
                isGroup: this.agent.isGroup,
                memberIds: this.agent.memberIds,
                running: this.agent.running || this.agent.backgroundRunning === true,
                interactivePoke: !this.editingProfile,
                avatarSize: 88
              })

              Text((this.editingProfile ? this.draftName : this.agent.name) || 'Bot')
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .textAlign(TextAlign.Center)

              Row({ space: 8 }) {
                Row({ space: 6 }) {
                  RokIcon({ name: 'pencil', iconSize: 14, color: RokColor.textPrimary })
                  Text(this.editingProfile ? RBL($r('app.string.cancel_2')) : RBL($r('app.string.edit')))
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textPrimary)
                }
                .height(34)
                .padding({ left: 16, right: 16 })
                .alignItems(VerticalAlign.Center)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(17)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  if (this.agent !== null && !this.editingProfile) {
                    this.syncDraftFromAgent(this.agent);
                  }
                  this.editingProfile = !this.editingProfile;
                })

                Row({ space: 6 }) {
                  RokIcon({ name: 'sparkles', iconSize: 14, color: RokColor.textPrimary })
                  Text(RBL($r('app.string.icon_style')))
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textPrimary)
                }
                .height(34)
                .padding({ left: 14, right: 14 })
                .alignItems(VerticalAlign.Center)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(17)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => this.onNavigatePage('avatarStyle'))
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ top: 8, bottom: 10 })

            if (this.editingProfile) {
              Column({ space: 12 }) {
                TextInput({
                  placeholder: RBL($r('app.string.bot_display_name')),
                  text: this.draftName
                })
                  .height(44)
                  .fontSize(16)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(12)
                  .onChange((v: string) => {
                    this.draftName = v;
                  })

                TextInput({
                  placeholder: RBL($r('app.string.description_optional')),
                  text: this.draftDesc
                })
                  .height(44)
                  .fontSize(15)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(12)
                  .onChange((v: string) => {
                    this.draftDesc = v;
                  })

                if (!this.agent.isGroup) {
                  // 13 Official Bot Shapes
                  Column({ space: 6 }) {
                    Text(RBL($r('app.string.bot_shape')))
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textSecondary)

                    Scroll() {
                      Row({ space: 8 }) {
                        Repeat<RokBotShapeItem>(ROKBOT_SHAPE_LIST)
                          .each((ri: RepeatItem<RokBotShapeItem>) => {
                          RokAvatar({
                            name: ri.item.en,
                            avatarShape: ri.item.id,
                            avatarColor: this.draftColor,
                            animate: false,
                            shapeOnly: true,
                            selectedRing: this.draftShape === ri.item.id,
                            ringColor: RokTheme.hex(RokColor.textPrimary, this.liveDark),
                            avatarSize: 42
                          })
                            .clickEffect(RokHarmonyEffects.tactileLight())
                            .onClick(() => {
                              this.draftShape = ri.item.id;
                              this.draftAvatarDataUrl = '';
                              this.clearCustomAvatar = true;
                            })
                        })
                          .key((sh: RokBotShapeItem) => sh.id + '_' + this.draftColor + '_' + (this.draftShape === sh.id ? '1' : '0'))
                      }
                    }
                    .scrollable(ScrollDirection.Horizontal)
                    .scrollBar(BarState.Off)
                    .width('100%')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')

                  // 11 Official Host Color Swatches
                  Column({ space: 6 }) {
                    Text(RBL($r('app.string.bot_color')))
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textSecondary)

                    Scroll() {
                      Row({ space: 10 }) {
                        Repeat<RokBotColorSwatch>(ROKBOT_COLOR_SWATCHES)
                          .each((ri: RepeatItem<RokBotColorSwatch>) => {
                          Stack({ alignContent: Alignment.Center }) {
                            Row()
                              .width(28)
                              .height(28)
                              .borderRadius(14)
                              .backgroundColor(ri.item.id === 'black' ? '#1E293B' : ri.item.hex)
                              .border({
                                width: this.draftColor === ri.item.id ? 2.5 : 0.8,
                                color: this.draftColor === ri.item.id ? RokColor.textPrimary : RokColor.cardBorder
                              })
                            if (this.draftColor === ri.item.id) {
                              RokIcon({ name: 'check', iconSize: 13, color: '#FFFFFF', weight: FontWeight.Bold })
                            }
                          }
                          .width(30)
                          .height(30)
                          .clickEffect(RokHarmonyEffects.tactileLight())
                          .onClick(() => {
                            this.draftColor = ri.item.id;
                            this.draftAvatarDataUrl = '';
                            this.clearCustomAvatar = true;
                          })
                        })
                          .key((sw: RokBotColorSwatch) => sw.id + '_' + (this.draftColor === sw.id ? '1' : '0'))

                        Stack({ alignContent: Alignment.Center }) {
                          Row()
                            .width(28)
                            .height(28)
                            .borderRadius(14)
                            .backgroundColor(this.draftColor.startsWith('#') ? this.draftColor : RokColor.inputBg)
                            .border({
                              width: this.draftColor.startsWith('#') ? 2.5 : 0.8,
                              color: this.draftColor.startsWith('#') ? RokColor.textPrimary : RokColor.cardBorder
                            })
                          RokIcon({
                            name: 'sparkles',
                            iconSize: 13,
                            color: this.draftColor.startsWith('#') ? '#FFFFFF' : RokColor.textSecondary,
                            weight: FontWeight.Bold
                          })
                        }
                        .width(30)
                        .height(30)
                        .clickEffect(RokHarmonyEffects.tactileLight())
                        .onClick(() => {
                          this.customColorSheetOpen = true;
                        })
                      }
                    }
                    .scrollable(ScrollDirection.Horizontal)
                    .scrollBar(BarState.Off)
                    .width('100%')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')

                  // AI Avatar Generator + Photo Picker + Reset to Procedural Shape
                  Column({ space: 8 }) {
                    Text(RBL($r('app.string.ai_avatar_custom_photo')))
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textSecondary)

                    Row({ space: 8 }) {
                      TextInput({
                        placeholder: RBL($r('app.string.describe_avatar_to_generate_with_ai')),
                        text: this.aiPrompt
                      })
                        .layoutWeight(1)
                        .height(40)
                        .fontSize(14)
                        .fontColor(RokColor.textPrimary)
                        .backgroundColor(RokColor.inputBg)
                        .borderRadius(12)
                        .onChange((v: string) => { this.aiPrompt = v; })

                      Button(this.generatingAvatar ? RBL($r('app.string.wait')) : RBL($r('app.string.generate')))
                        .height(40)
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(RokColor.accentText)
                        .backgroundColor(RokColor.accent)
                        .borderRadius(20)
                        .enabled(!this.generatingAvatar)
                        .clickEffect(RokHarmonyEffects.tactileLight())
                        .onClick(() => {
                          void this.handleGenerateAiAvatar();
                        })
                    }
                    .width('100%')

                    Row({ space: 8 }) {
                      Button(RBL($r('app.string.pick_photo')))
                        .layoutWeight(1)
                        .height(36)
                        .fontSize(13)
                        .fontColor(RokColor.textPrimary)
                        .backgroundColor(RokColor.inputBg)
                        .borderRadius(18)
                        .clickEffect(RokHarmonyEffects.tactileLight())
                        .onClick(() => {
                          void this.pickCustomPhoto();
                        })

                      if (this.draftAvatarDataUrl.length > 0 || this.agent.avatarUrl.length > 0) {
                        Button(RBL($r('app.string.use_dynamic_bot_shape')))
                          .layoutWeight(1)
                          .height(36)
                          .fontSize(13)
                          .fontColor(RokColor.textPrimary)
                          .backgroundColor(RokColor.inputBg)
                          .borderRadius(18)
                          .clickEffect(RokHarmonyEffects.tactileLight())
                          .onClick(() => {
                            this.draftAvatarDataUrl = '';
                            this.clearCustomAvatar = true;
                          })
                      }
                    }
                    .width('100%')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                }

                if (this.editError.length > 0) {
                  Text(this.editError)
                    .fontSize(12)
                    .fontColor(RokColor.danger)
                }

                Row({ space: 10 }) {
                  if (this.store.canConfigureModels()) {
                    Button(RBL($r('app.string.bot_model_route')))
                      .layoutWeight(1)
                      .height(42)
                      .fontSize(14)
                      .fontColor(RokColor.textPrimary)
                      .backgroundColor(RokColor.inputBg)
                      .borderRadius(21)
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => this.onNavigatePage('models'))
                  }

                  Button(this.savingProfile ? RBL($r('app.string.saving')) : RBL($r('app.string.save')))
                    .layoutWeight(1)
                    .height(42)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.accentText)
                    .backgroundColor(RokColor.accent)
                    .borderRadius(21)
                    .enabled(!this.savingProfile && this.draftName.trim().length > 0)
                    .clickEffect(RokHarmonyEffects.tactileFirm())
                    .onClick(() => {
                      void this.saveProfileEdits();
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(14)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(20)
              .border({ width: 0.6, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())
            } else {
              // About / Intro Section (1:1 parity with original Bot details)
              Column({ space: 8 }) {
                SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.about')) }) })
                Row() {
                  Text(
                    (this.agent.description.trim().length > 0 ? this.agent.description.trim() : this.agent.title.trim()).length > 0
                      ? (this.agent.description.trim().length > 0 ? this.agent.description.trim() : this.agent.title.trim())
                      : (this.agent.isGroup
                        ? RBL($r('app.string.no_group_description_yet'))
                        : RBL($r('app.string.no_description_yet_use_edit_to_describe_what')))
                  )
                    .fontSize(13.5)
                    .lineHeight(20)
                    .fontColor(
                      (this.agent.description.trim().length > 0 || this.agent.title.trim().length > 0)
                        ? RokColor.textPrimary
                        : RokColor.textSecondary
                    )
                    .width('100%')
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 13, bottom: 13 })
                .backgroundColor(RokColor.cardBg)
                .borderRadius(18)
                .border({ width: 0.6, color: RokColor.cardBorder })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  if (this.agent !== null) {
                    RokHarmonyEffects.hapticTap();
                    this.syncDraftFromAgent(this.agent);
                    this.editingProfile = true;
                  }
                })
              }
              .width('100%')
              .transition(RokHarmonyEffects.inlineCardTransition())
            }

            // Group Members Management Section (View, Tap to open 1:1, Add/Remove via setGroupMembers)
            if (this.agent.isGroup) {
              Column({ space: 8 }) {
                Row() {
                  Text(RBL($r('app.string.group_members')) + ' · ' + RBL(
                    $r('app.string.members_count_fmt'),
                    String(this.editingMembers ? this.draftMemberIds.length : this.resolvedGroupMembers().length)
                  ))
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textSecondary)
                    .layoutWeight(1)

                  Text(this.editingMembers ? RBL($r('app.string.cancel_2')) : RBL($r('app.string.manage_members')))
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.blueAccent)
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .backgroundColor(RokColor.blueTint)
                    .borderRadius(12)
                    .clickEffect(RokHarmonyEffects.tactileLight())
                    .onClick(() => {
                      RokHarmonyEffects.hapticTap();
                      if (!this.editingMembers && this.agent !== null) {
                        this.draftMemberIds = this.agent.memberIds.slice();
                      }
                      this.editingMembers = !this.editingMembers;
                    })
                }
                .width('100%')
                .padding({ left: 4, right: 2, top: 2 })
                .alignItems(VerticalAlign.Center)

                Column() {
                  if (!this.editingMembers) {
                    Repeat<RokAgentSummary>(this.resolvedGroupMembers())
                      .each((ri: RepeatItem<RokAgentSummary>) => {
                        RokBotListRow({
                          agentId: ri.item.id,
                          agent: ri.item,
                          name: ri.item.name || 'Bot',
                          subtitle: (ri.item.description || ri.item.title).trim(),
                          avatarSize: 34,
                          animateAvatar: ri.item.running,
                          showStatusBadge: false,
                          showChevron: true,
                          showDivider: ri.index < this.resolvedGroupMembers().length - 1,
                          onTap: () => {
                            this.onOpenAgent(ri.item.id);
                          }
                        })
                      })
                      .key((m: RokAgentSummary) => 'gm_' + m.id + '_' + m.avatarColor + '_' + m.avatarShape)
                  } else {
                    Repeat<RokAgentSummary>(this.candidateGroupBots())
                      .each((ri: RepeatItem<RokAgentSummary>) => {
                        Column() {
                          Row({ space: 12 }) {
                            RokAvatar({
                              agentId: ri.item.id,
                              name: ri.item.name,
                              avatarDataUrl: ri.item.avatarDataUrl,
                              avatarUrl: ri.item.avatarUrl,
                              avatarColor: ri.item.avatarColor,
                              avatarShape: ri.item.avatarShape,
                              animate: false,
                              hideStatusBadge: true,
                              avatarSize: 34
                            })
                            Column({ space: 2 }) {
                              Text(ri.item.name || 'Bot')
                                .fontSize(15)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(RokColor.textPrimary)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                              if ((ri.item.description || ri.item.title).trim().length > 0) {
                                Text((ri.item.description || ri.item.title).trim())
                                  .fontSize(12)
                                  .fontColor(RokColor.textSecondary)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                              }
                            }
                            .alignItems(HorizontalAlign.Start)
                            .layoutWeight(1)

                            Checkbox({ name: ri.item.id, group: 'editGroupMemberList' })
                              .select(this.isDraftMemberSelected(ri.item.id))
                              .selectedColor(RokColor.accent)
                              .shape(CheckBoxShape.CIRCLE)
                              .hitTestBehavior(HitTestMode.None)
                          }
                          .width('100%')
                          .constraintSize({ minHeight: 54 })
                          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                          .clickEffect(RokHarmonyEffects.tactileLight())
                          .onClick(() => {
                            RokHarmonyEffects.hapticTap();
                            this.toggleDraftMember(ri.item.id);
                          })

                          if (ri.index < this.candidateGroupBots().length - 1) {
                            Row()
                              .width('100%')
                              .height(0.6)
                              .backgroundColor(RokColor.divider)
                              .margin({ left: 60 })
                          }
                        }
                        .width('100%')
                      })
                      .key((m: RokAgentSummary) => 'cand_' + m.id + '_' + (this.isDraftMemberSelected(m.id) ? '1' : '0'))

                    Row() {
                      Button(this.savingMembers ? RBL($r('app.string.saving')) : RBL($r('app.string.save_members')))
                        .width('100%')
                        .height(40)
                        .fontSize(14)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(RokColor.accentText)
                        .backgroundColor(RokColor.accent)
                        .borderRadius(20)
                        .enabled(!this.savingMembers && this.draftMemberIds.length > 0)
                        .clickEffect(RokHarmonyEffects.tactileFirm())
                        .onClick(() => {
                          void this.saveGroupMemberChanges();
                        })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                    .transition(RokHarmonyEffects.expandRevealTransition())
                  }
                }
                .width('100%')
                .backgroundColor(RokColor.cardBg)
                .borderRadius(18)
                .border({ width: 0.6, color: RokColor.cardBorder })
                .clip(true)
              }
              .width('100%')
            }

            // Model & Status Section (1:1 parity with Web Bot/Group details)
            Column({ space: 8 }) {
              SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.model_status')) }) })
              Column() {
                BotProfileFactRow({
                  icon: 'cpu',
                  label: RBL($r('app.string.model')),
                  valueText: this.modelLoaded ? this.modelRouteSummary : RBL($r('app.string.loading_2')),
                  showDivider: true,
                  onTap: () => {
                    if (this.store.canConfigureModels()) {
                      this.onNavigatePage('models');
                    } else if (canMemberSwitchModelInChat(this.store.hostStatus) &&
                      this.memberAllowedModelOptions().length > 0) {
                      this.memberModelSheetOpen = true;
                    } else {
                      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.member_model_readonly_notice')));
                    }
                  }
                })
                BotProfileFactRow({
                  icon: 'layers',
                  label: RBL($r('app.string.ctx_window_title')),
                  valueText: RBL($r('app.string.ctx_window_subtitle')),
                  showDivider: true,
                  onTap: () => this.onNavigatePage('context')
                })
                BotProfileFactRow({
                  icon: 'scanFrame',
                  label: RBL($r('app.string.connection_pairing')),
                  valueText: this.connectionFactText(),
                  showDivider: true,
                  onTap: () => this.onNavigatePage('connection')
                })
                BotProfileFactRow({
                  icon: 'trendLine',
                  label: RBL($r('app.string.usage')),
                  valueText: this.usageFactText(),
                  showDivider: false,
                  onTap: () => this.onNavigatePage('usage')
                })
              }
              .width('100%')
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.6, color: RokColor.cardBorder })
              .clip(true)
            }
            .width('100%')

            // Quick Actions Section (Routines, Library, Computer, Notifications)
            Column({ space: 8 }) {
              SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.quick_actions')) }) })

              Column() {
                BotProfileHubRow({
                  icon: 'layers',
                  label: RBL($r('app.string.b1_task_progress_title')),
                  meta: this.taskProgressBadgeText(),
                  metaTone: this.taskProgressTone(),
                  activePulse: this.isTaskProgressPulsing(),
                  showDivider: true,
                  onTap: () => {
                    if (this.agent !== null) {
                      this.taskStore.scopedTasksAgentId = this.agent.id;
                    }
                    this.onNavigatePage('tasks');
                  }
                })
                if (!this.agent.isGroup) {
                  BotProfileHubRow({
                    icon: 'sparkles',
                    label: RBL($r('app.string.b1_proactive_interactions')),
                    meta: '',
                    showDivider: true,
                    onTap: () => {
                      if (this.agent !== null) {
                        this.taskStore.scopedProactiveAgentId = this.agent.id;
                      }
                      this.onNavigatePage('proactive');
                    }
                  })
                  if (canUseVoicePermission(this.store.hostStatus)) {
                    BotProfileHubRow({
                      icon: 'phone',
                      label: RBL($r('app.string.b2_voice_call_hub_label')),
                      meta: this.voicePrefSummary,
                      showDivider: true,
                      onTap: () => {
                        this.voicePrefSheetOpen = true;
                      }
                    })
                  }
                }
                if (canManageAutomationsPermission(this.store.hostStatus)) {
                  BotProfileHubRow({
                    icon: 'clock',
                    label: RBL($r('app.string.routines')),
                    meta: this.routineBadgeText(),
                    showDivider: true,
                    onTap: () => this.onNavigatePage('automations')
                  })
                }
                BotProfileHubRow({
                  icon: 'folder',
                  label: RBL($r('app.string.library')),
                  meta: '',
                  showDivider: true,
                  onTap: () => this.onNavigatePage('library')
                })
                if (canUseVirtualComputerPermission(this.store.hostStatus)) {
                  BotProfileHubRow({
                    icon: 'monitor',
                    label: RBL($r('app.string.computer')),
                    meta: this.computerBadgeText(),
                    metaTone: this.computerTone(),
                    activePulse: this.isComputerPulsing(),
                    showDivider: true,
                    onTap: () => this.onNavigatePage('computers')
                  })
                }
                Row({ space: 14 }) {
                  RokIcon({ name: 'bell', iconSize: 20, color: RokColor.textSecondary })
                  Text(RBL($r('app.string.notifications')))
                    .fontSize(15.5)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.notifyEnabled })
                    .selectedColor(RokColor.blueAccent)
                    .onChange((isOn: boolean) => {
                      void this.toggleNotify(isOn);
                    })
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              }
              .width('100%')
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.6, color: RokColor.cardBorder })
              .clip(true)

              Text(RBL($r('app.string.notify_when_this_bot_finishes_a_task_or_need')))
                .fontSize(12)
                .fontColor(RokColor.textTertiary)
                .width('100%')
                .padding({ left: 6, right: 6, bottom: 2 })

              // Workspace & Capabilities Card
              Column() {
                BotProfileHubRow({
                  icon: 'sparkles',
                  label: RBL($r('app.string.skills_workflows')),
                  meta: this.skillCount > 0 ? String(this.skillCount) : '',
                  showDivider: true,
                  onTap: () => this.onNavigatePage('skills')
                })
                BotProfileHubRow({
                  icon: 'lock',
                  label: RBL($r('app.string.password_vault_rules')),
                  meta: '',
                  showDivider: true,
                  onTap: () => this.onNavigatePage('vault')
                })
                BotProfileHubRow({
                  icon: 'search',
                  label: RBL($r('app.string.search_in_conversation')),
                  meta: '',
                  showDivider: true,
                  onTap: () => this.onNavigatePage('search')
                })
                BotProfileHubRow({
                  icon: 'grid',
                  label: RBL($r('app.string.connected_apps')),
                  meta: '',
                  showDivider: true,
                  onTap: () => this.onNavigatePage('connectors')
                })
                BotProfileHubRow({
                  icon: 'refresh',
                  label: RBL($r('app.string.start_fresh_conversation')),
                  meta: '',
                  showDivider: false,
                  onTap: () => this.promptStartFreshConversation()
                })
              }
              .width('100%')
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.6, color: RokColor.cardBorder })
              .clip(true)
            }
            .width('100%')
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

      // Sibling 0x0 anchor for second native bindSheet (avoids overwriting customColorSheetOpen)
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.voicePrefSheetOpen, this.buildVoicePrefSheet(), {
          height: SheetSize.LARGE,
          dragBar: true,
          showClose: true,
          title: {
            title: RBL($r('app.string.b2_voice_settings_title'))
          },
          preferType: SheetType.CENTER,
          backgroundColor: RokColor.bgSecondary,
          onDisappear: () => {
            this.voicePrefSheetOpen = false;
          }
        })

      Column()
        .width(0)
        .height(0)
        .bindSheet(this.memberModelSheetOpen, this.buildMemberModelSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: true,
          title: {
            title: RBL($r('app.string.b3_member_switch_model_title'))
          },
          preferType: SheetType.CENTER,
          backgroundColor: RokColor.bgSecondary,
          onDisappear: () => {
            this.memberModelSheetOpen = false;
          }
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet(this.customColorSheetOpen, this.buildCustomColorPickerSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      title: {
        title: RBL($r('app.string.bot_color'))
      },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgSecondary,
      onDisappear: () => {
        this.customColorSheetOpen = false;
      }
    })
  }
}
