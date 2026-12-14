import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { codeStringToColorString, PrismBlock, PrismNode, PrismRes } from '@cangjie-tpc/prism_hybrid';
import {
  CodeHighlightLine,
  CodeToken,
  codeTokenColor,
  detectCodeLanguage,
  RokTaskPool,
  tokenizeCodeLines
} from '@rokbot/core';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from './RokIcon';
import { RokUiStateV2 } from '../../state/RokUiStateV2';

function codeTextStyle(kind: string, isDark: boolean, fontSizeFp: number): TextStyle {
  return new TextStyle({
    fontColor: codeTokenColor(kind, isDark),
    fontFamily: 'monospace',
    fontSize: LengthMetrics.fp(fontSizeFp),
    fontWeight: kind === 'keyword' ? FontWeight.Medium : FontWeight.Normal,
    fontStyle: kind === 'comment' ? FontStyle.Italic : FontStyle.Normal
  });
}

function firstLines(code: string, maxLines: number): string {
  let at = -1;
  for (let i = 0; i < maxLines; i++) {
    at = code.indexOf('\n', at + 1);
    if (at < 0) {
      return code;
    }
  }
  return code.slice(0, at);
}

function mapPrismLang(langId: string): string {
  if (langId === 'arkts') {
    return 'typescript';
  }
  if (langId === 'dockerfile') {
    return 'docker';
  }
  return langId;
}

function mapPrismNodeKind(rawType: string): string {
  const t = (rawType || '').toLowerCase();
  if (t === 'comment' || t === 'prolog' || t === 'doctype' || t === 'cdata') {
    return 'comment';
  }
  if (t === 'keyword' || t === 'boolean' || t === 'important' || t === 'atrule') {
    return 'keyword';
  }
  if (t === 'string' || t === 'char' || t === 'attr-value' || t === 'regex') {
    return 'string';
  }
  if (t === 'number' || t === 'hexcode') {
    return 'number';
  }
  if (t === 'class-name' || t === 'builtin' || t === 'constant' || t === 'class') {
    return 'type';
  }
  if (t === 'function' || t === 'generic-method' || t === 'command') {
    return 'function';
  }
  if (t === 'annotation') {
    return 'decorator';
  }
  if (t === 'tag' || t === 'selector') {
    return 'tag';
  }
  if (t === 'attr-name' || t === 'attribute') {
    return 'attr';
  }
  if (t === 'property' || t === 'variable' || t === 'id') {
    return 'property';
  }
  if (t === 'inserted') {
    return 'diffAdd';
  }
  if (t === 'deleted') {
    return 'diffDel';
  }
  return 'plain';
}

async function tokenizeWithPrismOrFallback(
  code: string,
  langId: string,
  maxLines: number,
  isDark: boolean
): Promise<Array<CodeHighlightLine>> {
  if (langId !== 'plain' && langId !== 'markdown' && code.length > 0 && code.length <= 160000) {
    try {
      const sliced = firstLines(code, maxLines);
      const prismRes: PrismRes = await codeStringToColorString(sliced, mapPrismLang(langId), isDark);
      const blocks = prismRes.getListColor();
      if (blocks && blocks.length > 0) {
        const lineTokens: Array<Array<CodeToken>> = [[]];
        const appendPiece = (kind: string, text: string): void => {
          if (text.length === 0) {
            return;
          }
          const parts = text.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
          for (let p = 0; p < parts.length; p++) {
            if (p > 0) {
              if (lineTokens.length >= maxLines) {
                return;
              }
              lineTokens.push([]);
            }
            if (parts[p].length > 0) {
              lineTokens[lineTokens.length - 1].push({ kind: kind, text: parts[p] });
            }
          }
        };
        for (let b = 0; b < blocks.length && lineTokens.length <= maxLines; b++) {
          const blk: PrismBlock = blocks[b];
          const nodes = blk.getList();
          if (nodes && nodes.length > 0) {
            for (let n = 0; n < nodes.length; n++) {
              const nd: PrismNode = nodes[n];
              appendPiece(mapPrismNodeKind(nd.getType()), nd.getText());
            }
          } else {
            appendPiece('plain', blk.getText());
          }
          if (b < blocks.length - 1 && lineTokens.length < maxLines) {
            lineTokens.push([]);
          }
        }
        const out: Array<CodeHighlightLine> = [];
        for (let idx = 0; idx < lineTokens.length && idx < maxLines; idx++) {
          const toks = lineTokens[idx];
          out.push({
            lineNumber: idx + 1,
            tokens: toks.length > 0 ? toks : [{ kind: 'plain', text: ' ' }]
          });
        }
        if (out.length > 0) {
          return out;
        }
      }
    } catch {
      // Fallback to pure ArkTS TaskPool tokenizer when native Cangjie library is unavailable
    }
  }
  return await RokTaskPool.tokenizeCodeAsync(code, langId, maxLines);
}

