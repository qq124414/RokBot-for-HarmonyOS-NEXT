import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import {
  CustomPhraseItem,
  ForeverBoxStatus,
  PluginUiLinkRef,
  RokAgentSummary,
  SendPromptInput,
  SuggestionCandidate,
  SuggestionSettings,
  TranscriptAttachment,
  TranscriptEntry,
  TransportState,
  UploadedAttachmentRef
} from '@rokbot/core';
import { ActiveSheetKind, RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RBL, RokLocaleManager } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokAttachmentPreviewSheet } from '../../components/common/RokAttachmentPreviewSheet';
import { RokIcon } from '../../components/common/RokIcon';
import { warmInlineWebCardsForEntries } from '../../components/common/RokInlineWebCard';
import { RokLogoMark } from '../../components/common/RokLogoMark';
import { ComposerBar } from './ComposerBar';
import { MessageItemView } from './MessageItemView';
import { MessageMultiSelectBar } from './MessageMultiSelectBar';
import { MessageQuickReplySheet } from './MessageQuickReplySheet';
import { SuggestionBar } from './SuggestionBar';
import { TranscriptDocPreviewController } from './TranscriptDocPreviewController';
import {
  runTranscriptApprovalAction,
  runTranscriptRerunAutomation,
  TranscriptImagePreviewState,
  TranscriptSelectionController
} from './TranscriptSelectionController';
import {
  BottomPinFrameCallback,
  initialListViewportHeightVp,
  mergeTranscriptDisplayEntries,
  predictNextSpeakingGroupMember,
  resolveBackgroundTaskHeadline,
  resolveHeaderMoodDotColor,
  resolveLiveThinkingLabel,
  resolveLiveThinkingToolSteps
} from './TranscriptDisplayHelper';
import { TranscriptHeaderOverlay, TranscriptThinkingTailBubble } from './TranscriptHeaderOverlay';
import { TranscriptImagePreviewOverlay } from './TranscriptImagePreviewOverlay';

@ComponentV2({ freezeWhenInactive: true })
export struct TranscriptPane {
  @Param agent: RokAgentSummary | null = null;
  @Param entries: Array<TranscriptEntry> = [];
  @Param hasMoreHistory: boolean = false;
  @Param transportState: TransportState = 'online';
  @Param showBackButton: boolean = false;
  @Param splitCapable: boolean = false;

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  @Event onBackToList: () => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onOpenSheet: (sheet: ActiveSheetKind) => void = () => {};
  @Event onOpenSecondaryStage: (kind: string, canvasId: string) => void = () => {};
  @Event onStartVoiceCall: (agentId: string) => void = () => {};

  @Local draftText: string = '';
  @Local composerFocused: boolean = false;
  @Local replyEntry: TranscriptEntry | null = null;
  @Local stagedAttachments: Array<UploadedAttachmentRef> = [];
  @Local loadingOlder: boolean = false;

  @Local suggestionSettings: SuggestionSettings = {
    enabled: true,
    aiEnabled: true,
    completionEnabled: true,
    learningEnabled: true,
    localCompletionEnabled: true
  };
  @Local phrases: Array<CustomPhraseItem> = [];
  @Local remoteSuggestions: Array<SuggestionCandidate> = [];
  @Local completionPool: Array<string> = [];
  @Local loadingSuggestions: boolean = false;
  @Local showLoadingSkeleton: boolean = false;
  @Local aiCompletionSuffix: string = '';
  @Local lastSuggestionAgentId: string = '';
  @Local listHeightVp: number = initialListViewportHeightVp();
  // Sequential paced reveal queue for concurrent group Bot replies so Bots speak one-by-one with native spring entrance.
  @Local pendingGroupRevealKeys: Array<string> = [];
  // Following the newest message: dropped only when the user scrolls away from the end.
  @Local followingEnd: boolean = true;
  @Local unreadBelowCount: number = 0;

  @Local imgPreview: TranscriptImagePreviewState = new TranscriptImagePreviewState();
  @Local docPreviewCtrl: TranscriptDocPreviewController = new TranscriptDocPreviewController();
  @Local selCtrl: TranscriptSelectionController = new TranscriptSelectionController();

  private prefetchedAttachmentKeys: Set<string> = new Set<string>();
  private get avoidTopVp(): number { return this.ui.avoidTopVp; }
  private get avoidBottomVp(): number { return this.ui.avoidBottomVp; }
  private get keyboardHeightVp(): number { return this.ui.keyboardHeightVp; }
  private get avatarMoodRev(): number { return this.ui.avatarMoodRev; }

  private readonly scroller: ListScroller = new ListScroller();
  private readonly store: RokAppStore = RokAppStore.getInstance();
  private lastObservedRunning: boolean = false;
  private lastObservedBgRunning: boolean = false;
  private lastObservedAssistantKey: string = '';
  private lastTailScrollSig: string = '';
  private lastTailKey: string = '';
  private shownAgentId: string = '';
  private userScrolling: boolean = false;
  private listAttached: boolean = false;
  private static readonly GROUP_REVEAL_INTERVAL_MS: number = 520;
  private framePinPending: boolean = false;
  private pendingSmoothPin: boolean = false;
  private initialHistorySettled: boolean = false;
  private seenEntryKeys: Set<string> = new Set<string>();
  private liveAnimatedUntilByKey: Map<string, number> = new Map<string, number>();
  private groupRevealTimer: number = -1;
  private lastGroupBubbleRevealAtMs: number = 0;
  private suggestionRefreshTimer: number = -1;
  private skeletonDelayTimer: number = -1;
  private completionDebounceTimer: number = -1;
  private suggestionRequestSeq: number = 0;
  private completionRequestSeq: number = 0;
  private completionCache: Map<string, string> = new Map<string, string>();

  private computeTailScrollSig(): string {
    if (this.entries.length === 0) {
      return '';
    }
    const last = this.entries[this.entries.length - 1];
    return last.id + ':' + String(last.seq) + ':' + String(last.text.length) + ':' +
      String(last.attachments.length) + ':' + String(last.toolCalls.length) + ':' +
      (last.streaming ? '1' : '0');
  }

  @Builder
  private buildRootImagePreviewCover() {
    TranscriptImagePreviewOverlay({
      open: this.imgPreview.open,
      sessionSeq: this.imgPreview.sessionSeq,
      agentId: this.imgPreview.agentId,
      initialSrc: this.imgPreview.src,
      title: this.imgPreview.title,
      attachment: this.imgPreview.attachment,
      galleryItems: this.imgPreview.galleryItems,
      gallerySources: this.imgPreview.gallerySources,
      activeIndex: this.imgPreview.activeIndex,
      onClose: () => { this.imgPreview.reset(); }
    })
  }

  @Builder
  private buildQuickReplySheet() {
    MessageQuickReplySheet({
      agentId: this.agent !== null ? this.agent.id : '',
      mode: this.selCtrl.quickSheetMode,
      targetEntry: this.selCtrl.quickSheetTarget,
      recentEntries: this.displayedEntries,
      onPickReply: (promptText: string) => {
        void this.dispatchMessage(promptText, false);
      },
      onClose: () => {
        this.selCtrl.closeQuickSheet();
      }
    })
  }

  @Builder
  private buildRootDocPreviewSheet() {
    RokAttachmentPreviewSheet({
      preview: this.docPreviewCtrl.preview,
      loading: this.docPreviewCtrl.loading,
      pdfLocalPath: this.docPreviewCtrl.pdfLocalPath,
      copyableText: this.docPreviewCtrl.officePlainText,
      onOpenSystemPreview: () => {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        this.docPreviewCtrl.openSystemPreview(ctx, this.getUIContext(), this.store);
      },
      onSaveToFiles: () => {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        this.docPreviewCtrl.saveToFiles(ctx, this.getUIContext(), this.store);
      },
      onClose: () => {
        this.docPreviewCtrl.close();
      }
    })
  }

