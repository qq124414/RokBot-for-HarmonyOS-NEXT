import { pasteboard } from '@kit.BasicServicesKit';
import { curves, SelectionContainer } from '@kit.ArkUI';
import { humanizeTaskActivity, TranscriptEntry, TranscriptToolCall } from '@rokbot/core';
import { RokIcon } from '../../../components/common/RokIcon';
import { RokMarkdownView } from '../../../components/markdown/RokMarkdownView';
import { RokUiStateV2 } from '../../../state/RokUiStateV2';
import { RBL } from '../../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../../theme/RokHarmonyEffects';
import { RokColor } from '../../../theme/RokTheme';

export function resolveToolIconName(toolName: string, surface: string = ''): string {
  const low = (toolName + ' ' + surface).toLowerCase();
  if (low.includes('bash') || low.includes('shell') || low.includes('exec') || low.includes('command')) {
    return 'terminal';
  }
  if (low.includes('search') || low.includes('web') || low.includes('fetch') || low.includes('browser')) {
    return 'globe';
  }
  if (low.includes('file') || low.includes('read') || low.includes('write') || low.includes('edit')) {
    return 'folder';
  }
  if (low.includes('screen') || low.includes('computer') || low.includes('desktop')) {
    return 'monitor';
  }
  if (low.includes('cron') || low.includes('schedule') || low.includes('routine') || low.includes('automation')) {
    return 'clock';
  }
  return 'sparkles';
}

export function localizeCautionNote(raw: string): string {
  const key = raw.trim();
  if (key.length === 0) {
    return '';
  }
  switch (key) {
    case 'cant_undo':
      return RBL($r('app.string.this_can_t_be_undone'));
    case 'security_settings':
      return RBL($r('app.string.this_changes_sign_in_or_security_settings'));
    case 'shares_data':
      return RBL($r('app.string.this_shares_your_data_outside_this_chat'));
    case 'sends_or_spends':
      return RBL($r('app.string.this_sends_messages_or_spends_money_on_your'));
    default:
      return key;
  }
}

export function isApprovalToolCall(tool: TranscriptToolCall): boolean {
  if (tool.approvalId.length > 0 || (tool.approvalKind ?? '').length > 0) {
    return true;
  }
  const st = tool.status;
  return st === 'awaiting_approval' || st === 'approved' || st === 'always' || st === 'denied' || st === 'expired';
}

function approvalSurfaceIcon(tool: TranscriptToolCall): string {
  const surface = (tool.surface ?? '').toLowerCase();
  if (surface === 'host_shell' || surface === 'box_shell' || surface === 'shell') {
    return 'terminal';
  }
  if (surface === 'computer') {
    return 'monitor';
  }
  if (surface === 'mcp') {
    return 'layers';
  }
  if (surface === 'automationwrite' || surface === 'automation') {
    return 'clock';
  }
  return 'shield';
}

function approvalSurfaceLabel(tool: TranscriptToolCall): string {
  const surface = (tool.surface ?? '').toLowerCase();
  if (surface === 'host_shell' || surface === 'box_shell' || surface === 'shell') {
    return RBL($r('app.string.terminal'));
  }
  if (surface === 'computer') {
    return RBL($r('app.string.computer_2'));
  }
  if (surface === 'mcp') {
    return RBL($r('app.string.connector'));
  }
  if (surface === 'automationwrite' || surface === 'automation') {
    return RBL($r('app.string.routine'));
  }
  return RBL($r('app.string.auto_review'));
}

function approvalStatusLabel(tool: TranscriptToolCall): string {
  if (tool.status === 'running') {
    return RBL($r('app.string.running_3'));
  }
  if (tool.status === 'awaiting_approval') {
    return (tool.surface ?? '') === 'computer' ? RBL($r('app.string.desktop_auth')) : RBL($r('app.string.approval_2'));
  }
  if (tool.status === 'approved') {
    return RBL($r('app.string.allowed_once'));
  }
  if (tool.status === 'always') {
    return RBL($r('app.string.always_allowed'));
  }
  if (tool.status === 'denied') {
    return RBL($r('app.string.denied'));
  }
  if (tool.status === 'expired') {
    return RBL($r('app.string.expired'));
  }
  if (tool.status === 'failed') {
    return RBL($r('app.string.failed'));
  }
  return RBL($r('app.string.done'));
}

