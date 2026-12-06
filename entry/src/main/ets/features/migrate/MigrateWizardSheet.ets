import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { MigrationJobReport } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatBytes, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokPageHeader } from '../../components/common/RokPageHeader';

@Builder
export function MigrateWizardRouteBuilder(): void {
  RokRouteDestination({ routeName: 'migrate' }) {
    MigrateWizardSheet({
      onImported: () => {
        void RokAppStore.getInstance().refreshAgents();
      },
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct MigrateWizardSheet {
  @Event onImported: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local busy: boolean = false;
  @Local report: MigrationJobReport | null = null;

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();


  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async exportBackup(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    const ctx = this.getUiContext();
    const tmpZip = ctx.cacheDir + '/rokbot_migration_' + String(Date.now()) + '.zip';
    try {
      const rep = await this.store.requireCore().exportMigrationArchive(tmpZip);
      this.report = rep;
      if (rep.ok) {
        const docPicker = new picker.DocumentViewPicker(ctx);
        const saveOpts = new picker.DocumentSaveOptions();
        saveOpts.newFileNames = ['rokbot-migration.zip'];
        const uris = await docPicker.save(saveOpts);
        if (uris.length > 0) {
          const src = fileIo.openSync(tmpZip, fileIo.OpenMode.READ_ONLY);
          const dst = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
          try {
            await fileIo.copyFile(src.fd, dst.fd);
          } finally {
            fileIo.closeSync(src);
            fileIo.closeSync(dst);
          }
          RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.migration_archive_exported')));
        }
      }
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.failed_to_export_migration_archive')),
        true
      );
    } finally {
      try { fileIo.unlinkSync(tmpZip); } catch {}
      this.busy = false;
    }
  }

  private async importBackup(): Promise<void> {
    if (this.busy) return;
    const ctx = this.getUiContext();
    const tmpZip = ctx.cacheDir + '/rokbot_import_' + String(Date.now()) + '.zip';
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      const selOpts = new picker.DocumentSelectOptions();
      selOpts.maxSelectNumber = 1;
      const uris = await docPicker.select(selOpts);
      if (uris.length === 0) return;

      this.busy = true;
      const src = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
      const dst = fileIo.openSync(tmpZip, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.copyFile(src.fd, dst.fd);
      } finally {
        fileIo.closeSync(src);
        fileIo.closeSync(dst);
      }

      const rep = await this.store.requireCore().importMigrationArchive(tmpZip);
      this.report = rep;
      if (rep.ok) {
        this.onImported();
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.migration_archive_imported')));
      }
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.failed_to_import_migration_archive')),
        true
      );
    } finally {
      try { fileIo.unlinkSync(tmpZip); } catch {}
      this.busy = false;
    }
  }

  build() {
    Column() {
      RokPageHeader({ title: RBL($r('app.string.data_migration')), bottomPadding: 10, onBack: () => this.onClose() })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 14 }) {
            Text(RBL($r('app.string.import_bots_skills_and_user_memories_from_a')))
              .fontSize(14)
              .fontColor(RokColor.textSecondary)
              .lineHeight(21)

            Row({ space: 10 }) {
              Button(this.busy ? RBL($r('app.string.working')) : RBL($r('app.string.import_zip')))
                .layoutWeight(1)
                .height(46)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.accentText)
                .backgroundColor(RokColor.accent)
                .borderRadius(23)
                .enabled(!this.busy)
                .onClick(() => { void this.importBackup(); })

              Button(RBL($r('app.string.export_zip')))
                .layoutWeight(1)
                .height(46)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(23)
                .enabled(!this.busy)
                .onClick(() => { void this.exportBackup(); })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.8, color: RokColor.cardBorder })

          if (this.report !== null) {
            Column({ space: 6 }) {
              Text(this.report.ok ? RBL($r('app.string.migration_completed')) : RBL($r('app.string.migration_failed')))
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.report.ok ? RokColor.success : RokColor.danger)
              if (this.report.summaryText.length > 0) {
                Text(this.report.summaryText)
                  .fontSize(13)
                  .fontColor(RokColor.textPrimary)
              }
              if (this.report.archiveSizeBytes > 0) {
                Text(RBL($r('app.string.archive_size')) + formatBytes(this.report.archiveSizeBytes))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              if (!this.report.ok && this.report.error.length > 0) {
                Text(this.report.error)
                  .fontSize(12)
                  .fontColor(RokColor.danger)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          }
        }
        .width('100%')
        .padding({
          left: 16,
          right: 16,
          bottom: Math.max(28, this.avoidBottomVp + 16)
        })
      }
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
