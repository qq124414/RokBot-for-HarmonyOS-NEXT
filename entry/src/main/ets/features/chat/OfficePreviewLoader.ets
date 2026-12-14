import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { attachmentMime, RokTaskPool } from '@rokbot/core';
import {
  detectOfficeDocumentKind,
  OfficeDocKind,
  renderOoxmlEntriesToHtml
} from '../../components/common/RokOfficeHtmlRenderer';

export interface OfficeFileLoadResult {
  ok: boolean;
  isZipContainer: boolean;
  officeKind: OfficeDocKind;
  html: string;
  plainText: string;
  sizeBytes: number;
  error: string;
}

const MAX_XML_TOTAL_BYTES: number = 16 * 1024 * 1024;
const MAX_MEDIA_TOTAL_BYTES: number = 12 * 1024 * 1024;
const MAX_SINGLE_MEDIA_BYTES: number = 4 * 1024 * 1024;

interface ExtractCollectorState {
  xmlBytesUsed: number;
  mediaBytesUsed: number;
}

function readZipSignatureAndSize(localPath: string): [boolean, number] {
  let file: fileIo.File | undefined = undefined;
  try {
    file = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
    const size = fileIo.statSync(file.fd).size;
    if (size < 4) {
      return [false, size];
    }
    const header = new ArrayBuffer(4);
    const read = fileIo.readSync(file.fd, header);
    if (read < 4) {
      return [false, size];
    }
    const sig = new Uint8Array(header);
    const isZip = sig[0] === 0x50 && sig[1] === 0x4B &&
      ((sig[2] === 0x03 && sig[3] === 0x04) || (sig[2] === 0x05 && sig[3] === 0x06));
    return [isZip, size];
  } catch {
    return [false, 0];
  } finally {
    if (file !== undefined) {
      try { fileIo.closeSync(file); } catch {}
    }
  }
}

function readLocalBytes(path: string, maxBytes: number): Uint8Array | null {
  let file: fileIo.File | undefined = undefined;
  try {
    file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    const size = fileIo.statSync(file.fd).size;
    if (size <= 0 || size > maxBytes) {
      return null;
    }
    const buf = new ArrayBuffer(size);
    const count = fileIo.readSync(file.fd, buf);
    if (count <= 0) {
      return null;
    }
    return new Uint8Array(buf, 0, count);
  } catch {
    return null;
  } finally {
    if (file !== undefined) {
      try { fileIo.closeSync(file); } catch {}
    }
  }
}

function removeDirRecursiveQuietly(dirPath: string): void {
  try {
    const names = fileIo.listFileSync(dirPath);
    for (let i = 0; i < names.length; i++) {
      const child = dirPath + '/' + names[i];
      try {
        const st = fileIo.statSync(child);
        if (st.isDirectory()) {
          removeDirRecursiveQuietly(child);
        } else {
          fileIo.unlinkSync(child);
        }
      } catch {}
    }
    fileIo.rmdirSync(dirPath);
  } catch {}
}

async function collectExtractedOoxmlTree(
  rootDir: string,
  relPrefix: string,
  xmlEntries: Map<string, string>,
  mediaDataUrls: Map<string, string>,
  budget: ExtractCollectorState
): Promise<void> {
  let names: Array<string> = [];
  try {
    names = fileIo.listFileSync(relPrefix.length > 0 ? (rootDir + '/' + relPrefix) : rootDir);
  } catch {
    return;
  }
  const decoder = util.TextDecoder.create('utf-8');
  for (let i = 0; i < names.length; i++) {
    const entryName = names[i];
    if (entryName === '.' || entryName === '..') {
      continue;
    }
    const relPath = relPrefix.length > 0 ? (relPrefix + '/' + entryName) : entryName;
    const fullPath = rootDir + '/' + relPath;
    let isDir = false;
    let size = 0;
    try {
      const st = fileIo.statSync(fullPath);
      isDir = st.isDirectory();
      size = st.size;
    } catch {
      continue;
    }
    if (isDir) {
      await collectExtractedOoxmlTree(rootDir, relPath, xmlEntries, mediaDataUrls, budget);
      continue;
    }
    const lowerRel = relPath.toLowerCase();
    if (lowerRel.endsWith('.xml') || lowerRel.endsWith('.rels')) {
      if (size > 0 && budget.xmlBytesUsed + size <= MAX_XML_TOTAL_BYTES) {
        const bytes = readLocalBytes(fullPath, MAX_XML_TOTAL_BYTES - budget.xmlBytesUsed);
        if (bytes !== null) {
          budget.xmlBytesUsed += bytes.byteLength;
          xmlEntries.set(relPath, decoder.decodeToString(bytes));
        }
      }
    } else if (
      (lowerRel.startsWith('word/media/') || lowerRel.startsWith('xl/media/') || lowerRel.startsWith('ppt/media/')) &&
      /\.(?:png|jpe?g|gif|webp|bmp|svg)$/i.test(lowerRel)
    ) {
      if (size > 0 && size <= MAX_SINGLE_MEDIA_BYTES && budget.mediaBytesUsed + size <= MAX_MEDIA_TOTAL_BYTES) {
        const bytes = readLocalBytes(fullPath, MAX_SINGLE_MEDIA_BYTES);
        if (bytes !== null) {
          budget.mediaBytesUsed += bytes.byteLength;
          const imgMime = attachmentMime(entryName) || 'image/png';
          const b64 = await RokTaskPool.encodeBase64Async(bytes);
          mediaDataUrls.set(relPath, 'data:' + imgMime + ';base64,' + b64);
        }
      }
    }
  }
}

export async function loadOfficeHtmlPreviewFromLocalFile(
  ctx: common.Context,
  localPath: string,
  title: string,
  mimeType: string
): Promise<OfficeFileLoadResult> {
  const detectedKind = detectOfficeDocumentKind(title || localPath, mimeType);
  const probe = readZipSignatureAndSize(localPath);
  const isZip = probe[0];
  const fileSize = probe[1];
  if (!isZip) {
    return {
      ok: false,
      isZipContainer: false,
      officeKind: detectedKind,
      html: '',
      plainText: '',
      sizeBytes: fileSize,
      error: ''
    };
  }

  const extractDir = ctx.cacheDir + '/rok_office_' + util.generateRandomUUID(true);
  try {
    try { fileIo.mkdirSync(extractDir, true); } catch {}
    await zlib.decompressFile(localPath, extractDir);
    const xmlEntries = new Map<string, string>();
    const mediaDataUrls = new Map<string, string>();
    const budget: ExtractCollectorState = { xmlBytesUsed: 0, mediaBytesUsed: 0 };
    await collectExtractedOoxmlTree(extractDir, '', xmlEntries, mediaDataUrls, budget);
    if (xmlEntries.size === 0) {
      return {
        ok: false,
        isZipContainer: true,
        officeKind: detectedKind,
        html: '',
        plainText: '',
        sizeBytes: fileSize,
        error: 'Empty OOXML archive'
      };
    }
    const rendered = renderOoxmlEntriesToHtml(detectedKind, xmlEntries, mediaDataUrls, title);
    return {
      ok: true,
      isZipContainer: true,
      officeKind: rendered.officeKind,
      html: rendered.html,
      plainText: rendered.plainText,
      sizeBytes: fileSize,
      error: ''
    };
  } catch (err) {
    return {
      ok: false,
      isZipContainer: true,
      officeKind: detectedKind,
      html: '',
      plainText: '',
      sizeBytes: fileSize,
      error: (err as Error).message || 'Failed to parse Office document'
    };
  } finally {
    removeDirRecursiveQuietly(extractDir);
  }
}
