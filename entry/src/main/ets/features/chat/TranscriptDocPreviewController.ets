import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import {
  AttachmentTextPreview,
  detectCodeLanguage,
  extractInlineHtmlBlock,
  TranscriptAttachment
} from '@rokbot/core';
import { detectOfficeDocumentKind } from '../../components/common/RokOfficeHtmlRenderer';
import { RokAppStore } from '../../state/RokAppStore';
import { RBL } from '../../theme/RokLocalize';
import {
  exportLocalTempFileToPicker,
  inferStandardMimeType,
  openAttachmentInHarmonySystemPreview,
  openHarmonyNativePreviewOrShare,
  resolveAttachmentToLocalStaging,
  saveTranscriptAttachmentToSystemFiles
} from './AttachmentActionHelper';
import { isMessageHtmlAttachment } from './cards/MessageAttachmentsGrid';
import { loadOfficeHtmlPreviewFromLocalFile } from './OfficePreviewLoader';
import { RokHarmonyShareSession, RokKnockSharePayload } from './RokHarmonyShareController';

@ObservedV2
export class TranscriptDocPreviewController {
  @Trace open: boolean = false;
  @Trace loading: boolean = false;
  @Trace pdfLocalPath: string = '';
  @Trace stagedLocalPath: string = '';
  @Trace officePlainText: string = '';
  @Trace preview: AttachmentTextPreview = {
    ok: false,
    kind: 'text',
    title: '',
    mimeType: 'text/plain',
    text: '',
    sizeBytes: 0,
    truncated: false,
    error: ''
  };

  private activeAgentId: string = '';
  private activeAttachment: TranscriptAttachment | null = null;
  private openedAtMs: number = 0;
  private openingAnimationInFlight: boolean = false;
  private openDelayTimer: number = -1;
  private openingFallbackTimer: number = -1;
  private loadSeq: number = 0;
  // ArkUI fires a dismissed sheet's onDisappear only after its ~600ms exit animation. If the user re-opens
  // a preview during that window, the stale onDisappear must not tear down the freshly opened sheet.
  private openRequestSeq: number = 0;
  private appearedRequestSeq: number = 0;
  private closingRequestSeqs: Array<number> = [];
  private readonly shareSession: RokHarmonyShareSession = new RokHarmonyShareSession();

  private clearTimers(): void {
    if (this.openDelayTimer >= 0) {
      clearTimeout(this.openDelayTimer);
      this.openDelayTimer = -1;
    }
    if (this.openingFallbackTimer >= 0) {
      clearTimeout(this.openingFallbackTimer);
      this.openingFallbackTimer = -1;
    }
  }

  private armOpeningWindow(): void {
    this.openedAtMs = Date.now();
    this.openingAnimationInFlight = true;
    if (this.openingFallbackTimer >= 0) {
      clearTimeout(this.openingFallbackTimer);
    }
    this.openingFallbackTimer = setTimeout(() => {
      this.openingFallbackTimer = -1;
      this.openingAnimationInFlight = false;
    }, 750);
  }

  private scheduleRootSheetOpen(): void {
    this.armOpeningWindow();
    if (this.open) {
      return;
    }
    if (this.openDelayTimer >= 0) {
      return;
    }
    this.openRequestSeq += 1;
    // Let short-tap TouchUp, List/ListItem PanRecognizer, and ClickEffect settle before mounting SheetWrapper.
    this.openDelayTimer = setTimeout(() => {
      this.openDelayTimer = -1;
      this.armOpeningWindow();
      this.open = true;
    }, 32);
  }

  onSheetWillAppear(abilityCtx: common.UIAbilityContext, store: RokAppStore): void {
    this.appearedRequestSeq = this.openRequestSeq;
    this.armOpeningWindow();
    this.shareSession.bind(async (): Promise<RokKnockSharePayload | null> => {
      const att = this.activeAttachment;
      if (att === null) {
        return null;
      }
      const localPath = this.stagedLocalPath.length > 0
        ? this.stagedLocalPath
        : await resolveAttachmentToLocalStaging(
            abilityCtx,
            store,
            this.activeAgentId,
            att,
            '',
            (this.preview.ok && this.preview.kind !== 'office' && this.preview.kind !== 'pdf') ? this.preview.text : ''
          );
      if (localPath.length === 0) {
        return null;
      }
      return {
        localFilePath: localPath,
        title: att.name || this.preview.title || 'document',
        mimeType: this.preview.mimeType || att.mimeType
      };
    });
  }

