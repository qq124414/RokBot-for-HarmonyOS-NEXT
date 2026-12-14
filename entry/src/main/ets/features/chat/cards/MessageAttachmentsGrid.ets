import { common } from '@kit.AbilityKit';
import {
  detectCodeLanguage,
  extractInlineHtmlBlock,
  isLocalBundleFileUri,
  TranscriptAttachment
} from '@rokbot/core';
import { detectOfficeDocumentKind } from '../../../components/common/RokOfficeHtmlRenderer';
import { RokIcon } from '../../../components/common/RokIcon';
import { RokInlineWebCard } from '../../../components/common/RokInlineWebCard';
import { RokAppStore } from '../../../state/RokAppStore';
import { formatBytes, RBL } from '../../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../../theme/RokHarmonyEffects';
import { RokColor } from '../../../theme/RokTheme';
import {
  isRichTextPreviewableName,
  peekStoreCachedImageSource,
  saveMultipleAttachmentImagesToGallery,
  saveTranscriptAttachmentToSystemFiles
} from '../AttachmentActionHelper';
import {
  BubbleImageLayout,
  computeBubbleImageLayout,
  lookupCachedImageHeightVp,
  lookupCachedImageRatio,
  probeSandboxImageAspectRatio
} from './BubbleImageLayoutHelper';

export function computeMessageAttachmentKey(att: TranscriptAttachment, idx: number): string {
  let raw: string = '';
  if (att.path.length > 0) {
    raw = att.path.slice(0, 180);
  } else if (att.url.startsWith('data:')) {
    raw = 'inline:' + String(att.url.length) + ':' + att.url.slice(0, 48);
  } else if (att.url.length > 0) {
    raw = att.url.slice(0, 180);
  } else {
    raw = att.name.slice(0, 120);
  }
  return String(idx) + '::' + raw;
}

