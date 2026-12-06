import { constants } from 'node:fs';
import { open, realpath } from 'node:fs/promises';
import { basename, extname, join, resolve, sep } from 'node:path';
import { check, HttpError } from '../server/security.mjs';
import { validateAgentId } from '../server/library.mjs';

const CHUNK = 4 * 1024 * 1024, PREVIEW = 2 * 1024 * 1024, MAX = 200 * 1024 * 1024;
const mimeTypes = new Map(Object.entries({
  '.html': 'text/html', '.htm': 'text/html', '.xhtml': 'text/html', '.md': 'text/markdown',
  '.txt': 'text/plain', '.json': 'application/json', '.csv': 'text/csv', '.tsv': 'text/tab-separated-values', '.xml': 'application/xml',
  '.css': 'text/css', '.js': 'text/javascript', '.mjs': 'text/javascript', '.ts': 'text/typescript', '.tsx': 'text/typescript',
  '.ets': 'text/plain', '.py': 'text/x-python', '.sh': 'text/x-shellscript', '.yaml': 'text/yaml', '.yml': 'text/yaml',
  '.toml': 'text/plain', '.sql': 'text/x-sql', '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp',
  '.gif': 'image/gif', '.svg': 'image/svg+xml', '.pdf': 'application/pdf', '.mp4': 'video/mp4',
}));

function workspacePath(rawPath, root) {
  if (typeof rawPath !== 'string' || !rawPath || rawPath.startsWith(root + sep)) return null;
  const trimmed = rawPath.trim().replace(/^(?:\.\/)+/, '');
  if (!trimmed) return null;
  let candidate;
  if (!trimmed.includes('/')) candidate = `/workspace/${trimmed}`;
  else if (/^\/(?:workspace|tmp|home|root)(?:\/|$)/.test(trimmed)) candidate = trimmed;
  else if (/^(?:workspace|tmp|home|root)\//.test(trimmed)) candidate = `/${trimmed}`;
  else if (!trimmed.startsWith('/')) candidate = `/workspace/${trimmed}`;
  else return null;
  check(
    candidate.length <= 4096 &&
      !/[\\\x00-\x1f\x7f]/.test(candidate) &&
      candidate.slice(1).split('/').every(part => part && !part.startsWith('.') && Buffer.byteLength(part) <= 255),
    400,
    'Invalid workspace file path',
  );
  return candidate;
}

async function localRange(root, agentId, relativePath, offset, length) {
  const base = await realpath(root), path = join(base, 'agents', agentId, relativePath);
  try {
    check(await realpath(path) === path, 403, 'Attachment must stay inside this Bot’s directory');
    const file = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const stat = await file.stat();
      check(stat.nlink === 1, 403, 'Refusing linked attachment');
      check(stat.isFile(), 400, 'Not a regular attachment');
      check(stat.size <= MAX, 413, 'Attachment exceeds 200 MiB');
      const bytes = Buffer.alloc(Math.max(0, Math.min(length, stat.size - offset)));
      const { bytesRead } = await file.read(bytes, 0, bytes.length, offset);
      return { totalSize: stat.size, bytes: bytes.subarray(0, bytesRead) };
    } finally { await file.close(); }
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    return null;
  }
}

function isMissingAttachmentError(error) {
  if (!error) return false;
  if (error.code === 'ENOENT' || error.status === 404) return true;
  return /\b(?:not found|ENOENT|no such file|does not exist)\b/i.test(String(error.message ?? ''));
}

export function withWorkspaceAttachments(api, { root, getBox, createContext }) {
  root = resolve(root);
  async function read(args, text) {
    const original = () => (text ? api.readAttachmentText(args) : api.readAttachmentChunk(args));
    const rawAgentId = args?.agentId || args?.id;
    if (!rawAgentId) return original();
    const agentId = validateAgentId(rawAgentId);
    const raw = args.path || args.sourcePath || args.name;
    const owned = join(root, 'agents', agentId, 'attachments') + sep;
    const managedName = typeof raw === 'string' && raw.startsWith(owned) ? raw.slice(owned.length) : null;
    if (managedName != null) {
      check(managedName && basename(managedName) === managedName, 400, 'Invalid attachment path');
      // Managed Host attachments (used by Desktop/Web/iOS/Android/HarmonyOS SendToUser, including videoPlayback)
      // delegate to the original core handler first so non-HarmonyOS behavior stays 100% byte-identical.
      try {
        const coreResult = await original();
        if (coreResult != null) return coreResult;
      } catch (error) {
        if (!isMissingAttachmentError(error)) throw error;
      }
    }
    const primary = workspacePath(managedName ?? raw, root);
    if (!primary) return original();
    const path = workspacePath(args.sourcePath, root) ?? primary;
    const name = basename(path);
    const offset = text ? 0 : args.offset, length = text ? PREVIEW : args.length;
    check(Number.isSafeInteger(offset) && offset >= 0 && Number.isSafeInteger(length) && length >= 0 && length <= CHUNK, 400, 'Invalid attachment range');
    let part = await localRange(root, agentId, join('attachments', basename(primary)), offset, length);
    if (!part && path.startsWith('/workspace/')) part = await localRange(root, agentId, path.slice(1), offset, length);
    if (!part) part = await localRange(root, agentId, join('library', name), offset, length);
    if (!part) {
      const box = await Promise.resolve(getBox(agentId));
      check(box, 404, `Attachment not found. Attach ${path} with SendToUser or connect this Bot’s Box.`);
      const [ctx, cancel] = createContext().withCancel();
      const timer = setTimeout(() => cancel(new Error('Box attachment read timed out')), 25000);
      try {
        if (typeof box.readWorkspaceRange === 'function') {
          part = await box.readWorkspaceRange(ctx, agentId, path, offset, length, MAX);
        } else {
          const data = await box.downloadFile(ctx, agentId, path, { maxBytes: MAX });
          check(data instanceof Uint8Array && data.byteLength <= MAX, 413, 'Invalid or oversized Box attachment');
          part = { totalSize: data.byteLength, bytes: data.subarray(offset, offset + length) };
        }
      } catch (error) {
        if (error instanceof HttpError) throw error;
        if (error.code === 'ENOENT') throw new HttpError(404, 'Box attachment not found');
        throw new Error(`Cannot read ${path} from this Bot’s Box. Check the path or attach the file with SendToUser.`, { cause: error });
      } finally {
        clearTimeout(timer);
        cancel();
      }
    }
    const bytes = Buffer.from(part.bytes), mime = mimeTypes.get(extname(name).toLowerCase());
    if (text) return { kind: 'text', text: bytes.toString('utf8'), bytes: part.totalSize, truncated: bytes.length < part.totalSize };
    return { totalSize: part.totalSize, bytesBase64: bytes.toString('base64'), resolvedName: name, ...(mime ? { mime } : {}) };
  }
  return { ...api, readAttachmentText: args => read(args, true), readAttachmentChunk: args => read(args, false) };
}
