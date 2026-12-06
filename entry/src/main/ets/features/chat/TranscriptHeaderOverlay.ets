import { RokAgentSummary, TransportState } from '@rokbot/core';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokHandBackButton } from '../../components/common/RokHandBackButton';
import { RokIcon } from '../../components/common/RokIcon';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { initialHeaderPillSlotWidthVp } from './TranscriptDisplayHelper';

@ComponentV2
export struct TranscriptThinkingTailBubble {
  @Param agent: RokAgentSummary | null = null;
  @Param nextGroupSpeaker: RokAgentSummary | null = null;
  @Param thinkingLabel: string = '';
  @Param showThinking: boolean = false;
  @Param showBackgroundTask: boolean = false;
  @Param backgroundHeadline: string = '';
  @Param desktopSubagentRunning: boolean = false;
  @Event onOpenComputer: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  build() {
    if (this.agent !== null && this.showThinking) {
      Row() {
        Row({ space: 8 }) {
          if (this.agent.isGroup) {
            if (this.nextGroupSpeaker !== null) {
              RokAvatar({
                agentId: this.nextGroupSpeaker.id,
                name: this.nextGroupSpeaker.name,
                avatarDataUrl: this.nextGroupSpeaker.avatarDataUrl,
                avatarUrl: this.nextGroupSpeaker.avatarUrl,
                avatarColor: this.nextGroupSpeaker.avatarColor,
                avatarShape: this.nextGroupSpeaker.avatarShape,
                moodState: 'thinking',
                running: true,
                hideStatusBadge: true,
                avatarSize: 24
              })
            } else {
              RokAvatar({
                agentId: this.agent.id,
                name: this.agent.name,
                avatarDataUrl: this.agent.avatarDataUrl,
                avatarUrl: this.agent.avatarUrl,
                avatarColor: this.agent.avatarColor,
                avatarShape: this.agent.avatarShape,
                isGroup: true,
                memberIds: this.agent.memberIds,
                running: true,
                hideStatusBadge: true,
                avatarSize: 24
              })
            }
          } else {
            RokAvatar({
              agentId: this.agent.id,
              name: this.agent.name,
              avatarDataUrl: this.agent.avatarDataUrl,
              avatarUrl: this.agent.avatarUrl,
              avatarColor: this.agent.avatarColor,
              avatarShape: this.agent.avatarShape,
              running: true,
              hideStatusBadge: true,
              avatarSize: 24
            })
          }
          Text(this.thinkingLabel)
            .fontSize(14)
            .fontColor(RokColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 196 })
          SymbolGlyph($r('sys.symbol.ellipsis_message'))
            .fontSize(14)
            .fontColor([RokColor.blueAccent])
            .symbolEffect(new PulseSymbolEffect(), true)
          LoadingProgress()
            .width(14)
            .height(14)
            .color(RokColor.textTertiary)
        }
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
  @Local headerPillSlotWidthVp: number = initialHeaderPillSlotWidthVp();
  private readonly store: RokAppStore = RokAppStore.getInstance();

  private get liveDark(): boolean { return this.ui.effectiveDark; }

  private headerTitleMaxWidthVp(): number {
    const hasDot = this.moodDotColor !== null;
    const chrome = 58 + (hasDot ? 15 : 0);
    const slot = this.headerPillSlotWidthVp > 40 ? this.headerPillSlotWidthVp : 120;
    return Math.max(32, Math.floor(slot - chrome));
  }

  build() {
    if (this.agent !== null) {
      Stack({ alignContent: Alignment.Top }) {
        // Top Safe-Area Gradient Scrim
        Column()
          .width('100%')
          .height(Math.max(72, this.ui.avoidTopVp + 60))
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: this.liveDark
              ? [['#FA141414', 0.0], ['#E6141414', 0.54], ['#00141414', 1.0]]
              : [['#FAFCFCFC', 0.0], ['#E6FCFCFC', 0.54], ['#00FCFCFC', 1.0]]
          })
          .hitTestBehavior(HitTestMode.None)

        // Floating Translucent Top Header + Status Banners
        Column({ space: 4 }) {
          Row({ space: 8 }) {
            if (this.showBackButton) {
              Row() {
                RokIcon({ name: 'chevronLeft', iconSize: 22, color: RokColor.textPrimary, weight: FontWeight.Medium })
              }
              .width(44)
              .height(44)
              .justifyContent(FlexAlign.Center)
              .borderRadius(22)
              .backgroundColor(Color.Transparent)
              .backgroundEffect(RokHarmonyEffects.headerGlassEffect(this.liveDark))
              .border({ width: 0.6, color: RokColor.glassBorder })
              .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => this.onBackToList())
            }

            Row() {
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
            }
            .layoutWeight(1)
            .height(44)
            .justifyContent(FlexAlign.Start)
            .alignItems(VerticalAlign.Center)
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const w = Number(newArea.width);
              if (w > 40 && Math.abs(w - this.headerPillSlotWidthVp) > 1) {
                this.headerPillSlotWidthVp = w;
              }
            })

            Row() {
              RokIcon({ name: 'phone', iconSize: 18, color: RokColor.textPrimary })
            }
            .width(44)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(Color.Transparent)
            .backgroundEffect(RokHarmonyEffects.headerGlassEffect(this.liveDark))
            .borderRadius(22)
            .border({ width: 0.6, color: RokColor.glassBorder })
            .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              if (this.agent !== null) {
                this.onStartVoiceCall(this.agent.id);
              }
            })

            if (!this.agent.isGroup && !this.agentNoBoxMode) {
              Stack({ alignContent: Alignment.TopEnd }) {
                Row() {
                  RokIcon({
                    name: 'monitor',
                    iconSize: 18,
                    color: this.handoffText.length > 0
                      ? RokColor.warning
                      : (this.desktopSubagentRunning ? RokColor.blueAccent : RokColor.textPrimary)
                  })
                }
                .width(44)
                .height(44)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(Color.Transparent)
                .backgroundEffect(RokHarmonyEffects.headerGlassEffect(this.liveDark))
                .borderRadius(22)
                .border({
                  width: (this.handoffText.length > 0 || this.desktopSubagentRunning) ? 1.0 : 0.6,
                  color: this.handoffText.length > 0
                    ? RokColor.warning
                    : (this.desktopSubagentRunning ? RokColor.blueAccent : RokColor.glassBorder)
                })
                .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  if (this.handoffText.length > 0 || this.desktopSubagentRunning) {
                    this.ui.autoOpenComputerViewer = true;
                  }
                  this.onOpenSecondaryStage('computer', '');
                })

                if (this.handoffText.length > 0 || this.desktopSubagentRunning) {
                  Row()
                    .width(9)
                    .height(9)
                    .borderRadius(4.5)
                    .backgroundColor(this.handoffText.length > 0 ? RokColor.warning : RokColor.blueAccent)
                    .margin({ top: 3, right: 3 })
                }
              }
              .width(44)
              .height(44)
            }

            Row() {
              RokIcon({ name: 'more', iconSize: 20, color: RokColor.textPrimary, weight: FontWeight.Bold })
            }
            .width(44)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(Color.Transparent)
            .backgroundEffect(RokHarmonyEffects.headerGlassEffect(this.liveDark))
            .borderRadius(22)
            .border({ width: 0.6, color: RokColor.glassBorder })
            .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.onOpenSheet('botProfile');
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
          } else if (!this.agent.running && this.backgroundTaskRunning) {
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
