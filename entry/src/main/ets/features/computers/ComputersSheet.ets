import { webview } from '@kit.ArkWeb';
import {
  BoxHandoffView,
  ConnectedComputerItem,
  ExecutionBoxCatalogItem,
  ExecutionBoxesState,
  ForeverBoxStatus
} from '@rokbot/core';
import { RokChoiceOption, RokChoiceSheet } from '../../components/common/RokChoiceSheet';
import { RokHandBackButton } from '../../components/common/RokHandBackButton';
import { ConnectionSpeedtestCard } from '../diagnostics/ConnectionSpeedtestCard';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokCircleIconButton, RokStatusBadge } from '../../components/common/RokSurfaceKit';

interface VncShortcutKey {
  id: string;
  label: string;
}

const VNC_SHORTCUT_KEYS: Array<VncShortcutKey> = [
  { id: 'Esc', label: 'Esc' },
  { id: 'Tab', label: 'Tab' },
  { id: 'Enter', label: 'Enter' },
  { id: 'Ctrl+C', label: 'Ctrl+C' },
  { id: 'Ctrl+V', label: 'Ctrl+V' },
  { id: 'Up', label: '↑' },
  { id: 'Down', label: '↓' }
];

@Builder
export function ComputersRouteBuilder(): void {
  RokRouteDestination({ routeName: 'computers' }) {
    ComputersRouteView()
  }
}