function approvalStatusColor(tool: TranscriptToolCall): ResourceColor {
  if (tool.status === 'awaiting_approval') {
    return RokColor.warning;
  }
  if (tool.status === 'approved' || tool.status === 'always') {
    return RokColor.success;
  }
  if (tool.status === 'denied' || tool.status === 'failed') {
    return RokColor.danger;
  }
  return RokColor.textSecondary;
}

function approvalStatusBg(tool: TranscriptToolCall): ResourceColor {
  if (tool.status === 'awaiting_approval') {
    return RokColor.warningSoft;
  }
  if (tool.status === 'approved' || tool.status === 'always') {
    return RokColor.successSoft;
  }
  if (tool.status === 'denied' || tool.status === 'failed') {
    return RokColor.dangerSoft;
  }
  return RokColor.inputBg;
}

function approvalSettledNote(tool: TranscriptToolCall): string {
  if (tool.status === 'always') {
    const rule = (tool.proposedRule ?? '').trim();
    return rule.length > 0
      ? (RBL($r('app.string.added_to_your_allow_rules')) + rule)
      : RBL($r('app.string.added_to_your_allow_rules_2'));
  }
  if (tool.status === 'denied') {
    return RBL($r('app.string.action_declined_bot_did_not_run_it'));
  }
  if (tool.status === 'expired') {
    return RBL($r('app.string.approval_expired_before_a_response_was_recei'));
  }
  return '';
}

function approvalDetailText(tool: TranscriptToolCall): string {
  const parts: Array<string> = [];
  const cmd = (tool.command ?? '').trim();
  const fullReq = (tool.fullRequest ?? '').trim();
  const target = (tool.cardTarget ?? '').trim();
  if (cmd.length > 0) {
    parts.push(cmd);
  }
  if (fullReq.length > 0 && fullReq !== cmd) {
    parts.push(fullReq);
  }
  if (target.length > 0 && target !== cmd && target !== fullReq) {
    parts.push(target);
  }
  return parts.join('\n\n');
}

@ComponentV2
export struct MessageActivityTrailCard {
  @Param entry: TranscriptEntry = {
    id: '', seq: 0, agentId: '', senderName: '', senderAgentId: '', role: 'tool',
    text: '', reasoningText: '', streaming: false, status: 'sent', replyToId: '',
    replyPreview: '', timestampMs: 0, attachments: [], toolCalls: [], canvases: [], automations: []
  };
  @Param maxBubbleWidthVp: number = 300;
  @Param maxInnerWidthVp: number = 272;
  @Event onOpenCanvas: (canvasId: string) => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local expanded: boolean = false;
  @Local expandedToolId: string = '';
  private lastEntryId: string = '';

