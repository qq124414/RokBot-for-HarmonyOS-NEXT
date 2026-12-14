import { AgentSkillWorkflowItem } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokCircleIconButton } from '../../components/common/RokSurfaceKit';
import { SkillRevisionsSheet } from './SkillRevisionsSheet';

@Builder
export function SkillManageRouteBuilder(): void {
  RokRouteDestination({ routeName: 'skills' }) {
    SkillManageRouteView()
  }
}

@ComponentV2
struct SkillManageRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    SkillManageSheet({
      agentId: this.store.activeAgentId,
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct SkillManageSheet {
  @Param agentId: string = '';
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local skills: Array<AgentSkillWorkflowItem> = [];
  @Local loading: boolean = true;
  @Local busyId: string = '';
  @Local editorOpen: boolean = false;
  @Local editorIsCreate: boolean = false;
  @Local editorSkillName: string = '';
  @Local editorDesc: string = '';

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadSkills();
  }


  private async reloadSkills(): Promise<void> {
    if (this.agentId.length === 0) {
      this.loading = false;
      return;
    }
    this.loading = true;
    try {
      this.skills = await this.store.requireCore().listAgentSkills(this.agentId);
    } catch {
      this.skills = [];
    }
    this.loading = false;
  }

  private async updatePublication(workflowId: string, action: string): Promise<void> {
    this.busyId = workflowId;
    await this.store.requireCore().setSkillPublished(workflowId, action);
    this.busyId = '';
    await this.reloadSkills();
  }

  @Builder
  private buildSkillEditorSheet() {
    SkillRevisionsSheet({
      agentId: this.agentId,
      isCreate: this.editorIsCreate,
      skillName: this.editorSkillName,
      initialDescription: this.editorDesc,
      initialContent: '',
      onSaved: () => {
        void this.reloadSkills();
      },
      onClose: () => {
        this.editorOpen = false;
      }
    })
  }

  build() {
    Column({ space: 12 }) {
      RokPageHeader({ title: RBL($r('app.string.bot_skills_sharing')), onBack: () => this.onClose() }) {
        RokCircleIconButton({
          iconName: 'plus',
          buttonSize: 36,
          iconSize: 16,
          onTap: () => {
            this.editorIsCreate = true;
            this.editorSkillName = '';
            this.editorDesc = '';
            this.editorOpen = true;
          }
        })
      }

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.skills.length === 0) {
        Column({ space: 8 }) {
          RokIcon({ name: 'sparkles', iconSize: 34, color: RokColor.textTertiary })
          Text(RBL($r('app.string.no_skills_saved_by_this_bot_yet')))
            .fontSize(13)
            .fontColor(RokColor.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ left: 32, right: 32 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 10 }) {
          Repeat<AgentSkillWorkflowItem>(this.skills)
            .each((ri: RepeatItem<AgentSkillWorkflowItem>) => {
              ListItem() {
                Column({ space: 8 }) {
                  Row() {
                    Text(ri.item.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textPrimary)
                      .layoutWeight(1)
                    Text('v' + String(Math.max(1, ri.item.version)) + ' · ' + formatShortTime(ri.item.updatedAtMs))
                      .fontSize(11)
                      .fontColor(RokColor.textTertiary)
                  }
                  .width('100%')

                  if (ri.item.description.length > 0) {
                    Text(ri.item.description)
                      .fontSize(13)
                      .fontColor(RokColor.textSecondary)
                      .maxLines(3)
                  }

                  Row({ space: 8 }) {
                    if (ri.item.publishedByCurrentUser) {
                      Button(RBL($r('app.string.resync')))
                        .height(30)
                        .fontSize(12)
                        .fontColor(RokColor.textPrimary)
                        .backgroundColor(RokColor.accentSoft)
                        .borderRadius(15)
                        .enabled(this.busyId !== ri.item.id)
                        .onClick(() => { void this.updatePublication(ri.item.id, 'sync'); })

                      Button(RBL($r('app.string.unpublish')))
                        .height(30)
                        .fontSize(12)
                        .fontColor(RokColor.danger)
                        .backgroundColor(RokColor.dangerSoft)
                        .borderRadius(15)
                        .enabled(this.busyId !== ri.item.id)
                        .onClick(() => { void this.updatePublication(ri.item.id, 'unpublish'); })
                    } else {
                      Button(RBL($r('app.string.publish_to_host')))
                        .height(30)
                        .fontSize(12)
                        .fontColor(RokColor.accentText)
                        .backgroundColor(RokColor.accent)
                        .borderRadius(15)
                        .enabled(this.busyId !== ri.item.id)
                        .onClick(() => { void this.updatePublication(ri.item.id, 'publish'); })
                    }

                    Button(RBL($r('app.string.u131_skill_edit')) + ' / ' + RBL($r('app.string.u131_skill_history')))
                      .height(30)
                      .fontSize(12)
                      .fontColor(RokColor.blueAccent)
                      .backgroundColor(RokColor.blueTint)
                      .borderRadius(15)
                      .onClick(() => {
                        this.editorIsCreate = false;
                        this.editorSkillName = ri.item.name;
                        this.editorDesc = ri.item.description;
                        this.editorOpen = true;
                      })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 1, color: RokColor.cardBorder })
              }
            })
            .key((sk: AgentSkillWorkflowItem) =>
              sk.id + '_' + (sk.publishedByCurrentUser ? '1' : '0') + '_' + String(sk.version) + '_' +
              (this.busyId === sk.id ? 'busy' : 'idle'))
            .virtualScroll({
              totalCount: this.skills.length,
              reusable: true,
              memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
            })
        }
        .cachedCount(8)
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, bottom: Math.max(24, this.avoidBottomVp + 14) })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .bindSheet(this.editorOpen, this.buildSkillEditorSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: true,
      title: {
        title: this.editorIsCreate
          ? RBL($r('app.string.u131_skill_new'))
          : (this.editorSkillName || RBL($r('app.string.u131_skill_edit')))
      },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgPrimary,
      onDisappear: () => { this.editorOpen = false; }
    })
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
