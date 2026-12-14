import { CoreLogger } from '../store/CoreLogger';
import { url, util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { HostError, HostHttp } from '../network/HostHttp';
import { removeFile, tempName, writeChunk } from '../store/LocalFiles';
import { AttachmentTextPreview, TranscriptAttachment } from '../types/RokTypes';
import { attachmentBasename, attachmentMime } from '../store/FileTypes';
import { Fields, argument, fields, flag, messageOf, num, str } from './Wire';

const CHUNK_BYTES: number = 4 * 1024 * 1024;
const PREVIEW_BYTES: number = 2 * 1024 * 1024;
const HOST_ROUTE: RegExp = /^\/(avatars|local|api|canvas|connect|vnc)\//;

export function remotePosixPath(raw: string): string {
  if (!raw || /^data:/i.test(raw)) return '';
  const input = raw.trim().split(/[?#]/)[0];
  const file = /^file:\/\/(?:localhost)?\//i.test(input);
  if (!file && !/^\/(?!\/)/.test(input)) return workspaceNamePath(raw);
  try {
    if (input.includes('\\') || input.includes('\0')) return '';
    const path = decodeURIComponent(file ? url.URL.parseURL(input).pathname : input);
    return /^\/(?!\/)/.test(path) && !/[\\\0]/.test(path) && (file || !HOST_ROUTE.test(path)) ? path : '';
  } catch { return ''; }
}

function workspaceNamePath(name: string): string {
  return name.trim() && name !== '.' && name !== '..' && !/[/:\\?#\x00-\x1f]/.test(name) ? '/workspace/' + name : '';
}

export function libraryName(ref: TranscriptAttachment): string {
  const raw = ref.url || ref.path || ref.sourcePath || '';
  if (raw.includes('/local/files/content?')) {
    try {
      const target = url.URL.parseURL(raw, 'http://localhost');
      if (target.pathname === '/local/files/content') {
        decodeURIComponent(target.search);
        const name = target.params.get('name');
        if (name) return name;
      }
    } catch { return attachmentBasename(raw) || ref.name; }
  }
  return attachmentBasename(raw) || ref.name;
}
export function libraryError(error: Error, prior: string): Error {
  return prior && ((error instanceof HostError && error.code === 404) || /\b404\b|not found/i.test(error.message)) ? new Error(prior) : error;
}

export function remotePosixPaths(ref: TranscriptAttachment): Array<string> {
  const rawUrl = ref.url ?? '';
  const nonDataUrl = /^data:/i.test(rawUrl) ? '' : rawUrl;
  const rawList: Array<string> = [
    ref.sourcePath ?? '',
    ref.path ?? '',
    nonDataUrl
  ];
  if (!rawList.some((raw: string): boolean => !!raw) && ref.name) rawList.push(workspaceNamePath(ref.name));
  const managed: Array<string> = [];
  const others: Array<string> = [];
  for (let i = 0; i < rawList.length; i++) {
    const p = remotePosixPath(rawList[i]);
    if (p.length === 0 || managed.includes(p) || others.includes(p)) {
      continue;
    }
    if (/\/agents\/[a-f0-9-]+\/attachments\//i.test(p)) {
      managed.push(p);
    } else {
      others.push(p);
    }
  }
  return managed.concat(others);
}

async function callAttachmentRpc(client: HostHttp, method: string, path: string, agentId: string, check: () => void, extra?: Fields): Promise<Object> {
  check();
  const body = argument('path', path);
  if (extra) {
    const keys = Object.keys(extra);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      body[k] = extra[k];
    }
  }
  if (agentId) {
    const withAgent = argument('path', path);
    const bodyKeys = Object.keys(body);
    for (let i = 0; i < bodyKeys.length; i++) {
      const k = bodyKeys[i];
      withAgent[k] = body[k];
    }
    withAgent['agentId'] = agentId;
    if (method === 'readAttachmentText') withAgent['id'] = agentId;
    try {
      return await client.rpc(method, withAgent);
    } catch (err) {
      check();
      if (!/\/agents\/[a-f0-9-]+\/attachments\//i.test(path)) {
        throw err as Error;
      }
    }
  }
  return await client.rpc(method, body);
}

interface Chunk { total: number; offset: number; bytes: Uint8Array; mime: string; name: string; }
interface Buffered { bytes: Uint8Array; total: number; mime: string; name: string; }

async function readChunks(client: HostHttp, agentId: string, path: string, limit: number, partial: boolean,
  check: () => void, consume: (chunk: Chunk) => void): Promise<void> {
  let offset: number = 0; let total: number = -1;
  do {
    check();
    const length = Math.min(CHUNK_BYTES, (total < 0 ? limit : Math.min(total, limit)) - offset);
    const extra: Record<string, Object> = { 'offset': offset, 'length': length };
    const reply = fields(await callAttachmentRpc(client, 'readAttachmentChunk', path, agentId, check, extra)); check();
    const size = num(reply['totalSize'], -1); const encoded = str(reply['bytesBase64']);
    if (!Number.isSafeInteger(size) || size < 0 || (!partial && size > limit) || (total >= 0 && size !== total)) throw new Error('Invalid attachment size');
    total = size;
    const remaining = Math.min(length, total - offset);
    if (typeof reply['bytesBase64'] !== 'string' || encoded.length > 4 * Math.ceil(remaining / 3)) throw new Error('Invalid attachment chunk');
    const bytes = encoded ? new util.Base64Helper().decodeSync(encoded) : new Uint8Array(0);
    if ((!bytes.length && remaining > 0) || bytes.length > remaining) throw new Error('Incomplete attachment');
    const chunk: Chunk = { total: total, offset: offset, bytes: bytes, mime: str(reply['mime']), name: str(reply['resolvedName']) };
    consume(chunk); offset += bytes.length;
  } while (offset < Math.min(total, limit));
}

async function buffered(client: HostHttp, agentId: string, path: string, limit: number, partial: boolean, check: () => void): Promise<Buffered> {
  const result: Buffered = { bytes: new Uint8Array(0), total: 0, mime: '', name: '' };
  await readChunks(client, agentId, path, limit, partial, check, (chunk: Chunk): void => {
    if (chunk.offset === 0) {
      result.total = chunk.total; result.mime = chunk.mime; result.name = chunk.name;
      result.bytes = new Uint8Array(Math.min(limit, chunk.total));
    }
    result.bytes.set(chunk.bytes, chunk.offset);
  });
  return result;
}

export async function rpcDataUrl(client: HostHttp, agentId: string, path: string, check: () => void): Promise<string> {
  const mime = attachmentMime(path);
  if (!mime || mime.startsWith('image/')) {
    check();
    const body = argument('path', path); body['rendition'] = 'original';
    try {
      const url = str(fields(await client.rpc('readAttachmentImage', body))['dataUrl']);
      if (/^data:/i.test(url)) return url;
    } catch (error) { CoreLogger.warn('AttachmentTransfer', 'rpcDataUrl', error as Error); }
  }
  const data = await buffered(client, agentId, path, 15 * 1024 * 1024, false, check);
  return data.total ? 'data:' + (data.mime || attachmentMime(data.name) || mime || 'application/octet-stream') + ';base64,' +
    new util.Base64Helper().encodeToStringSync(data.bytes) : '';
}

export async function downloadChunks(client: HostHttp, agentId: string, path: string, directory: string, name: string, check: () => void, fallbackMime: string = ''): Promise<string> {
  let dest: string = ''; let file: fileIo.File | undefined = undefined;
  try {
    try {
      await readChunks(client, agentId, path, 200 * 1024 * 1024, false, check, (chunk: Chunk): void => {
        if (!file) {
          const preferredName = (chunk.name && /\.[A-Za-z0-9]{1,10}$/.test(chunk.name))
            ? chunk.name
            : (name || chunk.name);
          dest = tempName(directory, preferredName, chunk.mime || fallbackMime);
          file = fileIo.openSync(dest, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC | fileIo.OpenMode.NOFOLLOW);
        }
        writeChunk(file.fd, chunk.bytes.buffer.slice(chunk.bytes.byteOffset, chunk.bytes.byteOffset + chunk.bytes.byteLength) as ArrayBuffer);
      });
      check();
    } finally { if (file) fileIo.closeSync(file); }
    return dest;
  } catch (error) { if (dest) removeFile(dest); throw error as Error; }
}

const CODE_EXT_RE: RegExp = /\.(?:py|pyw|pyi|ts|tsx|mts|cts|ets|js|jsx|mjs|cjs|sh|bash|zsh|fish|ps1|bat|cmd|xml|svg|css|scss|sass|less|ya?ml|toml|sql|go|rs|java|kt|kts|swift|c|h|cc|cpp|cxx|hpp|hh|cs|m|mm|rb|php|lua|dart|diff|patch|mk|cmake|ini|cfg|conf|env|properties|tf|hcl|vue|svelte|gradle)$/i;
const SPECIAL_CODE_FILE_RE: RegExp = /^(?:dockerfile(?:\..+)?|makefile|gnumakefile|cmakelists\.txt|\.gitignore|\.dockerignore|\.env(?:\..+)?|gemfile|rakefile|podfile)$/i;

export function isTextAttachment(name: string, mime: string): boolean {
  const leaf = attachmentBasename(name);
  return /^text\/|\b(json|xml|javascript|typescript|python|xhtml|yaml|sql|x-sh)\b/i.test(mime) ||
    /\.(x?html?|md|markdown|mdx|txt|csv|tsv|jsonc?|json5|ndjson|log)$/i.test(leaf) ||
    CODE_EXT_RE.test(leaf) ||
    SPECIAL_CODE_FILE_RE.test(leaf);
}

interface TextPart { bytes: Uint8Array; size: number; truncated: boolean; }
export async function readTextPart(client: HostHttp, agentId: string, path: string, ref: TranscriptAttachment, check: () => void): Promise<TextPart | null> {
  const isManaged = /\/agents\/[a-f0-9-]+\/attachments\//i.test(path);
  const extra = argument('sourcePath', isManaged ? path : (ref.sourcePath || path));
  extra['name'] = ref.name || attachmentBasename(path);
  const reply = fields(await callAttachmentRpc(client, 'readAttachmentText', path, agentId, check, extra)); check();
  if (reply['error']) throw new Error(str(reply['error'], 'Cannot read attachment text'));
  if (typeof reply['text'] !== 'string') return null;
  const bytes = new util.TextEncoder().encodeInto(str(reply['text']));
  const size = num(reply['bytes'] ?? reply['sizeBytes'], bytes.length);
  const part: TextPart = { bytes: bytes, size: size, truncated: flag(reply['truncated']) || size > bytes.length };
  return part;
}

// The display name can be an extension-less title (managed attachments keep a hash file name and an alt
// title), so the file names in the paths decide when the title does not.
function previewKindOf(names: Array<string>, mime: string): string {
  let kind = previewKind(names[0], mime);
  for (let i = 1; i < names.length && kind === 'text'; i++) {
    if (names[i]) kind = previewKind(names[i], '');
  }
  return kind;
}

function previewKind(name: string, mime: string): string {
  const leaf = attachmentBasename(name) || name;
  if (/\.(html?|xhtml)$/i.test(leaf) || mime.includes('text/html')) return 'html';
  if (/\.(md|markdown|mdx)$/i.test(leaf) || mime.includes('text/markdown')) return 'markdown';
  if (/\.(json|jsonc|json5|ndjson)$/i.test(leaf) || mime.includes('application/json')) return 'json';
  if (/\.(csv|tsv)$/i.test(leaf) || /text\/csv|tab-separated/.test(mime)) return 'csv';
  if (CODE_EXT_RE.test(leaf) || SPECIAL_CODE_FILE_RE.test(leaf) ||
    /\b(javascript|typescript|python|xml|yaml|sql|x-sh|shellscript)\b/i.test(mime)) return 'code';
  return 'text';
}

function finishPreview(result: AttachmentTextPreview, bytes: Uint8Array, size: number, truncated: boolean = false): AttachmentTextPreview {
  result.sizeBytes = Math.max(size, bytes.length); result.truncated = truncated || result.sizeBytes > PREVIEW_BYTES;
  result.text = util.TextDecoder.create('utf-8').decodeToString(bytes.subarray(0, PREVIEW_BYTES));
  if (result.kind === 'json' && result.text.length > 0 && result.text.length <= 512 * 1024) {
    try { result.text = JSON.stringify(JSON.parse(result.text) as Object, null, 2); } catch (error) { CoreLogger.warn('AttachmentTransfer', 'finishPreview', 'Invalid payload'); }
  }
  result.ok = true; return result;
}

export async function textPreview(client: HostHttp, agentId: string, ref: TranscriptAttachment, check: () => void): Promise<AttachmentTextPreview> {
  const raw = ref.url || ref.path || ref.sourcePath || '';
  const candidatePaths = remotePosixPaths(ref);
  const primaryPath = candidatePaths.length > 0 ? candidatePaths[0] : '';
  const title = ref.name || attachmentBasename(primaryPath || raw) || 'attachment';
  const inline = /^data:([^,]*),/i.exec(raw);
  const mime = ref.mimeType || (inline ? inline[1].split(';')[0] : '') || attachmentMime(title) || attachmentMime(primaryPath) || 'text/plain';
  const result: AttachmentTextPreview = { ok: false, kind: previewKindOf([title].concat(candidatePaths.map((p: string): string => attachmentBasename(p))), mime), title: title, mimeType: mime, text: '', sizeBytes: 0, truncated: false, error: '' };
  let failure: string = '';
  try {
    if (inline) {
      const body = raw.slice(inline[0].length);
      const bytes = /;base64$/i.test(inline[1]) ? new util.Base64Helper().decodeSync(body) : new util.TextEncoder().encodeInto(decodeURIComponent(body));
      return finishPreview(result, bytes, bytes.length);
    }
    if (candidatePaths.length > 0 && typeof client.rpc === 'function') {
      for (let i = 0; i < candidatePaths.length; i++) {
        const candidate = candidatePaths[i];
        try {
          const part = await readTextPart(client, agentId, candidate, ref, check); check();
          if (part) return finishPreview(result, part.bytes, part.size, part.truncated);
        } catch (error) { check(); if (!failure) failure = messageOf(error as Error); }
        try {
          const data = await buffered(client, agentId, candidate, PREVIEW_BYTES, true, check); check();
          return finishPreview(result, data.bytes, data.total);
        } catch (error) { check(); if (!failure) failure = messageOf(error as Error); }
      }
    }
    check();
    const name = libraryName(ref) || title;
    if (!agentId) throw new Error(failure || 'Missing attachment agent');
    const response = await client.raw('/local/files/content?agentId=' + encodeURIComponent(agentId) + '&name=' + encodeURIComponent(name), http.RequestMethod.GET, undefined, 45000, '', true);
    check(); const rawBytes = response.result;
    if (!(rawBytes instanceof ArrayBuffer) && !(rawBytes instanceof Uint8Array)) throw new Error('Invalid attachment content');
    const bytes = rawBytes instanceof Uint8Array ? rawBytes : new Uint8Array(rawBytes);
    return finishPreview(result, bytes, bytes.length);
  } catch (error) { result.error = messageOf(libraryError(error as Error, failure)); return result; }
}
