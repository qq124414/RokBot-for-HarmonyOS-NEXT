import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { huks } from '@kit.UniversalKeystoreKit';
import { AppSettingsData, BotVoicePreference, ConnectionRecord, PushConfigData, SavedAccountItem, WidgetSnapshotData } from '../types/RokTypes';
import { deriveAccountId, markActiveAccount, removeAccountItem, upsertAccountItem } from './AccountVaultProtocol';
import { normalizeBotVoicePreference } from '../api/VoiceProtocol';
import { Fields, fields, flag, num, str } from '../api/Wire';
import { CoreLogger } from './CoreLogger';
import { normalizeWidgetSnapshot } from './FormSnapshotBridge';

const ALIAS: string = 'rokbot.native.v1.aes';
function isPlainPreference(key: string): boolean { return key === 'appSettings' || key === 'widgetSnapshot'; }

export function emptyConnection(clientDeviceId: string): ConnectionRecord {
  const value: ConnectionRecord = { serverUrl: '', displayServer: '', token: '', tailcat: false, tailcatTarget: '',
    tailcatPort: 0, allowInsecure: false, deviceId: '', clientDeviceId: clientDeviceId };
  return value;
}

function param(tag: huks.HuksTag, value: number | Uint8Array): huks.HuksParam {
  const property: huks.HuksParam = { tag: tag, value: value };
  return property;
}

function properties(purpose: number): Array<huks.HuksParam> {
  return [param(huks.HuksTag.HUKS_TAG_ALGORITHM, huks.HuksKeyAlg.HUKS_ALG_AES),
    param(huks.HuksTag.HUKS_TAG_KEY_SIZE, huks.HuksKeySize.HUKS_AES_KEY_SIZE_256),
    param(huks.HuksTag.HUKS_TAG_BLOCK_MODE, huks.HuksCipherMode.HUKS_MODE_GCM),
    param(huks.HuksTag.HUKS_TAG_PADDING, huks.HuksKeyPadding.HUKS_PADDING_NONE),
    param(huks.HuksTag.HUKS_TAG_PURPOSE, purpose)];
}

async function nonce(): Promise<Uint8Array> {
  try {
    const bytes = cryptoFramework.createRandom().generateRandomSync(12).data;
    if (bytes.length === 12) return bytes;
  } catch (error) { CoreLogger.warn('SecureStorage', 'nonce', error as Error); }
  const bytes = (await cryptoFramework.createRandom().generateRandom(12)).data;
  if (bytes.length !== 12) throw new Error('Secure random source unavailable');
  return bytes;
}

export class SecureStorage {
  private pref?: preferences.Preferences;
  private deviceId: string = '';
  private vaultChanges: Promise<void> = Promise.resolve();
  private activeId: string = '';
  private readonly b64: util.Base64Helper = new util.Base64Helper();
  private readonly encoder: util.TextEncoder = new util.TextEncoder();

