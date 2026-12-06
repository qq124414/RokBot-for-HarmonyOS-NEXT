import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { atomicWrite, TranscriptAttachment, TranscriptEntry } from '@rokbot/core';
import { getRokInlineWebHost } from '../../state/RokComponentHostBridge';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatBytes, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor, RokTheme } from '../../theme/RokTheme';
import { RokIcon } from './RokIcon';

const SANDBOX_INLINE_ORIGIN: string = 'https://preview.rokbot.local';
const SANDBOX_INLINE_DOC_URL: string = 'https://preview.rokbot.local/inline.html';
// The preview stage keeps one height while the HTML is fetched, rendered or unavailable, so the
// transcript around the card never moves.
const STAGE_HEIGHT_VP: number = 164;
const INTERACTIVE_STAGE_HEIGHT_VP: number = 228;

let nextInlineWebNodeSeq: number = 1;
let inlineHtmlCacheDir: string = '';
let inlineSnapCacheDir: string = '';

interface CachedInlineHtml {
  html: string;
  byteSize: number;
}

const cachedInlineHtmlBySource: Map<string, CachedInlineHtml> = new Map<string, CachedInlineHtml>();
const cachedSnapshotUriByDigest: Map<string, string> = new Map<string, string>();
const inFlightInlineHtmlByKey: Map<string, Promise<CachedInlineHtml | null>> = new Map<string, Promise<CachedInlineHtml | null>>();
const inFlightSnapshotCaptureKeys: Set<string> = new Set<string>();

function inlineCacheDigest(raw: string): string {
  let h1: number = 0x811c9dc5;
  let h2: number = 0x9e3779b9;
  const len = raw.length;
  const step = len > 4096 ? Math.max(1, Math.floor(len / 2048)) : 1;
  for (let i = 0; i < len; i += step) {
    const c = raw.charCodeAt(i);
    h1 ^= c;
    h1 = Math.imul(h1, 0x01000193);
    h2 ^= (c + i) & 0xffff;
    h2 = Math.imul(h2, 0x85ebca6b);
  }
  const tailStart = Math.max(0, len - 64);
  for (let j = tailStart; j < len; j++) {
    const c = raw.charCodeAt(j);
    h1 ^= c;
    h1 = Math.imul(h1, 0x01000193);
  }
  const p1 = (h1 >>> 0).toString(16).padStart(8, '0');
  const p2 = (h2 >>> 0).toString(16).padStart(8, '0');
  return p1 + p2 + '_' + String(len);
}

async function pruneCacheDirAsync(dir: string, maxFiles: number): Promise<void> {
  if (dir.length === 0) {
    return;
  }
  try {
    const names = await fileIo.listFile(dir);
    if (names.length <= maxFiles) {
      return;
    }
    const removeCount = names.length - maxFiles;
    for (let i = 0; i < removeCount; i++) {
      try {
        await fileIo.unlink(dir + '/' + names[i]);
      } catch {}
    }
  } catch {}
}

export function initRokInlineWebCache(ctx: common.Context): void {
  inlineHtmlCacheDir = ctx.cacheDir + '/inline_web_html';
  inlineSnapCacheDir = ctx.cacheDir + '/inline_web_snap';
  try { fileIo.mkdirSync(inlineHtmlCacheDir); } catch {}
  try { fileIo.mkdirSync(inlineSnapCacheDir); } catch {}
  void pruneCacheDirAsync(inlineHtmlCacheDir, 96);
  void pruneCacheDirAsync(inlineSnapCacheDir, 96);
}

