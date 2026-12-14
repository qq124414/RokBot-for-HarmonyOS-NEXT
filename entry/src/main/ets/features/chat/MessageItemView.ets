import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { curves } from '@kit.ArkUI';
import { fileUri } from '@kit.CoreFileKit';
import {
  cloneEntry,
  extractPluginLinksFromText,
  isLocalBundleFileUri,
  PluginUiLinkRef,
  RokAgentSummary,
  TranscriptAttachment,
  TranscriptCanvasRef,
  TranscriptEntry,
  TranscriptToolCall
} from '@rokbot/core';
import { ActiveSheetKind, RokAppStore, RokEntryStreamListener } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatShortTime, RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokAttachmentPreviewSheet } from '../../components/common/RokAttachmentPreviewSheet';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokIcon } from '../../components/common/RokIcon';
import { detectOfficeDocumentKind, isOoxmlOfficeDocument } from '../../components/common/RokOfficeHtmlRenderer';
import { RokInlineWebCard } from '../../components/common/RokInlineWebCard';
import { RokMarkdownPreviewText, RokMarkdownView } from '../../components/markdown/RokMarkdownView';
import {
  exportLocalTempFileToPicker,
  inferStandardMimeType,
  isRichTextPreviewableName,
  openAttachmentGalleryInHarmonySystemPreview,
  openAttachmentInHarmonySystemPreview,
  openHarmonyNativePreviewOrShare,
  openHarmonySystemShare,
  peekStoreCachedImageSource,
  resolveAttachmentToLocalStaging,
  saveAttachmentImageToGallery,
  saveMultipleAttachmentImagesToGallery,
  saveTranscriptAttachmentToSystemFiles,
  stagePreviewBufferToLocalFile
} from './AttachmentActionHelper';
import {
  initialMessageRowWidthVp,
  rememberImageAspectRatio,
  ReuseBubbleRevealFrameCallback
} from './cards/BubbleImageLayoutHelper';
import {
  computeMessageAttachmentKey,
  isMessageImageAttachment,
  MessageAttachmentsGrid
} from './cards/MessageAttachmentsGrid';
import { TranscriptDocPreviewController } from './TranscriptDocPreviewController';
import { MessageActionPopover, sendQuickMessageReaction } from './MessageActionPopover';
import {
  MessageAutomationRerunList,
  MessageBoxHandoffCard,
  MessageQuestionWidgetCard,
  MessageSecretRequestCard,
  MessageStructuredHeaderCard,
  MessageUserFormCard,
  resolveStructuredCardBadgeText
} from './cards/MessageInteractiveCards';
import {
  isApprovalToolCall,
  MessageActivityTrailCard,
  MessageAutomationEventRow,
  MessageToolApprovalList,
  resolveToolIconName
} from './cards/MessageToolAndTrailCards';
import { MessageVoiceCallCard } from './cards/MessageVoiceCallCard';
import { MessageReactionBadgesRow } from './cards/MessageReactionBadgesRow';
import {
  computeThinkingHeaderText,
  filterApprovalToolCalls,
  filterThinkingToolCalls,
  formatThinkingToolLabel,
  resolveEntrySenderAgent,
  resolveEntrySenderLabel
} from './cards/MessageEntryHelpers';
import {
  MessageAutomationSuggestionCard,
  MessagePluginLinkCards
} from './cards/MessageUpstreamCards';

export {
  exportLocalTempFileToPicker,
  inferStandardMimeType,
  isRichTextPreviewableName,
  openAttachmentGalleryInHarmonySystemPreview,
  openAttachmentInHarmonySystemPreview,
  openHarmonyNativePreviewOrShare,
  openHarmonySystemShare,
  peekStoreCachedImageSource,
  resolveAttachmentToLocalStaging,
  saveAttachmentImageToGallery,
  saveMultipleAttachmentImagesToGallery,
  saveTranscriptAttachmentToSystemFiles,
  stagePreviewBufferToLocalFile
} from './AttachmentActionHelper';

@ReusableV2
@ComponentV2
export struct MessageItemView {
  @Param entry: TranscriptEntry = {
    id: '',
    seq: 0,
    agentId: '',
    senderName: '',
    senderAgentId: '',
    role: 'assistant',
    text: '',
    reasoningText: '',
    streaming: false,
    status: 'sent',
    replyToId: '',
    replyPreview: '',
    timestampMs: 0,
    attachments: [],
    toolCalls: [],
    canvases: [],
    automations: []
  };
  @Param isGroupChat: boolean = false;
  @Param useExternalImageCover: boolean = false;
  @Param useExternalDocSheet: boolean = false;
  @Param animateAppear: boolean = false;

  @Event onReply: (entry: TranscriptEntry) => void = () => {};
  @Event onOpenImagePreview: (
    agentId: string,
    att: TranscriptAttachment,
    resolvedSrc: string,
    galleryItems?: Array<TranscriptAttachment>,
    gallerySources?: Array<string>,
    activeIndex?: number
  ) => void = () => {};
  @Event onOpenDocSheet: (
    agentId: string,
    att: TranscriptAttachment,
    entryText: string,
    preloadedText: string,
    preloadedKind: string,
    isPdf: boolean
  ) => void = () => {};
  @Event onReadAloud: (entry: TranscriptEntry) => void = () => {};
  @Event onReadAloudPanel: (entry: TranscriptEntry) => void = () => {};
  @Event onApproveAction: (entryId: string, approvalId: string, approved: boolean, resolution: string) => Promise<string> =
    async (): Promise<string> => 'ok';
  @Event onOpenCanvas: (canvasId: string) => void = () => {};
  @Event onOpenComputer: () => void = () => {};
  @Event onOpenSheet: (sheet: ActiveSheetKind) => void = () => {};
  @Event onRerunAutomation: (automationId: string) => void = () => {};
  @Event onSelectWidgetOption: (entryId: string, answerText: string) => void = () => {};
  @Event onJumpToEntry: (entryId: string) => void = () => {};
  @Event onContentHeightGrew: () => void = () => {};
  @Event onQuickReplies: (entry: TranscriptEntry) => void = () => {};
  @Event onSelectText: (entry: TranscriptEntry) => void = () => {};
  @Event onEnterSelectMode: (entry: TranscriptEntry) => void = () => {};
  @Event onDeleteEntry: (entry: TranscriptEntry) => void = () => {};
  @Event onOpenPluginLink: (ref: PluginUiLinkRef) => void = () => {};

  @Local liveEntry: TranscriptEntry = {
    id: '',
    seq: 0,
    agentId: '',
    senderName: '',
    senderAgentId: '',
    role: 'assistant',
    text: '',
    reasoningText: '',
    streaming: false,
    status: 'sent',
    replyToId: '',
    replyPreview: '',
    timestampMs: 0,
    attachments: [],
    toolCalls: [],
    canvases: [],
    automations: []
  };
  @Local reasoningExpanded: boolean = false;
  @Local expandedThinkingToolId: string = '';
  @Local rowWidthVp: number = initialMessageRowWidthVp();
  @Local reuseRevealStage: number = 1;
  @Local reuseRevealAnimated: boolean = false;
  private lastReuseAnimatedKey: string = '';
  private reuseRevealSeq: number = 0;
  @Local secretDraftValue: string = '';
  @Local submittingSecret: boolean = false;
  @Local formDraftValues: Record<string, string> = {};
  @Local submittingForm: boolean = false;
  @Local resolvingApprovalId: string = '';
  @Local resolvingResolution: string = '';
  @Local actionMenuOpen: boolean = false;

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local savingAttachmentKey: string = '';
  @Local private fallbackDocCtrl: TranscriptDocPreviewController = new TranscriptDocPreviewController();

