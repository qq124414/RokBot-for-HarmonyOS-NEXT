import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { CanvasShareState, isValidPageSlug } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';
import { stagePreviewBufferToLocalFile } from '../chat/AttachmentActionHelper';
import { RokHarmonyShareSession, RokKnockSharePayload } from '../chat/RokHarmonyShareController';

const SANDBOX_CANVAS_BASE_URL: string = 'https://preview.rokbot.local/';

function buildSandboxedCanvasDoc(rawHtml: string, isDark: boolean): string {
  const cspMeta = '<meta http-equiv="Content-Security-Policy" content="' +
    "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; " +
    "img-src data: blob: https://preview.rokbot.local; media-src data: blob:; font-src data:; connect-src 'none'; " +
    "frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'none'" +
    '">';
  const viewportMeta = '<meta name="viewport" content="width=device-width, initial-scale=1.0">';
  const themeStyle = isDark
    ? '<style>:root{color-scheme:dark;}body{margin:0;font-family:sans-serif;}</style>'
    : '<style>:root{color-scheme:light;}body{margin:0;font-family:sans-serif;}</style>';
  const headInjection = cspMeta + viewportMeta + themeStyle;
  if (/<head[\s>]/i.test(rawHtml)) {
    return rawHtml.replace(/<head([^>]*)>/i, '<head$1>' + headInjection);
  }
  if (/<html[\s>]/i.test(rawHtml)) {
    return rawHtml.replace(/<html([^>]*)>/i, '<html$1><head>' + headInjection + '</head>');
  }
  return '<!doctype html><html><head><meta charset="utf-8">' + headInjection + '</head><body>' + rawHtml + '</body></html>';
}

// Offline sandboxed Canvas Stage matching iOS RBCanvas.m:
// Fetches HTML with device credential via RokCore, loads via loadData with zero JS bridge,
// and blocks all external http/https/ws/wss network requests in onLoadIntercept.
@Builder
export function CanvasStageRouteBuilder(): void {
  RokRouteDestination({ routeName: 'canvas' }) {
    CanvasStageRouteView()
  }
}