  private isZhLocale(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  private displayToolLabel(tool: TranscriptToolCall): string {
    const raw = tool.summary.trim().length > 0 ? tool.summary.trim() : tool.name.trim();
    if (raw.length === 0) {
      return '';
    }
    return humanizeTaskActivity(raw, this.isZhLocale()) || raw;
  }

  aboutToAppear(): void {
    this.lastEntryId = this.entry.id;
  }

  @Monitor('entry')
  onEntryChanged(): void {
    if (this.entry.id !== this.lastEntryId) {
      this.lastEntryId = this.entry.id;
      this.expanded = false;
      this.expandedToolId = '';
    }
  }

  private anyToolRunning(): boolean {
    if (this.entry.streaming) {
      return true;
    }
    for (let i = 0; i < this.entry.toolCalls.length; i++) {
      if (this.entry.toolCalls[i].status === 'running') {
        return true;
      }
    }
    return false;
  }

  private activityTrailSummary(): string {
    const tcs = this.entry.toolCalls;
    if (tcs.length === 0) {
      return this.entry.streaming ? RBL($r('app.string.thinking')) : RBL($r('app.string.reasoning_complete'));
    }
    const latest = tcs[tcs.length - 1];
    const latestLabel = this.displayToolLabel(latest);
    if (this.anyToolRunning()) {
      return RBL($r('app.string.running_2')) + latestLabel;
    }
    if (tcs.length === 1) {
      return latestLabel;
    }
    return RBL($r('app.string.ran_x_steps'), String(tcs.length)) + latestLabel;
  }

  private toggleToolExpand(key: string): void {
    this.expandedToolId = this.expandedToolId === key ? '' : key;
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        if (this.anyToolRunning()) {
          LoadingProgress()
            .width(15)
            .height(15)
            .color(RokColor.blueAccent)
        } else {
          RokIcon({
            name: this.entry.toolCalls.length > 0
              ? resolveToolIconName(
                  this.entry.toolCalls[this.entry.toolCalls.length - 1].name,
                  this.entry.toolCalls[this.entry.toolCalls.length - 1].surface ?? ''
                )
              : 'sparkles',
            iconSize: 15,
            color: RokColor.textSecondary
          })
        }

        Text(this.activityTrailSummary())
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(RokColor.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([RokColor.textTertiary])
          .rotate({ angle: this.expanded ? 90 : 0 })
          .animation({ curve: curves.springMotion(0.25, 0.88) })
      }
      .width('100%')
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => {
        this.expanded = !this.expanded;
      })

      if (this.expanded) {
        Column({ space: 6 }) {
          if (this.entry.reasoningText.trim().length > 0) {
            RokMarkdownView({
              content: this.entry.reasoningText,
              textColor: RokColor.textSecondary,
              baseFontSize: 12.5,
              maxInnerWidthVp: Math.max(100, this.maxInnerWidthVp - 16),
              onOpenCanvas: (cid: string) => this.onOpenCanvas(cid)
            })
          }

          Repeat<TranscriptToolCall>(this.entry.toolCalls)
            .each((tcItem: RepeatItem<TranscriptToolCall>) => {
              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  RokIcon({
                    name: resolveToolIconName(tcItem.item.name, tcItem.item.surface ?? ''),
                    iconSize: 13,
                    color: tcItem.item.status === 'failed' ? RokColor.danger : RokColor.blueAccent
                  })
                  Text(this.displayToolLabel(tcItem.item))
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(
                    tcItem.item.status === 'running' ? RBL($r('app.string.running')) :
                    tcItem.item.status === 'failed' ? RBL($r('app.string.failed')) : RBL($r('app.string.done'))
                  )
                    .fontSize(11)
                    .fontColor(tcItem.item.status === 'failed' ? RokColor.danger : RokColor.textTertiary)
                }
                .width('100%')
                .onClick(() => this.toggleToolExpand(tcItem.item.id + '_' + String(tcItem.index)))

                if (this.expandedToolId === tcItem.item.id + '_' + String(tcItem.index) &&
                  (tcItem.item.inputJson.length > 0 || tcItem.item.outputText.length > 0)) {
                  Text((tcItem.item.inputJson + '\n' + tcItem.item.outputText).trim())
                    .fontSize(11.5)
                    .fontFamily('monospace')
                    .fontColor(RokColor.textSecondary)
                    .wordBreak(WordBreak.BREAK_ALL)
                    .maxLines(8)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .copyOption(CopyOptions.LocalDevice)
                    .width('100%')
                    .transition(RokHarmonyEffects.expandRevealTransition())
                }
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor(RokColor.bgPrimary)
              .borderRadius(10)
            })
            .key((tc: TranscriptToolCall, tcIdx: number) => tc.id + '_' + tc.status + '_' + String(tcIdx))
        }
        .width('100%')
        .padding({ top: 4 })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }
    }
    .width(Math.min(320, this.maxBubbleWidthVp))
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor(RokColor.cardBg)
    .borderRadius(16)
    .border({ width: 0.6, color: RokColor.cardBorder })
  }
}

@ComponentV2
export struct MessageAutomationEventRow {
  @Param entry: TranscriptEntry = {
    id: '', seq: 0, agentId: '', senderName: '', senderAgentId: '', role: 'assistant',
    text: '', reasoningText: '', streaming: false, status: 'sent', replyToId: '',
    replyPreview: '', timestampMs: 0, attachments: [], toolCalls: [], canvases: [], automations: []
  };
  @Param maxBubbleWidthVp: number = 300;
  @Event onTapAutomations: () => void = () => {};

