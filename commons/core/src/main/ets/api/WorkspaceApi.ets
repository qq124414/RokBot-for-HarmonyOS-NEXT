import { CoreLogger } from '../store/CoreLogger';
import { http } from '@kit.NetworkKit';
import { i18n } from '@kit.LocalizationKit';
import { url } from '@kit.ArkTS';
import { hash } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { AgentAutomationDraft, AgentAutomationItem, AgentAutomationRunItem, AgentSkillWorkflowItem, AutoApproveRuleItem, AutomationWebhookCredential, BackgroundTaskInfo, BotUsageQuickSummary,
  CanvasShareState, CanvasSummaryItem, ConnectedComputerItem, ConnectorPluginItem, ConnectorVariableField,
  ConnectorToolPermissionItem, ExecutionBoxesState, ForeverBoxStatus, LibraryFileItem, VaultSecretItem } from '../types/RokTypes';
import { HostError, HostHttp } from '../network/HostHttp';
import { atomicWriteAsync, leafName, readFile, tempName } from '../store/LocalFiles';
import { RokTaskPool } from '../concurrent/RokTaskPool';
import { deriveBackgroundTasksFromRawTail } from './ConversationProtocol';
import { detectInstaboxCooldown, parseExecutionBoxesState } from './BoxSpeedAuditProtocol';
import { Fields, argument, fields, flag, idBody, list, messageOf, num, str, strings, timestamp } from './Wire';