/** The code in one style, shown at once while the highlighted version is tokenized off the UI thread. */
export function buildPlainCodeStyledString(code: string, isDark: boolean, fontSizeFp: number = 12.5): MutableStyledString {
  const style: StyleOptions = {
    start: 0,
    length: code.length,
    styledKey: StyledStringKey.FONT,
    styledValue: codeTextStyle('plain', isDark, fontSizeFp)
  };
  return new MutableStyledString(code, code.length > 0 ? [style] : []);
}

export function buildCodeStyledString(
  lines: Array<CodeHighlightLine>,
  isDark: boolean,
  fontSizeFp: number = 12.5
): MutableStyledString {
  const parts: Array<string> = [];
  const styles: Array<StyleOptions> = [];
  // One style object per token kind, and one span per run of same-kind tokens: a long file otherwise
  // builds thousands of spans on the UI thread.
  const styleByKind: Map<string, TextStyle> = new Map<string, TextStyle>();
  let offset = 0;
  let runKind = '';
  let runStart = 0;
  const closeRun = (): void => {
    if (runKind.length > 0 && offset > runStart) {
      let style = styleByKind.get(runKind);
      if (style === undefined) {
        style = codeTextStyle(runKind, isDark, fontSizeFp);
        styleByKind.set(runKind, style);
      }
      const opt: StyleOptions = { start: runStart, length: offset - runStart, styledKey: StyledStringKey.FONT, styledValue: style };
      styles.push(opt);
    }
  };
  for (let i = 0; i < lines.length; i++) {
    const tokens = lines[i].tokens;
    for (let t = 0; t < tokens.length; t++) {
      const tok = tokens[t];
      if (tok.text.length === 0) {
        continue;
      }
      if (tok.kind !== runKind) {
        closeRun();
        runKind = tok.kind;
        runStart = offset;
      }
      parts.push(tok.text);
      offset += tok.text.length;
    }
    if (i < lines.length - 1) {
      parts.push('\n');
      offset += 1;
    }
  }
  closeRun();
  return new MutableStyledString(parts.join(''), styles);
}

// Single-node C++ StyledString renderer for entire syntax-highlighted code blocks (1 Text node vs hundreds of Span nodes)
@ComponentV2
export struct RokStyledCodeText {
  @Param code: string = '';
  @Param langHint: string = '';
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  private get isDark(): boolean { return this.ui.effectiveDark; }
  @Param fontSizeFp: number = 12.5;
  @Param lineHeightFp: number = 19.5;
  @Param maxLinesLimit: number = 400;
  @Param allowTextSelection: boolean = true;

  private readonly textCtrl: TextController = new TextController();
  private mounted: boolean = false;
  private renderEpoch: number = 0;
  private highlightedSource: string = '';

  aboutToAppear(): void {
    this.mounted = true;
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.renderEpoch += 1;
  }

  @Monitor('code', 'langHint', 'ui.effectiveDark', 'fontSizeFp')
  onContentChanged(): void {
    if (this.mounted) {
      void this.applyStyledString();
    }
  }

  private async applyStyledString(): Promise<void> {
    const epoch = ++this.renderEpoch;
    const code = this.code;
    const source = this.langHint + ':' + code;
    // A new text shows uncolored right away; a theme or size change keeps the old colors until the new ones are ready.
    if (source !== this.highlightedSource) {
      try {
        this.textCtrl.setStyledString(buildPlainCodeStyledString(firstLines(code, this.maxLinesLimit), this.isDark, this.fontSizeFp));
      } catch {}
    }
    const info = detectCodeLanguage(this.langHint);
    const parsedLines = await tokenizeWithPrismOrFallback(code, info.id, this.maxLinesLimit, this.isDark);
    if (!this.mounted || epoch !== this.renderEpoch) {
      return;
    }
    const styled = buildCodeStyledString(parsedLines, this.isDark, this.fontSizeFp);
    try {
      this.textCtrl.setStyledString(styled);
      this.highlightedSource = source;
    } catch {}
  }

  private syncPlainCodeImmediate(): void {
    const source = this.langHint + ':' + this.code;
    if (source !== this.highlightedSource) {
      try {
        this.textCtrl.setStyledString(buildPlainCodeStyledString(firstLines(this.code, this.maxLinesLimit), this.isDark, this.fontSizeFp));
      } catch {}
    }
  }

