import { RokAgentSummary, TranscriptEntry, TranscriptReactionItem, TranscriptToolCall, VoiceCallTurnItem } from './RokTypes';

// ArkTS has no object spread: these are the only field-by-field copies, so a new field is added in one place.

export function cloneAgent(src: RokAgentSummary): RokAgentSummary {
  const copy: RokAgentSummary = {
    id: src.id,
    name: src.name,
    title: src.title,
    description: src.description,
    role: src.role,
    avatarShape: src.avatarShape,
    avatarColor: src.avatarColor,
    avatarUrl: src.avatarUrl,
    avatarDataUrl: src.avatarDataUrl,
    isGroup: src.isGroup,
    memberIds: src.memberIds.slice(),
    activeGroupMemberId: src.activeGroupMemberId,
    pinned: src.pinned,
    muted: src.muted,
    unreadCount: src.unreadCount,
    running: src.running,
    backgroundRunning: src.backgroundRunning,
    backgroundTaskLabel: src.backgroundTaskLabel,
    backgroundSubagentType: src.backgroundSubagentType,
    awaitingApproval: src.awaitingApproval,
    pendingActionKind: src.pendingActionKind,
    handoffReason: src.handoffReason,
    hasCustomAvatar: src.hasCustomAvatar,
    lastMessagePreview: src.lastMessagePreview,
    createdAtMs: src.createdAtMs,
    updatedAtMs: src.updatedAtMs
  };
  return copy;
}

export function cloneEntry(src: TranscriptEntry): TranscriptEntry {
  const copy: TranscriptEntry = {
    id: src.id,
    seq: src.seq,
    agentId: src.agentId,
    senderName: src.senderName,
    senderAgentId: src.senderAgentId,
    role: src.role,
    text: src.text,
    reasoningText: src.reasoningText,
    streaming: src.streaming,
    status: src.status,
    replyToId: src.replyToId,
    replyPreview: src.replyPreview,
    timestampMs: src.timestampMs,
    attachments: src.attachments,
    toolCalls: src.toolCalls,
    canvases: src.canvases,
    automations: src.automations,
    clientNonce: src.clientNonce,
    renderKey: src.renderKey,
    widgetPrompt: src.widgetPrompt,
    widgetOptions: src.widgetOptions,
    widgetMultiSelect: src.widgetMultiSelect,
    widgetRespondedValue: src.widgetRespondedValue,
    widgetDismissed: src.widgetDismissed,
    cardKind: src.cardKind,
    reactions: src.reactions?.map((item: TranscriptReactionItem): TranscriptReactionItem => ({ emoji: item.emoji, by: item.by })),
    voiceCallId: src.voiceCallId,
    voiceCallDurationMs: src.voiceCallDurationMs,
    voiceCallEnding: src.voiceCallEnding,
    voiceCallTurns: src.voiceCallTurns?.map((turn: VoiceCallTurnItem): VoiceCallTurnItem => {
      const copy: VoiceCallTurnItem = { id: turn.id, speaker: turn.speaker, text: turn.text, atMs: turn.atMs };
      return copy;
    }),
    cardTitle: src.cardTitle,
    cardMeta: src.cardMeta,
    isInternalActivity: src.isInternalActivity,
    secretLabel: src.secretLabel,
    secretName: src.secretName,
    secretDescription: src.secretDescription,
    secretProvided: src.secretProvided,
    credentialExpiresAtMs: src.credentialExpiresAtMs,
    credentialResolved: src.credentialResolved,
    formRequestId: src.formRequestId,
    formFields: src.formFields,
    formResolution: src.formResolution,
    boxRequestId: src.boxRequestId,
    boxInstruction: src.boxInstruction,
    boxReason: src.boxReason,
    boxResolution: src.boxResolution
  };
  return copy;
}

export { cloneEntry as cloneTranscriptEntry };

export function cloneToolCall(src: TranscriptToolCall): TranscriptToolCall {
  const copy: TranscriptToolCall = {
    id: src.id,
    name: src.name,
    status: src.status,
    summary: src.summary,
    inputJson: src.inputJson,
    outputText: src.outputText,
    approvalId: src.approvalId,
    riskReason: src.riskReason,
    surface: src.surface,
    command: src.command,
    fullRequest: src.fullRequest,
    cardTarget: src.cardTarget,
    cardDescription: src.cardDescription,
    actionDescription: src.actionDescription,
    cautionNote: src.cautionNote,
    proposedRule: src.proposedRule,
    expiresAtMs: src.expiresAtMs,
    approvalKind: src.approvalKind
  };
  return copy;
}
