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

  private ephemeralPort: boolean;

  constructor(storage: SecureStorage, ephemeralPort: boolean = false) {
    this.storage = storage;
    this.ephemeralPort = ephemeralPort;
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
  }
  private state(): NativeState {
    const empty: NativeState = {};
    return this.active?.handle ? JSON.parse(nativeBridge.tailcatStatus(this.active.handle)) as NativeState : empty;
  }
  status(): TailcatTunnelStatus {
    const state = this.state();
    const value: TailcatTunnelStatus = { state: state.state ?? (this.active ? 'connecting' : 'direct'),
      healthy: !this.active || (!!state.listening && state.state === 'ready' && !state.error), listen: state.localURL ?? '',
      peer: state.peer ?? state.path ?? '', error: state.error ?? '' };
    return value;
  }
  noteTransportFailure(): void {
    if (this.active) this.unhealthySince = 1;
    this.retryAt = 0;
  }
  async ensure(record: ConnectionRecord): Promise<string> {
    if (!record.tailcat) return record.serverUrl;
    if (this.recovering) return this.recovering;
    const operation = this.recover(record);
    this.recovering = operation;
    try { return await operation; } finally { if (this.recovering === operation) this.recovering = undefined; }
  }
  private async recover(record: ConnectionRecord): Promise<string> {
    const state = this.state();
    const now = Date.now();
    if (this.active && state.listening && state.localURL === this.active.url) {
      if (state.state === 'ready' && !state.error) { this.wasReady = true; this.unhealthySince = 0; return this.active.url; }
      if (!this.unhealthySince || now < this.unhealthySince) this.unhealthySince = now;
      if (now - this.unhealthySince < (this.wasReady ? 20000 : 45000)) return this.active.url;
    }
    if (now < this.retryAt) throw new Error('Tailcat reconnecting');
    const generation = this.generation;
    const identity = this.active?.identity ?? await this.storage.getTailcatIdentity((): string => nativeBridge.tailcatIdentity());
    if (generation !== this.generation) throw new Error('Connection replaced');
    const link = normalizeAddress(record.displayServer.startsWith('tailcat://') ? record.displayServer :
      'tailcat://connect/' + record.tailcatTarget + '?port=' + record.tailcatPort);
    const port = this.ephemeralPort ? 0 : loopbackPort(this.active?.url || record.serverUrl);
    if (this.active?.handle) { nativeBridge.tailcatStop(this.active.handle); this.active.handle = 0; }
    try {
      this.active = this.open(link, identity, port);
      this.unhealthySince = now; this.retryAt = 0; this.failures = 0;
      return this.active.url;
    } catch (error) {
      this.retryAt = now + Math.min(10000, 500 * Math.pow(2, this.failures++)); throw error as Error;
    }
  }
  viewerOrigin(record: ConnectionRecord, serverUrl: string): string {
    const config: BridgeConfig = { serverUrl: serverUrl, displayServer: record.displayServer, token: record.token,
      tailcat: record.tailcat, allowInsecure: record.allowInsecure };
    const running = JSON.parse(nativeBridge.vncBridgeStatus()) as BridgeInfo;
    const raw = JSON.stringify(config);
    const result = JSON.parse(running.running ? nativeBridge.vncBridgeUpdate(raw) : nativeBridge.vncBridgeStart(raw)) as BridgeInfo;
    const origin = result.vncOrigin ?? '';
    if (!result.ok || !loopbackPort(origin)) throw new Error(result.error || 'VNC bridge unavailable');
    return origin;
  }
}