  private automationEventVerb(action: string): string {
    const a = action.trim().toLowerCase();
    if (a === 'created') return RBL($r('app.string.created_routine'));
    if (a === 'updated') return RBL($r('app.string.updated_routine'));
    if (a === 'enabled') return RBL($r('app.string.enabled_routine'));
    if (a === 'disabled') return RBL($r('app.string.disabled_routine'));
    if (a === 'deleted') return RBL($r('app.string.deleted_routine'));
    if (a === 'run') return RBL($r('app.string.ran_routine'));
    return RBL($r('app.string.routine_updated'));
  }

  private automationEventTitle(): string {
    if (this.entry.cardTitle && this.entry.cardTitle.trim().length > 0) {
      return this.entry.cardTitle.trim();
    }
    if (this.entry.automations.length > 0 && this.entry.automations[0].title.trim().length > 0) {
      return this.entry.automations[0].title.trim();
    }
    return RBL($r('app.string.routine'));
  }

  build() {
    Row({ space: 6 }) {
      Text(this.automationEventVerb(this.entry.cardMeta ?? ''))
        .fontSize(12.5)
        .fontColor(RokColor.textSecondary)

      SymbolGlyph($r('sys.symbol.clock'))
        .fontSize(13.5)
        .fontColor([RokColor.textSecondary])

      Text(this.automationEventTitle())
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(RokColor.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: Math.max(120, this.maxBubbleWidthVp - 120) })
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: 4, right: 8, top: 3, bottom: 3 })
    .borderRadius(10)
    .clickEffect(RokHarmonyEffects.tactileLight())
    .onClick(() => {
      RokHarmonyEffects.hapticTap();
      this.onTapAutomations();
    })
  }
}

@ComponentV2
export struct MessageToolApprovalList {
  @Param entryId: string = '';
  @Param toolCalls: Array<TranscriptToolCall> = [];
  @Param maxInnerWidthVp: number = 260;
  @Param resolvingApprovalId: string = '';
  @Param resolvingResolution: string = '';
  @Event onApproveClick: (tool: TranscriptToolCall, approved: boolean, resolution: string) => void = () => {};

  @Local expandedToolId: string = '';

  @Monitor('entryId')
  onEntryChanged(): void {
    this.expandedToolId = '';
  }

  private toggleToolExpand(toolId: string): void {
    this.expandedToolId = this.expandedToolId === toolId ? '' : toolId;
  }

  private copyPlainText(text: string): void {
    if (text.trim().length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      void pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({
        message: RBL($r('app.string.copied_to_clipboard'))
      });
    } catch {}
  }