@ComponentV2
struct ComputersRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    ComputersSheet({
      agentId: this.store.activeAgentId,
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct ComputersSheet {
  @Param agentId: string = '';
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local computers: Array<ConnectedComputerItem> = [];
  @Local boxStatus: ForeverBoxStatus = {
    available: false,
    running: false,
    slot: 'desktop',
    vncUrl: '',
    localViewerUrl: ''
  };
  @Local loading: boolean = true;
  @Local refreshing: boolean = false;
  @Local loadFailed: boolean = false;
  @Local viewerOpen: boolean = false;
  @Local startingBox: boolean = false;
  @Local showShortcutBar: boolean = true;
  @Local statusNotice: string = '';
  @Local renewingTicket: boolean = false;
  @Local boxPickerOpen: boolean = false;
  @Local switchingBox: boolean = false;
  @Local boxesState: ExecutionBoxesState = {
    available: false,
    defaultBoxId: '',
    boundExecutionBoxId: 'default',
    boxes: []
  };

  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get appLanguage(): string { return this.ui.appLanguage; }

  private pollTimer: number = -1;
  private pollAttempts: number = 0;
  private appeared: boolean = false;
  private lastTicketRenewAtMs: number = 0;
  private readonly vncWebController: webview.WebviewController = new webview.WebviewController();
  private readonly store: RokAppStore = RokAppStore.getInstance();

  @Monitor('ui.onlineSeq')
  onHostReconnected(): void {
    if (this.appeared && this.viewerOpen && !this.isNoBoxMode()) {
      void this.renewTicketAndReloadViewer();
    }
  }

  aboutToAppear(): void {
    this.appeared = true;
    const forceViewer = this.ui.autoOpenComputerViewer;
    if (forceViewer) {
      this.ui.autoOpenComputerViewer = false;
    }
    void this.reloadAll(forceViewer, false);
  }

  aboutToDisappear(): void {
    this.appeared = false;
    if (this.pollTimer !== -1) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
  }


  private effectiveAgentId(): string {
    if (this.agentId.length > 0) {
      return this.agentId;
    }
    if (this.store.activeAgentId.length > 0) {
      return this.store.activeAgentId;
    }
    if (this.store.agents.length > 0) {
      return this.store.agents[0].id;
    }
    return '';
  }

  private scheduleBootPoll(): void {
    const targetId = this.effectiveAgentId();
    if (!this.appeared || this.pollAttempts >= 18 || targetId.length === 0) {
      this.startingBox = false;
      return;
    }
    if (this.pollTimer !== -1) {
      clearTimeout(this.pollTimer);
    }
    this.pollAttempts += 1;
    this.pollTimer = setTimeout(() => {
      this.pollTimer = -1;
      void this.pollForeverBoxOnce();
    }, 1800);
  }

  private isNoBoxMode(): boolean {
    return this.boxStatus.mode === 'none' || this.boxStatus.boxId === 'none' ||
      this.boxesState.boundExecutionBoxId === 'none';
  }

  private resolvedCatalogBox(): ExecutionBoxCatalogItem | null {
    const bound = this.boxesState.boundExecutionBoxId;
    const targetId = bound === 'default' || bound.length === 0
      ? (this.boxStatus.boxId ?? this.boxesState.defaultBoxId)
      : bound;
    if (targetId.length === 0 || targetId === 'none') {
      return null;
    }
    for (let i = 0; i < this.boxesState.boxes.length; i++) {
      if (this.boxesState.boxes[i].id === targetId) {
        return this.boxesState.boxes[i];
      }
    }
    return null;
  }

  private isInstaboxCooling(): boolean {
    if (this.boxStatus.isCooling === true) {
      return true;
    }
    const cat = this.resolvedCatalogBox();
    if (cat !== null && cat.isCooling) {
      return true;
    }
    const errText = (this.boxStatus.error ?? '') + ' ' + (cat !== null ? cat.lastError : '');
    return /冷却中|machine_cooldown|E_INSTABOX_MACHINE_COOLDOWN/i.test(errText);
  }

  private instaboxCoolingDesc(): string {
    const cat = this.resolvedCatalogBox();
    const sec = (this.boxStatus.retryAfterSeconds ?? 0) > 0
      ? (this.boxStatus.retryAfterSeconds ?? 0)
      : (cat !== null ? cat.retryAfterSeconds : 0);
    if (sec > 0) {
      return RBL($r('app.string.b4_instabox_cooling_retry_sec_fmt'), String(sec));
    }
    const at = (this.boxStatus.retryAt ?? '').trim().length > 0
      ? (this.boxStatus.retryAt ?? '').trim()
      : (cat !== null ? cat.retryAt.trim() : '');
    if (at.length > 0) {
      return RBL($r('app.string.b4_instabox_cooling_retry_at_fmt'), at);
    }
    if (cat !== null && cat.lastError.trim().length > 0) {
      return cat.lastError.trim();
    }
    return RBL($r('app.string.b4_instabox_cooling_generic_desc'));
  }

  private executionBoxBindingSummary(): string {
    const bound = this.boxesState.boundExecutionBoxId;
    if (bound === 'none' || this.isNoBoxMode()) {
      return RBL($r('app.string.no_box_mode_title'));
    }
    if (bound === 'default' || bound.length === 0) {
      for (let i = 0; i < this.boxesState.boxes.length; i++) {
        if (this.boxesState.boxes[i].id === this.boxesState.defaultBoxId) {
          return RBL($r('app.string.b4_exec_box_follow_default_fmt'), this.boxesState.boxes[i].name);
        }
      }
      return RBL($r('app.string.b4_exec_box_follow_default'));
    }
    for (let i = 0; i < this.boxesState.boxes.length; i++) {
      if (this.boxesState.boxes[i].id === bound) {
        return this.boxesState.boxes[i].name + ' (' + this.boxesState.boxes[i].kind.toUpperCase() + ')';
      }
    }
    return bound;
  }

  private buildExecutionBoxOptions(): Array<RokChoiceOption> {
    const opts: Array<RokChoiceOption> = [];
    let defaultName = '';
    for (let i = 0; i < this.boxesState.boxes.length; i++) {
      if (this.boxesState.boxes[i].id === this.boxesState.defaultBoxId) {
        defaultName = this.boxesState.boxes[i].name;
        break;
      }
    }
    opts.push({
      id: 'default',
      title: defaultName.length > 0
        ? RBL($r('app.string.b4_exec_box_follow_default_fmt'), defaultName)
        : RBL($r('app.string.b4_exec_box_follow_default')),
      subtitle: RBL($r('app.string.managed_by_host'))
    });
    for (let i = 0; i < this.boxesState.boxes.length; i++) {
      const b = this.boxesState.boxes[i];
      opts.push({
        id: b.id,
        title: b.name,
        subtitle: b.lastError.length > 0 ? b.lastError : b.kind.toUpperCase(),
        badgeText: b.isCooling ? 'COOLING' : b.kind.toUpperCase()
      });
    }
    opts.push({
      id: 'none',
      title: RBL($r('app.string.no_box_mode_title')),
      subtitle: RBL($r('app.string.no_box_mode_desc')),
      badgeText: 'NO-BOX'
    });
    return opts;
  }

  private async handleSelectExecutionBox(nextBoxId: string): Promise<void> {
    const targetId = this.effectiveAgentId();
    if (targetId.length === 0 || this.switchingBox) {
      return;
    }
    this.switchingBox = true;
    try {
      const core = this.store.requireCore();
      this.boxesState = await core.setBotExecutionBox(targetId, nextBoxId);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b4_exec_box_saved_toast')));
      await this.reloadAll(false, true);
    } catch {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.b4_exec_box_save_failed_toast')), true);
    }
    this.switchingBox = false;
  }

  @Builder
  private buildBoxChoiceSheet(): void {
    RokChoiceSheet({
      multiSelect: false,
      options: this.buildExecutionBoxOptions(),
      selectedIds: [this.boxesState.boundExecutionBoxId || 'default'],
      onSelectSingle: (picked: string) => {
        this.boxPickerOpen = false;
        void this.handleSelectExecutionBox(picked);
      },
      onConfirmMulti: () => {},
      onClose: () => {
        this.boxPickerOpen = false;
      }
    })
  }

  private boundBoxTitle(): string {
    if (this.isNoBoxMode()) {
      return RBL($r('app.string.no_box_mode_title'));
    }
    const customName = (this.boxStatus.boxName ?? '').trim();
    if (customName.length > 0) {
      return customName;
    }
    return RBL($r('app.string.linux_desktop'));
  }

  private boundBoxSubtitle(): string {
    if (this.isNoBoxMode()) {
      return RBL($r('app.string.no_box_mode_desc'));
    }
    const kind = (this.boxStatus.boxKind ?? '').trim();
    if (kind.length > 0 && kind !== 'local') {
      return kind.toUpperCase() + ' | ' + RBL($r('app.string.managed_by_host'));
    }
    return RBL($r('app.string.managed_by_host'));
  }

  private activeViewerUrl(): string {
    if (this.isNoBoxMode()) {
      return '';
    }
    if (!this.store.connection.tailcat && /^https?:\/\//i.test(this.boxStatus.vncUrl)) {
      return this.boxStatus.vncUrl;
    }
    if (this.boxStatus.localViewerUrl.length > 0) {
      return this.boxStatus.localViewerUrl;
    }
    if (!this.store.connection.tailcat && this.boxStatus.vncUrl.length > 0) {
      return this.boxStatus.vncUrl;
    }
    return '';
  }

  private async renewTicketAndReloadViewer(): Promise<void> {
    const targetId = this.effectiveAgentId();
    const now = Date.now();
    if (!this.appeared || targetId.length === 0 || this.renewingTicket || now - this.lastTicketRenewAtMs < 4000) {
      return;
    }
    this.lastTicketRenewAtMs = now;
    this.renewingTicket = true;
    this.statusNotice = RBL($r('app.string.renewing_desktop_ticket'));
    try {
      const fresh = await this.store.requireCore().getForeverBoxViewer(targetId, true);
      this.boxStatus = fresh;
      this.store.ingestBoxStatus(targetId, fresh);
      const nextUrl = this.activeViewerUrl();
      if (nextUrl.length > 0) {
        this.statusNotice = '';
        try {
          this.vncWebController.loadUrl(nextUrl);
        } catch {}
      } else if (fresh.error && fresh.error.length > 0) {
        this.statusNotice = fresh.error;
      }
    } catch (err) {
      this.statusNotice = (err as Error).message || RBL($r('app.string.desktop_stream_interrupted_tap_refresh'));
    } finally {
      this.renewingTicket = false;
    }
  }

  private pendingHandoff(): BoxHandoffView | undefined {
    return this.store.boxHandoffs.get(this.effectiveAgentId());
  }

  private pendingHandoffInstruction(): string {
    return this.pendingHandoff()?.instruction ||
      RBL($r('app.string.complete_action_on_desktop_then_hand_back'));
  }

  private emptyComputersLabel(): string {
    if (this.loading) {
      return RBL($r('app.string.loading'));
    }
    if (this.loadFailed) {
      return RBL($r('app.string.could_not_load_pull_to_retry'));
    }
    return RBL($r('app.string.no_connected_computers'));
  }

  private async pollForeverBoxOnce(): Promise<void> {
    const targetId = this.effectiveAgentId();
    if (!this.appeared || targetId.length === 0) {
      return;
    }
    try {
      const st = await this.store.requireCore().getForeverBoxViewer(targetId, true);
      this.boxStatus = st;
      this.store.ingestBoxStatus(targetId, st);
      if (this.isNoBoxMode()) {
        this.startingBox = false;
        this.viewerOpen = false;
        this.statusNotice = '';
        return;
      }
      if (st.httpCode === 503) {
        this.startingBox = false;
        this.statusNotice = st.error && st.error.length > 0
          ? st.error
          : RBL($r('app.string.box_unavailable_503_title'));
        return;
      }
      if (this.activeViewerUrl().length > 0) {
        this.startingBox = false;
        this.statusNotice = '';
        this.viewerOpen = true;
        return;
      }
      const rawState = (st.state ?? '').toLowerCase();
      if (rawState === 'starting' || rawState === 'booting' || rawState === 'initializing' || this.pollAttempts < 6) {
        this.statusNotice = RBL($r('app.string.starting_linux_desktop'));
        this.scheduleBootPoll();
      } else {
        this.startingBox = false;
        this.statusNotice = st.error && st.error.length > 0
          ? st.error
          : RBL($r('app.string.remote_desktop_is_not_ready_on_host_yet'));
      }
    } catch (err) {
      this.startingBox = false;
      this.statusNotice = (err as Error).message || RBL($r('app.string.could_not_reach_remote_desktop'));
    }
  }

  private async reloadAll(openViewerWhenReady: boolean, fromPullRefresh: boolean): Promise<void> {
    if (this.pollTimer !== -1) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
    if (!openViewerWhenReady && !fromPullRefresh) {
      this.loading = true;
    }
    this.loadFailed = false;
    this.startingBox = openViewerWhenReady;
    this.statusNotice = openViewerWhenReady ? RBL($r('app.string.opening_linux_desktop')) : '';
    const targetId = this.effectiveAgentId();
    try {
      const core = this.store.requireCore();
      try {
        this.computers = await core.listComputers();
      } catch {
        this.computers = [];
        this.loadFailed = true;
      }
      if (targetId.length > 0) {
        void core.getExecutionBoxesState(targetId).then((st: ExecutionBoxesState): void => {
          if (this.appeared) {
            this.boxesState = st;
          }
        }).catch((): void => {});
        const shouldEnsure = openViewerWhenReady || this.pendingHandoff() !== undefined;
        this.boxStatus = await core.getForeverBoxViewer(targetId, shouldEnsure);
        this.store.ingestBoxStatus(targetId, this.boxStatus);
        try {
          const redact = (s: string): string => s.replace(/(ticket|token)(%3D|=)[^&"'\s]+/gi, '$1$2***');
          console.info('[RokVncDiag] chosen=' + redact(this.activeViewerUrl()) +
            ' tailcat=' + String(this.store.connection.tailcat) + ' slot=' + this.boxStatus.slot);
        } catch {}
        if (this.isNoBoxMode()) {
          this.viewerOpen = false;
          this.startingBox = false;
          this.statusNotice = '';
          this.loading = false;
          this.refreshing = false;
          return;
        }
        if (this.boxStatus.httpCode === 503) {
          this.viewerOpen = false;
          this.startingBox = false;
          this.statusNotice = this.boxStatus.error && this.boxStatus.error.length > 0
            ? this.boxStatus.error
            : RBL($r('app.string.box_unavailable_503_title'));
          this.loading = false;
          this.refreshing = false;
          return;
        }
        const autoEnter = openViewerWhenReady || (this.boxStatus.handoffRequestId !== undefined && this.boxStatus.handoffRequestId.length > 0);
        if (autoEnter && this.activeViewerUrl().length > 0) {
          this.statusNotice = '';
          this.viewerOpen = true;
          this.startingBox = false;
          this.loading = false;
          this.refreshing = false;
          return;
        }
        if (openViewerWhenReady) {
          if (this.boxStatus.error && this.boxStatus.error.length > 0) {
            this.statusNotice = this.boxStatus.error;
          } else {
            this.pollAttempts = 0;
            this.scheduleBootPoll();
            this.loading = false;
            this.refreshing = false;
            return;
          }
        }
      }
    } catch (err) {
      this.loadFailed = true;
      if (openViewerWhenReady) {
        this.statusNotice = (err as Error).message || RBL($r('app.string.failed_to_load_desktop_status'));
      }
    }
    this.loading = false;
    this.refreshing = false;
    this.startingBox = false;
  }

  private handleOpenDesktopRow(): void {
    if (this.startingBox || this.isNoBoxMode()) {
      return;
    }
    if (this.activeViewerUrl().length > 0) {
      this.statusNotice = '';
      this.viewerOpen = true;
      return;
    }
    void this.reloadAll(true, false);
  }

  private refreshLiveViewer(): void {
    try {
      this.vncWebController.refresh();
    } catch {}
    void this.reloadAll(true, true);
  }

  private sendVncKeyScript(keySym: string): void {
    try {
      this.vncWebController.runJavaScript(
        `window.postMessage({ type: 'rokbot-vnc-key', key: '${keySym}' }, '*');`
      );
    } catch {}
  }

  @Builder
  private buildDesktopStageView() {
    Column() {
      // iOS RBCanvasStage-aligned 44vp compact stage bar
      Row({ space: 6 }) {
        RokCircleIconButton({
          symbolRes: $r('sys.symbol.chevron_left'),
          buttonSize: 34,
          iconSize: 16,
          bgColor: RokColor.stageButton,
          strokeColor: Color.Transparent,
          onTap: () => {
            this.viewerOpen = false;
          }
        })

        Row() {
          SymbolGlyph($r('sys.symbol.display'))
            .fontSize(15)
            .fontColor([RokColor.textSecondary])
        }
        .width(28)
        .height(28)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.groupedFill)
        .borderRadius(7)
        .margin({ right: 2 })

        Text(this.boundBoxTitle())
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(RokColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        // Live status capsule (1:1 RBCanvasStage self.mark capsule)
        Row({ space: 5 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor('#16A34A')
          Text(RBL($r('app.string.live')))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#16A34A')
        }
        .padding({ left: 8, right: 9, top: 4, bottom: 4 })
        .backgroundColor('#1F16A34A')
        .borderRadius(99)

        RokCircleIconButton({
          symbolRes: $r('sys.symbol.keyboard'),
          buttonSize: 34,
          iconSize: 16,
          bgColor: this.showShortcutBar ? RokColor.accentSoft : RokColor.stageButton,
          strokeColor: Color.Transparent,
          highlighted: this.showShortcutBar,
          onTap: () => {
            this.showShortcutBar = !this.showShortcutBar;
          }
        })

        RokCircleIconButton({
          symbolRes: $r('sys.symbol.arrow_clockwise'),
          buttonSize: 34,
          iconSize: 16,
          bgColor: RokColor.stageButton,
          strokeColor: Color.Transparent,
          onTap: () => {
            this.refreshLiveViewer();
          }
        })

        RokCircleIconButton({
          symbolRes: $r('sys.symbol.xmark'),
          buttonSize: 34,
          iconSize: 16,
          bgColor: RokColor.stageButton,
          strokeColor: Color.Transparent,
          onTap: () => {
            this.onClose();
          }
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .padding({
        left: 10,
        right: 10,
        top: Math.max(8, this.avoidTopVp + 4),
        bottom: 6
      })
      .backgroundColor(RokColor.bgPrimary)

      Row()
        .width('100%')
        .height(0.5)
        .backgroundColor(RokColor.divider)

      if (this.pendingHandoff() !== undefined) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.hand_point_up_tap_fill'))
            .fontSize(17)
            .fontColor([RokColor.warning])
          Text(
            this.pendingHandoff()?.instruction ||
              RBL($r('app.string.complete_sign_in_on_screen_then_tap_hand_bac'))
          )
            .fontSize(12.5)
            .fontColor(RokColor.textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          RokHandBackButton({
            agentId: this.effectiveAgentId(),
            buttonHeight: 32,
            textSize: 12.5,
            onHandedBack: () => this.onClose()
          })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(RokColor.noticeBg)
      }

      if (this.statusNotice.length > 0) {
        Row({ space: 8 }) {
          Text(this.statusNotice)
            .fontSize(12)
            .fontColor(RokColor.warning)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 6, bottom: 6 })
        .backgroundColor(RokColor.warningSoft)
      }

      Stack({ alignContent: Alignment.Bottom }) {
        Web({ src: this.activeViewerUrl(), controller: this.vncWebController })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .onlineImageAccess(true)
          .mixedMode(MixedMode.All)
          .zoomAccess(true)
          .backgroundColor('#0C0E12')
          .onSslErrorEventReceive((event) => {
            if (event && event.handler) {
              if (this.store.connection.allowInsecure) {
                event.handler.handleConfirm();
              } else {
                event.handler.handleCancel();
              }
            }
          })
          .onHttpErrorReceive((event) => {
            if (event && event.response) {
              const code = event.response.getResponseCode();
              if (code === 401) {
                void this.renewTicketAndReloadViewer();
              } else if (code === 503 && event.request && event.request.isMainFrame()) {
                this.viewerOpen = false;
                void this.reloadAll(false, true);
              }
            }
          })
          .onErrorReceive((event) => {
            if (event && event.request && event.request.isMainFrame()) {
              this.statusNotice = RBL($r('app.string.desktop_stream_interrupted_tap_refresh'));
            }
          })
          .width('100%')
          .height('100%')

        if (this.showShortcutBar) {
          Scroll() {
            Row({ space: 6 }) {
              Repeat<VncShortcutKey>(VNC_SHORTCUT_KEYS)
                .each((ri: RepeatItem<VncShortcutKey>) => {
                Text(ri.item.label)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontFamily('monospace')
                  .fontColor('#F5F5F7')
                  .padding({ left: 11, right: 11, top: 7, bottom: 7 })
                  .backgroundColor('#2BFFFFFF')
                  .borderRadius(14)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => this.sendVncKeyScript(ri.item.id))
              })
                .key((item: VncShortcutKey) => item.id)
            }
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .backgroundColor('#CC16181F')
          .backdropBlur(28)
          .borderRadius(20)
          .border({ width: 0.6, color: '#2EFFFFFF' })
          .margin({
            left: 12,
            right: 12,
            bottom: Math.max(12, this.avoidBottomVp + 8)
          })
          .transition(RokHarmonyEffects.inlineCardTransition())
        }
      }
      .width('100%')
      .layoutWeight(1)
      .backgroundColor('#0C0E12')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0C0E12')
  }

  build() {
    if (this.viewerOpen && this.activeViewerUrl().length > 0) {
      this.buildDesktopStageView()
    } else {
      // iOS RBComputers.m UITableViewStyleInsetGrouped + UIRefreshControl layout
      Column() {
        RokPageHeader({
          title: RBL($r('app.string.bot_computer')),
          bottomPadding: 10,
          onBack: () => this.onClose()
        }) {
          RokCircleIconButton({
            iconName: 'refresh',
            buttonSize: 36,
            iconSize: 16,
            loading: this.refreshing,
            onTap: () => {
              this.refreshing = true;
              void this.reloadAll(false, true);
            }
          })
        }

        Refresh({ refreshing: this.refreshing }) {
          Scroll() {
            Column({ space: 22 }) {
              if (this.pendingHandoff() !== undefined) {
                Column({ space: 10 }) {
                  Row({ space: 8 }) {
                    SymbolGlyph($r('sys.symbol.hand_point_up_tap_fill'))
                      .fontSize(18)
                      .fontColor([RokColor.warning])
                    Text(RBL($r('app.string.bot_needs_screen_assistance')))
                      .fontSize(14.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textPrimary)
                      .layoutWeight(1)
                  }
                  Text(this.pendingHandoffInstruction())
                    .fontSize(13)
                    .lineHeight(18.5)
                    .fontColor(RokColor.textSecondary)
                  Row({ space: 10 }) {
                    Button(RBL($r('app.string.open_screen')))
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(13.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.accentText)
                      .backgroundColor(RokColor.accent)
                      .borderRadius(19)
                      .onClick(() => {
                        this.handleOpenDesktopRow();
                      })
                    Row() {
                      RokHandBackButton({
                        agentId: this.effectiveAgentId(),
                        label: RBL($r('app.string.hand_back')),
                        textSize: 13.5,
                        stretch: true,
                        onHandedBack: () => this.onClose()
                      })
                    }
                    .layoutWeight(1)
                  }
                  .width('100%')
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(14)
                .backgroundColor(RokColor.groupedCard)
                .borderRadius(14)
                .border({ width: 1, color: RokColor.warning })
              }

              // Section 1: 你的电脑 / Your computers (RBComputers.m section 0)
              Column({ space: 7 }) {
                Text(RBL($r('app.string.your_computers')))
                  .fontSize(13)
                  .fontColor(RokColor.textSecondary)
                  .padding({ left: 16, right: 16 })

                Column() {
                  if (this.computers.length === 0) {
                    Row({ space: 14 }) {
                      SymbolGlyph($r('sys.symbol.matebook'))
                        .fontSize(22)
                        .fontColor([RokColor.textSecondary])

                      Text(this.emptyComputersLabel())
                        .fontSize(16)
                        .fontColor(RokColor.textSecondary)
                        .layoutWeight(1)
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 54 })
                    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  } else {
                    Repeat<ConnectedComputerItem>(this.computers)
                      .each((ri: RepeatItem<ConnectedComputerItem>) => {
                      Column() {
                        Row({ space: 14 }) {
                          SymbolGlyph($r('sys.symbol.matebook'))
                            .fontSize(22)
                            .fontColor([RokColor.textPrimary])

                          Column({ space: 2 }) {
                            Text(ri.item.label || RBL($r('app.string.computer')))
                              .fontSize(16)
                              .fontWeight(FontWeight.Regular)
                              .fontColor(RokColor.textPrimary)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })

                            Text(
                              (ri.item.connected ? RBL($r('app.string.connected')) : RBL($r('app.string.disconnected'))) +
                              ' | ' +
                              (ri.item.capabilitiesText || RBL($r('app.string.commands_and_files')))
                            )
                              .fontSize(13)
                              .fontColor(RokColor.textSecondary)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)

                          Row()
                            .width(8)
                            .height(8)
                            .borderRadius(4)
                            .backgroundColor(ri.item.connected ? '#16A34A' : RokColor.textTertiary)
                        }
                        .width('100%')
                        .constraintSize({ minHeight: 58 })
                        .padding({ left: 16, right: 16, top: 10, bottom: 10 })

                        if (ri.index < this.computers.length - 1) {
                          Row()
                            .width('100%')
                            .height(0.5)
                            .backgroundColor(RokColor.divider)
                            .margin({ left: 52 })
                        }
                      }
                      .width('100%')
                    })
                      .key((pc: ConnectedComputerItem) => pc.id + '_' + pc.label + '_' + (pc.connected ? '1' : '0') + '_' + this.appLanguage)
                  }
                }
                .width('100%')
                .backgroundColor(RokColor.groupedCard)
                .borderRadius(12)
                .clip(true)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')

              // Section 2: Bot 的远程电脑 / Remote computer (RBComputers.m section 1)
              Column({ space: 7 }) {
                Text(RBL($r('app.string.remote_computer')))
                  .fontSize(13)
                  .fontColor(RokColor.textSecondary)
                  .padding({ left: 16, right: 16 })

                Column() {
                  Row({ space: 14 }) {
                    if (this.isNoBoxMode()) {
                      RokIcon({ name: 'cpu', iconSize: 22, color: RokColor.textSecondary })
                    } else {
                      SymbolGlyph($r('sys.symbol.display'))
                        .fontSize(22)
                        .fontColor([RokColor.textPrimary])
                    }

                    Column({ space: 2 }) {
                      Text(this.boundBoxTitle())
                        .fontSize(16)
                        .fontWeight(FontWeight.Regular)
                        .fontColor(RokColor.textPrimary)

                      Text(this.boundBoxSubtitle())
                        .fontSize(13)
                        .fontColor(RokColor.textSecondary)
                        .lineHeight(18)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    if (this.isNoBoxMode()) {
                      RokStatusBadge({ text: 'No-Box', tone: 'neutral', compact: true })
                    } else if (this.startingBox) {
                      Row({ space: 6 }) {
                        LoadingProgress()
                          .width(16)
                          .height(16)
                          .color(RokColor.textSecondary)
                        Text(RBL($r('app.string.starting')))
                          .fontSize(13)
                          .fontColor(RokColor.textSecondary)
                      }
                    } else if (this.effectiveAgentId().length > 0) {
                      Row({ space: 6 }) {
                        if (this.boxStatus.running || this.activeViewerUrl().length > 0) {
                          RokStatusBadge({
                            text: RBL($r('app.string.running')),
                            iconName: 'bolt',
                            tone: 'success',
                            pulse: true,
                            compact: true
                          })
                        } else {
                          Text(RBL($r('app.string.open')))
                            .fontSize(14)
                            .fontColor(RokColor.textSecondary)
                        }

                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(14)
                          .fontColor([RokColor.textTertiary])
                      }
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 58 })
                  .padding({ left: 16, right: 14, top: 10, bottom: 10 })
                  .clickEffect(this.isNoBoxMode() ? null : RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    this.handleOpenDesktopRow();
                  })
                }
                .width('100%')
                .backgroundColor(RokColor.groupedCard)
                .borderRadius(12)
                .clip(true)

                if (this.effectiveAgentId().length > 0 && (this.boxesState.available || this.store.canConfigureModels())) {
                  Column() {
                    Row({ space: 12 }) {
                      RokIcon({ name: 'layers', iconSize: 19, color: RokColor.textSecondary })
                      Column({ space: 2 }) {
                        Text(RBL($r('app.string.b4_exec_box_section')))
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                        Text(this.executionBoxBindingSummary())
                          .fontSize(15)
                          .fontColor(RokColor.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      if (this.switchingBox) {
                        LoadingProgress().width(16).height(16).color(RokColor.blueAccent)
                      } else if (this.store.canConfigureModels()) {
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(14)
                          .fontColor([RokColor.textTertiary])
                      }
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 54 })
                    .padding({ left: 16, right: 14, top: 10, bottom: 10 })
                    .clickEffect(this.store.canConfigureModels() ? RokHarmonyEffects.tactileLight() : null)
                    .onClick(() => {
                      if (this.store.canConfigureModels()) {
                        RokHarmonyEffects.hapticTap();
                        this.boxPickerOpen = true;
                      }
                    })
                  }
                  .width('100%')
                  .backgroundColor(RokColor.groupedCard)
                  .borderRadius(12)
                  .clip(true)
                }

                if (this.isInstaboxCooling()) {
                  Column({ space: 8 }) {
                    Row({ space: 8 }) {
                      SymbolGlyph($r('sys.symbol.clock_fill'))
                        .fontSize(16)
                        .fontColor([RokColor.blueAccent])
                        .symbolEffect(new PulseSymbolEffect(), true)
                      Text(RBL($r('app.string.b4_instabox_cooling_title')))
                        .fontSize(13.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(RokColor.textPrimary)
                        .layoutWeight(1)
                      RokCircleIconButton({
                        iconName: 'refresh',
                        buttonSize: 30,
                        iconSize: 14,
                        bgColor: RokColor.groupedFill,
                        strokeColor: Color.Transparent,
                        onTap: () => {
                          void this.reloadAll(false, true);
                        }
                      })
                    }
                    Text(this.instaboxCoolingDesc())
                      .fontSize(12.5)
                      .fontColor(RokColor.textSecondary)
                      .lineHeight(18)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                  .padding(12)
                  .backgroundColor(RokColor.groupedCard)
                  .borderRadius(12)
                  .border({ width: 0.8, color: RokColor.blueAccent })
                  .transition(RokHarmonyEffects.inlineCardTransition())
                } else if (this.boxStatus.httpCode === 503) {
                  Column({ space: 8 }) {
                    Row({ space: 8 }) {
                      SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
                        .fontSize(16)
                        .fontColor([RokColor.warning])
                      Text(RBL($r('app.string.box_unavailable_503_title')))
                        .fontSize(13.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(RokColor.textPrimary)
                        .layoutWeight(1)
                      RokCircleIconButton({
                        iconName: 'refresh',
                        buttonSize: 30,
                        iconSize: 14,
                        bgColor: RokColor.groupedFill,
                        strokeColor: Color.Transparent,
                        onTap: () => {
                          void this.reloadAll(true, true);
                        }
                      })
                    }
                    if (this.statusNotice.length > 0) {
                      Text(this.statusNotice)
                        .fontSize(12.5)
                        .fontColor(RokColor.textSecondary)
                        .lineHeight(18)
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                  .padding(12)
                  .backgroundColor(RokColor.groupedCard)
                  .borderRadius(12)
                  .border({ width: 0.8, color: RokColor.warning })
                  .transition(RokHarmonyEffects.inlineCardTransition())
                } else if (this.statusNotice.length > 0) {
                  Text(this.statusNotice)
                    .fontSize(12)
                    .fontColor(this.startingBox ? RokColor.textSecondary : RokColor.warning)
                    .lineHeight(17)
                    .padding({ left: 16, right: 16, top: 2 })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')

              // Section 3: Host Connection Speedtest (/local/speedtest/*)
              ConnectionSpeedtestCard()
            }
            .width('100%')
            .padding({
              left: 16,
              right: 16,
              top: 8,
              bottom: Math.max(28, this.avoidBottomVp + 20)
            })
          }
          .align(Alignment.Top)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
        }
        .onRefreshing(() => {
          this.refreshing = true;
          void this.reloadAll(false, true);
        })
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor(RokColor.groupedBg)
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet(this.boxPickerOpen, this.buildBoxChoiceSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: true,
        title: {
          title: RBL($r('app.string.b4_exec_box_switch_title'))
        },
        preferType: SheetType.CENTER,
        backgroundColor: RokColor.bgSecondary,
        onDisappear: () => {
          this.boxPickerOpen = false;
        }
      })
    }
  }
}
