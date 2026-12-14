import { CoreLogger } from '../store/CoreLogger';
import { getActiveBundleName } from '../api/RokHostApi';
import { common } from '@kit.AbilityKit';
import { url } from '@kit.ArkTS';
import { http, mdns } from '@kit.NetworkKit';
import { DiscoveredHost, PairResult, ConnectionRecord } from '../types/RokTypes';
import { SecureStorage } from '../store/SecureStorage';
import { fields, str, messageOf } from '../api/Wire';
import { TailcatManager } from './TailcatManager';
import { normalizeAddress, normalizeOptionalTailcatLink } from './PairProtocol';
import { Endpoint, HostHttp } from './HostHttp';

interface PairRequest { deviceName: string; platform: string; clientKind: string; bundleId: string; clientDeviceId: string; password?: string; username?: string; pairingKey?: string; }

export class HostPairer {
  private readonly storage: SecureStorage;
  private readonly tunnel: TailcatManager;
  private discovery?: mdns.DiscoveryService;
  private pairing: boolean = false;
  constructor(storage: SecureStorage, tunnel: TailcatManager) { this.storage = storage; this.tunnel = tunnel; }

  async pair(address: string, secret: string, admin: boolean, name: string, insecure: boolean, username: string = ''): Promise<PairResult> {
    const result: PairResult = { ok: false };
    if (this.pairing) { result.error = 'Pairing already in progress'; return result; }
    this.pairing = true;
    try {
      const display = normalizeAddress(address);
      const base = await this.tunnel.prepare(display);
      const old = await this.storage.loadConnection();
      const endpoint: Endpoint = { origin: base, token: '', insecure: insecure };
      const client = new HostHttp(async (): Promise<Endpoint> => endpoint);
      const body: PairRequest = { deviceName: name.trim() || 'HarmonyOS', platform: 'desktop', clientKind: 'harmonyos',
        clientDeviceId: old.clientDeviceId, bundleId: getActiveBundleName() };
      if (admin) {
        body.password = secret;
        const account = (username ?? '').trim(); if (account) body.username = account;
      } else body.pairingKey = secret.trim().toUpperCase();
      const paired = fields(await client.json('/connect/pair', http.RequestMethod.POST, body, 20000));
      endpoint.token = str(paired['token']);
      if (!endpoint.token) throw new Error('Host did not issue a device credential');
      const verified = fields(await client.json('/connect/status'));
      if (verified['connected'] !== true) throw new Error('Host did not verify the pending connection');
      const publicOrigin = display.startsWith('tailcat://') ? '' : base;
      const link = publicOrigin ? normalizeOptionalTailcatLink(str(paired['tailcatLink']) || str(fields(verified['tailcat'])['link'])) : display;
      const tailcat = link ? url.URL.parseURL(link) : null;
      const record: ConnectionRecord = { serverUrl: base, displayServer: display, token: endpoint.token, tailcat: tailcat !== null,
        tailcatTarget: tailcat ? tailcat.pathname.slice(1) : '',
        tailcatPort: tailcat ? Number(tailcat.params.get('port')) || 8000 : 0, allowInsecure: insecure,
        publicServerUrl: publicOrigin, tailcatLink: link, preferTailcat: true, activeRouteKind: tailcat ? 'tailcat' : 'direct',
        deviceId: str(paired['deviceId']), clientDeviceId: old.clientDeviceId };
      const identity = this.tunnel.pendingIdentity();
      if (identity) await this.storage.write('encTailcatIdentity', identity);
      else if (tailcat) {
        try { await this.tunnel.ensureIdentity(); }
        catch (error) {
          if (!publicOrigin) throw error as Error;
          CoreLogger.warn('HostPairer', 'Tailcat identity unavailable', error as Error);
        }
      }
      await this.storage.saveConnection(record);
      this.tunnel.commit();
      result.ok = true; result.record = record;
    } catch (error) { this.tunnel.rollback(); result.error = messageOf(error as Error); }
    finally { this.pairing = false; }
    return result;
  }
  start(context: common.Context, onFound: (host: DiscoveredHost) => void): void {
    this.stop();
    const service = mdns.createDiscoveryService(context, '_rokbot._tcp');
    this.discovery = service;
    service.on('serviceFound', (info: mdns.LocalServiceInfo): void => {
      mdns.resolveLocalService(context, info).then((resolved: mdns.LocalServiceInfo): void => {
        if (this.discovery !== service) return;
        const host = resolved.host?.address ?? '';
        const port = resolved.port ?? 0;
        if (!host || !port) return;
        const url = 'http://' + (host.includes(':') ? '[' + host + ']' : host) + ':' + port;
        const value: DiscoveredHost = { name: resolved.serviceName || 'RokBot Host', url: url, host: host, port: port };
        onFound(value);
      }).catch((error: Error): void => CoreLogger.warn('HostPairer', 'start', error));
    });
    service.startSearchingMDNS();
  }
  stop(): void {
    const service = this.discovery; this.discovery = undefined;
    if (service) { try { service.off('serviceFound'); service.stopSearchingMDNS(); } catch (error) { CoreLogger.warn('HostPairer', 'stop', error as Error); } }
  }
}
