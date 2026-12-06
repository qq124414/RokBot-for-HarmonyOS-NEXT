import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { atomicWriteAsync, extensionForMime } from '@rokbot/core';

type HostBinaryFetcher = (src: string) => Promise<ArrayBuffer>;

let hostBinaryFetcher: HostBinaryFetcher | null = null;
let diskCacheDir: string = '';
const resolvedUriMemoryCache: Map<string, string> = new Map<string, string>();
const inflightUriLoads: Map<string, Promise<string>> = new Map<string, Promise<string>>();

function sniffImageMime(bytes: Uint8Array): string {
  if (bytes.byteLength >= 4) {
    try {
      const buf = bytes.byteLength === bytes.buffer.byteLength
        ? (bytes.buffer as ArrayBuffer)
        : bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      const src = image.createImageSource(buf);
      try {
        const mime = (src.getImageInfoSync()?.mimeType ?? '').split(';')[0].trim().toLowerCase();
        if (mime.startsWith('image/')) {
          return mime;
        }
      } finally {
        void src.release();
      }
    } catch {}
  }
  if (bytes.byteLength >= 2 && bytes[0] === 0xff && bytes[1] === 0xd8) return 'image/jpeg';
  if (bytes.byteLength >= 4 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) return 'image/png';
  if (bytes.byteLength >= 12 && bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[8] === 0x57 && bytes[9] === 0x45) return 'image/webp';
  if (bytes.byteLength >= 4 && bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46) return 'image/gif';
  return 'image/png';
}

function cacheFileStem(rawKey: string): string {
  if (diskCacheDir.length === 0 || rawKey.length === 0) {
    return '';
  }
  let h1 = 0x811c9dc5;
  let h2 = 5381;
  for (let i = 0; i < rawKey.length; i++) {
    const ch = rawKey.charCodeAt(i);
    h1 = Math.imul(h1 ^ ch, 0x01000193) >>> 0;
    h2 = (((h2 << 5) + h2) ^ ch) >>> 0;
  }
  return diskCacheDir + '/img_' + h1.toString(16) + '_' + h2.toString(16) + '_' + String(rawKey.length);
}

const KNOWN_IMAGE_EXTS: Array<string> = ['.webp', '.png', '.jpg', '.gif', '.heic', '.heif', '.avif', '.bmp', '.svg'];

function lookupDiskCachedUri(rawKey: string): string {
  const stem = cacheFileStem(rawKey);
  if (stem.length === 0) {
    return '';
  }
  for (let i = 0; i < KNOWN_IMAGE_EXTS.length; i++) {
    const candidate = stem + KNOWN_IMAGE_EXTS[i];
    try {
      if (fileIo.accessSync(candidate) && fileIo.statSync(candidate).size > 0) {
        return fileUri.getUriFromPath(candidate);
      }
    } catch {}
  }
  return '';
}

function rememberResolvedUri(key: string, uri: string): void {
  if (key.length === 0 || uri.length === 0) {
    return;
  }
  if (!resolvedUriMemoryCache.has(key) && resolvedUriMemoryCache.size >= 256) {
    for (const oldest of resolvedUriMemoryCache.keys()) {
      resolvedUriMemoryCache.delete(oldest);
      break;
    }
  }
  resolvedUriMemoryCache.set(key, uri);
}

async function resolveAuthenticatedImageUri(src: string): Promise<string> {
  const memHit = resolvedUriMemoryCache.get(src);
  if (memHit !== undefined && memHit.length > 0) {
    return memHit;
  }
  const diskHit = lookupDiskCachedUri(src);
  if (diskHit.length > 0) {
    rememberResolvedUri(src, diskHit);
    return diskHit;
  }
  const inflight = inflightUriLoads.get(src);
  if (inflight !== undefined) {
    return await inflight;
  }
  const task = (async (): Promise<string> => {
    if (hostBinaryFetcher !== null && (src.startsWith('/') || /^https?:\/\//i.test(src))) {
      try {
        const buf = await hostBinaryFetcher(src);
        if (buf.byteLength > 0) {
          const bytes = new Uint8Array(buf);
          const mime = sniffImageMime(bytes);
          const ext = extensionForMime(mime);
          const safeExt = KNOWN_IMAGE_EXTS.includes(ext) ? ext : '.png';
          const stem = cacheFileStem(src);
          if (stem.length > 0) {
            const targetPath = stem + safeExt;
            await atomicWriteAsync(targetPath, buf);
            const uri = fileUri.getUriFromPath(targetPath);
            rememberResolvedUri(src, uri);
            return uri;
          }
        }
      } catch {
        // Fall back to direct URL if public https resource
      }
    }
    return /^https?:\/\//i.test(src) ? src : '';
  })();
  inflightUriLoads.set(src, task);
  try {
    return await task;
  } finally {
    inflightUriLoads.delete(src);
  }
}

export function initRokImageCache(
  context: common.Context,
  fetchHostBinary: (src: string) => Promise<ArrayBuffer>
): void {
  hostBinaryFetcher = fetchHostBinary;
  diskCacheDir = context.cacheDir + '/rok_img_cache';
  try {
    fileIo.mkdirSync(diskCacheDir);
  } catch {}
}

function isDirectSandboxOrDataSource(src: string): boolean {
  return src.startsWith('data:') || src.startsWith('file://');
}

@ComponentV2
export struct RokCachedImage {
  @Param src: string = '';
  @Param fit: ImageFit = ImageFit.Cover;
  @Param syncImmediate: boolean = false;
  @Event onImageLoaded: (width: number, height: number) => void = () => {};
  @Event onImageFailed: () => void = () => {};

  @Local private displaySrc: string = '';
  private loadSeq: number = 0;

  aboutToAppear(): void {
    this.syncSource();
  }

  aboutToReuse(): void {
    this.syncSource();
  }

  @Monitor('src')
  onSourceChanged(): void {
    this.syncSource();
  }

  private syncSource(): void {
    const raw = this.src.trim();
    const seq = ++this.loadSeq;
    if (raw.length === 0) {
      this.displaySrc = '';
      return;
    }
    if (isDirectSandboxOrDataSource(raw)) {
      this.displaySrc = raw;
      return;
    }
    const memHit = resolvedUriMemoryCache.get(raw);
    if (memHit !== undefined && memHit.length > 0) {
      this.displaySrc = memHit;
      return;
    }
    const diskHit = lookupDiskCachedUri(raw);
    if (diskHit.length > 0) {
      rememberResolvedUri(raw, diskHit);
      this.displaySrc = diskHit;
      return;
    }
    this.displaySrc = '';
    void resolveAuthenticatedImageUri(raw).then((uri: string) => {
      if (seq !== this.loadSeq) {
        return;
      }
      if (uri.length > 0) {
        this.displaySrc = uri;
      } else {
        this.onImageFailed();
      }
    }).catch(() => {
      if (seq === this.loadSeq) {
        this.onImageFailed();
      }
    });
  }

  build() {
    if (this.displaySrc.length > 0) {
      Image(this.displaySrc)
        .width('100%')
        .height('100%')
        .objectFit(this.fit)
        .orientation(ImageRotateOrientation.AUTO)
        .interpolation(ImageInterpolation.Medium)
        .autoResize(true)
        .syncLoad(this.syncImmediate)
        .draggable(false)
        .onComplete((ev) => {
          if (ev !== undefined && ev.width > 0 && ev.height > 0) {
            this.onImageLoaded(ev.width, ev.height);
          }
        })
        .onError(() => {
          this.onImageFailed();
        })
    }
  }
}
