import { Fields, fields, str } from '../api/Wire';
import { RokTaskPool } from '../concurrent/RokTaskPool';
import { CoreLogger } from '../store/CoreLogger';
import { SseFrame, TransportState } from '../types/RokTypes';
import { StreamCallbacks } from '../types/RokBackendContracts';
import { EndpointProvider } from './HostHttp';
import { EventBlock } from './SseFramer';
import { SseStreamClient, StreamSink } from './SseStreamClient';

export interface GatewayFrame extends SseFrame { parsed?: Fields; }

export class RokGatewayClient {
  private readonly endpoint: EndpointProvider;
  private events?: SseStreamClient;
  private notifications?: SseStreamClient;
  private callbacks?: StreamCallbacks;
  private generation: number = 0;
  state: TransportState = 'disconnected';
  private readonly foreground: () => boolean;
  private readonly loadHistory?: () => Array<string>;
  private readonly saveHistory?: (history: Array<string>) => void;
  constructor(endpoint: EndpointProvider, foreground: () => boolean = (): boolean => true, loadHistory?: () => Array<string>, saveHistory?: (history: Array<string>) => void) {
    this.endpoint = endpoint; this.foreground = foreground; this.loadHistory = loadHistory; this.saveHistory = saveHistory;
  }
  private change(state: TransportState): void {
    if (state !== this.state) { this.state = state; this.callbacks?.onStateChanged(state); }
  }
  private async dispatchEvent(block: EventBlock, generation: number, callbacks: StreamCallbacks): Promise<void> {
    if (this.generation !== generation) return;
    let data: Fields;
    try { data = fields(await RokTaskPool.parseJsonSendableAsync(block.data)); }
    catch {
      try { data = fields(JSON.parse(block.data) as Object); } catch { return; }
    }
    if (this.generation !== generation) return;
    const payload = fields(data['payload']);
    const frame: GatewayFrame = { id: block.id ?? '', event: block.event, rawJson: block.data, parsed: data,
      channel: str(data['channel']), agentId: str(payload['agentId']) || str(payload['activeAgentId']) || str(fields(payload['agent'])['id']) ||
        str(fields(payload['entry'])['agentId']) || str(fields(payload['update'])['agentId']) || str(payload['id']) || str(data['agentId']) };
    callbacks.onEventFrame(frame);
  }
  start(callbacks: StreamCallbacks): void {
    this.stop(); this.callbacks = callbacks;
    const generation = this.generation;
    let pendingEvents: Promise<void> = Promise.resolve();
    let history = this.loadHistory ? this.loadHistory() : new Array<string>();
    const revoked = (): void => {
      if (this.generation !== generation) return;
      this.generation++; this.events?.stop(); this.notifications?.stop(); this.change('unauthorized'); callbacks.onUnauthorized();
    };
    const events: StreamSink = { online: (up: boolean): void => this.change(up ? 'online' : 'reconnecting'), unauthorized: revoked,
      frame: (block: EventBlock): void => {
        pendingEvents = pendingEvents.then((): Promise<void> => this.dispatchEvent(block, generation, callbacks))
          .catch((error: Error): void => CoreLogger.warn('gateway', 'event', error));
      } };
    const notifications: StreamSink = { online: (_up: boolean): void => {}, unauthorized: revoked,
      frame: (block: EventBlock): void => {
        if (block.event !== 'notification') return;
        let data: Fields;
        try { data = fields(JSON.parse(block.data) as Object); } catch { return; }
        const id = str(data['eventId']) || str(data['id']) || block.id || '';
        const cursor = block.id ?? id;
        if (id) {
          if (history.slice(1).includes(id)) return;
          const next = [cursor].concat(history.slice(1).slice(-999), [id]);
          this.saveHistory?.(next); history = next;
        }
        callbacks.onNotificationFrame(str(data['title']), str(data['body']), str(data['agentId']), id);
      } };
    this.events = new SseStreamClient('/events', this.endpoint, events, this.foreground);
    this.notifications = new SseStreamClient('/notifications/events', this.endpoint, notifications, this.foreground, (): string => history[0] || '');
    this.change('connecting'); this.reconnect(0);
  }
  reconnect(staleMs: number): void { if (this.state !== 'unauthorized') { this.events?.reconnect(staleMs); this.notifications?.reconnect(staleMs); } }
  noteTransportFailure(offline: boolean = false): void {
    if (offline && this.state === 'reconnecting') { this.change('offline'); return; }
    if (this.state !== 'online' && this.state !== 'connecting') return;
    this.change(offline ? 'offline' : 'reconnecting'); this.reconnect(3000);
  }
  stop(): void { this.generation++; this.events?.stop(); this.notifications?.stop(); this.events = undefined; this.notifications = undefined; this.change('disconnected'); this.callbacks = undefined; }
}
