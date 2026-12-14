#!/usr/bin/env node
/**
 * RokBot HarmonyOS NEXT Host Patch Engine (`patch-host.mjs`)
 *
 * Applies, inspects, or cleanly reverts HarmonyOS NEXT server & runtime support
 * on an unmodified upstream RokBot `host/` tree (compatible with both `ab488ba`
 * and latest upstream `f998b54+`, in source checkouts or `/opt/rokbot` containers).
 *
 * Architecture (v2.0.0 — Minimal Upstream Surface):
 * - All HarmonyOS logic lives in 7 self-contained `overlay/` modules.
 * - Upstream files receive only thin 1–6 line hook points (16 files total;
 *   `remote-box.mjs`, `prompt-runtime.mjs`, `local-state-tools.mjs`,
 *   `background-recovery.mjs`, `tasks-proactive-api.mjs`, and `locales-en.js`
 *   remain 100% unmodified).
 * - Idempotent, syntax-verified (`node --check`), and byte-exact reversible (`--revert`).
 */

import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { cp, mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const PATCH_ROOT = dirname(fileURLToPath(import.meta.url));
const OVERLAY_ROOT = join(PATCH_ROOT, 'overlay');
const BACKUP_DIR_NAME = '.harmony-patch-backup';
const PATCH_VERSION = '2.0.1';

const OVERLAY_FILES = [
  'server/vault.mjs',
  'server/harmony-routes.mjs',
  'server/harmony-push.mjs',
  'server/harmony-updates.mjs',
  'server/public/harmony-admin.js',
  'runtime/workspace-attachments.mjs',
  'runtime/run-ledger.mjs',
];

function replaceExact(source, label, target, replacement, probe) {
  if (probe && source.includes(probe)) return source;
  if (!source.includes(target)) {
    throw new Error(`Anchor mismatch in ${label}`);
  }
  return source.replace(target, () => replacement);
}

function applyHunks(source, label, probe, hunks) {
  if (source.includes(probe)) return source;
  let out = source;
  for (const [index, [target, replacement]] of hunks.entries()) {
    if (out.split(target).length !== 2) {
      throw new Error(`Anchor mismatch in ${label} (hunk ${index + 1})`);
    }
    out = out.replace(target, () => replacement);
  }
  return out;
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
  if (!out.includes('installHarmonyAuth')) {
    out = `import { installHarmonyAuth } from "./harmony-routes.mjs";\n${out}\ninstallHarmonyAuth(Auth);\n`;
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
    if (out.includes('      : platform === "desktop" && clientKind === "android"\n        ? "android"\n        : platform;')) {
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
  return applyHunks(source, 'server/notifications.mjs', 'const replyIdentity = {};', [
    [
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
    ],
  ]);
}

function patchHostNotifications(source) {
  return replaceExact(
    source,
    'runtime/host-notifications.mjs (entryId/turnId)',
    '    const item = { id, type, agentId: input.agentId,',
    '    const item = { id, type, agentId: input.agentId, entryId: input.lastMessageId, turnId: input.turnId,',
    'entryId: input.lastMessageId',
  );
}

function patchPushConfig(source) {
  if (source.includes('installHarmonyPushConfig')) return source;
  return `import { installHarmonyPushConfig } from './harmony-push.mjs';\nexport { parseHuaweiServiceAccount } from './harmony-push.mjs';\n${source}\ninstallHarmonyPushConfig(PushConfig);\n`;
}

function patchPushTransports(source) {
  if (source.includes('installHarmonyPushTransport')) return source;
  return `import { installHarmonyPushTransport } from './harmony-push.mjs';\nexport { signHuaweiJwt } from './harmony-push.mjs';\n${source}\ninstallHarmonyPushTransport(PushTransports, PushError);\n`;
}

function patchPushService(source) {
  if (source.includes('installHarmonyPushService')) return source;
  let out = `import { findDuplicatePushJob, installHarmonyPushService, registerHuaweiProvider } from './harmony-push.mjs';\n${source}`;
  out = applyHunks(out, 'server/push-service.mjs', 'registerHuaweiProvider(push', [
    [
      '  device.provider, device.token, device.bark, device.ntfy, device.unifiedpush, device.webhook, device.fcmToken, device.environment, device.bundleId,',
      '  device.provider, device.token, device.bark, device.ntfy, device.unifiedpush, device.webhook, device.fcmToken, device.huaweiToken, device.environment, device.bundleId,',
    ],
    [
      "  if (keep !== 'fcm') delete target.fcmToken;\n}",
      "  if (keep !== 'fcm') delete target.fcmToken;\n  if (keep !== 'huawei') delete target.huaweiToken;\n}",
    ],
    [
      `      if (input.kind !== undefined) {
        check(['iphone', 'ipad', 'mac', 'desktop', 'android'].includes(input.kind), 400, '设备类型无效');
        next.kind = input.kind === 'desktop' && ['windows', 'linux', 'android', 'web'].includes(input.clientKind) ? input.clientKind : input.kind;
      }`,
      `      if (input.kind !== undefined) {
        check(['iphone', 'ipad', 'mac', 'desktop', 'android', 'harmonyos'].includes(input.kind), 400, '设备类型无效');
        next.kind = input.kind === 'desktop' && ['windows', 'linux', 'android', 'harmonyos', 'web'].includes(input.clientKind) ? input.clientKind : input.kind;
      }`,
    ],
    [
      "          check(['apns', 'bark', 'ntfy', 'unifiedpush', 'webhook', 'fcm', 'none'].includes(push.provider), 400, '推送方式无效');",
      "          check(['apns', 'bark', 'ntfy', 'unifiedpush', 'webhook', 'fcm', 'huawei', 'none'].includes(push.provider), 400, '推送方式无效');",
    ],
    [
      "            check(next.fcmToken, 400, 'FCM 设备令牌尚未生成');\n            clearProviders(next, 'fcm');\n          } else {",
      "            check(next.fcmToken, 400, 'FCM 设备令牌尚未生成');\n            clearProviders(next, 'fcm');\n          } else if (push.provider === 'huawei') {\n            registerHuaweiProvider(push, next, clearProviders);\n          } else {",
    ],
    [
      `        const id = \`\${device.id}:\${item.id}\`;
        const suppressed = !bypassForeground && this.isForeground(device.id);
        if (!state.jobs.some(job => job.id === id)) state.jobs.push({`,
      `        const id = \`\${device.id}:\${item.id}\`;
        const duplicate = findDuplicatePushJob(state.jobs, device.id, item);
        if (duplicate) { ids.push(duplicate.id); continue; }
        const suppressed = !bypassForeground && this.isForeground(device.id);
        state.jobs.push({`,
    ],
    [
      "          else if (device.provider === 'fcm') await this.transports.fcm(device, job.item, this.config.store.value);",
      "          else if (device.provider === 'fcm') await this.transports.fcm(device, job.item, this.config.store.value);\n          else if (device.provider === 'huawei') await this.transports.huawei(device, job.item, this.config.store.value);",
    ],
    [
      `        } else if (device.provider === 'fcm') {
          delete device.fcmToken;
          device.registrationError = 'FCM 设备令牌失效，请重新打开应用';`,
      `        } else if (device.provider === 'fcm') {
          delete device.fcmToken;
          device.registrationError = 'FCM 设备令牌失效，请重新打开应用';
        } else if (device.provider === 'huawei') {
          delete device.huaweiToken;
          device.registrationError = 'Huawei Push 设备令牌失效，请重新打开应用';`,
    ],
  ]);
  return `${out}\ninstallHarmonyPushService(PushService);\n`;
}

function patchUpdates(source) {
  if (source.includes('installHarmonyUpdates')) return source;
  let out = `import { HARMONY_EXTENSIONS, buildHarmonyReleaseRecord, installHarmonyUpdates } from './harmony-updates.mjs';\nexport { HARMONY_UPDATE_SCHEMA, canonicalHarmonyManifestPayload } from './harmony-updates.mjs';\n${source}`;
  out = applyHunks(out, 'server/updates.mjs', 'buildHarmonyReleaseRecord(', [
    [
      `const CANONICAL_PLATFORMS = ['android', 'ios', 'macos', 'windows', 'linux'];
const TRACKS = new Set(['stable', 'nightly', 'dogfood']);
const ALLOWED_EXTENSIONS = new Set(['.apk', '.ipa', '.dmg', '.zip', '.exe', '.deb', '.appimage', '.gz', '.asar', '.rbdelta', '.gbdelta']);`,
      `const CANONICAL_PLATFORMS = ['android', 'ios', 'harmony', 'macos', 'windows', 'linux'];
const TRACKS = new Set(['stable', 'nightly', 'dogfood']);
const ALLOWED_EXTENSIONS = new Set(['.apk', '.ipa', ...HARMONY_EXTENSIONS, '.dmg', '.zip', '.exe', '.deb', '.appimage', '.gz', '.asar', '.rbdelta', '.gbdelta']);`,
    ],
    [
      "  ['.ipa', 'application/octet-stream'],",
      "  ['.ipa', 'application/octet-stream'],\n  ['.hap', 'application/octet-stream'],\n  ['.app', 'application/octet-stream'],",
    ],
    [
      "  ['ios', { platform: 'ios', defaultTarget: 'ios' }],",
      "  ['ios', { platform: 'ios', defaultTarget: 'ios' }],\n  ['harmony', { platform: 'harmony', defaultTarget: 'harmony-arm64' }],\n  ['harmonyos', { platform: 'harmony', defaultTarget: 'harmony-arm64' }],\n  ['harmony-arm64', { platform: 'harmony', defaultTarget: 'harmony-arm64' }],",
    ],
    [
      "  'ios',\n  'darwin-arm64',",
      "  'ios',\n  'harmony-arm64',\n  'darwin-arm64',",
    ],
    [
      "    } else if (platform === 'ios') {",
      "    } else if (platform === 'harmony') {\n      record = buildHarmonyReleaseRecord({ storeValue: this.store.value, releaseId, platform, defaultTarget, track, filename, sha256, size, publishedAt, input });\n    } else if (platform === 'ios') {",
    ],
    [
      "    if (deltaRefs.length > 0 && platform !== 'ios') {",
      "    if (deltaRefs.length > 0 && platform !== 'ios' && platform !== 'harmony') {",
    ],
  ]);
  return `${out}\ninstallHarmonyUpdates(UpdatesManager, { platformMap: PLATFORM_MAP, resolvePlatformInfo, safeFilename });\n`;
}

function patchWebRoutes(source) {
  const legacy = 'vault|auto-approve-rules|';
  const devicePaths = legacy + 'auto-approve-audit|boxes|bots\\/[A-Za-z0-9._-]+\\/box|';
  if (source.includes(devicePaths)) return source;
  if (source.includes(legacy)) return replaceExact(source, 'server/web-routes.mjs (upgrade)', legacy, devicePaths, devicePaths);
  return replaceExact(
    source,
    'server/web-routes.mjs (WEB_DEVICE_PATHS)',
    'files(\\/content)?|',
    `files(\\/content)?|${devicePaths}`,
  );
}

function patchServerIndex(source) {
  if (source.includes('createHarmonyRoutes')) return source;
  let out = replaceExact(
    source,
    'server/index.mjs (harmony-routes import)',
    'import http from "node:http";',
    'import http from "node:http";\nimport { createHarmonyRoutes } from "./harmony-routes.mjs";',
  );
  out = replaceExact(
    out,
    'server/index.mjs (harmonyRoutes init)',
    '  const speedTest = createSpeedTest({ limiter });',
    `  const speedTest = createSpeedTest({ limiter });
  const harmonyRoutes = createHarmonyRoutes({
    dataDir,
    hostUrl,
    internalToken,
    internalHostClient,
    hasHostBridge: Boolean(internalToken || options.hostUrl || process.env.ROKBOT_INTERNAL_HOST_URL || process.env.GROKBOT_INTERNAL_HOST_URL),
    limiter,
    autoApproveStore,
    getBoxRegistry: () => (typeof executionNode !== "undefined" ? (executionNode?.boxRegistry ?? null) : null),
  });
  await harmonyRoutes.load();`,
  );
  out = replaceExact(
    out,
    'server/index.mjs (huawei push status)',
    '            { id: "fcm", name: "Firebase FCM", status: push.config.publicConfig().fcm?.ready ? "ready" : "unconfigured" },',
    '            { id: "fcm", name: "Firebase FCM", status: push.config.publicConfig().fcm?.ready ? "ready" : "unconfigured" },\n            { id: "huawei", name: "Huawei Push Kit", status: push.config.publicConfig().huawei?.ready ? "ready" : "unconfigured" },',
  );
  if (out.includes('return sendJson(response, 201, await auth.createPairing({ userId: targetUserId, createdBy: userId }));')) {
    out = replaceExact(
      out,
      'server/index.mjs (pairing-keys multi-tenant QR)',
      '      return sendJson(response, 201, await auth.createPairing({ userId: targetUserId, createdBy: userId }));',
      '      return sendJson(response, 201, await harmonyRoutes.attachPairingQr(await auth.createPairing({ userId: targetUserId, createdBy: userId, serverOrigin: canonical ?? origin }), url));',
    );
  } else {
    out = replaceExact(
      out,
      'server/index.mjs (pairing-keys legacy QR)',
      '    if (method === "POST" && path === "/admin/api/pairing-keys")\n      return sendJson(response, 201, await auth.createPairing());',
      '    if (method === "POST" && path === "/admin/api/pairing-keys")\n      return sendJson(response, 201, await harmonyRoutes.attachPairingQr(await auth.createPairing(canonical ?? origin), url));',
    );
  }
  const routeCall = `    if (await harmonyRoutes.routeLocal(request, response, path, url, {
      authenticate: req => device(req, web),
      canAccessAgent: typeof canAccessAgent === "function" ? canAccessAgent : () => true,
      hostCall: internalHostClient(hostUrl, internalToken),
    })) return;\n`;
  if (out.includes('    if (path.startsWith("/local/tasks") || path.startsWith("/local/proactive")) {')) {
    out = replaceExact(
      out,
      'server/index.mjs (harmonyRoutes.routeLocal before /local/tasks)',
      '    if (path.startsWith("/local/tasks") || path.startsWith("/local/proactive")) {',
      `${routeCall}    if (path.startsWith("/local/tasks") || path.startsWith("/local/proactive")) {`,
    );
  } else {
    out = replaceExact(
      out,
      'server/index.mjs (harmonyRoutes.routeLocal before /local/device)',
      '    if (["GET", "PUT"].includes(request.method) && path === "/local/device") {',
      `${routeCall}    if (["GET", "PUT"].includes(request.method) && path === "/local/device") {`,
    );
  }
  out = replaceExact(
    out,
    'server/index.mjs (harmonyos foreground stream)',
    'if (["ios", "android"].includes(found.platform) && request.headers["x-rokbot-foreground"] === "1")',
    'if (["ios", "android", "harmonyos"].includes(found.platform) && request.headers["x-rokbot-foreground"] === "1")',
  );
  if (out.includes('if (attachmentPathMethods.has(rpcMethod) && input?.path !== undefined) {')) {
    out = replaceExact(
      out,
      'server/index.mjs (sourcePath tenant validation)',
      '      if (attachmentPathMethods.has(rpcMethod) && input?.path !== undefined) {',
      '      if (attachmentPathMethods.has(rpcMethod)) harmonyRoutes.validateSourcePath(input, userId, canAccessAgent, agentIdsInAttachmentPath, VALID_OWNER_AGENT_ID_RE);\n      if (attachmentPathMethods.has(rpcMethod) && input?.path !== undefined) {',
    );
  }
  return out;
}

function patchRuntimeHost(source) {
  let out = source;
  if (!out.includes('wrapHarmonyHostApi')) {
    out = replaceExact(
      out,
      'runtime/host.mjs (import wrapHarmonyHostApi)',
      "import { withLibraryCleanup } from './host-library-files.mjs';",
      "import { withLibraryCleanup } from './host-library-files.mjs';\nimport { wrapHarmonyHostApi } from './workspace-attachments.mjs';",
    );
    out = replaceExact(
      out,
      'runtime/host.mjs (wrap host.getApi)',
      'withLibraryCleanup(host.getApi(), host, library)',
      'withLibraryCleanup(wrapHarmonyHostApi(host.getApi(), { host, library, boxRouter: typeof boxRouter !== "undefined" ? boxRouter : null }), host, library)',
    );
  }
  out = replaceExact(
    out,
    'runtime/host.mjs (task-progress history)',
    '      return host.transcript?.rokbotTaskProgress?.getSnapshot?.(args.agentId) ?? null;',
    '      return host.transcript?.rokbotTaskProgress?.getSnapshot?.(args.agentId, { history: args.history === true }) ?? null;',
    'history: args.history === true',
  );
  return out;
}

function patchTaskProgress(source) {
  return applyHunks(source, 'runtime/task-progress.mjs', 'attachRunLedger(', [
    [
      "import { readTrackedTasksFile, mutateTrackedTaskFile } from './local-state-tools.mjs';",
      "import { readTrackedTasksFile, mutateTrackedTaskFile } from './local-state-tools.mjs';\nimport { attachRunLedger, runTodoFromTasks as _runTodoFromTasks, selectRunTasks } from './run-ledger.mjs';\nexport { selectRunTasks };\nexport const runTodoFromTasks = (tasks, run, nowMs) => _runTodoFromTasks(tasks, run, nowMs, selectCurrentTasks);",
    ],
    [
      "    for (let i = actList.length - 1; i >= 0; i -= 1) {\n      const candidate = String(actList[i]?.label ?? '').trim();",
      "    for (let i = actList.length - 1; i >= 0; i -= 1) {\n      if (actList[i]?.kind === 'tool' || actList[i]?.kind === 'message') continue;\n      const candidate = String(actList[i]?.label ?? '').trim();",
    ],
    [
      `  return {
    subscribe,
    noteActivity,
    notifyTasksChanged,
    invalidateAndEmit,
    reconcileStoppedTurn,
    getSnapshot,
    getSummary,
    getOverview,
    mutateTask,
    nudge,
    dispose,
  };`,
      `  return attachRunLedger({
    subscribe,
    noteActivity,
    notifyTasksChanged,
    invalidateAndEmit,
    reconcileStoppedTurn,
    getSnapshot,
    getSummary,
    getOverview,
    mutateTask,
    nudge,
    dispose,
  }, { tm, resolveAgentDir, now, readTrackedTasksFile, selectCurrentTasks });`,
    ],
  ]);
}

function patchHarnessBridge(source) {
  return applyHunks(source, 'runtime/local-harness-bridge.mjs', 'wrapRunnerForRuns(', [
    [
      "import { publishAutomationsForSession } from './local-state-tools.mjs';",
      "import { publishAutomationsForSession } from './local-state-tools.mjs';\nimport { createUpdatePlanTool, wrapRunnerForRuns } from './run-ledger.mjs';",
    ],
    [
      '    createProposeModelChangeTool(library, {',
      '    createUpdatePlanTool(library, { agentId, ledger: { updatePlan: (id, steps) => tm.rokbotTaskProgress?.runs?.updatePlan?.(id, steps) } }),\n    createProposeModelChangeTool(library, {',
    ],
    [
      '  tm.rokbotBackgroundRecovery?.attachRunner(runner, agentId);',
      '  wrapRunnerForRuns(runner, { agentId, tm, readUserText: (prompt, options) => (options?.hidden === true || options?.appendUserMessage === false ? null : userTypedTextForRun(readSessionTranscriptEntries(tm, session), prompt)), isGroupTurn: () => groupTurn != null });\n  tm.rokbotBackgroundRecovery?.attachRunner(runner, agentId);',
    ],
    [
      "                requestSource: 'automation',\n                automationId: automation.id,",
      "                requestSource: 'automation',\n                automationId: automation.id,\n                automationName: automation.name,",
    ],
  ]);
}

function patchPublicDevices(source) {
  return applyHunks(source, 'server/public/devices.js', './harmony-admin.js', [
    [
      "import { createNotifications } from './notifications.js';",
      "import { createNotifications } from './notifications.js';\nimport { mountPairingQr, patchDeviceLabels } from './harmony-admin.js';",
    ],
    [
      '  const push = createPushEditor(context), notifications = createNotifications(context);',
      '  const push = createPushEditor(context), notifications = createNotifications(context), pairingQr = mountPairingQr($);',
    ],
    [
      "    fcm: 'Firebase FCM',\n  };",
      "    fcm: 'Firebase FCM',\n  };\n  patchDeviceLabels(kinds, providerLabels);",
    ],
    [
      "(notice.provider !== 'none' || device.platform === 'android' || device.platform === 'ios')",
      "(notice.provider !== 'none' || ['android', 'ios', 'harmonyos'].includes(device.platform))",
    ],
    [
      "      const result = await api('/admin/api/pairing-keys', { method: 'POST' });\n      pairingKey = result.pairingKey; pairingId = result.id; pairingExpires = Date.parse(result.expiresAt);",
      "      const result = await api('/admin/api/pairing-keys?qr=1', { method: 'POST' });\n      pairingKey = result.pairingKey; pairingId = result.id; pairingExpires = Date.parse(result.expiresAt);\n      pairingQr.show(result.qr);",
    ],
    [
      "if (pairingKey && Date.now() >= pairingExpires) { $('#pairing-expiry').textContent = t('配对码已过期'); $('#copy-key').disabled = true; }",
      "if (pairingKey && Date.now() >= pairingExpires) { $('#pairing-expiry').textContent = t('配对码已过期'); $('#copy-key').disabled = true; pairingQr.hide(); }",
    ],
    [
      "$('#pairing-expiry').textContent = t('配对码已使用'); $('#copy-key').disabled = true;",
      "$('#pairing-expiry').textContent = t('配对码已使用'); $('#copy-key').disabled = true; pairingQr.hide();",
    ],
    [
      "    reset() {\n      devices = []; agents = []; pairingKey = ''; pairingId = ''; pairingExpires = 0;",
      "    reset() {\n      devices = []; agents = []; pairingKey = ''; pairingId = ''; pairingExpires = 0;\n      pairingQr.reset();",
    ],
  ]);
}

function patchPublicPush(source) {
  return applyHunks(source, 'server/public/push.js', './harmony-admin.js', [
    [
      "import { $, fileText, errorText, date, filePicker } from './ui.js';",
      "import { $, fileText, errorText, date, filePicker } from './ui.js';\nimport { mountHuaweiPush } from './harmony-admin.js';",
    ],
    [
      "const showKeyFile = filePicker($('#apns-key-file')), showCertificateFile = filePicker($('#apns-certificate-file')), showFcmFile = filePicker($('#fcm-key-file'));",
      "const showKeyFile = filePicker($('#apns-key-file')), showCertificateFile = filePicker($('#apns-certificate-file')), showFcmFile = filePicker($('#fcm-key-file')), huaweiPush = mountHuaweiPush(form, { $, t, html, filePicker, fileText });",
    ],
    [
      "    fcmStatus.dataset.tone = fcm.ready ? 'success' : '';",
      "    fcmStatus.dataset.tone = fcm.ready ? 'success' : '';\n    huaweiPush.render(value);",
    ],
    [
      "        render(await api('/admin/api/push', { method: 'PUT', body }));",
      "        Object.assign(body, await huaweiPush.collect());\n        render(await api('/admin/api/push', { method: 'PUT', body }));",
    ],
  ]);
}

function patchPublicUpdates(source) {
  return applyHunks(source, 'server/public/updates.js', './harmony-admin.js', [
    [
      "import { icon } from './icons.js';",
      "import { icon } from './icons.js';\nimport { mountHarmonyUpdates } from './harmony-admin.js';",
    ],
    [
      "  ['ios', 'iOS'],",
      "  ['ios', 'iOS'],\n  ['harmony', 'HarmonyOS'],",
    ],
    [
      "  const uploadStatus = $('#updates-upload-status');",
      "  const uploadStatus = $('#updates-upload-status');\n  const harmonyUpdates = mountHarmonyUpdates(panel, { $, t, html });",
    ],
    [
      '    refreshDeltaCandidates();\n  }',
      '    harmonyUpdates.syncFormFields(p);\n    refreshDeltaCandidates();\n  }',
    ],
    [
      "      const versionTitle = rel.platform === 'android'",
      "      const versionTitle = ['android', 'harmony'].includes(rel.platform)",
    ],
    [
      "    if (!uploadedArtifact) { toast(t('请先上传该安装包文件'), true); return; }",
      "    if (uploadedArtifact?.platform !== platformSelect.value) { toast(t('请先上传该安装包文件'), true); return; }",
    ],
    [
      "      await api('/admin/api/updates/publish', { method: 'POST', body });",
      "      harmonyUpdates.applyPublishFields(p, body);\n      await api('/admin/api/updates/publish', { method: 'POST', body });",
    ],
  ]);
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
  ['runtime/host.mjs', patchRuntimeHost],
  ['runtime/task-progress.mjs', patchTaskProgress],
  ['runtime/local-harness-bridge.mjs', patchHarnessBridge],
  ['server/public/devices.js', patchPublicDevices],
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

  const backupDir = join(hostDir, BACKUP_DIR_NAME);
  const manifestPath = join(backupDir, 'manifest.json');
  const manifest = existsSync(manifestPath)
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
