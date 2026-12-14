import { common } from '@kit.AbilityKit';
import { AppStorageV2 } from '@kit.ArkUI';
import {
  BreakpointTier,
  PluginUiLinkRef,
  SecondaryStageKind,
  VoiceSessionCallbacks
} from '@rokbot/core';
import { RokColor } from '../theme/RokTheme';
import { LiveViewController } from '../features/voice/LiveViewController';
import { ActiveSheetKind, RokAppStore } from './RokAppStore';
import { RokTaskAndProactiveStore } from './RokTaskAndProactiveStore';

@ObservedV2
export class RokWorkspaceController {
  readonly navStack: NavPathStack = new NavPathStack();

  @Trace tier: BreakpointTier = 'sm';
  @Trace isSplitNav: boolean = false;
  @Trace newChatSheetOpen: boolean = false;
  @Trace secondaryKind: SecondaryStageKind = 'none';
  @Trace activeCanvasId: string = '';
  @Trace pluginDrawerOpen: boolean = false;
  @Trace activePluginId: string = 'coding-agents';
  @Trace activePluginSessionId: string = '';
  @Trace activePluginMachineId: string = '';

  @Trace voiceCallPhase: string = 'connecting';
  @Trace voiceStateLabel: string = '';
  @Trace voiceSubtitle: string = '';
  @Trace voiceSubtitleRole: string = '';
  @Trace voiceMuted: boolean = false;
  @Trace voiceSpeakerOn: boolean = true;
  @Trace voiceAudioLevel: number = 0;

  private disconnectedHandler: (() => void) | null = null;
  private appearanceHandler: (() => void) | null = null;

  static connect(): RokWorkspaceController {
    return AppStorageV2.connect(
      RokWorkspaceController,
      'RokWorkspaceController',
      (): RokWorkspaceController => new RokWorkspaceController()
    )!;
  }

  attachShellCallbacks(onDisconnected: () => void, onAppearanceChanged: () => void): void {
    this.disconnectedHandler = onDisconnected;
    this.appearanceHandler = onAppearanceChanged;
  }

  detachShellCallbacks(): void {
    this.disconnectedHandler = null;
    this.appearanceHandler = null;
  }

  notifyDisconnected(): void {
    this.navStack.clear(false);
    if (this.disconnectedHandler !== null) {
      this.disconnectedHandler();
    }
  }

  notifyAppearanceChanged(): void {
    if (this.appearanceHandler !== null) {
      this.appearanceHandler();
    }
  }

