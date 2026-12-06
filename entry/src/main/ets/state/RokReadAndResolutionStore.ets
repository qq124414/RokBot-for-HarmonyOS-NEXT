import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  isSettledApprovalStatus,
  normalizeApprovalStatus,
  TranscriptEntry
} from '@rokbot/core';

export const READ_STATE_PREF = 'rokbot_read_state_v1';
export const LOCAL_ANSWERS_PREF = 'rokbot_local_answers_v1';
const STATE_LOG_DOMAIN = 0x0D02;

export class RokReadAndResolutionStore {
  readonly readAtMsByAgent: Map<string, number> = new Map<string, number>();
  readonly readSigByAgent: Map<string, string> = new Map<string, string>();
  readonly localUnreadByAgent: Map<string, number> = new Map<string, number>();
  readonly countedUnreadEntryIds: Set<string> = new Set<string>();
  readonly localApprovalAnswers: Map<string, string> = new Map<string, string>();
  readonly localCardAnswers: Map<string, string> = new Map<string, string>();
  readonly endedBoxRequests: Map<string, string> = new Map<string, string>();

  resetAll(): void {
    this.readAtMsByAgent.clear();
    this.readSigByAgent.clear();
    this.localUnreadByAgent.clear();
    this.countedUnreadEntryIds.clear();
    this.localApprovalAnswers.clear();
    this.localCardAnswers.clear();
    this.endedBoxRequests.clear();
  }

  computeAgentUnreadSig(entries: Array<TranscriptEntry> | undefined, previewText: string): string {
    let latestEntryId = '';
    if (entries !== undefined && entries.length > 0) {
      for (let i = entries.length - 1; i >= 0; i--) {
        const item = entries[i];
        if (!item.isInternalActivity && item.role !== 'tool' && item.id.length > 0 && !item.id.startsWith('local_')) {
          latestEntryId = item.id;
          break;
        }
      }
    }
    const cleanPreview = previewText.trim().replace(/\s+/g, ' ').substring(0, 96);
    if (latestEntryId.length === 0 && cleanPreview.length === 0) {
      return '';
    }
    return latestEntryId + '|' + cleanPreview;
  }

