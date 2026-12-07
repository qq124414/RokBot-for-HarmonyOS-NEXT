import { randomUUID } from 'node:crypto';
import { join } from 'node:path';
import { check, HttpError, jsonBody, sendJson } from './security.mjs';
import { JsonStore } from './storage.mjs';

function validateName(name) {
  check(typeof name === 'string' && /^[A-Za-z_][A-Za-z0-9_.-]{0,127}$/.test(name), 400, 'Invalid secret name');
}

function boxEnvName(name) {
  return /^\w+$/.test(name) && !/^(?:SAND_|__CURSOR|LD_|GROK_BOT_VALKEY_)/.test(name) && !/CURSOR_SANDBOX/i.test(name) &&
    !['PATH', 'HOME', 'USER', 'SHELL', 'TERM', 'PWD', 'DISPLAY', 'CLOUD_AGENT_INJECTED_SECRET_NAMES', '__proto__'].includes(name);
}

export class VaultSecrets {
  constructor(dataDir, hostCall) {
    this.store = new JsonStore(join(dataDir, 'vault-secrets.json'), { version: 1, secrets: {} });
    this.hostCall = hostCall;
  }
  async load() { await this.store.load(); return this; }

  async boxCall(method, args) {
    try { return await this.hostCall(method, args); }
    catch { throw new HttpError(502, 'Could not access the Box secret store'); }
  }

  async listPublic() {
    const local = this.store.value.secrets;
    const names = new Set(Object.keys(local).filter(name => !local[name].box));
    const status = this.hostCall && await this.boxCall('getBoxSecretsStatus', {});
    for (const name of status?.cardKeys ?? []) names.add(name);
    return [...names].sort().map(name => ({
      name,
      updatedAtMs: Object.hasOwn(local, name) ? local[name].updatedAtMs : status?.lastAppliedAtMs ?? 0,
      hint: '••••',
    }));
  }

  async editBox(name, value) {
    const revision = randomUUID();
    for (let attempt = 0; attempt < 3; attempt++) {
      const { card, generation } = await this.boxCall('syncUserSecrets', { revision });
      check(card && typeof card === 'object' && Number.isSafeInteger(generation), 502, 'Invalid Box secret snapshot');
      if (value === undefined) delete card[name];
      else Object.defineProperty(card, name, { value, enumerable: true, configurable: true, writable: true });
      const result = await this.boxCall('syncUserSecrets', { revision: randomUUID(), generation, secrets: card });
      if (result?.replaced === true) return;
    }
    throw new HttpError(409, 'Box secrets changed concurrently; please retry');
  }

  async save(name, value) {
    validateName(name);
    check(typeof value === 'string' && value.length > 0, 400, 'Expected a non-empty secret value');
    return this.store.mutate(async state => {
      const box = Boolean(this.hostCall && boxEnvName(name));
      if (box) await this.editBox(name, value);
      const updatedAtMs = Date.now();
      state.secrets = { ...state.secrets, [name]: box ? { box, updatedAtMs } : { value, updatedAtMs } };
      return { ok: true, name, updatedAtMs };
    });
  }

  async remove(name) {
    validateName(name);
    return this.store.mutate(async state => {
      if (this.hostCall && boxEnvName(name)) await this.editBox(name, undefined);
      delete state.secrets[name];
      return { ok: true };
    });
  }
}

function publicRule(item) {
  const toolName = (item.toolKinds ?? []).join(', '), surface = (item.surfaces ?? []).join(', ');
  const rule = item.note || [...(item.targetPatterns ?? []), toolName, surface].filter(Boolean).join(' · ') || item.id;
  return { id: item.id, rule, toolName, surface, createdAtMs: item.createdAtMs };
}

export async function routeLocalVaultAndRules(request, response, path, url, { authenticate, limiter, vault, autoApproveStore, boxRegistry }) {
  const device = authenticate(request);
  const botId = /^\/local\/bots\/([A-Za-z0-9][A-Za-z0-9._-]{0,127})\/box$/.exec(path)?.[1];
  if (request.method === 'GET' && path === '/local/boxes') {
    if (!boxRegistry) return sendJson(response, 200, { ok: true, available: false, boxes: [], bindings: {}, defaultBoxId: null });
    const boxes = boxRegistry.list();
    return sendJson(response, 200, { ok: true, available: true, boxes, bindings: boxRegistry.listBotBindings(),
      defaultBoxId: boxes.find(box => box.isDefault === true)?.id ?? null });
  }
  if (request.method === 'GET' && botId) {
    const resolved = boxRegistry ? boxRegistry.resolveForBot(botId) : { mode: 'none', botId, binding: 'default', available: false, box: null };
    return sendJson(response, 200, { ok: true, ...resolved });
  }
  check(device?.role !== 'member', 403, '仅管理员可访问 Host 密钥库、审批审计与全局规则或更改 Box 绑定');
  if (request.method !== 'GET') limiter.check(`${path}:${device.id}`, 60);
  if (botId && ['PUT', 'DELETE'].includes(request.method)) {
    check(boxRegistry, 404, 'Box registry unavailable');
    const target = request.method === 'PUT' ? (await jsonBody(request))?.executionBoxId : null;
    const result = !target || target === 'default' ? await boxRegistry.clearBotBinding(botId) : await boxRegistry.setBotBinding(botId, target);
    return sendJson(response, 200, { ok: true, ...result, resolved: boxRegistry.resolveForBot(botId) });
  }
  if (path === '/local/auto-approve-audit' && request.method === 'GET') {
    const requested = Number(url.searchParams.get('limit') || 100);
    const limit = Number.isNaN(requested) ? 100 : Math.max(1, Math.min(500, Math.floor(requested)));
    return sendJson(response, 200, { ok: true, records: await autoApproveStore.recentAudit(limit) });
  }
  if (path === '/local/vault') {
    if (request.method === 'GET') return sendJson(response, 200, { ok: true, secrets: await vault.listPublic() });
    if (['POST', 'PUT'].includes(request.method)) {
      const { name, value } = await jsonBody(request);
      return sendJson(response, 200, await vault.save(name, value));
    }
    if (request.method === 'DELETE') {
      const name = url.searchParams.get('name') ?? (await jsonBody(request)).name;
      return sendJson(response, 200, await vault.remove(name));
    }
  } else if (path === '/local/auto-approve-rules' && ['GET', 'DELETE'].includes(request.method)) {
    const { rules } = await autoApproveStore.loadForAdmin();
    if (request.method === 'GET') return sendJson(response, 200, { ok: true, rules: rules.map(publicRule) });
    const { id, rule } = await jsonBody(request);
    check(typeof (id ?? rule) === 'string' && (id ?? rule).length, 400, 'Expected a rule ID or rule');
    const matches = rules.filter(item => id != null ? item.id === id : publicRule(item).rule === rule);
    check(matches.length <= 1, 409, 'Multiple rules match; specify an ID');
    check(matches.length && await autoApproveStore.removeRuleFromAdmin(matches[0].id), 404, 'Rule not found');
    return sendJson(response, 200, { ok: true });
  }
  throw new HttpError(405, 'Method not allowed');
}