  private primeSuggestionsFromCache(agentId: string): void {
    if (this.store.cachedSuggestionSettings !== null) {
      this.suggestionSettings = this.store.cachedSuggestionSettings;
    }
    if (this.store.cachedPhrases.length > 0) {
      this.phrases = this.store.cachedPhrases;
    }
    const cachedRemote = this.store.cachedSuggestionsByAgent.get(agentId);
    if (cachedRemote !== undefined) {
      this.remoteSuggestions = cachedRemote;
      this.lastSuggestionAgentId = agentId;
    }
    const cachedPool = this.store.cachedCompletionPoolByAgent.get(agentId);
    if (cachedPool !== undefined) {
      this.completionPool = cachedPool;
    }
  }

  private tailKey(): string {
    return this.entries.length > 0 ? this.store.entryKeyOf(this.entries[this.entries.length - 1]) : '';
  }

  private seedHistoricalEntryKeys(): void {
    for (let i = 0; i < this.entries.length; i++) {
      this.seenEntryKeys.add(this.store.entryKeyOf(this.entries[i]));
    }
    const displayed = this.displayedEntries;
    for (let i = 0; i < displayed.length; i++) {
      this.seenEntryKeys.add(this.store.entryKeyOf(displayed[i]));
    }
  }

  private isFreshLiveEntry(entry: TranscriptEntry): boolean {
    if (entry.streaming || entry.id.startsWith('local_')) {
      return true;
    }
    if (entry.timestampMs <= 0) {
      return true;
    }
    return Math.abs(Date.now() - entry.timestampMs) < 120000;
  }

  private shouldAnimateEntryAppear(entry: TranscriptEntry): boolean {
    const key = this.store.entryKeyOf(entry);
    const now = Date.now();
    const until = this.liveAnimatedUntilByKey.get(key);
    if (until !== undefined) {
      return now <= until;
    }
    if (this.initialHistorySettled && !this.loadingOlder && !this.seenEntryKeys.has(key) && this.isFreshLiveEntry(entry)) {
      this.liveAnimatedUntilByKey.set(key, now + 1800);
      return true;
    }
    return false;
  }

  private isShowingThinkingIndicator(): boolean {
    if (this.agent === null) {
      return false;
    }
    if (this.pendingGroupRevealKeys.length > 0) {
      return true;
    }
    return this.agent.running && !this.hasLiveAssistantStream();
  }

  private clearGroupRevealQueue(): void {
    if (this.groupRevealTimer !== -1) {
      clearTimeout(this.groupRevealTimer);
      this.groupRevealTimer = -1;
    }
    if (this.pendingGroupRevealKeys.length > 0) {
      this.pendingGroupRevealKeys = [];
    }
    this.lastGroupBubbleRevealAtMs = 0;
  }

  private scheduleNextGroupReveal(delayMs: number): void {
    if (this.groupRevealTimer !== -1 || this.pendingGroupRevealKeys.length === 0) {
      return;
    }
    const waitMs = Math.max(120, Math.min(TranscriptPane.GROUP_REVEAL_INTERVAL_MS, Math.round(delayMs)));
    this.groupRevealTimer = setTimeout(() => {
      this.groupRevealTimer = -1;
      this.popNextGroupReveal();
    }, waitMs);
  }

  private popNextGroupReveal(): void {
    if (this.pendingGroupRevealKeys.length === 0) {
      return;
    }
    const nextKey = this.pendingGroupRevealKeys[0];
    const remaining = this.pendingGroupRevealKeys.slice(1);
    const now = Date.now();
    this.liveAnimatedUntilByKey.set(nextKey, now + 1800);
    this.lastGroupBubbleRevealAtMs = now;
    this.pendingGroupRevealKeys = remaining;
    if (this.followingEnd && !this.userScrolling) {
      this.schedulePinToBottom(true);
    } else {
      this.unreadBelowCount += 1;
    }
    if (remaining.length > 0) {
      this.scheduleNextGroupReveal(TranscriptPane.GROUP_REVEAL_INTERVAL_MS);
    } else if (this.agent !== null && !this.isBusyOrBackgroundRunning()) {
      const latestKey = this.latestFinalAssistantKey();
      if (latestKey.length > 0 && latestKey !== this.lastObservedAssistantKey) {
        this.lastObservedAssistantKey = latestKey;
        this.scheduleSuggestionsRefresh(this.agent.id, 320);
      }
    }
  }

  private hasTrailingStatusItem(): boolean {
    if (this.agent === null) {
      return false;
    }
    if (this.isShowingThinkingIndicator()) {
      return true;
    }
    return !this.agent.running && this.isBackgroundTaskRunning();
  }

  private totalListItemCount(): number {
    if (this.agent === null) {
      return 0;
    }
    let count = this.displayedEntries.length;
    if (this.hasMoreHistory) {
      count += 1;
    }
    if (this.entries.length === 0 && !this.agent.running) {
      count += 1;
    }
    if (this.hasTrailingStatusItem()) {
      count += 1;
    }
    return count;
  }

  private pinToBottomImmediate(smooth: boolean = false): void {
    if (!this.listAttached) {
      return;
    }
    const total = this.totalListItemCount();
    if (total <= 0) {
      return;
    }
    this.scroller.scrollToIndex(total - 1, smooth, ScrollAlign.END);
  }

  private schedulePinToBottom(smooth: boolean = false): void {
    if (smooth) {
      this.pendingSmoothPin = true;
    }
    if (this.framePinPending) {
      return;
    }
    this.framePinPending = true;
    try {
      this.getUIContext().postFrameCallback(new BottomPinFrameCallback(() => {
        this.framePinPending = false;
        const useSmooth = this.pendingSmoothPin;
        this.pendingSmoothPin = false;
        if (this.listAttached && this.followingEnd && !this.userScrolling && this.entries.length > 0) {
          this.pinToBottomImmediate(useSmooth);
        }
      }));
    } catch {
      this.framePinPending = false;
      this.pendingSmoothPin = false;
    }
  }

  private scrollToEnd(immediate: boolean = false): void {
    this.followingEnd = true;
    this.unreadBelowCount = 0;
    if (this.entries.length > 0) {
      if (immediate) {
        this.pinToBottomImmediate();
      }
      this.schedulePinToBottom();
    }
  }

  aboutToAppear(): void {
    this.lastTailScrollSig = this.computeTailScrollSig();
    this.lastTailKey = this.tailKey();
    this.seenEntryKeys.clear();
    this.liveAnimatedUntilByKey.clear();
    this.clearGroupRevealQueue();
    if (this.entries.length > 0) {
      this.seedHistoricalEntryKeys();
      this.initialHistorySettled = true;
    } else {
      this.initialHistorySettled = false;
    }
    if (this.agent !== null) {
      this.shownAgentId = this.agent.id;
      this.lastObservedRunning = this.agent.running;
      this.lastObservedBgRunning = this.agent.backgroundRunning === true;
      this.lastObservedAssistantKey = this.latestFinalAssistantKey();
      this.primeSuggestionsFromCache(this.agent.id);
      void this.loadSuggestionsForAgent(this.agent.id);
    }
  }

  aboutToDisappear(): void {
    this.imgPreview.reset();
    this.docPreviewCtrl.close();
    this.listAttached = false;
    this.framePinPending = false;
    this.pendingSmoothPin = false;
    this.clearGroupRevealQueue();
    this.clearSuggestionTimers();
  }

  private clearSuggestionTimers(): void {
    if (this.suggestionRefreshTimer !== -1) {
      clearTimeout(this.suggestionRefreshTimer);
      this.suggestionRefreshTimer = -1;
    }
    if (this.skeletonDelayTimer !== -1) {
      clearTimeout(this.skeletonDelayTimer);
      this.skeletonDelayTimer = -1;
    }
    if (this.completionDebounceTimer !== -1) {
      clearTimeout(this.completionDebounceTimer);
      this.completionDebounceTimer = -1;
    }
  }