function canvasRow(raw: Object): CanvasSummaryItem {
  const item = fields(raw);
  const value: CanvasSummaryItem = { id: str(item['id'], str(item['canvasId'])), agentId: str(item['agentId']), title: str(item['title']),
    visibility: str(item['visibility'], 'private').toUpperCase(), publicUrl: str(item['publicUrl']), appUrl: str(item['appUrl']), updatedAtMs: timestamp(item['updatedAtMs']) };
  return value;
}
function viewer(raw: Object, depth: number, forkOnly: boolean = false): string {
  if (depth > 8 || !raw || typeof raw !== 'object') return '';
  const item = fields(raw); const candidate = str(item['vncUrl']);
  if (candidate && (!forkOnly || /\/vnc\/fork\//i.test(candidate) || /[?&]token(%3d|=)\d+/i.test(candidate))) return candidate;
  const children = Array.isArray(raw) ? list(raw) : Object.values(item);
  for (const child of children) { const found = viewer(child, depth + 1, forkOnly); if (found) return found; }
  return '';
}
function selectSessionViewerUrl(raw: Object): string {
  const item = fields(raw); const handoff = fields(item['handoff']);
  const handoffUrl = str(handoff['vncUrl'], str(handoff['forkVncUrl']));
  if (handoffUrl) return handoffUrl;
  const windows = list(item['windows']);
  for (let i = windows.length - 1; i >= 0; i--) {
    const winUrl = str(fields(windows[i])['vncUrl']);
    if (winUrl && (/\/vnc\/fork\//i.test(winUrl) || /[?&]token(%3d|=)\d+/i.test(winUrl))) return winUrl;
  }
  for (let i = windows.length - 1; i >= 0; i--) {
    const winUrl = str(fields(windows[i])['vncUrl']);
    if (winUrl) return winUrl;
  }
  const forkUrl = str(item['forkVncUrl']);
  if (forkUrl && (/\/vnc\/fork\//i.test(forkUrl) || !str(item['vncUrl']))) return forkUrl;
  if (item['windows'] !== undefined || item['handoff'] !== undefined) {
    const nestedFork = viewer(raw, 1, true);
    if (nestedFork) return nestedFork;
  }
  return viewer(raw, 0, false);
}
function unsupported(error: Error): boolean {
  if (error instanceof HostError && [404, 405, 501].includes(error.code)) return true;
  return /unknown (?:rpc |api )?method|method not found|unsupported (?:method|rpc)|not implemented/i.test(error.message);
}
export function accepted(reply: Object): boolean {
  const data = fields(reply);
  return reply !== false && data['accepted'] !== false && data['ok'] !== false && data['success'] !== false && !data['error'];
}

function automationRunRow(raw: Object): AgentAutomationRunItem {
  const item = fields(raw);
  const started = timestamp(item['startedAt'] ?? item['startedAtMs'] ?? item['at']);
  const finished = timestamp(item['finishedAt'] ?? item['at']);
  const value: AgentAutomationRunItem = {
    id: str(item['id'], str(item['runId'])),
    trigger: str(item['trigger'], 'cron'),
    status: str(item['status'], 'ok'),
    startedAtMs: started,
    finishedAtMs: finished,
    detail: str(item['detail'], str(item['error']))
  };
  return value;
}

function automationRow(raw: Object): AgentAutomationItem {
  const item = fields(raw);
  const trig = fields(item['trigger']);
  const trigRawType = str(trig['type']);
  const listeners = list(trig['listeners']);
  const isWebhook = trigRawType === 'webhook' ||
    (trigRawType === 'group' && listeners.some((entry: Object): boolean => str(fields(entry)['type']) === 'webhook'));
  const schedule = str(trig['schedule'], str(trig['cron'], str(item['schedule'])));
  const triggerType = isWebhook ? 'webhook' : 'cron';
  const runs = list(item['runs']).map(automationRunRow);
  const enabled = item['isEnabled'] !== false && item['enabled'] !== false && item['paused'] !== true;
  const value: AgentAutomationItem = {
    id: str(item['id'], str(item['automationId'])),
    name: str(item['name'], str(item['title'])),
    prompt: str(item['prompt'], str(item['body'])),
    isEnabled: enabled,
    triggerType: triggerType,
    schedule: schedule,
    timeZone: str(trig['timeZone'], str(item['timeZone'])),
    createdAtMs: timestamp(item['createdAt'] ?? item['createdAtMs']),
    updatedAtMs: timestamp(item['updatedAt'] ?? item['updatedAtMs']),
    lastRunAtMs: timestamp(item['lastRunAt']),
    nextRunAtMs: timestamp(item['nextRunAt']),
    lastRunStatus: runs.length > 0 ? runs[0].status : '',
    runCount: runs.length,
    runs: runs
  };
  return value;
}

function automationList(raw: Object): Array<AgentAutomationItem> {
  const rows = Array.isArray(raw) ? list(raw) : list(fields(raw)['automations']);
  return rows.map(automationRow).filter((item: AgentAutomationItem): boolean => item.id.length > 0 || item.name.length > 0);
}

function automationSpec(draft: AgentAutomationDraft): Fields {
  const spec = argument('name', draft.name.trim());
  spec['prompt'] = draft.prompt.trim();
  spec['isEnabled'] = draft.isEnabled;
  if (draft.triggerType === 'webhook') {
    spec['trigger'] = argument('type', 'webhook');
  } else {
    const trig = argument('type', 'cron');
    trig['schedule'] = draft.schedule.trim();
    if (draft.timeZone.trim().length > 0) {
      trig['timeZone'] = draft.timeZone.trim();
    }
    spec['trigger'] = trig;
  }
  return spec;
}

function viewerPath(url: string): string { return url.replace(/^https?:\/\/[^/]+/i, ''); }

export function parseForeverBoxStatusPayload(raw: Object): ForeverBoxStatus {
  const item = fields(raw); const handoff = fields(item['handoff']);
  const cooldown = detectInstaboxCooldown(item);
  const box = fields(item['box']); const boxId = str(item['boxId'], str(box['id']));
  const boxName = str(item['boxName'], str(box['name'])); const boxKind = str(item['boxKind'], str(box['kind']));
  const mode = str(item['mode']).trim().toLowerCase();
  if (mode === 'none' || boxId === 'none' || boxKind === 'none' || str(item['state']).trim().toLowerCase() === 'no-box') {
    const none: ForeverBoxStatus = { mode: 'none', boxId: 'none', boxKind: 'none', boxName: boxName, state: 'none', available: false,
      isCooling: cooldown.isCooling, retryAfterSeconds: cooldown.retryAfterSeconds, retryAt: cooldown.retryAt,
      running: false, slot: '', vncUrl: '', localViewerUrl: '', handoffRequestId: '', handoffInstruction: '', error: str(item['error']) };
    return none;
  }
  const url = selectSessionViewerUrl(raw); const path = viewerPath(url); const match = /\/vnc\/([^/?#]+)\//.exec(path);
  const slot = match ? match[1] : /\/vnc(?:_lite)?\.html(?:[?#]|$)/i.test(path) ? 'desktop' : '';
  const value: ForeverBoxStatus = { available: !!slot || flag(item['available']), running: !!slot || flag(item['running']),
    isCooling: cooldown.isCooling, retryAfterSeconds: cooldown.retryAfterSeconds, retryAt: cooldown.retryAt,
    boxId: boxId, boxName: boxName, boxKind: boxKind, mode: mode || (slot ? 'box' : ''),
    handoffRequestId: str(handoff['requestId']), handoffInstruction: str(handoff['instruction']),
    slot: slot, vncUrl: slot ? url : '', localViewerUrl: '', state: str(item['state'], slot ? 'running' : 'stopped'), error: str(item['error']) };
  return value;
}

export class WorkspaceApi {
  private readonly http: HostHttp;
  private cacheDir: string = '';
  private previewDir: string = '';
  private readonly vncOrigin: () => Promise<string>;
  constructor(client: HostHttp, vncOrigin: () => Promise<string>) { this.http = client; this.vncOrigin = vncOrigin; }

  configurePaths(cacheDir: string, previewDir: string): void {
    this.cacheDir = cacheDir;
    this.previewDir = previewDir;
  }

  stagingDirectory(): string {
    return this.previewDir || this.cacheDir;
  }

  private buildHostAutoReviewPayload(current: Fields, nextAllow: Array<string>): Fields {
    const instructions: Fields = {};
    instructions['isEnabled'] = current['isEnabled'] !== undefined ? flag(current['isEnabled'], true) : true;
    instructions['allowInstructions'] = nextAllow;
    instructions['blockInstructions'] = strings(current['blockInstructions']);
    const mode = str(current['approvalMode']);
    if (mode.length > 0) {
      instructions['approvalMode'] = mode;
    }
    return argument('autoReviewInstructions', instructions);
  }
  async listAutoApproveRules(): Promise<Array<AutoApproveRuleItem>> {
    let raw: Object | null = null;
    try {
      raw = await this.http.json('/local/auto-approve-rules', http.RequestMethod.GET);
    } catch (error) {
      if (!unsupported(error as Error)) throw error as Error;
    }
    if (raw !== null) {
      return list(Array.isArray(raw) ? raw : fields(raw)['rules']).map((row: Object): AutoApproveRuleItem => {
        const item = fields(row); const rule: AutoApproveRuleItem = { id: str(item['id'] ?? item['ruleId']), rule: str(item['rule'] ?? item['note']),
          createdAtMs: timestamp(item['createdAtMs'] ?? item['createdAt']) }; return rule;
      });
    }
    const hostSettings = fields(await this.http.rpc('getHostSettings'));
    const autoReview = fields(hostSettings['autoReviewInstructions']);
    const allowList = strings(autoReview['allowInstructions']);
    const mapped: Array<AutoApproveRuleItem> = [];
    for (let i = 0; i < allowList.length; i++) {
      const text = allowList[i].trim();
      if (text.length === 0) continue;
      const item: AutoApproveRuleItem = {
        id: 'host-allow:' + text,
        rule: text,
        createdAtMs: 0
      };
      mapped.push(item);
    }
    return mapped;
  }
  async saveAutoApproveRule(ruleText: string): Promise<boolean> {
    const clean = ruleText.trim();
    if (clean.length === 0) return false;
    const hostSettings = fields(await this.http.rpc('getHostSettings'));
    const current = fields(hostSettings['autoReviewInstructions']);
    const existing = strings(current['allowInstructions']);
    const nextAllow: Array<string> = [];
    for (let i = 0; i < existing.length; i++) {
      const entry = existing[i].trim();
      if (entry.length > 0 && entry !== clean) {
        nextAllow.push(entry);
      }
    }
    nextAllow.push(clean);
    return accepted(await this.http.rpc('setHostSettings', this.buildHostAutoReviewPayload(current, nextAllow)));
  }
  async deleteAutoApproveRule(ruleId: string): Promise<boolean> {
    if (ruleId.startsWith('host-allow:')) {
      const targetText = ruleId.slice('host-allow:'.length).trim();
      const hostSettings = fields(await this.http.rpc('getHostSettings'));
      const current = fields(hostSettings['autoReviewInstructions']);
      const existing = strings(current['allowInstructions']);
      const nextAllow = existing.filter((entry: string): boolean => entry.trim() !== targetText);
      return accepted(await this.http.rpc('setHostSettings', this.buildHostAutoReviewPayload(current, nextAllow)));
    }
    const body = idBody(ruleId); body['ruleId'] = ruleId;
    try {
      return accepted(await this.http.json('/local/auto-approve-rules', http.RequestMethod.DELETE, body));
    } catch (error) {
      if (!unsupported(error as Error)) throw error as Error;
      const hostSettings = fields(await this.http.rpc('getHostSettings'));
      const current = fields(hostSettings['autoReviewInstructions']);
      const existing = strings(current['allowInstructions']);
      const nextAllow = existing.filter((entry: string): boolean => entry.trim() !== ruleId.trim());
      return accepted(await this.http.rpc('setHostSettings', this.buildHostAutoReviewPayload(current, nextAllow)));
    }
  }
  async listVaultSecrets(): Promise<Array<VaultSecretItem>> {
    const raw = await this.http.json('/local/vault', http.RequestMethod.GET);
    return list(Array.isArray(raw) ? raw : fields(raw)['secrets']).map((row: Object): VaultSecretItem => {
      const item = fields(row); const secret: VaultSecretItem = { name: str(row, str(item['name'])), maskedHint: str(item['hint']),
        updatedAtMs: timestamp(item['updatedAtMs'] ?? item['updatedAt']) }; return secret;
    });
  }
  async saveVaultSecret(name: string, value: string): Promise<boolean> {
    const body = argument('name', name); body['value'] = value;
    return accepted(await this.http.json('/local/vault', http.RequestMethod.PUT, body));
  }
  async deleteVaultSecret(name: string): Promise<boolean> {
    return accepted(await this.http.json('/local/vault', http.RequestMethod.DELETE, argument('name', name)));
  }

  async listLibraryFiles(agentId: string): Promise<Array<LibraryFileItem>> {
    const response = fields(await this.http.json('/local/files?agentId=' + encodeURIComponent(agentId)));
    return list(response['files']).map((raw: Object): LibraryFileItem => {
      const item = fields(raw); const file: LibraryFileItem = { name: str(item['name']), path: str(item['path']),
        sizeBytes: num(item['sizeBytes']), mimeType: str(item['contentType']), updatedAtMs: num(item['updatedAtMs']), sha256: str(item['sha256']).toLowerCase() }; return file;
    });
  }
  async uploadLibraryFile(agentId: string, path: string, fileName: string): Promise<boolean> {
    const name = leafName(fileName); let bytes: Uint8Array | undefined = undefined; let digest: string;
    try { digest = (await hash.hash(path, 'sha256')).toLowerCase(); } catch (error) { CoreLogger.warn('WorkspaceApi', 'uploadLibraryFile', error as Error);
      bytes = new Uint8Array(readFile(path, 20 * 1024 * 1024));
      const md = cryptoFramework.createMd('SHA256'); const blob: cryptoFramework.DataBlob = { data: bytes };
      await md.update(blob);
      digest = Array.from((await md.digest()).data).map((byte: number): string => byte.toString(16).padStart(2, '0')).join('');
    }
    try {
      const files = await this.listLibraryFiles(agentId);
      if (files.some((item: LibraryFileItem): boolean => item.name === name && !!item.sha256 && item.sha256 === digest)) return true;
    } catch (error) { CoreLogger.warn('WorkspaceApi', 'uploadLibraryFile', error as Error); }
    const body = argument('agentId', agentId); body['fileName'] = name; body['contentType'] = 'application/octet-stream'; body['sha256'] = digest;
    body['base64'] = await RokTaskPool.encodeBase64Async(bytes ?? new Uint8Array(readFile(path, 20 * 1024 * 1024)));
    await this.http.json('/local/files', http.RequestMethod.POST, body, 60000); return true;
  }
  async downloadLibraryFileToTemp(agentId: string, remotePath: string, fileName: string): Promise<string> {
    const path = '/local/files/content?agentId=' + encodeURIComponent(agentId) + '&name=' + encodeURIComponent(leafName(remotePath || fileName));
    const response = await this.http.raw(path, http.RequestMethod.GET, undefined, 120000, '', true);
    const raw: Object = response.result as Object;
    if (!(raw instanceof ArrayBuffer) && !(raw instanceof Uint8Array)) throw new Error('Invalid file response');
    const bytes = raw instanceof Uint8Array ? (raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength) as ArrayBuffer) : raw;
    const dest = tempName(this.stagingDirectory(), fileName);
    await atomicWriteAsync(dest, bytes);
    return dest;
  }
  async deleteLibraryFile(agentId: string, remotePath: string): Promise<boolean> {
    const body = argument('agentId', agentId); body['name'] = leafName(remotePath);
    await this.http.json('/local/files', http.RequestMethod.DELETE, body); return true;
  }
  async listCanvases(agentId: string): Promise<Array<CanvasSummaryItem>> {
    return list(fields(await this.http.json('/local/canvases?agentId=' + encodeURIComponent(agentId)))['canvases']).map(canvasRow);
  }
  async fetchCanvasOfflineHtml(canvasId: string): Promise<string> {
    const path = '/canvas/app/' + encodeURIComponent(canvasId) + '/frame';
    return str((await this.http.raw(path, http.RequestMethod.GET)).result);
  }
  private canvasShare(canvasId: string, reply: Object): CanvasShareState {
    const canvas = fields(fields(reply)['canvas']);
    const value: CanvasShareState = { canvasId: canvasId, title: str(canvas['title']), isPublic: str(canvas['visibility']) === 'public',
      publicUrl: str(canvas['publicUrl']), updatedAtMs: num(canvas['updatedAtMs']) };
    return value;
  }
  async getCanvasShareState(canvasId: string): Promise<CanvasShareState> {
    return this.canvasShare(canvasId, await this.http.json('/local/canvases/' + encodeURIComponent(canvasId)));
  }
  async setCanvasVisibility(canvasId: string, makePublic: boolean, regenerate: boolean): Promise<CanvasShareState> {
    const path = '/local/canvases/' + encodeURIComponent(canvasId);
    let reply = await this.http.json(path + '/visibility', http.RequestMethod.POST, argument('visibility', makePublic ? 'public' : 'private'));
    if (regenerate) reply = await this.http.json(path + '/link', http.RequestMethod.POST, fields());
    return this.canvasShare(canvasId, reply);
  }
  async listComputers(): Promise<Array<ConnectedComputerItem>> {
    return list(fields(await this.http.json('/local/computers'))['computers']).map((raw: Object): ConnectedComputerItem => {
      const item = fields(raw); const value: ConnectedComputerItem = { id: str(item['id']), label: str(item['label'], str(item['name'])),
        platform: str(item['platform']), connected: flag(item['connected']), capabilitiesText: strings(item['capabilities']).join(', ') }; return value;
    });
  }
  /**
   * Hands the box back with the Host's own RPC. The Host ends a handoff only for its live request id,
   * so the id it reports wins over the caller's copy; a failure is never reported as a hand-back.
   */
  async completeBoxHandoff(agentId: string, requestId: string = ''): Promise<boolean> {
    let live: string = '';
    try { live = await this.liveHandoffId(agentId); } catch (error) { CoreLogger.warn('WorkspaceApi', 'completeBoxHandoff', error as Error); }
    const body = idBody(agentId); body['trigger'] = 'button';
    const sent = live || requestId; if (sent) body['requestId'] = sent;
    try { await this.http.rpc('handBackForeverBox', body); }
    catch (error) {
      // Another client may have won the race: the request is over once the Host stops reporting it.
      if (!live || !(error instanceof HostError)) throw error as Error;
      let current: string = live;
      try { current = await this.liveHandoffId(agentId); } catch (error) { CoreLogger.warn('WorkspaceApi', 'completeBoxHandoff', error as Error); }
      if (current === live) throw error as Error;
    }
    return true;
  }
  private async liveHandoffId(agentId: string): Promise<string> {
    return str(fields(fields(await this.http.rpc('getForeverBoxStatus', idBody(agentId)))['handoff'])['requestId']);
  }
  async getExecutionBoxesState(agentId: string): Promise<ExecutionBoxesState> {
    try {
      const catalog = await this.http.json('/local/boxes');
      const bot = agentId && fields(catalog)['available'] !== false ?
        await this.http.json('/local/bots/' + encodeURIComponent(agentId) + '/box') : null;
      return parseExecutionBoxesState(catalog, bot, agentId);
    } catch (error) {
      if (error instanceof HostError && [404, 405, 501].includes(error.code)) return parseExecutionBoxesState(null, null, agentId);
      throw error as Error;
    }
  }

  async setBotExecutionBox(agentId: string, executionBoxId: string): Promise<ExecutionBoxesState> {
    if (!agentId) throw new Error('Expected a bot ID');
    const path = '/local/bots/' + encodeURIComponent(agentId) + '/box';
    if (!executionBoxId || executionBoxId === 'default') await this.http.json(path, http.RequestMethod.DELETE);
    else await this.http.json(path, http.RequestMethod.PUT, argument('executionBoxId', executionBoxId));
    return await this.getExecutionBoxesState(agentId);
  }

  async getForeverBoxViewer(agentId: string, ensureRunning: boolean): Promise<ForeverBoxStatus> {
    try {
      let ensured: ForeverBoxStatus | null = null;
      if (ensureRunning) {
        const ensuredRaw = await this.http.rpc('ensureForeverBox', idBody(agentId));
        ensured = parseForeverBoxStatusPayload(ensuredRaw);
      }
      const status = await this.getForeverBoxStatus(agentId);
      if (status.mode !== 'none' && ensured !== null && ensured.slot && ensured.vncUrl) {
        const statusHasSubagentToken = /\/vnc\/fork\//i.test(status.vncUrl) && status.vncUrl !== ensured.vncUrl &&
          /[?&]token(%3d|=)\d+/i.test(status.vncUrl);
        if (!statusHasSubagentToken && (ensured.slot === 'fork' || !status.vncUrl)) {
          status.vncUrl = ensured.vncUrl;
          status.slot = ensured.slot;
          status.available = true;
          status.running = true;
          await this.populateLocalViewerUrl(status);
        }
      }
      return status;
    } catch (error) { return this.boxFailure(error as Error); }
  }
  private boxFailure(error: Error): ForeverBoxStatus {
    if (!(error instanceof HostError)) throw error;
    const state = error.code === 503 ? 'unavailable' : 'error';
    const cooldown = detectInstaboxCooldown(error.payload ?? argument('error', error.message));
    const value: ForeverBoxStatus = { available: false, running: false, slot: '', vncUrl: '', localViewerUrl: '', httpCode: error.code,
      isCooling: cooldown.isCooling, retryAfterSeconds: cooldown.retryAfterSeconds, retryAt: cooldown.retryAt,
      mode: state, state: state, error: messageOf(error) };
    return value;
  }
  private async populateLocalViewerUrl(value: ForeverBoxStatus): Promise<ForeverBoxStatus> {
    if (value.slot && value.vncUrl) {
      const path = viewerPath(value.vncUrl);
      const hash = path.indexOf('#'); const queryPath = hash < 0 ? path : path.slice(0, hash);
      try {
        if (/^https?:\/\//i.test(value.vncUrl) && url.URL.parseURL(value.vncUrl).origin !== url.URL.parseURL((await this.http.endpoint()).origin).origin) {
          value.localViewerUrl = value.vncUrl;
        } else {
          value.localViewerUrl = await this.vncOrigin() + queryPath.replace(/([?&])encrypt=1(?=&|$)/g, '$1encrypt=0') + (hash < 0 ? '' : path.slice(hash));
        }
      } catch (err) {
        if (err instanceof HostError) return this.boxFailure(err as Error);
        value.error = messageOf(err as Error);
      }
    }
    return value;
  }
  private extractSubagentViewerUrl(raw: Object, requireActive: boolean): string {
    const rows = list(Array.isArray(raw) ? raw : fields(raw)['subagents']);
    for (let i = rows.length - 1; i >= 0; i--) {
      const row = fields(rows[i]);
      if (!str(row['subagentId']) && !str(row['subagentType'])) continue;
      const status = str(row['status']).trim().toLowerCase();
      const active = ['', 'running', 'in_progress', 'pending', 'queued', 'awaiting_user', 'waiting', 'paused', 'handoff'].includes(status);
      if (requireActive && !active) continue;
      const subUrl = selectSessionViewerUrl(rows[i]);
      if (subUrl) return subUrl;
    }
    return '';
  }
  async getForeverBoxStatus(agentId: string): Promise<ForeverBoxStatus> {
    let value: ForeverBoxStatus;
    try {
      const pair = await Promise.all([
        this.http.rpc('getForeverBoxStatus', idBody(agentId)),
        this.http.rpc('getSubagents', idBody(agentId)).catch((): Object => fields())
      ]);
      value = parseForeverBoxStatusPayload(pair[0]);
      if (value.mode !== 'none') {
        const subUrl = this.extractSubagentViewerUrl(pair[1], true) ||
          (value.handoffRequestId && value.handoffRequestId.length > 0 ? this.extractSubagentViewerUrl(pair[1], false) : '');
        if (subUrl && (/\/vnc\/fork\//i.test(subUrl) || !value.vncUrl || !/\/vnc\/fork\//i.test(value.vncUrl))) {
          const subPath = viewerPath(subUrl);
          const subMatch = /\/vnc\/([^/?#]+)\//.exec(subPath);
          const subSlot = subMatch ? subMatch[1] : (/\/vnc(?:_lite)?\.html(?:[?#]|$)/i.test(subPath) ? 'desktop' : '');
          if (subSlot) {
            value.vncUrl = subUrl;
            value.slot = subSlot;
            value.available = true;
            value.running = true;
          }
        }
      }
    } catch (error) { return this.boxFailure(error as Error); }
    return await this.populateLocalViewerUrl(value);
  }
  private async backgroundRows(agentId: string, method: string, key: string, kind: string): Promise<Array<BackgroundTaskInfo>> {
    try {
      const raw = await this.http.rpc(method, idBody(agentId));
      const tasks: Array<BackgroundTaskInfo> = [];
      for (const value of list(Array.isArray(raw) ? raw : fields(raw)[key])) {
        const row = fields(value); const status = str(row['status']).trim().toLowerCase();
        const id = str(row['subagentId']) || str(row['taskId']) || str(row['id']);
        if (!id || !['', 'running', 'in_progress', 'pending', 'queued'].includes(status)) continue;
        const task: BackgroundTaskInfo = { id: id, kind: kind, subagentType: str(row['subagentType']),
          title: str(row['title'], str(row['description'], str(row['command']))), startedAtMs: timestamp(row['startedAtMs'] ?? row['startedAt']) };
        tasks.push(task);
      }
      return tasks;
    } catch (error) { CoreLogger.warn('WorkspaceApi', 'backgroundRows', error as Error); return []; }
  }
  private async backgroundTail(agentId: string): Promise<Array<BackgroundTaskInfo>> {
    const body = idBody(agentId); body['agentId'] = agentId; body['limit'] = 40;
    try {
      const raw = await this.http.rpc('getAgentTranscriptTail', body); const data = fields(raw);
      return deriveBackgroundTasksFromRawTail(list(Array.isArray(raw) ? raw : data['entries'] ?? fields(data['transcript'])['entries']));
    } catch (error) { CoreLogger.warn('WorkspaceApi', 'backgroundTail', error as Error); return []; }
  }
  private async backgroundUsageSubagents(agentId: string): Promise<Array<BackgroundTaskInfo>> {
    let path = '/local/usage/report?range=today&limit=12&agent=' + encodeURIComponent(agentId);
    try {
      const tz = i18n.getTimeZone().getID();
      if (tz && tz.trim().length > 0) path += '&timeZone=' + encodeURIComponent(tz.trim());
    } catch (error) { CoreLogger.warn('WorkspaceApi', 'backgroundUsageSubagents', error as Error); }
    try {
      const data = fields(await this.http.json(path, http.RequestMethod.GET, undefined, 8000));
      const hostNowMs = timestamp(data['generatedAt']) || Date.now();
      let latestSubAtMs: number = 0; let latestSubId: string = ''; let latestChatAtMs: number = 0;
      for (const raw of list(fields(data['requests'])['items'])) {
        const row = fields(raw); const owner = str(row['agentId']);
        if (owner && owner !== agentId) continue;
        const atMs = timestamp(row['at'] ?? row['atMs']); const kind = str(row['kind']).trim().toLowerCase();
        if (kind === 'subagent' && atMs > latestSubAtMs) { latestSubAtMs = atMs; latestSubId = str(row['id']); }
        if (kind === 'chat' && atMs > latestChatAtMs) latestChatAtMs = atMs;
      }
      if (latestSubAtMs > 0 && hostNowMs - latestSubAtMs <= 120000 && latestSubAtMs > latestChatAtMs) {
        const task: BackgroundTaskInfo = { id: 'usage-subagent:' + (latestSubId || agentId), kind: 'subagent', subagentType: '', title: '', startedAtMs: latestSubAtMs };
        return [task];
      }
    } catch (error) { CoreLogger.warn('WorkspaceApi', 'backgroundUsageSubagents', error as Error); }
    return [];
  }
  async probeAgentBackgroundTasks(agentId: string): Promise<Array<BackgroundTaskInfo>> {
    if (!agentId.trim()) return [];
    const groups = await Promise.all([this.backgroundRows(agentId, 'getSubagents', 'subagents', 'subagent'),
      this.backgroundRows(agentId, 'getAsyncTasks', 'tasks', 'task'), this.backgroundTail(agentId), this.backgroundUsageSubagents(agentId)]);
    const tasks: Array<BackgroundTaskInfo> = []; const seen = new Set<string>();
    for (const group of groups) {
      for (const task of group) {
        if (task.id.startsWith('usage-subagent:') && tasks.some((existing: BackgroundTaskInfo): boolean => existing.kind === 'subagent')) continue;
        if (!seen.has(task.id)) { seen.add(task.id); tasks.push(task); }
      }
    }
    return tasks;
  }
  async listConnectorPlugins(): Promise<Array<ConnectorPluginItem>> {
    const results = await Promise.all([this.http.mobile('ListMarketplacePlugins'), this.http.mobile('GetEffectiveUserPlugins'),
      this.http.mobile('GetGrokBotMcpToolPermissions'), this.http.json('/local/connectors')]);
    const installed = list(fields(results[1])['plugins']).map(fields); const policies = list(fields(results[2])['servers']).map(fields);
    const actual = list(fields(results[3])['connectors']).map(fields);
    const plugins: Array<ConnectorPluginItem> = [];
    for (const row of list(fields(results[0])['plugins']).map(fields)) {
      const id = str(row['fullRef']); const numeric = String(row['id']);
      const effective = installed.find((item: Fields): boolean => String(fields(item['plugin'])['id']) === numeric);
      const local = fields(actual.find((item: Fields): boolean => item['id'] === id));
      const policy = fields(policies.find((item: Fields): boolean => String(item['serverId']) === numeric));
      const auth = str(fields(local['auth'])['type'], 'none');
      const plugin: ConnectorPluginItem = { id: id || numeric, numericId: numeric, name: str(row['displayName'], str(row['name'])), description: str(row['description']),
        logoUrl: str(row['logoUrl']), installed: !!effective, authType: auth === 'oauth2' ? 'oauth' : auth,
        oauthAdded: auth === 'oauth2' && (!!effective || !!str(local['id']) || flag(local['added']) || flag(local['configured'])),
        oauthConnected: auth === 'oauth2' && (flag(local['connected']) || flag(local['hasCredential'])), oauthAuthorizeUrl: '', fields: [], tools: [] };
      const variables = fields(row['variables']); const properties = fields(variables['properties']); const configured = strings(fields(effective)['configuredVariableKeys']);
      for (const key of Object.keys(properties)) {
        const def = fields(properties[key]); const field: ConnectorVariableField = { key: key, title: str(def['title'], key), secret: flag(def['writeOnly']),
          required: strings(variables['required']).includes(key), configured: configured.includes(key) }; plugin.fields.push(field);
      }
      const modes = fields(fields(policy['policy'])['tools']); const blocked = strings(policy['disabledTools']);
      const names = new Set<string>(Object.keys(modes).concat(blocked));
      for (const tool of list(local['tools'])) { const name = str(tool, str(fields(tool)['name'])); if (name) names.add(name); }
      names.forEach((name: string): void => {
        const permission: ConnectorToolPermissionItem = { toolName: name, permission: blocked.includes(name) ? 'BLOCKED' : str(modes[name], 'UNSPECIFIED').replace(/^GROK_BOT_TOOL_PERMISSION_/, '') };
        plugin.tools.push(permission);
      });
      plugins.push(plugin);
    }
    const oauth = plugins.filter((item: ConnectorPluginItem): boolean => item.installed && item.authType === 'oauth' && !item.oauthConnected);
    if (oauth.length) {
      const statuses = fields(await this.http.mobile('CheckHttpMcpStatus', argument('serverIds', oauth.map((item: ConnectorPluginItem): string => item.numericId))));
      for (const status of list(statuses['statuses']).map(fields)) {
        const item = oauth.find((entry: ConnectorPluginItem): boolean => entry.numericId === String(status['id']));
        if (item) item.oauthAuthorizeUrl = str(status['authUrl']);
      }
    }
    return plugins;
  }
  async installOrUpdateConnector(pluginId: string, variables: Record<string, string>): Promise<boolean> {
    const effective = fields(await this.http.mobile('GetEffectiveUserPlugins'));
    const present = list(effective['plugins']).some((raw: Object): boolean => {
      const item = fields(fields(raw)['plugin']); return str(item['fullRef']) === pluginId || String(item['id']) === pluginId;
    });
    const input = argument('pluginId', pluginId); input['variables'] = variables;
    await this.http.mobile(present ? 'UpdateUserPluginVariables' : 'InstallUserPlugin', input); return true;
  }
  async uninstallConnector(pluginId: string): Promise<boolean> { await this.http.mobile('UninstallUserPlugin', argument('pluginId', pluginId)); return true; }
  async setConnectorToolPermission(pluginNumericId: string, toolName: string, permission: string): Promise<boolean> {
    const body = argument('serverId', pluginNumericId); body['tools'] = argument(toolName, permission); await this.http.mobile('SetGrokBotMcpToolPermissions', body); return true;
  }
  async listAgentSkills(agentId: string): Promise<Array<AgentSkillWorkflowItem>> {
    return list(await this.http.rpc('getAgentWorkflows', idBody(agentId))).map((raw: Object): AgentSkillWorkflowItem => {
      const item = fields(raw); const value: AgentSkillWorkflowItem = { id: str(item['id']), name: str(item['name']), description: str(item['description']),
        version: num(item['version']), publishedByCurrentUser: flag(item['publishedByCurrentUser']), updatedAtMs: timestamp(item['updatedAtMs'] ?? item['updatedAt']) }; return value;
    });
  }
  async setSkillPublished(workflowId: string, action: string): Promise<boolean> {
    const methods: Record<string, string> = {}; methods['publish'] = 'publishSkill'; methods['sync'] = 'resyncPublishedSkill'; methods['unpublish'] = 'unpublishSkill';
    if (!['publish', 'sync', 'unpublish'].includes(action)) throw new Error('Invalid skill action');
    const body = argument('workflowId', workflowId); body['teamId'] = 1; await this.http.rpc(methods[action], body); return true;
  }
  async listAgentAutomations(agentId: string): Promise<Array<AgentAutomationItem>> {
    return automationList(await this.http.rpc('getAgentAutomations', idBody(agentId)));
  }
  async createAgentAutomation(agentId: string, draft: AgentAutomationDraft): Promise<Array<AgentAutomationItem>> {
    const body = idBody(agentId);
    body['spec'] = automationSpec(draft);
    return automationList(await this.http.rpc('createAgentAutomation', body));
  }
  async updateAgentAutomation(agentId: string, automationId: string, draft: AgentAutomationDraft): Promise<Array<AgentAutomationItem>> {
    const body = idBody(agentId);
    body['automationId'] = automationId;
    body['spec'] = automationSpec(draft);
    return automationList(await this.http.rpc('updateAgentAutomation', body));
  }
  async setAgentAutomationEnabled(agentId: string, automationId: string, isEnabled: boolean): Promise<Array<AgentAutomationItem>> {
    const body = idBody(agentId);
    body['automationId'] = automationId;
    body['isEnabled'] = isEnabled;
    return automationList(await this.http.rpc('setAgentAutomationEnabled', body));
  }
  async deleteAgentAutomation(agentId: string, automationId: string): Promise<Array<AgentAutomationItem>> {
    const body = idBody(agentId);
    body['automationId'] = automationId;
    return automationList(await this.http.rpc('deleteAgentAutomation', body));
  }
  async runAgentAutomationNow(agentId: string, automationId: string): Promise<boolean> {
    const body = idBody(agentId);
    body['automationId'] = automationId;
    try {
      return accepted(await this.http.rpc('runAgentAutomationNow', body));
    } catch (error) {
      if (!unsupported(error as Error)) {
        throw error as Error;
      }
      return flag(fields(await this.http.rpc('rerunAutomationFromCard', body))['ok']);
    }
  }
  async getAutomationWebhookCredential(agentId: string, automationId: string): Promise<AutomationWebhookCredential> {
    const body = idBody(agentId);
    body['automationId'] = automationId;
    const data = fields(await this.http.rpc('getAutomationWebhookCredential', body));
    const cred: AutomationWebhookCredential = {
      url: str(data['url']),
      key: str(data['key'])
    };
    return cred;
  }
  async getBotUsageQuickSummary(_agentId: string): Promise<BotUsageQuickSummary> {
    let usagePath = '/local/usage';
    try {
      const tz = i18n.getTimeZone().getID();
      if (tz && tz.trim().length > 0) {
        usagePath = '/local/usage?timeZone=' + encodeURIComponent(tz.trim());
      }
    } catch (error) { CoreLogger.warn('WorkspaceApi', 'getBotUsageQuickSummary', error as Error); }
    const data = fields(await this.http.json(usagePath, http.RequestMethod.GET, undefined, 10000));
    if (data['ok'] === false || Boolean(data['error'])) {
      const empty: BotUsageQuickSummary = {
        loaded: true,
        hasUsage: false,
        todayTokens: 0,
        todayRequests: 0,
        weekTokens: 0
      };
      return empty;
    }
    const periods = list(data['periods']).map(fields);
    const today = periods.find((p: Fields): boolean => str(p['id']) === 'today');
    const week = periods.find((p: Fields): boolean => str(p['id']) === '7d');
    const hasTodayTotal = today !== undefined && typeof today['total'] === 'number' && Number.isFinite(today['total'] as number);
    const hasRootTotal = typeof data['total'] === 'number' && Number.isFinite(data['total'] as number);
    const todayTokens = hasTodayTotal ? num(today!['total']) : (hasRootTotal ? num(data['total']) : 0);
    const hasTodayReqs = today !== undefined && typeof today['requests'] === 'number' && Number.isFinite(today['requests'] as number);
    const hasRootReqs = typeof data['requests'] === 'number' && Number.isFinite(data['requests'] as number);
    const todayRequests = hasTodayReqs ? num(today!['requests']) : (hasRootReqs ? num(data['requests']) : -1);
    const weekTokens = (week !== undefined && typeof week['total'] === 'number' && Number.isFinite(week['total'] as number))
      ? num(week['total'])
      : 0;
    const hasUsage = (hasTodayTotal || hasRootTotal) && (todayTokens > 0 || todayRequests > 0 || weekTokens > 0);
    const summary: BotUsageQuickSummary = {
      loaded: true,
      hasUsage: hasUsage,
      todayTokens: todayTokens,
      todayRequests: Math.max(0, todayRequests),
      weekTokens: weekTokens
    };
    return summary;
  }
}
