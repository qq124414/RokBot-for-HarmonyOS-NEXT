import { CoreLogger } from '../store/CoreLogger';
import { common } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { TextReader } from '@kit.SpeechKit';
import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { HostHttp } from '../network/HostHttp';
import { argument, fields, str } from '../api/Wire';
import { attachmentMime } from '../store/FileTypes';
import { atomicWrite, readFile, removeFile, tempName } from '../store/LocalFiles';

export class SpeechPlayback {
  cancelled: boolean = false;
  onCancel?: () => void;
  refreshOutputRoute?: () => Promise<void>;
  setPcmRoute?: (speakerOn: boolean) => Promise<void>;
  stop(): void {
    this.cancelled = true;
    this.onCancel?.();
    this.onCancel = undefined;
  }
}

interface Pcm { rate: number; channels: number; offset: number; length: number; }
export function cleanTextForSpeech(text: string): string {
  return text.replace(/```[\s\S]*?(?:```|$)/g, ' ').replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/https?:\/\/[^\s<>]+/gi, ' ').replace(/\s+/g, ' ').trim();
}
export function encodePcm16MonoWav(pcmChunks: Array<Uint8Array>, sampleRate: number = 16000): Uint8Array {
  if (!Number.isInteger(sampleRate) || sampleRate <= 0 || sampleRate > 0x7fffffff) throw new Error('Invalid PCM sample rate');
  let size: number = 0;
  for (const chunk of pcmChunks) size += chunk.byteLength;
  if (size % 2 !== 0 || size > 0xffffffff - 36) throw new Error('Invalid PCM16 payload size');
  const bytes = new Uint8Array(44 + size);
  const view = new DataView(bytes.buffer);
  view.setUint32(0, 0x52494646); view.setUint32(4, 36 + size, true); view.setUint32(8, 0x57415645);
  view.setUint32(12, 0x666d7420); view.setUint32(16, 16, true); view.setUint16(20, 1, true); view.setUint16(22, 1, true);
  view.setUint32(24, sampleRate, true); view.setUint32(28, sampleRate * 2, true); view.setUint16(32, 2, true); view.setUint16(34, 16, true);
  view.setUint32(36, 0x64617461); view.setUint32(40, size, true);
  let offset: number = 44;
  for (const chunk of pcmChunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  return bytes;
}
function wav(bytes: ArrayBuffer): Pcm | null {
  const view = new DataView(bytes);
  if (bytes.byteLength < 44 || view.getUint32(0) !== 0x52494646 || view.getUint32(8) !== 0x57415645) return null;
  let rate: number = 0; let channels: number = 0;
  for (let offset = 12; offset + 8 <= bytes.byteLength;) {
    const type = view.getUint32(offset); const size = view.getUint32(offset + 4, true); offset += 8;
    if (offset + size > bytes.byteLength) return null;
    if (type === 0x666d7420 && size >= 16 && view.getUint16(offset, true) === 1 && view.getUint16(offset + 14, true) === 16) {
      rate = view.getUint32(offset + 4, true); channels = view.getUint16(offset + 2, true);
    }
    if (type === 0x64617461 && rate && (channels === 1 || channels === 2)) {
      const value: Pcm = { rate: rate, channels: channels, offset: offset, length: size }; return value;
    }
    offset += size + size % 2;
  }
  return null;
}
export class SpeechService {
  private readonly client: HostHttp;
  private readerContext?: common.BaseContext;
  private readerReady: boolean = false;
  private readonly onReaderPanel?: (click: string) => void;
  private panelHandler?: (event: TextReader.PanelEvent) => void;
  private stopHandler?: () => void;
  private readerQueue: Promise<void> = Promise.resolve();

  constructor(client: HostHttp, onReaderPanel?: (click: string) => void) { this.client = client; this.onReaderPanel = onReaderPanel; }

  attachReaderContext(context: common.BaseContext): void { this.readerContext = context; }

  private enqueueReader<T>(operation: () => Promise<T>): Promise<T> {
    const result = this.readerQueue.then(operation);
    this.readerQueue = result.then((): void => {}, (): void => {});
    return result;
  }

  private async prepareReader(context: common.BaseContext): Promise<void> {
    if (!this.readerReady) {
      const params: TextReader.ReaderParam = { isMinibarNeeded: true, keepBackgroundRunning: true, isVoiceBrandVisible: false };
      try { await TextReader.init(context, params); }
      catch (error) { if ((error as BusinessError)?.code !== 1010600011) throw error as Error; }
      this.readerReady = true;
    }
    if (!this.panelHandler) {
      const onPanel = (event: TextReader.PanelEvent): void => {
        if (this.panelHandler === onPanel) this.onReaderPanel?.(event.click);
      };
      TextReader.on('eventPanel', onPanel);
      this.panelHandler = onPanel;
    }
    if (!this.stopHandler) {
      const onStop = (): void => {
        if (this.stopHandler === onStop) this.detachReaderListeners();
      };
      TextReader.on('stop', onStop);
      this.stopHandler = onStop;
    }
  }

  private detachReaderListeners(): void {
    this.readerReady = false;
    const panel = this.panelHandler; const stop = this.stopHandler;
    this.panelHandler = undefined; this.stopHandler = undefined;
    if (panel) {
      try { TextReader.off('eventPanel', panel); } catch (error) { CoreLogger.warn('TextReader', 'offPanel', error as Error); }
    }
    if (stop) {
      try { TextReader.off('stop', stop); } catch (error) { CoreLogger.warn('TextReader', 'offStop', error as Error); }
    }
  }

  private async releaseReader(): Promise<void> {
    if (!this.readerReady) return;
    this.detachReaderListeners();
    try { await TextReader.stop(); } catch (error) { CoreLogger.warn('TextReader', 'stop', error as Error); }
  }

  stopSystemReader(): Promise<void> { return this.enqueueReader((): Promise<void> => this.releaseReader()); }

  async readAloudWithSystemPanel(entryId: string, title: string, author: string, text: string): Promise<boolean> {
    const context = this.readerContext;
    if (!context) return false;
    return this.enqueueReader(async (): Promise<boolean> => {
      try {
        if (!(typeof canIUse === 'function' && canIUse('SystemCapability.AI.Component.TextReader'))) return false;
        const cleanText = cleanTextForSpeech(text);
        if (!cleanText) return false;
        const articleId = entryId.trim() || util.generateRandomUUID(true);
        const safeTitle = title.replace(/\s+/g, ' ').trim() || 'Read aloud';
        const safeAuthor = author.replace(/\s+/g, ' ').trim() || 'RokBot';
        const info: TextReader.ReadInfo = { id: articleId, title: { text: safeTitle, isClickable: false },
          author: { text: safeAuthor, isClickable: false }, bodyInfo: cleanText };
        await this.prepareReader(context);
        try { await TextReader.start([info], articleId); }
        catch (error) {
          if ((error as BusinessError)?.code !== 1010600012) throw error as Error;
          this.detachReaderListeners();
          await this.prepareReader(context);
          await TextReader.start([info], articleId);
        }
        return this.readerReady;
      } catch (error) {
        CoreLogger.warn('TextReader', 'readAloud', error as Error);
        await this.releaseReader();
        return false;
      }
    });
  }
  async transcribeAudioFile(path: string): Promise<string> {
    const bytes = readFile(path, 25 * 1024 * 1024);
    const body = argument('audioBase64', new util.Base64Helper().encodeToStringSync(new Uint8Array(bytes))); body['mimeType'] = attachmentMime(path) || 'audio/wav';
    return str(fields(await this.client.json('/local/audio/transcriptions', http.RequestMethod.POST, body, 120000))['text']);
  }
  async synthesizeSpeechToFile(text: string, path: string): Promise<string> {
    try {
      const response = await this.client.raw('/local/audio/speech', http.RequestMethod.POST, argument('text', text), 120000, '', true);
      if (!(response.result instanceof ArrayBuffer) || !response.result.byteLength) throw new Error('No speech audio');
      const bytes = response.result; atomicWrite(path, bytes);
      try {
        await this.playEncoded(path);
      } catch (err) {
        const pcm = wav(bytes);
        if (!pcm) throw err as Error;
        await this.playPcm(bytes, pcm);
      }
      return path;
    } catch (hostErr) {
      if ((hostErr as BusinessError)?.code === 401) throw hostErr as Error;
      const trimmed = text.trim();
      if (trimmed.length >= 80 && await this.readAloudWithSystemPanel('', '', '', trimmed)) return '';
      if (trimmed && typeof canIUse === 'function' && canIUse('SystemCapability.AI.TextToSpeech')) {
        if (await this.speakViaOnDeviceNpu(trimmed)) return '';
      }
      throw hostErr as Error;
    }
  }
  callPcm(bytes: ArrayBuffer): Uint8Array | null {
    const pcm = wav(bytes);
    return pcm && pcm.rate === 24000 && pcm.channels === 1 && pcm.length > 0 && pcm.length % 2 === 0 ?
      new Uint8Array(bytes, pcm.offset, pcm.length) : null;
  }
  async playCallAudio(bytes: ArrayBuffer, directory: string, playback: SpeechPlayback, speakerOn: boolean = true): Promise<void> {
    const path = tempName(directory, 'speech.audio');
    try {
      atomicWrite(path, bytes);
      try {
        await this.playEncoded(path, playback, speakerOn);
      } catch (err) {
        const pcm = wav(bytes);
        if (!pcm) throw err as Error;
        await this.playPcm(bytes, pcm, playback, speakerOn);
      }
    } finally { removeFile(path); }
  }
  async speakViaOnDeviceNpu(text: string, playback?: SpeechPlayback): Promise<boolean> {
    let engine: textToSpeech.TextToSpeechEngine | undefined;
    try {
      const isZh = /[\u4e00-\u9fff]/.test(text);
      const createParams: textToSpeech.CreateEngineParams = {
        language: isZh ? 'zh-CN' : 'en-US',
        person: isZh ? 13 : 8,
        online: 1
      };
      engine = await textToSpeech.createEngine(createParams);
      const activeEngine = engine;
      if (playback?.cancelled) return false;
      const reqId = 'roktts' + String(Date.now());
      await new Promise<void>((resolve: () => void, reject: (reason: Error) => void): void => {
        const listener: textToSpeech.SpeakListener = {
          onStart: (): void => {},
          onComplete: (): void => resolve(),
          onStop: (): void => resolve(),
          onError: (_id: string, _code: number, msg: string): void => reject(new Error(msg || 'TTS failed'))
        };
        activeEngine.setListener(listener);
        if (playback) playback.onCancel = (): void => {
          try { activeEngine.stop(); } catch (error) { CoreLogger.warn('SpeechService', 'speakViaOnDeviceNpu', error as Error); } resolve();
        };
        const speakParams: textToSpeech.SpeakParams = { requestId: reqId };
        activeEngine.speak(text.slice(0, 9500), speakParams);
      });
      return true;
    } catch (error) { CoreLogger.warn('SpeechService', 'speakViaOnDeviceNpu', error as Error);
      return false;
    } finally {
      if (playback) playback.onCancel = undefined;
      if (engine) {
        try { engine.shutdown(); } catch (error) { CoreLogger.warn('SpeechService', 'speakViaOnDeviceNpu', error as Error); }
      }
    }
  }
  private async playPcm(bytes: ArrayBuffer, pcm: Pcm, playback?: SpeechPlayback, speakerOn?: boolean): Promise<void> {
    const stream: audio.AudioStreamInfo = { samplingRate: pcm.rate, channels: pcm.channels, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE };
    const info: audio.AudioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_VOICE_COMMUNICATION, rendererFlags: 0 };
    const options: audio.AudioRendererOptions = { streamInfo: stream, rendererInfo: info };
    const renderer = await audio.createAudioRenderer(options);
    try {
      if (playback?.cancelled) return;
      if (speakerOn !== undefined) {
        const setRoute = async (value: boolean): Promise<void> => {
          try { await renderer.setDefaultOutputDevice?.(value ? audio.DeviceType.SPEAKER : audio.DeviceType.EARPIECE); } catch (error) { CoreLogger.warn('SpeechService', 'playPcm', error as Error); }
        };
        if (playback?.refreshOutputRoute) {
          playback.setPcmRoute = setRoute;
          await playback.refreshOutputRoute();
        } else await setRoute(speakerOn);
        if (playback?.cancelled) return;
      }
      const src = new Uint8Array(bytes, pcm.offset, pcm.length);
      let cursor = 0;
      const supplied = new Promise<void>((resolve: () => void): void => {
        if (playback) playback.onCancel = (): void => { cursor = src.byteLength; resolve(); };
        renderer.on('writeData', (buffer: ArrayBuffer): audio.AudioDataCallbackResult => {
          const dst = new Uint8Array(buffer);
          const remaining = src.byteLength - cursor;
          if (remaining <= 0 || playback?.cancelled) {
            resolve();
            return audio.AudioDataCallbackResult.INVALID;
          }
          const chunkLen = Math.min(dst.byteLength, remaining);
          dst.set(src.subarray(cursor, cursor + chunkLen), 0);
          if (chunkLen < dst.byteLength) {
            dst.fill(0, chunkLen);
          }
          cursor += chunkLen;
          return audio.AudioDataCallbackResult.VALID;
        });
      });
      await renderer.start(); await supplied;
      if (!playback?.cancelled) await renderer.drain();
      await renderer.stop();
    } finally {
      if (playback) { playback.onCancel = undefined; playback.setPcmRoute = undefined; }
      await renderer.release();
    }
  }
  private async playEncoded(path: string, playback?: SpeechPlayback, speakerOn?: boolean): Promise<void> {
    const player = await media.createAVPlayer();
    try {
      if (playback?.cancelled) return;
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      try {
        const fd: media.AVFileDescriptor = { fd: file.fd, offset: 0, length: fileIo.statSync(file.fd).size };
        await new Promise<void>((resolve: () => void, reject: (reason: Error) => void): void => {
          player.on('error', (error: BusinessError): void => reject(new Error(error.message)));
          player.on('stateChange', (state: media.AVPlayerState): void => {
            if (playback?.cancelled) return;
            if (state === 'initialized') {
              if (speakerOn !== undefined) {
                try {
                  const info: audio.AudioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_VOICE_COMMUNICATION, rendererFlags: 0 };
                  player.audioRendererInfo = info;
                } catch (error) { CoreLogger.warn('SpeechService', 'playEncoded', error as Error); }
              }
              player.prepare().catch((error: Error): void => reject(error));
            } else if (state === 'prepared') player.play().catch((error: Error): void => reject(error));
            else if (state === 'completed') resolve();
          });
          if (playback) playback.onCancel = (): void => {
            try { if (player.state === 'playing') player.stop().catch((error: Error): void => CoreLogger.warn('SpeechService', 'playEncoded', error)); } catch (error) { CoreLogger.warn('SpeechService', 'playEncoded', error as Error); }
            resolve();
          };
          player.fdSrc = fd;
        });
      } finally { fileIo.closeSync(file); }
    } finally {
      if (playback) playback.onCancel = undefined;
      await player.release();
    }
  }
}