  async init(context: common.Context): Promise<void> {
    const pref = await preferences.getPreferences(context, 'rokbot_native_v1');
    const empty: huks.HuksOptions = { properties: [] };
    let exists: boolean = false;
    try { exists = await huks.isKeyItemExist(ALIAS, empty); } catch (err) {
      const code = (err as BusinessError).code;
      if (code !== 12000011 && code !== -13) throw err as Error;
    }
    if (!exists) {
      const options: huks.HuksOptions = { properties: properties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT |
        huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT) };
      await huks.generateKeyItem(ALIAS, options);
    }
    this.deviceId = String(await pref.get('clientDeviceId', ''));
    if (!this.deviceId) {
      this.deviceId = 'harmony-' + util.generateRandomUUID(false);
      await pref.put('clientDeviceId', this.deviceId);
      await pref.flush();
    }
    this.pref = pref;
  }

  async refreshPreferences(context: common.Context): Promise<void> {
    if (typeof preferences.removePreferencesFromCache === 'function') {
      try {
        await preferences.removePreferencesFromCache(context, 'rokbot_native_v1');
      } catch (error) {
        CoreLogger.warn('SecureStorage', 'removePreferencesFromCache', error as Error);
      }
    } else if (typeof preferences.removePreferencesFromCacheSync === 'function') {
      try {
        preferences.removePreferencesFromCacheSync(context, 'rokbot_native_v1');
      } catch (error) {
        CoreLogger.warn('SecureStorage', 'removePreferencesFromCacheSync', error as Error);
      }
    }
    this.pref = await preferences.getPreferences(context, 'rokbot_native_v1');
  }

  private preferences(): preferences.Preferences {
    if (!this.pref) throw new Error('Core not initialized');
    return this.pref;
  }

  private async crypt(key: string, input: Uint8Array, iv: Uint8Array, tag?: Uint8Array): Promise<Uint8Array> {
    const params = properties(tag ? huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT : huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT);
    params.push(param(huks.HuksTag.HUKS_TAG_NONCE, iv));
    params.push(param(huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, this.encoder.encodeInto(key)));
    if (tag) params.push(param(huks.HuksTag.HUKS_TAG_AE_TAG, tag));
    const options: huks.HuksOptions = { properties: params };
    const session = await huks.initSession(ALIAS, options);
    const output = new Uint8Array(input.length + (tag ? 0 : 16));
    let written: number = 0;
    try {
      for (let offset = 0; offset < input.length; offset += 8192) {
        options.inData = input.slice(offset, offset + 8192);
        const last = offset + 8192 >= input.length;
        const part = last ? await huks.finishSession(session.handle, options) : await huks.updateSession(session.handle, options);
        if (part.outData) { output.set(part.outData, written); written += part.outData.length; }
      }
      if (written !== output.length) throw new Error('Incomplete keystore result');
      return output;
    } catch (err) {
      try { await huks.abortSession(session.handle, options); } catch (error) { CoreLogger.warn('SecureStorage', 'crypt', error as Error); }
      throw err as Error;
    }
  }

  private canUseAssetStore(): boolean {
    return typeof asset?.add === 'function' &&
      typeof asset?.query === 'function' &&
      typeof asset?.remove === 'function';
  }

  private assetAliasBytes(key: string): Uint8Array {
    return this.encoder.encodeInto('rokbot.asset.v2.' + key);
  }

  private async tryReadAsset(key: string): Promise<string | null> {
    if (!this.canUseAssetStore()) return null;
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, this.assetAliasBytes(key));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const res = await asset.query(query);
      if (res.length > 0) {
        const secret = res[0].get(asset.Tag.SECRET) as Uint8Array | undefined;
        if (secret && secret.byteLength > 0) {
          return util.TextDecoder.create('utf-8').decodeToString(secret);
        }
      }
      return '';
    } catch (err) {
      const code = (err as BusinessError).code;
      if (code === 24000002) {
        return '';
      }
      CoreLogger.warn('asset', 'query', err as Error);
      return null;
    }
  }

  private async tryWriteAsset(key: string, plainBytes: Uint8Array): Promise<boolean> {
    if (!this.canUseAssetStore() || plainBytes.byteLength === 0 || plainBytes.byteLength > 960) {
      return false;
    }
    try {
      const attrs: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      attrs.set(asset.Tag.ALIAS, this.assetAliasBytes(key));
      attrs.set(asset.Tag.SECRET, plainBytes);
      attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attrs);
      return true;
    } catch (error) { CoreLogger.warn('SecureStorage', 'tryWriteAsset', error as Error);
      return false;
    }
  }

  private async tryRemoveAsset(key: string): Promise<void> {
    if (!this.canUseAssetStore()) return;
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, this.assetAliasBytes(key));
      await asset.remove(query);
    } catch (error) { CoreLogger.warn('SecureStorage', 'tryRemoveAsset', error as Error); }
  }

  private async readLegacyHuks(key: string): Promise<string> {
    const stored = await this.preferences().get(key, '');
    if (stored === '') return '';
    if (!Array.isArray(stored)) throw new Error('Invalid secure record');
    const payload = this.b64.decodeSync((stored as Array<string>).join(''));
    if (payload.length <= 28) throw new Error('Truncated secure record');
    const plain = await this.crypt(key, payload.slice(12, -16), payload.slice(0, 12), payload.slice(-16));
    return util.TextDecoder.create('utf-8').decodeToString(plain);
  }

  async read(key: string): Promise<string> {
    if (isPlainPreference(key)) {
      const plain = await this.preferences().get(key, '');
      if (typeof plain === 'string' && plain) return plain;
      return (await this.tryReadAsset(key)) || (Array.isArray(plain) ? await this.readLegacyHuks(key) : '');
    }
    const fromAsset = await this.tryReadAsset(key);
    if (fromAsset !== null && fromAsset.length > 0) {
      return fromAsset;
    }
    const legacy = await this.readLegacyHuks(key);
    if (legacy.length > 0) {
      const bytes = this.encoder.encodeInto(legacy);
      if (bytes.byteLength <= 960 && await this.tryWriteAsset(key, bytes)) {
        try {
          await this.preferences().delete(key);
          await this.preferences().flush();
        } catch (error) { CoreLogger.warn('SecureStorage', 'read', error as Error); }
      }
    }
    return legacy;
  }

  async write(key: string, text: string): Promise<void> {
    const pref = this.preferences();
    if (!text) {
      await this.tryRemoveAsset(key);
      await pref.delete(key);
      await pref.flush();
      return;
    }
    if (isPlainPreference(key)) {
      const previous = await pref.get(key, '');
      await pref.put(key, text);
      await pref.flush();
      if (!previous || Array.isArray(previous)) await this.tryRemoveAsset(key);
      return;
    }
    const plainBytes = this.encoder.encodeInto(text);
    if (plainBytes.byteLength <= 960 && await this.tryWriteAsset(key, plainBytes)) {
      await pref.delete(key);
      await pref.flush();
      return;
    }
    await this.tryRemoveAsset(key);
    const iv = await nonce();
    const encrypted = await this.crypt(key, plainBytes, iv);
    const packed = new Uint8Array(iv.length + encrypted.length);
    packed.set(iv); packed.set(encrypted, iv.length);
    const encoded = this.b64.encodeToStringSync(packed);
    const chunks: Array<string> = [];
    for (let offset = 0; offset < encoded.length; offset += 4096) chunks.push(encoded.slice(offset, offset + 4096));
    await pref.put(key, chunks);
    await pref.flush();
  }

  private async readFields(key: string): Promise<Fields> {
    const text = await this.read(key);
    if (text) {
      try { return fields(JSON.parse(text) as Object); }
      catch { CoreLogger.warn('storage', key, 'Malformed stored JSON'); }
    }
    return fields();
  }

  async loadBotVoicePreference(agentId: string): Promise<BotVoicePreference> {
    const data = await this.readFields('voice_prefs_v1:' + agentId);
    const pref: BotVoicePreference = { voiceId: str(data['voiceId']), speed: num(data['speed'], 1.0) };
    return normalizeBotVoicePreference(pref);
  }

  async saveBotVoicePreferenceLocal(agentId: string, pref: BotVoicePreference): Promise<void> {
    await this.write('voice_prefs_v1:' + agentId, JSON.stringify(normalizeBotVoicePreference(pref)));
  }

  private async readConnection(key: string): Promise<ConnectionRecord> {
    const data = await this.readFields(key);
    const port = num(data['tailcatPort']);
    const record: ConnectionRecord = { serverUrl: str(data['serverUrl']), displayServer: str(data['displayServer']),
      token: str(data['token']), tailcat: flag(data['tailcat']), tailcatTarget: str(data['tailcatTarget']),
      tailcatPort: Number.isInteger(port) && port > 0 && port <= 65535 ? port : 0, allowInsecure: flag(data['allowInsecure']),
      deviceId: str(data['deviceId']), clientDeviceId: str(data['clientDeviceId']) || this.deviceId,
      publicServerUrl: str(data['publicServerUrl']), tailcatLink: str(data['tailcatLink']),
      preferTailcat: flag(data['preferTailcat'], true), activeRouteKind: str(data['activeRouteKind'], flag(data['tailcat']) ? 'tailcat' : 'direct') };
    return record;
  }

  private vaultOperation<T>(operation: () => Promise<T>): Promise<T> {
    const result = this.vaultChanges.then(operation);
    this.vaultChanges = result.then((): void => {}, (): void => {});
    return result;
  }

  private async accountIndex(): Promise<Array<SavedAccountItem>> {
    const raw = await this.read('saved_accounts_v1');
    return raw ? JSON.parse(raw) as Array<SavedAccountItem> : [];
  }

  private async clearAccountKeys(accountId: string): Promise<void> {
    await this.write('acct_rec_' + accountId, '');
    await this.write('sidebar_sections_' + accountId, '');
  }

  private async upsertAccount(record: ConnectionRecord, index: Array<SavedAccountItem>): Promise<void> {
    const updated = upsertAccountItem(index, record, Date.now());
    await this.write('acct_rec_' + deriveAccountId(record), JSON.stringify(record));
    for (const old of index) {
      if (!updated.some((item: SavedAccountItem): boolean => item.accountId === old.accountId)) await this.clearAccountKeys(old.accountId);
    }
    await this.write('saved_accounts_v1', JSON.stringify(updated));
  }

  loadConnection(): Promise<ConnectionRecord> {
    return this.vaultOperation(async (): Promise<ConnectionRecord> => {
      const record = await this.readConnection('connection');
      const accountId = deriveAccountId(record);
      if (accountId) {
        const index = await this.accountIndex();
        if (!index.some((item: SavedAccountItem): boolean => item.accountId === accountId)) await this.upsertAccount(record, index);
      }
      this.activeId = accountId;
      return record;
    });
  }

  saveConnection(record: ConnectionRecord): Promise<void> {
    return this.vaultOperation(async (): Promise<void> => {
      if (record.token) await this.upsertAccount(record, await this.accountIndex());
      await this.write('connection', JSON.stringify(record));
      this.activeId = deriveAccountId(record);
    });
  }

  activeAccountId(): string { return this.activeId; }

  listSavedAccounts(activeId: string): Promise<Array<SavedAccountItem>> {
    return this.vaultOperation(async (): Promise<Array<SavedAccountItem>> => markActiveAccount(await this.accountIndex(), activeId));
  }

  async readSavedAccount(accountId: string): Promise<ConnectionRecord | null> {
    if (!/^acct_[0-9a-f]{8}$/.test(accountId)) return null;
    return this.vaultOperation(async (): Promise<ConnectionRecord | null> => {
      const index = await this.accountIndex();
      if (!index.some((entry: SavedAccountItem): boolean => entry.accountId === accountId)) return null;
      const record = await this.readConnection('acct_rec_' + accountId);
      return record.token && deriveAccountId(record) === accountId ? record : null;
    });
  }

  removeAccount(accountId: string): Promise<boolean> {
    return this.vaultOperation(async (): Promise<boolean> => {
      const index = await this.accountIndex();
      const updated = removeAccountItem(index, accountId);
      if (updated.length === index.length) return false;
      await this.clearAccountKeys(accountId);
      await this.write('saved_accounts_v1', JSON.stringify(updated));
      if (accountId === this.activeId) {
        await this.write('connection', '');
        this.activeId = '';
      }
      return true;
    });
  }

  updateActiveAccountMeta(hostName: string, userName: string, userId: string, role: string): Promise<void> {
    const accountId = this.activeId;
    return this.vaultOperation(async (): Promise<void> => {
      if (!accountId || accountId !== this.activeId) return;
      const index = await this.accountIndex();
      const item = index.find((entry: SavedAccountItem): boolean => entry.accountId === accountId);
      if (!item) return;
      if ((!hostName || hostName === item.hostName) && (!userName || userName === item.userName) &&
        (!userId || userId === item.userId) && (!role || role === item.role)) return;
      item.hostName = hostName || item.hostName; item.userName = userName || item.userName;
      item.userId = userId || item.userId; item.role = role || item.role;
      await this.write('saved_accounts_v1', JSON.stringify(index));
    });
  }
  async getTailcatIdentity(factory: () => string): Promise<string> {
    const saved = await this.read('encTailcatIdentity');
    if (saved) return saved;
    const created = factory();
    if (!created || !JSON.parse(created)) throw new Error('Tailcat identity unavailable');
    await this.write('encTailcatIdentity', created);
    return created;
  }
  async loadAppSettings(): Promise<AppSettingsData> {
    const data = await this.readFields('appSettings');
    const style = str(data['avatarStyle']);
    const language = str(data['language']);
    const theme = str(data['themeMode']);
    const settings: AppSettingsData = { language: ['en', 'zh'].includes(language) ? language : 'system',
      themeMode: ['dark', 'light'].includes(theme) ? theme : 'system',
      avatarStyle: !style || style === 'squircle' || style === 'circle' ? 'chassis' : style,
      biometricLockEnabled: flag(data['biometricLockEnabled']), autoLockGraceMs: Math.max(0, num(data['autoLockGraceMs'])),
      liveViewEnabled: flag(data['liveViewEnabled'], true), voiceAutoPlayTts: flag(data['voiceAutoPlayTts']),
      showTaskProgressCapsule: flag(data['showTaskProgressCapsule'], true),
      lastCheckedUpdateAtMs: Math.max(0, num(data['lastCheckedUpdateAtMs'])) };
    return settings;
  }
  async saveAppSettings(value: AppSettingsData): Promise<void> {
    const raw = JSON.stringify(value);
    if (value.showTaskProgressCapsule !== undefined) return this.write('appSettings', raw);
    const data = fields(JSON.parse(raw) as Object);
    data['showTaskProgressCapsule'] = flag((await this.readFields('appSettings'))['showTaskProgressCapsule'], true);
    await this.write('appSettings', JSON.stringify(data));
  }
  async loadPushConfig(): Promise<PushConfigData> {
    const data = await this.readFields('pushConfig');
    const provider = str(data['provider']);
    const config: PushConfigData = { provider: ['none', 'bark', 'ntfy', 'webhook'].includes(provider) ? provider : 'huawei', huaweiToken: str(data['huaweiToken']),
      barkUrl: str(data['barkUrl']), ntfyUrl: str(data['ntfyUrl']), webhookUrl: str(data['webhookUrl']),
      notificationAuthorized: flag(data['notificationAuthorized']), registrationError: str(data['registrationError']) };
    return config;
  }
  async savePushConfig(value: PushConfigData): Promise<void> { await this.write('pushConfig', JSON.stringify(value)); }
  async loadWidgetSnapshot(): Promise<WidgetSnapshotData> {
    return normalizeWidgetSnapshot(await this.readFields('widgetSnapshot'));
  }
  async saveWidgetSnapshot(value: WidgetSnapshotData): Promise<void> { await this.write('widgetSnapshot', JSON.stringify(value)); }
}