export function isMessageImageAttachment(att: TranscriptAttachment): boolean {
  if (att.mimeType.toLowerCase().startsWith('image/') || /^data:image\//i.test(att.url)) {
    return true;
  }
  const probe = (att.name + ' ' + att.path + ' ' + (att.url.startsWith('data:') ? '' : att.url)).toLowerCase();
  return /\.(png|jpe?g|webp|gif|svg|heic)(?:[?#\s]|$)/i.test(probe);
}

export function isMessageVideoAttachment(att: TranscriptAttachment): boolean {
  if (att.mimeType.toLowerCase().startsWith('video/') || /^data:video\//i.test(att.url)) {
    return true;
  }
  const probe = (att.name + ' ' + att.path + ' ' + (att.url.startsWith('data:') ? '' : att.url)).toLowerCase();
  return /\.(mp4|mov|webm|m4v|mkv)(?:[?#\s]|$)/i.test(probe);
}

export function isMessageHtmlAttachment(att: TranscriptAttachment): boolean {
  const probe = (att.name + ' ' + att.path + ' ' + (att.url.startsWith('data:') ? '' : att.url)).toLowerCase();
  return att.mimeType.toLowerCase() === 'text/html' || /\.(html?|xhtml)(?:[?#\s]|$)/i.test(probe);
}

export function resolveAttachmentKindLabel(att: TranscriptAttachment): string {
  const ref = (att.name || att.path || att.url).toLowerCase();
  const mime = (att.mimeType || '').toLowerCase();
  if (mime === 'application/pdf' || /\.pdf(?:[?#]|$)/i.test(ref)) return RBL($r('app.string.pdf'));
  const officeKind = detectOfficeDocumentKind(ref, mime);
  if (officeKind === 'word') return RBL($r('app.string.word_document'));
  if (officeKind === 'excel') return RBL($r('app.string.excel_spreadsheet'));
  if (officeKind === 'ppt') return RBL($r('app.string.ppt_presentation'));
  if (mime === 'text/html' || /\.(html?|xhtml)(?:[?#]|$)/i.test(ref)) return RBL($r('app.string.html'));
  if (mime === 'text/markdown' || /\.(md|markdown|mdx)(?:[?#]|$)/i.test(ref)) return RBL($r('app.string.markdown'));
  if (mime === 'application/json' || /\.(json|jsonc|json5|ndjson)(?:[?#]|$)/i.test(ref)) return 'JSON';
  if (mime === 'text/csv' || /\.csv(?:[?#]|$)/i.test(ref)) return 'CSV';
  if (mime.includes('tab-separated') || /\.tsv(?:[?#]|$)/i.test(ref)) return 'TSV';
  if (mime.startsWith('video/') || /\.(mp4|mov|webm|mkv|avi)(?:[?#]|$)/i.test(ref)) {
    return RBL($r('app.string.video'));
  }
  if (mime.startsWith('audio/') || /\.(mp3|wav|m4a|aac|flac|ogg|opus)(?:[?#]|$)/i.test(ref)) {
    return RBL($r('app.string.audio'));
  }
  if (/\.(zip|tar|gz|tgz|7z|rar)(?:[?#]|$)/i.test(ref)) {
    return RBL($r('app.string.archive'));
  }
  if (isRichTextPreviewableName(ref, mime)) {
    const langInfo = detectCodeLanguage(att.name || att.path || att.url, mime);
    if (langInfo.isCode) {
      return langInfo.label + ' ' + RBL($r('app.string.code'));
    }
    return RBL($r('app.string.text_code'));
  }
  return RBL($r('app.string.attachment'));
}

@ComponentV2
export struct MessageAttachmentsGrid {
  @Param agentId: string = '';
  @Param entryText: string = '';
  @Param isUserBubble: boolean = false;
  @Param attachments: Array<TranscriptAttachment> = [];
  @Param maxInnerWidthVp: number = 260;
  @Param savingAttachmentKey: string = '';
  @Param hydratedImages: Map<string, string> = new Map<string, string>();
  @Param hydratedVideos: Map<string, string> = new Map<string, string>();
  @Param loadingVideoKeys: Set<string> = new Set<string>();
  @Param imageAspectByKey: Map<string, number> = new Map<string, number>();
  @Param failedHydration: Set<string> = new Set<string>();
  @Param imageDecodeFailed: Set<string> = new Set<string>();

  @Event onRecordImageDimensions: (att: TranscriptAttachment, idx: number, width: number, height: number) => void = () => {};
  @Event onMarkImageDecodeFailed: (key: string) => void = () => {};
  @Event onOpenFullImage: (att: TranscriptAttachment, resolvedSrc: string, idx: number) => void = () => {};
  @Event onStageInlineVideo: (att: TranscriptAttachment, idx: number) => void = () => {};
  @Event onOpenSystemPreview: (att: TranscriptAttachment) => void = () => {};
  @Event onOpenInlineHtmlSheet: (att: TranscriptAttachment, preloadedHtml: string) => void = () => {};
  @Event onTapFileAttachment: (att: TranscriptAttachment, idx: number) => void = () => {};

  private readonly store: RokAppStore = RokAppStore.getInstance();

  private resolvedImageSource(att: TranscriptAttachment, idx: number): string {
    const key = computeMessageAttachmentKey(att, idx);
    if (this.imageDecodeFailed.has(key)) {
      return '';
    }
    if (att.localUri.length > 0) {
      return att.localUri;
    }
    if (att.url.startsWith('data:') || isLocalBundleFileUri(att.url)) {
      return att.url;
    }
    const hydrated = this.hydratedImages.get(key) ?? '';
    if (hydrated.length > 0) {
      return hydrated;
    }
    const cached = peekStoreCachedImageSource(this.store, this.agentId, att);
    if (cached.length > 0) {
      return cached;
    }
    if (this.failedHydration.has(key) && /^https?:\/\//i.test(att.url)) {
      return att.url;
    }
    return '';
  }

  private resolvedVideoUri(att: TranscriptAttachment, idx: number): string {
    if (att.localUri.startsWith('file://')) {
      return att.localUri;
    }
    if (att.url.startsWith('data:video/') || isLocalBundleFileUri(att.url)) {
      return att.url;
    }
    return this.hydratedVideos.get(computeMessageAttachmentKey(att, idx)) ?? '';
  }

  private isImageHydrationFailed(att: TranscriptAttachment, idx: number): boolean {
    const key = computeMessageAttachmentKey(att, idx);
    if (this.imageDecodeFailed.has(key)) {
      return true;
    }
    return this.failedHydration.has(key) && this.resolvedImageSource(att, idx).length === 0;
  }

  private shouldSyncLoadImage(src: string): boolean {
    if (src.length === 0) return false;
    if (isLocalBundleFileUri(src)) return true;
    return src.startsWith('data:image/') && src.length <= 180000;
  }

  private resolveBubbleImageLayout(att: TranscriptAttachment, idx: number, resolvedSrc: string): BubbleImageLayout {
    const maxW = Math.min(264, this.maxInnerWidthVp);
    const localKey = computeMessageAttachmentKey(att, idx);
    let ratio = this.imageAspectByKey.get(localKey) ?? 0;
    if (ratio <= 0) {
      ratio = lookupCachedImageRatio(this.agentId, att);
    }
    if (ratio <= 0 && isLocalBundleFileUri(resolvedSrc)) {
      ratio = probeSandboxImageAspectRatio(resolvedSrc);
    }
    return computeBubbleImageLayout(ratio, maxW);
  }

  private cachedAttachmentImageHeightVp(att: TranscriptAttachment): number {
    return lookupCachedImageHeightVp(this.agentId, att, Math.min(264, this.maxInnerWidthVp));
  }

  private imageAttachmentIndices(): Array<number> {
    const indices: Array<number> = [];
    for (let i = 0; i < this.attachments.length; i++) {
      if (isMessageImageAttachment(this.attachments[i]) && !this.isImageHydrationFailed(this.attachments[i], i)) {
        indices.push(i);
      }
    }
    return indices;
  }

  build() {
    Column({ space: 6 }) {
      Repeat<TranscriptAttachment>(this.attachments)
        .each((attItem: RepeatItem<TranscriptAttachment>) => {
          if (isMessageImageAttachment(attItem.item) && !this.isImageHydrationFailed(attItem.item, attItem.index)) {
            if (this.resolvedImageSource(attItem.item, attItem.index).length > 0) {
              if (this.resolveBubbleImageLayout(
                attItem.item,
                attItem.index,
                this.resolvedImageSource(attItem.item, attItem.index)
              ).hasExactSize) {
                Image(this.resolvedImageSource(attItem.item, attItem.index))
                  .width(this.resolveBubbleImageLayout(
                    attItem.item,
                    attItem.index,
                    this.resolvedImageSource(attItem.item, attItem.index)
                  ).widthVp)
                  .height(this.resolveBubbleImageLayout(
                    attItem.item,
                    attItem.index,
                    this.resolvedImageSource(attItem.item, attItem.index)
                  ).heightVp)
                  .objectFit(this.resolveBubbleImageLayout(
                    attItem.item,
                    attItem.index,
                    this.resolvedImageSource(attItem.item, attItem.index)
                  ).fit)
                  .orientation(ImageRotateOrientation.AUTO)
                  .interpolation(ImageInterpolation.Medium)
                  .autoResize(true)
                  .syncLoad(this.shouldSyncLoadImage(this.resolvedImageSource(attItem.item, attItem.index)))
                  .borderRadius(14)
                  .clip(true)
                  .backgroundColor(RokColor.cardBg)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onComplete((ev) => {
                    if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                      this.onRecordImageDimensions(attItem.item, attItem.index, ev.width, ev.height);
                    }
                  })
                  .onError(() => {
                    this.onMarkImageDecodeFailed(computeMessageAttachmentKey(attItem.item, attItem.index));
                  })
                  .onClick(() => {
                    this.onOpenFullImage(attItem.item, this.resolvedImageSource(attItem.item, attItem.index), attItem.index);
                  })
              } else {
                Image(this.resolvedImageSource(attItem.item, attItem.index))
                  .width(Math.min(264, this.maxInnerWidthVp))
                  .constraintSize({
                    maxWidth: Math.min(264, this.maxInnerWidthVp),
                    minHeight: 68,
                    maxHeight: 260
                  })
                  .objectFit(ImageFit.Contain)
                  .orientation(ImageRotateOrientation.AUTO)
                  .interpolation(ImageInterpolation.Medium)
                  .autoResize(true)
                  .syncLoad(this.shouldSyncLoadImage(this.resolvedImageSource(attItem.item, attItem.index)))
                  .borderRadius(14)
                  .clip(true)
                  .backgroundColor(RokColor.cardBg)
                  .clickEffect(RokHarmonyEffects.tactileLight())
                  .onComplete((ev) => {
                    if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                      this.onRecordImageDimensions(attItem.item, attItem.index, ev.width, ev.height);
                    }
                  })
                  .onError(() => {
                    this.onMarkImageDecodeFailed(computeMessageAttachmentKey(attItem.item, attItem.index));
                  })
                  .onClick(() => {
                    this.onOpenFullImage(attItem.item, this.resolvedImageSource(attItem.item, attItem.index), attItem.index);
                  })
              }
            } else {
              Row({ space: 8 }) {
                LoadingProgress()
                  .width(18)
                  .height(18)
                  .color(RokColor.textSecondary)
                Text(RBL($r('app.string.loading_image')))
                  .fontSize(13)
                  .fontColor(RokColor.textSecondary)
              }
              .width(Math.min(264, this.maxInnerWidthVp))
              .height(
                this.cachedAttachmentImageHeightVp(attItem.item) > 0
                  ? this.cachedAttachmentImageHeightVp(attItem.item)
                  : 148
              )
              .justifyContent(FlexAlign.Center)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(14)
              .border({ width: 0.6, color: RokColor.cardBorder })
            }
          } else if (isMessageVideoAttachment(attItem.item)) {
            Column({ space: 0 }) {
              if (this.resolvedVideoUri(attItem.item, attItem.index).length > 0) {
                Video({ src: this.resolvedVideoUri(attItem.item, attItem.index) })
                  .width('100%')
                  .height(156)
                  .objectFit(ImageFit.Contain)
                  .controls(true)
                  .autoPlay(false)
                  .backgroundColor('#000000')
                  .onError(() => {
                    this.onOpenSystemPreview(attItem.item);
                  })
              } else {
                Column({ space: 8 }) {
                  if (this.loadingVideoKeys.has(computeMessageAttachmentKey(attItem.item, attItem.index))) {
                    LoadingProgress()
                      .width(24)
                      .height(24)
                      .color('#FFFFFF')
                  } else {
                    Row() {
                      RokIcon({ name: 'play', iconSize: 20, color: '#FFFFFF' })
                    }
                    .width(42)
                    .height(42)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor('#59FFFFFF')
                    .borderRadius(21)
                  }
                  Text(RBL($r('app.string.load_video_preview')))
                    .fontSize(12)
                    .fontColor('#CCFFFFFF')
                }
                .width('100%')
                .height(148)
                .justifyContent(FlexAlign.Center)
                .backgroundColor('#14161D')
                .onClick(() => {
                  RokHarmonyEffects.hapticTap();
                  this.onStageInlineVideo(attItem.item, attItem.index);
                })
              }

              Row({ space: 8 }) {
                Column({ space: 1 }) {
                  Text(attItem.item.name.length > 0 ? attItem.item.name : RBL($r('app.string.video')))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (attItem.item.sizeBytes > 0) {
                    Text(formatBytes(attItem.item.sizeBytes))
                      .fontSize(11)
                      .fontColor(RokColor.textSecondary)
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(RBL($r('app.string.system_view')))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.blueAccent)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .backgroundColor(RokColor.accentSoft)
                  .borderRadius(12)
                  .onClick(() => {
                    this.onOpenSystemPreview(attItem.item);
                  })
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .backgroundColor(RokColor.cardBg)
            }
            .width(Math.min(264, this.maxInnerWidthVp))
            .borderRadius(14)
            .clip(true)
            .border({ width: 0.6, color: RokColor.cardBorder })
          } else if (isMessageHtmlAttachment(attItem.item)) {
            RokInlineWebCard({
              agentId: this.agentId,
              title: attItem.item.name,
              attachment: attItem.item,
              fallbackHtmlContent: extractInlineHtmlBlock(this.entryText),
              cardWidthVp: Math.min(292, this.maxInnerWidthVp),
              onOpenFull: (preloadedHtml?: string) => {
                this.onOpenInlineHtmlSheet(attItem.item, preloadedHtml ?? '');
              }
            })
          } else {
            Row({ space: 10 }) {
              SymbolGlyph(
                /\.(html?|xhtml)$/i.test(attItem.item.name || attItem.item.path) || attItem.item.mimeType === 'text/html'
                  ? $r('sys.symbol.globe_badge_heart')
                  : $r('sys.symbol.doc_text')
              )
                .fontSize(21)
                .fontColor([this.isUserBubble ? RokColor.bubbleUserText : RokColor.blueAccent])
              Column({ space: 2 }) {
                Text(attItem.item.name.length > 0 ? attItem.item.name : RBL($r('app.string.attachment_2')))
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.isUserBubble ? RokColor.bubbleUserText : RokColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(
                  this.savingAttachmentKey === computeMessageAttachmentKey(attItem.item, attItem.index)
                    ? RBL($r('app.string.opening'))
                    : (resolveAttachmentKindLabel(attItem.item) +
                      (attItem.item.sizeBytes > 0 ? ' | ' + formatBytes(attItem.item.sizeBytes) : '') +
                      ' | ' + RBL($r('app.string.tap_to_preview')))
                )
                  .fontSize(12)
                  .fontColor(this.isUserBubble ? '#CCFFFFFF' : RokColor.textSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              RokIcon({
                name: 'chevronRight',
                iconSize: 15,
                color: this.isUserBubble ? '#CCFFFFFF' : RokColor.textTertiary
              })
            }
            .width(this.maxInnerWidthVp)
            .padding(11)
            .backgroundColor(this.isUserBubble ? '#26FFFFFF' : RokColor.cardBg)
            .borderRadius(14)
            .border({ width: 0.6, color: this.isUserBubble ? '#33FFFFFF' : RokColor.cardBorder })
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              this.onTapFileAttachment(attItem.item, attItem.index);
            })
          }
        })
        .key((att: TranscriptAttachment, idx: number) =>
          computeMessageAttachmentKey(att, idx) + '::' +
          (this.resolvedImageSource(att, idx).length > 0
            ? ('ready:' + String(Math.round((this.imageAspectByKey.get(computeMessageAttachmentKey(att, idx)) ?? 0) * 100)))
            : (this.resolvedVideoUri(att, idx).length > 0
              ? 'vready'
              : (this.loadingVideoKeys.has(computeMessageAttachmentKey(att, idx))
                ? 'vload'
                : (this.isImageHydrationFailed(att, idx) ? 'fail' : 'wait'))))
        )

      if (this.imageAttachmentIndices().length >= 2) {
        Row({ space: 8 }) {
          Text(RBL($r('app.string.save_all_images_btn'), String(this.imageAttachmentIndices().length)))
            .fontSize(12)
            .fontColor(this.isUserBubble ? '#CCFFFFFF' : RokColor.textSecondary)

          SaveButton({
            icon: SaveIconStyle.FULL_FILLED,
            text: SaveDescription.DOWNLOAD,
            buttonType: ButtonType.Capsule
          })
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#141414')
            .iconColor('#141414')
            .backgroundColor('#FFFFFF')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
              const indices = this.imageAttachmentIndices();
              const imgs: Array<TranscriptAttachment> = [];
              const srcs: Array<string> = [];
              for (let i = 0; i < indices.length; i++) {
                const idx = indices[i];
                imgs.push(this.attachments[idx]);
                srcs.push(this.resolvedImageSource(this.attachments[idx], idx));
              }
              const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
              if (result === SaveButtonOnClickResult.SUCCESS) {
                void saveMultipleAttachmentImagesToGallery(ctx, this.getUIContext(), this.store, this.agentId, imgs, srcs);
              } else if (imgs.length > 0) {
                void saveTranscriptAttachmentToSystemFiles(ctx, this.getUIContext(), this.store, this.agentId, imgs[0], srcs[0], '');
              }
            })
        }
        .padding({ top: 2, bottom: 2 })
      }
    }
    .width(this.maxInnerWidthVp)
  }
}
