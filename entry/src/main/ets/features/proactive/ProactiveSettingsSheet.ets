import { SubHeaderV2, SubHeaderV2Title, curves } from '@kit.ArkUI';
import {
  AppSettingsData,
  ProactiveBotConfigItem,
  ProactiveBotRuleDraft,
  ProactiveDefaultsConfig,
  ProactiveHistoryItem,
  ProactiveSettingsBundle,
  stripInlineMarkdown
} from '@rokbot/core';
import { RokBotAvatar, RokBotListRow } from '../../components/common/RokBotComponents';
import { RokChoiceOption, RokChoiceSheet } from '../../components/common/RokChoiceSheet';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokBadgeTone, RokCircleIconButton, RokStatusBadge } from '../../components/common/RokSurfaceKit';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import { RokTaskAndProactiveStore } from '../../state/RokTaskAndProactiveStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';

function parseHhMmToDate(raw: string, fallbackHour: number, fallbackMin: number): Date {
  const m = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(raw.trim());
  if (!m) {
    return new Date(2026, 0, 1, fallbackHour, fallbackMin, 0);
  }
  return new Date(2026, 0, 1, parseInt(m[1], 10), parseInt(m[2], 10), 0);
}

function formatTwoDigitTime(hour: number, minute: number): string {
  const hh = hour < 10 ? ('0' + String(hour)) : String(hour);
  const mm = minute < 10 ? ('0' + String(minute)) : String(minute);
  return hh + ':' + mm;
}

const EMPTY_DEFAULTS: ProactiveDefaultsConfig = {
  enabled: true,
  mode: 'full',
  personaAdapt: true,
  quietEnabled: true,
  quietStart: '22:30',
  quietEnd: '08:00',
  maxDailyPerBot: 3,
  minIntervalMinutes: 60,
  checkInIntervalMinutes: 120,
  milestoneReportMinutes: 5,
  backoffAfterUnanswered: 2
};

function modeDisplayLabel(mode: string): string {
  if (mode === 'inherit') return RBL($r('app.string.b1_mode_inherit'));
  if (mode === 'off') return RBL($r('app.string.b1_mode_off'));
  if (mode === 'task_only') return RBL($r('app.string.b1_mode_task_only'));
  return RBL($r('app.string.b1_mode_full'));
}

function styleDisplayLabel(style: string): string {
  if (style === 'companion') return RBL($r('app.string.b1_style_companion'));
  if (style === 'coach') return RBL($r('app.string.b1_style_coach'));
  if (style === 'researcher') return RBL($r('app.string.b1_style_researcher'));
  if (style === 'concise') return RBL($r('app.string.b1_style_concise'));
  if (style === 'executive') return RBL($r('app.string.b1_style_executive'));
  return RBL($r('app.string.b1_style_auto'));
}

function quietModeDisplayLabel(mode: string): string {
  if (mode === 'custom') return RBL($r('app.string.b1_quiet_custom'));
  if (mode === 'off') return RBL($r('app.string.b1_quiet_off'));
  return RBL($r('app.string.b1_quiet_inherit'));
}

function decisionDisplayLabel(decision: string): string {
  if (decision === 'sent') return RBL($r('app.string.b1_decision_sent'));
  if (decision === 'superseded') return RBL($r('app.string.b1_decision_superseded'));
  if (decision === 'unavailable') return RBL($r('app.string.b1_decision_unavailable'));
  return RBL($r('app.string.b1_decision_silent'));
}

function decisionBadgeTone(decision: string): RokBadgeTone {
  if (decision === 'sent') return 'success';
  if (decision === 'superseded') return 'warning';
  if (decision === 'unavailable') return 'danger';
  return 'neutral';
}

@Builder
export function ProactiveSettingsRouteBuilder(): void {
  RokRouteDestination({ routeName: 'proactive' }) {
    ProactiveSettingsRouteView()
  }
}

@ComponentV2
struct ProactiveSettingsRouteView {
  private readonly ws: RokWorkspaceController = RokWorkspaceController.connect();
  private readonly taskStore: RokTaskAndProactiveStore = RokTaskAndProactiveStore.connect();

