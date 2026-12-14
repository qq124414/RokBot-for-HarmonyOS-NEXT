import { constants as cryptoConstants, createPrivateKey, sign } from 'node:crypto';
import { check } from './security.mjs';

const AUTHORIZED_STATES = ['authorized', 'provisional', 'ephemeral', 'granted'];
const CONFIG_INSTALLED = Symbol.for('rokbot.harmony.pushConfigInstalled');
const TRANSPORT_INSTALLED = Symbol.for('rokbot.harmony.pushTransportInstalled');
const SERVICE_INSTALLED = Symbol.for('rokbot.harmony.pushServiceInstalled');

const b64 = value => Buffer.from(JSON.stringify(value)).toString('base64url');

async function readBoundedText(response, maxBytes = 16384) {
  if (!response?.body) {
    const text = typeof response?.text === 'function' ? await response.text() : '';
    if (Buffer.byteLength(text, 'utf8') > maxBytes) throw new Error('oversize');
    return text;
  }
  const chunks = [];
  let total = 0;
  try {
    for await (const chunk of response.body) {
      const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
      total += buf.byteLength;
      if (total > maxBytes) throw new Error('oversize');
      chunks.push(buf);
    }
    return Buffer.concat(chunks, total).toString('utf8');
  } catch (error) {
    response.body?.destroy?.();
    void response.body?.cancel?.().catch(() => {});
    throw error;
  }
}

export function parseHuaweiServiceAccount(raw) {
  let obj = raw;
  if (typeof raw === 'string') {
    check(raw.length <= 32768, 400, '华为服务账号文件过大');
    try { obj = JSON.parse(raw); } catch { check(false, 400, '无法解析华为 AGC 服务账号 JSON'); }
  }
  check(obj && typeof obj === 'object' && !Array.isArray(obj), 400, '华为服务账号格式无效');
  const projectId = String(obj.projectId ?? obj.project_id ?? '').trim();
  const keyId = String(obj.keyId ?? obj.key_id ?? '').trim();
  const subAccount = String(obj.subAccount ?? obj.sub_account ?? obj.client_id ?? '').trim();
  const privateKey = obj.privateKey ?? obj.private_key;
  const tokenUri = String(obj.tokenUri ?? obj.token_uri ?? 'https://oauth-login.cloud.huawei.com/oauth2/v3/token').trim();
  check(/^[A-Za-z0-9_-]{4,128}$/.test(projectId), 400, '华为服务账号 project_id 无效');
  check(/^[A-Za-z0-9_-]{4,128}$/.test(keyId), 400, '华为服务账号 key_id 无效');
  check(/^[A-Za-z0-9_.@-]{4,128}$/.test(subAccount), 400, '华为服务账号 sub_account 无效');
  check(typeof privateKey === 'string' && privateKey.length <= 16384, 400, '华为服务账号 private_key 无效');
  let key;
  try { key = createPrivateKey(privateKey.trim()); } catch { check(false, 400, '无法读取华为服务账号 RSA 私钥'); }
  check(key.asymmetricKeyType === 'rsa', 400, '华为 Push Kit 服务账号私钥必须是 RSA 密钥');
  return { projectId, keyId, subAccount, privateKey: privateKey.trim(), tokenUri };
}

export function signHuaweiJwt(huawei, now = Date.now()) {
  const iat = Math.floor(now / 1000);
  const aud = huawei.tokenUri || 'https://oauth-login.cloud.huawei.com/oauth2/v3/token';
  const unsigned = `${b64({ alg: 'PS256', typ: 'JWT', kid: huawei.keyId })}.${b64({
    iss: huawei.subAccount,
    aud,
    iat,
    exp: iat + 3600,
  })}`;
  const signature = sign('sha256', Buffer.from(unsigned), {
    key: createPrivateKey(huawei.privateKey),
    padding: cryptoConstants.RSA_PKCS1_PSS_PADDING,
    saltLength: cryptoConstants.RSA_PSS_SALTLEN_DIGEST,
  });
  return `${unsigned}.${signature.toString('base64url')}`;
}

function resolveNextHuaweiConfig(currentHuawei, input) {
  if (input.clearHuaweiCredentials) return { cleared: true, value: undefined };
  check(input.huawei && typeof input.huawei === 'object' && !Array.isArray(input.huawei), 400, 'Huawei Push Kit 配置无效');
  const next = { ...(currentHuawei ?? {}) };
  if (input.huawei.enabled !== undefined) {
    check(typeof input.huawei.enabled === 'boolean', 400, 'Huawei Push Kit 开关无效');
    next.enabled = input.huawei.enabled;
  }
  if (input.huawei.serviceAccount !== undefined && input.huawei.serviceAccount !== '') {
    Object.assign(next, parseHuaweiServiceAccount(input.huawei.serviceAccount));
  }
  if (next.enabled) {
    check(
      next.projectId && next.keyId && next.subAccount && next.privateKey,
      400,
      '启用 Huawei Push Kit 需要完整的华为 AGC 服务账号 JSON',
    );
  }
  return { cleared: false, value: next };
}

