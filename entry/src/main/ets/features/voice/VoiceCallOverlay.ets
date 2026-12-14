import { common } from '@kit.AbilityKit';
import { curves, window } from '@kit.ArkUI';
import { HdsSceneController, HdsSceneType, HdsVisualComponent } from '@kit.UIDesignKit';
import { RokAgentSummary } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokBotAvatar } from '../../components/common/RokBotComponents';
import { resolveBotColorHex } from '../../components/common/RokBotAvatarData';
import { RokIcon } from '../../components/common/RokIcon';
import { RokColor } from '../../theme/RokTheme';
import { VoicePreferenceSheet } from './VoicePreferenceSheet';

@Builder
export function VoiceCallRouteBuilder(): void {
  RokRouteDestination({ routeName: 'voiceCall' }) {
    VoiceCallRouteView()
  }
}

@ComponentV2
struct VoiceCallRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    VoiceCallOverlay({
      agent: this.store.activeAgentSnapshot,
      callPhase: this.ws.voiceCallPhase,
      stateLabel: this.ws.voiceStateLabel,
      liveSubtitle: this.ws.voiceSubtitle,
      subtitleRole: this.ws.voiceSubtitleRole,
      muted: this.ws.voiceMuted,
      speakerOn: this.ws.voiceSpeakerOn,
      audioLevel: this.ws.voiceAudioLevel,
      onToggleMute: () => {
        const next = !this.ws.voiceMuted;
        this.ws.voiceMuted = next;
        this.store.requireCore().setVoiceMuted(next);
      },
      onToggleSpeaker: () => {
        const next = !this.ws.voiceSpeakerOn;
        this.ws.voiceSpeakerOn = next;
        this.store.requireCore().setVoiceSpeakerOn(next);
      },
      onHangup: () => {
        this.ws.hangupVoiceSession();
      }
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct VoiceCallOverlay {
  @Param agent: RokAgentSummary | null = null;
  @Param callPhase: string = 'connecting';
  @Param stateLabel: string = '';
  @Param liveSubtitle: string = '';
  @Param subtitleRole: string = '';
  @Param muted: boolean = false;
  @Param speakerOn: boolean = true;
  @Param audioLevel: number = 0;

  @Event onToggleMute: () => void = () => {};
  @Event onToggleSpeaker: () => void = () => {};
  @Event onHangup: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private voiceSettingsOpen: boolean = false;
  private readonly sceneController: HdsSceneController = new HdsSceneController();
  private readonly timerController: TextTimerController = new TextTimerController();
  private timerStarted: boolean = false;

  private accentColor(): string {
    return this.agent !== null ? resolveBotColorHex(this.agent.avatarColor) : '#38BDF8';
  }

  private resolvedAvatarMood(): string {
    if (this.muted) {
      return 'waiting';
    }
    if (this.callPhase === 'error') {
      return 'error';
    }
    if (this.callPhase === 'connecting' || this.callPhase === 'thinking') {
      return 'thinking';
    }
    if (this.callPhase === 'speaking') {
      return 'working';
    }
    return 'idle';
  }

  private resolvedPhaseText(): string {
    if (this.stateLabel.trim().length > 0) {
      return this.stateLabel.trim();
    }
    if (this.muted) {
      return RBL($r('app.string.microphone_muted_tap_mute_to_resume'));
    }
    if (this.callPhase === 'connecting') {
      return RBL($r('app.string.connecting_live_voice'));
    }
    if (this.callPhase === 'thinking') {
      return RBL($r('app.string.thinking_2'));
    }
    if (this.callPhase === 'speaking') {
      return RBL($r('app.string.speaking_speak_anytime_to_interrupt'));
    }
    return RBL($r('app.string.listening'));
  }

  private syncSystemBarLightContent(forceLightIcons: boolean): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      void window.getLastWindow(ctx).then((win: window.Window) => {
        const useLight = forceLightIcons || this.ui.effectiveDark;
        const sysProps: window.SystemBarProperties = {
          statusBarColor: '#00000000',
          navigationBarColor: '#00000000',
          statusBarContentColor: useLight ? '#FFFFFF' : '#141414',
          navigationBarContentColor: useLight ? '#FFFFFF' : '#141414'
        };
        void win.setWindowSystemBarProperties(sysProps);
      }).catch((): void => {});
    } catch {}
  }

  private maybeStartTimer(): void {
    if (!this.timerStarted && (this.callPhase === 'listening' || this.callPhase === 'active' ||
      this.callPhase === 'thinking' || this.callPhase === 'speaking')) {
      this.timerStarted = true;
      try {
        this.timerController.start();
      } catch {}
    }
  }

  @Monitor('callPhase')
  onCallPhaseChanged(): void {
    if (this.callPhase === 'error' || this.callPhase === 'idle') {
      try {
        this.timerController.pause();
      } catch {}
    } else {
      this.maybeStartTimer();
    }
  }

  aboutToAppear(): void {
    this.syncSystemBarLightContent(true);
    try {
      RokHarmonyEffects.configureDualEdgeFlowLight(
        this.sceneController,
        this.accentColor(),
        '#38BDF8',
        '#F2090D16'
      );
      this.sceneController.start();
    } catch {
      // Fallback gracefully if shader scene unavailable
    }
    this.maybeStartTimer();
  }

  aboutToDisappear(): void {
    this.syncSystemBarLightContent(false);
    const aid = this.agent !== null ? this.agent.id : RokAppStore.getInstance().activeAgentId;
    if (aid.length > 0) {
      RokAppStore.getInstance().schedulePostVoiceCallReconcile(aid);
    }
    try {
      this.timerController.reset();
    } catch {}
    try {
      this.sceneController.stop();
    } catch {
      // Ignore cleanup errors
    }
  }

  @Builder
  private buildVoiceSettingsSheet(): void {
    VoicePreferenceSheet({
      agentId: this.agent !== null ? this.agent.id : '',
      inActiveCall: true
    })
  }

  build() {
    Stack() {
      // Native HarmonyOS @kit.UIDesignKit GPU Shader Dual-Edge Flowing Light Scene
      HdsVisualComponent()
        .scene(HdsSceneType.DUAL_EDGE_FLOW_LIGHT_WITH_BACKGROUND_MASK, this.sceneController)
        .width('100%')
        .height('100%')

      // Subtle centered radial aura behind the avatar stage
      Column()
        .width(280)
        .height(280)
        .borderRadius(140)
        .radialGradient({
          center: ['50%', '50%'],
          radius: 140,
          colors: [
            ['#33' + this.accentColor().replace('#', ''), 0.0],
            ['#12' + this.accentColor().replace('#', ''), 0.55],
            ['#00090D16', 1.0]
          ]
        })
        .scale({
          x: this.muted ? 0.86 : (1.0 + this.audioLevel * 0.35),
          y: this.muted ? 0.86 : (1.0 + this.audioLevel * 0.35)
        })
        .animation({ curve: curves.springMotion(0.32, 0.84) })
        .offset({ y: -64 })
        .hitTestBehavior(HitTestMode.None)

      Column() {
        // Top Safe-Area Bar: Centered Native TextTimer Capsule + Right In-Call Voice Settings Gear Button
        Stack({ alignContent: Alignment.Center }) {
          Row({ space: 8 }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(
                this.callPhase === 'error'
                  ? '#EF4444'
                  : (this.muted ? '#F59E0B' : '#22C55E')
              )

            TextTimer({ isCountDown: false, controller: this.timerController })
              .format('mm:ss')
              .fontColor('#E2E8F0')
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .onAppear(() => {
                this.maybeStartTimer();
              })
          }
          .height(32)
          .padding({ left: 14, right: 14 })
          .backgroundColor('#38FFFFFF')
          .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: ThemeColorMode.DARK })
          .borderRadius(16)
          .border({ width: 0.6, color: '#26FFFFFF' })

          Row() {
            Blank()
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph($r('sys.symbol.gearshape'))
                .fontSize(19)
                .fontColor(['#F1F5F9'])
            }
            .width(38)
            .height(38)
            .backgroundColor('#38FFFFFF')
            .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: ThemeColorMode.DARK })
            .systemMaterial(RokHarmonyEffects.darkImmersiveMaterial())
            .border({ width: 0.6, color: '#26FFFFFF' })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              RokHarmonyEffects.hapticTap();
              this.voiceSettingsOpen = true;
            })
          }
          .width('100%')
          .padding({ left: 20, right: 20 })
        }
        .width('100%')
        .margin({ top: Math.max(48, this.ui.avoidTopVp + 12) })

        Blank()

        // Central Shared-Element Avatar Stage + Live Audio Aura Rings
        Column({ space: 16 }) {
          Stack({ alignContent: Alignment.Center }) {
            // Outer spring-damped audio ripple ring
            Row()
              .width(148)
              .height(148)
              .borderRadius(74)
              .backgroundColor(this.accentColor())
              .opacity(this.muted ? 0.04 : Math.min(0.28, 0.07 + this.audioLevel * 0.38))
              .scale({
                x: this.muted ? 0.90 : (1.0 + this.audioLevel * 0.42),
                y: this.muted ? 0.90 : (1.0 + this.audioLevel * 0.42)
              })
              .animation({ curve: curves.springMotion(0.24, 0.80) })

            // Inner precision rim ring
            Row()
              .width(124)
              .height(124)
              .borderRadius(62)
              .border({
                width: 1.5,
                color: this.accentColor()
              })
              .opacity(this.muted ? 0.14 : Math.min(0.68, 0.22 + this.audioLevel * 0.56))
              .scale({
                x: this.muted ? 0.95 : (1.0 + this.audioLevel * 0.22),
                y: this.muted ? 0.95 : (1.0 + this.audioLevel * 0.22)
              })
              .animation({ curve: curves.springMotion(0.20, 0.82) })

            Column() {
              RokAvatar({
                agentId: this.agent !== null ? this.agent.id : '',
                moodState: this.resolvedAvatarMood(),
                voiceLevel: this.muted ? 0 : this.audioLevel,
                hideStatusBadge: true,
                name: this.agent !== null ? this.agent.name : 'RokBot',
                avatarDataUrl: this.agent !== null ? this.agent.avatarDataUrl : '',
                avatarUrl: this.agent !== null ? this.agent.avatarUrl : '',
                avatarColor: this.agent !== null ? this.agent.avatarColor : 'blue',
                avatarShape: this.agent !== null && this.agent.avatarShape.length > 0 ? this.agent.avatarShape : 'blob',
                isGroup: this.agent !== null ? this.agent.isGroup : false,
                memberIds: this.agent !== null ? this.agent.memberIds : [],
                running: this.callPhase === 'speaking' || this.callPhase === 'thinking',
                interactivePoke: true,
                avatarSize: 104
              })
            }
            .transition(
              TransitionEffect.OPACITY
                .combine(TransitionEffect.scale({ x: 0.42, y: 0.42 }))
                .combine(TransitionEffect.translate({ y: -148 }))
                .animation({ curve: curves.springMotion(0.38, 0.84) })
            )
          }
          .width(160)
          .height(160)

          Text(this.agent !== null ? this.agent.name : 'RokBot')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')

          // Native SymbolGlyph Phase Pill
          Row({ space: 6 }) {
            SymbolGlyph(
              this.callPhase === 'error'
                ? $r('sys.symbol.exclamationmark_circle')
                : (this.muted
                  ? $r('sys.symbol.mic_slash')
                  : (this.callPhase === 'thinking'
                    ? $r('sys.symbol.wand_and_stars')
                    : (this.callPhase === 'speaking'
                      ? $r('sys.symbol.waveform')
                      : $r('sys.symbol.mic'))))
            )
              .fontSize(15)
              .fontColor([this.callPhase === 'error' ? '#FCA5A5' : '#93C5FD'])
              .symbolEffect(
                new PulseSymbolEffect(),
                !this.muted && (this.callPhase === 'thinking' || this.callPhase === 'speaking' || this.callPhase === 'connecting')
              )

            Text(this.resolvedPhaseText())
              .fontSize(14)
              .fontColor(this.callPhase === 'error' ? '#FCA5A5' : '#CBD5E1')
              .maxLines(2)
              .textAlign(TextAlign.Center)
          }
          .padding({ left: 14, right: 14, top: 6, bottom: 6 })
          .borderRadius(16)
          .animation({ curve: curves.springMotion(0.28, 0.88) })
        }
        .alignItems(HorizontalAlign.Center)

        // Live Conversational Subtitle Card (explicit ThemeColorMode.DARK prevents washed-out light-mode gray slab!)
        Column() {
          if (this.liveSubtitle.trim().length > 0) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                if (this.subtitleRole === 'user') {
                  SymbolGlyph($r('sys.symbol.person_fill'))
                    .fontSize(12)
                    .fontColor(['#93C5FD'])
                } else {
                  RokBotAvatar({
                    agentId: this.agent !== null ? this.agent.id : '',
                    agent: this.agent,
                    fallbackName: this.agent !== null && this.agent.name.length > 0 ? this.agent.name : 'Bot',
                    avatarSize: 18,
                    hideStatusBadge: true
                  })
                }
                Text(
                  this.subtitleRole === 'user'
                    ? RBL($r('app.string.you'))
                    : (this.agent !== null && this.agent.name.length > 0 ? this.agent.name : 'Bot')
                )
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.subtitleRole === 'user' ? '#93C5FD' : '#86EFAC')
              }
              .alignItems(VerticalAlign.Center)

              Text(this.liveSubtitle.trim())
                .fontSize(16)
                .fontColor('#F8FAFC')
                .lineHeight(24)
                .textAlign(TextAlign.Center)
                .maxLines(4)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .padding({ left: 20, right: 20, top: 14, bottom: 16 })
            .width('86%')
            .alignItems(HorizontalAlign.Center)
            .backgroundColor('#7A111827')
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: ThemeColorMode.DARK })
            .borderRadius(22)
            .border({ width: 0.8, color: '#2EFFFFFF' })
            .transition(RokHarmonyEffects.inlineCardTransition())
          }
        }
        .constraintSize({ minHeight: 96 })
        .justifyContent(FlexAlign.Center)
        .margin({ top: 20 })

        Blank()

        // Bottom Symmetrical 3-Button Native Call Controls: Mute | End Call | Speakerphone
        Row({ space: 32 }) {
          Column({ space: 8 }) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph(this.muted ? $r('sys.symbol.mic_slash_fill') : $r('sys.symbol.mic_fill'))
                .fontSize(23)
                .fontColor([this.muted ? '#0F172A' : '#FFFFFF'])
                .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.muted ? 1 : 0)
            }
            .width(60)
            .height(60)
            .backgroundColor(this.muted ? '#F8FAFC' : '#521E293B')
            .backgroundBlurStyle(this.muted ? BlurStyle.NONE : BlurStyle.COMPONENT_REGULAR, { colorMode: ThemeColorMode.DARK })
            .systemMaterial(this.muted ? undefined : RokHarmonyEffects.darkImmersiveMaterial())
            .border({ width: 0.8, color: this.muted ? '#FFFFFF' : '#38FFFFFF' })
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .animation({ curve: curves.springMotion(0.24, 0.86) })
            .onClick(() => {
              RokHarmonyEffects.hapticTap();
              this.onToggleMute();
            })

            Text(this.muted ? RBL($r('app.string.muted')) : RBL($r('app.string.mute_2')))
              .fontSize(12.5)
              .fontColor(this.muted ? '#FFFFFF' : '#CBD5E1')
          }

          Column({ space: 8 }) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              RokIcon({ name: 'phoneOff', iconSize: 26, color: '#FFFFFF' })
            }
            .width(68)
            .height(68)
            .backgroundColor('#EF4444')
            .visualEffect(RokHarmonyEffects.featherBorderLight())
            .shadow({ radius: 22, color: '#66EF4444', offsetX: 0, offsetY: 6 })
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .onClick(() => {
              RokHarmonyEffects.hapticWarning();
              const aid = this.agent !== null ? this.agent.id : RokAppStore.getInstance().activeAgentId;
              if (aid.length > 0) {
                RokAppStore.getInstance().schedulePostVoiceCallReconcile(aid);
              }
              this.onHangup();
            })

            Text(RBL($r('app.string.end_call')))
              .fontSize(12.5)
              .fontColor('#FCA5A5')
          }

          Column({ space: 8 }) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph(this.speakerOn ? $r('sys.symbol.speaker_wave_3_fill') : $r('sys.symbol.speaker_wave_1'))
                .fontSize(23)
                .fontColor([this.speakerOn ? '#0F172A' : '#FFFFFF'])
                .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.speakerOn ? 1 : 0)
            }
            .width(60)
            .height(60)
            .backgroundColor(this.speakerOn ? '#F8FAFC' : '#521E293B')
            .backgroundBlurStyle(this.speakerOn ? BlurStyle.NONE : BlurStyle.COMPONENT_REGULAR, { colorMode: ThemeColorMode.DARK })
            .systemMaterial(this.speakerOn ? undefined : RokHarmonyEffects.darkImmersiveMaterial())
            .border({ width: 0.8, color: this.speakerOn ? '#FFFFFF' : '#38FFFFFF' })
            .clickEffect(RokHarmonyEffects.tactileFirm())
            .animation({ curve: curves.springMotion(0.24, 0.86) })
            .onClick(() => {
              RokHarmonyEffects.hapticTap();
              this.onToggleSpeaker();
            })

            Text(this.speakerOn ? RBL($r('app.string.speaker_on')) : RBL($r('app.string.speaker')))
              .fontSize(12.5)
              .fontColor(this.speakerOn ? '#FFFFFF' : '#CBD5E1')
          }
        }
        .margin({ bottom: Math.max(44, this.ui.avoidBottomVp + 24) })
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F5090D16')
    .bindSheet(this.voiceSettingsOpen, this.buildVoiceSettingsSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: true,
      title: {
        title: RBL($r('app.string.b2_voice_settings_title'))
      },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgSecondary,
      onDisappear: () => {
        this.voiceSettingsOpen = false;
      }
    })
  }
}