@ComponentV2
struct CanvasStageRouteView {
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    CanvasStagePage({
      canvasId: this.ws.activeCanvasId,
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct CanvasStagePage {
  @Param canvasId: string = '';
  private get isDark(): boolean { return this.ui.effectiveDark; }
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Local htmlContent: string = '';
  @Local loading: boolean = true;
  @Local shareOpen: boolean = false;
  @Local shareBusyAction: string = ''; // '' | 'enable' | 'disable' | 'regenerate'
  @Local copiedNotice: boolean = false;
  @Local draftPageSlug: string = '';
  @Local savingSlug: boolean = false;
  @Local shareState: CanvasShareState = {
    canvasId: '',
    title: '',
    isPublic: false,
    publicUrl: '',
    updatedAtMs: 0
  };

  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }

  private readonly webController: webview.WebviewController = new webview.WebviewController();
  private webAttached: boolean = false;
  private loadedCanvasSig: string = '';
  private blankRetryCount: number = 0;
  private readonly store: RokAppStore = RokAppStore.getInstance();
  private readonly knockShareSession: RokHarmonyShareSession = new RokHarmonyShareSession();

  aboutToAppear(): void {
    this.knockShareSession.bind(async (): Promise<RokKnockSharePayload | null> => {
      const title = this.shareState.title || 'canvas.html';
      if (this.shareState.isPublic && this.shareState.publicUrl.trim().length > 0) {
        return {
          hyperlinkUrl: this.shareState.publicUrl.trim(),
          title: title
        };
      }
      if (this.htmlContent.trim().length > 0) {
        const ctx = this.getUiContext();
        const bytes = new util.TextEncoder().encodeInto(this.htmlContent);
        const fileName = /\.html?$/i.test(title) ? title : (title + '.html');
        const localPath = stagePreviewBufferToLocalFile(ctx, fileName, 'text/html', bytes);
        return {
          localFilePath: localPath,
          title: fileName,
          mimeType: 'text/html'
        };
      }
      return null;
    });
    void this.loadStage();
  }

  aboutToDisappear(): void {
    this.knockShareSession.unbind();
    this.webAttached = false;
    this.loadedCanvasSig = '';
    this.blankRetryCount = 0;
  }

  @Monitor('canvasId')
  onCanvasIdChanged(): void {
    void this.loadStage();
  }


  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private pushCanvasHtmlToWebView(force: boolean = false): void {
    if (!this.webAttached || this.htmlContent.length === 0) {
      return;
    }
    const sig = this.canvasId + ':' + (this.isDark ? 'd:' : 'l:') + String(this.htmlContent.length);
    if (!force && this.loadedCanvasSig === sig) {
      return;
    }
    const safeDoc = buildSandboxedCanvasDoc(this.htmlContent, this.isDark);
    try {
      this.webController.loadData(safeDoc, 'text/html', 'UTF-8', SANDBOX_CANVAS_BASE_URL, ' ');
      this.loadedCanvasSig = sig;
      return;
    } catch {}
    try {
      const bytes = new util.TextEncoder().encodeInto(safeDoc);
      const b64 = new util.Base64Helper().encodeToStringSync(bytes);
      this.webController.loadData(b64, 'text/html', 'base64');
      this.loadedCanvasSig = sig;
    } catch {}
  }

  private async loadStage(): Promise<void> {
    if (this.canvasId.length === 0) {
      return;
    }
    this.loading = true;
    this.webAttached = false;
    this.loadedCanvasSig = '';
    try {
      const core = this.store.requireCore();
      this.shareState = await core.getCanvasShareState(this.canvasId);
      try {
        const meta = await core.getCanvasPageMetadata(this.canvasId);
        if (meta.pageSlug.length > 0) this.draftPageSlug = meta.pageSlug;
      } catch {}
      this.htmlContent = await core.fetchCanvasOfflineHtml(this.canvasId);
    } catch {
      this.htmlContent = '<html><body><p style="font-family:sans-serif;padding:24px;">Canvas unavailable</p></body></html>';
    }
    this.loading = false;
    if (this.webAttached && this.htmlContent.length > 0) {
      this.pushCanvasHtmlToWebView(true);
    }
  }

  private async togglePublicAccess(makePublic: boolean, regenerate: boolean): Promise<void> {
    if (this.shareBusyAction.length > 0) {
      return;
    }
    const action = regenerate ? 'regenerate' : (makePublic ? 'enable' : 'disable');
    this.shareBusyAction = action;
    RokHarmonyEffects.hapticTap();
    try {
      const core = this.store.requireCore();
      const nextState = await core.setCanvasVisibility(this.canvasId, makePublic, regenerate);
      this.shareState = nextState;
      if (nextState.isPublic) {
        try {
          const meta = await core.getCanvasPageMetadata(this.canvasId);
          if (meta.pageSlug.length > 0) this.draftPageSlug = meta.pageSlug;
          if (meta.pageUrl.length > 0) {
            this.shareState = {
              canvasId: nextState.canvasId,
              title: nextState.title,
              isPublic: nextState.isPublic,
              publicUrl: meta.pageUrl,
              updatedAtMs: nextState.updatedAtMs
            };
          }
        } catch {}
      }
      RokHarmonyEffects.hapticSuccess();
      const msg = regenerate
        ? RBL($r('app.string.canvas_link_regenerated_toast'))
        : (makePublic ? RBL($r('app.string.canvas_public_enabled_toast')) : RBL($r('app.string.canvas_public_disabled_toast')));
      RokHarmonyEffects.showSnackBar(this.getUIContext(), msg);
    } catch (err) {
      RokHarmonyEffects.hapticWarning();
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.could_not_update_sharing')),
        true
      );
    } finally {
      this.shareBusyAction = '';
    }
  }

  private async saveCustomSlug(): Promise<void> {
    const clean = this.draftPageSlug.trim().toLowerCase();
    if (!isValidPageSlug(clean)) {
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.u131_canvas_slug_invalid')), true);
      return;
    }
    this.savingSlug = true;
    try {
      const updated = await this.store.requireCore().setCanvasPageSlug(this.canvasId, clean);
      this.draftPageSlug = updated.pageSlug || clean;
      if (updated.pageUrl.length > 0) {
        this.shareState = {
          canvasId: this.shareState.canvasId,
          title: this.shareState.title,
          isPublic: this.shareState.isPublic,
          publicUrl: updated.pageUrl,
          updatedAtMs: Date.now()
        };
      }
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.u131_canvas_slug_saved')));
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.u131_canvas_slug_invalid')),
        true
      );
    } finally {
      this.savingSlug = false;
    }
  }

