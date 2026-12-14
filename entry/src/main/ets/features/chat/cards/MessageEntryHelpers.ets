import {
  humanizeTaskActivity,
  isBookkeepingActivity,
  RokAgentSummary,
  TranscriptEntry,
  TranscriptToolCall
} from '@rokbot/core';
import { RBL } from '../../../theme/RokLocalize';
import { isApprovalToolCall } from './MessageToolAndTrailCards';

export function filterApprovalToolCalls(entry: TranscriptEntry): Array<TranscriptToolCall> {
  const out: Array<TranscriptToolCall> = [];
  for (let i = 0; i < entry.toolCalls.length; i++) {
    if (isApprovalToolCall(entry.toolCalls[i])) {
      out.push(entry.toolCalls[i]);
    }
  }
  return out;
}

export function filterThinkingToolCalls(entry: TranscriptEntry): Array<TranscriptToolCall> {
  const out: Array<TranscriptToolCall> = [];
  for (let i = 0; i < entry.toolCalls.length; i++) {
    const tc = entry.toolCalls[i];
    if (isApprovalToolCall(tc)) {
      continue;
    }
    const probe = tc.summary.trim().length > 0 ? tc.summary : tc.name;
    if (isBookkeepingActivity(probe)) {
      continue;
    }
    out.push(tc);
  }
  return out;
}

export function formatThinkingToolLabel(tc: TranscriptToolCall, isZh: boolean): string {
  const raw = tc.summary.trim().length > 0 ? tc.summary.trim() : tc.name.trim();
  if (raw.length === 0) {
    return '';
  }
  return humanizeTaskActivity(raw, isZh) || raw;
}

export function computeThinkingHeaderText(entry: TranscriptEntry, isZh: boolean): string {
  const tools = filterThinkingToolCalls(entry);
  if (entry.streaming && entry.text.length === 0) {
    if (tools.length > 0) {
      const latest = formatThinkingToolLabel(tools[tools.length - 1], isZh);
      if (latest.length > 0) {
        return latest;
      }
    }
    return RBL($r('app.string.thinking'));
  }
  const base = RBL($r('app.string.reasoning'));
  return tools.length > 0 ? (base + ' · ' + String(tools.length)) : base;
}

export function resolveEntrySenderAgent(entry: TranscriptEntry, agents: Array<RokAgentSummary>): RokAgentSummary | null {
  if (entry.senderAgentId.length > 0) {
    for (let i = 0; i < agents.length; i++) {
      if (agents[i].id === entry.senderAgentId) {
        return agents[i];
      }
    }
  }
  const label = entry.senderName.trim();
  if (label.length > 0) {
    let matched: RokAgentSummary | null = null;
    for (let i = 0; i < agents.length; i++) {
      const ag = agents[i];
      if (!ag.isGroup && ag.name.trim() === label) {
        if (matched !== null) {
          return null;
        }
        matched = ag;
      }
    }
    return matched;
  }
  return null;
}

export function resolveEntrySenderLabel(entry: TranscriptEntry, findAgentName: (id: string) => string): string {
  if (entry.senderAgentId.length > 0) {
    const liveName = findAgentName(entry.senderAgentId);
    if (liveName.length > 0) {
      return liveName;
    }
  }
  return entry.senderName;
}
