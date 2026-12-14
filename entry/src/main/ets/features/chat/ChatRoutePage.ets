import { common } from '@kit.AbilityKit';
import { display } from '@kit.ArkUI';
import { RokAgentSummary, TranscriptEntry, TransportState } from '@rokbot/core';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokColor } from '../../theme/RokTheme';
import { AutomationsSheet } from '../automations/AutomationsSheet';
import { CanvasStagePage } from '../canvas/CanvasStagePage';
import { ComputersSheet } from '../computers/ComputersSheet';
import { SkillManageSheet } from '../connectors/SkillManageSheet';
import { BotContextSheet } from '../context/BotContextSheet';
import { BotLibrarySheet } from '../library/BotLibrarySheet';
import { PluginWorkbenchSheet } from '../plugins/PluginWorkbenchSheet';
import { TranscriptPane } from './TranscriptPane';

@Builder
export function ChatRouteBuilder(): void {
  RokRouteDestination({ routeName: 'chat' }) {
    ChatRoutePage()
  }
}

@ComponentV2
export struct ChatRoutePage {
  @Local ws: RokWorkspaceController = RokWorkspaceController.connect();
  @Local store: RokAppStore = RokAppStore.getInstance();

  private get activeAgent(): RokAgentSummary | null { return this.store.activeAgentSnapshot; }
  private get activeEntries(): Array<TranscriptEntry> { return this.store.activeTranscriptEntries; }
  private get activeHasMore(): boolean { return this.store.activeHasMore; }
  private get transportState(): TransportState { return this.store.transportState; }

  private hostUiAbilityContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private creaseSafeSecondaryWidthVp(): number {
    try {
      if (display.isFoldable()) {
        const crease = display.getCurrentFoldCreaseRegion();
        if (crease && crease.creaseRects && crease.creaseRects.length > 0) {
          const rect = crease.creaseRects[0];
          const screen = display.getDefaultDisplaySync();
          if (rect.left > 0 && screen.width > rect.left + rect.width) {
            const rightPanePx = screen.width - (rect.left + rect.width);
            const rightVp = Math.floor(this.getUIContext().px2vp(rightPanePx));
            if (rightVp >= 320 && rightVp <= 520) {
              return rightVp;
            }
          }
        }
      }
    } catch {}
    return 380;
  }

  @Builder
  private buildSecondaryPane() {
    Column() {
      if (this.ws.secondaryKind === 'canvas' && this.ws.activeCanvasId.length > 0) {
        CanvasStagePage({
          canvasId: this.ws.activeCanvasId,
          onClose: () => { this.ws.secondaryKind = 'none'; }
        })
      } else if (this.ws.secondaryKind === 'library') {
        BotLibrarySheet({
          agentId: this.store.activeAgentId,
          onOpenCanvas: (cid: string) => {
            this.ws.activeCanvasId = cid;
            this.ws.secondaryKind = 'canvas';
          },
          onClose: () => { this.ws.secondaryKind = 'none'; }
        })
      } else if (this.ws.secondaryKind === 'computer') {
        ComputersSheet({
          agentId: this.store.activeAgentId,
          onClose: () => { this.ws.secondaryKind = 'none'; }
        })
      } else if (this.ws.secondaryKind === 'skills') {
        SkillManageSheet({
          agentId: this.store.activeAgentId,
          onClose: () => { this.ws.secondaryKind = 'none'; }
        })
      } else if (this.ws.secondaryKind === 'automations') {
        AutomationsSheet({
          agentId: this.store.activeAgentId,
          agentName: this.activeAgent !== null ? this.activeAgent.name : '',
          onChanged: (_active: number, _total: number) => {
            this.store.bumpBotMeta();
          },
          onClose: () => { this.ws.secondaryKind = 'none'; }
        })
      } else if (this.ws.secondaryKind === 'context') {
        BotContextSheet({
          agentId: this.store.activeAgentId,
          onClose: () => { this.ws.secondaryKind = 'none'; }
        })
      } else if (this.ws.secondaryKind === 'pluginWorkbench') {
        PluginWorkbenchSheet({
          pluginId: this.ws.activePluginId,
          sessionId: this.ws.activePluginSessionId,
          machineId: this.ws.activePluginMachineId,
          isModalDrawer: false,
          onClose: () => { this.ws.closePluginWorkbench(); }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    if (this.ws.tier === 'lg' && this.ws.secondaryKind !== 'none') {
      SideBarContainer(SideBarContainerType.Embed) {
        this.buildSecondaryPane()
        TranscriptPane({
          agent: this.activeAgent,
          entries: this.activeEntries,
          hasMoreHistory: this.activeHasMore,
          transportState: this.transportState,
          showBackButton: !this.ws.isSplitNav,
          splitCapable: true,
          onBackToList: () => this.ws.popRoute(),
          onReconnect: () => this.store.manualReconnectNow(),
          onOpenSheet: (sh: ActiveSheetKind) => this.ws.openPageOrSheet(sh),
          onOpenSecondaryStage: (kind: string, cid: string) => this.ws.handleOpenSecondary(kind, cid),
          onStartVoiceCall: (aid: string) => {
            void this.ws.startLiveVoice(this.hostUiAbilityContext(), aid);
          }
        })
      }
      .sideBarPosition(SideBarPosition.End)
      .showControlButton(false)
      .showSideBar(true)
      .sideBarWidth(this.creaseSafeSecondaryWidthVp())
      .minSideBarWidth(320)
      .maxSideBarWidth(520)
      .divider({ strokeWidth: 1, color: RokColor.divider })
      .width('100%')
      .height('100%')
    } else {
      TranscriptPane({
        agent: this.activeAgent,
        entries: this.activeEntries,
        hasMoreHistory: this.activeHasMore,
        transportState: this.transportState,
        showBackButton: !this.ws.isSplitNav,
        splitCapable: this.ws.tier === 'lg',
        onBackToList: () => this.ws.popRoute(),
        onReconnect: () => this.store.manualReconnectNow(),
        onOpenSheet: (sh: ActiveSheetKind) => this.ws.openPageOrSheet(sh),
        onOpenSecondaryStage: (kind: string, cid: string) => this.ws.handleOpenSecondary(kind, cid),
        onStartVoiceCall: (aid: string) => {
          void this.ws.startLiveVoice(this.hostUiAbilityContext(), aid);
        }
      })
    }
  }
}
