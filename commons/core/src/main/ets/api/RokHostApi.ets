import { CoreLogger } from '../store/CoreLogger';
import { url, util } from '@kit.ArkTS';
import { image } from '@kit.ImageKit';
import { i18n } from '@kit.LocalizationKit';
import { http } from '@kit.NetworkKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { AttachmentTextPreview, AutoApproveAuditItem, BotNotificationRule, CreateGroupDraft, CreateGroupResult, HostLocalStatus, MigrationJobReport, RealtimeStreamDelta, RokAgentSummary, SearchMatchItem, SearchResultBundle,
  SendPromptInput, SendPromptResult, SidebarSectionItem, TranscriptAttachment, TranscriptEntry, TranscriptWindowPage, UploadedAttachmentRef, UsageDashboardData, UserProfileData } from '../types/RokTypes';
import { GatewayFrame } from '../network/RokGatewayClient';
import { RokLocalStore } from '../store/RokLocalStore';
import { SecureStorage } from '../store/SecureStorage';
import { RokTaskPool } from '../concurrent/RokTaskPool';
import { atomicWriteAsync, extensionForMime, leafName, readChunk, readFile, removeFile, tempName } from '../store/LocalFiles';
import { SseFrame } from '../types/RokTypes';
import { HostHttp } from '../network/HostHttp';
import { agentSummary, applyTaskProgressFrame, attachmentBasename, attachmentMime, groupName, normalizeApprovalStatus, normalizeEntry, transcriptPage } from './ConversationProtocol';
import { Fields, argument, fields, flag, idBody, isList, list, messageOf, num, str, timestamp } from './Wire';
import { WorkspaceApi, accepted, parseForeverBoxStatusPayload } from './WorkspaceApi';
import { parseAutoApproveAuditList } from './BoxSpeedAuditProtocol';
import { humanizeTaskActivity, isBookkeepingActivity } from './TaskProgress';
import { parseModelReloadStatus, parseSidebarSections, parseUsageDashboardPayload, parseUserGranularPermissions, parseUserModelPolicy } from './TenantAndReloadProtocol';
import { downloadChunks, isTextAttachment, libraryError, libraryName, readTextPart, remotePosixPath, remotePosixPaths, rpcDataUrl, textPreview } from './AttachmentTransfer';

interface StagedFile { local: string; name: string; bytes: number; uploaded: Map<string, string>; }
interface Decision { entryId: string; method: string; }

function cardBody(agentId: string, entryId: string): Fields {
  const body = argument('agentId', agentId); body['entryId'] = entryId; return body;
}