export function installHarmonyPushConfig(PushConfig) {
  const proto = PushConfig?.prototype;
  if (!proto || proto.publicConfig?.[CONFIG_INSTALLED]) return false;

  const origPublicConfig = proto.publicConfig;
  const origSave = proto.save;

  const publicConfig = function publicConfig() {
    const base = origPublicConfig.call(this);
    const huawei = this.store?.value?.huawei ?? {};
    return {
      ...base,
      huawei: {
        enabled: Boolean(huawei?.enabled),
        projectId: huawei?.projectId ?? '',
        keyId: huawei?.keyId ?? '',
        subAccount: huawei?.subAccount ?? '',
        hasPrivateKey: Boolean(huawei?.privateKey),
        ready: Boolean(huawei?.enabled && huawei?.projectId && huawei?.keyId && huawei?.subAccount && huawei?.privateKey),
      },
    };
  };
  publicConfig[CONFIG_INSTALLED] = true;
  proto.publicConfig = publicConfig;

  proto.save = async function save(input) {
    check(input && typeof input === 'object' && !Array.isArray(input), 400, '推送配置无效');
    const hasHuawei = input.huawei !== undefined || input.clearHuaweiCredentials;
    const resolved = hasHuawei ? resolveNextHuaweiConfig(this.store?.value?.huawei, input) : null;
    await origSave.call(this, input);
    if (hasHuawei) {
      await this.store.mutate(current => {
        if (resolved.cleared) delete current.huawei;
        else current.huawei = resolved.value;
      });
    }
    return this.publicConfig();
  };

  return true;
}

export function installHarmonyPushTransport(PushTransports, PushError) {
  const proto = PushTransports?.prototype;
  if (!proto || proto.huawei?.[TRANSPORT_INSTALLED]) return false;

  const huawei = async function huawei(device, item, config) {
    const cfg = config?.huawei;
    if (!cfg?.enabled || !cfg?.projectId || !cfg?.keyId || !cfg?.subAccount || !cfg?.privateKey) {
      throw new PushError('Host 尚未配置 Huawei Push Kit', { retryable: false });
    }
    const jwt = signHuaweiJwt(cfg);
    const agentId = typeof item.agentId === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(item.agentId) ? item.agentId : null;
    const uri = agentId ? `rokbot-local://agent/${agentId}` : null;
    let response;
    try {
      response = await this.fetch(`https://push-api.cloud.huawei.com/v3/${encodeURIComponent(cfg.projectId)}/messages:send`, {
        method: 'POST',
        redirect: 'error',
        headers: {
          'content-type': 'application/json',
          'authorization': `Bearer ${jwt}`,
          'push-type': '0',
        },
        body: JSON.stringify({
          payload: {
            notification: {
              category: 'IM',
              title: String(item.title || 'RokBot').slice(0, 120),
              body: String(item.body || '').slice(0, 500),
              clickAction: {
                ...(uri ? { actionType: 1, uri } : { actionType: 0 }),
                data: {
                  notificationId: item.id,
                  eventId: item.id,
                  type: item.type,
                  ...(uri ? { agentId, deepLink: uri } : {}),
                },
              },
            },
          },
          target: {
            token: [device.huaweiToken],
          },
          pushOptions: {
            ttl: 86400,
          },
        }),
        signal: AbortSignal.any([this.abort.signal, AbortSignal.timeout(15000)]),
      });
    } catch {
      throw new PushError('Huawei Push Kit 连接失败', { retryable: true });
    }
    const raw = await readBoundedText(response).catch(() => '');
    let parsed; try { parsed = JSON.parse(raw); } catch {}
    const code = String(parsed?.code ?? '');
    if (response.ok && code === '80000000') {
      return { provider: 'huawei', accepted: true };
    }
    const msg = parsed?.msg || code || `HTTP ${response.status}`;
    throw new PushError(`Huawei Push ${response.status} ${msg}`, {
      retryable: response.status === 429 || response.status >= 500 || ['80200001', '80200003', '81000001'].includes(code),
      invalidToken: code === '80300007',
    });
  };
  huawei[TRANSPORT_INSTALLED] = true;
  proto.huawei = huawei;
  return true;
}

