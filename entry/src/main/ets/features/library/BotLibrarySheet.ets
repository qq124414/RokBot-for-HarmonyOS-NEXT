import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { unifiedDataChannel } from '@kit.ArkData';
import { AttachmentTextPreview, CanvasSummaryItem, LibraryFileItem, TranscriptAttachment } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatBytes, formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokAttachmentPreviewSheet } from '../../components/common/RokAttachmentPreviewSheet';
import { RokIcon } from '../../components/common/RokIcon';
import { util } from '@kit.ArkTS';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import {
  inferStandardMimeType,
  isRichTextPreviewableName,
  openHarmonyNativePreviewOrShare,
  stagePreviewBufferToLocalFile
} from '../chat/MessageItemView';

@Builder
export function BotLibraryRouteBuilder(): void {
  RokRouteDestination({ routeName: 'library' }) {
    BotLibraryRouteView()
  }
}

@ComponentV2
struct BotLibraryRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    BotLibrarySheet({
      agentId: this.store.activeAgentId,
      onOpenCanvas: (cid: string) => {
        this.ws.activeCanvasId = cid;
        if (this.ws.tier === 'lg') {
          this.ws.navStack.clear(true);
          this.ws.secondaryKind = 'canvas';
        } else {
          this.ws.pushRoute('canvas');
        }
      },
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct BotLibrarySheet {
  @Param agentId: string = '';
  @Event onOpenCanvas: (canvasId: string) => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local canvases: Array<CanvasSummaryItem> = [];
  @Local files: Array<LibraryFileItem> = [];
  @Local loading: boolean = true;
  @Local uploading: boolean = false;
  @Local statusMessage: string = '';
  @Local docSheetOpen: boolean = false;
  @Local docSheetLoading: boolean = false;
  private docSheetOpenedAtMs: number = 0;
  private docSheetAnimatingOpen: boolean = false;
  // Guards against a dismissed sheet's late onDisappear (after its exit animation) closing a newer sheet.
  private docSheetOpenSeq: number = 0;
  private docSheetAppearedSeq: number = 0;
  private docSheetClosingSeqs: Array<number> = [];
  @Local docPdfLocalPath: string = '';
  @Local activePreviewFile: LibraryFileItem | null = null;
  @Local docPreview: AttachmentTextPreview = {
    ok: false,
    kind: 'text',
    title: '',
    mimeType: 'text/plain',
    text: '',
    sizeBytes: 0,
    truncated: false,
    error: ''
  };

  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private requestOpenLibraryDocSheet(): void {
    this.docSheetOpenedAtMs = Date.now();
    this.docSheetAnimatingOpen = true;
    if (this.docSheetOpen) {
      return;
    }
    this.docSheetOpenSeq += 1;
    setTimeout(() => {
      this.docSheetOpenedAtMs = Date.now();
      this.docSheetAnimatingOpen = true;
      this.docSheetOpen = true;
    }, 32);
  }

  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToAppear(): void {
    void this.reloadLibrary();
  }


  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async reloadLibrary(): Promise<void> {
    if (this.agentId.length === 0) {
      this.loading = false;
      return;
    }
    this.loading = true;
    try {
      const core = this.store.requireCore();
      this.canvases = await core.listCanvases(this.agentId);
      this.files = await core.listLibraryFiles(this.agentId);
    } catch {
      this.statusMessage = RBL($r('app.string.could_not_load_library'));
    }
    this.loading = false;
  }

  private async copyAndUploadUri(srcUri: string, defaultName: string): Promise<void> {
    if (this.agentId.length === 0) {
      return;
    }
    this.uploading = true;
    try {
      const ctx = this.getUiContext();
      const slash = srcUri.lastIndexOf('/');
      const rawName = slash >= 0 ? decodeURIComponent(srcUri.substring(slash + 1)) : defaultName;
      const safeName = rawName.length > 0 ? rawName : defaultName;
      const tmpPath = ctx.cacheDir + '/lib_up_' + String(Date.now()) + '_' + safeName.replace(/[^A-Za-z0-9._-]/g, '_');

      const src = fileIo.openSync(srcUri, fileIo.OpenMode.READ_ONLY);
      const dst = fileIo.openSync(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.copyFile(src.fd, dst.fd);
      } finally {
        fileIo.closeSync(src);
        fileIo.closeSync(dst);
      }

      await this.store.requireCore().uploadLibraryFile(this.agentId, tmpPath, safeName);
      try {
        fileIo.unlinkSync(tmpPath);
      } catch {}
      await this.reloadLibrary();
    } catch {
      this.statusMessage = RBL($r('app.string.file_upload_failed'));
    }
    this.uploading = false;
  }

  private async pickAndUpload(): Promise<void> {
    try {
      const docPicker = new picker.DocumentViewPicker(this.getUiContext());
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 5;
      const uris = await docPicker.select(opts);
      for (let i = 0; i < uris.length; i++) {
        await this.copyAndUploadUri(uris[i], 'file_' + String(i + 1));
      }
    } catch {
      // Canceled
    }
  }

  private async openLibrarySystemPreview(item: LibraryFileItem, inlineText: string = ''): Promise<void> {
    try {
      const ctx = this.getUiContext();
      const mime = inferStandardMimeType(item.name, item.mimeType);
      const localPath = inlineText.length > 0
        ? stagePreviewBufferToLocalFile(ctx, item.name, mime, new util.TextEncoder().encodeInto(inlineText))
        : await this.store.requireCore().downloadLibraryFileToTemp(this.agentId, item.path, item.name);
      if (localPath.length === 0) {
        return;
      }
      const opened = await openHarmonyNativePreviewOrShare(ctx, localPath, item.name, mime);
      if (!opened) {
        this.statusMessage = RBL($r('app.string.preview_unavailable_use_save_to_export'));
      }
    } catch {
      this.statusMessage = RBL($r('app.string.preview_unavailable_use_save_to_export'));
    }
  }

  private async previewLibraryFile(item: LibraryFileItem): Promise<void> {
    const isPdf = item.mimeType.toLowerCase() === 'application/pdf' || /\.pdf$/i.test(item.name);
    if (isPdf) {
      this.activePreviewFile = item;
      this.docPdfLocalPath = '';
      this.docPreview = {
        ok: false,
        kind: 'pdf',
        title: item.name,
        mimeType: 'application/pdf',
        text: '',
        sizeBytes: item.sizeBytes,
        truncated: false,
        error: ''
      };
      this.docSheetLoading = true;
      this.requestOpenLibraryDocSheet();
      try {
        const localPath = await this.store.requireCore().downloadLibraryFileToTemp(this.agentId, item.path, item.name);
        if (localPath.length === 0) {
          throw new Error(RBL($r('app.string.could_not_stage_pdf_file')));
        }
        this.docPdfLocalPath = localPath;
        this.docPreview = {
          ok: true,
          kind: 'pdf',
          title: item.name,
          mimeType: 'application/pdf',
          text: '',
          sizeBytes: item.sizeBytes,
          truncated: false,
          error: ''
        };
      } catch (err) {
        this.docPreview = {
          ok: false,
          kind: 'pdf',
          title: item.name,
          mimeType: 'application/pdf',
          text: '',
          sizeBytes: item.sizeBytes,
          truncated: false,
          error: (err as Error).message || RBL($r('app.string.could_not_load_pdf'))
        };
      } finally {
        this.docSheetLoading = false;
      }
      return;
    }
    if (isRichTextPreviewableName(item.name, item.mimeType)) {
      this.activePreviewFile = item;
      this.docPdfLocalPath = '';
      this.docSheetLoading = true;
      this.requestOpenLibraryDocSheet();
      const att: TranscriptAttachment = {
        name: item.name,
        path: item.path,
        mimeType: item.mimeType,
        sizeBytes: item.sizeBytes,
        url: '',
        localUri: ''
      };
      try {
        this.docPreview = await this.store.requireCore().readAttachmentTextPreview(this.agentId, att);
      } catch (err) {
        this.docPreview = {
          ok: false,
          kind: 'text',
          title: item.name,
          mimeType: item.mimeType || 'text/plain',
          text: '',
          sizeBytes: item.sizeBytes,
          truncated: false,
          error: (err as Error).message || RBL($r('app.string.could_not_read_file'))
        };
      } finally {
        this.docSheetLoading = false;
      }
      return;
    }
    await this.openLibrarySystemPreview(item);
  }

  @Builder
  private buildLibraryDocSheet() {
    RokAttachmentPreviewSheet({
      preview: this.docPreview,
      loading: this.docSheetLoading,
      pdfLocalPath: this.docPdfLocalPath,
      onOpenSystemPreview: () => {
        if (this.activePreviewFile !== null) {
          const target = this.activePreviewFile;
          const inlineText = (this.docPreview.ok && !this.docPreview.truncated) ? this.docPreview.text : '';
          if (this.docPreview.kind !== 'html') {
            this.docSheetOpen = false;
          }
          void this.openLibrarySystemPreview(target, inlineText);
        }
      },
      onSaveToFiles: () => {
        if (this.activePreviewFile !== null) {
          void this.saveFileToDevice(this.activePreviewFile);
        }
      },
      onClose: () => {
        this.docSheetOpen = false;
      }
    })
  }

  private async saveFileToDevice(item: LibraryFileItem): Promise<void> {
    try {
      const localPath = await this.store.requireCore().downloadLibraryFileToTemp(this.agentId, item.path, item.name);
      if (localPath.length === 0) {
        return;
      }
      const docPicker = new picker.DocumentViewPicker(this.getUiContext());
      const saveOpts = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [item.name];
      const destUris = await docPicker.save(saveOpts);
      if (destUris.length === 0) {
        return;
      }
      const src = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
      const dst = fileIo.openSync(destUris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.copyFile(src.fd, dst.fd);
      } finally {
        fileIo.closeSync(src);
        fileIo.closeSync(dst);
      }
      this.statusMessage = RBL($r('app.string.saved_to_files'));
    } catch {
      // Ignore cancel
    }
  }

  private promptDeleteFile(item: LibraryFileItem): void {
    this.getUIContext().showAlertDialog({
      title: RBL($r('app.string.delete_reference_file')),
      message: RBL($r('app.string.delete_x_from_this_bot_library_this_cannot_b'), item.name),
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
          void this.deleteFileConfirmed(item);
        }
      }
    });
  }

  private async deleteFileConfirmed(item: LibraryFileItem): Promise<void> {
    await this.store.requireCore().deleteLibraryFile(this.agentId, item.path);
    await this.reloadLibrary();
  }

  build() {
    Column({ space: 12 }) {
      // Header
      RokPageHeader({ title: RBL($r('app.string.library')), onBack: () => this.onClose() }) {
        Row({ space: 5 }) {
          RokIcon({ name: 'upload', iconSize: 15, color: RokColor.accentText })
          Text(this.uploading ? RBL($r('app.string.uploading')) : RBL($r('app.string.upload')))
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
        }
        .height(36)
        .padding({ left: 14, right: 14 })
        .alignItems(VerticalAlign.Center)
        .backgroundColor(RokColor.accent)
        .borderRadius(18)
        .onClick(() => {
          void this.pickAndUpload();
        })
      }

      if (this.statusMessage.length > 0) {
        Text(this.statusMessage)
          .fontSize(12)
          .fontColor(RokColor.textSecondary)
          .padding({ left: 20, right: 20 })
      }

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 16 }) {
            // Section 1: Bot Canvases ("页面" before files, matching iOS RBLibrary)
            Column({ space: 8 }) {
              Text(RBL($r('app.string.pages_canvases')))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textSecondary)

              if (this.canvases.length === 0) {
                Text(RBL($r('app.string.canvases_this_bot_makes_show_up_here')))
                  .fontSize(13)
                  .fontColor(RokColor.textTertiary)
                  .padding(14)
                  .width('100%')
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(14)
              } else {
                Repeat<CanvasSummaryItem>(this.canvases)
                  .each((ri: RepeatItem<CanvasSummaryItem>) => {
                    Row({ space: 10 }) {
                      RokIcon({ name: 'layers', iconSize: 18, color: RokColor.textPrimary })
                      Column({ space: 2 }) {
                        Text(ri.item.title || RBL($r('app.string.untitled_canvas')))
                          .fontSize(14)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.textPrimary)
                        Text(
                          (ri.item.visibility === 'PUBLIC' ? RBL($r('app.string.public')) : RBL($r('app.string.private'))) +
                          formatShortTime(ri.item.updatedAtMs)
                        )
                          .fontSize(12)
                          .fontColor(RokColor.textSecondary)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(RokColor.cardBg)
                    .borderRadius(16)
                    .border({ width: 1, color: RokColor.cardBorder })
                    .onClick(() => this.onOpenCanvas(ri.item.id))
                  })
                  .key((cv: CanvasSummaryItem) => cv.id + '_' + cv.title + '_' + cv.visibility + '_' + String(cv.updatedAtMs))
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            // Section 2: Reference Files
            Column({ space: 8 }) {
              Text(RBL($r('app.string.reference_files_drop_supported')))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(RokColor.textSecondary)

              if (this.files.length === 0) {
                Text(RBL($r('app.string.no_reference_files_yet')))
                  .fontSize(13)
                  .fontColor(RokColor.textTertiary)
                  .padding(14)
                  .width('100%')
                  .backgroundColor(RokColor.cardBg)
                  .borderRadius(14)
              } else {
                Repeat<LibraryFileItem>(this.files)
                  .each((ri: RepeatItem<LibraryFileItem>) => {
                    Row({ space: 10 }) {
                      RokIcon({ name: 'folder', iconSize: 18, color: RokColor.textPrimary })
                      Column({ space: 2 }) {
                        Text(ri.item.name)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(RokColor.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(formatBytes(ri.item.sizeBytes) + ' · ' + formatShortTime(ri.item.updatedAtMs))
                          .fontSize(11)
                          .fontColor(RokColor.textSecondary)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      .onClick(() => {
                        void this.previewLibraryFile(ri.item);
                      })

                      Row() {
                        RokIcon({ name: 'download', iconSize: 16, color: RokColor.textSecondary })
                      }
                      .padding(6)
                      .onClick(() => {
                        void this.saveFileToDevice(ri.item);
                      })

                      Row() {
                        RokIcon({ name: 'trash', iconSize: 16, color: RokColor.danger })
                      }
                      .padding(6)
                      .onClick(() => {
                        this.promptDeleteFile(ri.item);
                      })
                    }
                    .width('100%')
                    .padding(12)
                    .backgroundColor(RokColor.cardBg)
                    .borderRadius(16)
                    .border({ width: 1, color: RokColor.cardBorder })
                  })
                  .key((f: LibraryFileItem) => f.path)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: Math.max(28, this.avoidBottomVp + 16) })
        }
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring)
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .bindSheet(this.docSheetOpen, this.buildLibraryDocSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: false,
      preferType: SheetType.BOTTOM,
      blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
      backgroundColor: Color.Transparent,
      onWillAppear: () => {
        this.docSheetAppearedSeq = this.docSheetOpenSeq;
        this.docSheetOpenedAtMs = Date.now();
        this.docSheetAnimatingOpen = true;
      },
      onAppear: () => {
        this.docSheetAnimatingOpen = false;
      },
      onWillDismiss: (dismissAction: DismissSheetAction) => {
        if ((dismissAction.reason === DismissReason.TOUCH_OUTSIDE ||
          dismissAction.reason === DismissReason.SLIDE_DOWN) &&
          (this.docSheetAnimatingOpen || Date.now() - this.docSheetOpenedAtMs < 680)) {
          return;
        }
        this.docSheetAnimatingOpen = false;
        this.docSheetOpen = false;
        dismissAction.dismiss();
      },
      onWillDisappear: () => {
        this.docSheetClosingSeqs.push(this.docSheetAppearedSeq);
        if (this.docSheetClosingSeqs.length > 8) {
          this.docSheetClosingSeqs.shift();
        }
      },
      onDisappear: () => {
        const closingSeq = this.docSheetClosingSeqs.length > 0
          ? (this.docSheetClosingSeqs.shift() as number)
          : this.docSheetAppearedSeq;
        if (closingSeq !== this.docSheetOpenSeq) {
          return;
        }
        this.docSheetAnimatingOpen = false;
        this.docSheetOpen = false;
      }
    })
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onDrop((event: DragEvent) => {
      try {
        const data = event.getData();
        if (!data) return;
        const recs = data.getRecords();
        for (let i = 0; i < recs.length; i++) {
          const rec = recs[i];
          if (rec instanceof unifiedDataChannel.File && rec.uri && rec.uri.length > 0) {
            void this.copyAndUploadUri(rec.uri, 'dropped_file');
          }
        }
      } catch {}
    })
  }
}
