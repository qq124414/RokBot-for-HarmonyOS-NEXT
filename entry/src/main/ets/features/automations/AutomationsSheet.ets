import { pasteboard } from '@kit.BasicServicesKit';
import { i18n } from '@kit.LocalizationKit';
import { curves } from '@kit.ArkUI';
import {
  AgentAutomationDraft,
  AgentAutomationItem,
  AutomationWebhookCredential
} from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import {
  buildCronFromPreset,
  countActiveAutomations,
  estimateNextCronRunMs,
  formatScheduleHumanText,
  INTERVAL_PRESETS,
  IntervalPresetItem,
  isValidFiveFieldCron,
  parseScheduleToEditorPreset,
  WEEKDAY_CHIPS,
  WeekdayChipItem
} from './AutomationScheduleHelper';

@Builder
export function AutomationsRouteBuilder(): void {
  RokRouteDestination({ routeName: 'automations' }) {
    AutomationsRouteView()
  }
}

@ComponentV2
struct AutomationsRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    AutomationsSheet({
      agentId: this.store.activeAgentId,
      agentName: this.store.activeAgentSnapshot !== null ? this.store.activeAgentSnapshot.name : '',
      onChanged: (_active: number, _total: number) => {
        this.store.bumpBotMeta();
      },
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct AutomationsSheet {
  @Param agentId: string = '';
  @Param agentName: string = '';
  @Event onClose: () => void = () => {};
  @Event onChanged: (activeCount: number, totalCount: number) => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local automations: Array<AgentAutomationItem> = [];
  @Local loading: boolean = true;
  @Local refreshing: boolean = false;
  @Local loadError: string = '';

  @Local togglingId: string = '';
  @Local runningId: string = '';
  @Local deletingId: string = '';

  @Local expandedWebhookId: string = '';
  @Local webhookLoadingId: string = '';
  @Local webhookUrl: string = '';
  @Local webhookKey: string = '';
  @Local webhookKeyVisible: boolean = false;
  @Local webhookError: string = '';

  @Local editorOpen: boolean = false;
  @Local editingAutomationId: string = '';
  @Local draftName: string = '';
  @Local draftPrompt: string = '';
  @Local draftEnabled: boolean = true;
  @Local draftMode: string = 'daily'; // 'daily' | 'weekly' | 'interval' | 'cron' | 'webhook'
  @Local draftHour: number = 9;
  @Local draftMinute: number = 0;
  @Local draftWeekdays: Array<number> = [1, 2, 3, 4, 5];
  @Local draftIntervalCode: string = '1h';
  @Local draftRawCron: string = '0 9 * * *';
  @Local draftTimeZone: string = '';
  @Local pickerSelectedDate: Date = new Date(2026, 0, 1, 9, 0, 0);
  @Local savingDraft: boolean = false;
  @Local editorError: string = '';

  private readonly store: RokAppStore = RokAppStore.getInstance();

  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get isZh(): boolean {
    const lang = this.ui.appLanguage;
    if (lang === 'zh') {
      return true;
    }
    if (lang === 'en') {
      return false;
    }
    return this.ui.systemLanguage.toLowerCase().startsWith('zh');
  }


  aboutToAppear(): void {
    this.draftTimeZone = this.resolveDeviceTimeZone();
    void this.reloadAutomations(false);
  }

  @Monitor('agentId')
  onAgentIdChanged(): void {
    this.expandedWebhookId = '';
    void this.reloadAutomations(false);
  }

  private resolveDeviceTimeZone(): string {
    try {
      const tz = i18n.getTimeZone().getID();
      if (tz && tz.trim().length > 0) {
        return tz.trim();
      }
    } catch {}
    return 'Asia/Shanghai';
  }

  @Computed
  get activeCount(): number {
    return countActiveAutomations(this.automations);
  }

  @Computed
  get modeSegments(): Array<RokSegmentItem> {
    const items: Array<RokSegmentItem> = [
      { id: 'daily', label: RBL($r('app.string.daily')) },
      { id: 'weekly', label: RBL($r('app.string.weekly')) },
      { id: 'interval', label: RBL($r('app.string.interval')) },
      { id: 'cron', label: 'Cron' },
      { id: 'webhook', label: 'Webhook' }
    ];
    return items;
  }

  private notifyCounts(list: Array<AgentAutomationItem>): void {
    this.onChanged(countActiveAutomations(list), list.length);
  }

  private async reloadAutomations(fromPull: boolean): Promise<void> {
    if (this.agentId.length === 0) {
      this.automations = [];
      this.loading = false;
      this.refreshing = false;
      return;
    }
    if (fromPull) {
      this.refreshing = true;
    } else if (this.automations.length === 0) {
      this.loading = true;
    }
    this.loadError = '';
    try {
      const list = await this.store.requireCore().listAgentAutomations(this.agentId);
      this.automations = list;
      this.notifyCounts(list);
    } catch (err) {
      const msg = (err as Error).message || '';
      this.loadError = msg.length > 0 ? msg : RBL($r('app.string.failed_to_load_routines'));
    }
    this.loading = false;
    this.refreshing = false;
  }

  private cloneWithEnabled(src: AgentAutomationItem, nextEnabled: boolean): AgentAutomationItem {
    const copy: AgentAutomationItem = {
      id: src.id,
      name: src.name,
      prompt: src.prompt,
      isEnabled: nextEnabled,
      triggerType: src.triggerType,
      schedule: src.schedule,
      timeZone: src.timeZone,
      createdAtMs: src.createdAtMs,
      updatedAtMs: src.updatedAtMs,
      lastRunAtMs: src.lastRunAtMs,
      nextRunAtMs: src.nextRunAtMs,
      lastRunStatus: src.lastRunStatus,
      runCount: src.runCount,
      runs: src.runs
    };
    return copy;
  }

  private async handleToggleEnabled(item: AgentAutomationItem, nextVal: boolean): Promise<void> {
    if (this.agentId.length === 0 || this.togglingId === item.id || item.isEnabled === nextVal) {
      return;
    }
    RokHarmonyEffects.hapticTap();
    this.togglingId = item.id;
    const previous = this.automations;
    const optimistic: Array<AgentAutomationItem> = [];
    for (let i = 0; i < previous.length; i++) {
      optimistic.push(previous[i].id === item.id ? this.cloneWithEnabled(previous[i], nextVal) : previous[i]);
    }
    this.automations = optimistic;
    this.notifyCounts(optimistic);
    try {
      const updated = await this.store.requireCore().setAgentAutomationEnabled(this.agentId, item.id, nextVal);
      if (updated.length > 0) {
        this.automations = updated;
        this.notifyCounts(updated);
      }
    } catch (err) {
      this.automations = previous;
      this.notifyCounts(previous);
      RokHarmonyEffects.hapticWarning();
      const msg = (err as Error).message || RBL($r('app.string.failed_to_toggle_routine'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    }
    this.togglingId = '';
  }

  private async handleRunNow(item: AgentAutomationItem): Promise<void> {
    if (this.agentId.length === 0 || this.runningId.length > 0) {
      return;
    }
    RokHarmonyEffects.hapticTap();
    this.runningId = item.id;
    try {
      const ok = await this.store.requireCore().runAgentAutomationNow(this.agentId, item.id);
      if (ok) {
        RokHarmonyEffects.hapticSuccess();
        RokHarmonyEffects.showSnackBar(
          this.getUIContext(),
          RBL($r('app.string.started_x'), item.name),
          false
        );
        void this.reloadAutomations(false);
      } else {
        RokHarmonyEffects.hapticWarning();
        RokHarmonyEffects.showSnackBar(
          this.getUIContext(),
          RBL($r('app.string.routine_could_not_be_started_right_now')),
          true
        );
      }
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
      const msg = (err as Error).message || RBL($r('app.string.failed_to_run_routine_2'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    }
    this.runningId = '';
  }

  private promptDeleteAutomation(item: AgentAutomationItem): void {
    RokHarmonyEffects.hapticTap();
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.delete_routine')),
      message: RBL($r('app.string.delete_x_it_will_no_longer_run_automatically'), item.name),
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
          void this.confirmDeleteAutomation(item);
        }
      }
    });
  }

  private async confirmDeleteAutomation(item: AgentAutomationItem): Promise<void> {
    if (this.agentId.length === 0 || this.deletingId.length > 0) {
      return;
    }
    this.deletingId = item.id;
    const prev = this.automations;
    const remaining: Array<AgentAutomationItem> = [];
    for (let i = 0; i < prev.length; i++) {
      if (prev[i].id !== item.id) {
        remaining.push(prev[i]);
      }
    }
    this.automations = remaining;
    this.notifyCounts(remaining);
    if (this.expandedWebhookId === item.id) {
      this.expandedWebhookId = '';
    }
    try {
      const updated = await this.store.requireCore().deleteAgentAutomation(this.agentId, item.id);
      this.automations = updated;
      this.notifyCounts(updated);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.routine_deleted')), false);
    } catch (err) {
      this.automations = prev;
      this.notifyCounts(prev);
      RokHarmonyEffects.hapticWarning();
      const msg = (err as Error).message || RBL($r('app.string.failed_to_delete_routine'));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg, true);
    }
    this.deletingId = '';
  }

  private async toggleWebhookInspector(item: AgentAutomationItem): Promise<void> {
    RokHarmonyEffects.hapticTap();
    if (this.expandedWebhookId === item.id) {
      this.expandedWebhookId = '';
      return;
    }
    this.expandedWebhookId = item.id;
    this.webhookUrl = '';
    this.webhookKey = '';
    this.webhookKeyVisible = false;
    this.webhookError = '';
    this.webhookLoadingId = item.id;
    try {
      const cred: AutomationWebhookCredential = await this.store.requireCore().getAutomationWebhookCredential(this.agentId, item.id);
      if (this.expandedWebhookId === item.id) {
        this.webhookUrl = cred.url;
        this.webhookKey = cred.key;
      }
    } catch (err) {
      if (this.expandedWebhookId === item.id) {
        this.webhookError = (err as Error).message || RBL($r('app.string.could_not_load_webhook_credential'));
      }
    }
    if (this.webhookLoadingId === item.id) {
      this.webhookLoadingId = '';
    }
  }

  private copyToClipboard(value: string, toastText: string): void {
    if (value.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, value);
      void pasteboard.getSystemPasteboard().setData(data);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), toastText, false);
    } catch {}
  }

  private openCreateEditor(): void {
    RokHarmonyEffects.hapticTap();
    this.editingAutomationId = '';
    this.draftName = '';
    this.draftPrompt = '';
    this.draftEnabled = true;
    this.draftMode = 'daily';
    this.draftHour = 9;
    this.draftMinute = 0;
    this.draftWeekdays = [1, 2, 3, 4, 5];
    this.draftIntervalCode = '1h';
    this.draftRawCron = '0 9 * * *';
    this.draftTimeZone = this.resolveDeviceTimeZone();
    this.pickerSelectedDate = new Date(2026, 0, 1, 9, 0, 0);
    this.editorError = '';
    this.editorOpen = true;
  }

  private openEditEditor(item: AgentAutomationItem): void {
    RokHarmonyEffects.hapticTap();
    this.editingAutomationId = item.id;
    this.draftName = item.name;
    this.draftPrompt = item.prompt;
    this.draftEnabled = item.isEnabled;
    const preset = parseScheduleToEditorPreset(item.triggerType, item.schedule);
    this.draftMode = preset.mode;
    this.draftHour = preset.hour;
    this.draftMinute = preset.minute;
    this.draftWeekdays = preset.weekdays;
    this.draftIntervalCode = preset.intervalCode;
    this.draftRawCron = preset.rawCron;
    this.draftTimeZone = item.timeZone.length > 0 ? item.timeZone : this.resolveDeviceTimeZone();
    this.pickerSelectedDate = new Date(2026, 0, 1, preset.hour, preset.minute, 0);
    this.editorError = '';
    this.editorOpen = true;
  }

  private currentDraftCron(): string {
    return buildCronFromPreset(
      this.draftMode,
      this.draftHour,
      this.draftMinute,
      this.draftWeekdays,
      this.draftIntervalCode,
      this.draftRawCron
    );
  }

  private toggleDraftWeekday(day: number): void {
    RokHarmonyEffects.hapticTap();
    const exists = this.draftWeekdays.includes(day);
    if (exists && this.draftWeekdays.length <= 1) {
      return;
    }
    const next: Array<number> = [];
    for (let i = 0; i < this.draftWeekdays.length; i++) {
      if (this.draftWeekdays[i] !== day) {
        next.push(this.draftWeekdays[i]);
      }
    }
    if (!exists) {
      next.push(day);
    }
    this.draftWeekdays = next;
  }

  private async submitEditorDraft(): Promise<void> {
    if (this.savingDraft || this.agentId.length === 0) {
      return;
    }
    const name = this.draftName.trim();
    const prompt = this.draftPrompt.trim();
    if (name.length === 0) {
      this.editorError = RBL($r('app.string.enter_a_routine_name'));
      return;
    }
    if (prompt.length === 0) {
      this.editorError = RBL($r('app.string.enter_the_task_prompt'));
      return;
    }
    const triggerType = this.draftMode === 'webhook' ? 'webhook' : 'cron';
    const cron = triggerType === 'cron' ? this.currentDraftCron() : '';
    if (triggerType === 'cron' && !isValidFiveFieldCron(cron)) {
      this.editorError = RBL($r('app.string.invalid_5_field_cron_expression_min_hour_day'));
      return;
    }

    this.savingDraft = true;
    this.editorError = '';
    const payload: AgentAutomationDraft = {
      name: name,
      prompt: prompt,
      triggerType: triggerType,
      schedule: cron,
      timeZone: triggerType === 'cron' ? this.draftTimeZone : '',
      isEnabled: this.draftEnabled
    };
    try {
      let updated: Array<AgentAutomationItem>;
      if (this.editingAutomationId.length > 0) {
        updated = await this.store.requireCore().updateAgentAutomation(this.agentId, this.editingAutomationId, payload);
      } else {
        updated = await this.store.requireCore().createAgentAutomation(this.agentId, payload);
      }
      this.automations = updated;
      this.notifyCounts(updated);
      this.editorOpen = false;
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        this.editingAutomationId.length > 0
          ? RBL($r('app.string.routine_updated_2'))
          : RBL($r('app.string.routine_created')),
        false
      );
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
      const msg = (err as Error).message || RBL($r('app.string.could_not_save_routine'));
      this.editorError = msg;
    }
    this.savingDraft = false;
  }

  private nextRunLabel(item: AgentAutomationItem): string {
    if (!item.isEnabled) {
      return RBL($r('app.string.paused'));
    }
    if (item.triggerType === 'webhook') {
      return RBL($r('app.string.awaiting_webhook_post'));
    }
    const nextMs = item.nextRunAtMs > Date.now()
      ? item.nextRunAtMs
      : estimateNextCronRunMs(item.schedule, Date.now());
    if (nextMs > 0) {
      return RBL($r('app.string.next')) + formatShortTime(nextMs);
    }
    return '';
  }

  private lastRunStatusLabel(status: string): string {
    const s = status.toLowerCase();
    if (s === 'ok' || s === 'completed') {
      return RBL($r('app.string.succeeded'));
    }
    if (s === 'running' || s === 'claimed') {
      return RBL($r('app.string.running_3'));
    }
    if (s === 'error' || s === 'failed') {
      return RBL($r('app.string.failed_2'));
    }
    if (s === 'interrupted') {
      return RBL($r('app.string.interrupted'));
    }
    return '';
  }

  @Builder
  private buildSwipeMenu(item: AgentAutomationItem) {
    Row({ space: 8 }) {
      Row() {
        RokIcon({ name: 'play', iconSize: 18, color: '#FFFFFF' })
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.blueAccent)
      .borderRadius(22)
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => {
        void this.handleRunNow(item);
      })

      Row() {
        RokIcon({ name: 'trash', iconSize: 18, color: '#FFFFFF' })
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.danger)
      .borderRadius(22)
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => {
        this.promptDeleteAutomation(item);
      })
    }
    .padding({ left: 10, right: 4 })
    .height('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private buildAutomationCard(item: AgentAutomationItem) {
    Column({ space: 10 }) {
      // Top Header Row: Icon + Name + Schedule Badge + Native Switch
      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(38)
            .height(38)
            .borderRadius(12)
            .backgroundColor(item.isEnabled ? RokColor.accentSoft : RokColor.inputBg)
          if (this.runningId === item.id) {
            SymbolGlyph($r('sys.symbol.bolt'))
              .fontSize(19)
              .fontColor([RokColor.blueAccent])
              .symbolEffect(new PulseSymbolEffect(), true)
          } else if (item.triggerType === 'webhook') {
            RokIcon({
              name: 'link',
              iconSize: 18,
              color: item.isEnabled ? RokColor.blueAccent : RokColor.textTertiary
            })
          } else {
            SymbolGlyph($r('sys.symbol.clock'))
              .fontSize(19)
              .fontColor([item.isEnabled ? RokColor.blueAccent : RokColor.textTertiary])
          }
        }
        .width(38)
        .height(38)

        Column({ space: 3 }) {
          Text(item.name.length > 0 ? item.name : RBL($r('app.string.untitled_routine')))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Row({ space: 6 }) {
            Text(formatScheduleHumanText(item.triggerType, item.schedule, this.isZh))
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(item.isEnabled ? RokColor.blueAccent : RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (item.triggerType === 'cron' && item.timeZone.length > 0) {
              Text('· ' + item.timeZone)
                .fontSize(11.5)
                .fontColor(RokColor.textTertiary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: item.isEnabled })
          .selectedColor(RokColor.purpleSwitch)
          .enabled(this.togglingId !== item.id)
          .onChange((isOn: boolean) => {
            void this.handleToggleEnabled(item, isOn);
          })
      }
      .width('100%')

      // Prompt Preview Box
      if (item.prompt.length > 0) {
        Text(item.prompt)
          .fontSize(13.5)
          .lineHeight(20)
          .fontColor(RokColor.textSecondary)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .backgroundColor(RokColor.inputBg)
          .borderRadius(12)
          .onClick(() => {
            this.openEditEditor(item);
          })
      }

      // Telemetry Status Strip (Next Run / Last Run / Total Executions)
      Row({ space: 8 }) {
        Text(this.nextRunLabel(item))
          .fontSize(12)
          .fontColor(item.isEnabled ? RokColor.textSecondary : RokColor.textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.lastRunStatusLabel(item.lastRunStatus).length > 0) {
          Text(this.lastRunStatusLabel(item.lastRunStatus))
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(
              item.lastRunStatus === 'error' || item.lastRunStatus === 'failed'
                ? RokColor.danger
                : (item.lastRunStatus === 'ok' || item.lastRunStatus === 'completed'
                  ? RokColor.success
                  : RokColor.textSecondary)
            )
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(
              item.lastRunStatus === 'error' || item.lastRunStatus === 'failed'
                ? RokColor.dangerSoft
                : (item.lastRunStatus === 'ok' || item.lastRunStatus === 'completed'
                  ? RokColor.successSoft
                  : RokColor.inputBg)
            )
            .borderRadius(8)
        }

        if (item.lastRunAtMs > 0) {
          Text(formatShortTime(item.lastRunAtMs))
            .fontSize(11.5)
            .fontColor(RokColor.textTertiary)
        } else if (item.runCount > 0) {
          Text(String(item.runCount) + RBL($r('app.string.runs')))
            .fontSize(11.5)
            .fontColor(RokColor.textTertiary)
            .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
        }
      }
      .width('100%')

      // Expandable Webhook Credential Drawer
      if (item.triggerType === 'webhook' && this.expandedWebhookId === item.id) {
        Column({ space: 8 }) {
          if (this.webhookLoadingId === item.id) {
            Row({ space: 8 }) {
              LoadingProgress().width(16).height(16).color(RokColor.blueAccent)
              Text(RBL($r('app.string.loading_webhook_url_and_token')))
                .fontSize(12.5)
                .fontColor(RokColor.textSecondary)
            }
          } else if (this.webhookError.length > 0) {
            Text(this.webhookError)
              .fontSize(12.5)
              .fontColor(RokColor.danger)
          } else {
            Column({ space: 4 }) {
              Text('POST URL')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textTertiary)
              Row({ space: 8 }) {
                Text(this.webhookUrl)
                  .fontSize(12)
                  .fontFamily('monospace')
                  .fontColor(RokColor.textPrimary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Button(RBL($r('app.string.copy_url')))
                  .height(28)
                  .fontSize(11.5)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(14)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    this.copyToClipboard(this.webhookUrl, RBL($r('app.string.webhook_url_copied')));
                  })
              }
              .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 4 }) {
              Text('Authorization Bearer')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textTertiary)
              Row({ space: 6 }) {
                Text(this.webhookKeyVisible ? this.webhookKey : '••••••••••••••••••••••••')
                  .fontSize(12)
                  .fontFamily('monospace')
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                Button(this.webhookKeyVisible ? RBL($r('app.string.hide')) : RBL($r('app.string.show')))
                  .height(28)
                  .fontSize(11.5)
                  .fontColor(RokColor.textSecondary)
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(14)
                  .onClick(() => {
                    this.webhookKeyVisible = !this.webhookKeyVisible;
                  })

                Button(RBL($r('app.string.copy_key')))
                  .height(28)
                  .fontSize(11.5)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(14)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    this.copyToClipboard(this.webhookKey, RBL($r('app.string.bearer_token_copied')));
                  })
              }
              .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Button(RBL($r('app.string.copy_curl_example')))
              .width('100%')
              .height(32)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.blueAccent)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(16)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                const curlCmd = 'curl -X POST "' + this.webhookUrl + '" -H "Authorization: Bearer ' +
                  this.webhookKey + '" -H "Content-Type: application/json" -d \'{"type":"ping"}\'';
                this.copyToClipboard(curlCmd, RBL($r('app.string.curl_command_copied')));
              })
          }
        }
        .width('100%')
        .padding(12)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(14)
        .border({ width: 0.6, color: RokColor.cardBorder })
        .transition(RokHarmonyEffects.expandRevealTransition())
      }

      // Card Action Buttons Row
      Row({ space: 8 }) {
        Button() {
          Row({ space: 5 }) {
            if (this.runningId === item.id) {
              LoadingProgress().width(13).height(13).color(RokColor.textPrimary)
            } else {
              RokIcon({ name: 'play', iconSize: 13, color: RokColor.textPrimary })
            }
            Text(this.runningId === item.id ? RBL($r('app.string.starting_2')) : RBL($r('app.string.run_now')))
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.textPrimary)
          }
          .padding({ left: 12, right: 12 })
        }
        .height(32)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(16)
        .enabled(this.runningId.length === 0)
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          void this.handleRunNow(item);
        })

        if (item.triggerType === 'webhook') {
          Button() {
            Row({ space: 4 }) {
              RokIcon({ name: 'link', iconSize: 13, color: RokColor.blueAccent })
              Text(this.expandedWebhookId === item.id ? RBL($r('app.string.hide_url')) : RBL($r('app.string.webhook_url')))
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.blueAccent)
            }
            .padding({ left: 10, right: 10 })
          }
          .height(32)
          .backgroundColor(RokColor.accentSoft)
          .borderRadius(16)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            void this.toggleWebhookInspector(item);
          })
        }

        Blank()

        Row() {
          RokIcon({ name: 'pencil', iconSize: 15, color: RokColor.textSecondary })
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(16)
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          this.openEditEditor(item);
        })

        Row() {
          RokIcon({ name: 'trash', iconSize: 15, color: RokColor.danger })
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.dangerSoft)
        .borderRadius(16)
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          this.promptDeleteAutomation(item);
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(RokColor.cardBg)
    .borderRadius(20)
    .border({ width: 0.6, color: RokColor.cardBorder })
    .transition(RokHarmonyEffects.inlineCardTransition())
  }

  @Builder
  private buildEditorSheet() {
    Column({ space: 14 }) {
      // Sheet Header
      Row({ space: 10 }) {
        Text(this.editingAutomationId.length > 0 ? RBL($r('app.string.edit_routine')) : RBL($r('app.string.new_routine')))
          .fontSize(19)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.textPrimary)
          .layoutWeight(1)

        Row() {
          RokIcon({ name: 'close', iconSize: 18, color: RokColor.textSecondary })
        }
        .width(34)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(17)
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          this.editorOpen = false;
        })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 14 })

      Scroll() {
        Column({ space: 14 }) {
          // Name Field
          Column({ space: 6 }) {
            Text(RBL($r('app.string.routine_name')))
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textSecondary)

            TextInput({
              placeholder: RBL($r('app.string.e_g_morning_briefing_daily_check_in')),
              text: this.draftName
            })
              .height(44)
              .fontSize(15)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(14)
              .border({ width: 0.6, color: RokColor.cardBorder })
              .onChange((val: string) => {
                this.draftName = val;
              })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // Trigger Mode Segmented Control (HarmonyOS CapsuleSegmentButtonV2)
          Column({ space: 8 }) {
            Text(RBL($r('app.string.trigger_schedule')))
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textSecondary)

            RokSegmentControl({
              items: this.modeSegments,
              selectedId: this.draftMode,
              onChange: (nextMode: string) => {
                RokHarmonyEffects.hapticTap();
                if (nextMode === 'cron' && this.draftMode !== 'webhook' && this.draftMode !== 'cron') {
                  this.draftRawCron = this.currentDraftCron();
                }
                this.draftMode = nextMode;
              }
            })
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // Native HarmonyOS Drum-Wheel TimePicker for Daily & Weekly Schedules
          if (this.draftMode === 'daily' || this.draftMode === 'weekly') {
            Column({ space: 10 }) {
              Row() {
                Text(RBL($r('app.string.execution_time_24h')))
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textSecondary)
                  .layoutWeight(1)

                Text(this.draftTimeZone)
                  .fontSize(11.5)
                  .fontColor(RokColor.textTertiary)
              }
              .width('100%')

              TimePicker({
                selected: this.pickerSelectedDate,
                format: TimePickerFormat.HOUR_MINUTE
              })
                .useMilitaryTime(true)
                .loop(true)
                .disappearTextStyle({ color: RokColor.textTertiary, font: { size: 14, weight: FontWeight.Regular } })
                .textStyle({ color: RokColor.textSecondary, font: { size: 17, weight: FontWeight.Medium } })
                .selectedTextStyle({ color: RokColor.blueAccent, font: { size: 21, weight: FontWeight.Bold } })
                .height(148)
                .width('100%')
                .onChange((res: TimePickerResult) => {
                  this.draftHour = res.hour;
                  this.draftMinute = res.minute;
                })

              if (this.draftMode === 'weekly') {
                Column({ space: 8 }) {
                  Row({ space: 8 }) {
                    Text(RBL($r('app.string.repeat_days')))
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(RokColor.textSecondary)
                      .layoutWeight(1)

                    Text(RBL($r('app.string.weekdays')))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(RokColor.blueAccent)
                      .onClick(() => {
                        RokHarmonyEffects.hapticTap();
                        this.draftWeekdays = [1, 2, 3, 4, 5];
                      })

                    Text(RBL($r('app.string.weekends')))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(RokColor.blueAccent)
                      .onClick(() => {
                        RokHarmonyEffects.hapticTap();
                        this.draftWeekdays = [6, 0];
                      })
                  }
                  .width('100%')

                  Row({ space: 6 }) {
                    Repeat<WeekdayChipItem>(WEEKDAY_CHIPS)
                      .each((dayItem: RepeatItem<WeekdayChipItem>) => {
                        Column() {
                          Text(this.isZh ? dayItem.item.zh : dayItem.item.en)
                            .fontSize(13)
                            .fontWeight(this.draftWeekdays.includes(dayItem.item.day) ? FontWeight.Bold : FontWeight.Medium)
                            .fontColor(
                              this.draftWeekdays.includes(dayItem.item.day)
                                ? RokColor.accentText
                                : RokColor.textPrimary
                            )
                        }
                        .layoutWeight(1)
                        .height(38)
                        .justifyContent(FlexAlign.Center)
                        .backgroundColor(
                          this.draftWeekdays.includes(dayItem.item.day)
                            ? RokColor.accent
                            : RokColor.inputBg
                        )
                        .borderRadius(12)
                        .animation({ curve: curves.springMotion(0.24, 0.88) })
                        .clickEffect(RokHarmonyEffects.tactileLight())
                        .onClick(() => {
                          this.toggleDraftWeekday(dayItem.item.day);
                        })
                      })
                      .key((chip: WeekdayChipItem) =>
                        String(chip.day) + '_' + (this.draftWeekdays.includes(chip.day) ? '1' : '0') + '_' + (this.isZh ? 'zh' : 'en')
                      )
                  }
                  .width('100%')
                }
                .width('100%')
                .transition(RokHarmonyEffects.expandRevealTransition())
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.6, color: RokColor.cardBorder })
            .transition(RokHarmonyEffects.inlineCardTransition())
          } else if (this.draftMode === 'interval') {
            Column({ space: 10 }) {
              Text(RBL($r('app.string.choose_interval')))
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textSecondary)

              Flex({ wrap: FlexWrap.Wrap }) {
                Repeat<IntervalPresetItem>(INTERVAL_PRESETS)
                  .each((presetItem: RepeatItem<IntervalPresetItem>) => {
                    Button(this.isZh ? presetItem.item.zh : presetItem.item.en)
                      .height(36)
                      .fontSize(13)
                      .fontWeight(this.draftIntervalCode === presetItem.item.code ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(
                        this.draftIntervalCode === presetItem.item.code
                          ? RokColor.accentText
                          : RokColor.textPrimary
                      )
                      .backgroundColor(
                        this.draftIntervalCode === presetItem.item.code
                          ? RokColor.accent
                          : RokColor.inputBg
                      )
                      .borderRadius(18)
                      .margin({ right: 8, bottom: 8 })
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        RokHarmonyEffects.hapticTap();
                        this.draftIntervalCode = presetItem.item.code;
                      })
                  })
                  .key((p: IntervalPresetItem) =>
                    p.code + '_' + (this.draftIntervalCode === p.code ? '1' : '0') + '_' + (this.isZh ? 'zh' : 'en')
                  )
              }
              .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(14)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.6, color: RokColor.cardBorder })
            .transition(RokHarmonyEffects.inlineCardTransition())
          } else if (this.draftMode === 'cron') {
            Column({ space: 8 }) {
              Row() {
                Text(RBL($r('app.string.n_5_field_cron_min_hour_day_month_weekday')))
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textSecondary)
                  .layoutWeight(1)
                Text(this.draftTimeZone)
                  .fontSize(11.5)
                  .fontColor(RokColor.textTertiary)
              }
              .width('100%')

              TextInput({
                placeholder: '0 9 * * 1-5',
                text: this.draftRawCron
              })
                .height(44)
                .fontSize(15)
                .fontFamily('monospace')
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(12)
                .onChange((val: string) => {
                  this.draftRawCron = val;
                })

              Text(
                isValidFiveFieldCron(this.draftRawCron)
                  ? (RBL($r('app.string.preview')) + formatScheduleHumanText('cron', this.draftRawCron, this.isZh))
                  : RBL($r('app.string.enter_a_valid_5_field_cron_e_g_30_8_1_5'))
              )
                .fontSize(12)
                .fontColor(isValidFiveFieldCron(this.draftRawCron) ? RokColor.blueAccent : RokColor.warning)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(14)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.6, color: RokColor.cardBorder })
            .transition(RokHarmonyEffects.inlineCardTransition())
          } else {
            Column({ space: 6 }) {
              Row({ space: 8 }) {
                RokIcon({ name: 'link', iconSize: 16, color: RokColor.blueAccent })
                Text(RBL($r('app.string.http_webhook_trigger')))
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
              }
              Text(RBL($r('app.string.after_saving_copy_the_dedicated_post_url_and')))
                .fontSize(12.5)
                .lineHeight(18.5)
                .fontColor(RokColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(14)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.6, color: RokColor.cardBorder })
            .transition(RokHarmonyEffects.inlineCardTransition())
          }

          // Task Prompt Field
          Column({ space: 6 }) {
            Text(RBL($r('app.string.task_prompt')))
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textSecondary)

            TextArea({
              placeholder: RBL($r('app.string.describe_what_this_bot_should_do_each_time_t')),
              text: this.draftPrompt
            })
              .constraintSize({ minHeight: 112, maxHeight: 200 })
              .fontSize(14.5)
              .lineHeight(21)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(14)
              .border({ width: 0.6, color: RokColor.cardBorder })
              .onChange((val: string) => {
                this.draftPrompt = val;
              })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // Enabled Switch
          Row({ space: 12 }) {
            RokIcon({ name: 'clock', iconSize: 18, color: RokColor.textSecondary })
            Text(RBL($r('app.string.enable_schedule_immediately')))
              .fontSize(14.5)
              .fontColor(RokColor.textPrimary)
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.draftEnabled })
              .selectedColor(RokColor.purpleSwitch)
              .onChange((val: boolean) => {
                this.draftEnabled = val;
              })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .backgroundColor(RokColor.cardBg)
          .borderRadius(16)
          .border({ width: 0.6, color: RokColor.cardBorder })

          if (this.editorError.length > 0) {
            Text(this.editorError)
              .fontSize(12.5)
              .fontColor(RokColor.danger)
              .width('100%')
          }

          Button(
            this.savingDraft
              ? RBL($r('app.string.saving'))
              : (this.editingAutomationId.length > 0 ? RBL($r('app.string.save_changes')) : RBL($r('app.string.create_routine')))
          )
            .width('100%')
            .height(46)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .borderRadius(23)
            .enabled(!this.savingDraft)
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .onClick(() => {
              void this.submitEditorDraft();
            })
        }
        .width('100%')
        .padding({
          left: 18,
          right: 18,
          bottom: Math.max(24, this.avoidBottomVp + 16)
        })
      }
      .layoutWeight(1)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgSecondary)
  }

  build() {
    Column({ space: 12 }) {
      // Immersive Glass Topbar
      Row({ space: 12 }) {
        Row() {
          RokIcon({ name: 'chevronLeft', iconSize: 21, color: RokColor.textPrimary, weight: FontWeight.Medium })
        }
        .width(42)
        .height(42)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.glassFloating)
        .backdropBlur(36)
        .borderRadius(21)
        .border({ width: 0.6, color: RokColor.glassBorder })
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => this.onClose())

        Column({ space: 2 }) {
          Text(RBL($r('app.string.routines')))
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .maxLines(1)

          if (this.automations.length > 0 || this.agentName.length > 0) {
            Text(
              (this.agentName.length > 0 ? this.agentName + ' · ' : '') +
              (this.automations.length > 0
                ? (String(this.activeCount) + RBL($r('app.string.active_2')) + String(this.automations.length))
                : RBL($r('app.string.scheduled_tasks_webhooks')))
            )
              .fontSize(12)
              .fontColor(RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button() {
          Row({ space: 4 }) {
            RokIcon({ name: 'plus', iconSize: 15, color: RokColor.accentText, weight: FontWeight.Bold })
            Text(RBL($r('app.string.new_2')))
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
          }
          .padding({ left: 14, right: 14 })
        }
        .height(38)
        .backgroundColor(RokColor.accent)
        .borderRadius(19)
        .clickEffect(RokHarmonyEffects.tactileFirm())
        .onClick(() => {
          this.openCreateEditor();
        })
      }
      .width('100%')
      .padding({
        left: 16,
        right: 16,
        top: Math.max(10, this.avoidTopVp + 6)
      })

      if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(32)
            .height(32)
            .color(RokColor.blueAccent)
          Text(RBL($r('app.string.loading_routines')))
            .fontSize(13)
            .fontColor(RokColor.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.loadError.length > 0 && this.automations.length === 0) {
        Column({ space: 12 }) {
          RokIcon({ name: 'alert', iconSize: 32, color: RokColor.warning })
          Text(this.loadError)
            .fontSize(13.5)
            .fontColor(RokColor.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ left: 32, right: 32 })
          Button(RBL($r('app.string.retry_2')))
            .height(36)
            .fontSize(13.5)
            .fontColor(RokColor.textPrimary)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.6, color: RokColor.cardBorder })
            .onClick(() => {
              void this.reloadAutomations(false);
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.automations.length === 0) {
        Column({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(64)
              .height(64)
              .borderRadius(22)
              .backgroundColor(RokColor.cardBg)
              .border({ width: 0.6, color: RokColor.cardBorder })
            SymbolGlyph($r('sys.symbol.clock'))
              .fontSize(30)
              .fontColor([RokColor.blueAccent])
          }
          Text(RBL($r('app.string.no_routines_yet')))
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
          Text(RBL($r('app.string.schedule_daily_weekly_interval_or_webhook_tr')))
            .fontSize(13.5)
            .lineHeight(20)
            .fontColor(RokColor.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ left: 36, right: 36 })

          Button(RBL($r('app.string.create_first_routine')))
            .height(42)
            .padding({ left: 22, right: 22 })
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .borderRadius(21)
            .margin({ top: 4 })
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .onClick(() => {
              this.openCreateEditor();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: this.refreshing }) {
          List({ space: 12 }) {
            Repeat<AgentAutomationItem>(this.automations)
              .each((ri: RepeatItem<AgentAutomationItem>) => {
                ListItem() {
                  this.buildAutomationCard(ri.item)
                }
                .swipeAction({
                  end: {
                    builder: () => {
                      this.buildSwipeMenu(ri.item);
                    }
                  }
                })
              })
              .key((autoItem: AgentAutomationItem) =>
                autoItem.id + '::' +
                (autoItem.isEnabled ? '1' : '0') + '::' +
                autoItem.name + '::' +
                autoItem.schedule + '::' +
                String(autoItem.updatedAtMs) + '::' +
                String(autoItem.lastRunAtMs) + '::' +
                autoItem.lastRunStatus + '::' +
                (this.runningId === autoItem.id ? 'run' : '') + '::' +
                (this.expandedWebhookId === autoItem.id
                  ? ('wh:' + this.webhookLoadingId + ':' + this.webhookUrl + ':' + (this.webhookKeyVisible ? '1' : '0') + ':' + this.webhookError)
                  : '') + '::' +
                this.ui.appLanguage
              )
              .virtualScroll({
                totalCount: this.automations.length,
                reusable: true,
                memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
              })
          }
          .width('100%')
          .height('100%')
          .padding({
            left: 16,
            right: 16,
            bottom: Math.max(24, this.avoidBottomVp + 16)
          })
          .edgeEffect(EdgeEffect.Spring)
          .scrollBar(BarState.Off)
        }
        .onRefreshing(() => {
          void this.reloadAutomations(true);
        })
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet(this.editorOpen, this.buildEditorSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: false,
      preferType: SheetType.BOTTOM,
      blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
      backgroundColor: Color.Transparent,
      onDisappear: () => {
        this.editorOpen = false;
      }
    })
  }
}
