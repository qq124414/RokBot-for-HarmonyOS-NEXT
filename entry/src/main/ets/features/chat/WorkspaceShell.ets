import { RokAgentSummary, TransportState } from '@rokbot/core';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import { RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { NewChatChooserSheet } from '../group/NewChatChooserSheet';
import { AgentListPane } from './AgentListPane';

// Pure HarmonyOS NEXT System Route Map shell: Navigation(this.navStack) resolves all 22 destinations
// dynamically through module.json5 `"routerMap": "$profile:route_map"` with zero static page coupling.
@ComponentV2
export struct WorkspaceShell {
  @Event onDisconnected: () => void = () => {};
  @Event onAppearanceChanged: () => void = () => {};

  @Local ws: RokWorkspaceController = RokWorkspaceController.connect();
  @Local store: RokAppStore = RokAppStore.getInstance();

  private get navStack(): NavPathStack { return this.ws.navStack; }
  private get agentsList(): Array<RokAgentSummary> { return this.store.agents; }
  private get activeAgentId(): string { return this.store.activeAgentId; }
  private get transportState(): TransportState { return this.store.transportState; }
  private get hostName(): string {
    return this.store.profile.hostName || this.store.hostStatus.hostName || 'RokBot';
  }
  private get userName(): string { return this.store.profile.userName; }
  private get userAvatarDataUrl(): string { return this.store.profile.avatarDataUrl; }
  private get needsModel(): boolean { return this.store.needsModelBannerVisible; }

  aboutToAppear(): void {
    this.store.syncReactiveSlices();
    this.syncWindowBreakpoint();
    this.ws.attachShellCallbacks(
      () => this.onDisconnected(),
      () => this.onAppearanceChanged()
    );
    this.store.registerBackHandler((): boolean => {
      return this.ws.handleSystemBack();
    });
  }

  private syncWindowBreakpoint(): void {
    try {
      const bp = this.getUIContext().getWindowWidthBreakpoint();
      if (bp === WidthBreakpoint.WIDTH_LG || bp === WidthBreakpoint.WIDTH_XL) {
        this.ws.tier = 'lg';
      } else {
        this.ws.tier = 'sm';
      }
    } catch {
      this.ws.tier = 'sm';
    }
  }

  aboutToDisappear(): void {
    this.ws.detachShellCallbacks();
    this.store.registerBackHandler(null);
  }

  @Monitor('store.activeAgentId')
  onActiveAgentChanged(): void {
    if (this.ws.isSplitNav && this.store.activeAgentId.length > 0) {
      this.store.setViewingChatAgent(this.store.activeAgentId);
      const names = this.navStack.getAllPathName();
      if (names.length === 0) {
        this.navStack.pushPathByName('chat', this.store.activeAgentId, false);
      }
    }
  }

  @Builder
  private buildNewChatSheet() {
    NewChatChooserSheet({
      onCreatedBot: (newId: string) => {
        this.ws.newChatSheetOpen = false;
        this.ws.resetToChatRoute(newId);
      },
      onChooseGroupCreate: () => {
        this.ws.newChatSheetOpen = false;
        this.ws.openPageOrSheet('groupCreate');
      },
      onClose: () => {
        this.ws.newChatSheetOpen = false;
      }
    })
  }

  build() {
    Navigation(this.navStack) {
      AgentListPane({
        agents: this.agentsList,
        activeAgentId: this.activeAgentId,
        hostName: this.hostName,
        userName: this.userName,
        userAvatarDataUrl: this.userAvatarDataUrl,
        transportState: this.transportState,
        isCompactPhone: !this.ws.isSplitNav,
        needsModel: this.needsModel,
        onSelectAgent: (aid: string) => {
          const names = this.navStack.getAllPathName();
          if (names.length === 0 || (this.ws.isSplitNav && names[names.length - 1] !== 'chat')) {
            this.ws.resetToChatRoute(aid);
          } else {
            void this.store.selectAgent(aid);
            this.store.setViewingChatAgent(aid);
            if (!this.ws.isSplitNav) {
              this.ws.pushRoute('chat');
            }
          }
        },
        onReconnect: () => this.store.manualReconnectNow(),
        onOpenSheet: (sh: ActiveSheetKind) => this.ws.openPageOrSheet(sh),
        onTogglePin: (ag: RokAgentSummary) => {
          this.store.toggleAgentPin(ag.id);
        },
        onDeleteAgent: (ag: RokAgentSummary) => {
          void this.store.deleteAgentOptimistic(ag.id);
        }
      })
    }
    .mode(NavigationMode.Auto)
    .navBarWidth(280)
    .navBarWidthRange([260, 348])
    .minContentWidth(380)
    .hideTitleBar(true)
    .hideToolBar(true)
    .onNavigationModeChange((mode: NavigationMode) => {
      const split = mode === NavigationMode.Split;
      this.ws.isSplitNav = split;
      if (split) {
        if (this.activeAgentId.length > 0) {
          this.store.setViewingChatAgent(this.activeAgentId);
          if (this.navStack.size() === 0) {
            this.navStack.pushPathByName('chat', this.activeAgentId, false);
          }
        }
      }
    })
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onSizeChange(() => {
      this.syncWindowBreakpoint();
    })
    .bindSheet(this.ws.newChatSheetOpen, this.buildNewChatSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      title: {
        title: RBL($r('app.string.new_chat')),
        subtitle: RBL($r('app.string.create_a_bot_or_a_group_chat_up_to_6_bots'))
      },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgSecondary,
      onDisappear: () => {
        this.ws.newChatSheetOpen = false;
      }
    })
  }
}
