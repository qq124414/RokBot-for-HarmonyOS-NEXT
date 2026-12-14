import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { unifiedDataChannel } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { LatexMathColorFormat, latexStringToImageWithError, TeXResultCode } from '@cangjie-tpc/formula_hybrid';
import { detectCodeLanguage } from '@rokbot/core';
import { RBL } from '../../theme/RokLocalize';
import { RokColor, RokTheme } from '../../theme/RokTheme';
import { RokStyledCodeText } from '../common/RokCodeView';
import { RokIcon } from '../common/RokIcon';
import { getRokInlineWebHost } from '../../state/RokComponentHostBridge';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import {
  CANVAS_LINK_RE,
  IncrementalMarkdownCache,
  MarkdownBlock,
  MarkdownInlineSpan,
  MarkdownListItem,
  normalizeMarkdownPreviewLine,
  parseInlineMarkdown,
  parseMarkdownBlocks,
  parseMarkdownIncremental,
  stripMarkdownToPlainText
} from './RokMarkdownParser';

export {
  IncrementalMarkdownCache,
  MarkdownBlock,
  MarkdownInlineSpan,
  MarkdownListItem,
  normalizeMarkdownPreviewLine,
  parseInlineMarkdown,
  parseMarkdownBlocks,
  parseMarkdownIncremental,
  stripMarkdownToPlainText
};

interface TableGridCell {
  key: string;
  rowIndex: number;
  colIndex: number;
  spans: Array<MarkdownInlineSpan>;
  align: string;
}

function buildMarkdownInlineStyledString(
  spans: Array<MarkdownInlineSpan>,
  fontSizeFp: number,
  colorHex: string,
  linkTintHex: string,
  codeTextHex: string,
  codeBgHex: string,
  onOpenLink: (url: string) => void
): MutableStyledString {
  const parts: Array<string> = [];
  const styles: Array<StyleOptions> = [];
  let offset = 0;

  for (let i = 0; i < spans.length; i++) {
    const sp = spans[i];
    const displayPiece = sp.code ? ('\u00A0' + sp.text + '\u00A0') : sp.text;
    const len = displayPiece.length;
    if (len === 0) {
      continue;
    }
    parts.push(displayPiece);

    if (sp.code) {
      styles.push({
        start: offset,
        length: len,
        styledKey: StyledStringKey.FONT,
        styledValue: new TextStyle({
          fontFamily: 'monospace',
          fontSize: LengthMetrics.fp(Math.max(11.5, fontSizeFp - 1.5)),
          fontWeight: sp.bold ? FontWeight.Bold : FontWeight.Medium,
          fontStyle: sp.italic ? FontStyle.Italic : FontStyle.Normal,
          fontColor: sp.url.length > 0 ? linkTintHex : codeTextHex
        })
      });
      const textBackgroundStyle: TextBackgroundStyle = {
        color: codeBgHex,
        radius: 4
      };
      styles.push({
        start: offset,
        length: len,
        styledKey: StyledStringKey.BACKGROUND_COLOR,
        styledValue: new BackgroundColorStyle(textBackgroundStyle)
      });
    } else if (sp.url.length > 0) {
      styles.push({
        start: offset,
        length: len,
        styledKey: StyledStringKey.FONT,
        styledValue: new TextStyle({
          fontSize: LengthMetrics.fp(fontSizeFp),
          fontWeight: sp.bold ? FontWeight.Bold : FontWeight.Medium,
          fontStyle: sp.italic ? FontStyle.Italic : FontStyle.Normal,
          fontColor: linkTintHex
        })
      });
      styles.push({
        start: offset,
        length: len,
        styledKey: StyledStringKey.DECORATION,
        styledValue: new DecorationStyle({
          type: sp.strike ? TextDecorationType.LineThrough : TextDecorationType.Underline,
          color: linkTintHex
        })
      });
    } else {
      styles.push({
        start: offset,
        length: len,
        styledKey: StyledStringKey.FONT,
        styledValue: new TextStyle({
          fontSize: LengthMetrics.fp(fontSizeFp),
          fontWeight: sp.bold ? FontWeight.Bold : FontWeight.Normal,
          fontStyle: sp.italic ? FontStyle.Italic : FontStyle.Normal,
          fontColor: colorHex
        })
      });
      if (sp.strike) {
        styles.push({
          start: offset,
          length: len,
          styledKey: StyledStringKey.DECORATION,
          styledValue: new DecorationStyle({
            type: TextDecorationType.LineThrough,
            color: colorHex
          })
        });
      }
    }

    if (sp.url.length > 0) {
      const targetUrl = sp.url;
      styles.push({
        start: offset,
        length: len,
        styledKey: StyledStringKey.GESTURE,
        styledValue: new GestureStyle({
          onClick: () => {
            onOpenLink(targetUrl);
          }
        })
      });
    }
    offset += len;
  }

  return new MutableStyledString(parts.join(''), styles);
}