  private copyPublicUrl(): void {
    if (this.shareState.publicUrl.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.shareState.publicUrl);
      void pasteboard.getSystemPasteboard().setData(data);
      this.copiedNotice = true;
      setTimeout(() => {
        this.copiedNotice = false;
      }, 1500);
    } catch {}
  }

  private openInSystemBrowser(): void {
    if (this.shareState.publicUrl.length === 0) {
      return;
    }
    try {
      void this.getUiContext().openLink(this.shareState.publicUrl, { appLinkingOnly: false });
    } catch {}
  }

  @Builder
  private buildShareSheet() {
    Column({ space: 14 }) {
      Row()
        .width(36)
        .height(4)
        .borderRadius(2)
        .backgroundColor(RokColor.divider)
        .margin({ top: 10 })

      Row() {
        Text(RBL($r('app.string.canvas_sharing')))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.textPrimary)
          .layoutWeight(1)
        Row() {
          RokIcon({ name: 'close', iconSize: 18, color: RokColor.textSecondary })
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(16)
        .onClick(() => { this.shareOpen = false; })
      }
      .width('100%')

      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(RBL($r('app.string.public_access')))
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)
            Text(RBL($r('app.string.anyone_with_the_link_can_view_this_canvas')))
              .fontSize(12)
              .fontColor(RokColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          RokStatusBadge({
            text: this.shareState.isPublic ? RBL($r('app.string.public_2')) : RBL($r('app.string.private_2')),
            tone: this.shareState.isPublic ? 'success' : 'neutral',
            pulse: this.shareBusyAction === 'enable' || this.shareBusyAction === 'disable',
            compact: true
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (!this.shareState.isPublic) {
          Button({ type: ButtonType.Capsule, stateEffect: true }) {
            Row({ space: 8 }) {
              if (this.shareBusyAction === 'enable') {
                LoadingProgress().width(16).height(16).color(RokColor.accentText)
              } else {
                RokIcon({ name: 'globe', iconSize: 15, color: RokColor.accentText })
              }
              Text(this.shareBusyAction === 'enable'
                ? RBL($r('app.string.canvas_enabling_public_btn'))
                : RBL($r('app.string.canvas_enable_public_btn')))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.accentText)
            }
          }
          .width('100%')
          .height(42)
          .backgroundColor(RokColor.accent)
          .enabled(this.shareBusyAction.length === 0)
          .clickEffect(RokHarmonyEffects.tactileFirm())
          .onClick(() => {
            void this.togglePublicAccess(true, false);
          })
        } else {
          Button({ type: ButtonType.Capsule, stateEffect: true }) {
            Row({ space: 8 }) {
              if (this.shareBusyAction === 'disable') {
                LoadingProgress().width(16).height(16).color(RokColor.danger)
              } else {
                RokIcon({ name: 'lock', iconSize: 15, color: RokColor.danger })
              }
              Text(this.shareBusyAction === 'disable'
                ? RBL($r('app.string.canvas_disabling_public_btn'))
                : RBL($r('app.string.canvas_disable_public_btn')))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(RokColor.danger)
            }
          }
          .width('100%')
          .height(40)
          .backgroundColor(RokColor.dangerSoft)
          .enabled(this.shareBusyAction.length === 0)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            void this.togglePublicAccess(false, false);
          })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(16)
      .backgroundColor(RokColor.cardBg)
      .borderRadius(18)
      .border({ width: 1, color: RokColor.cardBorder })

      if (this.shareState.isPublic && this.shareState.publicUrl.length > 0) {
        Column({ space: 10 }) {
          Text(this.shareState.publicUrl)
            .fontSize(12)
            .fontFamily('monospace')
            .fontColor(RokColor.textSecondary)
            .wordBreak(WordBreak.BREAK_ALL)
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')

          Row({ space: 10 }) {
            Button(this.copiedNotice ? RBL($r('app.string.copied')) : RBL($r('app.string.copy_link')))
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .fontColor(RokColor.accentText)
              .backgroundColor(RokColor.accent)
              .borderRadius(12)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => this.copyPublicUrl())

            Button(RBL($r('app.string.open_in_browser')))
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .fontColor(RokColor.textPrimary)
              .backgroundColor(RokColor.accentSoft)
              .borderRadius(12)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => this.openInSystemBrowser())
          }
          .width('100%')

          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Row({ space: 6 }) {
              if (this.shareBusyAction === 'regenerate') {
                LoadingProgress().width(14).height(14).color(RokColor.warning)
              }
              Text(this.shareBusyAction === 'regenerate'
                ? RBL($r('app.string.canvas_regenerating_link_btn'))
                : RBL($r('app.string.regenerate_link_revokes_old_link')))
                .fontSize(13)
                .fontColor(RokColor.warning)
            }
          }
          .width('100%')
          .height(38)
          .backgroundColor(RokColor.warningSoft)
          .borderRadius(12)
          .enabled(this.shareBusyAction.length === 0)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            void this.togglePublicAccess(true, true);
          })

          Column({ space: 6 }) {
            Text(RBL($r('app.string.u131_canvas_custom_slug')))
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textSecondary)
            Row({ space: 8 }) {
              TextInput({
                placeholder: RBL($r('app.string.u131_canvas_slug_placeholder')),
                text: this.draftPageSlug
              })
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .backgroundColor(RokColor.inputBg)
                .borderRadius(10)
                .onChange((val: string) => { this.draftPageSlug = val; })
              Button({ type: ButtonType.Normal, stateEffect: true }) {
                Row({ space: 5 }) {
                  if (this.savingSlug) {
                    LoadingProgress().width(14).height(14).color(RokColor.accentText)
                  }
                  Text(RBL($r('app.string.save_2')))
                    .fontSize(13)
                    .fontColor(RokColor.accentText)
                }
              }
              .height(38)
              .padding({ left: 14, right: 14 })
              .backgroundColor(RokColor.accent)
              .borderRadius(10)
              .enabled(!this.savingSlug && this.shareBusyAction.length === 0 && this.draftPageSlug.trim().length > 0)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => { void this.saveCustomSlug(); })
            }
            .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }
        .width('100%')
        .padding(16)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(18)
        .border({ width: 1, color: RokColor.cardBorder })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, bottom: Math.max(28, this.avoidBottomVp + 16) })
    .backgroundColor(RokColor.bgElevated)
    .borderRadius({ topLeft: 24, topRight: 24 })
  }

  build() {
    Column() {
      // Stage Toolbar (matches RBCanvasStage: 返回聊天, title + 私有/公开, 刷新, 分享, 关闭)
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          RokIcon({ name: 'chevronLeft', iconSize: 17, color: RokColor.textPrimary })
          Text(RBL($r('app.string.back_2')))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(RokColor.textPrimary)
        }
        .height(32)
        .padding({ left: 8, right: 10 })
        .backgroundColor(RokColor.cardBg)
        .borderRadius(16)
        .onClick(() => this.onClose())

        Column({ space: 2 }) {
          Text(this.shareState.title || RBL($r('app.string.canvas_stage')))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 4 }) {
            RokIcon({
              name: this.shareState.isPublic ? 'globe' : 'lock',
              iconSize: 11,
              color: this.shareState.isPublic ? RokColor.success : RokColor.textSecondary
            })
            Text(this.shareState.isPublic ? RBL($r('app.string.public_2')) : RBL($r('app.string.private_2')))
              .fontSize(11)
              .fontColor(this.shareState.isPublic ? RokColor.success : RokColor.textSecondary)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row() {
          RokIcon({ name: 'refresh', iconSize: 16, color: RokColor.textPrimary })
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(16)
        .onClick(() => {
          void this.loadStage();
        })

        Row() {
          RokIcon({ name: 'share', iconSize: 16, color: RokColor.textPrimary })
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(16)
        .bindSheet(this.shareOpen, this.buildShareSheet(), {
          height: SheetSize.FIT_CONTENT,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: RokColor.bgSecondary,
          onDisappear: () => {
            this.shareOpen = false;
          }
        })
        .onClick(() => {
          this.shareOpen = true;
        })
      }
      .width('100%')
      .padding({
        left: 12,
        right: 12,
        top: Math.max(10, this.avoidTopVp + 6),
        bottom: 10
      })
      .backgroundColor(RokColor.bgElevated)
      .border({ width: { bottom: 1 }, color: RokColor.divider })

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Web({ src: '', controller: this.webController })
          .javaScriptAccess(true)
          .domStorageAccess(false)
          .fileAccess(false)
          .onlineImageAccess(false)
          .cacheMode(CacheMode.None)
          .onControllerAttached(() => {
            this.webAttached = true;
            this.blankRetryCount = 0;
            this.pushCanvasHtmlToWebView(true);
          })
          .onPageEnd((event) => {
            const endedUrl = event ? (event.url || '').toLowerCase() : '';
            if ((endedUrl === '' || endedUrl === 'about:blank') && this.htmlContent.length > 0 && this.blankRetryCount < 2) {
              this.blankRetryCount += 1;
              this.loadedCanvasSig = '';
              this.pushCanvasHtmlToWebView(true);
            }
          })
          .onLoadIntercept((event) => {
            const url = event.data.getRequestUrl().toLowerCase();
            if (url === '' || url === 'about:blank' || url.startsWith('about:') || url.startsWith('data:') ||
              url.startsWith('blob:') || url.startsWith(SANDBOX_CANVAS_BASE_URL)) {
              return false;
            }
            // Block every external network load strictly (offline canvas sandbox)
            return true;
          })
          .width('100%')
          .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ bottom: this.avoidBottomVp })
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