export function registerHuaweiProvider(push, next, clearProviders) {
  if (push.huaweiToken !== undefined) {
    check(
      typeof push.huaweiToken === 'string' && push.huaweiToken.length >= 16 && push.huaweiToken.length <= 4096 && !/\s/.test(push.huaweiToken),
      400,
      'Huawei Push 设备令牌无效',
    );
    next.huaweiToken = push.huaweiToken;
    next.registrationError = null;
  }
  check(next.huaweiToken, 400, 'Huawei Push 设备令牌尚未生成');
  clearProviders(next, 'huawei');
}

export function findDuplicatePushJob(jobs, deviceId, item) {
  const id = `${deviceId}:${item.id}`;
  const itemMs = Date.parse(item.createdAt);
  const sameWindow = job => {
    if (!['queued', 'sent'].includes(job.status)) return false;
    if (item.type === 'test' || !item.body || job.item?.type !== item.type || job.item?.title !== item.title || job.item?.body !== item.body) return false;
    const jobMs = Date.parse(job.item?.createdAt);
    return Number.isFinite(itemMs) && Number.isFinite(jobMs) && Math.abs(itemMs - jobMs) <= 20000;
  };
  return jobs.find(job => job.deviceId === deviceId && job.item.agentId === item.agentId && (
    job.id === id ||
    (item.entryId && job.item.entryId ? item.entryId === job.item.entryId : item.turnId && job.item.turnId ? item.turnId === job.item.turnId : sameWindow(job))
  ));
}

export function installHarmonyPushService(PushService) {
  const proto = PushService?.prototype;
  if (!proto || proto.publicDevice?.[SERVICE_INSTALLED]) return false;

  const origPublicDevice = proto.publicDevice;
  const origUnavailable = proto.unavailable;
  const origSchedule = proto.schedule;

  const publicDevice = function publicDevice(device) {
    const pub = origPublicDevice.call(this, device);
    const value = this.store.value.devices[device.id] ?? {};
    const hasHuaweiToken = Boolean(value.huaweiToken);
    const kind = device.platform === 'harmonyos' ? 'harmonyos' : pub.kind;
    const configured = pub.push.provider === 'huawei' ? hasHuaweiToken : pub.push.configured;
    return {
      ...pub,
      kind,
      push: { ...pub.push, hasHuaweiToken, configured },
    };
  };
  publicDevice[SERVICE_INSTALLED] = true;
  proto.publicDevice = publicDevice;

  proto.isForeground = function isForeground(deviceId) {
    const presence = this.foreground.get(deviceId);
    return Boolean(
      presence?.active &&
      Date.now() - presence.receivedAt < 60000 &&
      (!presence.streamOnly || this.foregroundStreams.get(deviceId)?.size),
    );
  };

  proto.setForeground = function setForeground(deviceId, active, streamOnly = false) {
    check(typeof active === 'boolean', 400, '应用前台状态无效');
    this.foreground.set(deviceId, { active, streamOnly, receivedAt: Date.now() });
  };

  proto.trackNotificationStream = function trackNotificationStream(device, request, response) {
    if (['ios', 'android', 'harmonyos'].includes(device.platform) && request.headers['x-rokbot-foreground'] === '1') {
      this.trackForegroundStream(device.id, response);
    }
  };

  proto.trackForegroundStream = function trackForegroundStream(deviceId, response) {
    const streams = this.foregroundStreams.get(deviceId) ?? new Set();
    streams.add(response);
    this.foregroundStreams.set(deviceId, streams);
    const presence = this.foreground.get(deviceId);
    if (!presence || presence.streamOnly || Date.now() - presence.receivedAt >= 60000) {
      this.setForeground(deviceId, true, true);
    }
    response.once('close', () => {
      streams.delete(response);
      if (!streams.size) this.foregroundStreams.delete(deviceId);
    });
  };

  proto.unavailable = function unavailable(device) {
    if (device?.provider === 'huawei') {
      if (!device.huaweiToken) return 'Huawei Push 设备尚未注册';
      if (!AUTHORIZED_STATES.includes(device.authorization)) return '此设备尚未允许通知';
      if (!this.config.publicConfig().huawei?.ready) return 'Host 尚未配置 Huawei Push Kit';
      return null;
    }
    return origUnavailable.call(this, device);
  };

  proto.schedule = function schedule(delay = this.retryMs) {
    if (!delay && this.timer) {
      clearTimeout(this.timer);
      this.timer = null;
    }
    return origSchedule.call(this, delay);
  };

  return true;
}
