import { webview } from '@kit.ArkWeb';
import { pasteboard } from '@kit.BasicServicesKit';
import { PdfView, pdfService, pdfViewManager } from '@kit.PDFKit';
import { AttachmentTextPreview } from '@rokbot/core';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatBytes, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor, RokTheme } from '../../theme/RokTheme';
import { RokMarkdownView } from '../markdown/RokMarkdownView';
import { detectCodeLanguage, parseDelimitedTable } from './RokCodeHighlighter';
import { RokCodeView } from './RokCodeView';
import { RokIcon } from './RokIcon';

const SANDBOX_PREVIEW_ORIGIN: string = 'https://preview.rokbot.local';
const SANDBOX_PREVIEW_DOC_URL: string = 'https://preview.rokbot.local/sheet.html';

function createSheetHtmlResponse(html: string): WebResourceResponse {
  const resp = new WebResourceResponse();
  resp.setResponseData(html);
  resp.setResponseEncoding('utf-8');
  resp.setResponseMimeType('text/html');
  resp.setResponseCode(200);
  resp.setReasonMessage('OK');
  resp.setResponseIsReady(true);
  return resp;
}

function createSheetEmptyResponse(): WebResourceResponse {
  const resp = new WebResourceResponse();
  resp.setResponseData('');
  resp.setResponseEncoding('utf-8');
  resp.setResponseMimeType('text/plain');
  resp.setResponseCode(204);
  resp.setReasonMessage('No Content');
  resp.setResponseIsReady(true);
  return resp;
}