  async loadPersistedReadState(appContext: common.Context | null): Promise<void> {
    if (appContext === null) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(appContext, READ_STATE_PREF);
      const raw = String(await pref.get('readAtJson', '{}'));
      const parsed = JSON.parse(raw) as Record<string, number>;
      const keys = Object.keys(parsed);
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        const v = Number(parsed[k]);
        if (Number.isFinite(v) && v > 0) {
          this.readAtMsByAgent.set(k, v);
        }
      }
      const rawSigs = String(await pref.get('readSigJson', '{}'));
      const parsedSigs = JSON.parse(rawSigs) as Record<string, string>;
      const sigKeys = Object.keys(parsedSigs);
      for (let i = 0; i < sigKeys.length; i++) {
        const sk = sigKeys[i];
        const sv = String(parsedSigs[sk] ?? '');
        if (sk.length > 0 && sv.length > 0) {
          this.readSigByAgent.set(sk, sv);
        }
      }
    } catch (err) {
      hilog.warn(STATE_LOG_DOMAIN, 'RokReadState', 'loadPersistedReadState failed: %{public}s', (err as Error).message);
    }
  }

  async persistReadState(appContext: common.Context | null): Promise<void> {
    if (appContext === null) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(appContext, READ_STATE_PREF);
      const obj: Record<string, number> = {};
      this.readAtMsByAgent.forEach((ts: number, aid: string) => {
        if (aid.length > 0 && ts > 0) {
          obj[aid] = ts;
        }
      });
      const sigObj: Record<string, string> = {};
      this.readSigByAgent.forEach((sig: string, aid: string) => {
        if (aid.length > 0 && sig.length > 0) {
          sigObj[aid] = sig;
        }
      });
      await pref.put('readAtJson', JSON.stringify(obj));
      await pref.put('readSigJson', JSON.stringify(sigObj));
      await pref.flush();
    } catch (err) {
      hilog.warn(STATE_LOG_DOMAIN, 'RokReadState', 'persistReadState failed: %{public}s', (err as Error).message);
    }
  }

  async loadPersistedLocalAnswers(appContext: common.Context | null): Promise<void> {
    if (appContext === null) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(appContext, LOCAL_ANSWERS_PREF);
      const rawApprovals = String(await pref.get('approvalsJson', '{}'));
      const parsedApprovals = JSON.parse(rawApprovals) as Record<string, string>;
      const aKeys = Object.keys(parsedApprovals);
      for (let i = 0; i < aKeys.length; i++) {
        const k = aKeys[i];
        const v = normalizeApprovalStatus(String(parsedApprovals[k] ?? ''));
        if (k.length > 0 && isSettledApprovalStatus(v)) {
          this.localApprovalAnswers.set(k, v);
        }
      }
      const rawCards = String(await pref.get('cardsJson', '{}'));
      const parsedCards = JSON.parse(rawCards) as Record<string, string>;
      const cKeys = Object.keys(parsedCards);
      for (let i = 0; i < cKeys.length; i++) {
        const k = cKeys[i];
        const v = String(parsedCards[k] ?? '');
        if (k.length > 0 && v.length > 0) {
          this.localCardAnswers.set(k, v);
        }
      }
    } catch (err) {
      hilog.warn(STATE_LOG_DOMAIN, 'RokReadState', 'loadPersistedLocalAnswers failed: %{public}s', (err as Error).message);
    }
  }

  async persistLocalAnswers(appContext: common.Context | null): Promise<void> {
    if (appContext === null) {
      return;
    }
    try {
      while (this.localApprovalAnswers.size > 400) {
        const first = Array.from(this.localApprovalAnswers.keys())[0];
        this.localApprovalAnswers.delete(first);
      }
      while (this.localCardAnswers.size > 400) {
        const first = Array.from(this.localCardAnswers.keys())[0];
        this.localCardAnswers.delete(first);
      }
      const pref = await preferences.getPreferences(appContext, LOCAL_ANSWERS_PREF);
      const aObj: Record<string, string> = {};
      this.localApprovalAnswers.forEach((val: string, key: string) => {
        aObj[key] = val;
      });
      const cObj: Record<string, string> = {};
      this.localCardAnswers.forEach((val: string, key: string) => {
        cObj[key] = val;
      });
      await pref.put('approvalsJson', JSON.stringify(aObj));
      await pref.put('cardsJson', JSON.stringify(cObj));
      await pref.flush();
    } catch (err) {
      hilog.warn(STATE_LOG_DOMAIN, 'RokReadState', 'persistLocalAnswers failed: %{public}s', (err as Error).message);
    }
  }

  lookupLocalApprovalStatus(agentId: string, entryId: string, approvalId: string): string {
    if (approvalId.length > 0) {
      const byReq = this.localApprovalAnswers.get(agentId + '::req::' + approvalId) ?? '';
      if (isSettledApprovalStatus(byReq)) {
        return byReq;
      }
    }
    if (entryId.length > 0) {
      const byEntry = this.localApprovalAnswers.get(agentId + '::entry::' + entryId) ?? '';
      if (isSettledApprovalStatus(byEntry)) {
        return byEntry;
      }
    }
    return '';
  }

  applyLocalResolutionsToEntry(agentId: string, entry: TranscriptEntry, prev?: TranscriptEntry): void {
    const now = Date.now();
    for (let i = 0; i < entry.toolCalls.length; i++) {
      const tc = entry.toolCalls[i];
      if (tc.status === 'awaiting_approval') {
        const saved = this.lookupLocalApprovalStatus(agentId, entry.id, tc.approvalId);
        if (saved.length > 0) {
          tc.status = saved;
          continue;
        }
        if (prev !== undefined) {
          for (let p = 0; p < prev.toolCalls.length; p++) {
            const pt = prev.toolCalls[p];
            if (((tc.approvalId.length > 0 && pt.approvalId === tc.approvalId) || pt.id === tc.id) &&
              isSettledApprovalStatus(pt.status)) {
              tc.status = normalizeApprovalStatus(pt.status);
              break;
            }
          }
        }
        if (tc.status === 'awaiting_approval' && tc.expiresAtMs !== undefined && tc.expiresAtMs > 0 && now >= tc.expiresAtMs) {
          tc.status = 'expired';
        }
      } else if (isSettledApprovalStatus(tc.status)) {
        const norm = normalizeApprovalStatus(tc.status);
        tc.status = norm;
        if (tc.approvalId.length > 0) {
          this.localApprovalAnswers.set(agentId + '::req::' + tc.approvalId, norm);
        }
        if (entry.id.length > 0) {
          this.localApprovalAnswers.set(agentId + '::entry::' + entry.id, norm);
        }
      }
    }

    if (entry.id.length > 0) {
      const baseKey = agentId + '::' + entry.id + '::';
      const savedSecret = this.localCardAnswers.get(baseKey + 'secret') ?? '';
      if (savedSecret.length > 0 || (prev !== undefined && prev.secretProvided === true)) {
        entry.secretProvided = true;
      }
      const savedCred = this.localCardAnswers.get(baseKey + 'credential') ?? '';
      if (savedCred.length > 0 || (prev !== undefined && prev.credentialResolved === true)) {
        entry.credentialResolved = true;
      }
      const savedForm = this.localCardAnswers.get(baseKey + 'form') ?? '';
      if (!(entry.formResolution && entry.formResolution.length > 0)) {
        if (savedForm.length > 0) {
          entry.formResolution = savedForm;
        } else if (prev !== undefined && prev.formResolution && prev.formResolution.length > 0) {
          entry.formResolution = prev.formResolution;
        }
      }
      if (!(entry.boxResolution && entry.boxResolution.length > 0) && entry.boxRequestId !== undefined) {
        const ended = this.endedBoxRequests.get(agentId + '::' + entry.boxRequestId) ?? '';
        if (ended.length > 0) {
          entry.boxResolution = ended;
        }
      }
      const savedWidget = this.localCardAnswers.get(baseKey + 'widget') ?? '';
      if (!(entry.widgetRespondedValue && entry.widgetRespondedValue.length > 0) && !entry.widgetDismissed) {
        if (savedWidget.length > 0) {
          entry.widgetRespondedValue = savedWidget;
        } else if (prev !== undefined && prev.widgetRespondedValue && prev.widgetRespondedValue.length > 0) {
          entry.widgetRespondedValue = prev.widgetRespondedValue;
        }
      }
    }
  }

  noteHostBoxResolution(agentId: string, entry: TranscriptEntry): void {
    const request = entry.boxRequestId ?? '';
    const resolution = entry.boxResolution ?? '';
    if (request.length > 0 && resolution.length > 0) {
      this.endedBoxRequests.set(agentId + '::' + request, resolution);
    }
  }
}
