import english from './locales-en.js';

// Register HarmonyOS Admin Console English translations without patching `locales-en.js`.
Object.assign(english, {
  '支持的签名安装包：{0}': 'Supported signed packages: {0}',
  '应用包名 (bundleName)': 'Bundle name (bundleName)',
  'AppGallery 链接（可选）': 'AppGallery URL (optional)',
  '企业安装链接（可选）': 'Enterprise install URL (optional)',
  'HarmonyOS 应用包名无效': 'Invalid HarmonyOS bundle name',
  '安装链接无效': 'Invalid installation URL',
  '更新清单签名公钥 (ECDSA P-256)': 'Update manifest signing public key (ECDSA P-256)',
});

export function patchDeviceLabels(kinds, providerLabels) {
  if (kinds) kinds.harmonyos = 'HarmonyOS';
  if (providerLabels) providerLabels.huawei = 'Huawei Push Kit';
}

export function mountPairingQr($) {
  const card = $('#pairing-panel .card');
  let img = $('#pairing-qr');
  if (card && !img) {
    img = document.createElement('img');
    img.id = 'pairing-qr';
    img.alt = '二维码';
    img.width = 192;
    img.height = 192;
    img.dataset.private = '';
    img.hidden = true;
    card.append(img);
  }
  return {
    show(dataUrl) {
      if (!img) return;
      if (dataUrl) img.src = dataUrl;
      img.hidden = !dataUrl;
    },
    hide() {
      if (img) img.hidden = true;
    },
    reset() {
      if (!img) return;
      img.removeAttribute('src');
      img.hidden = true;
    },
  };
}

export function mountHuaweiPush(form, { $, t, html, filePicker, fileText }) {
  const anchor = $('#push-error', form);
  if (anchor && !$('#huawei-status', form)) {
    const row = (title, control) =>
      `<label class="row"><span class="row-copy"><span class="row-title">${title}</span></span>${control}</label>`;
    const wrapper = document.createElement('div');
    wrapper.innerHTML = html(
      `<div class="section-head"><h2 class="section-title">HarmonyOS 推送（Huawei Push Kit）</h2><span id="huawei-status" class="badge">正在读取</span></div>` +
      `<div class="card">` +
      `${row('启用 Huawei Push Kit (REST v3)', '<input name="huaweiEnabled" type="checkbox" role="switch" />')}` +
      `<label class="row"><span class="row-copy"><span class="row-title">华为 AGC 服务账号 (JSON)</span><span id="huawei-key-status" class="row-hint">可选；用于 HarmonyOS NEXT 原生离线推送</span></span><input id="huawei-key-file" type="file" accept=".json,application/json" /></label>` +
      `${row('清除已保存的 Huawei Push 凭证', '<input name="clearHuaweiCredentials" type="checkbox" />')}` +
      `</div>`,
    );
    while (wrapper.firstChild) anchor.before(wrapper.firstChild);
  }
  const showHuaweiFile = filePicker($('#huawei-key-file'));
  form.elements.clearHuaweiCredentials?.addEventListener('change', () => {
    if (form.elements.clearHuaweiCredentials.checked) form.elements.huaweiEnabled.checked = false;
  });

  return {
    render(value) {
      form.elements.huaweiEnabled.checked = Boolean(value.huawei?.enabled);
      form.elements.clearHuaweiCredentials.checked = false;
      $('#huawei-key-file').value = '';
      showHuaweiFile();
      const huawei = value.huawei || {};
      $('#huawei-key-status').textContent = huawei.hasPrivateKey
        ? t('已保存 ({0})', huawei.projectId || huawei.subAccount)
        : t('可选；用于 HarmonyOS NEXT 原生离线推送');
      const status = $('#huawei-status');
      status.textContent = huawei.ready ? t('已启用') : huawei.hasPrivateKey && !huawei.enabled ? t('已配置，未启用') : t('可选');
      status.dataset.tone = huawei.ready ? 'success' : '';
    },
    async collect() {
      const clear = form.elements.clearHuaweiCredentials.checked;
      const huaweiText = await fileText($('#huawei-key-file'));
      return {
        clearHuaweiCredentials: clear,
        ...(clear ? {} : {
          huawei: {
            enabled: form.elements.huaweiEnabled.checked,
            ...(huaweiText !== undefined ? { serviceAccount: huaweiText } : {}),
          },
        }),
      };
    },
  };
}

const PACKAGE_TYPES = {
  android: '.apk',
  ios: '.ipa',
  harmony: '.hap,.app',
  macos: '.dmg,.zip',
  windows: '.exe,.zip',
  linux: '.deb,.AppImage,.tar.gz,.gz,.zip',
};

export function mountHarmonyUpdates(panel, { $, t, html }) {
  const pkgRow = $('#updates-pkg-row', panel);
  if (pkgRow && !$('#updates-gallery-row', panel)) {
    const tmp = document.createElement('div');
    tmp.innerHTML = html(
      `<label class="row" id="updates-gallery-row" hidden><span class="row-copy"><span class="row-title">AppGallery 链接（可选）</span></span><input id="updates-gallery-url" name="appGalleryUrl" type="url" /></label>` +
      `<label class="row" id="updates-enterprise-row" hidden><span class="row-copy"><span class="row-title">企业安装链接（可选）</span></span><input id="updates-enterprise-url" name="enterpriseInstallUrl" type="url" /></label>`,
    );
    pkgRow.after(...tmp.children);
  }
  const keyHeading = panel.querySelector('#updates-key-fingerprint')?.closest('.section')?.querySelector('.section-title');
  if (keyHeading) keyHeading.textContent = t('更新清单签名公钥 (ECDSA P-256)');

  return {
    syncFormFields(p) {
      const isHarmony = p === 'harmony';
      const accept = PACKAGE_TYPES[p] ?? '';
      if (accept) {
        $('#updates-artifact-file').accept = accept;
        $('#updates-artifact-hint').textContent = t('支持的签名安装包：{0}', accept.split(',').join(', '));
      }
      $('#updates-delta-row').hidden = p === 'ios' || isHarmony;
      $('#updates-gallery-row').hidden = $('#updates-gallery-url').disabled = !isHarmony;
      $('#updates-enterprise-row').hidden = $('#updates-enterprise-url').disabled = !isHarmony;
      if (isHarmony) {
        $('#updates-pkg-label').textContent = t('应用包名 (bundleName)');
        $('#updates-package-name').name = 'bundleName';
        $('#updates-package-name').placeholder = 'dev.rokbot.local';
      } else {
        $('#updates-package-name').name = p === 'ios' ? 'bundleId' : 'packageName';
      }
    },
    applyPublishFields(p, body) {
      if (p !== 'harmony') return;
      if ($('#updates-version-code').value.trim()) body.versionCode = $('#updates-version-code').value.trim();
      if ($('#updates-package-name').value.trim()) body.bundleName = $('#updates-package-name').value.trim();
      body.appGalleryUrl = $('#updates-gallery-url').value.trim();
      body.enterpriseInstallUrl = $('#updates-enterprise-url').value.trim();
      delete body.generateDeltaFrom;
    },
  };
}