function buildSandboxedHtmlDocument(rawHtml: string, isDark: boolean): string {
  const cspMeta = '<meta http-equiv="Content-Security-Policy" content="' +
    "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; " +
    "img-src data: blob: https://preview.rokbot.local; media-src data: blob:; font-src data:; connect-src 'none'; " +
    "frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'none'" +
    '">';
  const viewportMeta = '<meta name="viewport" content="width=device-width, initial-scale=1.0">';
  const bg = RokTheme.cssHex(RokColor.previewBg, isDark);
  const fg = RokTheme.cssHex(RokColor.webText, isDark);
  const fallbackStyle = '<style>:root{color-scheme:' + (isDark ? 'dark' : 'light') +
    ';}html{box-sizing:border-box;min-height:100%;background:' + bg + ';}*,*::before,*::after{box-sizing:inherit;}body{margin:0;min-height:100%;background:' +
    bg + ';color:' + fg + ';font-family:-apple-system,BlinkMacSystemFont,sans-serif;}</style>';
  const noFavicon = '<link rel="icon" href="data:,">';
  const headInjection = cspMeta + viewportMeta + noFavicon + fallbackStyle;
  if (/<head[\s>]/i.test(rawHtml)) {
    return rawHtml.replace(/<head([^>]*)>/i, '<head$1>' + headInjection);
  }
  if (/<html[\s>]/i.test(rawHtml)) {
    return rawHtml.replace(/<html([^>]*)>/i, '<html$1><head>' + headInjection + '</head>');
  }
  return '<!doctype html><html><head><meta charset="utf-8">' + headInjection + '</head><body>' + rawHtml + '</body></html>';
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokAttachmentPreviewSheet {
  @Param preview: AttachmentTextPreview = {
    ok: false,
    kind: 'text',
    title: '',
    mimeType: 'text/plain',
    text: '',
    sizeBytes: 0,
    truncated: false,
    error: ''
  };
  @Param loading: boolean = false;
  private get isDark(): boolean { return this.ui.effectiveDark; }
  @Param pdfLocalPath: string = '';

  @Event onOpenSystemPreview: () => void = () => {};
  @Event onSaveToFiles: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local activeTabIndex: number = 0;
  @Local markdownWidthVp: number = 0;
  @Local htmlWebReady: boolean = false;

  private readonly htmlWebController: webview.WebviewController = new webview.WebviewController();
  private readonly pdfController: pdfViewManager.PdfController = new pdfViewManager.PdfController();
  private loadedPdfPath: string = '';
  private webAttached: boolean = false;
  private htmlLoadedSignature: string = '';
  private htmlDocRev: number = 0;
  private htmlReadyFallbackTimer: number = -1;

  aboutToAppear(): void {
    this.syncPdfDocument();
  }

  aboutToDisappear(): void {
    if (this.htmlReadyFallbackTimer >= 0) {
      clearTimeout(this.htmlReadyFallbackTimer);
      this.htmlReadyFallbackTimer = -1;
    }
    this.webAttached = false;
    this.htmlWebReady = false;
    this.htmlLoadedSignature = '';
    if (this.loadedPdfPath.length > 0) {
      try { this.pdfController.releaseDocument(); } catch {}
      this.loadedPdfPath = '';
    }
  }

  private armHtmlReadyFallback(delayMs: number = 650): void {
    if (this.htmlReadyFallbackTimer >= 0) {
      clearTimeout(this.htmlReadyFallbackTimer);
    }
    this.htmlReadyFallbackTimer = setTimeout(() => {
      this.htmlReadyFallbackTimer = -1;
      this.htmlWebReady = true;
    }, delayMs);
  }

  private markHtmlWebReady(): void {
    if (this.htmlReadyFallbackTimer >= 0) {
      clearTimeout(this.htmlReadyFallbackTimer);
      this.htmlReadyFallbackTimer = -1;
    }
    this.htmlWebReady = true;
  }


  @Monitor('loading')
  onLoadingChanged(): void {
    if (this.loading) {
      this.webAttached = false;
      this.htmlWebReady = false;
      this.htmlLoadedSignature = '';
    } else if (this.webAttached && this.preview.ok && this.preview.kind === 'html') {
      this.reloadHtmlWeb(true);
    } else if (!this.loading && this.preview.ok && this.preview.kind === 'pdf') {
      this.syncPdfDocument();
    }
  }

  @Monitor('preview', 'ui.effectiveDark', 'pdfLocalPath')
  onPreviewChanged(): void {
    this.activeTabIndex = 0;
    this.htmlWebReady = false;
    this.htmlLoadedSignature = '';
    if (this.webAttached && this.preview.ok && this.preview.kind === 'html') {
      this.reloadHtmlWeb(true);
    }
    this.syncPdfDocument();
  }

  private syncPdfDocument(): void {
    if (this.loading || !this.preview.ok || this.preview.kind !== 'pdf' || this.pdfLocalPath.length === 0) {
      return;
    }
    if (this.loadedPdfPath === this.pdfLocalPath) {
      return;
    }
    try {
      if (this.loadedPdfPath.length > 0) {
        try { this.pdfController.releaseDocument(); } catch {}
      }
      this.loadedPdfPath = this.pdfLocalPath;
      void this.pdfController.loadDocument(this.pdfLocalPath);
    } catch {}
  }

  private currentHtmlSignature(): string {
    return (this.isDark ? 'd:' : 'l:') + this.preview.title + ':' + String(this.preview.text.length);
  }

  private reloadHtmlWeb(force: boolean = false): void {
    if (!this.webAttached || !this.preview.ok || this.preview.text.length === 0) {
      return;
    }
    const sig = this.currentHtmlSignature();
    if (!force && this.htmlLoadedSignature === sig) {
      return;
    }
    this.htmlDocRev += 1;
    if (!this.htmlWebReady) {
      this.armHtmlReadyFallback(650);
    }
    try {
      this.htmlWebController.loadUrl(SANDBOX_PREVIEW_DOC_URL + '?rev=' + String(this.htmlDocRev));
      this.htmlLoadedSignature = sig;
    } catch {}
  }

  private copyPreviewText(): void {
    if (this.preview.text.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.preview.text);
      void pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({
        message: RBL($r('app.string.copied_to_clipboard_2'))
      });
    } catch {}
  }

  private isCodeDocument(): boolean {
    if (this.preview.kind === 'code' || this.preview.kind === 'json') {
      return true;
    }
    if (this.preview.kind === 'text') {
      return detectCodeLanguage(this.preview.title, this.preview.mimeType).isCode;
    }
    return false;
  }

  private kindBadgeLabel(): string {
    if (this.preview.kind === 'pdf') {
      return RBL($r('app.string.pdf'));
    }
    if (this.preview.kind === 'html') {
      return RBL($r('app.string.html'));
    }
    if (this.preview.kind === 'markdown') {
      return RBL($r('app.string.markdown'));
    }
    if (this.preview.kind === 'json') {
      return 'JSON';
    }
    if (this.preview.kind === 'csv') {
      return /\.tsv$/i.test(this.preview.title) ? RBL($r('app.string.tsv_table')) : RBL($r('app.string.csv_table_2'));
    }
    const langInfo = detectCodeLanguage(this.preview.title, this.preview.mimeType);
    if (this.preview.kind === 'code' || langInfo.isCode) {
      return langInfo.label + ' ' + RBL($r('app.string.code'));
    }
    return RBL($r('app.string.document'));
  }

  private friendlyErrorMessage(): string {
    const raw = this.preview.error.trim();
    if (raw.length === 0) {
      return RBL($r('app.string.inline_preview_unavailable_open_in_system_pr'));
    }
    if (/lies outside the agent'?s media folders/i.test(raw)) {
      return RBL($r('app.string.this_file_is_inside_the_bot_workspace_and_th'));
    }
    return raw;
  }

  @Computed
  get delimitedRows(): Array<Array<string>> {
    const isTsv = /\.tsv$/i.test(this.preview.title) || this.preview.mimeType.includes('tab-separated');
    return parseDelimitedTable(this.preview.text, isTsv, 300);
  }

  @Builder
  private buildDelimitedTableView() {
    Column({ space: 0 }) {
      if (this.delimitedRows.length === 0) {
        this.buildCodeView('plain')
      } else {
        Scroll() {
          List({ space: 0 }) {
            Repeat<Array<string>>(this.delimitedRows)
              .each((ri: RepeatItem<Array<string>>) => {
                ListItem() {
                  Row({ space: 0 }) {
                    Text(ri.index === 0 ? '#' : String(ri.index))
                      .fontFamily('monospace')
                      .fontSize(11.5)
                      .fontColor(RokColor.textTertiary)
                      .textAlign(TextAlign.End)
                      .width(42)
                      .padding({ left: 8, right: 10, top: 8, bottom: 8 })
                      .border({ width: { right: 0.6 }, color: RokColor.cardBorder })

                    Repeat<string>(ri.item)
                      .each((cellItem: RepeatItem<string>) => {
                        Text(cellItem.item)
                          .fontSize(12.5)
                          .fontWeight(ri.index === 0 ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(RokColor.textPrimary)
                          .maxLines(3)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ minWidth: 96, maxWidth: 220 })
                          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                          .border({ width: { right: 0.6 }, color: RokColor.cardBorder })
                          .copyOption(CopyOptions.LocalDevice)
                      })
                      .key((cell: string, cIdx: number) => String(ri.index) + '_' + String(cIdx) + '_' + cell.slice(0, 32))
                  }
                  .backgroundColor(
                    ri.index === 0
                      ? RokColor.codeHeaderBg
                      : (ri.index % 2 === 0 ? RokColor.bgElevated : RokColor.codeBg)
                  )
                  .border({ width: { bottom: 0.6 }, color: RokColor.cardBorder })
                }
              })
              .key((row: Array<string>, rIdx: number) =>
                'csv_r_' + String(rIdx) + '_' + String(row.length) + '_' + (row.length > 0 ? row[0].slice(0, 24) : '')
              )
              .virtualScroll({
                totalCount: this.delimitedRows.length,
                reusable: true,
                memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
              })
          }
          .cachedCount(10)
          .padding({ bottom: Math.max(28, this.ui.avoidBottomVp + 16) })
          .edgeEffect(EdgeEffect.Spring)
          .height('100%')
        }
        .align(Alignment.TopStart)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Auto)
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private buildCodeView(langOverride: string = '') {
    RokCodeView({
      code: this.preview.text,
      langHint: langOverride.length > 0 ? langOverride : (this.preview.title || this.preview.mimeType),
      showLineNumbers: true,
      showToolbar: true,
      defaultWrap: false,
      truncatedNotice: this.preview.truncated,
      bottomPaddingVp: Math.max(28, this.ui.avoidBottomVp + 16)
    })
  }

  @Builder
  private buildSourceScrollView() {
    Scroll() {
      Column({ space: 10 }) {
        if (this.preview.truncated) {
          Text(RBL($r('app.string.showing_partial_preview_for_large_file_tap_s')))
            .fontSize(12)
            .fontColor(RokColor.warning)
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor(RokColor.cardBg)
            .borderRadius(10)
        }

        Text(this.preview.text)
          .fontSize(14)
          .fontFamily('sans-serif')
          .fontColor(RokColor.textPrimary)
          .lineHeight(22)
          .wordBreak(WordBreak.BREAK_WORD)
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({
        left: 16,
        right: 16,
        top: 12,
        bottom: Math.max(28, this.ui.avoidBottomVp + 16)
      })
    }
    .align(Alignment.Top)
    .edgeEffect(EdgeEffect.Spring)
    .width('100%')
    .layoutWeight(1)
  }

  private nativeSubTabStyle(title: string): SubTabBarStyle {
    return SubTabBarStyle.of(title)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .labelStyle({
        selectedColor: RokColor.textPrimary,
        unselectedColor: RokColor.textSecondary,
        font: { size: 14, weight: FontWeight.Medium }
      })
      .indicator({
        color: RokColor.accent,
        height: 2.5,
        width: 24,
        borderRadius: 2,
        marginTop: 4
      });
  }

  build() {
    Column({ space: 0 }) {
      // Sheet Header Bar
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(this.preview.title.length > 0 ? this.preview.title : RBL($r('app.string.document_preview')))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 6 }) {
            Text(this.kindBadgeLabel())
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.blueAccent)
            if (this.preview.sizeBytes > 0) {
              Text('· ' + formatBytes(this.preview.sizeBytes))
                .fontSize(11)
                .fontColor(RokColor.textSecondary)
            }
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.preview.ok && this.preview.kind === 'html') {
          Row() {
            RokIcon({ name: 'refresh', iconSize: 16, color: RokColor.textPrimary })
          }
          .width(36)
          .height(36)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.6, color: RokColor.cardBorder })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.htmlLoadedSignature = '';
            this.reloadHtmlWeb(true);
          })
        }

        if (this.preview.ok && this.preview.text.length > 0) {
          Row() {
            SymbolGlyph($r('sys.symbol.plus_square_on_square'))
              .fontSize(17)
              .fontColor([RokColor.textPrimary])
          }
          .width(36)
          .height(36)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(18)
          .border({ width: 0.6, color: RokColor.cardBorder })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.copyPreviewText();
          })
        }

        Row() {
          SymbolGlyph($r('sys.symbol.share'))
            .fontSize(17)
            .fontColor([RokColor.textPrimary])
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(18)
        .border({ width: 0.6, color: RokColor.cardBorder })
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          this.onOpenSystemPreview();
        })

        Button(RBL($r('app.string.save_2')))
          .height(36)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.accentText)
          .backgroundColor(RokColor.accent)
          .borderRadius(18)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.onSaveToFiles();
          })

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(17)
            .fontColor([RokColor.textPrimary])
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(18)
        .border({ width: 0.6, color: RokColor.cardBorder })
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 10 })

      Row()
        .width('100%')
        .height(0.6)
        .backgroundColor(RokColor.divider)

      if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(32)
            .height(32)
            .color(RokColor.textSecondary)
          Text(RBL($r('app.string.loading_document_from_host')))
            .fontSize(13)
            .fontColor(RokColor.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (!this.preview.ok) {
        Column({ space: 12 }) {
          Text(this.friendlyErrorMessage())
            .fontSize(14)
            .fontColor(RokColor.textSecondary)
            .textAlign(TextAlign.Center)
            .lineHeight(21)
            .padding({ left: 26, right: 26 })

          if (this.preview.error.length > 0 && this.friendlyErrorMessage() !== this.preview.error.trim()) {
            Text(this.preview.error)
              .fontSize(11.5)
              .fontFamily('monospace')
              .fontColor(RokColor.textTertiary)
              .textAlign(TextAlign.Center)
              .padding({ left: 26, right: 26 })
          }

          Row({ space: 12 }) {
            Button(RBL($r('app.string.system_preview')))
              .height(40)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.cardBg)
              .borderRadius(20)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .onClick(() => this.onOpenSystemPreview())

            Button(RBL($r('app.string.save_to_files')))
              .height(40)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.accentText)
              .backgroundColor(RokColor.accent)
              .borderRadius(20)
              .onClick(() => this.onSaveToFiles())
          }
          .margin({ top: 4 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.preview.kind === 'html') {
        Tabs({ barPosition: BarPosition.Start, index: this.activeTabIndex }) {
          TabContent() {
            Stack({ alignContent: Alignment.Center }) {
              if (!this.htmlWebReady) {
                Column({ space: 10 }) {
                  LoadingProgress()
                    .width(28)
                    .height(28)
                    .color(RokColor.textSecondary)
                  Text(RBL($r('app.string.rendering_preview')))
                    .fontSize(13)
                    .fontColor(RokColor.textSecondary)
                }
                .width('100%')
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .backgroundColor(RokColor.previewBg)
              }

              Web({ src: SANDBOX_PREVIEW_DOC_URL, controller: this.htmlWebController })
                .javaScriptAccess(true)
                .domStorageAccess(false)
                .databaseAccess(false)
                .fileAccess(false)
                .onlineImageAccess(false)
                .zoomAccess(true)
                .backgroundColor(Color.Transparent)
                .opacity(this.htmlWebReady ? 1.0 : 0.01)
                .cacheMode(CacheMode.None)
                .onControllerAttached(() => {
                  this.webAttached = true;
                  this.htmlLoadedSignature = this.currentHtmlSignature();
                  this.armHtmlReadyFallback(650);
                })
                .onInterceptRequest((event): WebResourceResponse => {
                  const reqUrl = (event && event.request ? event.request.getRequestUrl() : '').toLowerCase();
                  if (reqUrl.startsWith(SANDBOX_PREVIEW_DOC_URL)) {
                    return createSheetHtmlResponse(buildSandboxedHtmlDocument(this.preview.text, this.isDark));
                  }
                  return createSheetEmptyResponse();
                })
                .onLoadIntercept((event): boolean => {
                  const reqUrl = (event && event.data ? event.data.getRequestUrl() : '').toLowerCase();
                  if (reqUrl === '' ||
                    reqUrl.startsWith('about:') ||
                    reqUrl.startsWith('data:') ||
                    reqUrl.startsWith('blob:') ||
                    reqUrl.startsWith(SANDBOX_PREVIEW_ORIGIN)) {
                    return false;
                  }
                  return true;
                })
                .onFirstContentfulPaint(() => {
                  this.markHtmlWebReady();
                })
                .onFirstMeaningfulPaint(() => {
                  this.markHtmlWebReady();
                })
                .onPageEnd(() => {
                  this.markHtmlWebReady();
                })
                .width('100%')
                .height('100%')
            }
            .width('100%')
            .height('100%')
          }
          .tabBar(this.nativeSubTabStyle(RBL($r('app.string.preview_3'))))

          TabContent() {
            this.buildCodeView('html')
          }
          .tabBar(this.nativeSubTabStyle(RBL($r('app.string.source'))))
        }
        .barMode(BarMode.Fixed)
        .barHeight(48)
        .scrollable(false)
        .onChange((idx: number) => {
          this.activeTabIndex = idx;
          if (idx === 0 && this.webAttached) {
            this.reloadHtmlWeb(false);
          }
        })
        .width('100%')
        .layoutWeight(1)
      } else if (this.preview.kind === 'markdown') {
        Tabs({ barPosition: BarPosition.Start, index: this.activeTabIndex }) {
          TabContent() {
            Scroll() {
              Column() {
                if (this.markdownWidthVp > 0) {
                  RokMarkdownView({
                    content: this.preview.text,
                    textColor: RokColor.textPrimary,
                    maxInnerWidthVp: this.markdownWidthVp
                  })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding({
                left: 16,
                right: 16,
                top: 14,
                bottom: Math.max(28, this.ui.avoidBottomVp + 16)
              })
            }
            .onAreaChange((_old: Area, area: Area) => {
              const inner = Math.floor(Number(area.width)) - 32;
              if (inner > 0 && Math.abs(inner - this.markdownWidthVp) >= 1) {
                this.markdownWidthVp = inner;
              }
            })
            .align(Alignment.Top)
            .edgeEffect(EdgeEffect.Spring)
            .width('100%')
            .height('100%')
          }
          .tabBar(this.nativeSubTabStyle(RBL($r('app.string.rendered'))))

          TabContent() {
            this.buildCodeView('markdown')
          }
          .tabBar(this.nativeSubTabStyle(RBL($r('app.string.raw'))))
        }
        .barMode(BarMode.Fixed)
        .barHeight(48)
        .onChange((idx: number) => {
          this.activeTabIndex = idx;
        })
        .width('100%')
        .layoutWeight(1)
      } else if (this.preview.kind === 'csv') {
        Tabs({ barPosition: BarPosition.Start, index: this.activeTabIndex }) {
          TabContent() {
            this.buildDelimitedTableView()
          }
          .tabBar(this.nativeSubTabStyle(RBL($r('app.string.table'))))

          TabContent() {
            this.buildCodeView('plain')
          }
          .tabBar(this.nativeSubTabStyle(RBL($r('app.string.raw'))))
        }
        .barMode(BarMode.Fixed)
        .barHeight(48)
        .onChange((idx: number) => {
          this.activeTabIndex = idx;
        })
        .width('100%')
        .layoutWeight(1)
      } else if (this.preview.kind === 'pdf' && this.pdfLocalPath.length > 0) {
        Column() {
          PdfView({
            controller: this.pdfController,
            pageFit: pdfService.PageFit.FIT_WIDTH,
            pageLayout: pdfService.PageLayout.LAYOUT_SINGLE,
            isContinuous: true,
            showScroll: true
          })
            .width('100%')
            .height('100%')
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.isCodeDocument()) {
        this.buildCodeView(this.preview.kind === 'json' ? 'json' : '')
      } else {
        this.buildSourceScrollView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgElevated)
  }
}
