import nativeBridge from 'librokbot_native.so';
import { ConnectionRecord, TailcatTunnelStatus } from '../types/RokTypes';
import { SecureStorage } from '../store/SecureStorage';
import { loopbackPort, normalizeAddress } from './PairProtocol';

interface NativeState { state?: string; listening?: boolean; localURL?: string; error?: string; peer?: string; path?: string; }
interface Started { handle?: number; status?: NativeState; error?: string; }
interface ForwardConfig { mode: string; link: string; identity: Object; localPort: number; }
interface Tunnel { handle: number; url: string; link: string; identity: string; }
interface BridgeInfo { running?: boolean; ok?: boolean; vncOrigin?: string; error?: string; }
interface BridgeConfig { serverUrl: string; displayServer: string; token: string; tailcat: boolean; allowInsecure: boolean; }

export function hasTailcatRoute(record: ConnectionRecord): boolean {
  return record.tailcat || !!record.tailcatLink || !!record.tailcatTarget;
}

export function publicFallback(record: ConnectionRecord): string {
  return (record.publicServerUrl ?? '').trim() || (record.serverUrl.startsWith('http://127.0.0.1:') ? '' : record.serverUrl);
}

export class TailcatManager {
  private active?: Tunnel;
  private pending?: Tunnel;
  private wasReady: boolean = false;
  private unhealthySince: number = 0;
  private retryAt: number = 0;
  private failures: number = 0;
  private readonly storage: SecureStorage;
  private recovering?: Promise<string>;
  private generation: number = 0;
  private lastRouteKind: string = 'direct';
  private fallbackActive: boolean = false;
  private publicOrigin: string = '';

  private ephemeralPort: boolean;
  private readonly requestedPort: number;

  constructor(storage: SecureStorage, ephemeralPort: boolean = false, requestedPort: number = 0) {
    this.storage = storage;
    this.ephemeralPort = ephemeralPort;
    this.requestedPort = requestedPort;
  }

  setExtensionMode(enabled: boolean): void {
    if (enabled === this.ephemeralPort) return;
    if (this.active || this.pending || this.recovering) this.stop();
    this.ephemeralPort = enabled;
  }

  private open(link: string, identity: string, port: number): Tunnel {
    const config: ForwardConfig = { mode: 'forward', link: link, identity: JSON.parse(identity) as Object, localPort: port };
    const result = JSON.parse(nativeBridge.tailcatStart(JSON.stringify(config))) as Started;
    const url = result.status?.localURL ?? '';
    if (!result.handle || !result.status?.listening || !loopbackPort(url) || (port > 0 && loopbackPort(url) !== port)) {
      if (result.handle) nativeBridge.tailcatStop(result.handle);
      throw new Error(result.error || 'Tailcat listener unavailable');
    }
    const tunnel: Tunnel = { handle: result.handle, url: url, link: link, identity: identity };
    return tunnel;
  }
  async prepare(address: string): Promise<string> {
    this.rollback();
    if (!address.startsWith('tailcat://')) return normalizeAddress(address);
    const generation = this.generation;
    const identity: string = this.active ? nativeBridge.tailcatIdentity() : await this.storage.getTailcatIdentity((): string => nativeBridge.tailcatIdentity());
    if (generation !== this.generation) throw new Error('Pairing cancelled');
    this.pending = this.open(address, identity, 0);
    return this.pending.url;
  }
  pendingIdentity(): string { return this.pending?.identity ?? ''; }
  ensureIdentity(): Promise<string> { return this.storage.getTailcatIdentity((): string => nativeBridge.tailcatIdentity()); }
  commit(): void {
    const pending = this.pending;
    this.pending = undefined;
    this.stop();
    this.active = pending;
  }
  rollback(): void { if (this.pending) nativeBridge.tailcatStop(this.pending.handle); this.pending = undefined; }
  stop(): void {
    this.generation++; this.rollback();
    if (!this.ephemeralPort) nativeBridge.vncBridgeStop();
    if (this.active?.handle) nativeBridge.tailcatStop(this.active.handle);
    this.active = undefined; this.recovering = undefined; this.wasReady = false; this.unhealthySince = 0; this.retryAt = 0; this.failures = 0;
    this.lastRouteKind = 'direct'; this.fallbackActive = false; this.publicOrigin = '';
  }
  private state(): NativeState {
    const empty: NativeState = {};
    return this.active?.handle ? JSON.parse(nativeBridge.tailcatStatus(this.active.handle)) as NativeState : empty;
  }
  routeKind(): string { return this.lastRouteKind; }
  bindRecord(record: ConnectionRecord): void {
    this.publicOrigin = publicFallback(record);
    this.lastRouteKind = hasTailcatRoute(record) && (record.preferTailcat !== false || !this.publicOrigin) ? 'tailcat' : 'direct';
    this.fallbackActive = false;
  }
  status(): TailcatTunnelStatus {
    const state = this.state();
    const value: TailcatTunnelStatus = { state: state.state ?? (this.active ? 'connecting' : 'direct'),
      healthy: !this.active || (!!state.listening && state.state === 'ready' && !state.error), listen: state.localURL ?? '',
      peer: state.peer ?? state.path ?? '', error: state.error ?? '', routeKind: this.lastRouteKind,
      fallbackActive: this.fallbackActive, publicOrigin: this.publicOrigin };
    return value;
  }
  noteTransportFailure(): void {
    if (!this.fallbackActive) {
      if (this.active) this.unhealthySince = 1;
      this.retryAt = 0;
    }
  }
  async ensure(record: ConnectionRecord): Promise<string> {
    const fallback = publicFallback(record);
    if (!hasTailcatRoute(record) || (record.preferTailcat === false && fallback)) {
      if (this.active || this.recovering) this.stop();
      this.publicOrigin = fallback; this.lastRouteKind = 'direct'; this.fallbackActive = false;
      return fallback || record.serverUrl;
    }
    this.publicOrigin = fallback;
    if (this.recovering) return this.recovering;
    const operation = this.selectRoute(record, fallback, this.generation);
    this.recovering = operation;
    try { return await operation; } finally { if (this.recovering === operation) this.recovering = undefined; }
  }

