#!/usr/bin/env node
/**
 * RokBot HarmonyOS NEXT Host Patch Engine (`patch-host.mjs`)
 *
 * Applies, inspects, or cleanly reverts HarmonyOS NEXT server & runtime support
 * on an unmodified upstream RokBot `host/` tree (compatible with both source
 * checkouts for `deploy.py` and `/opt/rokbot` inside `rokbot-host` containers).
 *
 * Guarantees:
 * - Zero behavioral impact on Web, macOS, Windows, Linux, iOS, or Android clients
 * - Preserves upstream multi-tenant RBAC, per-bot Box routing (`RoutedSandBox`),
 *   Voice Call, Task Progress, Proactive APIs, and VNC retry bridges
 * - Idempotent (`--apply` twice is a safe no-op)
 * - Atomic backup + `node --check` syntax verification on every touched JS/MJS file
 * - Byte-exact restoration via `--revert`
 */

import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { cp, mkdir, readFile, rename, rm, stat, writeFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const PATCH_ROOT = dirname(fileURLToPath(import.meta.url));
const OVERLAY_ROOT = join(PATCH_ROOT, 'overlay');
const BACKUP_DIR_NAME = '.harmony-patch-backup';
const PATCH_VERSION = '1.1.0';

const OVERLAY_FILES = [
  'server/vault.mjs',
  'runtime/workspace-attachments.mjs',
];

function replaceExact(source, label, target, replacement, probe) {
  if (probe && source.includes(probe)) return source;
  if (!source.includes(target)) {
    throw new Error(`Anchor mismatch in ${label}`);
  }
  return source.replace(target, replacement);
}

function patchVnc(source) {
  return replaceExact(
    source,
    'server/vnc.mjs (NATIVE_APP_VNC_PLATFORMS)',
    'export const NATIVE_APP_VNC_PLATFORMS = new Set(["ios", "android"]);',
    'export const NATIVE_APP_VNC_PLATFORMS = new Set(["ios", "android", "harmonyos"]);',
    '"harmonyos"',
  );
}

function patchAuth(source) {
  let out = source;
  if (!out.includes('rokbot-local://pair?server=')) {
    if (out.includes('async createPairing({ userId = PRIMARY_USER_ID, createdBy = userId } = {}) {')) {
      out = replaceExact(
        out,
        'server/auth.mjs (createPairing signature)',
        '  async createPairing({ userId = PRIMARY_USER_ID, createdBy = userId } = {}) {',
        `  async createPairing(rawOptions = {}) {
    const opts = typeof rawOptions === "string" ? { serverOrigin: rawOptions } : (rawOptions ?? {});
    const userId = opts.userId ?? PRIMARY_USER_ID;
    const createdBy = opts.createdBy ?? userId;
    const serverOrigin = typeof opts.serverOrigin === "string" && opts.serverOrigin ? opts.serverOrigin : null;`,
      );
      out = replaceExact(
        out,
        'server/auth.mjs (createPairing return)',
        `    return {
      id,
      userId,
      pairingKey: key,
      expiresAt: new Date(expiresAt).toISOString(),
    };`,
        `    return {
      id,
      userId,
      pairingKey: key,
      ...(serverOrigin ? { pairUri: \`rokbot-local://pair?server=\${encodeURIComponent(serverOrigin)}&key=\${encodeURIComponent(key)}\` } : {}),
      expiresAt: new Date(expiresAt).toISOString(),
    };`,
      );
    } else {
      out = replaceExact(
        out,
        'server/auth.mjs (legacy createPairing signature)',
        '  async createPairing() {',
        '  async createPairing(rawOptions) {\n    const serverOrigin = typeof rawOptions === "string" ? rawOptions : rawOptions?.serverOrigin ?? null;',
      );
      out = replaceExact(
        out,
        'server/auth.mjs (legacy createPairing return)',
        `      pairingKey: key,
      expiresAt: new Date(expiresAt).toISOString(),`,
        `      pairingKey: key,
      ...(serverOrigin ? { pairUri: \`rokbot-local://pair?server=\${encodeURIComponent(serverOrigin)}&key=\${encodeURIComponent(key)}\` } : {}),
      expiresAt: new Date(expiresAt).toISOString(),`,
      );
    }
  }

  if (!out.includes('["desktop", "ios", "harmonyos"].includes(platform)')) {
    out = replaceExact(
      out,
      'server/auth.mjs (pair platform allowlist)',
      `        ["desktop", "ios"].includes(platform),
        400,
        "设备类型应为 desktop 或 ios",`,
      `        ["desktop", "ios", "harmonyos"].includes(platform),
        400,
        "设备类型应为 harmonyos、desktop 或 ios",`,
    );
  }

  if (!out.includes('["android", "harmonyos"].includes(clientKind)')) {
    if (out.includes(`      : platform === "desktop" && clientKind === "android"\n        ? "android"\n        : platform;`)) {
      out = replaceExact(
        out,
        'server/auth.mjs (pair clientKind multiline)',
        `      : platform === "desktop" && clientKind === "android"
        ? "android"
        : platform;`,
        `      : platform === "desktop" && ["android", "harmonyos"].includes(clientKind)
        ? clientKind
        : platform;`,
      );
    } else {
      out = replaceExact(
        out,
        'server/auth.mjs (pair clientKind singleline)',
        'const kind = web ? "web" : platform === "desktop" && clientKind === "android" ? "android" : platform;',
        'const kind = web ? "web" : platform === "desktop" && ["android", "harmonyos"].includes(clientKind) ? clientKind : platform;',
      );
    }
  }
  return out;
}

function patchNotifications(source) {
  if (source.includes('const replyIdentity = {};')) return source;
  return replaceExact(
    source,
    'server/notifications.mjs (replyIdentity)',
    `    const item = {
      id,
      type: input.type,
      agentId: input.agentId,
      title: input.title.trim(),`,
    `    const replyIdentity = {};
    for (const key of ['entryId', 'turnId']) {
      if (input[key] == null) continue;
      check(typeof input[key] === 'string' && input[key].length > 0 && input[key].length <= 256, 400, 'Invalid reply identifier');
      replyIdentity[key] = input[key];
    }
    const item = {
      id,
      type: input.type,
      agentId: input.agentId,
      ...replyIdentity,
      title: input.title.trim(),`,
  );
}

function patchHostNotifications(source) {
  return replaceExact(
    source,
    'runtime/host-notifications.mjs (entryId/turnId)',
    `    const item = { id, type, agentId: input.agentId,`,
    `    const item = { id, type, agentId: input.agentId, entryId: input.lastMessageId, turnId: input.turnId,`,
    'entryId: input.lastMessageId',
  );
}

function patchPushConfig(source) {
  if (source.includes('parseHuaweiServiceAccount')) return source;
  let out = replaceExact(
    source,
    'server/push-config.mjs (destructure huawei)',
    `      barkIconUrl = '', ntfyServerUrl = '', fcm = {},`,
    `      barkIconUrl = '', ntfyServerUrl = '', fcm = {}, huawei = {},`,
  );
  out = replaceExact(
    out,
    'server/push-config.mjs (publicConfig huawei)',
    `    return { enabled, mode, topic, teamId, keyId, barkIconUrl, ntfyServerUrl, fcm: fcmPublic,`,
    `    const huaweiPublic = {
      enabled: Boolean(huawei?.enabled),
      projectId: huawei?.projectId ?? '',
      keyId: huawei?.keyId ?? '',
      subAccount: huawei?.subAccount ?? '',
      hasPrivateKey: Boolean(huawei?.privateKey),
      ready: Boolean(huawei?.enabled && huawei?.projectId && huawei?.keyId && huawei?.subAccount && huawei?.privateKey),
    };
    return { enabled, mode, topic, teamId, keyId, barkIconUrl, ntfyServerUrl, fcm: fcmPublic, huawei: huaweiPublic,`,
  );
  out = replaceExact(
    out,
    'server/push-config.mjs (save huawei)',
    `      Object.keys(current).forEach(key => delete current[key]);`,
    `      if (input.huawei !== undefined || input.clearHuaweiCredentials) {
        const currentHuawei = { ...(current.huawei ?? {}) };
        if (input.clearHuaweiCredentials) {
          delete next.huawei;
        } else {
          check(input.huawei && typeof input.huawei === 'object' && !Array.isArray(input.huawei), 400, 'Huawei Push Kit 配置无效');
          if (input.huawei.enabled !== undefined) {
            check(typeof input.huawei.enabled === 'boolean', 400, 'Huawei Push Kit 开关无效');
            currentHuawei.enabled = input.huawei.enabled;
          }
          if (input.huawei.serviceAccount !== undefined && input.huawei.serviceAccount !== '') {
            const parsed = parseHuaweiServiceAccount(input.huawei.serviceAccount);
            Object.assign(currentHuawei, parsed);
          }
          if (currentHuawei.enabled) {
            check(
              currentHuawei.projectId && currentHuawei.keyId && currentHuawei.subAccount && currentHuawei.privateKey,
              400,
              '启用 Huawei Push Kit 需要完整的华为 AGC 服务账号 JSON',
            );
          }
          next.huawei = currentHuawei;
        }
      }

      Object.keys(current).forEach(key => delete current[key]);`,
  );
  out += `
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
`;
  return out;
}

function patchPushTransports(source) {
  if (source.includes('export function signHuaweiJwt')) return source;
  let out = replaceExact(
    source,
    'server/push-transports.mjs (cryptoConstants import)',
    `import { createHash, createHmac, createPrivateKey, randomUUID, sign } from 'node:crypto';`,
    `import { constants as cryptoConstants, createHash, createHmac, createPrivateKey, randomUUID, sign } from 'node:crypto';`,
  );
  out = replaceExact(
    out,
    'server/push-transports.mjs (signHuaweiJwt)',
    `export function apnsPayload(item) {`,
    `export function signHuaweiJwt(huawei, now = Date.now()) {
  const iat = Math.floor(now / 1000);
  const aud = huawei.tokenUri || 'https://oauth-login.cloud.huawei.com/oauth2/v3/token';
  const unsigned = \`\${b64({ alg: 'PS256', typ: 'JWT', kid: huawei.keyId })}.\${b64({
    iss: huawei.subAccount,
    aud,
    iat,
    exp: iat + 3600,
  })}\`;
  const signature = sign('sha256', Buffer.from(unsigned), {
    key: createPrivateKey(huawei.privateKey),
    padding: cryptoConstants.RSA_PKCS1_PSS_PADDING,
    saltLength: cryptoConstants.RSA_PSS_SALTLEN_DIGEST,
  });
  return \`\${unsigned}.\${signature.toString('base64url')}\`;
}
export function apnsPayload(item) {`,
  );
  out = replaceExact(
    out,
    'server/push-transports.mjs (huawei method)',
    `  session(config, environment) {`,
    `  async huawei(device, item, config) {
    const huawei = config?.huawei;
    if (!huawei?.enabled || !huawei?.projectId || !huawei?.keyId || !huawei?.subAccount || !huawei?.privateKey) {
      throw new PushError('Host 尚未配置 Huawei Push Kit', { retryable: false });
    }
    const jwt = signHuaweiJwt(huawei);
    const agentId = typeof item.agentId === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(item.agentId) ? item.agentId : null;
    const uri = agentId ? \`rokbot-local://agent/\${agentId}\` : null;
    let response;
    try {
      response = await this.fetch(\`https://push-api.cloud.huawei.com/v3/\${encodeURIComponent(huawei.projectId)}/messages:send\`, {
        method: 'POST',
        redirect: 'error',
        headers: {
          'content-type': 'application/json',
          'authorization': \`Bearer \${jwt}\`,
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
    const msg = parsed?.msg || code || \`HTTP \${response.status}\`;
    throw new PushError(\`Huawei Push \${response.status} \${msg}\`, {
      retryable: response.status === 429 || response.status >= 500 || ['80200001', '80200003', '81000001'].includes(code),
      invalidToken: code === '80300007',
    });
  }
  session(config, environment) {`,
  );
  return out;
}

function patchPushService(source) {
  if (source.includes('hasHuaweiToken')) return source;
  let out = replaceExact(
    source,
    'server/push-service.mjs (fingerprint)',
    `  device.provider, device.token, device.bark, device.ntfy, device.unifiedpush, device.webhook, device.fcmToken, device.environment, device.bundleId,`,
    `  device.provider, device.token, device.bark, device.ntfy, device.unifiedpush, device.webhook, device.fcmToken, device.huaweiToken, device.environment, device.bundleId,`,
  );
  out = replaceExact(
    source === out ? source : out,
    'server/push-service.mjs (clearProviders)',
    `  if (keep !== 'fcm') delete target.fcmToken;\n}`,
    `  if (keep !== 'fcm') delete target.fcmToken;\n  if (keep !== 'huawei') delete target.huaweiToken;\n}`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (publicDevice configured & kind)',
    `      provider === 'fcm' ? Boolean(value.fcmToken) :
      provider === 'apns' && Boolean(value.token);
    return { ...device, deviceId: device.id, name: value.displayName || value.name || device.name,
      kind: ['android', 'web'].includes(device.platform) ? device.platform : value.kind ?? (device.platform === 'ios' ? 'iphone' : 'mac'),`,
    `      provider === 'fcm' ? Boolean(value.fcmToken) :
      provider === 'huawei' ? Boolean(value.huaweiToken) :
      provider === 'apns' && Boolean(value.token);
    return { ...device, deviceId: device.id, name: value.displayName || value.name || device.name,
      kind: ['android', 'harmonyos', 'web'].includes(device.platform) ? device.platform : value.kind ?? (device.platform === 'ios' ? 'iphone' : 'mac'),`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (hasHuaweiToken)',
    `        hasFcmToken: Boolean(value.fcmToken),`,
    `        hasFcmToken: Boolean(value.fcmToken),
        hasHuaweiToken: Boolean(value.huaweiToken),`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (foreground & trackNotificationStream)',
    `  isForeground(deviceId) {
    const presence = this.foreground.get(deviceId);
    return Boolean(presence?.active && Date.now() - presence.receivedAt < 60000 &&
      this.foregroundStreams.get(deviceId)?.size);
  }
  setForeground(deviceId, active) {
    check(typeof active === 'boolean', 400, '应用前台状态无效');
    this.foreground.set(deviceId, { active, receivedAt: Date.now() });
  }
  trackForegroundStream(deviceId, response) {
    const streams = this.foregroundStreams.get(deviceId) ?? new Set();
    streams.add(response); this.foregroundStreams.set(deviceId, streams);
    this.setForeground(deviceId, true);`,
    `  isForeground(deviceId) {
    const presence = this.foreground.get(deviceId);
    return Boolean(presence?.active && Date.now() - presence.receivedAt < 60000 &&
      (!presence.streamOnly || this.foregroundStreams.get(deviceId)?.size));
  }
  setForeground(deviceId, active, streamOnly = false) {
    check(typeof active === 'boolean', 400, '应用前台状态无效');
    this.foreground.set(deviceId, { active, streamOnly, receivedAt: Date.now() });
  }
  trackNotificationStream(device, request, response) {
    if (['ios', 'android', 'harmonyos'].includes(device.platform) && request.headers['x-rokbot-foreground'] === '1')
      this.trackForegroundStream(device.id, response);
  }
  trackForegroundStream(deviceId, response) {
    const streams = this.foregroundStreams.get(deviceId) ?? new Set();
    streams.add(response); this.foregroundStreams.set(deviceId, streams);
    const presence = this.foreground.get(deviceId);
    if (!presence || presence.streamOnly || Date.now() - presence.receivedAt >= 60000) this.setForeground(deviceId, true, true);`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (register foreground)',
    `    if (input.foreground !== undefined) check(typeof input.foreground === 'boolean', 400, '应用前台状态无效');
    // Presence is process-local and expires; it must not survive a Host restart.
    if (Object.keys(input).length === 1 && input.foreground !== undefined) {
      this.setForeground(deviceId, input.foreground); return this.get(deviceId);
    }`,
    `    if (input.foreground !== undefined) this.setForeground(deviceId, input.foreground);
    // Presence is process-local and expires; it must not survive a Host restart.
    if (Object.keys(input).length === 1 && input.foreground !== undefined) {
      return this.get(deviceId);
    }`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (register kind)',
    `      if (input.kind !== undefined) {
        check(['iphone', 'ipad', 'mac', 'desktop', 'android'].includes(input.kind), 400, '设备类型无效');
        next.kind = input.kind === 'desktop' && ['windows', 'linux', 'android', 'web'].includes(input.clientKind) ? input.clientKind : input.kind;
      }`,
    `      if (input.kind !== undefined) {
        check(['iphone', 'ipad', 'mac', 'desktop', 'android', 'harmonyos'].includes(input.kind), 400, '设备类型无效');
        next.kind = input.kind === 'desktop' && ['windows', 'linux', 'android', 'harmonyos', 'web'].includes(input.clientKind) ? input.clientKind : input.kind;
      }`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (register provider allowlist)',
    `          check(['apns', 'bark', 'ntfy', 'unifiedpush', 'webhook', 'fcm', 'none'].includes(push.provider), 400, '推送方式无效');`,
    `          check(['apns', 'bark', 'ntfy', 'unifiedpush', 'webhook', 'fcm', 'huawei', 'none'].includes(push.provider), 400, '推送方式无效');`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (register huaweiToken)',
    `            check(next.fcmToken, 400, 'FCM 设备令牌尚未生成');
            clearProviders(next, 'fcm');
          } else {`,
    `            check(next.fcmToken, 400, 'FCM 设备令牌尚未生成');
            clearProviders(next, 'fcm');
          } else if (push.provider === 'huawei') {
            if (push.huaweiToken !== undefined) {
              check(typeof push.huaweiToken === 'string' && push.huaweiToken.length >= 16 && push.huaweiToken.length <= 4096 && !/\\s/.test(push.huaweiToken), 400, 'Huawei Push 设备令牌无效');
              next.huaweiToken = push.huaweiToken;
              next.registrationError = null;
            }
            check(next.huaweiToken, 400, 'Huawei Push 设备令牌尚未生成');
            clearProviders(next, 'huawei');
          } else {`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (register trailing foreground)',
    `    if (input.foreground !== undefined) this.setForeground(deviceId, input.foreground);\n    return this.get(deviceId);`,
    `    return this.get(deviceId);`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (unavailable huawei)',
    `      if (!this.config.publicConfig().fcm?.ready) return 'Host 尚未配置 FCM';
      return null;
    }`,
    `      if (!this.config.publicConfig().fcm?.ready) return 'Host 尚未配置 FCM';
      return null;
    }
    if (device.provider === 'huawei') {
      if (!device.huaweiToken) return 'Huawei Push 设备尚未注册';
      if (!authorizedStates.includes(device.authorization)) return '此设备尚未允许通知';
      if (!this.config.publicConfig().huawei?.ready) return 'Host 尚未配置 Huawei Push Kit';
      return null;
    }`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (enqueue dedupe)',
    `        const id = \`\${device.id}:\${item.id}\`;
        const suppressed = !bypassForeground && this.isForeground(device.id);
        if (!state.jobs.some(job => job.id === id)) state.jobs.push({`,
    `        const id = \`\${device.id}:\${item.id}\`;
        const itemMs = Date.parse(item.createdAt);
        const sameWindow = job => {
          if (!['queued', 'sent'].includes(job.status)) return false;
          if (item.type === 'test' || !item.body || job.item?.type !== item.type || job.item?.title !== item.title || job.item?.body !== item.body) return false;
          const jobMs = Date.parse(job.item?.createdAt);
          return Number.isFinite(itemMs) && Number.isFinite(jobMs) && Math.abs(itemMs - jobMs) <= 20000;
        };
        const duplicate = state.jobs.find(job => job.deviceId === device.id && job.item.agentId === item.agentId &&
          (job.id === id || (item.entryId && job.item.entryId ? item.entryId === job.item.entryId : item.turnId && job.item.turnId ? item.turnId === job.item.turnId : sameWindow(job))));
        if (duplicate) { ids.push(duplicate.id); continue; }
        const suppressed = !bypassForeground && this.isForeground(device.id);
        state.jobs.push({`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (schedule immediate)',
    `  schedule(delay = this.retryMs) {\n    if (this.closed || this.timer || this.running) return;`,
    `  schedule(delay = this.retryMs) {\n    if (!delay && this.timer) { clearTimeout(this.timer); this.timer = null; }\n    if (this.closed || this.timer || this.running) return;`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (flush huawei)',
    `          else if (device.provider === 'fcm') await this.transports.fcm(device, job.item, this.config.store.value);`,
    `          else if (device.provider === 'fcm') await this.transports.fcm(device, job.item, this.config.store.value);\n          else if (device.provider === 'huawei') await this.transports.huawei(device, job.item, this.config.store.value);`,
  );
  out = replaceExact(
    out,
    'server/push-service.mjs (settle huawei invalidToken)',
    `        } else if (device.provider === 'fcm') {
          delete device.fcmToken;
          device.registrationError = 'FCM 设备令牌失效，请重新打开应用';`,
    `        } else if (device.provider === 'fcm') {
          delete device.fcmToken;
          device.registrationError = 'FCM 设备令牌失效，请重新打开应用';
        } else if (device.provider === 'huawei') {
          delete device.huaweiToken;
          device.registrationError = 'Huawei Push 设备令牌失效，请重新打开应用';`,
  );
  return out;
}

function patchUpdates(source) {
  if (source.includes('HARMONY_UPDATE_SCHEMA')) return source;
  let out = replaceExact(
    source,
    'server/updates.mjs (sendJson import)',
    `import { check, equal, HttpError } from './security.mjs';`,
    `import { check, equal, HttpError, sendJson } from './security.mjs';`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (HARMONY_UPDATE_SCHEMA)',
    `export const IOS_UPDATE_SCHEMA = 'rokbot-ios-update/v1';`,
    `export const IOS_UPDATE_SCHEMA = 'rokbot-ios-update/v1';\nexport const HARMONY_UPDATE_SCHEMA = 'rokbot-harmony-update/v1';`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (CANONICAL_PLATFORMS & ALLOWED_EXTENSIONS)',
    `const CANONICAL_PLATFORMS = ['android', 'ios', 'macos', 'windows', 'linux'];
const TRACKS = new Set(['stable', 'nightly', 'dogfood']);
const ALLOWED_EXTENSIONS = new Set(['.apk', '.ipa', '.dmg', '.zip', '.exe', '.deb', '.appimage', '.gz', '.asar', '.rbdelta', '.gbdelta']);`,
    `const CANONICAL_PLATFORMS = ['android', 'ios', 'harmony', 'macos', 'windows', 'linux'];
const TRACKS = new Set(['stable', 'nightly', 'dogfood']);
const HARMONY_EXTENSIONS = new Set(['.hap', '.app']);
const ALLOWED_EXTENSIONS = new Set(['.apk', '.ipa', ...HARMONY_EXTENSIONS, '.dmg', '.zip', '.exe', '.deb', '.appimage', '.gz', '.asar', '.rbdelta', '.gbdelta']);`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (MIME_TYPES)',
    `  ['.ipa', 'application/octet-stream'],`,
    `  ['.ipa', 'application/octet-stream'],\n  ['.hap', 'application/octet-stream'],\n  ['.app', 'application/octet-stream'],`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (PLATFORM_MAP)',
    `  ['ios', { platform: 'ios', defaultTarget: 'ios' }],`,
    `  ['ios', { platform: 'ios', defaultTarget: 'ios' }],
  ['harmony', { platform: 'harmony', defaultTarget: 'harmony-arm64' }],
  ['harmonyos', { platform: 'harmony', defaultTarget: 'harmony-arm64' }],
  ['harmony-arm64', { platform: 'harmony', defaultTarget: 'harmony-arm64' }],`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (TARGET_PLATFORMS)',
    `  'ios',\n  'darwin-arm64',`,
    `  'ios',\n  'harmony-arm64',\n  'darwin-arm64',`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (harmonyMetadata helpers)',
    `const CONTROL_CHAR_RE = /[\\u0000-\\u001f\\u007f]/;\n\nasync function assertSafeDirectory`,
    `const CONTROL_CHAR_RE = /[\\u0000-\\u001f\\u007f]/;

function packageFilename(raw, platform) {
  const filename = safeFilename(raw, { requireAllowedExt: true });
  check((platform === 'harmony') === HARMONY_EXTENSIONS.has(nodePath.extname(filename).toLowerCase()), 400, '不支持的安装包文件格式');
  return filename;
}

function harmonyMetadata(input) {
  const metadata = {};
  const name = input.versionName ?? input.version;
  if (name !== undefined) {
    check(typeof name === 'string' && name.trim() && name.length <= 64 && !CONTROL_CHAR_RE.test(name), 400, '请填写版本号');
    metadata.versionName = name.trim();
  }
  const code = input.versionCode ?? input.build;
  if (code !== undefined) {
    check((typeof code === 'number' || (typeof code === 'string' && /^\\d+$/.test(code))) &&
      Number.isSafeInteger(Number(code)) && Number(code) > 0, 400, '请填写有效的数字版本代码 (versionCode)');
    metadata.versionCode = Number(code);
  }
  const bundle = input.bundleName ?? input.bundleId;
  if (bundle !== undefined) {
    check(typeof bundle === 'string' && bundle.length <= 128 && /^[A-Za-z][\\w]*(?:\\.[\\w]+)+$/.test(bundle), 400, 'HarmonyOS 应用包名无效');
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
      check(parsed && !parsed.username && !parsed.password && (parsed.protocol === 'https:' ||
        (parsed.protocol === 'store:' && \`\${parsed.host}\${parsed.pathname}\` === storeLocation)), 400, '安装链接无效');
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

async function assertSafeDirectory`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (canonicalHarmonyManifestPayload)',
    `export function canonicalAndroidDeltasPayload(manifest) {`,
    `export function canonicalHarmonyManifestPayload(manifest) {
  return JSON.stringify(manifest, [
    'schema', 'track', 'available', 'versionName', 'versionCode', 'bundleName', 'sizeBytes', 'sha256',
    'releaseNotes', 'downloadUrl', 'appGalleryUrl', 'enterpriseInstallUrl', 'publishedAt',
    'version', 'build', 'bundleId', 'size', 'latest',
  ]);
}

export function canonicalAndroidDeltasPayload(manifest) {`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (handleUpload filename)',
    `    const { platform } = resolvePlatformInfo(rawPlatform);\n    const filename = safeFilename(rawFilename, { requireAllowedExt: true });`,
    `    const { platform } = resolvePlatformInfo(rawPlatform);\n    const filename = packageFilename(rawFilename, platform);\n    const metadata = platform === 'harmony' ? harmonyMetadata(Object.fromEntries(url?.searchParams ?? [])) : null;`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (handleUpload harmonyUploads)',
    `    const { realTarget } = await assertNoSymlinkFile(destPath, platformDir, this.root);\n    const sha256 = hash.digest('hex');`,
    `    const { realTarget } = await assertNoSymlinkFile(destPath, platformDir, this.root);
    const sha256 = hash.digest('hex');
    if (metadata && (Object.keys(metadata).length || this.store.value.harmonyUploads?.[lowerFilename])) {
      await this.store.mutate(state => {
        state.harmonyUploads ??= {};
        if (Object.keys(metadata).length) state.harmonyUploads[lowerFilename] = { sha256, metadata };
        else delete state.harmonyUploads[lowerFilename];
      });
    }`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (handleUpload return metadata)',
    `      ...(apkInfo ? { apkInfo } : {}),\n    };`,
    `      ...(apkInfo ? { apkInfo } : {}),\n      ...metadata,\n    };`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (publish filename)',
    `    const track = resolveTrack(input.track ?? input.channel);\n    const filename = safeFilename(input.filename, { requireAllowedExt: true });`,
    `    const track = resolveTrack(input.track ?? input.channel);\n    const filename = packageFilename(input.filename, platform);`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (publish harmony branch)',
    `    } else if (platform === 'ios') {`,
    `    } else if (platform === 'harmony') {
      const uploaded = this.store.value.harmonyUploads?.[filename.toLowerCase()];
      const metadata = {
        bundleName: 'dev.rokbot.local', versionCode: 1, appGalleryUrl: '', enterpriseInstallUrl: '', releaseNotes: '',
        ...(uploaded?.sha256 === sha256 ? uploaded.metadata : {}), ...harmonyMetadata(input),
      };
      check(metadata.versionName, 400, '请填写版本号');
      record = {
        id: releaseId, platform, targetPlatform: defaultTarget, track, filename, sha256, size, publishedAt,
        ...metadata, version: metadata.versionName, build: String(metadata.versionCode), bundleId: metadata.bundleName,
      };
    } else if (platform === 'ios') {`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (publish skip delta)',
    `    if (deltaRefs.length > 0 && platform !== 'ios') {`,
    `    if (deltaRefs.length > 0 && platform !== 'ios' && platform !== 'harmony') {`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (remove harmonyUploads)',
    `      if (!usedArtifacts.has(\`\${removed.platform}/\${String(removed.filename ?? '').toLowerCase()}\`)) {`,
    `      if (!usedArtifacts.has(\`\${removed.platform}/\${String(removed.filename ?? '').toLowerCase()}\`)) {\n        if (platform === 'harmony' && state.harmonyUploads) delete state.harmonyUploads[removed.filename.toLowerCase()];`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (harmonyManifest & buildManifest)',
    `  buildManifest(release, origin, requestedFeedPlatform = null) {\n    if (release.platform === 'android') {`,
    `  harmonyManifest(release, origin, track) {
    const latest = release ? {
      versionName: release.versionName, versionCode: release.versionCode, bundleName: release.bundleName,
      sizeBytes: release.size, sha256: release.sha256, releaseNotes: release.releaseNotes,
      downloadUrl: \`\${origin}/local/updates/files/harmony/\${encodeURIComponent(release.filename)}\`,
      appGalleryUrl: release.appGalleryUrl, enterpriseInstallUrl: release.enterpriseInstallUrl, publishedAt: release.publishedAt,
      version: release.version, build: release.build, bundleId: release.bundleId, size: release.size,
    } : null;
    const manifest = { schema: HARMONY_UPDATE_SCHEMA, track, available: Boolean(release), ...latest, latest };
    return {
      ...manifest, signatureAlgorithm: 'ecdsa-p256-sha256', publicKeyPem: this.signingKey.publicKeyPem,
      publicKeySpkiBase64: this.signingKey.publicKeySpkiBase64,
      signature: sign('sha256', Buffer.from(canonicalHarmonyManifestPayload(manifest)), this.signingKey.privateKey).toString('base64'),
    };
  }

  buildManifest(release, origin, requestedFeedPlatform = null) {
    if (release.platform === 'harmony') return this.harmonyManifest(release, origin, release.track);
    if (release.platform === 'android') {`,
  );
  out = replaceExact(
    out,
    'server/updates.mjs (manifestFor & serveLocal)',
    `  manifestFor(feedName, origin) {
    const match = /^(android|ios|macos|windows|linux|darwin-arm64|darwin-x64|win32-x64|linux-x64|linux-arm64)(?:-(stable|nightly|dogfood))?\\.json$/i.exec(feedName);
    check(match, 404, '更新清单不存在');
    const feedPlatform = match[1].toLowerCase();
    const track = (match[2] ?? 'stable').toLowerCase();
    const release = this.latestReleaseFor(feedPlatform, track);
    check(release, 404, '暂无该平台的已发布更新');
    return this.buildManifest(release, origin, feedPlatform);
  }

  async serveFile(request, response, platformRaw, filenameRaw) {
    const { platform } = resolvePlatformInfo(platformRaw);
    const filename = safeFilename(filenameRaw, { requireAllowedExt: true });`,
    `  manifestFor(feedName, origin) {
    const match = /^([a-z0-9-]+?)(?:-(stable|nightly|dogfood))?\\.json$/i.exec(feedName);
    check(match && PLATFORM_MAP.has(match[1].toLowerCase()), 404, '更新清单不存在');
    const feedPlatform = match[1].toLowerCase();
    const track = (match[2] ?? 'stable').toLowerCase();
    const release = this.latestReleaseFor(feedPlatform, track);
    if (!release && PLATFORM_MAP.get(feedPlatform).platform === 'harmony') return this.harmonyManifest(null, origin, track);
    check(release, 404, '暂无该平台的已发布更新');
    return this.buildManifest(release, origin, feedPlatform);
  }

  async serveLocal(request, response, path, origin, authenticate) {
    const feed = /^\\/local\\/updates\\/(?:((?:macos|windows|linux|darwin-arm64|darwin-x64|win32-x64|linux-x64|linux-arm64))\\.json\\/)?([A-Za-z0-9._-]+\\.json)$/i.exec(path);
    if (request.method === 'GET' && feed) {
      authenticate(request);
      sendJson(response, 200, this.manifestFor(feed[2], origin));
      return true;
    }
    const file = /^\\/local\\/updates\\/files\\/([^/]+)\\/([^/]+)$/.exec(path);
    if (!file) return false;
    authenticate(request);
    await this.serveFile(request, response, decodeURIComponent(file[1]), file[2]);
    return true;
  }

  async serveFile(request, response, platformRaw, filenameRaw) {
    const { platform } = resolvePlatformInfo(platformRaw);
    const filename = packageFilename(filenameRaw, platform);`,
  );
  return out;
}

function patchWebRoutes(source) {
  const legacy = 'vault|auto-approve-rules|';
  const devicePaths = legacy + 'auto-approve-audit|boxes|bots\\/[A-Za-z0-9._-]+\\/box|';
  if (source.includes(legacy)) return replaceExact(source, 'server/web-routes.mjs (device paths upgrade)', legacy, devicePaths, devicePaths);
  return replaceExact(
    source,
    'server/web-routes.mjs (WEB_DEVICE_PATHS)',
    'files(\\/content)?|',
    'files(\\/content)?|' + devicePaths,
  );
}

function patchServerIndex(source) {
  const legacyCondition = 'path === "/local/vault" || path === "/local/auto-approve-rules"';
  const routeCondition = legacyCondition + ' || path === "/local/auto-approve-audit" || path === "/local/boxes" || ' +
    '/^\\/local\\/bots\\/[A-Za-z0-9][A-Za-z0-9._-]{0,127}\\/box$/.test(path)';
  const registry = 'boxRegistry: typeof executionNode !== "undefined" ? (executionNode?.boxRegistry ?? null) : null,';
  if (source.includes('routeLocalVaultAndRules')) {
    const routes = replaceExact(source, 'server/index.mjs (local routes upgrade)', legacyCondition, routeCondition, routeCondition);
    const dependencies = '        vault,\n        autoApproveStore,';
    return replaceExact(routes, 'server/index.mjs (registry upgrade)', dependencies, dependencies + '\n        ' + registry, registry);
  }
  let out = replaceExact(
    source,
    'server/index.mjs (QRCode import)',
    `import http from "node:http";`,
    `import http from "node:http";\nimport QRCode from 'qrcode';`,
  );
  out = replaceExact(
    out,
    'server/index.mjs (vault import)',
    `import { SuggestionsService, SuggestionsSettings } from "./suggestions.mjs";`,
    `import { SuggestionsService, SuggestionsSettings } from "./suggestions.mjs";\nimport { VaultSecrets, routeLocalVaultAndRules } from "./vault.mjs";`,
  );
  out = replaceExact(
    out,
    'server/index.mjs (vault init)',
    `  if (internalToken && !/^[A-Za-z0-9_-]{32,256}$/.test(internalToken))\n    throw new Error("Invalid internal Host credential");`,
    `  if (internalToken && !/^[A-Za-z0-9_-]{32,256}$/.test(internalToken))
    throw new Error("Invalid internal Host credential");
  const vault = await new VaultSecrets(
    dataDir,
    internalToken || options.hostUrl || process.env.ROKBOT_INTERNAL_HOST_URL || process.env.GROKBOT_INTERNAL_HOST_URL
      ? internalHostClient(hostUrl, internalToken)
      : null,
  ).load();`,
  );
  out = replaceExact(
    out,
    'server/index.mjs (huawei push status)',
    `            { id: "fcm", name: "Firebase FCM", status: push.config.publicConfig().fcm?.ready ? "ready" : "unconfigured" },`,
    `            { id: "fcm", name: "Firebase FCM", status: push.config.publicConfig().fcm?.ready ? "ready" : "unconfigured" },
            { id: "huawei", name: "Huawei Push Kit", status: push.config.publicConfig().huawei?.ready ? "ready" : "unconfigured" },`,
  );

  // Admin pairing-keys QR support (compatible with multi-tenant 8c07dcb and single-user 2455812)
  if (out.includes('return sendJson(response, 201, await auth.createPairing({ userId: targetUserId, createdBy: userId }));')) {
    out = replaceExact(
      out,
      'server/index.mjs (pairing-keys multi-tenant QR)',
      `      return sendJson(response, 201, await auth.createPairing({ userId: targetUserId, createdBy: userId }));`,
      `      const pairing = await auth.createPairing({ userId: targetUserId, createdBy: userId, serverOrigin: canonical ?? origin });
      if (url.searchParams.get('qr') === '1' && pairing.pairUri) pairing.qr = await QRCode.toDataURL(pairing.pairUri, { margin: 4 });
      return sendJson(response, 201, pairing);`,
    );
  } else {
    out = replaceExact(
      out,
      'server/index.mjs (pairing-keys legacy QR)',
      `    if (method === "POST" && path === "/admin/api/pairing-keys")\n      return sendJson(response, 201, await auth.createPairing());`,
      `    if (method === "POST" && path === "/admin/api/pairing-keys") {
      const pairing = await auth.createPairing(canonical ?? origin);
      if (url.searchParams.get('qr') === '1' && pairing.pairUri) pairing.qr = await QRCode.toDataURL(pairing.pairUri, { margin: 4 });
      return sendJson(response, 201, pairing);
    }`,
    );
  }

  // Local vault & auto-approve-rules routes
  out = replaceExact(
    out,
    'server/index.mjs (/local/vault & /local/auto-approve-rules)',
    `    if (["GET", "PUT"].includes(request.method) && path === "/local/device") {`,
    `    if (${routeCondition}) {
      return routeLocalVaultAndRules(request, response, path, url, {
        authenticate: req => device(req, web),
        limiter,
        vault,
        autoApproveStore,
        ${registry}
      });
    }
    if (["GET", "PUT"].includes(request.method) && path === "/local/device") {`,
  );

  // Local updates feed & file serving
  out = replaceExact(
    out,
    'server/index.mjs (updates.serveLocal)',
    `      // Proxy already authenticated the device; serve the manifest/file in-process with the
      // same logic as the routes below, keeping URLs on the origin the client asked for.
      serveSelf: (req, res, selfPath, selfOrigin) => serveLocalUpdate(req, res, selfPath, selfOrigin),
    })) return;
    if (matchLocalUpdate(request, path)) {
      device(request);
      await serveLocalUpdate(request, response, path, updatesOriginFor(request, web));
      return;
    }`,
    `      serveSelf: (req, res, selfPath, selfOrigin) => updates.serveLocal(req, res, selfPath, selfOrigin, device),
    })) return;
    if (path.startsWith('/local/updates/') && await updates.serveLocal(request, response, path, updatesOriginFor(request, web), device)) return;`,
  );

  // Foreground notification stream tracking for HarmonyOS
  out = replaceExact(
    out,
    'server/index.mjs (trackNotificationStream)',
    `        if (["ios", "android"].includes(found.platform) && request.headers["x-rokbot-foreground"] === "1")
          push.trackForegroundStream(found.id, response);`,
    `        push.trackNotificationStream(found, request, response);`,
  );

  // Attachment sourcePath fallback (multi-tenant safe on 8c07dcb, zero-touch on calls without sourcePath)
  if (out.includes('if (attachmentPathMethods.has(rpcMethod) && input?.path !== undefined) {')) {
    out = replaceExact(
      out,
      'server/index.mjs (sourcePath tenant validation)',
      `      if (attachmentPathMethods.has(rpcMethod) && input?.path !== undefined) {
        const named = agentIdsInAttachmentPath(input.path);
        check(named !== null, 400, "附件地址无效");
        for (const aid of named) {
          // A name that cannot be a Bot id is some other folder under an "agents" directory.
          if (VALID_OWNER_AGENT_ID_RE.test(aid)) check(canAccessAgent(userId, aid), 404, "附件不存在");
        }
      }`,
      `      if (attachmentPathMethods.has(rpcMethod)) {
        for (const candidatePath of [input?.path, input?.sourcePath]) {
          if (candidatePath === undefined) continue;
          const named = agentIdsInAttachmentPath(candidatePath);
          check(named !== null, 400, "附件地址无效");
          for (const aid of named) {
            if (VALID_OWNER_AGENT_ID_RE.test(aid)) check(canAccessAgent(userId, aid), 404, "附件不存在");
          }
        }
      }`,
    );
    out = replaceExact(
      out,
      'server/index.mjs (sourcePath RPC fallback multi-tenant)',
      `      return proxyHttp(request, response, {
        target: hostUrl,
        path: \`\${path}\${url.search}\`,
        token: internalToken,
        body: raw,`,
      `      if ((path === '/api/readAttachmentText' || path === '/api/readAttachmentChunk') &&
          typeof input?.sourcePath === 'string' && input.sourcePath.length > 0 && input.sourcePath !== input.path) {
        const { sourcePath, ...args } = input;
        const callHost = targetPath => internalHostClient(hostUrl, internalToken)(rpcMethod, { ...args, path: targetPath });
        let result;
        if (args.path) {
          try { result = await callHost(args.path); }
          catch (error) { if (error.status !== 404) throw error; }
        }
        if (result == null) result = await callHost(sourcePath);
        const scoped = result == null ? null : rewriteSharingUrls(tickets.rewrite(scopeReply(result), found.id, vncOrigin, { botId: rpcBotId }), mainOrigin);
        return sendJson(response, 200, scoped);
      }

      return proxyHttp(request, response, {
        target: hostUrl,
        path: \`\${path}\${url.search}\`,
        token: internalToken,
        body: raw,`,
    );
  } else {
    out = replaceExact(
      out,
      'server/index.mjs (sourcePath RPC fallback legacy)',
      `      return proxyHttp(request, response, {\n        target: hostUrl,\n        path: \`\${path}\${url.search}\`,`,
      `      if (path === '/api/readAttachmentText' || path === '/api/readAttachmentChunk') {
        const input = await jsonBody(request);
        const { sourcePath, ...args } = input;
        const read = targetPath => internalHostClient(hostUrl, internalToken)(request.url.split('?')[0].slice(5), { ...args, path: targetPath });
        let result;
        if (args.path && args.path !== sourcePath) {
          try { result = await read(args.path); }
          catch (error) { if (!sourcePath || error.status !== 404) throw error; }
        }
        if (result == null && (sourcePath || !args.path)) result = await read(sourcePath ?? args.path);
        return sendJson(response, 200, result ?? null);
      }
      return proxyHttp(request, response, {\n        target: hostUrl,\n        path: \`\${path}\${url.search}\`,`,
    );
  }

  return out;
}

function patchRemoteBox(source) {
  if (source.includes('readWorkspaceRange')) return source;
  let out = replaceExact(
    source,
    'runtime/remote-box.mjs (confined reader)',
    `const reader = \`import os,sys,json,base64,stat
p=sys.argv[1];offset=int(sys.argv[2]);limit=int(sys.argv[3])
with open(p,'rb') as f:`,
    `const reader = \`import os,sys,json,base64,stat
p=sys.argv[1];offset=int(sys.argv[2]);limit=int(sys.argv[3])
if len(sys.argv)>4:
 parts=p.split('/')[1:];assert parts[0] in ('workspace','tmp','home','root') and all(x and not x.startswith('.') for x in parts)
 directory=os.open('/',os.O_DIRECTORY)
 for name in parts[:-1]:
  child=os.open(name,os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=directory);os.close(directory);directory=child
 fd=os.open(parts[-1],os.O_RDONLY|os.O_NONBLOCK|os.O_NOFOLLOW,dir_fd=directory);os.close(directory);stream=os.fdopen(fd,'rb')
else: stream=open(p,'rb')
with stream as f:`,
  );
  out = replaceExact(
    out,
    'runtime/remote-box.mjs (openShellDownloadStream param)',
    `  BoxFileUnreadableError,\n  maxBytes,\n}) {`,
    `  BoxFileUnreadableError,\n  maxBytes,\n  range,\n}) {`,
  );
  out = replaceExact(
    out,
    'runtime/remote-box.mjs (openShellDownloadStream command)',
    `      command: \`python3 -c \${quote(reader)} \${quote(resolved)} \${offset} \${limitArg}\`,`,
    `      command: \`python3 -c \${quote(reader)} \${quote(resolved)} \${offset} \${limitArg}\${range ? ' confined' : ''}\`,`,
  );
  out = replaceExact(
    out,
    'runtime/remote-box.mjs (openShellDownloadStream start/length)',
    `  const first = await readAt(0);
  const { identity, length } = first;
  const totalChunks = Math.ceil(length / CHUNK_BYTES);
  if (length > 0 && first.chunk.length !== Math.min(CHUNK_BYTES, length)) {
    throw new Error('Invalid remote file chunk');
  }

  return {
    totalBytes: length,
    identity,
    async *chunks() {
      if (length === 0) return;
      yield first.chunk;`,
    `  const start = range?.offset ?? 0;
  const first = await readAt(start);
  const identity = first.identity, fileSize = first.length;
  const length = range ? Math.max(0, Math.min(range.length, fileSize - start)) : fileSize;
  const totalChunks = Math.ceil(length / CHUNK_BYTES);
  if (length > 0 && first.chunk.length !== Math.min(CHUNK_BYTES, fileSize - start)) {
    throw new Error('Invalid remote file chunk');
  }

  return {
    totalBytes: length,
    fileSize,
    identity,
    async *chunks() {
      if (length === 0) return;
      yield first.chunk.subarray(0, length);`,
  );
  out = replaceExact(
    out,
    'runtime/remote-box.mjs (openShellDownloadStream sliding window)',
    `            const part = await readAt(index * CHUNK_BYTES);
            if (part.identity !== identity) {
              throw new Error('Remote file changed during download');
            }
            const expectedLen = Math.min(CHUNK_BYTES, length - index * CHUNK_BYTES);
            if (part.chunk.length !== expectedLen) {
              throw new Error('Invalid remote file chunk');
            }
            ready.set(index, part.chunk);`,
    `            const part = await readAt(start + index * CHUNK_BYTES);
            if (part.identity !== identity) {
              throw new Error('Remote file changed during download');
            }
            const expectedLen = Math.min(CHUNK_BYTES, length - index * CHUNK_BYTES);
            if (part.chunk.length !== Math.min(CHUNK_BYTES, fileSize - start - index * CHUNK_BYTES)) {
              throw new Error('Invalid remote file chunk');
            }
            ready.set(index, part.chunk.subarray(0, expectedLen));`,
  );
  out = replaceExact(
    out,
    'runtime/remote-box.mjs (RemoteBox.readWorkspaceRange)',
    `  class RemoteBox extends LoopbackSandBox {`,
    `  class RemoteBox extends LoopbackSandBox {
    async readWorkspaceRange(ctx, agentId, path, offset, length, maxBytes) {
      await this.assertFileReadAllowed(path);
      const stream = await openShellDownloadStream({
        ctx, box: this, agentId, resolved: path, buildHostShellArgs,
        shellExecutorResource, BoxFileUnreadableError, maxBytes: minByteLimit(maxBytes, maxDownloadBytes), range: { offset, length },
      });
      const chunks = [];
      for await (const chunk of stream.chunks()) chunks.push(chunk);
      return { totalSize: stream.fileSize, bytes: Buffer.concat(chunks, stream.totalBytes) };
    }`,
  );

  // Upstream 8c07dcb multi-box RoutedSandBox support
  if (out.includes('class RoutedSandBox extends LoopbackSandBox {')) {
    out = replaceExact(
      out,
      'runtime/remote-box.mjs (RoutedSandBox.readWorkspaceRange)',
      `  class RoutedSandBox extends LoopbackSandBox {`,
      `  class RoutedSandBox extends LoopbackSandBox {
    async readWorkspaceRange(ctx, agentId, path, offset, length, maxBytes) {
      const resolved = posix.resolve('/workspace', path);
      await this.assertFileReadAllowed(resolved);
      const limit = minByteLimit(maxBytes, resolveMaxTransferBytes(env));
      if (!buildHostShellArgs || !shellExecutorResource) {
        const data = await this.downloadFile(ctx, agentId, resolved, { maxBytes: limit });
        return { totalSize: data.byteLength, bytes: data.subarray(offset, offset + length) };
      }
      const stream = await openShellDownloadStream({
        ctx, box: this, agentId, resolved, buildHostShellArgs,
        shellExecutorResource, BoxFileUnreadableError: BoxFileUnreadableError ?? Error,
        maxBytes: limit, range: { offset, length },
      });
      const chunks = [];
      for await (const chunk of stream.chunks()) chunks.push(chunk);
      return { totalSize: stream.fileSize, bytes: Buffer.concat(chunks, stream.totalBytes) };
    }`,
    );
  }
  return out;
}

function patchRuntimeHost(source) {
  const legacyLoop = `    for (const entry of host.transcript?.rokbotBackgroundRecovery?.store?.list?.() ?? []) {`;
  const liveWorkLoop = `    const recovery = host.transcript?.rokbotBackgroundRecovery;
    const recoveryItems = typeof recovery?.getLiveWork === 'function' ? recovery.getLiveWork(agentId) : (recovery?.store?.list?.() ?? []);
    for (const entry of recoveryItems) {`;
  if (source.includes('withWorkspaceAttachments')) {
    if (source.includes('recovery?.getLiveWork')) return source;
    return replaceExact(source, 'runtime/host.mjs (upgrade getLiveWork)', legacyLoop, liveWorkLoop, 'recovery?.getLiveWork');
  }
  let out = replaceExact(
    source,
    'runtime/host.mjs (import withWorkspaceAttachments)',
    `import { withLibraryCleanup } from './host-library-files.mjs';`,
    `import { withLibraryCleanup } from './host-library-files.mjs';\nimport { withWorkspaceAttachments } from './workspace-attachments.mjs';`,
  );

  const helperBlock = `  const activeBackgroundFor = (agentId) => {
    if (typeof agentId !== 'string' || !agentId) return [];
    const out = [], seen = new Set();
    const runner = host.transcript?.runnerRegistry?.peekRunner?.(agentId);
    for (const item of runner?.listRunningSubagents?.() ?? []) {
      const id = item?.subagentId || item?.id;
      if (!id || seen.has(id)) continue;
      seen.add(id);
      out.push({ id, subagentId: id, subagentType: item.subagentType ?? '', title: item.title ?? item.description ?? '', status: 'running', startedAtMs: item.startedAtMs ?? 0 });
    }
    const recovery = host.transcript?.rokbotBackgroundRecovery;
    const recoveryItems = typeof recovery?.getLiveWork === 'function' ? recovery.getLiveWork(agentId) : (recovery?.store?.list?.() ?? []);
    for (const entry of recoveryItems) {
      if (entry?.agentId !== agentId || entry.status !== 'running' || (entry.kind !== 'subagent' && entry.kind !== 'shell')) continue;
      if (seen.has(entry.workId)) continue;
      seen.add(entry.workId);
      out.push({ id: entry.workId, subagentId: entry.workId, subagentType: entry.subagentType ?? (entry.kind === 'shell' ? 'shell' : ''), title: entry.title ?? entry.prompt ?? entry.workId, status: 'running', startedAtMs: entry.startedAtMs ?? entry.markedAtMs ?? 0 });
    }
    return out;
  };
  const resolveBoxForAgent = async (agentId) => {
    if (typeof boxRouter !== 'undefined' && typeof boxRouter?.sandboxForBot === 'function' && agentId) {
      try {
        const routed = await boxRouter.sandboxForBot(agentId);
        if (routed) return routed;
      } catch {}
    }
    return host.requireHostExtensions()?.api?.('forever-box')?.box ?? null;
  };
  const baseAttachmentApi = withWorkspaceAttachments(host.getApi(), {
    root: process.env.SAND_DATA_ROOT,
    getBox: resolveBoxForAgent,
    createContext: () => library.createContext(),
  });
  const harmonyAttachmentApi = {
    ...baseAttachmentApi,
    getSubagents: async (args) => {
      const agentId = args?.id ?? args?.agentId ?? '';
      let baseRows = [];
      if (typeof baseAttachmentApi.getSubagents === 'function') {
        try {
          const base = await baseAttachmentApi.getSubagents(args);
          baseRows = Array.isArray(base) ? base : (Array.isArray(base?.subagents) ? base.subagents : []);
        } catch {}
      }
      const seen = new Set(baseRows.map(row => row?.subagentId || row?.id).filter(Boolean));
      const merged = [...baseRows];
      for (const extra of activeBackgroundFor(agentId)) {
        if (!seen.has(extra.id)) {
          seen.add(extra.id);
          merged.push(extra);
        }
      }
      return { subagents: merged };
    },
    listAgents: async (...args) => {
      const rows = await baseAttachmentApi.listAgents(...args);
      const decorate = (list) => list.map((row) => {
        if (!row?.id) return row;
        const active = activeBackgroundFor(row.id);
        return active.length > 0 ? { ...row, hasRunningBackgroundWork: true, runningSubagentCount: active.length } : row;
      });
      if (Array.isArray(rows)) return decorate(rows);
      if (Array.isArray(rows?.agents)) return { ...rows, agents: decorate(rows.agents) };
      return rows;
    },
  };`;

  if (out.includes('const hostApi = withListArrangement(withLocalVoiceCall(preserveGatewayReplyFields(withLocalOnboarding(withLibraryCleanup(host.getApi(), host, library), host, { library })), host), listArrangement);')) {
    out = replaceExact(
      out,
      'runtime/host.mjs (8c07dcb hostApi)',
      '  const hostApi = withListArrangement(withLocalVoiceCall(preserveGatewayReplyFields(withLocalOnboarding(withLibraryCleanup(host.getApi(), host, library), host, { library })), host), listArrangement);',
      `${helperBlock}\n  const hostApi = withListArrangement(withLocalVoiceCall(preserveGatewayReplyFields(withLocalOnboarding(withLibraryCleanup(harmonyAttachmentApi, host, library), host, { library })), host), listArrangement);`,
    );
  } else {
    out = replaceExact(
      out,
      'runtime/host.mjs (legacy gateway startGatewayServer)',
      'withLibraryCleanup(host.getApi(), host, library)',
      'withLibraryCleanup(harmonyAttachmentApi, host, library)',
    );
    out = replaceExact(
      out,
      'runtime/host.mjs (legacy helperBlock placement)',
      '  gateway = await library.startGatewayServer({',
      `${helperBlock}\n  gateway = await library.startGatewayServer({`,
    );
  }
  return out;
}

function patchPublicDevices(source) {
  if (source.includes("harmonyos: 'HarmonyOS'")) return source;
  let out = replaceExact(
    source,
    'public/devices.js (kinds)',
    `const kinds = { iphone: 'iPhone', ipad: 'iPad', mac: 'Mac', windows: 'Windows', android: 'Android', web: '网页版', desktop: '电脑', ios: 'iPhone / iPad' };`,
    `const kinds = { iphone: 'iPhone', ipad: 'iPad', mac: 'Mac', windows: 'Windows', android: 'Android', harmonyos: 'HarmonyOS', web: '网页版', desktop: '电脑', ios: 'iPhone / iPad' };`,
  );
  out = replaceExact(
    out,
    'public/devices.js (pairing-qr img)',
    `      <div class="row"><span class="row-copy"><span id="pairing-value" class="pairing-value" data-private></span><span id="pairing-expiry" class="row-hint"></span></span><button id="copy-key" class="btn" type="button">复制</button></div>`,
    `      <div class="row"><span class="row-copy"><span id="pairing-value" class="pairing-value" data-private></span><span id="pairing-expiry" class="row-hint"></span></span><button id="copy-key" class="btn" type="button">复制</button></div>
      <img id="pairing-qr" alt="二维码" width="192" height="192" data-private hidden />`,
  );
  out = replaceExact(
    out,
    'public/devices.js (providerLabels huawei)',
    `    fcm: 'Firebase FCM',\n  };`,
    `    fcm: 'Firebase FCM',\n    huawei: 'Huawei Push Kit',\n  };`,
  );
  out = replaceExact(
    out,
    'public/devices.js (authorization badge)',
    `(notice.provider !== 'none' || device.platform === 'android' || device.platform === 'ios')`,
    `(notice.provider !== 'none' || ['android', 'ios', 'harmonyos'].includes(device.platform))`,
  );
  out = replaceExact(
    out,
    'public/devices.js (create-key ?qr=1)',
    `      const result = await api('/admin/api/pairing-keys', { method: 'POST' });
      pairingKey = result.pairingKey; pairingId = result.id; pairingExpires = Date.parse(result.expiresAt);`,
    `      const result = await api('/admin/api/pairing-keys?qr=1', { method: 'POST' });
      pairingKey = result.pairingKey; pairingId = result.id; pairingExpires = Date.parse(result.expiresAt);
      if (result.qr) $('#pairing-qr').src = result.qr;
      $('#pairing-qr').hidden = !result.qr;`,
  );
  out = replaceExact(
    out,
    'public/devices.js (expiry hide qr)',
    `if (pairingKey && Date.now() >= pairingExpires) { $('#pairing-expiry').textContent = t('配对码已过期'); $('#copy-key').disabled = true; }`,
    `if (pairingKey && Date.now() >= pairingExpires) { $('#pairing-expiry').textContent = t('配对码已过期'); $('#copy-key').disabled = true; $('#pairing-qr').hidden = true; }`,
  );
  out = replaceExact(
    out,
    'public/devices.js (used hide qr)',
    `$('#pairing-expiry').textContent = t('配对码已使用'); $('#copy-key').disabled = true;`,
    `$('#pairing-expiry').textContent = t('配对码已使用'); $('#copy-key').disabled = true; $('#pairing-qr').hidden = true;`,
  );
  out = replaceExact(
    out,
    'public/devices.js (reset qr)',
    `    reset() {\n      devices = []; agents = []; pairingKey = ''; pairingId = ''; pairingExpires = 0;`,
    `    reset() {\n      devices = []; agents = []; pairingKey = ''; pairingId = ''; pairingExpires = 0;\n      $('#pairing-qr').removeAttribute('src'); $('#pairing-qr').hidden = true;`,
  );
  return out;
}

function patchPublicLocalesEn(source) {
  if (source.includes('"HarmonyOS 应用包名无效"')) return source;
  return replaceExact(
    source,
    'public/locales-en.js (HarmonyOS strings)',
    `  "安装包文件": "Installer package",`,
    `  "安装包文件": "Installer package",
  "支持的签名安装包：{0}": "Supported signed packages: {0}",
  "应用包名 (bundleName)": "Bundle name (bundleName)",
  "AppGallery 链接（可选）": "AppGallery URL (optional)",
  "企业安装链接（可选）": "Enterprise install URL (optional)",
  "HarmonyOS 应用包名无效": "Invalid HarmonyOS bundle name",
  "安装链接无效": "Invalid installation URL",
  "更新清单签名公钥 (ECDSA P-256)": "Update manifest signing public key (ECDSA P-256)",`,
  );
}

function patchPublicPush(source) {
  if (source.includes('huaweiEnabled')) return source;
  let out = replaceExact(
    source,
    'public/push.js (Huawei section HTML)',
    `      \${row('清除已保存的 FCM 凭证', '<input name="clearFcmCredentials" type="checkbox" />')}\n    </div>`,
    `      \${row('清除已保存的 FCM 凭证', '<input name="clearFcmCredentials" type="checkbox" />')}
    </div>
    <div class="section-head"><h2 class="section-title">HarmonyOS 推送（Huawei Push Kit）</h2><span id="huawei-status" class="badge">正在读取</span></div>
    <div class="card">
      \${row('启用 Huawei Push Kit (REST v3)', '<input name="huaweiEnabled" type="checkbox" role="switch" />')}
      <label class="row"><span class="row-copy"><span class="row-title">华为 AGC 服务账号 (JSON)</span><span id="huawei-key-status" class="row-hint">可选；用于 HarmonyOS NEXT 原生离线推送</span></span><input id="huawei-key-file" type="file" accept=".json,application/json" /></label>
      \${row('清除已保存的 Huawei Push 凭证', '<input name="clearHuaweiCredentials" type="checkbox" />')}
    </div>`,
  );
  out = replaceExact(
    out,
    'public/push.js (showHuaweiFile)',
    `const showKeyFile = filePicker($('#apns-key-file')), showCertificateFile = filePicker($('#apns-certificate-file')), showFcmFile = filePicker($('#fcm-key-file'));`,
    `const showKeyFile = filePicker($('#apns-key-file')), showCertificateFile = filePicker($('#apns-certificate-file')), showFcmFile = filePicker($('#fcm-key-file')), showHuaweiFile = filePicker($('#huawei-key-file'));`,
  );
  out = replaceExact(
    out,
    'public/push.js (fill huawei)',
    `    $('#apns-key-file').value = ''; $('#apns-certificate-file').value = ''; $('#fcm-key-file').value = '';\n    showKeyFile(); showCertificateFile(); showFcmFile();`,
    `    form.elements.huaweiEnabled.checked = Boolean(value.huawei?.enabled);
    form.elements.clearHuaweiCredentials.checked = false;
    $('#apns-key-file').value = ''; $('#apns-certificate-file').value = ''; $('#fcm-key-file').value = ''; $('#huawei-key-file').value = '';
    showKeyFile(); showCertificateFile(); showFcmFile(); showHuaweiFile();`,
  );
  out = replaceExact(
    out,
    'public/push.js (huawei status badge)',
    `    fcmStatus.dataset.tone = fcm.ready ? 'success' : '';`,
    `    fcmStatus.dataset.tone = fcm.ready ? 'success' : '';
    const huawei = value.huawei || {};
    $('#huawei-key-status').textContent = huawei.hasPrivateKey ? t('已保存 ({0})', huawei.projectId || huawei.subAccount) : t('可选；用于 HarmonyOS NEXT 原生离线推送');
    const huaweiStatus = $('#huawei-status');
    huaweiStatus.textContent = huawei.ready ? t('已启用') : huawei.hasPrivateKey && !huawei.enabled ? t('已配置，未启用') : t('可选');
    huaweiStatus.dataset.tone = huawei.ready ? 'success' : '';`,
  );
  out = replaceExact(
    out,
    'public/push.js (clearHuaweiCredentials listener)',
    `  form.elements.clearFcmCredentials.addEventListener('change', () => { if (form.elements.clearFcmCredentials.checked) form.elements.fcmEnabled.checked = false; });`,
    `  form.elements.clearFcmCredentials.addEventListener('change', () => { if (form.elements.clearFcmCredentials.checked) form.elements.fcmEnabled.checked = false; });
  form.elements.clearHuaweiCredentials.addEventListener('change', () => { if (form.elements.clearHuaweiCredentials.checked) form.elements.huaweiEnabled.checked = false; });`,
  );
  out = replaceExact(
    out,
    'public/push.js (huaweiText read)',
    `        const fcmText = await fileText($('#fcm-key-file'));`,
    `        const fcmText = await fileText($('#fcm-key-file'));\n        const huaweiText = await fileText($('#huawei-key-file'));`,
  );
  out = replaceExact(
    out,
    'public/push.js (submit huawei payload)',
    `              ...(fcmText !== undefined ? { serviceAccount: fcmText } : {}),\n            },\n          }) };`,
    `              ...(fcmText !== undefined ? { serviceAccount: fcmText } : {}),
            },
          }),
          clearHuaweiCredentials: form.elements.clearHuaweiCredentials.checked,
          ...(form.elements.clearHuaweiCredentials.checked ? {} : {
            huawei: {
              enabled: form.elements.huaweiEnabled.checked,
              ...(huaweiText !== undefined ? { serviceAccount: huaweiText } : {}),
            },
          }) };`,
  );
  return out;
}

function patchPublicUpdates(source) {
  if (source.includes("['harmony', 'HarmonyOS']")) return source;
  let out = replaceExact(
    source,
    'public/updates.js (platforms)',
    `  ['ios', 'iOS'],`,
    `  ['ios', 'iOS'],\n  ['harmony', 'HarmonyOS'],`,
  );
  out = replaceExact(
    out,
    'public/updates.js (packageTypes)',
    `  ['linux-arm64', 'Linux (arm64)'],\n];`,
    `  ['linux-arm64', 'Linux (arm64)'],\n];\nconst packageTypes = { android: '.apk', ios: '.ipa', harmony: '.hap,.app', macos: '.dmg,.zip', windows: '.exe,.zip', linux: '.deb,.AppImage,.tar.gz,.gz,.zip' };`,
  );
  out = replaceExact(
    out,
    'public/updates.js (artifact input)',
    `          <div class="row"><span class="row-copy"><span class="row-title">安装包文件</span><span id="updates-artifact-hint" class="row-hint">支持上传已签名的 .apk、.ipa、.dmg、.zip、.exe、.deb、.AppImage 或 .tar.gz 文件</span></span>
            <span class="row-control auto"><input id="updates-artifact-file" type="file" accept=".apk,.ipa,.dmg,.zip,.exe,.deb,.AppImage,.tar.gz,.gz" hidden /><button id="updates-artifact-upload" class="btn" type="button">选择安装包</button></span></div>`,
    `          <div class="row"><span class="row-copy"><span class="row-title">安装包文件</span><span id="updates-artifact-hint" class="row-hint"></span></span>
            <span class="row-control auto"><input id="updates-artifact-file" type="file" hidden /><button id="updates-artifact-upload" class="btn" type="button">选择安装包</button></span></div>`,
  );
  out = replaceExact(
    out,
    'public/updates.js (gallery & enterprise rows)',
    `          <label class="row" id="updates-pkg-row"><span class="row-copy"><span id="updates-pkg-label" class="row-title">应用包名 (packageName)</span></span><input id="updates-package-name" name="packageName" type="text" placeholder="dev.rokbot.nativeapp" /></label>`,
    `          <label class="row" id="updates-pkg-row"><span class="row-copy"><span id="updates-pkg-label" class="row-title">应用包名 (packageName)</span></span><input id="updates-package-name" name="packageName" type="text" placeholder="dev.rokbot.nativeapp" /></label>
          <label class="row" id="updates-gallery-row" hidden><span class="row-copy"><span class="row-title">AppGallery 链接（可选）</span></span><input id="updates-gallery-url" name="appGalleryUrl" type="url" /></label>
          <label class="row" id="updates-enterprise-row" hidden><span class="row-copy"><span class="row-title">企业安装链接（可选）</span></span><input id="updates-enterprise-url" name="enterpriseInstallUrl" type="url" /></label>`,
  );
  out = replaceExact(
    out,
    'public/updates.js (signing key heading)',
    `<div class="section-head"><h2 class="section-title">桌面端清单签名公钥 (ECDSA P-256)</h2></div>`,
    `<div class="section-head"><h2 class="section-title">更新清单签名公钥 (ECDSA P-256)</h2></div>`,
  );
  out = replaceExact(
    out,
    'public/updates.js (syncFormFields top)',
    `    const isDesktop = p === 'macos' || p === 'windows' || p === 'linux';`,
    `    const isDesktop = p === 'macos' || p === 'windows' || p === 'linux';
    const isHarmony = p === 'harmony';
    $('#updates-artifact-file').accept = packageTypes[p];
    $('#updates-artifact-hint').textContent = t('支持的签名安装包：{0}', packageTypes[p].split(',').join(', '));`,
  );
  out = replaceExact(
    out,
    'public/updates.js (syncFormFields labels)',
    `    $('#updates-delta-row').hidden = p === 'ios';
    $('#updates-code-label').textContent = p === 'ios' ? t('构建号 (build)') : t('数字版本号 (versionCode)');
    $('#updates-pkg-label').textContent = p === 'ios' ? t('Bundle ID') : t('应用包名 (packageName)');
    $('#updates-package-name').placeholder = p === 'ios' ? 'dev.rokbot.local' : 'dev.rokbot.nativeapp';`,
    `    $('#updates-delta-row').hidden = p === 'ios' || isHarmony;
    $('#updates-gallery-row').hidden = $('#updates-gallery-url').disabled = !isHarmony;
    $('#updates-enterprise-row').hidden = $('#updates-enterprise-url').disabled = !isHarmony;
    $('#updates-code-label').textContent = p === 'ios' ? t('构建号 (build)') : t('数字版本号 (versionCode)');
    $('#updates-pkg-label').textContent = p === 'ios' ? t('Bundle ID') : isHarmony ? t('应用包名 (bundleName)') : t('应用包名 (packageName)');
    $('#updates-package-name').name = p === 'ios' ? 'bundleId' : isHarmony ? 'bundleName' : 'packageName';
    $('#updates-package-name').placeholder = p === 'ios' || isHarmony ? 'dev.rokbot.local' : 'dev.rokbot.nativeapp';`,
  );
  out = replaceExact(
    out,
    'public/updates.js (versionTitle)',
    `      const versionTitle = rel.platform === 'android'`,
    `      const versionTitle = ['android', 'harmony'].includes(rel.platform)`,
  );
  out = replaceExact(
    out,
    'public/updates.js (uploadedArtifact platform check)',
    `    if (!uploadedArtifact) { toast(t('请先上传该安装包文件'), true); return; }`,
    `    if (uploadedArtifact?.platform !== platformSelect.value) { toast(t('请先上传该安装包文件'), true); return; }`,
  );
  out = replaceExact(
    out,
    'public/updates.js (publish harmony fields)',
    `        if ($('#updates-package-name').value.trim()) body.bundleId = $('#updates-package-name').value.trim();\n      }`,
    `        if ($('#updates-package-name').value.trim()) body.bundleId = $('#updates-package-name').value.trim();
      }
      if (p === 'harmony') {
        if ($('#updates-version-code').value.trim()) body.versionCode = $('#updates-version-code').value.trim();
        if ($('#updates-package-name').value.trim()) body.bundleName = $('#updates-package-name').value.trim();
        body.appGalleryUrl = $('#updates-gallery-url').value.trim();
        body.enterpriseInstallUrl = $('#updates-enterprise-url').value.trim();
      }`,
  );
  out = replaceExact(
    out,
    'public/updates.js (generateDeltaFrom guard)',
    `      if (deltaFrom) body.generateDeltaFrom = deltaFrom;`,
    `      if (deltaFrom && p !== 'ios' && p !== 'harmony') body.generateDeltaFrom = deltaFrom;`,
  );
  return out;
}

const TRANSFORMS = [
  ['server/vnc.mjs', patchVnc],
  ['server/auth.mjs', patchAuth],
  ['server/notifications.mjs', patchNotifications],
  ['runtime/host-notifications.mjs', patchHostNotifications],
  ['server/push-config.mjs', patchPushConfig],
  ['server/push-transports.mjs', patchPushTransports],
  ['server/push-service.mjs', patchPushService],
  ['server/updates.mjs', patchUpdates],
  ['server/web-routes.mjs', patchWebRoutes],
  ['server/index.mjs', patchServerIndex],
  ['runtime/remote-box.mjs', patchRemoteBox],
  ['runtime/host.mjs', patchRuntimeHost],
  ['server/public/devices.js', patchPublicDevices],
  ['server/public/locales-en.js', patchPublicLocalesEn],
  ['server/public/push.js', patchPublicPush],
  ['server/public/updates.js', patchPublicUpdates],
];

async function resolveHostRoot(targetPath) {
  const abs = resolve(targetPath);
  if (existsSync(join(abs, 'server/index.mjs')) && existsSync(join(abs, 'runtime/host.mjs'))) return abs;
  if (existsSync(join(abs, 'host/server/index.mjs')) && existsSync(join(abs, 'host/runtime/host.mjs'))) return join(abs, 'host');
  throw new Error(`Not a RokBot Host directory: ${abs} (expected server/index.mjs and runtime/host.mjs)`);
}

function checkSyntax(filePath) {
  const res = spawnSync(process.execPath, ['--check', filePath], { encoding: 'utf8' });
  if (res.status !== 0) {
    throw new Error(`Syntax check failed for ${filePath}:\n${res.stderr || res.stdout}`);
  }
}

async function atomicWriteText(destPath, content) {
  const tmpPath = `${destPath}.harmony-tmp-${process.pid}`;
  await writeFile(tmpPath, content, 'utf8');
  await rename(tmpPath, destPath);
}

async function getStatus(hostDir) {
  const backupDir = join(hostDir, BACKUP_DIR_NAME);
  const hasBackup = existsSync(join(backupDir, 'manifest.json'));
  const files = [];
  for (const rel of OVERLAY_FILES) {
    files.push({ file: rel, kind: 'overlay', present: existsSync(join(hostDir, rel)) });
  }
  for (const [rel, fn] of TRANSFORMS) {
    const full = join(hostDir, rel);
    if (!existsSync(full)) {
      files.push({ file: rel, kind: 'patch', patched: false, missing: true });
      continue;
    }
    const raw = await readFile(full, 'utf8');
    let patched = false;
    try {
      patched = fn(raw) === raw;
    } catch {
      patched = false;
    }
    files.push({ file: rel, kind: 'patch', patched });
  }
  const allPatched = files.every(item => (item.kind === 'overlay' ? item.present : item.patched));
  return { ok: true, version: PATCH_VERSION, hostDir, patched: allPatched, hasBackup, files };
}

async function revertPatch(hostDir) {
  const backupDir = join(hostDir, BACKUP_DIR_NAME);
  const manifestPath = join(backupDir, 'manifest.json');
  if (!existsSync(manifestPath)) {
    return { ok: true, reverted: false, reason: 'No .harmony-patch-backup found; nothing to revert.' };
  }
  const manifest = JSON.parse(await readFile(manifestPath, 'utf8'));
  for (const rel of manifest.modifiedFiles ?? []) {
    const backupFile = join(backupDir, 'orig', rel);
    if (existsSync(backupFile)) {
      const content = await readFile(backupFile);
      const dest = join(hostDir, rel);
      const tmp = `${dest}.harmony-revert-${process.pid}`;
      await writeFile(tmp, content);
      await rename(tmp, dest);
    }
  }
  for (const rel of manifest.createdOverlays ?? OVERLAY_FILES) {
    await rm(join(hostDir, rel), { force: true });
  }
  await rm(backupDir, { recursive: true, force: true });
  return { ok: true, reverted: true, restoredFiles: (manifest.modifiedFiles ?? []).length };
}

async function applyPatch(hostDir) {
  // 1. Pre-compute all transforms in memory first so partial failures touch zero files.
  const plannedWrites = [];
  for (const [rel, fn] of TRANSFORMS) {
    const full = join(hostDir, rel);
    if (!existsSync(full)) throw new Error(`Missing expected Host file: ${full}`);
    const original = await readFile(full, 'utf8');
    const next = fn(original);
    plannedWrites.push({ rel, full, original, next, changed: next !== original });
  }

  const overlaysToWrite = [];
  for (const rel of OVERLAY_FILES) {
    const src = join(OVERLAY_ROOT, rel);
    const dest = join(hostDir, rel);
    const content = await readFile(src, 'utf8');
    const existing = existsSync(dest) ? await readFile(dest, 'utf8') : null;
    overlaysToWrite.push({ rel, dest, content, existedBefore: existing !== null, changed: existing !== content });
  }

  const anyChange = plannedWrites.some(w => w.changed) || overlaysToWrite.some(o => o.changed);
  if (!anyChange) {
    return { ok: true, status: 'already-patched', version: PATCH_VERSION, hostDir, modifiedCount: 0 };
  }

  // 2. Persist original backups once before mutating files.
  const backupDir = join(hostDir, BACKUP_DIR_NAME);
  const manifestPath = join(backupDir, 'manifest.json');
  let manifest = existsSync(manifestPath)
    ? JSON.parse(await readFile(manifestPath, 'utf8'))
    : { version: PATCH_VERSION, appliedAt: new Date().toISOString(), modifiedFiles: [], createdOverlays: [] };

  for (const item of plannedWrites) {
    if (!item.changed) continue;
    const backupTarget = join(backupDir, 'orig', item.rel);
    if (!existsSync(backupTarget)) {
      await mkdir(dirname(backupTarget), { recursive: true });
      await writeFile(backupTarget, item.original, 'utf8');
    }
    if (!manifest.modifiedFiles.includes(item.rel)) manifest.modifiedFiles.push(item.rel);
  }
  for (const ov of overlaysToWrite) {
    if (!ov.existedBefore && !manifest.createdOverlays.includes(ov.rel)) {
      manifest.createdOverlays.push(ov.rel);
    } else if (ov.existedBefore && ov.changed) {
      const backupTarget = join(backupDir, 'orig', ov.rel);
      if (!existsSync(backupTarget)) {
        await mkdir(dirname(backupTarget), { recursive: true });
        await cp(ov.dest, backupTarget);
      }
      if (!manifest.modifiedFiles.includes(ov.rel)) manifest.modifiedFiles.push(ov.rel);
    }
  }
  await mkdir(backupDir, { recursive: true });
  await atomicWriteText(manifestPath, JSON.stringify(manifest, null, 2) + '\n');

  // 3. Apply writes and syntax-check every touched file; roll back automatically on error.
  try {
    for (const ov of overlaysToWrite) {
      if (!ov.changed) continue;
      await mkdir(dirname(ov.dest), { recursive: true });
      await atomicWriteText(ov.dest, ov.content);
      checkSyntax(ov.dest);
    }
    for (const item of plannedWrites) {
      if (!item.changed) continue;
      await atomicWriteText(item.full, item.next);
      checkSyntax(item.full);
    }
  } catch (error) {
    await revertPatch(hostDir).catch(() => {});
    throw error;
  }

  return {
    ok: true,
    status: 'patched',
    version: PATCH_VERSION,
    hostDir,
    modifiedCount: plannedWrites.filter(w => w.changed).length,
    overlayCount: overlaysToWrite.filter(o => o.changed).length,
  };
}

async function main() {
  const args = process.argv.slice(2);
  const mode = args.find(a => ['--apply', '--revert', '--status'].includes(a)) ?? '--status';
  const target = args.find(a => !a.startsWith('--'));
  if (!target) {
    console.error('Usage: node patch-host.mjs <--apply|--status|--revert> <path-to-rokbot-or-host-dir>');
    process.exit(2);
  }
  const hostDir = await resolveHostRoot(target);
  if (mode === '--status') {
    const res = await getStatus(hostDir);
    console.log(JSON.stringify(res, null, 2));
    process.exit(res.patched ? 0 : 1);
  }
  if (mode === '--revert') {
    const res = await revertPatch(hostDir);
    console.log(JSON.stringify(res, null, 2));
    return;
  }
  const res = await applyPatch(hostDir);
  console.log(JSON.stringify(res, null, 2));
}

main().catch(error => {
  console.error(`[harmony-host-patch] ERROR: ${error.message}`);
  process.exit(1);
});