  private latestFinalAssistantKey(): string {
    for (let i = this.entries.length - 1; i >= 0; i--) {
      const e = this.entries[i];
      if (e.role === 'assistant' && !e.isInternalActivity && !e.streaming && e.text.trim().length > 0) {
        return e.id + ':' + String(e.seq) + ':' + String(e.text.length);
      }
    }
    return '';
  }

  private isBusyOrBackgroundRunning(): boolean {
    return this.agent !== null && (this.agent.running || this.isBackgroundTaskRunning());
  }

  private scheduleSuggestionsRefresh(agentId: string, delayMs: number): void {
    if (agentId.length === 0) {
      return;
    }
    if (this.suggestionRefreshTimer !== -1) {
      clearTimeout(this.suggestionRefreshTimer);
      this.suggestionRefreshTimer = -1;
    }
    this.suggestionRefreshTimer = setTimeout(() => {
      this.suggestionRefreshTimer = -1;
      if (this.agent !== null && this.agent.id === agentId && !this.isBusyOrBackgroundRunning()) {
        void this.loadSuggestionsForAgent(agentId);
      }
    }, Math.max(80, delayMs));
  }

  @Monitor('ui.suggestionSettingsRev')
  onSuggestionSettingsRevChanged(): void {
    this.store.cachedSuggestionSettings = null;
    this.store.cachedPhrases = [];
    if (this.agent !== null) {
      this.completionCache.clear();
      this.aiCompletionSuffix = '';
      void this.loadSuggestionsForAgent(this.agent.id);
    }
  }

  @Monitor('agent')
  onAgentChanged(): void {
    if (this.agent === null) {
      return;
    }
    const agentChanged = this.agent.id !== this.shownAgentId;
    this.shownAgentId = this.agent.id;
    const bgNow = this.agent.backgroundRunning === true;
    const justStartedTurn = !agentChanged && !this.lastObservedRunning && this.agent.running;
    const justFinishedTurn = !agentChanged && this.lastObservedRunning && !this.agent.running && !bgNow;
    const justStartedBg = !agentChanged && !this.lastObservedBgRunning && bgNow;
    const justFinishedBg = !agentChanged && this.lastObservedBgRunning && !bgNow && !this.agent.running;
    this.lastObservedRunning = this.agent.running;
    this.lastObservedBgRunning = bgNow;
    if (agentChanged) {
      this.docPreviewCtrl.close();
      this.remoteSuggestions = [];
      this.aiCompletionSuffix = '';
      this.followingEnd = true;
      this.unreadBelowCount = 0;
      this.prefetchedAttachmentKeys.clear();
      this.seenEntryKeys.clear();
      this.liveAnimatedUntilByKey.clear();
      this.clearGroupRevealQueue();
      if (this.entries.length > 0) {
        this.seedHistoricalEntryKeys();
        this.initialHistorySettled = true;
      } else {
        this.initialHistorySettled = false;
      }
      this.lastObservedAssistantKey = this.latestFinalAssistantKey();
      this.lastTailScrollSig = this.computeTailScrollSig();
      this.lastTailKey = this.tailKey();
      this.primeSuggestionsFromCache(this.agent.id);
      void this.loadSuggestionsForAgent(this.agent.id);
      if (this.entries.length > 0) {
        this.scrollToEnd(false);
      }
    } else if (justStartedTurn || justStartedBg) {
      this.remoteSuggestions = this.remoteSuggestions.filter((item: SuggestionCandidate): boolean => item.source === 'phrase');
      this.showLoadingSkeleton = false;
      if (this.followingEnd) {
        this.scrollToEnd(false);
      }
    } else if (justFinishedTurn || justFinishedBg) {
      this.scheduleSuggestionsRefresh(this.agent.id, 280);
    }
  }

  @Monitor('entries')
  onEntriesChanged(): void {
    const nextSig = this.computeTailScrollSig();
    const tailChanged = nextSig !== this.lastTailScrollSig;
    this.lastTailScrollSig = nextSig;
    const nextTailKey = this.tailKey();
    const newTail = nextTailKey !== this.lastTailKey;
    this.lastTailKey = nextTailKey;
    let revealedFreshBubble = false;
    let queuedOnly = false;

    if (this.pendingGroupRevealKeys.length > 0) {
      const existingKeys: Set<string> = new Set<string>();
      for (let i = 0; i < this.entries.length; i++) {
        existingKeys.add(this.store.entryKeyOf(this.entries[i]));
      }
      const pruned: Array<string> = [];
      for (let i = 0; i < this.pendingGroupRevealKeys.length; i++) {
        if (existingKeys.has(this.pendingGroupRevealKeys[i])) {
          pruned.push(this.pendingGroupRevealKeys[i]);
        }
      }
      if (pruned.length !== this.pendingGroupRevealKeys.length) {
        this.pendingGroupRevealKeys = pruned;
        if (pruned.length === 0 && this.groupRevealTimer !== -1) {
          clearTimeout(this.groupRevealTimer);
          this.groupRevealTimer = -1;
        }
      }
    }

    if (!this.initialHistorySettled && this.entries.length > 0) {
      this.clearGroupRevealQueue();
      this.seedHistoricalEntryKeys();
      this.initialHistorySettled = true;
    } else if (this.loadingOlder) {
      this.clearGroupRevealQueue();
      this.seedHistoricalEntryKeys();
    } else if (this.entries.length > 0) {
      let maxPrevSeenIdx = -1;
      const unseenEntries: Array<TranscriptEntry> = [];
      const unseenIndices: Array<number> = [];
      for (let i = 0; i < this.entries.length; i++) {
        const key = this.store.entryKeyOf(this.entries[i]);
        if (this.seenEntryKeys.has(key)) {
          maxPrevSeenIdx = i;
        } else {
          this.seenEntryKeys.add(key);
          unseenEntries.push(this.entries[i]);
          unseenIndices.push(i);
        }
      }
      const tailUnseen: Array<TranscriptEntry> = [];
      for (let i = 0; i < unseenEntries.length; i++) {
        if (unseenIndices[i] > maxPrevSeenIdx) {
          tailUnseen.push(unseenEntries[i]);
        }
      }
      if (tailUnseen.length > 0 && tailUnseen.length <= 10) {
        const now = Date.now();
        const isGroup = this.agent !== null && this.agent.isGroup;
        const isRunning = this.agent !== null && this.agent.running;
        const nextPending: Array<string> = this.pendingGroupRevealKeys.slice();
        let newlyQueuedCount = 0;
        for (let i = 0; i < tailUnseen.length; i++) {
          const ent = tailUnseen[i];
          if (!this.isFreshLiveEntry(ent) && !isRunning) {
            continue;
          }
          const key = this.store.entryKeyOf(ent);
          const isGroupBotReply = isGroup && ent.role === 'assistant' && !ent.isInternalActivity;
          if (!isGroupBotReply) {
            this.liveAnimatedUntilByKey.set(key, now + 1800);
            if (!ent.streaming) {
              revealedFreshBubble = true;
            }
          } else if (nextPending.length === 0 && (now - this.lastGroupBubbleRevealAtMs) >= TranscriptPane.GROUP_REVEAL_INTERVAL_MS) {
            this.liveAnimatedUntilByKey.set(key, now + 1800);
            this.lastGroupBubbleRevealAtMs = now;
            if (!ent.streaming) {
              revealedFreshBubble = true;
            }
          } else if (nextPending.indexOf(key) < 0) {
            nextPending.push(key);
            newlyQueuedCount += 1;
          }
        }
        if (newlyQueuedCount > 0) {
          this.pendingGroupRevealKeys = nextPending;
          const elapsed = Math.max(0, now - this.lastGroupBubbleRevealAtMs);
          const delayMs = elapsed >= TranscriptPane.GROUP_REVEAL_INTERVAL_MS
            ? TranscriptPane.GROUP_REVEAL_INTERVAL_MS
            : Math.max(120, TranscriptPane.GROUP_REVEAL_INTERVAL_MS - elapsed);
          this.scheduleNextGroupReveal(delayMs);
          if (!revealedFreshBubble) {
            queuedOnly = true;
          }
        }
      }
      const displayed = this.displayedEntries;
      for (let i = 0; i < displayed.length; i++) {
        this.seenEntryKeys.add(this.store.entryKeyOf(displayed[i]));
      }
    }
    if (tailChanged && this.entries.length > 0 && !this.loadingOlder) {
      if (this.followingEnd) {
        this.schedulePinToBottom(revealedFreshBubble);
      } else if (newTail && !queuedOnly) {
        this.unreadBelowCount += 1;
      }
    }
    if (this.agent !== null && !this.isBusyOrBackgroundRunning() && this.pendingGroupRevealKeys.length === 0) {
      const nextKey = this.latestFinalAssistantKey();
      if (nextKey.length > 0 && nextKey !== this.lastObservedAssistantKey) {
        this.lastObservedAssistantKey = nextKey;
        this.scheduleSuggestionsRefresh(this.agent.id, 360);
      }
    }
  }

