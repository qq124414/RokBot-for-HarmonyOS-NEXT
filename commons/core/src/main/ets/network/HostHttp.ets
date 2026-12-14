import { CoreLogger } from '../store/CoreLogger';
import { http } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { fields, str } from '../api/Wire';

export interface Endpoint { origin: string; token: string; insecure: boolean; }
export type EndpointProvider = () => Promise<Endpoint>;

const sessions: Map<string, rcp.Session> = new Map<string, rcp.Session>();

/** One pooled session per Host origin, so requests and event streams share its connections. */
export function hostSession(endpoint: Endpoint): rcp.Session {
  const key = endpoint.origin + '|' + (endpoint.insecure ? '1' : '0');
  const pooled = sessions.get(key);
  if (pooled) return pooled;
  if (sessions.size >= 4) {
    for (const oldest of sessions.keys()) {
      const stale = sessions.get(oldest); sessions.delete(oldest);
      try { stale?.close(); } catch (error) { CoreLogger.warn('HostHttp', 'hostSession', error as Error); }
      break;
    }
  }
  const config: rcp.SessionConfiguration = { requestConfiguration: { transfer: { autoRedirect: false },
    security: { remoteValidation: endpoint.insecure ? 'skip' : 'system' } } };
  const created = rcp.createSession(config);
  sessions.set(key, created);
  return created;
}

export function closeHostSessions(): void {
  sessions.forEach((session: rcp.Session): void => {
    try { session.close(); } catch (error) { CoreLogger.warn('HostHttp', 'closeHostSessions', error as Error); }
  });
  sessions.clear();
}

export class HostError extends Error {
  code: number;
  readonly payload?: Record<string, Object>;
  constructor(code: number, detail: string, payload?: Record<string, Object>) {
    super(detail || 'Host HTTP ' + code); this.code = code; this.payload = payload;
  }
}
export function optionsFor(endpoint: Endpoint, method: http.RequestMethod, timeout: number, admin: string = '', inForeground: boolean = true): http.HttpRequestOptions {
  const headers: Record<string, string> = {};
  if (endpoint.token) headers['Authorization'] = 'Bearer ' + endpoint.token;
  if (admin) headers['X-RokBot-Admin-Password'] = admin;
  headers['Content-Type'] = 'application/json';
  headers['X-RokBot-Foreground'] = inForeground ? '1' : '0';
  const options: http.HttpRequestOptions = { method: method, header: headers, usingCache: false, maxRedirects: 0,
    remoteValidation: endpoint.insecure ? 'skip' : 'system', connectTimeout: Math.min(10000, timeout), readTimeout: timeout,
    expectDataType: http.HttpDataType.STRING, maxLimit: 64 * 1024 * 1024 };
  return options;
}
export async function request(endpoint: Endpoint, path: string, options: http.HttpRequestOptions, onNetworkError?: () => void): Promise<http.HttpResponse> {
  if (!/^\/(?!\/)/.test(path)) throw new Error('Expected a Host-relative path');
  try {
    const content = options.extraData !== undefined ? (options.extraData as rcp.RawDataContent) : undefined;
    const sent = new rcp.Request(endpoint.origin + path, String(options.method ?? 'GET'), (options.header ?? {}) as rcp.RequestHeaders, content);
    sent.configuration = {
      transfer: { autoRedirect: false, timeout: { connectMs: options.connectTimeout ?? 10000, transferMs: options.readTimeout ?? 30000 } },
      security: { remoteValidation: endpoint.insecure ? 'skip' : 'system' }
    };
    const reply = await hostSession(endpoint).fetch(sent);
    const binary = options.expectDataType === http.HttpDataType.ARRAY_BUFFER;
    const text = binary ? '' : (reply.toString() ?? '');
    if (reply.statusCode < 200 || reply.statusCode >= 300) {
      let payload: Record<string, Object> | undefined;
      try { payload = fields(JSON.parse(text || (reply.toString() ?? '')) as Object); } catch (error) { CoreLogger.warn('HostHttp', 'request', error as Error); }
      throw new HostError(reply.statusCode, str(payload?.['error']), payload);
    }
    const response: http.HttpResponse = {
      result: binary ? (reply.body ?? new ArrayBuffer(0)) : text,
      resultType: binary ? http.HttpDataType.ARRAY_BUFFER : http.HttpDataType.STRING,
      responseCode: reply.statusCode,
      header: (reply.headers ?? {}) as Object,
      cookies: '',
      performanceTiming: {} as http.PerformanceTiming
    };
    return response;
  } catch (error) {
    if (!(error instanceof HostError) || error.code === 502 || error.code === 503 || error.code === 504) onNetworkError?.();
    throw error as Error;
  }
}
export class HostHttp {
  readonly endpoint: EndpointProvider;
  onNetworkError?: () => void;
  private foreground: boolean = true;
  get inForeground(): boolean { return this.foreground; }
  setForeground(value: boolean): void { this.foreground = value; }
  closeSessions(): void { closeHostSessions(); }
  constructor(provider: EndpointProvider) { this.endpoint = provider; }
  async raw(path: string, method: http.RequestMethod, body?: Object, timeout: number = 30000, admin: string = '',
    binary: boolean = false, contentType: string = 'application/json'): Promise<http.HttpResponse> {
    const endpoint = await this.endpoint();
    const options = optionsFor(endpoint, method, timeout, admin, this.inForeground);
    (options.header as Record<string, string>)['Content-Type'] = contentType;
    if (body !== undefined) options.extraData = body instanceof ArrayBuffer ? body : JSON.stringify(body);
    if (binary) options.expectDataType = http.HttpDataType.ARRAY_BUFFER;
    return request(endpoint, path, options, this.onNetworkError);
  }
  async json(path: string, method: http.RequestMethod = http.RequestMethod.GET, body?: Object, timeout: number = 30000, admin: string = ''): Promise<Object> {
    const response = await this.raw(path, method, body, timeout, admin);
    const text = str(response.result);
    const empty: Record<string, Object> = {};
    return text ? JSON.parse(text) as Object : empty;
  }
  async getBinary(path: string): Promise<ArrayBuffer> {
    const response = await this.raw(path, http.RequestMethod.GET, undefined, 30000, '', true);
    return response.result as ArrayBuffer;
  }
  async postBinaryJson(path: string, body: ArrayBuffer): Promise<Object> {
    const response = await this.raw(path, http.RequestMethod.POST, body, 30000, '', false, 'application/octet-stream');
    return JSON.parse(str(response.result)) as Object;
  }
  async rpc(method: string, input?: Object): Promise<Object> {
    const empty: Record<string, Object> = {};
    return this.json('/api/' + method, http.RequestMethod.POST, input ?? empty);
  }
  async mobile(method: string, input?: Object): Promise<Object> {
    const empty: Record<string, Object> = {};
    return this.json('/local/mobile-rpc/' + method, http.RequestMethod.POST, input ?? empty);
  }
}
