import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor, RokTheme } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import {
  DEFAULT_BOT_COLOR,
  DEFAULT_BOT_SHAPE,
  ROKBOT_COLOR_SWATCHES,
  ROKBOT_SHAPE_LIST,
  RokBotColorSwatch,
  RokBotShapeItem
} from '../../components/common/RokBotAvatarData';
import { RokIcon } from '../../components/common/RokIcon';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';

@ComponentV2({ freezeWhenInactive: true })
export struct NewChatChooserSheet {
  private get isDark(): boolean { return this.ui.effectiveDark; }
  @Event onCreatedBot: (agentId: string) => void = () => {};
  @Event onChooseGroupCreate: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local creatingBotMode: boolean = false;
  @Local botName: string = '';
  @Local botDesc: string = '';
  @Local selectedShape: string = DEFAULT_BOT_SHAPE;
  @Local selectedColor: string = DEFAULT_BOT_COLOR;
  @Local avatarMode: string = 'shape'; // 'shape' | 'ai'
  @Local aiPrompt: string = '';
  @Local generatedAvatarUrl: string = '';
  @Local generatingAvatar: boolean = false;
  @Local busy: boolean = false;
  @Local errorText: string = '';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();


  private sampleGroupMemberIds(): Array<string> {
    void this.ui.agentsRev;
    const ids: Array<string> = [];
    const agents = this.store.agents;
    for (let i = 0; i < agents.length && ids.length < 2; i++) {
      const ag = agents[i];
      if (!ag.isGroup && ag.id.length > 0) {
        ids.push(ag.id);
      }
    }
    return ids;
  }