  private prefetchUpcomingAttachments(visibleEndIndex: number): void {
    const displayed = this.displayedEntries;
    const aid = this.agent !== null ? this.agent.id : '';
    if (aid.length === 0 || displayed.length === 0) {
      return;
    }
    const offset = this.hasMoreHistory ? 1 : 0;
    const startIdx = Math.max(0, visibleEndIndex - offset + 1);
    const stopIdx = Math.min(displayed.length, startIdx + 5);
    if (stopIdx > startIdx) {
      const upcomingSlice = displayed.slice(startIdx, stopIdx);
      warmInlineWebCardsForEntries(aid, upcomingSlice, upcomingSlice.length);
    }
    for (let i = startIdx; i < stopIdx; i++) {
      const entry = displayed[i];
      for (let a = 0; a < entry.attachments.length; a++) {
        const att = entry.attachments[a];
        const ref = att.path || att.url;
        if (ref.length === 0 || ref.startsWith('data:') || ref.startsWith('file://dev.rokbot.local/')) {
          continue;
        }
        const mime = (att.mimeType || '').toLowerCase();
        const isImg = mime.startsWith('image/') || /\.(png|jpe?g|webp|gif|svg|heic)(?:[?#]|$)/i.test(ref);
        if (!isImg) {
          continue;
        }
        const cacheKey = aid + '::' + ref;
        if (this.prefetchedAttachmentKeys.has(cacheKey)) {
          continue;
        }
        this.prefetchedAttachmentKeys.add(cacheKey);
        if (this.store.peekCachedAttachmentDataUrl(ref, aid).length === 0) {
          void this.store.requireCore().resolveAttachmentDataUrl(ref, aid);
        }
      }
    }
  }

  private async triggerLoadOlder(): Promise<void> {
    if (this.agent === null || this.loadingOlder || !this.hasMoreHistory) {
      return;
    }
    this.loadingOlder = true;
    try {
      await this.store.loadOlderTranscript(this.agent.id);
    } finally {
      this.loadingOlder = false;
    }
  }

  private hasLiveAssistantStream(): boolean {
    for (let i = this.entries.length - 1; i >= 0; i--) {
      const item = this.entries[i];
      if (item.role !== 'user' && !item.isInternalActivity && item.streaming && item.text.trim().length > 0) {
        return true;
      }
      if (item.role === 'user') {
        break;
      }
    }
    return false;
  }

  @Computed
  get displayedEntries(): Array<TranscriptEntry> {
    return this.displayEntries();
  }

  private displayEntries(): Array<TranscriptEntry> {
    return mergeTranscriptDisplayEntries(
      this.entries,
      this.pendingGroupRevealKeys,
      (entry: TranscriptEntry): string => this.store.entryKeyOf(entry)
    );
  }

  private activeHandoffText(): string {
    if (this.agent === null) {
      return '';
    }
    const handoff = this.store.boxHandoffs.get(this.agent.id);
    if (handoff === undefined) {
      return '';
    }
    return handoff.instruction || RBL($r('app.string.bot_needs_your_help_on_the_remote_screen'));
  }

  private isBackgroundTaskRunning(): boolean {
    if (this.agent === null || this.activeHandoffText().length > 0) {
      return false;
    }
    return this.agent.backgroundRunning === true;
  }

  private isDesktopSubagentRunning(): boolean {
    if (!this.isBackgroundTaskRunning() || this.agent === null) {
      return false;
    }
    const subType = this.agent.backgroundSubagentType ?? '';
    if (subType === 'computerUse' || subType === 'browserUse') {
      return true;
    }
    const box: ForeverBoxStatus | undefined = this.store.foreverBoxByAgent.get(this.agent.id);
    return box !== undefined && box.running && box.slot.length > 0;
  }

  private effectiveRemoteSuggestions(): Array<SuggestionCandidate> {
    if (this.isBusyOrBackgroundRunning() && !this.composerFocused && this.draftText.trim().length === 0) {
      return this.remoteSuggestions.filter((item: SuggestionCandidate): boolean => item.source === 'phrase');
    }
    return this.remoteSuggestions;
  }

  private liveBackgroundTaskHeadline(): string {
    return resolveBackgroundTaskHeadline(this.agent);
  }

  private nextSpeakingGroupMember(): RokAgentSummary | null {
    void this.ui.agentsRev;
    void this.avatarMoodRev;
    return predictNextSpeakingGroupMember(
      this.agent,
      this.store.agents,
      this.entries,
      this.pendingGroupRevealKeys,
      (entry: TranscriptEntry): string => this.store.entryKeyOf(entry)
    );
  }

  private liveThinkingLabel(): string {
    void this.avatarMoodRev;
    return resolveLiveThinkingLabel(
      this.agent, this.nextSpeakingGroupMember(), this.pendingGroupRevealKeys.length,
      (aid: string): string => this.store.getAgentActivityLabel(aid),
      (aid: string): string => this.store.getAgentAvatarState(aid)
    );
  }

  private liveThinkingToolSteps(): Array<string> {
    void this.avatarMoodRev;
    return resolveLiveThinkingToolSteps(this.agent, this.nextSpeakingGroupMember(), (aid: string): Array<string> => this.store.getAgentLiveToolSteps(aid));
  }

  private headerMoodDotColor(): ResourceColor | null {
    void this.avatarMoodRev;
    return resolveHeaderMoodDotColor(this.agent, (aid: string): string => this.store.getAgentAvatarState(aid));
  }

  private isSuggestionStripVisible(): boolean {
    if (!this.suggestionSettings.enabled) {
      return false;
    }
    const visibleRemote = this.effectiveRemoteSuggestions();
    return this.composerFocused ||
      this.draftText.length > 0 ||
      this.aiCompletionSuffix.length > 0 ||
      this.phrases.length > 0 ||
      visibleRemote.length > 0 ||
      (this.showLoadingSkeleton && !this.isBusyOrBackgroundRunning());
  }

  private activeAsyncTurnError(): string {
    if (this.agent === null) {
      return '';
    }
    return this.store.getAsyncTurnError(this.agent.id);
  }

  private isAgentNoBoxMode(): boolean {
    if (this.agent === null) {
      return false;
    }
    return this.store.foreverBoxByAgent.get(this.agent.id)?.mode === 'none';
  }

  private transcriptTopInsetVp(): number {
    const headerTop = Math.max(8, this.avoidTopVp + 6);
    const headerHeight = headerTop + 44 + 10;
    const offlineExtra = this.transportState !== 'online' ? 42 : 0;
    const asyncErrExtra = this.activeAsyncTurnError().length > 0 ? 44 : 0;
    const handoffExtra = this.activeHandoffText().length > 0
      ? 44
      : (this.agent !== null && !this.agent.running && this.isBackgroundTaskRunning() ? 48 : 0);
    return headerHeight + offlineExtra + asyncErrExtra + handoffExtra;
  }

  private transcriptBottomInsetVp(): number {
    const safeBottom = this.keyboardHeightVp > 0 ? 8 : Math.max(10, this.avoidBottomVp + 6);
    const suggestionExtra = (this.suggestionSettings.enabled || this.isSuggestionStripVisible()) ? 42 : 0;
    const replyExtra = this.replyEntry !== null ? 42 : 0;
    const attachExtra = this.stagedAttachments.length > 0 ? 38 : 0;
    return 62 + safeBottom + suggestionExtra + replyExtra + attachExtra;
  }

  private safeTopInsetVp(): number {
    const desired = this.transcriptTopInsetVp();
    const maxBudget = Math.max(0, this.listHeightVp - 48);
    return Math.min(desired, Math.floor(maxBudget * 0.45));
  }

  private safeBottomInsetVp(): number {
    const desired = this.transcriptBottomInsetVp();
    const remain = Math.max(0, this.listHeightVp - 48 - this.safeTopInsetVp());
    return Math.min(desired, remain);
  }

  private currentLocaleCode(): string {
    return RokLocaleManager.isChinese() ? 'zh' : 'en';
  }

  private shownNonPhraseTexts(): Array<string> {
    const out: Array<string> = [];
    for (let i = 0; i < this.remoteSuggestions.length; i++) {
      const item = this.remoteSuggestions[i];
      if (item.source !== 'phrase' && item.text.trim().length > 0) {
        out.push(item.text.trim());
      }
    }
    return out;
  }

  private setReplyEntryAndRefresh(entry: TranscriptEntry | null): void {
    const prevId = this.replyEntry !== null ? this.replyEntry.id : '';
    const nextId = entry !== null ? entry.id : '';
    this.replyEntry = entry;
    if (prevId !== nextId && this.agent !== null && !this.agent.running) {
      this.scheduleSuggestionsRefresh(this.agent.id, 120);
    }
  }

  private handleDraftChanged(nextText: string): void {
    this.draftText = nextText;
    this.aiCompletionSuffix = '';
    if (this.completionDebounceTimer !== -1) {
      clearTimeout(this.completionDebounceTimer);
      this.completionDebounceTimer = -1;
    }
    if (this.agent === null || !this.suggestionSettings.enabled || !this.suggestionSettings.completionEnabled) {
      return;
    }
    const trimmed = nextText.trim();
    if (trimmed.length < 2) {
      return;
    }
    const agentId = this.agent.id;
    const cacheKey = agentId + '|' + nextText;
    const cached = this.completionCache.get(cacheKey);
    if (cached !== undefined) {
      this.aiCompletionSuffix = cached;
      return;
    }
    const seq = ++this.completionRequestSeq;
    const draftSnapshot = nextText;
    const locale = this.currentLocaleCode();
    this.completionDebounceTimer = setTimeout(() => {
      this.completionDebounceTimer = -1;
      void this.runInlineCompletion(agentId, draftSnapshot, locale, seq);
    }, 350);
  }

  private async runInlineCompletion(agentId: string, draftSnapshot: string, locale: string, seq: number): Promise<void> {
    try {
      const suffix = await this.store.requireCore().completeSuggestion(agentId, draftSnapshot, locale);
      if (seq !== this.completionRequestSeq || this.agent === null || this.agent.id !== agentId || this.draftText !== draftSnapshot) {
        return;
      }
      if (this.completionCache.size >= 30) {
        for (const oldest of this.completionCache.keys()) {
          this.completionCache.delete(oldest);
          break;
        }
      }
      this.completionCache.set(agentId + '|' + draftSnapshot, suffix);
      this.aiCompletionSuffix = suffix;
    } catch {}
  }

  private handleAcceptAiCompletion(suffix: string): void {
    if (suffix.length === 0) {
      return;
    }
    this.draftText = this.draftText + suffix;
    this.aiCompletionSuffix = '';
  }

  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async loadSuggestionsForAgent(agentId: string): Promise<void> {
    if (agentId.length === 0) {
      return;
    }
    const seq = ++this.suggestionRequestSeq;
    this.loadingSuggestions = true;
    if (this.skeletonDelayTimer !== -1) {
      clearTimeout(this.skeletonDelayTimer);
      this.skeletonDelayTimer = -1;
    }
    if (this.remoteSuggestions.length === 0 && this.phrases.length === 0) {
      this.skeletonDelayTimer = setTimeout(() => {
        this.skeletonDelayTimer = -1;
        if (this.loadingSuggestions && seq === this.suggestionRequestSeq && this.remoteSuggestions.length === 0) {
          this.showLoadingSkeleton = true;
        }
      }, 180);
    }
    try {
      const core = this.store.requireCore();
      const loadedSettings = await core.getSuggestionSettings();
      const loadedPhrases = await core.listCustomPhrases();
      if (seq !== this.suggestionRequestSeq) {
        return;
      }
      this.suggestionSettings = loadedSettings;
      this.phrases = loadedPhrases;
      this.store.cachedSuggestionSettings = loadedSettings;
      this.store.cachedPhrases = loadedPhrases;
      if (!this.suggestionSettings.enabled) {
        this.remoteSuggestions = [];
        this.store.cachedSuggestionsByAgent.delete(agentId);
        this.loadingSuggestions = false;
        this.showLoadingSkeleton = false;
        return;
      }
      if (this.isBusyOrBackgroundRunning() && !this.composerFocused) {
        this.remoteSuggestions = this.remoteSuggestions.filter((item: SuggestionCandidate): boolean => item.source === 'phrase');
        this.loadingSuggestions = false;
        this.showLoadingSkeleton = false;
        return;
      }
      const quotes: Array<string> = this.replyEntry !== null && this.replyEntry.text.trim().length > 0
        ? [this.replyEntry.text.trim().substring(0, 200)]
        : [];
      const res = await core.fetchConversationSuggestions(agentId, '', this.currentLocaleCode(), quotes);
      if (seq !== this.suggestionRequestSeq) {
        return;
      }
      if (res.ok) {
        this.remoteSuggestions = res.items;
        this.completionPool = res.completionCandidates;
        this.store.cachedSuggestionsByAgent.set(agentId, res.items);
        this.store.cachedCompletionPoolByAgent.set(agentId, res.completionCandidates);
        this.lastSuggestionAgentId = agentId;
      } else if (this.lastSuggestionAgentId !== agentId) {
        this.remoteSuggestions = [];
      }
    } catch {
      if (seq === this.suggestionRequestSeq) {
        this.remoteSuggestions = [];
      }
    }
    if (seq === this.suggestionRequestSeq) {
      this.loadingSuggestions = false;
      this.showLoadingSkeleton = false;
      if (this.skeletonDelayTimer !== -1) {
        clearTimeout(this.skeletonDelayTimer);
        this.skeletonDelayTimer = -1;
      }
    }
  }

  private async dispatchMessage(textToSend: string, restoreOnFailure: boolean): Promise<boolean> {
    if (this.agent === null) {
      return false;
    }
    const agentId = this.agent.id;
    const trimmed = textToSend.trim();
    if (trimmed.length === 0 && this.stagedAttachments.length === 0) {
      return false;
    }
    const paths: Array<string> = [];
    const names: Array<string> = [];
    for (let i = 0; i < this.stagedAttachments.length; i++) {
      paths.push(this.stagedAttachments[i].path);
      names.push(this.stagedAttachments[i].name);
    }
    const replyId = this.replyEntry !== null ? this.replyEntry.id : '';
    const replyPreview = this.replyEntry !== null ? this.replyEntry.text : '';
    const savedAttachments = this.stagedAttachments;
    const savedReply = this.replyEntry;

    this.draftText = '';
    this.aiCompletionSuffix = '';
    this.stagedAttachments = [];
    this.replyEntry = null;
    this.remoteSuggestions = this.remoteSuggestions.filter((item: SuggestionCandidate): boolean => item.source === 'phrase');

    const nonce = 'hm_' + util.generateRandomUUID(true);
    this.initialHistorySettled = true;
    this.clearGroupRevealQueue();
    if (trimmed.length > 0 || paths.length > 0) {
      this.store.optimisticAppendUserMessage(agentId, trimmed, replyId, replyPreview, nonce, paths, names);
      this.scrollToEnd();
    }

    const input: SendPromptInput = {
      agentId: agentId,
      clientNonce: nonce,
      prompt: trimmed,
      replyToId: replyId,
      attachmentPaths: paths,
      attachmentNames: names,
      isFork: false
    };

    let resAccepted = false;
    let resEchoId = '';
    let resError = '';
    try {
      const res = await this.store.requireCore().sendPrompt(input);
      resAccepted = res.accepted;
      resEchoId = res.echoEntryId;
      resError = res.error;
    } catch (err) {
      resAccepted = false;
      resError = (err as Error).message || '';
    }
    if (!resAccepted) {
      this.store.removeOptimisticSend(agentId, nonce);
      if (restoreOnFailure) {
        this.draftText = textToSend;
        this.stagedAttachments = savedAttachments;
        this.replyEntry = savedReply;
      }
      try {
        this.getUIContext().getPromptAction().showToast({
          message: resError.length > 0
            ? resError
            : RBL($r('app.string.send_failed_reconnecting_to_host'))
        });
      } catch {}
      if (this.store.transportState !== 'online') {
        this.store.manualReconnectNow();
      } else {
        this.store.scheduleTranscriptReconcile(agentId, 120);
      }
      return false;
    }
    this.store.confirmOptimisticSend(agentId, nonce, resEchoId);
    this.store.scheduleTranscriptReconcile(agentId, this.store.transportState === 'online' ? 360 : 120);
    this.scrollToEnd();
    return true;
  }

  private async handleTapSendSuggestion(cand: SuggestionCandidate): Promise<void> {
    if (this.agent === null) {
      return;
    }
    const agentId = this.agent.id;
    const shownSnapshot = this.shownNonPhraseTexts();
    if (cand.source !== 'phrase') {
      const remaining: Array<SuggestionCandidate> = [];
      for (let i = 0; i < this.remoteSuggestions.length; i++) {
        if (this.remoteSuggestions[i].id !== cand.id) {
          remaining.push(this.remoteSuggestions[i]);
        }
      }
      this.remoteSuggestions = remaining;
      this.store.cachedSuggestionsByAgent.set(agentId, remaining);
    }
    const ok = await this.dispatchMessage(cand.text, true);
    if (ok && cand.source !== 'phrase') {
      void this.store.requireCore().sendSuggestionFeedback(agentId, cand.text, cand.source, 'tap', shownSnapshot);
    }
  }

  private handleDismissSuggestion(cand: SuggestionCandidate): void {
    if (this.agent === null) {
      return;
    }
    const shownSnapshot = this.shownNonPhraseTexts();
    const next: Array<SuggestionCandidate> = [];
    for (let i = 0; i < this.remoteSuggestions.length; i++) {
      if (this.remoteSuggestions[i].id !== cand.id) {
        next.push(this.remoteSuggestions[i]);
      }
    }
    this.remoteSuggestions = next;
    this.store.cachedSuggestionsByAgent.set(this.agent.id, next);
    if (cand.source !== 'phrase') {
      void this.store.requireCore().sendSuggestionFeedback(this.agent.id, cand.text, cand.source, 'dismiss', shownSnapshot);
    }
  }

  private handleDismissAllSuggestions(): void {
    if (this.agent === null) {
      return;
    }
    const shownSnapshot = this.shownNonPhraseTexts();
    this.remoteSuggestions = this.remoteSuggestions.filter((item: SuggestionCandidate): boolean => item.source === 'phrase');
    this.store.cachedSuggestionsByAgent.set(this.agent.id, this.remoteSuggestions);
    if (shownSnapshot.length > 0) {
      void this.store.requireCore().sendSuggestionFeedback(this.agent.id, '', 'model', 'dismiss', shownSnapshot);
    }
  }

  private async handleReadAloud(entry: TranscriptEntry): Promise<void> {
    if (entry.text.trim().length === 0) {
      return;
    }
    const dest = this.getUiContext().cacheDir + '/tts_' + String(Date.now()) + '.mp3';
    await this.store.requireCore().synthesizeSpeechToFile(entry.text, dest);
  }

  private async handleReadAloudPanel(entry: TranscriptEntry): Promise<void> {
    if (entry.text.trim().length === 0) {
      return;
    }
    const author = entry.senderName.length > 0 ? entry.senderName : (this.agent?.name || 'RokBot');
    const firstLine = entry.text.trim().split('\n')[0].replace(/^[#>*`\s-]+/, '').trim();
    const title = firstLine.length > 0 ? firstLine.slice(0, 48) : RBL($r('app.string.read_aloud'));
    const ok = await this.store.requireCore().readAloudWithSystemPanel(entry.id || String(Date.now()), title, author, entry.text);
    if (!ok) {
      await this.handleReadAloud(entry);
    }
  }

  private scrollToEntryId(entryId: string): void {
    if (entryId.length === 0) {
      return;
    }
    const displayed = this.displayedEntries;
    const offset = this.hasMoreHistory ? 1 : 0;
    for (let i = 0; i < displayed.length; i++) {
      if (displayed[i].id === entryId) {
        this.scroller.scrollToIndex(i + offset, true, ScrollAlign.CENTER);
        return;
      }
    }
  }

  @Builder
  private buildReplySwipeAction(entry: TranscriptEntry) {
    Row() {
      Row() {
        RokIcon({ name: 'reply', iconSize: 16, color: RokColor.accentText })
      }
      .width(36)
      .height(36)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.accent)
      .borderRadius(18)
      .onClick(() => {
        this.setReplyEntryAndRefresh(entry);
      })
    }
    .padding({ left: 8, right: 8 })
  }

  build() {
    if (this.agent === null) {
      Column({ space: 12 }) {
        RokLogoMark({ logoSize: 56 })
        Text(RBL($r('app.string.select_a_conversation_to_start')))
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(RokColor.textSecondary)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.bgPrimary)
    } else {
      Stack({ alignContent: Alignment.Top }) {
        Stack({ alignContent: Alignment.Bottom }) {
          List({
            space: 10,
            scroller: this.scroller
          }) {
            if (this.hasMoreHistory) {
              ListItem() {
                Row() {
                  Button(this.loadingOlder ? RBL($r('app.string.loading_2')) : RBL($r('app.string.load_earlier_messages')))
                    .height(32)
                    .fontSize(13)
                    .fontColor(RokColor.textSecondary)
                    .backgroundColor(RokColor.inputBg)
                    .borderRadius(16)
                    .enabled(!this.loadingOlder)
                    .onClick(() => {
                      void this.triggerLoadOlder();
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 4, bottom: 4 })
              }
            }

            if (this.entries.length === 0 && !this.agent.running) {
              ListItem() {
                Column({ space: 10 }) {
                  RokAvatar({
                    agentId: this.agent.id,
                    name: this.agent.name,
                    avatarDataUrl: this.agent.avatarDataUrl,
                    avatarUrl: this.agent.avatarUrl,
                    avatarColor: this.agent.avatarColor,
                    avatarShape: this.agent.avatarShape,
                    isGroup: this.agent.isGroup,
                    memberIds: this.agent.memberIds,
                    interactivePoke: true,
                    avatarSize: 76
                  })
                  Text(this.agent.name || 'RokBot')
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(RokColor.textPrimary)
                  Text(
                    this.agent.description.length > 0
                      ? this.agent.description
                      : RBL($r('app.string.tap_avatar_to_interact_or_send_a_message_bel'))
                  )
                    .fontSize(13)
                    .fontColor(RokColor.textSecondary)
                    .textAlign(TextAlign.Center)
                    .padding({ left: 28, right: 28 })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Center)
                .padding({ top: 44, bottom: 24 })
              }
            }

            Repeat<TranscriptEntry>(this.displayedEntries)
              .each((ri: RepeatItem<TranscriptEntry>) => {
                ListItem() {
                  Row({ space: 8 }) {
                    if (this.selCtrl.selectMode && this.selCtrl.isDeletable(ri.item)) {
                      Checkbox({ name: ri.item.id, group: 'transcriptMultiSelect' })
                        .select(this.selCtrl.isSelected(ri.item.id))
                        .selectedColor(RokColor.accent)
                        .shape(CheckBoxShape.CIRCLE)
                        .hitTestBehavior(HitTestMode.None)
                        .transition(RokHarmonyEffects.inlineCardTransition())
                    }
                    Column() {
                      MessageItemView({
                        entry: ri.item,
                        isGroupChat: this.agent !== null ? this.agent.isGroup : false,
                        useExternalImageCover: true,
                        useExternalDocSheet: true,
                        animateAppear: this.shouldAnimateEntryAppear(ri.item),
                        onOpenImagePreview: (
                          agentId: string,
                          att: TranscriptAttachment,
                          resolvedSrc: string,
                          galleryItems?: Array<TranscriptAttachment>,
                          gallerySources?: Array<string>,
                          activeIndex?: number
                        ) => {
                          this.imgPreview.show(agentId, att, resolvedSrc, galleryItems ?? [], gallerySources ?? [], activeIndex ?? 0);
                        },
                        onOpenDocSheet: (
                          agentId: string,
                          att: TranscriptAttachment,
                          entryText: string,
                          preloadedText: string,
                          preloadedKind: string,
                          isPdf: boolean
                        ) => {
                          const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
                          void this.docPreviewCtrl.openDocumentOrPdf(
                            ctx,
                            this.store,
                            agentId,
                            att,
                            entryText,
                            preloadedText,
                            preloadedKind,
                            isPdf
                          );
                        },
                        onReply: (target: TranscriptEntry) => {
                          this.setReplyEntryAndRefresh(target);
                        },
                        onReadAloud: (target: TranscriptEntry) => {
                          void this.handleReadAloud(target);
                        },
                        onReadAloudPanel: (target: TranscriptEntry) => {
                          void this.handleReadAloudPanel(target);
                        },
                        onApproveAction: (entryId: string, approvalId: string, approved: boolean, resolution: string): Promise<string> =>
                          runTranscriptApprovalAction(this.store, this.agent !== null ? this.agent.id : '', entryId, approvalId, approved, resolution),
                        onOpenCanvas: (canvasId: string) => {
                          this.onOpenSecondaryStage('canvas', canvasId);
                        },
                        onOpenComputer: () => {
                          this.onOpenSecondaryStage('computer', '');
                        },
                        onOpenSheet: (sheet: ActiveSheetKind) => {
                          if (sheet === 'automations' && this.splitCapable) {
                            this.onOpenSecondaryStage('automations', '');
                          } else {
                            this.onOpenSheet(sheet);
                          }
                        },
                        onRerunAutomation: (automationId: string) => {
                          if (this.agent !== null) {
                            void runTranscriptRerunAutomation(this.getUIContext(), this.store, this.agent.id, automationId);
                          }
                        },
                        onSelectWidgetOption: (entryId: string, answerText: string) => {
                          if (this.agent !== null && entryId.length > 0) {
                            this.store.recordLocalCardResolution(this.agent.id, entryId, 'widget', answerText);
                          }
                          void this.dispatchMessage(answerText, false);
                        },
                        onJumpToEntry: (targetId: string) => {
                          this.scrollToEntryId(targetId);
                        },
                        onContentHeightGrew: () => {
                          if (this.followingEnd && !this.userScrolling) {
                            this.schedulePinToBottom();
                          }
                        },
                        onQuickReplies: (target: TranscriptEntry) => {
                          this.selCtrl.openQuickSheet(target, 'replies');
                        },
                        onSelectText: (target: TranscriptEntry) => {
                          this.selCtrl.openQuickSheet(target, 'selectText');
                        },
                        onEnterSelectMode: (target: TranscriptEntry) => {
                          this.selCtrl.enterWith(target);
                        },
                        onDeleteEntry: (target: TranscriptEntry) => {
                          if (this.agent !== null && this.selCtrl.isDeletable(target)) {
                            this.selCtrl.promptDelete(this.getUIContext(), this.store, this.agent.id, [target.id]);
                          }
                        },
                        onOpenPluginLink: (ref: PluginUiLinkRef) => {
                          RokWorkspaceController.connect().openPluginWorkbench(ref);
                        }
                      })
                    }
                    .layoutWeight(1)
                    .hitTestBehavior(this.selCtrl.selectMode ? HitTestMode.None : HitTestMode.Default)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    if (this.selCtrl.selectMode && this.selCtrl.isDeletable(ri.item)) {
                      RokHarmonyEffects.hapticTap();
                      this.selCtrl.toggle(ri.item.id);
                    }
                  })
                  .transition(
                    this.shouldAnimateEntryAppear(ri.item)
                      ? RokHarmonyEffects.chatBubbleTransition(ri.item.role === 'user')
                      : TransitionEffect.IDENTITY
                  )
                }
                .swipeAction({
                  end: {
                    builder: () => {
                      this.buildReplySwipeAction(ri.item);
                    }
                  }
                })
                .onSizeChange((oldValue: SizeOptions, newValue: SizeOptions) => {
                  const oldH = Number(oldValue.height ?? 0);
                  const newH = Number(newValue.height ?? 0);
                  if (oldH > 0 && newH > 0 && Math.abs(newH - oldH) > 1 &&
                    this.followingEnd && !this.userScrolling && !this.scroller.isAtEnd()) {
                    this.schedulePinToBottom();
                  }
                })
              })
              .key((entry: TranscriptEntry) =>
                entry.role + '::' + this.store.entryKeyOf(entry) +
                (this.selCtrl.selectMode ? ('::s' + (this.selCtrl.isSelected(entry.id) ? '1' : '0')) : ''))
              .virtualScroll({
                totalCount: this.displayedEntries.length,
                reusable: true,
                memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
              })

            if (this.isShowingThinkingIndicator() || (!this.agent.running && this.isBackgroundTaskRunning())) {
              ListItem() {
                TranscriptThinkingTailBubble({
                  agent: this.agent,
                  nextGroupSpeaker: this.nextSpeakingGroupMember(),
                  thinkingLabel: this.liveThinkingLabel(),
                  liveToolSteps: this.liveThinkingToolSteps(),
                  showThinking: this.isShowingThinkingIndicator(),
                  showBackgroundTask: !this.agent.running && this.isBackgroundTaskRunning(),
                  backgroundHeadline: this.liveBackgroundTaskHeadline(),
                  desktopSubagentRunning: this.isDesktopSubagentRunning(),
                  onOpenComputer: () => {
                    this.onOpenSecondaryStage('computer', '');
                  }
                })
              }
              .transition(RokHarmonyEffects.chatBubbleTransition(false))
            }
          }
          .width('100%')
          .height('100%')
          .cachedCount(6)
          .stackFromEnd(this.entries.length > 0 || this.agent.running || this.pendingGroupRevealKeys.length > 0)
          .syncLoad(true)
          .maintainVisibleContentPosition(true)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ left: 12, right: 12 })
          .contentStartOffset(this.safeTopInsetVp())
          .contentEndOffset(this.safeBottomInsetVp())
          .scrollBar(BarState.Off)
          .onAttach(() => {
            this.listAttached = true;
          })
          .onDetach(() => {
            this.listAttached = false;
          })
          .onDidScroll((_offset: number, state: ScrollState) => {
            if (state === ScrollState.Scroll) {
              this.userScrolling = true;
            }
            if (this.userScrolling) {
              const atEnd = this.scroller.isAtEnd();
              if (atEnd !== this.followingEnd) {
                this.followingEnd = atEnd;
                if (atEnd) {
                  this.unreadBelowCount = 0;
                }
              }
            }
          })
          .onScrollStop(() => {
            if (this.userScrolling) {
              const atEnd = this.scroller.isAtEnd();
              if (atEnd !== this.followingEnd) {
                this.followingEnd = atEnd;
                if (atEnd) {
                  this.unreadBelowCount = 0;
                }
              }
            }
            this.userScrolling = false;
          })
          .onScrollIndex((start: number, end: number) => {
            if (start === 0 && !this.followingEnd && this.hasMoreHistory && !this.loadingOlder && this.entries.length >= 15) {
              void this.triggerLoadOlder();
            }
            this.prefetchUpcomingAttachments(end);
          })
          .onAreaChange((oldArea: Area, newArea: Area) => {
            const h = Number(newArea.height);
            const prevH = Number(oldArea.height);
            if (h > 120 && Math.abs(h - this.listHeightVp) > 2) {
              this.listHeightVp = h;
            }
            if (prevH > 120 && h > 120 && Math.abs(h - prevH) > 2 && this.followingEnd && !this.userScrolling && this.entries.length > 0) {
              this.schedulePinToBottom();
            }
          })

          Column() {
            if (!this.followingEnd && this.unreadBelowCount > 0) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(14)
                  .fontColor([RokColor.accentText])
                Text(RBL($r('app.string.new')))
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(RokColor.accentText)
                Text(String(this.unreadBelowCount))
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.accentText)
                  .contentTransition(new NumericTextTransition({ flipDirection: FlipDirection.DOWN }))
              }
              .height(32)
              .padding({ left: 12, right: 12 })
              .margin({ bottom: 6 })
              .backgroundColor(RokColor.accent)
              .borderRadius(16)
              .shadow({ radius: 14, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
              .clickEffect(RokHarmonyEffects.tactileLight())
              .transition(RokHarmonyEffects.dynamicCapsuleTransition())
              .onClick(() => {
                RokHarmonyEffects.hapticTap();
                this.scrollToEnd(true);
              })
            }

            if (this.selCtrl.selectMode) {
              MessageMultiSelectBar({
                selectedCount: this.selCtrl.selectedIds.length,
                totalDeletable: this.selCtrl.deletableIds(this.displayedEntries).length,
                deleting: this.selCtrl.deleting,
                onToggleSelectAll: () => { this.selCtrl.toggleAll(this.displayedEntries); },
                onCancel: () => { this.selCtrl.exit(); },
                onDeleteSelected: () => {
                  if (this.agent !== null) {
                    this.selCtrl.promptDelete(this.getUIContext(), this.store, this.agent.id, this.selCtrl.selectedIds);
                  }
                }
              })
            } else {
              SuggestionBar({
                visible: this.isSuggestionStripVisible(),
                draftText: this.draftText,
                aiCompletionSuffix: this.aiCompletionSuffix,
                settings: this.suggestionSettings,
                phrases: this.phrases,
                remoteSuggestions: this.effectiveRemoteSuggestions(),
                completionPool: this.completionPool,
                loading: this.showLoadingSkeleton && !this.isBusyOrBackgroundRunning(),
                onTapSendSuggestion: (cand: SuggestionCandidate) => {
                  void this.handleTapSendSuggestion(cand);
                },
                onApplyLocalCompletion: (fullText: string) => {
                  this.handleDraftChanged(fullText);
                },
                onAcceptAiCompletion: (suffix: string) => {
                  this.handleAcceptAiCompletion(suffix);
                },
                onDismissAiCompletion: () => {
                  this.aiCompletionSuffix = '';
                },
                onDismissSuggestion: (cand: SuggestionCandidate) => {
                  this.handleDismissSuggestion(cand);
                },
                onDismissAllSuggestions: () => {
                  this.handleDismissAllSuggestions();
                }
              })

              ComposerBar({
                draftText: this.draftText,
                agentId: this.agent.id,
                isGroupAgent: this.agent.isGroup,
                entryCount: this.displayedEntries.length,
                agentRunning: this.agent.running,
                replyEntry: this.replyEntry,
                stagedAttachments: this.stagedAttachments,
                onDraftChanged: (nextText: string) => {
                  this.handleDraftChanged(nextText);
                },
                onFocusChanged: (focused: boolean) => {
                  this.composerFocused = focused;
                  if (focused) {
                    setTimeout(() => {
                      this.scrollToEnd(true);
                    }, 60);
                  }
                  if (focused && this.agent !== null && (this.lastSuggestionAgentId !== this.agent.id || this.remoteSuggestions.length === 0)) {
                    void this.loadSuggestionsForAgent(this.agent.id);
                  }
                },
                onSend: () => {
                  void this.dispatchMessage(this.draftText, true);
                },
                onStopAgent: () => {
                  if (this.agent !== null) {
                    RokHarmonyEffects.hapticTap();
                    void this.store.cancelAgentTurn(this.agent.id);
                  }
                },
                onClearReply: () => {
                  this.setReplyEntryAndRefresh(null);
                },
                onAddAttachment: (att: UploadedAttachmentRef) => {
                  this.stagedAttachments = this.stagedAttachments.concat([att]);
                },
                onRemoveAttachment: (idx: number) => {
                  this.stagedAttachments = this.stagedAttachments.filter((_a: UploadedAttachmentRef, i: number): boolean => i !== idx);
                },
                onOpenContext: () => this.onOpenSecondaryStage('context', '')
              })
            }
          }
          .width('100%')
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.Transparent)
        }
        .width('100%')
        .height('100%')

        TranscriptHeaderOverlay({
          agent: this.agent,
          showBackButton: this.showBackButton,
          transportState: this.transportState,
          moodDotColor: this.headerMoodDotColor(),
          handoffText: this.activeHandoffText(),
          asyncTurnError: this.activeAsyncTurnError(),
          backgroundTaskRunning: this.isBackgroundTaskRunning(),
          desktopSubagentRunning: this.isDesktopSubagentRunning(),
          backgroundHeadline: this.liveBackgroundTaskHeadline(),
          agentNoBoxMode: this.isAgentNoBoxMode(),
          onBackToList: () => this.onBackToList(),
          onReconnect: () => this.onReconnect(),
          onOpenSheet: (sheet: ActiveSheetKind) => {
            if (sheet === 'automations' && this.splitCapable) {
              this.onOpenSecondaryStage('automations', '');
            } else {
              this.onOpenSheet(sheet);
            }
          },
          onOpenSecondaryStage: (kind: string, cid: string) => this.onOpenSecondaryStage(kind, cid),
          onStartVoiceCall: (aid: string) => this.onStartVoiceCall(aid)
        })

        Column()
          .width(0)
          .height(0)
          .bindSheet(this.selCtrl.quickSheetOpen, this.buildQuickReplySheet(), {
            height: this.selCtrl.quickSheetMode === 'selectText' ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
            dragBar: true,
            showClose: true,
            title: {
              title: this.selCtrl.quickSheetMode === 'selectText'
                ? RBL($r('app.string.msgdel_select_text'))
                : RBL($r('app.string.msgdel_quick_replies'))
            },
            preferType: this.splitCapable ? SheetType.CENTER : SheetType.BOTTOM,
            backgroundColor: RokColor.bgSecondary,
            onDisappear: () => {
              this.selCtrl.closeQuickSheet();
            }
          })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(RokColor.bgPrimary)
      .bindContentCover(this.imgPreview.open, this.buildRootImagePreviewCover(), {
        modalTransition: ModalTransition.ALPHA,
        onDisappear: () => { this.imgPreview.reset(); }
      })
      .bindSheet(this.docPreviewCtrl.open, this.buildRootDocPreviewSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        preferType: this.splitCapable ? SheetType.CENTER : SheetType.BOTTOM,
        blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
        backgroundColor: Color.Transparent,
        onWillAppear: () => {
          const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
          this.docPreviewCtrl.onSheetWillAppear(ctx, this.store);
        },
        onAppear: () => {
          this.docPreviewCtrl.onSheetAppear();
        },
        onWillDismiss: (dismissAction: DismissSheetAction) => {
          this.docPreviewCtrl.handleWillDismiss(dismissAction);
        },
        onWillDisappear: () => {
          this.docPreviewCtrl.onSheetWillDisappear();
        },
        onDisappear: () => {
          this.docPreviewCtrl.onSheetDisappear();
        }
      })
    }
  }
}