  build() {
    Column({ space: 8 }) {
      Repeat<TranscriptToolCall>(this.toolCalls)
        .each((toolItem: RepeatItem<TranscriptToolCall>) => {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              RokIcon({
                name: isApprovalToolCall(toolItem.item)
                  ? (toolItem.item.status === 'approved' || toolItem.item.status === 'always'
                    ? 'check'
                    : (toolItem.item.status === 'denied' ? 'close' : (toolItem.item.status === 'expired' ? 'clock' : approvalSurfaceIcon(toolItem.item))))
                  : resolveToolIconName(toolItem.item.name, toolItem.item.surface ?? ''),
                iconSize: 15,
                color: approvalStatusColor(toolItem.item)
              })
              Column({ space: 1 }) {
                if (isApprovalToolCall(toolItem.item) && (toolItem.item.surface ?? '').length > 0) {
                  Text(approvalSurfaceLabel(toolItem.item))
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textTertiary)
                    .maxLines(1)
                }
                Text(toolItem.item.summary.length > 0 ? toolItem.item.summary : toolItem.item.name)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(toolItem.item.status === 'awaiting_approval' ? 2 : 1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Row({ space: 4 }) {
                Text(approvalStatusLabel(toolItem.item))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(approvalStatusColor(toolItem.item))
              }
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor(approvalStatusBg(toolItem.item))
              .borderRadius(10)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => this.toggleToolExpand(toolItem.item.id))

            if (this.expandedToolId === toolItem.item.id && !isApprovalToolCall(toolItem.item) &&
              (toolItem.item.inputJson.length > 0 || toolItem.item.outputText.length > 0)) {
              Text((toolItem.item.inputJson + '\n' + toolItem.item.outputText).trim())
                .fontSize(12)
                .fontFamily('monospace')
                .fontColor(RokColor.textSecondary)
                .wordBreak(WordBreak.BREAK_ALL)
                .maxLines(8)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .copyOption(CopyOptions.LocalDevice)
                .constraintSize({ maxWidth: Math.max(96, this.maxInnerWidthVp - 20) })
                .transition(RokHarmonyEffects.inlineCardTransition())
            }

            if (toolItem.item.status === 'awaiting_approval' && toolItem.item.approvalId.length > 0) {
              Column({ space: 8 }) {
                SelectionContainer() {
                  Column({ space: 6 }) {
                    if ((toolItem.item.actionDescription ?? '').length > 0 && toolItem.item.actionDescription !== toolItem.item.summary) {
                      Text(toolItem.item.actionDescription ?? '')
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(RokColor.textPrimary)
                        .lineHeight(18)
                        .wordBreak(WordBreak.BREAK_WORD)
                    }

                    if (toolItem.item.riskReason.length > 0) {
                      Text(toolItem.item.riskReason)
                        .fontSize(12)
                        .lineHeight(17.5)
                        .fontColor(RokColor.textSecondary)
                        .wordBreak(WordBreak.BREAK_WORD)
                        .constraintSize({ maxWidth: Math.max(96, this.maxInnerWidthVp - 20) })
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                }

                if (approvalDetailText(toolItem.item).length > 0) {
                  Column({ space: 6 }) {
                    Row({ space: 6 }) {
                      RokIcon({
                        name: this.expandedToolId === toolItem.item.id ? 'chevronUp' : 'chevronDown',
                        iconSize: 13,
                        color: RokColor.textSecondary
                      })
                      Text(this.expandedToolId === toolItem.item.id
                        ? RBL($r('app.string.hide_details'))
                        : RBL($r('app.string.view_details')))
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(RokColor.textSecondary)
                        .layoutWeight(1)
                      Row({ space: 3 }) {
                        RokIcon({ name: 'copy', iconSize: 12, color: RokColor.textSecondary })
                        Text(RBL($r('app.string.copy')))
                          .fontSize(11)
                          .fontColor(RokColor.textSecondary)
                      }
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .onClick(() => this.copyPlainText(approvalDetailText(toolItem.item)))
                    }
                    .width('100%')
                    .onClick(() => this.toggleToolExpand(toolItem.item.id))

                    if (this.expandedToolId === toolItem.item.id ||
                      ((toolItem.item.command ?? '').length > 0 && (toolItem.item.command ?? '').length <= 160)) {
                      Text(approvalDetailText(toolItem.item))
                        .fontSize(11.5)
                        .fontFamily('monospace')
                        .lineHeight(16.5)
                        .fontColor(RokColor.textPrimary)
                        .padding(8)
                        .width('100%')
                        .backgroundColor(RokColor.inputBg)
                        .borderRadius(8)
                        .wordBreak(WordBreak.BREAK_ALL)
                        .copyOption(CopyOptions.LocalDevice)
                        .maxLines(this.expandedToolId === toolItem.item.id ? 24 : 5)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .transition(RokHarmonyEffects.inlineCardTransition())
                    }
                  }
                  .width('100%')
                }

                if (localizeCautionNote(toolItem.item.cautionNote ?? '').length > 0) {
                  Row({ space: 6 }) {
                    RokIcon({ name: 'alert', iconSize: 14, color: RokColor.warning })
                    Text(localizeCautionNote(toolItem.item.cautionNote ?? ''))
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(RokColor.warning)
                      .lineHeight(16.5)
                      .wordBreak(WordBreak.BREAK_WORD)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .backgroundColor(RokColor.warningSoft)
                  .borderRadius(10)
                }

                Row({ space: 8 }) {
                  Button() {
                    Row({ space: 5 }) {
                      if (this.resolvingApprovalId === toolItem.item.approvalId && this.resolvingResolution === 'denied') {
                        LoadingProgress().width(14).height(14).color(RokColor.danger)
                      }
                      Text(RBL($r('app.string.deny')))
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(RokColor.danger)
                    }
                    .justifyContent(FlexAlign.Center)
                  }
                  .layoutWeight(1)
                  .height(36)
                  .backgroundColor(RokColor.dangerSoft)
                  .borderRadius(18)
                  .enabled(this.resolvingApprovalId !== toolItem.item.approvalId)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    this.onApproveClick(toolItem.item, false, 'denied');
                  })

                  Button() {
                    Row({ space: 5 }) {
                      if (this.resolvingApprovalId === toolItem.item.approvalId && this.resolvingResolution === 'approved') {
                        LoadingProgress().width(14).height(14).color('#FFFFFF')
                      }
                      Text(RBL($r('app.string.allow_once')))
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                    }
                    .justifyContent(FlexAlign.Center)
                  }
                  .layoutWeight(1)
                  .height(36)
                  .backgroundColor(RokColor.success)
                  .borderRadius(18)
                  .enabled(this.resolvingApprovalId !== toolItem.item.approvalId)
                  .clickEffect(RokHarmonyEffects.tactileFirm())
                  .onClick(() => {
                    this.onApproveClick(toolItem.item, true, 'approved');
                  })

                  if (toolItem.item.proposedRule && toolItem.item.proposedRule.length > 0) {
                    Button() {
                      Row({ space: 5 }) {
                        if (this.resolvingApprovalId === toolItem.item.approvalId && this.resolvingResolution === 'always') {
                          LoadingProgress().width(14).height(14).color(RokColor.accentText)
                        }
                        Text(RBL($r('app.string.always')))
                          .fontSize(12.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.accentText)
                      }
                      .justifyContent(FlexAlign.Center)
                    }
                    .layoutWeight(1)
                    .height(36)
                    .backgroundColor(RokColor.accent)
                    .borderRadius(18)
                    .enabled(this.resolvingApprovalId !== toolItem.item.approvalId)
                    .clickEffect(RokHarmonyEffects.tactileFirm())
                    .onClick(() => {
                      this.onApproveClick(toolItem.item, true, 'always');
                    })
                  }
                }
                .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .transition(RokHarmonyEffects.inlineCardTransition())
            } else if (isApprovalToolCall(toolItem.item)) {
              Column({ space: 6 }) {
                if (approvalSettledNote(toolItem.item).length > 0) {
                  Text(approvalSettledNote(toolItem.item))
                    .fontSize(11.5)
                    .lineHeight(16.5)
                    .fontColor(toolItem.item.status === 'always' ? RokColor.success : RokColor.textSecondary)
                    .wordBreak(WordBreak.BREAK_WORD)
                }
                if (this.expandedToolId === toolItem.item.id) {
                  if ((toolItem.item.actionDescription ?? '').length > 0 && toolItem.item.actionDescription !== toolItem.item.summary) {
                    Text(toolItem.item.actionDescription ?? '')
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                      .wordBreak(WordBreak.BREAK_WORD)
                  }
                  if (approvalDetailText(toolItem.item).length > 0) {
                    Text(approvalDetailText(toolItem.item))
                      .fontSize(11.5)
                      .fontFamily('monospace')
                      .fontColor(RokColor.textSecondary)
                      .padding(8)
                      .width('100%')
                      .backgroundColor(RokColor.inputBg)
                      .borderRadius(8)
                      .wordBreak(WordBreak.BREAK_ALL)
                      .copyOption(CopyOptions.LocalDevice)
                  }
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .transition(RokHarmonyEffects.inlineCardTransition())
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width(this.maxInnerWidthVp)
          .padding(11)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(14)
          .border({
            width: toolItem.item.status === 'awaiting_approval' ? 1.0 : 0.8,
            color: toolItem.item.status === 'awaiting_approval'
              ? RokColor.warning
              : ((toolItem.item.status === 'approved' || toolItem.item.status === 'always')
                ? RokColor.successSoft
                : RokColor.cardBorder)
          })
          .animation({ curve: curves.springMotion(0.32, 0.86) })
        })
        .key((tool: TranscriptToolCall) => tool.id + '_' + tool.status + '_' +
          (this.resolvingApprovalId === tool.approvalId ? this.resolvingResolution : '') + '_' +
          (this.expandedToolId === tool.id ? '1' : '0'))
    }
    .width(this.maxInnerWidthVp)
  }
}
