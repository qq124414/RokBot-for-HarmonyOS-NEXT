import { sign } from 'node:crypto';
import nodePath from 'node:path';
import { check, sendJson } from './security.mjs';

export const HARMONY_UPDATE_SCHEMA = 'rokbot-harmony-update/v1';
export const HARMONY_EXTENSIONS = new Set(['.hap', '.app']);

const CONTROL_CHAR_RE = /[\u0000-\u001f\u007f]/;
const INVALID_XML_CTRL_RE = /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/;
const UPDATES_INSTALLED = Symbol.for('rokbot.harmony.updatesInstalled');

export function assertHarmonyPackageExt(filename, platform) {
  const isHarmonyExt = HARMONY_EXTENSIONS.has(nodePath.extname(filename).toLowerCase());
  check((platform === 'harmony') === isHarmonyExt, 400, '不支持的安装包文件格式');
  return filename;
}

export function harmonyMetadata(input) {
  const metadata = {};
  const name = input.versionName ?? input.version;
  if (name !== undefined) {
    check(typeof name === 'string' && name.trim() && name.length <= 64 && !CONTROL_CHAR_RE.test(name), 400, '请填写版本号');
    metadata.versionName = name.trim();
  }
  const code = input.versionCode ?? input.build;
  if (code !== undefined) {
    check(
      (typeof code === 'number' || (typeof code === 'string' && /^\d+$/.test(code))) &&
        Number.isSafeInteger(Number(code)) && Number(code) > 0,
      400,
      '请填写有效的数字版本代码 (versionCode)',
    );
    metadata.versionCode = Number(code);
  }
  const bundle = input.bundleName ?? input.bundleId;
  if (bundle !== undefined) {
    check(typeof bundle === 'string' && bundle.length <= 128 && /^[A-Za-z][\w]*(?:\.[\w]+)+$/.test(bundle), 400, 'HarmonyOS 应用包名无效');
    metadata.bundleName = bundle;
  }
  for (const field of ['appGalleryUrl', 'enterpriseInstallUrl']) {
    if (input[field] === undefined) continue;
    const value = input[field];
    check(typeof value === 'string' && value.length <= 2048 && !CONTROL_CHAR_RE.test(value), 400, '安装链接无效');
    const link = value.trim();
    if (link) {
      const parsed = URL.parse(link);
      const storeLocation = field === 'appGalleryUrl' ? 'appgallery.huawei.com/app/detail' : 'enterprise/manifest';
      check(
        parsed && !parsed.username && !parsed.password && (
          parsed.protocol === 'https:' ||
          (parsed.protocol === 'store:' && `${parsed.host}${parsed.pathname}` === storeLocation)
        ),
        400,
        '安装链接无效',
      );
    }
    metadata[field] = link;
  }
  const notes = input.releaseNotes ?? input.notes;
  if (notes !== undefined) {
    check(typeof notes === 'string' && !INVALID_XML_CTRL_RE.test(notes), 400, '发布参数无效');
    metadata.releaseNotes = notes.trim().slice(0, 8192);
  }
  return metadata;
}

export function canonicalHarmonyManifestPayload(manifest) {
  return JSON.stringify(manifest, [
    'schema', 'track', 'available', 'versionName', 'versionCode', 'bundleName', 'sizeBytes', 'sha256',
    'releaseNotes', 'downloadUrl', 'appGalleryUrl', 'enterpriseInstallUrl', 'publishedAt',
    'version', 'build', 'bundleId', 'size', 'latest',
  ]);
}

export function buildHarmonyReleaseRecord({
  storeValue,
  releaseId,
  platform,
  defaultTarget,
  track,
  filename,
  sha256,
  size,
  publishedAt,
  input,
}) {
  const uploaded = storeValue?.harmonyUploads?.[filename.toLowerCase()];
  const metadata = {
    bundleName: 'dev.rokbot.local',
    versionCode: 1,
    appGalleryUrl: '',
    enterpriseInstallUrl: '',
    releaseNotes: '',
    ...(uploaded?.sha256 === sha256 ? uploaded.metadata : {}),
    ...harmonyMetadata(input),
  };
  check(metadata.versionName, 400, '请填写版本号');
  return {
    id: releaseId,
    platform,
    targetPlatform: defaultTarget,
    track,
    filename,
    sha256,
    size,
    publishedAt,
    ...metadata,
    version: metadata.versionName,
    build: String(metadata.versionCode),
    bundleId: metadata.bundleName,
  };
}

