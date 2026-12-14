import { check, sendJson } from './security.mjs';
import { VaultSecrets, routeLocalVaultAndRules } from './vault.mjs';

const AUTH_INSTALLED = Symbol.for('rokbot.harmony.authInstalled');
const BOT_BOX_RE = /^\/local\/bots\/[A-Za-z0-9][A-Za-z0-9._-]{0,127}\/box$/;
const TASK_HISTORY_RE = /^\/local\/tasks\/([A-Za-z0-9_-]{1,128})$/;

let qrCodeModulePromise = null;
async function loadQrCode() {
  qrCodeModulePromise ??= import('qrcode').then(mod => mod.default ?? mod);
  return qrCodeModulePromise;
}

/**
 * Wraps `Auth.prototype.createPairing` so callers may pass `serverOrigin` (string or option field)
 * to receive `pairUri` (`rokbot-local://pair?server=...&key=...`) on both multi-tenant and legacy Hosts.
 */
export function installHarmonyAuth(Auth) {
  const proto = Auth?.prototype;
  if (!proto || typeof proto.createPairing !== 'function' || proto.createPairing[AUTH_INSTALLED]) {
    return false;
  }
  const originalCreatePairing = proto.createPairing;
  const wrapped = async function createPairing(rawOptions = {}) {
    const isString = typeof rawOptions === 'string';
    const opts = isString ? { serverOrigin: rawOptions } : (rawOptions ?? {});
    const serverOrigin = typeof opts.serverOrigin === 'string' && opts.serverOrigin ? opts.serverOrigin : null;
    const result = await originalCreatePairing.call(this, isString ? {} : rawOptions);
    if (!serverOrigin || !result?.pairingKey || result.pairUri) return result;
    return {
      ...result,
      pairUri: `rokbot-local://pair?server=${encodeURIComponent(serverOrigin)}&key=${encodeURIComponent(result.pairingKey)}`,
    };
  };
  wrapped[AUTH_INSTALLED] = true;
  proto.createPairing = wrapped;
  return true;
}

/**
 * Self-contained HarmonyOS HTTP extensions for `server/index.mjs`:
 * - `/local/vault`, `/local/auto-approve-rules`, `/local/auto-approve-audit`, `/local/boxes`, `/local/bots/:id/box`
 * - `GET /local/tasks/:agentId?history=1` (eliminates patching `server/tasks-proactive-api.mjs`)
 * - Pairing QR code generation (`POST /admin/api/pairing-keys?qr=1`)
 * - Multi-tenant validation for `input.sourcePath` on attachment RPCs
 */
export function createHarmonyRoutes({
  dataDir,
  hostUrl,
  internalToken,
  internalHostClient,
  hasHostBridge = false,
  limiter,
  autoApproveStore,
  getBoxRegistry = () => null,
}) {
  const vault = new VaultSecrets(
    dataDir,
    hasHostBridge ? internalHostClient(hostUrl, internalToken) : null,
  );
  let loadPromise = null;
  const ensureVaultLoaded = () => (loadPromise ??= vault.load());

  async function attachPairingQr(pairing, url) {
    if (url?.searchParams?.get('qr') === '1' && pairing?.pairUri) {
      const QRCode = await loadQrCode();
      pairing.qr = await QRCode.toDataURL(pairing.pairUri, { margin: 4 });
    }
    return pairing;
  }

  function validateSourcePath(input, userId, canAccessAgent, agentIdsInAttachmentPath, validOwnerAgentIdRe) {
    if (input?.sourcePath === undefined) return;
    const named = agentIdsInAttachmentPath(input.sourcePath);
    check(named !== null, 400, '附件地址无效');
    for (const aid of named) {
      if (validOwnerAgentIdRe.test(aid)) check(canAccessAgent(userId, aid), 404, '附件不存在');
    }
  }

  async function routeLocal(request, response, path, url, { authenticate, canAccessAgent, hostCall }) {
    if (
      path === '/local/vault' ||
      path === '/local/auto-approve-rules' ||
      path === '/local/auto-approve-audit' ||
      path === '/local/boxes' ||
      BOT_BOX_RE.test(path)
    ) {
      await ensureVaultLoaded();
      await routeLocalVaultAndRules(request, response, path, url, {
        authenticate,
        limiter,
        vault,
        autoApproveStore,
        boxRegistry: getBoxRegistry?.() ?? null,
      });
      return true;
    }

    if (request.method === 'GET' && url?.searchParams?.get('history') === '1') {
      const match = TASK_HISTORY_RE.exec(path);
      const agentId = match?.[1];
      if (agentId && agentId !== 'overview' && agentId !== 'events') {
        const found = authenticate(request);
        check(canAccessAgent(found.userId, agentId), 404, 'Bot 不存在');
        const snapshot = await hostCall('localApplicationRpc', {
          action: 'rokbot.task-progress.get',
          agentId,
          history: true,
        }).catch(() => null);
        sendJson(response, 200, { ok: true, snapshot });
        return true;
      }
    }

    return false;
  }

  return {
    vault,
    load: ensureVaultLoaded,
    attachPairingQr,
    validateSourcePath,
    routeLocal,
  };
}
