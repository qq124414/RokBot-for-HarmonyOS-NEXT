// Pure ArkTS OOXML (Word .docx / Excel .xlsx / PowerPoint .pptx) parser and offline HTML renderer.
// Zero HarmonyOS @kit.* imports so unit tests can execute this module directly in Node.js.

export type OfficeDocKind = 'word' | 'excel' | 'ppt' | '';

export interface RenderedOfficePreview {
  html: string;
  plainText: string;
  officeKind: OfficeDocKind;
}

interface XmlTagSpan {
  name: string;
  start: number;
  end: number;
  openEnd: number;
  innerStart: number;
  innerEnd: number;
}

interface ExcelSheetSpec {
  name: string;
  path: string;
}

interface ExcelMergeSpan {
  rowSpan: number;
  colSpan: number;
  hidden: boolean;
}

interface ExcelCellValue {
  text: string;
  alignRight: boolean;
}

interface ExcelStyleInfo {
  isDate: boolean;
  isPercent: boolean;
}

const WORD_EXT_RE: RegExp = /\.(?:docx?|docm|dotx?|wps|odt)(?:[?#\s]|$)/i;
const EXCEL_EXT_RE: RegExp = /\.(?:xlsx?|xlsm|xlsb|xltx?|et|ods)(?:[?#\s]|$)/i;
const PPT_EXT_RE: RegExp = /\.(?:pptx?|pptm|ppsx?|potx?|dps|odp)(?:[?#\s]|$)/i;
const OOXML_EXT_RE: RegExp = /\.(?:docx|docm|dotx|xlsx|xlsm|xltx|pptx|pptm|ppsx|potx)(?:[?#\s]|$)/i;

export function detectOfficeDocumentKind(fileNameOrPath: string, mimeType: string = ''): OfficeDocKind {
  const probe = (fileNameOrPath || '').trim().toLowerCase();
  const mime = (mimeType || '').trim().toLowerCase();
  if (
    WORD_EXT_RE.test(probe) ||
    mime === 'application/msword' ||
    mime.includes('wordprocessingml') ||
    mime.includes('ms-word') ||
    mime === 'application/vnd.oasis.opendocument.text'
  ) {
    return 'word';
  }
  if (
    EXCEL_EXT_RE.test(probe) ||
    mime === 'application/vnd.ms-excel' ||
    mime.includes('spreadsheetml') ||
    mime.includes('ms-excel') ||
    mime === 'application/vnd.oasis.opendocument.spreadsheet'
  ) {
    return 'excel';
  }
  if (
    PPT_EXT_RE.test(probe) ||
    mime === 'application/vnd.ms-powerpoint' ||
    mime.includes('presentationml') ||
    mime.includes('ms-powerpoint') ||
    mime === 'application/vnd.oasis.opendocument.presentation'
  ) {
    return 'ppt';
  }
  return '';
}

export function isOoxmlOfficeDocument(fileNameOrPath: string, mimeType: string = ''): boolean {
  const probe = (fileNameOrPath || '').trim().toLowerCase();
  const mime = (mimeType || '').trim().toLowerCase();
  if (OOXML_EXT_RE.test(probe)) {
    return true;
  }
  return mime.includes('openxmlformats-officedocument') ||
    mime.includes('ms-word.document.macroenabled') ||
    mime.includes('ms-excel.sheet.macroenabled') ||
    mime.includes('ms-powerpoint.presentation.macroenabled');
}

function escapeHtml(raw: string): string {
  return raw
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export function decodeXmlEntities(raw: string): string {
  if (!raw || raw.indexOf('&') < 0) {
    return raw;
  }
  return raw.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos);/g, (_full: string, entity: string): string => {
    if (entity === 'amp') return '&';
    if (entity === 'lt') return '<';
    if (entity === 'gt') return '>';
    if (entity === 'quot') return '"';
    if (entity === 'apos') return "'";
    if (entity.startsWith('#x') || entity.startsWith('#X')) {
      const code = parseInt(entity.slice(2), 16);
      return Number.isFinite(code) && code > 0 ? String.fromCodePoint(code) : '';
    }
    if (entity.startsWith('#')) {
      const code = parseInt(entity.slice(1), 10);
      return Number.isFinite(code) && code > 0 ? String.fromCodePoint(code) : '';
    }
    return '&' + entity + ';';
  });
}

function readXmlAttr(openTag: string, localAttrName: string): string {
  const re = new RegExp('(?:^|\\s)(?:[A-Za-z0-9_]+:)?' + localAttrName + '\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')', 'i');
  const m = re.exec(openTag);
  if (!m) {
    return '';
  }
  return decodeXmlEntities(m[1] !== undefined ? m[1] : (m[2] ?? ''));
}

function normalizeEntryPath(baseDir: string, target: string): string {
  const clean = target.trim().replace(/\\/g, '/');
  if (clean.length === 0) {
    return '';
  }
  const combined = clean.startsWith('/') ? clean.slice(1) : (baseDir.length > 0 ? baseDir + '/' + clean : clean);
  const parts = combined.split('/');
  const stack: Array<string> = [];
  for (let i = 0; i < parts.length; i++) {
    const seg = parts[i];
    if (seg.length === 0 || seg === '.') {
      continue;
    }
    if (seg === '..') {
      if (stack.length > 0) {
        stack.pop();
      }
    } else {
      stack.push(seg);
    }
  }
  return stack.join('/');
}

function parseRelationships(relsXml: string, baseDir: string): Map<string, string> {
  const map = new Map<string, string>();
  if (!relsXml) {
    return map;
  }
  const tagRe = /<(?:[A-Za-z0-9_]+:)?Relationship\b[^>]*>/gi;
  let m: RegExpExecArray | null = tagRe.exec(relsXml);
  while (m !== null) {
    const tag = m[0];
    const id = readXmlAttr(tag, 'Id');
    const target = readXmlAttr(tag, 'Target');
    const mode = readXmlAttr(tag, 'TargetMode');
    if (id.length > 0 && target.length > 0) {
      if (mode.toLowerCase() === 'external' || /^https?:\/\/|^mailto:/i.test(target)) {
        map.set(id, 'ext:' + target);
      } else {
        map.set(id, normalizeEntryPath(baseDir, target));
      }
    }
    m = tagRe.exec(relsXml);
  }
  return map;
}

// Balanced top-level scanner for specified local tag names (e.g. ['p', 'tbl'] inside <w:body>).
function scanBalancedTopBlocks(xml: string, localNames: Set<string>): Array<XmlTagSpan> {
  const spans: Array<XmlTagSpan> = [];
  const tokenRe = /<(\/?)(?:[A-Za-z0-9_]+:)?([A-Za-z0-9_]+)(?:\s[^<>]*?)?(\/?)>/g;
  let activeName = '';
  let depth = 0;
  let startIdx = 0;
  let openEndIdx = 0;
  let m: RegExpExecArray | null = tokenRe.exec(xml);
  while (m !== null) {
    const isClose = m[1] === '/';
    const local = m[2];
    const isSelfClose = m[3] === '/';
    if (activeName.length === 0) {
      if (!isClose && localNames.has(local)) {
        if (isSelfClose) {
          spans.push({
            name: local,
            start: m.index,
            end: tokenRe.lastIndex,
            openEnd: tokenRe.lastIndex,
            innerStart: tokenRe.lastIndex,
            innerEnd: tokenRe.lastIndex
          });
        } else {
          activeName = local;
          depth = 1;
          startIdx = m.index;
          openEndIdx = tokenRe.lastIndex;
        }
      }
    } else if (local === activeName) {
      if (isClose) {
        depth -= 1;
        if (depth <= 0) {
          spans.push({
            name: activeName,
            start: startIdx,
            end: tokenRe.lastIndex,
            openEnd: openEndIdx,
            innerStart: openEndIdx,
            innerEnd: m.index
          });
          activeName = '';
          depth = 0;
        }
      } else if (!isSelfClose) {
        depth += 1;
      }
    }
    m = tokenRe.exec(xml);
  }
  return spans;
}

function officeStylesheet(): string {
  return '<style>' +
    '.rok-office{padding:16px 16px 36px;max-width:860px;margin:0 auto;line-height:1.68;font-size:15px;word-break:break-word;}' +
    '.rok-office h1{font-size:22px;line-height:1.35;margin:18px 0 10px;font-weight:700;}' +
    '.rok-office h2{font-size:19px;line-height:1.38;margin:16px 0 8px;font-weight:700;}' +
    '.rok-office h3{font-size:16.5px;line-height:1.42;margin:14px 0 6px;font-weight:600;}' +
    '.rok-office h4{font-size:15px;line-height:1.45;margin:12px 0 6px;font-weight:600;}' +
    '.rok-office p{margin:0 0 10px;}' +
    '.rok-office .rok-spacer{height:8px;}' +
    '.rok-office .rok-li{position:relative;padding-left:20px;margin:0 0 6px;}' +
    '.rok-office .rok-li::before{content:"\\2022";position:absolute;left:6px;opacity:0.72;font-weight:700;}' +
    '.rok-office blockquote{margin:10px 0;padding:8px 14px;border-left:3px solid rgba(59,130,246,0.65);background:rgba(128,128,128,0.08);border-radius:0 8px 8px 0;}' +
    '.rok-office img{max-width:100%;height:auto;border-radius:8px;margin:8px 0;display:block;}' +
    '.rok-office .rok-link{color:#3B82F6;text-decoration:underline;}' +
    '.rok-table-wrap{width:100%;overflow-x:auto;margin:12px 0;border:1px solid rgba(128,128,128,0.24);border-radius:10px;}' +
    '.rok-table{width:100%;border-collapse:collapse;font-size:13.5px;line-height:1.5;}' +
    '.rok-table th,.rok-table td{border:1px solid rgba(128,128,128,0.22);padding:7px 10px;vertical-align:top;text-align:left;}' +
    '.rok-table tr:first-child td,.rok-table th{background:rgba(128,128,128,0.10);font-weight:600;}' +
    '.rok-sheet-tabs{display:flex;gap:6px;overflow-x:auto;padding:10px 12px;position:sticky;top:0;z-index:5;backdrop-filter:blur(12px);background:rgba(128,128,128,0.10);border-bottom:1px solid rgba(128,128,128,0.22);}' +
    '.rok-sheet-tab{appearance:none;border:1px solid rgba(128,128,128,0.25);background:transparent;color:inherit;padding:5px 12px;border-radius:16px;font-size:12.5px;font-weight:600;white-space:nowrap;cursor:pointer;}' +
    '.rok-sheet-tab.active{background:#2563EB;color:#FFFFFF;border-color:#2563EB;}' +
    '.rok-sheet-pane{display:none;padding:10px 10px 32px;overflow-x:auto;}' +
    '.rok-sheet-pane.active{display:block;}' +
    '.rok-grid{border-collapse:collapse;font-size:12.5px;line-height:1.45;min-width:100%;}' +
    '.rok-grid th,.rok-grid td{border:1px solid rgba(128,128,128,0.22);padding:6px 9px;min-width:68px;max-width:300px;vertical-align:middle;}' +
    '.rok-grid thead th{background:rgba(128,128,128,0.12);font-family:monospace;font-size:11.5px;text-align:center;font-weight:600;}' +
    '.rok-grid .rok-rn{background:rgba(128,128,128,0.10);font-family:monospace;font-size:11px;text-align:right;min-width:36px;width:36px;opacity:0.75;white-space:nowrap;}' +
    '.rok-grid td.num{text-align:right;font-variant-numeric:tabular-nums;}' +
    '.rok-note{font-size:12px;opacity:0.72;margin:8px 4px;}' +
    '.rok-slide{border:1px solid rgba(128,128,128,0.24);border-radius:14px;padding:18px 18px 16px;margin:0 0 16px;background:rgba(128,128,128,0.06);box-shadow:0 2px 10px rgba(0,0,0,0.05);}' +
    '.rok-slide-head{display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;font-size:11.5px;opacity:0.68;font-weight:600;}' +
    '.rok-slide-title{font-size:19px;font-weight:700;line-height:1.35;margin:0 0 8px;}' +
    '.rok-slide-sub{font-size:14.5px;opacity:0.82;margin:0 0 10px;}' +
    '.rok-slide-notes{margin-top:12px;padding-top:10px;border-top:1px dashed rgba(128,128,128,0.28);font-size:12.5px;opacity:0.80;}' +
    '</style>';
}

function hasEnabledProp(rPrXml: string, localTag: string): boolean {
  const re = new RegExp('<(?:[A-Za-z0-9_]+:)?' + localTag + '\\b([^>]*)>', 'i');
  const m = re.exec(rPrXml);
  if (!m) {
    return false;
  }
  const val = readXmlAttr(m[0], 'val').toLowerCase();
  return val !== '0' && val !== 'false' && val !== 'none';
}

function renderWordRunXml(
  runInner: string,
  rels: Map<string, string>,
  mediaDataUrls: Map<string, string>,
  plainParts: Array<string>
): string {
  const rPrMatch = /<(?:[A-Za-z0-9_]+:)?rPr\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?rPr>/i.exec(runInner);
  const rPr = rPrMatch ? rPrMatch[1] : '';
  const bold = hasEnabledProp(rPr, 'b');
  const italic = hasEnabledProp(rPr, 'i');
  const underline = hasEnabledProp(rPr, 'u');
  const strike = hasEnabledProp(rPr, 'strike') || hasEnabledProp(rPr, 'dstrike');
  let colorHex = '';
  const colorMatch = /<(?:[A-Za-z0-9_]+:)?color\b[^>]*>/i.exec(rPr);
  if (colorMatch) {
    const rawColor = readXmlAttr(colorMatch[0], 'val');
    if (/^[0-9a-fA-F]{6}$/.test(rawColor) && rawColor.toLowerCase() !== '000000') {
      colorHex = '#' + rawColor;
    }
  }
  let vertAlign = '';
  const vertMatch = /<(?:[A-Za-z0-9_]+:)?vertAlign\b[^>]*>/i.exec(rPr);
  if (vertMatch) {
    vertAlign = readXmlAttr(vertMatch[0], 'val').toLowerCase();
  }

  let html = '';
  const tokenRe = /<(?:[A-Za-z0-9_]+:)?(t|delText|tab|br|cr|blip|imagedata)\b([^>]*)(?:\/>|>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?\1>)/gi;
  let m: RegExpExecArray | null = tokenRe.exec(runInner);
  while (m !== null) {
    const kind = m[1].toLowerCase();
    const attrs = '<' + kind + ' ' + (m[2] ?? '') + '>';
    if (kind === 't') {
      const txt = decodeXmlEntities(m[3] ?? '');
      if (txt.length > 0) {
        plainParts.push(txt);
        html += escapeHtml(txt);
      }
    } else if (kind === 'tab') {
      plainParts.push('\t');
      html += '&emsp;';
    } else if (kind === 'br' || kind === 'cr') {
      plainParts.push('\n');
      html += '<br>';
    } else if (kind === 'blip' || kind === 'imagedata') {
      const rid = readXmlAttr(attrs, 'embed') || readXmlAttr(attrs, 'id');
      const target = rid.length > 0 ? (rels.get(rid) ?? '') : '';
      const dataUrl = target.length > 0 ? (mediaDataUrls.get(target) ?? '') : '';
      if (dataUrl.length > 0) {
        html += '<img src="' + escapeHtml(dataUrl) + '" alt="image">';
      }
    }
    m = tokenRe.exec(runInner);
  }

  if (html.length === 0) {
    return '';
  }
  if (vertAlign === 'superscript') {
    html = '<sup>' + html + '</sup>';
  } else if (vertAlign === 'subscript') {
    html = '<sub>' + html + '</sub>';
  }
  if (strike) html = '<s>' + html + '</s>';
  if (underline) html = '<u>' + html + '</u>';
  if (italic) html = '<em>' + html + '</em>';
  if (bold) html = '<strong>' + html + '</strong>';
  if (colorHex.length > 0) {
    html = '<span style="color:' + colorHex + ';">' + html + '</span>';
  }
  return html;
}

function renderWordParagraphXml(
  pInner: string,
  rels: Map<string, string>,
  mediaDataUrls: Map<string, string>,
  plainLines: Array<string>
): string {
  const pPrMatch = /<(?:[A-Za-z0-9_]+:)?pPr\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?pPr>/i.exec(pInner);
  const pPr = pPrMatch ? pPrMatch[1] : '';
  let headingLevel = 0;
  let isQuote = false;
  const styleMatch = /<(?:[A-Za-z0-9_]+:)?pStyle\b[^>]*>/i.exec(pPr);
  if (styleMatch) {
    const styleVal = readXmlAttr(styleMatch[0], 'val').toLowerCase();
    if (styleVal === 'title' || styleVal === '1' || /^heading\s*1$/i.test(styleVal) || styleVal === 'heading1') {
      headingLevel = 1;
    } else if (styleVal === 'subtitle' || styleVal === '2' || /^heading\s*2$/i.test(styleVal) || styleVal === 'heading2') {
      headingLevel = 2;
    } else if (styleVal === '3' || /^heading\s*3$/i.test(styleVal) || styleVal === 'heading3') {
      headingLevel = 3;
    } else if (/^[4-6]$/.test(styleVal) || /^heading\s*[4-9]$/i.test(styleVal)) {
      headingLevel = 4;
    } else if (styleVal.includes('quote')) {
      isQuote = true;
    }
  }
  if (headingLevel === 0) {
    const outlineMatch = /<(?:[A-Za-z0-9_]+:)?outlineLvl\b[^>]*>/i.exec(pPr);
    if (outlineMatch) {
      const lvl = parseInt(readXmlAttr(outlineMatch[0], 'val'), 10);
      if (Number.isFinite(lvl) && lvl >= 0 && lvl <= 3) {
        headingLevel = lvl + 1;
      }
    }
  }

  let alignCss = '';
  const jcMatch = /<(?:[A-Za-z0-9_]+:)?jc\b[^>]*>/i.exec(pPr);
  if (jcMatch) {
    const jc = readXmlAttr(jcMatch[0], 'val').toLowerCase();
    if (jc === 'center') alignCss = 'text-align:center;';
    else if (jc === 'right' || jc === 'end') alignCss = 'text-align:right;';
    else if (jc === 'both' || jc === 'distribute') alignCss = 'text-align:justify;';
  }

  let isListItem = false;
  let listLevel = 0;
  const numPrMatch = /<(?:[A-Za-z0-9_]+:)?numPr\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?numPr>/i.exec(pPr);
  if (numPrMatch) {
    const numIdMatch = /<(?:[A-Za-z0-9_]+:)?numId\b[^>]*>/i.exec(numPrMatch[1]);
    const numIdVal = numIdMatch ? readXmlAttr(numIdMatch[0], 'val') : '1';
    if (numIdVal !== '0') {
      isListItem = true;
      const ilvlMatch = /<(?:[A-Za-z0-9_]+:)?ilvl\b[^>]*>/i.exec(numPrMatch[1]);
      const parsedLvl = ilvlMatch ? parseInt(readXmlAttr(ilvlMatch[0], 'val'), 10) : 0;
      if (Number.isFinite(parsedLvl) && parsedLvl > 0) {
        listLevel = Math.min(6, parsedLvl);
      }
    }
  }

  const children = scanBalancedTopBlocks(pInner, new Set<string>(['r', 'hyperlink', 'ins', 'smartTag', 'sdt']));
  const plainParts: Array<string> = [];
  let inlineHtml = '';
  for (let i = 0; i < children.length; i++) {
    const span = children[i];
    const inner = pInner.slice(span.innerStart, span.innerEnd);
    if (span.name === 'r') {
      inlineHtml += renderWordRunXml(inner, rels, mediaDataUrls, plainParts);
    } else if (span.name === 'hyperlink') {
      const openTag = pInner.slice(span.start, span.openEnd);
      const rid = readXmlAttr(openTag, 'id');
      const relTarget = rid.length > 0 ? (rels.get(rid) ?? '') : '';
      const subRuns = scanBalancedTopBlocks(inner, new Set<string>(['r']));
      let linkInner = '';
      for (let r = 0; r < subRuns.length; r++) {
        linkInner += renderWordRunXml(inner.slice(subRuns[r].innerStart, subRuns[r].innerEnd), rels, mediaDataUrls, plainParts);
      }
      if (linkInner.length > 0) {
        if (relTarget.startsWith('ext:')) {
          const extUrl = relTarget.slice(4);
          inlineHtml += '<span class="rok-link" title="' + escapeHtml(extUrl) + '">' + linkInner + '</span>';
        } else {
          inlineHtml += '<span class="rok-link">' + linkInner + '</span>';
        }
      }
    } else {
      const nestedRuns = scanBalancedTopBlocks(inner, new Set<string>(['r']));
      for (let r = 0; r < nestedRuns.length; r++) {
        inlineHtml += renderWordRunXml(inner.slice(nestedRuns[r].innerStart, nestedRuns[r].innerEnd), rels, mediaDataUrls, plainParts);
      }
    }
  }

  const linePlain = plainParts.join('').trim();
  if (linePlain.length > 0) {
    plainLines.push((isListItem ? '- ' : '') + linePlain);
  }
  if (inlineHtml.length === 0) {
    return '<div class="rok-spacer"></div>';
  }
  const styleAttr = alignCss.length > 0 ? ' style="' + alignCss + '"' : '';
  if (headingLevel >= 1 && headingLevel <= 4) {
    const hTag = 'h' + String(headingLevel);
    return '<' + hTag + styleAttr + '>' + inlineHtml + '</' + hTag + '>';
  }
  if (isQuote) {
    return '<blockquote' + styleAttr + '>' + inlineHtml + '</blockquote>';
  }
  if (isListItem) {
    const padPx = 20 + listLevel * 18;
    return '<div class="rok-li" style="padding-left:' + String(padPx) + 'px;' + alignCss + '">' + inlineHtml + '</div>';
  }
  return '<p' + styleAttr + '>' + inlineHtml + '</p>';
}

function renderWordTableXml(
  tblInner: string,
  rels: Map<string, string>,
  mediaDataUrls: Map<string, string>,
  plainLines: Array<string>
): string {
  const rowSpans = scanBalancedTopBlocks(tblInner, new Set<string>(['tr']));
  if (rowSpans.length === 0) {
    return '';
  }
  let rowsHtml = '';
  for (let r = 0; r < rowSpans.length; r++) {
    const trInner = tblInner.slice(rowSpans[r].innerStart, rowSpans[r].innerEnd);
    const cellSpans = scanBalancedTopBlocks(trInner, new Set<string>(['tc']));
    if (cellSpans.length === 0) {
      continue;
    }
    let cellsHtml = '';
    const rowPlain: Array<string> = [];
    for (let c = 0; c < cellSpans.length; c++) {
      const tcInner = trInner.slice(cellSpans[c].innerStart, cellSpans[c].innerEnd);
      const tcPrMatch = /<(?:[A-Za-z0-9_]+:)?tcPr\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?tcPr>/i.exec(tcInner);
      const tcPr = tcPrMatch ? tcPrMatch[1] : '';
      const vMergeMatch = /<(?:[A-Za-z0-9_]+:)?vMerge\b([^>]*)>/i.exec(tcPr);
      if (vMergeMatch) {
        const vmVal = readXmlAttr(vMergeMatch[0], 'val').toLowerCase();
        if (vmVal !== 'restart') {
          continue;
        }
      }
      let colSpanAttr = '';
      const gridSpanMatch = /<(?:[A-Za-z0-9_]+:)?gridSpan\b[^>]*>/i.exec(tcPr);
      if (gridSpanMatch) {
        const spanNum = parseInt(readXmlAttr(gridSpanMatch[0], 'val'), 10);
        if (Number.isFinite(spanNum) && spanNum > 1 && spanNum <= 50) {
          colSpanAttr = ' colspan="' + String(spanNum) + '"';
        }
      }
      const cellBlocks = scanBalancedTopBlocks(tcInner, new Set<string>(['p', 'tbl']));
      const cellPlainLines: Array<string> = [];
      let cellInnerHtml = '';
      for (let b = 0; b < cellBlocks.length; b++) {
        const blk = cellBlocks[b];
        const blkInner = tcInner.slice(blk.innerStart, blk.innerEnd);
        if (blk.name === 'p') {
          cellInnerHtml += renderWordParagraphXml(blkInner, rels, mediaDataUrls, cellPlainLines);
        } else if (blk.name === 'tbl') {
          cellInnerHtml += renderWordTableXml(blkInner, rels, mediaDataUrls, cellPlainLines);
        }
      }
      rowPlain.push(cellPlainLines.join(' '));
      cellsHtml += '<td' + colSpanAttr + '>' + cellInnerHtml + '</td>';
    }
    if (rowPlain.length > 0) {
      plainLines.push(rowPlain.join('\t'));
    }
    rowsHtml += '<tr>' + cellsHtml + '</tr>';
  }
  return '<div class="rok-table-wrap"><table class="rok-table"><tbody>' + rowsHtml + '</tbody></table></div>';
}

function renderDocx(
  xmlEntries: Map<string, string>,
  mediaDataUrls: Map<string, string>,
  title: string
): RenderedOfficePreview {
  const docXml = xmlEntries.get('word/document.xml') ?? '';
  const relsXml = xmlEntries.get('word/_rels/document.xml.rels') ?? '';
  const rels = parseRelationships(relsXml, 'word');
  const bodyMatch = /<(?:[A-Za-z0-9_]+:)?body\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?body>/i.exec(docXml);
  const bodyXml = bodyMatch ? bodyMatch[1] : docXml;

  const blocks = scanBalancedTopBlocks(bodyXml, new Set<string>(['p', 'tbl', 'sdt']));
  const plainLines: Array<string> = [];
  const htmlParts: Array<string> = [];
  for (let i = 0; i < blocks.length; i++) {
    const blk = blocks[i];
    const inner = bodyXml.slice(blk.innerStart, blk.innerEnd);
    if (blk.name === 'p') {
      htmlParts.push(renderWordParagraphXml(inner, rels, mediaDataUrls, plainLines));
    } else if (blk.name === 'tbl') {
      htmlParts.push(renderWordTableXml(inner, rels, mediaDataUrls, plainLines));
    } else if (blk.name === 'sdt') {
      const contentMatch = /<(?:[A-Za-z0-9_]+:)?sdtContent\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?sdtContent>/i.exec(inner);
      const sdtBody = contentMatch ? contentMatch[1] : inner;
      const subBlocks = scanBalancedTopBlocks(sdtBody, new Set<string>(['p', 'tbl']));
      for (let s = 0; s < subBlocks.length; s++) {
        const sub = subBlocks[s];
        const subInner = sdtBody.slice(sub.innerStart, sub.innerEnd);
        if (sub.name === 'p') {
          htmlParts.push(renderWordParagraphXml(subInner, rels, mediaDataUrls, plainLines));
        } else if (sub.name === 'tbl') {
          htmlParts.push(renderWordTableXml(subInner, rels, mediaDataUrls, plainLines));
        }
      }
    }
  }

  const content = htmlParts.join('');
  const bodyHtml = content.trim().length > 0
    ? content
    : '<p style="opacity:0.65;">' + escapeHtml(title || 'Document') + '</p>';
  return {
    officeKind: 'word',
    plainText: plainLines.join('\n').trim(),
    html: '<!doctype html><html><head><meta charset="utf-8">' + officeStylesheet() +
      '</head><body><div class="rok-office">' + bodyHtml + '</div></body></html>'
  };
}

function excelLettersToColIndex(letters: string): number {
  let idx = 0;
  const up = letters.toUpperCase();
  for (let i = 0; i < up.length; i++) {
    const code = up.charCodeAt(i);
    if (code >= 65 && code <= 90) {
      idx = idx * 26 + (code - 64);
    }
  }
  return Math.max(0, idx - 1);
}

function excelColIndexToLetters(colIdx: number): string {
  let n = colIdx + 1;
  let out = '';
  while (n > 0) {
    const rem = (n - 1) % 26;
    out = String.fromCharCode(65 + rem) + out;
    n = Math.floor((n - 1) / 26);
  }
  return out;
}

function parseExcelSharedStrings(xml: string): Array<string> {
  const result: Array<string> = [];
  if (!xml) {
    return result;
  }
  const withoutRuby = xml.replace(/<(?:[A-Za-z0-9_]+:)?rPh\b[^>]*>[\s\S]*?<\/(?:[A-Za-z0-9_]+:)?rPh>/gi, '');
  const siRe = /<(?:[A-Za-z0-9_]+:)?si\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?si>/gi;
  let m: RegExpExecArray | null = siRe.exec(withoutRuby);
  while (m !== null) {
    const inner = m[1];
    const tRe = /<(?:[A-Za-z0-9_]+:)?t\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?t>/gi;
    const parts: Array<string> = [];
    let tm: RegExpExecArray | null = tRe.exec(inner);
    while (tm !== null) {
      parts.push(decodeXmlEntities(tm[1]));
      tm = tRe.exec(inner);
    }
    result.push(parts.join(''));
    m = siRe.exec(withoutRuby);
  }
  return result;
}

function parseExcelStyles(stylesXml: string): Array<ExcelStyleInfo> {
  const styles: Array<ExcelStyleInfo> = [];
  if (!stylesXml) {
    return styles;
  }
  const customFmt = new Map<number, string>();
  const fmtRe = /<(?:[A-Za-z0-9_]+:)?numFmt\b[^>]*>/gi;
  let fm: RegExpExecArray | null = fmtRe.exec(stylesXml);
  while (fm !== null) {
    const id = parseInt(readXmlAttr(fm[0], 'numFmtId'), 10);
    const code = readXmlAttr(fm[0], 'formatCode');
    if (Number.isFinite(id) && code.length > 0) {
      customFmt.set(id, code);
    }
    fm = fmtRe.exec(stylesXml);
  }

  const xfsMatch = /<(?:[A-Za-z0-9_]+:)?cellXfs\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?cellXfs>/i.exec(stylesXml);
  if (!xfsMatch) {
    return styles;
  }
  const xfRe = /<(?:[A-Za-z0-9_]+:)?xf\b[^>]*(?:\/>|>[\s\S]*?<\/(?:[A-Za-z0-9_]+:)?xf>)/gi;
  let xm: RegExpExecArray | null = xfRe.exec(xfsMatch[1]);
  while (xm !== null) {
    const openEnd = xm[0].indexOf('>');
    const openTag = openEnd >= 0 ? xm[0].slice(0, openEnd + 1) : xm[0];
    const fmtId = parseInt(readXmlAttr(openTag, 'numFmtId'), 10);
    let isDate = (fmtId >= 14 && fmtId <= 22) || (fmtId >= 45 && fmtId <= 47);
    let isPercent = fmtId === 9 || fmtId === 10;
    const code = customFmt.get(fmtId) ?? '';
    if (code.length > 0) {
      const stripped = code.replace(/"[^"]*"/g, '').replace(/\[[^\]]*\]/g, '').toLowerCase();
      if (stripped.includes('%')) {
        isPercent = true;
      } else if (/[ymdhs]/.test(stripped) && !/[#0]/.test(stripped.replace(/[ymdhs\-/:.\s]/g, ''))) {
        isDate = true;
      }
    }
    styles.push({ isDate: isDate, isPercent: isPercent });
    xm = xfRe.exec(xfsMatch[1]);
  }
  return styles;
}

function formatExcelSerialDate(serial: number): string {
  if (!Number.isFinite(serial) || serial < 1 || serial > 2958465) {
    return String(serial);
  }
  const utcDays = Math.floor(serial - 25569);
  const frac = serial - Math.floor(serial);
  const totalSec = Math.round(frac * 86400);
  const dt = new Date(utcDays * 86400 * 1000 + totalSec * 1000);
  if (Number.isNaN(dt.getTime())) {
    return String(serial);
  }
  const y = String(dt.getUTCFullYear());
  const mo = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const d = String(dt.getUTCDate()).padStart(2, '0');
  if (totalSec > 0 && totalSec < 86400) {
    const hh = String(dt.getUTCHours()).padStart(2, '0');
    const mm = String(dt.getUTCMinutes()).padStart(2, '0');
    return y + '-' + mo + '-' + d + ' ' + hh + ':' + mm;
  }
  return y + '-' + mo + '-' + d;
}

function resolveWorkbookSheets(xmlEntries: Map<string, string>): Array<ExcelSheetSpec> {
  const wbXml = xmlEntries.get('xl/workbook.xml') ?? '';
  const rels = parseRelationships(xmlEntries.get('xl/_rels/workbook.xml.rels') ?? '', 'xl');
  const specs: Array<ExcelSheetSpec> = [];
  if (wbXml.length > 0) {
    const sheetRe = /<(?:[A-Za-z0-9_]+:)?sheet\b[^>]*>/gi;
    let m: RegExpExecArray | null = sheetRe.exec(wbXml);
    while (m !== null) {
      const state = readXmlAttr(m[0], 'state').toLowerCase();
      if (state !== 'veryhidden') {
        const name = readXmlAttr(m[0], 'name') || ('Sheet' + String(specs.length + 1));
        const rid = readXmlAttr(m[0], 'id');
        const target = rid.length > 0 ? (rels.get(rid) ?? '') : '';
        if (target.length > 0 && xmlEntries.has(target)) {
          specs.push({ name: name, path: target });
        }
      }
      m = sheetRe.exec(wbXml);
    }
  }
  if (specs.length > 0) {
    return specs;
  }
  const keys: Array<string> = [];
  xmlEntries.forEach((_v: string, k: string) => {
    if (/^xl\/worksheets\/sheet\d+\.xml$/i.test(k)) {
      keys.push(k);
    }
  });
  keys.sort((a: string, b: string): number => {
    const na = parseInt((/sheet(\d+)\.xml/i.exec(a)?.[1]) ?? '0', 10);
    const nb = parseInt((/sheet(\d+)\.xml/i.exec(b)?.[1]) ?? '0', 10);
    return na - nb;
  });
  for (let i = 0; i < keys.length; i++) {
    specs.push({ name: 'Sheet' + String(i + 1), path: keys[i] });
  }
  return specs;
}

function parseExcelMerges(sheetXml: string): Map<string, ExcelMergeSpan> {
  const merges = new Map<string, ExcelMergeSpan>();
  const mcRe = /<(?:[A-Za-z0-9_]+:)?mergeCell\b[^>]*>/gi;
  let m: RegExpExecArray | null = mcRe.exec(sheetXml);
  while (m !== null) {
    const ref = readXmlAttr(m[0], 'ref');
    const rm = /^([A-Za-z]+)(\d+):([A-Za-z]+)(\d+)$/.exec(ref);
    if (rm) {
      const c1 = excelLettersToColIndex(rm[1]);
      const r1 = parseInt(rm[2], 10);
      const c2 = excelLettersToColIndex(rm[3]);
      const r2 = parseInt(rm[4], 10);
      if (r2 >= r1 && c2 >= c1 && (r2 - r1) <= 200 && (c2 - c1) <= 60) {
        for (let r = r1; r <= r2; r++) {
          for (let c = c1; c <= c2; c++) {
            const key = String(r) + ':' + String(c);
            if (r === r1 && c === c1) {
              merges.set(key, { rowSpan: r2 - r1 + 1, colSpan: c2 - c1 + 1, hidden: false });
            } else {
              merges.set(key, { rowSpan: 1, colSpan: 1, hidden: true });
            }
          }
        }
      }
    }
    m = mcRe.exec(sheetXml);
  }
  return merges;
}

function renderXlsx(xmlEntries: Map<string, string>, title: string): RenderedOfficePreview {
  const shared = parseExcelSharedStrings(xmlEntries.get('xl/sharedStrings.xml') ?? '');
  const styles = parseExcelStyles(xmlEntries.get('xl/styles.xml') ?? '');
  const sheets = resolveWorkbookSheets(xmlEntries);
  const MAX_ROWS = 400;
  const MAX_COLS = 52;

  const tabButtons: Array<string> = [];
  const panesHtml: Array<string> = [];
  const plainBlocks: Array<string> = [];

  for (let sIdx = 0; sIdx < sheets.length; sIdx++) {
    const spec = sheets[sIdx];
    const sheetXml = xmlEntries.get(spec.path) ?? '';
    const merges = parseExcelMerges(sheetXml);
    const grid = new Map<number, Map<number, ExcelCellValue>>();
    let maxRow = 0;
    let maxCol = -1;
    let truncated = false;

    const rowRe = /<(?:[A-Za-z0-9_]+:)?row\b([^>]*)>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?row>/gi;
    let autoRow = 0;
    let rm: RegExpExecArray | null = rowRe.exec(sheetXml);
    while (rm !== null) {
      autoRow += 1;
      const rAttr = parseInt(readXmlAttr('<row ' + rm[1] + '>', 'r'), 10);
      const rowNum = Number.isFinite(rAttr) && rAttr > 0 ? rAttr : autoRow;
      if (rowNum > MAX_ROWS) {
        truncated = true;
        break;
      }
      const rowCells = grid.get(rowNum) ?? new Map<number, ExcelCellValue>();
      const cellRe = /<(?:[A-Za-z0-9_]+:)?c\b([^>]*)(?:\/>|>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?c>)/gi;
      let nextCol = 0;
      let cm: RegExpExecArray | null = cellRe.exec(rm[2]);
      while (cm !== null) {
        const cTag = '<c ' + cm[1] + '>';
        const cBody = cm[2] ?? '';
        const ref = readXmlAttr(cTag, 'r');
        const refMatch = /^([A-Za-z]+)\d+$/.exec(ref);
        const colIdx = refMatch ? excelLettersToColIndex(refMatch[1]) : nextCol;
        nextCol = colIdx + 1;
        if (colIdx >= MAX_COLS) {
          truncated = true;
          cm = cellRe.exec(rm[2]);
          continue;
        }
        const cType = readXmlAttr(cTag, 't');
        const styleIdx = parseInt(readXmlAttr(cTag, 's'), 10);
        const styleInfo: ExcelStyleInfo | undefined = Number.isFinite(styleIdx) && styleIdx >= 0 && styleIdx < styles.length
          ? styles[styleIdx]
          : undefined;
        let textVal = '';
        let alignRight = false;
        if (cType === 'inlineStr') {
          const tRe = /<(?:[A-Za-z0-9_]+:)?t\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?t>/gi;
          const parts: Array<string> = [];
          let tm: RegExpExecArray | null = tRe.exec(cBody);
          while (tm !== null) {
            parts.push(decodeXmlEntities(tm[1]));
            tm = tRe.exec(cBody);
          }
          textVal = parts.join('');
        } else {
          const vMatch = /<(?:[A-Za-z0-9_]+:)?v\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?v>/i.exec(cBody);
          const rawV = vMatch ? decodeXmlEntities(vMatch[1].trim()) : '';
          if (cType === 's') {
            const sIndex = parseInt(rawV, 10);
            textVal = Number.isFinite(sIndex) && sIndex >= 0 && sIndex < shared.length ? shared[sIndex] : rawV;
          } else if (cType === 'b') {
            textVal = rawV === '1' || rawV.toLowerCase() === 'true' ? 'TRUE' : 'FALSE';
          } else if (cType === 'str' || cType === 'e') {
            textVal = rawV;
          } else if (rawV.length > 0) {
            const numVal = Number(rawV);
            if (Number.isFinite(numVal)) {
              alignRight = true;
              if (styleInfo && styleInfo.isDate) {
                textVal = formatExcelSerialDate(numVal);
              } else if (styleInfo && styleInfo.isPercent) {
                textVal = (Math.round(numVal * 10000) / 100).toString() + '%';
              } else {
                textVal = Math.abs(numVal) < 1e15 && rawV.includes('.')
                  ? String(Math.round(numVal * 1000000) / 1000000)
                  : rawV;
              }
            } else {
              textVal = rawV;
            }
          }
        }
        if (textVal.length > 0 || merges.has(String(rowNum) + ':' + String(colIdx))) {
          rowCells.set(colIdx, { text: textVal, alignRight: alignRight });
          if (rowNum > maxRow) maxRow = rowNum;
          if (colIdx > maxCol) maxCol = colIdx;
        }
        cm = cellRe.exec(rm[2]);
      }
      if (rowCells.size > 0) {
        grid.set(rowNum, rowCells);
      }
      rm = rowRe.exec(sheetXml);
    }

    tabButtons.push(
      '<button type="button" class="rok-sheet-tab' + (sIdx === 0 ? ' active' : '') +
      '" onclick="rokSwitchSheet(' + String(sIdx) + ')">' + escapeHtml(spec.name) + '</button>'
    );

    if (maxCol < 0 || maxRow <= 0) {
      panesHtml.push(
        '<div class="rok-sheet-pane' + (sIdx === 0 ? ' active' : '') + '" id="rok-pane-' + String(sIdx) + '">' +
        '<p class="rok-note">(' + escapeHtml(spec.name) + ' - empty)</p></div>'
      );
      continue;
    }

    let thead = '<thead><tr><th class="rok-rn">#</th>';
    for (let c = 0; c <= maxCol; c++) {
      thead += '<th>' + excelColIndexToLetters(c) + '</th>';
    }
    thead += '</tr></thead>';

    let tbody = '<tbody>';
    const sheetPlainLines: Array<string> = ['[' + spec.name + ']'];
    for (let r = 1; r <= maxRow; r++) {
      const rowCells = grid.get(r);
      let rowHasAny = rowCells !== undefined && rowCells.size > 0;
      if (!rowHasAny) {
        for (let c = 0; c <= maxCol; c++) {
          if (merges.has(String(r) + ':' + String(c))) {
            rowHasAny = true;
            break;
          }
        }
      }
      if (!rowHasAny && r > 60) {
        continue;
      }
      tbody += '<tr><td class="rok-rn">' + String(r) + '</td>';
      const plainRow: Array<string> = [];
      for (let c = 0; c <= maxCol; c++) {
        const mKey = String(r) + ':' + String(c);
        const span = merges.get(mKey);
        if (span && span.hidden) {
          continue;
        }
        const cell = rowCells ? rowCells.get(c) : undefined;
        const val = cell ? cell.text : '';
        plainRow.push(val);
        let spanAttrs = '';
        if (span) {
          if (span.colSpan > 1) spanAttrs += ' colspan="' + String(span.colSpan) + '"';
          if (span.rowSpan > 1) spanAttrs += ' rowspan="' + String(span.rowSpan) + '"';
        }
        const cls = cell && cell.alignRight ? ' class="num"' : '';
        tbody += '<td' + cls + spanAttrs + '>' + escapeHtml(val) + '</td>';
      }
      if (plainRow.some((v: string): boolean => v.length > 0)) {
        sheetPlainLines.push(plainRow.join('\t'));
      }
      tbody += '</tr>';
    }
    tbody += '</tbody>';
    plainBlocks.push(sheetPlainLines.join('\n'));

    const noteHtml = truncated ? '<p class="rok-note">Showing first ' + String(MAX_ROWS) + ' rows.</p>' : '';
    panesHtml.push(
      '<div class="rok-sheet-pane' + (sIdx === 0 ? ' active' : '') + '" id="rok-pane-' + String(sIdx) + '">' +
      '<table class="rok-grid">' + thead + tbody + '</table>' + noteHtml + '</div>'
    );
  }

  const tabsBar = sheets.length > 1 ? ('<div class="rok-sheet-tabs">' + tabButtons.join('') + '</div>') : '';
  const switchScript = sheets.length > 1
    ? '<script>function rokSwitchSheet(idx){var ts=document.querySelectorAll(".rok-sheet-tab"),ps=document.querySelectorAll(".rok-sheet-pane");for(var i=0;i<ts.length;i++){ts[i].classList.toggle("active",i===idx);}for(var j=0;j<ps.length;j++){ps[j].classList.toggle("active",j===idx);}}</script>'
    : '';
  const bodyContent = panesHtml.length > 0
    ? (tabsBar + panesHtml.join('') + switchScript)
    : ('<div class="rok-office"><p style="opacity:0.65;">' + escapeHtml(title || 'Spreadsheet') + '</p></div>');

  return {
    officeKind: 'excel',
    plainText: plainBlocks.join('\n\n').trim(),
    html: '<!doctype html><html><head><meta charset="utf-8">' + officeStylesheet() +
      '</head><body>' + bodyContent + '</body></html>'
  };
}

function resolveOrderedSlidePaths(xmlEntries: Map<string, string>): Array<string> {
  const presXml = xmlEntries.get('ppt/presentation.xml') ?? '';
  const rels = parseRelationships(xmlEntries.get('ppt/_rels/presentation.xml.rels') ?? '', 'ppt');
  const ordered: Array<string> = [];
  if (presXml.length > 0) {
    const sldIdRe = /<(?:[A-Za-z0-9_]+:)?sldId\b[^>]*>/gi;
    let m: RegExpExecArray | null = sldIdRe.exec(presXml);
    while (m !== null) {
      const rid = readXmlAttr(m[0], 'id');
      const target = rid.length > 0 ? (rels.get(rid) ?? '') : '';
      if (target.length > 0 && xmlEntries.has(target) && !ordered.includes(target)) {
        ordered.push(target);
      }
      m = sldIdRe.exec(presXml);
    }
  }
  if (ordered.length > 0) {
    return ordered;
  }
  xmlEntries.forEach((_v: string, k: string) => {
    if (/^ppt\/slides\/slide\d+\.xml$/i.test(k)) {
      ordered.push(k);
    }
  });
  ordered.sort((a: string, b: string): number => {
    const na = parseInt((/slide(\d+)\.xml/i.exec(a)?.[1]) ?? '0', 10);
    const nb = parseInt((/slide(\d+)\.xml/i.exec(b)?.[1]) ?? '0', 10);
    return na - nb;
  });
  return ordered;
}

function extractDrawingParagraphHtml(pXml: string, plainOut: Array<string>): string {
  const tokenRe = /<(?:[A-Za-z0-9_]+:)?(r|br|fld)\b([^>]*)(?:\/>|>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?\1>)/gi;
  let html = '';
  const parts: Array<string> = [];
  let m: RegExpExecArray | null = tokenRe.exec(pXml);
  while (m !== null) {
    const kind = m[1].toLowerCase();
    const inner = m[3] ?? '';
    if (kind === 'br') {
      html += '<br>';
      parts.push('\n');
    } else {
      const rPrMatch = /<(?:[A-Za-z0-9_]+:)?rPr\b[^>]*>/i.exec(inner);
      const rPrTag = rPrMatch ? rPrMatch[0] : '';
      const bold = readXmlAttr(rPrTag, 'b') === '1' || readXmlAttr(rPrTag, 'b').toLowerCase() === 'true';
      const italic = readXmlAttr(rPrTag, 'i') === '1' || readXmlAttr(rPrTag, 'i').toLowerCase() === 'true';
      const tMatch = /<(?:[A-Za-z0-9_]+:)?t\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?t>/i.exec(inner);
      const txt = tMatch ? decodeXmlEntities(tMatch[1]) : '';
      if (txt.length > 0) {
        parts.push(txt);
        let seg = escapeHtml(txt);
        if (italic) seg = '<em>' + seg + '</em>';
        if (bold) seg = '<strong>' + seg + '</strong>';
        html += seg;
      }
    }
    m = tokenRe.exec(pXml);
  }
  const joined = parts.join('').trim();
  if (joined.length > 0) {
    plainOut.push(joined);
  }
  return html.trim();
}

function renderPptx(
  xmlEntries: Map<string, string>,
  mediaDataUrls: Map<string, string>,
  title: string
): RenderedOfficePreview {
  const slidePaths = resolveOrderedSlidePaths(xmlEntries);
  const slideCards: Array<string> = [];
  const plainSlides: Array<string> = [];

  for (let i = 0; i < slidePaths.length; i++) {
    const slidePath = slidePaths[i];
    const slideXml = xmlEntries.get(slidePath) ?? '';
    const leaf = slidePath.split('/').pop() ?? '';
    const relsPath = 'ppt/slides/_rels/' + leaf + '.rels';
    const rels = parseRelationships(xmlEntries.get(relsPath) ?? '', 'ppt/slides');

    let slideTitle = '';
    let slideSubtitle = '';
    const bodyHtmlParts: Array<string> = [];
    const slidePlainLines: Array<string> = ['[Slide ' + String(i + 1) + ']'];

    // Extract shapes, pictures, and graphicFrame tables
    const shapeRe = /<(?:[A-Za-z0-9_]+:)?(sp|pic|tbl)\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?\1>/gi;
    let sm: RegExpExecArray | null = shapeRe.exec(slideXml);
    while (sm !== null) {
      const kind = sm[1].toLowerCase();
      const inner = sm[2];
      if (kind === 'sp') {
        const phMatch = /<(?:[A-Za-z0-9_]+:)?ph\b[^>]*>/i.exec(inner);
        const phType = phMatch ? readXmlAttr(phMatch[0], 'type').toLowerCase() : '';
        const pRe = /<(?:[A-Za-z0-9_]+:)?p\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?p>/gi;
        let pm: RegExpExecArray | null = pRe.exec(inner);
        while (pm !== null) {
          const pInner = pm[1];
          const pPrMatch = /<(?:[A-Za-z0-9_]+:)?pPr\b[^>]*>/i.exec(pInner);
          const lvlRaw = pPrMatch ? parseInt(readXmlAttr(pPrMatch[0], 'lvl'), 10) : 0;
          const lvl = Number.isFinite(lvlRaw) && lvlRaw > 0 ? Math.min(5, lvlRaw) : 0;
          const pPlain: Array<string> = [];
          const pHtml = extractDrawingParagraphHtml(pInner, pPlain);
          if (pHtml.length > 0) {
            if ((phType === 'title' || phType === 'ctrtitle') && slideTitle.length === 0) {
              slideTitle = pHtml;
              slidePlainLines.push(pPlain.join(' '));
            } else if (phType === 'subtitle' && slideSubtitle.length === 0) {
              slideSubtitle = pHtml;
              slidePlainLines.push(pPlain.join(' '));
            } else {
              const padPx = 20 + lvl * 16;
              bodyHtmlParts.push('<div class="rok-li" style="padding-left:' + String(padPx) + 'px;">' + pHtml + '</div>');
              slidePlainLines.push('- ' + pPlain.join(' '));
            }
          }
          pm = pRe.exec(inner);
        }
      } else if (kind === 'pic') {
        const blipMatch = /<(?:[A-Za-z0-9_]+:)?blip\b[^>]*>/i.exec(inner);
        const rid = blipMatch ? readXmlAttr(blipMatch[0], 'embed') : '';
        const target = rid.length > 0 ? (rels.get(rid) ?? '') : '';
        const dataUrl = target.length > 0 ? (mediaDataUrls.get(target) ?? '') : '';
        if (dataUrl.length > 0) {
          bodyHtmlParts.push('<img src="' + escapeHtml(dataUrl) + '" alt="slide image">');
        }
      } else if (kind === 'tbl') {
        const trRe = /<(?:[A-Za-z0-9_]+:)?tr\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?tr>/gi;
        let rowsHtml = '';
        let trm: RegExpExecArray | null = trRe.exec(inner);
        while (trm !== null) {
          const tcRe = /<(?:[A-Za-z0-9_]+:)?tc\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?tc>/gi;
          let cellsHtml = '';
          const rowPlain: Array<string> = [];
          let tcm: RegExpExecArray | null = tcRe.exec(trm[1]);
          while (tcm !== null) {
            const cellPlain: Array<string> = [];
            const pRe = /<(?:[A-Za-z0-9_]+:)?p\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?p>/gi;
            const cellParas: Array<string> = [];
            let cpm: RegExpExecArray | null = pRe.exec(tcm[1]);
            while (cpm !== null) {
              const ph = extractDrawingParagraphHtml(cpm[1], cellPlain);
              if (ph.length > 0) cellParas.push(ph);
              cpm = pRe.exec(tcm[1]);
            }
            rowPlain.push(cellPlain.join(' '));
            cellsHtml += '<td>' + cellParas.join('<br>') + '</td>';
            tcm = tcRe.exec(trm[1]);
          }
          if (cellsHtml.length > 0) {
            rowsHtml += '<tr>' + cellsHtml + '</tr>';
            slidePlainLines.push(rowPlain.join('\t'));
          }
          trm = trRe.exec(inner);
        }
        if (rowsHtml.length > 0) {
          bodyHtmlParts.push('<div class="rok-table-wrap"><table class="rok-table"><tbody>' + rowsHtml + '</tbody></table></div>');
        }
      }
      sm = shapeRe.exec(slideXml);
    }

    // Optional speaker notes mapped through slide rels
    let notesHtml = '';
    rels.forEach((targetPath: string) => {
      if (notesHtml.length === 0 && targetPath.startsWith('ppt/notesSlides/')) {
        const notesXml = xmlEntries.get(targetPath) ?? '';
        if (notesXml.length > 0) {
          const noteLines: Array<string> = [];
          const spRe = /<(?:[A-Za-z0-9_]+:)?sp\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?sp>/gi;
          let nsm: RegExpExecArray | null = spRe.exec(notesXml);
          while (nsm !== null) {
            const phMatch = /<(?:[A-Za-z0-9_]+:)?ph\b[^>]*>/i.exec(nsm[1]);
            const phType = phMatch ? readXmlAttr(phMatch[0], 'type').toLowerCase() : '';
            if (phType === 'body') {
              const pRe = /<(?:[A-Za-z0-9_]+:)?p\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_]+:)?p>/gi;
              let npm: RegExpExecArray | null = pRe.exec(nsm[1]);
              while (npm !== null) {
                const npPlain: Array<string> = [];
                const npHtml = extractDrawingParagraphHtml(npm[1], npPlain);
                if (npHtml.length > 0) {
                  noteLines.push(npHtml);
                }
                npm = pRe.exec(nsm[1]);
              }
            }
            nsm = spRe.exec(notesXml);
          }
          if (noteLines.length > 0) {
            notesHtml = '<div class="rok-slide-notes">' + noteLines.join('<br>') + '</div>';
          }
        }
      }
    });

    const cardInner =
      '<div class="rok-slide-head"><span>Slide ' + String(i + 1) + ' / ' + String(slidePaths.length) + '</span></div>' +
      (slideTitle.length > 0 ? '<div class="rok-slide-title">' + slideTitle + '</div>' : '') +
      (slideSubtitle.length > 0 ? '<div class="rok-slide-sub">' + slideSubtitle + '</div>' : '') +
      bodyHtmlParts.join('') +
      notesHtml;
    slideCards.push('<section class="rok-slide">' + cardInner + '</section>');
    plainSlides.push(slidePlainLines.join('\n'));
  }

  const bodyHtml = slideCards.length > 0
    ? slideCards.join('')
    : '<p style="opacity:0.65;">' + escapeHtml(title || 'Presentation') + '</p>';

  return {
    officeKind: 'ppt',
    plainText: plainSlides.join('\n\n').trim(),
    html: '<!doctype html><html><head><meta charset="utf-8">' + officeStylesheet() +
      '</head><body><div class="rok-office">' + bodyHtml + '</div></body></html>'
  };
}

export function inferOoxmlKindFromEntries(xmlEntries: Map<string, string>, fallback: OfficeDocKind): OfficeDocKind {
  if (xmlEntries.has('word/document.xml')) return 'word';
  if (xmlEntries.has('xl/workbook.xml')) return 'excel';
  if (xmlEntries.has('ppt/presentation.xml')) return 'ppt';
  let detected: OfficeDocKind = fallback;
  xmlEntries.forEach((_v: string, key: string) => {
    if (detected === '') {
      if (key.startsWith('word/')) detected = 'word';
      else if (key.startsWith('xl/')) detected = 'excel';
      else if (key.startsWith('ppt/')) detected = 'ppt';
    }
  });
  return detected;
}

export function renderOoxmlEntriesToHtml(
  officeKind: OfficeDocKind,
  xmlEntries: Map<string, string>,
  mediaDataUrls: Map<string, string>,
  title: string
): RenderedOfficePreview {
  const effectiveKind = inferOoxmlKindFromEntries(xmlEntries, officeKind);
  if (effectiveKind === 'excel') {
    return renderXlsx(xmlEntries, title);
  }
  if (effectiveKind === 'ppt') {
    return renderPptx(xmlEntries, mediaDataUrls, title);
  }
  return renderDocx(xmlEntries, mediaDataUrls, title);
}