  build() {
    Text(firstLines(this.code, this.maxLinesLimit), { controller: this.textCtrl })
      .fontFamily('monospace')
      .fontSize(this.fontSizeFp)
      .lineHeight(this.lineHeightFp)
      .wordBreak(WordBreak.NORMAL)
      .copyOption(this.allowTextSelection ? CopyOptions.LocalDevice : CopyOptions.None)
      .onAttach(() => {
        this.syncPlainCodeImmediate();
      })
      .onAppear(() => {
        void this.applyStyledString();
      })
  }
}

// Code lines are a fixed 20vp tall in both modes, so the gutter and the lines stay aligned.
const CODE_LINE_HEIGHT_VP: number = 20;
const CODE_FONT_SIZE_FP: number = 12.5;
const CODE_MAX_LINES: number = 3000;

/** The lines of `code` in one plain token each: shown at once while the highlighted lines are tokenized. */
function plainCodeLines(code: string, maxLines: number): Array<CodeHighlightLine> {
  const raw = code.split('\n');
  const count = Math.min(raw.length, maxLines);
  const out: Array<CodeHighlightLine> = [];
  for (let i = 0; i < count; i++) {
    const token: CodeToken = { text: raw[i], kind: 'plain' };
    const line: CodeHighlightLine = { lineNumber: i + 1, tokens: raw[i].length > 0 ? [token] : [] };
    out.push(line);
  }
  return out;
}

/** The line that renders widest in a monospace font (CJK and other wide characters count double). */
function widestLine(code: string, maxLines: number): string {
  const raw = code.split('\n');
  let best = '';
  let bestUnits = -1;
  for (let i = 0; i < raw.length && i < maxLines; i++) {
    const line = raw[i];
    if (line.length * 2 <= bestUnits) {
      continue;
    }
    let units = 0;
    for (let c = 0; c < line.length; c++) {
      const code = line.charCodeAt(c);
      units += code === 9 ? 4 : (code >= 0x1100 ? 2 : 1);
    }
    if (units > bestUnits) {
      bestUnits = units;
      best = line;
    }
  }
  return best;
}

@ComponentV2
struct RokStyledCodeLine {
  @Param tokens: Array<CodeToken> = [];
  @Param wrap: boolean = true;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  private get isDark(): boolean { return this.ui.effectiveDark; }

  private readonly lineCtrl: TextController = new TextController();

  @Monitor('tokens', 'ui.effectiveDark')
  onLineChanged(): void {
    this.syncLine();
  }

  private syncLine(): void {
    const singleLine: CodeHighlightLine = { lineNumber: 1, tokens: this.tokens };
    const styled = buildCodeStyledString([singleLine], this.isDark, CODE_FONT_SIZE_FP);
    try {
      this.lineCtrl.setStyledString(styled);
    } catch {}
  }

  private plainLineText(): string {
    if (this.tokens.length === 0) {
      return '';
    }
    const parts: Array<string> = [];
    for (let i = 0; i < this.tokens.length; i++) {
      parts.push(this.tokens[i].text);
    }
    return parts.join('');
  }

  build() {
    Text(this.plainLineText(), { controller: this.lineCtrl })
      .fontFamily('monospace')
      .fontSize(CODE_FONT_SIZE_FP)
      .lineHeight(CODE_LINE_HEIGHT_VP)
      .wordBreak(this.wrap ? WordBreak.BREAK_WORD : WordBreak.NORMAL)
      .maxLines(this.wrap ? Infinity : 1)
      .textOverflow({ overflow: TextOverflow.Clip })
      .copyOption(CopyOptions.LocalDevice)
      .onAttach(() => {
        this.syncLine();
      })
      .onAppear(() => {
        this.syncLine();
      })
  }
}

/**
 * Line-numbered source view. Both modes are a virtualized List of lines, so only the visible lines are
 * laid out: plain lines show at once and are swapped for highlighted ones when the TaskPool tokenizer
 * finishes, without blocking scrolling. In scroll mode the list sits in a horizontal Scroll as wide as
 * the widest line, and the line-number gutter follows its vertical offset.
 */
@ComponentV2
export struct RokCodeView {
  @Param code: string = '';
  @Param langHint: string = '';
  @Param showLineNumbers: boolean = true;
  @Param showToolbar: boolean = true;
  @Param defaultWrap: boolean = false;
  @Param truncatedNotice: boolean = false;
  @Param bottomPaddingVp: number = 28;

