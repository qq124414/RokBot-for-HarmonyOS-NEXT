import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';

const etsRoot = new URL('../commons/core/', import.meta.url);
const core = new URL('src/main/ets/', etsRoot);
const kits = new Map([
  ['@kit.PerformanceAnalysisKit', 'export const hilog = { debug() {}, info() {}, warn() {}, error() {} };'],
  ['@kit.AbilityKit', `export const bundleManager = { BundleFlag: { GET_BUNDLE_INFO_DEFAULT: 0 },
    getBundleInfoForSelfSync: () => ({ name: 'dev.rokbot.local', versionName: '1.2', versionCode: 12 }) };
    export const abilityAccessCtrl = {}, wantAgent = { OperationType: { START_ABILITY: 1 }, WantAgentFlags: { UPDATE_PRESENT_FLAG: 1 }, getWantAgent: async info => info };`],
  ['@kit.ArkTS', `class ArkURL extends URL { static parseURL(value, base) { return new ArkURL(value, base); } get params() { return this.searchParams; } }
    export const url = { URL: ArkURL, URLParams: URLSearchParams };
    export const collections = { Array: class SharedArray {
      constructor(items) { this.length = items.length; Object.assign(this, items); Object.freeze(this); }
      *[Symbol.iterator]() { for (let index = 0; index < this.length; index++) yield this[index]; }
    } };
    export const ArkTSUtils = { ASON: {
      parse(raw) { return JSON.parse(raw, (_key, value) => Array.isArray(value) ? new collections.Array(value) : Object.freeze(value)); },
      stringify(value) { return JSON.stringify(value, (_key, item) => item instanceof collections.Array ? Array.from(item) : item); }
    } };
    export const taskpool = {}; export const util = { generateRandomUUID: () => "nonce", TextEncoder: class { encodeInto(text) { return new TextEncoder().encode(text); } },
    TextDecoder: { create(label) { const decoder = new TextDecoder(label); return { decodeToString: decoder.decode.bind(decoder) }; } },
    Base64Helper: class { encodeToStringSync(u8) { return Buffer.from(u8).toString('base64'); }
      decodeSync(str) { return new Uint8Array(Buffer.from(str, 'base64')); } } };`],
  ['@kit.ArkData', 'export const preferences = {}, relationalStore = {}, uniformTypeDescriptor = {};'],
  ['@kit.NaturalLanguageKit', 'export const textProcessing = {};'],
  ['@kit.ImageKit', 'export const image = {};'],
  ['@kit.AssetStoreKit', `export const asset = { Tag: { SECRET: 1, ALIAS: 2, ACCESSIBILITY: 3, CONFLICT_RESOLUTION: 4, RETURN_TYPE: 5 },
    Accessibility: { DEVICE_FIRST_UNLOCKED: 1 }, ConflictResolution: { OVERWRITE: 0 }, ReturnType: { ALL: 0 } };`],
  ['@kit.BasicServicesKit', 'export const BusinessError = Error, request = {};'],
  ['@kit.CoreSpeechKit', 'export const speechRecognizer = {}, textToSpeech = {};'],
  ['@kit.SpeechKit', 'export const TextReader = { async init() {}, async start() {}, async stop() {}, on() {}, off() {} };'],
  ['@kit.CallServiceKit', 'export const voipCall = {}, voipCallControl = {};'],
  ['@kit.AudioKit', 'export const audio = {};'],
  ['@kit.MediaKit', 'export const media = {};'],
  ['@kit.AVSessionKit', 'export const avSession = {};'],
  ['@kit.BackgroundTasksKit', 'export const backgroundTaskManager = {};'],
  ['librokbot_native.so', 'export default {};'],
  ['@kit.UniversalKeystoreKit', 'export const huks = {};'],
  ['@kit.CryptoArchitectureKit', 'export const cryptoFramework = {};'],
  ['@kit.LocalizationKit', 'export const i18n = { System: { getSystemLanguage: () => "en" } };'],
  ['@kit.NetworkKit', `export const http = { RequestMethod: { GET: 'GET', PUT: 'PUT', POST: 'POST', DELETE: 'DELETE' }, HttpDataType: { STRING: 'string', ARRAY_BUFFER: 'array_buffer' },
    createHttp() { throw new Error('Unexpected HTTP request'); } }; export const mdns = {}, webSocket = {},
    connection = { createNetConnection: () => ({ on() {}, register(callback) { callback(); } }) };`],
  ['@kit.NetworkBoostKit', 'export const netHandover = { on() {}, off() {} }, netQuality = { on() {}, off() {}, reportQoe() {} }, netBoost = {};'],
  ['@kit.RemoteCommunicationKit', 'export const rcp = {}, urpc = {};'],
  ['@kit.NotificationKit', `export const notificationManager = { isNotificationEnabled: async () => true,
    SlotType: { SOCIAL_COMMUNICATION: 2 }, ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 0 }, async publish() {} };`],
  ['@kit.PushKit', 'export const pushService = { getToken: async () => "huawei-token" };'],
  ['@kit.CoreFileKit', `import fs from 'node:fs'; import { createHash } from 'node:crypto';
    export const hash = { async hash(path, algorithm) { return createHash(algorithm).update(await fs.promises.readFile(path)).digest('hex').toUpperCase(); } };
    export const fileUri = {}; export const fileIo = { OpenMode: { CREATE: fs.constants.O_CREAT, WRITE_ONLY: fs.constants.O_WRONLY,
    READ_ONLY: fs.constants.O_RDONLY, READ_WRITE: fs.constants.O_RDWR, TRUNC: fs.constants.O_TRUNC, NOFOLLOW: fs.constants.O_NOFOLLOW },
    accessSync: fs.existsSync, mkdirSync: (path, recursive) => fs.mkdirSync(path, { recursive }),
    openSync: (path, flags) => ({ fd: fs.openSync(path, flags) }), statSync: path => typeof path === 'number' ? fs.fstatSync(path) : fs.statSync(path),
    readSync: (fd, buf, opts) => fs.readSync(fd, Buffer.from(buf), 0, opts?.length ?? buf.byteLength, opts?.offset ?? null),
    writeSync: (fd, bytes) => fs.writeSync(fd, Buffer.from(bytes)), copyFile: async (src, dst) => fs.copyFileSync(src, dst),
    copyFileSync: fs.copyFileSync, listFileSync: dir => fs.readdirSync(dir), fsyncSync: fs.fsyncSync,
    closeSync: file => fs.closeSync(file.fd), renameSync: fs.renameSync, unlinkSync: fs.unlinkSync };`]
]);

const loader = registerHooks({
  resolve(specifier, context, next) {
    if (context.parentURL?.startsWith(etsRoot.href)) {
      if (kits.has(specifier)) return { url: `kit:${specifier}`, shortCircuit: true };
      if (specifier.startsWith('.')) return { url: new URL(specifier + '.ets', context.parentURL).href, shortCircuit: true };
    }
    return next(specifier, context);
  },
  load(url, context, next) {
    if (url.startsWith('kit:')) return { format: 'module', source: kits.get(url.slice(4)), shortCircuit: true };
    if (!url.startsWith(etsRoot.href) || !url.endsWith('.ets')) return next(url, context);
    const rawEts = readFileSync(new URL(url), 'utf8').replace(/^\s*@Concurrent\s*$/gm, '');
    const stripped = stripTypeScriptTypes(rawEts);
    const imports = /^import\s*\{([^}]+)\}\s*from\s*('[^']+');/gm;
    const used = new Set(stripped.replace(imports, '').match(/\b\w+\b/g));
    const source = stripped.replace(imports, (_match, names, path) => {
      const live = names.split(',').map(name => name.trim()).filter(name => used.has(name));
      return live.length ? `import { ${live.join(', ')} } from ${path};` : '';
    });
    return { format: 'module', source, shortCircuit: true };
  }
});

const { SseFramer } = await import(new URL('network/SseFramer.ets', core));
const { SseStreamClient } = await import(new URL('network/SseStreamClient.ets', core));
const { RokGatewayClient } = await import(new URL('network/RokGatewayClient.ets', core));
const { connection, http } = await import('kit:@kit.NetworkKit');
const { notificationManager } = await import('kit:@kit.NotificationKit');
const bridge = await import(new URL('store/FormSnapshotBridge.ets', core));
const { RokCore, getRokCore } = await import(new URL('RokCore.ets', core));
const { loopbackPort, parseQrPairPayload } = await import(new URL('network/PairProtocol.ets', core));
const { HostError, HostHttp, closeHostSessions } = await import(new URL('network/HostHttp.ets', core));

function mockRcpSessions(t, createSession) {
  rcp.Request = class { constructor(url, method, headers, content) { Object.assign(this, { url, method, headers, content }); } };
  rcp.createSession = createSession;
  t.after(() => { closeHostSessions(); delete rcp.createSession; delete rcp.Request; });
}

// The app reaches the Host through pooled rcp sessions. Tests script that transport with a small
// client object: request() answers plain calls, requestInStream() holds an event stream open.
function mockTransport(t, createClient) {
  const live = new Map();
  mockRcpSessions(t, () => ({ close() {}, cancel(sent) { live.get(sent)?.destroy(); },
    async fetch(sent) {
      const client = createClient(); live.set(sent, client);
      const timeout = sent.configuration.transfer.timeout, events = sent.configuration.tracing?.httpEventsHandler;
      const options = { method: sent.method, header: sent.headers, extraData: sent.content, connectTimeout: timeout.connectMs, readTimeout: timeout.transferMs };
      if (events) {
        client.on('headersReceive', events.onHeaderReceive); client.on('dataReceive', events.onDataReceive);
        return { statusCode: await client.requestInStream(sent.url, options), headers: {}, toString: () => '' };
      }
      const reply = await client.request(sent.url, options);
      return { statusCode: reply.responseCode, headers: reply.header ?? {}, body: reply.result, toString: () => typeof reply.result === 'string' ? reply.result : '' };
    } }));
}
const { HostPairer } = await import(new URL('network/HostPairer.ets', core));
const { PushBridge } = await import(new URL('media/PushBridge.ets', core));
const { UpdaterService } = await import(new URL('media/UpdaterService.ets', core));
const { agentSummary, attachmentMime, dedupeRepeatedProse, derivePendingBackgroundTask, groupName, normalizeEntry, pendingBoxHandoff, transcriptPage } = await import(new URL('api/ConversationProtocol.ets', core));
const deriveBackgroundTasksFromRawTail = (await import(new URL('api/ConversationProtocol.ets', core))).deriveBackgroundTasksFromRawTail;
const { cloneAgent } = await import(new URL('types/RokClone.ets', core));
const { libraryName } = await import(new URL('api/AttachmentTransfer.ets', core));
const har = await import(new URL('Index.ets', etsRoot));
const { encodePcm16MonoWav, extensionForMime } = har;
const { uniformTypeDescriptor } = await import('kit:@kit.ArkData');
const { textProcessing } = await import('kit:@kit.NaturalLanguageKit');
const { image } = await import('kit:@kit.ImageKit');
const { RokLocalStore } = await import(new URL('store/RokLocalStore.ets', core));
const { preferences, relationalStore } = await import('kit:@kit.ArkData');
const { WorkspaceApi } = await import(new URL('api/WorkspaceApi.ets', core));
const { ModelSuggestionApi } = await import(new URL('api/ModelSuggestionApi.ets', core));
const { RokHostApi, getActiveBundleName, setActiveBundleName, isLocalBundleFileUri } = await import(new URL('api/RokHostApi.ets', core));
const { SecureStorage } = await import(new URL('store/SecureStorage.ets', core));
const { fileUri, hash } = await import('kit:@kit.CoreFileKit');
const { audio } = await import('kit:@kit.AudioKit');
const { asset } = await import('kit:@kit.AssetStoreKit');
const { rcp } = await import('kit:@kit.RemoteCommunicationKit');
const { speechRecognizer, textToSpeech } = await import('kit:@kit.CoreSpeechKit');
const { TextReader } = await import('kit:@kit.SpeechKit');
const { abilityAccessCtrl } = await import('kit:@kit.AbilityKit');
const { avSession } = await import('kit:@kit.AVSessionKit');
const { backgroundTaskManager } = await import('kit:@kit.BackgroundTasksKit');
const { webSocket } = await import('kit:@kit.NetworkKit');
const { media } = await import('kit:@kit.MediaKit');
const { VoiceCallManager } = await import(new URL('media/VoiceCallManager.ets', core));
const { SpeechService } = await import(new URL('media/SpeechService.ets', core));
const { fileIo } = await import('kit:@kit.CoreFileKit');
const { bundleManager } = await import('kit:@kit.AbilityKit');
const { ArkTSUtils, collections, taskpool, util } = await import('kit:@kit.ArkTS');
const { netHandover, netQuality } = await import('kit:@kit.NetworkBoostKit');
const { default: nativeBridge } = await import('kit:librokbot_native.so');
const { hilog } = await import('kit:@kit.PerformanceAnalysisKit');
const { RokTaskPool } = await import(new URL('concurrent/RokTaskPool.ets', core));
const { atomicWriteAsync } = await import(new URL('store/LocalFiles.ets', core));
const { CoreLogger } = await import(new URL('store/CoreLogger.ets', core));
const { fields, list } = await import(new URL('api/Wire.ets', core));
loader.deregister();

function mockCapabilities(t, ...supported) {
  const previous = Object.getOwnPropertyDescriptor(globalThis, 'canIUse');
  globalThis.canIUse = capability => supported.includes(capability);
  t.after(() => { if (previous) Object.defineProperty(globalThis, 'canIUse', previous); else delete globalThis.canIUse; });
}

function mockKitEvents(t, kit) {
  const handlers = new Map();
  const on = t.mock.method(kit, 'on', (name, handler) => {
    assert.ok(!handlers.has(name), `duplicate ${name}`); handlers.set(name, handler);
  });
  const off = t.mock.method(kit, 'off', (name, handler) => {
    assert.equal(handlers.get(name), handler); handlers.delete(name);
  });
  return { handlers, on, off };
}

function mockFormStores(t) {
  const disk = new Map(), cache = new Map(), calls = [];
  preferences.removePreferencesFromCacheSync = (_context, name) => { calls.push(['evict', name]); cache.delete(name); };
  preferences.getPreferencesSync = (_context, { name }) => {
    calls.push(['get', name]);
    if (!disk.has(name)) disk.set(name, new Map());
    if (!cache.has(name)) cache.set(name, new Map(disk.get(name)));
    const local = cache.get(name);
    const flush = () => disk.set(name, new Map(local));
    return { getSync: (key, fallback) => local.get(key) ?? fallback, putSync: (key, value) => local.set(key, value),
      deleteSync: key => local.delete(key), flush, flushSync: flush };
  };
  t.after(() => { delete preferences.removePreferencesFromCacheSync; delete preferences.getPreferencesSync; });
  return { disk, calls };
}

test('bundle file URIs compare a literal authority, not a pattern or a partial host', t => {
  const original = getActiveBundleName(); t.after(() => setActiveBundleName(original));
  setActiveBundleName('com.example+beta');
  assert.equal(getActiveBundleName(), 'com.example+beta');
  assert.equal(isLocalBundleFileUri('FILE://COM.EXAMPLE+BETA/path'), true);
  for (const host of ['dev.rokbot.local', 'comXexample+beta', 'com.examplebeta', 'com.example+beta.evil', 'com.example+beta@evil']) {
    assert.equal(isLocalBundleFileUri(`file://${host}/path`), false);
  }
});

test('Form bridge evicts both cached preference files before every read or mutation', async t => {
  const { disk, calls } = mockFormStores(t), context = {};
  const blank = { paired: false, hostName: '', online: false, totalUnread: 0, recentAgents: [], updatedAtMs: 0 };
  const snapshotStore = 'rokbot_harmony_store', idsStore = 'rokbot_form_ids_store';
  assert.deepEqual(bridge.readWidgetSnapshotSync(context), blank);
  for (const raw of ['[{}]', '{', 'false', 'null']) {
    disk.get(snapshotStore).set('widgetSnapshotJson', raw);
    assert.deepEqual(JSON.parse(bridge.readWidgetSnapshotJsonSync(context)), blank);
  }
  const raw = { online: true, totalUnread: -3, paired: 'true', recentAgents: [null, 1, { id: {} }, { id: 'bot', name: 'Rok', running: 1 }] };
  await bridge.writeWidgetSnapshot(context, raw);
  assert.deepEqual(bridge.readWidgetSnapshotSync(context), { ...blank, online: true,
    recentAgents: [{ id: 'bot', name: 'Rok', avatarColor: '', statusText: '', unreadCount: 0, running: false }] });
  disk.get(snapshotStore).set('widgetSnapshotJson', '{"hostName":"from other process"}');
  assert.equal(bridge.readWidgetSnapshotSync(context).hostName, 'from other process');
  await bridge.clearWidgetSnapshot(context); assert.deepEqual(bridge.readWidgetSnapshotSync(context), blank);
  bridge.rememberTrackedFormIdSync(context, '1', false);
  disk.get(idsStore).set('formIds', '["1",false,"2","1"]');
  bridge.rememberTrackedFormIdSync(context, '3', false);
  bridge.rememberTrackedFormIdSync(context, '1', true);
  assert.deepEqual(bridge.readTrackedFormIdsSync(context), ['2', '3']);
  disk.get(idsStore).set('formIds', '{');
  bridge.rememberTrackedFormIdSync(context, 'recovered', false);
  assert.deepEqual(bridge.readTrackedFormIdsSync(context), ['recovered']);
  for (let index = 0; index < calls.length; index += 2) assert.deepEqual(calls.slice(index, index + 2), [['evict', calls[index][1]], ['get', calls[index][1]]]);
  const source = readFileSync(new URL('store/FormSnapshotBridge.ets', core), 'utf8');
  assert.deepEqual([...source.matchAll(/from '([^']+)'/g)].map(match => match[1]).sort(),
    ['@kit.AbilityKit', '@kit.ArkData', '@kit.PerformanceAnalysisKit', '../types/RokTypes'].sort());
});

test('legacy form IDs remain readable and migrate on the first remember call', t => {
  const { disk } = mockFormStores(t), context = {}, name = 'rokbot_form_ids_store';
  disk.set(name, new Map([['formIdsJson', '["first","second"]']]));
  assert.deepEqual(bridge.readTrackedFormIdsSync(context), ['first', 'second']);
  bridge.rememberTrackedFormIdSync(context, 'first', false);
  assert.deepEqual([...disk.get(name)], [['formIds', '["first","second"]']]);
  disk.get(name).set('formIds', '[]');
  disk.get(name).set('formIdsJson', '["stale"]');
  bridge.rememberTrackedFormIdSync(context, 'new', false);
  assert.deepEqual([...disk.get(name)], [['formIds', '["new"]']]);
});

test('UI and extension cold starts tolerate existing directories and mkdir races', async t => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-relaunch-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const context = { filesDir: directory, cacheDir: directory, getApplicationContext() { return this; } };
  const mediaDir = join(directory, 'rok_media_cache'), stagingDir = join(directory, 'preview_staging');
  fileIo.mkdirSync(mediaDir, true); fileIo.mkdirSync(stagingDir, true);
  t.mock.method(fileIo, 'accessSync', path => path === mediaDir && existsSync(path));
  const mkdir = t.mock.method(fileIo, 'mkdirSync', path => {
    assert.ok(existsSync(path)); throw { code: 13900015, message: 'File exists' };
  });
  const warn = t.mock.method(CoreLogger, 'warn');
  for (const entryPoint of ['init', 'initExtension']) {
    const api = new RokCore();
    t.mock.method(api.secure, 'init', async () => {});
    t.mock.method(api.secure, 'loadConnection', async () => ({ serverUrl: '', token: '' }));
    t.mock.method(api.local, 'init', async () => {});
    t.mock.method(api, 'watchNetwork', () => {});
    await api[entryPoint](context);
    assert.equal(api.workspace.stagingDirectory(), stagingDir);
  }
  assert.deepEqual(mkdir.mock.calls.map(call => call.arguments), [[stagingDir, true], [stagingDir, true]]);
  assert.equal(warn.mock.callCount(), 0);
});

test('extension cold start shares initialization, never starts UI services and uses ephemeral Tailcat ports', async t => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-extension-'));
  const original = getActiveBundleName(); t.after(() => { rmSync(directory, { recursive: true, force: true }); setActiveBundleName(original); });
  const context = { filesDir: directory, cacheDir: directory, getApplicationContext() { return this; } };
  const api = new RokCore(), ports = [];
  const identity = '{"id":"one"}';
  const record = { serverUrl: 'http://127.0.0.1:9123', displayServer: 'tailcat://connect/tcPeer?port=443', tailcat: true,
    tailcatPort: 443, token: 'device-token', deviceId: 'dev' };
  t.mock.method(bundleManager, 'getBundleInfoForSelfSync', () => ({ name: 'com.custom.extension' }));
  const startup = t.mock.method(api.secure, 'init', async () => {});
  t.mock.method(api.secure, 'loadConnection', async () => record);
  t.mock.method(api.secure, 'getTailcatIdentity', async () => identity);
  const sql = t.mock.method(api.local, 'init', async () => {});
  const monitor = t.mock.method(connection, 'createNetConnection', () => ({ register(cb) { cb(); }, on() {} }));
  mockCapabilities(t, 'SystemCapability.Communication.NetworkBoost.Core', 'SystemCapability.AI.Component.TextReader');
  t.mock.method(netHandover, 'on'); const quality = mockKitEvents(t, netQuality);
  const readerInit = t.mock.method(TextReader, 'init');
  nativeBridge.vncBridgeStop = t.mock.fn(); nativeBridge.tailcatStop = t.mock.fn();
  nativeBridge.tailcatStart = config => { const { localPort } = JSON.parse(config); ports.push(localPort);
    return JSON.stringify({ handle: 1, status: { listening: true, localURL: 'http://127.0.0.1:' + (localPort || 9876) } }); };
  t.after(() => { api.stopRealtimeStreams(); for (const key of ['vncBridgeStop', 'tailcatStop', 'tailcatStart']) delete nativeBridge[key]; });
  await Promise.all([api.initExtension(context), api.initExtension(context)]);
  assert.equal(getActiveBundleName(), 'com.custom.extension');
  assert.ok(existsSync(api.workspace.stagingDirectory()));
  assert.equal(await api.ensureTransportReady(), 'http://127.0.0.1:9876');
  assert.deepEqual(ports, [0]); assert.equal(startup.mock.callCount(), 1);
  assert.deepEqual([sql, monitor, netHandover.on, nativeBridge.vncBridgeStop].map(fn => fn.mock.callCount()), [0, 0, 0, 0]);
  assert.equal(quality.on.mock.callCount(), 0);
  assert.equal(await api.readAloudWithSystemPanel('entry', '', '', 'Read this'), false);
  assert.equal(readerInit.mock.callCount(), 0);
  await Promise.all([api.init(context), api.init(context)]);
  await api.initExtension(context);
  assert.equal(await api.ensureTransportReady(), record.serverUrl);
  assert.deepEqual(ports, [0, 9123]);
  assert.deepEqual([startup, sql, monitor, netHandover.on, nativeBridge.vncBridgeStop].map(fn => fn.mock.callCount()), [1, 1, 1, 1, 0]);
  assert.equal(quality.on.mock.callCount(), 2);
  assert.equal(readerInit.mock.callCount(), 0);
  assert.equal(await api.readAloudWithSystemPanel('entry', '', '', 'Read this'), true);
  assert.equal(readerInit.mock.calls[0].arguments[0], context);
  assert.deepEqual(readerInit.mock.calls[0].arguments[1], { isMinibarNeeded: true, keepBackgroundRunning: true, isVoiceBrandVisible: false });
  const report = t.mock.method(netQuality, 'reportQoe');
  for (const state of ['online', 'reconnecting', 'offline', 'offline']) api.networkBoost.reportTransport(state);
  assert.deepEqual(report.mock.calls.map(call => call.arguments[0].qoeType), ['good', 'unknown', 'noData']);
  await api.speech.stopSystemReader();
});

test('secure JSON readers merge defaults, validate types, and distinguish malformed JSON from storage failure', async () => {
  const storage = new SecureStorage(); storage.deviceId = 'installation';
  const read = () => Promise.all([storage.loadConnection(), storage.loadAppSettings(), storage.loadPushConfig(), storage.loadWidgetSnapshot()]);
  storage.read = async () => ''; const defaults = await read();
  for (const invalid of ['null', '1', '[1]', '{invalid']) { storage.read = async () => invalid; assert.deepEqual(await read(), defaults); }
  const partial = { token: 0, serverUrl: 'https://host', allowInsecure: 1, tailcatPort: '9000', biometricLockEnabled: true,
    autoLockGraceMs: '1200', provider: 'ntfy', notificationAuthorized: 'false', recentAgents: false, totalUnread: 3 };
  storage.read = async () => JSON.stringify(partial);
  assert.deepEqual(await read(), [{ ...defaults[0], serverUrl: 'https://host', tailcatPort: 9000 },
    { ...defaults[1], biometricLockEnabled: true, autoLockGraceMs: 1200 }, { ...defaults[2], provider: 'ntfy' }, { ...defaults[3], totalUnread: 3 }]);
  assert.equal(defaults[0].clientDeviceId, 'installation'); assert.equal(defaults[1].autoLockGraceMs, 0);
  storage.read = async () => { throw new Error('keystore offline'); }; await assert.rejects(read(), /keystore offline/);
});

test('atomicWriteAsync loops over short writes, syncs before rename, and leaves destination intact on failure', async t => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-atomic-')), path = join(directory, 'data');
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const bytes = Uint8Array.of(1, 2, 3, 4, 5).buffer;
  await atomicWriteAsync(path, bytes); assert.deepEqual([...readFileSync(path)], [...new Uint8Array(bytes)]);
  const trace = []; let failure = '';
  const wrap = (name, perform) => async (...args) => { trace.push(name); if (name === failure) throw new Error(name); return perform(...args); };
  Object.assign(fileIo, { open: wrap('open', fileIo.openSync), write: wrap('write', (fd, buf) => fileIo.writeSync(fd, buf.slice(0, 2))),
    fsync: wrap('fsync', fileIo.fsyncSync), close: wrap('close', fileIo.closeSync), rename: wrap('rename', fileIo.renameSync), unlink: wrap('unlink', fileIo.unlinkSync) });
  t.after(() => { for (const method of ['open', 'write', 'fsync', 'close', 'rename', 'unlink']) delete fileIo[method]; });
  await atomicWriteAsync(path, bytes); assert.deepEqual(trace, ['open', 'write', 'write', 'write', 'fsync', 'close', 'rename']);
  for (const stage of ['write', 'fsync', 'rename']) {
    failure = stage; trace.length = 0;
    await assert.rejects(atomicWriteAsync(path, Uint8Array.of(9).buffer), new RegExp(stage));
    assert.deepEqual([...readFileSync(path)], [1, 2, 3, 4, 5]); assert.deepEqual(fileIo.listFileSync(directory), ['data']);
    assert.ok(trace.includes('close')); assert.equal(trace.at(-1), 'unlink');
  }
});

test('base64 helpers use workers only above threshold, preserve sliced inputs, and survive dispatch failure', async t => {
  let dispatches = 0, fail = false;
  taskpool.Priority = { MEDIUM: 1 };
  taskpool.Task = class { constructor(fn, input) { this.run = () => fn(input); } setTransferList(list) { assert.deepEqual(list, []); } };
  taskpool.execute = async task => { dispatches++; if (fail) throw new Error('worker unavailable'); return task.run(); };
  t.after(() => { delete taskpool.Task; delete taskpool.Priority; delete taskpool.execute; });
  assert.equal(await RokTaskPool.encodeBase64Async(Uint8Array.of(1, 2)), 'AQI=');
  assert.deepEqual(await RokTaskPool.decodeBase64Async('AQI='), Uint8Array.of(1, 2)); assert.equal(dispatches, 0);
  const large = new Uint8Array(32 * 1024 + 2).fill(254).subarray(1, -1);
  for (const unavailable of [false, true]) {
    fail = unavailable;
    const encoded = await RokTaskPool.encodeBase64Async(large); assert.equal(encoded, Buffer.from(large).toString('base64'));
    assert.deepEqual(await RokTaskPool.decodeBase64Async(encoded), large);
  }
  assert.equal(dispatches, 4);
});

test('ASON uses the worker at 16 KiB, keeps sendable objects intact, and falls back without a worker or ASON', async t => {
  const parse = t.mock.method(ArkTSUtils.ASON, 'parse');
  const execute = t.mock.fn(async task => task.run());
  Object.assign(taskpool, { Task: class { constructor(fn, raw) { this.run = () => fn(raw); } }, Priority: { MEDIUM: 1 }, execute });
  t.after(() => { delete taskpool.Task; delete taskpool.Priority; delete taskpool.execute; });
  const base = '{"items":[{"id":"one"}],"padding":""}';
  const atLimit = base.replace('""', `"${'x'.repeat(16 * 1024 - base.length)}"`);
  const below = atLimit.replace('x', '');
  const small = await RokTaskPool.parseJsonSendableAsync(below);
  assert.equal(execute.mock.callCount(), 0);
  assert.equal(fields(small), small);
  assert.ok(small.items instanceof collections.Array);
  assert.deepEqual(fields(small.items), {});
  assert.equal(fields(list(small.items)[0]).id, 'one');
  const large = await RokTaskPool.parseJsonSendableAsync(atLimit);
  assert.equal(execute.mock.callCount(), 1);
  assert.equal(large, parse.mock.calls[1].result);
  assert.equal(await RokTaskPool.parseJsonSendableAsync('null'), null);
  execute.mock.mockImplementationOnce(async () => { throw new Error('no worker'); });
  assert.equal((await RokTaskPool.parseJsonSendableAsync(atLimit)).padding, large.padding);
  assert.deepEqual(parse.mock.calls.map(call => call.arguments[0]), [below, atLimit, 'null', atLimit]);
  try {
    ArkTSUtils.ASON.parse = undefined;
    assert.deepEqual(await RokTaskPool.parseJsonSendableAsync(base), JSON.parse(base));
    await assert.rejects(RokTaskPool.parseJsonSendableAsync('{'), SyntaxError);
  } finally { ArkTSUtils.ASON.parse = parse; }
});

test('changing account clears the shared snapshot and waits for pending cache writes', async t => {
  const api = new RokCore(); const context = {}; mockFormStores(t);
  api.context = context;
  const directory = mkdtempSync(join(tmpdir(), 'rok-media-race-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  api.host.configurePaths(directory, directory);
  api.activate({ serverUrl: 'https://old', displayServer: 'Old', token: 'old', deviceId: '1' });
  t.mock.method(api.secure, 'write', async () => {});
  await api.saveWidgetSnapshot(bridge.normalizeWidgetSnapshot({ hostName: 'Old' }));
  const syncStarted = Promise.withResolvers(), release = Promise.withResolvers();
  Object.assign(fileIo, { open: fileIo.openSync, write: fileIo.writeSync, close: fileIo.closeSync, rename: fileIo.renameSync,
    async fsync(fd) { syncStarted.resolve(); await release.promise; fileIo.fsyncSync(fd); } });
  fileUri.getUriFromPath = path => 'file://' + getActiveBundleName() + path;
  t.after(() => { for (const key of ['open', 'write', 'close', 'rename', 'fsync']) delete fileIo[key]; delete fileUri.getUriFromPath; });
  t.mock.method(api.http, 'json', async () => ({ dataUrl: 'data:image/png;base64,AQ==' }));
  const pending = api.resolveAttachmentDataUrl('/workspace/photo.png', 'bot');
  await syncStarted.promise;
  const change = api.replace({ serverUrl: 'https://new', displayServer: 'New', token: 'new', deviceId: '2' });
  release.resolve();
  await change;
  assert.equal(await pending, ''); assert.deepEqual(fileIo.listFileSync(directory), []);
  assert.deepEqual(await api.loadWidgetSnapshot(), bridge.normalizeWidgetSnapshot());
});

test('structured diagnostics redact bearer credentials and URL query secrets', t => {
  const warn = t.mock.method(hilog, 'warn');
  CoreLogger.warn('network', 'connect', new Error('Bearer private1 https://host/?access_token=private2&client_secret=private3&ok=yes'));
  const args = warn.mock.calls[0].arguments;
  assert.equal(args[0], 0x0D00); assert.doesNotMatch(args.join(' '), /private[123]/); assert.match(args.at(-1), /ok=yes/);
});

test('SSE preserves frame boundaries, IDs and multiline data at every chunk split', () => {
  const wire = ': ping\r\n\r\nid: 27\r\nevent: update\r\ndata: first\r\ndata:  second\r\n\r\nid: bad\0id\ndata: last\n\n';
  for (let split = 0; split <= wire.length; split++) {
    const framer = new SseFramer();
    const frames = [...framer.push(wire.slice(0, split)), ...framer.push(wire.slice(split))];
    assert.deepEqual(frames, [
      { id: '27', event: 'update', data: 'first\n second' }, { event: 'message', data: 'last' }
    ], `split at ${split}`);
  }
});

test('SSE holds an incomplete event and preserves an empty ID reset', () => {
  const framer = new SseFramer();
  assert.deepEqual(framer.push('id:\n\ndata: part'), [{ id: '', event: 'message', data: '' }]);
  assert.deepEqual(framer.push('ial\n'), []);
  assert.deepEqual(framer.push('\n'), [{ event: 'message', data: 'partial' }]);
});

test('SSE accepts padded content types, isolates a throwing sink, and advances the reconnect cursor', async (t) => {
  const requests = [];
  mockTransport(t, () => {
    const handlers = {};
    const closed = Promise.withResolvers();
    return { on(name, handler) { handlers[name] = handler; }, destroy() { closed.resolve(200); },
      requestInStream(url, options) { requests.push({ handlers, headers: options.header }); return closed.promise; } };
  });
  const online = [], delivered = [];
  const stream = new SseStreamClient('/events', async () => ({ origin: 'https://host', token: 'token' }), {
    online(up) { online.push(up); }, frame(block) {
      if (block.data === 'bad') throw new Error('Rejected frame');
      delivered.push(block.data);
    }
  });
  t.after(() => stream.stop());
  stream.reconnect();
  await new Promise(setImmediate);
  const receive = requests[0].handlers;
  receive.headersReceive({ 'Content-Type': '  Text/Event-Stream; charset=utf-8  ' });
  receive.dataReceive(new TextEncoder().encode('id: 1\ndata: bad\n\nid: 2\ndata: ok\n\n').buffer);
  receive.dataReceive(new TextEncoder().encode('id: 3\ndata: next\n\nid: 4\ndata: bad\n\n').buffer);
  assert.ok(online.length > 0 && online.every(up => up));
  assert.deepEqual(delivered, ['ok', 'next']);
  stream.reconnect();
  await new Promise(setImmediate);
  assert.equal(requests[1].headers['Last-Event-ID'], '4');
});

test('gateway ignores non-JSON on both streams and extracts agent IDs in Host precedence order', async t => {
  const sinks = new Map(), events = [], notifications = [];
  t.mock.method(SseStreamClient.prototype, 'reconnect', function () { sinks.set(this.path, this.sink); });
  const gateway = new RokGatewayClient(async () => { throw new Error('Unexpected connection'); });
  t.after(() => gateway.stop());
  gateway.start({ onStateChanged() {}, onEventFrame(frame) { events.push(frame); },
    onNotificationFrame(...args) { notifications.push(args); } });
  const event = sinks.get('/events'), notification = sinks.get('/notifications/events');
  event.frame({ data: 'ping' });
  notification.frame({ event: 'notification', data: '{' });
  notification.frame({ event: 'message', data: '{}' });
  await new Promise(setImmediate);
  assert.deepEqual([events, notifications], [[], []]);

  const candidates = { agentId: 'direct', activeAgentId: 'active', agent: { id: 'nested' },
    entry: { agentId: 'entry-agent' }, update: { agentId: 'update-agent' }, id: 'payload-id' };
  for (const [key, expected] of [['agentId', 'direct'], ['activeAgentId', 'active'], ['agent', 'nested'],
    ['entry', 'entry-agent'], ['update', 'update-agent'], ['id', 'payload-id'], ['', 'outer']]) {
    const rawJson = JSON.stringify({ channel: 'agent-upserted', payload: candidates, agentId: 'outer' });
    event.frame({ id: '42', event: 'message', data: rawJson });
    await new Promise(setImmediate);
    assert.deepEqual(events.at(-1), { id: '42', event: 'message', channel: 'agent-upserted', rawJson, agentId: expected, parsed: JSON.parse(rawJson) });
    delete candidates[key];
  }
  notification.frame({ id: 'n', event: 'notification', data: '{"title":"Ready","body":"Done","agentId":"bot"}' });
  assert.deepEqual(notifications, [['Ready', 'Done', 'bot', 'n']]);
  const parse = t.mock.method(JSON, 'parse');
  event.frame({ data: '{"channel":"transcript","payload":{"type":"cleared","agentId":"bot"}}' });
  await new Promise(setImmediate);
  assert.equal(attachmentApi({}).parseRealtimeFrame(events.at(-1)).kind, 'transcript_cleared');
  assert.equal(parse.mock.callCount(), 1);
});

test('SSE dispatch preserves sendables and wire order; a stopped or revoked session drops pending parses', async t => {
  const parsed = t.mock.method(ArkTSUtils.ASON, 'parse');
  let worker = Promise.withResolvers();
  Object.assign(taskpool, { Task: class { constructor(fn, raw) { this.run = () => fn(raw); } }, Priority: { MEDIUM: 1 },
    execute: async task => { await worker.promise; return task.run(); } });
  t.after(() => { delete taskpool.Task; delete taskpool.Priority; delete taskpool.execute; });
  const streams = installStreamTransport(t), frames = [];
  const gateway = new RokGatewayClient(async () => ({ origin: 'https://host' }));
  t.after(() => gateway.stop());
  const callbacks = { onStateChanged() {}, onUnauthorized() {}, onEventFrame: frame => frames.push(frame) };
  const payload = { agentId: 'bot', type: 'snapshot', entries: [{ id: 'reply', blocks: [{ type: 'text', text: 'Hello' }] }] };
  const large = JSON.stringify({ channel: 'transcript', payload, padding: 'x'.repeat(16 * 1024) });
  const small = '{"channel":"transcript","payload":{"agentId":"bot","type":"cleared"}}';
  gateway.start(callbacks); await new Promise(setImmediate);
  const receive = streams[0].handlers;
  receive.headersReceive({ 'Content-Type': 'text/event-stream' });
  receive.dataReceive(new TextEncoder().encode(`id: 1\ndata: ${large}\n\nid: 2\ndata: ${small}\n\n`).buffer);
  await new Promise(setImmediate);
  assert.deepEqual(frames, []);
  worker.resolve(); await new Promise(setImmediate);
  assert.deepEqual(frames.map(frame => [frame.id, frame.rawJson]), [['1', large], ['2', small]]);
  assert.equal(frames[0].parsed, parsed.mock.calls[0].result);
  const host = attachmentApi({});
  const snapshot = host.parseRealtimeFrame(frames[0]);
  assert.deepEqual([snapshot.kind, snapshot.agentId, snapshot.entries[0].text], ['transcript_snapshot', 'bot', 'Hello']);
  assert.equal(host.parseRealtimeFrame(frames[1]).kind, 'transcript_cleared');

  parsed.mock.mockImplementationOnce(() => { throw new Error('unsupported in ASON'); });
  const fallback = '{"channel":"agents","payload":{"agents":[]}}';
  gateway.events.sink.frame({ event: 'message', data: fallback }); await new Promise(setImmediate);
  assert.deepEqual(frames[2].parsed, JSON.parse(fallback));
  assert.equal(host.parseRealtimeFrame(frames[2]).kind, 'agents_snapshot');
  for (const finish of ['stop', 'unauthorized']) {
    worker = Promise.withResolvers();
    gateway.events.sink.frame({ event: 'message', data: large }); await new Promise(setImmediate);
    if (finish === 'stop') gateway.stop(); else gateway.events.sink.unauthorized();
    gateway.start(callbacks);
    worker.resolve(); await new Promise(setImmediate);
    assert.equal(frames.length, 3);
  }
});

test('pair URI decodes the nested address and preserves leading zeroes in the key', () => {
  assert.deepEqual(parseQrPairPayload('rokbot-local://pair?server=tailcat%3A%2F%2Fconnect%2FtcPeer%3Fport%3D443&key=001234&hostName=My+Host&allowInsecure=1'),
    { server: 'tailcat://connect/tcPeer?port=443', pairingKey: '001234', hostName: 'My Host', allowInsecure: true });
  assert.deepEqual(parseQrPairPayload('{"server":"[::1]:8000/","pairingKey":"012345"}'),
    { server: 'http://[::1]:8000', pairingKey: '012345', allowInsecure: false, hostName: '' });
  assert.equal(parseQrPairPayload('tailcat://connect/tcPeer').server, 'tailcat://connect/tcPeer?port=8000');
});

test('pair parser rejects malformed encoding, missing origins and invalid ports', () => {
  for (const raw of ['rokbot-local://pair?server=%ZZ', 'rokbot-local://pair?key=123456',
    'rokbot-local://pair?server=host&key=%C3', 'https://host:65536', 'http://host:0', 'http://host:', 'http:///host',
    'https://user@host', 'https://host/path', 'tailcat://connect/tcPeer%ZZ', 'tailcat://connect/tcPeer?port=0', 'tailcat://connect/tcPeer?port=65536', 'file:///tmp/pair']) {
    assert.equal(parseQrPairPayload(raw), null, raw);
  }
  assert.equal(loopbackPort('http://127.0.0.1:00080/'), 80);
  for (const address of ['http://127.1:80', 'http://127.0.0.1', 'http://127.0.0.1:0', 'http://127.0.0.1:65536']) {
    assert.equal(loopbackPort(address), 0, address);
  }
});

test('library URL names decode once and ignore fragments and similarly named parameters', () => {
  assert.equal(libraryName({ url: '/local/files/content?other-name=no&name=A+B%2BC%2520.txt#name=bad' }), 'A B+C%20.txt');
  assert.equal(libraryName({ url: 'https://host/local/files/content?name=%ZZ' }), 'content');
});

test('both update transports verify the completed file with native SHA-256 before publishing it', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'rok-update-')), dest = join(dir, 'update.hap');
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const bytes = Uint8Array.of(1, 2, 3), digest = createHash('sha256').update(bytes).digest('hex');
  const manifest = { schema: 'rokbot-harmony-update/v1', available: true, sizeBytes: bytes.length, sha256: digest, downloadUrl: '/local/updates/files/harmony/update.hap' };
  const updater = new UpdaterService(null, { endpoint: async () => ({ origin: 'https://host' }) });
  updater.init({ filesDir: dir, cacheDir: dir, tempDir: dir });
  const hashSpy = t.mock.method(hash, 'hash');
  const legacy = t.mock.method(http, 'createHttp');
  mockRcpSessions(t, () => ({ close() {}, async fetch(req) {
    assert.equal(req.configuration.tracing.httpEventsHandler.onDataReceive(bytes.buffer), bytes.length);
    return { statusCode: 200 };
  } }));
  for (const agent of [true, false]) {
    updater.tryAgentDownload = async (_target, _rel, tmp) => { if (agent) writeFileSync(tmp, bytes); return agent; };
    const good = await updater.download(manifest, dest, () => {});
    assert.equal(good.verified, true, good.error); assert.deepEqual([...readFileSync(dest)], [...bytes]);
    writeFileSync(dest, 'previous');
    const bad = await updater.download({ ...manifest, sha256: '0'.repeat(64) }, dest, () => {});
    assert.equal(bad.verified, false); assert.match(bad.error, /SHA-256 mismatch/);
    const short = await updater.download({ ...manifest, sizeBytes: 4 }, dest, () => {});
    assert.match(short.error, /Incomplete update/);
    assert.equal(readFileSync(dest, 'utf8'), 'previous'); assert.equal(existsSync(dest + '.nonce.part'), false);
  }
  assert.deepEqual(hashSpy.mock.calls.map(call => call.arguments), Array(4).fill([dest + '.nonce.part', 'sha256']));
  assert.equal(legacy.mock.callCount(), 0);
  assert.doesNotMatch(readFileSync(new URL('media/UpdaterService.ets', core), 'utf8'), /http\.createHttp|requestInStream/);
});

test('RCP update streaming throttles progress, cancels the overflowing request and never publishes a redirect', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'rok-rcp-update-')), dest = join(dir, 'release.hap');
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const target = { origin: 'http://127.0.0.1:8000', token: 'paired', insecure: false };
  const client = new HostHttp(async () => target), updater = new UpdaterService(null, client);
  client.setForeground(false); updater.init({ filesDir: dir, cacheDir: dir, tempDir: dir });
  const bytes = Uint8Array.of(1, 2, 3), progress = [], requests = [], cancel = t.mock.fn();
  const manifest = { schema: 'rokbot-harmony-update/v1', available: true, sizeBytes: bytes.length,
    sha256: createHash('sha256').update(bytes).digest('hex'), downloadUrl: '/local/updates/files/harmony/release.hap' };
  const sync = t.mock.method(fileIo, 'fsyncSync'), digest = t.mock.method(hash, 'hash');
  let now = 1000, statusCode = 200;
  t.mock.method(Date, 'now', () => now);
  mockRcpSessions(t, () => ({ close() {}, cancel, async fetch(req) {
    requests.push(req);
    const receive = req.configuration.tracing.httpEventsHandler.onDataReceive;
    for (const byte of bytes) {
      now += 50;
      if (receive(Uint8Array.of(byte).buffer) === 0) throw new Error('Transport cancelled');
    }
    return { statusCode };
  } }));
  const good = await updater.download(manifest, dest, value => progress.push([value.downloadedBytes, value.verified]));
  assert.equal(good.verified, true, good.error); assert.deepEqual([...readFileSync(dest)], [...bytes]);
  assert.deepEqual(progress, [[1, false], [3, false], [3, true]]);
  const [first] = requests;
  assert.equal(first.url, target.origin + manifest.downloadUrl); assert.equal(first.method, 'GET');
  assert.deepEqual(first.headers, { Authorization: 'Bearer paired', 'X-RokBot-Foreground': '0' });
  assert.deepEqual(first.configuration.transfer, { autoRedirect: false, timeout: { connectMs: 10000, transferMs: 600000 } });
  assert.deepEqual(first.configuration.security, { remoteValidation: 'system' });

  writeFileSync(dest, 'previous'); client.setForeground(true);
  Object.assign(target, { origin: 'https://lan:8000', insecure: true, token: '' });
  const overflow = await updater.download({ ...manifest, sizeBytes: 1 }, dest, () => {});
  assert.match(overflow.error, /exceeds advertised size/); assert.equal(overflow.downloadedBytes, 1);
  assert.equal(cancel.mock.callCount(), 1); assert.equal(cancel.mock.calls[0].arguments[0], requests[1]);
  assert.deepEqual(requests[1].headers, { 'X-RokBot-Foreground': '1' });
  assert.deepEqual(requests[1].configuration.security, { remoteValidation: 'skip' });
  statusCode = 302;
  assert.match((await updater.download(manifest, dest, () => {})).error, /HTTP 302/);
  assert.equal(sync.mock.callCount(), 1); assert.equal(digest.mock.callCount(), 1);
  assert.equal(readFileSync(dest, 'utf8'), 'previous'); assert.equal(existsSync(dest + '.nonce.part'), false);
});

test('PCM emits the padded final buffer and waits for native drain before stopping or releasing', async t => {
  let write; const calls = [], drain = Promise.withResolvers();
  Object.assign(audio, { AudioEncodingType: {}, AudioSampleFormat: {}, StreamUsage: {}, AudioDataCallbackResult: { VALID: 0, INVALID: -1 },
    createAudioRenderer: async () => ({ on(event, callback) { assert.equal(event, 'writeData'); write = callback; },
      async start() { calls.push('start'); }, drain() { calls.push('drain'); return drain.promise; },
      async stop() { calls.push('stop'); }, async release() { calls.push('release'); } }) });
  t.after(() => { for (const name of Object.keys(audio)) delete audio[name]; });
  const speech = new SpeechService(null);
  const done = speech.playPcm(Uint8Array.of(9, 1, 2, 3, 4, 5, 6).buffer, { rate: 16000, channels: 1, offset: 1, length: 6 });
  await new Promise(setImmediate);
  const buffer = new Uint8Array(4);
  assert.equal(write(buffer.buffer), 0); assert.deepEqual([...buffer], [1, 2, 3, 4]);
  assert.equal(write(buffer.buffer), 0); assert.deepEqual([...buffer], [5, 6, 0, 0]);
  assert.equal(write(buffer.buffer), -1);
  await new Promise(setImmediate); assert.deepEqual(calls, ['start', 'drain']);
  drain.resolve(); await done; assert.deepEqual(calls, ['start', 'drain', 'stop', 'release']);
});

test('without the TTS capability, a host speech failure propagates unchanged', async () => {
  const error = new HostError(501, 'TTS not configured');
  const speech = new SpeechService({ async raw() { throw error; } });
  await assert.rejects(speech.synthesizeSpeechToFile('hello', ''), caught => caught === error);
});

function voiceFixture(t, overrides = {}, loadPreference) {
  const states = [], transcripts = [], levels = [], sent = [], rpc = [], released = [], hardware = {};
  const routes = [];
  const socket = {}, audioCallbacks = {};
  const cacheDir = mkdtempSync(join(tmpdir(), 'rok-call-'));
  function install(kit, props) {
    const before = { ...kit }; Object.assign(kit, props);
    t.after(() => { for (const key of Object.keys(props)) delete kit[key]; Object.assign(kit, before); });
  }
  install(abilityAccessCtrl, { createAtManager: () => ({ async requestPermissionsFromUser() { return { authResults: [0] }; } }) });
  install(backgroundTaskManager, { BackgroundMode: { AUDIO_RECORDING: 2 },
    async startBackgroundRunning(_ctx, mode) { hardware.background = mode; }, async stopBackgroundRunning() { released.push('background'); } });
  install(avSession, { CallState: { CALL_STATE_ACTIVE: 1 }, async createAVSession(_ctx, _name, type) {
    hardware.session = type; return { on() {}, async activate() {}, async setAVCallState() {}, async deactivate() {}, async destroy() { released.push('session'); } };
  } });
  function device(name, options) {
    hardware[name] = options;
    return { on(event, callback) { audioCallbacks[event] = callback; }, async start() {}, async stop() {}, async release() { released.push(name); },
      async setDefaultOutputDevice(dev) { routes.push([name, dev]); } };
  }
  const sessionMgr = { setAudioSessionScene(scene) { routes.push(['scene', scene]); },
    async activateAudioSession(strategy) { routes.push(['activate', strategy]); }, async deactivateAudioSession() { routes.push(['deactivate']); },
    async setDefaultOutputDevice(dev) { routes.push(['session', dev]); } };
  install(audio, { AudioSamplingRate: { SAMPLE_RATE_16000: 16000, SAMPLE_RATE_24000: 24000 }, AudioChannel: { CHANNEL_1: 1 },
    AudioSampleFormat: { SAMPLE_FORMAT_S16LE: 1 }, AudioEncodingType: { ENCODING_TYPE_RAW: 0 },
    SourceType: { SOURCE_TYPE_VOICE_COMMUNICATION: 7 }, StreamUsage: { STREAM_USAGE_VOICE_COMMUNICATION: 2 }, AudioDataCallbackResult: { VALID: 0 },
    DeviceType: { EARPIECE: 1, SPEAKER: 2, DEFAULT: 1000 }, CommunicationDeviceType: { SPEAKER: 2 },
    AudioSessionScene: { AUDIO_SESSION_SCENE_VOICE_COMMUNICATION: 2 }, AudioConcurrencyMode: { CONCURRENCY_DEFAULT: 0 },
    getAudioManager: () => ({ getSessionManager: () => sessionMgr, getRoutingManager: () => ({
      async setCommunicationDevice(dev, enabled) { routes.push(['communication', dev, enabled]); } }) }),
    createAudioRenderer: async options => device('speaker', options), createAudioCapturer: async options => device('mic', options) });
  install(webSocket, { createWebSocket() { hardware.socket = true; return {
    on(event, handler) { socket[event] = handler; }, off(event) { delete socket[event]; }, async connect() { return true; },
    async send(body) { sent.push(JSON.parse(body)); }, async close() { released.push('socket'); }
  }; } });
  const client = { async endpoint() { return { origin: 'https://host' }; }, async json(path) {
    assert.equal(path, '/local/voice/session'); return { clientSecret: 'a'.repeat(43), websocketUrl: 'wss://host/local/voice/realtime' };
  }, async rpc(method, body) {
    rpc.push([method, body]);
    if (method === 'sendPrompt') return {};
    assert.equal(method, 'getAgentTranscriptWindow');
    return { entries: body.limit === 12 ? [] : [{ seq: 1, entry: { role: 'assistant', text: '听得到。' } }] };
  }, async raw() { throw new HostError(503, 'Speech unavailable'); }, ...overrides };
  const call = new VoiceCallManager(client, undefined, loadPreference);
  const start = () => call.start({ abilityInfo: { bundleName: 'test', name: 'test' }, cacheDir }, 'bot', {
    onStateChanged: (...args) => states.push(args), onTranscript: (...args) => transcripts.push(args), onAudioLevel: level => levels.push(level) });
  const frame = (type, props = {}) => socket.message(null, JSON.stringify({ type, ...props }));
  const user = (text, id) => frame('conversation.item.input_audio_transcription.completed', { transcript: text, item_id: id });
  const failure = () => frame('error', { error: { type: 'server_error', code: '502', message: 'Invalid Host voice response' } });
  t.after(async () => { await call.stop(); rmSync(cacheDir, { recursive: true, force: true }); });
  return { call, start, hardware, rpc, states, levels, transcripts, sent, audioCallbacks, released, routes, frame, user, failure, install, cacheDir };
}

function testWav(samples, rate = 24000) {
  const bytes = Buffer.alloc(44 + samples.length * 2);
  bytes.write('RIFF'); bytes.writeUInt32LE(bytes.length - 8, 4); bytes.write('WAVEfmt ', 8);
  bytes.writeUInt32LE(16, 16); bytes.writeUInt16LE(1, 20); bytes.writeUInt16LE(1, 22); bytes.writeUInt32LE(rate, 24);
  bytes.writeUInt32LE(rate * 2, 28); bytes.writeUInt16LE(2, 32); bytes.writeUInt16LE(16, 34); bytes.write('data', 36);
  bytes.writeUInt32LE(samples.length * 2, 40); samples.forEach((sample, index) => bytes.writeInt16LE(sample, 44 + index * 2));
  return bytes.buffer;
}

test('PCM16 mono WAV stitches chunk views sample-exactly for 24 kHz calls and defaults to 16 kHz', () => {
  const samples = [-32768, 1234, 32767];
  const chunks = [Uint8Array.of(99, 0, 128, 210, 99).subarray(1, 4), new Uint8Array(0), Uint8Array.of(4, 255, 127)];
  const encoded = encodePcm16MonoWav(chunks, 24000);
  assert.deepEqual(encoded, new Uint8Array(testWav(samples)));
  assert.deepEqual(new SpeechService(null).callPcm(encoded.buffer), Uint8Array.of(0, 128, 210, 4, 255, 127));
  assert.deepEqual(encodePcm16MonoWav(chunks), new Uint8Array(testWav(samples, 16000)));
  assert.throws(() => encodePcm16MonoWav([Uint8Array.of(1)]), /PCM16/);
  assert.throws(() => encodePcm16MonoWav([], 0), /sample rate/);
});

test('transcription preserves recorder bytes and sends the MIME for M4A, WAV and extensionless audio', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'rok-transcribe-')), bytes = Buffer.from([0, 2, 192, 255]);
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  uniformTypeDescriptor.getUniformDataTypeByFilenameExtension = ext => ext === '.m4a' ? 'general.mpeg-4-audio' : '';
  uniformTypeDescriptor.getTypeDescriptor = () => ({ mimeTypes: ['audio/mpeg'] });
  t.after(() => { delete uniformTypeDescriptor.getUniformDataTypeByFilenameExtension; delete uniformTypeDescriptor.getTypeDescriptor; });
  const json = t.mock.fn(async () => ({ text: 'heard' })); const service = new SpeechService({ json });
  for (const [name, mimeType] of [['clip.m4a', 'audio/mp4'], ['clip.wav', 'audio/wav'], ['clip', 'audio/wav']]) {
    const path = join(dir, name); writeFileSync(path, bytes);
    assert.equal(await service.transcribeAudioFile(path), 'heard');
    assert.deepEqual(json.mock.calls.at(-1).arguments, ['/local/audio/transcriptions', 'POST', { audioBase64: bytes.toString('base64'), mimeType }, 120000]);
  }
});

const settleVoice = () => new Promise(setImmediate);

test('voice options: parse bounds and candidates, including malformed and unavailable catalogs', async t => {
  const defaults = { enabled: false, automatic: true, speedMin: 0.5, speedMax: 2, speedDefault: 1, voices: [] };
  for (const raw of [{}, null, [], { enabled: 'yes', automatic: 1, speed: { min: NaN, max: Infinity }, voices: 'bad' }]) {
    assert.deepEqual(har.parseVoiceCallOptions(raw), defaults);
  }
  const catalog = { enabled: true, automatic: false, speed: { min: -5, max: 7, default: 9 }, voices: [
    null, { id: ' ' }, { id: 3 }, { id: ' a ', name: 'Alice', languages: ['en', 4, 'fr'] }, { id: 'b', name: '' }] };
  const expected = { ...defaults, enabled: true, automatic: false, speedDefault: 2, voices: [
    { id: 'a', name: 'Alice', languages: ['en', 'fr'] }, { id: 'b', name: 'b', languages: [] }] };
  assert.deepEqual(har.parseVoiceCallOptions(catalog), expected);
  assert.deepEqual(har.parseVoiceCallOptions({ speed: { min: 1.3, max: 1.2 } }),
    { ...defaults, speedMin: 1.3, speedMax: 1.3, speedDefault: 1.3 });
  const api = new RokCore(); let failure;
  t.mock.method(api.http, 'json', async (...args) => { assert.deepEqual(args, ['/local/voice/options', 'GET']);
    if (failure) throw failure; return catalog; });
  assert.deepEqual(await api.getVoiceOptions(), expected);
  for (failure of [new HostError(404, ''), new HostError(503, ''), new Error('offline')]) assert.deepEqual(await api.getVoiceOptions(), defaults);
  failure = new HostError(403, 'forbidden'); await assert.rejects(api.getVoiceOptions(), failure);
});

test('voice preferences: normalize speed, persist per bot, and distinguish automatic, legacy and denied PUTs', async t => {
  for (const [input, speed] of [[0.1, 0.5], [3, 2], [1.236, 1.24], [0, 1], [-1, 1], [Infinity, 1], [NaN, 1]]) {
    assert.deepEqual(har.normalizeBotVoicePreference({ voiceId: '  ', speed: input }), { voiceId: '', speed });
  }
  const api = new RokCore(), disk = new Map(), puts = [], live = [];
  t.mock.method(api.secure, 'read', async key => disk.get(key) || '');
  t.mock.method(api.secure, 'write', async (key, data) => { disk.set(key, data); });
  t.mock.method(api.voice, 'setLiveVoicePreference', (...args) => live.push(args));
  let code = 200, result = {};
  t.mock.method(api.http, 'json', async (path, method, body) => {
    assert.equal(path, '/local/voice/preference'); assert.equal(method, 'PUT'); puts.push(body);
    if (code !== 200) throw new HostError(code, 'unavailable'); return result;
  });
  const automatic = { voiceId: '', speed: 1 };
  assert.deepEqual(await api.loadBotVoicePreference('a'), automatic);
  for (const [agentId, pref, status, expectedVoice] of [
    ['a', { voiceId: ' alice ', speed: 1.257 }, 200, { id: 'alice', speed: 1.26 }],
    ['b', { voiceId: '', speed: 0.4 }, 404, { id: '', speed: 0.5 }], ['b', automatic, 501, null]]) {
    code = status; assert.equal(await api.saveBotVoicePreference(agentId, pref), true);
    assert.deepEqual(puts.at(-1), { agentId, voice: expectedVoice });
    assert.deepEqual(live.at(-1), [agentId, har.normalizeBotVoicePreference(pref)]);
    assert.deepEqual(await api.loadBotVoicePreference(agentId), har.normalizeBotVoicePreference(pref));
  }
  assert.deepEqual(await api.loadBotVoicePreference('a'), { voiceId: 'alice', speed: 1.26 });
  code = 200; result = { applied: false }; assert.equal(await api.saveBotVoicePreference('b', automatic), false);
  for (code of [401, 403, 500]) await assert.rejects(api.saveBotVoicePreference('b', automatic), err => err.code === code);
});

test('voice call records: parse turn aliases and timestamps; accept RPC envelopes or a bare record', async t => {
  const raw = { callId: 'c', agentId: 'a', model: 'Host', startedAt: '2026-01-01T00:00:00Z', endedAtMs: 1767225602500,
    ending: 'disconnected', turns: [{ text: '  ' }, { role: 'user', transcript: ' hi ', timestampMs: '123' },
      { id: 's', speaker: 'bot', text: ' hello ', atMs: 500 }] };
  const record = { callId: 'c', agentId: 'a', model: 'Host', startedAtMs: 1767225600000, endedAtMs: raw.endedAtMs,
    durationMs: 2500, ending: 'disconnected', turns: [{ id: '1', speaker: 'user', text: 'hi', atMs: 123 },
      { id: 's', speaker: 'assistant', text: 'hello', atMs: 500 }] };
  assert.deepEqual(har.parseVoiceCallRecord(raw), record);
  assert.equal(har.parseVoiceCallRecord({ turns: [null, {}] }), null);
  assert.equal(har.parseVoiceCallRecord({ id: 'c', durationMs: -1 }).durationMs, 0);
  assert.equal(har.parseVoiceCallRecord({ turns: [{ text: 'yes' }] }).turns.length, 1);
  const api = new RokCore(); let response;
  t.mock.method(api.http, 'rpc', async (...args) => {
    assert.deepEqual(args, ['getVoiceCall', { id: 'a', agentId: 'a', callId: 'c' }]);
    if (response instanceof Error) throw response; return response;
  });
  for (response of [raw, { record: raw }, { voiceCall: raw }]) assert.deepEqual(await api.getVoiceCallRecord('a', 'c'), record);
  for (response of [{ record: {} }, new Error('offline')]) assert.equal(await api.getVoiceCallRecord('a', 'c'), null);
});

test('voice call transcript cards: inline, wrapped and receipt-only entries remain visible and clone turns independently', () => {
  const raw = { callId: 'saved', startedAtMs: 100, endedAtMs: 600, ending: 'failed', turns: [{ transcript: ' yes ', role: 'user' }] };
  for (const item of [{ kind: 'voice-call', ...raw }, { kind: 'message', message: { type: 'voice-call', ...raw } },
    { kind: 'message', voiceCall: raw }, { kind: 'message', message: { voiceCall: raw } }, { record: raw },
    { kind: 'event', event: { type: 'voice-call', ...raw } }]) {
    const entry = normalizeEntry({ entry: item }, 'a', '');
    assert.equal(entry.cardKind, 'voice-call'); assert.equal(entry.isInternalActivity, false); assert.notEqual(entry.role, 'tool');
    assert.equal(entry.voiceCallId, 'saved'); assert.equal(entry.voiceCallDurationMs, 500); assert.equal(entry.voiceCallEnding, 'failed');
    assert.deepEqual(entry.voiceCallTurns, [{ id: '0', speaker: 'user', text: 'yes', atMs: 0 }]);
    const copy = har.cloneEntry(entry);
    for (const key of ['voiceCallId', 'voiceCallDurationMs', 'voiceCallEnding', 'voiceCallTurns']) assert.deepEqual(copy[key], entry[key]);
    copy.voiceCallTurns[0].text = 'changed'; copy.voiceCallTurns.push({}); assert.equal(entry.voiceCallTurns[0].text, 'yes');
    assert.equal(entry.voiceCallTurns.length, 1);
  }
  const receipt = normalizeEntry({ kind: 'message', callId: 'short', message: { role: 'assistant', type: 'voice-call', durationMs: 42 } }, 'a', '');
  assert.equal(receipt.cardKind, 'voice-call'); assert.equal(receipt.isInternalActivity, false); assert.equal(receipt.role, 'assistant');
  assert.equal(receipt.voiceCallId, 'short'); assert.equal(receipt.voiceCallDurationMs, 42); assert.equal(receipt.voiceCallEnding, 'hung-up');
  assert.deepEqual(receipt.voiceCallTurns, []);
  const pending = normalizeEntry({ role: 'assistant', text: '已派出子代理，等结果回来。' }, 'a', '');
  receipt.text = 'no pending tasks'; const task = derivePendingBackgroundTask([pending]); assert.ok(task);
  assert.deepEqual(derivePendingBackgroundTask([pending, receipt]), task);
  assert.deepEqual(deriveBackgroundTasksFromRawTail([{ kind: 'message', isStreaming: true, voiceCall: raw }]), []);
  assert.equal(har.cloneEntry(pending).voiceCallTurns, undefined);
});

test('voice call official Host nested call receipt, conversation/nudges recovery, durationSec, and empty-id RPC guard', async t => {
  const officialEntry = {
    id: 'entry-uuid-should-not-win',
    kind: 'voice-call',
    call: {
      callId: 'real-call-42',
      agentId: 'bot-assistant',
      durationMs: 32400,
      endedAtMs: 1767225632400,
      ending: 'hung-up',
      turnCount: 2,
      description: 'Discussed deployment plan'
    }
  };
  const parsed = normalizeEntry({ entry: officialEntry }, 'bot-assistant', '');
  assert.equal(parsed.cardKind, 'voice-call');
  assert.equal(parsed.isInternalActivity, false);
  assert.equal(parsed.voiceCallId, 'real-call-42');
  assert.equal(parsed.voiceCallDurationMs, 32400);
  assert.equal(parsed.voiceCallEnding, 'hung-up');
  assert.equal(parsed.cardTitle, 'Discussed deployment plan');
  assert.equal(parsed.cardMeta, '2');
  assert.equal(parsed.timestampMs, 1767225632400);

  const partialWithNudge = har.parseVoiceCallRecord({
    call: { callId: 'c-partial', durationSec: 18.4, ending: 'hung-up' },
    conversation: {
      turns: [{ id: 'n1', speaker: 'caller', text: '帮我查一下日志', atMs: 1000 }],
      nudges: [{ id: 'n1', request: '帮我查一下日志', answer: '已查到两条告警记录', answeredAtMs: 2500 }]
    }
  });
  assert.equal(partialWithNudge.callId, 'c-partial');
  assert.equal(partialWithNudge.durationMs, 18400);
  assert.deepEqual(partialWithNudge.turns, [
    { id: 'n1', speaker: 'user', text: '帮我查一下日志', atMs: 1000 },
    { id: 'n1-assistant', speaker: 'assistant', text: '已查到两条告警记录', atMs: 2500 }
  ]);

  const nudgesOnly = har.parseVoiceCallRecord({
    callId: 'c-nudge-only',
    durationSeconds: 12,
    nudges: [{ id: 'u1', prompt: '你好', reply: '你好，有什么可以帮你？', atMs: 100, answeredAtMs: 400 }]
  });
  assert.equal(nudgesOnly.durationMs, 12000);
  assert.deepEqual(nudgesOnly.turns, [
    { id: 'u1', speaker: 'user', text: '你好', atMs: 100 },
    { id: 'u1-assistant', speaker: 'assistant', text: '你好，有什么可以帮你？', atMs: 400 }
  ]);

  const api = new RokCore();
  const rpcMock = t.mock.method(api.http, 'rpc', async () => null);
  assert.equal(await api.getVoiceCallRecord('', 'real-call-42'), null);
  assert.equal(await api.getVoiceCallRecord('bot-assistant', '  '), null);
  assert.equal(rpcMock.mock.callCount(), 0);
  assert.equal(await api.getVoiceCallRecord('bot-assistant', 'real-call-42'), null);
  assert.equal(rpcMock.mock.callCount(), 1);
});

test('voice replay: clean text, respect per-bot voice, and cancel during fetch or native playback', async t => {
  const api = new RokCore(), requests = [], players = [];
  api.context = { cacheDir: '/cache' };
  const pref = { voiceId: ' selected ', speed: 3 };
  const load = t.mock.method(api.secure, 'loadBotVoicePreference', async () => ({ voiceId: '', speed: 0.75 }));
  const firstReply = Promise.withResolvers();
  const wav = testWav([23]); const success = { audioBase64: Buffer.from(wav).toString('base64'), mimeType: 'audio/wav', cache: 'hit' };
  t.mock.method(util.Base64Helper.prototype, 'decodeSync', base64 => {
    const decoded = Buffer.from(base64, 'base64'), backing = new Uint8Array(decoded.length + 8);
    backing.set(decoded, 4); return backing.subarray(4, 4 + decoded.length);
  });
  t.mock.method(api.http, 'json', async (...args) => { requests.push(args); return requests.length === 1 ? firstReply.promise : success; });
  t.mock.method(api.speech, 'playCallAudio', async (bytes, cacheDir, playback, speakerOn) => {
    assert.deepEqual(bytes, wav); assert.equal(cacheDir, '/cache'); assert.equal(speakerOn, true);
    const gate = Promise.withResolvers(); playback.onCancel = gate.resolve; players.push(gate); await gate.promise;
  });
  const preview = api.previewVoiceSample('bot', '[hi](https://host) ` ok', pref);
  assert.equal(api.isVoicePreviewOrReplayActive(), true);
  const replay = api.replayVoiceCallTurn('bot', 'user', '  words ```omitted``` '); await settleVoice();
  assert.deepEqual(requests, [
    ['/local/voice/replay', 'POST', { agentId: 'bot', speaker: 'assistant', text: 'hi ` ok', voice: { id: 'selected', speed: 2 } }, 60000],
    ['/local/voice/replay', 'POST', { agentId: 'bot', speaker: 'user', text: 'words', voice: { id: '', speed: 0.75 } }, 60000]]);
  assert.deepEqual(load.mock.calls[0].arguments, ['bot']);
  firstReply.resolve(success); assert.equal(await preview, false); assert.equal(players.length, 1); assert.equal(api.isVoicePreviewOrReplayActive(), true);
  assert.equal(await api.previewVoiceSample('bot', 'https://host/only', pref), false);
  assert.equal(await replay, false); assert.equal(api.isVoicePreviewOrReplayActive(), false); assert.equal(requests.length, 2);
  const completed = api.replayVoiceCallTurn('bot', 'other', 'done'); await settleVoice(); players.at(-1).resolve();
  assert.equal(await completed, true); assert.equal(requests.at(-1)[2].speaker, 'assistant'); assert.equal(api.isVoicePreviewOrReplayActive(), false);
});

test('voice replay: fall back to binary speech or device TTS only for compatible Host failures', async t => {
  const api = new RokCore(), pref = { voiceId: 'named', speed: 1.25 }; api.context = { cacheDir: '/cache' };
  let status, legacyCode = 0; const wav = testWav([42]);
  t.mock.method(api.http, 'json', async () => { throw new HostError(status, 'no replay'); });
  const binary = t.mock.method(api.http, 'raw', async (...args) => {
    assert.deepEqual(args, ['/local/audio/speech', 'POST', { text: 'hi', voice: 'named', speed: 1.25 }, 60000, '', true]);
    if (legacyCode) throw new HostError(legacyCode, 'no binary'); return { result: wav };
  });
  const player = t.mock.method(api.speech, 'playCallAudio', async bytes => { assert.deepEqual(bytes, wav); });
  const device = t.mock.method(api.speech, 'speakViaOnDeviceNpu', async text => text === 'hi');
  for (status of [404, 501, 503]) assert.equal(await api.previewVoiceSample('bot', 'hi', pref), true);
  assert.equal(player.mock.callCount(), 3); legacyCode = 503; assert.equal(await api.previewVoiceSample('bot', 'hi', pref), true);
  legacyCode = 403; assert.equal(await api.previewVoiceSample('bot', 'hi', pref), false);
  for (status of [401, 403, 500]) assert.equal(await api.previewVoiceSample('bot', 'hi', pref), false);
  assert.equal(device.mock.callCount(), 1); assert.equal(binary.mock.callCount(), 5); assert.equal(api.isVoicePreviewOrReplayActive(), false);
});

test('voice: realtime PCM waits for 46080 bytes, re-buffers after underrun, and drains short final audio without delay', async t => {
  const { start, frame, audioCallbacks, sent } = voiceFixture(t); await start();
  const enqueue = (length, byte) => frame('response.audio.delta', { delta: Buffer.alloc(length, byte).toString('base64') });
  const render = length => { const output = new Uint8Array(length).fill(255); audioCallbacks.writeData(output.buffer); return output; };
  enqueue(46078, 1); assert.deepEqual([...render(2)], [0, 0]); enqueue(2, 2);
  const full = render(46080); assert.ok(full.subarray(0, -2).every(byte => byte === 1)); assert.deepEqual([...full.slice(-2)], [2, 2]);
  enqueue(2, 3); assert.deepEqual([...render(4)], [0, 0, 0, 0]);
  frame('response.audio.done', { item_id: 'short' }); assert.deepEqual([...render(4)], [3, 3, 0, 0]); render(2);
  assert.deepEqual(sent.at(-1), { type: 'response.playback.done', item_id: 'short' });
  enqueue(4, 4); assert.deepEqual([...render(4)], [0, 0, 0, 0]); frame('response.cancelled');
  enqueue(2, 5); frame('response.audio.done', { item_id: 'new' }); assert.deepEqual([...render(4)], [5, 5, 0, 0]);
});

test('voice: starts a VoIP session on speaker, routes live RokCore toggles through all three layers, and deactivates on stop', async t => {
  const { call, start, routes } = voiceFixture(t);
  const api = Object.create(getRokCore()); api.voice = call;
  assert.equal(call.isSpeakerOn(), true);
  assert.equal(await start(), true);
  const route = enabled => [['session', enabled ? 2 : 1], ['speaker', enabled ? 2 : 1], ['communication', 2, enabled]];
  assert.deepEqual(routes.splice(0), [['scene', 2], ['activate', { concurrencyMode: 0 }], ...route(true)]);
  for (const enabled of [false, true]) {
    api.setVoiceSpeakerOn(enabled);
    assert.equal(api.isVoiceSpeakerOn(), enabled);
    await settleVoice(); assert.deepEqual(routes.splice(0), route(enabled));
  }
  await api.stopVoiceCall(); api.setVoiceSpeakerOn(false);
  await settleVoice(); assert.deepEqual(routes, [['deactivate']]);
});

for (const timing of ['before', 'during']) test(`voice: honors earpiece selected ${timing} startup without briefly routing to speaker`, async t => {
  const { call, start, routes } = voiceFixture(t);
  if (timing === 'before') call.setSpeakerOn(false);
  const opening = start();
  if (timing === 'during') call.setSpeakerOn(false);
  assert.equal(await opening, true);
  assert.deepEqual(routes, [['scene', 2], ['activate', { concurrencyMode: 0 }], ['session', 1], ['speaker', 1], ['communication', 2, false]]);
});

test('voice: rejecting an earpiece session route does not prevent renderer or communication routing', async t => {
  const { call, start, routes } = voiceFixture(t);
  const sessionMgr = audio.getAudioManager().getSessionManager();
  t.mock.method(sessionMgr, 'setDefaultOutputDevice', async () => { throw new Error('External route in use'); });
  call.setSpeakerOn(false); assert.equal(await start(), true);
  assert.deepEqual(routes.slice(-2), [['speaker', 1], ['communication', 2, false]]);
});

test('voice: fallback WAV renderer uses the current route before start and follows live changes', async t => {
  const { call, start, user, failure } = voiceFixture(t, { async raw() { return { result: testWav([1234], 16000) }; } });
  const events = [], creating = Promise.withResolvers();
  assert.equal(await start(), true);
  const create = t.mock.method(audio, 'createAudioRenderer', async () => {
    await creating.promise;
    return { on() {}, async start() { events.push('start'); }, async setDefaultOutputDevice(dev) { events.push(dev); },
      async stop() {}, async release() {} };
  });
  user('hello', '1'); failure(); await settleVoice(); assert.equal(create.mock.callCount(), 1);
  call.setSpeakerOn(false); creating.resolve(); await settleVoice();
  assert.deepEqual(events, [1, 'start']);
  call.setSpeakerOn(true); await settleVoice(); assert.deepEqual(events, [1, 'start', 2]);
  await call.stop();
});

test('voice: a 502 after 听得到吗? streams the chat reply and drains only its cleaned TTS PCM through the call renderer', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const requests = [], speech = [], answer = '能。 ```js\nsecret\n``` 请看 [这里](https://host/docs)'; let polls = 0;
  const fixture = voiceFixture(t, { async json(path, method, body) {
    assert.deepEqual([path, method, body], ['/local/voice/session', 'POST',
      { agentId: 'bot', audioProcessing: 'native-aec-v1', voice: { id: '', speed: 1.01 } }]);
    return { clientSecret: 'a'.repeat(43), websocketUrl: 'wss://host/local/voice/realtime' };
  }, async rpc(method, body) {
    requests.push([method, body]); if (method === 'sendPrompt') return {};
    if (body.limit === 12) return { entries: [{ seq: 10, entry: { role: 'assistant', text: 'old' } }] };
    const partial = ++polls === 1;
    return { entries: [{ seq: 12, entry: { role: 'assistant', text: partial ? '能。' : answer, streaming: partial } },
      { seq: 9, entry: { role: 'assistant', text: 'wrong' } }, { seq: 13, entry: { kind: 'reasoning', text: 'private' } },
      { seq: 14, entry: { role: 'user', text: 'wrong' } }] };
  }, async raw(...args) { speech.push(args); return { result: testWav([16384, -32768, 4096]) }; } },
  async agentId => { assert.equal(agentId, 'bot'); return { voiceId: '', speed: 1.01 }; });
  const { start, states, transcripts, levels, frame, user, failure, audioCallbacks, call } = fixture;
  assert.equal(await start(), true);
  call.setLiveVoicePreference('bot', { voiceId: 'voice', speed: 1.5 });
  call.setLiveVoicePreference('other', { voiceId: 'wrong', speed: 2 });
  audioCallbacks.readData(Int16Array.of(16384).buffer); assert.equal(levels.at(-1), 0.5);
  frame('input_audio_buffer.speech_stopped'); user('听得到吗?', 'one'); failure(); failure();
  await settleVoice(); assert.deepEqual(transcripts, [['user', '听得到吗?'], ['assistant', '能。']]);
  t.mock.timers.tick(220); await settleVoice();
  assert.deepEqual(requests, [['getAgentTranscriptWindow', { id: 'bot', limit: 12 }], ['sendPrompt', {
    agentId: 'bot', clientNonce: 'voice_nonce', prompt: '听得到吗?', directAddressedAcceptance: true, attachmentPaths: [], attachmentNames: []
  }], ...Array(2).fill(['getAgentTranscriptWindow', { id: 'bot', limit: 16 }])]);
  assert.deepEqual(speech, [['/local/audio/speech', 'POST', { text: '能。 请看 这里', voice: 'voice', speed: 1.5 }, 60000, '', true]]);
  assert.deepEqual(transcripts.at(-1), ['assistant', answer]); assert.equal(states.at(-1)[0], 'speaking');
  const output = new Int16Array(4); audioCallbacks.writeData(output.buffer);
  assert.deepEqual([...output], [16384, -32768, 4096, 0]); assert.equal(levels.at(-1), 1);
  audioCallbacks.writeData(output.buffer); await settleVoice(); assert.equal(levels.at(-1), 0);
  await call.stop(); assert.deepEqual(states, ['connecting', 'listening', 'thinking', 'speaking', 'listening', 'idle'].map(state => [state, '']));
});

test('voice: sticky fallback cancels realtime replies; barge-in stops encoded playback and discards queued PCM', async t => {
  let synthesis = 0, stops = 0, releases = 0, playerEvents = {};
  let rendererInfoAtPrepare;
  const fixture = voiceFixture(t, { async raw() { return { result: synthesis++ === 0 ? new Uint8Array([73, 68, 51]).buffer : testWav([2345]) }; } });
  fixture.install(media, { async createAVPlayer() { return { state: 'idle', on(name, handler) { playerEvents[name] = handler; },
    set fdSrc(value) { assert.ok(value.fd >= 0); playerEvents.stateChange('initialized'); },
    async prepare() { rendererInfoAtPrepare = this.audioRendererInfo; playerEvents.stateChange('prepared'); },
    async play() { this.state = 'playing'; playerEvents.stateChange('playing'); }, async stop() { stops++; }, async release() { releases++; } }; } });
  const { frame, user, failure, start, states, rpc, sent, transcripts, audioCallbacks, levels } = fixture;
  await start(); frame('response.audio_transcript.delta', { delta: 'hel' }); frame('response.output_audio_transcript.delta', { delta: 'lo' });
  assert.deepEqual(transcripts, [['assistant', 'hel'], ['assistant', 'hello']]);
  frame('response.output_audio.delta', { delta: Buffer.from(Int16Array.of(-16384).buffer).toString('base64') });
  frame('response.output_audio.done', { item_id: 'greeting' });
  const realtime = new Int16Array(2); audioCallbacks.writeData(realtime.buffer);
  assert.deepEqual([...realtime], [-16384, 0]); assert.equal(levels.at(-1), 0.5);
  audioCallbacks.writeData(realtime.buffer); assert.deepEqual(sent.at(-1), { type: 'response.playback.done', item_id: 'greeting' });
  user('first', '1'); failure(); await settleVoice(); assert.equal(states.at(-1)[0], 'speaking'); assert.equal(levels.at(-1), 0.26);
  assert.deepEqual(rendererInfoAtPrepare, { usage: 2, rendererFlags: 0 });
  frame('input_audio_buffer.speech_started'); assert.equal(stops, 1); await settleVoice(); assert.equal(releases, 1); assert.equal(levels.at(-1), 0);
  user('second', '2'); user('second', '2'); failure(); await settleVoice();
  assert.equal(sent.filter(event => event.type === 'response.cancel').length, 1);
  assert.deepEqual(rpc.filter(([method]) => method === 'sendPrompt').map(([, body]) => body.prompt), ['first', 'second']);
  frame('response.cancelled'); frame('response.audio.delta', { delta: 'AQ==' }); frame('response.audio_transcript.delta', { delta: 'stale' });
  assert.equal(states.at(-1)[0], 'speaking'); assert.notEqual(transcripts.at(-1)[1], 'stale');
  frame('input_audio_buffer.speech_started'); const output = Int16Array.of(-1); audioCallbacks.writeData(output.buffer);
  assert.equal(output[0], 0); assert.equal(states.at(-1)[0], 'listening'); assert.ok(states.every(([state]) => state !== 'error'));
});

for (const status of [503, 404]) test(`voice: ${status} session uses native 16 kHz ASR, debounces once, rolls windows and interrupts native TTS`, async t => {
  t.mock.timers.enable({ apis: ['Date', 'setTimeout', 'setInterval'], now: 10000 });
  const fixture = voiceFixture(t, { async json() { throw new HostError(status, 'Speech recognition is not configured'); } });
  globalThis.canIUse = name => ['SystemCapability.AI.SpeechRecognizer', 'SystemCapability.AI.TextToSpeech'].includes(name);
  t.after(() => { delete globalThis.canIUse; });
  const windows = [], chunks = [], spoken = [], finished = [], cancelled = []; let listener, tts, stops = 0, shutdown = 0, engineParams;
  fixture.install(speechRecognizer, { async createEngine(params) {
    engineParams = params; return { setListener(value) { listener = value; }, startListening(params) { windows.push(params); listener.onStart(params.sessionId); },
      writeAudio(id, chunk) { chunks.push([id, [...chunk]]); }, finish(id) { finished.push(id); }, cancel(id) { cancelled.push(id); }, shutdown() { shutdown++; } };
  } });
  fixture.install(textToSpeech, { async createEngine(params) {
    return { setListener(value) { tts = value; }, speak(text, options) { spoken.push([text, params]); tts.onStart(options.requestId); }, stop() { stops++; }, shutdown() {} };
  } });
  const { hardware, call, states, levels, rpc, audioCallbacks } = fixture;
  assert.equal(await fixture.start(), true); assert.equal(hardware.socket, undefined);
  assert.equal(hardware.background, 2); assert.equal(hardware.session, 'voice_call');
  assert.deepEqual(hardware.mic, { streamInfo: { samplingRate: 16000, channels: 1, sampleFormat: 1, encodingType: 0 }, capturerInfo: { source: 7, capturerFlags: 0 } });
  assert.equal(hardware.speaker.streamInfo.samplingRate, 24000); assert.equal(hardware.speaker.rendererInfo.usage, 2);
  assert.deepEqual(engineParams, { language: 'en-US', online: 1, extraParams: { locate: 'US', recognizerMode: 'long' } });
  const firstId = windows[0].sessionId;
  assert.deepEqual(windows[0].audioInfo, { audioType: 'pcm', sampleRate: 16000, soundChannel: 1, sampleBit: 16 });
  const samples = new Int16Array(1280); samples[0] = 16384; samples[640] = -32768;
  audioCallbacks.readData(samples.buffer.slice(0, 500)); assert.equal(levels.at(-1), 0.5); audioCallbacks.readData(samples.buffer.slice(500));
  assert.deepEqual(chunks.map(([id, bytes]) => [id, bytes.length]), [[firstId, 1280], [firstId, 1280]]);
  assert.deepEqual(chunks.flatMap(([, bytes]) => bytes), [...new Uint8Array(samples.buffer)]);
  call.setMuted(true); audioCallbacks.readData(samples.buffer); assert.equal(chunks.length, 2); call.setMuted(false);
  listener.onResult(firstId, { result: '听得', isFinal: false }); listener.onResult(firstId, { result: '听得到吗?', isFinal: true });
  await settleVoice(); assert.deepEqual(spoken, [['听得到。', { language: 'zh-CN', person: 13, online: 1 }]]);
  assert.equal(states.at(-1)[0], 'speaking'); t.mock.timers.tick(100); assert.ok(levels.at(-1) > 0);
  listener.onResult(firstId, { result: '等一下', isFinal: false }); assert.equal(stops, 1); assert.deepEqual(states.at(-1), ['listening', '']);
  t.mock.timers.tick(549); await settleVoice(); assert.deepEqual(finished, []); assert.equal(rpc.filter(([name]) => name === 'sendPrompt').length, 1);
  t.mock.timers.tick(1); await settleVoice(); assert.deepEqual(finished, [firstId]);
  listener.onResult(firstId, { result: '等一下', isFinal: true }); listener.onComplete(firstId); t.mock.timers.tick(1);
  assert.equal(windows.length, 2); assert.deepEqual(rpc.filter(([name]) => name === 'sendPrompt').map(([, body]) => body.prompt), ['听得到吗?', '等一下']);
  assert.deepEqual(fixture.transcripts.filter(([role]) => role === 'user').map(([, text]) => text), ['听得', '听得到吗?', '等一下']);
  tts.onComplete('done'); await settleVoice(); assert.equal(states.at(-1)[0], 'listening'); assert.equal(levels.at(-1), 0);
  await call.stop(); listener.onComplete(windows[1].sessionId); t.mock.timers.tick(1000); assert.equal(windows.length, 2);
  assert.deepEqual(cancelled, [windows[1].sessionId]); assert.equal(shutdown, 1); assert.equal(states.at(-1)[0], 'idle');
  assert.deepEqual(fixture.released.sort(), ['background', 'mic', 'session', 'speaker']); assert.ok(states.every(([state]) => state !== 'error'));
});

test('voice: interrupted polls, delayed audio and expired turns cannot play or re-submit an old utterance', async t => {
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 100000 });
  const poll = Promise.withResolvers(), audioReply = Promise.withResolvers(), baseline = Promise.withResolvers();
  const prompts = [], spoken = []; let baselines = 0, polls = 0;
  const fixture = voiceFixture(t, { async rpc(method, body) {
    if (method === 'sendPrompt') { prompts.push(body.prompt); return {}; }
    if (body.limit === 12) return ++baselines === 3 ? baseline.promise : { entries: [{ id: 'seen', seq: 0, text: 'old', timestampMs: 100000 }] };
    if (++polls === 1) return poll.promise;
    if (polls === 2) throw new HostError(503, 'temporarily unavailable');
    return { entries: [{ id: 'seen', seq: 0, text: 'old', timestampMs: 100000 }, { seq: 0, text: 'too old', timestampMs: 80000 },
      { id: 'fresh', seq: 0, text: 'new answer', timestampMs: 99900 }] };
  }, async raw(_path, _method, body) { spoken.push(body.text); return audioReply.promise; } });
  const { frame, user, start, states, audioCallbacks, transcripts, call } = fixture;
  await start(); user('first', '1'); frame('error', { error: { message: 'Host returned no voice answer' } });
  await settleVoice(); frame('input_audio_buffer.speech_started'); user('second', '2'); await settleVoice();
  poll.resolve({ entries: [{ seq: 1, text: 'cancelled answer' }] }); await settleVoice();
  t.mock.timers.tick(220); await settleVoice(); assert.deepEqual(spoken, ['new answer']);
  frame('input_audio_buffer.speech_started'); user('third', '3');
  audioReply.resolve({ result: testWav([2000]) }); await settleVoice();
  const output = Int16Array.of(-1); audioCallbacks.writeData(output.buffer); assert.equal(output[0], 0);
  t.mock.timers.tick(90000); assert.deepEqual(states.at(-1), ['listening', '']);
  await call.stop(); baseline.resolve({ entries: [] }); await settleVoice();
  assert.deepEqual(prompts, ['first', 'second']); assert.deepEqual(transcripts.filter(([role]) => role === 'assistant'), [['assistant', 'new answer']]);
  assert.equal(states.at(-1)[0], 'idle'); assert.ok(states.every(([state]) => state !== 'speaking' && state !== 'error'));
});

test('voice: session auth errors stay fatal even when native recognition is available', async t => {
  const fixture = voiceFixture(t, { async json() { throw new HostError(401, 'Unauthorized'); } });
  globalThis.canIUse = () => true; t.after(() => { delete globalThis.canIUse; });
  assert.equal(await fixture.start(), false); assert.deepEqual(fixture.hardware, {});
  assert.deepEqual(fixture.states, [['connecting', ''], ['error', 'Unauthorized']]);
});

test('shared file types use platform descriptors for unknown formats without changing known protocol types', t => {
  assert.equal(har.attachmentMime, attachmentMime);
  assert.equal(har.attachmentBasename('/local/My%20Book.epub?v=1'), 'My Book.epub');
  assert.equal(har.leafName('/local/book.epub'), 'book.epub');
  uniformTypeDescriptor.getUniformDataTypeByFilenameExtension = ext => ext === '.epub' ? 'public.epub' : '';
  uniformTypeDescriptor.getUniformDataTypeByMIMEType = mime => mime === 'application/epub+zip' ? 'public.epub' : '';
  uniformTypeDescriptor.getTypeDescriptor = () => ({ filenameExtensions: ['.epub'], mimeTypes: ['application/epub+zip'] });
  t.after(() => { for (const name of Object.keys(uniformTypeDescriptor)) delete uniformTypeDescriptor[name]; });
  assert.equal(attachmentMime('book.EPUB'), 'application/epub+zip');
  assert.equal(extensionForMime('application/epub+zip'), '.epub');
  assert.equal(attachmentMime('report.md'), 'text/plain');
  assert.equal(extensionForMime('text/markdown; charset=utf-8'), '.md');
});

test('platform MIME overrides the fallback map, normalizes Markdown and retains canonical filename extensions', t => {
  const ids = { '.md': 'markdown', '.markdown': 'empty', '.js': 'javascript', 'image/jpeg': 'jpeg' };
  const descriptors = { markdown: { mimeTypes: ['text/plain'] }, empty: { mimeTypes: [] },
    javascript: { mimeTypes: ['text/javascript'] }, jpeg: { filenameExtensions: ['.jpeg'] } };
  const descriptor = t.mock.fn(id => descriptors[id]);
  Object.assign(uniformTypeDescriptor, { getUniformDataTypeByFilenameExtension: ext => ids[ext],
    getUniformDataTypeByMIMEType: mime => ids[mime], getTypeDescriptor: descriptor });
  t.after(() => { for (const name of Object.keys(uniformTypeDescriptor)) delete uniformTypeDescriptor[name]; });
  assert.equal(attachmentMime('readme.md'), 'text/markdown'); assert.equal(attachmentMime('README.MARKDOWN'), 'text/markdown');
  assert.equal(attachmentMime('main.js'), 'text/javascript'); assert.equal(extensionForMime('IMAGE/JPEG; charset=binary'), '.jpg');
  assert.deepEqual(descriptor.mock.calls.map(call => call.arguments[0]), ['markdown', 'empty', 'javascript', 'jpeg']);
});

test('pairing sends desktop with a Harmony hint and preserves leading zeroes in the normalized key', async (t) => {
  const json = t.mock.method(HostHttp.prototype, 'json', async (path) => {
    if (path === '/connect/pair') return { token: 'token', deviceId: 'device' };
    assert.equal(path, '/connect/status');
    return { connected: true };
  });
  const storage = { async loadConnection() { return { clientDeviceId: 'client' }; }, async saveConnection() {} };
  const tunnel = { async prepare(address) { return address; }, pendingIdentity() {}, commit() {}, rollback() {} };
  const result = await new HostPairer(storage, tunnel).pair('https://host', ' 0012ab ', false, 'Test', false);
  assert.equal(result.ok, true, result.error);
  const [path, method, body] = json.mock.calls[0].arguments;
  assert.deepEqual([path, method, body.platform, body.clientKind, body.pairingKey],
    ['/connect/pair', 'POST', 'desktop', 'harmonyos', '0012AB']);
});

test('account pairing forwards credentials only to the pairing request; invite URLs retain the onboarding link', async (t) => {
  for (const scheme of ['http', 'https']) {
    const origin = scheme + '://host:8123'; const link = origin + '/invite/A-z_09?ref=mobile';
    assert.deepEqual(parseQrPairPayload(' ' + link + '\n'), { server: origin, pairingKey: '', hostName: '', allowInsecure: scheme === 'http', inviteUrl: link });
    assert.equal(parseQrPairPayload(origin + '/login?next=/invite/token'), null);
  }
  let saved; let body;
  t.mock.method(HostHttp.prototype, 'json', async (path, method, data) => {
    if (path === '/connect/pair') { body = data; return { token: 'device-token' }; } return { connected: true };
  });
  const api = Object.create(getRokCore()); api.replace = async () => {};
  api.pairer = new HostPairer({ async loadConnection() { return { clientDeviceId: 'client' }; }, async saveConnection(record) { saved = record; } },
    { async prepare(address) { return address; }, pendingIdentity() {}, commit() {}, rollback() {} });
  assert.equal((await api.pairWithHost('https://host', ' pass ', true, 'Phone', false, ' alice ')).ok, true);
  assert.equal(body.username, 'alice'); assert.equal(body.password, ' pass '); assert.equal(body.pairingKey, undefined);
  assert.equal(saved.token, 'device-token'); assert.doesNotMatch(JSON.stringify(saved), / pass |password/i);
  await api.pairWithHost('https://host', 'abc', false, 'Phone', false, 'alice');
  assert.equal(body.username, undefined); assert.equal(body.password, undefined); assert.equal(body.pairingKey, 'ABC');
});

test('account password changes respect rejection and local status preserves explicit permissions', async () => {
  let reply = { ok: true }; const calls = [];
  const api = attachmentApi({ async json(...args) { calls.push(args); return reply; } });
  assert.equal(await api.changeAccountPassword('old', 'new'), true);
  assert.deepEqual(calls.pop(), ['/local/account/password', 'POST', { currentPassword: 'old', newPassword: 'new' }]);
  reply = { accepted: false }; assert.equal(await api.changeAccountPassword('old', 'new'), false);
  for (const role of ['member', 'admin']) {
    reply = { role, userId: 'u' }; const status = await api.getLocalStatus();
    assert.deepEqual([status.userId, status.isAdmin, status.canConfigureModel, status.hostConfigReadOnly], ['u', role !== 'member', role !== 'member', role === 'member']);
  }
  reply = { role: 'admin', isAdmin: false, canConfigureModel: false, hostConfigReadOnly: true };
  const status = await api.getLocalStatus(); assert.deepEqual([status.isAdmin, status.canConfigureModel, status.hostConfigReadOnly], [false, false, true]);
});

test('model save and test distinguish password challenges from member restrictions', async () => {
  let message = ''; const api = new ModelSuggestionApi({ async json(path, method) {
    if (!method) return { config: {} }; throw new HostError(403, message);
  } });
  const state = await api.getModelConfig();
  for (const text of ['请提供管理密码', '需要管理员密码', 'Admin password required', 'Device model configuration disabled']) {
    message = text; const password = !message.startsWith('Device');
    for (const result of [await api.saveModelConfig(state, ''), await api.testModelProfile('', state, '')]) {
      assert.deepEqual([result.ok, result.error, result.requiresAdminPassword, result.forbiddenForMember], [false, message, password, !password]);
    }
  }
});

test('per-bot viewers preserve external origins, suppress stale no-box URLs and retain HTTP errors', async () => {
  const parse = (await import(new URL('api/WorkspaceApi.ets', core))).parseForeverBoxStatusPayload;
  let payload; let failure; let failMethod; let bridges = 0;
  const api = new WorkspaceApi({ async rpc(method) { if (method === failMethod) throw failure; return payload; },
    async endpoint() { return { origin: 'https://host' }; } }, async () => { bridges++; return 'http://loopback'; });
  for (const address of ['https://18443-example.instabox.tech/vnc/desktop/vnc.html?encrypt=1', 'http://box:6081/vnc.html', 'https://host:6081/vnc_lite.html#view']) {
    payload = { box: { id: 'b', name: 'Remote', kind: 'instabox', vncUrl: address } };
    const value = await api.getForeverBoxViewer('bot', true);
    assert.deepEqual([value.mode, value.slot, value.boxId, value.boxName, value.boxKind, value.localViewerUrl], ['box', 'desktop', 'b', 'Remote', 'instabox', address]);
  }
  assert.equal(bridges, 0);
  payload = { vncUrl: '/vnc/custom/view?encrypt=1' }; assert.equal((await api.getForeverBoxStatus('bot')).localViewerUrl, 'http://loopback/vnc/custom/view?encrypt=0');
  for (const marker of [{ mode: ' NONE ' }, { boxId: 'none' }, { box: { kind: 'none' } }, { state: 'No-Box' }]) {
    const none = parse({ available: true, running: true, ...payload, ...marker });
    assert.deepEqual([none.mode, none.boxId, none.boxKind, none.state, none.available, none.running, none.slot, none.vncUrl, none.localViewerUrl], ['none', 'none', 'none', 'none', false, false, '', '', '']);
  }
  for (const code of [503, 401, 403]) {
    for (const method of ['ensureForeverBox', 'getForeverBoxStatus']) {
      failMethod = method; failure = new HostError(code, 'unreachable'); const expected = code === 503 ? 'unavailable' : 'error';
      const value = await api.getForeverBoxViewer('bot', method === 'ensureForeverBox');
      assert.deepEqual([value.httpCode, value.state, value.mode, value.error, value.running, value.available], [code, expected, expected, 'unreachable', false, false]);
    }
  }
  failMethod = '';
  const winSelected = parse({
    state: 'running',
    vncUrl: 'https://host/vnc/desktop/vnc.html?ticket=base1',
    windows: [{ windowIndex: 0, vncUrl: 'https://host/vnc/fork/vnc.html?ticket=fork5' }]
  });
  assert.deepEqual([winSelected.slot, winSelected.vncUrl], ['fork', 'https://host/vnc/fork/vnc.html?ticket=fork5']);
  const subApi = new WorkspaceApi({
    async rpc(method) {
      if (method === 'getSubagents') {
        return { subagents: [{ subagentId: 's1', subagentType: 'computerUse', status: 'awaiting_user', vncUrl: 'https://host/vnc/fork/vnc.html?ticket=sub9' }] };
      }
      return { state: 'running', vncUrl: 'https://host/vnc/desktop/vnc.html?ticket=base1', handoff: { requestId: 'req1', instruction: 'Sign in' } };
    },
    async endpoint() { return { origin: 'https://host' }; }
  }, async () => 'http://loopback');
  const subPicked = await subApi.getForeverBoxViewer('bot', false);
  assert.deepEqual([subPicked.slot, subPicked.vncUrl], ['fork', 'https://host/vnc/fork/vnc.html?ticket=sub9']);
  const ensureApi = new WorkspaceApi({
    async rpc(method) {
      if (method === 'ensureForeverBox') return { state: 'running', vncUrl: 'https://host/vnc/fork/vnc.html?ticket=window5' };
      if (method === 'getSubagents') return { subagents: [] };
      return { state: 'running', vncUrl: 'https://host/vnc/fork/vnc.html?ticket=strippedNull' };
    },
    async endpoint() { return { origin: 'https://host' }; }
  }, async () => 'http://loopback');
  const ensurePicked = await ensureApi.getForeverBoxViewer('bot', true);
  assert.deepEqual([ensurePicked.slot, ensurePicked.vncUrl], ['fork', 'https://host/vnc/fork/vnc.html?ticket=window5']);
});

test('turn failure and tray notices carry the failed bot, title, detail and kind', () => {
  const api = attachmentApi({});
  for (const channel of ['server-turn-failed', 'tray-errors', 'tray-error']) {
    const notice = { agentId: 'failed', title: 'Turn failed', ...(channel === 'tray-error' ? { error: 'offline', titleKind: 'provider' } :
      channel === 'tray-errors' ? { message: 'offline', titleKind: 'provider' } : { detail: 'offline', errorKind: 'provider' }) };
    const payload = channel === 'tray-error' ? { error: notice } : channel === 'tray-errors' ? { notice } : notice;
    const value = api.parseRealtimeFrame(frame(channel, payload));
    assert.deepEqual([value.agentId, value.kind, value.activityPhase, value.hasRunningFlag, value.isRunning, value.errorTitle, value.errorDetail, value.errorKind],
      ['failed', 'agent_activity', 'failed', true, false, 'Turn failed', 'offline', 'provider']);
  }
});

test('library upload skips only identical named files and posts SHA-256 within 60 seconds', async (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'rok-library-')); t.after(() => rmSync(dir, { recursive: true, force: true }));
  const path = join(dir, 'local'); writeFileSync(path, 'abc'); const digest = createHash('sha256').update('abc').digest('hex');
  let remote = { name: 'doc', sha256: digest.toUpperCase() }; const posts = [];
  const api = new WorkspaceApi({ async json(path, ...args) { if (path === '/local/files?agentId=bot') {
    if (!remote) throw new HostError(503, 'offline'); return { files: [remote] }; } posts.push([path, ...args]); return {}; } });
  assert.equal(await api.uploadLibraryFile('bot', path, 'sub/doc'), true); assert.equal(posts.length, 0);
  for (const different of [{ name: 'other', sha256: digest }, { name: 'doc', sha256: 'different' }, null]) {
    remote = different; assert.equal(await api.uploadLibraryFile('bot', path, 'sub/doc'), true);
    assert.deepEqual(posts.pop(), ['/local/files', 'POST', { agentId: 'bot', fileName: 'doc', sha256: digest, base64: 'YWJj', contentType: 'application/octet-stream' }, 60000]);
  }
  const fileHash = (await import('kit:@kit.CoreFileKit')).hash;
  t.mock.method(fileHash, 'hash', async () => { throw new Error('file hash unavailable'); });
  const crypto = (await import('kit:@kit.CryptoArchitectureKit')).cryptoFramework;
  crypto.createMd = algorithm => {
    assert.equal(algorithm, 'SHA256'); const md = createHash('sha256');
    return { async update(blob) { md.update(blob.data); }, async digest() { return { data: md.digest() }; } };
  };
  t.after(() => { delete crypto.createMd; });
  assert.equal(await api.uploadLibraryFile('bot', path, 'doc'), true);
  assert.equal(posts.pop()[2].sha256, digest);
});

test('OAuth connectors may be added without being connected', async () => {
  const api = new WorkspaceApi({ async mobile(method) { return method === 'ListMarketplacePlugins' ? { plugins: [{ id: 1, fullRef: 'plugin' }] } : {}; },
    async json() { return { connectors: [local] }; } });
  const local = { id: 'plugin', auth: { type: 'oauth2' } };
  for (const key of ['', 'connected', 'hasCredential']) {
    if (key) local[key] = true; const plugin = (await api.listConnectorPlugins())[0];
    assert.deepEqual([plugin.oauthAdded, plugin.oauthConnected], [true, !!key]); if (key) delete local[key];
  }
  local.auth.type = 'none'; local.connected = true; const plugin = (await api.listConnectorPlugins())[0];
  assert.deepEqual([plugin.oauthAdded, plugin.oauthConnected], [false, false]);
});

test('device registration retries a rejected Huawei provider once without changing the local preference', async () => {
  const calls = [];
  const rejection = '推送方式无效';
  const storage = { async loadConnection() { return { token: 'token', clientDeviceId: 'client' }; }, async savePushConfig() {} };
  const bridge = new PushBridge(storage, { async json(path, method, body) {
    calls.push([path, method, body.kind, body.clientKind, body.push.provider, body.push.registrationError]);
    if (body.push.provider === 'huawei') throw new HostError(400, rejection);
    return {};
  } });
  const result = await bridge.register({ provider: 'huawei' });
  assert.deepEqual(calls, [
    ['/local/device', 'PUT', 'desktop', 'harmonyos', 'huawei', ''],
    ['/local/device', 'PUT', 'desktop', 'harmonyos', 'none', rejection]
  ]);
  assert.equal(result.provider, 'huawei');
  assert.equal(result.registrationError, rejection);
});

test('a missing Harmony update endpoint reports no update; other Host errors propagate', async () => {
  const storage = { async loadConnection() { return { displayServer: 'host', deviceId: 'device' }; }, async read() { return ''; } };
  let error = new HostError(404, 'Not Found');
  const updater = new UpdaterService(storage, { async json(path) { assert.equal(path, '/local/updates/harmony.json'); throw error; } });
  assert.deepEqual(await updater.check(true), {
    available: false, schema: 'rokbot-harmony-update/v1', versionName: '1.2', versionCode: 12, bundleName: 'dev.rokbot.local',
    sizeBytes: 0, sha256: '', releaseNotes: '', downloadUrl: '', appGalleryUrl: '', enterpriseInstallUrl: '', publishedAt: ''
  });
  error = new HostError(500, 'Internal Server Error');
  await assert.rejects(updater.check(true), err => err === error);
});

test('group names respect account order, localized separators and the 72-unit boundary', () => {
  assert.equal(groupName([' A ', 'B', 'C'], '', false), 'A, B, and C');
  assert.equal(groupName(['A'], 'Me', false), 'A, Me');
  assert.equal(groupName(['A', 'B'], '我', true), '我、A、B');
  assert.equal(groupName(['X'.repeat(73)], '', false), 'X'.repeat(72));
  assert.equal(groupName(['X'.repeat(71) + '🐈'], '', false), 'X'.repeat(71));
});

function groupHost(failAt) {
  const calls = [];
  const client = {
    async json(path) { assert.equal(path, '/local/profile'); return { displayName: 'Me' }; },
    async rpc(method, body) {
      calls.push([method, body]);
      if (method === failAt || (method === 'createAgent' && body.name === failAt)) throw new Error('Host rejected ' + failAt);
      switch (method) {
        case 'listAgents': return [{ id: 'old', name: 'Existing' }];
        case 'createAgent': return { agent: { id: 'new-' + body.name, name: body.name } };
        case 'createGroup': return { id: 'group' };
        case 'deleteAgents': return {};
        default: throw new Error('Unexpected RPC ' + method);
      }
    }
  };
  const api = hostApi(client, { scope: 'test', async saveCachedAgents() {} },
    { async loadAppSettings() { return { avatarStyle: '' }; } }, null);
  return { api, calls };
}

const groupDraft = { selectedAgentIds: ['old', 'old'], inlineNewBotNames: ['First', 'Second'], initialPrompt: '' };

test('group rollback deletes only inline Bots actually created before a failure', async () => {
  for (const [failAt, created] of [['Second', ['new-First']], ['createGroup', ['new-First', 'new-Second']]]) {
    const { api, calls } = groupHost(failAt);
    const result = await api.createGroupWithRollback(groupDraft);
    assert.equal(result.ok, false);
    assert.match(result.error, /Host rejected/);
    assert.deepEqual(result.createdTempBotIds, created);
    assert.deepEqual(calls.filter(([method]) => method === 'deleteAgents'), [['deleteAgents', { ids: created }]]);
  }
});

test('after group creation, a rejected initial prompt does not trigger rollback', async () => {
  const { api, calls } = groupHost('sendPrompt');
  const result = await api.createGroupWithRollback({ ...groupDraft, initialPrompt: 'Hello' });
  assert.equal(result.ok, true);
  assert.equal(result.groupId, 'group');
  assert.match(result.error, /Host rejected sendPrompt/);
  assert.deepEqual(calls.find(([method]) => method === 'createGroup')[1].memberAgentIds, ['old', 'new-First', 'new-Second']);
  assert.equal(calls.some(([method]) => method === 'deleteAgents'), false);
});

test('invalid group sizes fail before making any RPCs', async () => {
  const { api, calls } = groupHost();
  for (const names of [[], Array(7).fill('new')]) {
    const result = await api.createGroupWithRollback({ selectedAgentIds: [], inlineNewBotNames: names, initialPrompt: '' });
    assert.equal(result.ok, false);
  }
  assert.deepEqual(calls, []);
});

test('avatar generation validates the subject, requests a square image and surfaces Host errors', async () => {
  let reply = { success: { imageData: 'AQID', mimeType: 'image/webp' } };
  const calls = [];
  const api = hostApi({ async json(...args) { calls.push(args); return reply; } }, null, null, null);
  await assert.rejects(api.generateAvatarImage(' \n '), { message: 'Describe the avatar first.' });
  assert.equal(await api.generateAvatarImage('  fox  '), 'data:image/webp;base64,AQID');
  assert.deepEqual(calls, [['/local/avatar/generate', 'POST', { subject: 'fox', aspectRatio: '1:1' }, 200000]]);
  reply = { error: { error: '  No image models available  ' } };
  await assert.rejects(api.generateAvatarImage('fox'), { message: 'No image models available' });
  reply = { success: { imageData: 'AQID', mimeType: 'text/plain' } };
  await assert.rejects(api.generateAvatarImage('fox'), { message: 'The Host returned no avatar image.' });
});

test('profile avatar writes send raw base64 for JPEG, WebP and PNG, or null to clear', async () => {
  const writes = [];
  const api = hostApi({ async rpc(method, body) {
    if (method === 'setAgentAvatarBytes') writes.push(body);
  } }, { scope: 'host' }, null, null);
  for (const prefix of ['data:image/jpeg;base64,', 'data:image/webp;base64,', 'DATA:IMAGE/PNG;BASE64,', '']) {
    await api.updateAgentProfile('bot', '', '', '', '', '', prefix + 'AQI=', false);
    assert.deepEqual(writes.pop(), { id: 'bot', pngBase64: 'AQI=' });
  }
  await api.updateAgentProfile('bot', '', '', '', '', '', '', true);
  assert.deepEqual(writes, [{ id: 'bot', pngBase64: null }]);
});

test('roster and creation share a scoped binary avatar cache; profile writes and resets invalidate it', async () => {
  const bot = { id: 'bot-1', avatarUrl: '/avatars/bot-1?v=2' };
  const local = { scope: 'first', async saveCachedAgents() {} };
  const calls = [];
  const api = hostApi({
    async rpc(method) { return method === 'createAgent' ? { agent: bot } : [bot]; },
    async raw(...args) {
      calls.push(args);
      return { header: { 'Content-Type': 'image/webp; charset=binary' }, result: Uint8Array.of(calls.length).buffer };
    }
  }, local, null, null);
  const avatar = async () => (await api.listAgents())[0].avatarDataUrl;
  assert.equal(await avatar(), 'data:image/webp;base64,AQ==');
  assert.equal((await api.createBot('Bot', '', '', '')).avatarDataUrl, 'data:image/webp;base64,AQ==');
  assert.equal(await avatar(), 'data:image/webp;base64,AQ==');
  assert.deepEqual(calls, [[bot.avatarUrl, 'GET', undefined, 15000, '', true]]);
  await api.updateAgentProfile(bot.id, '', '', '', '', '', 'Ag==', false);
  assert.equal(await avatar(), 'data:image/webp;base64,Ag==');
  await api.updateAgentProfile(bot.id, '', '', '', '', '', '', true);
  assert.equal(await avatar(), 'data:image/webp;base64,Aw==');
  local.scope = 'second';
  assert.equal(await avatar(), 'data:image/webp;base64,BA==');
  api.resetHostState();
  assert.equal(await avatar(), 'data:image/webp;base64,BQ==');
});

test('avatar hydration isolates failures, skips non-relative or inline images and sniffs binary views', async () => {
  const rows = [{ avatarUrl: '/broken' }, { avatarUrl: '//outside/image' }, { avatarUrl: 'https://outside/image' },
    { avatarUrl: '/inline', avatarDataUrl: 'inline' }, { avatarUrl: '/jpeg' }, { avatarUrl: '/webp' }, { avatarUrl: '/png' }];
  const client = { async rpc() { return { agents: rows }; } };
  const api = hostApi(client, { scope: 'host', async saveCachedAgents() {} }, null, null);
  assert.equal((await api.listAgents())[0].avatarDataUrl, '');
  const calls = [];
  client.raw = async path => {
    calls.push(path);
    if (path === '/broken') throw new Error('404');
    const result = path === '/jpeg' ? Uint8Array.of(0, 255, 216).subarray(1) :
      path === '/webp' ? Buffer.from('RIFF0000WEBP') : Uint8Array.of(137, 80, 78, 71);
    return { result, header: { 'content-type': 'application/octet-stream' } };
  };
  assert.deepEqual((await api.listAgents()).map(agent => agent.avatarDataUrl), ['', '', '', 'inline',
    'data:image/jpeg;base64,/9g=', 'data:image/webp;base64,UklGRjAwMDBXRUJQ', 'data:image/png;base64,iVBORw==']);
  assert.deepEqual(calls, ['/broken', '/jpeg', '/webp', '/png']);
});

test('app settings normalize missing and legacy avatar styles without changing a chosen style', async () => {
  const storage = new SecureStorage();
  storage.read = async () => '';
  const defaults = await storage.loadAppSettings();
  assert.equal(defaults.avatarStyle, 'chassis');
  for (const style of [undefined, '', 'squircle', 'circle', 'custom-style']) {
    storage.read = async () => JSON.stringify({ language: 'zh', avatarStyle: style });
    assert.deepEqual(await storage.loadAppSettings(), { ...defaults, language: 'zh', avatarStyle: style === 'custom-style' ? style : 'chassis' });
  }
});

test('settings and snapshots migrate legacy HUKS and asset records on write; subsequent reads are plain', async t => {
  const storage = new SecureStorage(), disk = new Map([['appSettings', ['ciphertext']]]);
  storage.pref = { get: (key, fallback) => disk.get(key) ?? fallback, put: (key, value) => disk.set(key, value), flush() {} };
  const legacy = t.mock.method(storage, 'readLegacyHuks', async () => '{"avatarStyle":"squircle"}');
  const assets = t.mock.method(storage, 'tryReadAsset', async key => key === 'widgetSnapshot' ? '{"totalUnread":2}' : null);
  const removed = t.mock.method(storage, 'tryRemoveAsset', async () => {});
  const settings = await storage.loadAppSettings(), snapshot = await storage.loadWidgetSnapshot();
  assert.equal(settings.avatarStyle, 'chassis'); assert.equal(snapshot.totalUnread, 2);
  assert.deepEqual(disk.get('appSettings'), ['ciphertext']);
  await storage.saveAppSettings(settings); await storage.saveWidgetSnapshot(snapshot);
  assert.deepEqual([...disk.values()], [JSON.stringify(settings), JSON.stringify(snapshot)]);
  assert.deepEqual(await storage.loadAppSettings(), settings); assert.deepEqual(await storage.loadWidgetSnapshot(), snapshot);
  assert.equal(assets.mock.callCount(), 2); assert.equal(legacy.mock.callCount(), 1);
  assert.deepEqual(removed.mock.calls.map(call => call.arguments[0]), ['appSettings', 'widgetSnapshot']);
});

test('widget storage is shared once initialized, secure only before initialization', async t => {
  const api = new RokCore();
  const legacy = t.mock.method(api.secure, 'loadWidgetSnapshot', async () => ({ totalUnread: 1 }));
  const save = t.mock.method(api.secure, 'saveWidgetSnapshot', async () => {});
  const snapshot = bridge.normalizeWidgetSnapshot({ totalUnread: 4 });
  assert.deepEqual(await api.loadWidgetSnapshot(), { totalUnread: 1 });
  await api.saveWidgetSnapshot(snapshot);
  const { disk } = mockFormStores(t);
  api.context = {};
  await api.saveWidgetSnapshot(snapshot);
  assert.equal(disk.get('rokbot_harmony_store').get('widgetSnapshotJson'), JSON.stringify(snapshot));
  assert.deepEqual(await api.loadWidgetSnapshot(), snapshot);
  assert.equal(save.mock.callCount(), 1); assert.equal(legacy.mock.callCount(), 1);
});

test('GET and PUT /local/model translate both UI aliases and emit only Host scenario keys', async () => {
  const scenarioKeys = ['suggestions', 'summarization', 'memoryExtraction', 'autoReview', 'subagent', 'automation', 'proactive'];
  const routes = Object.fromEntries(scenarioKeys.map(key => [key, { profileId: key + '-model', effort: 'high' }]));
  const writes = [];
  const api = new ModelSuggestionApi({ async json(path, method = 'GET', body) {
    assert.equal(path, '/local/model');
    if (method === 'GET') return { config: { scenarioRoutes: routes } };
    assert.equal(method, 'PUT');
    writes.push(body.scenarioRoutes);
    return { ok: true, config: body };
  } });

  const state = await api.getModelConfig();
  assert.deepEqual(state.scenarioRoutes, {
    suggestions: 'suggestions-model', compaction: 'summarization-model', memory: 'memoryExtraction-model',
    autoReview: 'autoReview-model', subagent: 'subagent-model', automation: 'automation-model', proactive: 'proactive-model'
  });
  assert.equal((await api.saveModelConfig(state, '')).ok, true);
  assert.deepEqual(writes[0], routes);

  state.scenarioRoutes.compaction = 'new-summary';
  state.scenarioRoutes.memory = 'new-memory';
  assert.equal((await api.saveModelConfig(state, '')).ok, true);
  assert.deepEqual(Object.keys(writes[1]).sort(), [...scenarioKeys].sort());
  assert.deepEqual(writes[1].summarization, { profileId: 'new-summary', effort: 'default' });
  assert.deepEqual(writes[1].memoryExtraction, { profileId: 'new-memory', effort: 'default' });
  state.scenarioRoutes.compaction = '';
  state.scenarioRoutes.memory = '';
  assert.equal((await api.saveModelConfig(state, '')).ok, true);
  assert.ok(!('summarization' in writes[2]) && !('memoryExtraction' in writes[2]));
});

test('transcript windows normalize wrapped messages, rich blocks and pagination', () => {
  const origin = 'https://my-host';
  const canvasId = '11111111-2222-3333-4444-555555555555';
  const page = transcriptPage({ nextBeforeSeq: 10, entries: [{ seq: 11, entry: {
    id: 'entry', fromAgent: { id: 'sender', name: 'Sender' }, isStreaming: true,
    createdAt: '2025-01-01T00:00:00Z', replyTo: { id: 'question', text: 'Why?' },
    message: { content: [
      { type: 'text', text: `See /canvas/app/${canvasId}` }, { type: 'thinking', thinking: 'Reason' },
      { type: 'tool_use', id: 'call', name: 'lookup', input: { term: 'abc' } },
      { type: 'file', filePath: '/files/report', fileName: 'report.txt', contentType: 'text/plain', size: 9 }
    ] }
  } }] }, 'conversation', origin);
  assert.equal(page.nextBeforeSeq, 10);
  assert.equal(page.hasMore, true);
  assert.equal(page.entries.length, 1);
  const [entry] = page.entries;
  assert.deepEqual([entry.id, entry.seq, entry.agentId, entry.senderAgentId, entry.senderName, entry.role],
    ['entry', 11, 'conversation', 'sender', 'Sender', 'assistant']);
  assert.deepEqual([entry.text, entry.reasoningText, entry.streaming, entry.timestampMs],
    [`See /canvas/app/${canvasId}`, 'Reason', true, Date.UTC(2025, 0, 1)]);
  assert.deepEqual([entry.replyToId, entry.replyPreview], ['question', 'Why?']);
  assert.deepEqual(entry.canvases.map(ref => ref.url), [`${origin}/canvas/app/${canvasId}`]);
  assert.deepEqual(entry.attachments.map(file => [file.path, file.name, file.mimeType, file.sizeBytes]),
    [['/files/report', 'report.txt', 'text/plain', 9]]);
  assert.deepEqual(entry.toolCalls.map(call => [call.id, call.name, JSON.parse(call.inputJson)]),
    [['call', 'lookup', { term: 'abc' }]]);
});

test('transcript windows distinguish the last page from a malformed response', () => {
  const last = transcriptPage({ entries: [{ kind: 'user-message', prompt: 'Question' }] }, 'bot', 'https://host');
  assert.deepEqual([last.entries[0].role, last.entries[0].text, last.hasMore, last.nextBeforeSeq], ['user', 'Question', false, 0]);
  assert.throws(() => transcriptPage({ entries: {} }, 'bot', ''), /Invalid transcript window/);
});

function frame(channel, payload, agentId = 'frame-agent') {
  return { channel, rawJson: JSON.stringify({ channel, payload }), agentId, id: '42', event: 'message' };
}

test('task services encode IDs, project overview and snapshot fields, and send only supplied mutation/nudge arguments', async () => {
  const api = new RokCore(), calls = [], agentId = 'bot/一', path = '/local/tasks/bot%2F%E4%B8%80';
  const progress = { summary: 'testing', phase: 'working', done: 2, total: 4, open: 2, blocked: 1, runningWorkers: 1 };
  const task = { key: 'one', title: 'First', status: 'for_review', notes: 'Check', updatedAtMs: 123 };
  const worker = { kind: 'turn', workId: 'w1', title: 'Verify', status: 'running', elapsedMs: 21, toolCallCount: 2, lastActivity: 'read', stalled: false };
  const activity = { kind: 'tool', label: 'Read file', atMs: 121 };
  const snapshot = { agentId, name: 'Name', isRunning: true, activeProgress: progress, tasks: [task], workers: [worker], activity: [activity] };
  const overview = { agentId, name: 'Name', isRunning: true, isGroup: false, openTaskCount: 2, blockedTaskCount: 1, runningWorkerCount: 1, activeProgress: progress };
  let reply = { items: [null, {}, { ...overview, extra: 1 }] };
  api.http.json = async (...args) => { calls.push(args); return reply; };
  assert.deepEqual(await api.getTasksOverview(), [overview]);
  reply = { snapshot: { ...snapshot, tasks: [null, [], 'bad', { ...task, extra: 1 }], workers: [null, worker], activity: [activity, false] } };
  assert.deepEqual(await api.getAgentTaskProgress(agentId), snapshot);
  reply = snapshot;
  assert.deepEqual(await api.mutateAgentTask(agentId, 'update', 'one', 'done', 'First', 'Checked'), snapshot);
  reply = { snapshot };
  assert.deepEqual(await api.nudgeAgentTask(agentId, 'worker', 'w1'), snapshot);
  reply = { ok: true, snapshot: null };
  assert.equal(await api.getAgentTaskProgress(agentId), null);
  reply = { ok: true };
  assert.equal(await api.mutateAgentTask(agentId, 'clear', '', '', ''), null);
  assert.equal(await api.nudgeAgentTask(agentId, 'continue'), null);
  assert.deepEqual(calls, [
    ['/local/tasks/overview', 'GET'], [path, 'GET'],
    [path + '/mutate', 'POST', { op: 'update', key: 'one', status: 'done', title: 'First', notes: 'Checked' }],
    [path + '/nudge', 'POST', { kind: 'worker', workId: 'w1' }, 90000], [path, 'GET'],
    [path + '/mutate', 'POST', { op: 'clear' }], [path + '/nudge', 'POST', { kind: 'continue' }, 90000]
  ]);
});

test('task-progress SSE accepts channel or event, full snapshots, inline fields and invalidations without snapshots', () => {
  const api = new RokCore();
  const snapshot = { agentId: 'bot', tasks: [{ key: 'one' }], workers: [{}], activity: [{}] };
  const expected = { agentId: 'bot', name: 'bot', isRunning: false, activeProgress: null,
    tasks: [{ key: 'one', title: '', status: 'queued', notes: '', updatedAtMs: 0 }],
    workers: [{ kind: 'subagent', workId: '', title: '', status: 'running', elapsedMs: 0, toolCallCount: 0, lastActivity: '', stalled: false }],
    activity: [{ kind: 'activity', label: '', atMs: 0 }] };
  for (const wire of [frame('task-progress', { snapshot }),
    { ...frame('other', { snapshot }), channel: 'task-progress' },
    { ...frame('other', snapshot), event: 'task-progress' },
    frame('other', { channel: 'task-progress', snapshot }),
    frame('other', { channel: 'task-progress', payload: { snapshot } }),
    { ...frame('', {}), event: 'task-progress', rawJson: JSON.stringify(snapshot) },
    { ...frame('', {}), channel: '', parsed: ArkTSUtils.ASON.parse(JSON.stringify({ channel: 'task-progress', payload: { snapshot } })) }]) {
    const delta = api.parseRealtimeFrame(wire);
    assert.equal(delta.kind, 'task_progress_updated'); assert.equal(delta.agentId, 'bot');
    assert.deepEqual(delta.taskSnapshot, expected);
  }
  const inline = api.parseRealtimeFrame(frame('task-progress', { tasks: [], activeProgress: { total: 4 } }, 'fallback'));
  assert.equal(inline.agentId, 'fallback'); assert.equal(inline.taskSnapshot.agentId, 'fallback'); assert.equal(inline.taskSnapshot.activeProgress.total, 4);
  const notice = api.parseRealtimeFrame({ ...frame('', {}, 'subject'), event: 'task-progress', rawJson: '' });
  assert.equal(notice.kind, 'task_progress_updated'); assert.equal(notice.agentId, 'subject'); assert.equal(notice.taskSnapshot, undefined);
  for (const payload of [{ agentId: 'notice' }, { agentId: 'notice', snapshot: null }]) {
    const delta = api.parseRealtimeFrame(frame('task-progress', payload));
    assert.equal(delta.kind, 'task_progress_updated'); assert.equal(delta.agentId, 'notice'); assert.equal(delta.taskSnapshot, undefined);
  }
});

test('current task freshness uses strict 6h/24h boundaries and never revives terminal or day-old tasks', () => {
  const hour = 3600_000, now = hour * 100;
  const step = (status, age, key) => ({ key, title: key, status, notes: '', updatedAtMs: now - age });
  const tasks = [step('in_progress', 6 * hour + 1, 'stopped'), step('queued', 24 * hour, 'day'), step('in_progress', 6 * hour, 'six'),
    step('queued', 24 * hour + 1, 'old'), step('done', 0, 'done'), step('canceled', 0, 'canceled'), step('for_review', 1, 'review')];
  const snapshot = { tasks, workers: [], isRunning: false };
  const originalOrder = tasks.map(task => task.key);
  const keys = overrides => har.filterCurrentAgentTasks({ ...snapshot, ...overrides }, now).map(task => task.key);
  assert.deepEqual(har.filterCurrentAgentTasks(null, now), []);
  assert.deepEqual(keys({ workers: [{ status: 'done' }] }), ['review', 'six', 'day']);
  for (const overrides of [{ isRunning: true }, { workers: [{ status: 'running' }] }]) {
    assert.deepEqual(keys(overrides), ['review', 'six', 'stopped', 'day']);
  }
  assert.deepEqual(tasks.map(task => task.key), originalOrder);
});

test('task capsule uses fresh counters only, prefers in-progress titles, and distinguishes running from idle or stale snapshots', () => {
  const now = 100 * 3600_000;
  const empty = { visible: false, ratioText: '', headline: '', phase: '', openCount: 0, doneCount: 0, totalCount: 0,
    blockedCount: 0, runningWorkerCount: 0 };
  const progress = { summary: 'Validating', done: 2, total: 4, open: 2, blocked: 1, phase: 'working', runningWorkers: 1 };
  const base = { agentId: 'bot', name: '', isRunning: false, tasks: [], workers: [], activeProgress: null, activity: [] };
  const summary = delta => har.computeTaskCapsuleSummary({ ...base, ...delta }, now);
  const stale = { status: 'in_progress', title: 'Old', updatedAtMs: now - 6 * 3600_000 - 1 };
  assert.deepEqual(har.computeTaskCapsuleSummary(null, now), empty);
  assert.deepEqual(summary({ isRunning: true }), empty);
  assert.deepEqual(summary({ activeProgress: progress }), empty);
  assert.deepEqual(summary({ activeProgress: progress, tasks: [stale, { status: 'done' }, { status: 'canceled' }] }), empty);
  assert.deepEqual(summary({ isRunning: true, activeProgress: progress }), { visible: true, ratioText: '2/4', headline: 'Validating',
    phase: 'working', openCount: 2, doneCount: 2, totalCount: 4, blockedCount: 1, runningWorkerCount: 1 });
  assert.equal(summary({ isRunning: true, activeProgress: { ...progress, summary: '' } }).visible, true);
  const labelOnly = summary({ isRunning: true, activeProgress: { ...progress, total: 0 } });
  assert.equal(labelOnly.visible, true); assert.equal(labelOnly.ratioText, '');
  const tasks = [{ status: 'for_review', title: 'Review', updatedAtMs: now }, { status: 'in_progress', title: 'Check', updatedAtMs: now - 1 }];
  assert.equal(summary({ tasks, activeProgress: progress }).headline, 'Validating');
  assert.deepEqual(summary({ tasks: [...tasks, stale], activeProgress: progress }), { ...empty, visible: true, headline: 'Check',
    ratioText: '0/2', openCount: 2, totalCount: 2, blockedCount: 1 });
  assert.equal(summary({ tasks: tasks.slice(0, 1) }).headline, 'Review');
  assert.deepEqual(summary({ workers: [{ status: 'running' }, { status: 'done' }] }), { ...empty, visible: true, runningWorkerCount: 1 });
});

test('task progress humanizer strips raw tool names and markdown, filters turn/bookkeeping items, and humanizes capsule headlines', () => {
  assert.equal(har.humanizeTaskActivity('mcpToolCall', true), '调用外部工具');
  assert.equal(har.humanizeTaskActivity('mcpToolCall', false), 'Calling external tool');
  assert.equal(har.humanizeTaskActivity('sendMessageToolCall', true), '发送消息回复');
  assert.equal(har.humanizeTaskActivity('computerUseToolCall', true), '操作浏览器/桌面');
  assert.equal(har.humanizeTaskActivity('customWidgetToolCall', true), '调用外部工具');
  assert.equal(har.humanizeTaskActivity('[running] 执行工具: shell: git status (shell)', true), '执行 Git 操作');
  assert.equal(har.humanizeTaskActivity('Background command: docker compose up -d', true), '操作 Docker 容器');
  assert.equal(har.humanizeTaskActivity('shell: node --test tests/*.test.mjs', false), 'Running tests');
  assert.equal(har.humanizeTaskActivity('mcp__github__list_issues', true), '调用工具: list_issues');

  assert.equal(
    har.stripInlineMarkdown('### 检查 **关键配置** 与 `my_snake_case` [文档](https://rokbot.dev)'),
    '检查 关键配置 与 my_snake_case 文档'
  );
  assert.equal(har.isBookkeepingActivity('create_tracked_tasks: add steps'), true);
  assert.equal(har.isBookkeepingActivity('任务清单已更新'), true);
  assert.equal(har.isBookkeepingActivity('sendMessageToolCall'), true);
  assert.equal(har.isBookkeepingActivity('send_message'), true);
  assert.equal(har.isBookkeepingActivity('reply_user'), true);
  assert.equal(har.isBookkeepingActivity('发送消息回复'), true);
  assert.equal(har.isBookkeepingActivity('Sending message'), true);
  assert.equal(har.isBookkeepingActivity('Checking deployment logs'), false);

  const workers = [
    { kind: 'turn', workId: 'w0', title: 'turn', status: 'running', elapsedMs: 1000, toolCallCount: 1, lastActivity: '', stalled: false },
    { kind: 'shell', workId: 'w1', title: 'Background command', status: 'running', elapsedMs: 4000, toolCallCount: 3, lastActivity: 'shell: scp a b', stalled: false },
    { kind: 'subagent', workId: 'w2', title: 'Inspect **logs**', status: 'running', elapsedMs: 5000, toolCallCount: 2, lastActivity: 'mcpToolCall', stalled: false }
  ];
  const visible = har.filterVisibleTaskWorkers(workers);
  assert.deepEqual(visible.map(w => w.workId), ['w1', 'w2']);
  assert.equal(har.humanizeWorkerKind('shell', true), '后台命令');
  assert.equal(har.humanizeWorkerKind('subagent', false), 'Subagent');
  assert.equal(har.humanizeWorkerTitle(visible[0], true), '传输同步文件');
  assert.equal(har.humanizeWorkerTitle(visible[1], true), 'Inspect logs');

  // Tool calls belong in the Thinking Bubble, NOT in Task Progress activities or Task Capsule
  assert.equal(har.isToolCallLabel('mcpToolCall'), true);
  assert.equal(har.isToolCallLabel('shell: git status'), true);
  assert.equal(har.isToolCallLabel('调用外部工具'), true);
  assert.equal(har.isToolCallLabel('更新 **部署脚本**'), false);
  assert.equal(har.isToolCallActivity({ kind: 'tool', label: '更新 **部署脚本**', atMs: 4 }), true);
  assert.equal(har.isToolCallActivity({ kind: 'milestone', label: '更新 **部署脚本**', atMs: 4 }), false);
  assert.equal(har.stripToolCallSummarySuffix('补充检索第二批赛事 · web_search', true), '补充检索第二批赛事');
  assert.equal(har.stripToolCallSummarySuffix('mcpToolCall', true), '');

  const rawActivities = [
    { kind: 'tool', label: 'create_tracked_tasks', atMs: 1 },
    { kind: 'tool', label: 'sendMessageToolCall', atMs: 1.5 },
    { kind: 'tool', label: 'mcpToolCall', atMs: 2 },
    { kind: 'tool', label: 'shell: git status', atMs: 3 },
    { kind: 'milestone', label: '更新 **部署脚本**', atMs: 4 }
  ];
  const activities = har.formatDisplayTaskActivities(rawActivities, true, 12);
  assert.deepEqual(activities.map(a => a.label), ['更新 部署脚本']);
  assert.deepEqual(har.extractToolActivityLabels(rawActivities, true, 8), ['调用外部工具', '执行 Git 操作']);

  const toolOnlyCapsule = har.computeTaskCapsuleSummary({
    agentId: 'bot',
    name: 'Bot',
    isRunning: true,
    tasks: [],
    workers: [workers[0]],
    activeProgress: { summary: 'mcpToolCall', phase: 'working', done: 0, total: 0, open: 0, blocked: 0, runningWorkers: 0 },
    activity: []
  }, 1000, true);
  assert.equal(toolOnlyCapsule.visible, false);
  assert.equal(toolOnlyCapsule.runningWorkerCount, 0);

  const hostApi = attachmentApi({});
  const parsedPlanDelta = hostApi.parseRealtimeFrame(frame('task-progress', {
    snapshot: {
      agentId: 'bot',
      name: '赛事',
      isRunning: true,
      tasks: [{ key: 'T-2', title: '校验链接', status: 'in_progress', updatedAtMs: 2000 }],
      planTasks: [
        { key: 'T-1', title: '检索赛事', status: 'done', updatedAtMs: 1000 },
        { key: 'T-2', title: '校验链接', status: 'in_progress', updatedAtMs: 2000 },
        { key: 'T-3', title: '发给用户', status: 'queued', updatedAtMs: 2000 }
      ]
    }
  }, 'bot'));
  assert.deepEqual(parsedPlanDelta.taskSnapshot.planTasks.map(s => [s.title, s.status]), [
    ['检索赛事', 'done'],
    ['校验链接', 'in_progress'],
    ['发给用户', 'queued']
  ]);

  // Live transcript tool-call update routes straight to agent_activity for Thinking Bubble
  const toolDelta = hostApi.parseRealtimeFrame(frame('transcript', {
    type: 'tool',
    update: { type: 'tool_start', toolName: 'web_search', args: { query: 'hackathon 2026' } }
  }, 'bot'));
  assert.equal(toolDelta.kind, 'agent_activity');
  assert.equal(toolDelta.isRunning, true);
  assert.ok(toolDelta.activityLabel.length > 0);
});

test('proactive settings preserve full wire configuration and refresh incomplete PUT responses across quiet modes', async () => {
  const api = new RokCore(), path = '/local/proactive/settings', calls = [];
  const persona = { archetype: 'coach', labelZh: '教练', labelEn: 'Coach', toneZh: '轻松', toneEn: 'Relaxed' };
  const state = { dailySentCount: 2, unansweredCount: 1, inQuietHours: true, backedOff: true };
  const bots = [{ agentId: 'one', name: 'One', persona, state, effective: { maxDaily: 8 } }, { agentId: 'two', effective: { maxDaily: 4 } }];
  let settings = { version: 1, extra: { keep: true }, defaults: { mode: 'task_only', quietHours: { timeZone: 'UTC' }, future: 5 },
    bots: { one: { maxDaily: 8, quietHours: { enabled: false, start: '23:00', end: '06:00' } }, two: { mode: 'off' } } };
  const original = structuredClone(settings);
  let putBots = bots.map(({ effective, ...rest }) => rest);
  api.http.json = async (url, method, body) => {
    assert.equal(url, path); calls.push(method);
    if (method === 'GET') return { settings, bots };
    assert.equal(method, 'PUT'); settings = structuredClone(body); return { settings, bots: putBots };
  };
  let bundle = await api.getProactiveSettings();
  assert.deepEqual(JSON.parse(bundle.rawSettingsJson), original);
  assert.deepEqual(bundle.defaults, { enabled: true, mode: 'task_only', personaAdapt: true, quietEnabled: true, quietStart: '22:30', quietEnd: '08:00',
    maxDailyPerBot: 3, minIntervalMinutes: 60, checkInIntervalMinutes: 120, milestoneReportMinutes: 5, backoffAfterUnanswered: 2 });
  assert.deepEqual(bundle.bots[0], { agentId: 'one', name: 'One', mode: 'inherit', styleOverride: 'auto', customHint: '', quietMode: 'off',
    quietStart: '23:00', quietEnd: '06:00', persona, maxDaily: 8, ...state });
  assert.equal(bundle.bots[1].quietMode, 'inherit'); assert.equal(bundle.bots[1].persona.archetype, 'executive');
  const updated = { enabled: false, mode: 'off', personaAdapt: false, quietEnabled: false, quietStart: '20:00', quietEnd: '09:00',
    maxDailyPerBot: 4, minIntervalMinutes: 25, checkInIntervalMinutes: 75, milestoneReportMinutes: 10, backoffAfterUnanswered: 3 };
  const saved = await api.saveProactiveDefaults(bundle, updated);
  assert.deepEqual(JSON.parse(bundle.rawSettingsJson), original);
  assert.deepEqual(calls.splice(0), ['GET', 'PUT', 'GET']);
  assert.deepEqual(saved.defaults, updated); assert.deepEqual(saved.bots.map(bot => bot.maxDaily), [8, 4]);
  const { quietEnabled, quietStart, quietEnd, ...scalarDefaults } = updated;
  const expectedDefaults = { ...scalarDefaults, future: 5, quietHours: { enabled: quietEnabled, start: quietStart, end: quietEnd, timeZone: 'UTC' } };
  assert.deepEqual(settings, { ...original, defaults: expectedDefaults });
  bundle = saved;
  for (const quietMode of ['inherit', 'custom', 'off']) {
    putBots = quietMode === 'inherit' ? [] : bots;
    const rule = { mode: 'full', styleOverride: 'concise', customHint: 'Keep it short', quietMode, quietStart: '22:00', quietEnd: '07:00' };
    bundle = await api.saveBotProactiveRule(bundle, 'one', rule);
    const expectedRule = { maxDaily: 8, mode: rule.mode, styleOverride: rule.styleOverride, customHint: rule.customHint };
    if (quietMode !== 'inherit') expectedRule.quietHours = { enabled: quietMode !== 'off', start: rule.quietStart, end: rule.quietEnd };
    assert.deepEqual(settings, { ...original, defaults: expectedDefaults, bots: { one: expectedRule, two: original.bots.two } });
    assert.deepEqual(JSON.parse(bundle.rawSettingsJson), settings);
    assert.equal(bundle.bots.length, 2); assert.equal(bundle.bots[0].quietMode, quietMode);
    assert.equal(bundle.bots[0].quietStart, quietMode === 'inherit' ? updated.quietStart : rule.quietStart);
    assert.deepEqual(calls.splice(0), quietMode === 'inherit' ? ['PUT', 'GET'] : ['PUT']);
  }
});

test('proactive history and manual triggers use encoded paths, optional hints, long timeouts, and preview fallbacks', async () => {
  const api = new RokCore(), calls = [], agentId = 'dev/甲', encoded = 'dev%2F%E7%94%B2';
  const item = { agentId, botName: 'Dev', trigger: 'milestone', archetype: 'researcher', decision: 'sent', preview: 'Done', manualTest: true, atMs: 1234 };
  let reply = { items: [null, { ...item, extra: 1 }] };
  api.http.json = async (...args) => { calls.push(args); return reply; };
  assert.deepEqual(await api.getProactiveHistory(agentId, 25), [item]);
  reply = {};
  assert.deepEqual(await api.getProactiveHistory('  ', 3), []);
  assert.deepEqual(calls.splice(0), [['/local/proactive/history?limit=25&agentId=' + encoded, 'GET'], ['/local/proactive/history?limit=3', 'GET']]);
  for (const [response, hint, preview] of [
    [{ ok: true, decision: 'sent', preview: 'primary', message: 'secondary', reply: 'last' }, 'Review tasks', 'primary'],
    [{ ok: true, decision: 'sent', message: 'secondary', reply: 'last' }, undefined, 'secondary'],
    [{ ok: true, decision: 'sent', preview: '', reply: 'last' }, '', 'last'],
    [{ ok: false, decision: 'unavailable', error: 'No runner' }, undefined, '']
  ]) {
    reply = response;
    assert.deepEqual(await api.triggerProactiveTest(agentId, hint), { ok: reply.ok, decision: reply.decision, preview, error: reply.error || '' });
    assert.deepEqual(calls.splice(0), [['/local/proactive/' + encoded + '/trigger', 'POST', hint ? { hint, promptHint: hint } : {}, 90000]]);
  }
});

test('task capsule preference defaults on, persists false, and survives legacy saves that omit the field', async () => {
  const storage = new SecureStorage(); let saved = '{"language":"zh"}';
  storage.read = async key => { assert.equal(key, 'appSettings'); return saved; };
  storage.write = async (key, json) => { assert.equal(key, 'appSettings'); saved = json; };
  const legacy = { language: 'zh' };
  assert.equal((await storage.loadAppSettings()).showTaskProgressCapsule, true);
  await storage.saveAppSettings(legacy);
  assert.equal(JSON.parse(saved).showTaskProgressCapsule, true);
  await storage.saveAppSettings({ ...legacy, showTaskProgressCapsule: false });
  assert.equal(JSON.parse(saved).showTaskProgressCapsule, false);
  await storage.saveAppSettings(legacy);
  assert.equal((await storage.loadAppSettings()).showTaskProgressCapsule, false);
  await storage.saveAppSettings({ ...legacy, showTaskProgressCapsule: true });
  assert.equal((await storage.loadAppSettings()).showTaskProgressCapsule, true);
});

test('settings deep links route catalog and legacy aliases across app and local schemes but reject non-settings URLs', () => {
  const groups = {
    usage: 'usage usage-and-billing usage-breakdown grok-bot-usage personal-usage plan manage-plan my-plan usage-limits additional-usage usage-resets on-demand billing cancel-trial unified-plan',
    models: 'model models', suggestions: 'input-suggestions suggestions', proactive: 'proactive-interaction proactive', tasks: 'tasks task-progress',
    migrate: 'migrate data-sharing import-memory', updater: 'updates update-status rokbot-updates grok-bot-updates update-channel automatic-updates',
    about: 'about rokbot-about', avatarStyle: 'avatar-style',
    computers: 'computer computers remote-desktop your-computer manage-devices computer-use bot-computer update-computer reset-computer local-execution egress',
    connectors: 'connected-apps connectors', vault: 'auto-review auto-review-rules permissions vault', push: 'notifications notification-sound-enabled notification-sound',
    diagnostics: 'network-debugger diagnostics', profile: 'account profile',
    connection: 'general connection appearance theme accent list-arrangement language timezone voice spell-check microphone hardware-acceleration'
  };
  for (const [route, names] of Object.entries(groups)) for (const name of names.split(' ')) {
    for (const scheme of ['grokbot', 'ROKBOT', 'sand']) assert.equal(har.parseRokSettingsDeepLink(`${scheme}://ApP/v1/settings?x=1&id=${name}#fragment`), route, name);
    for (const scheme of ['grokbot-local', 'ROKBOT-LOCAL']) assert.equal(har.parseRokSettingsDeepLink(`${scheme}://SETTINGS/${name}#fragment`), route, name);
  }
  assert.equal(har.parseRokSettingsDeepLink('rokbot://app/v1/settings?id=Task%2DProgress'), 'tasks');
  for (const url of ['', 'tasks', 'https://app/v1/settings?id=tasks', 'sand-local://settings/tasks', 'sand://other/v1/settings?id=tasks',
    'rokbot://app@evil/v1/settings?id=tasks', 'rokbot://app/v1/SETTINGS?id=tasks', 'grokbot-local://other/tasks', 'grokbot-local://settings/',
    'rokbot://app/v1/settings?next=id=tasks', 'rokbot://app/v1/settings#?id=tasks', 'rokbot://app/v1/settings?id=', 'rokbot://app/v1/settings?id=%E0',
    'rokbot-local://settings/not-in-catalog', 'rokbot-local://settings/tasks/extra']) assert.equal(har.parseRokSettingsDeepLink(url), '', url);
});

test('realtime transcript snapshots and mutations normalize rows, agent IDs, and current-origin canvas URLs', () => {
  let origin = 'https://first-host';
  const api = hostApi({}, { scope: 'host' }, null, null, () => origin);
  const parse = payload => api.parseRealtimeFrame(frame('transcript', payload));
  const path = '/canvas/app/11111111-2222-3333-4444-555555555555';
  const snapshot = parse({ type: 'snapshot', agentId: 'target', activeAgentId: 'other', entries: [
    { seq: 9, clientNonce: 'batch', entry: { id: 'file', kind: 'user-attachment', file_path: '/uploads/blob',
      file_name: 'notes.txt', byteSize: 42, mimeType: 'text/plain' } },
    { seq: 10, clientNonce: 'outer', entry: { id: 'reply', clientNonce: 'inner', text: path, delta: 'ignored', message: { isStreaming: true } } }
  ] });
  assert.deepEqual([snapshot.kind, snapshot.agentId, snapshot.entry], ['transcript_snapshot', 'target', null]);
  assert.deepEqual(snapshot.entries.map(row => [row.id, row.seq, row.agentId, row.role, row.clientNonce, row.streaming]), [
    ['file', 9, 'target', 'user', 'batch', false], ['reply', 10, 'target', 'assistant', 'inner', true]
  ]);
  assert.deepEqual(snapshot.entries[0].attachments, [{ path: '/uploads/blob', name: 'notes.txt', mimeType: 'text/plain', sizeBytes: 42, url: '', localUri: '' }]);
  assert.equal(snapshot.entries[1].text, path);
  assert.equal(snapshot.entries[1].canvases[0].url, origin + path);

  origin = 'http://127.0.0.1:9000';
  const appended = parse({ type: 'appended', activeAgentId: 'active', entry: { id: 'new', text: '', textDelta: path, message: { streaming: true } } });
  assert.deepEqual([appended.kind, appended.agentId, appended.entry.agentId, appended.entry.text, appended.entry.streaming, appended.entry.canvases[0].url],
    ['transcript_appended', 'active', 'active', path, true, origin + path]);
  const updated = parse({ type: 'updated', entry: { id: 'new', delta: 'done', streaming: false, message: { isStreaming: true } } });
  assert.deepEqual([updated.kind, updated.agentId, updated.entry.id, updated.entry.text, updated.entry.streaming],
    ['transcript_updated', 'frame-agent', 'new', 'done', false]);
  for (const [payload, expected] of [[{ id: 'removed', entry: { id: 'other' } }, 'removed'], [{ entry: { id: 'nested' } }, 'nested']]) {
    const removed = parse({ type: 'removed', ...payload });
    assert.deepEqual([removed.kind, removed.removedEntryId, removed.entry], ['transcript_removed', expected, null]);
  }
  const cleared = parse({ type: 'cleared', agentId: 'target' });
  assert.deepEqual([cleared.kind, cleared.agentId, cleared.entries], ['transcript_cleared', 'target', []]);
});

test('runner send-message updates only produce a transcript entry when they have a stable ID', () => {
  const api = hostApi({}, {}, null, null);
  const update = { type: 'send-message', message: { type: 'text', text: 'reply' } };
  const parse = payload => api.parseRealtimeFrame(frame('transcript', { agentId: 'bot', ...payload }));
  const noId = parse({ update });
  assert.deepEqual([noId.kind, noId.agentId, noId.entry], ['other', 'bot', null]);
  const withId = parse({ update: { ...update, id: 'persisted' } });
  assert.deepEqual([withId.kind, withId.entry.id, withId.entry.text], ['transcript_appended', 'persisted', 'reply']);
  const canonical = parse({ type: 'updated', entry: { id: 'real', text: 'canonical' }, update });
  assert.deepEqual([canonical.kind, canonical.entry.id, canonical.entry.text], ['transcript_updated', 'real', 'canonical']);
});

test('realtime approvals from snapshots, appends and updates can be answered without fetching a window', async () => {
  const calls = [];
  const api = hostApi({ async rpc(method, body) { calls.push([method, body]); } }, {}, null, null);
  for (const [type, messageType, field, method, approved] of [
    ['snapshot', 'auto-review-approval', 'approval', 'resolveAutoReviewApproval', true],
    ['appended', 'local-tool-permission', 'ask', 'resolveLocalToolPermission', false],
    ['updated', 'auto-review-approval', 'approval', 'resolveAutoReviewApproval', false]
  ]) {
    const entry = { id: type, message: { type: messageType, [field]: { requestId: 'request', status: 'pending' } } };
    const payload = type === 'snapshot' ? { type, entries: [{ seq: 1, entry }] } : { type, entry };
    const delta = api.parseRealtimeFrame(frame('transcript', payload, 'bot'));
    assert.equal((delta.entry ?? delta.entries[0]).toolCalls[0].approvalId, 'request');
    assert.equal(await api.respondApproval('bot', 'request', approved), true);
    assert.deepEqual(calls.at(-1), [method, { agentId: 'bot', entryId: type, requestId: 'request', resolution: approved ? 'approved' : 'denied' }]);
  }
  assert.equal(calls.length, 3);
});

test('slim SSE rosters and upserts reuse cached avatars immediately and hydrate new avatar URLs', async () => {
  const bot = { id: 'bot', avatarUrl: '/avatars/bot?v=1' }, hidden = { id: 'hidden', isHiddenFromSidebar: true, avatarUrl: '/avatars/private' };
  const requests = [];
  const api = hostApi({ async rpc() { return [bot]; }, async raw(path) {
    requests.push(path); return { result: Uint8Array.of(requests.length), header: { 'Content-Type': 'image/png' } };
  } }, { scope: 'host', async saveCachedAgents() {} }, null, null);
  const cached = (await api.listAgents())[0].avatarDataUrl;
  assert.equal(cached, 'data:image/png;base64,AQ==');
  const roster = api.parseRealtimeFrame(frame('agents', { agents: [hidden, { ...bot, avatarDataUrl: null }, { id: 'new', avatarUrl: '/avatars/new' }] }));
  assert.equal(roster.kind, 'agents_snapshot');
  assert.deepEqual(roster.agents.map(agent => [agent.id, agent.avatarDataUrl]), [['bot', cached], ['new', '']]);
  const upsert = agent => api.parseRealtimeFrame(frame('agent-upserted', { activeAgentId: 'different', agent }));
  const running = upsert({ ...bot, isRunning: true, lastMessagePreview: '', lastEntry: { kind: 'text', text: 'typing' } });
  assert.deepEqual([running.kind, running.agentId, running.isRunning, running.hasRunningFlag, running.upsertedAgent.avatarDataUrl, running.upsertedAgent.lastMessagePreview],
    ['agent_upserted', 'bot', true, true, cached, 'typing']);
  const slim = upsert({ ...bot, lastMessagePreview: 'final', lastEntry: { text: 'old' } });
  assert.deepEqual([slim.isRunning, slim.hasRunningFlag, slim.upsertedAgent.lastMessagePreview], [false, false, 'final']);
  const inline = upsert({ ...bot, isRunning: false, avatarDataUrl: 'inline' });
  assert.deepEqual([inline.isRunning, inline.hasRunningFlag, inline.upsertedAgent.avatarDataUrl], [false, true, 'inline']);
  assert.equal(upsert(hidden).kind, 'other');
  const fresh = upsert({ ...bot, avatarUrl: '/avatars/bot?v=2' });
  assert.equal(fresh.upsertedAgent.avatarDataUrl, '');
  await new Promise(setImmediate);
  assert.equal(upsert({ id: 'new', avatarUrl: '/avatars/new' }).upsertedAgent.avatarDataUrl, 'data:image/png;base64,Ag==');
  assert.equal(upsert({ ...bot, avatarUrl: '/avatars/bot?v=2' }).upsertedAgent.avatarDataUrl, 'data:image/png;base64,Aw==');
  assert.deepEqual(requests, [bot.avatarUrl, '/avatars/new', '/avatars/bot?v=2']);
});

test('activity distinguishes missing, null, idle and running live states; failed turns stop running', () => {
  const api = hostApi({}, {}, null, null);
  for (const [live, phase, running, hasFlag] of [[undefined, '', false, false], [null, 'idle', false, true],
    [{ phase: 'idle', state: 'thinking' }, 'idle', false, true], [{ state: 'thinking', status: 'busy' }, 'thinking', true, true],
    [{ status: 'working' }, 'working', true, true], [{}, '', true, true]]) {
    const delta = api.parseRealtimeFrame(frame('agent-activity', { activeAgentId: 'active', live }));
    assert.deepEqual([delta.kind, delta.agentId, delta.activityPhase, delta.isRunning, delta.hasRunningFlag], ['agent_activity', 'active', phase, running, hasFlag]);
  }
  const failed = api.parseRealtimeFrame(frame('server-turn-failed', { agentId: 'failed-agent' }));
  assert.deepEqual([failed.kind, failed.agentId, failed.activityPhase, failed.isRunning, failed.hasRunningFlag], ['agent_activity', 'failed-agent', 'failed', false, true]);
});

test('malformed JSON and unrecognized payloads return a neutral delta and leave the next frame usable', () => {
  const api = hostApi({}, {}, null, null);
  const neutral = { kind: 'other', agentId: 'frame-agent', entry: null, entries: [], removedEntryId: '', agents: [],
    upsertedAgent: null, activityPhase: '', isRunning: false, hasRunningFlag: false };
  for (const malformed of [{ ...frame('agent-activity', {}), rawJson: '{' }, frame('transcript', { type: 'snapshot', entries: {} }),
    frame('transcript', { type: 'appended', entry: [] }), frame('transcript', { type: 'updated', entry: null }),
    frame('agents', { agents: {} }), frame('agent-upserted', {}), frame('agent-upserted', { agent: 'bot' }), frame('other', {})]) {
    assert.deepEqual(api.parseRealtimeFrame(malformed), neutral);
  }
  assert.equal(api.parseRealtimeFrame(frame('transcript', { type: 'cleared' })).kind, 'transcript_cleared');
});

test('only settled first transcript windows replace the offline cache', async () => {
  const writes = [];
  let entries = [{ id: 'old', text: 'settled' }];
  const api = hostApi({ async endpoint() { return { origin: 'https://host' }; }, async rpc() { return { entries }; } },
    { scope: 'host', async saveCachedTranscript(agentId, page) { writes.push([agentId, page.entries.map(entry => entry.text)]); } }, null, null);
  await api.getTranscriptWindow('bot', 50, 0);
  entries = [...entries, { id: 'new', text: 'partial', message: { streaming: true } }];
  assert.equal((await api.getTranscriptWindow('bot', 50, 0)).entries[1].streaming, true);
  assert.deepEqual(writes, [['bot', ['settled']]]);
  entries[1] = { id: 'new', text: 'complete' };
  await api.getTranscriptWindow('bot', 50, 0);
  await api.getTranscriptWindow('bot', 50, 15);
  assert.deepEqual(writes, [['bot', ['settled']], ['bot', ['settled', 'complete']]]);
});

test('handoff resume does not send another prompt when the target already resumed', async () => {
  for (const key of ['isRunning', 'isRunningTurn', 'isComposingMessage', 'isRetrying']) {
    const calls = [];
    const api = attachmentApi({ async rpc(method) { calls.push(method); return { agents: [{ id: 'bot', [key]: true }] }; } });
    assert.equal(await api.ensureBotResumedAfterHandoff(' '), false);
    assert.equal(await api.ensureBotResumedAfterHandoff('bot', 'r1'), true);
    assert.deepEqual(calls, ['listAgents']);
  }
});

test('handoff resume sends an idempotent wake receipt hidden from previews and transcripts', async () => {
  const calls = [];
  const api = attachmentApi({ async rpc(method, body) {
    calls.push([method, body]);
    return method === 'listAgents' ? [{ id: 'other', isRunning: true }, { id: 'bot', isRunning: false }] : { accepted: true };
  } });
  const prompt = '<system_reminder>[The user completed the action on the box desktop and handed control back to you (requestId: r1). Start by calling Screenshot to inspect what changed on the screen, then continue the task and send your next update or result with SendToUser.]</system_reminder>';
  for (let attempt = 0; attempt < 2; attempt++) {
    assert.equal(await api.ensureBotResumedAfterHandoff('bot', ' r1 '), true);
    assert.deepEqual(calls.splice(0), [['listAgents', undefined], ['sendPrompt', { agentId: 'bot', prompt,
      clientNonce: 'handoff-resume-r1', directAddressedAcceptance: true, attachmentPaths: [], attachmentNames: [] }]]);
  }
  assert.equal(agentSummary({ lastMessagePreview: '\n' + prompt }).lastMessagePreview, '');
  assert.equal(agentSummary({ lastEntry: { text: prompt } }).lastMessagePreview, '');
  assert.equal(agentSummary({ lastEntry: { text: 'Visible update' } }).lastMessagePreview, 'Visible update');
  assert.equal(normalizeEntry({ kind: 'message', role: 'user', text: prompt }, 'bot', ''), null);
});

test('handoff resume still tries after a roster error and reports rejected wakes', async () => {
  const api = attachmentApi({ async rpc(method, body) {
    if (method === 'listAgents') throw new Error('unavailable');
    assert.equal(method, 'sendPrompt'); assert.equal(body.clientNonce, 'handoff-resume-nonce');
    assert.doesNotMatch(body.prompt, /requestId:/); return { accepted: false };
  } });
  assert.equal(await api.ensureBotResumedAfterHandoff('bot'), false);
});

test('forever-box frames report and clear handoff state without creating a viewer', () => {
  const api = attachmentApi({}); const vncUrl = 'https://host/vnc/desktop/abc';
  const live = api.parseRealtimeFrame(frame('forever-box', { agentId: 'bot', id: 'other', vncUrl,
    handoff: { requestId: 'r1', instruction: 'Sign in' } }));
  assert.equal(live.kind, 'forever_box_updated'); assert.equal(live.agentId, 'bot');
  assert.deepEqual(live.boxStatus, { available: true, running: true, state: 'running', error: '', slot: 'desktop', mode: 'box', boxId: '', boxName: '', boxKind: '',
    isCooling: false, retryAfterSeconds: 0, retryAt: '',
    vncUrl, localViewerUrl: '', handoffRequestId: 'r1', handoffInstruction: 'Sign in' });
  const cleared = api.parseRealtimeFrame(frame('forever-box', { id: 'other', handoff: null }));
  assert.deepEqual([cleared.agentId, cleared.boxStatus.handoffRequestId, cleared.boxStatus.handoffInstruction], ['other', '', '']);
  assert.equal(api.parseRealtimeFrame(frame('forever-box', { handoff: null })).agentId, 'frame-agent');
});

test('background probes start in parallel, filter inactive rows and prefer the subagent on duplicate ids', async () => {
  const calls = []; const subagents = Promise.withResolvers();
  const api = new WorkspaceApi({ async rpc(method, body) {
    calls.push([method, body]);
    if (method === 'getSubagents') return subagents.promise;
    if (method === 'getAgentTranscriptTail') return [];
    return [{ taskId: 'a', status: 'running' }, { taskId: 'b', command: 'fetch', startedAtMs: 123, status: 'in_progress' },
      { id: 'c', description: 'queued job', status: 'queued' }, { id: 'd', status: 'pending' },
      ...['completed', 'done', 'failed', 'error', 'aborted', 'cancelled', 'canceled'].map(status => ({ id: status, status }))];
  } });
  assert.deepEqual(await api.probeAgentBackgroundTasks('  '), []);
  const result = api.probeAgentBackgroundTasks('bot');
  assert.deepEqual(calls, [['getSubagents', { id: 'bot' }], ['getAsyncTasks', { id: 'bot' }],
    ['getAgentTranscriptTail', { id: 'bot', agentId: 'bot', limit: 40 }]]);
  subagents.resolve({ subagents: [{ subagentId: 'a', id: 'ignored', subagentType: 'browserUse', title: 'browse', startedAt: '1970-01-01T00:00:01Z' }] });
  assert.deepEqual(await result, [
    { id: 'a', kind: 'subagent', subagentType: 'browserUse', title: 'browse', startedAtMs: 1000 },
    { id: 'b', kind: 'task', subagentType: '', title: 'fetch', startedAtMs: 123 },
    { id: 'c', kind: 'task', subagentType: '', title: 'queued job', startedAtMs: 0 },
    { id: 'd', kind: 'task', subagentType: '', title: '', startedAtMs: 0 }]);
});

test('unsupported background RPCs never hide results from the other probe', async () => {
  for (const supported of ['getSubagents', 'getAsyncTasks', 'neither']) {
    const api = new WorkspaceApi({ async rpc(method) {
      if (method !== supported) throw new HostError(404, 'unsupported');
      return method === 'getSubagents' ? [{ id: 'a' }] : { tasks: [{ id: 'b' }] };
    } });
    assert.deepEqual((await api.probeAgentBackgroundTasks('bot')).map(task => task.id),
      supported === 'getSubagents' ? ['a'] : supported === 'getAsyncTasks' ? ['b'] : []);
  }
});

test('agent summaries and clones preserve background work separately from a foreground turn', () => {
  for (const raw of [{ hasRunningBackgroundWork: true }, { runningSubagentCount: 1 }, { backgroundTaskCount: 2 }]) {
    const agent = agentSummary(raw); assert.equal(agent.running, false); assert.equal(agent.backgroundRunning, true);
    agent.backgroundTaskLabel = 'fetch'; agent.backgroundSubagentType = 'computerUse';
    const copy = cloneAgent(agent); assert.deepEqual([copy.backgroundRunning, copy.backgroundTaskLabel, copy.backgroundSubagentType], [true, 'fetch', 'computerUse']);
  }
  assert.equal(agentSummary({ backgroundTaskCount: 0 }).backgroundRunning, undefined);
});

const dispatchText = 'I have dispatched the computerUse subagent to fetch and read the Pixiv novel (25083224). Waiting for its completion.';
const backgroundNow = 4_000_000;
function backgroundEntry(text, overrides = {}) {
  return { ...normalizeEntry({ kind: 'message', role: 'assistant', id: 'dispatch', text: 'Visible message', timestampMs: backgroundNow }, 'bot', ''), text, ...overrides };
}

test('only the newest substantive assistant state can imply pending background work', () => {
  const dispatch = backgroundEntry(dispatchText); const question = backgroundEntry('什么情况？', { role: 'user' });
  const derive = (...entries) => derivePendingBackgroundTask(entries, backgroundNow);
  const task = derive(dispatch); assert.deepEqual(task, { id: 'transcript:dispatch', kind: 'subagent', subagentType: 'computerUse',
    title: dispatchText.slice(0, 72), startedAtMs: backgroundNow });
  assert.deepEqual(derive(dispatch, question), task);
  for (const settled of [backgroundEntry('Here is the novel.'), backgroundEntry('', { attachments: [{}], isInternalActivity: false }),
    backgroundEntry('', { canvases: [{}], isInternalActivity: false })]) assert.equal(derive(dispatch, question, settled), null);
  const oldDispatch = backgroundEntry(dispatchText, { timestampMs: backgroundNow - 45 * 60_000 - 1 });
  assert.equal(derive(oldDispatch), null);
  assert.ok(derive(backgroundEntry(dispatchText, { timestampMs: backgroundNow - 45 * 60_000 })));
  assert.ok(derivePendingBackgroundTask([oldDispatch], 0));
  for (const [text, type] of [['已派发 browserUse 子代理抓取页面。', 'browserUse'], ['watchVideo 子代理仍在处理视频。', 'watchVideo'],
    ['The videoReview subagent is currently working.', 'videoReview'], ['I launched the generalPurpose subagent.', 'generalPurpose']]) {
    assert.equal(derive(backgroundEntry(text)).subagentType, type);
  }
  for (const text of ['Started a background shell.', 'Waiting for it to finish.', "I'll update you once the download finishes.",
    '已启动后台命令。', '等待抓取完成', '拉取完成后告诉你']) assert.equal(derive(backgroundEntry(text)).kind, 'task', text);
  assert.deepEqual(derive(backgroundEntry('Working', { cardKind: 'cursor-agent', cardTitle: 'Cloud run' })),
    { id: 'card:dispatch', kind: 'cloud', subagentType: 'cursor-agent', title: 'Cloud run', startedAtMs: backgroundNow });
  const tool = backgroundEntry('internal', { role: 'tool', toolCalls: [{ name: 'Task', inputJson: '{"subagent_type":"browserUse","description":"Read page"}' }] });
  const enriched = derive(backgroundEntry('Waiting for its completion.'), tool);
  assert.deepEqual([enriched.kind, enriched.subagentType, enriched.title], ['subagent', 'browserUse', 'Read page']);
  assert.equal(derive(tool), null);
});

test('user attention, failures, and scheduled work take precedence over background wait text', () => {
  for (const override of [{ toolCalls: [{ status: 'awaiting_approval' }] }, { boxRequestId: 'r1' }, { cardKind: 'box-handoff' },
    { cardKind: 'user-form' }, { cardKind: 'secret-request' }, { cardKind: 'credential-request' }, { cardKind: 'widget', widgetOptions: ['go'] },
    { status: 'failed' }, { status: 'error' }, { automations: [{}] }, { cardKind: 'automation-event' }, { cardKind: 'automation-suggestion' },
    { text: '我给你建了个每日定时任务：每天上午 9 点拉取完成后告诉你' }, { text: 'Started a background task for the cron routine.' },
    { text: 'I launched a subagent. The subagent has finished.' }]) {
    assert.equal(derivePendingBackgroundTask([backgroundEntry(dispatchText), backgroundEntry(dispatchText, override)], backgroundNow), null, JSON.stringify(override));
  }
});

test('session activation opens only nonblank agent ids and tolerates unsupported Hosts', async () => {
  const calls = []; const api = attachmentApi({ async rpc(method, body) {
    calls.push([method, body]); if (body.id === 'unsupported') throw new Error('404');
  } });
  for (const id of [' ', 'bot', 'unsupported']) await api.activateAgentSession(id);
  assert.deepEqual(calls, [['openAgent', { id: 'bot' }], ['openAgent', { id: 'unsupported' }]]);
});

test('transcript gateway frames use their own agent identity before active session or frame defaults', () => {
  const api = attachmentApi({});
  for (const payload of [{ entry: { agentId: 'bot', id: 'e', text: 'reply' }, type: 'appended', activeAgentId: 'other' },
    { update: { agentId: 'bot', id: 'e', type: 'send-message', message: { text: 'reply' } } }, { type: 'cleared', sessionId: 'bot' }]) {
    const delta = api.parseRealtimeFrame(frame('transcript', payload, 'wrong'));
    assert.equal(delta.agentId, 'bot'); if (delta.entry) assert.equal(delta.entry.agentId, 'bot');
  }
});

const issueSubmitting = '两条 Issue 正在提交，内容分别是「建议任务列表加待完成/已完成筛选」和「建议实践案例补充预计耗时和前置依赖」，都写得比较具体，不是凑字数。提交完把标题和链接发你。';
const issueSteering = '跑了快 24 分钟、九十多次操作，看起来第二条 Issue 的编辑页开着但还没提交。我让它别再逛了，直接汇报两条各自的状态并收尾。';

test('long-running Issue submission and steering remain computerUse work after a status question', () => {
  const first = backgroundEntry(issueSubmitting, { timestampMs: backgroundNow - 24 * 60_000 });
  const entries = [first, backgroundEntry('怎么样了？', { role: 'user' })];
  assert.equal(derivePendingBackgroundTask(entries, backgroundNow)?.subagentType, 'computerUse');
  entries.push(backgroundEntry(issueSteering));
  const steered = derivePendingBackgroundTask(entries, backgroundNow);
  assert.equal(steered?.subagentType, 'computerUse'); assert.equal(steered.title, issueSteering);
  for (const text of ['发完我把标题和链接贴给你', '我催它直接汇报。', '运行了半小时但尚未完成。',
    "I'm submitting the changes.", 'Both issues are still being edited. I asked it to report and wrap up.']) {
    assert.ok(derivePendingBackgroundTask([backgroundEntry(text)], backgroundNow), text);
  }
  for (const text of ['正在提交，要继续吗？', '正在提交，请选择一个仓库。', 'I asked it to finish. Proceed?']) {
    assert.equal(derivePendingBackgroundTask([backgroundEntry(text)], backgroundNow), null);
  }
});

test('usage-only background detection uses the Host clock and ends on a chat wake or expiry', async () => {
  const agentId = 'parent/一'; const hostNow = Date.parse('2025-01-02T12:00:00Z'); const stepTime = hostNow - 120_000;
  const firstAt = hostNow - 25 * 60_000;
  const sub = { agentId, id: 'step', kind: ' SUBAGENT ', at: new Date(stepTime).toISOString() };
  const chat = { agentId, kind: 'chat', atMs: firstAt };
  const items = [sub, chat, { ...sub, id: 'earlier', at: new Date(firstAt).toISOString() }, { ...chat, agentId: 'other', atMs: hostNow }];
  const calls = []; let generatedAt = hostNow; let named = false;
  const api = new WorkspaceApi({ async rpc(method) {
    if (method === 'getAgentTranscriptTail') return { entries: [{ kind: 'user-message', timestampMs: firstAt, text: '提交两条 Issue' }, tailBubble(issueSubmitting, 'R1')] };
    return method === 'getSubagents' && named ? [{ id: 'named', title: 'Submit Issues', subagentType: 'computerUse' }] : [];
  }, async json(...args) { calls.push(args); return { generatedAt: new Date(generatedAt).toISOString(), requests: { items } }; } });
  assert.deepEqual(await api.probeAgentBackgroundTasks(agentId), [{ id: 'usage-subagent:step', kind: 'subagent', subagentType: '', title: '', startedAtMs: stepTime }]);
  assert.deepEqual(calls[0], ['/local/usage/report?range=today&limit=12&agent=' + encodeURIComponent(agentId), 'GET', undefined, 8000]);
  named = true;
  assert.deepEqual((await api.probeAgentBackgroundTasks(agentId)).map(task => task.id), ['named']);
  named = false; generatedAt++;
  assert.deepEqual(await api.probeAgentBackgroundTasks(agentId), []);
  generatedAt = hostNow; chat.atMs = stepTime;
  assert.deepEqual(await api.probeAgentBackgroundTasks(agentId), []);
  chat.atMs = stepTime + 1;
  assert.deepEqual(await api.probeAgentBackgroundTasks(agentId), []);
});

const starFirst = '看到鸿蒙实践中心了，「Star 鸿蒙开发实践中心案例仓」还是「绑定并去 Star」。我这就走一遍绑定，看 GitCode 登录态是否已生效。';
const starSecond = '已经在点「绑定并去 Star」了。如果 GitCode 那边已经登录，它会直接授权再点 Star；如果还是登录页，我就停下来告诉你。';
test('visible action updates imply background work, but requests for input do not', () => {
  for (const text of [starFirst, starSecond]) {
    const result = derivePendingBackgroundTask([backgroundEntry(text)], backgroundNow);
    assert.equal(result.kind, 'subagent'); assert.equal(result.subagentType, 'computerUse');
  }
  for (const text of ['收到，我先去拉取这篇 Pixiv 小说的内容来了解设定。', '我查一下当前的拉取进度。',
    '我刚切了镜像加速继续下，下完启动节点后马上测试并告诉你结果。', "I'm checking the download. I'll let you know if it fails."]) {
    assert.equal(derivePendingBackgroundTask([backgroundEntry(text)], backgroundNow)?.kind, 'task', text);
  }
  for (const text of ['想把全文拉下来的话，你可以任选一种方式：1. 把你浏览器里已登录 Pixiv 的 Cookie 发给我...',
    '我先去拉取内容，请选择一种方式。', '我查一下当前的拉取进度？', 'I started a background job. Can you pick a file?']) {
    assert.equal(derivePendingBackgroundTask([backgroundEntry(starFirst), backgroundEntry(text)], backgroundNow), null);
  }
});

const tailDispatch = { kind: 'tool-call', requestId: 'R1', timestampMs: backgroundNow, toolCall: { id: 'call-1', name: 'CallDynamicTool',
  arguments: { toolName: 'Task', arguments: { run_in_background: true, subagent_type: 'computeruse', description: 'Bind GitCode' } },
  result: { text: 'dispatched sand-subagent-ab12' } } };
function tailBubble(text, requestId, delay = 0) {
  return { kind: 'send-message', message: { type: 'text', text }, requestId, timestampMs: backgroundNow + delay };
}
const tailTask = { id: 'sand-subagent-ab12', kind: 'subagent', subagentType: 'computerUse', title: 'Bind GitCode', startedAtMs: backgroundNow };
function tail(...entries) { return deriveBackgroundTasksFromRawTail(entries, backgroundNow); }

test('raw dispatch survives same-turn bubbles; later turns, genuine user turns and time settle it', () => {
  const same = [tailDispatch, tailBubble(starFirst, 'R1'), tailBubble(starSecond, 'R1', 9000), tailBubble('Star submitted.', 'R1', 10000)];
  assert.deepEqual(tail(...same), [tailTask]);
  assert.deepEqual(tail(...same, tailBubble(starSecond, 'R2', 11000)), [tailTask]);
  assert.deepEqual(tail(...same, tailBubble('All done.', 'R2', 11500)), []);
  assert.deepEqual(tail(tailDispatch, tailBubble('First update', '', 4000)), [tailTask]);
  assert.deepEqual(tail(tailDispatch, tailBubble('Next update', '', 4001)), []);
  const user = { kind: 'message', role: 'user', text: '什么情况？' };
  assert.deepEqual(tail(tailDispatch, user), [tailTask]);
  assert.deepEqual(tail(tailDispatch, user, tailBubble('All done.', 'R1')), []);
  assert.deepEqual(tail(tailDispatch, { ...user, text: ' <system_reminder>resume</system_reminder>' }, tailBubble('Still here.', 'R1')), [tailTask]);
  assert.deepEqual(deriveBackgroundTasksFromRawTail([tailDispatch], backgroundNow + 25 * 60_000 + 1), []);
});

test('raw tool shapes distinguish background dispatch, foreground calls, failed launches and targeted stops', () => {
  const shell = { kind: 'tool-call', id: 'shell-entry', name: 'BackgroundShellSpawn', input: { command: 'fetch' }, result: { shell_id: 'sh-1' } };
  const shellTask = { id: 'sh-1', kind: 'task', subagentType: 'shell', title: 'fetch', startedAtMs: 0 };
  assert.deepEqual(tail(tailDispatch, shell), [shellTask, tailTask]);
  for (const name of ['StopBackgroundShell', 'KillBackgroundShell']) {
    assert.deepEqual(tail(tailDispatch, shell, { toolCalls: [{ name, args: { shell_id: 'sh-1' } }] }), [tailTask]);
  }
  for (const key of ['subagent_id', 'subagentId', 'task_id']) {
    assert.deepEqual(tail(tailDispatch, shell, { kind: 'tool-call', name: 'AbortSubagent', args: { [key]: tailTask.id } }), [shellTask]);
  }
  assert.deepEqual(tail(tailDispatch, shell, { kind: 'tool-call', name: 'AbortSubagent' }), []);
  for (const flags of [{ isError: true }, { status: 'failed' }, { status: 'error' }]) assert.deepEqual(tail({ ...shell, ...flags }), []);
  const foreground = { id: 't', name: 'Task', args: { subagentType: 'customAgent', prompt: 'Read file' } };
  assert.deepEqual(tail({ toolCalls: [foreground] }), []);
  for (const signal of [{ result: 'running in background' }, { output: 'Dispatched' }, { status: 'pending' }, { status: 'running' },
    { status: 'in_progress' }, { status: 'in-progress' }, { args: { ...foreground.args, background: true } }]) {
    const result = tail({ toolCalls: [{ ...foreground, ...signal }] }); assert.equal(result[0].subagentType, 'customAgent');
  }
  for (const type of ['tool_use', 'tool-call', 'toolCall']) {
    assert.deepEqual(tail({ blocks: [{ type, name: 'dispatch_subagent', id: 'b', input: { runInBackground: true, title: 'Index' } }] }).map(task => task.id), ['b']);
  }
  assert.equal(tail({ toolCall: { name: 'CallDynamicTool', id: 's', args: JSON.stringify({ toolName: 'BackgroundShellSpawn', arguments: { command: 'build' } }) } })[0].title, 'build');
});

test('raw wake markers and attention cards settle work; only a currently streaming tail adds activity', () => {
  for (const marker of ['[A background task just completed]', 'interrupted by a Host restart', 'stopped running without delivering a result']) {
    assert.deepEqual(tail(tailDispatch, { kind: 'message', role: 'user', content: [{ type: 'text', text: `<system_reminder>${marker}</system_reminder>` }] }), []);
  }
  for (const message of [{ type: 'box-handoff', requestId: 'box' }, { type: 'local-tool-permission', status: 'pending' },
    { type: 'widget', widget: { options: ['confirm'] } }, { type: 'user-form' }, { type: 'secret-request' }, { type: 'credential-request' }]) {
    assert.deepEqual(tail(tailDispatch, { kind: 'send-message', requestId: 'R1', isStreaming: true, message }), [], message.type);
  }
  for (const flag of [{ isStreaming: true }, { state: 'running' }, { status: 'in_progress' }, { state: 'in-progress' }, { status: 'pending' }, { state: 'streaming' }]) {
    const live = { kind: 'message', role: 'assistant', id: 'live', text: 'Working', ...flag };
    assert.deepEqual(tail(live).map(task => task.id), ['live']); assert.deepEqual(tail(live, tailBubble('done', 'R2')), []);
  }
});

test('probe uses root, entries and transcript.entries tails when list RPCs are stubbed, without duplicates', async () => {
  const rows = [{ entry: { ...tailDispatch, timestampMs: Date.now() } }];
  for (const response of [rows, { entries: rows }, { transcript: { entries: rows } }]) {
    for (const listed of [false, true]) {
      const api = new WorkspaceApi({ async rpc(method) {
        if (method === 'getAgentTranscriptTail') return response;
        if (method === 'getSubagents' && listed) return [{ id: tailTask.id, title: 'live' }];
        return [];
      } });
      const tasks = await api.probeAgentBackgroundTasks('bot'); assert.equal(tasks.length, 1); assert.equal(tasks[0].id, tailTask.id);
      assert.equal(tasks[0].title, listed ? 'live' : tailTask.title);
    }
  }
});

test('VNC disables encryption only on the loopback viewer and preserves status if the bridge fails', async () => {
  const vncUrl = 'https://host/vnc/fork/abc/vnc.html?encrypt=1&keep=encrypt=1&encrypt=1#view?encrypt=1';
  let status = { nested: { vncUrl } }, unavailable = false;
  const api = new WorkspaceApi({ async rpc() { return status; }, async endpoint() { return { origin: 'https://host' }; } }, async () => {
    if (unavailable) throw new Error('No loopback listener');
    return 'http://127.0.0.1:4321';
  });
  assert.deepEqual(await api.getForeverBoxViewer('bot', false), { available: true, running: true, slot: 'fork', vncUrl,
    isCooling: false, retryAfterSeconds: 0, retryAt: '',
    handoffRequestId: '', handoffInstruction: '', mode: 'box', boxId: '', boxName: '', boxKind: '',
    localViewerUrl: 'http://127.0.0.1:4321/vnc/fork/abc/vnc.html?encrypt=0&keep=encrypt=1&encrypt=0#view?encrypt=1', state: 'running', error: '' });
  unavailable = true; status.state = 'starting';
  const broken = await api.getForeverBoxViewer('bot', false);
  assert.deepEqual([broken.vncUrl, broken.localViewerUrl, broken.state, broken.error], [vncUrl, '', 'starting', 'No loopback listener']);
  status = { error: 'offline' };
  const stopped = await api.getForeverBoxViewer('bot', false);
  assert.deepEqual([stopped.state, stopped.error], ['stopped', 'offline']);
});

test('attachment messages use clean decoded names, infer media types and avoid duplicate references', () => {
  for (const [ext, mime] of Object.entries({ png: 'image/png', JPG: 'image/jpeg', jpeg: 'image/jpeg', webp: 'image/webp', gif: 'image/gif',
    svg: 'image/svg+xml', bmp: 'image/bmp', pdf: 'application/pdf', txt: 'text/plain', md: 'text/plain', log: 'text/plain', json: 'application/json',
    csv: 'text/csv', html: 'text/html', htm: 'text/html', mp4: 'video/mp4', mp3: 'audio/mpeg', wav: 'audio/wav' })) {
    const url = `file:///docs/my%20file.${ext}?foo=2#here`;
    const entries = [{ message: { type: 'attachment', url, attachments: [{ fileUrl: url }] } }];
    const refs = transcriptPage({ entries }, 'bot', '').entries[0].attachments;
    assert.equal(refs.length, 1);
    assert.deepEqual([refs[0].url, refs[0].name, refs[0].mimeType], [url, `my file.${ext}`, mime]);
  }
  const entries = [{ attachmentPaths: ['/opaque'], attachmentNames: ['scan.png'], message: { type: 'attachment', url: 'file:///opaque' } },
    { attachments: [{ path: '/file.png', name: '', fileName: 'report.pdf', mimeType: '', contentType: 'text/plain' }] }];
  const rows = transcriptPage({ entries }, 'bot', '').entries;
  assert.equal(rows[0].attachments.length, 1);
  assert.deepEqual(rows.map(row => [row.attachments[0].name, row.attachments[0].mimeType]), [['scan.png', 'image/png'], ['report.pdf', 'text/plain']]);
});

test('read state honors hasUnread and markAgentRead never propagates an unsupported RPC or a disconnect', async () => {
  for (const [row, expected] of [[{ hasUnread: false, unreadCount: 9 }, 0], [{ unreadCount: -2 }, 0], [{ hasUnread: true }, 1], [{ unreadCount: 2 }, 2]]) {
    assert.equal(agentSummary(row).unreadCount, expected);
  }
  const calls = [];
  const api = hostApi({ async rpc(...args) {
    calls.push(args);
    if (calls.length === 2) throw new HostError(404, 'Unsupported');
    if (calls.length === 3) throw new Error('Disconnected');
  } }, {}, null, null);
  for (const id of ['  ', 'bot', 'bot', 'bot']) await api.markAgentRead(id);
  assert.deepEqual(calls, Array.from({ length: 6 }, (_, index) => [index % 2 ? 'markAgentRead' : 'markAgentViewed', { id: 'bot', agentId: 'bot' }]));
});

test('file URLs and POSIX attachments use /connect/attachment, with bounded Host- and agent-scoped caching', async () => {
  const calls = [], local = { scope: 'first' };
  const api = hostApi({ async json(...args) { calls.push(args); return { dataUrl: 'data:image/png;base64,AQ==' }; } }, local, null, null);
  const path = '/home/my.png';
  const resolve = (source = path, agent = 'bot') => api.resolveAttachmentDataUrl(source, agent);
  assert.equal(await resolve(' \t'), '');
  assert.equal(await resolve(' DATA:text/plain;base64,AQ== '), 'DATA:text/plain;base64,AQ==');
  assert.equal(await resolve(' ' + path), await resolve());
  assert.deepEqual(calls, [['/connect/attachment', 'POST', { url: 'file:///home/my.png' }, 45000]]);
  await resolve('file://' + path); await resolve(path, 'second-bot'); local.scope = 'second'; await resolve();
  assert.equal(calls.length, 4);
  api.resetHostState(); await resolve();
  for (let index = 1; index < 96; index++) await resolve('/tmp/file-' + index);
  const full = calls.length;
  await resolve(); assert.equal(calls.length, full);
  await resolve('/tmp/one-more'); await resolve(); assert.equal(calls.length, full + 2);
});

test('attachment binary fallback encodes exact bytes and restricts authenticated fetches to the current Host', async () => {
  const calls = [];
  const api = hostApi({ async json() { throw new HostError(404, 'No attachment endpoint'); }, async raw(...args) {
    calls.push(args); return { header: { 'Content-Type': 'application/octet-stream' }, result: Uint8Array.of(99, 1, 2).subarray(1) };
  } }, { scope: 'host' }, null, null, () => 'https://host');
  assert.equal(await api.resolveAttachmentDataUrl('file:///docs/a%20b.pdf?v=2', 'a/b'), 'data:application/pdf;base64,AQI=');
  assert.deepEqual(calls[0], ['/local/files/content?agentId=a%2Fb&name=a%20b.pdf', 'GET', undefined, 45000, '', true]);
  assert.equal(await api.resolveAttachmentDataUrl('file:///no-agent.pdf', ''), '');
  for (const prefix of ['local', 'api', 'canvas', 'connect', 'vnc', 'avatars']) {
    assert.equal(await api.resolveAttachmentDataUrl(`/${prefix}/img.jpg`, 'bot'), 'data:image/jpeg;base64,AQI=');
    assert.equal(calls.at(-1)[0], `/${prefix}/img.jpg`);
  }
  assert.equal(await api.resolveAttachmentDataUrl('https://host/other/download.json?q=1', 'bot'), 'data:application/json;base64,AQI=');
  assert.equal(calls.at(-1)[0], '/other/download.json?q=1');
  for (const foreign of ['https://host.example/avatars/a', 'https://host@other/path', '//other/local/a', 'https://host//other/path']) {
    assert.equal(await api.resolveAttachmentDataUrl(foreign, 'bot'), '');
  }
  assert.equal(calls.length, 8);
});

test('transcript image hydration runs in parallel, isolates errors, and saves the hydrated page', async () => {
  const pending = [], saved = [];
  const api = hostApi({ async endpoint() { return { origin: 'https://host' }; }, async rpc() {
    return { entries: [{ attachments: ['/a.png', '/b.jpg', '/c.pdf', { url: 'data:image/png;base64,Aw==', mimeType: 'image/png' }] }] };
  }, json(path, method, body) {
    const gate = Promise.withResolvers(); pending.push({ gate, url: body.url }); return gate.promise;
  }, async raw() { throw new Error('Not in library'); } }, { scope: 'host', async saveCachedTranscript(id, page) { saved.push(page); } }, null, null);
  const loading = api.getTranscriptWindow('bot', 30, 0);
  await new Promise(setImmediate);
  assert.deepEqual(pending.map(call => call.url), ['file:///a.png', 'file:///b.jpg']); assert.deepEqual(saved, []);
  pending[0].gate.resolve({ dataUrl: 'data:image/png;base64,AQ==' }); pending[1].gate.reject(new Error('not found'));
  const result = await loading;
  assert.deepEqual(result.entries[0].attachments.map(ref => ref.url), ['data:image/png;base64,AQ==', '', '', 'data:image/png;base64,Aw==']);
  assert.deepEqual(saved, [result]);
});

test('a Host reset discards outstanding attachment responses, even when the new scope has the same name', async () => {
  const pending = Promise.withResolvers(); let calls = 0;
  const api = hostApi({ async json() { return ++calls === 1 ? pending.promise : { dataUrl: 'data:image/png;base64,Ag==' }; } }, { scope: 'host' }, null, null);
  const stale = api.resolveAttachmentDataUrl('/photo.png', 'bot');
  api.resetHostState(); pending.resolve({ dataUrl: 'data:image/png;base64,AQ==' });
  assert.equal(await stale, '');
  assert.equal(await api.resolveAttachmentDataUrl('/photo.png', 'bot'), 'data:image/png;base64,Ag==');
});

test('downloads write decoded inline, hydrated and library attachments to a temporary file', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-attachment-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const calls = [];
  const api = hostApi({ async json() { return { dataUrl: 'data:image/png;base64,AQI=' }; }, async raw(...args) {
    calls.push(args); return { result: Uint8Array.of(3, 4).buffer };
  } }, { scope: 'host' }, null, null);
  api.configurePaths(directory, api.mediaCacheDir); api.workspace.configurePaths(directory, directory);
  for (const [attachment, expectedName, expectedBytes] of [
    [{ url: 'data:text/plain;base64,/wA=', name: '../note.txt' }, 'note.txt', [255, 0]],
    [{ url: 'file:///tmp/image.png?version=1' }, 'image.png', [1, 2]],
    [{ path: 'library-file.pdf', name: 'clean.pdf' }, 'clean.pdf', [3, 4]]
  ]) {
    const dest = await api.downloadMessageAttachmentToTemp('bot', attachment);
    assert.equal(dest, join(directory, 'rok-nonce-' + expectedName));
    assert.deepEqual([...readFileSync(dest)], expectedBytes);
  }
  assert.deepEqual(calls, [['/local/files/content?agentId=bot&name=library-file.pdf', 'GET', undefined, 120000, '', true]]);
});

test('HTTP socket and upstream failures trigger tunnel recovery and reconnect both streams without a retry storm', async (t) => {
  const api = getRokCore(), states = [], reconnects = [], options = [];
  t.after(() => api.stopRealtimeStreams());
  t.mock.method(api.session, 'endpoint', async () => ({ origin: 'https://host' }));
  const tunnel = t.mock.method(api.session.tunnel, 'noteTransportFailure', () => {});
  t.mock.method(SseStreamClient.prototype, 'reconnect', function (stale) { reconnects.push([this.path, stale]); });
  let response;
  mockTransport(t, () => ({ destroy() {}, async request(url, config) {
    options.push(config); if (response instanceof Error) throw response;
    return { responseCode: response, result: '{}' };
  } }));
  api.startRealtimeStreams({ onStateChanged(state) { states.push(state); }, onEventFrame() {} });
  for (const code of [401, 404, 500]) {
    response = code; await assert.rejects(api.http.json('/test'), { code });
  }
  assert.deepEqual(states, ['connecting']); assert.equal(tunnel.mock.callCount(), 0);
  for (const failure of [new Error('connection reset'), 502, 503, 504]) {
    response = failure; await assert.rejects(api.http.raw('/test', 'GET'), failure instanceof Error ? failure : { code: failure });
    assert.equal(api.getTransportState(), 'reconnecting');
  }
  assert.deepEqual(states, ['connecting', 'reconnecting']); assert.equal(tunnel.mock.callCount(), 4);
  assert.deepEqual(reconnects, [['/events', 0], ['/notifications/events', 0], ['/events', 3000], ['/notifications/events', 3000]]);
  api.gateway.events.sink.online(true);
  assert.equal(api.getTransportState(), 'online');
  response = 200; await api.http.raw('/test', 'GET', undefined, 350);
  assert.deepEqual([options[0].connectTimeout, options.at(-1).connectTimeout], [10000, 350]);
  api.stopRealtimeStreams(); api.gateway.noteTransportFailure(); assert.equal(api.getTransportState(), 'disconnected');
});

test('network loss marks the gateway down, and availability immediately rechecks the tunnel and streams', (t) => {
  const api = getRokCore(), events = {}, actions = [];
  t.after(() => { api.networkMonitor = undefined; });
  const register = t.mock.fn(callback => callback());
  t.mock.method(connection, 'createNetConnection', () => ({ on(type, handler) { events[type] = handler; }, register }));
  t.mock.method(api.gateway, 'noteTransportFailure', () => actions.push('lost'));
  t.mock.method(api.session.tunnel, 'noteTransportFailure', () => actions.push('probe'));
  t.mock.method(api.gateway, 'reconnect', stale => actions.push(stale));
  api.watchNetwork(); api.watchNetwork();
  assert.equal(register.mock.callCount(), 1);
  events.netLost(); events.netUnavailable(); events.netAvailable();
  assert.deepEqual(actions, ['lost', 'lost', 'probe', 0]);
});

test('SSE reconnects after 12s without headers, backs off to 5s, and uses a 25s activity watchdog', async (t) => {
  const settings = { appInForeground: false };
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 100000 });
  const opened = [], online = [];
  mockTransport(t, () => {
    const handlers = {}, closed = Promise.withResolvers();
    return { on(type, handler) { handlers[type] = handler; }, destroy() { closed.resolve(200); },
      requestInStream(url, options) { opened.push({ handlers, foreground: options.header['X-RokBot-Foreground'] }); return closed.promise; } };
  });
  const stream = new SseStreamClient('/events', async () => ({ origin: 'https://host' }), { online(up) { online.push(up); } }, () => settings.appInForeground);
  t.after(() => stream.stop());
  stream.reconnect(); await new Promise(setImmediate);
  assert.equal(opened[0].foreground, '0'); settings.appInForeground = true;
  for (const delay of [500, 1000, 2000, 4000, 5000, 5000]) {
    const count = opened.length;
    opened.at(-1).handlers.headersReceive({ 'Content-Type': 'text/html' });
    t.mock.timers.tick(11999); assert.equal(online.length, count - 1);
    t.mock.timers.tick(1); assert.equal(online.length, count); assert.equal(online.at(-1), false);
    t.mock.timers.tick(delay - 1); await new Promise(setImmediate); assert.equal(opened.length, count);
    t.mock.timers.tick(1); await new Promise(setImmediate); assert.equal(opened.length, count + 1);
  }
  assert.equal(opened.at(-1).foreground, '1');
  const live = opened.at(-1).handlers;
  live.headersReceive({ 'content-type': 'text/event-stream' });
  t.mock.timers.tick(20000); assert.equal(online.at(-1), true);
  live.dataReceive(new TextEncoder().encode(': heartbeat\n\n').buffer);
  t.mock.timers.tick(24999); assert.equal(online.at(-1), true);
  t.mock.timers.tick(1); assert.equal(online.at(-1), false);
});

test('foreground notifications skip the viewed chat, publish other chats in the social slot and retain the event ID', async (t) => {
  const api = getRokCore(), received = [], published = [];
  const context = api.context, foreground = api.http.inForeground;
  api.http.setForeground(true); api.setViewingChat('open-chat');
  t.after(() => { api.context = context; api.http.setForeground(foreground); api.setViewingChat(''); api.stopRealtimeStreams(); });
  t.mock.method(api.secure, 'read', async () => '');
  t.mock.method(notificationManager, 'publish', async request => published.push(request));
  t.mock.method(SseStreamClient.prototype, 'reconnect', () => {});
  await api.publishLocalNotification('No context', '', '', 'before-init'); assert.deepEqual(published, []);
  api.context = { applicationInfo: { name: 'dev.rokbot.local' } };
  api.startRealtimeStreams({ onStateChanged() {}, onNotificationFrame(...args) { received.push(args); } });
  const notify = (agentId, id) => api.gateway.notifications.sink.frame({ event: 'notification', data: JSON.stringify({ title: 'News', body: 'Message', agentId, id }) });
  notify('open-chat', 'current'); notify('', 'general'); notify('other', 'other-chat');
  api.http.setForeground(false); notify('open-chat', 'background');
  await new Promise(setImmediate);
  assert.equal(received.length, 4);
  assert.deepEqual(published.map(req => [req.appMessageId, req.notificationSlotType]), [['other-chat', 2], ['background', 2]]);
  await api.publishLocalNotification('Manual', '', 'other', 'other-chat'); assert.equal(published.length, 2);
  await api.publishLocalNotification('Manual', '', 'other', ''); assert.equal(published.at(-1).appMessageId, undefined);
});

test('1.27 attachment MIME mappings include images, Office, archives, media and source files', () => {
  const groups = {
    'image/jpeg': 'jfif', 'image/heic': 'heic', 'image/heif': 'heif', 'image/avif': 'avif', 'image/x-icon': 'ico', 'image/tiff': 'tif tiff',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx', 'application/msword': 'doc',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx', 'application/vnd.ms-excel': 'xls',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'pptx', 'application/vnd.ms-powerpoint': 'ppt',
    'application/rtf': 'rtf', 'text/tab-separated-values': 'tsv', 'application/xml': 'xml', 'application/zip': 'zip', 'application/gzip': 'gz tgz',
    'video/quicktime': 'mov', 'video/webm': 'webm', 'video/mp4': 'm4v', 'audio/mp4': 'm4a', 'audio/aac': 'aac', 'audio/flac': 'flac',
    'audio/ogg': 'ogg oga opus', 'text/plain': 'md markdown mdx yaml yml toml ini py js mjs ts tsx jsx sh sql css'
  };
  for (const [mime, extensions] of Object.entries(groups)) {
    for (const extension of extensions.split(' ')) assert.equal(attachmentMime('/a.' + extension.toUpperCase() + '?v=1'), mime);
  }
});

test('send-message image collections, source blocks and canvas attachments normalize through the same media path', () => {
  const canvas = '/canvas/app/00000000-1111-2222-3333-444444444444';
  const entry = normalizeEntry({ kind: 'send-message', author: { name: 'Rae' }, images: ['/workspace/a.heic', canvas],
    message: { type: 'attachment', url: 'https://host' + canvas, images: [{ src: '/opaque', alt: 'Sky', source_path: '/original/sky.png' },
      { path: '/workspace/a.heic' }, { file_path: '/home/b.tiff' }], content: [
      { type: 'image', mimeType: 'image/webp', data: 'AQ==' }, { type: 'image', source: { type: 'base64', media_type: 'image/gif', data: 'Ag==' } },
      { type: 'image', source: { type: 'url', url: '/c.jpg' } }, { type: 'image_url', image_url: { url: '/d.avif' } }
    ] } }, 'bot', 'https://host');
  assert.equal(entry.senderName, 'Rae');
  assert.deepEqual(entry.canvases.map(ref => ref.url), ['https://host' + canvas]);
  assert.deepEqual(entry.attachments.map(ref => [ref.url || ref.path, ref.mimeType]), [
    ['data:image/webp;base64,AQ==', 'image/webp'], ['data:image/gif;base64,Ag==', 'image/gif'], ['/c.jpg', 'image/jpeg'], ['/d.avif', 'image/avif'],
    ['/workspace/a.heic', 'image/heic'], ['/opaque', 'image/png'], ['/home/b.tiff', 'image/tiff']
  ]);
  assert.deepEqual([entry.attachments[5].name, entry.attachments[5].sourcePath], ['Sky', '/original/sky.png']);
  const file = normalizeEntry({ message: { type: 'attachment', url: '/local/blob', sourcePath: '/tmp/report.pdf' } }, 'bot', '');
  assert.equal(file.attachments[0].sourcePath, '/tmp/report.pdf');
});

test('MCP app, singleton, entry and message tool calls expose and deduplicate result images', () => {
  const call = (field, data) => ({ [field]: { content: [{ type: 'text', text: 'not an image' }, { type: 'image', mimeType: 'image/png', data }] } });
  const normalized = normalizeEntry({ kind: 'tool-call', toolCall: call('output', 'AQ=='), toolCalls: [call('result', 'Ag==')],
    message: { toolCalls: [call('result', 'AQ=='), call('output', 'Aw==')] } }, 'bot', '');
  assert.equal(normalized.toolCalls.length, 4);
  assert.deepEqual(normalized.attachments.map(ref => ref.url), ['AQ==', 'Ag==', 'Aw=='].map(data => 'data:image/png;base64,' + data));
  const app = normalizeEntry({ kind: 'mcp-app', ...call('result', 'BA==') }, 'bot', '');
  assert.equal(app.attachments[0].url, 'data:image/png;base64,BA==');
});

test('markdown media removes local tokens, retains remote markdown, and extracts only settled assistant file paths', () => {
  const canvas = '/canvas/app/00000000-1111-2222-3333-444444444444';
  const entry = normalizeEntry({ text: `Before\n\n![Map](file:///tmp/map.jpg "map")\n\n![Graphic](${canvas})\n![tiny](data:image/png;base64,AQ==)\n\nAfter\n![Remote](https://outside/image.webp)` }, 'bot', '');
  assert.equal(entry.text, 'Before\n\nAfter\n![Remote](https://outside/image.webp)');
  assert.deepEqual(entry.attachments.map(ref => [ref.name, ref.mimeType]), [['Map', 'image/jpeg'], ['tiny', 'image/png'], ['Remote', 'image/webp']]);
  assert.equal(entry.canvases.length, 1);
  const text = 'Use `/tmp/result.PDF`, /workspace/table.xlsx! /tmp/result.PDF. Output:file:///archive/demo.mov; /home/a/file.py /root/b/t.txt /data/runtime/host-data/agents/a/hi.md ' +
    '/tmp/sand-data/no.txt /workspace/agent-data/no.txt /root/.grokbot/no.pdf /home/user/.cursor/sand/file.md /tmp/no.unlisted https://other/tmp/private.pdf';
  assert.deepEqual(normalizeEntry({ text }, 'bot', '').attachments.map(ref => ref.path),
    ['/tmp/result.PDF', '/workspace/table.xlsx', 'file:///archive/demo.mov', '/home/a/file.py', '/root/b/t.txt', '/data/runtime/host-data/agents/a/hi.md']);
  for (const fields of [{ streaming: true }, { role: 'user' }, { role: 'system' }]) assert.deepEqual(normalizeEntry({ text, ...fields }, 'bot', '').attachments, []);
});

test('widgets, drafts and connector/form cards retain UI labels, metadata and supplied text', () => {
  const card = message => normalizeEntry({ kind: 'send-message', message }, 'bot', '');
  const widget = card({ type: 'widget', widget: { question: 'Choose', multiSelect: true, options: ['One', { label: 'Two' }, { title: 'Three' },
    { value: 'Four' }, {}], images: [{ dataUrl: 'data:image/jpeg;base64,AQ==' }] } });
  assert.deepEqual([widget.cardKind, widget.text, widget.widgetPrompt, widget.widgetMultiSelect, widget.widgetOptions, widget.attachments[0].mimeType],
    ['widget', 'Choose', 'Choose', true, ['One', 'Two', 'Three', 'Four'], 'image/jpeg']);
  for (const [type, fields, title, meta] of [['email-draft', { subject: 'Hello', to: 'Ada' }, 'Hello', 'Ada'],
    ['slack-draft', { channel: '#dev', workspace: 'Rok' }, '#dev', 'Rok'], ['imessage-draft', { target: 'phone', recipient: 'Bob' }, 'phone', 'Bob'],
    ['meeting-chat-draft', {}, '', '']]) {
    const entry = card({ type, body: 'Draft body', ...fields }); assert.deepEqual([entry.cardKind, entry.cardTitle, entry.cardMeta, entry.text], [type, title, meta, 'Draft body']);
  }
  for (const type of ['cursor-agent', 'user-form', 'secret-request', 'credential-request', 'permission-request', 'connector', 'connectors', 'connector-grant', 'bot-template-share']) {
    const entry = card({ type, pluginName: 'Calendar', description: 'Connect?' }); assert.deepEqual([entry.cardKind, entry.cardTitle, entry.text], [type, 'Calendar', 'Connect?']);
  }
  assert.equal(card({ type: 'widget', widget: { prompt: 'fallback' }, text: 'original' }).text, 'original');
});

function hostApi(client, local, secure, viewer, origin) {
  return new RokHostApi(client, local, secure, new WorkspaceApi(client, viewer), origin);
}
function attachmentApi(client) { return hostApi(client, { scope: 'host' }, null, null, () => 'https://host'); }
const chunkBytes = 4 * 1024 * 1024;

test('authenticated binary loads strip the permitted origin, keep queries and never dispatch a foreign URL', async t => {
  const api = new RokCore(), origin = 'http://127.0.0.1:8010', sent = [];
  const bytes = Uint8Array.of(0, 128, 255).buffer; let body = bytes;
  const endpoint = t.mock.method(api.session, 'endpoint', async () => ({ origin, token: 'host-credential', insecure: false }));
  t.mock.method(api.secure, 'loadConnection', async () => ({ displayServer: 'https://Media.Example:443/' }));
  mockRcpSessions(t, () => ({ close() {}, async fetch(req) { sent.push(req); return { statusCode: 200, body }; } }));
  const raw = t.mock.method(api.http, 'raw', function (...args) {
    assert.ok(endpoint.mock.callCount() > 0, 'prepare transport before raw()');
    return HostHttp.prototype.raw.apply(this, args);
  });
  for (const [input, path] of [['/avatars/me', '/avatars/me'], [origin + '/local/asset', '/local/asset'],
    ['HTTPS://MEDIA.EXAMPLE/connect/attachment?path=a%2Fb&v=1#preview', '/connect/attachment?path=a%2Fb&v=1']]) {
    assert.equal(await api.fetchAuthenticatedBinary(input), bytes);
    assert.deepEqual(raw.mock.calls.at(-1).arguments, [path, 'GET', undefined, 30000, '', true]);
    assert.equal(sent.at(-1).url, origin + path); assert.equal(sent.at(-1).headers.Authorization, 'Bearer host-credential');
    assert.equal(sent.at(-1).configuration.transfer.autoRedirect, false);
  }
  for (const input of ['https://other.example/asset', 'https://media.example.other.example/a', 'https://media.example:444/a',
    'http://media.example/a', '//other.example/a', '/\\other.example/a', 'https://media.example//other.example/a',
    'https://media.example@other.example/a', 'file:///asset', 'avatars/me']) await assert.rejects(api.fetchAuthenticatedBinary(input));
  assert.equal(sent.length, 3); assert.equal(raw.mock.callCount(), 3);
  for (const invalid of [new ArrayBuffer(0), 'not binary', new Uint8Array([1])]) {
    body = invalid; await assert.rejects(api.fetchAuthenticatedBinary('/local/empty'), /binary response/);
  }
});

test('ImageKit sniffs only the attachment view, releases on every probe and falls back to magic bytes', async t => {
  const bytes = Uint8Array.of(0, 0x25, 0x50, 0x44, 0x46, 0).subarray(1, 5);
  const api = attachmentApi({ async raw() { return { header: {}, result: bytes }; } });
  let detected; const release = t.mock.fn(async () => {}), buffers = [];
  image.createImageSource = buffer => {
    buffers.push([...new Uint8Array(buffer)]);
    return { getImageInfoSync() { if (detected instanceof Error) throw detected; return { mimeType: detected }; }, release };
  };
  t.after(() => { delete image.createImageSource; });
  for (const [reported, mime] of [[' IMAGE/AVIF ', 'image/avif'], ['application/octet-stream', 'application/pdf'], [new Error('not an image'), 'application/pdf']]) {
    detected = reported;
    assert.equal(await api.resolveAttachmentDataUrl('/local/media-' + buffers.length, 'bot'), 'data:' + mime + ';base64,JVBERg==');
  }
  assert.equal(release.mock.callCount(), 3); assert.deepEqual(buffers, [[...bytes], [...bytes], [...bytes]]);
});

test('image RPC uses the decoded POSIX path after /connect/attachment, then chunks and caches fallback bytes', async () => {
  const calls = [], paths = ['file://localhost/tmp/space%20image.heic?original', '/workspace/capture'];
  const api = attachmentApi({ async json(...args) { calls.push(args); throw new HostError(calls.length === 1 ? 415 : 403, 'Not an attachment'); },
    async rpc(method, body) {
      calls.push([method, body]);
      if (method === 'readAttachmentImage' && body.path.endsWith('.heic')) return { dataUrl: 'data:image/heic;base64,AQ==' };
      if (method === 'readAttachmentImage') throw new Error('Not supported');
      return { totalSize: 5, bytesBase64: body.offset ? 'BAU=' : 'AQID', resolvedName: 'picture.webp' };
    } });
  assert.equal(await api.resolveAttachmentDataUrl(paths[0], 'bot'), 'data:image/heic;base64,AQ==');
  assert.equal(await api.resolveAttachmentDataUrl(paths[1], 'bot'), 'data:image/webp;base64,AQIDBAU=');
  assert.equal(await api.resolveAttachmentDataUrl(paths[1], 'bot'), 'data:image/webp;base64,AQIDBAU=');
  assert.deepEqual(calls, [
    ['/connect/attachment', 'POST', { url: paths[0] }, 45000], ['readAttachmentImage', { path: '/tmp/space image.heic', rendition: 'original' }],
    ['/connect/attachment', 'POST', { url: 'file:///workspace/capture' }, 45000], ['readAttachmentImage', { path: paths[1], rendition: 'original' }],
    ['readAttachmentChunk', { path: paths[1], agentId: 'bot', offset: 0, length: chunkBytes }],
    ['readAttachmentChunk', { path: paths[1], agentId: 'bot', offset: 3, length: 2 }]
  ]);
  for (const foreign of ['file://elsewhere/tmp/image.png', 'https://host.example/file.png', '//remote/a.png']) {
    assert.equal(await api.resolveAttachmentDataUrl(foreign, 'bot'), '');
  }
  assert.equal(calls.length, 6);
});

test('large or malformed chunks do not become cached data URLs; non-images bypass the image RPC', async () => {
  for (const reply of [{ totalSize: 15 * 1024 * 1024 + 1, bytesBase64: 'AQ==' }, { totalSize: 3, bytesBase64: '' },
    { totalSize: 2, bytesBase64: 'AQID' }, { bytesBase64: 'AQ==' }]) {
    const calls = [];
    const api = attachmentApi({ async json() { return {}; }, async rpc(method) { calls.push(method); return reply; }, async raw(path) {
      calls.push(path); return { result: Uint8Array.of(9), header: { 'Content-Type': 'application/pdf' } };
    } });
    assert.equal(await api.resolveAttachmentDataUrl('/home/report.pdf', 'a/b'), 'data:application/pdf;base64,CQ==');
    assert.deepEqual(calls, ['readAttachmentChunk', '/local/files/content?agentId=a%2Fb&name=report.pdf']);
  }
});

test('document downloads stream multiple chunks to a temp file named by the Host before requesting the next chunk', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-chunks-')); t.after(() => rmSync(directory, { recursive: true, force: true }));
  const content = Buffer.alloc(chunkBytes + 7, 65); content.fill(66, chunkBytes);
  for (const extension of ['pdf', 'html', 'docx']) {
    const name = `report.${extension}`, dest = join(directory, 'rok-nonce-' + name), calls = [];
    const api = attachmentApi({ async rpc(method, body) {
      calls.push([method, body]);
      if (body.offset) assert.deepEqual(readFileSync(dest), content.subarray(0, chunkBytes));
      return { totalSize: content.length, resolvedName: name, bytesBase64: content.subarray(body.offset, body.offset + body.length).toString('base64') };
    } });
    api.configurePaths(directory, api.mediaCacheDir); api.workspace.configurePaths(directory, directory);
    assert.equal(await api.downloadMessageAttachmentToTemp('agent', { name: 'download', path: '/irrelevant', sourcePath: 'file:///workspace/original%20file' }), dest);
    assert.deepEqual(readFileSync(dest), content);
    assert.deepEqual(calls, [0, chunkBytes].map(offset => ['readAttachmentChunk', { path: '/workspace/original file', agentId: 'agent', offset, length: Math.min(chunkBytes, content.length - offset) }]));
  }
});

test('failed and oversized chunk downloads discard partial files before trying the library', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-partial-')); t.after(() => rmSync(directory, { recursive: true, force: true }));
  for (const totalSize of [10, 200 * 1024 * 1024 + 1]) {
    let requests = 0;
    const api = attachmentApi({ async rpc() { return { totalSize, resolvedName: 'partial.pdf', bytesBase64: requests++ ? '' : 'AQ==' }; },
      async raw(path) { assert.equal(path, '/local/files/content?agentId=a&name=original.pdf'); assert.equal(existsSync(join(directory, 'rok-nonce-partial.pdf')), false);
        return { result: Uint8Array.of(42).buffer }; } });
    api.configurePaths(directory, api.mediaCacheDir); api.workspace.configurePaths(directory, directory);
    const dest = await api.downloadMessageAttachmentToTemp('a', { path: '/workspace/original.pdf', name: 'download.pdf' });
    assert.deepEqual([...readFileSync(dest)], [42]); assert.equal(requests, totalSize === 10 ? 2 : 1);
  }
});

test('Host replacement interrupts chunk transfers without fetching subsequent chunks or falling back on the new Host', async () => {
  const pending = Promise.withResolvers(), calls = [];
  const api = attachmentApi({ async rpc(method) { calls.push(method); return pending.promise; }, async raw(path) { calls.push(path); } });
  const downloading = api.downloadMessageAttachmentToTemp('a', { path: '/workspace/file.pdf' });
  api.resetHostState(); pending.resolve({ totalSize: 10, bytesBase64: 'AQ==' });
  await assert.rejects(downloading, /Connection replaced/); assert.deepEqual(calls, ['readAttachmentChunk']);
});

test('previews classify HTML, Markdown, JSON and tabular text and honor Host truncation and optional agent ID', async () => {
  const fixtures = [['web.xhtml', 'text/html', 'html', '<b>hi</b>'], ['note.md', 'text/plain', 'markdown', '## Résumé'],
    ['data.json', 'application/json', 'json', '{"hi":1}'], ['table.tsv', 'text/tab-separated-values', 'csv', 'a\tb']];
  for (const [name, mimeType, kind, text] of fixtures) {
    const calls = [];
    const api = attachmentApi({ async rpc(method, body) { calls.push([method, body]); return { kind: 'text', text, bytes: 101, truncated: true }; } });
    const agent = kind === 'html' ? '' : 'a';
    const result = await api.readAttachmentTextPreview(agent, { name, mimeType, sourcePath: 'file://localhost/home/a%20b' });
    assert.deepEqual(result, { ok: true, kind, title: name, mimeType, text: kind === 'json' ? '{\n  "hi": 1\n}' : text, sizeBytes: 101, truncated: true, error: '' });
    assert.deepEqual(calls, [['readAttachmentText', { path: '/home/a b', sourcePath: 'file://localhost/home/a%20b', name,
      ...(agent ? { agentId: agent, id: agent } : {}) }]]);
  }
});

test('previews of managed attachments with an extension-less title take the kind from the path file name', async () => {
  const api = attachmentApi({ async rpc() { return { kind: 'text', text: '# 路书', bytes: 8 }; } });
  const result = await api.readAttachmentTextPreview('a', { name: '长沙一日游路书', mimeType: 'text/plain',
    path: '/agents/0f3a/attachments/9b1c2d3e4f5a6b7c8d9e.md' });
  assert.deepEqual([result.ok, result.kind, result.title], [true, 'markdown', '长沙一日游路书']);
});

test('previews decode inline data, preserve invalid JSON, and truncate binary previews at 2 MiB', async () => {
  const api = attachmentApi({});
  for (const [name, url, text, kind] of [['note', 'data:text/markdown,%23%23%20caf%C3%A9', '## café', 'markdown'],
    ['info.json', 'data:application/json;base64,' + Buffer.from('not JSON').toString('base64'), 'not JSON', 'json'],
    ['rows.csv', 'data:text/csv,a%2Cb%0D%0A1%2C2', 'a,b\r\n1,2', 'csv']]) {
    const result = await api.readAttachmentTextPreview('a', { name, url });
    assert.deepEqual([result.ok, result.kind, result.text, result.sizeBytes, result.truncated], [true, kind, text, Buffer.byteLength(text), false]);
  }
  const limit = 2 * 1024 * 1024; const methods = [];
  const limited = attachmentApi({ async rpc(method, body) { methods.push(method); if (method === 'readAttachmentText') throw new Error('Not supported');
    assert.deepEqual(body, { path: '/home/large.txt', agentId: 'a', offset: 0, length: limit });
    return { totalSize: limit + 100, bytesBase64: Buffer.alloc(limit, 97).toString('base64') };
  } });
  const result = await limited.readAttachmentTextPreview('a', { path: '/home/large.txt' });
  assert.deepEqual(methods, ['readAttachmentText', 'readAttachmentChunk']); assert.equal(result.text.length, limit);
  assert.deepEqual([result.ok, result.kind, result.sizeBytes, result.truncated], [true, 'text', limit + 100, true]);
});

test('text previews fall back to library bytes and return a complete error result on failure', async () => {
  const calls = []; let offline = false;
  const api = attachmentApi({ async rpc(method) { calls.push(method); return {}; }, async raw(path) {
    calls.push(path); if (offline) throw new Error('offline'); return { result: Uint8Array.from(Buffer.from('hello 🌍')).buffer };
  } });
  const ref = { path: '/tmp/my%20file.txt' }; const first = await api.readAttachmentTextPreview('a/b', ref);
  assert.deepEqual([first.text, first.sizeBytes, first.truncated], ['hello 🌍', 10, false]);
  assert.deepEqual(calls, ['readAttachmentText', 'readAttachmentChunk', '/local/files/content?agentId=a%2Fb&name=my%20file.txt']);
  offline = true; assert.deepEqual(await api.readAttachmentTextPreview('bot', ref), { ok: false, kind: 'text', title: 'my file.txt', mimeType: 'text/plain', text: '', sizeBytes: 0, truncated: false, error: 'offline' });
});

test('SQLite transcript writes strip oversized data URLs on a copy, retain refetch paths and skip uncacheable rows', async () => {
  const store = new RokLocalStore(); const writes = [];
  store.db = { beginTransaction() {}, commit() {}, rollBack() {}, async executeSql() {},
    async batchInsert(table, rows) { writes.push(...rows.map(row => row.payload)); } };
  const data = 'data:image/png;base64,' + 'A'.repeat(1500000);
  const page = transcriptPage({ entries: [{ attachments: [{ url: data, path: '/image.png', sourcePath: '/tmp/image.png' },
    { url: '/local/icon.png' }, { url: 'data:image/png;base64,AQ==' }] }] }, 'bot', '');
  await store.saveCachedTranscript('bot', page);
  const refs = JSON.parse(writes[0]).attachments;
  assert.deepEqual(refs.map(ref => ref.url), ['', '/local/icon.png', 'data:image/png;base64,AQ==']);
  assert.deepEqual([refs[0].path, refs[0].sourcePath], ['/image.png', '/tmp/image.png']);
  assert.equal(page.entries[0].attachments[0].url, data);
  await store.saveCachedTranscript('bot', transcriptPage({ entries: [{ text: '界'.repeat(800000) }] }, 'bot', ''));
  assert.equal(writes.length, 1);
});

test('CJK segmentation precedes the transaction; scoped FTS5 prefix searches precede LIKE', async t => {
  const sqlite = new DatabaseSync(':memory:'), store = new RokLocalStore(), probes = [], queries = [];
  const original = '明天去北京大学看展，HarmonyOS', long = '甲'.repeat(8100);
  let nluFails = false;
  textProcessing.getWordSegment = async text => {
    await Promise.resolve(); probes.push([text, sqlite.isTransaction]);
    if (nluFails) throw new Error('segmentation unavailable');
    const words = text === original ? ['明天', ' 北京 ', '', '大学', '看展', 'HarmonyOS'] :
      text === '北京大学' ? ['北"京', ' 大\u0001学 ', '\u0000', '"'] : text === '北 Har' ? ['北', 'Har'] : [text.slice(0, 2)];
    return words.map(word => ({ word }));
  };
  preferences.getPreferences = async () => ({});
  relationalStore.SecurityLevel = { S3: 3 };
  relationalStore.getRdbStore = async () => ({
    beginTransaction() { sqlite.exec('BEGIN'); }, commit() { sqlite.exec('COMMIT'); }, rollBack() { sqlite.exec('ROLLBACK'); },
    async executeSql(sql, args = []) { sqlite.prepare(sql).run(...args); },
    async batchInsert(table, rows) {
      const cols = Object.keys(rows[0]), stmt = sqlite.prepare(`INSERT INTO ${table} (${cols}) VALUES (${cols.map(() => '?')})`);
      for (const row of rows) stmt.run(...cols.map(col => row[col]));
    },
    async querySql(sql, args) {
      if (sql.includes('FROM transcript_fts_v2')) queries.push([sql.includes(' MATCH ?') ? 'MATCH' : 'LIKE', ...args]);
      const stmt = sqlite.prepare(sql); stmt.setReturnArrays(true);
      const rows = stmt.all(...args); let cursor = -1;
      return { goToFirstRow() { cursor = 0; return rows.length > 0; }, goToNextRow: () => ++cursor < rows.length,
        getString: col => rows[cursor][col], getLong: col => rows[cursor][col], close() {} };
    }
  });
  t.after(() => { sqlite.close(); delete textProcessing.getWordSegment; delete globalThis.canIUse;
    delete preferences.getPreferences; delete relationalStore.SecurityLevel; delete relationalStore.getRdbStore; });
  await store.init({}); store.scope = 'paired';
  const page = transcriptPage({ entries: [{ id: 'zh', text: original }, { id: 'long', text: long }, { id: 'en', text: 'Release notes' }] }, 'bot', '');
  await store.saveCachedTranscript('bot', page);
  assert.deepEqual(probes, [[original, false], [long.slice(0, 2000), false]]);
  const indexed = sqlite.prepare('SELECT content FROM transcript_fts_v2 WHERE entry_id=?');
  assert.ok(indexed.get('zh').content.startsWith(original)); assert.ok(indexed.get('zh').content.endsWith('明天 北京 大学 看展 HarmonyOS'));
  assert.ok(indexed.get('long').content.startsWith(long.slice(0, 8000))); assert.ok(!indexed.get('long').content.includes(long.slice(0, 8001)));
  async function search(needle, expected, id = 'zh') {
    queries.length = 0; const hits = await store.searchCachedTranscripts(needle, 'bot');
    assert.deepEqual(queries, expected.map(step => [...step, 'paired', 'bot']));
    assert.deepEqual(hits.map(hit => hit.entryId), [id]);
    if (id === 'zh') assert.equal(hits[0].snippet, original);
  }
  await search('北京大学', [['MATCH', '"北京"* AND "大学"*']]);
  await search('北', [['MATCH', '"北"*']]);
  await search('北 Har', [['MATCH', '"北"* AND "Har"*']]);
  await search('京大', [['MATCH', '"京大"*'], ['LIKE', '%京大%']]);
  await search('Rel not', [['MATCH', '"Rel"* AND "not"*']], 'en');
  nluFails = true;
  await search('北京', [['LIKE', '%北京%']]);
  const before = probes.length, capabilities = [];
  globalThis.canIUse = capability => { capabilities.push(capability); return false; };
  await store.saveCachedTranscript('bot', page); await search('北京', [['LIKE', '%北京%']]);
  assert.equal(indexed.get('zh').content, original); assert.equal(indexed.get('long').content, long.slice(0, 8000));
  assert.equal(probes.length, before); assert.deepEqual(capabilities, Array(3).fill('SystemCapability.AI.NaturalLanguage.TextProcessing'));
});

test('a failed offline write or unreadable SQLite row never breaks an online transcript', async () => {
  const store = new RokLocalStore(); store.db = { async executeSql() { throw new Error('disk full'); }, async querySql() { throw new Error('CursorWindow'); } };
  const empty = { entries: [], nextBeforeSeq: 0, hasMore: false };
  await store.saveCachedTranscript('bot', empty); assert.deepEqual(await store.loadCachedTranscript('bot'), empty);
  let closed = false; store.db.querySql = async () => ({ goToFirstRow: () => true, getString: () => '{', close() { closed = true; } });
  assert.deepEqual(await store.loadCachedTranscript('bot'), empty); assert.equal(closed, true);
  const api = hostApi({ async endpoint() { return { origin: 'https://host' }; }, async rpc() { return { entries: [{ text: 'online' }] }; } },
    { scope: 'host', async saveCachedTranscript() { throw new Error('disk full'); } }, null, null);
  assert.equal((await api.getTranscriptWindow('bot', 10, 0)).entries[0].text, 'online');
});

test('medium 300KB screenshots strip before HarmonyOS RDB SharedBlock ceiling and restore via peekAttachmentDataUrl', async () => {
  const rows = [];
  const store = new RokLocalStore();
  store.scope = 'host';
  store.db = {
    beginTransaction() {}, commit() {}, rollBack() {}, async executeSql() {},
    async batchInsert(table, buckets) { if (table === 'transcript_entries_v2') rows.splice(0, rows.length, ...buckets.map(row => row.payload)); },
    async querySql(sql) {
      let at = -1; const entries = sql.includes('transcript_entries_v2');
      return { goToNextRow: () => entries && ++at < rows.length, goToFirstRow: () => false, getString: () => rows[at], close() {} };
    }
  };
  const mediumShot = 'data:image/png;base64,' + 'B'.repeat(300000);
  const api = hostApi({
    async endpoint() { return { origin: 'https://host' }; },
    async rpc() { return { entries: [{ id: 'm1', text: 'shot', attachments: [{ url: mediumShot, path: '/tmp/shot.png', mimeType: 'image/png' }] }] }; }
  }, store, null, null);
  await api.getTranscriptWindow('bot', 30, 0);
  const rawSqlPayload = rows[0];
  assert.ok(rawSqlPayload.length < 20000, 'SQLite row must stay far below 1MB SharedBlock limit');
  assert.equal(api.peekAttachmentDataUrl('/tmp/shot.png', 'bot'), mediumShot);
  const reloaded = await api.loadCachedTranscript('bot');
  assert.equal(reloaded.entries[0].attachments[0].url, mediumShot);
});

test('SendToUser attachments prioritize Host ingested file:// url over Box source_path so preview and download never 404', async () => {
  const rpcCalls = [];
  const hostPath = '/data/runtime/host-data/agents/11111111-2222-3333-4444-555555555555/attachments/report.html';
  const boxPath = '/workspace/report.html';
  const htmlBytes = Buffer.from('<h1>Report OK</h1>', 'utf8');
  const api = hostApi({
    async endpoint() { return { origin: 'https://host' }; },
    async rpc(method, body) {
      rpcCalls.push([method, body.path, body.agentId ?? '']);
      if (body.path !== hostPath) throw new Error('404 Box path not on Host');
      if (method === 'readAttachmentText') {
        if (body.agentId === 'room-group-id') throw new Error('403 group room mismatch');
        return { kind: 'text', text: '<h1>Report OK</h1>', bytes: htmlBytes.length, truncated: false };
      }
      if (method === 'readAttachmentChunk') {
        if (body.agentId === 'room-group-id') throw new Error('403 group room mismatch');
        return { totalSize: htmlBytes.length, bytesBase64: htmlBytes.toString('base64'), mime: 'text/html', resolvedName: 'report.html' };
      }
      throw new Error('unexpected rpc');
    },
    async raw() { throw new Error('Host HTTP 404'); }
  }, { scope: 'host', async saveCachedTranscript() {} }, null, null);
  api.configurePaths('/tmp', api.mediaCacheDir); api.workspace.configurePaths('/tmp', '/tmp');

  const att = {
    name: '中文报告',
    path: '',
    sourcePath: boxPath,
    mimeType: 'text/html',
    sizeBytes: htmlBytes.length,
    url: 'file://' + hostPath,
    localUri: ''
  };
  const preview = await api.readAttachmentTextPreview('room-group-id', att);
  assert.equal(preview.ok, true);
  assert.equal(preview.kind, 'html');
  assert.equal(preview.text, '<h1>Report OK</h1>');

  const localFile = await api.downloadMessageAttachmentToTemp('room-group-id', att);
  assert.match(localFile, /\.html$/, 'staging filename must preserve .html extension even when title is Chinese without suffix');
});

test('the core exposes every service in the locked contract', () => {
  const contract = readFileSync(new URL('types/RokBackendContracts.ets', core), 'utf8');
  const domains = [...contract.matchAll(/interface (IRok\w+Services) \{/g)].map(match => match[1]);
  assert.equal(domains.length, 9);
  const combined = contract.split('interface IRokCoreServices extends ')[1];
  for (const domain of domains) assert.ok(combined.includes(domain), domain);
  for (const api of [RokCore, RokHostApi, WorkspaceApi, ModelSuggestionApi]) assert.equal(Object.getPrototypeOf(api.prototype), Object.prototype);
  for (const [, name] of contract.matchAll(/^  (\w+)\(/gm)) assert.equal(typeof getRokCore()[name], 'function', name);
});

test('SandHost roster prioritizes thread counts, box state and explicit avatar evidence', () => {
  const row = { pendingAction: { kind: 'approval', summary: 'old' }, unreadCount: 8, unreadThreadCount: 3, avatarUrl: '/avatars/default' };
  const inspect = extra => {
    const agent = agentSummary({ ...row, ...extra }); return [agent.unreadCount, agent.pendingActionKind, agent.handoffReason, agent.hasCustomAvatar];
  };
  assert.deepEqual(inspect({ awaitingUserResponse: {}, hasCustomAvatar: false }), [3, 'approval', '', false]);
  assert.deepEqual(inspect({ awaitingUserResponse: { tabId: 'box' }, avatarVersion: 1 }), [3, 'handoff', '', true]);
  assert.deepEqual(inspect({ awaitingUserResponse: { reason: 'Sign in' }, hasUnread: false, avatarDataUrl: 'data:x' }), [0, 'handoff', 'Sign in', true]);
  // Approvals raise awaitingUserResponse with a reason too; they must not surface as a screen handoff.
  for (const tabId of ['auto-review', 'remote-approval-7']) {
    assert.deepEqual(inspect({ awaitingUserResponse: { tabId, reason: 'Approval needed: rm' } }).slice(1, 3), ['approval', '']);
    assert.equal(agentSummary({ awaitingUserResponse: { tabId, reason: 'Approval needed: rm' } }).awaitingApproval, true);
  }
});

test('one pending box handoff is derived for every surface: Host request first, newest card next, roster flag last', () => {
  const card = (id, boxRequestId, extra) => ({ id, boxRequestId, boxInstruction: 'Open ' + boxRequestId, ...extra });
  const waiting = { pendingActionKind: 'handoff', handoffReason: 'Sign in' }, none = () => false;
  const derive = (entries, agent = null, live = null, ended = none) => pendingBoxHandoff('bot', entries, agent, live, ended);
  assert.deepEqual(derive([card('1', 'r1'), { id: '2' }]),
    { agentId: 'bot', requestId: 'r1', instruction: 'Open r1', entryId: '1', returning: false });
  // An older open card is stale once a newer request exists, and a settled newest card ends the handoff
  // even while a stale roster row still says "handoff".
  assert.equal(derive([card('1', 'r1'), card('2', 'r2', { boxResolution: 'handed_back' })], waiting), null);
  assert.equal(derive([card('1', 'r1')], waiting, null, id => id === 'r1'), null);
  // The Host's live request names the id to hand back, also when its card is not loaded or differs.
  assert.deepEqual(derive([card('1', 'r1')], waiting, { requestId: 'r2', instruction: '' }),
    { agentId: 'bot', requestId: 'r2', instruction: 'Sign in', entryId: '', returning: false });
  assert.equal(derive([card('1', 'r1', { boxResolution: 'handed_back' })], null, { requestId: 'r2', instruction: 'Live' }).instruction, 'Live');
  assert.equal(derive([], null, { requestId: 'r2', instruction: 'Live' }, id => id === 'r2'), null);
  // Without any card the roster flag alone keeps the handoff reachable; other pending kinds never do.
  assert.deepEqual(derive([], waiting), { agentId: 'bot', requestId: '', instruction: 'Sign in', entryId: '', returning: false });
  assert.equal(derive([], { pendingActionKind: 'approval', handoffReason: '' }), null);
});

test('SandHost assistant steps retain tool calls and reasoning without hiding legacy replies or SendToUser', () => {
  const parse = data => normalizeEntry({ role: 'assistant', ...data }, 'a', '');
  const step = parse({ kind: 'message', thinking: 'Plan', content: [{ type: 'tool_use', id: 'call', name: 'lookup' }, { type: 'thinking', thinking: 'Check' }],
    toolCalls: [{ id: 'next', name: 'read' }] });
  assert.deepEqual([step.isInternalActivity, step.text, step.reasoningText, step.toolCalls.map(call => call.name)], [true, '', 'Plan\nCheck', ['lookup', 'read']]);
  assert.equal(parse({ kind: 'message' }).isInternalActivity, true);
  for (const kind of [undefined, 'legacy', 'message', 'send-message']) {
    const entry = parse({ kind, text: 'Reply', thinking: kind === 'send-message' ? 'Plan' : '' });
    assert.deepEqual([entry.isInternalActivity, entry.role, entry.text], [false, 'assistant', 'Reply']);
  }
});

test('rich cards preserve secret, credential, form and handoff state in windows and SSE', () => {
  const rows = [
    { secretProvided: true, message: { type: 'secret-request', secretRequest: { label: 'Token', target: { name: 'API_TOKEN' }, description: 'Login' } } },
    { credentialResolution: { kind: 'denied' }, message: { type: 'credential-request', credentialRequest: { title: 'Password', description: 'Enter it', expiresAtMs: 567 } } },
    { formRequestId: 'req', formResolution: { kind: 'submitted' }, message: { type: 'user-form', formRequest: { title: 'Profile', fields: [
      { id: 'color', type: 'select', label: 'Color', placeholder: 'Pick', required: true, options: ['Blue'], defaultValue: 'Blue' }, { id: 'pin', type: 'password' } ] } } },
    { formRequestId: 'req-fail', formResolution: 'fill_failed', message: { type: 'user-form', formRequest: { title: 'Login', fields: [{ id: 'account', type: 'email', label: 'Account' }] } } },
    { formRequestId: 'req-esc', formResolution: 'escalated_to_box', message: { type: 'user-form', formRequest: { title: 'Verify', fields: [{ id: 'code', type: 'text', label: 'Code' }] } } },
    { awaitingUserResponse: { tabId: 'box', requestId: 'box-1', reason: 'Login', instruction: 'Open page' }, boxResolution: 'completed' },
    { kind: 'tool-call', toolCall: { name: 'request_user_handoff', input: { requestId: 'box-2', reason: 'Login', instruction: 'Open page' } } },
    { message: { type: 'box-handoff', boxRequestId: 'box-3', boxInstruction: 'Open page', boxReason: 'Login' } }
  ].map((row, index) => ({ kind: 'send-message', id: String(index), ...row }));
  const entries = transcriptPage({ entries: rows }, 'bot', '').entries;
  assert.deepEqual(attachmentApi({}).parseRealtimeFrame(frame('transcript', { type: 'snapshot', entries: rows }, 'bot')).entries, entries);
  const [secret, credential, form, formFillFailed, formEscalated, ...boxes] = entries;
  assert.deepEqual([secret.secretName, secret.secretLabel, secret.secretDescription, secret.secretProvided], ['API_TOKEN', 'Token', 'Login', true]);
  assert.deepEqual([credential.secretLabel, credential.secretDescription, credential.credentialExpiresAtMs, credential.credentialResolved], ['Password', 'Enter it', 567, true]);
  assert.deepEqual([form.formRequestId, form.formResolution, form.formFields[0], form.formFields[1].secret], ['req', 'submitted',
    { id: 'color', fieldType: 'select', label: 'Color', required: true, secret: false, placeholder: 'Pick', options: ['Blue'], defaultValue: 'Blue' }, true]);
  assert.equal(formFillFailed.formResolution, 'fill_failed');
  assert.equal(formEscalated.formResolution, 'escalated');
  for (const [index, box] of boxes.entries()) assert.deepEqual([box.cardKind, box.boxRequestId, box.boxInstruction, box.boxReason, box.boxResolution],
    ['box-handoff', `box-${index + 1}`, 'Open page', 'Login', index === 0 ? 'completed' : '']);
});

test('proxy and relative canvas links keep their local route; activity uses Host label and phase precedence', () => {
  const origin = 'http://127.0.0.1:1234';
  const entry = normalizeEntry({ kind: 'send-message', text: 'Visit /local/canvas/app/alpha?mode=1',
    attachments: [{ url: 'https://different.host/local/canvas/beta' }], message: { type: 'canvas', appUrl: 'https://proxy/canvas/app/third' } }, 'bot', origin);
  assert.deepEqual(entry.canvases.map(ref => [ref.canvasId, ref.url]), [['beta', origin + '/local/canvas/beta'],
    ['alpha', origin + '/local/canvas/app/alpha?mode=1'], ['third', origin + '/canvas/app/third']]);
  const api = attachmentApi({});
  for (const [payload, phase, label] of [[{ live: { kind: 'tool', label: 'Reading', toolName: 'read' }, phase: 'thinking' }, 'tool', 'Reading'],
    [{ live: { toolName: 'read', summary: 'File' }, phase: 'tool' }, 'tool', 'read'], [{ live: { summary: 'Working' }, state: 'active' }, 'active', 'Working']]) {
    const delta = api.parseRealtimeFrame(frame('agent-activity', payload)); assert.deepEqual([delta.activityPhase, delta.activityLabel], [phase, label]);
  }
});

test('approval metadata and always-allow survive realtime normalization and host rejection', async () => {
  const calls = []; let accepted = false;
  const api = attachmentApi({ async rpc(method, body) { calls.push([method, body]); return { accepted }; } });
  const metadata = { proposedRule: 'Read reports', command: 'read', actionDescription: 'Read report', cautionNote: 'Private', surface: 'box' };
  for (const [type, key, method] of [['auto-review-approval', 'approval', 'resolveAutoReviewApproval'], ['local-tool-permission', 'ask', 'resolveLocalToolPermission']]) {
    const delta = api.parseRealtimeFrame(frame('transcript', { type: 'appended', entry: { kind: 'send-message', id: 'card',
      message: { type, [key]: { ...metadata, requestId: 'req', status: 'pending' } } } }, 'agent'));
    for (const [key, value] of Object.entries(metadata)) assert.equal(delta.entry.toolCalls[0][key], value);
    accepted = false; assert.equal(await api.respondApproval('agent', 'req', true, 'always'), false);
    accepted = true; assert.equal(await api.respondApproval('agent', 'req', true, 'always'), true);
    assert.deepEqual(calls.at(-1), [method, { agentId: 'agent', entryId: 'card', requestId: 'req', alwaysAllow: true, decision: 'always', resolution: 'always' }]);
  }
});

test('secret submission writes only a known vault name after acceptance; credentials and forms remain agent-bound', async () => {
  const calls = []; let accepted = false;
  const api = attachmentApi({ async rpc(...args) { calls.push(args); return { accepted }; }, async json(...args) { calls.push(args); return { ok: true }; } });
  api.parseRealtimeFrame(frame('transcript', { type: 'updated', entry: { id: 'same', message: { type: 'secret-request', secretRequest: { target: { name: 'KEY' } } } } }, 'a'));
  assert.equal(await api.submitSecretRequest('a', 'same', 'one'), false);
  accepted = true; assert.equal(await api.submitSecretRequest('b', 'same', 'two'), true);
  assert.equal(await api.submitSecretRequest('a', 'same', 'three'), true);
  assert.deepEqual(calls, [['submitSecret', { agentId: 'a', entryId: 'same', value: 'one' }], ['submitSecret', { agentId: 'b', entryId: 'same', value: 'two' }],
    ['submitSecret', { agentId: 'a', entryId: 'same', value: 'three' }], ['/local/vault', 'PUT', { name: 'KEY', value: 'three' }]]);
  calls.length = 0;
  await api.resolveCredentialCard('a', 'cred', true, 'value'); await api.resolveCredentialCard('a', 'cred', false, 'discard');
  await api.submitUserFormCard('a', 'form', { choice: 'red' }); accepted = false; assert.equal(await api.dismissUserFormCard('a', 'form'), false);
  assert.deepEqual(calls, [['resolveCredentialRequest', { agentId: 'a', entryId: 'cred', approved: true, resolution: 'approved', value: 'value' }],
    ['resolveCredentialRequest', { agentId: 'a', entryId: 'cred', approved: false, resolution: 'denied' }], ['submitUserForm', { agentId: 'a', entryId: 'form', values: { choice: 'red' }, platform: 'harmonyos' }],
    ['dismissUserForm', { agentId: 'a', entryId: 'form', mode: 'dismissed', platform: 'harmonyos' }]]);
});

test('vault and auto-approve lists expose metadata only and mutations use scoped REST bodies', async () => {
  const calls = [];
  const rules = [{ id: 'r', rule: 'Allow reads', createdAtMs: 5 }]; const secret = { name: 'KEY', updatedAtMs: 7, maskedHint: '••••' };
  const api = new WorkspaceApi({ async json(path, method, body) { calls.push([path, method, body]); if (method === 'GET') {
    if (path === '/local/vault') return { secrets: [{ name: 'KEY', updatedAtMs: 7, hint: '••••', value: 'private' }] };
    return { rules }; } return { ok: method !== 'DELETE' }; } });
  assert.deepEqual(await api.listAutoApproveRules(), rules);
  assert.deepEqual(await api.listVaultSecrets(), [secret]); assert.equal(await api.saveVaultSecret('KEY', '1'), true);
  assert.equal(await api.deleteVaultSecret('KEY'), false); assert.equal(await api.deleteAutoApproveRule('r'), false);
  assert.deepEqual(calls.slice(-3), [['/local/vault', 'PUT', { name: 'KEY', value: '1' }], ['/local/vault', 'DELETE', { name: 'KEY' }],
    ['/local/auto-approve-rules', 'DELETE', { id: 'r', ruleId: 'r' }]]);
});

test('hand-back uses handBackForeverBox with the Host live request id and never reports a rejected hand-back as done', async () => {
  const calls = []; let live = 'live', failure = null, statusFailure = null;
  const api = new WorkspaceApi({ async rpc(method, args) {
    calls.push([method, args]);
    if (method === 'getForeverBoxStatus') {
      if (statusFailure) throw statusFailure;
      return live ? { state: 'running', handoff: { requestId: live, instruction: 'Click Continue' } } : { state: 'running' };
    }
    if (failure) throw failure;
  } });
  const handBack = id => ['handBackForeverBox', id ? { id: 'bot', trigger: 'button', requestId: id } : { id: 'bot', trigger: 'button' }];
  const status = ['getForeverBoxStatus', { id: 'bot' }];
  // The Host's id replaces a stale caller copy; without a live request the caller's id (or none) is still sent.
  assert.equal(await api.completeBoxHandoff('bot', 'stale'), true);
  assert.deepEqual(calls.splice(0), [status, handBack('live')]);
  live = ''; assert.equal(await api.completeBoxHandoff('bot', 'card'), true); assert.equal(await api.completeBoxHandoff('bot'), true);
  assert.deepEqual(calls.splice(0), [status, handBack('card'), status, handBack('')]);
  statusFailure = new HostError(503, 'busy'); assert.equal(await api.completeBoxHandoff('bot', 'card'), true);
  assert.deepEqual(calls.splice(0), [status, handBack('card')]);
  // A rejected hand-back surfaces: unknown method on an old Host, a denied call, or a request that is still live.
  statusFailure = null; live = 'live';
  for (const code of [404, 403, 500]) {
    failure = new HostError(code, 'rejected');
    await assert.rejects(api.completeBoxHandoff('bot', 'live'), error => error.code === code);
  }
  calls.length = 0; failure = new Error('offline');
  await assert.rejects(api.completeBoxHandoff('bot'), /offline/); assert.equal(calls.length, 2);
  // Losing a race with another client is not a failure: the Host no longer reports that request.
  failure = null; calls.length = 0;
  const racing = new WorkspaceApi({ async rpc(method, args) {
    calls.push([method, args]);
    if (method === 'getForeverBoxStatus') return calls.length === 1 ? { handoff: { requestId: 'live' } } : { handoff: null };
    throw new HostError(500, 'The handoff request is stale or missing its requestId');
  } });
  assert.equal(await racing.completeBoxHandoff('bot'), true);
  assert.deepEqual(calls, [status, handBack('live'), status]);
  const viewer = await api.getForeverBoxViewer('bot', false);
  assert.deepEqual([viewer.handoffRequestId, viewer.handoffInstruction], ['live', 'Click Continue']);
});

test('text downloads distinguish complete, truncated and inline HTML; a final library 404 preserves RPC diagnostics', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-text-')); t.after(() => rmSync(directory, { recursive: true, force: true }));
  const text = '<p>你好 🌍</p>', calls = []; let mode = 'whole';
  const api = attachmentApi({ async rpc(method, args) {
    calls.push(method);
    if (method === 'readAttachmentText') {
      assert.deepEqual(args, { id: 'bot', agentId: 'bot', path: '/workspace/report.html', sourcePath: '/workspace/report.html', name: 'report.html' });
      if (mode === 'error') throw new Error('Box permission expired');
      return { text: mode === 'whole' ? text : '<p>', truncated: mode !== 'whole' };
    }
    if (mode === 'error') throw new Error('No chunk');
    return { totalSize: Buffer.byteLength(text), bytesBase64: Buffer.from(text).toString('base64') };
  }, async raw() { calls.push('library'); throw new HostError(404, 'Library item not found'); } });
  api.configurePaths(directory, api.mediaCacheDir); api.workspace.configurePaths(directory, directory);
  const ref = { name: 'report.html', path: '/workspace/report.html' };
  for (const selected of ['whole', 'truncated']) {
    mode = selected;
    assert.equal(readFileSync(await api.downloadMessageAttachmentToTemp('bot', ref), 'utf8'), text);
    assert.deepEqual(calls.splice(0), selected === 'whole' ? ['readAttachmentText'] : ['readAttachmentText', 'readAttachmentChunk']);
  }
  for (const url of ['data:text/html;charset=utf-8,' + encodeURIComponent(text), 'data:text/html;base64,' + Buffer.from(text).toString('base64')]) {
    const inline = { ...ref, url };
    assert.equal((await api.readAttachmentTextPreview('bot', inline)).text, text);
    assert.equal(readFileSync(await api.downloadMessageAttachmentToTemp('bot', inline), 'utf8'), text);
  }
  assert.deepEqual(calls, []); mode = 'error';
  const result = await api.readAttachmentTextPreview('bot', ref); assert.deepEqual([result.ok, result.error], [false, 'Box permission expired']);
  await assert.rejects(api.downloadMessageAttachmentToTemp('bot', ref), { message: 'Box permission expired' });
  assert.deepEqual(calls, Array(2).fill(['readAttachmentText', 'readAttachmentChunk', 'library']).flat());
});

function installStreamTransport(t, onRequest) {
  const streams = [];
  mockTransport(t, () => {
    const handlers = {}, closed = Promise.withResolvers();
    return { on(key, fn) { handlers[key] = fn; }, destroy() { closed.resolve(200); }, request: onRequest,
      requestInStream(url, options) { streams.push({ url, headers: options.header, handlers }); return closed.promise; } };
  });
  return streams;
}

test('foreground changes refresh active SSE headers, update /local/device best-effort, and never open stopped streams', async t => {
  const api = getRokCore(), calls = [];
  const previous = api.http.foreground; t.after(() => { api.stopRealtimeStreams(); api.http.foreground = previous; });
  t.mock.method(api.session, 'endpoint', async () => ({ origin: 'https://host', token: 'token' }));
  const streams = installStreamTransport(t, async (url, options) => {
    calls.push([url, options.method, options.header['X-RokBot-Foreground'], JSON.parse(options.extraData)]);
    return { responseCode: 404, result: '{}' };
  });
  await api.setAppForeground(true); assert.deepEqual(streams, []);
  api.startRealtimeStreams({ onStateChanged() {} }); await new Promise(setImmediate);
  await api.setAppForeground(false); await api.setAppForeground(true);
  assert.deepEqual(calls, [true, false, true].map(value => ['https://host/local/device', 'PUT', value ? '1' : '0', { foreground: value }]));
  assert.deepEqual(streams.map(stream => [stream.url, stream.headers['X-RokBot-Foreground']]), ['1', '0', '1'].flatMap(value =>
    [['https://host/events', value], ['https://host/notifications/events', value]]));
});

test('notification replay is deduplicated before callbacks across reconnects and cold starts, independently per host', async t => {
  const disk = new Map(); let gateway; t.after(() => gateway?.stop());
  preferences.getPreferences = async () => {
    const pending = new Map(disk);
    return { putSync(key, value) { pending.set(key, [...value]); }, getSync(key, fallback) { return pending.get(key) ?? fallback; },
      flushSync() { for (const [key, value] of pending) disk.set(key, [...value]); } };
  };
  relationalStore.SecurityLevel = { S3: 3 }; relationalStore.getRdbStore = async () => ({ async executeSql() {} });
  t.after(() => { delete preferences.getPreferences; delete relationalStore.getRdbStore; delete relationalStore.SecurityLevel; });
  const streams = installStreamTransport(t); const seen = [];
  async function boot(scope) {
    gateway?.stop(); const local = new RokLocalStore(); await local.init({}); local.scope = scope;
    gateway = new RokGatewayClient(async () => ({ origin: 'https://host' }), () => false, () => local.loadNotificationHistory(), ids => local.saveNotificationHistory(ids));
    gateway.start({ onStateChanged() {}, onNotificationFrame(...args) { seen.push(args.at(-1)); } }); await new Promise(setImmediate);
    return streams.at(-1);
  }
  function notify(stream, notifications) {
    stream.handlers.headersReceive({ 'content-type': 'text/event-stream' });
    stream.handlers.dataReceive(new TextEncoder().encode(notifications.map(([id, eventId]) =>
      `id: ${id}\nevent: notification\ndata: ${JSON.stringify({ eventId })}\n\n`).join('')).buffer);
  }
  const first = await boot('host-a'); notify(first, [['1', 'a'], ['2', 'b'], ['1', 'a']]);
  gateway.reconnect(0); await new Promise(setImmediate);
  assert.equal(streams.at(-2).headers['Last-Event-ID'], undefined); assert.equal(streams.at(-1).headers['Last-Event-ID'], '2');
  notify(streams.at(-1), [['2', 'b'], ['3', 'c']]);
  const cold = await boot('host-a'); assert.equal(cold.headers['Last-Event-ID'], '3'); notify(cold, [['1', 'a'], ['3', 'c'], ['4', 'd']]);
  const other = await boot('host-b'); assert.equal(other.headers['Last-Event-ID'], undefined); notify(other, [['1', 'a']]);
  assert.deepEqual(seen, ['a', 'b', 'c', 'd', 'a']);
});

test('code attachments classify as code, managed paths isolate sourcePath, and suggestions complete/tap feedback match Host contract', async () => {
  const rpcBodies = [];
  const jsonCalls = [];
  const hostPath = '/data/runtime/host-data/agents/11111111-2222-3333-4444-555555555555/attachments/deadbeef12345678.py';
  const client = {
    async rpc(method, body) {
      rpcBodies.push([method, body]);
      if (method === 'readAttachmentText') {
        return { kind: 'text', text: 'def hi():\n    return 1\n', bytes: 23, truncated: false };
      }
      throw new Error('unexpected rpc');
    },
    async json(path, method, body) {
      jsonCalls.push([path, method, body]);
      if (path === '/local/suggestions/complete') {
        return { completion: ' --check 验签看看' };
      }
      return { recorded: true };
    }
  };
  const api = attachmentApi(client);
  const models = new ModelSuggestionApi(client);

  const pyPreview = await api.readAttachmentTextPreview('bot-1', {
    name: 'push_demo.py',
    path: hostPath,
    sourcePath: '/workspace/push_demo.py',
    mimeType: 'text/plain'
  });
  assert.equal(pyPreview.ok, true);
  assert.equal(pyPreview.kind, 'code');
  assert.equal(rpcBodies[0][1].sourcePath, hostPath, 'Managed attachment RPC must not send workspace sourcePath that triggers premature 403/404 fallback');

  const suffix = await models.completeSuggestion('bot-1', '先跑 push_demo.py', 'zh');
  assert.equal(suffix, ' --check 验签看看');
  await models.sendSuggestionFeedback('bot-1', '先跑 --check 验签看看', 'model', 'accept', ['先跑 --check 验签看看', '看日志']);
  assert.deepEqual(jsonCalls[1], ['/local/suggestions/feedback', 'POST', {
    agentId: 'bot-1',
    action: 'tap',
    text: '先跑 --check 验签看看',
    shown: ['先跑 --check 验签看看', '看日志']
  }]);

  const deduped = normalizeEntry({
    kind: 'send-message',
    role: 'assistant',
    text: '已生成 /workspace/helloworld/index.html 请查收',
    attachments: [{
      url: 'file:///data/runtime/host-data/agents/11111111-2222-3333-4444-555555555555/attachments/0123456789abcdef0123456789abcdef.html',
      source_path: '/workspace/helloworld/index.html',
      mimeType: 'text/html'
    }]
  }, '11111111-2222-3333-4444-555555555555', 'https://host');
  assert.equal(deduped.attachments.length, 1, 'Prose mention of /workspace/helloworld/index.html must merge with managed attachment');
  assert.equal(deduped.attachments[0].name, 'index.html', 'Hash managed filename must fall back to human source_path leaf name');
});

test('approval status SSE events, top-level entry status overrides, expired TTL, and all official approval card types normalize cleanly', async () => {
  const calls = [];
  const api = attachmentApi({ async rpc(method, body) { calls.push([method, body]); return { accepted: true }; } });

  // 1. SSE status update frames (auto-review-status, local-tool-permission-status, cookie-origin-approval-status)
  for (const [updateType, rawStatus, expected] of [
    ['auto-review-status', 'approved', 'approved'],
    ['auto-review-status', 'always', 'always'],
    ['local-tool-permission-status', 'allowed', 'approved'],
    ['local-tool-permission-status', 'never', 'denied'],
    ['cookie-origin-approval-status', 'expired', 'expired']
  ]) {
    const delta = api.parseRealtimeFrame(frame('transcript', {
      update: { type: updateType, entryId: 'e-1', requestId: 'r-1', status: rawStatus }
    }, 'bot-a'));
    assert.equal(delta.kind, 'approval_status_updated');
    assert.equal(delta.statusUpdateEntryId, 'e-1');
    assert.equal(delta.statusUpdateRequestId, 'r-1');
    assert.equal(delta.statusUpdateValue, expected);
  }

  // 2. Host local-harness-bridge writes top-level entry.status when settling auto-review-status
  const patchedTopLevel = normalizeEntry({
    id: 'card-top',
    kind: 'send-message',
    status: 'approved',
    message: {
      type: 'auto-review-approval',
      approval: {
        requestId: 'req-top',
        status: 'pending',
        summary: 'Save routine',
        cautionNote: 'security_settings',
        fullRequest: 'cron 0 9 * * *'
      }
    }
  }, 'bot-a', 'https://host');
  assert.equal(patchedTopLevel.toolCalls[0].status, 'approved');
  assert.equal(patchedTopLevel.toolCalls[0].cautionNote, 'security_settings');
  assert.equal(patchedTopLevel.toolCalls[0].fullRequest, 'cron 0 9 * * *');

  // 3. Past expiresAtMs marks pending approval expired automatically
  const expiredEntry = normalizeEntry({
    id: 'card-exp',
    kind: 'send-message',
    message: {
      type: 'auto-review-approval',
      approval: {
        requestId: 'req-exp',
        status: 'pending',
        summary: 'Old action',
        expiresAtMs: Date.now() - 60_000
      }
    }
  }, 'bot-a', 'https://host');
  assert.equal(expiredEntry.toolCalls[0].status, 'expired');

  // 4. Meeting-join-consent and cookie-origin-approval route to official Host RPC methods
  api.parseRealtimeFrame(frame('transcript', {
    type: 'appended',
    entry: { id: 'm-1', kind: 'send-message', message: { type: 'meeting-join-consent', approval: { requestId: 'm-req', status: 'pending' } } }
  }, 'bot-a'));
  assert.equal(await api.respondApproval('bot-a', 'm-req', true, 'approved'), true);
  assert.deepEqual(calls.at(-1), ['resolveAutoReviewApproval', { agentId: 'bot-a', entryId: 'm-1', requestId: 'm-req', resolution: 'approved' }]);
});

test('HarmonyOS 7 P0-P2 native runtime: binary fileUri cache, RDB batchInsert rows, AssetStoreKit TEE, and pooled RCP HTTP/2', async (t) => {
  // 1. Distinguish local HarmonyOS bundle file://dev.rokbot.local/... URIs from remote Host file:///workspace/... paths
  assert.equal(isLocalBundleFileUri('file://dev.rokbot.local/data/storage/el2/base/files/m_1.webp'), true);
  assert.equal(isLocalBundleFileUri('file:///workspace/report.html'), false);
  assert.equal(isLocalBundleFileUri('file://localhost/tmp/a.png'), false);

  // 2. Binary disk media cache materializes file://dev.rokbot.local/... URIs without .b64 text bloat
  const mediaDir = mkdtempSync(join(tmpdir(), 'rok-bin-media-'));
  const stageDir = mkdtempSync(join(tmpdir(), 'rok-bin-stage-'));
  t.after(() => {
    delete fileUri.getUriFromPath;
    delete fileUri.FileUri;
    rmSync(mediaDir, { recursive: true, force: true });
    rmSync(stageDir, { recursive: true, force: true });
  });
  fileUri.getUriFromPath = p => 'file://dev.rokbot.local' + p;
  fileUri.FileUri = class { constructor(u) { this.path = u.replace(/^file:\/\/dev\.rokbot\.local/, ''); } };

  const pngBytes = Uint8Array.of(0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4);
  const api = attachmentApi({
    async json() { return { dataUrl: 'data:image/png;base64,' + Buffer.from(pngBytes).toString('base64') }; }
  });
  api.mediaCacheDir = mediaDir;
  api.configurePaths(stageDir, api.mediaCacheDir); api.workspace.configurePaths(stageDir, stageDir);
  const resolvedUri = await api.resolveAttachmentDataUrl('/workspace/demo.png', 'bot-1');
  assert.match(resolvedUri, /^file:\/\/dev\.rokbot\.local\/.*\.png$/);
  const stagedCopy = await api.downloadMessageAttachmentToTemp('bot-1', { name: 'demo.png', url: resolvedUri, path: '/workspace/demo.png', mimeType: 'image/png', sizeBytes: 8, localUri: resolvedUri });
  assert.deepEqual([...readFileSync(stagedCopy)], [...pngBytes]);

  // 3. RDB row-granular batchInsert + transaction commit & reload
  const entryTable = [];
  let metaRow = null;
  const rowStore = new RokLocalStore();
  rowStore.scope = 'host-v2';
  rowStore.db = {
    beginTransaction() {},
    commit() {},
    rollBack() {},
    async executeSql(sql, args) {
      if (sql.startsWith('DELETE FROM transcript_entries_v2')) entryTable.length = 0;
      if (sql.startsWith('INSERT OR REPLACE INTO transcript_meta_v2')) metaRow = { next: args[2], more: args[3] };
    },
    async batchInsert(_table, buckets) { entryTable.push(...buckets); return buckets.length; },
    async querySql(sql) {
      if (sql.includes('transcript_entries_v2')) {
        let idx = -1;
        return { goToNextRow: () => ++idx < entryTable.length, getString: () => entryTable[idx].payload, close() {} };
      }
      return { goToFirstRow: () => metaRow !== null, getLong: col => (col === 0 ? metaRow.next : metaRow.more), close() {} };
    }
  };
  const pageIn = transcriptPage({ entries: [{ id: 'e1', seq: 11, text: 'hello row store' }, { id: 'e2', seq: 12, text: 'second row' }], hasMore: true, nextBeforeSeq: 11 }, 'bot-1', '');
  await rowStore.saveCachedTranscript('bot-1', pageIn);
  assert.equal(entryTable.length, 2);
  const reloaded = await rowStore.loadCachedTranscript('bot-1');
  assert.deepEqual(reloaded.entries.map(e => e.text), ['hello row store', 'second row']);
  assert.equal(reloaded.hasMore, true);
  assert.equal(reloaded.nextBeforeSeq, 11);

  // 4. AssetStoreKit TEE read/write
  const assetVault = new Map();
  t.after(() => { delete asset.add; delete asset.query; delete asset.remove; });
  asset.add = async map => { assetVault.set(Buffer.from(map.get(asset.Tag.ALIAS)).toString(), map.get(asset.Tag.SECRET)); };
  asset.query = async map => {
    const val = assetVault.get(Buffer.from(map.get(asset.Tag.ALIAS)).toString());
    if (!val) { const err = new Error('not found'); err.code = 24000002; throw err; }
    return [new Map([[asset.Tag.SECRET, val]])];
  };
  asset.remove = async map => { assetVault.delete(Buffer.from(map.get(asset.Tag.ALIAS)).toString()); };
  const sec = new SecureStorage();
  sec.pref = { async get() { return ''; }, async put() {}, async delete() {}, async flush() {} };
  await sec.write('connection', '{"serverUrl":"https://host","token":"secret-tok"}');
  assert.equal(assetVault.size, 1);
  assert.equal(await sec.read('connection'), '{"serverUrl":"https://host","token":"secret-tok"}');

  // 5. RemoteCommunicationKit (rcp.Session) HTTP/2 connection pooling on https:// origins
  let createdSessions = 0;
  let fetchedUrls = [];
  const clientHttp = new HostHttp(async () => ({ origin: 'https://host.rokbot.example', token: 'tok', insecure: false }));
  t.after(() => { clientHttp.closeSessions(); delete rcp.createSession; delete rcp.Request; });
  rcp.Request = class { constructor(url, method, headers, content) { this.url = url; this.method = method; this.headers = headers; this.content = content; } };
  rcp.createSession = () => {
    createdSessions += 1;
    return {
      close() {},
      async fetch(req) {
        fetchedUrls.push([req.url, req.method, req.headers.Authorization]);
        return { statusCode: 200, headers: { 'content-type': 'application/json' }, toString: () => '{"ok":true}' };
      }
    };
  };
  assert.deepEqual(await clientHttp.json('/local/status'), { ok: true });
  assert.deepEqual(await clientHttp.rpc('listAgents'), { ok: true });
  assert.equal(createdSessions, 1, 'rcp.Session must be pooled and reused across HTTPS requests');
  assert.equal(fetchedUrls.length, 2);
  for (const origin of ['http://127.0.0.1:3581', 'http://192.168.1.2:8000']) {
    const lan = new HostHttp(async () => ({ origin, token: 'tok', insecure: false }));
    await lan.json('/local/status'); await lan.json('/local/status');
  }
  assert.equal(createdSessions, 3);

  // 6. Round-2: SseStreamClient multiplexes HTTPS SSE over pooled rcp.Session
  let canceledReq = null;
  rcp.createSession = () => {
    let pendingResolve;
    return {
      close() {},
      cancel(req) { canceledReq = req; pendingResolve?.({ statusCode: 200 }); },
      fetch(req) {
        return new Promise(resolve => {
          pendingResolve = resolve;
          const h = req.configuration.tracing.httpEventsHandler;
          h.onHeaderReceive({ 'Content-Type': 'text/event-stream; charset=utf-8' });
          const bytes = new TextEncoder().encode('id: 99\nevent: update\ndata: {"ok":1}\n\n').buffer;
          assert.equal(h.onDataReceive(bytes), bytes.byteLength);
        });
      }
    };
  };
  const rcpFrames = [];
  const sseOverRcp = new SseStreamClient('/local/events/stream', async () => ({ origin: 'https://sse.rokbot.example', token: 'tok', insecure: false }), {
    online() {}, frame(b) { rcpFrames.push(b); }, unauthorized() {}
  });
  sseOverRcp.reconnect(0);
  await new Promise(setImmediate);
  sseOverRcp.reconnect(10000);
  assert.equal(canceledReq, null, 'a fresh RCP stream must survive a staleness check');
  sseOverRcp.stop();
  assert.deepEqual(rcpFrames, [{ id: '99', event: 'update', data: '{"ok":1}' }]);
  assert.ok(canceledReq, 'Expected SseStreamClient.stop() to cancel active rcp.Request');

  // 7. Round-2: RokLocalStore FTS5 indexing & offline RokHostApi search fallback
  const ftsRows = [];
  const ftsStore = new RokLocalStore();
  ftsStore.scope = 'fts-scope';
  ftsStore.ftsAvailable = true;
  ftsStore.db = {
    beginTransaction() {}, commit() {}, rollBack() {},
    async executeSql(sql) { if (sql.startsWith('DELETE FROM transcript_fts_v2')) ftsRows.length = 0; },
    async batchInsert(table, buckets) { if (table === 'transcript_fts_v2') ftsRows.push(...buckets); return buckets.length; },
    async querySql(sql) {
      if (sql.includes('agents_cache')) {
        let done = false;
        return { goToFirstRow: () => { if (done) return false; done = true; return true; }, getString: () => JSON.stringify([{ id: 'bot-fts', name: 'HarmonyBot' }]), close() {} };
      }
      if (sql.includes('transcript_fts_v2')) {
        let idx = -1;
        return {
          goToNextRow: () => ++idx < ftsRows.length,
          getString: col => (col === 0 ? ftsRows[idx].agent_id : col === 1 ? ftsRows[idx].entry_id : ftsRows[idx].content),
          getLong: () => ftsRows[idx].entry_ts,
          close() {}
        };
      }
      return { goToFirstRow: () => false, goToNextRow: () => false, close() {} };
    }
  };
  await ftsStore.saveCachedTranscript('bot-fts', transcriptPage({ entries: [{ id: 'm-42', seq: 42, timestampMs: 1700000000000, text: 'HarmonyOS ArkUI FTS5 instant search works offline' }], hasMore: false, nextBeforeSeq: 0 }, 'bot-fts', ''));
  assert.equal(ftsRows.length, 1);
  const offlineApi = hostApi({ async rpc() { throw new Error('Network unreachable'); } }, ftsStore, {}, async () => '', () => '');
  const offlineSearch = await offlineApi.searchGlobal('HarmonyOS', false);
  assert.equal(offlineSearch.matches.length, 1);
  assert.equal(offlineSearch.matches[0].entryId, 'm-42');
  assert.equal(offlineSearch.matches[0].agentName, 'HarmonyBot');

  // 8. Round-2: SpeechService falls back to CoreSpeechKit on-device neural TTS when Host speech is unconfigured
  let spokenOnNpu = '';
  globalThis.canIUse = capability => capability === 'SystemCapability.AI.TextToSpeech';
  t.after(() => { delete globalThis.canIUse; });
  t.after(() => { delete textToSpeech.createEngine; });
  textToSpeech.createEngine = async () => ({
    listener: null,
    setListener(l) { this.listener = l; },
    speak(txt) { spokenOnNpu = txt; this.listener?.onComplete('req', {}); },
    stop() {},
    shutdown() {}
  });
  const speechSvc = new SpeechService({ async raw() { throw new HostError(501, 'TTS not configured'); } });
  const ttsPath = await speechSvc.synthesizeSpeechToFile('你好鸿蒙原生客户端', join(stageDir, 'unused.mp3'));
  assert.equal(ttsPath, '');
  assert.equal(spokenOnNpu, '你好鸿蒙原生客户端');
});

test('per-Bot automations CRUD, toggle, runNow fallback, webhook credentials, usage summary, and automation-changed transcript events', async () => {
  const rpcCalls = [];
  let runNowUnsupported = false;
  let stored = [
    {
      id: 'auto-1',
      name: '华为云成长中心每日积分任务',
      prompt: '检查成长中心签到与任务积分',
      isEnabled: true,
      trigger: { type: 'cron', schedule: '0 9 * * *', timeZone: 'Asia/Shanghai' },
      createdAt: 1700000000000,
      updatedAt: 1700000100000,
      lastRunAt: 1700086400000,
      nextRunAt: 1700172800000,
      runs: [{ id: 'run-1', trigger: 'cron', status: 'ok', at: 1700086400000 }]
    },
    {
      id: 'auto-wh',
      name: 'CI 部署回调',
      prompt: '汇总构建状态',
      isEnabled: false,
      trigger: { type: 'group', listeners: [{ type: 'webhook' }] },
      createdAt: 1700000200000,
      runs: []
    }
  ];

  const api = new WorkspaceApi({
    async rpc(method, body) {
      rpcCalls.push([method, body]);
      if (method === 'getAgentAutomations') {
        return { automations: stored };
      }
      if (method === 'createAgentAutomation') {
        const created = {
          id: 'auto-new',
          name: body.spec.name,
          prompt: body.spec.prompt,
          isEnabled: body.spec.isEnabled,
          trigger: body.spec.trigger,
          createdAt: 1700200000000,
          runs: []
        };
        stored = [...stored, created];
        return stored;
      }
      if (method === 'updateAgentAutomation') {
        stored = stored.map(item => (item.id === body.automationId ? { ...item, ...body.spec } : item));
        return stored;
      }
      if (method === 'setAgentAutomationEnabled') {
        stored = stored.map(item => (item.id === body.automationId ? { ...item, isEnabled: body.isEnabled } : item));
        return stored;
      }
      if (method === 'deleteAgentAutomation') {
        stored = stored.filter(item => item.id !== body.automationId);
        return stored;
      }
      if (method === 'runAgentAutomationNow') {
        if (runNowUnsupported) {
          throw new HostError(404, 'Unknown RPC method');
        }
        return null;
      }
      if (method === 'rerunAutomationFromCard') {
        return { ok: true, result: 'started' };
      }
      if (method === 'getAutomationWebhookCredential') {
        return { url: 'https://host.example/automations/webhook/uuid-1', key: 'secret_key_123' };
      }
      throw new Error('Unexpected RPC: ' + method);
    },
    async json(path) {
      if (path.startsWith('/local/usage')) {
        // Exact raw Host /local/usage wire shape from host/runtime/usage-ledger.mjs (no top-level `ok` field!)
        return {
          date: '2026-12-02',
          timeZone: 'Asia/Shanghai',
          total: 25000000,
          requests: 664,
          periods: [
            { id: 'today', total: 25000000, requests: 664 },
            { id: '7d', total: 30000000, requests: 912 }
          ]
        };
      }
      throw new Error('Unexpected JSON path: ' + path);
    }
  }, { scope: 'host' }, null, async () => '', () => '');

  const initial = await api.listAgentAutomations('bot-assistant');
  assert.equal(initial.length, 2);
  assert.equal(initial[0].triggerType, 'cron');
  assert.equal(initial[0].schedule, '0 9 * * *');
  assert.equal(initial[0].lastRunStatus, 'ok');
  assert.equal(initial[1].triggerType, 'webhook');
  assert.equal(initial[1].isEnabled, false);

  const afterCreate = await api.createAgentAutomation('bot-assistant', {
    name: '晚间复盘',
    prompt: '总结今日待办',
    triggerType: 'cron',
    schedule: '30 21 * * 1-5',
    timeZone: 'Asia/Shanghai',
    isEnabled: true
  });
  assert.equal(afterCreate.length, 3);
  assert.deepEqual(rpcCalls.at(-1), ['createAgentAutomation', {
    id: 'bot-assistant',
    spec: {
      name: '晚间复盘',
      prompt: '总结今日待办',
      isEnabled: true,
      trigger: { type: 'cron', schedule: '30 21 * * 1-5', timeZone: 'Asia/Shanghai' }
    }
  }]);

  const afterToggle = await api.setAgentAutomationEnabled('bot-assistant', 'auto-wh', true);
  assert.equal(afterToggle.find(a => a.id === 'auto-wh')?.isEnabled, true);

  const afterUpdate = await api.updateAgentAutomation('bot-assistant', 'auto-new', {
    name: '晚间复盘 v2',
    prompt: '输出简洁结论',
    triggerType: 'webhook',
    schedule: '',
    timeZone: '',
    isEnabled: true
  });
  assert.equal(afterUpdate.find(a => a.id === 'auto-new')?.triggerType, 'webhook');

  assert.equal(await api.runAgentAutomationNow('bot-assistant', 'auto-1'), true);
  assert.equal(rpcCalls.at(-1)[0], 'runAgentAutomationNow');

  runNowUnsupported = true;
  assert.equal(await api.runAgentAutomationNow('bot-assistant', 'auto-1'), true);
  assert.equal(rpcCalls.at(-1)[0], 'rerunAutomationFromCard');

  const cred = await api.getAutomationWebhookCredential('bot-assistant', 'auto-wh');
  assert.deepEqual(cred, { url: 'https://host.example/automations/webhook/uuid-1', key: 'secret_key_123' });

  const afterDelete = await api.deleteAgentAutomation('bot-assistant', 'auto-new');
  assert.equal(afterDelete.length, 2);

  const usage = await api.getBotUsageQuickSummary('bot-assistant');
  assert.deepEqual(usage, {
    loaded: true,
    hasUsage: true,
    todayTokens: 25000000,
    todayRequests: 664,
    weekTokens: 30000000
  });

  // Transcript inline automation-changed event row + automation-suggestion card normalization
  const changedEntry = normalizeEntry({
    id: 'ev-auto-1',
    kind: 'event',
    timestampMs: 1700090000000,
    event: {
      type: 'automation-changed',
      action: 'updated',
      automationId: 'auto-1',
      automationName: '华为云成长中心每日积分任务'
    }
  }, 'bot-assistant', '');
  assert.equal(changedEntry.cardKind, 'automation-event');
  assert.equal(changedEntry.cardTitle, '华为云成长中心每日积分任务');
  assert.equal(changedEntry.cardMeta, 'updated');
  assert.equal(changedEntry.automations.length, 1);
  assert.equal(changedEntry.automations[0].automationId, 'auto-1');

  const suggestionEntry = normalizeEntry({
    id: 'sug-auto-1',
    kind: 'send-message',
    message: {
      type: 'automation-suggestion',
      content: '已为你准备好每日积分任务',
      automation: { name: '华为云成长中心每日积分任务', trigger: { type: 'cron', schedule: '0 9 * * *' } }
    }
  }, 'bot-assistant', '');
  assert.equal(suggestionEntry.cardKind, 'automation-suggestion');
  assert.equal(suggestionEntry.automations.length, 1);
  assert.equal(suggestionEntry.automations[0].title, '华为云成长中心每日积分任务');
  assert.equal(suggestionEntry.automations[0].scheduleText, '0 9 * * *');

  // Verify Sand Host getHostSettings / setHostSettings autoReviewInstructions allowInstructions sync
  let hostInstructions = {
    isEnabled: true,
    allowInstructions: ['Allow daily Huawei Cloud points routine'],
    blockInstructions: ['Never delete repos'],
    approvalMode: 'auto_review'
  };
  const hostRuleApi = new WorkspaceApi({
    async json() { throw new HostError(404, 'Not found'); },
    async rpc(method, body) {
      if (method === 'getHostSettings') {
        return { autoReviewInstructions: hostInstructions };
      }
      if (method === 'setHostSettings') {
        hostInstructions = body.autoReviewInstructions;
        return { ok: true };
      }
      throw new HostError(404, 'Unknown RPC');
    }
  });
  const loadedHostRules = await hostRuleApi.listAutoApproveRules();
  assert.deepEqual(loadedHostRules, [{
    id: 'host-allow:Allow daily Huawei Cloud points routine',
    rule: 'Allow daily Huawei Cloud points routine',
    createdAtMs: 0
  }]);
  assert.equal(await hostRuleApi.saveAutoApproveRule('Allow reading reports'), true);
  assert.deepEqual(hostInstructions.allowInstructions, [
    'Allow daily Huawei Cloud points routine',
    'Allow reading reports'
  ]);
  assert.equal(await hostRuleApi.deleteAutoApproveRule('host-allow:Allow daily Huawei Cloud points routine'), true);
  assert.deepEqual(hostInstructions.allowInstructions, ['Allow reading reports']);
  assert.deepEqual(hostInstructions.blockInstructions, ['Never delete repos']);

  // Verify normalizeEntry & dedupeRepeatedProse never duplicate prose across text + blocks + message.content
  const linuxSentence = '也就是说，它是一台精简的 Linux 桌面容器，专门给我干活用的，不是 Windows 也不是 macOS。';
  const overlappingEntry = normalizeEntry({
    id: 'msg-dup-1',
    kind: 'send-message',
    role: 'assistant',
    text: linuxSentence,
    blocks: [{ type: 'text', text: linuxSentence }],
    message: {
      text: linuxSentence,
      content: [{ type: 'text', text: linuxSentence }],
      blocks: [{ type: 'text', text: linuxSentence }]
    }
  }, 'bot-assistant', '');
  assert.equal(overlappingEntry.text, linuxSentence);

  const twinEntry = normalizeEntry({
    id: 'msg-dup-2',
    kind: 'send-message',
    role: 'assistant',
    text: `${linuxSentence}\n\n${linuxSentence}`
  }, 'bot-assistant', '');
  assert.equal(twinEntry.text, linuxSentence);
  assert.equal(dedupeRepeatedProse(`${linuxSentence}\n${linuxSentence}`), linuxSentence);

  // Verify group chat member send-message extracts both author.id and author.name
  const groupMemberEntry = normalizeEntry({
    id: 't1s',
    kind: 'send-message',
    message: { type: 'text', content: '嗨，第一次一起聊天' },
    timestampMs: 1796408480000,
    author: { id: '743138d6-efbc-4173-8b1f-b25c32be6cd3', name: '测试' }
  }, 'group-1', '');
  assert.equal(groupMemberEntry.role, 'assistant');
  assert.equal(groupMemberEntry.senderAgentId, '743138d6-efbc-4173-8b1f-b25c32be6cd3');
  assert.equal(groupMemberEntry.senderName, '测试');
  assert.equal(groupMemberEntry.text, '嗨，第一次一起聊天');

  // Verify group AgentSummary retains activeGroupMemberId, memberIds, and notifyOnUpdatesEnabled
  const groupAgent = agentSummary({
    id: 'group-1',
    name: 'qq1244、测试、助手',
    isGroup: true,
    isRunning: true,
    notificationsEnabled: false,
    notifyOnUpdatesEnabled: true,
    memberIds: ['bot-a', 'bot-b'],
    activeGroupMemberId: 'bot-a'
  });
  assert.equal(groupAgent.isGroup, true);
  assert.equal(groupAgent.muted, false);
  assert.deepEqual(groupAgent.memberIds, ['bot-a', 'bot-b']);
  assert.equal(groupAgent.activeGroupMemberId, 'bot-a');

  // Verify setGroupMembers and startFreshConversation RPC wiring
  const groupRpcCalls = [];
  const groupRpcApi = attachmentApi({
    async rpc(method, body) {
      groupRpcCalls.push([method, body]);
      return { ok: true };
    }
  });
  assert.equal(await groupRpcApi.setGroupMembers('group-1', ['bot-a', 'bot-b', 'bot-a']), true);
  assert.equal(await groupRpcApi.startFreshConversation('group-1'), true);
  assert.deepEqual(groupRpcCalls, [
    ['setGroupMembers', { id: 'group-1', memberAgentIds: ['bot-a', 'bot-b'] }],
    ['startFreshConversation', { id: 'group-1' }]
  ]);
});

test('refreshExtensionState evicts cross-process preference cache and downloadChunks preserves Office filename extension when Host chunk name is extensionless', async t => {
  const directory = mkdtempSync(join(tmpdir(), 'rok-ext-refresh-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const context = { filesDir: directory, cacheDir: directory, getApplicationContext() { return this; } };
  const api = new RokCore();
  let currentStyle = 'chassis';
  let evictedCount = 0;
  const prevRemoveSync = preferences.removePreferencesFromCacheSync;
  const prevGetPref = preferences.getPreferences;
  t.after(() => {
    preferences.removePreferencesFromCacheSync = prevRemoveSync;
    preferences.getPreferences = prevGetPref;
  });
  preferences.removePreferencesFromCacheSync = (_ctx, name) => {
    if (name === 'rokbot_native_v1') evictedCount += 1;
  };
  preferences.getPreferences = async () => ({
    async get(key, fallback) {
      if (key === 'appSettings') return JSON.stringify({ avatarStyle: currentStyle, themeMode: 'dark', language: 'zh' });
      if (key === 'clientDeviceId') return 'harmony-test-device';
      return fallback;
    },
    async put() {},
    async delete() {},
    async flush() {}
  });
  t.mock.method(api.secure, 'init', async () => { api.secure.pref = await preferences.getPreferences(); });
  t.mock.method(api.secure, 'loadConnection', async () => ({ serverUrl: 'http://127.0.0.1:18080', token: 'tok-1', deviceId: 'dev-1' }));

  await api.initExtension(context);
  assert.equal((await api.loadAppSettings()).avatarStyle, 'chassis');
  currentStyle = 'visor';
  await api.refreshExtensionState(context);
  assert.ok(evictedCount >= 1);
  assert.equal((await api.loadAppSettings()).avatarStyle, 'visor');

  // Extensionless managed chunk resolvedName must not strip .docx extension from caller file name
  const dlApi = attachmentApi({
    async rpc(method) {
      assert.equal(method, 'readAttachmentChunk');
      return {
        totalSize: 4,
        bytesBase64: Buffer.from([0x50, 0x4B, 0x03, 0x04]).toString('base64'),
        resolvedName: '9f8e7d6c5b4a',
        mime: ''
      };
    }
  });
  dlApi.configurePaths(directory, dlApi.mediaCacheDir);
  dlApi.workspace.configurePaths(directory, directory);
  const stagedDocx = await dlApi.downloadMessageAttachmentToTemp('agent-1', {
    name: 'DYE 系列设定集.docx',
    path: '/data/runtime/host-data/agents/a1111111-1111-1111-1111-111111111111/attachments/9f8e7d6c5b4a',
    mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    sizeBytes: 4,
    url: '',
    localUri: ''
  });
  t.after(() => rmSync(stagedDocx, { force: true }));
  assert.ok(stagedDocx.endsWith('.docx'), `Expected staged file to keep .docx extension, got ${stagedDocx}`);
});

function vaultRecord(deviceId, origin = 'https://paired.example') {
  return { serverUrl: origin, displayServer: origin, token: 'secret-token-' + deviceId, deviceId, clientDeviceId: 'install',
    tailcat: false, tailcatPort: 0, tailcatTarget: '', allowInsecure: false };
}

function memoryVault(storage) {
  const disk = new Map();
  storage.read = async key => disk.get(key) ?? '';
  storage.write = async (key, value) => { if (value) disk.set(key, value); else disk.delete(key); };
  return disk;
}

test('vault identities are stable across routes and credential rotation; index is bounded, ordered and secret-free', () => {
  const { deriveAccountId, upsertAccountItem, markActiveAccount, removeAccountItem } = har;
  const first = vaultRecord('devA'), second = vaultRecord('devB');
  const firstId = deriveAccountId(first), secondId = deriveAccountId(second);
  assert.match(firstId, /^acct_[a-f0-9]{8}$/); assert.notEqual(firstId, secondId);
  assert.equal(deriveAccountId({ ...first, token: 'rotated', serverUrl: 'http://127.0.0.1:8000' }), firstId);
  assert.equal(deriveAccountId({ ...first, displayServer: '', publicServerUrl: first.displayServer, serverUrl: 'different' }), firstId);
  assert.equal(deriveAccountId({ ...first, deviceId: '', token: '123456789012aa' }), deriveAccountId({ ...first, deviceId: '', token: '123456789012bb' }));
  assert.notEqual(deriveAccountId({ ...first, deviceId: '', token: 'a' }), deriveAccountId({ ...first, deviceId: '', token: 'b' }));
  assert.equal(deriveAccountId({ ...first, token: '' }), '');
  let index = upsertAccountItem([], first, 10);
  index[0].hostName = 'Home'; index = upsertAccountItem(index, second, 20);
  assert.deepEqual(index.map(item => item.accountId), [secondId, firstId]);
  index = upsertAccountItem(index, first, 20);
  assert.deepEqual(markActiveAccount(index, firstId).map(item => [item.accountId, item.isActive]), [[firstId, true], [secondId, false]]);
  assert.deepEqual(index.map(item => item.isActive), [false, false]); assert.equal(index[0].hostName, 'Home');
  assert.deepEqual(removeAccountItem(index, firstId).map(item => item.accountId), [secondId]);
  for (let number = 0; number < 20; number++) index = upsertAccountItem(index, vaultRecord('extra' + number), 30 + number);
  assert.equal(index.length, 16); assert.deepEqual(index.map(item => item.lastActiveAtMs), Array.from({ length: 16 }, (_, idx) => 49 - idx));
  assert.doesNotMatch(JSON.stringify(index), /secret-token/);
});

test('legacy pairing is backfilled once; vault evictions delete credentials and sidebar caches', async () => {
  const secure = new SecureStorage(), disk = memoryVault(secure);
  const legacy = vaultRecord('legacy'), id = har.deriveAccountId(legacy);
  disk.set('connection', JSON.stringify(legacy)); await secure.loadConnection();
  assert.equal(JSON.parse(disk.get('acct_rec_' + id)).token, legacy.token);
  const index = disk.get('saved_accounts_v1'); await secure.loadConnection(); assert.equal(disk.get('saved_accounts_v1'), index);
  disk.set('sidebar_sections_' + id, '[]');
  await Promise.all(Array.from({ length: 16 }, (_, number) => secure.saveConnection(vaultRecord(String(number)))));
  assert.equal((await secure.listSavedAccounts('')).length, 16);
  assert.equal(disk.has('acct_rec_' + id), false); assert.equal(disk.has('sidebar_sections_' + id), false);
});

test('account lifecycle preserves other credentials, scopes offline sidebar data, and revokes only the requested account', async t => {
  const api = new RokCore(), disk = memoryVault(api.secure), a = vaultRecord('a'), b = vaultRecord('b');
  const aId = har.deriveAccountId(a), bId = har.deriveAccountId(b);
  t.mock.method(api.session.tunnel, 'stop', () => {});
  let offline = false;
  const sections = [{ id: 's', name: 'Mine', collapsed: true, agentIds: ['private-bot'] }];
  const rpc = t.mock.method(api.http, 'rpc', async method => {
    if (offline) throw Error('offline'); return method === 'getHostSettings' ? { sidebarSections: sections } : {};
  });
  t.mock.method(api.http, 'json', async path => path === '/local/profile' ? { displayName: 'Alice' } :
    { hostName: 'Home', userId: 'u1', role: 'member', permissions: { maxBots: 3 }, modelPolicy: { allowedProfileIds: ['m'] }, reload: { status: 'applied' } });
  await api.saveConnection(a); const scopeA = api.local.scope;
  const status = await api.getLocalStatus(); await api.getUserProfile();
  assert.equal(status.permissions.maxBots, 3); assert.deepEqual(status.modelPolicy.allowedProfileIds, ['m']); assert.equal(status.reload.status, 'applied');
  assert.deepEqual(await api.getSidebarSections(), sections); assert.equal(await api.saveSidebarSections(sections), true);
  assert.deepEqual(rpc.mock.calls[1].arguments, ['setHostSettings', { sidebarSections: sections }]);
  await api.prepareAddNewAccount(); assert.equal((await api.loadConnection()).token, '');
  assert.deepEqual((await api.listSavedAccounts()).map(item => [item.accountId, item.hostName, item.userName, item.userId, item.role, item.isActive]),
    [[aId, 'Home', 'Alice', 'u1', 'member', false]]);
  await api.saveConnection(b); assert.notEqual(api.local.scope, scopeA);
  offline = true; assert.deepEqual(await api.getSidebarSections(), []); assert.equal(await api.saveSidebarSections([]), false);
  assert.equal((await api.switchSavedAccount(aId)).token, a.token); assert.equal(api.local.scope, scopeA);
  assert.deepEqual(await api.getSidebarSections(), sections);
  assert.deepEqual((await api.listSavedAccounts()).map(item => [item.accountId, item.isActive]), [[aId, true], [bId, false]]);
  assert.equal(await api.switchSavedAccount('acct_00000000'), null);
  const revocations = [];
  t.mock.method(HostHttp.prototype, 'json', async function(path, method, body, timeout) {
    revocations.push([await this.endpoint(), path, method, timeout]); throw Error('unreachable');
  });
  await api.switchSavedAccount(bId);
  assert.equal(await api.removeSavedAccount(aId, true), true); assert.equal(api.session.record.token, b.token);
  assert.deepEqual(revocations, [[{ origin: a.serverUrl, token: a.token, insecure: false }, '/local/device/revoke', 'POST', 6000]]);
  assert.equal(disk.has('acct_rec_' + aId), false); assert.equal(disk.has('sidebar_sections_' + aId), false);
  await api.saveConnection(a); assert.equal(await api.removeSavedAccount(aId, false), true);
  assert.equal(api.session.record.token, b.token); assert.equal((await api.loadConnection()).token, b.token);
  await api.saveConnection(a); await api.disconnectAndRevoke(false);
  assert.equal((await api.loadConnection()).token, ''); assert.equal(disk.has('acct_rec_' + aId), false);
  assert.deepEqual((await api.listSavedAccounts()).map(item => [item.accountId, item.isActive]), [[bId, false]]);
  await api.switchSavedAccount(bId); await api.removeSavedAccount(bId, false);
  assert.deepEqual(await api.listSavedAccounts(), []); assert.equal(api.session.record.token, ''); assert.equal(api.session.record.clientDeviceId, 'install');
});

test('late sidebar and profile replies cannot populate a different member’s cache or vault metadata', async t => {
  const api = new RokCore(), disk = memoryVault(api.secure);
  t.mock.method(api.session.tunnel, 'stop', () => {});
  await api.saveConnection(vaultRecord('firstMember'));
  const sidebarReply = Promise.withResolvers(), profileReply = Promise.withResolvers();
  t.mock.method(api.http, 'rpc', () => sidebarReply.promise);
  t.mock.method(api.http, 'json', () => profileReply.promise);
  const sidebar = api.getSidebarSections(), profile = api.getUserProfile();
  await api.saveConnection(vaultRecord('secondMember'));
  sidebarReply.resolve({ sidebarSections: [{ id: 'private', name: 'Private' }] }); profileReply.resolve({ displayName: 'First' });
  await profile; assert.deepEqual(await sidebar, []);
  const second = (await api.listSavedAccounts()).find(item => item.isActive);
  assert.equal(second.userName, ''); assert.equal(disk.has('sidebar_sections_' + second.accountId), false);
});

test('optional Tailcat links normalize keys and validated links without accepting other origins or invalid ports', () => {
  const key = 'tcABCDEFGHIJKLMNOPQRSTUVWXYZ123456';
  assert.equal(har.normalizeOptionalTailcatLink(' ' + key + ' '), `tailcat://connect/${key}?port=8000`);
  for (const port of [8000, 443, 65535]) {
    const link = `tailcat://connect/${key}?port=${port}`; assert.equal(har.normalizeOptionalTailcatLink(link), link);
  }
  for (const bad of ['', 'https://public.example', 'tc', 'user@tcpeer', 'tcpeer/else', 'tailcat://other/tckey',
    'tailcat://connect/key?port=1', 'tailcat://connect/tcpeer?port=0', 'tailcat://connect/tcpeer?port=65536', 'tailcat://connect/tcpeer?port=80&port=443']) {
    assert.equal(har.normalizeOptionalTailcatLink(bad), '', bad);
  }
});

test('public pairing discovers Tailcat from pair or status; direct and Tailcat-only records retain the right fallback', async t => {
  const publicUrl = 'https://host.example', key = 'tcABCDEFGHIJKLMNOPQRSTUVWXYZ123456', link = `tailcat://connect/${key}?port=8000`;
  const storage = new SecureStorage(); memoryVault(storage);
  const tunnel = { prepare: async display => display.startsWith('tailcat:') ? 'http://127.0.0.1:9000' : display,
    pendingIdentity: () => '', ensureIdentity: t.mock.fn(async () => '{}'), rollback() {}, commit() {} };
  const pairer = new HostPairer(storage, tunnel);
  let pairLink, statusLink;
  t.mock.method(HostHttp.prototype, 'json', async path => path === '/connect/pair' ? { token: 'paired', tailcatLink: pairLink } :
    { connected: true, tailcat: { ready: true, enabled: true, link: statusLink } });
  for (const [source, fromPair, fromStatus, expected] of [[publicUrl, key, null, link], [publicUrl, '', link, link],
    [publicUrl, '', null, ''], [link, '', null, link]]) {
    pairLink = fromPair; statusLink = fromStatus;
    const result = await pairer.pair(source, 'key', false, '', false); assert.equal(result.ok, true, result.error);
    const record = await storage.loadConnection();
    assert.deepEqual([record.publicServerUrl, record.tailcatLink, record.preferTailcat, record.tailcat, record.activeRouteKind, record.tailcatTarget, record.tailcatPort],
      [source === link ? '' : publicUrl, expected, true, !!expected, expected ? 'tailcat' : 'direct', expected ? key : '', expected ? 8000 : 0]);
  }
});

test('dual-route ensure enforces its initial deadline, shares the attempt, and promotes the still-running tunnel when ready', async t => {
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 10000 });
  const api = new RokCore(), tunnel = api.session.tunnel, record = { ...vaultRecord('route'), publicServerUrl: 'https://public.example',
    tailcatLink: 'tailcat://connect/tcPeer?port=8000', preferTailcat: true };
  const loopback = 'http://127.0.0.1:9001', opens = []; let state = 'connecting', fail = false;
  t.mock.method(tunnel, 'ensureIdentity', async () => '{}');
  t.mock.method(tunnel, 'open', link => { opens.push(link); if (fail) throw Error('native unavailable'); return { url: loopback, handle: 1, identity: '{}' }; });
  Object.assign(nativeBridge, { tailcatStatus: () => JSON.stringify({ listening: true, localURL: loopback, state }), tailcatStop() {}, vncBridgeStop() {} });
  t.after(() => { for (const key of ['tailcatStatus', 'tailcatStop', 'vncBridgeStop']) delete nativeBridge[key]; });
  const pending = Promise.all([tunnel.ensure(record), tunnel.ensure(record)]);
  await new Promise(setImmediate); t.mock.timers.tick(3500);
  assert.deepEqual(await pending, [record.publicServerUrl, record.publicServerUrl]); assert.equal(opens.length, 1);
  assert.equal(tunnel.status().routeKind, 'public-fallback'); assert.equal(tunnel.status().fallbackActive, true);
  assert.equal(tunnel.status().publicOrigin, record.publicServerUrl);
  state = 'ready'; assert.equal(await tunnel.ensure(record), loopback); assert.equal(tunnel.status().routeKind, 'tailcat'); assert.equal(tunnel.status().fallbackActive, false);
  memoryVault(api.secure); api.activate(record);
  const reconnect = t.mock.method(api, 'reconnectRealtimeStreams', () => {});
  const direct = await api.setPreferTailcat(false); assert.equal(direct.activeRouteKind, 'direct'); assert.equal(await api.ensureTransportReady(), record.publicServerUrl);
  assert.equal(tunnel.status().fallbackActive, false); assert.equal((await api.loadConnection()).preferTailcat, false);
  fail = true; const fallback = await api.setPreferTailcat(true); assert.equal(fallback.activeRouteKind, 'public-fallback');
  assert.equal(await api.ensureTransportReady(), record.publicServerUrl); assert.equal(opens.length, 2);
  fail = false; t.mock.timers.tick(500); assert.equal(await api.ensureTransportReady(), loopback); assert.equal(opens.length, 3);
  assert.deepEqual(reconnect.mock.calls.map(call => call.arguments), [[0], [0]]);
  tunnel.stop(); fail = true;
  await assert.rejects(tunnel.ensure({ ...record, publicServerUrl: '', serverUrl: loopback, preferTailcat: false }), /native unavailable/);
});

test('tenant policies distinguish admin overrides from member defaults and preserve allowed model lists', () => {
  const enabled = { virtualComputer: true, createBots: true, maxBots: 0, automations: true, voice: true, sharing: true, allowModelSwitch: true };
  const restricted = { virtualComputer: false, createBots: false, maxBots: 3, automations: false, voice: false, sharing: false, allowModelSwitch: false };
  assert.deepEqual(har.parseUserGranularPermissions({}, false), { ...enabled, allowModelSwitch: false });
  assert.deepEqual(har.parseUserGranularPermissions(restricted, false), restricted);
  assert.deepEqual(har.parseUserGranularPermissions(restricted, true), enabled);
  for (const value of [null, -2, 'bad']) assert.equal(har.parseUserGranularPermissions({ maxBots: value }, false).maxBots, 0);
  assert.equal(har.parseUserGranularPermissions({ allowModelSwitch: true }, false).allowModelSwitch, true);
  assert.deepEqual(har.parseUserModelPolicy({ effort: '' }), { profileId: '', effort: 'default', allowedProfileIds: [] });
  assert.deepEqual(har.parseUserModelPolicy({ profileId: 'p', effort: 'high', allowedProfileIds: ['p', null, 'q'] }),
    { profileId: 'p', effort: 'high', allowedProfileIds: ['p', 'q'] });
});

test('model GET, save and forced reload preserve reload status; force accepts 202 and classifies 403', async t => {
  const reload = { status: 'waiting', runningTurns: 2, forceable: true, forceRequestedAt: '2026-12-07T01:02:03Z', revision: 'rev1' };
  assert.deepEqual(har.parseModelReloadStatus(reload), reload);
  assert.deepEqual(har.parseModelReloadStatus({ runningTurns: -1 }), { status: '', runningTurns: 0, forceable: false, forceRequestedAt: '', revision: '' });
  let code = 202, message = ''; const requests = [];
  mockTransport(t, () => ({ async request(url, options) {
    requests.push([url, options]); return { responseCode: code, result: JSON.stringify(code === 403 ? { error: message } : { config: {}, reload }) };
  } }));
  const api = new RokCore(); api.activate(vaultRecord('admin'));
  const state = await api.getModelConfig(); assert.deepEqual(state.reload, reload);
  assert.deepEqual((await api.saveModelConfig(state, 'pw')).reload, reload);
  const result = await api.forceReloadModelConfig('pw'); assert.equal(result.ok, true); assert.deepEqual(result.reload, reload);
  const [url, options] = requests.at(-1); assert.ok(url.endsWith('/local/model/reload/force'));
  assert.deepEqual([options.method, options.header['X-RokBot-Admin-Password'], options.extraData, options.readTimeout], ['POST', 'pw', '{}', 30000]);
  code = 403;
  for (message of ['Admin password required', 'Forbidden for member']) {
    const rejected = await api.forceReloadModelConfig(); assert.equal(rejected.ok, false);
    assert.equal(rejected.requiresAdminPassword, message.startsWith('Admin')); assert.equal(rejected.forbiddenForMember, !rejected.requiresAdminPassword);
  }
});

test('sidebar and usage parsers retain typed per-member sections, TTFT and throughput at every report level', () => {
  assert.deepEqual(har.parseSidebarSections([null, { id: 's', name: 'Mine', collapsed: true, agentIds: ['b', 2] }, {}]),
    [{ id: 's', name: 'Mine', collapsed: true, agentIds: ['b'] }, { id: '', name: '', collapsed: false, agentIds: [] }]);
  const metrics = { avgTtftMs: 123, p50TtftMs: 82, outputTokensPerSec: 7.5 };
  const totals = { ...metrics, requests: 4, input: 10, output: 3, cost: 2 };
  const result = har.parseUsageDashboardPayload({ totals, buckets: [{ start: 'day', ...metrics, avgTtftMs: '42' }], dimensions: {
    model: [{ key: 'm', avgTtftMs: 12, outputTokensPerSec: 3.2 }], agent: [{ key: 'a', avgTtftMs: 19, outputTokensPerSec: 5.1 }] } }, '7d');
  assert.deepEqual([result.period, result.totalRequests, result.totalInputTokens, result.totalOutputTokens, result.totalCostUsd, result.avgTtftMs, result.p50TtftMs, result.outputTokensPerSec],
    ['7d', 4, 10, 3, 2, 123, 82, 7.5]);
  assert.deepEqual([result.dailySeries[0], result.byModel[0], result.byAgent[0]].map(row => [row.avgTtftMs, row.outputTokensPerSec]), [[42, 7.5], [12, 3.2], [19, 5.1]]);
  assert.equal(har.parseUsageDashboardPayload(totals, 'all').p50TtftMs, 82);
  assert.deepEqual(har.parseUsageDashboardPayload({}, '30d').dailySeries, []);
});

test('reactions keep valid wire order, survive transcript windows, clones and shared-array SSE updates', async () => {
  const raw = [null, 'bad', {}, { emoji: '  ' }, { emoji: 2 }, { emoji: ' 🔥 ', by: ' bot ' }, { emoji: '🔥', by: 'user' }, { emoji: '❤️' }];
  const reactions = [{ emoji: '🔥', by: 'bot' }, { emoji: '🔥', by: 'user' }, { emoji: '❤️', by: '' }];
  for (const invalid of [null, {}, undefined]) assert.deepEqual(har.parseTranscriptReactions(invalid), []);
  assert.deepEqual(har.parseTranscriptReactions(raw), reactions);
  const entry = { id: 'msg', type: 'send-message', text: 'hello', reactions: raw };
  const window = transcriptPage({ entries: [{ seq: 1, entry }] }, 'bot', '');
  const cached = har.cloneTranscriptEntry(window.entries[0]);
  cached.reactions[0].emoji = '👍'; cached.reactions.pop();
  assert.deepEqual(window.entries[0].reactions, reactions);
  const api = attachmentApi({});
  const { ArkTSUtils } = await import('kit:@kit.ArkTS');
  for (const type of ['snapshot', 'appended', 'updated']) {
    const event = frame('transcript', { type, entries: [entry], entry });
    event.parsed = ArkTSUtils.ASON.parse(event.rawJson);
    const delta = api.parseRealtimeFrame(event);
    assert.equal(delta.kind, 'transcript_' + type);
    assert.deepEqual((delta.entry ?? delta.entries[0]).reactions, reactions);
  }
  const update = extra => api.parseRealtimeFrame(frame('transcript', { type: 'updated', entry: { id: 'msg', ...extra } })).entry;
  assert.equal(update({ text: 'updated text' }).reactions, undefined);
  assert.deepEqual(update({ reactions: [] }).reactions, []);
  assert.deepEqual(update({ reactions: [{ emoji: '👍' }] }).reactions, [{ emoji: '👍', by: '' }]);
});

test('cooldown distinguishes provider markers from unrelated 503s and extracts nested retry metadata', () => {
  const no = { isCooling: false, retryAfterSeconds: 0, retryAt: '' };
  for (const invalid of [null, undefined, {}, { error: '503 unavailable', isCooling: 'true' }]) assert.deepEqual(har.detectInstaboxCooldown(invalid), no);
  for (const signal of [{ code: 'E_INSTABOX_MACHINE_COOLDOWN' }, { isCooling: true }, { reason: '机器冷却中' },
    { lastError: 'Machine_Cooldown' }, { error: 'Box: E_INSTABOX_MACHINE_COOLDOWN' }]) {
    const boxStatus = { detail: { ...signal, retryAfterSeconds: '32.7', retryAt: '2026-12-07T12:00:00Z' } };
    const expected = { isCooling: true, retryAfterSeconds: 32, retryAt: '2026-12-07T12:00:00Z' };
    assert.deepEqual(har.detectInstaboxCooldown({ boxStatus }), expected);
    const status = attachmentApi({}).parseRealtimeFrame(frame('forever-box', { boxStatus })).boxStatus;
    for (const [key, value] of Object.entries(expected)) assert.equal(status[key], value);
  }
  for (const bad of [-4, 'bad', Infinity, null]) assert.equal(har.detectInstaboxCooldown({ retryAfterSeconds: bad }).retryAfterSeconds, 0);
});

test('box catalog distinguishes explicit, none and inherited bindings and supports hosts without registries', () => {
  const unavailable = { available: false, defaultBoxId: '', boundExecutionBoxId: 'default', boxes: [] };
  for (const raw of [null, undefined, {}, { available: false, boxes: [] }]) assert.deepEqual(har.parseExecutionBoxesState(raw, null, 'a'), unavailable);
  const catalog = { defaultBoxId: 'cloud', boxes: [null, {}, { id: 'cloud', name: 'Cloud', kind: 'instabox', status: 'unavailable',
    lastError: '冷却中', detail: { retryAfterSeconds: 7, retryAt: 'later' } }], bindings: { a: 'work' } };
  const state = har.parseExecutionBoxesState(catalog, { mode: 'unavailable', binding: 'offline', box: null }, 'a');
  assert.deepEqual(state, { available: true, defaultBoxId: 'cloud', boundExecutionBoxId: 'offline', boxes: [{ id: 'cloud',
    name: 'Cloud', kind: 'instabox', status: 'unavailable', isDefault: true, isCooling: true, retryAfterSeconds: 7, retryAt: 'later', lastError: '冷却中' }] });
  for (const [bot, agent, binding] of [[{ mode: 'none' }, 'a', 'none'], [{ binding: 'default' }, 'a', 'default'],
    [null, 'a', 'work'], [null, 'b', 'default'], [null, '', 'default']]) {
    assert.equal(har.parseExecutionBoxesState(catalog, bot, agent).boundExecutionBoxId, binding);
  }
});

test('structured HTTP cooldown errors retain retry timing without mislabeling a generic 503', async t => {
  const api = new RokCore(); api.activate(vaultRecord('boxes'));
  let detail = { code: 'E_INSTABOX_MACHINE_COOLDOWN', retryAfterSeconds: 15, retryAt: 'later' };
  mockTransport(t, () => ({ async request() {
    return { responseCode: 503, result: JSON.stringify({ error: 'not ready', detail }) };
  } }));
  const cooling = await api.getForeverBoxViewer('bot', true);
  assert.deepEqual([cooling.isCooling, cooling.retryAfterSeconds, cooling.retryAt, cooling.httpCode], [true, 15, 'later', 503]);
  detail = {};
  const unavailable = await api.getForeverBoxViewer('bot', true);
  assert.deepEqual([unavailable.isCooling, unavailable.retryAfterSeconds, unavailable.retryAt, unavailable.httpCode], [false, 0, '', 503]);
});

test('audit accepts wrapped or direct records, skips malformed lines and keeps stable fallback ids', () => {
  const at = '2026-01-01T00:00:00Z';
  const rows = [null, { malformed: true }, { atMs: 0, at, requestId: 'req', agentId: 'agent', surface: 'chat', tool: 'read',
    target: 'doc', decision: 'grant', mode: 'rule', ruleId: 'r', applied: true }, { at, decision: 'held_for_user' }, { at: 'bad', decision: 'denied' }];
  const items = har.parseAutoApproveAuditList({ records: rows });
  assert.deepEqual(items, har.parseAutoApproveAuditList(rows));
  assert.equal(items.length, 3);
  assert.deepEqual(items[0], { id: 'req', atMs: 0, agentId: 'agent', surface: 'chat', tool: 'read', target: 'doc', decision: 'approved',
    mode: 'rule', ruleId: 'r', applied: true });
  assert.deepEqual(items[1], { id: `audit-${Date.parse(at)}-3`, atMs: Date.parse(at), agentId: '', surface: '', tool: '', target: '',
    decision: 'log', mode: '', ruleId: '', applied: false });
  assert.equal(items[2].id, 'audit-0-4'); assert.equal(items[2].decision, 'denied');
  for (const invalid of [null, undefined, { records: {} }]) assert.deepEqual(har.parseAutoApproveAuditList(invalid), []);
});

test('core reads and mutates encoded bot binding routes, refreshes state, and handles unsupported hosts', async () => {
  const api = new RokCore(), calls = [], id = 'bot/甲', path = '/local/bots/bot%2F%E7%94%B2/box';
  let binding = 'default';
  api.http.json = async (url, method = 'GET', body) => {
    calls.push([url, method, body]);
    if (url === '/local/boxes') return { boxes: [] };
    assert.equal(url, path);
    if (method !== 'GET') binding = body?.executionBoxId ?? 'default';
    return { binding };
  };
  assert.equal((await api.getExecutionBoxesState('')).available, true);
  assert.deepEqual(calls.splice(0), [['/local/boxes', 'GET', undefined]]);
  for (const target of ['work', 'none', 'default', '']) {
    const inherits = !target || target === 'default';
    assert.equal((await api.setBotExecutionBox(id, target)).boundExecutionBoxId, inherits ? 'default' : target);
    assert.deepEqual(calls.splice(0), [[path, inherits ? 'DELETE' : 'PUT', inherits ? undefined : { executionBoxId: target }],
      ['/local/boxes', 'GET', undefined], [path, 'GET', undefined]]);
  }
  for (const unsupported of ['/local/boxes', path]) {
    api.http.json = async url => { if (url === unsupported) throw new HostError(404, 'unsupported'); return { boxes: [] }; };
    assert.deepEqual(await api.getExecutionBoxesState(id), { available: false, boxes: [], boundExecutionBoxId: 'default', defaultBoxId: '' });
  }
  api.http.json = async () => { throw new HostError(403, 'forbidden'); };
  await assert.rejects(api.setBotExecutionBox(id, 'work'), /forbidden/);
});

test('audit reads clamp limit and degrade to empty on denied, missing or offline routes', async () => {
  const api = new RokCore(), paths = [];
  api.http.json = async path => { paths.push(path); return { records: [{ requestId: 'ok' }] }; };
  for (const [input, expected] of [[0, 1], [501, 500], [2.8, 2], [NaN, 100]]) {
    assert.equal((await api.listAutoApproveAudit(input))[0].id, 'ok');
    assert.equal(paths.pop(), `/local/auto-approve-audit?limit=${expected}`);
  }
  for (const failure of [new HostError(403, 'member'), new HostError(404, 'old host'), new Error('offline')]) {
    api.http.json = async () => { throw failure; };
    assert.deepEqual(await api.listAutoApproveAudit(30), []);
  }
});

test('speed math uses decimal Mbps, mean RTT and mean successive RTT difference', () => {
  assert.equal(har.computeSpeedMbps(1048576, 500), 16.777216);
  for (const [bytes, ms] of [[0, 1], [10, 0], [-1, 2], [2, -1], [NaN, 2], [2, Infinity]]) assert.equal(har.computeSpeedMbps(bytes, ms), 0);
  assert.deepEqual(har.computePingStats([]), { pingMs: 0, jitterMs: 0 });
  assert.deepEqual(har.computePingStats([9]), { pingMs: 9, jitterMs: 0 });
  assert.deepEqual(har.computePingStats([10, NaN, 20, -1, 15]), { pingMs: 15, jitterMs: 7.5 });
});

test('speedtest uses four probes, actual binary lengths, tiled random bytes, and immutable progress snapshots', async t => {
  const api = new RokCore(); api.activate(vaultRecord('probe'));
  const crypto = (await import('kit:@kit.CryptoArchitectureKit')).cryptoFramework;
  const tile = Uint8Array.from({ length: 4096 }, (_, index) => (index + (index >>> 8)) & 255);
  let randomCalls = 0, now = 1000, probes = 0, serverMs = 100, route = 'direct';
  crypto.createRandom = () => ({ generateRandomSync(size) { assert.equal(size, 4096); randomCalls++; return { data: tile }; } });
  t.after(() => delete crypto.createRandom);
  t.mock.method(Date, 'now', () => now);
  t.mock.method(api.session.tunnel, 'routeKind', () => route);
  mockTransport(t, () => ({ async request(url, options) {
    const path = url.slice('https://paired.example'.length);
    assert.equal(options.header.Authorization, 'Bearer secret-token-probe');
    if (path === '/local/speedtest/ping') {
      assert.equal(options.method, 'GET'); now += 10 * ++probes; return { responseCode: 200, result: '{}' };
    }
    assert.equal(probes, 4);
    if (path === '/local/speedtest/download?bytes=2097152') {
      assert.equal(options.method, 'GET'); now += 100; return { responseCode: 200, result: new ArrayBuffer(2000000) };
    }
    assert.equal(path, '/local/speedtest/upload'); assert.equal(options.method, 'POST');
    assert.equal(options.header['Content-Type'], 'application/octet-stream');
    assert.ok(options.extraData instanceof ArrayBuffer); assert.equal(options.extraData.byteLength, 1048576);
    const bytes = new Uint8Array(options.extraData);
    for (let offset = 0; offset < bytes.length; offset += tile.length) assert.deepEqual(bytes.subarray(offset, offset + tile.length), tile);
    now += 200; return { responseCode: 200, result: JSON.stringify({ bytes: 1000000, ms: serverMs }) };
  } }));
  for (const label of ['direct', 'tailcat', 'public-fallback']) {
    route = label; probes = 0; serverMs = label === 'direct' ? 100 : 0;
    const states = [], result = await api.runConnectionSpeedtest(state => states.push(state));
    assert.deepEqual(states.map(state => [state.phase, state.progressPercent]), [['ping', 10], ['ping', 15], ['ping', 20], ['ping', 25], ['ping', 30],
      ['download', 40], ['download', 70], ['upload', 75], ['upload', 95], ['done', 100]]);
    assert.deepEqual(result, { phase: 'done', progressPercent: 100, pingMs: 25, jitterMs: 10, downloadMbps: 160,
      uploadMbps: serverMs > 0 ? 80 : 40, routeLabel: label, testedAtMs: now, error: '' });
    assert.deepEqual(states.at(-1), result); assert.equal(states[0].downloadMbps, 0);
  }
  assert.equal(randomCalls, 3);
  api.http.json = async () => { throw new HostError(429, 'too many probes'); };
  await assert.rejects(api.runConnectionSpeedtest(), /too many probes/);
  assert.equal(randomCalls, 3);
});

test('runs (Host 1.2.0): snapshots parse run/recentRuns only when sent, and history is asked for with ?history=1', async () => {
  const api = new RokCore(), calls = [];
  const run = { runId: 'run_1', source: 'routine', routineId: 'a7', routineName: 'Digest', title: 'Digest', startedAtMs: 10,
    state: 'running', plan: { steps: [{ title: 'Read', status: 'completed' }, { title: 'Write', status: 'in_progress' }, null], updatedAtMs: 11 } };
  const base = { agentId: 'bot', name: 'Bot', isRunning: true, tasks: [], workers: [], activity: [] };
  let reply = { snapshot: base };
  api.http.json = async (...args) => { calls.push(args); return reply; };
  const legacy = await api.getAgentTaskProgress('bot');
  assert.equal('run' in legacy, false, 'an older Host leaves run out, so the client stays on the old path');
  reply = { snapshot: { ...base, run: null } };
  assert.equal((await api.getAgentTaskProgress('bot')).run, null, 'run: null means the Host has runs but none yet');
  reply = { snapshot: { ...base, run, recentRuns: [{ ...run, runId: 'old', state: 'ended', outcome: 'incomplete', endedAtMs: 9 }, { title: 'no id' }] } };
  const snap = await api.getAgentTaskProgress('bot', true);
  assert.deepEqual(snap.run, { runId: 'run_1', source: 'routine', routineId: 'a7', routineName: 'Digest', title: 'Digest',
    startedAtMs: 10, endedAtMs: 0, state: 'running', outcome: '',
    steps: [{ title: 'Read', status: 'completed' }, { title: 'Write', status: 'in_progress' }] });
  assert.deepEqual(snap.recentRuns.map(r => [r.runId, r.state, r.outcome]), [['old', 'ended', 'incomplete']]);
  assert.deepEqual(calls.map(c => c[0]), ['/local/tasks/bot', '/local/tasks/bot', '/local/tasks/bot?history=1']);
  assert.equal(har.parseRun(null), null);
  assert.equal(har.runStepsDone(snap.run), 1);
});

test('run capsule follows the run as recorded: no guessing, routine source kept, endings only when the Store says so', () => {
  const base = { agentId: 'bot', name: 'Bot', isRunning: true, tasks: [], activity: [],
    workers: [{ kind: 'turn', status: 'running' }, { kind: 'subagent', workId: 's', status: 'running' }],
    activeProgress: { summary: 'Checking logs · web_search', phase: 'working', done: 0, total: 0, open: 0, blocked: 0, runningWorkers: 1 } };
  const run = (delta) => ({ runId: 'r', source: 'user', routineId: '', routineName: '', title: 'T', startedAtMs: 1, endedAtMs: 0,
    state: 'running', outcome: '', steps: [], ...delta });
  const steps = [{ title: '**Read**', status: 'completed' }, { title: 'Write', status: 'in_progress' }, { title: 'Ship', status: 'pending' }];
  const cap = (r, shown = false) => har.computeRunCapsuleSummary({ ...base, run: r }, shown, false);

  assert.deepEqual(cap(run({ steps })), { visible: true, ratioText: '1/3', headline: 'Write', phase: 'working', openCount: 2,
    doneCount: 1, totalCount: 3, blockedCount: 0, runningWorkerCount: 1, source: 'user' });
  // No plan: the Host's activity line, with the tool-name suffix stripped.
  assert.equal(cap(run()).headline, 'Checking logs');
  assert.equal(cap(run()).ratioText, '');
  assert.equal(cap(run({ steps, state: 'background' })).phase, 'background');
  assert.equal(cap(run({ steps, state: 'needs_input' })).phase, 'blocked');
  assert.equal(cap(run({ steps, state: 'needs_input' })).blockedCount, 1);
  // Ended: shown only while the Store holds it, with the Host's outcome; steps are never ticked off.
  const ended = run({ steps, state: 'ended', outcome: 'incomplete', endedAtMs: 5 });
  assert.equal(cap(ended).visible, false);
  assert.deepEqual([cap(ended, true).phase, cap(ended, true).ratioText], ['incomplete', '1/3']);
  assert.equal(cap(run({ state: 'ended', outcome: 'completed' }), true).phase, 'done');
  assert.equal(cap(run({ state: 'ended', outcome: 'interrupted' }), true).phase, 'interrupted');
  assert.equal(cap(run({ state: 'ended', outcome: 'failed' }), true).phase, 'failed');
  assert.equal(cap(run({ source: 'routine', steps })).source, 'routine');
  // A run nobody asked for (proactive, events) stays out of the header unless it has a plan.
  assert.equal(cap(run({ source: 'other' })).visible, false);
  assert.equal(cap(run({ source: 'other', steps })).visible, true);
  assert.equal(cap(null).visible, false);
  assert.equal(har.computeRunCapsuleSummary(null, true).visible, false);
});

test('run to-do: the plan when kept, else the batch tracked tasks (runTasks) with finished ones counted', () => {
  const row = (key, status) => ({ key, title: key, status, notes: '', updatedAtMs: 1 });
  const run = { runId: 'r', source: 'user', routineId: '', routineName: '', title: 'T', startedAtMs: 1, endedAtMs: 0, state: 'running', outcome: '', steps: [] };
  const snap = { agentId: 'bot', name: 'Bot', isRunning: true, tasks: [], workers: [], activity: [], activeProgress: null, run,
    runTasks: [row('T-1', 'done'), row('T-2', 'canceled'), row('T-3', 'for_review'), row('T-4', 'queued')] };
  assert.deepEqual(har.runTodoSteps(snap).map((s) => s.status), ['completed', 'in_progress', 'pending']);
  const cap = har.computeRunCapsuleSummary(snap, false, false);
  assert.deepEqual([cap.ratioText, cap.headline], ['1/3', 'T-3']);
  // A kept plan wins over tracked tasks.
  const planned = { ...snap, run: { ...run, steps: [{ title: 'Only', status: 'in_progress' }] } };
  assert.deepEqual(har.runTodoSteps(planned).map((s) => s.title), ['Only']);
  assert.deepEqual(har.runTodoSteps(null), []);
});

test('run title: only a run the user or a routine started is named; Host-started runs carry an internal prompt', () => {
  const run = (o) => ({ runId: 'r', source: 'user', routineId: '', routineName: '', title: '', startedAtMs: 1, endedAtMs: 0, state: 'ended', outcome: 'completed', steps: [], ...o });
  assert.equal(har.runDisplayTitle(run({ title: 'Fix **the** build' })), 'Fix the build');
  assert.equal(har.runDisplayTitle(run({ source: 'routine', routineName: 'Daily points' })), 'Daily points');
  assert.equal(har.runDisplayTitle(run({ source: 'other', title: '[Proactive background check-in — silence-first]' })), '');
  assert.equal(har.runDisplayTitle(run({ source: 'other', title: '[A background task just completed] A background task you started' })), '');
  assert.equal(har.runDisplayTitle(null), '');
});

test('upstream v2026.12.07-12.13.3 protocol parsers: context window, message delete, plugin links, skills revisions, canvas slug, published apps', async () => {
  const up = await import(new URL('api/UpstreamProtocol.ets', core));
  const { memberModelBody } = await import(new URL('api/ModelProtocol.ets', core));
  const { parseUsageDashboardPayload } = await import(new URL('api/TenantAndReloadProtocol.ets', core));
  const { parseRokSettingsDeepLink } = await import(new URL('api/SettingsDeepLink.ets', core));

  // 1. Bot Context Window Inspector (#277)
  const ctx = up.parseBotContextSnapshot({
    ok: true, agentId: 'bot-1', agentName: 'Alpha', model: 'gpt-5', providerName: 'OpenAI',
    usedTokens: 48000, contextWindowTokens: 128000, usagePercent: 37.5, remainingTokens: 80000,
    estimatedRemainingRequests: 12, health: 'healthy',
    promptCache: { supported: true, hitRatePercent: 64.2, cacheReadTokens: 20000, cacheWriteTokens: 4000, uncachedInputTokens: 24000 },
    compaction: { enabled: true, thresholdTokens: 96000, thresholdPercentOfWindow: 75, inputBudget: 112000, outputReserve: 16000 },
    breakdown: { systemTokens: 3000, toolsTokens: 5000, toolResultsTokens: 12000, conversationTokens: 28000, remainingTokens: 80000 },
    items: [{ id: 'it1', category: 'system', title: 'System Prompt', tokens: 3000, preview: 'You are...' }]
  });
  assert.equal(ctx.usedTokens, 48000);
  assert.equal(ctx.promptCache.hitRatePercent, 64.2);
  assert.equal(ctx.compaction.thresholdTokens, 96000);
  assert.equal(ctx.breakdown.conversationTokens, 28000);
  assert.equal(ctx.items.length, 1);

  // 2. Message delete ID sanitization (#285-#289)
  assert.deepEqual(up.normalizeDeleteEntryIds([' m1 ', 'm1', '', 'bad\nid', 'm2']), ['m1', 'm2']);
  const delRes = up.parseMessageDeleteResult({ ok: true, agentId: 'bot-1', deletedIds: ['m1'], remainingCount: 4 }, 'bot-1');
  assert.deepEqual(delRes, { ok: true, agentId: 'bot-1', deletedIds: ['m1'], remainingCount: 4 });

  // 3. Plugin links, marketplace & workbench URL (#255/#263/#266)
  const link = up.parsePluginLinkUrl('https://host.example/plugin-ui/coding-agents/?session=sess_42&machine=mac-1');
  assert.deepEqual({ p: link.pluginId, s: link.sessionId, m: link.machineId }, { p: 'coding-agents', s: 'sess_42', m: 'mac-1' });
  const localLink = up.parsePluginLinkUrl('rokbot-local://plugin-ui/coding-agents?sessionId=s9');
  assert.equal(localLink.pluginId, 'coding-agents');
  assert.equal(localLink.sessionId, 's9');
  assert.equal(up.extractPluginLinksFromText('Open https://127.0.0.1:4321/plugin-ui/coding-agents/?session=abc now').length, 1);
  const wbUrl = up.buildPluginWorkbenchUrl('http://127.0.0.1:9999/plugin-ui/coding-agents/?ticket=t1', 'abc', 'mac1', true, true, true);
  assert.ok(wbUrl.includes('ticket=t1') && wbUrl.includes('theme=dark') && wbUrl.includes('lang=zh') && wbUrl.includes('session=abc') && wbUrl.includes('machine=mac1'));
  const mp = up.parsePluginMarketplaceResult({
    items: [{ id: 'coding-agents', name: { zh: '本地编码代理', en: 'Coding Agents' }, builtin: true, experimental: true, hasUi: true }],
    registries: [{ id: 'official', name: 'Official', url: 'builtin://index.json', builtin: true }]
  });
  assert.equal(mp.items[0].nameZh, '本地编码代理');
  assert.equal(mp.registries.length, 1);

  // 4. Multi-tenant member model routing & usage scope (#292)
  const memberPayload = memberModelBody({
    scope: 'member', hostDefaultPrimaryProfileId: 'p-host',
    providers: [], profiles: [{ id: 'p-1', name: 'Fast', modelId: 'm1', providerId: 'pr1', reasoningEffort: 'high', contextWindow: 0, compactionThreshold: 0 }],
    defaultPrimaryProfileId: 'p-1', defaultFallbackProfileIds: [],
    scenarioRoutes: { suggestions: '', compaction: '', memory: '', autoReview: '', subagent: '', automation: '', proactive: '' },
    botRoutes: [{ agentId: 'bot-a', primaryProfileId: 'p-1', fallbackProfileIds: [] }], rawAdaptiveRoutingJson: ''
  }, {});
  assert.equal(memberPayload.providers, undefined);
  assert.equal(memberPayload.userDefaultRoute.profileId, 'p-1');
  assert.equal(memberPayload.botRoutes['bot-a'].profileId, 'p-1');

  const usageAll = parseUsageDashboardPayload({
    scope: 'all', canViewAllUsers: true, multiUser: true,
    totals: { requests: 10, input: 1000, output: 500 },
    dimensions: { model: [], agent: [], user: [{ key: 'u1', label: 'Alice', requests: 6, total: 900, cost: 0.2 }] },
    buckets: []
  }, '7d');
  assert.equal(usageAll.scope, 'all');
  assert.equal(usageAll.canViewAllUsers, true);
  assert.equal(usageAll.byUser[0].label, 'Alice');

  // 5. Upstream 1.31.0 RPC parsers & settings deep links
  assert.equal(up.parseReplySuggestions({ outcome: 'GROK_BOT_REPLY_SUGGESTIONS_OUTCOME_SUGGESTED', suggestions: [{ label: 'Run tests', prompt: 'Please run tests' }] }).suggestions[0].prompt, 'Please run tests');
  assert.equal(up.parseAutomationSuggestionAccept({ result: 'GROK_BOT_AUTOMATION_SUGGESTION_ACCEPT_RESULT_ADDED', automationId: 'a1' }).status, 'added');
  assert.equal(up.parseSkillRevisions({ revisions: [{ id: 'rev-1', created: true, content: 'step 1' }] })[0].id, 'rev-1');
  assert.equal(up.isValidPageSlug('my-dashboard-1'), true);
  assert.equal(up.isValidPageSlug('Bad_Slug!'), false);
  assert.equal(up.parsePublishedApps({ apps: [{ slug: 'demo-app', visibility: 'public', url: 'https://host/apps/demo-app' }] })[0].slug, 'demo-app');
  assert.equal(parseRokSettingsDeepLink('rokbot-local://settings/plugins'), 'plugins');
  assert.equal(parseRokSettingsDeepLink('rokbot-local://settings/context'), 'context');
});
