import { util } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { cleanTextForSpeech, SpeechPlayback, SpeechService } from '../media/SpeechService';
import { HostError, HostHttp } from '../network/HostHttp';
import { BotVoicePreference, VoiceCallOptions, VoiceCallRecord } from '../types/RokTypes';
import { normalizeBotVoicePreference, parseVoiceCallOptions, parseVoiceCallRecord } from './VoiceProtocol';
import { argument, Fields, fields, flag, str } from './Wire';

export { normalizeBotVoicePreference, parseVoiceCallOptions, parseVoiceCallRecord };

interface PreferenceBody {
  agentId: string;
  voice: Fields | null;
}

function voiceBody(pref: BotVoicePreference): Fields {
  const voice = argument('id', pref.voiceId); voice['speed'] = pref.speed;
  return voice;
}

export class VoiceOptionsApi {
  private readonly client: HostHttp;
  private readonly speech: SpeechService;
  private readonly loadPreference: (agentId: string) => Promise<BotVoicePreference>;
  private playback?: SpeechPlayback;

  constructor(client: HostHttp, speech: SpeechService, loadPreference: (agentId: string) => Promise<BotVoicePreference>) {
    this.client = client; this.speech = speech; this.loadPreference = loadPreference;
  }

  async getVoiceOptions(): Promise<VoiceCallOptions> {
    try { return parseVoiceCallOptions(await this.client.json('/local/voice/options', http.RequestMethod.GET)); }
    catch (error) {
      if (error instanceof HostError && error.code !== 404 && error.code !== 503) throw error;
      return parseVoiceCallOptions(fields());
    }
  }

  async applyPreference(agentId: string, pref: BotVoicePreference): Promise<boolean> {
    const body: PreferenceBody = { agentId: agentId,
      voice: !pref.voiceId && Math.abs(pref.speed - 1.0) < 0.001 ? null : voiceBody(pref) };
    try {
      const res = await this.client.json('/local/voice/preference', http.RequestMethod.PUT, body);
      return flag(fields(res)['applied'], true);
    } catch (error) {
      if (error instanceof HostError && (error.code === 404 || error.code === 501)) return true;
      throw error as Error;
    }
  }

  async getVoiceCallRecord(agentId: string, callId: string): Promise<VoiceCallRecord | null> {
    const cleanAgent = agentId.trim();
    const cleanCall = callId.trim();
    if (!cleanAgent || !cleanCall) return null;
    const query = argument('id', cleanAgent); query['agentId'] = cleanAgent; query['callId'] = cleanCall;
    try {
      const res = await this.client.rpc('getVoiceCall', query);
      if (res === null || res === undefined) return null;
      const data = fields(res);
      return parseVoiceCallRecord(data['record'] ?? data['voiceCall'] ?? res);
    } catch { return null; }
  }

  isVoicePreviewOrReplayActive(): boolean { return this.playback !== undefined; }

  stopVoicePreviewOrReplay(): void {
    const playback = this.playback; this.playback = undefined; playback?.stop();
  }

  async play(agentId: string, speaker: string, text: string, cacheDir: string, preference?: BotVoicePreference): Promise<boolean> {
    this.stopVoicePreviewOrReplay();
    const cleaned = cleanTextForSpeech(text);
    if (!cleaned) return false;
    const playback = new SpeechPlayback(); this.playback = playback;
    try {
      const pref = normalizeBotVoicePreference(preference ?? await this.loadPreference(agentId));
      if (playback.cancelled) return false;
      const body = argument('agentId', agentId); body['speaker'] = speaker === 'user' ? 'user' : 'assistant';
      body['text'] = cleaned; body['voice'] = voiceBody(pref);
      let res: Object;
      try { res = await this.client.json('/local/voice/replay', http.RequestMethod.POST, body, 60000); }
      catch (error) {
        if (playback.cancelled || !(error instanceof HostError) || ![404, 501, 503].includes(error.code)) return false;
        return await this.playLegacySpeech(cleaned, pref, cacheDir, playback);
      }
      const base64 = str(fields(res)['audioBase64']);
      if (playback.cancelled || !base64 || !cacheDir) return false;
      const bytes = new util.Base64Helper().decodeSync(base64);
      if (!bytes.byteLength) return false;
      const audioBytes = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
      await this.speech.playCallAudio(audioBytes, cacheDir, playback, true);
      return !playback.cancelled;
    } catch { return false; }
    finally { if (this.playback === playback) this.playback = undefined; }
  }

  private async playLegacySpeech(text: string, pref: BotVoicePreference, cacheDir: string, playback: SpeechPlayback): Promise<boolean> {
    const body = argument('text', text); body['voice'] = pref.voiceId; body['speed'] = pref.speed;
    try {
      const res = await this.client.raw('/local/audio/speech', http.RequestMethod.POST, body, 60000, '', true);
      if (playback.cancelled) return false;
      if (cacheDir && res.result instanceof ArrayBuffer && res.result.byteLength) {
        await this.speech.playCallAudio(res.result, cacheDir, playback, true);
        return !playback.cancelled;
      }
    } catch (error) {
      if (error instanceof HostError && (error.code === 401 || error.code === 403)) return false;
    }
    if (playback.cancelled) return false;
    const spoken = await this.speech.speakViaOnDeviceNpu(text, playback);
    return spoken && !playback.cancelled;
  }
}
