import { CoreLogger } from '../store/CoreLogger';
import { http } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { Endpoint, EndpointProvider, hostSession, optionsFor, request, HostError } from './HostHttp';
import { EventBlock, SseFramer } from './SseFramer';

export interface StreamSink { online: (online: boolean) => void; frame: (frame: EventBlock) => void; unauthorized: () => void; }
export class SseStreamClient {
  private readonly path: string;
  private readonly endpoint: EndpointProvider;
  private readonly sink: StreamSink;
  private cursor: string = '';
  private generation: number = 0;
  private session?: rcp.Session;
  private active?: rcp.Request;
  private timer: number = -1;
  private idle: number = -1;
  private lastActivity: number = 0;
  private backoff: number = 500;
  private readonly foreground: () => boolean;
  private readonly resumeId?: () => string;
  constructor(path: string, endpoint: EndpointProvider, sink: StreamSink, foreground: () => boolean = (): boolean => true, resumeId?: () => string) {
    this.path = path; this.endpoint = endpoint; this.sink = sink; this.foreground = foreground; this.resumeId = resumeId;
  }

  stop(): void {
    this.generation++; clearTimeout(this.timer); clearTimeout(this.idle);
    const session = this.session; const active = this.active;
    this.session = undefined; this.active = undefined;
    if (session && active) {
      try { session.cancel(active); } catch (error) { CoreLogger.warn('SseStreamClient', 'stop', error as Error); }
    }
  }
  reconnect(staleMs: number = 0): void {
    if (staleMs > 0 && this.active && Date.now() - this.lastActivity < staleMs) return;
    this.stop(); this.backoff = 500; void this.open(this.generation);
  }
  private async revoked(target: Endpoint): Promise<boolean> {
    try { await request(target, '/connect/status', optionsFor(target, http.RequestMethod.GET, 10000, '', this.foreground())); }
    catch (error) { return error instanceof HostError && error.code === 401; }
    return false;
  }
  private async open(generation: number): Promise<void> {
    let connectedAt: number = 0;
    try {
      const target = await this.endpoint();
      if (generation !== this.generation) return;
      const options = optionsFor(target, http.RequestMethod.GET, 2147483647, '', this.foreground());
      const headers = options.header as Record<string, string>;
      headers['Accept'] = 'text/event-stream';
      const cursor = this.resumeId ? this.resumeId() : this.cursor;
      if (cursor) headers['Last-Event-ID'] = cursor;
      const framer = new SseFramer();
      const decoder = util.TextDecoder.create('utf-8');
      const streaming: util.DecodeToStringOptions = { stream: true };
      const touch = (): void => {
        this.lastActivity = Date.now(); clearTimeout(this.idle);
        this.idle = setTimeout((): void => this.retry(generation, connectedAt), 25000);
      };
      this.lastActivity = Date.now();
      this.idle = setTimeout((): void => this.retry(generation, 0), 12000);
      const onHeaders = (raw: Object): void => {
        if (generation !== this.generation) return;
        const received = raw as Record<string, Object>;
        for (const key of Object.keys(received)) {
          if (key.toLowerCase() === 'content-type' && String(received[key]).trim().toLowerCase().startsWith('text/event-stream')) {
            connectedAt = Date.now(); touch(); this.sink.online(true); break;
          }
        }
      };
      const onChunk = (bytes: ArrayBuffer): number => {
        if (generation !== this.generation || !connectedAt) return bytes.byteLength;
        touch(); this.sink.online(true);
        try {
          for (const block of framer.push(decoder.decodeToString(new Uint8Array(bytes), streaming))) {
            if (generation !== this.generation) return bytes.byteLength;
            if (block.data) {
              try { this.sink.frame(block); } catch (error) { CoreLogger.warn('SseStreamClient', 'open', error as Error); }
            }
            if (block.id !== undefined) this.cursor = block.id;
          }
        } catch { this.retry(generation, connectedAt); }
        return bytes.byteLength;
      };

      const stream = new rcp.Request(target.origin + this.path, 'GET', headers as rcp.RequestHeaders);
      stream.configuration = {
        transfer: { autoRedirect: false, timeout: { connectMs: 10000, transferMs: 2147483647 } },
        security: { remoteValidation: target.insecure ? 'skip' : 'system' },
        tracing: { httpEventsHandler: {
          onHeaderReceive: (received: rcp.ResponseHeaders): void => onHeaders(received as Object),
          onDataReceive: (chunk: ArrayBuffer): number => onChunk(chunk)
        } }
      };
      const session = hostSession(target);
      this.session = session; this.active = stream;
      const reply = await session.fetch(stream);
      if (generation !== this.generation) return;
      if (reply.statusCode === 401 && await this.revoked(target) && generation === this.generation) {
        this.stop(); this.sink.unauthorized(); return;
      }
    } catch (error) { CoreLogger.warn('SseStreamClient', 'open', error as Error); }
    this.retry(generation, connectedAt);
  }
  private retry(generation: number, connectedAt: number): void {
    if (generation !== this.generation) return;
    this.stop(); const next = this.generation;
    if (connectedAt && Date.now() - connectedAt >= 10000) this.backoff = 500;
    this.timer = setTimeout((): void => { if (next === this.generation) void this.open(next); }, this.backoff);
    this.backoff = Math.min(5000, this.backoff * 2); this.sink.online(false);
  }
}
