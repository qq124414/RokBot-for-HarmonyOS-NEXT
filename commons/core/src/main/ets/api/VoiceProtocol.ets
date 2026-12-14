import { BotVoicePreference, VoiceCallOptions, VoiceCallRecord, VoiceCallTurnItem, VoiceOptionCandidate } from '../types/RokTypes';
import { Fields, fields, flag, isFields, list, num, str, strings, timestamp } from './Wire';

function clampSpeed(speed: number, min: number = 0.5, max: number = 2.0): number {
  return Math.max(min, Math.min(max, speed));
}

export function parseVoiceCallOptions(raw: Object): VoiceCallOptions {
  const data = fields(raw); const speed = fields(data['speed']);
  const min = clampSpeed(num(speed['min'], 0.5));
  const max = clampSpeed(num(speed['max'], 2.0), min);
  const options: VoiceCallOptions = { enabled: flag(data['enabled']), automatic: flag(data['automatic'], true),
    speedMin: min, speedMax: max, speedDefault: clampSpeed(num(speed['default'], 1.0), min, max), voices: [] };
  for (const rawVoice of list(data['voices'])) {
    const voice = fields(rawVoice); const id = str(voice['id']).trim();
    if (!id) continue;
    const candidate: VoiceOptionCandidate = { id: id, name: str(voice['name']).trim() || id, languages: strings(voice['languages']) };
    options.voices.push(candidate);
  }
  return options;
}

export function normalizeBotVoicePreference(pref: BotVoicePreference): BotVoicePreference {
  const speed = Number.isFinite(pref.speed) && pref.speed > 0 ? clampSpeed(pref.speed) : 1.0;
  const result: BotVoicePreference = { voiceId: pref.voiceId.trim(), speed: Math.round(speed * 100) / 100 };
  return result;
}

function normalizeTurnSpeaker(rawSpeaker: string): string {
  const s = rawSpeaker.trim().toLowerCase();
  if (s === 'user' || s === 'caller' || s === 'human' || s === 'them') {
    return 'user';
  }
  return 'assistant';
}

function normalizeTextKey(text: string): string {
  return text.trim().replace(/\s+/g, ' ');
}

function firstNonEmptyList(candidates: Array<Object | undefined>): Array<Object> {
  for (let i = 0; i < candidates.length; i++) {
    const arr = list(candidates[i]);
    if (arr.length > 0) {
      return arr;
    }
  }
  return [];
}

function resolveDurationMs(call: Fields, data: Fields, start: number, end: number): number {
  const rawMs = call['durationMs'] ?? data['durationMs'];
  if (rawMs !== undefined) {
    return Math.max(0, num(rawMs, end > start && start > 0 ? end - start : 0));
  }
  const rawSec = call['durationSec'] ?? data['durationSec'] ?? call['durationSeconds'] ?? data['durationSeconds'];
  if (rawSec !== undefined) {
    const sec = num(rawSec, -1);
    if (sec >= 0) {
      return Math.max(0, Math.round(sec * 1000));
    }
  }
  return end > start && start > 0 ? end - start : 0;
}

function mergeNudgesIntoTurns(turns: Array<VoiceCallTurnItem>, rawNudges: Array<Object>): void {
  if (rawNudges.length === 0) {
    return;
  }
  if (turns.length === 0) {
    for (let i = 0; i < rawNudges.length; i++) {
      const nudge = fields(rawNudges[i]);
      const baseId = str(nudge['id'], 'nudge_' + String(i));
      const atMs = timestamp(nudge['atMs'] ?? nudge['timestampMs']);
      const answeredAtMs = timestamp(nudge['answeredAtMs']) || atMs;
      const requestText = str(nudge['request'] ?? nudge['userText'] ?? nudge['prompt']).trim();
      const answerText = str(nudge['answer'] ?? nudge['reply'] ?? nudge['response']).trim();
      if (requestText.length > 0) {
        const userTurn: VoiceCallTurnItem = { id: baseId, speaker: 'user', text: requestText, atMs: atMs };
        turns.push(userTurn);
      }
      if (answerText.length > 0) {
        const botTurn: VoiceCallTurnItem = { id: baseId + '-assistant', speaker: 'assistant', text: answerText, atMs: answeredAtMs };
        turns.push(botTurn);
      }
    }
    return;
  }
  for (let i = 0; i < rawNudges.length; i++) {
    const nudge = fields(rawNudges[i]);
    const baseId = str(nudge['id'], 'nudge_' + String(i));
    const answerText = str(nudge['answer'] ?? nudge['reply'] ?? nudge['response']).trim();
    if (answerText.length === 0) {
      continue;
    }
    const assistantId = baseId + '-assistant';
    const answerKey = normalizeTextKey(answerText);
    let alreadyPresent = false;
    for (let t = 0; t < turns.length; t++) {
      const existing = turns[t];
      if (existing.speaker !== 'assistant') {
        continue;
      }
      if (existing.id === assistantId || normalizeTextKey(existing.text) === answerKey) {
        alreadyPresent = true;
        break;
      }
    }
    if (alreadyPresent) {
      continue;
    }
    const requestText = str(nudge['request'] ?? nudge['userText'] ?? nudge['prompt']).trim();
    const requestKey = normalizeTextKey(requestText);
    const atMs = timestamp(nudge['answeredAtMs'] ?? nudge['atMs'] ?? nudge['timestampMs']);
    const synthesized: VoiceCallTurnItem = { id: assistantId, speaker: 'assistant', text: answerText, atMs: atMs };
    let insertAt = -1;
    for (let t = 0; t < turns.length; t++) {
      if (turns[t].speaker === 'user' && (turns[t].id === baseId || (requestKey.length > 0 && normalizeTextKey(turns[t].text) === requestKey))) {
        const nextIsAssistant = t + 1 < turns.length && turns[t + 1].speaker === 'assistant';
        if (!nextIsAssistant) {
          insertAt = t + 1;
        }
        break;
      }
    }
    if (insertAt >= 0) {
      turns.splice(insertAt, 0, synthesized);
    } else if (requestKey.length === 0) {
      turns.push(synthesized);
    }
  }
}

