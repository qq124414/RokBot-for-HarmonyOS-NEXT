import { UIContext } from '@kit.ArkUI';
import { TranscriptAttachment, TranscriptEntry } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';

@ObservedV2
export class TranscriptImagePreviewState {
  @Trace open: boolean = false;
  @Trace sessionSeq: number = 0;
  @Trace agentId: string = '';
  @Trace src: string = '';
  @Trace title: string = '';
  @Trace attachment: TranscriptAttachment | null = null;
  @Trace galleryItems: Array<TranscriptAttachment> = [];
  @Trace gallerySources: Array<string> = [];
  @Trace activeIndex: number = 0;

  show(
    agentId: string,
    att: TranscriptAttachment,
    resolvedSrc: string,
    galleryItems: Array<TranscriptAttachment> = [],
    gallerySources: Array<string> = [],
    activeIndex: number = 0
  ): void {
    if (resolvedSrc.length === 0) return;
    this.agentId = agentId;
    this.attachment = att;
    this.galleryItems = galleryItems.length > 0 ? galleryItems : [att];
    this.gallerySources = gallerySources.length > 0 ? gallerySources : [resolvedSrc];
    this.activeIndex = activeIndex;
    this.src = resolvedSrc;
    this.title = att.name;
    this.sessionSeq += 1;
    this.open = true;
  }

  reset(): void {
    this.open = false;
    this.galleryItems = [];
    this.gallerySources = [];
    this.activeIndex = 0;
  }
}

@ObservedV2
export class TranscriptSelectionController {
  @Trace selectMode: boolean = false;
  @Trace selectedIds: Array<string> = [];
  @Trace deleting: boolean = false;
  @Trace quickSheetOpen: boolean = false;
  @Trace quickSheetMode: string = 'replies';
  @Trace quickSheetTarget: TranscriptEntry | null = null;

  openQuickSheet(entry: TranscriptEntry, mode: string): void {
    this.quickSheetTarget = entry;
    this.quickSheetMode = mode;
    this.quickSheetOpen = true;
  }

  closeQuickSheet(): void {
    this.quickSheetOpen = false;
    this.quickSheetTarget = null;
  }

  isDeletable(entry: TranscriptEntry): boolean {
    return entry.id.length > 0 && !entry.isInternalActivity && !entry.streaming &&
      (entry.role === 'user' || entry.role === 'assistant');
  }

  deletableIds(entries: Array<TranscriptEntry>): Array<string> {
    const out: Array<string> = [];
    for (let i = 0; i < entries.length; i++) {
      if (this.isDeletable(entries[i])) out.push(entries[i].id);
    }
    return out;
  }

  isSelected(entryId: string): boolean {
    return this.selectedIds.includes(entryId);
  }

  toggle(entryId: string): void {
    if (this.isSelected(entryId)) {
      this.selectedIds = this.selectedIds.filter((id: string): boolean => id !== entryId);
    } else {
      this.selectedIds = this.selectedIds.concat([entryId]);
    }
  }

  enterWith(entry: TranscriptEntry): void {
    RokHarmonyEffects.hapticTap();
    this.selectMode = true;
    this.selectedIds = this.isDeletable(entry) ? [entry.id] : [];
  }

  exit(): void {
    this.selectMode = false;
    this.selectedIds = [];
  }

  toggleAll(entries: Array<TranscriptEntry>): void {
    const all = this.deletableIds(entries);
    if (all.length > 0 && this.selectedIds.length >= all.length) {
      this.selectedIds = [];
    } else {
      this.selectedIds = all;
    }
  }

  promptDelete(uiContext: UIContext, store: RokAppStore, agentId: string, ids: Array<string>): void {
    if (this.deleting || agentId.length === 0 || ids.length === 0) {
      return;
    }
    const cleanIds = ids.slice();
    const isSingle = cleanIds.length === 1;
    uiContext.showAlertDialog({
      title: RBL($r('app.string.msgdel_confirm_title')),
      message: isSingle
        ? RBL($r('app.string.msgdel_confirm_single_msg'))
        : RBL($r('app.string.msgdel_confirm_multi_fmt'), String(cleanIds.length)),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: RBL($r('app.string.cancel')),
        fontColor: RokColor.textSecondary,
        action: () => {}
      },
      secondaryButton: {
        value: RBL($r('app.string.delete')),
        fontColor: RokColor.danger,
        action: () => {
          void this.executeDelete(uiContext, store, agentId, cleanIds);
        }
      }
    });
  }

  private async executeDelete(
    uiContext: UIContext,
    store: RokAppStore,
    agentId: string,
    ids: Array<string>
  ): Promise<void> {
    if (this.deleting || agentId.length === 0 || ids.length === 0) {
      return;
    }
    this.deleting = true;
    try {
      const res = await store.requireCore().deleteTranscriptMessages(agentId, ids);
      const removed = res.deletedIds.length > 0 ? res.deletedIds : ids;
      store.removeTranscriptEntriesLocally(agentId, removed);
      this.exit();
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(
        uiContext,
        RBL($r('app.string.msgdel_deleted_toast_fmt'), String(removed.length))
      );
      void store.refreshAgents();
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        uiContext,
        (err as Error).message || RBL($r('app.string.msgdel_failed_toast')),
        true
      );
    } finally {
      this.deleting = false;
    }
  }
}

export async function runTranscriptApprovalAction(
  store: RokAppStore,
  agentId: string,
  entryId: string,
  approvalId: string,
  approved: boolean,
  resolution: string
): Promise<string> {
  if (agentId.length === 0) return 'failed';
  const effectiveResolution = (resolution === 'approved' || resolution === 'always' || resolution === 'denied')
    ? resolution
    : (approved ? 'approved' : 'denied');
  try {
    const accepted = await store.requireCore().respondApproval(agentId, approvalId, approved, effectiveResolution);
    if (!accepted) return 'failed';
    store.recordLocalApprovalResolution(agentId, entryId, approvalId, effectiveResolution);
    await store.refreshTranscript(agentId);
    void store.refreshAgents();
    return 'ok';
  } catch (err) {
    const msg = (err as Error).message || '';
    if (/no longer available|stale|expired|not found/i.test(msg)) {
      store.recordLocalApprovalResolution(agentId, entryId, approvalId, 'expired');
      await store.refreshTranscript(agentId);
      void store.refreshAgents();
      return 'stale';
    }
    return 'failed';
  }
}

export async function runTranscriptRerunAutomation(
  uiContext: UIContext,
  store: RokAppStore,
  agentId: string,
  automationId: string
): Promise<void> {
  if (agentId.length === 0) return;
  RokHarmonyEffects.hapticTap();
  try {
    const ok = await store.requireCore().rerunAutomation(agentId, automationId);
    if (ok) {
      RokHarmonyEffects.hapticSuccess();
      RokHarmonyEffects.showSnackBar(uiContext, RBL($r('app.string.routine_triggered')), false);
    } else {
      RokHarmonyEffects.hapticWarning();
      RokHarmonyEffects.showSnackBar(uiContext, RBL($r('app.string.routine_is_no_longer_available')), true);
    }
  } catch (err) {
    RokHarmonyEffects.hapticWarning();
    RokHarmonyEffects.showSnackBar(
      uiContext,
      (err as Error).message || RBL($r('app.string.failed_to_run_routine')),
      true
    );
  }
}
