export interface MarkdownInlineSpan {
  text: string;
  bold: boolean;
  italic: boolean;
  strike: boolean;
  code: boolean;
  url: string;
}

export interface MarkdownListItem {
  indentLevel: number;
  orderedNumber: string;
  taskState: number; // -1: none, 0: unchecked [ ], 1: checked [x]
  text: string;
  spans: Array<MarkdownInlineSpan>;
}

export interface MarkdownBlock {
  id: string;
  kind: string; // 'heading' | 'paragraph' | 'code' | 'quote' | 'list' | 'table' | 'divider'
  level: number;
  lang: string;
  text: string;
  spans: Array<MarkdownInlineSpan>;
  listItems: Array<MarkdownListItem>;
  rows: Array<Array<string>>;
  cellSpans: Array<Array<Array<MarkdownInlineSpan>>>;
  colAligns: Array<string>; // 'start' | 'center' | 'end'
  canvasId: string;
}

interface InlineStyleCtx {
  bold: boolean;
  italic: boolean;
  strike: boolean;
  url: string;
}

export const CANVAS_LINK_RE = /https?:\/\/[^\s)\]]+\/canvas\/app\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})/i;
const LIST_LINE_RE = /^(\s*)([-*+]|\d+[.)])\s+(.*)$/;
const TASK_PREFIX_RE = /^\[([ xX])\]\s+(.*)$/;