  pushRoute(routeName: string): void {
    const names = this.navStack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === routeName) {
      return;
    }
    this.navStack.pushPathByName(routeName, '', true);
  }

  popRoute(): void {
    const store = RokAppStore.getInstance();
    const minDepth = this.isSplitNav ? 1 : 0;
    if (this.navStack.size() > minDepth) {
      const names = this.navStack.getAllPathName();
      const top = names.length > 0 ? names[names.length - 1] : '';
      this.navStack.pop(true);
      if (!this.isSplitNav && top === 'chat') {
        store.setViewingChatAgent('');
      }
    } else if (!this.isSplitNav && this.navStack.size() > 0) {
      this.navStack.pop(true);
      store.setViewingChatAgent('');
    }
  }

  resetToChatRoute(agentId: string): void {
    const store = RokAppStore.getInstance();
    void store.selectAgent(agentId);
    store.setViewingChatAgent(agentId);
    const names = this.navStack.getAllPathName();
    if (names.length === 1 && names[0] === 'chat') {
      return;
    }
    this.navStack.clear(false);
    this.navStack.pushPathByName('chat', agentId, !this.isSplitNav);
  }

  openPageOrSheet(kind: ActiveSheetKind): void {
    const store = RokAppStore.getInstance();
    if (kind === 'none') {
      if (this.isSplitNav && store.activeAgentId.length > 0) {
        this.resetToChatRoute(store.activeAgentId);
      } else {
        this.navStack.clear(true);
      }
      return;
    }
    if (kind === 'newChat') {
      this.newChatSheetOpen = true;
      return;
    }
    this.pushRoute(kind);
  }

  openPluginWorkbench(ref: PluginUiLinkRef): void {
    this.activePluginId = ref.pluginId || 'coding-agents';
    this.activePluginSessionId = ref.sessionId || '';
    this.activePluginMachineId = ref.machineId || '';
    if (this.tier === 'lg') {
      this.secondaryKind = 'pluginWorkbench';
    } else {
      this.pluginDrawerOpen = true;
    }
  }

  closePluginWorkbench(): void {
    this.pluginDrawerOpen = false;
    if (this.secondaryKind === 'pluginWorkbench') {
      this.secondaryKind = 'none';
    }
  }

  handleOpenSecondary(kindStr: string, canvasId: string): void {
    if (kindStr === 'canvas' && canvasId.length > 0) {
      this.activeCanvasId = canvasId;
      if (this.tier === 'lg') {
        this.secondaryKind = 'canvas';
      } else {
        this.pushRoute('canvas');
      }
      return;
    }
    if (this.tier === 'lg') {
      if (kindStr === 'library') this.secondaryKind = this.secondaryKind === 'library' ? 'none' : 'library';
      else if (kindStr === 'computer') this.secondaryKind = this.secondaryKind === 'computer' ? 'none' : 'computer';
      else if (kindStr === 'skills') this.secondaryKind = this.secondaryKind === 'skills' ? 'none' : 'skills';
      else if (kindStr === 'automations') this.secondaryKind = this.secondaryKind === 'automations' ? 'none' : 'automations';
      else if (kindStr === 'context') this.secondaryKind = this.secondaryKind === 'context' ? 'none' : 'context';
    } else {
      if (kindStr === 'library') this.openPageOrSheet('library');
      else if (kindStr === 'computer') this.openPageOrSheet('computers');
      else if (kindStr === 'skills') this.openPageOrSheet('skills');
      else if (kindStr === 'automations') this.openPageOrSheet('automations');
      else if (kindStr === 'context') this.openPageOrSheet('context');
    }
  }

  handleSystemBack(): boolean {
    const store = RokAppStore.getInstance();
    const taskStore = RokTaskAndProactiveStore.connect();
    if (taskStore.taskDrawerOpen) {
      taskStore.closeDrawer();
      return true;
    }
    if (this.pluginDrawerOpen) {
      this.pluginDrawerOpen = false;
      return true;
    }
    if (this.newChatSheetOpen) {
      this.newChatSheetOpen = false;
      return true;
    }
    const minDepth = this.isSplitNav ? 1 : 0;
    if (this.navStack.size() > minDepth) {
      const names = this.navStack.getAllPathName();
      const top = names.length > 0 ? names[names.length - 1] : '';
      if (top === 'voiceCall') {
        void store.requireCore().stopVoiceCall();
        void LiveViewController.stopCapsule();
      }
      this.navStack.pop(true);
      if (!this.isSplitNav && top === 'chat') {
        store.setViewingChatAgent('');
      }
      return true;
    }
    return false;
  }

  hangupVoiceSession(): void {
    const store = RokAppStore.getInstance();
    const callAgentId = store.activeAgentId;
    void store.requireCore().stopVoiceCall();
    void LiveViewController.stopCapsule();
    if (callAgentId.length > 0) {
      store.scheduleTranscriptReconcile(callAgentId, 240);
      void store.refreshAgents();
    }
    const names = this.navStack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'voiceCall') {
      this.navStack.pop(true);
    }
  }

  async startLiveVoice(uiAbilityContext: common.UIAbilityContext, agentId: string): Promise<void> {
    const store = RokAppStore.getInstance();
    this.voiceMuted = false;
    this.voiceSpeakerOn = true;
    this.voiceAudioLevel = 0;
    this.voiceCallPhase = 'connecting';
    this.voiceStateLabel = '';
    this.voiceSubtitle = '';
    this.voiceSubtitleRole = '';
    store.requireCore().setVoiceSpeakerOn(true);
    this.pushRoute('voiceCall');
    const ag = store.getActiveAgent();
    if (store.settings.liveViewEnabled) {
      void LiveViewController.publishVoiceOrTaskCapsule(
        uiAbilityContext,
        ag !== null ? ag.name : 'RokBot',
        '实时语音通话中',
        agentId
      );
    }
    const cb: VoiceSessionCallbacks = {
      onStateChanged: (st: string, detail: string) => {
        if (st === 'idle') {
          this.voiceAudioLevel = 0;
          this.hangupVoiceSession();
          return;
        }
        this.voiceCallPhase = st === 'active' ? 'listening' : st;
        this.voiceStateLabel = st === 'error' ? detail : '';
        if (st === 'listening' || st === 'active') {
          store.scheduleTranscriptReconcile(agentId, 280);
        }
      },
      onTranscript: (role: string, txt: string) => {
        this.voiceSubtitleRole = role;
        this.voiceSubtitle = txt;
        if (role === 'assistant' && txt.trim().length > 0) {
          store.scheduleTranscriptReconcile(agentId, 320);
        }
      },
      onAudioLevel: (lvl: number) => {
        this.voiceAudioLevel = Math.max(0, Math.min(1, lvl));
      }
    };
    const started = await store.requireCore().startVoiceCall(uiAbilityContext, agentId, cb);
    if (!started) {
      setTimeout(() => {
        if (!store.requireCore().isVoiceRunning()) {
          this.hangupVoiceSession();
        }
      }, 2200);
    }
  }
}

@Builder
function emptyDestinationBody(): void {}

@ComponentV2
export struct RokRouteDestination {
  @Param routeName: string = '';
  @BuilderParam content: () => void = emptyDestinationBody;

  private readonly ws: RokWorkspaceController = RokWorkspaceController.connect();
  private readonly store: RokAppStore = RokAppStore.getInstance();

  build() {
    NavDestination() {
      this.content()
    }
    .hideTitleBar(true)
    .systemTransition(
      this.routeName === 'voiceCall'
        ? NavigationSystemTransitionType.FADE
        : NavigationSystemTransitionType.SLIDE_RIGHT
    )
    .backgroundColor(this.routeName === 'voiceCall' ? '#F5090D16' : RokColor.bgPrimary)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .onHidden(() => {
      if (this.ws.navStack.size() === 0 && !this.ws.isSplitNav) {
        this.store.setViewingChatAgent('');
      }
    })
    .onBackPressed((): boolean => {
      if (this.routeName === 'voiceCall') {
        void this.store.requireCore().stopVoiceCall();
        void LiveViewController.stopCapsule();
        return false;
      }
      if (this.routeName === 'chat') {
        if (this.ws.isSplitNav) {
          return false;
        }
        this.store.setViewingChatAgent('');
      }
      return false;
    })
  }
}