  private async selectRoute(record: ConnectionRecord, fallback: string, generation: number): Promise<string> {
    try {
      const origin = await this.recover(record);
      if (generation !== this.generation) throw new Error('Connection replaced');
      if (fallback) {
        while (true) {
          const state = this.state();
          if (state.state === 'ready' && state.listening && state.localURL === origin && !state.error) break;
          const remaining = this.unhealthySince + 3500 - Date.now();
          if (remaining <= 0 || this.fallbackActive) return this.selectPublicFallback(fallback);
          await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, Math.min(remaining, 150)); });
          if (generation !== this.generation) throw new Error('Connection replaced');
        }
        this.wasReady = true; this.unhealthySince = 0;
      }
      this.fallbackActive = false; this.lastRouteKind = 'tailcat';
      return origin;
    } catch (error) {
      if (!fallback || generation !== this.generation) throw error as Error;
      return this.selectPublicFallback(fallback);
    }
  }

  private selectPublicFallback(origin: string): string {
    this.lastRouteKind = 'public-fallback'; this.fallbackActive = true;
    return origin;
  }

  private async recover(record: ConnectionRecord): Promise<string> {
    const state = this.state();
    const now = Date.now();
    if (now < this.retryAt) throw new Error('Tailcat reconnecting');
    if (this.active && state.listening && state.localURL === this.active.url) {
      if (state.state === 'ready' && !state.error) { this.wasReady = true; this.unhealthySince = 0; return this.active.url; }
      if (!this.unhealthySince || now < this.unhealthySince) this.unhealthySince = now;
      if (now - this.unhealthySince < (this.wasReady ? 20000 : 45000)) return this.active.url;
    }
    const generation = this.generation;
    const identity = this.active?.identity ?? await this.ensureIdentity();
    if (generation !== this.generation) throw new Error('Connection replaced');
    const link = normalizeAddress(record.tailcatLink || (record.displayServer.startsWith('tailcat://') ? record.displayServer :
      'tailcat://connect/' + record.tailcatTarget + '?port=' + (record.tailcatPort || 8000)));
    const port = this.ephemeralPort ? this.requestedPort : loopbackPort(this.active?.url || record.serverUrl);
    if (this.active?.handle) nativeBridge.tailcatStop(this.active.handle);
    this.active = undefined;
    try {
      this.active = this.open(link, identity, port);
      this.unhealthySince = now; this.retryAt = 0; this.failures = 0;
      return this.active.url;
    } catch (error) {
      this.retryAt = now + Math.min(10000, 500 * Math.pow(2, this.failures++)); throw error as Error;
    }
  }
  viewerOrigin(record: ConnectionRecord, serverUrl: string): string {
    if (!nativeBridge || typeof nativeBridge.vncBridgeStatus !== 'function') {
      return serverUrl.replace(/\/+$/, '');
    }
    const config: BridgeConfig = { serverUrl: serverUrl, displayServer: record.displayServer, token: record.token,
      tailcat: this.lastRouteKind === 'tailcat', allowInsecure: record.allowInsecure };
    const running = JSON.parse(nativeBridge.vncBridgeStatus()) as BridgeInfo;
    const raw = JSON.stringify(config);
    const result = JSON.parse(running.running ? nativeBridge.vncBridgeUpdate(raw) : nativeBridge.vncBridgeStart(raw)) as BridgeInfo;
    const origin = result.vncOrigin ?? '';
    if (!result.ok || !loopbackPort(origin)) throw new Error(result.error || 'VNC bridge unavailable');
    return origin;
  }
}