function isAsciiWordChar(ch: string): boolean {
  if (ch.length === 0) {
    return false;
  }
  const code = ch.charCodeAt(0);
  return (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

function isWhitespaceChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r';
}

function skipBacktickRun(src: string, idx: number): number {
  let ticks = 0;
  while (idx + ticks < src.length && src.charAt(idx + ticks) === '`') {
    ticks++;
  }
  let scan = idx + ticks;
  while (scan < src.length) {
    if (src.charAt(scan) === '`') {
      let closeTicks = 0;
      while (scan + closeTicks < src.length && src.charAt(scan + closeTicks) === '`') {
        closeTicks++;
      }
      if (closeTicks === ticks) {
        return scan + closeTicks;
      }
      scan += closeTicks;
    } else {
      scan++;
    }
  }
  return idx + ticks;
}

function findClosingToken(src: string, startAfterOpen: number, token: string): number {
  const tLen = token.length;
  const singleStar = token === '*';
  const singleUnder = token === '_';
  let i = startAfterOpen;
  while (i <= src.length - tLen) {
    const ch = src.charAt(i);
    if (ch === '\\') {
      i += 2;
      continue;
    }
    if (ch === '`') {
      i = skipBacktickRun(src, i);
      continue;
    }
    if (singleStar && src.startsWith('**', i)) {
      let run = 2;
      while (i + run < src.length && src.charAt(i + run) === '*') {
        run++;
      }
      i += run;
      continue;
    }
    if (singleUnder && src.startsWith('__', i)) {
      let run = 2;
      while (i + run < src.length && src.charAt(i + run) === '_') {
        run++;
      }
      i += run;
      continue;
    }
    if (src.startsWith(token, i)) {
      if ((singleStar || singleUnder) && i > startAfterOpen && isWhitespaceChar(src.charAt(i - 1))) {
        i++;
        continue;
      }
      if (singleUnder && i + 1 < src.length && isAsciiWordChar(src.charAt(i + 1))) {
        i++;
        continue;
      }
      if (token === '__' && i + 2 < src.length && isAsciiWordChar(src.charAt(i + 2))) {
        i++;
        continue;
      }
      return i;
    }
    i++;
  }
  return -1;
}

interface ParsedLinkMatch {
  endIdx: number;
  label: string;
  url: string;
}

function tryParseLinkAt(src: string, startIdx: number, isImage: boolean): ParsedLinkMatch | null {
  const bracketOpen = isImage ? startIdx + 1 : startIdx;
  if (bracketOpen >= src.length || src.charAt(bracketOpen) !== '[') {
    return null;
  }
  let depth = 1;
  let i = bracketOpen + 1;
  while (i < src.length && depth > 0) {
    const ch = src.charAt(i);
    if (ch === '\\') {
      i += 2;
      continue;
    }
    if (ch === '`') {
      i = skipBacktickRun(src, i);
      continue;
    }
    if (ch === '[') {
      depth++;
    } else if (ch === ']') {
      depth--;
      if (depth === 0) {
        break;
      }
    }
    i++;
  }
  if (depth !== 0 || i + 1 >= src.length || src.charAt(i + 1) !== '(') {
    return null;
  }
  const label = src.substring(bracketOpen + 1, i);
  let pDepth = 1;
  let j = i + 2;
  while (j < src.length && pDepth > 0) {
    const ch = src.charAt(j);
    if (ch === '\\') {
      j += 2;
      continue;
    }
    if (ch === '(') {
      pDepth++;
    } else if (ch === ')') {
      pDepth--;
      if (pDepth === 0) {
        break;
      }
    }
    j++;
  }
  if (pDepth !== 0) {
    return null;
  }
  let rawTarget = src.substring(i + 2, j).trim();
  const spaceQuoteIdx = rawTarget.search(/\s+["']/);
  if (spaceQuoteIdx > 0) {
    rawTarget = rawTarget.substring(0, spaceQuoteIdx).trim();
  }
  if (rawTarget.startsWith('<') && rawTarget.endsWith('>') && rawTarget.length > 2) {
    rawTarget = rawTarget.substring(1, rawTarget.length - 1).trim();
  }
  if (rawTarget.length === 0) {
    return null;
  }
  return {
    endIdx: j + 1,
    label: label.length > 0 ? label : rawTarget,
    url: rawTarget
  };
}

function appendMergedSpan(out: Array<MarkdownInlineSpan>, next: MarkdownInlineSpan): void {
  if (next.text.length === 0) {
    return;
  }
  if (out.length > 0) {
    const prev = out[out.length - 1];
    if (
      !prev.code &&
      !next.code &&
      prev.bold === next.bold &&
      prev.italic === next.italic &&
      prev.strike === next.strike &&
      prev.url === next.url
    ) {
      prev.text += next.text;
      return;
    }
  }
  out.push(next);
}

function parseInlineSpansInternal(src: string, ctx: InlineStyleCtx, depth: number): Array<MarkdownInlineSpan> {
  const out: Array<MarkdownInlineSpan> = [];
  if (src.length === 0) {
    return out;
  }
  if (depth > 5) {
    out.push({
      text: src,
      bold: ctx.bold,
      italic: ctx.italic,
      strike: ctx.strike,
      code: false,
      url: ctx.url
    });
    return out;
  }

  let pos = 0;
  let plainBuf = '';

  const flushPlain = (): void => {
    if (plainBuf.length > 0) {
      appendMergedSpan(out, {
        text: plainBuf,
        bold: ctx.bold,
        italic: ctx.italic,
        strike: ctx.strike,
        code: false,
        url: ctx.url
      });
      plainBuf = '';
    }
  };

  while (pos < src.length) {
    const ch = src.charAt(pos);

    if (ch === '\\' && pos + 1 < src.length) {
      const nextCh = src.charAt(pos + 1);
      if ('\\`*_{}[]()#+-.!~|>'.indexOf(nextCh) >= 0) {
        plainBuf += nextCh;
        pos += 2;
        continue;
      }
    }

    if (ch === '`') {
      let ticks = 0;
      while (pos + ticks < src.length && src.charAt(pos + ticks) === '`') {
        ticks++;
      }
      let scan = pos + ticks;
      let foundClose = -1;
      while (scan < src.length) {
        if (src.charAt(scan) === '`') {
          let closeTicks = 0;
          while (scan + closeTicks < src.length && src.charAt(scan + closeTicks) === '`') {
            closeTicks++;
          }
          if (closeTicks === ticks) {
            foundClose = scan;
            break;
          }
          scan += closeTicks;
        } else {
          scan++;
        }
      }
      if (foundClose >= 0) {
        flushPlain();
        let codeText = src.substring(pos + ticks, foundClose);
        if (codeText.length >= 2 && codeText.startsWith(' ') && codeText.endsWith(' ') && codeText.trim().length > 0) {
          codeText = codeText.substring(1, codeText.length - 1);
        }
        appendMergedSpan(out, {
          text: codeText,
          bold: ctx.bold,
          italic: ctx.italic,
          strike: ctx.strike,
          code: true,
          url: ctx.url
        });
        pos = foundClose + ticks;
        continue;
      }
      plainBuf += src.substring(pos, pos + ticks);
      pos += ticks;
      continue;
    }

    if (ch === '!' && pos + 1 < src.length && src.charAt(pos + 1) === '[') {
      const imgMatch = tryParseLinkAt(src, pos, true);
      if (imgMatch !== null) {
        flushPlain();
        appendMergedSpan(out, {
          text: '[' + imgMatch.label + ']',
          bold: ctx.bold,
          italic: ctx.italic,
          strike: ctx.strike,
          code: false,
          url: imgMatch.url
        });
        pos = imgMatch.endIdx;
        continue;
      }
    }

    if (ch === '[' && ctx.url.length === 0) {
      const linkMatch = tryParseLinkAt(src, pos, false);
      if (linkMatch !== null) {
        flushPlain();
        const nestedCtx: InlineStyleCtx = {
          bold: ctx.bold,
          italic: ctx.italic,
          strike: ctx.strike,
          url: linkMatch.url
        };
        const sub = parseInlineSpansInternal(linkMatch.label, nestedCtx, depth + 1);
        for (let s = 0; s < sub.length; s++) {
          appendMergedSpan(out, sub[s]);
        }
        pos = linkMatch.endIdx;
        continue;
      }
    }

    if (ch === '<' && ctx.url.length === 0) {
      const closeAngle = src.indexOf('>', pos + 1);
      if (closeAngle > pos + 8) {
        const innerUrl = src.substring(pos + 1, closeAngle);
        if (/^https?:\/\/[^\s<>]+$/i.test(innerUrl)) {
          flushPlain();
          appendMergedSpan(out, {
            text: innerUrl,
            bold: ctx.bold,
            italic: ctx.italic,
            strike: ctx.strike,
            code: false,
            url: innerUrl
          });
          pos = closeAngle + 1;
          continue;
        }
      }
    }

    if (src.startsWith('***', pos) || src.startsWith('___', pos)) {
      const tok = src.substring(pos, pos + 3);
      const prevCh = pos > 0 ? src.charAt(pos - 1) : '';
      const validOpen = tok === '***' || !isAsciiWordChar(prevCh);
      if (validOpen && pos + 3 < src.length && !isWhitespaceChar(src.charAt(pos + 3))) {
        const closeIdx = findClosingToken(src, pos + 3, tok);
        if (closeIdx > pos + 3) {
          flushPlain();
          const sub = parseInlineSpansInternal(
            src.substring(pos + 3, closeIdx),
            { bold: true, italic: true, strike: ctx.strike, url: ctx.url },
            depth + 1
          );
          for (let s = 0; s < sub.length; s++) {
            appendMergedSpan(out, sub[s]);
          }
          pos = closeIdx + 3;
          continue;
        }
      }
    }

    if (src.startsWith('**', pos) || src.startsWith('__', pos)) {
      const tok = src.substring(pos, pos + 2);
      const prevCh = pos > 0 ? src.charAt(pos - 1) : '';
      const validOpen = tok === '**' || !isAsciiWordChar(prevCh);
      if (validOpen && pos + 2 < src.length) {
        const closeIdx = findClosingToken(src, pos + 2, tok);
        if (closeIdx > pos + 2) {
          flushPlain();
          const sub = parseInlineSpansInternal(
            src.substring(pos + 2, closeIdx),
            { bold: true, italic: ctx.italic, strike: ctx.strike, url: ctx.url },
            depth + 1
          );
          for (let s = 0; s < sub.length; s++) {
            appendMergedSpan(out, sub[s]);
          }
          pos = closeIdx + 2;
          continue;
        }
      }
    }

    if (src.startsWith('~~', pos) && pos + 2 < src.length && !isWhitespaceChar(src.charAt(pos + 2))) {
      const closeIdx = findClosingToken(src, pos + 2, '~~');
      if (closeIdx > pos + 2) {
        flushPlain();
        const sub = parseInlineSpansInternal(
          src.substring(pos + 2, closeIdx),
          { bold: ctx.bold, italic: ctx.italic, strike: true, url: ctx.url },
          depth + 1
        );
        for (let s = 0; s < sub.length; s++) {
          appendMergedSpan(out, sub[s]);
        }
        pos = closeIdx + 2;
        continue;
      }
    }

    if ((ch === '*' || ch === '_') && pos + 1 < src.length && !isWhitespaceChar(src.charAt(pos + 1))) {
      const prevCh = pos > 0 ? src.charAt(pos - 1) : '';
      const validOpen = ch === '*' || !isAsciiWordChar(prevCh);
      if (validOpen && src.charAt(pos + 1) !== ch) {
        const closeIdx = findClosingToken(src, pos + 1, ch);
        if (closeIdx > pos + 1) {
          flushPlain();
          const sub = parseInlineSpansInternal(
            src.substring(pos + 1, closeIdx),
            { bold: ctx.bold, italic: true, strike: ctx.strike, url: ctx.url },
            depth + 1
          );
          for (let s = 0; s < sub.length; s++) {
            appendMergedSpan(out, sub[s]);
          }
          pos = closeIdx + 1;
          continue;
        }
      }
    }

    if (
      ctx.url.length === 0 &&
      ch === 'h' &&
      (src.startsWith('https://', pos) || src.startsWith('http://', pos)) &&
      (pos === 0 || !isAsciiWordChar(src.charAt(pos - 1)))
    ) {
      let end = pos;
      while (end < src.length) {
        const uc = src.charAt(end);
        if (isWhitespaceChar(uc) || uc === '<' || uc === '>' || uc === '"' || uc === '\'' || uc === '`') {
          break;
        }
        end++;
      }
      while (end > pos && '.,;:!?)]}，。；：！？）】'.indexOf(src.charAt(end - 1)) >= 0) {
        if (src.charAt(end - 1) === ')') {
          const candidate = src.substring(pos, end - 1);
          let openP = 0;
          let closeP = 0;
          for (let k = 0; k < candidate.length; k++) {
            if (candidate.charAt(k) === '(') openP++;
            else if (candidate.charAt(k) === ')') closeP++;
          }
          if (openP > closeP) {
            break;
          }
        }
        end--;
      }
      if (end > pos + 8) {
        flushPlain();
        const urlStr = src.substring(pos, end);
        appendMergedSpan(out, {
          text: urlStr,
          bold: ctx.bold,
          italic: ctx.italic,
          strike: ctx.strike,
          code: false,
          url: urlStr
        });
        pos = end;
        continue;
      }
    }

    plainBuf += ch;
    pos++;
  }

  flushPlain();
  return out;
}

export function parseInlineMarkdown(source: string, defaultBold: boolean = false): Array<MarkdownInlineSpan> {
  if (!source || source.length === 0) {
    return [];
  }
  const baseCtx: InlineStyleCtx = {
    bold: defaultBold,
    italic: false,
    strike: false,
    url: ''
  };
  const parsed = parseInlineSpansInternal(source, baseCtx, 0);
  if (parsed.length === 0) {
    return [{
      text: source,
      bold: defaultBold,
      italic: false,
      strike: false,
      code: false,
      url: ''
    }];
  }
  return parsed;
}

function isHorizontalRule(trimmed: string): boolean {
  if (trimmed.length < 3) {
    return false;
  }
  return /^(?:-\s*){3,}$/.test(trimmed) || /^(?:\*\s*){3,}$/.test(trimmed) || /^(?:_\s*){3,}$/.test(trimmed);
}

function isHeadingLine(trimmed: string): boolean {
  return /^#{1,6}(?:\s+|$)/.test(trimmed);
}

function isFenceLine(trimmed: string): boolean {
  return trimmed.startsWith('```') || trimmed.startsWith('~~~');
}

function isMathBlockDelimiter(trimmed: string): boolean {
  return trimmed.startsWith('$$');
}

function isMathFenceLang(lang: string): boolean {
  const low = lang.trim().toLowerCase();
  return low === 'math' || low === 'latex' || low === 'tex' || low === 'katex';
}

function isTableRowCandidate(trimmed: string): boolean {
  return trimmed.startsWith('|') && trimmed.endsWith('|') && trimmed.length > 2;
}

export function parseMarkdownBlocks(source: string, startSeq: number = 0): Array<MarkdownBlock> {
  const blocks: Array<MarkdownBlock> = [];
  if (!source || source.length === 0) {
    return blocks;
  }
  const lines = source.replace(/\r\n/g, '\n').split('\n');
  let i = 0;
  let seq = startSeq;

  while (i < lines.length) {
    const line = lines[i];
    const trimmed = line.trim();

    if (trimmed.length === 0) {
      i++;
      continue;
    }

    if (isFenceLine(trimmed)) {
      const fenceMarker = trimmed.startsWith('~~~') ? '~~~' : '```';
      const lang = trimmed.substring(3).trim();
      i++;
      const codeLines: Array<string> = [];
      while (i < lines.length && !lines[i].trim().startsWith(fenceMarker)) {
        codeLines.push(lines[i]);
        i++;
      }
      if (i < lines.length) {
        i++;
      }
      const bodyText = codeLines.join('\n');
      seq++;
      blocks.push({
        id: 'md_' + String(seq),
        kind: isMathFenceLang(lang) && bodyText.trim().length > 0 ? 'math' : 'code',
        level: 0,
        lang: lang.length > 0 ? lang : 'code',
        text: bodyText,
        spans: [],
        listItems: [],
        rows: [],
        cellSpans: [],
        colAligns: [],
        canvasId: ''
      });
      continue;
    }

    if (isMathBlockDelimiter(trimmed)) {
      let mathText = '';
      if (trimmed.length > 4 && trimmed.endsWith('$$')) {
        mathText = trimmed.substring(2, trimmed.length - 2).trim();
        i++;
      } else {
        const firstLineRest = trimmed.substring(2).trim();
        const mathLines: Array<string> = firstLineRest.length > 0 ? [firstLineRest] : [];
        i++;
        while (i < lines.length) {
          const curTrim = lines[i].trim();
          if (curTrim === '$$' || curTrim.endsWith('$$')) {
            const beforeClose = curTrim === '$$' ? '' : curTrim.substring(0, curTrim.length - 2).trim();
            if (beforeClose.length > 0) {
              mathLines.push(beforeClose);
            }
            i++;
            break;
          }
          mathLines.push(lines[i]);
          i++;
        }
        mathText = mathLines.join('\n').trim();
      }
      if (mathText.length > 0) {
        seq++;
        blocks.push({
          id: 'md_' + String(seq),
          kind: 'math',
          level: 0,
          lang: 'latex',
          text: mathText,
          spans: [],
          listItems: [],
          rows: [],
          cellSpans: [],
          colAligns: [],
          canvasId: ''
        });
        continue;
      }
    }

    if (isHorizontalRule(trimmed)) {
      seq++;
      blocks.push({
        id: 'md_' + String(seq),
        kind: 'divider',
        level: 0,
        lang: '',
        text: '',
        spans: [],
        listItems: [],
        rows: [],
        cellSpans: [],
        colAligns: [],
        canvasId: ''
      });
      i++;
      continue;
    }

    if (isHeadingLine(trimmed)) {
      let hashes = 0;
      while (hashes < trimmed.length && hashes < 6 && trimmed.charAt(hashes) === '#') {
        hashes++;
      }
      const rawHead = trimmed.substring(hashes).trim().replace(/\s+#+\s*$/, '');
      seq++;
      blocks.push({
        id: 'md_' + String(seq),
        kind: 'heading',
        level: hashes,
        lang: '',
        text: rawHead,
        spans: parseInlineMarkdown(rawHead, true),
        listItems: [],
        rows: [],
        cellSpans: [],
        colAligns: [],
        canvasId: ''
      });
      i++;
      continue;
    }

    if (isTableRowCandidate(trimmed)) {
      const tableRows: Array<Array<string>> = [];
      const tableCellSpans: Array<Array<Array<MarkdownInlineSpan>>> = [];
      const aligns: Array<string> = [];
      while (i < lines.length) {
        const rowLine = lines[i].trim();
        if (!isTableRowCandidate(rowLine)) {
          break;
        }
        const inner = rowLine.substring(1, rowLine.length - 1);
        const rawCells = inner.split('|');
        let isSeparator = rawCells.length > 0;
        const cleanCells: Array<string> = [];
        for (let c = 0; c < rawCells.length; c++) {
          const cellText = rawCells[c].trim();
          cleanCells.push(cellText);
          if (!/^:?-{2,}:?$/.test(cellText)) {
            isSeparator = false;
          }
        }
        if (isSeparator) {
          if (aligns.length === 0) {
            for (let c = 0; c < cleanCells.length; c++) {
              const sep = cleanCells[c];
              if (sep.startsWith(':') && sep.endsWith(':')) {
                aligns.push('center');
              } else if (sep.endsWith(':')) {
                aligns.push('end');
              } else {
                aligns.push('start');
              }
            }
          }
        } else {
          const isHeaderRow = tableRows.length === 0;
          tableRows.push(cleanCells);
          const rowSpans: Array<Array<MarkdownInlineSpan>> = [];
          for (let c = 0; c < cleanCells.length; c++) {
            rowSpans.push(parseInlineMarkdown(cleanCells[c], isHeaderRow));
          }
          tableCellSpans.push(rowSpans);
        }
        i++;
      }
      if (tableRows.length > 0) {
        seq++;
        blocks.push({
          id: 'md_' + String(seq),
          kind: 'table',
          level: 0,
          lang: '',
          text: '',
          spans: [],
          listItems: [],
          rows: tableRows,
          cellSpans: tableCellSpans,
          colAligns: aligns,
          canvasId: ''
        });
      }
      continue;
    }

    if (trimmed.startsWith('>')) {
      const quoteLines: Array<string> = [];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        quoteLines.push(lines[i].trim().replace(/^>+\s?/, ''));
        i++;
      }
      const qText = quoteLines.join('\n');
      seq++;
      blocks.push({
        id: 'md_' + String(seq),
        kind: 'quote',
        level: 0,
        lang: '',
        text: qText,
        spans: parseInlineMarkdown(qText, false),
        listItems: [],
        rows: [],
        cellSpans: [],
        colAligns: [],
        canvasId: ''
      });
      continue;
    }

    if (LIST_LINE_RE.test(line) && !isHorizontalRule(trimmed)) {
      const items: Array<MarkdownListItem> = [];
      const rawTexts: Array<string> = [];

      while (i < lines.length) {
        const curLine = lines[i];
        const curTrim = curLine.trim();
        if (curTrim.length === 0) {
          if (i + 1 < lines.length && LIST_LINE_RE.test(lines[i + 1]) && !isHorizontalRule(lines[i + 1].trim())) {
            i++;
            continue;
          }
          break;
        }
        if (isFenceLine(curTrim) || isMathBlockDelimiter(curTrim) || isHorizontalRule(curTrim) || isHeadingLine(curTrim) || isTableRowCandidate(curTrim)) {
          break;
        }
        const m = LIST_LINE_RE.exec(curLine);
        if (m !== null) {
          const leadingSpaces = m[1].replace(/\t/g, '  ').length;
          const indentLevel = Math.min(3, Math.floor(leadingSpaces / 2));
          const marker = m[2];
          const isOrdered = /^\d+[.)]$/.test(marker);
          let body = m[3];
          let taskState = -1;
          const taskMatch = TASK_PREFIX_RE.exec(body);
          if (taskMatch !== null) {
            taskState = taskMatch[1].toLowerCase() === 'x' ? 1 : 0;
            body = taskMatch[2];
          }
          items.push({
            indentLevel: indentLevel,
            orderedNumber: isOrdered ? marker : '',
            taskState: taskState,
            text: body,
            spans: parseInlineMarkdown(body, false)
          });
          rawTexts.push(body);
          i++;
          continue;
        }
        if (items.length > 0 && /^\s{2,}\S/.test(curLine)) {
          const last = items[items.length - 1];
          last.text = last.text + '\n' + curTrim;
          last.spans = parseInlineMarkdown(last.text, false);
          rawTexts[rawTexts.length - 1] = last.text;
          i++;
          continue;
        }
        break;
      }

      if (items.length > 0) {
        seq++;
        blocks.push({
          id: 'md_' + String(seq),
          kind: 'list',
          level: 0,
          lang: '',
          text: rawTexts.join('\n'),
          spans: [],
          listItems: items,
          rows: [],
          cellSpans: [],
          colAligns: [],
          canvasId: ''
        });
        continue;
      }
    }

    const paraLines: Array<string> = [];
    while (
      i < lines.length &&
      lines[i].trim().length > 0 &&
      !isFenceLine(lines[i].trim()) &&
      !isMathBlockDelimiter(lines[i].trim()) &&
      !isHorizontalRule(lines[i].trim()) &&
      !isHeadingLine(lines[i].trim()) &&
      !isTableRowCandidate(lines[i].trim()) &&
      !lines[i].trim().startsWith('>') &&
      !LIST_LINE_RE.test(lines[i])
    ) {
      paraLines.push(lines[i]);
      i++;
    }
    if (paraLines.length === 0) {
      paraLines.push(lines[i]);
      i++;
    }
    const paraText = paraLines.join('\n');
    const canvasMatch = CANVAS_LINK_RE.exec(paraText);
    seq++;
    blocks.push({
      id: 'md_' + String(seq),
      kind: 'paragraph',
      level: 0,
      lang: '',
      text: paraText,
      spans: parseInlineMarkdown(paraText, false),
      listItems: [],
      rows: [],
      cellSpans: [],
      colAligns: [],
      canvasId: canvasMatch && canvasMatch.length > 1 ? canvasMatch[1].toLowerCase() : ''
    });
  }

  return blocks;
}

export interface IncrementalMarkdownCache {
  stablePrefix: string;
  stableBlocks: Array<MarkdownBlock>;
  fullNorm: string;
  blocks: Array<MarkdownBlock>;
}

function findSafeMarkdownSealCut(norm: string, startOffset: number = 0): number {
  const sub = norm.substring(startOffset);
  const lines = sub.split('\n');
  if (lines.length < 3) {
    return startOffset;
  }
  let inFence = false;
  let fenceMarker = '';
  let inMathBlock = false;
  let prevBlockWasList = false;
  let blankRun = 0;
  let offset = startOffset;
  let bestCut = startOffset;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const trimmed = line.trim();
    const lineStart = offset;
    offset += line.length + (i < lines.length - 1 ? 1 : 0);

    if (inFence) {
      if (trimmed.startsWith(fenceMarker)) {
        inFence = false;
        fenceMarker = '';
      }
      blankRun = 0;
      prevBlockWasList = false;
      continue;
    }

    if (inMathBlock) {
      if (trimmed === '$$' || trimmed.endsWith('$$')) {
        inMathBlock = false;
      }
      blankRun = 0;
      prevBlockWasList = false;
      continue;
    }

    if (trimmed.length === 0) {
      blankRun += 1;
      continue;
    }

    if (blankRun > 0 && i < lines.length - 1) {
      const nextIsList = LIST_LINE_RE.test(line) && !isHorizontalRule(trimmed);
      if (!prevBlockWasList || blankRun >= 2 || !nextIsList) {
        bestCut = lineStart;
      }
    }

    blankRun = 0;
    if (isFenceLine(trimmed)) {
      inFence = true;
      fenceMarker = trimmed.startsWith('~~~') ? '~~~' : '```';
      prevBlockWasList = false;
    } else if (isMathBlockDelimiter(trimmed) && !(trimmed.length > 4 && trimmed.endsWith('$$'))) {
      inMathBlock = true;
      prevBlockWasList = false;
    } else if (LIST_LINE_RE.test(line) && !isHorizontalRule(trimmed)) {
      prevBlockWasList = true;
    } else if (!(prevBlockWasList && /^\s{2,}\S/.test(line))) {
      prevBlockWasList = false;
    }
  }
  return bestCut;
}

export function parseMarkdownIncremental(
  source: string,
  prev: IncrementalMarkdownCache | null
): IncrementalMarkdownCache {
  const norm = source.replace(/\r\n/g, '\n');
  if (norm.trim().length === 0) {
    return {
      stablePrefix: '',
      stableBlocks: [],
      fullNorm: norm,
      blocks: []
    };
  }
  if (prev !== null && prev.fullNorm === norm) {
    return prev;
  }

  let stablePrefix = '';
  let stableBlocks: Array<MarkdownBlock> = [];
  if (prev !== null && prev.stablePrefix.length > 0 && norm.startsWith(prev.stablePrefix)) {
    stablePrefix = prev.stablePrefix;
    stableBlocks = prev.stableBlocks;
  }

  const nextCut = findSafeMarkdownSealCut(norm, stablePrefix.length);
  if (nextCut > stablePrefix.length) {
    const newlySealedSlice = norm.substring(stablePrefix.length, nextCut);
    const newlySealedBlocks = parseMarkdownBlocks(newlySealedSlice, stableBlocks.length);
    stableBlocks = stableBlocks.concat(newlySealedBlocks);
    stablePrefix = norm.substring(0, nextCut);
  }

  const tailSlice = norm.substring(stablePrefix.length);
  const tailBlocks = parseMarkdownBlocks(tailSlice, stableBlocks.length);
  return {
    stablePrefix: stablePrefix,
    stableBlocks: stableBlocks,
    fullNorm: norm,
    blocks: stableBlocks.length > 0 ? stableBlocks.concat(tailBlocks) : tailBlocks
  };
}

function countMarkerOutsideCode(src: string, marker: string): number {
  let count = 0;
  let i = 0;
  const mLen = marker.length;
  while (i <= src.length - mLen) {
    const ch = src.charAt(i);
    if (ch === '\\') {
      i += 2;
      continue;
    }
    if (ch === '`' && marker !== '`') {
      i = skipBacktickRun(src, i);
      continue;
    }
    if (src.startsWith(marker, i)) {
      count++;
      i += mLen;
      continue;
    }
    i++;
  }
  return count;
}

/**
 * Clean block-level Markdown noise for single-line conversation previews while keeping inline
 * emphasis (**bold**, *italic*, `code`, ~~strike~~, [label](url)) intact for StyledString rendering.
 * Also closes truncated trailing bold/strike/code spans caused by server preview length caps.
 */
export function normalizeMarkdownPreviewLine(raw: string): string {
  if (!raw || raw.length === 0) {
    return '';
  }
  let s = raw
    .replace(/\r\n/g, '\n')
    .replace(/\r/g, '\n')
    .replace(/```[a-zA-Z0-9_+-]*\n?/g, ' ')
    .replace(/^[ \t]*(?:(?:#{1,6}[ \t]+|>[ \t]*|[-*+][ \t]+(?:\[[ xX]\][ \t]+)?))+/gm, '')
    .replace(/\n+/g, ' ')
    .replace(/[ \t]+/g, ' ')
    .trim();
  if (s.length === 0) {
    return '';
  }
  // If preview was truncated right after an opening marker (e.g. "... **1160 分..."), close it cleanly
  if (countMarkerOutsideCode(s, '`') % 2 === 1) {
    const lastTick = s.lastIndexOf('`');
    if (lastTick === s.length - 1) {
      s = s.substring(0, lastTick).trimEnd();
    } else if (lastTick >= 0) {
      s = s + '`';
    }
  }
  if (countMarkerOutsideCode(s, '**') % 2 === 1) {
    const lastBold = s.lastIndexOf('**');
    if (lastBold === s.length - 2) {
      s = s.substring(0, lastBold).trimEnd();
    } else if (lastBold >= 0) {
      s = s + '**';
    }
  }
  if (countMarkerOutsideCode(s, '~~') % 2 === 1) {
    const lastStrike = s.lastIndexOf('~~');
    if (lastStrike === s.length - 2) {
      s = s.substring(0, lastStrike).trimEnd();
    } else if (lastStrike >= 0) {
      s = s + '~~';
    }
  }
  return s;
}

export function stripMarkdownToPlainText(raw: string): string {
  const normalized = normalizeMarkdownPreviewLine(raw);
  if (normalized.length === 0) {
    return '';
  }
  const spans = parseInlineMarkdown(normalized);
  const parts: Array<string> = [];
  for (let i = 0; i < spans.length; i++) {
    parts.push(spans[i].text);
  }
  return parts.join('');
}