  @Builder
  private buildNewGroupStackedAvatar() {
    if (this.sampleGroupMemberIds().length > 0) {
      RokAvatar({
        name: RBL($r('app.string.new_group_chat_2')),
        isGroup: true,
        memberIds: this.sampleGroupMemberIds(),
        hideStatusBadge: true,
        animate: false,
        avatarSize: 44
      })
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        Stack({ alignContent: Alignment.Center }) {
          RokAvatar({
            name: 'A',
            avatarShape: 'blob',
            avatarColor: 'blue',
            moodState: 'idle',
            animate: false,
            hideStatusBadge: true,
            avatarSize: 21
          })
        }
        .width(24.4)
        .height(24.4)
        .position({ x: 9.8, y: 0 })
        .zIndex(1)
        .backgroundColor(this.isDark ? '#26262B' : '#F2F3F5')
        .borderRadius(12.2)
        .border({ width: 1.8, color: this.isDark ? '#1C1C1E' : '#FFFFFF' })
        .clip(true)

        Stack({ alignContent: Alignment.Center }) {
          RokAvatar({
            name: 'B',
            avatarShape: 'blob',
            avatarColor: 'green',
            moodState: 'idle',
            animate: false,
            hideStatusBadge: true,
            avatarSize: 21
          })
        }
        .width(24.4)
        .height(24.4)
        .position({ x: 0, y: 19.6 })
        .zIndex(2)
        .backgroundColor(this.isDark ? '#26262B' : '#F2F3F5')
        .borderRadius(12.2)
        .border({ width: 1.8, color: this.isDark ? '#1C1C1E' : '#FFFFFF' })
        .clip(true)

        Stack({ alignContent: Alignment.Center }) {
          RokAvatar({
            name: 'C',
            avatarShape: 'blob',
            avatarColor: 'pink',
            moodState: 'idle',
            animate: false,
            hideStatusBadge: true,
            avatarSize: 21
          })
        }
        .width(24.4)
        .height(24.4)
        .position({ x: 19.6, y: 19.6 })
        .zIndex(3)
        .backgroundColor(this.isDark ? '#26262B' : '#F2F3F5')
        .borderRadius(12.2)
        .border({ width: 1.8, color: this.isDark ? '#1C1C1E' : '#FFFFFF' })
        .clip(true)
      }
      .width(44)
      .height(44)
    }
  }

  private avatarModeSegments(): Array<RokSegmentItem> {
    return [
      { id: 'shape', label: RBL($r('app.string.silhouette')) },
      { id: 'ai', label: RBL($r('app.string.ai_generate')) }
    ];
  }

  private async triggerGenerateAvatar(): Promise<void> {
    if (this.generatingAvatar) {
      return;
    }
    const prompt = this.aiPrompt.trim();
    if (prompt.length === 0) {
      this.errorText = RBL($r('app.string.describe_the_avatar_first_2'));
      return;
    }
    this.generatingAvatar = true;
    this.errorText = '';
    try {
      const dataUrl = await this.store.requireCore().generateAvatarImage(prompt);
      this.generatedAvatarUrl = dataUrl;
    } catch (err) {
      const msg = (err as Error).message || '';
      this.errorText = msg.length > 0 ? msg : RBL($r('app.string.avatar_generation_failed_2'));
    }
    this.generatingAvatar = false;
  }

  private async submitCreateBot(): Promise<void> {
    if (this.busy || this.botName.trim().length === 0) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    const cleanName = this.botName.trim();
    const cleanDesc = this.botDesc.trim();
    const created = await this.store.requireCore().createBot(
      cleanName,
      cleanDesc,
      this.selectedColor,
      this.selectedShape
    );
    if (created === null) {
      this.busy = false;
      this.errorText = RBL($r('app.string.failed_to_create_bot'));
      return;
    }
    if (this.generatedAvatarUrl.length > 0) {
      try {
        await this.store.requireCore().updateAgentProfile(
          created.id,
          cleanName,
          '',
          cleanDesc,
          this.selectedShape,
          this.selectedColor,
          this.generatedAvatarUrl,
          false
        );
      } catch {
        // Keep created Bot even if optional custom avatar upload fails
      }
    }
    this.busy = false;
    await this.store.refreshAgents();
    this.onCreatedBot(created.id);
    this.onClose();
  }

  build() {
    Column({ space: 14 }) {
      if (this.creatingBotMode) {
        Row({ space: 8 }) {
          Row() {
            RokIcon({ name: 'chevronLeft', iconSize: 18, color: RokColor.textPrimary })
          }
          .width(32)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(16)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.creatingBotMode = false;
          })

          Text(RBL($r('app.string.back')))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(RokColor.textSecondary)
        }
        .width('100%')
        .onClick(() => {
          this.creatingBotMode = false;
        })
      }

      if (!this.creatingBotMode) {
        Column({ space: 10 }) {
          Row({ space: 12 }) {
            RokAvatar({
              name: 'RokBot',
              avatarShape: 'blob',
              avatarColor: 'blue',
              moodState: 'thinking',
              running: true,
              avatarSize: 44
            })

            Column({ space: 3 }) {
              Text(RBL($r('app.string.new_bot')))
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
              Text(RBL($r('app.string.dedicated_assistant_with_own_workspace_skill')))
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.8, color: RokColor.cardBorder })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.creatingBotMode = true;
          })

          Row({ space: 12 }) {
            this.buildNewGroupStackedAvatar()

            Column({ space: 3 }) {
              Text(RBL($r('app.string.new_group_chat_2')))
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
              Text(RBL($r('app.string.collaborate_with_up_to_6_bots_in_one_thread')))
                .fontSize(12)
                .fontColor(RokColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            RokIcon({ name: 'chevronRight', iconSize: 16, color: RokColor.textTertiary })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.8, color: RokColor.cardBorder })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.onChooseGroupCreate();
          })
        }
        .width('100%')
        .transition(RokHarmonyEffects.inlineCardTransition())
      } else {
        Scroll() {
          Column({ space: 14 }) {
            // Live Bot Preview Hero
            Column({ space: 8 }) {
              RokAvatar({
                name: this.botName.length > 0 ? this.botName : 'Bot',
                avatarDataUrl: this.generatedAvatarUrl,
                avatarShape: this.selectedShape,
                avatarColor: this.selectedColor,
                moodState: 'happy',
                interactivePoke: true,
                running: true,
                avatarSize: 78
              })

              RokSegmentControl({
                items: this.avatarModeSegments(),
                selectedId: this.avatarMode,
                onChange: (modeId: string) => {
                  this.avatarMode = modeId;
                  if (modeId === 'shape') {
                    this.generatedAvatarUrl = '';
                  }
                }
              })
                .width(220)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)

            TextInput({ placeholder: RBL($r('app.string.bot_name')), text: this.botName })
              .height(46)
              .fontSize(16)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.inputBg)
              .borderRadius(14)
              .onChange((v: string) => { this.botName = v; })

            TextInput({ placeholder: RBL($r('app.string.role_or_description_optional')), text: this.botDesc })
              .height(46)
              .fontSize(15)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.inputBg)
              .borderRadius(14)
              .onChange((v: string) => { this.botDesc = v; })

            if (this.avatarMode === 'shape') {
              // Official 13-Shape Picker Row with shape-following selection ring
              Column({ space: 6 }) {
                Text(RBL($r('app.string.shape')))
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textSecondary)

                Scroll() {
                  Row({ space: 8 }) {
                    Repeat<RokBotShapeItem>(ROKBOT_SHAPE_LIST)
                      .each((ri: RepeatItem<RokBotShapeItem>) => {
                      Column({ space: 4 }) {
                        RokAvatar({
                          name: ri.item.en,
                          avatarShape: ri.item.id,
                          avatarColor: this.selectedColor,
                          animate: false,
                          shapeOnly: true,
                          selectedRing: this.selectedShape === ri.item.id,
                          ringColor: RokTheme.hex(RokColor.textPrimary, this.isDark),
                          avatarSize: 44
                        })
                      }
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        this.selectedShape = ri.item.id;
                        this.generatedAvatarUrl = '';
                      })
                    })
                      .key((sh: RokBotShapeItem) => sh.id + '_' + this.selectedColor + '_' + (this.selectedShape === sh.id ? '1' : '0'))
                  }
                  .padding({ top: 2, bottom: 2 })
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')

              // Official 11-Color Swatch Picker
              Column({ space: 6 }) {
                Text(RBL($r('app.string.color')))
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textSecondary)

                Scroll() {
                  Row({ space: 10 }) {
                    Repeat<RokBotColorSwatch>(ROKBOT_COLOR_SWATCHES)
                      .each((ri: RepeatItem<RokBotColorSwatch>) => {
                      Stack({ alignContent: Alignment.Center }) {
                        Row()
                          .width(30)
                          .height(30)
                          .borderRadius(15)
                          .backgroundColor(ri.item.id === 'black' ? '#1E293B' : ri.item.hex)
                          .border({
                            width: this.selectedColor === ri.item.id ? 2.5 : 0.8,
                            color: this.selectedColor === ri.item.id ? RokColor.textPrimary : RokColor.cardBorder
                          })
                        if (this.selectedColor === ri.item.id) {
                          RokIcon({ name: 'check', iconSize: 14, color: '#FFFFFF', weight: FontWeight.Bold })
                        }
                      }
                      .width(32)
                      .height(32)
                      .clickEffect(RokHarmonyEffects.tactileLight())
                      .onClick(() => {
                        this.selectedColor = ri.item.id;
                        this.generatedAvatarUrl = '';
                      })
                    })
                      .key((sw: RokBotColorSwatch) => sw.id + '_' + (this.selectedColor === sw.id ? '1' : '0'))
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
            } else {
              // AI Avatar Generation Panel (/local/avatar/generate)
              Column({ space: 10 }) {
                TextInput({
                  placeholder: RBL($r('app.string.describe_avatar_e_g_silver_robot_cat_with_he')),
                  text: this.aiPrompt
                })
                  .height(44)
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(12)
                  .onChange((v: string) => { this.aiPrompt = v; })

                Button(this.generatingAvatar ? RBL($r('app.string.generating')) : RBL($r('app.string.generate_with_ai')))
                  .width('100%')
                  .height(40)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(20)
                  .border({ width: 0.8, color: RokColor.cardBorder })
                  .enabled(!this.generatingAvatar)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onClick(() => {
                    void this.triggerGenerateAvatar();
                  })
              }
              .width('100%')
            }

            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(12)
                .fontColor(RokColor.danger)
            }

            Button(this.busy ? RBL($r('app.string.creating')) : RBL($r('app.string.create')))
              .width('100%')
              .height(50)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
              .backgroundColor(RokColor.accent)
              .borderRadius(25)
              .enabled(!this.busy && this.botName.trim().length > 0)
              .clickEffect(RokHarmonyEffects.tactileFirm())
              .onClick(() => {
                void this.submitCreateBot();
              })
          }
          .width('100%')
        }
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring)
        .constraintSize({ maxHeight: 460 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: Math.max(24, this.avoidBottomVp + 14) })
    .backgroundColor(RokColor.bgSecondary)
    .borderRadius({ topLeft: 28, topRight: 28 })
  }
}
