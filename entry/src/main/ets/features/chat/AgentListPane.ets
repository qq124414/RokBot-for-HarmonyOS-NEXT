import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { curves } from '@kit.ArkUI';
import { RokAgentSummary, TransportState } from '@rokbot/core';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatActivityTime, RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokIcon } from '../../components/common/RokIcon';
import { RokLogoMark } from '../../components/common/RokLogoMark';
import { RokMarkdownPreviewText } from '../../components/markdown/RokMarkdownView';

const LIST_ARRANGEMENT_PREF = 'rokbot_list_arrangement_v1';

interface AgentListSectionGroup {
  id: string;
  title: Resource;
  items: Array<RokAgentSummary>;
}

@ComponentV2
struct RokConversationRow {
  @Param @Require agent: RokAgentSummary;
  @Param isSelected: boolean = false;
  @Param appLanguage: string = 'system';
  @Event onSelectAgent: (agentId: string) => void = () => {};


  private pendingBadgeText(): string {
    const _lang = this.appLanguage;
    const kind = this.agent.pendingActionKind ?? '';
    if (kind === 'handoff') {
      return RBL($r('app.string.screen'));
    }
    if (this.agent.awaitingApproval || kind === 'approval') {
      return RBL($r('app.string.approval'));
    }
    if (kind === 'question') {
      return RBL($r('app.string.reply'));
    }
    return '';
  }

  private activeProgressBadgeText(): string {
    const _lang = this.appLanguage;
    if (this.pendingBadgeText().length > 0) {
      return '';
    }
    if (this.agent.running) {
      return RBL($r('app.string.running_badge'));
    }
    if (this.agent.backgroundRunning === true) {
      return RBL($r('app.string.background_badge'));
    }
    return '';
  }

  private previewDisplayText(): string {
    const _lang = this.appLanguage;
    if (this.agent.lastMessagePreview.length > 0) {
      return this.agent.lastMessagePreview;
    }
    if (this.agent.title.length > 0) {
      return this.agent.title;
    }
    return RBL($r('app.string.tap_to_start_chatting'));
  }