  onSheetAppear(): void {
    this.openingAnimationInFlight = false;
    if (this.openingFallbackTimer >= 0) {
      clearTimeout(this.openingFallbackTimer);
      this.openingFallbackTimer = -1;
    }
  }

  handleWillDismiss(dismissAction: DismissSheetAction): void {
    const elapsed = Date.now() - this.openedAtMs;
    if ((dismissAction.reason === DismissReason.TOUCH_OUTSIDE ||
      dismissAction.reason === DismissReason.SLIDE_DOWN) &&
      (this.openingAnimationInFlight || elapsed < 680)) {
      return;
    }
    this.close();
    dismissAction.dismiss();
  }

  onSheetWillDisappear(): void {
    this.closingRequestSeqs.push(this.appearedRequestSeq);
    if (this.closingRequestSeqs.length > 8) {
      this.closingRequestSeqs.shift();
    }
  }

  onSheetDisappear(): void {
    const closingSeq = this.closingRequestSeqs.length > 0
      ? (this.closingRequestSeqs.shift() as number)
      : this.appearedRequestSeq;
    if (closingSeq !== this.openRequestSeq) {
      // Late callback from an older sheet whose exit animation overlapped a newer open request.
      return;
    }
    this.clearTimers();
    this.openingAnimationInFlight = false;
    this.open = false;
    this.shareSession.unbind();
  }

  close(): void {
    this.loadSeq += 1;
    this.clearTimers();
    this.openingAnimationInFlight = false;
    this.open = false;
    this.shareSession.unbind();
  }

  openSystemPreview(abilityCtx: common.UIAbilityContext, uiCtx: UIContext, store: RokAppStore): void {
    const target = this.activeAttachment;
    if (target === null) {
      return;
    }
    const staged = this.stagedLocalPath;
    const isBinaryDoc = this.preview.kind === 'office' || this.preview.kind === 'pdf';
    const inlineText = (!isBinaryDoc && this.preview.ok && !this.preview.truncated) ? this.preview.text : '';
    if (this.preview.kind !== 'html' && this.preview.kind !== 'office') {
      this.close();
    }
    if (staged.length > 0) {
      const mime = inferStandardMimeType(target.name || staged, target.mimeType);
      void openHarmonyNativePreviewOrShare(abilityCtx, staged, target.name || 'attachment', mime).then((opened: boolean) => {
        if (!opened) {
          void exportLocalTempFileToPicker(abilityCtx, uiCtx, staged, target.name || 'attachment');
        }
      });
      return;
    }
    void openAttachmentInHarmonySystemPreview(abilityCtx, uiCtx, store, this.activeAgentId, target, '', inlineText);
  }

  saveToFiles(abilityCtx: common.UIAbilityContext, uiCtx: UIContext, store: RokAppStore): void {
    const target = this.activeAttachment;
    if (target === null) {
      return;
    }
    if (this.stagedLocalPath.length > 0) {
      void exportLocalTempFileToPicker(abilityCtx, uiCtx, this.stagedLocalPath, target.name || 'attachment');
      return;
    }
    const isBinaryDoc = this.preview.kind === 'office' || this.preview.kind === 'pdf';
    const inlineText = (!isBinaryDoc && this.preview.ok && !this.preview.truncated) ? this.preview.text : '';
    void saveTranscriptAttachmentToSystemFiles(abilityCtx, uiCtx, store, this.activeAgentId, target, '', inlineText);
  }

