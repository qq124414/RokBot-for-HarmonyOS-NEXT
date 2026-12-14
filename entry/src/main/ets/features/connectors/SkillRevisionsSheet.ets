import { SkillDetailItem, SkillRevisionItem } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';
import { RokEmptyStateCard, RokStatusBadge } from '../../components/common/RokSurfaceKit';

@ComponentV2
export struct SkillRevisionsSheet {
  @Param agentId: string = '';
  @Param isCreate: boolean = false;
  @Param skillName: string = '';
  @Param initialDescription: string = '';
  @Param initialContent: string = '';
  @Event onSaved: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local tab: string = 'edit'; // 'edit' | 'revisions'
  @Local draftName: string = '';
  @Local draftDesc: string = '';
  @Local draftContent: string = '';
  @Local loadingDetail: boolean = false;
  @Local loadingRevs: boolean = false;
  @Local saving: boolean = false;
  @Local revertingId: string = '';
  @Local revisions: Array<SkillRevisionItem> = [];

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    this.draftName = this.skillName;
    this.draftDesc = this.initialDescription;
    this.draftContent = this.initialContent;
    if (!this.isCreate && this.skillName.length > 0) {
      void this.loadDetailAndRevisions();
    }
  }

  private tabSegments(): Array<RokSegmentItem> {
    return [
      { id: 'edit', label: RBL($r('app.string.u131_skill_edit')) },
      { id: 'revisions', label: RBL($r('app.string.u131_skill_history')) }
    ];
  }

  private async loadDetailAndRevisions(): Promise<void> {
    if (this.agentId.length === 0 || this.skillName.length === 0) return;
    this.loadingDetail = true;
    this.loadingRevs = true;
    try {
      const core = this.store.requireCore();
      const details = await core.listAgentSkillsDetail(this.agentId);
      const hit = details.find((d: SkillDetailItem): boolean => d.name === this.skillName || d.id === this.skillName);
      if (hit !== undefined) {
        this.draftName = hit.name;
        this.draftDesc = hit.description;
        this.draftContent = hit.content;
      }
      this.revisions = await core.listSkillRevisions(this.agentId, this.skillName);
    } catch {} finally {
      this.loadingDetail = false;
      this.loadingRevs = false;
    }
  }

  private async handleSave(): Promise<void> {
    const cleanName = this.draftName.trim();
    if (cleanName.length === 0 || this.draftContent.trim().length === 0 || this.saving) return;
    this.saving = true;
    try {
      const core = this.store.requireCore();
      if (this.isCreate) {
        await core.addAgentSkill(this.agentId, cleanName, this.draftDesc.trim(), this.draftContent);
      } else {
        await core.updateAgentSkill(this.agentId, cleanName, this.draftDesc.trim(), this.draftContent);
      }
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.u131_skill_saved_toast')));
      this.onSaved();
      this.onClose();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Save failed', true);
    } finally {
      this.saving = false;
    }
  }

  private async handleDelete(): Promise<void> {
    if (this.isCreate || this.skillName.length === 0 || this.saving) return;
    this.saving = true;
    try {
      await this.store.requireCore().removeAgentSkill(this.agentId, this.skillName);
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.u131_skill_deleted_toast')));
      this.onSaved();
      this.onClose();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Delete failed', true);
    } finally {
      this.saving = false;
    }
  }

  private async handleRevert(revId: string): Promise<void> {
    if (this.revertingId.length > 0 || this.skillName.length === 0) return;
    this.revertingId = revId;
    try {
      await this.store.requireCore().revertAgentSkill(this.agentId, this.skillName, revId);
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.u131_skill_reverted_toast')));
      this.onSaved();
      await this.loadDetailAndRevisions();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Revert failed', true);
    } finally {
      this.revertingId = '';
    }
  }

  build() {
    Column({ space: 12 }) {
      if (!this.isCreate) {
        RokSegmentControl({
          items: this.tabSegments(),
          selectedId: this.tab,
          onChange: (next: string) => { this.tab = next; }
        })
      }

      if (this.tab === 'edit' || this.isCreate) {
        Column({ space: 10 }) {
          TextInput({
            placeholder: RBL($r('app.string.u131_skill_name_placeholder')),
            text: this.draftName
          })
            .height(42)
            .fontSize(14)
            .enabled(this.isCreate)
            .backgroundColor(RokColor.inputBg)
            .borderRadius(12)
            .onChange((val: string) => { this.draftName = val; })

          TextInput({
            placeholder: RBL($r('app.string.u131_skill_desc_placeholder')),
            text: this.draftDesc
          })
            .height(42)
            .fontSize(14)
            .backgroundColor(RokColor.inputBg)
            .borderRadius(12)
            .onChange((val: string) => { this.draftDesc = val; })

          TextArea({
            placeholder: RBL($r('app.string.u131_skill_content_placeholder')),
            text: this.draftContent
          })
            .width('100%')
            .layoutWeight(1)
            .constraintSize({ minHeight: 160 })
            .fontSize(13.5)
            .backgroundColor(RokColor.inputBg)
            .borderRadius(12)
            .padding(12)
            .onChange((val: string) => { this.draftContent = val; })

          Row({ space: 10 }) {
            if (!this.isCreate) {
              Button(RBL($r('app.string.delete')), { type: ButtonType.Capsule, stateEffect: true })
                .height(40)
                .fontSize(13.5)
                .fontColor(RokColor.danger)
                .backgroundColor(RokColor.dangerSoft)
                .padding({ left: 16, right: 16 })
                .enabled(!this.saving)
                .onClick(() => { void this.handleDelete(); })
            }
            Button(this.saving ? RBL($r('app.string.saving')) : RBL($r('app.string.save_2')), {
              type: ButtonType.Capsule,
              stateEffect: true
            })
              .layoutWeight(1)
              .height(40)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
              .backgroundColor(RokColor.accent)
              .enabled(!this.saving && this.draftName.trim().length > 0 && this.draftContent.trim().length > 0)
              .onClick(() => { void this.handleSave(); })
          }
          .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
      } else {
        if (this.loadingRevs) {
          Column() {
            LoadingProgress().width(28).height(28)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.revisions.length === 0) {
          RokEmptyStateCard({
            iconName: 'clock',
            iconColor: RokColor.textTertiary,
            title: RBL($r('app.string.u131_skill_no_revisions'))
          })
        } else {
          List({ space: 8 }) {
            Repeat<SkillRevisionItem>(this.revisions)
              .each((ri: RepeatItem<SkillRevisionItem>) => {
                ListItem() {
                  Column({ space: 6 }) {
                    Row({ space: 8 }) {
                      Text(formatShortTime(ri.item.createdAtMs))
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(RokColor.textPrimary)
                        .layoutWeight(1)
                      if (ri.item.rolledBack) {
                        RokStatusBadge({ text: 'Rollback', tone: 'warning', compact: true })
                      } else if (ri.item.created) {
                        RokStatusBadge({ text: 'Created', tone: 'success', compact: true })
                      }
                    }
                    .width('100%')

                    if (ri.item.contentPreview.length > 0) {
                      Text(ri.item.contentPreview)
                        .fontSize(12)
                        .fontColor(RokColor.textSecondary)
                        .maxLines(3)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }

                    Button(RBL($r('app.string.u131_skill_revert')), { type: ButtonType.Capsule, stateEffect: true })
                      .height(30)
                      .fontSize(12)
                      .fontColor(RokColor.blueAccent)
                      .backgroundColor(RokColor.blueTint)
                      .padding({ left: 12, right: 12 })
                      .enabled(this.revertingId.length === 0)
                      .onClick(() => { void this.handleRevert(ri.item.id); })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                  .padding(12)
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(14)
                  .border({ width: 0.6, color: RokColor.cardBorder })
                }
              })
              .key((rev: SkillRevisionItem) => rev.id + '_' + this.revertingId)
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: Math.max(24, this.ui.avoidBottomVp + 14) })
  }
}
