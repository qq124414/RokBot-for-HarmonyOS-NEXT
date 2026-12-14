import { curves } from '@kit.ArkUI';
import { RokAgentSummary, TaskCapsuleSummary, TransportState } from '@rokbot/core';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokHandBackButton } from '../../components/common/RokHandBackButton';
import { RokIcon } from '../../components/common/RokIcon';
import { RokCircleIconButton } from '../../components/common/RokSurfaceKit';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import {
  canUseVirtualComputerPermission,
  canUseVoicePermission
} from '../../state/RokAccountAndPermissionStore';
import { RokTaskAndProactiveStore } from '../../state/RokTaskAndProactiveStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { initialHeaderPillSlotWidthVp } from './TranscriptDisplayHelper';
import { MuseTaskProgressCapsule } from './TaskProgressCapsule';

@ComponentV2
export struct TranscriptThinkingTailBubble {
  @Param agent: RokAgentSummary | null = null;
  @Param nextGroupSpeaker: RokAgentSummary | null = null;
  @Param thinkingLabel: string = '';
  @Param liveToolSteps: Array<string> = [];
  @Param showThinking: boolean = false;
  @Param showBackgroundTask: boolean = false;
  @Param backgroundHeadline: string = '';
  @Param desktopSubagentRunning: boolean = false;
  @Event onOpenComputer: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local expandedTools: boolean = false;

  private hasExpandableTools(): boolean {
    return this.liveToolSteps.length > 1;
  }

  private visibleToolSteps(): Array<string> {
    if (this.liveToolSteps.length === 0) {
      return [];
    }
    if (this.expandedTools) {
      return this.liveToolSteps;
    }
    const latest = this.liveToolSteps[this.liveToolSteps.length - 1];
    if (latest.length > 0 && latest !== this.thinkingLabel) {
      return [latest];
    }
    return [];
  }

  private thinkingAvatarTarget(): RokAgentSummary {
    if (this.agent !== null && this.agent.isGroup && this.nextGroupSpeaker !== null) {
      return this.nextGroupSpeaker;
    }
    return this.agent!;
  }

  private thinkingAvatarIsGroup(): boolean {
    return this.agent !== null && this.agent.isGroup && this.nextGroupSpeaker === null;
  }