  @Local wrapLines: boolean = false;
  @Local copied: boolean = false;
  @Local highlightedLines: Array<CodeHighlightLine> = [];
  @Local highlightedKey: string = '';
  @Local contentWidthVp: number = 0;
  @Local listOffsetY: number = 0;
  private tokenizeEpoch: number = 0;
  private measuredKey: string = '';
  private readonly listScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.wrapLines = this.defaultWrap;
    this.scheduleTokenize();
  }

  aboutToDisappear(): void {
    this.tokenizeEpoch += 1;
  }

  @Monitor('code', 'langHint')
  onCodeSourceChanged(): void {
    this.listOffsetY = 0;
    this.scheduleTokenize();
  }

  private sourceKey(): string {
    return detectCodeLanguage(this.langHint).id + ':' + this.code;
  }

  private scheduleTokenize(): void {
    const key = this.sourceKey();
    if (this.highlightedKey === key) {
      return;
    }
    const langId = detectCodeLanguage(this.langHint).id;
    const isDark = RokUiStateV2.connect().effectiveDark;
    const epoch = ++this.tokenizeEpoch;
    void tokenizeWithPrismOrFallback(this.code, langId, CODE_MAX_LINES, isDark).then((res: Array<CodeHighlightLine>) => {
      if (epoch === this.tokenizeEpoch) {
        this.highlightedLines = res;
        this.highlightedKey = key;
      }
    });
  }

  @Computed
  get plainLines(): Array<CodeHighlightLine> {
    return plainCodeLines(this.code, CODE_MAX_LINES);
  }

  @Computed
  get lines(): Array<CodeHighlightLine> {
    if (this.code.length === 0) {
      return [];
    }
    return this.highlightedKey === this.sourceKey() ? this.highlightedLines : this.plainLines;
  }

  @Computed
  get langLabel(): string {
    return detectCodeLanguage(this.langHint).label;
  }

  @Computed
  get lineNumbersColumnText(): string {
    const nums: Array<string> = [];
    for (let i = 1; i <= this.plainLines.length; i++) {
      nums.push(String(i));
    }
    return nums.join('\n');
  }

  private gutterWidthVp(): number {
    const digits = String(Math.max(1, this.plainLines.length)).length;
    return Math.max(36, digits * 8 + 18);
  }

  /** Width of the widest line, measured once per text, for the horizontally scrolling list. */
  private ensureContentWidth(): void {
    if (this.measuredKey === this.code) {
      return;
    }
    this.measuredKey = this.code;
    let widthVp = 0;
    try {
      const ctx = this.getUIContext();
      const px = ctx.getMeasureUtils().measureText({
        textContent: widestLine(this.code, CODE_MAX_LINES),
        fontFamily: 'monospace',
        fontSize: CODE_FONT_SIZE_FP + 'fp',
        fontWeight: FontWeight.Medium
      });
      widthVp = ctx.px2vp(px);
    } catch {
      widthVp = widestLine(this.code, CODE_MAX_LINES).length * 8;
    }
    this.contentWidthVp = Math.ceil(widthVp * 1.03) + 32;
  }

  private copyCode(): void {
    if (this.code.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.code);
      void pasteboard.getSystemPasteboard().setData(data);
      this.copied = true;
      setTimeout(() => {
        this.copied = false;
      }, 1500);
    } catch {}
  }

  @Builder
  private buildLineList(wrap: boolean) {
    List({ space: 0, scroller: this.listScroller }) {
      Repeat<CodeHighlightLine>(this.lines)
        .each((ri: RepeatItem<CodeHighlightLine>) => {
          ListItem() {
            Row({ space: 0 }) {
              if (wrap && this.showLineNumbers) {
                Text(String(ri.item.lineNumber))
                  .fontFamily('monospace')
                  .fontSize(11.5)
                  .fontColor(RokColor.textTertiary)
                  .lineHeight(CODE_LINE_HEIGHT_VP)
                  .textAlign(TextAlign.End)
                  .width(this.gutterWidthVp())
                  .padding({ right: 10, left: 6 })
                  .flexShrink(0)
              }
              Column() {
                RokStyledCodeLine({ tokens: ri.item.tokens, wrap: wrap })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .padding(wrap
                ? { left: this.showLineNumbers ? 10 : 12, right: 14 }
                : { left: 12, right: 20 })
              .border(wrap && this.showLineNumbers
                ? { width: { left: 0.6 }, color: RokColor.cardBorder }
                : { width: 0 })
            }
            .width('100%')
            .constraintSize({ minHeight: CODE_LINE_HEIGHT_VP })
            .height(wrap ? undefined : CODE_LINE_HEIGHT_VP)
            .alignItems(VerticalAlign.Top)
          }
        })
        .key((line: CodeHighlightLine) => {
          const firstTok = line.tokens.length > 0 ? line.tokens[0].text.slice(0, 16) : '';
          return 'l_' + String(line.lineNumber) + '_' + String(line.tokens.length) + '_' + firstTok;
        })
        .virtualScroll({
          totalCount: this.lines.length,
          reusable: true,
          memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
        })
    }
    .cachedCount(12)
    .padding({ top: 10, bottom: this.bottomPaddingVp })
    .edgeEffect(EdgeEffect.Spring)
    .scrollBar(wrap ? BarState.Auto : BarState.Off)
    .onDidScroll(() => {
      if (!wrap) {
        this.listOffsetY = this.listScroller.currentOffset().yOffset;
      }
    })
  }

  build() {
    Column({ space: 0 }) {
      if (this.showToolbar) {
        Row({ space: 8 }) {
          Text(this.langLabel)
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.blueAccent)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(RokColor.blueTint)
            .borderRadius(8)

          Text(String(this.plainLines.length) + ' ' + RBL($r('app.string.lines')))
            .fontSize(11.5)
            .fontColor(RokColor.textSecondary)

          Blank()

          Row({ space: 4 }) {
            RokIcon({
              name: 'wrap',
              iconSize: 13,
              color: this.wrapLines ? RokColor.blueAccent : RokColor.textSecondary
            })
            Text(this.wrapLines ? RBL($r('app.string.wrap')) : RBL($r('app.string.scroll')))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.wrapLines ? RokColor.blueAccent : RokColor.textSecondary)
          }
          .height(26)
          .padding({ left: 8, right: 9 })
          .alignItems(VerticalAlign.Center)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(13)
          .border({
            width: 0.6,
            color: this.wrapLines ? RokColor.blueAccent : RokColor.cardBorder
          })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.listOffsetY = 0;
            this.wrapLines = !this.wrapLines;
          })

          Row({ space: 4 }) {
            RokIcon({
              name: this.copied ? 'check' : 'copy',
              iconSize: 13,
              color: this.copied ? RokColor.success : RokColor.textSecondary
            })
            Text(this.copied ? RBL($r('app.string.copied')) : RBL($r('app.string.copy')))
              .fontSize(11.5)
              .fontColor(this.copied ? RokColor.success : RokColor.textSecondary)
          }
          .height(26)
          .padding({ left: 8, right: 9 })
          .alignItems(VerticalAlign.Center)
          .backgroundColor(RokColor.cardBg)
          .borderRadius(13)
          .border({ width: 0.6, color: RokColor.cardBorder })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            this.copyCode();
          })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        .backgroundColor(RokColor.codeHeaderBg)
        .border({ width: { bottom: 0.6 }, color: RokColor.cardBorder })
      }

      if (this.truncatedNotice) {
        Text(RBL($r('app.string.showing_partial_preview_for_large_file_tap_s')))
          .fontSize(12)
          .fontColor(RokColor.warning)
          .width('100%')
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .backgroundColor(RokColor.warningSoft)
      }

      if (this.wrapLines) {
        Column() {
          this.buildLineList(true)
        }
        .backgroundColor(RokColor.codeBg)
        .width('100%')
        .layoutWeight(1)
      } else {
        Row({ space: 0 }) {
          if (this.showLineNumbers) {
            // One plain Text for every line number, moved with the list's vertical offset (springs included).
            Column() {
              Text(this.lineNumbersColumnText)
                .fontFamily('monospace')
                .fontSize(11.5)
                .fontColor(RokColor.textTertiary)
                .lineHeight(CODE_LINE_HEIGHT_VP)
                .textAlign(TextAlign.End)
                .width('100%')
                .padding({ right: 10, left: 6, top: 10 })
                .translate({ y: -this.listOffsetY })
            }
            .width(this.gutterWidthVp())
            .height('100%')
            .clip(true)
            .backgroundColor(RokColor.codeGutter)
            .border({ width: { right: 0.6 }, color: RokColor.cardBorder })
            .flexShrink(0)
          }

          Scroll() {
            Column() {
              this.buildLineList(false)
            }
            .width(this.contentWidthVp)
            .height('100%')
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
          .height('100%')
          .layoutWeight(1)
          .onAreaChange(() => {
            this.ensureContentWidth();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .backgroundColor(RokColor.codeBg)
        .layoutWeight(1)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }
}