export function readVoiceCallDescription(raw: Object): string {
  const data = fields(raw);
  const call = fields(data['call']);
  return str(call['description'] ?? data['description'] ?? call['summary'] ?? data['summary']).trim();
}

export function readVoiceCallTurnCount(raw: Object): number {
  const data = fields(raw);
  const call = fields(data['call']);
  const explicit = Math.max(0, Math.floor(num(call['turnCount'] ?? data['turnCount'], 0)));
  if (explicit > 0) {
    return explicit;
  }
  const nudges = Math.max(0, Math.floor(num(call['nudgeCount'] ?? data['nudgeCount'], 0)));
  const answered = Math.max(0, Math.floor(num(call['answeredNudgeCount'] ?? data['answeredNudgeCount'], 0)));
  if (nudges > 0) {
    return nudges + answered;
  }
  return 0;
}

export function readVoiceCallRecord(raw: Object, fallbackCallId?: Object): VoiceCallRecord {
  const data = fields(raw);
  const hasCall = isFields(data['call']);
  const call = fields(data['call']);
  const conversation = fields(data['conversation'] ?? call['conversation']);
  const rawStart = timestamp(call['startedAtMs'] ?? call['startedAt'] ?? data['startedAtMs'] ?? data['startedAt']);
  const end = timestamp(call['endedAtMs'] ?? call['endedAt'] ?? data['endedAtMs'] ?? data['endedAt']);
  const durationMs = resolveDurationMs(call, data, rawStart, end);
  const start = rawStart > 0 ? rawStart : (end > 0 && durationMs > 0 && end >= durationMs ? end - durationMs : 0);
  const callId = str(call['callId'] ?? data['callId'] ?? call['id'] ?? fallbackCallId ?? (hasCall ? undefined : data['id']));
  const record: VoiceCallRecord = {
    callId: callId,
    agentId: str(call['agentId'] ?? data['agentId']),
    model: str(call['model'] ?? data['model']),
    startedAtMs: start,
    endedAtMs: end,
    durationMs: durationMs,
    ending: str(call['ending'] ?? data['ending'], 'hung-up'),
    turns: []
  };
  const turns = firstNonEmptyList([
    data['turns'],
    conversation['turns'],
    call['turns'],
    data['messages'],
    conversation['messages'],
    data['entries']
  ]);
  for (let index = 0; index < turns.length; index++) {
    const dataTurn = fields(turns[index]);
    const text = str(dataTurn['text'] ?? dataTurn['transcript'] ?? dataTurn['content'] ?? dataTurn['message']).trim();
    if (!text) continue;
    const turn: VoiceCallTurnItem = {
      id: str(dataTurn['id'], String(index)),
      speaker: normalizeTurnSpeaker(str(dataTurn['speaker'] ?? dataTurn['role'] ?? dataTurn['writer'] ?? dataTurn['from'])),
      text: text,
      atMs: timestamp(dataTurn['atMs'] ?? dataTurn['timestampMs'] ?? dataTurn['createdAtMs'] ?? dataTurn['timestamp'])
    };
    record.turns.push(turn);
  }
  const nudges = firstNonEmptyList([
    data['nudges'],
    conversation['nudges'],
    call['nudges']
  ]);
  mergeNudgesIntoTurns(record.turns, nudges);
  return record;
}

export function parseVoiceCallRecord(raw: Object): VoiceCallRecord | null {
  const record = readVoiceCallRecord(raw);
  return record.callId || record.turns.length ? record : null;
}