  build() {
    if (this.agent !== null && this.showThinking) {
      Row() {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            RokAvatar({
              agentId: this.thinkingAvatarTarget().id,
              name: this.thinkingAvatarTarget().name,
              avatarDataUrl: this.thinkingAvatarTarget().avatarDataUrl,
              avatarUrl: this.thinkingAvatarTarget().avatarUrl,
              avatarColor: this.thinkingAvatarTarget().avatarColor,
              avatarShape: this.thinkingAvatarTarget().avatarShape,
              isGroup: this.thinkingAvatarIsGroup(),
              memberIds: this.thinkingAvatarIsGroup() ? this.agent.memberIds : [],
              moodState: (this.agent.isGroup && this.nextGroupSpeaker !== null) ? 'thinking' : '',
              running: true,
              hideStatusBadge: true,
              avatarSize: 24
            })
            Text(this.thinkingLabel)
              .fontSize(14)
              .fontColor(RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 196 })
            if (this.liveToolSteps.length > 1) {
              Text(String(this.liveToolSteps.length))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.blueAccent)
                .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                .backgroundColor(RokColor.blueTint)
                .borderRadius(8)
            }
            SymbolGlyph(this.liveToolSteps.length > 0 ? $r('sys.symbol.bolt') : $r('sys.symbol.ellipsis_message'))
              .fontSize(13.5)
              .fontColor([RokColor.blueAccent])
              .symbolEffect(new PulseSymbolEffect(), true)
            LoadingProgress()
              .width(14)
              .height(14)
              .color(RokColor.textTertiary)
            if (this.hasExpandableTools()) {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(12)
                .fontColor([RokColor.textTertiary])
                .rotate({ angle: this.expandedTools ? 90 : 0 })
                .animation({ curve: curves.springMotion(0.25, 0.88) })
            }
          }
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            if (this.hasExpandableTools()) {
              RokHarmonyEffects.hapticTap();
              this.expandedTools = !this.expandedTools;
            }
          })

          if (this.visibleToolSteps().length > 0) {
            Column({ space: 5 }) {
              Repeat<string>(this.visibleToolSteps())
                .each((ri: RepeatItem<string>) => {
                  Row({ space: 6 }) {
                    if (ri.index === this.visibleToolSteps().length - 1) {
                      SymbolGlyph($r('sys.symbol.bolt'))
                        .fontSize(12)
                        .fontColor([RokColor.blueAccent])
                        .symbolEffect(new PulseSymbolEffect(), true)
                    } else {
                      SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                        .fontSize(12)
                        .fontColor([RokColor.success])
                    }
                    Text(ri.item)
                      .fontSize(12.5)
                      .fontColor(ri.index === this.visibleToolSteps().length - 1 ? RokColor.textPrimary : RokColor.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: 224 })
                  }
                  .alignItems(VerticalAlign.Center)
                })
                .key((step: string, index: number) => String(index) + '_' + step)
            }
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 4, right: 2, top: 4, bottom: 2 })
            .border({ width: { top: 0.5 }, color: RokColor.divider })
            .transition(RokHarmonyEffects.expandRevealTransition())
          }
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 10, right: 14, top: 8, bottom: 8 })
        .backgroundColor(RokColor.bubbleBotBg)
        .borderRadius(20)
      }
      .width('100%')
      .justifyContent(FlexAlign.Start)
    } else if (this.agent !== null && this.showBackgroundTask) {
      Row() {
        Row({ space: 10 }) {
          RokAvatar({
            agentId: this.agent.id,
            name: this.agent.name,
            avatarDataUrl: this.agent.avatarDataUrl,
            avatarUrl: this.agent.avatarUrl,
            avatarColor: this.agent.avatarColor,
            avatarShape: this.agent.avatarShape,
            isGroup: this.agent.isGroup,
            memberIds: this.agent.memberIds,
            moodState: 'working',
            running: true,
            avatarSize: 26
          })
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text(this.backgroundHeadline)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              LoadingProgress()
                .width(13)
                .height(13)
                .color(RokColor.blueAccent)
            }
            Text(RBL($r('app.string.background_task_auto_continue_hint')))
              .fontSize(11.5)
              .fontColor(RokColor.textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .constraintSize({ maxWidth: this.desktopSubagentRunning ? 196 : 244 })

          if (this.desktopSubagentRunning) {
            Row({ space: 4 }) {
              RokIcon({ name: 'monitor', iconSize: 12, color: RokColor.blueAccent })
              Text(RBL($r('app.string.view_remote_screen_short')))
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.blueAccent)
            }
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .backgroundColor(RokColor.blueTint)
            .borderRadius(13)
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.ui.autoOpenComputerViewer = true;
              this.onOpenComputer();
            })
          }
        }
        .padding({ left: 10, right: 12, top: 8, bottom: 8 })
        .backgroundColor(RokColor.bubbleBotBg)
        .borderRadius(20)
        .border({ width: 0.6, color: RokColor.cardBorder })
      }
      .width('100%')
      .justifyContent(FlexAlign.Start)
    }
  }
}

@ComponentV2
export struct TranscriptHeaderOverlay {
  @Param agent: RokAgentSummary | null = null;
  @Param showBackButton: boolean = false;
  @Param transportState: TransportState = 'online';
  @Param moodDotColor: ResourceColor | null = null;
  @Param handoffText: string = '';
  @Param asyncTurnError: string = '';
  @Param backgroundTaskRunning: boolean = false;
  @Param desktopSubagentRunning: boolean = false;
  @Param backgroundHeadline: string = '';
  @Param agentNoBoxMode: boolean = false;

  @Event onBackToList: () => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onOpenSheet: (sheet: ActiveSheetKind) => void = () => {};
  @Event onOpenSecondaryStage: (kind: string, canvasId: string) => void = () => {};
  @Event onStartVoiceCall: (agentId: string) => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local taskStore: RokTaskAndProactiveStore = RokTaskAndProactiveStore.connect();
  @Local ws: RokWorkspaceController = RokWorkspaceController.connect();
  @Local headerPillSlotWidthVp: number = initialHeaderPillSlotWidthVp();
  private readonly store: RokAppStore = RokAppStore.getInstance();

  private get liveDark(): boolean { return this.ui.effectiveDark; }

