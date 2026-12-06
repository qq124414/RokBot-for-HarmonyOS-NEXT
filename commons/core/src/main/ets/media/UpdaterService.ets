import { CoreLogger } from '../store/CoreLogger';
import { bundleManager, common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { request } from '@kit.BasicServicesKit';
import { fileIo, hash } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { Endpoint, HostError, HostHttp, hostSession } from '../network/HostHttp';
import { SecureStorage } from '../store/SecureStorage';
import { removeFile, writeChunk } from '../store/LocalFiles';
import { HarmonyUpdateManifest, UpdateDownloadProgress } from '../types/RokTypes';
import { Fields, fields, flag, messageOf, num, str } from '../api/Wire';

const SCHEMA: string = 'rokbot-harmony-update/v1';
const SIX_HOURS: number = 6 * 60 * 60 * 1000;
interface Checkpoint { checked: number; host: string; manifest: HarmonyUpdateManifest; }
function result(bytes: number, total: number, verified: boolean, path: string, error: string): UpdateDownloadProgress {
  const value: UpdateDownloadProgress = { downloadedBytes: bytes, totalBytes: total, verified: verified, localFilePath: path, error: error }; return value;
}
function filePath(url: string): string {
  const path = url.replace(/^https?:\/\/[^/?#]+/i, '');
  if (!/^\/local\/updates\/files\/harmony\/[^/?#\\]+\.hap$/i.test(path)) throw new Error('Not a Host Harmony update artifact');
  const name = decodeURIComponent(path.slice(path.lastIndexOf('/') + 1));
  if (/[\/\\\u0000-\u001f]/.test(name)) throw new Error('Invalid artifact filename'); return path;
}
export class UpdaterService {
  private readonly storage: SecureStorage;
  private readonly client: HostHttp;
  private context?: common.Context;
  constructor(storage: SecureStorage, client: HostHttp) { this.storage = storage; this.client = client; }
  init(context: common.Context): void { this.context = context; }
  async check(force: boolean): Promise<HarmonyUpdateManifest> {
    const device = await this.storage.loadConnection(); const host = device.displayServer + '/' + device.deviceId;
    const saved = await this.storage.read('updateManifest'); const now = Date.now();
    const installed = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    if (!force && saved) {
      const cache = JSON.parse(saved) as Checkpoint;
      if (cache.host === host && now >= cache.checked && now - cache.checked < SIX_HOURS) {
        cache.manifest.available = cache.manifest.available && cache.manifest.versionCode > installed.versionCode; return cache.manifest;
      }
    }
    let response: Fields;
    try { response = fields(await this.client.json('/local/updates/harmony.json')); }
    catch (error) {
      if (!(error instanceof HostError && error.code === 404)) throw error as Error;
      const unavailable: HarmonyUpdateManifest = { available: false, schema: SCHEMA, versionName: installed.versionName,
        versionCode: installed.versionCode, bundleName: installed.name, sizeBytes: 0, sha256: '', releaseNotes: '',
        downloadUrl: '', appGalleryUrl: '', enterpriseInstallUrl: '', publishedAt: '' };
      return unavailable;
    }
    const row = fields(response['latest'] ?? response);
    if (response['schema'] !== SCHEMA) throw new Error('Unsupported Harmony update manifest');
    const manifest: HarmonyUpdateManifest = { available: flag(response['available']), schema: SCHEMA, versionName: str(row['versionName']), versionCode: num(row['versionCode']),
      bundleName: str(row['bundleName']), sizeBytes: num(row['sizeBytes']), sha256: str(row['sha256']).toLowerCase(), releaseNotes: str(row['releaseNotes']),
      downloadUrl: str(row['downloadUrl']), appGalleryUrl: str(row['appGalleryUrl']), enterpriseInstallUrl: str(row['enterpriseInstallUrl']), publishedAt: str(row['publishedAt']) };
    if (manifest.available) {
      if (manifest.bundleName !== installed.name || !/^[\da-f]{64}$/.test(manifest.sha256) || !Number.isSafeInteger(manifest.sizeBytes) || manifest.sizeBytes <= 0) throw new Error('Invalid update manifest');
      filePath(manifest.downloadUrl); manifest.available = manifest.versionCode > installed.versionCode;
    }
    const cache: Checkpoint = { checked: now, host: host, manifest: manifest }; await this.storage.write('updateManifest', JSON.stringify(cache));
    const settings = await this.storage.loadAppSettings(); settings.lastCheckedUpdateAtMs = now; await this.storage.saveAppSettings(settings); return manifest;
  }
  private async tryAgentDownload(target: Endpoint, rel: string, tmpPath: string, expectedBytes: number,
    progress: (value: UpdateDownloadProgress) => void): Promise<boolean> {
    if (!this.context || target.insecure || !/^https:\/\//i.test(target.origin) || typeof request?.agent?.create !== 'function') {
      return false;
    }
    let task: request.agent.Task | undefined;
    try {
      const hdrs: Record<string, string> = {};
      if (target.token) hdrs['Authorization'] = 'Bearer ' + target.token;
      const cfg: request.agent.Config = {
        action: request.agent.Action.DOWNLOAD,
        url: target.origin + rel,
        saveas: tmpPath,
        overwrite: true,
        method: 'GET',
        headers: hdrs,
        mode: request.agent.Mode.FOREGROUND
      };
      task = await request.agent.create(this.context, cfg);
      const createdTask = task;
      await new Promise<void>((resolve: () => void, reject: (err: Error) => void): void => {
        createdTask.on('progress', (prog: request.agent.Progress): void => {
          progress(result(prog.processed, expectedBytes, false, '', ''));
        });
        createdTask.on('completed', (): void => resolve());
        createdTask.on('failed', (): void => reject(new Error('Transfer agent download failed')));
        createdTask.start().catch((e: Error): void => reject(e));
      });
      return true;
    } catch (error) { CoreLogger.warn('UpdaterService', 'tryAgentDownload', error as Error);
      removeFile(tmpPath);
      return false;
    } finally {
      if (task) {
        try { await request.agent.remove(task.tid); } catch (error) { CoreLogger.warn('UpdaterService', 'tryAgentDownload', error as Error); }
      }
    }
  }
  async download(manifest: HarmonyUpdateManifest, path: string, progress: (value: UpdateDownloadProgress) => void): Promise<UpdateDownloadProgress> {
    let bytes: number = 0; let tmp: string = ''; let streamError: string = '';
    try {
      if (!this.context || ![this.context.filesDir, this.context.cacheDir, this.context.tempDir].some((root: string): boolean => path.startsWith(root + '/')) ||
        path.split('/').includes('..') || !path.toLowerCase().endsWith('.hap')) throw new Error('Choose a .hap file in the app sandbox');
      if (manifest.schema !== SCHEMA || !manifest.available || !/^[\da-f]{64}$/i.test(manifest.sha256) || !Number.isSafeInteger(manifest.sizeBytes) || manifest.sizeBytes <= 0) throw new Error('Invalid update manifest');
      const rel = filePath(manifest.downloadUrl); const target = await this.client.endpoint();
      tmp = path + '.' + util.generateRandomUUID(true) + '.part';
      const usedAgent = await this.tryAgentDownload(target, rel, tmp, manifest.sizeBytes, progress);
      if (!usedAgent) {
        const headers: Record<string, string> = { 'X-RokBot-Foreground': this.client.inForeground ? '1' : '0' };
        if (target.token) headers['Authorization'] = 'Bearer ' + target.token;
        const session = hostSession(target); const req = new rcp.Request(target.origin + rel, 'GET', headers as rcp.RequestHeaders);
        const out = fileIo.openSync(tmp, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.NOFOLLOW | fileIo.OpenMode.TRUNC);
        let receiving: boolean = true; let lastReport: number = 0;
        try {
          req.configuration = {
            transfer: { autoRedirect: false, timeout: { connectMs: 10000, transferMs: 600000 } },
            security: { remoteValidation: target.insecure ? 'skip' : 'system' },
            tracing: { httpEventsHandler: { onDataReceive: (chunk: ArrayBuffer): number => {
              if (!receiving || streamError) return 0;
              try {
                if (bytes + chunk.byteLength > manifest.sizeBytes) throw new Error('Update exceeds advertised size');
                writeChunk(out.fd, chunk); bytes += chunk.byteLength;
                const now = Date.now();
                if (now - lastReport >= 100) { lastReport = now; progress(result(bytes, manifest.sizeBytes, false, '', '')); }
                return chunk.byteLength;
              } catch (error) {
                streamError = messageOf(error as Error) || 'Update write failed';
                try { session.cancel(req); } catch (cancelError) { CoreLogger.warn('UpdaterService', 'cancel', cancelError as Error); }
                return 0;
              }
            } } }
          };
          const reply = await session.fetch(req);
          if (streamError || reply.statusCode !== 200) throw new Error(streamError || 'Incomplete update (HTTP ' + reply.statusCode + ')');
          fileIo.fsyncSync(out.fd);
        } finally { receiving = false; fileIo.closeSync(out); }
      }
      bytes = fileIo.statSync(tmp).size;
      if (bytes !== manifest.sizeBytes) throw new Error('Incomplete update (' + String(bytes) + ' B)');
      if ((await hash.hash(tmp, 'sha256')).toLowerCase() !== manifest.sha256.toLowerCase()) throw new Error('Update SHA-256 mismatch');
      fileIo.renameSync(tmp, path); tmp = '';
      const complete = result(bytes, manifest.sizeBytes, true, path, ''); progress(complete); return complete;
    } catch (error) {
      const failed = result(bytes, manifest.sizeBytes, false, '', streamError || messageOf(error as Error)); progress(failed); return failed;
    } finally { if (tmp) removeFile(tmp); }
  }
}