  @Local hydratedImages: Map<string, string> = new Map<string, string>();
  @Local hydratedVideos: Map<string, string> = new Map<string, string>();
  @Local loadingVideoKeys: Set<string> = new Set<string>();
  @Local imageAspectByKey: Map<string, number> = new Map<string, number>();
  @Local failedHydration: Set<string> = new Set<string>();
  @Local imageDecodeFailed: Set<string> = new Set<string>();
  private inFlightHydration: Set<string> = new Set<string>();

  private readonly store: RokAppStore = RokAppStore.getInstance();
  private subscribedAgentId: string = '';
  private subscribedEntryKey: string = '';
  private readonly streamListener: RokEntryStreamListener = {
    onEntryUpdated: (updated: TranscriptEntry): void => {
      const propKey = this.store.entryKeyOf(this.entry);
      const updKey = this.store.entryKeyOf(updated);
      if (propKey.length > 0 && updKey.length > 0 && updKey !== propKey) {
        return;
      }
      this.liveEntry = cloneEntry(updated);
      this.hydrateEntryAttachments(this.liveEntry);
    }
  };

  private get cur(): TranscriptEntry {
    const propKey = this.store.entryKeyOf(this.entry);
    const liveKey = this.store.entryKeyOf(this.liveEntry);
    if (propKey.length > 0 && liveKey !== propKey) {
      return this.entry;
    }
    return (this.liveEntry.id.length > 0 || this.liveEntry.text.length > 0 || this.liveEntry.streaming)
      ? this.liveEntry
      : this.entry;
  }

  private effectiveAgentId(): string {
    return this.cur.agentId.length > 0 ? this.cur.agentId : this.entry.agentId;
  }

  aboutToAppear(): void {
    this.reuseRevealAnimated = false;
    this.reuseRevealStage = 1;
    this.syncFromEntryProp();
  }

  aboutToReuse(): void {
    this.resetItemTransientState();
    this.syncFromEntryProp();
    const reuseKey = this.store.entryKeyOf(this.entry);
    if (this.animateAppear && !this.isPureActivityTrail() && reuseKey.length > 0 && reuseKey !== this.lastReuseAnimatedKey) {
      this.lastReuseAnimatedKey = reuseKey;
      const revealSeq = ++this.reuseRevealSeq;
      this.reuseRevealAnimated = false;
      this.reuseRevealStage = 0;
      try {
        this.getUIContext().postFrameCallback(new ReuseBubbleRevealFrameCallback(() => {
          if (revealSeq === this.reuseRevealSeq) {
            this.reuseRevealAnimated = true;
            this.reuseRevealStage = 1;
          }
        }));
      } catch {
        this.reuseRevealAnimated = false;
        this.reuseRevealStage = 1;
      }
    } else {
      this.reuseRevealSeq += 1;
      this.reuseRevealAnimated = false;
      this.reuseRevealStage = 1;
    }
  }

  aboutToRecycle(): void {
    this.actionMenuOpen = false;
    this.fallbackDocCtrl.close();
    this.reuseRevealSeq += 1;
    this.reuseRevealAnimated = false;
    this.reuseRevealStage = 1;
    this.unbindStreamListener();
  }

  aboutToDisappear(): void {
    this.actionMenuOpen = false;
    this.fallbackDocCtrl.close();
    this.reuseRevealSeq += 1;
    this.reuseRevealAnimated = false;
    this.reuseRevealStage = 1;
    this.unbindStreamListener();
  }

  private resetItemTransientState(): void {
    this.actionMenuOpen = false;
    this.reasoningExpanded = false;
    this.expandedThinkingToolId = '';
    this.secretDraftValue = '';
    this.submittingSecret = false;
    this.submittingForm = false;
    this.resolvingApprovalId = '';
    this.resolvingResolution = '';
    this.fallbackDocCtrl.close();
    this.hydratedImages.clear();
    this.hydratedVideos.clear();
    this.loadingVideoKeys.clear();
    this.imageAspectByKey.clear();
    this.inFlightHydration.clear();
    this.failedHydration.clear();
    this.imageDecodeFailed.clear();
  }

  private syncFromEntryProp(): void {
    const prevKey = this.store.entryKeyOf(this.liveEntry);
    const nextKey = this.store.entryKeyOf(this.entry);
    if (prevKey.length > 0 && prevKey !== nextKey) {
      this.resetItemTransientState();
    }
    this.liveEntry = cloneEntry(this.entry);
    this.initFormDefaults(this.liveEntry);
    this.bindStreamListener();
    this.hydrateEntryAttachments(this.liveEntry);
  }

  @Monitor('entry')
  onPropEntryChanged(): void {
    this.syncFromEntryProp();
  }

  @Monitor('ui.onlineSeq')
  onNetworkReconnected(): void {
    if (this.failedHydration.size > 0) {
      this.failedHydration.clear();
      this.hydrateEntryAttachments(this.liveEntry);
    }
  }

  private peekCachedImageSource(att: TranscriptAttachment): string {
    return peekStoreCachedImageSource(this.store, this.effectiveAgentId(), att);
  }

  private getAbilityContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private resolvedImageSource(att: TranscriptAttachment, idx: number): string {
    const key = computeMessageAttachmentKey(att, idx);
    if (this.imageDecodeFailed.has(key)) {
      return '';
    }
    if (att.localUri.length > 0) {
      return att.localUri;
    }
    if (att.url.startsWith('data:') || isLocalBundleFileUri(att.url)) {
      return att.url;
    }
    const hydrated = this.hydratedImages.get(key) ?? '';
    if (hydrated.length > 0) {
      return hydrated;
    }
    const localCached = this.peekCachedImageSource(att);
    if (localCached.length > 0) {
      return localCached;
    }
    if (this.failedHydration.has(key) && /^https?:\/\//i.test(att.url)) {
      return att.url;
    }
    return '';
  }

  private isImageHydrationFailed(att: TranscriptAttachment, idx: number): boolean {
    const key = computeMessageAttachmentKey(att, idx);
    if (this.imageDecodeFailed.has(key)) {
      return true;
    }
    return this.failedHydration.has(key) && this.resolvedImageSource(att, idx).length === 0;
  }

  private async stageInlineVideoUri(att: TranscriptAttachment, idx: number): Promise<void> {
    const key = computeMessageAttachmentKey(att, idx);
    if (this.loadingVideoKeys.has(key)) {
      return;
    }
    this.loadingVideoKeys.add(key);
    try {
      const localPath = await this.resolveLocalStagingFile(att, '', '');
      if (localPath.length > 0) {
        const uri = fileUri.getUriFromPath(localPath);
        if (uri.length > 0) {
          this.hydratedVideos.set(key, uri);
          this.onContentHeightGrew();
        }
      }
    } catch {
      await this.openInHarmonySystemPreview(att, '', '');
    } finally {
      this.loadingVideoKeys.delete(key);
    }
  }