  build() {
    Row({ space: 14 }) {
      RokAvatar({
        agentId: this.agent.id,
        name: this.agent.name,
        avatarDataUrl: this.agent.avatarDataUrl,
        avatarUrl: this.agent.avatarUrl,
        avatarColor: this.agent.avatarColor,
        avatarShape: this.agent.avatarShape,
        isGroup: this.agent.isGroup,
        memberIds: this.agent.memberIds,
        running: this.agent.running || this.agent.backgroundRunning === true,
        avatarSize: 48
      })

      Column({ space: 4 }) {
        Row({ space: 8 }) {
          Text(this.agent.name || (this.appLanguage.length >= 0 ? RBL($r('app.string.untitled_bot')) : ''))
            .fontSize(17)
            .fontWeight(this.agent.unreadCount > 0 ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(RokColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Text(this.appLanguage.length >= 0 ? formatActivityTime(this.agent.updatedAtMs) : '')
            .fontSize(14)
            .fontColor(RokColor.textSecondary)
        }
        .width('100%')

        Row({ space: 6 }) {
          if (this.pendingBadgeText().length > 0) {
            Text(this.pendingBadgeText())
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.warning)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor(RokColor.warningSoft)
              .borderRadius(6)
          } else if (this.activeProgressBadgeText().length > 0) {
            Text(this.activeProgressBadgeText())
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.blueAccent)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor(RokColor.blueTint)
              .borderRadius(6)
          }
          RokMarkdownPreviewText({
            text: this.previewDisplayText(),
            fontSizeFp: 15,
            maxLines: 1,
            textColor: RokColor.textSecondary,
            boldColor: RokColor.textPrimary
          })
            .layoutWeight(1)

          if (this.agent.unreadCount > 0) {
            Text(this.agent.unreadCount > 99 ? '99+' : String(this.agent.unreadCount))
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .backgroundColor(RokColor.blueAccent)
              .borderRadius(10)
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 13, bottom: 13 })
    .backgroundColor(this.isSelected ? RokColor.accentSoft : Color.Transparent)
    .borderRadius(12)
    .clickEffect(RokHarmonyEffects.tactileLight())
    .onClick(() => this.onSelectAgent(this.agent.id))
  }
}

@ComponentV2
export struct AgentListPane {
  @Param agents: Array<RokAgentSummary> = [];
  @Param activeAgentId: string = '';
  @Param hostName: string = 'RokBot';
  @Param userName: string = 'RokBot User';
  @Param userAvatarDataUrl: string = '';
  @Param transportState: TransportState = 'online';
  @Param isCompactPhone: boolean = true;
  @Param needsModel: boolean = false;

  @Local groupedArrangement: boolean = false;
  @Local collapsedGroupIds: Array<string> = [];
  @Local isRefreshing: boolean = false;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  private readonly store: RokAppStore = RokAppStore.getInstance();

  @Event onSelectAgent: (agentId: string) => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onOpenSheet: (sheet: ActiveSheetKind) => void = () => {};
  @Event onTogglePin: (agent: RokAgentSummary) => void = () => {};
  @Event onDeleteAgent: (agent: RokAgentSummary) => void = () => {};

  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get appLanguage(): string { return this.ui.appLanguage; }
  private get liveDark(): boolean { return this.ui.effectiveDark; }

  @Builder
  private buildGroupSectionHeader(grp: AgentListSectionGroup) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(11)
        .fontColor([RokColor.textTertiary])
        .rotate({ angle: this.isGroupCollapsed(grp.id) ? 0 : 90 })
        .animation({ curve: curves.springMotion(0.24, 0.88) })

      Text(RBL(grp.title))
        .fontSize(12.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.textSecondary)

      Text(String(grp.items.length))
        .fontSize(11.5)
        .fontColor(RokColor.textTertiary)

      Blank()
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 5 })
    .backgroundColor(RokColor.bgSidebar)
    .clickEffect(RokHarmonyEffects.tactileLight())
    .onClick(() => {
      this.toggleGroupCollapse(grp.id);
    })
  }

  aboutToAppear(): void {
    void this.loadListArrangement();
  }

  private async loadListArrangement(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.Context;
      const pref = await preferences.getPreferences(ctx, LIST_ARRANGEMENT_PREF);
      this.groupedArrangement = Boolean(await pref.get('grouped', false));
      const rawCollapsed = String(await pref.get('collapsedJson', '[]'));
      const parsed = JSON.parse(rawCollapsed) as Array<string>;
      const valid: Array<string> = [];
      for (let i = 0; i < parsed.length; i++) {
        if (typeof parsed[i] === 'string' && parsed[i].length > 0) {
          valid.push(parsed[i]);
        }
      }
      this.collapsedGroupIds = valid;
    } catch {}
  }

  private async persistListArrangement(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.Context;
      const pref = await preferences.getPreferences(ctx, LIST_ARRANGEMENT_PREF);
      await pref.put('grouped', this.groupedArrangement);
      await pref.put('collapsedJson', JSON.stringify(this.collapsedGroupIds));
      await pref.flush();
    } catch {}
  }

  private toggleGroupedArrangement(): void {
    this.groupedArrangement = !this.groupedArrangement;
    void this.persistListArrangement();
    try {
      this.getUIContext().getPromptAction().showToast({
        message: this.groupedArrangement
          ? RBL($r('app.string.chats_needs_attention_in_progress_unread_rea'))
          : RBL($r('app.string.chats_default_order'))
      });
    } catch {}
  }

  private isGroupCollapsed(groupId: string): boolean {
    for (let i = 0; i < this.collapsedGroupIds.length; i++) {
      if (this.collapsedGroupIds[i] === groupId) {
        return true;
      }
    }
    return false;
  }

  private toggleGroupCollapse(groupId: string): void {
    const next: Array<string> = [];
    let existed = false;
    for (let i = 0; i < this.collapsedGroupIds.length; i++) {
      if (this.collapsedGroupIds[i] === groupId) {
        existed = true;
      } else {
        next.push(this.collapsedGroupIds[i]);
      }
    }
    if (!existed) {
      next.push(groupId);
    }
    this.collapsedGroupIds = next;
    void this.persistListArrangement();
  }


  private agentRenderKey(ag: RokAgentSummary): string {
    return ag.id + '::' + ag.name;
  }

  private statusDotColor(): ResourceColor {
    if (this.transportState === 'online') {
      return RokColor.success;
    }
    if (this.transportState === 'connecting' || this.transportState === 'reconnecting') {
      return RokColor.warning;
    }
    return RokColor.danger;
  }

  private pinnedAgents(): Array<RokAgentSummary> {
    const out: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      if (this.agents[i].pinned) {
        out.push(this.agents[i]);
      }
    }
    return out;
  }

  private unpinnedAgents(): Array<RokAgentSummary> {
    const out: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      if (!this.agents[i].pinned) {
        out.push(this.agents[i]);
      }
    }
    out.sort((a: RokAgentSummary, b: RokAgentSummary): number => b.updatedAtMs - a.updatedAtMs);
    return out;
  }

  private isPendingAttention(ag: RokAgentSummary): boolean {
    if (ag.awaitingApproval) {
      return true;
    }
    const kind = ag.pendingActionKind ?? '';
    return kind === 'handoff' || kind === 'approval' || kind === 'question';
  }

  private arrangedSectionGroups(): Array<AgentListSectionGroup> {
    const pendingList: Array<RokAgentSummary> = [];
    const runningList: Array<RokAgentSummary> = [];
    const unreadList: Array<RokAgentSummary> = [];
    const readList: Array<RokAgentSummary> = [];
    const sorted: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      sorted.push(this.agents[i]);
    }
    sorted.sort((a: RokAgentSummary, b: RokAgentSummary): number => b.updatedAtMs - a.updatedAtMs);
    for (let i = 0; i < sorted.length; i++) {
      const ag = sorted[i];
      if (this.isPendingAttention(ag)) {
        pendingList.push(ag);
      } else if (ag.running || ag.backgroundRunning === true) {
        runningList.push(ag);
      } else if (ag.unreadCount > 0) {
        unreadList.push(ag);
      } else {
        readList.push(ag);
      }
    }
    const groups: Array<AgentListSectionGroup> = [];
    if (pendingList.length > 0) {
      groups.push({ id: 'rokbot:pending', title: $r('app.string.list_group_pending'), items: pendingList });
    }
    if (runningList.length > 0) {
      groups.push({ id: 'rokbot:running', title: $r('app.string.list_group_running'), items: runningList });
    }
    if (unreadList.length > 0) {
      groups.push({ id: 'rokbot:unread', title: $r('app.string.list_group_unread'), items: unreadList });
    }
    if (readList.length > 0) {
      groups.push({ id: 'rokbot:read', title: $r('app.string.list_group_read'), items: readList });
    }
    return groups;
  }

  private promptDeleteAgent(agent: RokAgentSummary): void {
    this.getUIContext().showAlertDialog({
      title: agent.isGroup ? RBL($r('app.string.delete_group_chat')) : RBL($r('app.string.delete_bot')),
      message: RBL($r('app.string.delete_x_and_its_conversation_this_cannot_be'), agent.name),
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
          this.onDeleteAgent(agent);
        }
      }
    });
  }

  @Builder
  private buildSwipeMenu(agent: RokAgentSummary) {
    Row({ space: 6 }) {
      Row() {
        RokIcon({ name: 'pin', iconSize: 16, color: '#FFFFFF' })
      }
      .width(44)
      .height(56)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.blueAccent)
      .borderRadius(14)
      .onClick(() => this.onTogglePin(agent))

      Row() {
        RokIcon({ name: 'trash', iconSize: 16, color: '#FFFFFF' })
      }
      .width(44)
      .height(56)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.danger)
      .borderRadius(14)
      .onClick(() => this.promptDeleteAgent(agent))
    }
    .padding({ left: 8, right: 8 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        // Official iOS / Android Phone Top Bar:
        // Top-left 44vp round floating account avatar button; top-right 44vp sort bell + 44vp "+" button.
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.BottomEnd }) {
            Row() {
              RokAvatar({
                name: this.userName || this.hostName,
                avatarDataUrl: this.userAvatarDataUrl,
                isUser: true,
                avatarSize: 40
              })
            }
            .width(44)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(RokColor.glassFloating)
            .backdropBlur(36)
            .borderRadius(22)
            .border({ width: 0.6, color: RokColor.glassBorder })
            .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })

            Row()
              .width(10)
              .height(10)
              .borderRadius(5)
              .backgroundColor(this.statusDotColor())
              .border({ width: 1.5, color: RokColor.bgPrimary })
          }
          .width(44)
          .height(44)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => this.onOpenSheet('connection'))

          Blank()

          // Activity Order Copper-Bell Toggle (44x44 floating glass circle — switches 4-group smart arrangement)
          Row() {
            RokIcon({
              name: 'bell',
              iconSize: 19,
              color: this.groupedArrangement ? RokColor.blueAccent : RokColor.textSecondary,
              weight: this.groupedArrangement ? FontWeight.Medium : FontWeight.Regular
            })
          }
          .width(44)
          .height(44)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.groupedArrangement ? RokColor.accentSoft : RokColor.glassFloating)
          .backdropBlur(36)
          .borderRadius(22)
          .border({ width: 0.6, color: RokColor.glassBorder })
          .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.toggleGroupedArrangement();
          })

          // New Bot / Group "+" Button (44x44 floating glass circle)
          Row() {
            RokIcon({ name: 'plus', iconSize: 21, color: RokColor.textPrimary, weight: FontWeight.Medium })
          }
          .width(44)
          .height(44)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.glassFloating)
          .backdropBlur(36)
          .borderRadius(22)
          .border({ width: 0.6, color: RokColor.glassBorder })
          .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => this.onOpenSheet('newChat'))
        }
        .width('100%')
        .padding({
          left: 12,
          right: 12,
          top: Math.max(8, this.avoidTopVp + 6),
          bottom: 6
        })

        // HarmonyOS Native Reconnecting / Offline Banner
        if (this.transportState !== 'online') {
          Row({ space: 8 }) {
            if (this.transportState === 'connecting' || this.transportState === 'reconnecting') {
              LoadingProgress().width(16).height(16).color(RokColor.warning)
            } else {
              SymbolGlyph($r('sys.symbol.wifi_slash'))
                .fontSize(15)
                .fontColor([RokColor.danger])
            }
            Text(
              this.transportState === 'unauthorized'
                ? RBL($r('app.string.device_authorization_expired_pair_again'))
                : (this.transportState === 'connecting' || this.transportState === 'reconnecting')
                  ? RBL($r('app.string.reconnecting_to_host'))
                  : RBL($r('app.string.disconnected_from_host'))
            )
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.textPrimary)
              .layoutWeight(1)

            Text(this.transportState === 'unauthorized' ? RBL($r('app.string.settings')) : RBL($r('app.string.retry')))
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(RokColor.accent)
              .borderRadius(12)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                if (this.transportState === 'unauthorized') {
                  this.onOpenSheet('connection');
                } else {
                  this.onReconnect();
                }
              })
          }
          .width('92%')
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .margin({ bottom: 6 })
          .backgroundColor(RokColor.warningSoft)
          .borderRadius(16)
          .transition(RokHarmonyEffects.inlineCardTransition())
        }

        // Non-blocking needsModel onboarding card (RBModels / ModelsActivity parity)
        if (this.needsModel) {
          Row({ space: 10 }) {
            RokIcon({ name: 'cpu', iconSize: 18, color: RokColor.warning })
            Column({ space: 2 }) {
              Text(RBL($r('app.string.model_not_configured')))
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
              Text(RBL($r('app.string.tap_to_configure_a_model_provider')))
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textSecondary })
          }
          .width('92%')
          .padding(12)
          .margin({ bottom: 6 })
          .backgroundColor(RokColor.warningSoft)
          .borderRadius(16)
          .onClick(() => this.onOpenSheet('models'))
        }

        if (this.agents.length === 0) {
          Column({ space: 12 }) {
            RokLogoMark({ logoSize: 60 })
            Text(RBL($r('app.string.no_conversations_yet')))
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.textPrimary)
            Text(RBL($r('app.string.tap_above_to_create_a_bot_or_group')))
              .fontSize(14)
              .fontColor(RokColor.textSecondary)
            Button(RBL($r('app.string.new_chat')))
              .height(42)
              .padding({ left: 22, right: 22 })
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
              .backgroundColor(RokColor.accent)
              .borderRadius(21)
              .onClick(() => this.onOpenSheet('newChat'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: 64 })
        } else {
          Refresh({ refreshing: this.isRefreshing }) {
            List({ space: 2 }) {
              if (this.groupedArrangement) {
                // Official 4-Group Arrangement with native HarmonyOS sticky ListItemGroup headers
                Repeat<AgentListSectionGroup>(this.arrangedSectionGroups())
                  .each((grpItem: RepeatItem<AgentListSectionGroup>) => {
                  ListItemGroup({ header: this.buildGroupSectionHeader(grpItem.item), space: 2 }) {
                    if (!this.isGroupCollapsed(grpItem.item.id)) {
                      Repeat<RokAgentSummary>(grpItem.item.items)
                        .each((ri: RepeatItem<RokAgentSummary>) => {
                          ListItem() {
                            RokConversationRow({
                              agent: ri.item,
                              isSelected: !this.isCompactPhone && ri.item.id === this.activeAgentId,
                              appLanguage: this.appLanguage,
                              onSelectAgent: (aid: string) => this.onSelectAgent(aid)
                            })
                          }
                          .swipeAction({
                            end: {
                              builder: () => {
                                this.buildSwipeMenu(ri.item);
                              }
                            }
                          })
                        })
                        .key((agent: RokAgentSummary) => grpItem.item.id + '::' + this.agentRenderKey(agent))
                        .virtualScroll({
                          totalCount: grpItem.item.items.length,
                          reusable: true,
                          memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
                        })
                    }
                  }
                })
                  .key((grp: AgentListSectionGroup) => grp.id + '::' + String(grp.items.length) + '::' + (this.isGroupCollapsed(grp.id) ? '1' : '0') + '::' + this.appLanguage)
              } else {
                // Official 3-Column Pinned Bots Grid (android.css .sand-pinned-grid: 76vp avatars, 3 per row)
                if (this.pinnedAgents().length > 0) {
                  ListItem() {
                    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                      Repeat<RokAgentSummary>(this.pinnedAgents())
                        .each((pinItem: RepeatItem<RokAgentSummary>) => {
                        Column({ space: 6 }) {
                          Stack({ alignContent: Alignment.TopEnd }) {
                            RokAvatar({
                              agentId: pinItem.item.id,
                              name: pinItem.item.name,
                              avatarDataUrl: pinItem.item.avatarDataUrl,
                              avatarUrl: pinItem.item.avatarUrl,
                              avatarColor: pinItem.item.avatarColor,
                              avatarShape: pinItem.item.avatarShape,
                              isGroup: pinItem.item.isGroup,
                              memberIds: pinItem.item.memberIds,
                              running: pinItem.item.running || pinItem.item.backgroundRunning === true,
                              avatarSize: 74
                            })
                            if (pinItem.item.unreadCount > 0) {
                              Text(pinItem.item.unreadCount > 99 ? '99+' : String(pinItem.item.unreadCount))
                                .fontSize(11)
                                .fontWeight(FontWeight.Bold)
                                .fontColor('#FFFFFF')
                                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                                .backgroundColor(RokColor.blueAccent)
                                .borderRadius(10)
                                .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
                            }
                          }
                          Text(pinItem.item.name || 'Bot')
                            .fontSize(14)
                            .fontColor(RokColor.textSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .textAlign(TextAlign.Center)
                        }
                        .width('33.33%')
                        .padding({ top: 8, bottom: 10, left: 6, right: 6 })
                        .alignItems(HorizontalAlign.Center)
                        .renderGroup(true)
                        .clickEffect(RokHarmonyEffects.tactileLight())
                        .onClick(() => this.onSelectAgent(pinItem.item.id))
                      })
                        .key((pinned: RokAgentSummary) =>
                          'pin_' + this.agentRenderKey(pinned) + '::' + String(pinned.unreadCount) + '::' +
                          (pinned.running ? '1' : '0') + '::' + (pinned.backgroundRunning ? '1' : '0') + '::' +
                          pinned.avatarShape + '::' + pinned.avatarColor + '::' +
                          pinned.avatarUrl + '::' + String(pinned.avatarDataUrl.length) + '::' + (this.liveDark ? 'd' : 'l')
                        )
                    }
                    .width('100%')
                    .padding({ top: 4, bottom: 8 })
                  }
                }

                // Official Conversation Rows (48vp avatar, 17fp name, 15fp preview & activity time)
                Repeat<RokAgentSummary>(this.unpinnedAgents())
                  .each((ri: RepeatItem<RokAgentSummary>) => {
                    ListItem() {
                      RokConversationRow({
                        agent: ri.item,
                        isSelected: !this.isCompactPhone && ri.item.id === this.activeAgentId,
                        appLanguage: this.appLanguage,
                        onSelectAgent: (aid: string) => this.onSelectAgent(aid)
                      })
                    }
                    .swipeAction({
                      end: {
                        builder: () => {
                          this.buildSwipeMenu(ri.item);
                        }
                      }
                    })
                  })
                  .key((agent: RokAgentSummary) => this.agentRenderKey(agent))
                  .virtualScroll({
                    totalCount: this.unpinnedAgents().length,
                    reusable: true,
                    memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
                  })
              }
            }
            .sticky(StickyStyle.Header)
            .cachedCount(6)
            .width('100%')
            .height('100%')
            .padding({
              left: 8,
              right: 8,
              top: 2,
              bottom: Math.max(76, this.avoidBottomVp + 68)
            })
            .scrollBar(BarState.Off)
          }
          .width('100%')
          .layoutWeight(1)
          .onRefreshing(() => {
            this.isRefreshing = true;
            void this.store.refreshAgents().finally(() => {
              this.isRefreshing = false;
            });
          })
        }
      }
      .width('100%')
      .height('100%')

      // Official Bottom Floating Bar (android.css lines 280-346):
      // Bottom-left 44vp Connect Apps button + Bottom full-width 44vp Search glass pill!
      Row({ space: 8 }) {
        Row() {
          RokIcon({ name: 'grid', iconSize: 19, color: RokColor.textPrimary })
        }
        .width(44)
        .height(44)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.glassFloating)
        .backdropBlur(36)
        .borderRadius(22)
        .border({ width: 0.6, color: RokColor.glassBorder })
        .shadow({ radius: 18, color: RokColor.glassShadow, offsetX: 0, offsetY: 4 })
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => this.onOpenSheet('connectors'))

        Row({ space: 8 }) {
          RokIcon({ name: 'search', iconSize: 18, color: RokColor.textPrimary, weight: FontWeight.Medium })
          Text(RBL($r('app.string.search')))
            .fontSize(16)
            .fontColor(RokColor.textSecondary)
            .layoutWeight(1)
        }
        .layoutWeight(1)
        .height(44)
        .padding({ left: 16, right: 16 })
        .alignItems(VerticalAlign.Center)
        .backgroundColor(RokColor.glassFloating)
        .backdropBlur(36)
        .borderRadius(22)
        .border({ width: 0.6, color: RokColor.glassBorder })
        .shadow({ radius: 18, color: RokColor.glassShadow, offsetX: 0, offsetY: 4 })
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => this.onOpenSheet('search'))
      }
      .width('100%')
      .padding({
        left: 12,
        right: 12,
        bottom: Math.max(12, this.avoidBottomVp + 8)
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgSidebar)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
