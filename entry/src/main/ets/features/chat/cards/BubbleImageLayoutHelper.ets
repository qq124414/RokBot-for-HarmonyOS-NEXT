import { display, FrameCallback } from '@kit.ArkUI';
import { fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { isLocalBundleFileUri, TranscriptAttachment } from '@rokbot/core';

const cachedImageAspectByRef: Map<string, number> = new Map<string, number>();

export function imageAspectCacheKey(agentId: string, att: TranscriptAttachment): string {
  let idPart: string = '';
  if (att.path.length > 0) {
    idPart = att.path.slice(0, 180);
  } else if (att.url.startsWith('data:')) {
    idPart = 'inline:' + String(att.url.length) + ':' + att.url.slice(0, 48);
  } else if (att.url.length > 0) {
    idPart = att.url.slice(0, 180);
  } else {
    idPart = att.name.slice(0, 120);
  }
  return agentId + '::' + idPart;
}

export function rememberImageAspectRatio(agentId: string, att: TranscriptAttachment, width: number, height: number): boolean {
  if (width <= 0 || height <= 0) {
    return false;
  }
  const key = imageAspectCacheKey(agentId, att);
  const ratio = width / height;
  const prev = cachedImageAspectByRef.get(key);
  if (prev !== undefined && Math.abs(prev - ratio) < 0.01) {
    return false;
  }
  if (cachedImageAspectByRef.size >= 256 && prev === undefined) {
    for (const oldest of cachedImageAspectByRef.keys()) {
      cachedImageAspectByRef.delete(oldest);
      break;
    }
  }
  cachedImageAspectByRef.set(key, ratio);
  return true;
}

export interface BubbleImageLayout {
  hasExactSize: boolean;
  widthVp: number;
  heightVp: number;
  fit: ImageFit;
}

function isRotatedExifOrientation(raw: string): boolean {
  const v = raw.trim().toLowerCase();
  return v === '6' || v === '8' || v === '5' || v === '7' ||
    v === '90' || v === '270' ||
    v === 'right-top' || v === 'left-bottom' || v === 'left-top' || v === 'right-bottom';
}

export function probeSandboxImageAspectRatio(src: string): number {
  if (!isLocalBundleFileUri(src)) {
    return 0;
  }
  let imgSrc: image.ImageSource | null = null;
  try {
    const parsed = new fileUri.FileUri(src);
    if (!parsed.path || parsed.path.length === 0) {
      return 0;
    }
    imgSrc = image.createImageSource(parsed.path);
    const info = imgSrc.getImageInfoSync();
    if (!info || !info.size || info.size.width <= 0 || info.size.height <= 0) {
      return 0;
    }
    let w = info.size.width;
    let h = info.size.height;
    try {
      const orient = imgSrc.getImagePropertySync(image.PropertyKey.ORIENTATION);
      if (typeof orient === 'string' && isRotatedExifOrientation(orient)) {
        const tmp = w;
        w = h;
        h = tmp;
      }
    } catch {}
    return w > 0 && h > 0 ? (w / h) : 0;
  } catch {
    return 0;
  } finally {
    if (imgSrc !== null) {
      try { void imgSrc.release(); } catch {}
    }
  }
}

export function computeBubbleImageLayout(ratio: number, maxBoxWidthVp: number): BubbleImageLayout {
  const maxW = Math.max(120, Math.min(264, Math.round(maxBoxWidthVp)));
  const maxH = 260;
  const minW = 104;
  const minH = 68;
  if (ratio <= 0 || !Number.isFinite(ratio)) {
    return {
      hasExactSize: false,
      widthVp: maxW,
      heightVp: 156,
      fit: ImageFit.Contain
    };
  }
  const naturalHeight = maxW / ratio;
  if (naturalHeight <= maxH) {
    const clampedH = Math.max(minH, Math.round(naturalHeight));
    return {
      hasExactSize: true,
      widthVp: maxW,
      heightVp: clampedH,
      fit: naturalHeight < minH ? ImageFit.Cover : ImageFit.Contain
    };
  }
  const naturalWidth = maxH * ratio;
  const clampedW = Math.max(minW, Math.round(naturalWidth));
  return {
    hasExactSize: true,
    widthVp: clampedW,
    heightVp: maxH,
    fit: naturalWidth < minW ? ImageFit.Cover : ImageFit.Contain
  };
}

export function lookupCachedImageHeightVp(agentId: string, att: TranscriptAttachment, boxWidthVp: number): number {
  const ratio = cachedImageAspectByRef.get(imageAspectCacheKey(agentId, att));
  if (ratio === undefined || ratio <= 0 || boxWidthVp <= 0) {
    return 0;
  }
  return computeBubbleImageLayout(ratio, boxWidthVp).heightVp;
}

export function lookupCachedImageRatio(agentId: string, att: TranscriptAttachment): number {
  return cachedImageAspectByRef.get(imageAspectCacheKey(agentId, att)) ?? 0;
}

export function initialMessageRowWidthVp(): number {
  try {
    const screen = display.getDefaultDisplaySync();
    return Math.max(260, screen.width / screen.densityPixels - 24);
  } catch {
    return 336;
  }
}

export class ReuseBubbleRevealFrameCallback extends FrameCallback {
  private readonly action: () => void;

  constructor(action: () => void) {
    super();
    this.action = action;
  }

  override onFrame(_frameTimeInNano: number): void {
    this.action();
  }
}
