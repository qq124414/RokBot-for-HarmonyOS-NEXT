import { url } from '@kit.ArkTS';
import { QrPairPayload } from '../types/RokTypes';
import { fields, str, flag } from '../api/Wire';

export function loopbackPort(address: string): number {
  if (!/^http:\/\/127\.0\.0\.1:\d{1,5}\/?$/.test(address)) return 0;
  try { return Number(url.URL.parseURL(address).port || '80'); } catch { return 0; }
}
export function normalizeAddress(input: string): string {
  const value = input.trim();
  if (value.startsWith('tailcat://')) {
    const target = url.URL.parseURL(value);
    decodeURIComponent(target.pathname);
    const port = target.params.get('port') || '8000';
    if (!/^tailcat:\/\/connect\/tc[A-Za-z0-9._~%-]+(?:\?port=\d{1,5})?$/.test(value) || Number(port) < 1 || Number(port) > 65535) {
      throw new Error('Invalid Tailcat address');
    }
    return 'tailcat://connect' + target.pathname + '?port=' + port;
  }
  const direct = value.includes('://') ? value : 'http://' + value;
  if (!/^https?:\/\/(?:\[[0-9a-fA-F:.]+\]|[a-zA-Z0-9._-]+)(?::\d{1,5})?\/?$/.test(direct)) throw new Error('Invalid Host origin');
  const target = url.URL.parseURL(direct);
  if (!target.hostname || (target.port && (Number(target.port) < 1 || Number(target.port) > 65535))) throw new Error('Invalid Host origin');
  return direct.replace(/\/$/, '');
}
export function normalizeOptionalTailcatLink(raw: string): string {
  const value = raw.trim();
  const link = value.startsWith('tc') && /^tc[A-Za-z0-9_-]+$/.test(value) ? 'tailcat://connect/' + value : value;
  if (!/^tailcat:\/\/connect\/tc[A-Za-z0-9_-]+(?:\?port=\d{1,5})?$/.test(link)) return '';
  try { return normalizeAddress(link); } catch { return ''; }
}

export function parseQrPairPayload(raw: string): QrPairPayload | null {
  const text = raw.trim();
  const result: QrPairPayload = { server: '', pairingKey: '', allowInsecure: false, hostName: '' };
  try {
    if (text.startsWith('{')) {
      const item = fields(JSON.parse(text) as Object);
      result.server = str(item['server']); result.pairingKey = str(item['pairingKey']);
      result.hostName = str(item['hostName']); result.allowInsecure = flag(item['allowInsecure']);
    } else if (text.startsWith('rokbot-local://pair?')) {
      const target = url.URL.parseURL(text);
      decodeURIComponent(target.search);
      const params: url.URLParams = target.params;
      result.server = params.get('server') ?? ''; result.pairingKey = params.get('key') || params.get('pairingKey') || '';
      result.hostName = params.get('hostName') ?? ''; result.allowInsecure = /^(1|true)$/.test(params.get('allowInsecure') ?? '');
    } else if (/^https?:\/\//i.test(text)) {
      const target = url.URL.parseURL(text);
      if (/\/invite\/([A-Za-z0-9_-]+)/.test(target.pathname)) {
        result.server = target.origin; result.inviteUrl = text; result.allowInsecure = /^http:\/\//i.test(text);
      } else { result.server = text; }
    } else if (text.startsWith('tailcat://')) { result.server = text; } else { return null; }
    result.server = normalizeAddress(result.server);
    return result;
  } catch { return null; }
}