// Pure declarative inline Markdown preview (for conversation list rows & reply quotes):
// renders bold/italic/code/strikethrough synchronously on Frame 0 without TextController.setStyledString() lifecycle lag.
@ComponentV2
export struct RokMarkdownPreviewText {
  @Param text: string = '';
  @Param fontSizeFp: number = 15;
  @Param maxLines: number = 1;
  @Param textColor: ResourceColor = RokColor.textSecondary;
  @Param boldColor: ResourceColor = RokColor.textPrimary;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  @Computed
  get resolvedSpans(): Array<MarkdownInlineSpan> {
    const cleaned = normalizeMarkdownPreviewLine(this.text);
    return cleaned.length > 0 ? parseInlineMarkdown(cleaned) : [];
  }

  @Computed
  get hasInlineStyle(): boolean {
    const spans = this.resolvedSpans;
    for (let i = 0; i < spans.length; i++) {
      const sp = spans[i];
      if (sp.bold || sp.italic || sp.code || sp.strike) {
        return true;
      }
    }
    return false;
  }

  @Computed
  get plainPreviewText(): string {
    const spans = this.resolvedSpans;
    if (spans.length === 0) {
      return '';
    }
    const parts: Array<string> = [];
    for (let i = 0; i < spans.length; i++) {
      const sp = spans[i];
      parts.push(sp.code ? ('\u00A0' + sp.text + '\u00A0') : sp.text);
    }
    return parts.join('');
  }

  build() {
    if (!this.hasInlineStyle) {
      Text(this.plainPreviewText)
        .fontSize(this.fontSizeFp)
        .fontColor(this.textColor)
        .maxLines(this.maxLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    } else {
      Text() {
        Repeat<MarkdownInlineSpan>(this.resolvedSpans)
          .each((item: RepeatItem<MarkdownInlineSpan>) => {
            if (item.item.code) {
              Span('\u00A0' + item.item.text + '\u00A0')
                .fontFamily('monospace')
                .fontSize(Math.max(11, this.fontSizeFp - 1.5))
                .fontWeight(item.item.bold ? FontWeight.Bold : FontWeight.Medium)
                .fontStyle(item.item.italic ? FontStyle.Italic : FontStyle.Normal)
                .fontColor(this.ui.effectiveDark ? '#E2E8F0' : '#334155')
                .textBackgroundStyle({
                  color: this.ui.effectiveDark ? '#26FFFFFF' : '#120F172A',
                  radius: 4
                })
            } else {
              Span(item.item.text)
                .fontSize(this.fontSizeFp)
                .fontWeight(item.item.bold ? FontWeight.Bold : FontWeight.Normal)
                .fontStyle(item.item.italic ? FontStyle.Italic : FontStyle.Normal)
                .fontColor(item.item.bold ? this.boldColor : this.textColor)
                .decoration(item.item.strike
                  ? { type: TextDecorationType.LineThrough, color: this.textColor }
                  : { type: TextDecorationType.None })
            }
          })
          .key((sp: MarkdownInlineSpan, idx: number) =>
            String(idx) + ':' + (sp.bold ? 'b' : '') + (sp.italic ? 'i' : '') + (sp.code ? 'c' : '') + (sp.strike ? 's' : '') + ':' + sp.text
          )
      }
      .fontSize(this.fontSizeFp)
      .fontColor(this.textColor)
      .maxLines(this.maxLines)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .width('100%')
    }
  }
}

function fastTextHash(raw: string): string {
  let h = 2166136261;
  const step = raw.length > 128 ? Math.floor(raw.length / 64) : 1;
  for (let i = 0; i < raw.length; i += step) {
    h ^= raw.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0).toString(36);
}

// Single-node C++ MutableStyledString inline Markdown paragraph/list/cell renderer (replaces N nested Span nodes)
@ComponentV2
struct RokStyledMarkdownText {
  @Param spans: Array<MarkdownInlineSpan> = [];
  @Param fontSizeFp: number = 16;
  @Param lineHeightFp: number = 22.8;
  @Param colorHex: string = '#141414';
  @Param linkTintHex: string = '#2563EB';
  @Param codeTextHex: string = '#0F172A';
  @Param codeBgHex: string = '#160F172A';
  @Param maxWidthVp: number = 280;
  @Param textAlignMode: TextAlign = TextAlign.Start;
  @Param allowTextSelection: boolean = true;
  @Event onOpenLink: (url: string) => void = () => {};

