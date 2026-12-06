import { common } from '@kit.AbilityKit';
import { LengthMetrics, ProgressButtonV2 } from '@kit.ArkUI';
import { fileUri } from '@kit.CoreFileKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { systemShare } from '@kit.ShareKit';
import { HarmonyUpdateManifest, UpdateDownloadProgress } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatBytes, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokPageHeader } from '../../components/common/RokPageHeader';

@Builder
export function UpdateRouteBuilder(): void {
  RokRouteDestination({ routeName: 'updater' }) {
    UpdateSheet({
      onClose: () => RokWorkspaceController.connect().popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct UpdateSheet {
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local checking: boolean = true;
  @Local checkError: string = '';
  @Local downloading: boolean = false;
  @Local manifest: HarmonyUpdateManifest = {
    available: false,
    schema: 'rokbot-harmony-update/v1',
    versionName: '0.1.0',
    versionCode: 10001,
    bundleName: 'dev.rokbot.local',
    sizeBytes: 0,
    sha256: '',
    releaseNotes: '',
    downloadUrl: '',
    appGalleryUrl: '',
    enterpriseInstallUrl: '',
    publishedAt: ''
  };
  @Local progress: UpdateDownloadProgress = {
    downloadedBytes: 0,
    totalBytes: 0,
    verified: false,
    localFilePath: '',
    error: ''
  };

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.checkNow();
  }


  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async checkNow(): Promise<void> {
    this.checking = true;
    this.checkError = '';
    try {
      this.manifest = await this.store.requireCore().checkHarmonyUpdate(true);
    } catch (err) {
      this.checkError = (err as Error).message || RBL($r('app.string.failed_to_check_host_for_updates'));
    } finally {
      this.checking = false;
    }
  }

  private async downloadAndShareHap(): Promise<void> {
    if (this.downloading || this.manifest.downloadUrl.length === 0) {
      return;
    }
    this.downloading = true;
    const ctx = this.getUiContext();
    const dest = ctx.cacheDir + '/rokbot-' + this.manifest.versionName + '.hap';
    const finalProg = await this.store.requireCore().downloadHarmonyUpdate(
      this.manifest,
      dest,
      (p: UpdateDownloadProgress) => {
        this.progress = p;
      }
    );
    this.progress = finalProg;
    this.downloading = false;

    if (finalProg.verified && finalProg.localFilePath.length > 0) {
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        RBL($r('app.string.sha_256_verified_opening_installer_share'))
      );
      try {
        const uri = fileUri.getUriFromPath(finalProg.localFilePath);
        const rec: systemShare.SharedRecord = {
          utd: uniformTypeDescriptor.UniformDataType.FILE,
          uri: uri,
          title: 'RokBot-' + this.manifest.versionName + '.hap',
          label: 'FILE'
        };
        const sharedData = new systemShare.SharedData(rec);
        const controller = new systemShare.ShareController(sharedData);
        await controller.show(ctx, { previewMode: systemShare.SharePreviewMode.DEFAULT });
      } catch {}
    }
  }

  build() {
    Column() {
      RokPageHeader({ title: RBL($r('app.string.software_update')), bottomPadding: 10, onBack: () => this.onClose() })

      Scroll() {
        Column({ space: 14 }) {
          if (this.checking) {
            Column({ space: 10 }) {
              LoadingProgress().width(32).height(32)
              Text(RBL($r('app.string.checking_local_updates_harmony_json')))
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
            }
            .width('100%')
            .padding({ top: 36, bottom: 36 })
            .alignItems(HorizontalAlign.Center)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          } else if (this.checkError.length > 0) {
            Column({ space: 10 }) {
              RokIcon({ name: 'alert', iconSize: 32, color: RokColor.danger, weight: FontWeight.Medium })
              Text(RBL($r('app.string.update_check_failed')))
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
              Text(this.checkError)
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
                .textAlign(TextAlign.Center)
              Button(RBL($r('app.string.retry_2')))
                .height(40)
                .padding({ left: 20, right: 20 })
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(20)
                .margin({ top: 4 })
                .onClick(() => { void this.checkNow(); })
            }
            .width('100%')
            .padding({ top: 28, bottom: 28, left: 16, right: 16 })
            .alignItems(HorizontalAlign.Center)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          } else if (!this.manifest.available) {
            Column({ space: 10 }) {
              RokIcon({ name: 'check', iconSize: 32, color: RokColor.success, weight: FontWeight.Bold })
              Text(RBL($r('app.string.rokbot_1_3_0_is_up_to_date')))
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
              Button(RBL($r('app.string.check_again')))
                .height(40)
                .padding({ left: 20, right: 20 })
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textPrimary)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(20)
                .margin({ top: 4 })
                .onClick(() => { void this.checkNow(); })
            }
            .width('100%')
            .padding({ top: 28, bottom: 28, left: 16, right: 16 })
            .alignItems(HorizontalAlign.Center)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          } else {
            Column({ space: 12 }) {
              Row() {
                Text('v' + this.manifest.versionName + ' (' + String(this.manifest.versionCode) + ')')
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.textPrimary)
                  .layoutWeight(1)
                Text(formatBytes(this.manifest.sizeBytes))
                  .fontSize(13)
                  .fontColor(RokColor.textSecondary)
              }
              .width('100%')

              if (this.manifest.sha256.length > 0) {
                Text('SHA-256: ' + this.manifest.sha256.substring(0, 20) + '…')
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontColor(RokColor.textTertiary)
              }

              if (this.manifest.releaseNotes.length > 0) {
                Text(this.manifest.releaseNotes)
                  .fontSize(13)
                  .fontColor(RokColor.textSecondary)
                  .lineHeight(20)
                  .maxLines(6)
              }

              if (this.manifest.appGalleryUrl.length > 0) {
                Button(RBL($r('app.string.open_in_appgallery')))
                  .width('100%')
                  .height(46)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.accentText)
                  .backgroundColor(RokColor.accent)
                  .borderRadius(23)
                  .onClick(() => {
                    void this.getUiContext().openLink(this.manifest.appGalleryUrl, { appLinkingOnly: false });
                  })
              }

              if (this.manifest.enterpriseInstallUrl.length > 0) {
                Button(RBL($r('app.string.enterprise_distribution_install')))
                  .width('100%')
                  .height(46)
                  .fontSize(14)
                  .fontColor(RokColor.textPrimary)
                  .backgroundColor(RokColor.inputBg)
                  .borderRadius(23)
                  .onClick(() => {
                    void this.getUiContext().openLink(this.manifest.enterpriseInstallUrl, { appLinkingOnly: false });
                  })
              }

              Row() {
                ProgressButtonV2({
                  progress: this.manifest.sizeBytes > 0
                    ? Math.min(100, Math.round((this.progress.downloadedBytes / this.manifest.sizeBytes) * 100))
                    : 0,
                  content: this.downloading
                    ? RBL($r('app.string.verifying')) + formatBytes(this.progress.downloadedBytes)
                    : RBL($r('app.string.download_verify_hap')),
                  progressButtonWidth: LengthMetrics.vp(288),
                  progressButtonRadius: LengthMetrics.vp(22),
                  isEnabled: !this.downloading,
                  onClicked: () => {
                    void this.downloadAndShareHap();
                  }
                })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 4, bottom: 2 })

              if (this.progress.error.length > 0) {
                Text(this.progress.error)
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