function responseMime(header: Object): string {
  const headers = fields(header);
  for (const name of Object.keys(headers)) {
    if (name.toLowerCase() !== 'content-type') continue;
    const match = str(headers[name]).trim().match(/^[a-z0-9.+-]+\/[a-z0-9.+-]+/i);
    if (match) return match[0].toLowerCase();
  }
  return '';
}
function sniffMime(bytes: Uint8Array): string {
  if (bytes.byteLength >= 4 && typeof image?.createImageSource === 'function') {
    try {
      const buffer = bytes.buffer as ArrayBuffer;
      const imgSrc = image.createImageSource(bytes.byteLength === buffer.byteLength ? buffer :
        buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
      try {
        const mime = (imgSrc.getImageInfoSync()?.mimeType ?? '').split(';')[0].trim().toLowerCase();
        if (/^image\/[a-z0-9][a-z0-9.+-]*$/.test(mime)) return mime;
      } finally { imgSrc.release()?.catch((error: Error): void => CoreLogger.warn('RokHostApi', 'releaseImageSource', error)); }
    } catch {}
  }
  if (bytes[0] === 0xff && bytes[1] === 0xd8) return 'image/jpeg';
  if (bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) return 'image/webp';
  if (bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) return 'image/png';
  if (bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38) return 'image/gif';
  if (bytes[0] === 0x25 && bytes[1] === 0x50 && bytes[2] === 0x44 && bytes[3] === 0x46) return 'application/pdf';
  return '';
}
function avatarMime(header: Object, bytes: Uint8Array): string {
  const mime = responseMime(header);
  if (mime.startsWith('image/')) return mime;
  const sniffed = sniffMime(bytes);
  return sniffed.startsWith('image/') ? sniffed : 'image/png';
}

function createdId(raw: Object): string { const item = fields(raw); return str(fields(item['agent'])['id'], str(item['id'])); }
function searchPage(raw: Object, agentId: string): SearchResultBundle {
  const data = fields(raw); const coverage = fields(data['coverage']);
  const result: SearchResultBundle = { matches: [], coverageKind: str(coverage['kind'], flag(data['isComplete'], true) ? 'complete' : 'resumable'),
    nextBeforeSeq: num(data['nextBeforeSeq'] ?? coverage['nextBeforeSeq']) };
  for (const row of list(data['matches']).map(fields)) {
    const agent = fields(row['agent']); const entry = str(row['entryId'], str(row['messageId'])); const id = str(row['agentId'], str(agent['id'], agentId));
    const match: SearchMatchItem = { id: str(row['id'], id + ':' + entry), agentId: id, agentName: str(row['agentName'], str(agent['name'])), entryId: entry,
      title: str(row['title'], str(row['name'])), snippet: str(row['snippet'], str(row['text'])), role: str(row['role']), timestampMs: timestamp(row['timestampMs']),
      mediaUrl: str(row['mediaUrl'], str(row['url'])) }; result.matches.push(match);
  }
  return result;
}
let activeBundleName: string = 'dev.rokbot.local';

export function getActiveBundleName(): string { return activeBundleName; }
export function setActiveBundleName(bundleName: string): void {
  const name = bundleName.trim();
  if (name && !/[\s/?#@\\]/.test(name)) activeBundleName = name;
}
export function isLocalBundleFileUri(uri: string): boolean {
  const prefix = 'file://' + activeBundleName + '/';
  return uri.slice(0, prefix.length).toLowerCase() === prefix.toLowerCase();
}

const MEDIA_EXTS: Array<string> = ['.webp', '.png', '.jpg', '.gif', '.heif', '.heic', '.avif', '.svg', '.pdf', '.bin'];

export class RokHostApi {
  private readonly http: HostHttp;
  private readonly workspace: WorkspaceApi;
  private readonly local: RokLocalStore;
  private readonly secure: SecureStorage;
  private cacheDir: string = '';
  private mediaCacheDir: string = '';
  private decisions: Map<string, Decision> = new Map();
  private secretNames: Map<string, string> = new Map();
  private staged: Map<string, StagedFile> = new Map();
  private avatarCache: Map<string, string> = new Map();
  private attachmentCache: Map<string, string> = new Map();
  private avatarOwners: Map<string, Set<string>> = new Map();
  private avatarRevision: number = 0;
  private readonly mediaWrites: Set<Promise<void>> = new Set();
  private readonly httpOrigin: () => string;
  private readonly accountId: () => string;
  constructor(client: HostHttp, local: RokLocalStore, secure: SecureStorage, workspace: WorkspaceApi, httpOrigin: () => string = (): string => '',
    accountId: () => string = (): string => '') {
    this.accountId = accountId;
    this.workspace = workspace; this.http = client; this.local = local; this.secure = secure; this.httpOrigin = httpOrigin;
  }
  configurePaths(cacheDir: string, mediaDir: string): void {
    this.cacheDir = cacheDir;
    this.mediaCacheDir = mediaDir;
  }
  private async actionAccepted(method: string, body: Fields): Promise<boolean> {
    return accepted(await this.http.rpc(method, body));
  }
  private canUseBinaryUriCache(): boolean {
    return this.mediaCacheDir.length > 0 && typeof fileUri?.getUriFromPath === 'function';
  }
  private diskMediaStem(cacheKey: string): string {
    if (!this.mediaCacheDir || !cacheKey) return '';
    let h1 = 0x811c9dc5;
    let h2 = 5381;
    for (let i = 0; i < cacheKey.length; i++) {
      const ch = cacheKey.charCodeAt(i);
      h1 = Math.imul(h1 ^ ch, 0x01000193) >>> 0;
      h2 = (((h2 << 5) + h2) ^ ch) >>> 0;
    }
    return this.mediaCacheDir + '/m_' + h1.toString(16) + '_' + h2.toString(16) + '_' + String(cacheKey.length);
  }
  private async writeDiskMediaBytesAsync(cacheKey: string, bytes: Uint8Array, mime: string): Promise<string> {
    const stem = this.diskMediaStem(cacheKey);
    if (!stem || !this.canUseBinaryUriCache() || bytes.byteLength === 0 || bytes.byteLength > 20 * 1024 * 1024) return '';
    const ext = extensionForMime(mime);
    const filePath = stem + (MEDIA_EXTS.includes(ext) ? ext : '.bin');
    try {
      const write = atomicWriteAsync(filePath, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer);
      this.mediaWrites.add(write);
      try { await write; } finally { this.mediaWrites.delete(write); }
      removeFile(stem + '.b64');
      return fileUri.getUriFromPath(filePath);
    } catch (error) { CoreLogger.warn('RokHostApi', 'writeDiskMediaBytesAsync', error as Error);
      return '';
    }
  }
  private async materializeMediaValueAsync(cacheKey: string, value: string): Promise<string> {
    if (!value || isLocalBundleFileUri(value) || !this.canUseBinaryUriCache()) return value;
    const m = /^data:([^,]*),/i.exec(value);
    if (!m || value.length > 22 * 1024 * 1024) return value;
    const cache = this.attachmentCache;
    try {
      const header = m[1];
      const payload = value.slice(m[0].length);
      const mime = header.split(';')[0] || 'application/octet-stream';
      const bytes = /;base64$/i.test(header)
        ? await RokTaskPool.decodeBase64Async(payload)
        : new util.TextEncoder().encodeInto(decodeURIComponent(payload));
      if (cache !== this.attachmentCache) return '';
      const uri = await this.writeDiskMediaBytesAsync(cacheKey, bytes, mime);
      return uri.length > 0 ? uri : value;
    } catch (error) { CoreLogger.warn('RokHostApi', 'materializeMediaValueAsync', error as Error);
      return value;
    }
  }
  private readDiskMedia(cacheKey: string): string {
    const stem = this.diskMediaStem(cacheKey);
    if (!stem) return '';
    if (this.canUseBinaryUriCache()) {
      for (let i = 0; i < MEDIA_EXTS.length; i++) {
        const candidate = stem + MEDIA_EXTS[i];
        try {
          if (fileIo.accessSync(candidate) && fileIo.statSync(candidate).size > 0) {
            return fileUri.getUriFromPath(candidate);
          }
        } catch (error) { CoreLogger.warn('RokHostApi', 'readDiskMedia', error as Error); }
      }
    }
    const legacyB64 = stem + '.b64';
    try {
      if (!fileIo.accessSync(legacyB64)) return '';
      const buf = readFile(legacyB64, 8 * 1024 * 1024);
      if (buf.byteLength === 0) return '';
      const text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf));
      if (!/^data:/i.test(text)) return '';
      return text;
    } catch (error) { CoreLogger.warn('RokHostApi', 'readDiskMedia', error as Error);
      return '';
    }
  }
  private removeDiskMedia(cacheKey: string): void {
    const stem = this.diskMediaStem(cacheKey);
    if (!stem) return;
    for (let i = 0; i < MEDIA_EXTS.length; i++) {
      removeFile(stem + MEDIA_EXTS[i]);
    }
    removeFile(stem + '.b64');
  }
  async clearDiskMediaAll(): Promise<void> {
    if (!this.mediaCacheDir) return;
    await Promise.allSettled(Array.from(this.mediaWrites));
    try {
      const entries = fileIo.listFileSync(this.mediaCacheDir);
      for (let i = 0; i < entries.length; i++) {
        removeFile(this.mediaCacheDir + '/' + entries[i]);
      }
    } catch (error) { CoreLogger.warn('RokHostApi', 'clearDiskMediaAll', error as Error); }
  }
  resetHostState(): void {
    this.decisions.clear(); this.secretNames.clear();
    this.attachmentCache = new Map<string, string>();
    this.avatarRevision++; this.avatarCache.clear(); this.avatarOwners.clear();
    this.staged.forEach((item: StagedFile): void => removeFile(item.local)); this.staged.clear();
  }
  async getLocalStatus(): Promise<HostLocalStatus> {
    const accountId = this.accountId();
    const item = fields(await this.http.json('/local/status')); const hostVersion = item['hostVersion'];
    const role = str(item['role'], str(item['pairedWith']));
    const isAdmin = item['isAdmin'] !== undefined ? flag(item['isAdmin']) : role !== 'member';
    const canConfig = item['canConfigureModel'] !== undefined ? flag(item['canConfigureModel']) : role !== 'member';
    const scopeRaw = str(item['modelConfigScope']);
    const modelConfigScope = scopeRaw || (isAdmin ? 'host' : (canConfig ? 'member' : 'readonly'));
    const result: HostLocalStatus = { ok: flag(item['ok']), connected: flag(item['ok']), needsModel: flag(item['needsModel']), hostName: str(item['hostName']),
      version: str(hostVersion, str(fields(hostVersion)['version'])), role: role, userId: str(item['userId']),
      isAdmin: isAdmin, canConfigureModel: canConfig, modelConfigScope: modelConfigScope,
      hostConfigReadOnly: flag(item['hostConfigReadOnly']) || role === 'member' };
    result.permissions = parseUserGranularPermissions(item['permissions'], result.isAdmin === true);
    result.modelPolicy = parseUserModelPolicy(item['modelPolicy']);
    result.reload = parseModelReloadStatus(item['reload']);
    await this.updateAccountMeta(accountId, result.hostName, str(item['userName'], str(item['displayName'])), result.userId ?? '', result.role);
    return result;
  }

  private async updateAccountMeta(accountId: string, hostName: string, userName: string, userId: string, role: string): Promise<void> {
    if (!accountId || accountId !== this.accountId() || accountId !== this.secure.activeAccountId()) return;
    try { await this.secure.updateActiveAccountMeta(hostName, userName, userId, role); }
    catch (error) { CoreLogger.warn('RokHostApi', 'account metadata', error as Error); }
  }

  async getSidebarSections(): Promise<Array<SidebarSectionItem>> {
    const accountId = this.accountId();
    if (!accountId) return [];
    const key = 'sidebar_sections_' + accountId;
    let sections: Array<SidebarSectionItem>;
    try {
      const res = fields(await this.http.rpc('getHostSettings'));
      sections = parseSidebarSections(res['sidebarSections']);
    } catch {
      const cached = await this.secure.read(key);
      return cached && this.accountId() === accountId ? parseSidebarSections(JSON.parse(cached) as Object) : [];
    }
    if (this.accountId() !== accountId) return [];
    try { await this.secure.write(key, JSON.stringify(sections)); }
    catch (error) { CoreLogger.warn('RokHostApi', 'cache sidebar', error as Error); }
    return this.accountId() === accountId ? sections : [];
  }

  async saveSidebarSections(sections: Array<SidebarSectionItem>): Promise<boolean> {
    const accountId = this.accountId();
    if (!accountId) return false;
    try {
      const serialized = parseSidebarSections(sections);
      await this.secure.write('sidebar_sections_' + accountId, JSON.stringify(serialized));
      if (this.accountId() !== accountId) return false;
      await this.http.rpc('setHostSettings', argument('sidebarSections', serialized));
      return this.accountId() === accountId;
    } catch { return false; }
  }
  async changeAccountPassword(currentPassword: string, newPassword: string): Promise<boolean> {
    const body = argument('currentPassword', currentPassword);
    body['newPassword'] = newPassword;
    return accepted(await this.http.json('/local/account/password', http.RequestMethod.POST, body));
  }
  private evictAvatar(key: string): void {
    this.avatarCache.delete(key); this.avatarOwners.delete(key); this.removeDiskMedia('av:' + key);
  }
  private async hydrateAvatar(agent: RokAgentSummary, scope: string, revision: number, allowFetch: boolean = true): Promise<void> {
    if (scope !== this.local.scope || revision !== this.avatarRevision || agent.avatarDataUrl.length > 0 || !/^\/(?!\/)/.test(agent.avatarUrl)) return;
    const key = scope + ':' + agent.avatarUrl;
    const cached = this.avatarCache.get(key);
    if (cached) { this.avatarOwners.get(key)?.add(agent.id); agent.avatarDataUrl = cached; return; }
    const diskCached = this.readDiskMedia('av:' + key);
    if (diskCached) {
      let owners = this.avatarOwners.get(key);
      if (!owners) { owners = new Set<string>(); this.avatarOwners.set(key, owners); }
      owners.add(agent.id);
      this.avatarCache.set(key, diskCached);
      agent.avatarDataUrl = diskCached;
      return;
    }
    if (!allowFetch || !this.http.raw) return;
    try {
      const response = await this.http.raw(agent.avatarUrl, http.RequestMethod.GET, undefined, 15000, '', true);
      if (scope !== this.local.scope || revision !== this.avatarRevision) return;
      const result = response.result;
      if (!(result instanceof ArrayBuffer) && !(result instanceof Uint8Array)) return;
      const bytes = result instanceof Uint8Array ? result : new Uint8Array(result);
      if (bytes.length === 0) return;
      const mime = avatarMime(response.header, bytes);
      const binUri = await this.writeDiskMediaBytesAsync('av:' + key, bytes, mime);
      const value = binUri.length > 0
        ? binUri
        : ('data:' + mime + ';base64,' + await RokTaskPool.encodeBase64Async(bytes));
      if (scope !== this.local.scope || revision !== this.avatarRevision) return;
      agent.avatarDataUrl = value;
      let owners = this.avatarOwners.get(key);
      if (!owners) {
        if (this.avatarCache.size >= 128) {
          for (const oldest of this.avatarCache.keys()) { this.evictAvatar(oldest); break; }
        }
        owners = new Set<string>(); this.avatarOwners.set(key, owners);
      }
      owners.add(agent.id); this.avatarCache.set(key, agent.avatarDataUrl);
    } catch (error) { CoreLogger.warn('RokHostApi', 'hydrateAvatar', error as Error); }
  }
  hydrateCachedAgentsMedia(agents: Array<RokAgentSummary>): void {
    const scope = this.local.scope;
    const revision = this.avatarRevision;
    for (let i = 0; i < agents.length; i++) {
      void this.hydrateAvatar(agents[i], scope, revision, false);
    }
  }
  async listAgents(): Promise<Array<RokAgentSummary>> {
    const scope = this.local.scope; const revision = this.avatarRevision;
    const raw = await this.http.rpc('listAgents'); const rows = Array.isArray(raw) ? raw : fields(raw)['agents'];
    if (!Array.isArray(rows)) throw new Error('Invalid Host roster');
    const agents = list(rows).filter((row: Object): boolean => !flag(fields(row)['isHiddenFromSidebar'])).map(agentSummary);
    if (scope === this.local.scope) await this.local.saveCachedAgents(agents);
    await Promise.all(agents.map((agent: RokAgentSummary): Promise<void> => this.hydrateAvatar(agent, scope, revision)));
    return agents;
  }
  async loadCachedAgents(): Promise<Array<RokAgentSummary>> {
    const list = await this.local.loadCachedAgents();
    this.hydrateCachedAgentsMedia(list);
    return list;
  }
  async saveCachedAgents(agents: Array<RokAgentSummary>): Promise<void> { await this.local.saveCachedAgents(agents); }
  async activateAgentSession(agentId: string): Promise<void> {
    if (!agentId.trim()) return;
    try { await this.http.rpc('openAgent', idBody(agentId)); } catch (error) { CoreLogger.warn('RokHostApi', 'activateAgentSession', error as Error); }
  }
  async markAgentRead(agentId: string): Promise<void> {
    if (!agentId.trim()) return;
    const body = idBody(agentId); body['agentId'] = agentId;
    try { await this.http.rpc('markAgentViewed', body); } catch (error) { CoreLogger.warn('RokHostApi', 'markAgentRead', error as Error); }
    try { await this.http.rpc('markAgentRead', body); } catch (error) { CoreLogger.warn('RokHostApi', 'markAgentRead', error as Error); }
  }
  async fetchAuthenticatedBinary(rawUrlOrPath: string): Promise<ArrayBuffer> {
    if ((!/^\/(?!\/)/.test(rawUrlOrPath) && !/^https?:\/\//i.test(rawUrlOrPath)) || /[\\\u0000-\u001f\u007f]/.test(rawUrlOrPath)) {
      throw new Error('Expected an HTTP(S) Host URL or Host-relative path');
    }
    const endpoint = await this.http.endpoint();
    const target = url.URL.parseURL(rawUrlOrPath, endpoint.origin);
    const origin = target.origin.toLowerCase();
    if (origin !== url.URL.parseURL(endpoint.origin).origin.toLowerCase()) {
      const display = (await this.secure.loadConnection()).displayServer;
      if (!/^https?:\/\//i.test(display) || origin !== url.URL.parseURL(display).origin.toLowerCase()) throw new Error('Foreign Host origin');
    }
    const path = (target.pathname || '/') + target.search;
    if (!/^\/(?!\/)/.test(path)) throw new Error('Expected a Host-relative path');
    const response = await this.http.raw(path, http.RequestMethod.GET, undefined, 30000, '', true);
    const bytes = response.result;
    if (!(bytes instanceof ArrayBuffer) || bytes.byteLength === 0) throw new Error('Empty or invalid binary response');
    return bytes;
  }
  private async binaryAttachment(path: string, name: string, diskCacheKey: string = ''): Promise<string> {
    const cache = this.attachmentCache;
    const response = await this.http.raw(path, http.RequestMethod.GET, undefined, 45000, '', true);
    if (cache !== this.attachmentCache) return '';
    const result = response.result;
    if (!(result instanceof ArrayBuffer) && !(result instanceof Uint8Array)) return '';
    const bytes = result instanceof Uint8Array ? result : new Uint8Array(result);
    const header = responseMime(response.header);
    const mime = header && header !== 'application/octet-stream' ? header : sniffMime(bytes) || attachmentMime(name) || 'application/octet-stream';
    if (diskCacheKey.length > 0) {
      const binUri = await this.writeDiskMediaBytesAsync(diskCacheKey, bytes, mime);
      if (binUri.length > 0) return binUri;
    }
    return 'data:' + mime + ';base64,' + await RokTaskPool.encodeBase64Async(bytes);
  }
  private attachmentGuard(): () => void {
    const cache = this.attachmentCache; const scope = this.local.scope;
    return (): void => { if (scope !== this.local.scope || cache !== this.attachmentCache) throw new Error('Connection replaced'); };
  }
  private storeAttachmentCacheEntry(scope: string, agentId: string, rawRef: string, dataUrl: string): string {
    const trimmed = rawRef.trim();
    if (!trimmed || (!/^data:/i.test(dataUrl) && !isLocalBundleFileUri(dataUrl))) return dataUrl;
    const key = scope + ':' + agentId + ':' + trimmed;
    if (this.attachmentCache.size >= 96 && !this.attachmentCache.has(key)) {
      for (const oldest of this.attachmentCache.keys()) { this.attachmentCache.delete(oldest); break; }
    }
    this.attachmentCache.set(key, dataUrl);
    return dataUrl;
  }
  peekAttachmentDataUrl(rawUrlOrPath: string, agentId: string): string {
    const raw = (rawUrlOrPath ?? '').trim();
    if (!raw || /^data:/i.test(raw) || isLocalBundleFileUri(raw)) return raw;
    const key = this.local.scope + ':' + agentId + ':' + raw;
    const memHit = this.attachmentCache.get(key);
    if (memHit) return memHit;
    const diskHit = this.readDiskMedia('att:' + key);
    if (diskHit) {
      if (this.attachmentCache.size >= 96 && !this.attachmentCache.has(key)) {
        for (const oldest of this.attachmentCache.keys()) { this.attachmentCache.delete(oldest); break; }
      }
      this.attachmentCache.set(key, diskHit);
      return diskHit;
    }
    return '';
  }
  async resolveAttachmentDataUrl(rawUrlOrPath: string, agentId: string): Promise<string> {
    const raw = rawUrlOrPath.trim();
    if (!raw || /^data:/i.test(raw) || isLocalBundleFileUri(raw)) return raw;
    const scope = this.local.scope; const cache = this.attachmentCache;
    const existingHit = this.peekAttachmentDataUrl(raw, agentId);
    if (existingHit) return existingHit;
    const name = attachmentBasename(raw); let dataUrl: string = '';
    const relative = /^\/(?!\/)/.test(raw);
    const pathOnHost = remotePosixPath(raw); const check = this.attachmentGuard();
    const diskKey = 'att:' + scope + ':' + agentId + ':' + raw;
    try {
      if (pathOnHost) {
        const url = relative ? 'file://' + raw : raw;
        if (relative || /^file:\/\//i.test(raw)) try {
          const reply = await this.http.json('/connect/attachment', http.RequestMethod.POST, argument('url', url), 45000);
          dataUrl = str(fields(reply)['dataUrl']);
        } catch (error) { CoreLogger.warn('RokHostApi', 'resolveAttachmentDataUrl', error as Error); }
        check();
        if (!/^data:/i.test(dataUrl) && !isLocalBundleFileUri(dataUrl)) {
          try { dataUrl = await rpcDataUrl(this.http, agentId, pathOnHost, check); } catch (error) { CoreLogger.warn('RokHostApi', 'resolveAttachmentDataUrl', error as Error); }
        }
        check();
        if (!/^data:/i.test(dataUrl) && !isLocalBundleFileUri(dataUrl) && agentId && name) {
          dataUrl = await this.binaryAttachment('/local/files/content?agentId=' + encodeURIComponent(agentId) + '&name=' + encodeURIComponent(name), name, diskKey);
        }
      } else {
        if (relative && !/^\/(avatars|local|api|canvas|connect|vnc)\//.test(raw)) return '';
        let path = raw;
        if (!relative) {
          if (!/^https?:\/\//i.test(raw)) return '';
          const origin = this.httpOrigin() || (await this.http.endpoint()).origin.replace(/\/+$/, '');
          if (!origin || !raw.startsWith(origin + '/')) return '';
          path = raw.slice(origin.length);
        }
        if (!/^\/(?!\/)/.test(path) || scope !== this.local.scope || cache !== this.attachmentCache) return '';
        dataUrl = await this.binaryAttachment(path, name, diskKey);
      }
    } catch (error) { CoreLogger.warn('RokHostApi', 'resolveAttachmentDataUrl', error as Error); return ''; }
    if ((!/^data:/i.test(dataUrl) && !isLocalBundleFileUri(dataUrl)) || scope !== this.local.scope || cache !== this.attachmentCache) return '';
    const stored = await this.materializeMediaValueAsync(diskKey, dataUrl);
    if (scope !== this.local.scope || cache !== this.attachmentCache) return '';
    return this.storeAttachmentCacheEntry(scope, agentId, raw, stored);
  }
  private async cacheInlineAttachment(ref: TranscriptAttachment, scope: string, agentId: string): Promise<void> {
    const path = ref.path || ref.sourcePath;
    if (!path) return;
    const cache = this.attachmentCache;
    const value = await this.materializeMediaValueAsync('att:' + scope + ':' + agentId + ':' + path, ref.url);
    if (scope !== this.local.scope || cache !== this.attachmentCache) return;
    if (ref.path) this.storeAttachmentCacheEntry(scope, agentId, ref.path, value);
    if (ref.sourcePath) this.storeAttachmentCacheEntry(scope, agentId, ref.sourcePath, value);
  }
  private async hydrateAttachment(ref: TranscriptAttachment, agentId: string): Promise<void> {
    try {
      const primaryRef = ref.url || ref.path || ref.sourcePath || ref.name;
      const resolved = await this.resolveAttachmentDataUrl(primaryRef, agentId);
      if (resolved) {
        if (!ref.path && ref.url && !/^data:/i.test(ref.url) && !isLocalBundleFileUri(ref.url)) ref.path = ref.url;
        if (ref.path && !/^data:/i.test(ref.path) && !isLocalBundleFileUri(ref.path)) this.storeAttachmentCacheEntry(this.local.scope, agentId, ref.path, resolved);
        if (ref.sourcePath && !/^data:/i.test(ref.sourcePath) && !isLocalBundleFileUri(ref.sourcePath)) this.storeAttachmentCacheEntry(this.local.scope, agentId, ref.sourcePath, resolved);
        if (isLocalBundleFileUri(resolved)) {
          ref.localUri = resolved;
        }
        ref.url = resolved;
      }
    } catch (error) { CoreLogger.warn('RokHostApi', 'hydrateAttachment', error as Error); }
  }
  async downloadMessageAttachmentToTemp(agentId: string, attachment: TranscriptAttachment): Promise<string> {
    const check = this.attachmentGuard();
    const attUrl = attachment.url ?? '';
    const attPath = attachment.path ?? '';
    const attSourcePath = attachment.sourcePath ?? '';
    const attName = attachment.name ?? '';
    const attMime = attachment.mimeType ?? '';
    const rawRefs: Array<string> = [
      attUrl,
      attPath,
      attSourcePath
    ];
    const primaryRaw = attUrl || attPath || attSourcePath;
    const candidatePaths = remotePosixPaths(attachment);
    const primaryPath = candidatePaths.length > 0 ? candidatePaths[0] : '';
    const inferredMime = attMime || attachmentMime(attName) || attachmentMime(primaryPath) || attachmentMime(primaryRaw);
    const name = leafName(attName || attachmentBasename(primaryPath || attPath || attSourcePath || primaryRaw) || 'attachment');
    const targetDir = this.workspace.stagingDirectory();

    let resolvedDataUrl = (/^data:/i.test(attUrl) || isLocalBundleFileUri(attUrl)) ? attUrl : '';
    if (!resolvedDataUrl) {
      for (let i = 0; i < rawRefs.length; i++) {
        const hit = this.peekAttachmentDataUrl(rawRefs[i], agentId);
        if (hit) {
          resolvedDataUrl = hit;
          break;
        }
      }
    }
    if (!resolvedDataUrl && (inferredMime.startsWith('image/') || [primaryRaw, name, primaryPath].some((item: string): boolean => attachmentMime(item).startsWith('image/')))) {
      for (let i = 0; i < rawRefs.length; i++) {
        const candidateRef = rawRefs[i].trim();
        if (!candidateRef) continue;
        resolvedDataUrl = await this.resolveAttachmentDataUrl(candidateRef, agentId);
        check();
        if (resolvedDataUrl) break;
      }
    }
    if (isLocalBundleFileUri(resolvedDataUrl)) {
      try {
        const parsed = new fileUri.FileUri(resolvedDataUrl);
        if (parsed.path && parsed.path.length > 0) {
          const dest = tempName(targetDir, name, inferredMime);
          await fileIo.copyFile(parsed.path, dest);
          return dest;
        }
      } catch (error) { CoreLogger.warn('RokHostApi', 'downloadMessageAttachmentToTemp', error as Error); }
    }
    const inlineMatch = /^data:([^,]*),/i.exec(resolvedDataUrl);
    if (inlineMatch) {
      const headerPart = inlineMatch[1];
      const payloadPart = resolvedDataUrl.slice(inlineMatch[0].length);
      const dataMime = headerPart.split(';')[0] || inferredMime;
      const bytes = /;base64$/i.test(headerPart)
        ? await RokTaskPool.decodeBase64Async(payloadPart)
        : new util.TextEncoder().encodeInto(decodeURIComponent(payloadPart));
      const dest = tempName(targetDir, name, dataMime);
      await atomicWriteAsync(dest, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer);
      return dest;
    }
    let failure: string = '';
    if (candidatePaths.length > 0) {
      for (let i = 0; i < candidatePaths.length; i++) {
        const candidate = candidatePaths[i];
        if (isTextAttachment(name, inferredMime) || isTextAttachment(candidate, attachmentMime(candidate))) {
          try {
            const part = await readTextPart(this.http, agentId, candidate, attachment, check); check();
            if (part && !part.truncated) {
              const dest = tempName(targetDir, name, inferredMime || attachmentMime(candidate));
              await atomicWriteAsync(dest, part.bytes.buffer as ArrayBuffer); return dest;
            }
          } catch (error) { check(); if (!failure) failure = messageOf(error as Error); }
        }
        try {
          return await downloadChunks(this.http, agentId, candidate, targetDir, name, check, inferredMime);
        } catch (error) {
          check(); if (!failure) failure = messageOf(error as Error);
        }
      }
    }
    check();
    if (!agentId) throw new Error(failure || 'Missing attachment agent');
    try { return await this.workspace.downloadLibraryFileToTemp(agentId, libraryName(attachment), name); }
    catch (error) { check(); throw libraryError(error as Error, failure); }
  }
  async readAttachmentTextPreview(agentId: string, attachment: TranscriptAttachment): Promise<AttachmentTextPreview> {
    return textPreview(this.http, agentId, attachment, this.attachmentGuard());
  }
  private realtimeAgent(raw: Object): RokAgentSummary {
    const agent = agentSummary(raw);
    void this.hydrateAvatar(agent, this.local.scope, this.avatarRevision, agent.avatarUrl.startsWith('/avatars/'));
    return agent;
  }
  private approvalMethodForType(type: string): string {
    if (type === 'auto-review-approval' || type === 'meeting-join-consent') return 'resolveAutoReviewApproval';
    if (type === 'local-tool-permission') return 'resolveLocalToolPermission';
    if (type === 'cookie-origin-approval') return 'resolveCookieOriginApproval';
    if (type === 'virtual-card-approval') return 'resolveVirtualCardApproval';
    if (type === 'publish-approval') return 'resolvePublishApproval';
    if (type === 'connector-grant') return 'resolveConnectorGrant';
    return '';
  }
  private recordDecision(raw: Object, agentId: string): void {
    const row = fields(raw); const entry = fields(row['entry'] ?? row); const msg = fields(entry['message']); const type = str(msg['type'], str(entry['type']));
    const method = this.approvalMethodForType(type);
    if (!method) return;
    const meta = fields(msg['approval'] ?? msg['ask'] ?? msg);
    const requestId = str(meta['requestId'] ?? entry['requestId']);
    const decision: Decision = { entryId: str(entry['id']), method: method };
    if (requestId) this.decisions.set(agentId + ':' + requestId, decision);
  }
  async listAutoApproveAudit(limit: number): Promise<Array<AutoApproveAuditItem>> {
    const clamped = Number.isNaN(limit) ? 100 : Math.max(1, Math.min(500, Math.floor(limit)));
    try { return parseAutoApproveAuditList(await this.http.json('/local/auto-approve-audit?limit=' + clamped)); }
    catch { return []; }
  }

  private realtimeEntry(raw: Object, agentId: string, origin: string): TranscriptEntry | null {
    const entry = normalizeEntry(raw, agentId, origin);
    this.recordDecision(raw, agentId);
    if (entry) this.rememberSecret(entry);
    return entry;
  }
  private rememberSecret(entry: TranscriptEntry): void {
    const key = JSON.stringify([entry.agentId, entry.id]);
    if (entry.cardKind === 'secret-request' && entry.secretName && !entry.secretProvided) this.secretNames.set(key, entry.secretName);
    else this.secretNames.delete(key);
  }
  parseRealtimeFrame(frame: SseFrame): RealtimeStreamDelta {
    const delta: RealtimeStreamDelta = { kind: 'other', agentId: frame.agentId, entry: null, entries: [], removedEntryId: '',
      agents: [], upsertedAgent: null, activityPhase: '', isRunning: false, hasRunningFlag: false };
    let data: Fields;
    try { data = (frame as GatewayFrame).parsed ?? fields(JSON.parse(frame.rawJson) as Object); }
    catch {
      CoreLogger.warn('RokHostApi', 'parseRealtimeFrame', 'Invalid JSON');
      const empty: Fields = {};
      applyTaskProgressFrame(frame, empty, empty, delta);
      return delta;
    }
    const channel = str(data['channel']) || frame.channel; const payload = fields(data['payload']);
    const agentId = str(payload['agentId']) || str(fields(payload['entry'])['agentId']) || str(fields(payload['update'])['agentId']) ||
      str(payload['sessionId']) || str(payload['activeAgentId']) || frame.agentId;
    delta.agentId = agentId;
    if (applyTaskProgressFrame(frame, data, payload, delta)) return delta;
    if (channel === 'transcript') {
      const type = str(payload['type']); const entry = payload['entry'];
      if (type === 'snapshot' && isList(payload['entries'])) {
        const origin = this.httpOrigin();
        for (const row of list(payload['entries'])) {
          const normalized = this.realtimeEntry(row, agentId, origin); if (normalized) delta.entries.push(normalized);
        }
        delta.kind = 'transcript_snapshot';
      } else if ((type === 'appended' || type === 'updated') && entry !== null && typeof entry === 'object' && !isList(entry)) {
        delta.entry = this.realtimeEntry(entry, agentId, this.httpOrigin());
        if (delta.entry) delta.kind = type === 'appended' ? 'transcript_appended' : 'transcript_updated';
      } else if (type === 'removed') {
        delta.removedEntryId = str(payload['id'], str(fields(entry)['id'])); delta.kind = 'transcript_removed';
      } else if (type === 'cleared') {
        delta.kind = 'transcript_cleared';
      } else if (!entry) {
        const update = fields(payload['update']);
        const updateType = str(update['type']);
        if (updateType === 'send-message' && update['message'] && str(update['id'])) {
          delta.entry = this.realtimeEntry(update, agentId, this.httpOrigin()); if (delta.entry) delta.kind = 'transcript_appended';
        } else if (updateType === 'auto-review-status' || updateType === 'local-tool-permission-status' || updateType === 'cookie-origin-approval-status') {
          const patch = fields(update['patch']);
          const rawStatus = str(update['status'], str(patch['status'], str(fields(patch['approval'])['status'])));
          const statusVal = normalizeApprovalStatus(rawStatus);
          const targetEntryId = str(update['entryId'], str(update['id']));
          const targetReqId = str(update['requestId'], str(patch['requestId']));
          if ((targetEntryId || targetReqId) && statusVal) {
            delta.kind = 'approval_status_updated';
            delta.statusUpdateEntryId = targetEntryId;
            delta.statusUpdateRequestId = targetReqId;
            delta.statusUpdateValue = statusVal;
          }
        } else {
          // Route live inline tool-call transcript updates straight into the chat thinking bubble.
          const toolName = str(update['toolName']) || str(update['name']);
          if (toolName && !isBookkeepingActivity(toolName)) {
            const args = fields(update['args']);
            const input = fields(update['input']);
            const detail = str(update['command']) || str(args['command']) || str(input['command']) ||
              str(update['path']) || str(args['path']) || str(input['path']) ||
              str(update['query']) || str(args['query']) || str(input['query']) ||
              str(update['label']) || str(update['title']) || str(update['description']);
            const rawLine = detail ? `${toolName}: ${detail}` : toolName;
            const label = humanizeTaskActivity(rawLine, true);
            if (label) {
              delta.kind = 'agent_activity';
              delta.activityPhase = 'working';
              delta.activityLabel = label;
              delta.hasRunningFlag = true;
              delta.isRunning = true;
            }
          } else if (updateType === 'status' || updateType === 'progress' || updateType === 'activity') {
            const text = str(update['label']) || str(update['message']) || str(update['text']) || str(update['status']);
            if (text && !isBookkeepingActivity(text)) {
              const label = humanizeTaskActivity(text, true);
              if (label) {
                delta.kind = 'agent_activity';
                delta.activityPhase = 'working';
                delta.activityLabel = label;
                delta.hasRunningFlag = true;
                delta.isRunning = true;
              }
            }
          }
        }
      }
    } else if (channel === 'agents' && isList(payload['agents'])) {
      delta.agents = list(payload['agents']).filter((row: Object): boolean => !flag(fields(row)['isHiddenFromSidebar']))
        .map((row: Object): RokAgentSummary => this.realtimeAgent(row));
      delta.kind = 'agents_snapshot';
    } else if (channel === 'agent-upserted') {
      const raw = payload['agent'];
      if (raw === null || typeof raw !== 'object' || isList(raw) || flag(fields(raw)['isHiddenFromSidebar'])) return delta;
      const agent = this.realtimeAgent(raw);
      delta.kind = 'agent_upserted'; delta.agentId = agent.id; delta.upsertedAgent = agent;
      delta.isRunning = agent.running; delta.hasRunningFlag = fields(raw)['isRunning'] !== undefined;
    } else if (channel === 'forever-box') {
      const box = parseForeverBoxStatusPayload(payload);
      delta.agentId = str(payload['agentId']) || str(payload['id']) || frame.agentId;
      delta.kind = 'forever_box_updated'; delta.boxStatus = box;
    } else if (channel === 'agent-activity') {
      const live = fields(payload['live']);
      const activity = fields(live['activity']); const outer = fields(payload['activity']);
      delta.kind = 'agent_activity'; delta.activityPhase = str(live['kind']) || str(payload['phase']) || str(payload['state']) ||
        str(activity['kind']) || str(outer['kind']) || str(live['phase']) || str(live['state']) || str(live['status'], payload['live'] === null ? 'idle' : '');
      delta.activityLabel = str(live['label']) || str(live['toolName']) || str(live['summary']) || str(activity['toolName']) || str(outer['toolName']);
      delta.hasRunningFlag = payload['live'] !== undefined || !!delta.activityPhase;
      delta.isRunning = delta.hasRunningFlag && payload['live'] !== null && delta.activityPhase !== 'idle';
    } else if (channel === 'server-turn-failed' || channel === 'tray-errors' || channel === 'tray-error') {
      const notice = fields(payload['notice'] ?? payload['error'] ?? payload);
      delta.agentId = str(notice['agentId']) || agentId;
      delta.kind = 'agent_activity'; delta.activityPhase = 'failed'; delta.hasRunningFlag = true; delta.isRunning = false;
      delta.errorTitle = str(notice['title']); delta.errorDetail = str(notice['detail'], str(notice['message'], str(notice['error'])));
      delta.errorKind = str(notice['errorKind'], str(notice['titleKind']));
    }
    return delta;
  }
  async getTranscriptWindow(agentId: string, limit: number, beforeSeq: number): Promise<TranscriptWindowPage> {
    const scope = this.local.scope; const cache = this.attachmentCache; const body = idBody(agentId); body['limit'] = Math.max(1, Math.min(500, limit));
    if (beforeSeq > 0) body['beforeSeq'] = beforeSeq;
    const endpoint = await this.http.endpoint(); const raw = await this.http.rpc('getAgentTranscriptWindow', body);
    const page = transcriptPage(raw, agentId, endpoint.origin);
    if (scope !== this.local.scope || cache !== this.attachmentCache) throw new Error('Connection replaced');
    for (const row of list(fields(raw)['entries'])) this.recordDecision(row, agentId);
    const hydration: Array<Promise<void>> = [];
    for (const entry of page.entries) {
      this.rememberSecret(entry);
      for (const ref of entry.attachments) {
        if (ref.mimeType.startsWith('image/') && !/^data:/i.test(ref.url)) {
          hydration.push(this.hydrateAttachment(ref, agentId));
        } else if (/^data:image\//i.test(ref.url)) {
          hydration.push(this.cacheInlineAttachment(ref, scope, agentId));
        }
      }
    }
    await Promise.all(hydration);
    if (scope !== this.local.scope || cache !== this.attachmentCache) throw new Error('Connection replaced');
    if (beforeSeq <= 0 && !page.entries.some((entry: TranscriptEntry): boolean => entry.streaming)) {
      try { await this.local.saveCachedTranscript(agentId, page); } catch (error) { CoreLogger.warn('RokHostApi', 'getTranscriptWindow', error as Error); }
    }
    return page;
  }
  async loadCachedTranscript(agentId: string): Promise<TranscriptWindowPage> {
    const check = this.attachmentGuard();
    const page = await this.local.loadCachedTranscript(agentId);
    check();
    for (const entry of page.entries) {
      this.rememberSecret(entry);
      for (const ref of entry.attachments) {
        if (!/^data:/i.test(ref.url)) {
          const hit = this.peekAttachmentDataUrl(ref.path || ref.sourcePath || ref.url, agentId)
            || (ref.sourcePath ? this.peekAttachmentDataUrl(ref.sourcePath, agentId) : '');
          if (hit) ref.url = hit;
        }
      }
    }
    return page;
  }
  async saveCachedTranscript(agentId: string, page: TranscriptWindowPage): Promise<void> {
    await this.local.saveCachedTranscript(agentId, page);
  }
  async uploadAttachmentFile(path: string, name: string, mime: string): Promise<UploadedAttachmentRef> {
    const result: UploadedAttachmentRef = { ok: false, path: '', name: leafName(name), mimeType: mime, sizeBytes: 0, error: '' };
    const check = this.attachmentGuard();
    let dest: string = '';
    try {
      const bytes: number = (await fileIo.stat(path)).size;
      check();
      if (bytes <= 0 || bytes > (/\.(mp4|mov|webm|mkv|avi|m4v|mpeg|mpg|ogv)$/i.test(name) ? 200 : 25) * 1024 * 1024) throw new Error('Attachment exceeds Host limits');
      dest = tempName(this.cacheDir, result.name);
      await fileIo.copyFile(path, dest);
      check();
      const handle = 'rok-staged:' + util.generateRandomUUID(true);
      const file: StagedFile = { local: dest, name: result.name, bytes: bytes, uploaded: new Map<string, string>() };
      this.staged.set(handle, file); result.ok = true; result.path = handle; result.sizeBytes = bytes;
    } catch (error) {
      if (dest) { try { await fileIo.unlink(dest); } catch {} }
      result.error = messageOf(error as Error);
    }
    return result;
  }
  private async resolvePaths(agentId: string, paths: Array<string>): Promise<Array<string>> {
    const resolved: Array<string> = [];
    for (const path of paths) {
      if (!path.startsWith('rok-staged:')) { resolved.push(path); continue; }
      const file = this.staged.get(path); if (!file) throw new Error('Please attach the file again');
      const uploaded = file.uploaded.get(agentId); if (uploaded) { resolved.push(uploaded); continue; }
      const src = fileIo.openSync(file.local, fileIo.OpenMode.READ_ONLY); let remote: string = '';
      try {
        const body = argument('agentId', agentId); body['uploadId'] = util.generateRandomUUID(true); body['filename'] = file.name; body['totalSize'] = file.bytes;
        for (let offset = 0; offset < file.bytes; offset += 4 * 1024 * 1024) {
          const chunk = readChunk(src.fd, Math.min(4 * 1024 * 1024, file.bytes - offset)); body['offset'] = offset;
          body['bytesBase64'] = await RokTaskPool.encodeBase64Async(new Uint8Array(chunk));
          const reply = fields(await this.http.json('/api/uploadAttachmentChunk', http.RequestMethod.POST, body, 120000));
          remote = str(reply['committedPath'], str(reply['path']));
        }
      } finally { fileIo.closeSync(src); }
      if (!remote) throw new Error('Host did not commit the attachment');
      file.uploaded.set(agentId, remote); resolved.push(remote);
    }
    return resolved;
  }
  private releasePaths(paths: Array<string>): void {
    for (const path of paths) { const file = this.staged.get(path); if (file) { removeFile(file.local); this.staged.delete(path); } }
  }
  async sendPrompt(input: SendPromptInput): Promise<SendPromptResult> {
    const result: SendPromptResult = { accepted: false, echoEntryId: '', error: '' };
    try {
      const body = argument('agentId', input.agentId); body['clientNonce'] = input.clientNonce || util.generateRandomUUID(true); body['prompt'] = input.prompt;
      body['directAddressedAcceptance'] = true; body['attachmentPaths'] = await this.resolvePaths(input.agentId, input.attachmentPaths);
      body['attachmentNames'] = input.attachmentNames; if (input.replyToId) body['replyToId'] = input.replyToId; if (input.isFork) body['isFork'] = true;
      const reply = fields(await this.http.rpc('sendPrompt', body)); result.accepted = flag(reply['accepted']);
      result.echoEntryId = str(reply['entryId'], str(reply['echoEntryId'], str(reply['userEntryId']))); result.error = str(reply['error']);
      if (result.accepted) this.releasePaths(input.attachmentPaths);
    } catch (error) { result.error = messageOf(error as Error); }
    return result;
  }
  async ensureBotResumedAfterHandoff(agentId: string, requestId: string = ''): Promise<boolean> {
    if (!agentId.trim()) return false;
    await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 150); });
    try {
      const raw = await this.http.rpc('listAgents');
      for (const row of list(Array.isArray(raw) ? raw : fields(raw)['agents'])) {
        if (str(fields(row)['id']) === agentId && agentSummary(row).running) return true;
      }
    } catch (error) { CoreLogger.warn('RokHostApi', 'ensureBotResumedAfterHandoff', error as Error); }
    const request = requestId.trim(); const body: Fields = {};
    body['agentId'] = agentId;
    body['clientNonce'] = 'handoff-resume-' + (request || util.generateRandomUUID(true));
    body['directAddressedAcceptance'] = true;
    body['attachmentPaths'] = [] as Array<string>;
    body['attachmentNames'] = [] as Array<string>;
    body['prompt'] = '<system_reminder>[The user completed the action on the box desktop and handed control back to you' +
      (request ? ' (requestId: ' + request + ')' : '') + '. Start by calling Screenshot to inspect what changed on the screen, then continue the task and send your next update or result with SendToUser.]</system_reminder>';
    const reply = await this.http.rpc('sendPrompt', body);
    const result = fields(reply);
    return reply !== false && result['accepted'] !== false && !result['error'];
  }
  async cancelPrompt(agentId: string): Promise<boolean> { return flag(fields(await this.http.rpc('interruptAgentRun', idBody(agentId)))['hadActiveRun']); }
  async respondApproval(agentId: string, approvalId: string, approved: boolean, resolution: string = ''): Promise<boolean> {
    const key = agentId + ':' + approvalId;
    if (!this.decisions.has(key)) await this.getTranscriptWindow(agentId, 200, 0);
    const decision = this.decisions.get(key); if (!decision) throw new Error('Approval is no longer available');
    const body = argument('agentId', agentId); body['entryId'] = decision.entryId; body['requestId'] = approvalId;
    body['resolution'] = ['approved', 'always', 'denied'].includes(resolution) ? resolution : approved ? 'approved' : 'denied';
    if (resolution === 'always') { body['alwaysAllow'] = true; body['decision'] = 'always'; }
    if (!await this.actionAccepted(decision.method, body)) return false;
    this.decisions.delete(key); return true;
  }
  async submitSecretRequest(agentId: string, entryId: string, secretValue: string): Promise<boolean> {
    const body = cardBody(agentId, entryId); body['value'] = secretValue;
    const key = JSON.stringify([agentId, entryId]); const name = this.secretNames.get(key); const check = this.attachmentGuard();
    if (!await this.actionAccepted('submitSecret', body)) return false;
    check();
    if (name && !await this.workspace.saveVaultSecret(name, secretValue)) return false;
    check(); this.secretNames.delete(key); return true;
  }
  async resolveCredentialCard(agentId: string, entryId: string, approved: boolean, credentialValue: string = ''): Promise<boolean> {
    const body = cardBody(agentId, entryId); body['approved'] = approved; body['resolution'] = approved ? 'approved' : 'denied';
    if (approved && credentialValue) body['value'] = credentialValue;
    return this.actionAccepted('resolveCredentialRequest', body);
  }
  async submitUserFormCard(agentId: string, entryId: string, values: Record<string, string>): Promise<boolean> {
    const body = cardBody(agentId, entryId); body['values'] = values; body['platform'] = 'harmonyos';
    return this.actionAccepted('submitUserForm', body);
  }
  async dismissUserFormCard(agentId: string, entryId: string): Promise<boolean> {
    const body = cardBody(agentId, entryId); body['mode'] = 'dismissed'; body['platform'] = 'harmonyos';
    return this.actionAccepted('dismissUserForm', body);
  }
  async createBot(name: string, description: string, avatarColor: string, avatarShape: string): Promise<RokAgentSummary | null> {
    const scope = this.local.scope; const revision = this.avatarRevision;
    const body = argument('name', name); body['description'] = description;
    if (avatarColor) body['avatarColor'] = avatarColor; if (avatarShape) body['avatarShape'] = avatarShape;
    const reply = fields(await this.http.rpc('createAgent', body)); const agent = agentSummary(reply['agent'] ?? reply);
    if (!agent.id) return null;
    if (!agent.name || agent.name === agent.id) agent.name = name;
    await this.hydrateAvatar(agent, scope, revision); return agent;
  }
  async createGroupWithRollback(draft: CreateGroupDraft): Promise<CreateGroupResult> {
    const ids = Array.from(new Set<string>(draft.selectedAgentIds.filter((id: string): boolean => !!id)));
    const fresh = draft.inlineNewBotNames.map((name: string): string => name.replace(/\s+/g, ' ').trim()).filter((name: string): boolean => !!name);
    const result: CreateGroupResult = { ok: false, groupId: '', createdTempBotIds: [], error: '' };
    if (ids.length + fresh.length < 1 || ids.length + fresh.length > 6) { result.error = 'Choose between one and six Bots'; return result; }
    try {
      const roster = ids.length ? await this.listAgents() : []; const names: Array<string> = [];
      for (const id of ids) { const agent = roster.find((row: RokAgentSummary): boolean => row.id === id && !row.isGroup); if (!agent) throw new Error('Selected Bot unavailable'); names.push(agent.name); }
      let account: string = ''; try { account = (await this.getUserProfile()).userName; } catch (error) { CoreLogger.warn('RokHostApi', 'createGroupWithRollback', error as Error); }
      for (const name of fresh) {
        const bot = await this.createBot(name, '', '', ''); if (!bot) throw new Error('Host did not return a Bot ID');
        result.createdTempBotIds.push(bot.id); ids.push(bot.id); names.push(name);
      }
      const body = argument('name', groupName(names, account, i18n.System.getSystemLanguage().startsWith('zh')));
      body['description'] = ''; body['memberAgentIds'] = ids;
      result.groupId = createdId(await this.http.rpc('createGroup', body)); if (!result.groupId) throw new Error('Host did not return a group ID');
      result.ok = true;
    } catch (error) {
      result.error = messageOf(error as Error);
      if (result.createdTempBotIds.length) { try { await this.deleteAgents(result.createdTempBotIds); } catch (undo) { result.error += '; rollback: ' + messageOf(undo as Error); } }
      return result;
    }
    if (draft.initialPrompt.trim()) {
      const input: SendPromptInput = { agentId: result.groupId, clientNonce: util.generateRandomUUID(true), prompt: draft.initialPrompt.trim(),
        replyToId: '', attachmentPaths: [], attachmentNames: [], isFork: false };
      const reply = await this.sendPrompt(input); if (!reply.accepted) result.error = reply.error || 'Group created; initial message was not accepted';
    }
    return result;
  }
  async setGroupMembers(groupId: string, memberAgentIds: Array<string>): Promise<boolean> {
    const cleanIds = Array.from(new Set<string>(memberAgentIds.filter((id: string): boolean => id.trim().length > 0)));
    if (!groupId || cleanIds.length < 1 || cleanIds.length > 6) return false;
    const body = idBody(groupId);
    body['memberAgentIds'] = cleanIds;
    await this.http.rpc('setGroupMembers', body);
    return true;
  }
  async startFreshConversation(agentId: string): Promise<boolean> {
    if (!agentId) return false;
    await this.http.rpc('startFreshConversation', idBody(agentId));
    return true;
  }
  async generateAvatarImage(subject: string): Promise<string> {
    const trimmed = subject.trim(); const zh = i18n.System.getSystemLanguage().startsWith('zh');
    if (!trimmed) throw new Error(zh ? '请填写头像描述。' : 'Describe the avatar first.');
    const body = argument('subject', trimmed); body['aspectRatio'] = '1:1';
    const reply = fields(await this.http.json('/local/avatar/generate', http.RequestMethod.POST, body, 200000));
    const success = fields(reply['success']); const imageData = str(success['imageData']); const mimeType = str(success['mimeType']);
    if (imageData && /^image\/[a-z0-9.+-]+$/i.test(mimeType)) return 'data:' + mimeType + ';base64,' + imageData;
    const reason = str(fields(reply['error'])['error']).trim();
    throw new Error(reason || (zh ? 'Host 没有返回头像图片。' : 'The Host returned no avatar image.'));
  }
  async updateAgentProfile(agentId: string, name: string, title: string, description: string, avatarShape: string, avatarColor: string, png: string, clearAvatar: boolean): Promise<boolean> {
    const scope = this.local.scope;
    const profile = argument('name', name); profile['title'] = title; profile['description'] = description; profile['avatarShape'] = avatarShape; profile['avatarColor'] = avatarColor;
    const body = idBody(agentId); body['profile'] = profile; await this.http.rpc('updateAgent', body);
    if (png || clearAvatar) {
      const avatar: AvatarBody = { id: agentId, pngBase64: clearAvatar ? null : png.replace(/^data:image\/[a-z0-9.+-]+;base64,/i, '') };
      await this.http.rpc('setAgentAvatarBytes', avatar);
      this.avatarRevision++;
      this.avatarOwners.forEach((owners: Set<string>, key: string): void => {
        if (key.startsWith(scope + ':') && owners.has(agentId)) this.evictAvatar(key);
      });
    }
    return true;
  }
  async deleteAgents(ids: Array<string>): Promise<boolean> { await this.http.rpc('deleteAgents', argument('ids', ids)); return true; }
  async searchGlobal(query: string, mediaOnly: boolean): Promise<SearchResultBundle> {
    const localHits = mediaOnly ? [] : await this.local.searchCachedTranscripts(query, '');
    try {
      const remote = searchPage(await this.http.rpc(mediaOnly ? 'searchMedia' : 'searchAgents', argument('query', query)), '');
      if (localHits.length > 0) {
        const seen = new Set<string>();
        for (let i = 0; i < remote.matches.length; i++) {
          seen.add(remote.matches[i].agentId + '::' + remote.matches[i].entryId);
        }
        for (let i = 0; i < localHits.length; i++) {
          const key = localHits[i].agentId + '::' + localHits[i].entryId;
          if (!seen.has(key)) {
            seen.add(key);
            remote.matches.push(localHits[i]);
          }
        }
      }
      return remote;
    } catch (err) {
      if (localHits.length > 0) {
        const offlineBundle: SearchResultBundle = { matches: localHits, coverageKind: 'recent', nextBeforeSeq: 0 };
        return offlineBundle;
      }
      throw err as Error;
    }
  }
  async searchConversation(agentId: string, query: string, beforeSeq: number): Promise<SearchResultBundle> {
    const localHits = beforeSeq > 0 ? [] : await this.local.searchCachedTranscripts(query, agentId);
    const body = argument('agentId', agentId); body['query'] = query; if (beforeSeq > 0) body['beforeSeq'] = beforeSeq;
    try {
      const remote = searchPage(await this.http.rpc('searchConversation', body), agentId);
      if (localHits.length > 0) {
        const seen = new Set<string>();
        for (let i = 0; i < remote.matches.length; i++) {
          seen.add(remote.matches[i].entryId);
        }
        for (let i = 0; i < localHits.length; i++) {
          if (!seen.has(localHits[i].entryId)) {
            seen.add(localHits[i].entryId);
            remote.matches.push(localHits[i]);
          }
        }
      }
      return remote;
    } catch (err) {
      if (localHits.length > 0) {
        const offlineBundle: SearchResultBundle = { matches: localHits, coverageKind: 'recent', nextBeforeSeq: 0 };
        return offlineBundle;
      }
      throw err as Error;
    }
  }
  async rerunAutomation(agentId: string, automationId: string): Promise<boolean> {
    const body = idBody(agentId); body['automationId'] = automationId; return flag(fields(await this.http.rpc('rerunAutomationFromCard', body))['ok']);
  }
  async sendQuickIntentMessage(agentId: string, text: string, paths: Array<string>, names: Array<string>): Promise<boolean> {
    const body = argument('agentId', agentId); body['messageId'] = util.generateRandomUUID(true); body['text'] = text;
    body['attachmentPaths'] = await this.resolvePaths(agentId, paths); body['attachmentNames'] = names;
    const result = flag(fields(await this.http.json('/local/app-intents/SendGrokBotUserMessage', http.RequestMethod.POST, body))['dispatched']);
    if (result) this.releasePaths(paths); return result;
  }
  async getUsageDashboard(period: string, scope: string = ''): Promise<UsageDashboardData> {
    let query = '/local/usage/report?range=' + encodeURIComponent(period) + '&limit=1';
    if (scope === 'self' || scope === 'all') {
      query += '&scope=' + scope;
    }
    return parseUsageDashboardPayload(await this.http.json(query), period);
  }
  async getUserProfile(): Promise<UserProfileData> {
    const accountId = this.accountId();
    const item = fields(await this.http.json('/local/profile')); const settings = await this.secure.loadAppSettings();
    const result: UserProfileData = { userName: str(item['displayName']), hostName: str(item['hostName']), avatarStyle: settings.avatarStyle, avatarDataUrl: str(item['avatarDataUrl']) };
    await this.updateAccountMeta(accountId, result.hostName, result.userName, str(item['userId']), str(item['role']));
    return result;
  }
  async saveUserProfile(profile: UserProfileData): Promise<boolean> {
    const body: ProfileBody = { displayName: profile.userName, avatarDataUrl: profile.avatarDataUrl || null };
    await this.http.json('/local/profile', http.RequestMethod.PUT, body);
    const settings = await this.secure.loadAppSettings(); settings.avatarStyle = profile.avatarStyle; await this.secure.saveAppSettings(settings); return true;
  }
  async getBotNotificationRules(): Promise<Array<BotNotificationRule>> {
    const raw = await this.http.rpc('listAgents'); const saved = await this.secure.read('notificationRules');
    const muted = saved ? fields(JSON.parse(saved) as Object) : fields();
    return list(raw).map((value: Object): BotNotificationRule => {
      const row = fields(value); const agent = agentSummary(value);
      const hostNotify = row['notifyOnUpdatesEnabled'] !== undefined ? flag(row['notifyOnUpdatesEnabled'], true) : !agent.muted;
      const rule: BotNotificationRule = { agentId: agent.id, agentName: agent.name,
        muted: flag(muted[agent.id], !hostNotify), notifyApprovalsOnly: !hostNotify }; return rule;
    });
  }
  async saveBotNotificationRules(rules: Array<BotNotificationRule>): Promise<boolean> {
    const muted: Fields = {};
    for (const rule of rules) { const body = idBody(rule.agentId); body['isEnabled'] = !rule.muted && !rule.notifyApprovalsOnly;
      await this.http.rpc('setAgentNotifyOnUpdates', body); muted[rule.agentId] = rule.muted; }
    await this.secure.write('notificationRules', JSON.stringify(muted)); return true;
  }
  async exportMigrationArchive(destFilePath: string): Promise<MigrationJobReport> {
    const report: MigrationJobReport = { ok: false, importedBots: 0, importedMemories: 0, archiveSizeBytes: 0, summaryText: '', error: '' };
    try {
      const bots: Array<Fields> = [];
      for (const agent of await this.listAgents()) {
        if (agent.isGroup) continue;
        const bot = argument('sourceId', agent.id); bot['name'] = agent.name; bot['title'] = agent.title; bot['description'] = agent.description;
        const avatar = argument('shape', agent.avatarShape); avatar['color'] = agent.avatarColor; bot['avatar'] = avatar;
        const skills: Array<Fields> = []; const routines: Array<Fields> = [];
        for (const item of list(await this.http.rpc('getAgentWorkflows', idBody(agent.id))).map(fields)) {
          const content = str(item['content'], str(item['body'])); if (!content) continue;
          const skill = argument('name', str(item['name'])); skill['content'] = content; skill['description'] = str(item['description']); skills.push(skill);
        }
        const autos = await this.http.rpc('getAgentAutomations', idBody(agent.id));
        for (const item of list(Array.isArray(autos) ? autos : fields(autos)['automations']).map(fields)) {
          const routine = argument('name', str(item['name'])); routine['prompt'] = str(item['prompt']); routine['trigger'] = fields(item['trigger']); routines.push(routine);
        }
        bot['skills'] = skills; bot['routines'] = routines; bots.push(bot);
      }
      const source = argument('product', 'RokBot HarmonyOS'); source['exportedAt'] = Date.now();
      const archive = argument('schema', 'rokbot.migrate'); archive['version'] = 1; archive['source'] = source; archive['bots'] = bots;
      const bytes = new util.TextEncoder().encodeInto(JSON.stringify(archive)); await atomicWriteAsync(destFilePath, bytes.buffer as ArrayBuffer);
      report.ok = true; report.archiveSizeBytes = bytes.length; report.summaryText = 'Exported ' + bots.length + ' Bot profiles with available skills and routines. Chat, files and private memories are not included.';
    } catch (error) { report.error = messageOf(error as Error); }
    return report;
  }
  async importMigrationArchive(path: string): Promise<MigrationJobReport> {
    const report: MigrationJobReport = { ok: false, importedBots: 0, importedMemories: 0, archiveSizeBytes: 0, summaryText: '', error: '' };
    try {
      const bytes = readFile(path, 128 * 1024 * 1024); report.archiveSizeBytes = bytes.byteLength;
      const upload = await this.http.raw('/local/migrate/packages?name=' + encodeURIComponent(leafName(path)), http.RequestMethod.POST, bytes, 120000, '', false, 'application/octet-stream');
      const id = str(fields(JSON.parse(str(upload.result)) as Object)['id']); if (!id) throw new Error('Missing migration package ID');
      const prefix = '/local/migrate/packages/' + encodeURIComponent(id); const preview = fields(await this.http.json(prefix));
      const choices: Fields = {};
      for (const item of list(preview['bots']).map(fields)) { const choice = argument('conflict', 'rename'); choice['include'] = true; choice['chat'] = false; choices[str(item['key'])] = choice; }
      const answer = fields(await this.http.json(prefix + '/import', http.RequestMethod.POST, argument('bots', choices), 600000));
      for (const item of list(answer['bots']).map(fields)) {
        if (item['action'] === 'failed') report.error += str(item['error'], 'Import failed') + '\n';
        else if (item['action'] !== 'skipped') report.importedBots++;
        report.importedMemories += num(fields(item['added'])['memory']);
      }
      report.importedMemories += num(fields(answer['userMemory'])['added']); report.ok = !report.error; report.summaryText = JSON.stringify(answer);
    } catch (error) { report.error = messageOf(error as Error); }
    return report;
  }
}
interface AvatarBody { id: string; pngBase64: string | null; }
interface ProfileBody { displayName: string; avatarDataUrl: string | null; }
