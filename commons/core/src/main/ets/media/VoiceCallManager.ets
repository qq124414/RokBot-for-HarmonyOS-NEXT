import { CoreLogger } from '../store/CoreLogger';
import { abilityAccessCtrl, common, Want, wantAgent } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { voipCall } from '@kit.CallServiceKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { i18n } from '@kit.LocalizationKit';
import { http, webSocket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { VoiceSessionCallbacks } from '../types/RokBackendContracts';
import { HostError, HostHttp } from '../network/HostHttp';
import { transcriptPage } from '../api/ConversationProtocol';
import { argument, fields, messageOf, num, str } from '../api/Wire';
import { BotVoicePreference, TranscriptEntry } from '../types/RokTypes';
import { normalizeBotVoicePreference } from '../api/VoiceProtocol';
import { cleanTextForSpeech, SpeechPlayback, SpeechService } from './SpeechService';

const PREBUFFER_BYTES: number = 46080;

function pcmPeak(buffer: ArrayBuffer): number {
  const samples = new Int16Array(buffer, 0, Math.floor(buffer.byteLength / 2));
  let peak = 0;
  for (let index = 0; index < samples.length; index++) peak = Math.max(peak, Math.abs(samples[index]));
  return peak / 32768;
}

export class VoiceCallManager {
  private readonly client: HostHttp;
  private readonly speech: SpeechService;
  private readonly loadPreference?: (agentId: string) => Promise<BotVoicePreference>;
  private preference: BotVoicePreference = { voiceId: '', speed: 1.0 };
  private agentId: string = '';
  private origin: string = '';
  private lastUserTranscript: string = '';
  private lastTurnItemId: string = '';
  private handledTurnIds: Set<string> = new Set<string>();
  private chatTurnFallback: boolean = false;
  private turnEpoch: number = 0;
  private phase: string = 'idle';
  private assistantText: string = '';
  private userSpeaking: boolean = false;
  private playback?: SpeechPlayback;
  private pulse: number = -1;
  private turnDeadline: number = -1;
  private onDrain?: () => void;
  private recognizer?: speechRecognizer.SpeechRecognitionEngine;
  private windowId: string = '';
  private windowReady: boolean = false;
  private windowBytes: number = 0;
  private debouncedWindow: boolean = false;
  private chunk: Uint8Array = new Uint8Array(1280);
  private chunkSize: number = 0;
  private partial: string = '';
  private debounce: number = -1;
  private callbacks?: VoiceSessionCallbacks;
  private context?: common.UIAbilityContext;
  private capture?: audio.AudioCapturer;
  private speaker?: audio.AudioRenderer;
  private speakerOn: boolean = true;
  private audioSession?: audio.AudioSessionManager;
  private outputRoute: Promise<void> = Promise.resolve();
  private session?: avSession.AVSession;
  private socket?: webSocket.WebSocket;
  private readonly b64: util.Base64Helper = new util.Base64Helper();
  private queue: Array<Uint8Array> = [];
  private offset: number = 0;
  private queued: number = 0;
  private bufferingAudio: boolean = true;
  private ack: string = '';
  private generation: number = 0;
  private active: boolean = false;
  private muted: boolean = false;
  private background: boolean = false;
  private opening?: Promise<boolean>;
  private closing?: Promise<void>;
  constructor(client: HostHttp, speech?: SpeechService, loadPreference?: (agentId: string) => Promise<BotVoicePreference>) {
    this.client = client; this.speech = speech ?? new SpeechService(client); this.loadPreference = loadPreference;
  }
  setLiveVoicePreference(agentId: string, pref: BotVoicePreference): void {
    if (agentId === this.agentId) this.preference = normalizeBotVoicePreference(pref);
  }
  isRunning(): boolean { return this.active; }
  isMuted(): boolean { return this.muted; }
  isSpeakerOn(): boolean { return this.speakerOn; }
  setSpeakerOn(value: boolean): void {
    this.speakerOn = value;
    if (this.speaker && !this.closing) void this.applyOutputRoute();
  }
  private applyOutputRoute(): Promise<void> {
    const speakerOn = this.speakerOn;
    const speaker = this.speaker;
    const setPcmRoute = this.playback?.setPcmRoute;
    this.outputRoute = this.outputRoute.then(async (): Promise<void> => {
      if (speaker !== this.speaker || speakerOn !== this.speakerOn) return;
      const dev = speakerOn ? audio.DeviceType?.SPEAKER : audio.DeviceType?.EARPIECE;
      if (dev !== undefined) {
        try { await this.audioSession?.setDefaultOutputDevice?.(dev); } catch (error) { CoreLogger.warn('VoiceCallManager', 'applyOutputRoute', error as Error); }
        try { await speaker?.setDefaultOutputDevice?.(dev); } catch (error) { CoreLogger.warn('VoiceCallManager', 'applyOutputRoute', error as Error); }
        if (setPcmRoute && setPcmRoute === this.playback?.setPcmRoute) await setPcmRoute(speakerOn);
      }
      try {
        const mgr = audio.getAudioManager?.();
        await mgr?.getRoutingManager?.()?.setCommunicationDevice?.(audio.CommunicationDeviceType.SPEAKER, speakerOn);
      } catch (error) { CoreLogger.warn('VoiceCallManager', 'applyOutputRoute', error as Error); }
    });
    return this.outputRoute;
  }
  setMuted(value: boolean): void {
    this.muted = value;
    if (value) {
      this.chunkSize = 0; this.clearPartial();
      if (this.phase !== 'speaking') this.callbacks?.onAudioLevel?.(0);
    }
    const state: avSession.AVCallState = { state: avSession.CallState.CALL_STATE_ACTIVE, muted: value };
    this.session?.setAVCallState(state).catch((error: Error): void => CoreLogger.warn('VoiceCallManager', 'setMuted', error));
  }
  async start(context: common.UIAbilityContext, agentId: string, callbacks: VoiceSessionCallbacks): Promise<boolean> {
    if (this.closing) await this.closing;
    if (this.opening || this.active) return false;
    const epoch = ++this.generation;
    this.opening = this.begin(context, agentId, callbacks, epoch);
    try { return await this.opening; } finally { this.opening = undefined; }
  }
  private check(epoch: number): void { if (epoch !== this.generation) throw new Error('Call cancelled'); }
  private setPhase(state: string): void {
    if (this.phase === state) return;
    this.phase = state; this.callbacks?.onStateChanged(state, '');
  }
  private async begin(context: common.UIAbilityContext, agentId: string, callbacks: VoiceSessionCallbacks, epoch: number): Promise<boolean> {
    this.context = context; this.callbacks = callbacks; this.muted = false; this.agentId = agentId;
    const initial: BotVoicePreference = { voiceId: '', speed: 1.0 };
    this.preference = initial; this.bufferingAudio = true;
    try {
      this.setPhase('connecting');
      const permission = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context, ['ohos.permission.MICROPHONE']);
      this.check(epoch); if (permission.authResults[0] !== 0) throw new Error('Microphone permission denied');
      const target = await this.client.endpoint(); this.check(epoch); this.origin = target.origin;
      const mint = argument('agentId', agentId); mint['audioProcessing'] = 'native-aec-v1';
      if (this.loadPreference) {
        const saved = await this.loadPreference(agentId); this.check(epoch);
        if (this.preference === initial) this.setLiveVoicePreference(agentId, saved);
      }
      const pref = this.preference;
      if (pref.voiceId.length > 0 || Math.abs(pref.speed - 1.0) >= 0.01) {
        const voiceBody = argument('id', pref.voiceId); voiceBody['speed'] = pref.speed; mint['voice'] = voiceBody;
      }
      let secret = ''; let nativeInput = false;
      try {
        const ticket = fields(await this.client.json('/local/voice/session', http.RequestMethod.POST, mint));
        secret = str(ticket['clientSecret']);
        if (!/^[A-Za-z0-9_-]{43}$/.test(secret) || !/^wss?:\/\/[^/]+\/local\/voice\/realtime$/.test(str(ticket['websocketUrl']))) throw new Error('Invalid voice session ticket');
      } catch (error) {
        if (!(error instanceof HostError) || (error.code !== 404 && error.code !== 503) ||
          typeof canIUse !== 'function' || !canIUse('SystemCapability.AI.SpeechRecognizer')) throw error as Error;
        nativeInput = true;
      }
      this.check(epoch);
      const want: Want = { bundleName: context.abilityInfo.bundleName, abilityName: context.abilityInfo.name };
      const info: wantAgent.WantAgentInfo = { wants: [want], actionType: wantAgent.OperationType.START_ABILITY, requestCode: 2001, actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG] };
      const agent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(context, backgroundTaskManager.BackgroundMode.AUDIO_RECORDING, agent);
      this.background = true; this.check(epoch);
      this.session = await avSession.createAVSession(context, 'RokBotVoice', 'voice_call');
      this.session.on('hangUp', (): void => { void this.stop(); });
      this.session.on('toggleCallMute', (): void => this.setMuted(!this.muted));
      await this.session.activate();
      if (typeof voipCall?.on === 'function') {
        try {
          voipCall.on('voipCallUiEvent', (evt: voipCall.VoipCallUiEventInfo): void => {
            const actionName = String(evt?.voipCallUiEvent ?? '');
            if (actionName.includes('HANGUP') || actionName.includes('REJECT')) {
              void this.stop();
            } else if (actionName.includes('MUTE')) {
              this.setMuted(!this.muted);
            }
          });
        } catch (error) { CoreLogger.warn('VoiceCallManager', 'begin', error as Error); }
      }
      this.check(epoch);
      try {
        const mgr = audio.getAudioManager?.();
        this.audioSession = mgr?.getSessionManager?.();
      } catch (error) { CoreLogger.warn('VoiceCallManager', 'begin', error as Error); }
      try { this.audioSession?.setAudioSessionScene?.(audio.AudioSessionScene.AUDIO_SESSION_SCENE_VOICE_COMMUNICATION); } catch (error) { CoreLogger.warn('VoiceCallManager', 'begin', error as Error); }
      try {
        const strategy: audio.AudioSessionStrategy = { concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_DEFAULT };
        await this.audioSession?.activateAudioSession?.(strategy);
      } catch (error) { CoreLogger.warn('VoiceCallManager', 'begin', error as Error); }
      this.check(epoch);
      const stream: audio.AudioStreamInfo = { samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_24000, channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW };
      const capInfo: audio.AudioCapturerInfo = { source: audio.SourceType.SOURCE_TYPE_VOICE_COMMUNICATION, capturerFlags: 0 };
      const inputStream: audio.AudioStreamInfo = { samplingRate: nativeInput ? audio.AudioSamplingRate.SAMPLE_RATE_16000 : stream.samplingRate,
        channels: stream.channels, sampleFormat: stream.sampleFormat, encodingType: stream.encodingType };
      const capOptions: audio.AudioCapturerOptions = { streamInfo: inputStream, capturerInfo: capInfo };
      this.capture = await audio.createAudioCapturer(capOptions); this.check(epoch);
      const renderInfo: audio.AudioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_VOICE_COMMUNICATION, rendererFlags: 0 };
      const renderOptions: audio.AudioRendererOptions = { streamInfo: stream, rendererInfo: renderInfo };
      this.speaker = await audio.createAudioRenderer(renderOptions); this.check(epoch);
      this.speaker.on('writeData', (buffer: ArrayBuffer): audio.AudioDataCallbackResult => this.render(buffer));
      this.capture.on('readData', (buffer: ArrayBuffer): void => {
        if (!this.active || this.muted || !buffer.byteLength || epoch !== this.generation) return;
        if (this.phase !== 'speaking') callbacks.onAudioLevel?.(pcmPeak(buffer));
        if (nativeInput) { this.writeNativeAudio(buffer); return; }
        const append = argument('type', 'input_audio_buffer.append'); append['audio'] = this.b64.encodeToStringSync(new Uint8Array(buffer)); this.send(append);
      });
      if (nativeInput) {
        await this.prepareRecognizer(epoch);
      } else {
        const socket = webSocket.createWebSocket(); this.socket = socket;
        socket.on('message', (_err: BusinessError, data: string | ArrayBuffer): void => {
          if (epoch !== this.generation || typeof data !== 'string') return;
          try { this.receive(data); } catch (error) { CoreLogger.warn('VoiceCallManager', 'begin', error as Error); }
        });
        socket.on('close', (): void => { if (epoch === this.generation) void this.stop(); });
        socket.on('error', (error: BusinessError): void => {
          if (epoch !== this.generation) return;
          if (!this.active) callbacks.onStateChanged('error', error.message);
          void this.stop();
        });
        const options: webSocket.WebSocketRequestOptions = { protocol: 'xai-client-secret.' + secret, skipServerCertVerification: target.insecure };
        const url = target.origin.replace(/^http/, 'ws') + '/local/voice/realtime';
        if (!(await socket.connect(url, options))) throw new Error('Voice socket refused');
        this.check(epoch);
        const format = argument('type', 'audio/pcm'); format['rate'] = 24000;
        const io = argument('format', format); const streams = argument('input', io); streams['output'] = io;
        const update = argument('type', 'session.update'); update['session'] = argument('audio', streams);
        await socket.send(JSON.stringify(update));
      }
      this.check(epoch);
      await this.applyOutputRoute(); this.check(epoch);
      await this.speaker.start(); await this.capture.start(); this.check(epoch);
      this.active = true; this.setMuted(false);
      if (nativeInput) this.startWindow(); else this.setPhase('listening');
      return this.active;
    } catch (error) {
      if (epoch === this.generation) { callbacks.onStateChanged('error', messageOf(error as Error)); await this.release(); }
      return false;
    }
  }
  private async prepareRecognizer(epoch: number): Promise<void> {
    const isZh = i18n.System.getSystemLanguage().startsWith('zh');
    const extras = argument('locate', isZh ? 'CN' : 'US'); extras['recognizerMode'] = 'long';
    const params: speechRecognizer.CreateEngineParams = { language: isZh ? 'zh-CN' : 'en-US', online: 1, extraParams: extras };
    this.recognizer = await speechRecognizer.createEngine(params); this.check(epoch);
    const live = (id: string): boolean => this.active && this.generation === epoch && this.windowId === id;
    const listener: speechRecognizer.RecognitionListener = {
      onStart: (id: string): void => {
        if (!live(id)) return;
        this.windowReady = true; if (this.phase === 'connecting') this.setPhase('listening');
      },
      onEvent: (id: string, code: number): void => {
        if (code === 1 && live(id) && !this.muted && !this.debouncedWindow &&
          (this.phase === 'thinking' || this.phase === 'speaking')) this.bargeIn();
      },
      onResult: (id: string, res: speechRecognizer.SpeechRecognitionResult): void => {
        if (!live(id) || this.muted || this.debouncedWindow) return;
        const text = res.result.trim();
        if (text) {
          if (text.length >= 2 && (this.phase === 'speaking' || this.phase === 'thinking')) this.bargeIn();
          this.partial = text; this.callbacks?.onTranscript('user', text);
        }
        if (!this.partial) return;
        clearTimeout(this.debounce);
        if (res.isFinal) this.submitPartial();
        else this.debounce = setTimeout((): void => {
          if (!live(id) || !this.partial) return;
          this.debouncedWindow = true; this.submitPartial(); this.finishWindow(id);
        }, 550);
      },
      onComplete: (id: string): void => {
        if (!live(id)) return;
        this.windowReady = false; this.windowId = ''; this.submitPartial();
        setTimeout((): void => {
          if (this.active && this.generation === epoch) {
            try { this.startWindow(); } catch (error) { this.failInput(messageOf(error as Error)); }
          }
        }, 0);
      },
      onError: (id: string, _code: number, message: string): void => { if (live(id)) this.failInput(message); }
    };
    this.recognizer.setListener(listener);
  }
  private failInput(message: string): void {
    this.callbacks?.onStateChanged('error', message); void this.stop();
  }
  private clearPartial(): void { clearTimeout(this.debounce); this.debounce = -1; this.partial = ''; }
  private submitPartial(): void {
    const text = this.partial; this.clearPartial();
    if (text && !this.muted) void this.runChatVoiceTurn(text);
  }
  private startWindow(): void {
    this.chunkSize = 0; this.windowBytes = 0; this.debouncedWindow = false; this.windowReady = false;
    this.windowId = 'asr_' + util.generateRandomUUID(true);
    const info: speechRecognizer.AudioInfo = { audioType: 'pcm', sampleRate: 16000, soundChannel: 1, sampleBit: 16 };
    const extraStart = argument('recognitionMode', 1); extraStart['maxAudioDuration'] = 60000;
    const params: speechRecognizer.StartParams = { sessionId: this.windowId, audioInfo: info, extraParams: extraStart };
    this.recognizer?.startListening(params);
  }
  private finishWindow(id: string): void {
    if (!this.windowReady) return;
    this.windowReady = false;
    try { this.recognizer?.finish(id); } catch (error) { this.failInput(messageOf(error as Error)); }
  }
  private writeNativeAudio(buffer: ArrayBuffer): void {
    const bytes = new Uint8Array(buffer); let offset = 0;
    while (this.windowReady && offset < bytes.length) {
      const count = Math.min(1280 - this.chunkSize, bytes.length - offset);
      this.chunk.set(bytes.subarray(offset, offset + count), this.chunkSize); this.chunkSize += count; offset += count;
      if (this.chunkSize === 1280) {
        const chunk = this.chunk; this.chunk = new Uint8Array(1280); this.chunkSize = 0;
        try { this.recognizer?.writeAudio(this.windowId, chunk); } catch (error) { this.failInput(messageOf(error as Error)); return; }
        this.windowBytes += 1280;
        if (this.windowBytes >= 16000 * 2 * 60) this.finishWindow(this.windowId);
      }
    }
  }
  private send(body: Object): void { this.socket?.send(JSON.stringify(body)).catch((error: Error): void => CoreLogger.warn('VoiceCallManager', 'send', error)); }
  private cancelTurn(): void {
    this.turnEpoch++;
    this.queue = []; this.offset = 0; this.queued = 0; this.ack = ''; this.assistantText = ''; this.bufferingAudio = true;
    this.onDrain?.(); this.onDrain = undefined;
    clearInterval(this.pulse); this.pulse = -1;
    clearTimeout(this.turnDeadline); this.turnDeadline = -1;
    this.playback?.stop(); this.playback = undefined;
    this.callbacks?.onAudioLevel?.(0);
  }
  private bargeIn(): void {
    this.cancelTurn(); this.lastUserTranscript = ''; this.lastTurnItemId = '';
    this.setPhase('listening');
  }
  private receive(text: string): void {
    const event = fields(JSON.parse(text) as Object); const type = str(event['type']);
    if (type === 'input_audio_buffer.speech_started') {
      this.userSpeaking = true; this.bargeIn(); return;
    }
    if (type === 'input_audio_buffer.speech_stopped') {
      this.userSpeaking = false; this.setPhase('thinking'); return;
    }
    if (type === 'conversation.item.input_audio_transcription.completed') {
      const transcript = str(event['transcript']).trim(); if (!transcript) return;
      const itemId = str(event['item_id']) || str(fields(event['item'])['id']) || str(event['event_id']) || util.generateRandomUUID(true);
      if (this.handledTurnIds.has(itemId)) return;
      this.lastUserTranscript = transcript; this.lastTurnItemId = itemId; this.userSpeaking = false;
      this.assistantText = ''; this.callbacks?.onTranscript('user', transcript); this.setPhase('thinking');
      if (this.chatTurnFallback) {
        this.handledTurnIds.add(itemId); this.send(argument('type', 'response.cancel'));
        void this.runChatVoiceTurn(transcript);
      }
      return;
    }
    if (type === 'error') {
      const error = fields(event['error']); const code = String(error['code'] ?? ''); const message = str(error['message']);
      if (code === '401' || code === '403') { this.callbacks?.onStateChanged('error', message); void this.stop(); return; }
      if (this.lastUserTranscript && !this.handledTurnIds.has(this.lastTurnItemId) &&
        (['500', '502', '503'].includes(code) || /Invalid Host voice response|no voice answer|voice request refused|Voice service unavailable/i.test(message))) {
        this.chatTurnFallback = true; this.handledTurnIds.add(this.lastTurnItemId);
        void this.runChatVoiceTurn(this.lastUserTranscript);
      } else if (!this.chatTurnFallback && !this.queued) this.setPhase('listening');
      return;
    }
    if (this.chatTurnFallback || this.userSpeaking) return;
    if (type === 'response.created') { this.bufferingAudio = true; return; }
    if (type === 'response.audio.delta' || type === 'response.output_audio.delta') {
      const data = this.b64.decodeSync(str(event['delta']));
      if (data.length && this.queued + data.length <= 24000 * 2 * 180) {
        this.queued += data.length; this.queue.push(data); this.setPhase('speaking');
      }
    } else if (type === 'response.audio.done' || type === 'response.output_audio.done') { this.ack = str(event['item_id']); }
    else if (type === 'response.cancelled') { this.cancelTurn(); this.setPhase('listening'); }
    else if (type === 'response.audio_transcript.delta' || type === 'response.output_audio_transcript.delta') {
      this.assistantText += str(event['delta']); this.callbacks?.onTranscript('assistant', this.assistantText);
    } else if (type === 'response.audio_transcript.done' || type === 'response.output_audio_transcript.done') {
      const finalText = str(event['transcript']) || this.assistantText;
      if (finalText && finalText !== this.assistantText) this.callbacks?.onTranscript('assistant', finalText);
      this.assistantText = '';
    }
  }
  private current(turn: number): boolean { return this.active && this.turnEpoch === turn; }
  private async runChatVoiceTurn(promptText: string): Promise<void> {
    this.cancelTurn(); const turn = this.turnEpoch; const started = Date.now();
    this.setPhase('thinking');
    this.turnDeadline = setTimeout((): void => {
      if (this.current(turn)) { this.cancelTurn(); this.setPhase('listening'); }
    }, 90000);
    try {
      const query = argument('id', this.agentId); query['limit'] = 12;
      const raw = await this.client.rpc('getAgentTranscriptWindow', query);
      if (!this.current(turn)) return;
      const baseline = transcriptPage(raw, this.agentId, this.origin);
      let maxSeq = num(fields(raw)['maxSeq']); const baselineIds = new Set<string>();
      for (const entry of baseline.entries) {
        maxSeq = Math.max(maxSeq, entry.seq); if (entry.id) baselineIds.add(entry.id);
      }
      const prompt = argument('agentId', this.agentId); prompt['clientNonce'] = 'voice_' + util.generateRandomUUID(true);
      prompt['prompt'] = promptText; prompt['directAddressedAcceptance'] = true;
      const empty: Array<string> = []; prompt['attachmentPaths'] = empty; prompt['attachmentNames'] = empty;
      await this.client.rpc('sendPrompt', prompt);
      const poll = argument('id', this.agentId); poll['limit'] = 16;
      let previous = '';
      while (this.current(turn) && Date.now() - started < 90000) {
        let page: Object | undefined;
        try { page = await this.client.rpc('getAgentTranscriptWindow', poll); }
        catch (error) { if (error instanceof HostError && error.code < 500) throw error; }
        if (!this.current(turn)) return;
        let latest: TranscriptEntry | undefined;
        const entries: Array<TranscriptEntry> = page ? transcriptPage(page, this.agentId, this.origin).entries : [];
        for (const entry of entries) {
          if (entry.role !== 'assistant' || entry.isInternalActivity) continue;
          if (!(entry.seq > maxSeq || (entry.seq === 0 && entry.timestampMs >= started - 1000 && !baselineIds.has(entry.id)))) continue;
          if (!latest || (entry.seq && latest.seq ? entry.seq >= latest.seq : entry.timestampMs >= latest.timestampMs)) latest = entry;
        }
        if (latest) {
          const text = latest.text.trim();
          if (text && text !== previous) { previous = text; this.callbacks?.onTranscript('assistant', text); }
          if (text && !latest.streaming) {
            clearTimeout(this.turnDeadline); this.turnDeadline = -1;
            const speechText = cleanTextForSpeech(text);
            if (speechText) await this.speakReply(speechText, turn);
            return;
          }
        }
        await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 220); });
      }
    } catch (error) {
      if (this.current(turn) && error instanceof HostError && (error.code === 401 || error.code === 403)) {
        this.callbacks?.onStateChanged('error', error.message); void this.stop();
      }
    } finally {
      if (this.current(turn)) {
        clearTimeout(this.turnDeadline); this.turnDeadline = -1;
        clearInterval(this.pulse); this.pulse = -1; this.playback = undefined;
        this.callbacks?.onAudioLevel?.(0); this.setPhase('listening');
      }
    }
  }
  private startPulse(turn: number): void {
    this.setPhase('speaking'); this.callbacks?.onAudioLevel?.(0.26);
    const started = Date.now();
    this.pulse = setInterval((): void => {
      if (this.current(turn)) this.callbacks?.onAudioLevel?.(0.26 + 0.08 * Math.sin((Date.now() - started) / 150));
    }, 100);
  }
  private async speakReply(text: string, turn: number): Promise<void> {
    let bytes: ArrayBuffer | undefined;
    try {
      const body = argument('text', text); body['voice'] = this.preference.voiceId; body['speed'] = this.preference.speed;
      const response = await this.client.raw('/local/audio/speech', http.RequestMethod.POST, body, 60000, '', true);
      if (response.result instanceof ArrayBuffer && response.result.byteLength) bytes = response.result;
    } catch (error) { if (error instanceof HostError && (error.code === 401 || error.code === 403)) throw error; }
    if (!this.current(turn)) return;
    const pcm = bytes ? this.speech.callPcm(bytes) : null;
    if (pcm && this.speaker) {
      this.bufferingAudio = false;
      this.setPhase('speaking'); this.queued += pcm.length; this.queue.push(pcm);
      await new Promise<void>((resolve: () => void): void => {
        if (!this.queue.length || !this.current(turn)) { resolve(); return; }
        this.onDrain = resolve;
      });
      return;
    }
    const playback = new SpeechPlayback(); this.playback = playback;
    if (bytes && this.context?.cacheDir) {
      playback.refreshOutputRoute = (): Promise<void> => this.applyOutputRoute();
      this.startPulse(turn);
      try { await this.speech.playCallAudio(bytes, this.context.cacheDir, playback, this.speakerOn); return; } catch (error) { CoreLogger.warn('VoiceCallManager', 'speakReply', error as Error); }
    }
    if (!this.current(turn) || typeof canIUse !== 'function' || !canIUse('SystemCapability.AI.TextToSpeech')) return;
    if (this.pulse === -1) this.startPulse(turn);
    await this.speech.speakViaOnDeviceNpu(text, playback);
  }
  private render(buffer: ArrayBuffer): audio.AudioDataCallbackResult {
    const dest = new Uint8Array(buffer); dest.fill(0); let written: number = 0;
    if (this.queued >= PREBUFFER_BYTES || this.ack.length > 0) this.bufferingAudio = false;
    while (!this.bufferingAudio && written < dest.length && this.queue.length) {
      const first = this.queue[0]; const amount = Math.min(first.length - this.offset, dest.length - written);
      dest.set(first.subarray(this.offset, this.offset + amount), written); written += amount; this.offset += amount; this.queued -= amount;
      if (this.offset === first.length) { this.queue.shift(); this.offset = 0; }
    }
    if (written) this.callbacks?.onAudioLevel?.(pcmPeak(buffer));
    else if (this.queue.length === 0) {
      if (!this.playback && this.phase === 'speaking') { this.callbacks?.onAudioLevel?.(0); this.setPhase('listening'); }
      this.onDrain?.(); this.onDrain = undefined;
    }
    if (!written && this.ack) { const done = argument('type', 'response.playback.done'); done['item_id'] = this.ack; this.ack = ''; this.send(done); }
    if (this.queue.length === 0 && this.ack.length === 0) this.bufferingAudio = true;
    return audio.AudioDataCallbackResult.VALID;
  }
  async stop(): Promise<void> {
    if (this.closing) return this.closing;
    const pendingAck = this.queue.length === 0 ? this.ack : '';
    this.generation++; this.active = false; this.cancelTurn(); this.clearPartial();
    if (pendingAck && this.socket) {
      const done = argument('type', 'response.playback.done'); done['item_id'] = pendingAck;
      this.send(done);
    }
    this.closing = this.finish();
    try { await this.closing; } finally { this.closing = undefined; }
  }
  private async finish(): Promise<void> {
    if (this.opening) await this.opening;
    const callbacks = this.callbacks; await this.release(); callbacks?.onStateChanged('idle', '');
  }
  private async release(): Promise<void> {
    this.active = false;
    const speaker = this.speaker; this.speaker = undefined;
    await this.outputRoute;
    this.clearPartial(); this.windowReady = false;
    if (this.recognizer) {
      if (this.windowId) { try { this.recognizer.cancel(this.windowId); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } }
      try { this.recognizer.shutdown(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); }
      this.recognizer = undefined;
    }
    this.windowId = '';
    const socket = this.socket; this.socket = undefined;
    if (socket) {
      socket.off('error'); socket.off('close'); socket.off('message');
      try { await socket.send(JSON.stringify(argument('type', 'session.close'))); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); }
      try { await socket.close(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); }
    }
    const capture = this.capture; this.capture = undefined;
    if (capture) { try { await capture.stop(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } try { await capture.release(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } }
    if (speaker) { try { await speaker.stop(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } try { await speaker.release(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } }
    const audioSession = this.audioSession; this.audioSession = undefined;
    try { await audioSession?.deactivateAudioSession?.(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); }
    const session = this.session; this.session = undefined;
    if (session) { try { await session.deactivate(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } try { await session.destroy(); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } }
    if (typeof voipCall?.off === 'function') {
      try { voipCall.off('voipCallUiEvent'); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); }
    }
    if (this.background && this.context) { this.background = false; try { await backgroundTaskManager.stopBackgroundRunning(this.context); } catch (error) { CoreLogger.warn('VoiceCallManager', 'release', error as Error); } }
    this.chatTurnFallback = false; this.handledTurnIds.clear(); this.userSpeaking = false;
    this.lastUserTranscript = ''; this.lastTurnItemId = ''; this.phase = 'idle';
    this.context = undefined; this.callbacks = undefined;
  }
}