export function isInlineHtmlPreviewAttachment(att: TranscriptAttachment): boolean {
  const probe = (att.name + ' ' + att.path + ' ' + (att.url.startsWith('data:') ? '' : att.url)).toLowerCase();
  return att.mimeType.toLowerCase() === 'text/html' || /\.(html?|xhtml)(?:[?#\s]|$)/i.test(probe);
}

export function computeInlineWebSourceKey(
  agentId: string,
  canvasId: string,
  attachment: TranscriptAttachment | null,
  fallbackHtmlContent: string = ''
): string {
  if (canvasId.length > 0) {
    return 'canvas::' + canvasId;
  }
  if (attachment !== null) {
    if (attachment.path.length > 0) {
      return agentId + '::att-path::' + attachment.path;
    }
    if (attachment.sourcePath && attachment.sourcePath.length > 0) {
      return agentId + '::att-src::' + attachment.sourcePath;
    }
    if (attachment.url.startsWith('data:')) {
      return agentId + '::att-data::' + attachment.name + ':' + String(attachment.url.length) + ':' + attachment.url.slice(0, 64);
    }
    return agentId + '::att-url::' + attachment.url + '|' + attachment.name;
  }
  return agentId + '::inline::' + inlineCacheDigest(fallbackHtmlContent);
}

function inlineHtmlDiskPath(sourceKey: string): string {
  if (inlineHtmlCacheDir.length === 0 || sourceKey.length === 0) {
    return '';
  }
  return inlineHtmlCacheDir + '/' + inlineCacheDigest(sourceKey) + '.html';
}

function inlineSnapshotDigestKey(html: string, isDark: boolean): string {
  return (isDark ? 'd_' : 'l_') + inlineCacheDigest(html);
}

function inlineSnapshotDiskPath(html: string, isDark: boolean): string {
  if (inlineSnapCacheDir.length === 0 || html.length === 0) {
    return '';
  }
  return inlineSnapCacheDir + '/' + inlineSnapshotDigestKey(html, isDark) + '.png';
}

function putMemoryInlineHtml(key: string, html: string, byteSize: number): void {
  if (key.length === 0 || html.length === 0 || html.length > 512000) {
    return;
  }
  if (!cachedInlineHtmlBySource.has(key) && cachedInlineHtmlBySource.size >= 64) {
    for (const oldest of cachedInlineHtmlBySource.keys()) {
      cachedInlineHtmlBySource.delete(oldest);
      break;
    }
  }
  cachedInlineHtmlBySource.set(key, { html: html, byteSize: byteSize });
}

function rememberInlineHtml(key: string, html: string, byteSize: number): void {
  if (key.length === 0 || html.length === 0 || html.length > 512000) {
    return;
  }
  putMemoryInlineHtml(key, html, byteSize);
  const diskPath = inlineHtmlDiskPath(key);
  if (diskPath.length > 0) {
    void Promise.resolve().then(() => {
      try {
        const bytes = new util.TextEncoder().encodeInto(html);
        const buf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
        atomicWrite(diskPath, buf);
      } catch {}
    });
  }
}

function readCachedInlineHtmlSync(key: string): CachedInlineHtml | null {
  if (key.length === 0) {
    return null;
  }
  const mem = cachedInlineHtmlBySource.get(key);
  if (mem !== undefined) {
    return mem;
  }
  const diskPath = inlineHtmlDiskPath(key);
  if (diskPath.length > 0) {
    try {
      if (fileIo.accessSync(diskPath)) {
        const text = fileIo.readTextSync(diskPath);
        if (text.trim().length > 0) {
          const hit: CachedInlineHtml = { html: text, byteSize: text.length };
          putMemoryInlineHtml(key, text, text.length);
          return hit;
        }
      }
    } catch {}
  }
  return null;
}

function lookupInlineSnapshotUriSync(html: string, isDark: boolean): string {
  if (html.length === 0) {
    return '';
  }
  const snapKey = inlineSnapshotDigestKey(html, isDark);
  const memUri = cachedSnapshotUriByDigest.get(snapKey);
  if (memUri !== undefined && memUri.length > 0) {
    return memUri;
  }
  const snapPath = inlineSnapshotDiskPath(html, isDark);
  if (snapPath.length > 0) {
    try {
      if (fileIo.accessSync(snapPath)) {
        const uri = fileUri.getUriFromPath(snapPath);
        if (uri.length > 0) {
          if (!cachedSnapshotUriByDigest.has(snapKey) && cachedSnapshotUriByDigest.size >= 96) {
            for (const oldest of cachedSnapshotUriByDigest.keys()) {
              cachedSnapshotUriByDigest.delete(oldest);
              break;
            }
          }
          cachedSnapshotUriByDigest.set(snapKey, uri);
          return uri;
        }
      }
    } catch {}
  }
  return '';
}

async function fetchInlineHtmlDeduplicated(
  key: string,
  agentId: string,
  canvasId: string,
  attachment: TranscriptAttachment | null
): Promise<CachedInlineHtml | null> {
  const existing = inFlightInlineHtmlByKey.get(key);
  if (existing !== undefined) {
    return await existing;
  }
  const task = (async (): Promise<CachedInlineHtml | null> => {
    const webHost = getRokInlineWebHost();
    if (canvasId.length > 0) {
      const html = await webHost.fetchCanvasOfflineHtml(canvasId);
      if (html.trim().length > 0) {
        rememberInlineHtml(key, html, html.length);
        return { html: html, byteSize: html.length };
      }
      return null;
    }
    if (attachment !== null) {
      const res = await webHost.readResolvedAttachmentTextPreview(agentId, attachment);
      if (res.ok && res.text.trim().length > 0) {
        const size = res.sizeBytes > 0 ? res.sizeBytes : res.text.length;
        rememberInlineHtml(key, res.text, size);
        return { html: res.text, byteSize: size };
      }
      if (res.error.trim().length > 0) {
        throw new Error(res.error);
      }
    }
    return null;
  })();
  inFlightInlineHtmlByKey.set(key, task);
  try {
    return await task;
  } finally {
    inFlightInlineHtmlByKey.delete(key);
  }
}

/**
 * Proactively warms recent HTML attachment & Canvas payloads into memory + sandbox disk cache
 * before or as the user enters a Bot chat, eliminating cold network wait on card mount.
 */
export function warmInlineWebCardsForEntries(
  defaultAgentId: string,
  entries: Array<TranscriptEntry>,
  maxTailEntries: number = 12
): void {
  if (entries.length === 0) {
    return;
  }
  const start = Math.max(0, entries.length - maxTailEntries);
  let warmedCount = 0;
  for (let i = entries.length - 1; i >= start && warmedCount < 6; i--) {
    const entry = entries[i];
    const aid = entry.agentId.length > 0 ? entry.agentId : defaultAgentId;
    for (let a = 0; a < entry.attachments.length && warmedCount < 6; a++) {
      const att = entry.attachments[a];
      if (!isInlineHtmlPreviewAttachment(att)) {
        continue;
      }
      const key = computeInlineWebSourceKey(aid, '', att, '');
      if (readCachedInlineHtmlSync(key) !== null || inFlightInlineHtmlByKey.has(key)) {
        continue;
      }
      warmedCount += 1;
      void fetchInlineHtmlDeduplicated(key, aid, '', att).catch(() => {});
    }
    for (let c = 0; c < entry.canvases.length && warmedCount < 6; c++) {
      const cv = entry.canvases[c];
      if (cv.canvasId.length === 0) {
        continue;
      }
      const key = computeInlineWebSourceKey(aid, cv.canvasId, null, '');
      if (readCachedInlineHtmlSync(key) !== null || inFlightInlineHtmlByKey.has(key)) {
        continue;
      }
      warmedCount += 1;
      void fetchInlineHtmlDeduplicated(key, aid, cv.canvasId, null).catch(() => {});
    }
  }
}

function buildMiniSandboxedHtml(rawHtml: string, isDark: boolean, interactive: boolean): string {
  const cspMeta = '<meta http-equiv="Content-Security-Policy" content="' +
    "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; " +
    "img-src data: blob: https://preview.rokbot.local; media-src data: blob:; font-src data:; connect-src 'none'; " +
    "frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'none'" +
    '">';
  const scale = interactive ? '1.0' : '0.85';
  const viewportMeta = '<meta name="viewport" content="width=device-width, initial-scale=' + scale + ', maximum-scale=2.0">';
  const bg = RokTheme.cssHex(RokColor.webCardBg, isDark);
  const fg = RokTheme.cssHex(RokColor.webText, isDark);
  const overflowRule = interactive ? 'overflow:auto;' : 'overflow:hidden;';
  const baseCss = '<style>:root{color-scheme:' + (isDark ? 'dark' : 'light') +
    ';}html{box-sizing:border-box;min-height:100%;background:' + bg + ';}*,*::before,*::after{box-sizing:inherit;}body{background:' + bg + ';color:' + fg +
    ';min-height:100%;margin:0;font-family:-apple-system,BlinkMacSystemFont,sans-serif;' + overflowRule + '}</style>';
  const noFavicon = '<link rel="icon" href="data:,">';
  const headInjection = cspMeta + viewportMeta + noFavicon + baseCss;
  if (/<head[\s>]/i.test(rawHtml)) {
    return rawHtml.replace(/<head([^>]*)>/i, '<head$1>' + headInjection);
  }
  if (/<html[\s>]/i.test(rawHtml)) {
    return rawHtml.replace(/<html([^>]*)>/i, '<html$1><head>' + headInjection + '</head>');
  }
  return '<!doctype html><html><head><meta charset="utf-8">' + headInjection + '</head><body>' + rawHtml + '</body></html>';
}

function createInlineHtmlResponse(html: string): WebResourceResponse {
  const resp = new WebResourceResponse();
  resp.setResponseData(html);
  resp.setResponseEncoding('utf-8');
  resp.setResponseMimeType('text/html');
  resp.setResponseCode(200);
  resp.setReasonMessage('OK');
  resp.setResponseIsReady(true);
  return resp;
}

function createEmptyBlockedResponse(): WebResourceResponse {
  const resp = new WebResourceResponse();
  resp.setResponseData('');
  resp.setResponseEncoding('utf-8');
  resp.setResponseMimeType('text/plain');
  resp.setResponseCode(204);
  resp.setReasonMessage('No Content');
  resp.setResponseIsReady(true);
  return resp;
}

@ComponentV2
export struct RokInlineWebCard {
  @Param agentId: string = '';
  @Param canvasId: string = '';
  @Param title: string = '';
  @Param isPublic: boolean = false;
  @Param attachment: TranscriptAttachment | null = null;
  @Param fallbackHtmlContent: string = '';
  @Param cardWidthVp: number = 272;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  private get isDark(): boolean { return this.ui.effectiveDark; }

  @Event onOpenFull: (preloadedHtml?: string) => void = () => {};

  @Local loading: boolean = true;
  @Local htmlContent: string = '';
  @Local loadError: string = '';
  @Local byteSize: number = 0;
  @Local interactiveMode: boolean = false;
  @Local snapshotUri: string = '';
  @Local mountLiveWeb: boolean = false;
  @Local webContentReady: boolean = false;

  private readonly webCtrl: webview.WebviewController = new webview.WebviewController();
  private readonly webNodeId: string = 'rok_inline_web_' + String(nextInlineWebNodeSeq++);
  private webAttached: boolean = false;
  private docRev: number = 0;
  private loadReqSeq: number = 0;
  private lastSourceKey: string = '';
  private webMountTimer: number = -1;
  private webReadyDelayTimer: number = -1;
  private webReadyFallbackTimer: number = -1;
  private snapshotCaptureTimer: number = -1;
  private lastOpenTapAtMs: number = 0;
  private lastInteractToggleAtMs: number = 0;

  aboutToAppear(): void {
    this.syncCardSource(false);
  }

  aboutToReuse(): void {
    this.syncCardSource(true);
  }

  aboutToDisappear(): void {
    this.clearWebTimers();
    this.webAttached = false;
    this.loadReqSeq += 1;
  }

  private clearWebTimers(): void {
    if (this.webMountTimer >= 0) {
      clearTimeout(this.webMountTimer);
      this.webMountTimer = -1;
    }
    if (this.webReadyDelayTimer >= 0) {
      clearTimeout(this.webReadyDelayTimer);
      this.webReadyDelayTimer = -1;
    }
    if (this.webReadyFallbackTimer >= 0) {
      clearTimeout(this.webReadyFallbackTimer);
      this.webReadyFallbackTimer = -1;
    }
    if (this.snapshotCaptureTimer >= 0) {
      clearTimeout(this.snapshotCaptureTimer);
      this.snapshotCaptureTimer = -1;
    }
  }

  private armWebReadyFallbackTimer(delayMs: number): void {
    if (this.webReadyFallbackTimer >= 0) {
      clearTimeout(this.webReadyFallbackTimer);
    }
    this.webReadyFallbackTimer = setTimeout(() => {
      this.webReadyFallbackTimer = -1;
      this.markWebContentReady();
    }, delayMs);
  }

  private scheduleMarkWebContentReady(delayMs: number): void {
    if (this.webContentReady) {
      return;
    }
    if (this.webReadyDelayTimer >= 0) {
      return;
    }
    this.webReadyDelayTimer = setTimeout(() => {
      this.webReadyDelayTimer = -1;
      this.markWebContentReady();
    }, delayMs);
  }

  private markWebContentReady(): void {
    if (this.webReadyDelayTimer >= 0) {
      clearTimeout(this.webReadyDelayTimer);
      this.webReadyDelayTimer = -1;
    }
    if (this.webReadyFallbackTimer >= 0) {
      clearTimeout(this.webReadyFallbackTimer);
      this.webReadyFallbackTimer = -1;
    }
    if (this.htmlContent.length === 0) {
      return;
    }
    this.webContentReady = true;
    this.scheduleStageSnapshotCapture();
  }

  private scheduleStageSnapshotCapture(): void {
    if (this.interactiveMode || this.htmlContent.length === 0 || inlineSnapCacheDir.length === 0) {
      return;
    }
    if (lookupInlineSnapshotUriSync(this.htmlContent, this.isDark).length > 0) {
      return;
    }
    if (this.snapshotCaptureTimer >= 0) {
      clearTimeout(this.snapshotCaptureTimer);
    }
    const expectedKey = this.lastSourceKey;
    const expectedHtml = this.htmlContent;
    const expectedDark = this.isDark;
    this.snapshotCaptureTimer = setTimeout(() => {
      this.snapshotCaptureTimer = -1;
      void this.captureStageSnapshot(expectedKey, expectedHtml, expectedDark);
    }, 180);
  }

  private async captureStageSnapshot(expectedKey: string, expectedHtml: string, expectedDark: boolean): Promise<void> {
    if (!this.webAttached || !this.webContentReady || this.interactiveMode) {
      return;
    }
    if (this.lastSourceKey !== expectedKey || this.htmlContent !== expectedHtml || this.isDark !== expectedDark) {
      return;
    }
    const snapKey = inlineSnapshotDigestKey(expectedHtml, expectedDark);
    if (cachedSnapshotUriByDigest.has(snapKey) || inFlightSnapshotCaptureKeys.has(snapKey)) {
      return;
    }
    const snapPath = inlineSnapshotDiskPath(expectedHtml, expectedDark);
    if (snapPath.length === 0) {
      return;
    }
    inFlightSnapshotCaptureKeys.add(snapKey);
    let pm: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      pm = await this.getUIContext().getComponentSnapshot().get(this.webNodeId);
      const info = await pm.getImageInfo();
      if (!info || !info.size || info.size.width < 32 || info.size.height < 32) {
        return;
      }
      packer = image.createImagePacker();
      const pngBuffer = await packer.packToData(pm, { format: 'image/png', quality: 100 });
      if (pngBuffer.byteLength < 64) {
        return;
      }
      atomicWrite(snapPath, pngBuffer);
      const uri = fileUri.getUriFromPath(snapPath);
      if (uri.length > 0) {
        if (!cachedSnapshotUriByDigest.has(snapKey) && cachedSnapshotUriByDigest.size >= 96) {
          for (const oldest of cachedSnapshotUriByDigest.keys()) {
            cachedSnapshotUriByDigest.delete(oldest);
            break;
          }
        }
        cachedSnapshotUriByDigest.set(snapKey, uri);
        if (this.lastSourceKey === expectedKey && this.htmlContent === expectedHtml && this.isDark === expectedDark) {
          this.snapshotUri = uri;
        }
      }
    } catch {
      // Snapshot capture is a pure visual accelerator; live Web remains authoritative.
    } finally {
      inFlightSnapshotCaptureKeys.delete(snapKey);
      if (packer !== null) {
        try { void packer.release(); } catch {}
      }
      if (pm !== null) {
        try { void pm.release(); } catch {}
      }
    }
  }

  private sourceKey(): string {
    return computeInlineWebSourceKey(this.agentId, this.canvasId, this.attachment, this.fallbackHtmlContent);
  }

  private activateHtmlWithSnapshotPolicy(html: string, size: number, allowDeferredWebMount: boolean): void {
    this.htmlContent = html;
    this.byteSize = size;
    this.loading = false;
    this.loadError = '';
    this.snapshotUri = lookupInlineSnapshotUriSync(html, this.isDark);
    this.webContentReady = false;
    if (this.snapshotUri.length > 0 && allowDeferredWebMount && !this.webAttached && !this.interactiveMode) {
      // Frame 0 renders the cached snapshot immediately with 0ms blank flash while the chat route slides in,
      // then seamlessly mounts live ArkWeb once the slide transition settles.
      this.mountLiveWeb = false;
      this.webMountTimer = setTimeout(() => {
        this.webMountTimer = -1;
        this.mountLiveWeb = true;
        this.armWebReadyFallbackTimer(650);
      }, 180);
    } else {
      this.mountLiveWeb = true;
      this.armWebReadyFallbackTimer(650);
      this.reloadInterceptedDoc();
    }
  }

  private syncCardSource(fromReuse: boolean): void {
    const key = this.sourceKey();
    if (!fromReuse || key !== this.lastSourceKey) {
      this.clearWebTimers();
      this.lastSourceKey = key;
      this.interactiveMode = false;
      const cached = readCachedInlineHtmlSync(key);
      if (cached !== null) {
        this.activateHtmlWithSnapshotPolicy(cached.html, cached.byteSize, !fromReuse);
        if (this.canvasId.length > 0) {
          void this.refreshCanvasInBackground(key);
        }
        return;
      }
      this.htmlContent = '';
      this.snapshotUri = '';
      this.webContentReady = false;
      this.mountLiveWeb = false;
      void this.loadInlineHtml();
    }
  }

  private async refreshCanvasInBackground(reqKey: string): Promise<void> {
    if (this.canvasId.length === 0) {
      return;
    }
    try {
      const fresh = await getRokInlineWebHost().fetchCanvasOfflineHtml(this.canvasId);
      if (fresh.trim().length > 0 && fresh !== this.htmlContent && this.lastSourceKey === reqKey) {
        rememberInlineHtml(reqKey, fresh, fresh.length);
        this.htmlContent = fresh;
        this.byteSize = fresh.length;
        this.snapshotUri = lookupInlineSnapshotUriSync(fresh, this.isDark);
        this.mountLiveWeb = true;
        this.reloadInterceptedDoc();
      }
    } catch {}
  }

  @Monitor('agentId', 'canvasId', 'title', 'attachment', 'fallbackHtmlContent')
  onSourceChanged(): void {
    const next = this.sourceKey();
    if (next !== this.lastSourceKey) {
      this.syncCardSource(true);
    }
  }

  @Monitor('ui.effectiveDark')
  onThemeChanged(): void {
    if (this.htmlContent.length === 0) {
      return;
    }
    this.snapshotUri = lookupInlineSnapshotUriSync(this.htmlContent, this.isDark);
    if (this.snapshotUri.length === 0) {
      this.webContentReady = false;
      this.mountLiveWeb = true;
      this.armWebReadyFallbackTimer(650);
    }
    this.reloadInterceptedDoc();
  }

  private reloadInterceptedDoc(): void {
    if (!this.webAttached || this.htmlContent.length === 0) {
      return;
    }
    this.docRev += 1;
    if (!this.webContentReady) {
      this.armWebReadyFallbackTimer(650);
    }
    try {
      this.webCtrl.onActive();
      this.webCtrl.loadUrl(SANDBOX_INLINE_DOC_URL + '?rev=' + String(this.docRev));
    } catch {}
  }

  private toggleInteractiveMode(): void {
    const now = Date.now();
    if (now - this.lastInteractToggleAtMs < 200) {
      return;
    }
    this.lastInteractToggleAtMs = now;
    this.interactiveMode = !this.interactiveMode;
    this.mountLiveWeb = true;
    this.reloadInterceptedDoc();
  }

  private triggerOpenFull(): void {
    const now = Date.now();
    if (now - this.lastOpenTapAtMs < 320) {
      return;
    }
    this.lastOpenTapAtMs = now;
    if (!this.loading && this.htmlContent.length === 0 && this.loadError.length > 0) {
      void this.loadInlineHtml();
    }
    this.onOpenFull(this.htmlContent);
  }

  private formatLoadError(raw: string): string {
    const trimmed = raw.trim();
    if (trimmed.length === 0) {
      return RBL($r('app.string.tap_to_open_html_preview'));
    }
    if (/lies outside the agent'?s media folders/i.test(trimmed)) {
      return RBL($r('app.string.workspace_file_unreadable_on_this_host_tap_f'));
    }
    return trimmed;
  }

  private stageHeightVp(): number {
    return this.interactiveMode ? INTERACTIVE_STAGE_HEIGHT_VP : STAGE_HEIGHT_VP;
  }

  private async loadInlineHtml(): Promise<void> {
    const reqKey = this.sourceKey();
    const seq = ++this.loadReqSeq;
    const cached = readCachedInlineHtmlSync(reqKey);
    if (cached !== null) {
      this.activateHtmlWithSnapshotPolicy(cached.html, cached.byteSize, false);
      return;
    }
    this.loading = true;
    this.loadError = '';
    let loadedHtml: string = '';
    let loadedSize: number = 0;
    try {
      if (this.canvasId.length > 0 || this.attachment !== null) {
        const fetched = await fetchInlineHtmlDeduplicated(reqKey, this.agentId, this.canvasId, this.attachment);
        if (seq !== this.loadReqSeq) {
          return;
        }
        if (fetched !== null && fetched.html.trim().length > 0) {
          loadedHtml = fetched.html;
          loadedSize = fetched.byteSize;
        } else if (this.canvasId.length > 0) {
          this.loadError = RBL($r('app.string.canvas_is_empty'));
        } else if (this.fallbackHtmlContent.trim().length > 0) {
          loadedHtml = this.fallbackHtmlContent;
          loadedSize = this.fallbackHtmlContent.length;
          rememberInlineHtml(reqKey, loadedHtml, loadedSize);
        } else {
          this.loadError = this.formatLoadError('');
        }
      } else if (this.fallbackHtmlContent.trim().length > 0) {
        loadedHtml = this.fallbackHtmlContent;
        loadedSize = this.fallbackHtmlContent.length;
        rememberInlineHtml(reqKey, loadedHtml, loadedSize);
      }
    } catch (err) {
      if (seq !== this.loadReqSeq) {
        return;
      }
      if (this.fallbackHtmlContent.trim().length > 0) {
        loadedHtml = this.fallbackHtmlContent;
        loadedSize = this.fallbackHtmlContent.length;
        rememberInlineHtml(reqKey, loadedHtml, loadedSize);
      } else {
        this.loadError = this.formatLoadError((err as Error).message || '');
      }
    }
    if (seq !== this.loadReqSeq) {
      return;
    }
    if (loadedHtml.length > 0) {
      this.activateHtmlWithSnapshotPolicy(loadedHtml, loadedSize, false);
    } else {
      this.htmlContent = '';
      this.snapshotUri = '';
      this.webContentReady = false;
      this.mountLiveWeb = false;
      this.loading = false;
    }
  }

  private resolvedTitle(): string {
    if (this.title.trim().length > 0) {
      return this.title.trim();
    }
    if (this.attachment !== null && this.attachment.name.trim().length > 0) {
      return this.attachment.name.trim();
    }
    return this.canvasId.length > 0 ? RBL($r('app.string.interactive_canvas')) : 'index.html';
  }

  private resolvedSubtitle(): string {
    if (this.canvasId.length > 0) {
      return RBL($r('app.string.canvas')) + (this.isPublic ? RBL($r('app.string.public_3')) : RBL($r('app.string.private_3')));
    }
    const sizePart = this.byteSize > 0 ? (' · ' + formatBytes(this.byteSize)) : '';
    return RBL($r('app.string.html_preview')) + sizePart;
  }

  build() {
    Column({ space: 0 }) {
      // Top Miniature Sandboxed Live Web Preview Stage (matches Desktop RokCanvasLinkCard)
      Stack({ alignContent: Alignment.Bottom }) {
        // 1. Zero-occlusion underlay: sits BEHIND Web so Rosen never occludes RenderMode.SYNC_RENDER Web.
        //    Renders cached ComponentSnapshot PNG on Frame 0 (0ms blank flash on chat entry), or calm loading stage until Web paints.
        if (this.snapshotUri.length > 0 && !this.interactiveMode) {
          Image(this.snapshotUri)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .syncLoad(true)
            .draggable(false)
        } else if (this.loading || (this.htmlContent.length > 0 && !this.webContentReady)) {
          Column({ space: 8 }) {
            LoadingProgress()
              .width(22)
              .height(22)
              .color(RokColor.textSecondary)
            Text(RBL($r('app.string.rendering_preview')))
              .fontSize(12)
              .fontColor(RokColor.textSecondary)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.webCardFrame)
        } else if (this.htmlContent.length === 0) {
          Column({ space: 8 }) {
            SymbolGlyph(this.canvasId.length > 0 ? $r('sys.symbol.rectangle_on_rectangle') : $r('sys.symbol.globe_badge_heart'))
              .fontSize(26)
              .fontColor([RokColor.blueAccent])
            Text(this.loadError.length > 0 ? this.loadError : RBL($r('app.string.tap_to_open_web_view')))
              .fontSize(12)
              .fontColor(RokColor.textSecondary)
              .maxLines(2)
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16 })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.webCardFrame)
        }

        // 2. Official ArkWeb onInterceptRequest serves in-memory HTML synchronously with RenderMode.SYNC_RENDER.
        //    Sitting in front of the underlay at opacity 0.01 until first paint avoids blank white flashes with zero occlusion deadlock.
        if (this.htmlContent.length > 0 && (this.mountLiveWeb || this.interactiveMode)) {
          Web({ src: SANDBOX_INLINE_DOC_URL, controller: this.webCtrl, renderMode: RenderMode.SYNC_RENDER })
            .id(this.webNodeId)
            .javaScriptAccess(true)
            .domStorageAccess(false)
            .databaseAccess(false)
            .fileAccess(false)
            .onlineImageAccess(false)
            .zoomAccess(this.interactiveMode)
            .backgroundColor(Color.Transparent)
            .opacity(this.webContentReady ? 1.0 : 0.01)
            .cacheMode(CacheMode.None)
            .onControllerAttached(() => {
              this.webAttached = true;
              this.armWebReadyFallbackTimer(650);
              try { this.webCtrl.onActive(); } catch {}
            })
            .onInterceptRequest((event): WebResourceResponse => {
              const reqUrl = (event && event.request ? event.request.getRequestUrl() : '').toLowerCase();
              if (reqUrl.startsWith(SANDBOX_INLINE_DOC_URL)) {
                return createInlineHtmlResponse(
                  buildMiniSandboxedHtml(this.htmlContent, this.isDark, this.interactiveMode)
                );
              }
              return createEmptyBlockedResponse();
            })
            .onLoadIntercept((event): boolean => {
              const reqUrl = (event && event.data ? event.data.getRequestUrl() : '').toLowerCase();
              if (reqUrl === '' ||
                reqUrl.startsWith('about:') ||
                reqUrl.startsWith('data:') ||
                reqUrl.startsWith('blob:') ||
                reqUrl.startsWith(SANDBOX_INLINE_ORIGIN)) {
                return false;
              }
              return true;
            })
            .onFirstContentfulPaint(() => {
              this.scheduleMarkWebContentReady(24);
            })
            .onFirstMeaningfulPaint(() => {
              this.scheduleMarkWebContentReady(16);
            })
            .onPageEnd(() => {
              this.scheduleMarkWebContentReady(48);
            })
            .onRenderExited(() => {
              this.webContentReady = false;
              this.reloadInterceptedDoc();
            })
            .onVisibleAreaChange([0.0, 0.05], (isVisible: boolean) => {
              if (isVisible && this.webAttached) {
                try { this.webCtrl.onActive(); } catch {}
              }
            })
            .hitTestBehavior(this.interactiveMode ? HitTestMode.Default : HitTestMode.None)
            .width('100%')
            .height('100%')
        }

        // 3. In default preview mode: single leaf tap shield + optional color-matched soft bottom fade
        if (!this.interactiveMode) {
          Column() {
            Blank()
            if (this.htmlContent.length > 0 && (this.snapshotUri.length > 0 || this.webContentReady)) {
              Column()
                .width('100%')
                .height(26)
                .linearGradient({
                  direction: GradientDirection.Bottom,
                  colors: this.isDark
                    ? [['#0012141A', 0.0], ['#C812141A', 1.0]]
                    : [['#00FFFFFF', 0.0], ['#C8FFFFFF', 1.0]]
                })
            }
          }
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.triggerOpenFull();
          })
        }
      }
      .width('100%')
      .height(this.stageHeightVp())

      Row()
        .width('100%')
        .height(0.6)
        .backgroundColor(RokColor.cardBorder)

      // Card Footer Metadata & Open Action (mutually exclusive leaf click zones; zero parent .onClick bubbling)
      Row({ space: 10 }) {
        Row({ space: 10 }) {
          Row() {
            RokIcon({
              name: this.canvasId.length > 0 ? 'layers' : 'globe',
              iconSize: 16,
              color: RokColor.blueAccent
            })
          }
          .width(30)
          .height(30)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.accentSoft)
          .borderRadius(9)

          Column({ space: 2 }) {
            Text(this.resolvedTitle())
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.resolvedSubtitle())
              .fontSize(11.5)
              .fontColor(RokColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .alignItems(VerticalAlign.Center)
        .layoutWeight(1)
        .onClick(() => {
          this.triggerOpenFull();
        })

        if (!this.loading && this.htmlContent.length > 0) {
          Row({ space: 4 }) {
            Text(this.interactiveMode ? RBL($r('app.string.done')) : RBL($r('app.string.interact')))
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.interactiveMode ? RokColor.accentText : RokColor.blueAccent)
          }
          .height(28)
          .padding({ left: 10, right: 10 })
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.interactiveMode ? RokColor.blueAccent : RokColor.accentSoft)
          .borderRadius(14)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.toggleInteractiveMode();
          })
        }

        Row({ space: 4 }) {
          Text(RBL($r('app.string.open_3')))
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.accentText)
        }
        .height(28)
        .padding({ left: 11, right: 11 })
        .alignItems(VerticalAlign.Center)
        .backgroundColor(RokColor.accent)
        .borderRadius(14)
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          this.triggerOpenFull();
        })
      }
      .width('100%')
      .padding({ left: 11, right: 11, top: 9, bottom: 9 })
      .backgroundColor(RokColor.cardBg)
    }
    .width(this.cardWidthVp)
    .borderRadius(15)
    .border({
      width: this.interactiveMode ? 1.2 : 0.8,
      color: this.interactiveMode ? RokColor.blueAccent : RokColor.cardBorder
    })
    .clip(true)
  }
}