  async openDocumentOrPdf(
    abilityCtx: common.UIAbilityContext,
    store: RokAppStore,
    agentId: string,
    att: TranscriptAttachment,
    entryText: string,
    preloadedText: string = '',
    preloadedKind: string = '',
    isPdf: boolean = false
  ): Promise<void> {
    const seq = ++this.loadSeq;
    const resolvedAtt = store.resolveTranscriptAttachment(agentId, att);
    this.activeAgentId = agentId;
    this.activeAttachment = resolvedAtt;
    this.pdfLocalPath = '';
    this.stagedLocalPath = '';
    this.officePlainText = '';

    const probeName = resolvedAtt.name || resolvedAtt.path || (resolvedAtt.url.startsWith('data:') ? '' : resolvedAtt.url);
    const officeKind = preloadedKind === 'office'
      ? (detectOfficeDocumentKind(probeName, resolvedAtt.mimeType) || 'word')
      : detectOfficeDocumentKind(probeName, resolvedAtt.mimeType);

    if (!isPdf && officeKind.length > 0) {
      const resolvedMime = inferStandardMimeType(probeName, resolvedAtt.mimeType);
      this.preview = {
        ok: false,
        kind: 'office',
        title: resolvedAtt.name || 'document',
        mimeType: resolvedMime,
        text: '',
        sizeBytes: resolvedAtt.sizeBytes,
        truncated: false,
        error: ''
      };
      this.loading = true;
      this.scheduleRootSheetOpen();
      try {
        const localPath = await resolveAttachmentToLocalStaging(abilityCtx, store, agentId, resolvedAtt, '', '');
        if (seq !== this.loadSeq) {
          return;
        }
        if (localPath.length === 0) {
          throw new Error(RBL($r('app.string.failed_to_read_document')));
        }
        this.stagedLocalPath = localPath;
        const parsed = await loadOfficeHtmlPreviewFromLocalFile(abilityCtx, localPath, resolvedAtt.name || localPath, resolvedMime);
        if (seq !== this.loadSeq) {
          return;
        }
        if (parsed.ok && parsed.html.length > 0) {
          this.officePlainText = parsed.plainText;
          this.preview = {
            ok: true,
            kind: 'office',
            title: resolvedAtt.name || 'document',
            mimeType: resolvedMime,
            text: parsed.html,
            sizeBytes: resolvedAtt.sizeBytes > 0 ? resolvedAtt.sizeBytes : parsed.sizeBytes,
            truncated: false,
            error: ''
          };
          return;
        }
        if (!parsed.isZipContainer) {
          this.close();
          await openHarmonyNativePreviewOrShare(abilityCtx, localPath, resolvedAtt.name || 'document', resolvedMime);
          return;
        }
        this.preview = {
          ok: false,
          kind: 'office',
          title: resolvedAtt.name || 'document',
          mimeType: resolvedMime,
          text: '',
          sizeBytes: resolvedAtt.sizeBytes > 0 ? resolvedAtt.sizeBytes : parsed.sizeBytes,
          truncated: false,
          error: parsed.error
        };
      } catch (err) {
        if (seq !== this.loadSeq) {
          return;
        }
        this.preview = {
          ok: false,
          kind: 'office',
          title: resolvedAtt.name || 'document',
          mimeType: resolvedMime,
          text: '',
          sizeBytes: resolvedAtt.sizeBytes,
          truncated: false,
          error: (err as Error).message || RBL($r('app.string.failed_to_read_document'))
        };
      } finally {
        if (seq === this.loadSeq) {
          this.loading = false;
        }
      }
      return;
    }

    if (isPdf) {
      this.preview = {
        ok: false,
        kind: 'pdf',
        title: resolvedAtt.name || 'document.pdf',
        mimeType: 'application/pdf',
        text: '',
        sizeBytes: resolvedAtt.sizeBytes,
        truncated: false,
        error: ''
      };
      this.loading = true;
      this.scheduleRootSheetOpen();
      try {
        const localPath = await resolveAttachmentToLocalStaging(abilityCtx, store, agentId, resolvedAtt, '', '');
        if (seq !== this.loadSeq) {
          return;
        }
        if (localPath.length === 0) {
          throw new Error(RBL($r('app.string.could_not_stage_pdf_file')));
        }
        this.pdfLocalPath = localPath;
        this.stagedLocalPath = localPath;
        this.preview = {
          ok: true,
          kind: 'pdf',
          title: resolvedAtt.name || 'document.pdf',
          mimeType: 'application/pdf',
          text: '',
          sizeBytes: resolvedAtt.sizeBytes,
          truncated: false,
          error: ''
        };
      } catch (err) {
        if (seq !== this.loadSeq) {
          return;
        }
        this.preview = {
          ok: false,
          kind: 'pdf',
          title: resolvedAtt.name || 'document.pdf',
          mimeType: 'application/pdf',
          text: '',
          sizeBytes: resolvedAtt.sizeBytes,
          truncated: false,
          error: (err as Error).message || RBL($r('app.string.failed_to_load_pdf_document'))
        };
      } finally {
        if (seq === this.loadSeq) {
          this.loading = false;
        }
      }
      return;
    }

    const isHtml = preloadedKind === 'html' || isMessageHtmlAttachment(resolvedAtt);
    const detectedLang = detectCodeLanguage(resolvedAtt.name || resolvedAtt.path || resolvedAtt.url, resolvedAtt.mimeType);
    const initialKind = preloadedKind.length > 0
      ? preloadedKind
      : (isHtml ? 'html' : (detectedLang.isCode ? 'code' : 'text'));

    if (preloadedText.trim().length > 0) {
      this.preview = {
        ok: true,
        kind: initialKind,
        title: resolvedAtt.name || (isHtml ? 'preview.html' : RBL($r('app.string.document_preview'))),
        mimeType: isHtml ? 'text/html' : (resolvedAtt.mimeType || 'text/plain'),
        text: preloadedText,
        sizeBytes: resolvedAtt.sizeBytes > 0 ? resolvedAtt.sizeBytes : preloadedText.length,
        truncated: false,
        error: ''
      };
      this.loading = false;
      this.scheduleRootSheetOpen();
      return;
    }

    this.preview = {
      ok: false,
      kind: initialKind,
      title: resolvedAtt.name || RBL($r('app.string.document_preview')),
      mimeType: resolvedAtt.mimeType || 'text/plain',
      text: '',
      sizeBytes: resolvedAtt.sizeBytes,
      truncated: false,
      error: ''
    };
    this.loading = true;
    this.scheduleRootSheetOpen();
    try {
      const res = await store.requireCore().readAttachmentTextPreview(agentId, resolvedAtt);
      if (seq !== this.loadSeq) {
        return;
      }
      if (!res.ok && isHtml) {
        const inlineHtml = extractInlineHtmlBlock(entryText);
        if (inlineHtml.length > 0) {
          this.preview = {
            ok: true,
            kind: 'html',
            title: resolvedAtt.name || 'index.html',
            mimeType: 'text/html',
            text: inlineHtml,
            sizeBytes: inlineHtml.length,
            truncated: false,
            error: ''
          };
          return;
        }
      }
      this.preview = res;
    } catch (err) {
      if (seq !== this.loadSeq) {
        return;
      }
      if (isHtml) {
        const inlineHtml = extractInlineHtmlBlock(entryText);
        if (inlineHtml.length > 0) {
          this.preview = {
            ok: true,
            kind: 'html',
            title: resolvedAtt.name || 'index.html',
            mimeType: 'text/html',
            text: inlineHtml,
            sizeBytes: inlineHtml.length,
            truncated: false,
            error: ''
          };
          return;
        }
      }
      this.preview = {
        ok: false,
        kind: initialKind,
        title: resolvedAtt.name || RBL($r('app.string.document_preview')),
        mimeType: resolvedAtt.mimeType || 'text/plain',
        text: '',
        sizeBytes: resolvedAtt.sizeBytes,
        truncated: false,
        error: (err as Error).message || RBL($r('app.string.failed_to_read_document'))
      };
    } finally {
      if (seq === this.loadSeq) {
        this.loading = false;
      }
    }
  }
}