  private readonly textCtrl: TextController = new TextController();

  private isPlainSingleSpan(): boolean {
    if (this.spans.length === 0) {
      return true;
    }
    if (this.spans.length > 1) {
      return false;
    }
    const only = this.spans[0];
    return !only.bold && !only.italic && !only.code && !only.strike && only.url.length === 0;
  }

  private plainJoinedText(): string {
    if (this.spans.length === 0) {
      return '';
    }
    const parts: Array<string> = [];
    for (let i = 0; i < this.spans.length; i++) {
      const sp = this.spans[i];
      parts.push(sp.code ? ('\u00A0' + sp.text + '\u00A0') : sp.text);
    }
    return parts.join('');
  }

  aboutToReuse(): void {
    if (!this.isPlainSingleSpan()) {
      this.syncStyledText();
    }
  }

  @Monitor('spans', 'fontSizeFp', 'lineHeightFp', 'colorHex', 'linkTintHex', 'codeTextHex', 'codeBgHex')
  onInlinePropsChanged(): void {
    if (!this.isPlainSingleSpan()) {
      this.syncStyledText();
    }
  }

  private syncStyledText(): void {
    if (this.isPlainSingleSpan()) {
      return;
    }
    const styled = buildMarkdownInlineStyledString(
      this.spans,
      this.fontSizeFp,
      this.colorHex,
      this.linkTintHex,
      this.codeTextHex,
      this.codeBgHex,
      (url: string) => this.onOpenLink(url)
    );
    try {
      this.textCtrl.setStyledString(styled);
    } catch {}
  }

