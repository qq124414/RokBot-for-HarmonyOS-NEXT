import { uniformTypeDescriptor } from '@kit.ArkData';
import { fileUri } from '@kit.CoreFileKit';
import { harmonyShare, systemShare } from '@kit.ShareKit';

export interface RokKnockSharePayload {
  localFilePath?: string;
  hyperlinkUrl?: string;
  title: string;
  mimeType?: string;
}

type KnockShareProvider = () => Promise<RokKnockSharePayload | null>;

function supportsHarmonyShare(): boolean {
  try {
    return typeof canIUse === 'function' && canIUse('SystemCapability.Collaboration.HarmonyShare');
  } catch {
    return false;
  }
}

function resolveShareUtd(localPath: string, mimeType: string): string {
  const dot = localPath.lastIndexOf('.');
  const ext = dot >= 0 ? localPath.slice(dot).toLowerCase() : '';
  let utd = '';
  if (ext.length > 1) {
    try {
      utd = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension(ext);
    } catch {}
  }
  if (!utd && mimeType.length > 0) {
    try {
      utd = uniformTypeDescriptor.getUniformDataTypeByMIMEType(mimeType);
    } catch {}
  }
  return utd || 'general.file';
}

export class RokHarmonyShareSession {
  private activeCallback: ((target: harmonyShare.SharableTarget) => void) | null = null;

  bind(provider: KnockShareProvider): void {
    this.unbind();
    if (!supportsHarmonyShare()) {
      return;
    }
    const cb = (target: harmonyShare.SharableTarget): void => {
      void (async (): Promise<void> => {
        try {
          const item = await provider();
          if (item === null) {
            await target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR);
            return;
          }
          if (item.hyperlinkUrl && item.hyperlinkUrl.trim().length > 0) {
            const linkRecord: systemShare.SharedRecord = {
              utd: uniformTypeDescriptor.UniformDataType.HYPERLINK,
              content: item.hyperlinkUrl.trim(),
              title: item.title || 'RokBot'
            };
            await target.share(new systemShare.SharedData(linkRecord));
            return;
          }
          if (item.localFilePath && item.localFilePath.length > 0) {
            const uri = fileUri.getUriFromPath(item.localFilePath);
            const utd = resolveShareUtd(item.localFilePath, item.mimeType ?? '');
            const fileRecord: systemShare.SharedRecord = {
              utd: utd,
              uri: uri,
              title: item.title || 'attachment'
            };
            await target.share(new systemShare.SharedData(fileRecord));
            return;
          }
          await target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR);
        } catch {
          try {
            await target.reject(harmonyShare.SharableErrorCode.DOWNLOAD_ERROR);
          } catch {}
        }
      })();
    };
    try {
      harmonyShare.on('knockShare', cb);
      harmonyShare.on('gesturesShare', cb);
      this.activeCallback = cb;
    } catch {
      this.activeCallback = null;
    }
  }

  unbind(): void {
    if (this.activeCallback === null) {
      return;
    }
    const cb = this.activeCallback;
    this.activeCallback = null;
    if (!supportsHarmonyShare()) {
      return;
    }
    try { harmonyShare.off('knockShare', cb); } catch {}
    try { harmonyShare.off('gesturesShare', cb); } catch {}
  }
}
