import { common } from '@kit.AbilityKit';
import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { PublishedAppItem, PublishProposalItem } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';

@ComponentV2
export struct PublishedAppsSection {
  @Param agentId: string = '';

  @Local apps: Array<PublishedAppItem> = [];
  @Local proposals: Array<PublishProposalItem> = [];
  @Local busyId: string = '';

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadApps();
  }

  private async reloadApps(): Promise<void> {
    try {
      const core = this.store.requireCore();
      const loadedApps = await core.listPublishedApps('');
      const loadedProps = await core.listPublishProposals('');
      this.apps = loadedApps;
      this.proposals = loadedProps;
    } catch {
      this.apps = [];
      this.proposals = [];
    }
  }

  private openAppUrl(url: string): void {
    if (url.length === 0) return;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      void ctx.openLink(url, { appLinkingOnly: false });
    } catch {}
  }

  private async handleConfirmProposal(prop: PublishProposalItem): Promise<void> {
    this.busyId = prop.id;
    try {
      await this.store.requireCore().confirmPublishProposal(prop.id, prop.slug, prop.visibility || 'private');
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.u131_apps_published_toast')));
      await this.reloadApps();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Publish failed', true);
    } finally {
      this.busyId = '';
    }
  }

  private async handleDismissProposal(propId: string): Promise<void> {
    this.busyId = propId;
    try {
      await this.store.requireCore().dismissPublishProposal(propId);
      await this.reloadApps();
    } catch {} finally {
      this.busyId = '';
    }
  }

  private async handleToggleVisibility(app: PublishedAppItem, makePublic: boolean): Promise<void> {
    this.busyId = app.slug;
    try {
      await this.store.requireCore().updatePublishedApp(app.slug, makePublic ? 'public' : 'private', '');
      await this.reloadApps();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), (err as Error).message || 'Update failed', true);
    } finally {
      this.busyId = '';
    }
  }

  build() {
    if (this.proposals.length > 0 || this.apps.length > 0) {
      Column({ space: 10 }) {
        if (this.proposals.length > 0) {
          SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.u131_apps_proposals_title')) }) })

          Repeat<PublishProposalItem>(this.proposals)
            .each((ri: RepeatItem<PublishProposalItem>) => {
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  RokIcon({ name: 'globe', iconSize: 16, color: RokColor.warning })
                  Text(ri.item.slug || ri.item.id)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textPrimary)
                    .layoutWeight(1)
                }
                if (ri.item.summary.length > 0) {
                  Text(ri.item.summary)
                    .fontSize(12.5)
                    .fontColor(RokColor.textSecondary)
                    .maxLines(2)
                }
                Row({ space: 8 }) {
                  Button(RBL($r('app.string.u131_apps_dismiss')), { type: ButtonType.Capsule, stateEffect: true })
                    .height(32)
                    .fontSize(12)
                    .fontColor(RokColor.textSecondary)
                    .backgroundColor(RokColor.inputBg)
                    .padding({ left: 12, right: 12 })
                    .enabled(this.busyId !== ri.item.id)
                    .onClick(() => { void this.handleDismissProposal(ri.item.id); })
                  Button(RBL($r('app.string.u131_apps_confirm_publish')), { type: ButtonType.Capsule, stateEffect: true })
                    .layoutWeight(1)
                    .height(32)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.accentText)
                    .backgroundColor(RokColor.accent)
                    .enabled(this.busyId !== ri.item.id)
                    .onClick(() => { void this.handleConfirmProposal(ri.item); })
                }
                .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(12)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(16)
              .border({ width: 0.8, color: RokColor.warning })
            })
            .key((p: PublishProposalItem) => p.id + '_' + this.busyId)
        }

        if (this.apps.length > 0) {
          SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.u131_apps_section_title')) }) })

          Repeat<PublishedAppItem>(this.apps)
            .each((ri: RepeatItem<PublishedAppItem>) => {
              Row({ space: 10 }) {
                RokIcon({ name: 'globe', iconSize: 18, color: RokColor.blueAccent })
                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Text(ri.item.slug)
                      .fontSize(14)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(RokColor.textPrimary)
                      .maxLines(1)
                    RokStatusBadge({
                      text: ri.item.visibility === 'public'
                        ? RBL($r('app.string.u131_apps_public'))
                        : RBL($r('app.string.u131_apps_private')),
                      tone: ri.item.visibility === 'public' ? 'success' : 'neutral',
                      compact: true
                    })
                  }
                  if (ri.item.updatedAtMs > 0) {
                    Text(formatShortTime(ri.item.updatedAtMs))
                      .fontSize(11.5)
                      .fontColor(RokColor.textTertiary)
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: ri.item.visibility === 'public' })
                  .selectedColor(RokColor.success)
                  .enabled(this.busyId !== ri.item.slug)
                  .onChange((isOn: boolean) => {
                    if (isOn !== (ri.item.visibility === 'public')) {
                      void this.handleToggleVisibility(ri.item, isOn);
                    }
                  })

                if (ri.item.url.length > 0) {
                  Button(RBL($r('app.string.u131_apps_open')), { type: ButtonType.Capsule, stateEffect: true })
                    .height(30)
                    .fontSize(12)
                    .fontColor(RokColor.blueAccent)
                    .backgroundColor(RokColor.blueTint)
                    .padding({ left: 10, right: 10 })
                    .onClick(() => { this.openAppUrl(ri.item.url); })
                }
              }
              .width('100%')
              .padding(12)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(16)
              .border({ width: 0.8, color: RokColor.cardBorder })
            })
            .key((a: PublishedAppItem) => a.slug + '_' + a.visibility + '_' + this.busyId)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .transition(RokHarmonyEffects.inlineCardTransition())
    }
  }
}