  private hydrateEntryAttachments(entry: TranscriptEntry): void {
    for (let i = 0; i < entry.attachments.length; i++) {
      const att = entry.attachments[i];
      if (!isMessageImageAttachment(att)) {
        continue;
      }
      if (att.localUri.length > 0 || att.url.startsWith('data:') || isLocalBundleFileUri(att.url)) {
        continue;
      }
      const candidateRefs: Array<string> = [
        att.url.length > 0 && !att.url.startsWith('data:') ? att.url : '',
        att.path,
        att.sourcePath ?? ''
      ];
      let rawRef = '';
      for (let r = 0; r < candidateRefs.length; r++) {
        if (candidateRefs[r].length > 0) {
          rawRef = candidateRefs[r];
          break;
        }
      }
      if (rawRef.length === 0) {
        continue;
      }
      const key = computeMessageAttachmentKey(att, i);
      if (this.hydratedImages.has(key) || this.inFlightHydration.has(key) || this.failedHydration.has(key)) {
        continue;
      }
      const syncCached = this.peekCachedImageSource(att);
      if (syncCached.length > 0) {
        this.hydratedImages.set(key, syncCached);
        continue;
      }
      this.inFlightHydration.add(key);
      void this.hydrateSingleImageWithFallbacks(key, candidateRefs, entry.agentId.length > 0 ? entry.agentId : this.entry.agentId);
    }
  }

  private async hydrateSingleImageWithFallbacks(key: string, candidateRefs: Array<string>, agentId: string): Promise<void> {
    try {
      let dataUrl = '';
      for (let i = 0; i < candidateRefs.length; i++) {
        const ref = candidateRefs[i].trim();
        if (ref.length === 0) continue;
        dataUrl = await this.store.requireCore().resolveAttachmentDataUrl(ref, agentId);
        if (dataUrl.length > 0) break;
      }
      if (dataUrl.length > 0) {
        this.hydratedImages.set(key, dataUrl);
        this.onContentHeightGrew();
      } else {
        this.failedHydration.add(key);
      }
    } catch {
      this.failedHydration.add(key);
    } finally {
      this.inFlightHydration.delete(key);
    }
  }

  private resolveLocalStagingFile(att: TranscriptAttachment, knownDataUrl: string = '', knownText: string = ''): Promise<string> {
    return resolveAttachmentToLocalStaging(this.getAbilityContext(), this.store, this.effectiveAgentId(), att, knownDataUrl, knownText);
  }

  private openFullImagePreview(att: TranscriptAttachment, resolvedSrc: string, attIndex: number = -1): void {
    if (resolvedSrc.length === 0) {
      return;
    }
    RokHarmonyEffects.hapticTap();
    const aid = this.effectiveAgentId();
    const galleryItems: Array<TranscriptAttachment> = [];
    const gallerySources: Array<string> = [];
    let activeGalleryIdx = 0;
    for (let i = 0; i < this.cur.attachments.length; i++) {
      const item = this.cur.attachments[i];
      if (!isMessageImageAttachment(item) || this.isImageHydrationFailed(item, i)) {
        continue;
      }
      if (i === attIndex || item === att) {
        activeGalleryIdx = galleryItems.length;
      }
      galleryItems.push(item);
      gallerySources.push(this.resolvedImageSource(item, i));
    }
    if (this.useExternalImageCover) {
      this.onOpenImagePreview(aid, att, resolvedSrc, galleryItems, gallerySources, activeGalleryIdx);
      return;
    }
    if (galleryItems.length > 1) {
      void openAttachmentGalleryInHarmonySystemPreview(
        this.getAbilityContext(),
        this.getUIContext(),
        this.store,
        aid,
        galleryItems,
        gallerySources,
        activeGalleryIdx
      );
      return;
    }
    void this.openInHarmonySystemPreview(att, resolvedSrc, '');
  }

  private async openInHarmonySystemPreview(
    att: TranscriptAttachment,
    knownDataUrl: string = '',
    knownText: string = ''
  ): Promise<void> {
    await openAttachmentInHarmonySystemPreview(
      this.getAbilityContext(),
      this.getUIContext(),
      this.store,
      this.effectiveAgentId(),
      att,
      knownDataUrl,
      knownText
    );
  }

  private async openInlineDocumentSheet(
    att: TranscriptAttachment,
    preloadedText: string = '',
    preloadedKind: string = ''
  ): Promise<void> {
    const aid = this.effectiveAgentId();
    if (this.useExternalDocSheet) {
      this.onOpenDocSheet(aid, att, this.cur.text, preloadedText, preloadedKind, false);
      return;
    }
    await this.fallbackDocCtrl.openDocumentOrPdf(
      this.getAbilityContext(),
      this.store,
      aid,
      att,
      this.cur.text,
      preloadedText,
      preloadedKind,
      false
    );
  }

