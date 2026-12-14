import { uniformTypeDescriptor } from '@kit.ArkData';

const extensions: Record<string, string> = {
  'image/png': 'png', 'image/jpeg': 'jpg jpeg jfif', 'image/webp': 'webp', 'image/gif': 'gif', 'image/bmp': 'bmp',
  'image/svg+xml': 'svg', 'image/heic': 'heic', 'image/heif': 'heif', 'image/avif': 'avif', 'image/x-icon': 'ico', 'image/tiff': 'tif tiff',
  'application/pdf': 'pdf', 'application/msword': 'doc dot wps', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx',
  'application/vnd.ms-word.document.macroenabled.12': 'docm', 'application/vnd.openxmlformats-officedocument.wordprocessingml.template': 'dotx',
  'application/vnd.ms-excel': 'xls xlt et', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx',
  'application/vnd.ms-excel.sheet.macroenabled.12': 'xlsm', 'application/vnd.openxmlformats-officedocument.spreadsheetml.template': 'xltx',
  'application/vnd.ms-powerpoint': 'ppt pps pot dps', 'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'pptx',
  'application/vnd.ms-powerpoint.presentation.macroenabled.12': 'pptm', 'application/vnd.openxmlformats-officedocument.presentationml.slideshow': 'ppsx',
  'application/vnd.oasis.opendocument.text': 'odt', 'application/vnd.oasis.opendocument.spreadsheet': 'ods', 'application/vnd.oasis.opendocument.presentation': 'odp',
  'application/rtf': 'rtf', 'application/xml': 'xml', 'application/json': 'json', 'application/zip': 'zip', 'application/gzip': 'gz tgz',
  'application/xhtml+xml': 'xhtml', 'text/html': 'html htm', 'text/csv': 'csv', 'text/tab-separated-values': 'tsv',
  'text/plain': 'txt md markdown mdx yaml yml toml ini py js mjs ts tsx jsx sh sql css log',
  'video/mp4': 'mp4 m4v', 'video/webm': 'webm', 'video/quicktime': 'mov', 'audio/mpeg': 'mp3', 'audio/wav': 'wav',
  'audio/mp4': 'm4a', 'audio/aac': 'aac', 'audio/ogg': 'ogg oga opus', 'audio/flac': 'flac'
};
const mimeByExt = new Map<string, string>();
const extByMime = new Map<string, string>();
for (const mime of Object.keys(extensions)) {
  const names = extensions[mime].split(' ');
  extByMime.set(mime, '.' + names[0]);
  for (const name of names) mimeByExt.set('.' + name, mime);
}
extByMime.set('text/markdown', '.md'); extByMime.set('text/xml', '.xml'); extByMime.set('image/jpg', '.jpg');
extByMime.set('audio/x-wav', '.wav'); extByMime.set('audio/mp4a-latm', '.m4a');

export function leafName(path: string, fallback: string = 'file'): string { return path.split(/[\\/]/).pop() || fallback; }
export function attachmentBasename(path: string): string {
  if (/^data:/i.test(path)) return '';
  const leaf = leafName(path.split(/[?#]/)[0], '');
  try { return leafName(decodeURIComponent(leaf), ''); } catch { return leaf; }
}
export function attachmentMime(name: string): string {
  const match = /\.[a-z0-9]+$/i.exec(name.split(/[?#]/)[0]);
  if (!match) return '';
  const ext = match[0].toLowerCase();
  try {
    const id = uniformTypeDescriptor?.getUniformDataTypeByFilenameExtension?.(ext);
    if (id) {
      const mime = (uniformTypeDescriptor.getTypeDescriptor(id)?.mimeTypes?.[0] ?? '').split(';')[0].trim().toLowerCase();
      if ((ext === '.md' || ext === '.markdown') && (!mime || mime === 'text/plain')) return 'text/markdown';
      if (ext === '.m4a' && (id === 'general.mpeg-4-audio' || mime === 'audio/x-m4a' || mime === 'audio/mp4a-latm')) return 'audio/mp4';
      if (mime) return mime;
    }
  } catch {}
  return mimeByExt.get(ext) ?? '';
}
export function extensionForMime(mime: string): string {
  const clean = mime.split(';')[0].trim().toLowerCase();
  if (!clean) return '';
  const canonical = extByMime.get(clean);
  try {
    const id = uniformTypeDescriptor?.getUniformDataTypeByMIMEType?.(clean);
    const ext = id ? uniformTypeDescriptor.getTypeDescriptor(id)?.filenameExtensions?.[0] ?? '' : '';
    if (/^\.[a-z0-9]{1,10}$/i.test(ext)) return canonical ?? ext.toLowerCase();
  } catch {}
  return canonical ?? '';
}
