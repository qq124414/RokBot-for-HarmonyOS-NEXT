import { RokAgentSummary, TransportState } from '@rokbot/core';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import { RokTaskAndProactiveStore } from '../../state/RokTaskAndProactiveStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { NewChatChooserSheet } from '../group/NewChatChooserSheet';
import { PluginWorkbenchSheet } from '../plugins/PluginWorkbenchSheet';
import { TaskProgressSheet } from '../tasks/TaskProgressSheet';
import { AgentListPane } from './AgentListPane';

// Pure HarmonyOS NEXT System Route Map shell: Navigation(this.navStack) resolves all 22 destinations
// dynamically through module.json5 `"routerMap": "$profile:route_map"` with zero static page coupling.
@ComponentV2
export struct WorkspaceShell {
  @Event onDisconnected: () => void = () => {};
  @Event onAppearanceChanged: () => void = () => {};

  @Local ws: RokWorkspaceController = RokWorkspaceController.connect();
  @Local store: RokAppStore = RokAppStore.getInstance();
  @Local taskStore: RokTaskAndProactiveStore = RokTaskAndProactiveStore.connect();
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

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

  private taskDrawerSubtitle(): string {
    const g = this.taskStore.getGlobalTaskState();
    return g.headline.length > 0 ? g.headline : RBL($r('app.string.b1_tasks_idle_status'));
  }

  private taskDrawerSheetOptions(): SheetOptions {
    // Same floating-glass recipe as the bottom search pill / floating buttons:
    // translucent rok_glass_floating fill + background blur + rok_glass_border hairline.
    const opts: SheetOptions = {
      detents: [SheetSize.MEDIUM, SheetSize.LARGE],
      dragBar: true,
      showClose: true,
      title: {
        title: RBL($r('app.string.b1_task_progress_title')),
        subtitle: this.taskDrawerSubtitle()
      },
      scrollSizeMode: ScrollSizeMode.CONTINUOUS,
      preferType: this.ws.isSplitNav ? SheetType.SIDE : SheetType.BOTTOM,
      blurStyle: BlurStyle.Thin,
      backgroundColor: RokColor.glassFloating,
      borderWidth: 0.6,
      borderColor: RokColor.glassBorder,
      onWillAppear: () => {
        this.taskStore.onDrawerWillAppear();
      },
      onWillDismiss: (dismissAction: DismissSheetAction) => {
        this.taskStore.handleDrawerWillDismiss(dismissAction);
      },
      onWillDisappear: () => {
        this.taskStore.onDrawerWillDisappear();
      },
      onDisappear: () => {
        this.taskStore.onDrawerDisappear();
      }
    };
    return opts;
  }

  @Builder
  private buildPluginDrawerSheet() {
    PluginWorkbenchSheet({
      pluginId: this.ws.activePluginId,
      sessionId: this.ws.activePluginSessionId,
      machineId: this.ws.activePluginMachineId,
      isModalDrawer: true,
      onClose: () => {
        this.ws.closePluginWorkbench();
      }
    })
  }

  @Builder
  private buildTaskDrawerSheet() {
    TaskProgressSheet({
      initialAgentId: this.taskStore.scopedTasksAgentId.length > 0
        ? this.taskStore.scopedTasksAgentId
        : (this.taskStore.getGlobalTaskState().preferredAgentId.length > 0
          ? this.taskStore.getGlobalTaskState().preferredAgentId
          : this.activeAgentId),
      isModalDrawer: true,
      onClose: () => {
        this.taskStore.closeDrawer();
      }
    })
  }

  build() {
    Stack() {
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

      Column()
        .width(0)
        .height(0)
        .bindSheet(this.taskStore.taskDrawerOpen, this.buildTaskDrawerSheet(), this.taskDrawerSheetOptions())

      Column()
        .width(0)
        .height(0)
        .bindSheet(this.ws.pluginDrawerOpen, this.buildPluginDrawerSheet(), {
          detents: [SheetSize.MEDIUM, SheetSize.LARGE],
          dragBar: true,
          showClose: true,
          title: {
            title: this.ws.activePluginId === 'coding-agents'
              ? RBL($r('app.string.plg_coding_card_title'))
              : RBL($r('app.string.plg_workbench_title'))
          },
          preferType: this.ws.isSplitNav ? SheetType.SIDE : SheetType.BOTTOM,
          backgroundColor: RokColor.bgPrimary,
          onDisappear: () => {
            this.ws.pluginDrawerOpen = false;
          }
        })
    }
    .width('100%')
    .height('100%')
  }
}
