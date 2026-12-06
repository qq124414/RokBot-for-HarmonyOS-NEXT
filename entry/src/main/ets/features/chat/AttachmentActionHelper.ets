import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { UIContext } from '@kit.ArkUI';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { filePreview } from '@kit.PreviewKit';
import { systemShare } from '@kit.ShareKit';
import {
  attachmentMime,
  atomicWrite,
  isLocalBundleFileUri,
  RokTaskPool,
  tempName,
  TranscriptAttachment
} from '@rokbot/core';
import { detectCodeLanguage } from '../../components/common/RokCodeHighlighter';
import { RokAppStore } from '../../state/RokAppStore';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';

const ATT_LOG_DOMAIN = 0x0D03;

function closeFileQuietly(file: fileIo.File): void {
  try { fileIo.closeSync(file); } catch {}
}

export function inferStandardMimeType(fileNameOrPath: string, fallbackMime: string): string {
  if (fallbackMime.length > 0 && fallbackMime !== 'application/octet-stream') {
    return fallbackMime.toLowerCase();
  }
  const resolved = attachmentMime(fileNameOrPath);
  if (resolved.length > 0) {
    return resolved.toLowerCase();
  }
  const clean = fileNameOrPath.split(/[?#]/)[0].toLowerCase();
  const dot = clean.lastIndexOf('.');
  const ext = dot >= 0 ? clean.substring(dot + 1) : '';
  if (ext.length > 0) {
    try {
      const utdId = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension('.' + ext);
      if (utdId && utdId.length > 0) {
        const desc = uniformTypeDescriptor.getTypeDescriptor(utdId);
        if (desc && desc.mimeTypes && desc.mimeTypes.length > 0 && desc.mimeTypes[0].length > 0) {
          return desc.mimeTypes[0].toLowerCase();
        }
      }
    } catch {}
  }
  return 'text/plain';
}

export function isRichTextPreviewableName(fileNameOrPath: string, mimeType: string): boolean {
  const lowerMime = mimeType.toLowerCase();
  if (lowerMime.startsWith('text/') || lowerMime === 'application/json' || lowerMime === 'application/xml') {
    return true;
  }
  const clean = fileNameOrPath.split(/[?#]/)[0].toLowerCase();
  if (detectCodeLanguage(clean, mimeType).isCode) {
    return true;
  }
  return /\.(html?|xhtml|md|markdown|mdx|txt|text|log|json|jsonc|json5|ndjson|csv|tsv|xml|ya?ml|toml|ini|cfg|conf|sh|bash|zsh|py|rb|go|rs|java|kt|swift|c|h|cc|cpp|hpp|cs|js|mjs|cjs|ts|tsx|jsx|ets|sql|css|scss)$/i.test(clean);
}

export function stagePreviewBufferToLocalFile(
  ctx: common.UIAbilityContext,
  fileName: string,
  mimeType: string,
  bytes: Uint8Array
): string {
  const dir = ctx.filesDir + '/preview_staging';
  try { fileIo.mkdirSync(dir); } catch {}
  const dest = tempName(dir, fileName || 'attachment', mimeType);
  atomicWrite(dest, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer);
  return dest;
}

export async function openHarmonySystemShare(
  ctx: common.UIAbilityContext,
  localPath: string,
  title: string,
  mimeType: string
): Promise<boolean> {
  try {
    const uri = fileUri.getUriFromPath(localPath);
    const dot = localPath.lastIndexOf('.');
    const ext = dot >= 0 ? localPath.slice(dot).toLowerCase() : '';
    let utd = '';
    if (ext.length > 1) {
      try { utd = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension(ext); } catch {}
    }
    if (!utd && mimeType.length > 0) {
      try { utd = uniformTypeDescriptor.getUniformDataTypeByMIMEType(mimeType); } catch {}
    }
    if (!utd) {
      utd = 'general.file';
    }
    const record: systemShare.SharedRecord = {
      utd: utd,
      uri: uri,
      title: title || 'attachment'
    };
    const sharedData = new systemShare.SharedData(record);
    const controller = new systemShare.ShareController(sharedData);
    const opts: systemShare.ShareControllerOptions = {
      selectionMode: systemShare.SelectionMode.SINGLE,
      previewMode: mimeType.startsWith('image/') || mimeType.startsWith('video/')
        ? systemShare.SharePreviewMode.DETAIL
        : systemShare.SharePreviewMode.DEFAULT
    };
    await controller.show(ctx, opts);
    return true;
  } catch (err) {
    hilog.warn(ATT_LOG_DOMAIN, 'AttachmentHelper', 'openHarmonySystemShare failed: %{public}s', (err as Error).message);
    return false;
  }
}

export async function openHarmonyNativePreviewOrShare(
  ctx: common.UIAbilityContext,
  localPath: string,
  title: string,
  rawMimeType: string
): Promise<boolean> {
  if (localPath.length === 0) {
    return false;
  }
  const mime = inferStandardMimeType(title || localPath, rawMimeType);
  if (mime === 'text/html' || mime === 'application/xhtml+xml' || /\.(?:html?|xhtml)$/i.test(localPath)) {
    return await openHarmonySystemShare(ctx, localPath, title, 'text/html');
  }

  let previewMime = mime;
  if (previewMime === 'audio/wav') {
    previewMime = 'audio/x-wav';
  } else if (previewMime === 'audio/mp4') {
    previewMime = 'audio/mp4a-latm';
  }

  const uri = fileUri.getUriFromPath(localPath);
  try {
    const canDirect = await filePreview.canPreview(ctx, uri);
    if (canDirect) {
      const info: filePreview.PreviewInfo = {
        title: title || 'attachment',
        uri: uri,
        mimeType: previewMime
      };
      await filePreview.openPreview(ctx, info);
      return true;
    }
  } catch {}

  if (isRichTextPreviewableName(title || localPath, mime)) {
    try {
      const txtPath = localPath + '.txt';
      await fileIo.copyFile(localPath, txtPath);
      const txtUri = fileUri.getUriFromPath(txtPath);
      const canTxt = await filePreview.canPreview(ctx, txtUri);
      if (canTxt) {
        const txtInfo: filePreview.PreviewInfo = {
          title: title || 'document.txt',
          uri: txtUri,
          mimeType: 'text/plain'
        };
        await filePreview.openPreview(ctx, txtInfo);
        return true;
      }
    } catch {}
  }

  return await openHarmonySystemShare(ctx, localPath, title, mime);
}

export function peekStoreCachedImageSource(store: RokAppStore, agentId: string, att: TranscriptAttachment): string {
  if (att.url.length > 0 && !att.url.startsWith('data:')) {
    const hitUrl = store.peekCachedAttachmentDataUrl(att.url, agentId);
    if (hitUrl.length > 0) return hitUrl;
  }
  if (att.path.length > 0) {
    const hitPath = store.peekCachedAttachmentDataUrl(att.path, agentId);
    if (hitPath.length > 0) return hitPath;
  }
  if (att.sourcePath && att.sourcePath.length > 0) {
    const hitSrc = store.peekCachedAttachmentDataUrl(att.sourcePath, agentId);
    if (hitSrc.length > 0) return hitSrc;
  }
  return '';
}

export async function resolveAttachmentToLocalStaging(
  ctx: common.UIAbilityContext,
  store: RokAppStore,
  agentId: string,
  att: TranscriptAttachment,
  knownDataUrl: string = '',
  knownText: string = ''
): Promise<string> {
  const mime = inferStandardMimeType(att.name || att.path || att.url, att.mimeType);
  const cachedCandidate = knownDataUrl.length > 0
    ? knownDataUrl
    : ((att.url.startsWith('data:') || isLocalBundleFileUri(att.url)) ? att.url : peekStoreCachedImageSource(store, agentId, att));
  if (isLocalBundleFileUri(cachedCandidate)) {
    try {
      const parsed = new fileUri.FileUri(cachedCandidate);
      if (parsed.path && parsed.path.length > 0) {
        return parsed.path;
      }
    } catch {}
  }
  if (cachedCandidate.startsWith('data:')) {
    const m = /^data:([^,]*),/i.exec(cachedCandidate);
    if (m) {
      const header = m[1];
      const body = cachedCandidate.slice(m[0].length);
      const dataMime = header.split(';')[0] || mime;
      const bytes = /;base64$/i.test(header)
        ? await RokTaskPool.decodeBase64Async(body)
        : new util.TextEncoder().encodeInto(decodeURIComponent(body));
      return stagePreviewBufferToLocalFile(ctx, att.name || 'image', dataMime, bytes);
    }
  }
  if (knownText.length > 0) {
    const textBytes = new util.TextEncoder().encodeInto(knownText);
    return stagePreviewBufferToLocalFile(ctx, att.name || 'document.txt', mime, textBytes);
  }
  if (att.localUri.startsWith('file://')) {
    try {
      const parsed = new fileUri.FileUri(att.localUri);
      if (parsed.path && parsed.path.length > 0) {
        return parsed.path;
      }
    } catch {}
  }
  const resolved = store.resolveTranscriptAttachment(agentId, att);
  return await store.requireCore().downloadMessageAttachmentToTemp(agentId, resolved);
}

export async function exportLocalTempFileToPicker(
  ctx: common.UIAbilityContext,
  uiContext: UIContext,
  localPath: string,
  fileName: string
): Promise<void> {
  try {
    const docPicker = new picker.DocumentViewPicker(ctx);
    const saveOpts = new picker.DocumentSaveOptions();
    saveOpts.newFileNames = [fileName];
    const destUris = await docPicker.save(saveOpts);
    if (destUris.length === 0) {
      return;
    }
    const src = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
    const dst = fileIo.openSync(destUris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      await fileIo.copyFile(src.fd, dst.fd);
    } finally {
      closeFileQuietly(src);
      closeFileQuietly(dst);
    }
    uiContext.getPromptAction().showToast({
      message: RBL($r('app.string.saved_to_files'))
    });
  } catch (err) {
    hilog.warn(ATT_LOG_DOMAIN, 'AttachmentHelper', 'exportLocalTempFileToPicker failed: %{public}s', (err as Error).message);
  }
}

export async function saveTranscriptAttachmentToSystemFiles(
  ctx: common.UIAbilityContext,
  uiContext: UIContext,
  store: RokAppStore,
  agentId: string,
  att: TranscriptAttachment,
  knownDataUrl: string = '',
  knownText: string = ''
): Promise<void> {
  try {
    const localPath = await resolveAttachmentToLocalStaging(ctx, store, agentId, att, knownDataUrl, knownText);
    if (localPath.length > 0) {
      await exportLocalTempFileToPicker(ctx, uiContext, localPath, att.name || 'attachment');
    }
  } catch (err) {
    hilog.warn(ATT_LOG_DOMAIN, 'AttachmentHelper', 'saveTranscriptAttachmentToSystemFiles failed: %{public}s', (err as Error).message);
  }
}

export async function saveAttachmentImageToGallery(
  ctx: common.UIAbilityContext,
  uiContext: UIContext,
  store: RokAppStore,
  agentId: string,
  att: TranscriptAttachment,
  srcUrl: string
): Promise<void> {
  try {
    const localPath = await resolveAttachmentToLocalStaging(ctx, store, agentId, att, srcUrl, '');
    if (localPath.length === 0) {
      return;
    }
    const dot = localPath.lastIndexOf('.');
    let ext = dot >= 0 ? localPath.substring(dot + 1).toLowerCase() : 'jpg';
    if (!/^(jpg|jpeg|png|webp|gif|bmp|heic)$/.test(ext)) {
      ext = 'jpg';
    }
    const helper = photoAccessHelper.getPhotoAccessHelper(ctx);
    let destUri = '';
    try {
      destUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, ext);
    } catch {
      const srcUri = fileUri.getUriFromPath(localPath);
      const createCfg: photoAccessHelper.PhotoCreationConfig = {
        fileNameExtension: ext,
        photoType: photoAccessHelper.PhotoType.IMAGE
      };
      const dialogUris = await helper.showAssetsCreationDialog([srcUri], [createCfg]);
      if (dialogUris.length > 0) {
        destUri = dialogUris[0];
      }
    }
    if (destUri.length === 0) {
      throw new Error('Gallery creation canceled');
    }
    const srcFile = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
    const dstFile = fileIo.openSync(destUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      await fileIo.copyFile(srcFile.fd, dstFile.fd);
    } finally {
      closeFileQuietly(srcFile);
      closeFileQuietly(dstFile);
    }
    RokHarmonyEffects.hapticSuccess();
    RokHarmonyEffects.showSnackBar(uiContext, RBL($r('app.string.saved_to_gallery')));
  } catch {
    await saveTranscriptAttachmentToSystemFiles(ctx, uiContext, store, agentId, att, srcUrl, '');
  }
}

export async function saveMultipleAttachmentImagesToGallery(
  ctx: common.UIAbilityContext,
  uiContext: UIContext,
  store: RokAppStore,
  agentId: string,
  items: Array<TranscriptAttachment>,
  srcUrls: Array<string>
): Promise<void> {
  if (items.length === 0) {
    return;
  }
  const helper = photoAccessHelper.getPhotoAccessHelper(ctx);
  let savedCount = 0;
  for (let i = 0; i < items.length; i++) {
    const att = items[i];
    const src = i < srcUrls.length ? srcUrls[i] : '';
    try {
      const localPath = await resolveAttachmentToLocalStaging(ctx, store, agentId, att, src, '');
      if (localPath.length === 0) {
        continue;
      }
      const dot = localPath.lastIndexOf('.');
      let ext = dot >= 0 ? localPath.substring(dot + 1).toLowerCase() : 'jpg';
      if (!/^(jpg|jpeg|png|webp|gif|bmp|heic)$/.test(ext)) {
        ext = 'jpg';
      }
      let destUri = '';
      try {
        destUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, ext);
      } catch {
        const srcUri = fileUri.getUriFromPath(localPath);
        const createCfg: photoAccessHelper.PhotoCreationConfig = {
          fileNameExtension: ext,
          photoType: photoAccessHelper.PhotoType.IMAGE
        };
        const dialogUris = await helper.showAssetsCreationDialog([srcUri], [createCfg]);
        if (dialogUris.length > 0) {
          destUri = dialogUris[0];
        }
      }
      if (destUri.length === 0) {
        continue;
      }
      const srcFile = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
      const dstFile = fileIo.openSync(destUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.copyFile(srcFile.fd, dstFile.fd);
        savedCount += 1;
      } finally {
        closeFileQuietly(srcFile);
        closeFileQuietly(dstFile);
      }
    } catch (err) {
      hilog.warn(ATT_LOG_DOMAIN, 'AttachmentHelper', 'saveMultipleAttachmentImagesToGallery item failed: %{public}s', (err as Error).message);
    }
  }
  if (savedCount > 0) {
    RokHarmonyEffects.hapticSuccess();
    RokHarmonyEffects.showSnackBar(uiContext, RBL($r('app.string.saved_n_images_to_gallery'), String(savedCount)));
  } else {
    await saveTranscriptAttachmentToSystemFiles(ctx, uiContext, store, agentId, items[0], srcUrls.length > 0 ? srcUrls[0] : '', '');
  }
}

export async function openAttachmentInHarmonySystemPreview(
  ctx: common.UIAbilityContext,
  uiContext: UIContext,
  store: RokAppStore,
  agentId: string,
  att: TranscriptAttachment,
  knownDataUrl: string = '',
  knownText: string = ''
): Promise<void> {
  try {
    const localPath = await resolveAttachmentToLocalStaging(ctx, store, agentId, att, knownDataUrl, knownText);
    if (localPath.length === 0) {
      throw new Error('empty');
    }
    const mime = inferStandardMimeType(att.name || localPath, att.mimeType);
    const opened = await openHarmonyNativePreviewOrShare(ctx, localPath, att.name || 'attachment', mime);
    if (!opened) {
      await exportLocalTempFileToPicker(ctx, uiContext, localPath, att.name || 'attachment');
    }
  } catch {
    try {
      uiContext.getPromptAction().showToast({
        message: RBL($r('app.string.attachment_unavailable_check_host_or_save'))
      });
    } catch {}
  }
}

export async function openAttachmentGalleryInHarmonySystemPreview(
  ctx: common.UIAbilityContext,
  uiContext: UIContext,
  store: RokAppStore,
  agentId: string,
  items: Array<TranscriptAttachment>,
  knownSources: Array<string>,
  activeIndex: number
): Promise<void> {
  if (items.length <= 1) {
    const single = items.length === 1 ? items[0] : null;
    if (single !== null) {
      await openAttachmentInHarmonySystemPreview(
        ctx,
        uiContext,
        store,
        agentId,
        single,
        knownSources.length > 0 ? knownSources[0] : '',
        ''
      );
    }
    return;
  }
  try {
    const previewList: Array<filePreview.PreviewInfo> = [];
    let mappedActiveIndex = 0;
    for (let i = 0; i < items.length; i++) {
      const att = items[i];
      const known = i < knownSources.length ? knownSources[i] : '';
      const localPath = await resolveAttachmentToLocalStaging(ctx, store, agentId, att, known, '');
      if (localPath.length === 0) {
        continue;
      }
      const uri = fileUri.getUriFromPath(localPath);
      const can = await filePreview.canPreview(ctx, uri);
      if (!can) {
        continue;
      }
      if (i === activeIndex) {
        mappedActiveIndex = previewList.length;
      }
      const mime = inferStandardMimeType(att.name || localPath, att.mimeType);
      previewList.push({
        title: att.name || ('image_' + String(i + 1)),
        uri: uri,
        mimeType: mime.startsWith('image/') ? mime : 'image/jpeg'
      });
    }
    if (previewList.length > 0) {
      await filePreview.openPreview(ctx, previewList, mappedActiveIndex);
      return;
    }
  } catch {}
  const fallbackIdx = Math.max(0, Math.min(items.length - 1, activeIndex));
  await openAttachmentInHarmonySystemPreview(
    ctx,
    uiContext,
    store,
    agentId,
    items[fallbackIdx],
    fallbackIdx < knownSources.length ? knownSources[fallbackIdx] : '',
    ''
  );
}