  build() {
    if (this.isPlainSingleSpan()) {
      Text(this.spans.length > 0 ? this.spans[0].text : '')
        .fontSize(this.fontSizeFp)
        .fontColor(this.colorHex)
        .lineHeight(this.lineHeightFp)
        .textAlign(this.textAlignMode)
        .wordBreak(WordBreak.BREAK_WORD)
        .constraintSize({ maxWidth: this.maxWidthVp })
        .copyOption(this.allowTextSelection ? CopyOptions.LocalDevice : CopyOptions.None)
        .enableDataDetector(true)
        .dataDetectorConfig({
          types: [
            TextDataDetectorType.URL,
            TextDataDetectorType.EMAIL,
            TextDataDetectorType.PHONE_NUMBER
          ]
        })
    } else {
      Text(this.plainJoinedText(), { controller: this.textCtrl })
        .fontSize(this.fontSizeFp)
        .fontColor(this.colorHex)
        .lineHeight(this.lineHeightFp)
        .textAlign(this.textAlignMode)
        .wordBreak(WordBreak.BREAK_WORD)
        .constraintSize({ maxWidth: this.maxWidthVp })
        .copyOption(this.allowTextSelection ? CopyOptions.LocalDevice : CopyOptions.None)
        .onAttach(() => {
          this.syncStyledText();
        })
        .onAppear(() => {
          this.syncStyledText();
        })
    }
  }
}

function hexToArgbInt(hex: string, fallback: number): number {
  const clean = (hex || '').trim().replace(/^#/, '');
  if (clean.length === 6) {
    const rgb = parseInt(clean, 16);
    if (!Number.isNaN(rgb)) {
      return ((0xFF000000 | rgb) >>> 0);
    }
  }
  if (clean.length === 8) {
    const argb = parseInt(clean, 16);
    if (!Number.isNaN(argb)) {
      return (argb >>> 0);
    }
  }
  return fallback;
}

@ComponentV2
struct RokMathFormulaBlock {
  @Param formula: string = '';
  @Param fgHex: string = '#141414';
  @Param bgHex: string = '#F8FAFC';
  @Param maxWidthVp: number = 280;
  @Param allowTextSelection: boolean = true;

  @Local formulaPixelMap: image.PixelMap | null = null;
  @Local formulaWidthVp: number = 0;
  @Local formulaHeightVp: number = 0;
  @Local renderFailed: boolean = false;
  private renderSeq: number = 0;

  aboutToAppear(): void {
    void this.renderLatex();
  }

  aboutToDisappear(): void {
    this.renderSeq += 1;
    this.releaseCurrentPixelMap();
  }

  @Monitor('formula', 'fgHex', 'bgHex')
  onFormulaPropsChanged(): void {
    void this.renderLatex();
  }

  private releaseCurrentPixelMap(): void {
    const prev = this.formulaPixelMap;
    this.formulaPixelMap = null;
    if (prev !== null) {
      try { void prev.release(); } catch {}
    }
  }

  private async renderLatex(): Promise<void> {
    const seq = ++this.renderSeq;
    const tex = this.formula.trim();
    if (tex.length === 0) {
      this.releaseCurrentPixelMap();
      return;
    }
    try {
      const uiCtx = this.getUIContext();
      const fontPx = Math.max(24, Math.round(uiCtx.fp2px(17)));
      const fgInt = hexToArgbInt(this.fgHex, 0xFF141414);
      const bgInt = hexToArgbInt(this.bgHex, 0xFFF8FAFC);
      const parsed = await latexStringToImageWithError(
        tex,
        fontPx,
        fgInt,
        bgInt,
        LatexMathColorFormat.COLOR_FORMAT_BGRA_8888
      );
      if (seq !== this.renderSeq) {
        return;
      }
      if (parsed.resultCode !== TeXResultCode.Success || parsed.imageBytes.byteLength === 0) {
        this.renderFailed = true;
        this.releaseCurrentPixelMap();
        return;
      }
      const imgSource = image.createImageSource(parsed.imageBytes);
      try {
        const pm = await imgSource.createPixelMap();
        if (seq !== this.renderSeq) {
          try { await pm.release(); } catch {}
          return;
        }
        const info = await pm.getImageInfo();
        this.releaseCurrentPixelMap();
        this.formulaPixelMap = pm;
        this.formulaWidthVp = uiCtx.px2vp(info.size.width);
        this.formulaHeightVp = uiCtx.px2vp(info.size.height);
        this.renderFailed = false;
      } finally {
        try { await imgSource.release(); } catch {}
      }
    } catch {
      if (seq === this.renderSeq) {
        this.renderFailed = true;
        this.releaseCurrentPixelMap();
      }
    }
  }

  build() {
    Scroll() {
      Column() {
        if (this.formulaPixelMap !== null && !this.renderFailed) {
          Image(this.formulaPixelMap)
            .width(this.formulaWidthVp)
            .height(this.formulaHeightVp)
            .objectFit(ImageFit.Contain)
        } else {
          Text(this.formula)
            .fontFamily('monospace')
            .fontSize(13)
            .fontColor(this.fgHex)
            .copyOption(this.allowTextSelection ? CopyOptions.LocalDevice : CopyOptions.None)
        }
      }
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Auto)
    .constraintSize({ maxWidth: this.maxWidthVp })
    .backgroundColor(this.bgHex)
    .borderRadius(10)
    .border({ width: 0.8, color: RokColor.cardBorder })
  }
}

@ComponentV2
export struct RokMarkdownView {
  @Param content: string = '';
  @Param textColor: Resource = RokColor.textPrimary;
  @Param baseFontSize: number = 16;
  @Param isUserBubble: boolean = false;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  private get isDark(): boolean { return this.ui.effectiveDark; }
  @Param maxInnerWidthVp: number = 280;
  @Param allowHtmlPreview: boolean = false;
  @Param allowTextSelection: boolean = true;
  @Event onOpenCanvas: (canvasId: string) => void = () => {};
  @Event onPreviewHtml: (title: string, html: string) => void = () => {};

  @Local copiedBlockId: string = '';
  private incrementalCache: IncrementalMarkdownCache | null = null;

  @Computed
  get parsedBlocks(): Array<MarkdownBlock> {
    const nextCache = parseMarkdownIncremental(this.content, this.incrementalCache);
    this.incrementalCache = nextCache;
    return nextCache.blocks;
  }


  private safeMaxW(): number {
    return Math.max(96, this.maxInnerWidthVp);
  }

  private textHex(): string {
    return RokTheme.hex(this.textColor, this.isDark);
  }

  private linkTint(): string {
    return this.isUserBubble ? '#93C5FD' : RokTheme.hex(RokColor.blueAccent, this.isDark);
  }

  private codeSpanTextTint(): string {
    if (this.isUserBubble) {
      return '#FFFFFF';
    }
    return RokTheme.hex(RokColor.codeSpanText, this.isDark);
  }

  private codeSpanBgTint(): string {
    if (this.isUserBubble) {
      return '#33FFFFFF';
    }
    return RokTheme.hex(RokColor.codeSpanBg, this.isDark);
  }

  private resolveTextAlign(mode: string): TextAlign {
    if (mode === 'center') {
      return TextAlign.Center;
    }
    if (mode === 'end') {
      return TextAlign.End;
    }
    return TextAlign.Start;
  }

  private resolveColumnAlign(mode: string): HorizontalAlign {
    if (mode === 'center') {
      return HorizontalAlign.Center;
    }
    if (mode === 'end') {
      return HorizontalAlign.End;
    }
    return HorizontalAlign.Start;
  }

  private flattenTableCells(block: MarkdownBlock): Array<TableGridCell> {
    const colCount = this.tableColumnCount(block);
    const out: Array<TableGridCell> = [];
    for (let r = 0; r < block.cellSpans.length; r++) {
      const row = block.cellSpans[r];
      for (let c = 0; c < colCount; c++) {
        const cellInline = c < row.length ? row[c] : [];
        const align = c < block.colAligns.length ? block.colAligns[c] : 'start';
        out.push({
          key: block.id + '_' + String(r) + '_' + String(c) + '_' + fastTextHash(block.text) + '_' + (this.isDark ? 'd' : 'l'),
          rowIndex: r,
          colIndex: c,
          spans: cellInline,
          align: align
        });
      }
    }
    return out;
  }

  private tableColumnCount(block: MarkdownBlock): number {
    let cols = block.colAligns.length;
    for (let r = 0; r < block.cellSpans.length; r++) {
      if (block.cellSpans[r].length > cols) {
        cols = block.cellSpans[r].length;
      }
    }
    return Math.max(1, cols);
  }

  /** Column shares by the longest cell text of each column (wide characters count double), within 4..30. */
  private tableColumnWeights(block: MarkdownBlock): Array<number> {
    const cols = this.tableColumnCount(block);
    const weights: Array<number> = [];
    for (let c = 0; c < cols; c++) {
      let widest = 0;
      for (let r = 0; r < block.cellSpans.length; r++) {
        const cell = c < block.cellSpans[r].length ? block.cellSpans[r][c] : [];
        let units = 0;
        for (let i = 0; i < cell.length; i++) {
          const text = cell[i].text;
          for (let k = 0; k < text.length; k++) {
            units += text.charCodeAt(k) >= 0x1100 ? 2 : 1;
          }
        }
        widest = Math.max(widest, units);
      }
      weights.push(Math.min(30, Math.max(4, widest)));
    }
    return weights;
  }

  private tableWidthVp(block: MarkdownBlock): number {
    return Math.max(this.safeMaxW(), this.tableColumnCount(block) * 96);
  }

  private tableColumnsTemplate(block: MarkdownBlock): string {
    return this.tableColumnWeights(block).map((w: number): string => String(w) + 'fr').join(' ');
  }

  private tableCellTextWidthVp(block: MarkdownBlock, col: number): number {
    const weights = this.tableColumnWeights(block);
    let total = 0;
    for (let i = 0; i < weights.length; i++) {
      total += weights[i];
    }
    const share = col < weights.length && total > 0 ? weights[col] / total : 1;
    return Math.max(24, Math.floor(this.tableWidthVp(block) * share) - 20);
  }

  private openExternalOrCanvasUrl(rawUrl: string): void {
    const trimmed = rawUrl.trim();
    if (trimmed.length === 0) {
      return;
    }
    const canvasMatch = CANVAS_LINK_RE.exec(trimmed);
    if (canvasMatch && canvasMatch.length > 1) {
      this.onOpenCanvas(canvasMatch[1].toLowerCase());
      return;
    }
    if (getRokInlineWebHost().tryOpenSettingsLink(trimmed)) {
      return;
    }
    if (/^https?:\/\//i.test(trimmed)) {
      try {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        void ctx.openLink(trimmed, { appLinkingOnly: false });
      } catch {
        // Ignore if browser unavailable
      }
    }
  }

  private copyTextToPasteboard(blockId: string, rawText: string): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, rawText);
      const board = pasteboard.getSystemPasteboard();
      void board.setData(data);
      this.copiedBlockId = blockId;
      setTimeout(() => {
        if (this.copiedBlockId === blockId) {
          this.copiedBlockId = '';
        }
      }, 1500);
    } catch {
      // Ignore pasteboard error
    }
  }

  private headingFontSize(level: number): number {
    if (level === 1) {
      return this.baseFontSize + 3.5;
    }
    if (level === 2) {
      return this.baseFontSize + 2.0;
    }
    if (level === 3) {
      return this.baseFontSize + 0.8;
    }
    return this.baseFontSize;
  }

  private codeBlockHeaderLabel(rawLang: string): string {
    const trimmed = (rawLang || '').trim();
    if (trimmed.length === 0 || trimmed.toLowerCase() === 'code') {
      return 'Code';
    }
    const info = detectCodeLanguage(trimmed);
    return info.id !== 'plain' ? info.label : trimmed;
  }

  private isHtmlCodeBlock(block: MarkdownBlock): boolean {
    const lang = (block.lang || '').trim().toLowerCase();
    if (lang === 'html' || lang === 'htm' || lang === 'xhtml') {
      return block.text.trim().length > 0;
    }
    const probe = block.text.trimStart().toLowerCase();
    return probe.startsWith('<!doctype html') || probe.startsWith('<html');
  }

  build() {
    Column({ space: 8 }) {
      Repeat<MarkdownBlock>(this.parsedBlocks)
        .each((blockItem: RepeatItem<MarkdownBlock>) => {
        if (blockItem.item.kind === 'heading') {
          RokStyledMarkdownText({
            spans: blockItem.item.spans,
            fontSizeFp: this.headingFontSize(blockItem.item.level),
            lineHeightFp: this.headingFontSize(blockItem.item.level) + 6,
            colorHex: this.textHex(),
            linkTintHex: this.linkTint(),
            codeTextHex: this.codeSpanTextTint(),
            codeBgHex: this.codeSpanBgTint(),
            maxWidthVp: this.safeMaxW(),
            allowTextSelection: this.allowTextSelection,
            onOpenLink: (url: string) => this.openExternalOrCanvasUrl(url)
          })
        } else if (blockItem.item.kind === 'math') {
          RokMathFormulaBlock({
            formula: blockItem.item.text,
            fgHex: this.textHex(),
            bgHex: this.isUserBubble ? '#24FFFFFF' : RokTheme.hex(RokColor.codeBg, this.isDark),
            maxWidthVp: this.safeMaxW(),
            allowTextSelection: this.allowTextSelection
          })
        } else if (blockItem.item.kind === 'divider') {
          Divider()
            .color(this.isUserBubble ? '#38FFFFFF' : RokColor.divider)
            .strokeWidth(1)
            .width(this.safeMaxW())
        } else if (blockItem.item.kind === 'code') {
          Column() {
            Row({ space: 6 }) {
              Text(this.codeBlockHeaderLabel(blockItem.item.lang))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.textSecondary)
                .layoutWeight(1)

              if (this.allowHtmlPreview && this.isHtmlCodeBlock(blockItem.item)) {
                Row({ space: 4 }) {
                  RokIcon({
                    name: 'eye',
                    iconSize: 13.5,
                    color: RokColor.blueAccent
                  })
                  Text(RBL($r('app.string.preview_2')))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(RokColor.blueAccent)
                }
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .backgroundColor(RokColor.blueTint)
                .borderRadius(8)
                .onClick(() => this.onPreviewHtml('preview.html', blockItem.item.text))
              }

              Row({ space: 4 }) {
                SymbolGlyph(this.copiedBlockId === blockItem.item.id ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus_square_on_square'))
                  .fontSize(13.5)
                  .fontColor([this.copiedBlockId === blockItem.item.id ? RokColor.success : RokColor.textSecondary])
                  .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.copiedBlockId === blockItem.item.id ? 1 : 0)
                Text(this.copiedBlockId === blockItem.item.id ? RBL($r('app.string.copied')) : RBL($r('app.string.copy')))
                  .fontSize(12)
                  .fontColor(this.copiedBlockId === blockItem.item.id ? RokColor.success : RokColor.textSecondary)
              }
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(8)
              .onClick(() => this.copyTextToPasteboard(blockItem.item.id, blockItem.item.text))
            }
            .width('100%')
            .padding({ left: 12, right: 8, top: 6, bottom: 6 })
            .backgroundColor(RokColor.codeHeaderBg)

            Scroll() {
              Column() {
                RokStyledCodeText({
                  code: blockItem.item.text,
                  langHint: blockItem.item.lang,
                  fontSizeFp: 12.5,
                  lineHeightFp: 19.5,
                  maxLinesLimit: 400,
                  allowTextSelection: this.allowTextSelection
                })
              }
              .alignItems(HorizontalAlign.Start)
              .padding(12)
            }
            .align(Alignment.TopStart)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Auto)
            .width('100%')
          }
          .width(this.safeMaxW())
          .backgroundColor(RokColor.codeBg)
          .borderRadius(12)
          .clip(true)
          .border({ width: 1, color: RokColor.cardBorder })
          .draggable(this.allowTextSelection)
          .onDragStart((event: DragEvent): DragItemInfo => {
            const record = new unifiedDataChannel.PlainText();
            record.textContent = blockItem.item.text;
            record.abstract = blockItem.item.lang;
            const unified = new unifiedDataChannel.UnifiedData(record);
            event.setData(unified);
            const dragInfo: DragItemInfo = { extraInfo: blockItem.item.lang };
            return dragInfo;
          })
        } else if (blockItem.item.kind === 'quote') {
          Column() {
            RokStyledMarkdownText({
              spans: blockItem.item.spans,
              fontSizeFp: Math.max(13, this.baseFontSize - 1),
              lineHeightFp: Math.max(19, this.baseFontSize + 5),
              colorHex: this.isUserBubble ? '#E5E7EB' : RokTheme.hex(RokColor.textSecondary, this.isDark),
              linkTintHex: this.linkTint(),
              codeTextHex: this.codeSpanTextTint(),
              codeBgHex: this.codeSpanBgTint(),
              maxWidthVp: Math.max(88, this.safeMaxW() - 14),
              allowTextSelection: this.allowTextSelection,
              onOpenLink: (url: string) => this.openExternalOrCanvasUrl(url)
            })
          }
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 10, top: 2, bottom: 2 })
          .border({ width: { left: 3 }, color: this.isUserBubble ? '#80FFFFFF' : RokColor.textTertiary })
        } else if (blockItem.item.kind === 'list') {
          Column({ space: 5 }) {
            Repeat<MarkdownListItem>(blockItem.item.listItems)
              .each((li: RepeatItem<MarkdownListItem>) => {
              Row({ space: 7 }) {
                if (li.item.taskState === 1) {
                  SymbolGlyph($r('sys.symbol.checkmark_square_fill'))
                    .fontSize(15)
                    .fontColor([RokColor.success])
                    .margin({ top: 3.5 })
                    .flexShrink(0)
                } else if (li.item.taskState === 0) {
                  SymbolGlyph($r('sys.symbol.square'))
                    .fontSize(15)
                    .fontColor([this.isUserBubble ? '#CCFFFFFF' : RokColor.textTertiary])
                    .margin({ top: 3.5 })
                    .flexShrink(0)
                } else if (li.item.orderedNumber.length > 0) {
                  Text(li.item.orderedNumber)
                    .fontSize(Math.max(13, this.baseFontSize - 0.5))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.textColor)
                    .lineHeight(this.baseFontSize + 6.5)
                    .flexShrink(0)
                } else {
                  Row()
                    .width(5.5)
                    .height(5.5)
                    .borderRadius(3)
                    .backgroundColor(li.item.indentLevel > 0 ? Color.Transparent : this.textColor)
                    .border(li.item.indentLevel > 0 ? { width: 1.2, color: this.textColor } : { width: 0 })
                    .margin({ top: 8.5 })
                    .flexShrink(0)
                }

                RokStyledMarkdownText({
                  spans: li.item.spans,
                  fontSizeFp: Math.max(13, this.baseFontSize - 0.5),
                  lineHeightFp: this.baseFontSize + 6.5,
                  colorHex: this.textHex(),
                  linkTintHex: this.linkTint(),
                  codeTextHex: this.codeSpanTextTint(),
                  codeBgHex: this.codeSpanBgTint(),
                  maxWidthVp: Math.max(76, this.safeMaxW() - 22 - li.item.indentLevel * 14),
                  allowTextSelection: this.allowTextSelection,
                  onOpenLink: (url: string) => this.openExternalOrCanvasUrl(url)
                })
              }
              .alignItems(VerticalAlign.Top)
              .padding({ left: li.item.indentLevel * 14 })
            })
              .key((item: MarkdownListItem, idx: number) =>
                blockItem.item.id + '_' + String(idx) + '_' + String(item.taskState) + '_' +
                String(item.text.length) + '_' + fastTextHash(item.text)
              )
          }
          .alignItems(HorizontalAlign.Start)
        } else if (blockItem.item.kind === 'table') {
          Scroll() {
            Grid() {
              Repeat<TableGridCell>(this.flattenTableCells(blockItem.item))
                .each((cellItem: RepeatItem<TableGridCell>) => {
                GridItem() {
                  Column() {
                    RokStyledMarkdownText({
                      spans: cellItem.item.spans,
                      fontSizeFp: 13,
                      lineHeightFp: 18.5,
                      colorHex: RokTheme.hex(RokColor.textPrimary, this.isDark),
                      linkTintHex: this.linkTint(),
                      codeTextHex: this.codeSpanTextTint(),
                      codeBgHex: this.codeSpanBgTint(),
                      maxWidthVp: this.tableCellTextWidthVp(blockItem.item, cellItem.item.colIndex),
                      textAlignMode: this.resolveTextAlign(cellItem.item.align),
                      allowTextSelection: this.allowTextSelection,
                      onOpenLink: (url: string) => this.openExternalOrCanvasUrl(url)
                    })
                  }
                  .width('100%')
                  .alignItems(this.resolveColumnAlign(cellItem.item.align))
                  .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                }
                // On the GridItem, which the Grid stretches to the row height, so fills and rules span the row.
                .backgroundColor(cellItem.item.rowIndex === 0 ? RokColor.codeHeaderBg : RokColor.cardBg)
                .border({ width: { bottom: 1 }, color: RokColor.cardBorder })
              })
                .key((cell: TableGridCell) => cell.key)
            }
            .columnsTemplate(this.tableColumnsTemplate(blockItem.item))
            // Every cell of a row takes the row's tallest height, so the row rules line up.
            .alignItems(GridItemAlignment.STRETCH)
            .width(this.tableWidthVp(blockItem.item))
            .borderRadius(10)
            .clip(true)
            .border({ width: 1, color: RokColor.cardBorder })
          }
          .scrollable(ScrollDirection.Horizontal)
          .constraintSize({ maxWidth: this.safeMaxW() })
        } else {
          Column({ space: 6 }) {
            RokStyledMarkdownText({
              spans: blockItem.item.spans,
              fontSizeFp: this.baseFontSize,
              lineHeightFp: this.baseFontSize + 6.8,
              colorHex: this.textHex(),
              linkTintHex: this.linkTint(),
              codeTextHex: this.codeSpanTextTint(),
              codeBgHex: this.codeSpanBgTint(),
              maxWidthVp: this.safeMaxW(),
              allowTextSelection: this.allowTextSelection,
              onOpenLink: (url: string) => this.openExternalOrCanvasUrl(url)
            })

            if (blockItem.item.canvasId.length > 0) {
              Row({ space: 8 }) {
                RokIcon({ name: 'layers', iconSize: 16, color: RokColor.textPrimary })
                Text(RBL($r('app.string.open_in_native_canvas_stage')))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textPrimary)
                  .layoutWeight(1)
                RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textSecondary })
              }
              .width(this.safeMaxW())
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .backgroundColor(RokColor.cardBg)
              .borderRadius(12)
              .border({ width: 0.8, color: RokColor.cardBorder })
              .onClick(() => this.onOpenCanvas(blockItem.item.canvasId))
            }
          }
          .alignItems(HorizontalAlign.Start)
        }
      })
        .key((block: MarkdownBlock) =>
          block.id + '_' + block.kind + '_' + String(block.text.length) + '_' + fastTextHash(block.text)
        )
    }
    .alignItems(HorizontalAlign.Start)
  }
}
