import { CreateGroupDraft, RokAgentSummary } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokBotAvatar, RokBotListRow } from '../../components/common/RokBotComponents';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';

const MAX_GROUP_BOTS = 6;
const MAX_GROUP_NAME_LEN = 72;

export function buildDesktopAlignedGroupName(memberNames: Array<string>, userName: string): string {
  const names: Array<string> = [];
  for (let i = 0; i < memberNames.length; i++) {
    const clean = memberNames[i].trim();
    if (clean.length > 0) {
      names.push(clean);
    }
  }
  if (userName.trim().length > 0 && names.length === 0) {
    names.push(userName.trim());
  }
  const joined = names.join('、');
  if (joined.length <= MAX_GROUP_NAME_LEN) {
    return joined;
  }
  return joined.substring(0, MAX_GROUP_NAME_LEN - 1) + '…';
}

@Builder
export function GroupCreateRouteBuilder(): void {
  RokRouteDestination({ routeName: 'groupCreate' }) {
    GroupCreateRouteView()
  }
}

@ComponentV2
struct GroupCreateRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    GroupCreateSheet({
      agents: this.store.agents,
      onGroupCreated: (gid: string) => {
        this.ws.resetToChatRoute(gid);
      },
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct GroupCreateSheet {
  @Param agents: Array<RokAgentSummary> = [];
  @Event onGroupCreated: (groupId: string) => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local recipientQuery: string = '';
  @Local selectedIds: Array<string> = [];
  @Local inlineNewNames: Array<string> = [];
  @Local initialPrompt: string = '';
  @Local creating: boolean = false;
  @Local errorText: string = '';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get keyboardHeightVp(): number { return this.ui.keyboardHeightVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();


  private totalSelectedCount(): number {
    return this.selectedIds.length + this.inlineNewNames.length;
  }

  private isAgentSelected(id: string): boolean {
    for (let i = 0; i < this.selectedIds.length; i++) {
      if (this.selectedIds[i] === id) {
        return true;
      }
    }
    return false;
  }

  private candidateBots(): Array<RokAgentSummary> {
    const q = this.recipientQuery.trim().toLowerCase();
    const out: Array<RokAgentSummary> = [];
    for (let i = 0; i < this.agents.length; i++) {
      const ag = this.agents[i];
      if (ag.isGroup) {
        continue;
      }
      if (q.length === 0 || ag.name.toLowerCase().indexOf(q) >= 0) {
        out.push(ag);
      }
    }
    return out;
  }

  private canOfferInlineNewBot(): boolean {
    const trimmed = this.recipientQuery.trim();
    if (trimmed.length === 0 || this.totalSelectedCount() >= MAX_GROUP_BOTS) {
      return false;
    }
    for (let i = 0; i < this.inlineNewNames.length; i++) {
      if (this.inlineNewNames[i].toLowerCase() === trimmed.toLowerCase()) {
        return false;
      }
    }
    return true;
  }

  private toggleExistingBot(id: string): void {
    const next: Array<string> = [];
    let removed = false;
    for (let i = 0; i < this.selectedIds.length; i++) {
      if (this.selectedIds[i] === id) {
        removed = true;
      } else {
        next.push(this.selectedIds[i]);
      }
    }
    if (!removed && this.totalSelectedCount() < MAX_GROUP_BOTS) {
      next.push(id);
    }
    this.selectedIds = next;
  }

  private addInlineNewBot(): void {
    const name = this.recipientQuery.trim();
    if (name.length === 0 || this.totalSelectedCount() >= MAX_GROUP_BOTS) {
      return;
    }
    this.inlineNewNames = this.inlineNewNames.concat([name]);
    this.recipientQuery = '';
  }

  private removeInlineNewBot(idx: number): void {
    const next: Array<string> = [];
    for (let i = 0; i < this.inlineNewNames.length; i++) {
      if (i !== idx) {
        next.push(this.inlineNewNames[i]);
      }
    }
    this.inlineNewNames = next;
  }

  private previewGroupName(): string {
    const names: Array<string> = [];
    for (let i = 0; i < this.selectedIds.length; i++) {
      for (let j = 0; j < this.agents.length; j++) {
        if (this.agents[j].id === this.selectedIds[i]) {
          names.push(this.agents[j].name);
          break;
        }
      }
    }
    for (let i = 0; i < this.inlineNewNames.length; i++) {
      names.push(this.inlineNewNames[i]);
    }
    return buildDesktopAlignedGroupName(names, this.store.profile.userName);
  }

  private async submitCreateGroup(): Promise<void> {
    if (this.creating || this.totalSelectedCount() === 0) {
      return;
    }
    this.creating = true;
    this.errorText = '';
    const draft: CreateGroupDraft = {
      selectedAgentIds: this.selectedIds,
      inlineNewBotNames: this.inlineNewNames,
      initialPrompt: this.initialPrompt.trim()
    };
    const res = await this.store.requireCore().createGroupWithRollback(draft);
    this.creating = false;
    if (!res.ok || res.groupId.length === 0) {
      this.errorText = res.error || RBL($r('app.string.group_creation_failed_temporary_bots_rolled'));
      return;
    }
    await this.store.refreshAgents();
    this.onGroupCreated(res.groupId);
    this.onClose();
  }

  build() {
    Column({ space: 12 }) {
      // Header
      RokPageHeader({ title: RBL($r('app.string.new_group_chat')), onBack: () => this.onClose() }) {
        RokStatusBadge({
          text: String(this.totalSelectedCount()) + ' / ' + String(MAX_GROUP_BOTS),
          tone: this.totalSelectedCount() > 0 ? 'info' : 'neutral'
        })
      }

      // "To:" Recipient Bar + Selected Chips
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(RBL($r('app.string.to')))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textSecondary)

          TextInput({
            placeholder: RBL($r('app.string.search_bots_or_type_a_name_to_create_new')),
            text: this.recipientQuery
          })
            .layoutWeight(1)
            .height(38)
            .fontSize(14)
            .fontColor(RokColor.textPrimary)
            .backgroundColor(Color.Transparent)
            .onChange((val: string) => {
              this.recipientQuery = val;
            })
        }
        .width('100%')
        .padding({ left: 12, right: 8 })
        .backgroundColor(RokColor.inputBg)
        .borderRadius(12)

        if (this.totalSelectedCount() > 0) {
          Scroll() {
            Row({ space: 8 }) {
              Repeat<string>(this.selectedIds)
                .each((ri: RepeatItem<string>) => {
                  Button({ type: ButtonType.Capsule, stateEffect: true, buttonStyle: ButtonStyleMode.NORMAL }) {
                    Row({ space: 6 }) {
                      RokBotAvatar({ agentId: ri.item, avatarSize: 20 })
                      Text(this.store.findAgentName(ri.item))
                        .fontSize(13)
                        .fontColor(RokColor.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ maxWidth: 120 })
                      RokIcon({ name: 'close', iconSize: 12, color: RokColor.textSecondary, weight: FontWeight.Bold })
                    }
                    .padding({ left: 6, right: 10 })
                  }
                  .height(32)
                  .onClick(() => {
                    RokHarmonyEffects.hapticTap();
                    this.toggleExistingBot(ri.item);
                  })
                })
                .key((id: string) => 'sel_' + id)

              Repeat<string>(this.inlineNewNames)
                .each((ri: RepeatItem<string>) => {
                Row({ space: 5 }) {
                  RokIcon({ name: 'sparkles', iconSize: 11, color: RokColor.accentText })
                  Text(ri.item)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.accentText)
                  RokIcon({ name: 'close', iconSize: 11, color: RokColor.accentText })
                }
                .height(34)
                .padding({ left: 10, right: 10 })
                .backgroundColor('#2563EB')
                .borderRadius(99)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => this.removeInlineNewBot(ri.index))
              })
                .key((newName: string, idx: number) => 'new_' + String(idx) + '_' + newName)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .transition(RokHarmonyEffects.inlineCardTransition())
        }

        if (this.previewGroupName().length > 0) {
          Row({ space: 8 }) {
            if (this.selectedIds.length > 0) {
              RokAvatar({
                name: this.previewGroupName(),
                isGroup: true,
                memberIds: this.selectedIds,
                hideStatusBadge: true,
                animate: false,
                avatarSize: 30
              })
            }
            Text(RBL($r('app.string.group_name')) + this.previewGroupName())
              .fontSize(12)
              .fontColor(RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 20, right: 20 })

      // Inline "Add as new Bot" action
      if (this.canOfferInlineNewBot()) {
        Row({ space: 10 }) {
          RokIcon({ name: 'plus', iconSize: 16, color: RokColor.textPrimary })
          Text(
            RBL($r('app.string.add_x_as_new_bot'), this.recipientQuery.trim())
          )
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(RokColor.textPrimary)
            .layoutWeight(1)
        }
        .width('90%')
        .padding(12)
        .backgroundColor(RokColor.accentSoft)
        .borderRadius(14)
        .onClick(() => this.addInlineNewBot())
      }

      // Candidate Bots List
      List({ space: 6 }) {
        Repeat<RokAgentSummary>(this.candidateBots())
          .each((ri: RepeatItem<RokAgentSummary>) => {
          ListItem() {
            Column() {
              RokBotListRow({
                agentId: ri.item.id,
                agent: ri.item,
                name: ri.item.name,
                subtitle: ri.item.title,
                avatarSize: 38,
                showChevron: false,
                onTap: () => {
                  RokHarmonyEffects.hapticTap();
                  this.toggleExistingBot(ri.item.id);
                }
              }) {
                Checkbox({ name: ri.item.id, group: 'groupCreateBotList' })
                  .select(this.isAgentSelected(ri.item.id))
                  .selectedColor(RokColor.accent)
                  .shape(CheckBoxShape.CIRCLE)
                  .hitTestBehavior(HitTestMode.None)
              }
            }
            .width('100%')
            .backgroundColor(RokColor.cardBg)
            .borderRadius(16)
            .border({
              width: 0.8,
              color: this.isAgentSelected(ri.item.id) ? RokColor.accent : RokColor.cardBorder
            })
            .clip(true)
          }
        })
          .key((bot: RokAgentSummary) => bot.id + '_' + (this.isAgentSelected(bot.id) ? '1' : '0'))
          .virtualScroll({
            totalCount: this.candidateBots().length,
            reusable: true,
            memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
          })
      }
      .width('100%')
      .layoutWeight(1)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
      .padding({ left: 16, right: 16 })

      // Initial Message & Error Recovery Footer
      Column({ space: 10 }) {
        if (this.errorText.length > 0) {
          Column({ space: 8 }) {
            Text(this.errorText)
              .fontSize(13)
              .fontColor(RokColor.danger)
            Row({ space: 10 }) {
              Button(RBL($r('app.string.back_to_chats')))
                .layoutWeight(1)
                .height(36)
                .fontSize(13)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.accentSoft)
                .borderRadius(10)
                .onClick(() => this.onClose())
              Button(RBL($r('app.string.retry_group_creation')))
                .layoutWeight(1)
                .height(36)
                .fontSize(13)
                .fontColor(RokColor.accentText)
                .backgroundColor(RokColor.accent)
                .borderRadius(10)
                .onClick(() => {
                  void this.submitCreateGroup();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(RokColor.dangerSoft)
          .borderRadius(14)
        }

        TextArea({
          placeholder: RBL($r('app.string.optional_first_message_to_kick_off_the_group')),
          text: this.initialPrompt
        })
          .constraintSize({ minHeight: 42, maxHeight: 88 })
          .fontSize(14)
          .fontColor(RokColor.textPrimary)
          .backgroundColor(RokColor.inputBg)
          .borderRadius(14)
          .onChange((val: string) => {
            this.initialPrompt = val;
          })

        Button(this.creating ? RBL($r('app.string.creating_group')) : RBL($r('app.string.create_group_chat')))
          .width('100%')
          .height(46)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.accentText)
          .backgroundColor(RokColor.accent)
          .borderRadius(14)
          .enabled(!this.creating && this.totalSelectedCount() > 0)
          .onClick(() => {
            void this.submitCreateGroup();
          })
      }
      .width('100%')
      .padding({
        left: 16,
        right: 16,
        bottom: this.keyboardHeightVp > 0
          ? 10
          : Math.max(24, this.avoidBottomVp + 14)
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