  private isZhLocale(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  private liveTaskCapsule(): TaskCapsuleSummary {
    if (this.agent === null || this.ws.newChatSheetOpen) {
      return this.taskStore.capsuleForAgent('', false, this.isZhLocale());
    }
    return this.taskStore.capsuleForAgent(
      this.agent.id,
      this.store.settings.showTaskProgressCapsule !== false,
      this.isZhLocale()
    );
  }

  private inlineCapsuleMaxWidthVp(): number {
    if (this.headerPillSlotWidthVp >= 310) {
      return Math.min(204, Math.floor(this.headerPillSlotWidthVp * 0.46));
    }
    return 82;
  }

  private showBackgroundBanner(): boolean {
    return this.agent !== null && this.handoffText.length === 0 && !this.agent.running && this.backgroundTaskRunning;
  }

  private showInlineHeaderCapsule(): boolean {
    const minSlot = this.moodDotColor !== null ? 212 : 196;
    return this.liveTaskCapsule().visible && this.headerPillSlotWidthVp >= minSlot;
  }

  private showDroppedBelowCapsule(): boolean {
    return this.liveTaskCapsule().visible && !this.showInlineHeaderCapsule();
  }

  private headerTitleMaxWidthVp(): number {
    const hasDot = this.moodDotColor !== null;
    const inlineReserve = this.showInlineHeaderCapsule() ? (this.inlineCapsuleMaxWidthVp() + 8) : 0;
    const chrome = 58 + (hasDot ? 15 : 0) + inlineReserve;
    const slot = this.headerPillSlotWidthVp > 40 ? this.headerPillSlotWidthVp : 120;
    return Math.max(40, Math.floor(slot - chrome));
  }

  build() {
    if (this.agent !== null) {
      Stack({ alignContent: Alignment.Top }) {
        // Top Safe-Area Gradient Scrim (adapts height smoothly when capsule drops below header)
        Column()
          .width('100%')
          .height(Math.max(76, this.ui.avoidTopVp + (this.showDroppedBelowCapsule() ? 104 : 72)))
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: this.liveDark
              ? [['#FA141414', 0.0], ['#EC141414', 0.62], ['#00141414', 1.0]]
              : [['#FAFCFCFC', 0.0], ['#ECFCFCFC', 0.62], ['#00FCFCFC', 1.0]]
          })
          .animation({ curve: curves.springMotion(0.28, 0.86) })
          .hitTestBehavior(HitTestMode.None)

        // Floating Translucent Top Header + Status Banners
        Column({ space: 4 }) {
          Row({ space: 8 }) {
            if (this.showBackButton) {
              RokCircleIconButton({
                iconName: 'chevronLeft',
                buttonSize: 44,
                iconSize: 22,
                iconWeight: FontWeight.Medium,
                iconColor: RokColor.textPrimary,
                glass: true,
                onTap: () => this.onBackToList()
              })
            }

            Row({ space: 6 }) {
              Row({ space: 8 }) {
                RokAvatar({
                  agentId: this.agent.id,
                  name: this.agent.name,
                  avatarDataUrl: this.agent.avatarDataUrl,
                  avatarUrl: this.agent.avatarUrl,
                  avatarColor: this.agent.avatarColor,
                  avatarShape: this.agent.avatarShape,
                  isGroup: this.agent.isGroup,
                  memberIds: this.agent.memberIds,
                  running: this.agent.running || this.backgroundTaskRunning,
                  avatarSize: 32
                })

                Text(this.agent.name || 'Bot')
                  .fontSize(17)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: this.headerTitleMaxWidthVp() })

                if (this.moodDotColor !== null) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(3.5)
                    .backgroundColor(this.moodDotColor ?? Color.Transparent)
                }
              }
              .height(44)
              .padding({ left: 6, right: 12 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(Color.Transparent)
              .backgroundEffect(RokHarmonyEffects.headerGlassEffect(this.liveDark))
              .borderRadius(22)
              .border({ width: 0.6, color: RokColor.glassBorder })
              .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                this.onOpenSheet('botProfile');
              })

              if (this.showInlineHeaderCapsule()) {
                Blank()
                MuseTaskProgressCapsule({
                  ratioText: this.liveTaskCapsule().ratioText,
                  headline: this.liveTaskCapsule().headline,
                  phase: this.liveTaskCapsule().phase,
                  openCount: this.liveTaskCapsule().openCount,
                  doneCount: this.liveTaskCapsule().doneCount,
                  totalCount: this.liveTaskCapsule().totalCount,
                  blockedCount: this.liveTaskCapsule().blockedCount,
                  runningWorkerCount: this.liveTaskCapsule().runningWorkerCount,
                  source: this.liveTaskCapsule().source ?? '',
                  compact: this.headerPillSlotWidthVp < 310,
                  maxWidthVp: this.inlineCapsuleMaxWidthVp(),
                  liveDark: this.liveDark,
                  onTap: () => {
                    if (this.agent !== null) {
                      this.taskStore.openDrawerForAgent(this.agent.id);
                    }
                  }
                })
              }
            }
            .layoutWeight(1)
            .height(44)
            .justifyContent(FlexAlign.Start)
            .alignItems(VerticalAlign.Center)
            .clip(true)
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const w = Number(newArea.width);
              if (w > 40 && Math.abs(w - this.headerPillSlotWidthVp) > 1) {
                this.headerPillSlotWidthVp = w;
              }
            })

            if (canUseVoicePermission(this.store.hostStatus)) {
              RokCircleIconButton({
                iconName: 'phone',
                buttonSize: 44,
                iconSize: 18,
                iconWeight: FontWeight.Regular,
                iconColor: RokColor.textPrimary,
                glass: true,
                onTap: () => {
                  if (this.agent !== null) {
                    this.onStartVoiceCall(this.agent.id);
                  }
                }
              })
            }

            if (!this.agent.isGroup && !this.agentNoBoxMode && canUseVirtualComputerPermission(this.store.hostStatus)) {
              RokCircleIconButton({
                iconName: 'monitor',
                buttonSize: 44,
                iconSize: 18,
                iconWeight: (this.handoffText.length > 0 || this.desktopSubagentRunning)
                  ? FontWeight.Medium
                  : FontWeight.Regular,
                iconColor: this.handoffText.length > 0
                  ? RokColor.warning
                  : (this.desktopSubagentRunning ? RokColor.blueAccent : RokColor.textPrimary),
                bgColor: this.handoffText.length > 0
                  ? RokColor.warningSoft
                  : (this.desktopSubagentRunning ? RokColor.blueTint : RokColor.glassFloating),
                strokeColor: this.handoffText.length > 0
                  ? RokColor.warning
                  : (this.desktopSubagentRunning ? RokColor.blueAccent : RokColor.glassBorder),
                highlighted: this.handoffText.length > 0 || this.desktopSubagentRunning,
                glass: true,
                pulse: this.handoffText.length > 0 || this.desktopSubagentRunning,
                showLiveDot: this.handoffText.length > 0 || this.desktopSubagentRunning,
                liveDotColor: this.handoffText.length > 0 ? RokColor.warning : RokColor.blueAccent,
                onTap: () => {
                  if (this.handoffText.length > 0 || this.desktopSubagentRunning) {
                    this.ui.autoOpenComputerViewer = true;
                  }
                  this.onOpenSecondaryStage('computer', '');
                }
              })
            }

            RokCircleIconButton({
              iconName: 'more',
              buttonSize: 44,
              iconSize: 20,
              iconWeight: FontWeight.Bold,
              iconColor: RokColor.textPrimary,
              glass: true,
              onTap: () => {
                this.onOpenSheet('botProfile');
              }
            })
          }
          .width('100%')
          .padding({
            left: 12,
            right: 12,
            top: Math.max(8, this.ui.avoidTopVp + 6),
            bottom: 4
          })
          .hitTestBehavior(HitTestMode.Transparent)

          if (this.transportState !== 'online') {
            Row({ space: 8 }) {
              LoadingProgress().width(15).height(15).color(RokColor.warning)
              Text(
                this.transportState === 'unauthorized'
                  ? RBL($r('app.string.authorization_expired'))
                  : RBL($r('app.string.disconnected_reconnecting'))
              )
                .fontSize(12.5)
                .fontColor(RokColor.textPrimary)
                .layoutWeight(1)

              Text(RBL($r('app.string.retry')))
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.accentText)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .backgroundColor(RokColor.accent)
                .borderRadius(11)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => this.onReconnect())
            }
            .width('94%')
            .padding({ left: 12, right: 10, top: 6, bottom: 6 })
            .backgroundColor(RokColor.warningSoft)
            .borderRadius(14)
            .transition(RokHarmonyEffects.inlineCardTransition())
          }

          if (this.asyncTurnError.length > 0) {
            Row({ space: 8 }) {
              RokIcon({ name: 'alert', iconSize: 15, color: RokColor.danger })
              Column({ space: 1 }) {
                Text(RBL($r('app.string.async_turn_failed_banner')))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.danger)
                  .maxLines(1)
                Text(this.asyncTurnError)
                  .fontSize(12)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Row() {
                RokIcon({ name: 'close', iconSize: 13, color: RokColor.textSecondary })
              }
              .width(26)
              .height(26)
              .justifyContent(FlexAlign.Center)
              .borderRadius(13)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                if (this.agent !== null) {
                  this.store.dismissAsyncTurnError(this.agent.id);
                }
              })
            }
            .width('94%')
            .padding({ left: 12, right: 8, top: 6, bottom: 6 })
            .backgroundColor(RokColor.dangerSoft)
            .borderRadius(14)
            .border({ width: 0.8, color: RokColor.danger })
            .transition(RokHarmonyEffects.inlineCardTransition())
          }

          if (this.handoffText.length > 0) {
            Row({ space: 8 }) {
              RokIcon({ name: 'monitor', iconSize: 16, color: RokColor.warning })
              Text(this.handoffText)
                .fontSize(12.5)
                .fontColor(RokColor.textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              Text(RBL($r('app.string.open_2')))
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.accentText)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .backgroundColor(RokColor.accent)
                .borderRadius(12)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  this.ui.autoOpenComputerViewer = true;
                  this.onOpenSecondaryStage('computer', '');
                })

              RokHandBackButton({ agentId: this.agent.id, buttonHeight: 26, textSize: 12 })
            }
            .width('94%')
            .padding({ left: 12, right: 10, top: 7, bottom: 7 })
            .backgroundColor(RokColor.noticeBg)
            .borderRadius(14)
            .border({ width: 0.8, color: RokColor.warning })
            .transition(RokHarmonyEffects.inlineCardTransition())
          } else if (this.showBackgroundBanner()) {
            Row({ space: 8 }) {
              LoadingProgress().width(15).height(15).color(RokColor.blueAccent)
              Column({ space: 1 }) {
                Text(this.backgroundHeadline)
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(RBL($r('app.string.background_task_auto_continue_hint')))
                  .fontSize(11)
                  .fontColor(RokColor.textSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.desktopSubagentRunning) {
                Row({ space: 4 }) {
                  RokIcon({ name: 'monitor', iconSize: 12, color: RokColor.blueAccent })
                  Text(RBL($r('app.string.view_remote_screen_short')))
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.blueAccent)
                }
                .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                .backgroundColor(RokColor.blueTint)
                .borderRadius(12)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  this.ui.autoOpenComputerViewer = true;
                  this.onOpenSecondaryStage('computer', '');
                })
              }
            }
            .width('94%')
            .padding({ left: 12, right: 10, top: 6, bottom: 6 })
            .backgroundColor(Color.Transparent)
            .backgroundEffect(RokHarmonyEffects.headerGlassEffect(this.liveDark))
            .borderRadius(15)
            .border({ width: 0.8, color: RokColor.blueAccent })
            .shadow({ radius: 14, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
            .transition(RokHarmonyEffects.inlineCardTransition())
          }

          // Banners stay right under the header; a capsule that does not fit in it goes below them.
          if (this.showDroppedBelowCapsule()) {
            Row() {
              Blank()
              MuseTaskProgressCapsule({
                ratioText: this.liveTaskCapsule().ratioText,
                headline: this.liveTaskCapsule().headline,
                phase: this.liveTaskCapsule().phase,
                openCount: this.liveTaskCapsule().openCount,
                doneCount: this.liveTaskCapsule().doneCount,
                totalCount: this.liveTaskCapsule().totalCount,
                blockedCount: this.liveTaskCapsule().blockedCount,
                runningWorkerCount: this.liveTaskCapsule().runningWorkerCount,
                source: this.liveTaskCapsule().source ?? '',
                compact: false,
                liveDark: this.liveDark,
                onTap: () => {
                  if (this.agent !== null) {
                    this.taskStore.openDrawerForAgent(this.agent.id);
                  }
                }
              })
            }
            .width('100%')
            .padding({ left: 14, right: 14, bottom: 2 })
            .hitTestBehavior(HitTestMode.Transparent)
          }
        }
        .width('100%')
        .backgroundColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}