  private isPdfAttachment(att: TranscriptAttachment): boolean {
    const mime = (att.mimeType || '').toLowerCase();
    if (mime === 'application/pdf') {
      return true;
    }
    const probe = (att.name + ' ' + att.path + ' ' + (att.url.startsWith('data:') ? '' : att.url)).toLowerCase();
    return /\.pdf(?:[?#\s]|$)/i.test(probe);
  }

  private async openInlinePdfSheet(att: TranscriptAttachment): Promise<void> {
    const aid = this.effectiveAgentId();
    if (this.useExternalDocSheet) {
      this.onOpenDocSheet(aid, att, this.cur.text, '', 'pdf', true);
      return;
    }
    await this.fallbackDocCtrl.openDocumentOrPdf(
      this.getAbilityContext(),
      this.store,
      aid,
      att,
      this.cur.text,
      '',
      'pdf',
      true
    );
  }

  private async openInlineOfficeSheet(att: TranscriptAttachment): Promise<void> {
    const aid = this.effectiveAgentId();
    if (this.useExternalDocSheet) {
      this.onOpenDocSheet(aid, att, this.cur.text, '', 'office', false);
      return;
    }
    await this.fallbackDocCtrl.openDocumentOrPdf(
      this.getAbilityContext(),
      this.store,
      aid,
      att,
      this.cur.text,
      '',
      'office',
      false
    );
  }

  private async previewOrSaveFileAttachment(att: TranscriptAttachment, idx: number): Promise<void> {
    if (this.isPdfAttachment(att)) {
      await this.openInlinePdfSheet(att);
      return;
    }
    const probeName = att.name || att.path || (att.url.startsWith('data:') ? '' : att.url);
    if (!isMessageImageAttachment(att) && detectOfficeDocumentKind(probeName, att.mimeType).length > 0 &&
      isOoxmlOfficeDocument(probeName, att.mimeType)) {
      await this.openInlineOfficeSheet(att);
      return;
    }
    if (!isMessageImageAttachment(att) && isRichTextPreviewableName(probeName, att.mimeType)) {
      await this.openInlineDocumentSheet(att);
      return;
    }
    const key = computeMessageAttachmentKey(att, idx);
    if (this.savingAttachmentKey === key) {
      return;
    }
    this.savingAttachmentKey = key;
    try {
      const localPath = await this.resolveLocalStagingFile(att, '', '');
      if (localPath.length === 0) {
        throw new Error('empty');
      }
      const ctx = this.getAbilityContext();
      const mime = inferStandardMimeType(att.name || localPath, att.mimeType);
      const opened = await openHarmonyNativePreviewOrShare(ctx, localPath, att.name || 'attachment', mime);
      if (!opened) {
        await exportLocalTempFileToPicker(ctx, this.getUIContext(), localPath, att.name || 'attachment');
      }
    } catch {
      try {
        this.getUIContext().getPromptAction().showToast({
          message: RBL($r('app.string.could_not_download_attachment_from_host'))
        });
      } catch {}
    } finally {
      this.savingAttachmentKey = '';
    }
  }

  private async saveAttachmentToFiles(
    att: TranscriptAttachment,
    knownDataUrl: string = '',
    knownText: string = ''
  ): Promise<void> {
    await saveTranscriptAttachmentToSystemFiles(
      this.getAbilityContext(),
      this.getUIContext(),
      this.store,
      this.effectiveAgentId(),
      att,
      knownDataUrl,
      knownText
    );
  }

  private initFormDefaults(entry: TranscriptEntry): void {
    const fields = entry.formFields ?? [];
    if (fields.length === 0) {
      return;
    }
    const next: Record<string, string> = {};
    for (let i = 0; i < fields.length; i++) {
      const f = fields[i];
      const existing = this.formDraftValues[f.id];
      if (existing !== undefined) {
        next[f.id] = existing;
      } else if (f.defaultValue.length > 0) {
        next[f.id] = f.defaultValue;
      } else if (f.fieldType === 'select' && f.options.length > 0) {
        next[f.id] = f.options[0];
      } else if (f.fieldType === 'boolean') {
        next[f.id] = 'false';
      } else {
        next[f.id] = '';
      }
    }
    this.formDraftValues = next;
  }

  private hasPendingApproval(): boolean {
    for (let i = 0; i < this.cur.toolCalls.length; i++) {
      if (this.cur.toolCalls[i].status === 'awaiting_approval') {
        return true;
      }
    }
    return false;
  }

  private isPureActivityTrail(): boolean {
    if (this.isUser() || this.hasPendingApproval()) {
      return false;
    }
    const kind = this.cur.cardKind ?? '';
    if (kind.length > 0 || (this.cur.boxRequestId !== undefined && this.cur.boxRequestId.length > 0)) {
      return false;
    }
    if (this.cur.isInternalActivity === true) {
      return this.cur.toolCalls.length > 0 || this.cur.reasoningText.trim().length > 0;
    }
    return this.cur.role === 'tool' &&
      this.cur.text.trim().length === 0 &&
      this.cur.attachments.length === 0 &&
      this.cur.canvases.length === 0 &&
      (this.cur.toolCalls.length > 0 || this.cur.reasoningText.trim().length > 0);
  }

  private setFormDraftValue(fieldId: string, val: string): void {
    const next: Record<string, string> = {};
    const keys = Object.keys(this.formDraftValues);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      next[k] = this.formDraftValues[k];
    }
    next[fieldId] = val;
    this.formDraftValues = next;
  }

  private applyOptimisticApproval(approvalId: string, nextStatus: string): void {
    const updated = cloneEntry(this.cur);
    const nextCalls: Array<TranscriptToolCall> = [];
    for (let i = 0; i < updated.toolCalls.length; i++) {
      const tc = updated.toolCalls[i];
      if (tc.approvalId === approvalId && approvalId.length > 0) {
        const cloned: TranscriptToolCall = {
          id: tc.id,
          name: tc.name,
          status: nextStatus,
          summary: tc.summary,
          inputJson: tc.inputJson,
          outputText: tc.outputText,
          approvalId: tc.approvalId,
          riskReason: tc.riskReason,
          surface: tc.surface,
          command: tc.command,
          fullRequest: tc.fullRequest,
          cardTarget: tc.cardTarget,
          cardDescription: tc.cardDescription,
          actionDescription: tc.actionDescription,
          cautionNote: tc.cautionNote,
          proposedRule: tc.proposedRule,
          expiresAtMs: tc.expiresAtMs,
          approvalKind: tc.approvalKind
        };
        nextCalls.push(cloned);
      } else {
        nextCalls.push(tc);
      }
    }
    updated.toolCalls = nextCalls;
    this.liveEntry = updated;
  }

  private async handleApprovalClick(tool: TranscriptToolCall, approved: boolean, resolution: string): Promise<void> {
    if (this.resolvingApprovalId === tool.approvalId || tool.approvalId.length === 0) {
      return;
    }
    if (approved) {
      RokHarmonyEffects.hapticSuccess();
    } else {
      RokHarmonyEffects.hapticWarning();
    }
    this.resolvingApprovalId = tool.approvalId;
    this.resolvingResolution = resolution;
    try {
      const outcome = await this.onApproveAction(this.cur.id, tool.approvalId, approved, resolution);
      if (outcome === 'ok') {
        const settledStatus = resolution === 'always' ? 'always' : (approved ? 'approved' : 'denied');
        this.applyOptimisticApproval(tool.approvalId, settledStatus);
        if (resolution === 'always' && (tool.proposedRule ?? '').trim().length > 0) {
          void this.store.requireCore().saveAutoApproveRule((tool.proposedRule ?? '').trim()).catch((): void => {});
        }
      } else if (outcome === 'stale') {
        this.applyOptimisticApproval(tool.approvalId, 'expired');
        try {
          this.getUIContext().getPromptAction().showToast({
            message: RBL($r('app.string.already_decided_elsewhere_or_expired_card_up'))
          });
        } catch {}
      } else {
        try {
          this.getUIContext().getPromptAction().showToast({
            message: RBL($r('app.string.could_not_submit_decision_please_try_again'))
          });
        } catch {}
      }
    } catch {
      try {
        this.getUIContext().getPromptAction().showToast({
          message: RBL($r('app.string.failed_to_send_approval_check_connection'))
        });
      } catch {}
    } finally {
      this.resolvingApprovalId = '';
      this.resolvingResolution = '';
    }
  }

  /** Sends one card answer. The card settles only once the Host accepted it; a refusal is shown, never hidden. */
  private async sendCardAnswer(
    send: () => Promise<boolean>,
    kind: string,
    value: string,
    settle: (entry: TranscriptEntry) => void,
    resumingLabel: string = ''
  ): Promise<boolean> {
    let failure = '';
    const agentId = this.effectiveAgentId();
    const entryId = this.cur.id;
    try {
      if (await send()) {
        const updated = cloneEntry(this.cur);
        settle(updated);
        this.liveEntry = updated;
        this.store.recordLocalCardResolution(agentId, entryId, kind, value);
        if (resumingLabel.length > 0) {
          this.store.markAgentResumingAfterCard(agentId, resumingLabel, 25000);
        }
        RokHarmonyEffects.hapticSuccess();
        void this.store.refreshTranscript(agentId);
        void this.store.refreshAgents();
        this.store.scheduleTranscriptReconcile(agentId, 900);
        return true;
      }
    } catch (err) {
      failure = (err as Error).message;
    }
    if (resumingLabel.length > 0) {
      this.store.clearCardActionProgress(agentId);
    }
    RokHarmonyEffects.hapticWarning();
    RokHarmonyEffects.showSnackBar(
      this.getUIContext(),
      failure || RBL($r('app.string.the_host_did_not_accept_this_try_again')),
      true
    );
    return false;
  }

  private async handleSubmitSecret(approved: boolean = true): Promise<void> {
    if (this.submittingSecret) {
      return;
    }
    const credential = this.cur.cardKind === 'credential-request';
    const val = this.secretDraftValue.trim();
    if (approved && !credential && val.length === 0) {
      return;
    }
    this.submittingSecret = true;
    const agentId = this.effectiveAgentId();
    const entryId = this.cur.id;
    await this.sendCardAnswer(
      (): Promise<boolean> => credential
        ? this.store.requireCore().resolveCredentialCard(agentId, entryId, approved, val)
        : this.store.requireCore().submitSecretRequest(agentId, entryId, val),
      credential ? 'credential' : 'secret',
      approved ? 'provided' : 'denied',
      (entry: TranscriptEntry): void => {
        this.secretDraftValue = '';
        entry.secretProvided = true;
        entry.credentialResolved = true;
      },
      RBL($r('app.string.form_resuming_bot'))
    );
    this.submittingSecret = false;
  }

  private async handleResolveUserForm(resolution: string): Promise<void> {
    if (this.submittingForm) {
      return;
    }
    const fields = this.cur.formFields ?? [];
    if (resolution === 'submitted') {
      for (let i = 0; i < fields.length; i++) {
        const f = fields[i];
        if (f.required && (this.formDraftValues[f.id] ?? '').trim().length === 0) {
          RokHarmonyEffects.hapticWarning();
          RokHarmonyEffects.showSnackBar(
            this.getUIContext(),
            RBL($r('app.string.form_required_field_hint'), f.label || f.id),
            true
          );
          return;
        }
      }
    }
    RokHarmonyEffects.hapticTap();
    this.submittingForm = true;
    const agentId = this.effectiveAgentId();
    const entryId = this.cur.id;
    const inFlightLabel = resolution === 'submitted'
      ? RBL($r('app.string.form_filling_remote'))
      : RBL($r('app.string.thinking_2'));
    const doneResumingLabel = resolution === 'submitted'
      ? RBL($r('app.string.form_resuming_bot'))
      : RBL($r('app.string.thinking_2'));
    this.store.markAgentResumingAfterCard(agentId, inFlightLabel, 25000);
    await this.sendCardAnswer(
      (): Promise<boolean> => resolution === 'submitted'
        ? this.store.requireCore().submitUserFormCard(agentId, entryId, this.formDraftValues)
        : this.store.requireCore().dismissUserFormCard(agentId, entryId),
      'form',
      resolution,
      (entry: TranscriptEntry): void => {
        entry.formResolution = resolution;
      },
      doneResumingLabel
    );
    this.submittingForm = false;
  }

  private boxHandoffPending(): boolean {
    const handoff = this.store.boxHandoffs.get(this.effectiveAgentId());
    if (handoff === undefined) {
      return false;
    }
    const request = this.cur.boxRequestId ?? '';
    if (request.length > 0) {
      return handoff.requestId === request;
    }
    return handoff.requestId.length === 0 && !(this.cur.boxResolution && this.cur.boxResolution.length > 0);
  }

  private bindStreamListener(): void {
    const nextAgentId = this.entry.agentId;
    const nextKey = this.store.entryKeyOf(this.entry);
    if (this.subscribedAgentId === nextAgentId && this.subscribedEntryKey === nextKey) {
      return;
    }
    this.unbindStreamListener();
    if (nextAgentId.length > 0 && nextKey.length > 0) {
      this.subscribedAgentId = nextAgentId;
      this.subscribedEntryKey = nextKey;
      this.store.subscribeEntry(nextAgentId, nextKey, this.streamListener);
    }
  }

  private unbindStreamListener(): void {
    if (this.subscribedAgentId.length > 0 && this.subscribedEntryKey.length > 0) {
      this.store.unsubscribeEntry(this.subscribedAgentId, this.subscribedEntryKey, this.streamListener);
      this.subscribedAgentId = '';
      this.subscribedEntryKey = '';
    }
  }

  private maxBubbleWidthVp(): number {
    return Math.max(160, Math.floor(this.rowWidthVp * (this.isUser() ? 0.82 : 0.90)));
  }

  private maxInnerWidthVp(): number {
    return Math.max(120, this.maxBubbleWidthVp() - 28);
  }

  private isUser(): boolean {
    const role = this.entry.id.length > 0 ? this.entry.role : this.cur.role;
    return role === 'user';
  }

  private isZhLocale(): boolean {
    const lang = this.ui.appLanguage === 'system' ? this.ui.systemLanguage : this.ui.appLanguage;
    return lang.toLowerCase().startsWith('zh') || lang.length === 0;
  }

  private approvalToolCalls(): Array<TranscriptToolCall> { return filterApprovalToolCalls(this.cur); }
  private thinkingToolCalls(): Array<TranscriptToolCall> { return filterThinkingToolCalls(this.cur); }
  private displayThinkingToolLabel(tc: TranscriptToolCall): string { return formatThinkingToolLabel(tc, this.isZhLocale()); }
  private thinkingHeaderText(): string { return computeThinkingHeaderText(this.cur, this.isZhLocale()); }
  private toggleThinkingTool(id: string): void { this.expandedThinkingToolId = this.expandedThinkingToolId === id ? '' : id; }

  private resolvedSenderAgent(): RokAgentSummary | null {
    void this.ui.agentsRev;
    return resolveEntrySenderAgent(this.cur, this.store.agents);
  }

  private resolvedSenderLabel(): string {
    void this.ui.agentsRev;
    return resolveEntrySenderLabel(this.cur, (id: string): string => this.store.findAgentName(id));
  }

  private copyMessage(): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.cur.text);
      void pasteboard.getSystemPasteboard().setData(data);
    } catch {}
  }

  @Builder
  private buildDocPreviewSheet() {
    RokAttachmentPreviewSheet({
      preview: this.fallbackDocCtrl.preview,
      loading: this.fallbackDocCtrl.loading,
      pdfLocalPath: this.fallbackDocCtrl.pdfLocalPath,
      copyableText: this.fallbackDocCtrl.officePlainText,
      onOpenSystemPreview: () => {
        this.fallbackDocCtrl.openSystemPreview(this.getAbilityContext(), this.getUIContext(), this.store);
      },
      onSaveToFiles: () => {
        this.fallbackDocCtrl.saveToFiles(this.getAbilityContext(), this.getUIContext(), this.store);
      },
      onClose: () => {
        this.fallbackDocCtrl.close();
      }
    })
  }

  private handlePopoverAction(actionId: string): void {
    this.actionMenuOpen = false;
    if (actionId === 'reply') this.onReply(this.cur);
    else if (actionId === 'copy') this.copyMessage();
    else if (actionId === 'selectText') this.onSelectText(this.cur);
    else if (actionId === 'quickReply') this.onQuickReplies(this.cur);
    else if (actionId === 'readAloud') this.onReadAloud(this.cur);
    else if (actionId === 'readPanel') this.onReadAloudPanel(this.cur);
    else if (actionId === 'multiSelect') this.onEnterSelectMode(this.cur);
    else if (actionId === 'delete') this.onDeleteEntry(this.cur);
  }

  @Builder
  private buildMessageActionPopover() {
    MessageActionPopover({
      visible: this.actionMenuOpen,
      hasText: this.cur.text.length > 0,
      canQuickReply: !this.cur.streaming && this.cur.text.length > 0 && this.cur.id.length > 0,
      canReadAloud: !this.isUser() && this.cur.text.length > 0,
      canReadPanel: !this.isUser() && this.cur.text.length > 0 &&
        typeof canIUse === 'function' && canIUse('SystemCapability.AI.Component.TextReader'),
      canDelete: !this.cur.streaming && this.cur.id.length > 0 && !this.cur.isInternalActivity,
      canReact: !this.cur.streaming && this.cur.id.length > 0 && !this.cur.isInternalActivity,
      onAction: (actionId: string) => this.handlePopoverAction(actionId),
      onReact: (glyph: string) => {
        this.actionMenuOpen = false;
        void sendQuickMessageReaction(this.getUIContext(), this.store, this.effectiveAgentId(), this.cur.id, glyph);
      }
    })
  }

  build() {
    if (this.isPureActivityTrail()) {
      Column() {
        MessageActivityTrailCard({
          entry: this.cur,
          maxBubbleWidthVp: this.maxBubbleWidthVp(),
          maxInnerWidthVp: this.maxInnerWidthVp(),
          onOpenCanvas: (cid: string) => this.onOpenCanvas(cid)
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = Number(newArea.width);
        if (w > 120 && Math.abs(w - this.rowWidthVp) > 1) {
          this.rowWidthVp = w;
        }
      })
    } else if (this.cur.cardKind === 'automation-event') {
      Column() {
        MessageAutomationEventRow({
          entry: this.cur,
          maxBubbleWidthVp: this.maxBubbleWidthVp(),
          onTapAutomations: () => this.onOpenSheet('automations')
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = Number(newArea.width);
        if (w > 120 && Math.abs(w - this.rowWidthVp) > 1) {
          this.rowWidthVp = w;
        }
      })
    } else if (this.cur.cardKind === 'voice-call') {
      Column() {
        MessageVoiceCallCard({
          entry: this.cur,
          agentId: this.effectiveAgentId(),
          agentName: this.resolvedSenderLabel().length > 0
            ? this.resolvedSenderLabel()
            : (this.store.activeAgentSnapshot !== null ? this.store.activeAgentSnapshot.name : 'RokBot'),
          maxBubbleWidthVp: this.maxBubbleWidthVp()
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = Number(newArea.width);
        if (w > 120 && Math.abs(w - this.rowWidthVp) > 1) {
          this.rowWidthVp = w;
        }
      })
    } else {
      Column({ space: 4 }) {
        // Sender avatar + label in group chats
        if (!this.isUser() && this.isGroupChat && this.resolvedSenderLabel().length > 0) {
          Row({ space: 6 }) {
            if (this.resolvedSenderAgent() !== null) {
              RokAvatar({
                agentId: this.cur.streaming ? this.resolvedSenderAgent()!.id : '',
                moodState: this.cur.streaming ? '' : 'idle',
                name: this.resolvedSenderLabel(),
                avatarDataUrl: this.resolvedSenderAgent()!.avatarDataUrl,
                avatarUrl: this.resolvedSenderAgent()!.avatarUrl,
                avatarColor: this.resolvedSenderAgent()!.avatarColor,
                avatarShape: this.resolvedSenderAgent()!.avatarShape,
                hideStatusBadge: true,
                animate: this.cur.streaming,
                avatarSize: 20
              })
            }
            Text(this.resolvedSenderLabel())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(RokColor.textSecondary)
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 4 })
        }

        // Official 20vp Rounded Message Bubble
        Column({ space: 8 }) {
          if (this.cur.replyPreview.length > 0) {
            Row({ space: 6 }) {
              Row()
                .width(2.5)
                .height(16)
                .borderRadius(2)
                .backgroundColor(this.isUser() ? '#B3FFFFFF' : RokColor.textTertiary)
              RokMarkdownPreviewText({
                text: this.cur.replyPreview,
                fontSizeFp: 13,
                maxLines: 1,
                textColor: this.isUser() ? '#D9FFFFFF' : RokColor.textSecondary,
                boldColor: this.isUser() ? '#FFFFFF' : RokColor.textPrimary
              })
                .constraintSize({ maxWidth: Math.max(100, this.maxInnerWidthVp() - 14) })
            }
            .onClick(() => {
              if (this.cur.replyToId.length > 0) {
                this.onJumpToEntry(this.cur.replyToId);
              }
            })
          }

          if (!this.isUser() && (this.cur.reasoningText.length > 0 || this.thinkingToolCalls().length > 0)) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.wand_and_stars'))
                  .fontSize(15)
                  .fontColor([this.cur.streaming ? RokColor.blueAccent : RokColor.textSecondary])
                  .symbolEffect(new PulseSymbolEffect(), this.cur.streaming)
                Text(this.thinkingHeaderText())
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.textSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(13)
                  .fontColor([RokColor.textTertiary])
                  .rotate({
                    angle: (this.reasoningExpanded || (this.cur.streaming && this.cur.text.length === 0)) ? 90 : 0
                  })
                  .animation({ curve: curves.springMotion(0.25, 0.88) })
              }
              .width(this.maxInnerWidthVp() - 20)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                this.reasoningExpanded = !this.reasoningExpanded;
              })

              if (this.reasoningExpanded || (this.cur.streaming && this.cur.text.length === 0)) {
                Column({ space: 6 }) {
                  if (this.cur.reasoningText.length > 0) {
                    RokMarkdownView({
                      content: this.cur.reasoningText,
                      textColor: RokColor.textSecondary,
                      baseFontSize: 13.5,
                      maxInnerWidthVp: Math.max(96, this.maxInnerWidthVp() - 20),
                      allowTextSelection: false,
                      onOpenCanvas: (cid: string) => this.onOpenCanvas(cid)
                    })
                  }
                  if (this.thinkingToolCalls().length > 0) {
                    Column({ space: 5 }) {
                      Repeat<TranscriptToolCall>(this.thinkingToolCalls())
                        .each((tcItem: RepeatItem<TranscriptToolCall>) => {
                          Column({ space: 4 }) {
                            Row({ space: 6 }) {
                              RokIcon({
                                name: resolveToolIconName(tcItem.item.name, tcItem.item.surface ?? ''),
                                iconSize: 13,
                                color: tcItem.item.status === 'running'
                                  ? RokColor.blueAccent
                                  : (tcItem.item.status === 'failed' ? RokColor.danger : RokColor.textSecondary)
                              })
                              Text(this.displayThinkingToolLabel(tcItem.item))
                                .fontSize(12.5)
                                .fontColor(tcItem.item.status === 'running' ? RokColor.textPrimary : RokColor.textSecondary)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .layoutWeight(1)
                              if (tcItem.item.status === 'running') {
                                LoadingProgress()
                                  .width(12)
                                  .height(12)
                                  .color(RokColor.blueAccent)
                              } else if (tcItem.item.status === 'failed') {
                                SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
                                  .fontSize(12.5)
                                  .fontColor([RokColor.danger])
                              } else {
                                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                                  .fontSize(12.5)
                                  .fontColor([RokColor.success])
                              }
                            }
                            .width('100%')
                            .alignItems(VerticalAlign.Center)
                            .onClick(() => {
                              if (tcItem.item.inputJson.length > 0 || tcItem.item.outputText.length > 0) {
                                this.toggleThinkingTool(tcItem.item.id);
                              }
                            })

                            if (this.expandedThinkingToolId === tcItem.item.id &&
                              (tcItem.item.inputJson.length > 0 || tcItem.item.outputText.length > 0)) {
                              Text((tcItem.item.inputJson + '\n' + tcItem.item.outputText).trim())
                                .fontSize(11.5)
                                .fontFamily('monospace')
                                .fontColor(RokColor.textSecondary)
                                .wordBreak(WordBreak.BREAK_ALL)
                                .maxLines(8)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .width('100%')
                                .padding({ left: 19 })
                                .transition(RokHarmonyEffects.inlineCardTransition())
                            }
                          }
                          .width('100%')
                        })
                        .key((tc: TranscriptToolCall, idx: number) => tc.id + '_' + tc.status + '_' + String(idx))
                    }
                    .width(this.maxInnerWidthVp() - 20)
                    .padding({ top: this.cur.reasoningText.length > 0 ? 6 : 2 })
                    .border(this.cur.reasoningText.length > 0
                      ? { width: { top: 0.5 }, color: RokColor.divider }
                      : { width: 0 })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .transition(RokHarmonyEffects.expandRevealTransition())
              }
            }
            .width(this.maxInnerWidthVp())
            .padding(10)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(14)
            .border({ width: 0.6, color: RokColor.cardBorder })
          }

          if (!this.isUser() && resolveStructuredCardBadgeText(this.cur.cardKind ?? '').length > 0) {
            MessageStructuredHeaderCard({
              badgeText: resolveStructuredCardBadgeText(this.cur.cardKind ?? ''),
              cardTitle: this.cur.cardTitle ?? '',
              cardMeta: this.cur.cardMeta ?? '',
              maxInnerWidthVp: this.maxInnerWidthVp()
            })
          }

          if (this.cur.attachments.length > 0) {
            MessageAttachmentsGrid({
              agentId: this.effectiveAgentId(),
              entryText: this.cur.text,
              isUserBubble: this.isUser(),
              attachments: this.cur.attachments,
              maxInnerWidthVp: this.maxInnerWidthVp(),
              savingAttachmentKey: this.savingAttachmentKey,
              hydratedImages: this.hydratedImages,
              hydratedVideos: this.hydratedVideos,
              loadingVideoKeys: this.loadingVideoKeys,
              imageAspectByKey: this.imageAspectByKey,
              failedHydration: this.failedHydration,
              imageDecodeFailed: this.imageDecodeFailed,
              onRecordImageDimensions: (att: TranscriptAttachment, idx: number, w: number, h: number) => {
                const aid = this.effectiveAgentId();
                const attKey = computeMessageAttachmentKey(att, idx);
                const nextRatio = w / h;
                const prevRatio = this.imageAspectByKey.get(attKey);
                if (prevRatio === undefined || Math.abs(prevRatio - nextRatio) >= 0.01) {
                  this.imageAspectByKey.set(attKey, nextRatio);
                }
                if (rememberImageAspectRatio(aid, att, w, h)) {
                  this.onContentHeightGrew();
                }
              },
              onMarkImageDecodeFailed: (key: string) => {
                this.imageDecodeFailed.add(key);
              },
              onOpenFullImage: (att: TranscriptAttachment, resolvedSrc: string, idx: number) => {
                this.openFullImagePreview(att, resolvedSrc, idx);
              },
              onStageInlineVideo: (att: TranscriptAttachment, idx: number) => {
                void this.stageInlineVideoUri(att, idx);
              },
              onOpenSystemPreview: (att: TranscriptAttachment) => {
                void this.openInHarmonySystemPreview(att, '', '');
              },
              onOpenInlineHtmlSheet: (att: TranscriptAttachment, preloadedHtml: string) => {
                void this.openInlineDocumentSheet(att, preloadedHtml, 'html');
              },
              onTapFileAttachment: (att: TranscriptAttachment, idx: number) => {
                void this.previewOrSaveFileAttachment(att, idx);
              }
            })
          }

          if (((this.entry.id.length > 0 && this.cur.id !== this.entry.id) ? this.entry.text : this.cur.text).length > 0) {
            RokMarkdownView({
              content: (this.entry.id.length > 0 && this.cur.id !== this.entry.id) ? this.entry.text : this.cur.text,
              textColor: this.isUser() ? RokColor.bubbleUserText : RokColor.textPrimary,
              isUserBubble: this.isUser(),
              maxInnerWidthVp: this.maxInnerWidthVp(),
              allowHtmlPreview: true,
              allowTextSelection: false,
              onOpenCanvas: (cid: string) => this.onOpenCanvas(cid),
              onPreviewHtml: (title: string, html: string) => {
                const syntheticAtt: TranscriptAttachment = {
                  name: title || 'preview.html',
                  path: '',
                  mimeType: 'text/html',
                  sizeBytes: html.length,
                  url: '',
                  localUri: ''
                };
                void this.openInlineDocumentSheet(syntheticAtt, html, 'html');
              }
            })
          } else if (!this.isUser() && this.cur.streaming && this.cur.reasoningText.length === 0 &&
            this.cur.toolCalls.length === 0) {
            Row({ space: 8 }) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(RokColor.textSecondary)
              Text(RBL($r('app.string.responding')))
                .fontSize(14)
                .fontColor(RokColor.textSecondary)
            }
          }

          if (!this.isUser() && this.cur.streaming && this.cur.text.length > 0) {
            Row({ space: 6 }) {
              LoadingProgress()
                .width(14)
                .height(14)
                .color(RokColor.textTertiary)
              Text(RBL($r('app.string.streaming')))
                .fontSize(12)
                .fontColor(RokColor.textTertiary)
            }
          }

          if (!this.isUser() && this.cur.widgetOptions && this.cur.widgetOptions.length > 0) {
            MessageQuestionWidgetCard({
              options: this.cur.widgetOptions,
              respondedValue: this.cur.widgetRespondedValue ?? '',
              maxInnerWidthVp: this.maxInnerWidthVp(),
              onSelectOption: (answerText: string) => {
                const updated = cloneEntry(this.cur);
                updated.widgetRespondedValue = answerText;
                this.liveEntry = updated;
                this.onSelectWidgetOption(this.cur.id, answerText);
              }
            })
          }

          if (!this.isUser() && (this.cur.cardKind === 'secret-request' || this.cur.cardKind === 'credential-request')) {
            MessageSecretRequestCard({
              entry: this.cur,
              secretDraftValue: this.secretDraftValue,
              submittingSecret: this.submittingSecret,
              maxInnerWidthVp: this.maxInnerWidthVp(),
              onDraftChange: (val: string) => {
                this.secretDraftValue = val;
              },
              onSubmitSecret: (approved: boolean) => {
                void this.handleSubmitSecret(approved);
              },
              onOpenSheet: (sheet: ActiveSheetKind) => this.onOpenSheet(sheet)
            })
          }

          if (!this.isUser() && this.cur.cardKind === 'user-form' &&
            this.cur.formFields && this.cur.formFields.length > 0) {
            MessageUserFormCard({
              fields: this.cur.formFields,
              formResolution: this.cur.formResolution ?? '',
              formDraftValues: this.formDraftValues,
              submittingForm: this.submittingForm,
              maxInnerWidthVp: this.maxInnerWidthVp(),
              onFieldChange: (fieldId: string, val: string) => {
                this.setFormDraftValue(fieldId, val);
              },
              onResolveForm: (resolution: string) => {
                void this.handleResolveUserForm(resolution);
              },
              onOpenComputer: () => this.onOpenComputer()
            })
          }

          if (!this.isUser() && ((this.cur.boxRequestId && this.cur.boxRequestId.length > 0) || this.cur.cardKind === 'box-handoff')) {
            MessageBoxHandoffCard({
              agentId: this.effectiveAgentId(),
              instruction: this.cur.boxInstruction ?? '',
              pending: this.boxHandoffPending(),
              maxInnerWidthVp: this.maxInnerWidthVp(),
              onOpenComputer: () => this.onOpenComputer()
            })
          }

          if (this.approvalToolCalls().length > 0) {
            MessageToolApprovalList({
              entryId: this.cur.id,
              toolCalls: this.approvalToolCalls(),
              maxInnerWidthVp: this.maxInnerWidthVp(),
              resolvingApprovalId: this.resolvingApprovalId,
              resolvingResolution: this.resolvingResolution,
              onApproveClick: (tool: TranscriptToolCall, approved: boolean, resolution: string) => {
                void this.handleApprovalClick(tool, approved, resolution);
              }
            })
          }

          if (this.cur.canvases.length > 0) {
            Repeat<TranscriptCanvasRef>(this.cur.canvases)
              .each((cvItem: RepeatItem<TranscriptCanvasRef>) => {
                RokInlineWebCard({
                  agentId: this.effectiveAgentId(),
                  canvasId: cvItem.item.canvasId,
                  title: cvItem.item.title,
                  isPublic: cvItem.item.isPublic,
                  cardWidthVp: Math.min(292, this.maxInnerWidthVp()),
                  onOpenFull: () => {
                    this.onOpenCanvas(cvItem.item.canvasId);
                  }
                })
              })
              .key((cv: TranscriptCanvasRef) => cv.canvasId)
          }

          if (!this.isUser() && this.cur.cardKind === 'automation-suggestion' && this.cur.id.length > 0) {
            MessageAutomationSuggestionCard({
              agentId: this.effectiveAgentId(),
              entryId: this.cur.id,
              automations: this.cur.automations,
              fallbackTitle: this.cur.cardTitle ?? '',
              maxInnerWidthVp: this.maxInnerWidthVp()
            })
          } else if (this.cur.automations.length > 0) {
            MessageAutomationRerunList({
              automations: this.cur.automations,
              maxInnerWidthVp: this.maxInnerWidthVp(),
              onOpenAutomations: () => this.onOpenSheet('automations'),
              onRerunAutomation: (automationId: string) => this.onRerunAutomation(automationId)
            })
          }

          if (!this.isUser() && extractPluginLinksFromText(this.cur.text).length > 0) {
            MessagePluginLinkCards({
              links: extractPluginLinksFromText(this.cur.text),
              maxInnerWidthVp: this.maxInnerWidthVp(),
              onOpenPluginLink: (ref: PluginUiLinkRef) => this.onOpenPluginLink(ref)
            })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ maxWidth: this.maxBubbleWidthVp() })
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .backgroundColor(this.isUser() ? RokColor.bubbleUserBg : RokColor.bubbleBotBg)
        .borderRadius(20)
        .clip(true)
        .opacity(this.actionMenuOpen ? 0.90 : 1)
        .scale({ x: this.actionMenuOpen ? 0.97 : 1, y: this.actionMenuOpen ? 0.97 : 1 })
        .animation({ curve: curves.springMotion(0.28, 0.76) })
        .bindPopup(this.actionMenuOpen, {
          builder: this.buildMessageActionPopover(),
          placement: Placement.Top,
          enableArrow: true,
          autoCancel: true,
          mask: false,
          radius: 16,
          popupColor: RokColor.bgElevated,
          backgroundBlurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
          shadow: ShadowStyle.OUTER_DEFAULT_SM,
          transition: RokHarmonyEffects.actionPopoverTransition(this.isUser()),
          onStateChange: (ev) => {
            if (!ev.isVisible && this.actionMenuOpen) {
              this.actionMenuOpen = false;
            }
          }
        })
        .parallelGesture(
          LongPressGesture({ duration: 350 })
            .onAction(() => {
              RokHarmonyEffects.hapticTap();
              this.actionMenuOpen = true;
            })
        )

        if ((this.cur.reactions ?? []).length > 0) {
          MessageReactionBadgesRow({
            reactions: this.cur.reactions ?? [],
            isUserBubble: this.isUser(),
            maxBubbleWidthVp: this.maxBubbleWidthVp()
          })
            .margin({
              top: -15,
              right: this.isUser() ? 6 : 0,
              left: this.isUser() ? 0 : 8
            })
            .zIndex(2)
        }
      }
      .width('100%')
      .alignItems(this.isUser() ? HorizontalAlign.End : HorizontalAlign.Start)
      .bindSheet(this.fallbackDocCtrl.open, this.buildDocPreviewSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        preferType: SheetType.CENTER,
        blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
        backgroundColor: Color.Transparent,
        onWillAppear: () => {
          this.fallbackDocCtrl.onSheetWillAppear(this.getAbilityContext(), this.store);
        },
        onAppear: () => {
          this.fallbackDocCtrl.onSheetAppear();
        },
        onWillDismiss: (dismissAction: DismissSheetAction) => {
          this.fallbackDocCtrl.handleWillDismiss(dismissAction);
        },
        onWillDisappear: () => {
          this.fallbackDocCtrl.onSheetWillDisappear();
        },
        onDisappear: () => {
          this.fallbackDocCtrl.onSheetDisappear();
        }
      })
      .opacity(this.reuseRevealStage === 0 ? 0 : 1)
      .translate({ y: this.reuseRevealStage === 0 ? 18 : 0 })
      .scale({
        x: this.reuseRevealStage === 0 ? 0.92 : 1,
        y: this.reuseRevealStage === 0 ? 0.92 : 1,
        centerX: this.isUser() ? '100%' : '0%',
        centerY: '100%'
      })
      .animation(
        this.reuseRevealAnimated
          ? { curve: curves.springMotion(this.isUser() ? 0.32 : 0.34, this.isUser() ? 0.82 : 0.80) }
          : { duration: 0 }
      )
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = Number(newArea.width);
        if (w > 120 && Math.abs(w - this.rowWidthVp) > 1) {
          this.rowWidthVp = w;
        }
      })
    }
  }
}