export function installHarmonyUpdates(UpdatesManager, { platformMap, resolvePlatformInfo, safeFilename }) {
  const proto = UpdatesManager?.prototype;
  if (!proto || proto.harmonyManifest?.[UPDATES_INSTALLED]) return false;

  const origHandleUpload = proto.handleUpload;
  const origPublish = proto.publish;
  const origRemove = proto.remove;
  const origBuildManifest = proto.buildManifest;
  const origManifestFor = proto.manifestFor;
  const origServeFile = proto.serveFile;

  const harmonyManifest = function harmonyManifest(release, origin, track) {
    const latest = release ? {
      versionName: release.versionName,
      versionCode: release.versionCode,
      bundleName: release.bundleName,
      sizeBytes: release.size,
      sha256: release.sha256,
      releaseNotes: release.releaseNotes,
      downloadUrl: `${origin}/local/updates/files/harmony/${encodeURIComponent(release.filename)}`,
      appGalleryUrl: release.appGalleryUrl,
      enterpriseInstallUrl: release.enterpriseInstallUrl,
      publishedAt: release.publishedAt,
      version: release.version,
      build: release.build,
      bundleId: release.bundleId,
      size: release.size,
    } : null;
    const manifest = { schema: HARMONY_UPDATE_SCHEMA, track, available: Boolean(release), ...latest, latest };
    return {
      ...manifest,
      signatureAlgorithm: 'ecdsa-p256-sha256',
      publicKeyPem: this.signingKey.publicKeyPem,
      publicKeySpkiBase64: this.signingKey.publicKeySpkiBase64,
      signature: sign('sha256', Buffer.from(canonicalHarmonyManifestPayload(manifest)), this.signingKey.privateKey).toString('base64'),
    };
  };
  harmonyManifest[UPDATES_INSTALLED] = true;
  proto.harmonyManifest = harmonyManifest;

  proto.handleUpload = async function handleUpload(request, url) {
    const rawPlatform = url?.searchParams.get('platform') ?? request.headers['x-update-platform'];
    const rawFilename = url?.searchParams.get('filename') ?? request.headers['x-update-filename'];
    const { platform } = resolvePlatformInfo(rawPlatform);
    const filename = safeFilename(rawFilename, { requireAllowedExt: true });
    assertHarmonyPackageExt(filename, platform);
    const metadata = platform === 'harmony' ? harmonyMetadata(Object.fromEntries(url?.searchParams ?? [])) : null;
    const result = await origHandleUpload.call(this, request, url);
    if (metadata) {
      const lowerFilename = filename.toLowerCase();
      if (Object.keys(metadata).length || this.store.value.harmonyUploads?.[lowerFilename]) {
        await this.store.mutate(state => {
          state.harmonyUploads ??= {};
          if (Object.keys(metadata).length) state.harmonyUploads[lowerFilename] = { sha256: result.sha256, metadata };
          else delete state.harmonyUploads[lowerFilename];
        });
      }
      return { ...result, ...metadata };
    }
    return result;
  };

  proto.publish = async function publish(input = {}, origin = '') {
    if (input && typeof input === 'object' && !Array.isArray(input)) {
      const { platform } = resolvePlatformInfo(input.platform);
      const filename = safeFilename(input.filename, { requireAllowedExt: true });
      assertHarmonyPackageExt(filename, platform);
    }
    return origPublish.call(this, input, origin);
  };

  proto.remove = async function remove(platformRaw, releaseId) {
    const { platform } = resolvePlatformInfo(platformRaw);
    const result = await origRemove.call(this, platformRaw, releaseId);
    if (platform === 'harmony' && this.store.value.harmonyUploads) {
      const activeNames = new Set(
        this.store.value.releases
          .filter(rel => rel.platform === 'harmony')
          .map(rel => String(rel.filename ?? '').toLowerCase()),
      );
      const staleKeys = Object.keys(this.store.value.harmonyUploads).filter(name => !activeNames.has(name));
      if (staleKeys.length > 0) {
        await this.store.mutate(state => {
          if (!state.harmonyUploads) return;
          for (const key of staleKeys) delete state.harmonyUploads[key];
        });
      }
    }
    return result;
  };

  proto.buildManifest = function buildManifest(release, origin, requestedFeedPlatform = null) {
    if (release?.platform === 'harmony') return this.harmonyManifest(release, origin, release.track);
    return origBuildManifest.call(this, release, origin, requestedFeedPlatform);
  };

  proto.manifestFor = function manifestFor(feedName, origin) {
    const match = /^([a-z0-9-]+?)(?:-(stable|nightly|dogfood))?\.json$/i.exec(feedName);
    if (match) {
      const feedPlatform = match[1].toLowerCase();
      const info = platformMap.get(feedPlatform);
      if (info?.platform === 'harmony') {
        const track = (match[2] ?? 'stable').toLowerCase();
        const release = this.latestReleaseFor(feedPlatform, track);
        return this.harmonyManifest(release ?? null, origin, track);
      }
    }
    return origManifestFor.call(this, feedName, origin);
  };

  proto.serveLocal = async function serveLocal(request, response, path, origin, authenticate) {
    const feed = /^\/local\/updates\/(?:((?:macos|windows|linux|darwin-arm64|darwin-x64|win32-x64|linux-x64|linux-arm64))\.json\/)?([A-Za-z0-9._-]+\.json)$/i.exec(path);
    if (request.method === 'GET' && feed) {
      authenticate(request);
      sendJson(response, 200, this.manifestFor(feed[2], origin));
      return true;
    }
    const file = /^\/local\/updates\/files\/([^/]+)\/([^/]+)$/.exec(path);
    if (!file) return false;
    authenticate(request);
    await this.serveFile(request, response, decodeURIComponent(file[1]), file[2]);
    return true;
  };

  proto.serveFile = async function serveFile(request, response, platformRaw, filenameRaw) {
    const { platform } = resolvePlatformInfo(platformRaw);
    const filename = safeFilename(filenameRaw, { requireAllowedExt: true });
    assertHarmonyPackageExt(filename, platform);
    return origServeFile.call(this, request, response, platformRaw, filenameRaw);
  };

  return true;
}