  build() {
    ProactiveSettingsSheet({
      initialAgentId: this.taskStore.scopedProactiveAgentId,
      onNavigateSheet: (target: ActiveSheetKind) => {
        this.ws.openPageOrSheet(target);
      },
      onClose: () => {
        this.taskStore.scopedProactiveAgentId = '';
        this.ws.popRoute();
      }
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct ProactiveSettingsSheet {
  @Param initialAgentId: string = '';
  @Event onNavigateSheet: (target: ActiveSheetKind) => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private store: RokAppStore = RokAppStore.getInstance();

  @Local targetAgentId: string = '';
  @Local loading: boolean = false;
  @Local saving: boolean = false;
  @Local testing: boolean = false;
  @Local showAdvancedCadence: boolean = false;

  @Local bundle: ProactiveSettingsBundle = {
    defaults: EMPTY_DEFAULTS,
    bots: [],
    rawSettingsJson: '{}'
  };
  @Local historyItems: Array<ProactiveHistoryItem> = [];

  // Global Draft State
  @Local globalEnabled: boolean = true;
  @Local globalPersonaAdapt: boolean = true;
  @Local globalQuietEnabled: boolean = true;
  @Local globalMode: string = 'full';
  @Local globalQuietStart: string = '22:30';
  @Local globalQuietEnd: string = '08:00';
  @Local globalMaxDaily: number = 3;
  @Local globalMinInterval: number = 60;
  @Local globalCheckInInterval: number = 120;
  @Local globalMilestoneMinutes: number = 5;
  @Local globalBackoffAfter: number = 2;
  @Local capsuleEnabled: boolean = true;

  // Per-Bot Draft State
  @Local botMode: string = 'inherit';
  @Local botStyle: string = 'auto';
  @Local botQuietMode: string = 'inherit';
  @Local botQuietStart: string = '22:30';
  @Local botQuietEnd: string = '08:00';
  @Local botCustomHint: string = '';

  // Native TimePicker expansion target: '' | 'globalStart' | 'globalEnd' | 'botStart' | 'botEnd'
  @Local activeTimeTarget: string = '';
  @Local pickerSelectedDate: Date = new Date(2026, 0, 1, 22, 30, 0);

  // Native RokChoiceSheet picker
  @Local choiceOpen: boolean = false;
  @Local choiceKind: string = ''; // 'globalMode' | 'botMode' | 'botStyle' | 'botQuiet'

  private get isZhLocale(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  aboutToAppear(): void {
    this.targetAgentId = this.initialAgentId;
    this.capsuleEnabled = this.store.settings.showTaskProgressCapsule !== false;
    void this.reloadData();
  }

  private findBotConfig(agentId: string): ProactiveBotConfigItem | null {
    for (let i = 0; i < this.bundle.bots.length; i++) {
      if (this.bundle.bots[i].agentId === agentId) {
        return this.bundle.bots[i];
      }
    }
    return null;
  }

  private syncDraftsFromBundle(nextBundle: ProactiveSettingsBundle): void {
    this.bundle = nextBundle;
    const d = nextBundle.defaults;
    this.globalEnabled = d.enabled;
    this.globalPersonaAdapt = d.personaAdapt;
    this.globalQuietEnabled = d.quietEnabled;
    this.globalMode = d.mode;
    this.globalQuietStart = d.quietStart;
    this.globalQuietEnd = d.quietEnd;
    this.globalMaxDaily = Math.max(1, Math.min(20, d.maxDailyPerBot));
    this.globalMinInterval = Math.max(5, Math.min(360, d.minIntervalMinutes));
    this.globalCheckInInterval = Math.max(15, Math.min(720, d.checkInIntervalMinutes));
    this.globalMilestoneMinutes = Math.max(1, Math.min(60, d.milestoneReportMinutes));
    this.globalBackoffAfter = Math.max(1, Math.min(10, d.backoffAfterUnanswered));

    if (this.targetAgentId.length > 0) {
      const bot = this.findBotConfig(this.targetAgentId);
      if (bot !== null) {
        this.botMode = bot.mode;
        this.botStyle = bot.styleOverride;
        this.botQuietMode = bot.quietMode;
        this.botQuietStart = bot.quietStart;
        this.botQuietEnd = bot.quietEnd;
        this.botCustomHint = bot.customHint;
      } else {
        this.botMode = 'inherit';
        this.botStyle = 'auto';
        this.botQuietMode = 'inherit';
        this.botQuietStart = d.quietStart;
        this.botQuietEnd = d.quietEnd;
        this.botCustomHint = '';
      }
    }
  }

  private async reloadData(): Promise<void> {
    if (this.loading) {
      return;
    }
    this.loading = true;
    try {
      const core = this.store.requireCore();
      const loaded = await core.getProactiveSettings();
      this.syncDraftsFromBundle(loaded);
      this.historyItems = await core.getProactiveHistory(this.targetAgentId, 30);
    } catch {
      // Keep safe defaults
    } finally {
      this.loading = false;
    }
  }

  private switchTargetBot(agentId: string): void {
    RokHarmonyEffects.hapticTap();
    this.activeTimeTarget = '';
    this.targetAgentId = agentId;
    this.syncDraftsFromBundle(this.bundle);
    void this.reloadData();
  }

  private async toggleCapsuleSetting(isOn: boolean): Promise<void> {
    this.capsuleEnabled = isOn;
    const cur = this.store.settings;
    const next: AppSettingsData = {
      language: cur.language,
      themeMode: cur.themeMode,
      avatarStyle: cur.avatarStyle,
      biometricLockEnabled: cur.biometricLockEnabled,
      autoLockGraceMs: cur.autoLockGraceMs,
      liveViewEnabled: cur.liveViewEnabled,
      voiceAutoPlayTts: cur.voiceAutoPlayTts,
      lastCheckedUpdateAtMs: cur.lastCheckedUpdateAtMs,
      showTaskProgressCapsule: isOn
    };
    await this.store.applyAppSettings(next);
  }

  private async handleSaveGlobal(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    try {
      const maxDaily = Math.max(1, Math.min(50, Math.round(this.globalMaxDaily)));
      const nextDefaults: ProactiveDefaultsConfig = {
        enabled: this.globalEnabled,
        mode: this.globalMode,
        personaAdapt: this.globalPersonaAdapt,
        quietEnabled: this.globalQuietEnabled,
        quietStart: this.globalQuietStart.trim().length > 0 ? this.globalQuietStart.trim() : '22:30',
        quietEnd: this.globalQuietEnd.trim().length > 0 ? this.globalQuietEnd.trim() : '08:00',
        maxDailyPerBot: maxDaily,
        minIntervalMinutes: Math.max(5, Math.round(this.globalMinInterval)),
        checkInIntervalMinutes: Math.max(10, Math.round(this.globalCheckInInterval)),
        milestoneReportMinutes: Math.max(1, Math.round(this.globalMilestoneMinutes)),
        backoffAfterUnanswered: Math.max(1, Math.round(this.globalBackoffAfter))
      };
      const updated = await this.store.requireCore().saveProactiveDefaults(this.bundle, nextDefaults);
      this.syncDraftsFromBundle(updated);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b1_proactive_saved_notice')));
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    } finally {
      this.saving = false;
    }
  }

  private async handleSaveBot(): Promise<void> {
    if (this.saving || this.targetAgentId.length === 0) {
      return;
    }
    this.saving = true;
    try {
      const draft: ProactiveBotRuleDraft = {
        mode: this.botMode,
        styleOverride: this.botStyle,
        customHint: this.botCustomHint.trim(),
        quietMode: this.botQuietMode,
        quietStart: this.botQuietStart.trim().length > 0 ? this.botQuietStart.trim() : this.bundle.defaults.quietStart,
        quietEnd: this.botQuietEnd.trim().length > 0 ? this.botQuietEnd.trim() : this.bundle.defaults.quietEnd
      };
      const updated = await this.store.requireCore().saveBotProactiveRule(this.bundle, this.targetAgentId, draft);
      this.syncDraftsFromBundle(updated);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b1_proactive_saved_notice')));
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    } finally {
      this.saving = false;
    }
  }

  private async handleTriggerTest(): Promise<void> {
    if (this.testing || this.targetAgentId.length === 0) {
      return;
    }
    this.testing = true;
    try {
      const res = await this.store.requireCore().triggerProactiveTest(this.targetAgentId, this.botCustomHint.trim());
      const label = decisionDisplayLabel(res.decision);
      const preview = stripInlineMarkdown(res.preview);
      const summary = preview.length > 0 ? (label + ': ' + preview) : label;
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), summary);
      this.historyItems = await this.store.requireCore().getProactiveHistory(this.targetAgentId, 30);
      this.store.scheduleTranscriptReconcile(this.targetAgentId, 160);
    } catch (err) {
      const msg = (err as Error).message || RBL($r('app.string.failed'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    } finally {
      this.testing = false;
    }
  }

  private choiceSheetTitle(): string {
    if (this.choiceKind === 'globalMode') return RBL($r('app.string.b1_proactive_default_mode'));
    if (this.choiceKind === 'botMode') return RBL($r('app.string.b1_proactive_bot_mode'));
    if (this.choiceKind === 'botStyle') return RBL($r('app.string.b1_proactive_style_override'));
    return RBL($r('app.string.b1_proactive_quiet_override'));
  }

  private choiceOptions(): Array<RokChoiceOption> {
    if (this.choiceKind === 'globalMode') {
      return [
        { id: 'full', title: modeDisplayLabel('full'), subtitle: '' },
        { id: 'task_only', title: modeDisplayLabel('task_only'), subtitle: '' },
        { id: 'off', title: modeDisplayLabel('off'), subtitle: '' }
      ];
    }
    if (this.choiceKind === 'botMode') {
      return [
        { id: 'inherit', title: modeDisplayLabel('inherit'), subtitle: '' },
        { id: 'full', title: modeDisplayLabel('full'), subtitle: '' },
        { id: 'task_only', title: modeDisplayLabel('task_only'), subtitle: '' },
        { id: 'off', title: modeDisplayLabel('off'), subtitle: '' }
      ];
    }
    if (this.choiceKind === 'botStyle') {
      return [
        { id: 'auto', title: styleDisplayLabel('auto'), subtitle: '' },
        { id: 'executive', title: styleDisplayLabel('executive'), subtitle: '' },
        { id: 'companion', title: styleDisplayLabel('companion'), subtitle: '' },
        { id: 'coach', title: styleDisplayLabel('coach'), subtitle: '' },
        { id: 'researcher', title: styleDisplayLabel('researcher'), subtitle: '' },
        { id: 'concise', title: styleDisplayLabel('concise'), subtitle: '' }
      ];
    }
    return [
      { id: 'inherit', title: quietModeDisplayLabel('inherit'), subtitle: this.bundle.defaults.quietStart + ' - ' + this.bundle.defaults.quietEnd },
      { id: 'custom', title: quietModeDisplayLabel('custom'), subtitle: '' },
      { id: 'off', title: quietModeDisplayLabel('off'), subtitle: '' }
    ];
  }

  private choiceSelectedIds(): Array<string> {
    if (this.choiceKind === 'globalMode') return [this.globalMode];
    if (this.choiceKind === 'botMode') return [this.botMode];
    if (this.choiceKind === 'botStyle') return [this.botStyle];
    return [this.botQuietMode];
  }

  private applyChoiceSelection(id: string): void {
    if (this.choiceKind === 'globalMode') this.globalMode = id;
    else if (this.choiceKind === 'botMode') this.botMode = id;
    else if (this.choiceKind === 'botStyle') this.botStyle = id;
    else if (this.choiceKind === 'botQuiet') {
      this.botQuietMode = id;
      if (id !== 'custom' && (this.activeTimeTarget === 'botStart' || this.activeTimeTarget === 'botEnd')) {
        this.activeTimeTarget = '';
      }
    }
  }

  private globalModeSegments(): Array<RokSegmentItem> {
    return [
      { id: 'full', label: modeDisplayLabel('full') },
      { id: 'task_only', label: modeDisplayLabel('task_only') },
      { id: 'off', label: modeDisplayLabel('off') }
    ];
  }

  private toggleTimePicker(target: string, currentVal: string, defHour: number, defMin: number): void {
    RokHarmonyEffects.hapticTap();
    if (this.activeTimeTarget === target) {
      this.activeTimeTarget = '';
      return;
    }
    this.pickerSelectedDate = parseHhMmToDate(currentVal, defHour, defMin);
    this.activeTimeTarget = target;
  }

  private applyTimePickerChange(res: TimePickerResult): void {
    const formatted = formatTwoDigitTime(res.hour, res.minute);
    if (this.activeTimeTarget === 'globalStart') this.globalQuietStart = formatted;
    else if (this.activeTimeTarget === 'globalEnd') this.globalQuietEnd = formatted;
    else if (this.activeTimeTarget === 'botStart') this.botQuietStart = formatted;
    else if (this.activeTimeTarget === 'botEnd') this.botQuietEnd = formatted;
  }

  private botRowSubtitle(bot: ProactiveBotConfigItem): string {
    let sub = modeDisplayLabel(bot.mode) + ' · ' +
      RBL($r('app.string.b1_proactive_today_quota_fmt'), String(bot.dailySentCount), String(bot.maxDaily));
    if (bot.inQuietHours) {
      sub += ' · ' + RBL($r('app.string.b1_proactive_in_quiet'));
    }
    if (bot.backedOff) {
      sub += ' · ' + RBL($r('app.string.b1_proactive_backed_off'));
    }
    return sub;
  }

  private pageTitleText(): string {
    if (this.targetAgentId.length > 0) {
      const bot = this.findBotConfig(this.targetAgentId);
      const name = bot !== null ? bot.name : this.store.findAgentName(this.targetAgentId);
      if (name.length > 0) {
        return name + ' · ' + RBL($r('app.string.b1_proactive_interactions'));
      }
    }
    return RBL($r('app.string.b1_proactive_interactions'));
  }

  @Builder
  private buildRefreshButton() {
    RokCircleIconButton({
      iconName: 'refresh',
      buttonSize: 36,
      iconSize: 16,
      loading: this.loading,
      onTap: () => {
        RokHarmonyEffects.hapticTap();
        void this.reloadData();
      }
    })
  }

  @Builder
  private buildChoiceSheet() {
    RokChoiceSheet({
      options: this.choiceOptions(),
      selectedIds: this.choiceSelectedIds(),
      multiSelect: false,
      onSelectSingle: (selectedId: string) => {
        this.applyChoiceSelection(selectedId);
      },
      onClose: () => {
        this.choiceOpen = false;
      }
    })
  }

  build() {
    Column() {
      RokPageHeader({
        title: this.pageTitleText(),
        bottomPadding: 8,
        onBack: () => {
          if (this.targetAgentId.length > 0 && this.initialAgentId.length === 0) {
            this.switchTargetBot('');
            return;
          }
          this.onClose();
        },
        trailing: () => {
          this.buildRefreshButton();
        }
      })

      Refresh({ refreshing: this.loading }) {
        Scroll() {
          Column({ space: 14 }) {
            if (this.targetAgentId.length > 0) {
              // Per-Bot Persona Identity Card (with real RokBotAvatar + live quota & status chips)
              if (this.findBotConfig(this.targetAgentId) !== null) {
                Column({ space: 10 }) {
                  Row({ space: 12 }) {
                    RokBotAvatar({
                      agentId: this.targetAgentId,
                      fallbackName: this.findBotConfig(this.targetAgentId)!.name,
                      avatarSize: 48,
                      animate: true,
                      hideStatusBadge: true,
                      interactivePoke: true
                    })

                    Column({ space: 4 }) {
                      Row({ space: 8 }) {
                        Text(this.findBotConfig(this.targetAgentId)!.name)
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)

                        RokStatusBadge({
                          text: this.isZhLocale
                            ? this.findBotConfig(this.targetAgentId)!.persona.labelZh
                            : this.findBotConfig(this.targetAgentId)!.persona.labelEn,
                          iconName: 'sparkles',
                          tone: 'info',
                          compact: true
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Text(RBL($r('app.string.b1_proactive_inferred_persona')))
                        .fontSize(12)
                        .fontColor(RokColor.textSecondary)
                        .textAlign(TextAlign.Start)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if ((this.isZhLocale
                    ? this.findBotConfig(this.targetAgentId)!.persona.toneZh
                    : this.findBotConfig(this.targetAgentId)!.persona.toneEn).length > 0) {
                    Text(
                      this.isZhLocale
                        ? this.findBotConfig(this.targetAgentId)!.persona.toneZh
                        : this.findBotConfig(this.targetAgentId)!.persona.toneEn
                    )
                      .fontSize(13)
                      .fontColor(RokColor.textSecondary)
                      .textAlign(TextAlign.Start)
                      .lineHeight(19)
                  }

                  Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                    Row() {
                      RokStatusBadge({
                        text: RBL(
                          $r('app.string.b1_proactive_today_quota_fmt'),
                          String(this.findBotConfig(this.targetAgentId)!.dailySentCount),
                          String(this.findBotConfig(this.targetAgentId)!.maxDaily)
                        ),
                        tone: 'neutral',
                        compact: true
                      })
                    }
                    .margin({ right: 6, bottom: 6 })

                    Row() {
                      RokStatusBadge({
                        text: RBL(
                          $r('app.string.b1_proactive_unanswered_fmt'),
                          String(this.findBotConfig(this.targetAgentId)!.unansweredCount)
                        ),
                        tone: this.findBotConfig(this.targetAgentId)!.unansweredCount > 0 ? 'warning' : 'neutral',
                        compact: true
                      })
                    }
                    .margin({ right: 6, bottom: 6 })

                    if (this.findBotConfig(this.targetAgentId)!.inQuietHours) {
                      Row() {
                        RokStatusBadge({
                          text: RBL($r('app.string.b1_proactive_in_quiet')),
                          iconName: 'clock',
                          tone: 'warning',
                          compact: true
                        })
                      }
                      .margin({ right: 6, bottom: 6 })
                    }

                    if (this.findBotConfig(this.targetAgentId)!.backedOff) {
                      Row() {
                        RokStatusBadge({
                          text: RBL($r('app.string.b1_proactive_backed_off')),
                          iconName: 'alert',
                          tone: 'warning',
                          compact: true
                        })
                      }
                      .margin({ right: 6, bottom: 6 })
                    }
                  }
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(18)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .transition(RokHarmonyEffects.inlineCardTransition())
              }

              // Per-Bot Rules Form Card
              Column({ space: 12 }) {
                Row() {
                  Text(RBL($r('app.string.b1_proactive_bot_mode')))
                    .fontSize(15)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                  Text(modeDisplayLabel(this.botMode))
                    .fontSize(14)
                    .fontColor(RokColor.blueAccent)
                    .margin({ right: 4 })
                  RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                }
                .width('100%')
                .padding({ top: 6, bottom: 6 })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  this.choiceKind = 'botMode';
                  this.choiceOpen = true;
                })

                Divider().color(RokColor.divider).strokeWidth(0.6)

                Row() {
                  Text(RBL($r('app.string.b1_proactive_style_override')))
                    .fontSize(15)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                  Text(styleDisplayLabel(this.botStyle))
                    .fontSize(14)
                    .fontColor(RokColor.blueAccent)
                    .margin({ right: 4 })
                  RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                }
                .width('100%')
                .padding({ top: 6, bottom: 6 })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  this.choiceKind = 'botStyle';
                  this.choiceOpen = true;
                })

                Divider().color(RokColor.divider).strokeWidth(0.6)

                Row() {
                  Text(RBL($r('app.string.b1_proactive_quiet_override')))
                    .fontSize(15)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                  Text(quietModeDisplayLabel(this.botQuietMode))
                    .fontSize(14)
                    .fontColor(RokColor.blueAccent)
                    .margin({ right: 4 })
                  RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                }
                .width('100%')
                .padding({ top: 6, bottom: 6 })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  this.choiceKind = 'botQuiet';
                  this.choiceOpen = true;
                })

                if (this.botQuietMode === 'custom') {
                  Column({ space: 8 }) {
                    Row({ space: 8 }) {
                      Button(this.botQuietStart)
                        .layoutWeight(1)
                        .height(40)
                        .fontSize(15)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.activeTimeTarget === 'botStart' ? RokColor.accentText : RokColor.textPrimary)
                        .backgroundColor(this.activeTimeTarget === 'botStart' ? RokColor.accent : RokColor.inputBg)
                        .borderRadius(12)
                        .clickEffect(RokHarmonyEffects.tactileLight())
                        .onClick(() => {
                          this.toggleTimePicker('botStart', this.botQuietStart, 22, 30);
                        })

                      Text('—')
                        .fontSize(14)
                        .fontColor(RokColor.textTertiary)

                      Button(this.botQuietEnd)
                        .layoutWeight(1)
                        .height(40)
                        .fontSize(15)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.activeTimeTarget === 'botEnd' ? RokColor.accentText : RokColor.textPrimary)
                        .backgroundColor(this.activeTimeTarget === 'botEnd' ? RokColor.accent : RokColor.inputBg)
                        .borderRadius(12)
                        .clickEffect(RokHarmonyEffects.tactileLight())
                        .onClick(() => {
                          this.toggleTimePicker('botEnd', this.botQuietEnd, 8, 0);
                        })
                    }
                    .width('100%')

                    if (this.activeTimeTarget === 'botStart' || this.activeTimeTarget === 'botEnd') {
                      TimePicker({ selected: this.pickerSelectedDate })
                        .useMilitaryTime(true)
                        .loop(true)
                        .disappearTextStyle({ color: RokColor.textTertiary, font: { size: 14, weight: FontWeight.Regular } })
                        .textStyle({ color: RokColor.textSecondary, font: { size: 17, weight: FontWeight.Medium } })
                        .selectedTextStyle({ color: RokColor.blueAccent, font: { size: 21, weight: FontWeight.Bold } })
                        .height(140)
                        .width('100%')
                        .transition(RokHarmonyEffects.expandRevealTransition())
                        .onChange((res: TimePickerResult) => {
                          this.applyTimePickerChange(res);
                        })
                    }
                  }
                  .width('100%')
                  .transition(RokHarmonyEffects.expandRevealTransition())
                }

                Column({ space: 6 }) {
                  Text(RBL($r('app.string.b1_proactive_custom_hint')))
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textSecondary)
                  TextInput({
                    text: this.botCustomHint,
                    placeholder: RBL($r('app.string.b1_proactive_custom_hint_placeholder'))
                  })
                    .width('100%')
                    .height(42)
                    .fontSize(14)
                    .fontColor(RokColor.textPrimary)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(12)
                    .onChange((v: string) => { this.botCustomHint = v; })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')

                Row({ space: 10 }) {
                  Button(this.saving ? RBL($r('app.string.saving')) : RBL($r('app.string.save')), { type: ButtonType.Capsule, stateEffect: true })
                    .layoutWeight(1)
                    .height(42)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textPrimary)
                    .backgroundColor(RokColor.inputBg)
                    .enabled(!this.saving)
                    .clickEffect(RokHarmonyEffects.tactileLight())
                    .onClick(() => {
                      RokHarmonyEffects.hapticTap();
                      void this.handleSaveBot();
                    })

                  Button(this.testing ? RBL($r('app.string.b1_proactive_testing')) : RBL($r('app.string.b1_proactive_test_now')), { type: ButtonType.Capsule, stateEffect: true })
                    .layoutWeight(1)
                    .height(42)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.accentText)
                    .backgroundColor(RokColor.accent)
                    .enabled(!this.testing)
                    .clickEffect(RokHarmonyEffects.tactileLight())
                    .onClick(() => {
                      RokHarmonyEffects.hapticTap();
                      void this.handleTriggerTest();
                    })
                }
                .width('100%')

                Button(RBL($r('app.string.b1_proactive_back_to_global')), { type: ButtonType.Capsule, stateEffect: true })
                  .width('100%')
                  .height(38)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.blueAccent)
                  .backgroundColor(RokColor.blueTint)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    this.switchTargetBot('');
                  })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())
            } else {
              // Global Master Switches Card
              Column({ space: 12 }) {
                Row() {
                  Column({ space: 2 }) {
                    Text(RBL($r('app.string.b1_proactive_enable_global')))
                      .fontSize(15.5)
                      .fontColor(RokColor.textPrimary)
                    Text(RBL($r('app.string.b1_proactive_enable_global_desc')))
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Toggle({ type: ToggleType.Switch, isOn: this.globalEnabled })
                    .selectedColor(RokColor.purpleSwitch)
                    .onChange((isOn: boolean) => {
                      RokHarmonyEffects.hapticTap();
                      this.globalEnabled = isOn;
                    })
                }
                .width('100%')

                Divider().color(RokColor.divider).strokeWidth(0.6)

                Row() {
                  Column({ space: 2 }) {
                    Text(RBL($r('app.string.b1_proactive_persona_adapt')))
                      .fontSize(15.5)
                      .fontColor(RokColor.textPrimary)
                    Text(RBL($r('app.string.b1_proactive_persona_adapt_desc')))
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Toggle({ type: ToggleType.Switch, isOn: this.globalPersonaAdapt })
                    .selectedColor(RokColor.purpleSwitch)
                    .onChange((isOn: boolean) => {
                      RokHarmonyEffects.hapticTap();
                      this.globalPersonaAdapt = isOn;
                    })
                }
                .width('100%')

                Divider().color(RokColor.divider).strokeWidth(0.6)

                Row() {
                  Column({ space: 2 }) {
                    Text(RBL($r('app.string.b1_proactive_quiet_hours')))
                      .fontSize(15.5)
                      .fontColor(RokColor.textPrimary)
                    Text(RBL($r('app.string.b1_proactive_quiet_hours_desc')))
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Toggle({ type: ToggleType.Switch, isOn: this.globalQuietEnabled })
                    .selectedColor(RokColor.purpleSwitch)
                    .onChange((isOn: boolean) => {
                      RokHarmonyEffects.hapticTap();
                      this.globalQuietEnabled = isOn;
                      if (!isOn && (this.activeTimeTarget === 'globalStart' || this.activeTimeTarget === 'globalEnd')) {
                        this.activeTimeTarget = '';
                      }
                    })
                }
                .width('100%')

                Divider().color(RokColor.divider).strokeWidth(0.6)

                Row() {
                  Column({ space: 2 }) {
                    Text(RBL($r('app.string.b1_show_task_capsule')))
                      .fontSize(15.5)
                      .fontColor(RokColor.textPrimary)
                    Text(RBL($r('app.string.b1_show_task_capsule_desc')))
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Toggle({ type: ToggleType.Switch, isOn: this.capsuleEnabled })
                    .selectedColor(RokColor.purpleSwitch)
                    .onChange((isOn: boolean) => {
                      RokHarmonyEffects.hapticTap();
                      void this.toggleCapsuleSetting(isOn);
                    })
                }
                .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())

              // Global Parameters Card
              Column({ space: 14 }) {
                Column({ space: 6 }) {
                  Text(RBL($r('app.string.b1_proactive_default_mode')))
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textSecondary)
                  RokSegmentControl({
                    items: this.globalModeSegments(),
                    selectedId: this.globalMode,
                    onChange: (id: string) => {
                      RokHarmonyEffects.hapticTap();
                      this.globalMode = id;
                    }
                  })
                    .width('100%')
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')

                Column({ space: 8 }) {
                  Text(RBL($r('app.string.b1_proactive_quiet_range')))
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textSecondary)
                  Row({ space: 8 }) {
                    Button(this.globalQuietStart)
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.activeTimeTarget === 'globalStart' ? RokColor.accentText : RokColor.textPrimary)
                      .backgroundColor(this.activeTimeTarget === 'globalStart' ? RokColor.accent : RokColor.inputBg)
                      .borderRadius(12)
                      .enabled(this.globalQuietEnabled)
                      .opacity(this.globalQuietEnabled ? 1.0 : 0.45)
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        this.toggleTimePicker('globalStart', this.globalQuietStart, 22, 30);
                      })

                    Text('—')
                      .fontSize(14)
                      .fontColor(RokColor.textTertiary)

                    Button(this.globalQuietEnd)
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.activeTimeTarget === 'globalEnd' ? RokColor.accentText : RokColor.textPrimary)
                      .backgroundColor(this.activeTimeTarget === 'globalEnd' ? RokColor.accent : RokColor.inputBg)
                      .borderRadius(12)
                      .enabled(this.globalQuietEnabled)
                      .opacity(this.globalQuietEnabled ? 1.0 : 0.45)
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        this.toggleTimePicker('globalEnd', this.globalQuietEnd, 8, 0);
                      })
                  }
                  .width('100%')

                  if (this.globalQuietEnabled && (this.activeTimeTarget === 'globalStart' || this.activeTimeTarget === 'globalEnd')) {
                    TimePicker({ selected: this.pickerSelectedDate })
                      .useMilitaryTime(true)
                      .loop(true)
                      .disappearTextStyle({ color: RokColor.textTertiary, font: { size: 14, weight: FontWeight.Regular } })
                      .textStyle({ color: RokColor.textSecondary, font: { size: 17, weight: FontWeight.Medium } })
                      .selectedTextStyle({ color: RokColor.blueAccent, font: { size: 21, weight: FontWeight.Bold } })
                      .height(140)
                      .width('100%')
                      .transition(RokHarmonyEffects.expandRevealTransition())
                      .onChange((res: TimePickerResult) => {
                        this.applyTimePickerChange(res);
                      })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')

                Column({ space: 4 }) {
                  Row() {
                    Text(RBL($r('app.string.b1_proactive_max_daily')))
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textSecondary)
                      .layoutWeight(1)
                    Text(String(Math.round(this.globalMaxDaily)))
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.blueAccent)
                      .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
                  }
                  .width('100%')

                  Slider({
                    value: this.globalMaxDaily,
                    min: 1,
                    max: 20,
                    step: 1,
                    style: SliderStyle.OutSet
                  })
                    .width('100%')
                    .selectedColor(RokColor.blueAccent)
                    .trackColor(RokColor.inputBg)
                    .onChange((val: number, mode: SliderChangeMode) => {
                      this.globalMaxDaily = Math.round(val);
                      if (mode === SliderChangeMode.End) {
                        RokHarmonyEffects.hapticTap();
                      }
                    })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')

                // Collapsible Advanced Cadence & Backoff Controls (matches Web defaults fields)
                Column({ space: 10 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(12)
                      .fontColor([RokColor.textSecondary])
                      .rotate({ angle: this.showAdvancedCadence ? 90 : 0 })
                      .animation({ curve: curves.springMotion(0.24, 0.88) })

                    Text(RBL($r('app.string.b1_proactive_advanced_cadence')))
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(RokColor.textSecondary)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ top: 4, bottom: 4 })
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    RokHarmonyEffects.hapticTap();
                    this.showAdvancedCadence = !this.showAdvancedCadence;
                  })

                  if (this.showAdvancedCadence) {
                    Column({ space: 10 }) {
                      Column({ space: 2 }) {
                        Text(RBL($r('app.string.b1_proactive_min_interval_fmt'), String(Math.round(this.globalMinInterval))))
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                        Slider({
                          value: this.globalMinInterval,
                          min: 5,
                          max: 360,
                          step: 5,
                          style: SliderStyle.OutSet
                        })
                          .width('100%')
                          .selectedColor(RokColor.blueAccent)
                          .trackColor(RokColor.inputBg)
                          .onChange((val: number, mode: SliderChangeMode) => {
                            this.globalMinInterval = Math.round(val);
                            if (mode === SliderChangeMode.End) {
                              RokHarmonyEffects.hapticTap();
                            }
                          })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .width('100%')

                      Column({ space: 2 }) {
                        Text(RBL($r('app.string.b1_proactive_checkin_interval_fmt'), String(Math.round(this.globalCheckInInterval))))
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                        Slider({
                          value: this.globalCheckInInterval,
                          min: 15,
                          max: 720,
                          step: 15,
                          style: SliderStyle.OutSet
                        })
                          .width('100%')
                          .selectedColor(RokColor.blueAccent)
                          .trackColor(RokColor.inputBg)
                          .onChange((val: number, mode: SliderChangeMode) => {
                            this.globalCheckInInterval = Math.round(val);
                            if (mode === SliderChangeMode.End) {
                              RokHarmonyEffects.hapticTap();
                            }
                          })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .width('100%')

                      Column({ space: 2 }) {
                        Text(RBL($r('app.string.b1_proactive_milestone_interval_fmt'), String(Math.round(this.globalMilestoneMinutes))))
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                        Slider({
                          value: this.globalMilestoneMinutes,
                          min: 1,
                          max: 60,
                          step: 1,
                          style: SliderStyle.OutSet
                        })
                          .width('100%')
                          .selectedColor(RokColor.blueAccent)
                          .trackColor(RokColor.inputBg)
                          .onChange((val: number, mode: SliderChangeMode) => {
                            this.globalMilestoneMinutes = Math.round(val);
                            if (mode === SliderChangeMode.End) {
                              RokHarmonyEffects.hapticTap();
                            }
                          })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .width('100%')

                      Column({ space: 2 }) {
                        Text(RBL($r('app.string.b1_proactive_backoff_fmt'), String(Math.round(this.globalBackoffAfter))))
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                        Slider({
                          value: this.globalBackoffAfter,
                          min: 1,
                          max: 10,
                          step: 1,
                          style: SliderStyle.OutSet
                        })
                          .width('100%')
                          .selectedColor(RokColor.blueAccent)
                          .trackColor(RokColor.inputBg)
                          .onChange((val: number, mode: SliderChangeMode) => {
                            this.globalBackoffAfter = Math.round(val);
                            if (mode === SliderChangeMode.End) {
                              RokHarmonyEffects.hapticTap();
                            }
                          })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .width('100%')
                    }
                    .width('100%')
                    .padding({ left: 10, right: 10, top: 8, bottom: 4 })
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(14)
                    .transition(RokHarmonyEffects.expandRevealTransition())
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)

                Button(this.saving ? RBL($r('app.string.saving')) : RBL($r('app.string.b1_proactive_save_global')), { type: ButtonType.Capsule, stateEffect: true })
                  .width('100%')
                  .height(44)
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.accentText)
                  .backgroundColor(RokColor.accent)
                  .enabled(!this.saving)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    RokHarmonyEffects.hapticTap();
                    void this.handleSaveGlobal();
                  })

                if (this.store.canConfigureModels()) {
                  Button(RBL($r('app.string.b1_proactive_model_route_link')), { type: ButtonType.Capsule, stateEffect: true })
                    .width('100%')
                    .height(40)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.blueAccent)
                    .backgroundColor(RokColor.blueTint)
                    .clickEffect(RokHarmonyEffects.tactileLight())
                    .onClick(() => {
                      RokHarmonyEffects.hapticTap();
                      this.onNavigateSheet('models');
                    })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(16)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .transition(RokHarmonyEffects.inlineCardTransition())

              // Per-Bot List Card (uses shared RokBotListRow with real RokAvatar!)
              if (this.bundle.bots.length > 0) {
                Column({ space: 8 }) {
                  SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b1_proactive_per_bot_heading')) }) })

                  Column() {
                    Repeat<ProactiveBotConfigItem>(this.bundle.bots)
                      .each((ri: RepeatItem<ProactiveBotConfigItem>) => {
                        RokBotListRow({
                          agentId: ri.item.agentId,
                          name: ri.item.name,
                          subtitle: this.botRowSubtitle(ri.item),
                          badgeText: this.isZhLocale ? ri.item.persona.labelZh : ri.item.persona.labelEn,
                          badgeTone: (ri.item.inQuietHours || ri.item.backedOff) ? 'warning' : 'info',
                          avatarSize: 40,
                          showChevron: true,
                          showDivider: ri.index < this.bundle.bots.length - 1,
                          onTap: () => {
                            this.switchTargetBot(ri.item.agentId);
                          }
                        })
                      })
                      .key((b: ProactiveBotConfigItem) =>
                        b.agentId + '_' + b.mode + '_' + String(b.dailySentCount) + '_' +
                        (b.inQuietHours ? 'q' : '') + (b.backedOff ? 'b' : '')
                      )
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

            // Recent History Card (left-aligned heading + compact bot avatars + markdown-stripped preview)
            Column({ space: 10 }) {
              SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b1_proactive_history_heading')) }) })

              if (this.historyItems.length === 0) {
                Text(RBL($r('app.string.b1_proactive_history_empty')))
                  .fontSize(13)
                  .fontColor(RokColor.textSecondary)
                  .textAlign(TextAlign.Start)
                  .padding({ top: 4, bottom: 4 })
              } else {
                Repeat<ProactiveHistoryItem>(this.historyItems)
                  .each((ri: RepeatItem<ProactiveHistoryItem>) => {
                    Column({ space: 6 }) {
                      Row({ space: 8 }) {
                        RokBotAvatar({
                          agentId: ri.item.agentId,
                          fallbackName: ri.item.botName.length > 0 ? ri.item.botName : ri.item.agentId,
                          avatarSize: 24,
                          animate: false,
                          hideStatusBadge: true
                        })

                        Text(ri.item.botName.length > 0 ? ri.item.botName : ri.item.agentId)
                          .fontSize(13.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)

                        if (ri.item.manualTest) {
                          RokStatusBadge({
                            text: RBL($r('app.string.b1_proactive_manual_test')),
                            tone: 'info',
                            compact: true
                          })
                        }

                        RokStatusBadge({
                          text: decisionDisplayLabel(ri.item.decision),
                          tone: decisionBadgeTone(ri.item.decision),
                          compact: true
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      if (ri.item.preview.length > 0) {
                        Text(stripInlineMarkdown(ri.item.preview))
                          .fontSize(12.5)
                          .fontColor(RokColor.textSecondary)
                          .textAlign(TextAlign.Start)
                          .lineHeight(18)
                          .maxLines(3)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }

                      if (ri.item.atMs > 0) {
                        Text(formatShortTime(ri.item.atMs))
                          .fontSize(11)
                          .fontColor(RokColor.textTertiary)
                          .textAlign(TextAlign.Start)
                      }
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(13)
                  })
                  .key((item: ProactiveHistoryItem, idx: number) =>
                    String(idx) + '_' + String(item.atMs) + '_' + item.agentId + '_' + item.decision
                  )
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({
            left: 16,
            right: 16,
            bottom: Math.max(28, this.ui.avoidBottomVp + 16)
          })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
      }
      .onRefreshing(() => {
        void this.reloadData();
      })
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet(this.choiceOpen, this.buildChoiceSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      title: { title: this.choiceSheetTitle() },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgElevated,
      onDisappear: () => {
        this.choiceOpen = false;
      }
    })
  }
}
