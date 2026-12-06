import assert from 'node:assert/strict';
import fs from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const HARMONY_NEXT_ROOT = path.resolve(__dirname, '..');
const REPO_ROOT = path.resolve(HARMONY_NEXT_ROOT, '..');
const ETS_ROOT = path.join(HARMONY_NEXT_ROOT, 'entry/src/main/ets');
const CORE_ROOT = path.join(HARMONY_NEXT_ROOT, 'commons/core/src/main/ets');

const EMOJI_RE = /[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]/u;

const SPLIT_MODULE_COMPANIONS = {
  'features/chat/MessageItemView.ets': [
    'features/chat/cards/BubbleImageLayoutHelper.ets',
    'features/chat/cards/MessageToolAndTrailCards.ets',
    'features/chat/cards/MessageInteractiveCards.ets',
    'features/chat/cards/MessageAttachmentsGrid.ets'
  ],
  'features/chat/TranscriptPane.ets': [
    'features/chat/TranscriptDisplayHelper.ets',
    'features/chat/TranscriptDocPreviewController.ets',
    'features/chat/TranscriptHeaderOverlay.ets',
    'features/chat/TranscriptImagePreviewOverlay.ets'
  ],
  'state/RokAppStore.ets': [
    'state/RokTranscriptMergeHelper.ets',
    'state/RokBackgroundAndBoxTracker.ets',
    'state/RokWidgetAndNotificationHelper.ets',
    'state/RokRealtimeDeltaProcessor.ets',
    'state/RokReadAndResolutionStore.ets',
    'state/RokMoodAndCapsuleEngine.ets'
  ]
};
const stringTable = locale => Object.fromEntries(JSON.parse(fs.readFileSync(path.join(ETS_ROOT, '../resources', locale, 'element/string.json'), 'utf8')).string.map(row => [row.name, row.value]));
const zhStrings = stringTable('base'), enStrings = stringTable('en_US');
/** An ArkTS source (including co-located split sub-modules) with the wording of each string resource written next to its reference. */
function readEts(file) {
  let raw = fs.readFileSync(file, 'utf8');
  const relEts = path.relative(ETS_ROOT, file).split(path.sep).join('/');
  const companions = SPLIT_MODULE_COMPANIONS[relEts];
  if (companions) {
    for (const subRel of companions) {
      const subPath = path.join(ETS_ROOT, subRel);
      if (fs.existsSync(subPath)) {
        raw += '\n' + fs.readFileSync(subPath, 'utf8');
      }
    }
  }
  return raw.replace(/\$r\('app\.string\.(\w+)'\)/g, (ref, key) => `${ref}/* ${zhStrings[key]} | ${enStrings[key]} */`);
}
/** True when the source shows the string resource whose Chinese and English wording are exactly these. */
function showsText(source, zh, en) {
  return Object.keys(zhStrings).some(key => zhStrings[key] === zh && enStrings[key] === en && source.includes(`$r('app.string.${key}')`));
}

function walkFiles(dir, suffix) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) {
      out.push(...walkFiles(full, suffix));
    } else if (!suffix || ent.name.endsWith(suffix)) {
      out.push(full);
    }
  }
  return out;
}

const UI_DIRS = ['theme', 'state', 'components', 'features', 'extensions', 'entryability', 'pages'];

test('HarmonyOS NEXT UI files contain zero legacy brand names and zero emojis', () => {
  for (const sub of UI_DIRS) {
    const files = walkFiles(path.join(ETS_ROOT, sub), '.ets');
    assert.ok(files.length > 0, `Expected .ets files under ${sub}`);
    for (const file of files) {
      const rel = path.relative(HARMONY_NEXT_ROOT, file);
      const src = fs.readFileSync(file, 'utf8');
      if (!rel.endsWith('RokInsightIntentExecutor.ets')) {
        assert.equal(src.toLowerCase().includes('grok'), false, `${rel} must not contain legacy brand 'grok'`);
      }
      assert.equal(EMOJI_RE.test(src), false, `${rel} must not contain system emoji glyphs`);
      assert.equal(src.includes('ActionSheet.show'), false, `${rel} must use RokChoiceSheet instead of ActionSheet`);
      assert.equal(src.includes('TextPickerDialog.show'), false, `${rel} must use RokChoiceSheet instead of TextPickerDialog`);
    }
  }
  for (const [locale, table] of [['base', zhStrings], ['en_US', enStrings]]) {
    for (const [key, text] of Object.entries(table)) {
      assert.equal(text.toLowerCase().includes('grok'), false, `${locale} string ${key} must not contain legacy brand 'grok'`);
      assert.equal(EMOJI_RE.test(text), false, `${locale} string ${key} must not contain system emoji glyphs`);
    }
  }
});

const FALLBACK_SCENARIO_KEYS = Object.freeze([
  'suggestions',
  'summarization',
  'memoryExtraction',
  'autoReview',
  'subagent',
  'automation'
]);

test('ModelConfigSheet scenario keys match host/runtime/model-routing.mjs SCENARIO_KEYS', () => {
  const hostRoutingPath = path.join(REPO_ROOT, 'host/runtime/model-routing.mjs');
  let hostKeys = [...FALLBACK_SCENARIO_KEYS];
  if (fs.existsSync(hostRoutingPath)) {
    const hostRouting = fs.readFileSync(hostRoutingPath, 'utf8');
    const match = /SCENARIO_KEYS\s*=\s*Object\.freeze\(\[(.*?)\]\)/s.exec(hostRouting);
    assert.ok(match, 'SCENARIO_KEYS found in model-routing.mjs');
    hostKeys = [...match[1].matchAll(/'([A-Za-z]+)'/g)].map(m => m[1]);
    assert.deepEqual(hostKeys, [...FALLBACK_SCENARIO_KEYS], 'FALLBACK_SCENARIO_KEYS must stay in sync with host/runtime/model-routing.mjs');
  }

  const modelSheet = readEts(path.join(ETS_ROOT, 'features/models/ModelConfigSheet.ets'));
  for (const key of hostKeys) {
    assert.ok(modelSheet.includes(`key: '${key}'`), `ModelConfigSheet missing scenario route key: ${key}`);
  }
  assert.ok(showsText(modelSheet, '场景模型', 'Scenario Models'));
  assert.ok(showsText(modelSheet, '单 Bot 模型路由', 'Per-Bot Routes'));
});

test('Suggestions v2, GroupCreate, CanvasStage, and FormExtension parity contracts', () => {
  const suggestionBar = readEts(path.join(ETS_ROOT, 'features/chat/SuggestionBar.ets'));
  assert.ok(suggestionBar.includes('matchLocalHabitScore'));
  assert.equal(/fallback_?presets|staticPresets/i.test(suggestionBar), false);

  const suggestionSettings = readEts(path.join(ETS_ROOT, 'features/suggestions/SuggestionSettingsSheet.ets'));
  for (const copy of ['输入建议', '根据习惯学习', '本地补全', '清空学习记录', '个性化']) {
    assert.ok(suggestionSettings.includes(copy), `SuggestionSettingsSheet missing ${copy}`);
  }

  const groupCreate = readEts(path.join(ETS_ROOT, 'features/group/GroupCreateSheet.ets'));
  assert.ok(groupCreate.includes('MAX_GROUP_BOTS = 6'));
  assert.ok(groupCreate.includes('MAX_GROUP_NAME_LEN = 72'));
  assert.ok(showsText(groupCreate, '创建群聊', 'New Group Chat'));
  assert.ok(showsText(groupCreate, '收件人：', 'To:'));

  const canvasStage = readEts(path.join(ETS_ROOT, 'features/canvas/CanvasStagePage.ets'));
  assert.ok(canvasStage.includes('onLoadIntercept'));
  assert.ok(canvasStage.includes('domStorageAccess(false)'));
  assert.equal(canvasStage.includes('javaScriptProxy'), false, 'Offline Canvas Stage must not expose a JS bridge');

  const formExt = readEts(path.join(ETS_ROOT, 'extensions/form/RokFormExtensionAbility.ets'));
  for (const forbidden of ['@kit.AudioKit', '@kit.CameraKit', '@kit.MediaKit', '@kit.BackgroundTasksKit']) {
    assert.equal(formExt.includes(forbidden), false, `FormExtensionAbility must not import ${forbidden}`);
  }
});

test('HarmonyOS NEXT module.json5, main_pages.json, and form_config.json point to valid source files', () => {
  const mainDir = path.join(HARMONY_NEXT_ROOT, 'entry/src/main');
  const modJson = JSON.parse(fs.readFileSync(path.join(mainDir, 'module.json5'), 'utf8'));
  assert.ok(Array.isArray(modJson.module.metadata), 'Expected module.metadata in module.json5');
  const clientIdMeta = modJson.module.metadata.find(m => m.name === 'client_id');
  assert.equal(clientIdMeta?.value, '6917623351075518721', 'Expected AGC client_id 6917623351075518721 in module.json5');
  for (const ab of modJson.module.abilities) {
    assert.ok(fs.existsSync(path.join(mainDir, ab.srcEntry)), `Missing ability entry ${ab.srcEntry}`);
  }
  for (const ext of modJson.module.extensionAbilities) {
    assert.ok(fs.existsSync(path.join(mainDir, ext.srcEntry)), `Missing extension entry ${ext.srcEntry}`);
  }

  const pages = JSON.parse(fs.readFileSync(path.join(mainDir, 'resources/base/profile/main_pages.json'), 'utf8'));
  for (const page of pages.src) {
    assert.ok(fs.existsSync(path.join(ETS_ROOT, `${page}.ets`)), `Missing page ${page}.ets`);
  }

  const forms = JSON.parse(fs.readFileSync(path.join(mainDir, 'resources/base/profile/form_config.json'), 'utf8'));
  for (const f of forms.forms) {
    assert.ok(fs.existsSync(path.join(mainDir, f.src)), `Missing widget card ${f.src}`);
  }
});

test('Bot Avatar 13 official silhouettes, 6 procedural styles, RokLogoMark, and HarmonyOS SDK 26 native effects', () => {
  const avatarData = readEts(path.join(ETS_ROOT, 'components/common/RokBotAvatarData.ets'));
  const expectedShapes = [
    'blob', 'cloud', 'square', 'sparkle', 'clover', 'heart', 'flower',
    'teardrop', 'tablet', 'wedge', 'house', 'star', 'hex'
  ];
  for (const sh of expectedShapes) {
    assert.ok(avatarData.includes(`id: '${sh}'`), `RokBotAvatarData missing official silhouette: ${sh}`);
  }

  const expectedStyles = ['chassis', 'antenna', 'visor', 'pixel', 'orb', 'official'];
  for (const st of expectedStyles) {
    assert.ok(avatarData.includes(`id: '${st}'`), `RokBotAvatarData missing official style: ${st}`);
  }

  const stylePage = readEts(path.join(ETS_ROOT, 'features/profile/AvatarStylePage.ets'));
  assert.ok(showsText(stylePage, 'Bot 图标样式', 'Bot Icon Style'));

  const logoMark = readEts(path.join(ETS_ROOT, 'components/common/RokLogoMark.ets'));
  assert.ok(logoMark.includes('1024'));

  const effects = readEts(path.join(ETS_ROOT, 'theme/RokHarmonyEffects.ets'));
  assert.ok(effects.includes('HdsEffectBuilder'), 'Expected @kit.UIDesignKit HdsEffectBuilder');
  assert.ok(effects.includes('pointLight'), 'Expected native pointLight');
  assert.ok(effects.includes('ImmersiveMaterial'), 'Expected native HarmonyOS 26 ImmersiveMaterial');

  const voiceOverlay = readEts(path.join(ETS_ROOT, 'features/voice/VoiceCallOverlay.ets'));
  assert.ok(voiceOverlay.includes('DUAL_EDGE_FLOW_LIGHT_WITH_BACKGROUND_MASK'));

  const shell = readEts(path.join(ETS_ROOT, 'features/chat/WorkspaceShell.ets'));
  const routeDest = readEts(path.join(ETS_ROOT, 'state/RokWorkspaceController.ets'));
  assert.ok(shell.includes('Navigation(this.navStack)'), 'Expected native HarmonyOS Navigation stack');
  assert.ok(routeDest.includes('NavDestination()'), 'Expected native HarmonyOS NavDestination in RokRouteDestination');
  assert.ok(routeDest.includes('NavigationSystemTransitionType.SLIDE_RIGHT'), 'Expected native SLIDE_RIGHT system transition');
  assert.ok(shell.includes('SheetSize.FIT_CONTENT'), 'Expected SheetSize.FIT_CONTENT on half-modal sheets');

  const entryAbility = readEts(path.join(ETS_ROOT, 'entryability/EntryAbility.ets'));
  assert.ok(entryAbility.includes('KeyboardAvoidMode.RESIZE_WITH_CARET'), 'Expected native KeyboardAvoidMode');
  assert.ok(entryAbility.includes('requestEnableNotification'), 'Expected system notification authorization request');
  assert.ok(entryAbility.includes('requestSuspendDelay'), 'Expected native HarmonyOS requestSuspendDelay in onBackground');
  assert.equal(entryAbility.includes('reconnectRealtimeStreams(0)'), false, 'onBackground must not tear down healthy SSE streams');

  const liveView = readEts(path.join(ETS_ROOT, 'features/voice/LiveViewController.ets'));
  assert.ok(liveView.includes('downloadTemplate'), 'Expected NotificationKit live progress template');
  assert.ok(liveView.includes('setBadgeNumber'), 'Expected launcher badge count sync');
  assert.ok(liveView.includes('SUBMODE_LIVE_VIEW_NOTIFICATION'), 'Expected BackgroundTasksKit system live view submode');
  assert.ok(liveView.includes('SlotType.LIVE_VIEW'), 'Expected native LIVE_VIEW slot instead of ordinary notification');
  assert.equal(liveView.includes('SlotType.SERVICE_INFORMATION'), false, 'Live actions must not publish ordinary SERVICE_INFORMATION notifications');
  assert.equal(fs.existsSync(path.join(ETS_ROOT, 'components/common/RokDynamicCapsule.ets')), false, 'Must not reinvent a custom in-app Dynamic Capsule wheel');

  const suggestionBarSrc = readEts(path.join(ETS_ROOT, 'features/chat/SuggestionBar.ets'));
  assert.ok(suggestionBarSrc.includes('RokHarmonyEffects.suggestionGlassEffect'), 'Expected native translucent backgroundEffect on SuggestionBar');
  assert.ok(suggestionBarSrc.includes('RokHarmonyEffects.suggestionGlassMaterial'), 'Expected HarmonyOS SDK 26 ImmersiveMaterial ULTRA_THIN on SuggestionBar');
  assert.ok(suggestionBarSrc.includes('.align(Alignment.Start)'), 'Expected left-aligned horizontal pill rail on SuggestionBar');
  assert.ok(effects.includes('ImmersiveStyle.ULTRA_THIN'), 'Expected native ImmersiveStyle.ULTRA_THIN in RokHarmonyEffects');

  const mdViewSrc = readEts(path.join(ETS_ROOT, 'components/markdown/RokMarkdownView.ets'));
  assert.ok(mdViewSrc.includes('textBackgroundStyle'), 'Expected native Span textBackgroundStyle for inline code');
  assert.ok(mdViewSrc.includes('TextDecorationType.LineThrough'), 'Expected native Span strikethrough decoration');
  assert.ok(mdViewSrc.includes('FontStyle.Italic'), 'Expected native Span italic formatting');

  const storeSrc = readEts(path.join(ETS_ROOT, 'state/RokAppStore.ets'));
  assert.ok(storeSrc.includes('markAgentRead'), 'Expected markAgentRead sync to prevent unread inflation');
  assert.ok(storeSrc.includes('syncGenerationCapsule'), 'Expected LiveView capsule sync during Bot generation');
  assert.ok(storeSrc.includes('publishLocalNotification'), 'Expected native notification on Bot reply');
  assert.ok(storeSrc.includes('syncPushRegistrationOnConnect'), 'Expected automatic Push Kit token registration on connect');

  const computersSheet = readEts(path.join(ETS_ROOT, 'features/computers/ComputersSheet.ets'));
  assert.ok(computersSheet.includes('MixedMode.All'), 'Expected MixedMode.All for loopback VNC WebView');
  assert.ok(computersSheet.includes('onSslErrorEventReceive'), 'Expected SSL handler for direct VNC WebView');
  assert.ok(computersSheet.includes('align(Alignment.Top)'), 'Expected top-aligned Scroll in ComputersSheet');
  assert.ok(computersSheet.includes('Refresh({ refreshing: this.refreshing'), 'Expected native HarmonyOS Refresh in ComputersSheet');
  assert.ok(showsText(computersSheet, '由 Host 管理', 'Managed by Host'), 'Expected iOS RBComputers subtitle parity');
  assert.ok(showsText(computersSheet, '尚无已连接的电脑', 'No connected computers'), 'Expected iOS RBComputers empty state parity');

  const localizeSrc = readEts(path.join(ETS_ROOT, 'theme/RokLocalize.ets'));
  assert.ok(localizeSrc.includes('i18n.System.setAppPreferredLanguage'), 'Expected native HarmonyOS setAppPreferredLanguage in RokLocalize');

  assert.ok(storeSrc.includes('applyAppSettings'), 'Expected unified reactive applyAppSettings in RokAppStore');
  assert.ok(storeSrc.includes('updateAgentProfileOptimistic'), 'Expected 0ms optimistic Bot profile sync in RokAppStore');
  assert.ok(storeSrc.includes('preloadAllCachedTranscripts'), 'Expected cold-start SQLite transcript preloading in RokAppStore');
  assert.ok(storeSrc.includes('persistTranscriptSnapshot'), 'Expected write-through SQLite transcript persistence in RokAppStore');
  assert.ok(storeSrc.includes('warmAllBotTranscriptsInBackground'), 'Expected background transcript warm-caching across Bots');

  const agentListSrc = readEts(path.join(ETS_ROOT, 'features/chat/AgentListPane.ets'));
  assert.ok(agentListSrc.includes('agentRenderKey'), 'Expected rich ForEach keyGenerator in AgentListPane');
  assert.ok(agentListSrc.includes('ag.name'), 'Expected AgentListPane ForEach key to react to Bot rename');

  const rokAvatarSrc = readEts(path.join(ETS_ROOT, 'components/common/RokAvatar.ets'));
  assert.ok(rokAvatarSrc.includes('@kit.ArkGraphics2D'), 'Expected native @kit.ArkGraphics2D in RokAvatar');
  assert.ok(rokAvatarSrc.includes('displaySync.create()'), 'Expected native displaySync VSync ticker in RokAvatar');
  assert.ok(rokAvatarSrc.includes('computeBlink'), 'Expected natural procedural eye blinking in RokAvatar');
  assert.ok(rokAvatarSrc.includes('normalizeAvatarMoodState'), 'Expected 7-state behavior mood normalizer in RokAvatar');
  for (const mood of ['sleeping', 'happy', 'error', 'waiting', 'working', 'thinking', 'idle']) {
    assert.ok(rokAvatarSrc.includes(`return '${mood}'`), `RokAvatar missing normalized mood state: ${mood}`);
  }
  assert.ok(rokAvatarSrc.includes('stepAutonomousGaze'), 'Expected autonomous curious gaze in RokAvatar');
  assert.ok(rokAvatarSrc.includes('computePokeFrame'), 'Expected interactive spin-bounce poke in RokAvatar');
  assert.ok(storeSrc.includes('getAgentAvatarState'), 'Expected live Bot behavior mood state resolver in RokAppStore');
  assert.ok(storeSrc.includes('inferStreamingPhaseFromEntry'), 'Expected tool/reasoning/streaming mood inference in RokAppStore');
  assert.ok(storeSrc.includes('triggerAgentPoke'), 'Expected interactive Bot poke trigger in RokAppStore');
  assert.ok(
    agentListSrc.includes('agentId: this.agent.id') || agentListSrc.includes('agentId: agent.id'),
    'Expected live agentId wired into AgentListPane conversation avatars'
  );
  assert.ok(agentListSrc.includes('struct RokConversationRow'), 'Expected reactive @ComponentV2 RokConversationRow for live preview & time updates');
  assert.equal(agentListSrc.includes('@ComponentV2({ freezeWhenInactive: true })'), false, 'AgentListPane NavBar must stay unfrozen so swipe-back and background updates render in 0ms');
  assert.ok(storeSrc.includes('applyTranscriptSummaryToAgent') && storeSrc.includes('syncAgentRowWithTranscript'), 'Expected ground-truth transcript summary synchronization in RokAppStore');
  assert.ok(agentListSrc.includes('agentId: pinItem.item.id'), 'Expected live agentId wired into AgentListPane Repeat pinned avatars');

  // Streaming chat & HarmonyOS native dialog/bubble animation parity
  assert.ok(effects.includes('chatBubbleTransition'), 'Expected Rosen chatBubbleTransition singleton');
  assert.ok(effects.includes('curves.springMotion'), 'Expected native ArkUI curves.springMotion');
  assert.ok(effects.includes('TransitionEffect.asymmetric'), 'Expected native TransitionEffect.asymmetric');
  assert.equal(effects.includes('PointLightSourceType.SOFT'), false, 'Buttons must not use competing SOFT pointLight emitters that flicker');

  const transcriptPane = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(transcriptPane.includes('RokHarmonyEffects.chatBubbleTransition'), 'Expected native bubble transition in TranscriptPane');
  assert.ok(transcriptPane.includes('this.store.entryKeyOf(entry)'), 'Expected stable ListItem ForEach key during streaming');
  assert.ok(transcriptPane.includes('PulseSymbolEffect'), 'Expected native PulseSymbolEffect on thinking bubble');
  assert.equal(transcriptPane.includes('entry.text.length'), false, 'TranscriptPane ForEach key must not remount ListItem on token length');

  const messageView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  const attachmentHelper = readEts(path.join(ETS_ROOT, 'features/chat/AttachmentActionHelper.ets'));
  assert.ok(
    mdViewSrc.includes('fastTextHash(block.text)'),
    'RokMarkdownView Repeat<MarkdownBlock> key must include fastTextHash(block.text) so @ReusableV2 bubble reuse never retains stale block text'
  );
  assert.ok(
    messageView.includes('private get cur(): TranscriptEntry'),
    'MessageItemView must resolve active entry via renderKey-guarded cur getter so reused bubbles never flash recycled liveEntry state'
  );
  assert.ok(messageView.includes('subscribeEntry'), 'Expected in-place streaming subscription in MessageItemView');
  assert.ok(messageView.includes('resolveAttachmentDataUrl'), 'Expected /connect/attachment image hydration in MessageItemView');
  assert.ok(transcriptPane.includes('bindContentCover(') && transcriptPane.includes('PinchGesture('), 'Expected single root bindContentCover + PinchGesture image preview in TranscriptPane');
  assert.equal(messageView.includes('bindContentCover('), false, 'MessageItemView must not carry dead duplicate bindContentCover per bubble');
  assert.ok(messageView.includes('RokAttachmentPreviewSheet'), 'Expected native bindSheet HTML & document preview in MessageItemView');
  assert.ok(attachmentHelper.includes('filePreview.canPreview'), 'Expected native HarmonyOS PreviewKit capability check in AttachmentActionHelper');
  assert.ok(messageView.includes('widgetOptions'), 'Expected interactive SendToUser widget option pills');
  assert.equal(messageView.includes("att.path + '_' + att.url"), false, 'Attachment ForEach key must not inline multi-MB base64 data URLs');
  assert.ok(messageView.includes('PulseSymbolEffect'), 'Expected native PulseSymbolEffect on reasoning section');

  const docSheet = readEts(path.join(ETS_ROOT, 'components/common/RokAttachmentPreviewSheet.ets'));
  assert.ok(docSheet.includes('Tabs('), 'Expected native HarmonyOS Tabs in RokAttachmentPreviewSheet');
  assert.ok(docSheet.includes('onLoadIntercept'), 'Expected offline network sandbox on HTML preview WebView');

  const composerBar = readEts(path.join(ETS_ROOT, 'features/chat/ComposerBar.ets'));
  assert.ok(composerBar.includes('.bindMenu('), 'Expected native HarmonyOS bindMenu on attachment button');
  assert.ok(composerBar.includes('ReplaceSymbolEffect'), 'Expected native ReplaceSymbolEffect (+ <-> x) on attachment button');
  assert.equal(composerBar.includes('attachMenuOpen'), false, 'ComposerBar must not use un-animated inline attachMenuOpen row');

  for (const dialogRel of [
    'features/chat/BotProfilePage.ets',
    'features/chat/AgentListPane.ets',
    'features/pairing/ConnectionSettingsSheet.ets',
    'features/suggestions/SuggestionSettingsSheet.ets',
    'features/library/BotLibrarySheet.ets',
    'features/connectors/ConnectorsSheet.ets',
    'features/vault/VaultSheet.ets'
  ]) {
    const dialogSrc = readEts(path.join(ETS_ROOT, dialogRel));
    assert.ok(dialogSrc.includes('this.getUIContext().showAlertDialog('), `${dialogRel} must use native HarmonyOS showAlertDialog`);
  }
  const botProfile = readEts(path.join(ETS_ROOT, 'features/chat/BotProfilePage.ets'));
  assert.equal(botProfile.includes('confirmDelete'), false, 'BotProfilePage must not use static inline confirmDelete box');

  // Strict zero hand-rolled animation audit across all UI .ets files
  for (const sub of UI_DIRS) {
    for (const file of walkFiles(path.join(ETS_ROOT, sub), '.ets')) {
      const rel = path.relative(HARMONY_NEXT_ROOT, file);
      const src = fs.readFileSync(file, 'utf8');
      assert.equal(src.includes('animateTo('), false, `${rel} must not use hand-rolled animateTo`);
      assert.equal(src.includes('geometryTransition('), false, `${rel} must not use cross-NavDestination geometryTransition`);
      assert.equal(src.includes('setInterval('), false, `${rel} must not run hand-rolled JS setInterval loops`);
      assert.equal(src.includes('PanGesture('), false, `${rel} must use native swipeAction instead of PanGesture`);
    }
  }
});

test('RokMarkdownParser parses CJK bold, italic, bold-italic, inline code, strikethrough, links, snake_case, H1-H6, and task/ordered lists', async () => {
  const parserPath = path.join(ETS_ROOT, 'components/markdown/RokMarkdownParser.ets');
  const jsSource = stripTypeScriptTypes(fs.readFileSync(parserPath, 'utf8'));
  const mod = await import(`data:text/javascript;base64,${Buffer.from(jsSource, 'utf8').toString('base64')}`);

  const spans = mod.parseInlineMarkdown(
    '这是**粗体中文**与*斜体*、***粗斜体***、`hvigorw assembleHap`、~~旧方案~~以及[**官方文档**](https://example.com/docs)，保留 snake_case_var_name 不误伤。'
  );
  assert.ok(spans.some(s => s.text === '粗体中文' && s.bold && !s.italic));
  assert.ok(spans.some(s => s.text === '斜体' && s.italic && !s.bold));
  assert.ok(spans.some(s => s.text === '粗斜体' && s.bold && s.italic));
  assert.ok(spans.some(s => s.text === 'hvigorw assembleHap' && s.code));
  assert.ok(spans.some(s => s.text === '旧方案' && s.strike));
  assert.ok(spans.some(s => s.text === '官方文档' && s.bold && s.url === 'https://example.com/docs'));
  assert.ok(spans.some(s => s.text.includes('snake_case_var_name') && !s.italic && !s.bold));

  const blocks = mod.parseMarkdownBlocks([
    '#### 四级标题说明',
    '',
    '1. **第一步**：检查 `module.json5`',
    '',
    '2. **第二步**：构建安装包',
    '  - [x] 已完成编译',
    '  - [ ] 待安装验证',
    '',
    '| 模块 | 状态 |',
    '| :--- | :---: |',
    '| **Markdown** | `OK` |'
  ].join('\n'));

  assert.equal(blocks[0].kind, 'heading');
  assert.equal(blocks[0].level, 4);
  assert.equal(blocks[0].spans[0].bold, true);

  assert.equal(blocks[1].kind, 'list');
  assert.equal(blocks[1].listItems.length, 4);
  assert.equal(blocks[1].listItems[0].orderedNumber, '1.');
  assert.ok(blocks[1].listItems[0].spans.some(s => s.text === '第一步' && s.bold));
  assert.equal(blocks[1].listItems[1].orderedNumber, '2.');
  assert.equal(blocks[1].listItems[2].taskState, 1);
  assert.equal(blocks[1].listItems[3].taskState, 0);

  assert.equal(blocks[2].kind, 'table');
  assert.deepEqual(blocks[2].colAligns, ['start', 'center']);
  assert.ok(blocks[2].cellSpans[1][0].some(s => s.text === 'Markdown' && s.bold));
  assert.ok(blocks[2].cellSpans[1][1].some(s => s.text === 'OK' && s.code));

  // Single-line conversation preview normalization & bold span parsing (including truncated bold)
  const previewLine = mod.normalizeMarkdownPreviewLine('### 登录回来了，**1160 分**。任务...');
  assert.equal(previewLine, '登录回来了，**1160 分**。任务...');
  const previewSpans = mod.parseInlineMarkdown(previewLine);
  assert.ok(previewSpans.some(s => s.text === '1160 分' && s.bold));
  assert.equal(mod.stripMarkdownToPlainText('> - 已完成 **1160 分** [详情](https://example.com)'), '已完成 1160 分 详情');
  const truncatedBold = mod.parseInlineMarkdown(mod.normalizeMarkdownPreviewLine('已完成，**今日积分 1160'));
  assert.ok(truncatedBold.some(s => s.text === '今日积分 1160' && s.bold));
});

test('HarmonyOS 7 native parity: Inline HTML/Canvas cards, Password Vault, Screen Handoff, Activity Trail, LiveView, and Read State', () => {
  const inlineWeb = readEts(path.join(ETS_ROOT, 'components/common/RokInlineWebCard.ets'));
  assert.ok(inlineWeb.includes('onInterceptRequest') && inlineWeb.includes('WebResourceResponse'), 'RokInlineWebCard must serve HTML via official ArkWeb onInterceptRequest so #hex/% CSS never truncates');
  assert.ok(inlineWeb.includes('onLoadIntercept'), 'RokInlineWebCard must enforce offline network sandbox');

  const docSheet = readEts(path.join(ETS_ROOT, 'components/common/RokAttachmentPreviewSheet.ets'));
  assert.ok(docSheet.includes('onInterceptRequest') && docSheet.includes('WebResourceResponse'), 'RokAttachmentPreviewSheet must serve HTML via official ArkWeb onInterceptRequest');
  assert.ok(docSheet.includes('RokCodeView'), 'RokAttachmentPreviewSheet must render code/JSON/source with native RokCodeView');
  assert.ok(docSheet.includes('buildDelimitedTableView'), 'RokAttachmentPreviewSheet must provide structured CSV/TSV table preview');

  const canvasStage = readEts(path.join(ETS_ROOT, 'features/canvas/CanvasStagePage.ets'));
  assert.ok(canvasStage.includes("'base64'"), 'CanvasStagePage must load HTML via base64');
  assert.equal(canvasStage.includes("'base64', 'about:blank'"), false, 'CanvasStagePage loadData must not pass invalid about:blank baseUrl with base64');

  const vaultSheet = readEts(path.join(ETS_ROOT, 'features/vault/VaultSheet.ets'));
  assert.ok(showsText(vaultSheet, '密码柜与授权规则', 'Password Vault & Rules'), 'Expected VaultSheet header');
  assert.ok(vaultSheet.includes('InputType.Password'), 'Expected native password input in VaultSheet');
  assert.ok(vaultSheet.includes('listAutoApproveRules'), 'Expected auto-approve rules management in VaultSheet');

  const computersSheet = readEts(path.join(ETS_ROOT, 'features/computers/ComputersSheet.ets'));
  // Every hand-back surface mounts the shared button and reads the Store's one handoff state, so a tap on one
  // settles all of them; none may call the Host or keep a private "handing back" flag of its own.
  const handBackButton = readEts(path.join(ETS_ROOT, 'components/common/RokHandBackButton.ets'));
  assert.ok(handBackButton.includes('this.store.handBackBox(this.agentId)'), 'Expected RokHandBackButton to use the Store hand-back action');
  for (const file of ['features/computers/ComputersSheet.ets', 'features/chat/MessageItemView.ets', 'features/chat/TranscriptPane.ets']) {
    const surface = readEts(path.join(ETS_ROOT, file));
    assert.ok(surface.includes('RokHandBackButton(') && surface.includes('this.store.boxHandoffs.get('), `Expected shared handoff state in ${file}`);
    assert.equal(/completeBoxHandoff|handingBack/.test(surface), false, `${file} must not hand back on its own`);
  }

  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  assert.ok(msgView.includes('RokInlineWebCard'), 'Expected inline HTML/Canvas preview card in MessageItemView');
  assert.ok(msgView.includes('MessageActivityTrailCard'), 'Expected grouped collapsible tool activity trail in MessageItemView');
  assert.ok(msgView.includes("'secret-request'"), 'Expected Vault secret-request card in MessageItemView');
  assert.ok(msgView.includes("'credential-request'"), 'Expected credential-request card in MessageItemView');
  assert.ok(msgView.includes("'user-form'"), 'Expected multi-field user-form card in MessageItemView');
  assert.ok(msgView.includes("'box-handoff'"), 'Expected remote screen handoff card in MessageItemView');
  assert.ok(msgView.includes("'always'"), 'Expected 3-button Always Allow approval option in MessageItemView');

  const transcriptPane = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(transcriptPane.includes('displayEntries'), 'Expected grouped internal activity steps in TranscriptPane');
  assert.ok(transcriptPane.includes('.contentEndOffset('), 'TranscriptPane List must use contentEndOffset so messages scroll behind translucent SuggestionBar/ComposerBar');
  assert.ok(transcriptPane.includes('.contentStartOffset('), 'TranscriptPane List must use contentStartOffset so messages scroll behind floating header');
  assert.ok(transcriptPane.includes('completeSuggestion'), 'TranscriptPane must support /local/suggestions/complete inline AI completion');
  assert.ok(transcriptPane.includes("'tap'"), 'TranscriptPane must report tap feedback matching host/server/suggestions.mjs');
  assert.ok(transcriptPane.includes('scrollToEntryId'), 'TranscriptPane must support reply-quote scroll jump');
  assert.equal(transcriptPane.includes('wand_and_stars'), false, 'Thinking bubble must not render redundant wand_and_stars icon next to avatar');

  const suggestionBar = readEts(path.join(ETS_ROOT, 'features/chat/SuggestionBar.ets'));
  assert.ok(suggestionBar.includes('backgroundEffect(RokHarmonyEffects.suggestionGlassEffect'), 'SuggestionBar pills must use native translucent backgroundEffect');
  assert.ok(suggestionBar.includes('HitTestMode.Transparent'), 'SuggestionBar strip must stay transparent around pills');
  assert.ok(suggestionBar.includes('aiCompletionSuffix'), 'SuggestionBar must render inline AI completion pill');
  assert.equal(suggestionBar.includes('BlurStyle.Thin'), false, 'SuggestionBar must not stack opaque Light-mode BlurStyle.Thin');

  const liveView = readEts(path.join(ETS_ROOT, 'features/voice/LiveViewController.ets'));
  assert.ok(liveView.includes('NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW'), 'Expected HarmonyOS 7 NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW');
  assert.ok(liveView.includes('updateDataTransferProgress'), 'Expected HarmonyOS 7 updateDataTransferProgress');
  assert.ok(liveView.includes('continuousTaskCancel'), 'Expected continuousTaskCancel state recovery');

  const agentList = readEts(path.join(ETS_ROOT, 'features/chat/AgentListPane.ets'));
  assert.ok(agentList.includes('会话列表：待处理 → 进行中 → 未读 → 已读，按最后消息排序'), 'Expected official 4-group session list arrangement');
  assert.ok(showsText(agentList, '待接管', 'Screen'), 'Expected handoff status badge in AgentListPane');
  assert.ok(showsText(agentList, '后台中', 'Background'), 'Expected background task status badge in AgentListPane');
  assert.ok(showsText(transcriptPane, '后台任务进行中…', 'Background task in progress…'), 'Expected background task status bubble in TranscriptPane');

  const appStore = readEts(path.join(ETS_ROOT, 'state/RokAppStore.ets'));
  assert.ok(appStore.includes('ensureBotResumedAfterHandoff('), 'RokAppStore handBackBox must trigger Bot turn continuation after hand-back');
  assert.ok(appStore.includes('derivePendingBackgroundTask(') && appStore.includes('probeAgentBackgroundTasks('), 'RokAppStore must track in-progress background tasks across transcript and Host RPCs');
  assert.ok(appStore.includes('READ_STATE_PREF'), 'Expected persisted read state preferences in RokAppStore');
  assert.ok(appStore.includes('readSigByAgent'), 'Expected clock-skew-proof read signature tracking in RokAppStore');

  const entryAbility = readEts(path.join(ETS_ROOT, 'entryability/EntryAbility.ets'));
  assert.ok(entryAbility.includes('setAppForeground(false)'), 'Expected immediate foreground=false push unlock on backgrounding');
});

test('RokCodeHighlighter detects languages, highlights Python/Bash/JSON/HTML, parses CSV, and extracts inline HTML', async () => {
  const hlPath = path.join(ETS_ROOT, 'components/common/RokCodeHighlighter.ets');
  const jsSource = stripTypeScriptTypes(fs.readFileSync(hlPath, 'utf8'));
  const mod = await import(`data:text/javascript;base64,${Buffer.from(jsSource, 'utf8').toString('base64')}`);

  assert.deepEqual(mod.detectCodeLanguage('push_demo.py'), { id: 'python', label: 'Python', isCode: true });
  assert.deepEqual(mod.detectCodeLanguage('Dockerfile'), { id: 'dockerfile', label: 'Dockerfile', isCode: true });
  assert.deepEqual(mod.detectCodeLanguage('hvigorfile.ts'), { id: 'typescript', label: 'TypeScript', isCode: true });
  assert.deepEqual(mod.detectCodeLanguage('bash'), { id: 'bash', label: 'Shell', isCode: true });
  assert.equal(mod.detectCodeLanguage('notes.txt').isCode, false);

  const pyLines = mod.tokenizeCodeLines([
    '#!/usr/bin/env python3',
    '"""Multi-line',
    'docstring"""',
    '@staticmethod',
    'def make_jwt(key_file: dict) -> str:',
    '    return "ok"'
  ].join('\n'), 'push_demo.py');
  assert.equal(pyLines.length, 6);
  assert.equal(pyLines[0].tokens[0].kind, 'comment');
  assert.equal(pyLines[1].tokens[0].kind, 'string');
  assert.equal(pyLines[2].tokens[0].kind, 'string');
  assert.equal(pyLines[3].tokens[0].kind, 'decorator');
  assert.ok(pyLines[4].tokens.some(t => t.text === 'def' && t.kind === 'keyword'));
  assert.ok(pyLines[4].tokens.some(t => t.text === 'make_jwt' && t.kind === 'function'));
  assert.ok(pyLines[4].tokens.some(t => t.text === 'dict' && t.kind === 'type'));
  assert.ok(pyLines[5].tokens.some(t => t.text === 'return' && t.kind === 'keyword'));

  const bashLines = mod.tokenizeCodeLines('python3 push_demo.py --key private.json --check', 'bash');
  assert.ok(bashLines[0].tokens.some(t => t.text === 'python3' && t.kind === 'keyword'));
  assert.ok(bashLines[0].tokens.some(t => t.text === '--key' && t.kind === 'flag'));
  assert.ok(bashLines[0].tokens.some(t => t.text === '--check' && t.kind === 'flag'));

  const jsonLines = mod.tokenizeCodeLines('{"alg": "PS256", "exp": 3600, "ok": true}', 'json');
  assert.ok(jsonLines[0].tokens.some(t => t.text === '"alg"' && t.kind === 'property'));
  assert.ok(jsonLines[0].tokens.some(t => t.text === '"PS256"' && t.kind === 'string'));
  assert.ok(jsonLines[0].tokens.some(t => t.text === '3600' && t.kind === 'number'));
  assert.ok(jsonLines[0].tokens.some(t => t.text === 'true' && t.kind === 'keyword'));

  const rows = mod.parseDelimitedTable('Name,Note\n"Alice, Jr.","Says ""hi"""\nBob,OK', false);
  assert.deepEqual(rows, [['Name', 'Note'], ['Alice, Jr.', 'Says "hi"'], ['Bob', 'OK']]);

  const extracted = mod.extractInlineHtmlBlock('Demo:\n```html\n<!doctype html><html><body>Hi</body></html>\n```');
  assert.equal(extracted, '<!doctype html><html><body>Hi</body></html>');
});

test('Reactive ArkUI V2 state guarantees: RokUiStateV2 live theme/language refresh, immutable settings/approvals, and non-stale keys', () => {
  const uiStateV2 = readEts(path.join(ETS_ROOT, 'state/RokUiStateV2.ets'));
  assert.ok(uiStateV2.includes('@ObservedV2'), 'RokUiStateV2 must be an @ObservedV2 class');
  assert.ok(uiStateV2.includes('AppStorageV2.connect'), 'RokUiStateV2 must connect through AppStorageV2');
  assert.ok(uiStateV2.includes('@Trace effectiveDark: boolean'), 'RokUiStateV2 must trace effectiveDark');

  const shell = readEts(path.join(ETS_ROOT, 'features/chat/WorkspaceShell.ets'));
  assert.ok(shell.includes('@ComponentV2'), 'WorkspaceShell must use @ComponentV2');
  // Theme tokens are native color resources with the same set in base and dark, so the system applies
  // the mode itself and no component threads a dark flag through its parameters.
  const colors = mode => JSON.parse(readEts(path.join(ETS_ROOT, '../resources', mode, 'element/color.json'))).color.map(item => item.name);
  assert.deepEqual(colors('base'), colors('dark'), 'base and dark color.json must define the same tokens');
  const theme = readEts(path.join(ETS_ROOT, 'theme/RokTheme.ets'));
  const used = [...theme.matchAll(/\$r\('app\.color\.(\w+)'\)/g)].map(match => match[1]);
  assert.ok(used.length > 40 && used.every(name => colors('base').includes(name)), 'Every RokColor token must exist in color.json');
  assert.equal(/'#[0-9A-Fa-f]{6,8}'/.test(theme.split('export const AVATAR_COLORS')[0]), false, 'RokTheme must not keep a second copy of the token values');
  // UI text lives in string.json (Chinese in base, English in en_US) and is read through RBL($r(...)).
  assert.deepEqual(Object.keys(zhStrings), Object.keys(enStrings), 'base and en_US string.json must define the same keys');
  for (const file of walkFiles(ETS_ROOT, ".ets")) {
    const source = fs.readFileSync(file, 'utf8'), name = path.relative(ETS_ROOT, file);
    assert.equal(/@Param isDark\b|RokTheme\.palette\(/.test(source), false, `${name} must not thread a dark flag`);
    assert.equal(/\bRBL\(\s*['"`]/.test(source), false, `${name} must not carry inline bilingual text`);
  }
  assert.equal(shell.includes('ForEach([this.langRenderKey()]'), false, 'WorkspaceShell must not destroy component trees via ForEach langRenderKey hack');

  const connSettings = readEts(path.join(ETS_ROOT, 'features/pairing/ConnectionSettingsSheet.ets'));
  assert.ok(connSettings.includes('@ComponentV2'), 'ConnectionSettingsSheet must use @ComponentV2');
  assert.equal(connSettings.includes('conn_settings_'), false, 'ConnectionSettingsSheet must react in-place via RokUiStateV2.appLanguage without ForEach remount');

  const sugSettings = readEts(path.join(ETS_ROOT, 'features/suggestions/SuggestionSettingsSheet.ets'));
  assert.ok(sugSettings.includes('updateSettingsImmutable'), 'SuggestionSettingsSheet must replace settings immutably on Toggle');
  assert.ok(sugSettings.includes('this.ui.suggestionSettingsRev'), 'SuggestionSettingsSheet must bump RokUiStateV2 suggestionSettingsRev');
  assert.equal(/this\.settings\.[a-zA-Z]+\s*=(?!=)/.test(sugSettings), false, 'SuggestionSettingsSheet must not mutate nested settings fields');

  const pushSettings = readEts(path.join(ETS_ROOT, 'features/push/PushSettingsSheet.ets'));
  assert.ok(pushSettings.includes('updateCfg('), 'PushSettingsSheet must replace cfg immutably on provider/URL change');
  assert.equal(/this\.cfg\.[a-zA-Z]+\s*=(?!=)/.test(pushSettings), false, 'PushSettingsSheet must not mutate nested cfg fields');

  const modelConfig = readEts(path.join(ETS_ROOT, 'features/models/ModelConfigSheet.ets'));
  assert.ok(modelConfig.includes('commitConfig('), 'ModelConfigSheet must replace config immutably');
  assert.equal(/this\.config\.[a-zA-Z.]+\s*=(?!=)/.test(modelConfig), false, 'ModelConfigSheet must not mutate nested config fields');

  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  assert.ok(msgView.includes('applyOptimisticApproval'), 'MessageItemView must optimistically update approval buttons in place');
  assert.ok(msgView.includes('setFormDraftValue'), 'MessageItemView must replace formDraftValues immutably');
  assert.equal(/this\.liveEntry\.(secretProvided|credentialResolved|formResolution|boxResolution)\s*=(?!=)/.test(msgView), false, 'MessageItemView must clone liveEntry instead of mutating nested fields');

  const connectors = readEts(path.join(ETS_ROOT, 'features/connectors/ConnectorsSheet.ets'));
  assert.ok(connectors.includes('applyOptimisticToolPermission'), 'ConnectorsSheet must optimistically refresh tool permissions');
  assert.ok(connectors.includes('tl.toolName + \'_\' + tl.permission'), 'ConnectorsSheet tool ForEach key must include permission');
});

test('HarmonyOS 7 (SDK 26) pure ArkUI V2 migration & native component upgrades', () => {
  const allEtsFiles = walkFiles(ETS_ROOT, '.ets').filter(f => !f.endsWith('WidgetCard.ets'));
  const v1DecoratorRe = /^\s*@(Component|CustomDialog|State|Prop|Link|StorageProp|StorageLink|LocalStorageProp|LocalStorageLink|Watch|Provide|Consume|Observed|ObjectLink)\b/m;
  for (const filePath of allEtsFiles) {
    const src = fs.readFileSync(filePath, 'utf8');
    const rel = path.relative(ETS_ROOT, filePath);
    assert.equal(v1DecoratorRe.test(src), false, `Main app file ${rel} must not contain V1 decorators`);
    assert.equal(src.includes('$$this.'), false, `Main app file ${rel} must not use V1 $$this two-way syntax`);
  }

  const transcriptPane = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(transcriptPane.includes('Repeat<TranscriptEntry>'), 'TranscriptPane must virtualize messages with Repeat');
  assert.ok(transcriptPane.includes('RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION'), 'TranscriptPane must enable HarmonyOS 7 Repeat auto cache optimization');
  assert.ok(transcriptPane.includes('@Computed'), 'TranscriptPane must memoize displayed entries with @Computed');

  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  assert.ok(msgView.includes('@ReusableV2'), 'MessageItemView must use @ReusableV2 for Repeat reuse pool');
  assert.ok(msgView.includes('aboutToReuse(') && msgView.includes('aboutToRecycle('), 'MessageItemView must implement V2 reuse lifecycle');
  assert.ok(transcriptPane.includes('reusable: true'), 'TranscriptPane Repeat must enable reusable: true for MessageItemView @ReusableV2 pool');

  const seg = readEts(path.join(ETS_ROOT, 'components/common/RokSegmentControl.ets'));
  assert.ok(seg.includes('CapsuleSegmentButtonV2') && seg.includes('SegmentButtonV2Items'), 'RokSegmentControl must use native CapsuleSegmentButtonV2');

  const codeView = readEts(path.join(ETS_ROOT, 'components/common/RokCodeView.ets'));
  assert.ok(codeView.includes('MutableStyledString') && codeView.includes('RokStyledCodeText'), 'RokCodeView must render syntax highlighting with single-node MutableStyledString');
  assert.equal(codeView.includes('buildWrappedLineSpans('), false, 'RokCodeView must not pass tokens via by-value @Builder');

  const mdView = readEts(path.join(ETS_ROOT, 'components/markdown/RokMarkdownView.ets'));
  assert.ok(mdView.includes('RokStyledCodeText') && mdView.includes('@Computed'), 'RokMarkdownView must use RokStyledCodeText and @Computed parsedBlocks');
  assert.equal(mdView.includes('buildRichSpanText('), false, 'RokMarkdownView must instantiate RokStyledMarkdownText directly so @Param colorHex/spans update on Repeat reuse');

  const icon = readEts(path.join(ETS_ROOT, 'components/common/RokIcon.ets'));
  assert.ok(icon.includes("SymbolGlyph(") && icon.includes("$r('sys.symbol."), 'RokIcon must render standard icons via GPU SymbolGlyph');

  const avatar = readEts(path.join(ETS_ROOT, 'components/common/RokAvatar.ets'));
  assert.ok(avatar.includes('onVisibleAreaChange('), 'RokAvatar must unregister offscreen ticker via onVisibleAreaChange');

  const agentList = readEts(path.join(ETS_ROOT, 'features/chat/AgentListPane.ets'));
  assert.ok(agentList.includes('Refresh(') && agentList.includes('ListItemGroup(') && agentList.includes('StickyStyle.Header'), 'AgentListPane must use native Refresh and sticky ListItemGroup');

  const choiceSheet = readEts(path.join(ETS_ROOT, 'components/common/RokChoiceSheet.ets'));
  const searchSheet = readEts(path.join(ETS_ROOT, 'features/chat/SearchSheet.ets'));
  assert.ok(choiceSheet.includes('Search({') && choiceSheet.includes('Repeat<RokChoiceOption>'), 'RokChoiceSheet must use native Search and Repeat');
  assert.ok(searchSheet.includes('Search({') && searchSheet.includes('Repeat<SearchMatchItem>'), 'SearchSheet must use native Search and Repeat');
});

test('Approval card durability, caution localization, top safe-area scrim, and ArkWeb blank-race fixes', () => {
  const store = readEts(path.join(ETS_ROOT, 'state/RokAppStore.ets'));
  assert.ok(store.includes('LOCAL_ANSWERS_PREF'), 'RokAppStore must persist localAnswers to preferences');
  assert.ok(store.includes('recordLocalApprovalResolution'), 'RokAppStore must settle approval state durably');
  assert.ok(store.includes('recordLocalCardResolution'), 'RokAppStore must settle interactive cards durably');
  assert.ok(store.includes("'approval_status_updated'"), 'RokAppStore must handle approval status SSE updates');

  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  assert.ok(msgView.includes('localizeCautionNote'), 'MessageItemView must localize cautionNote enum codes');
  assert.ok(msgView.includes("'security_settings'"), 'MessageItemView must translate security_settings caution enum');
  assert.ok(msgView.includes('这会更改登录或安全设置'), 'MessageItemView must provide official Chinese copy for security_settings');
  assert.ok(msgView.includes('已允许一次'), 'MessageItemView must display official approved badge');
  assert.ok(msgView.includes('已设为始终允许'), 'MessageItemView must display official always-allowed badge');
  assert.ok(msgView.includes('已过期'), 'MessageItemView must display official expired badge');

  const transcriptPane = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(transcriptPane.includes('recordLocalApprovalResolution'), 'TranscriptPane must record approval resolution immediately after RPC');
  assert.ok(transcriptPane.includes('#FAFCFCFC') && transcriptPane.includes('#00FCFCFC'), 'TranscriptPane must render color-matched top safe-area fade scrim');

  const inlineWeb = readEts(path.join(ETS_ROOT, 'components/common/RokInlineWebCard.ets'));
  assert.ok(inlineWeb.includes('Web({ src: SANDBOX_INLINE_DOC_URL'), 'RokInlineWebCard must load SANDBOX_INLINE_DOC_URL directly via onInterceptRequest to avoid about:blank race');
  assert.equal(inlineWeb.includes('#00000000'), false, 'RokInlineWebCard must not interpolate #00000000 transparent black to white (muddy gray band)');
  assert.ok(inlineWeb.includes('interactiveMode'), 'RokInlineWebCard must support toggling inline interactive mode');

  const docSheet = readEts(path.join(ETS_ROOT, 'components/common/RokAttachmentPreviewSheet.ets'));
  assert.ok(docSheet.includes('Web({ src: SANDBOX_PREVIEW_DOC_URL'), 'RokAttachmentPreviewSheet must load SANDBOX_PREVIEW_DOC_URL directly via onInterceptRequest');
  assert.ok(docSheet.includes('.scrollable(false)'), 'RokAttachmentPreviewSheet Tabs must disable horizontal swipe so HTML gestures work');

  const canvasStage = readEts(path.join(ETS_ROOT, 'features/canvas/CanvasStagePage.ets'));
  assert.ok(canvasStage.includes("Web({ src: '',"), 'CanvasStagePage must initialize Web with empty src');
});

test('P0-P2 native HarmonyOS 7 replacements: zero sync readSync copy loops, TaskPool, StyledString Markdown, LTPO DisplaySync, SVG Logo, Spring Chart, RCP/NetworkBoost/AssetStore/PDFKit/Haptics', () => {
  // 1. Zero manual 64KB fileIo.readSync copy loops anywhere in UI/extensions
  for (const rel of [
    'features/library/BotLibrarySheet.ets',
    'features/migrate/MigrateWizardSheet.ets',
    'extensions/share/ShareTargetPage.ets',
    'features/chat/ComposerBar.ets',
    'features/chat/MessageItemView.ets',
    'features/profile/ProfileSheet.ets',
    'features/chat/BotProfilePage.ets'
  ]) {
    const src = readEts(path.join(ETS_ROOT, rel));
    assert.equal(src.includes('fileIo.readSync('), false, `${rel} must use async fileIo.copyFile or ImageKit instead of blocking fileIo.readSync`);
  }

  // 2. SpeechService uses non-deprecated writeData callback instead of deprecated renderer.write()
  const speech = readEts(path.join(CORE_ROOT, 'media/SpeechService.ets'));
  assert.ok(speech.includes("renderer.on('writeData'"), 'SpeechService must stream PCM via AudioRenderer writeData callback');
  assert.equal(speech.includes('renderer.write('), false, 'SpeechService must not call deprecated renderer.write()');

  // 3. TaskPool @Concurrent worker & RDB batchInsert row store
  const taskPool = readEts(path.join(CORE_ROOT, 'concurrent/RokTaskPool.ets'));
  assert.ok(taskPool.includes('@Concurrent') && taskPool.includes('taskpool.Task'), 'RokTaskPool must dispatch @Concurrent tasks via taskpool');
  const localStore = readEts(path.join(CORE_ROOT, 'store/RokLocalStore.ets'));
  assert.ok(localStore.includes('transcript_entries_v2') && localStore.includes('db.batchInsert'), 'RokLocalStore must use row-granular RDB batchInsert');

  // 4. Single-node MutableStyledString Markdown + Grid table + LTPO DisplaySync + SVG Logo + Declarative Spring Bar Chart
  const mdView = readEts(path.join(ETS_ROOT, 'components/markdown/RokMarkdownView.ets'));
  assert.ok(mdView.includes('MutableStyledString') && mdView.includes('BackgroundColorStyle') && mdView.includes('GestureStyle'), 'RokMarkdownView must render rich inline spans via single-node MutableStyledString');
  assert.ok(mdView.includes('Grid()') && mdView.includes('GridItem()'), 'RokMarkdownView must render tables with native Grid');

  const avatar = readEts(path.join(ETS_ROOT, 'components/common/RokAvatar.ets'));
  assert.ok(avatar.includes('updateFrameRateTier') && avatar.includes('expected: 12'), 'RokAvatar must dynamically downshift DisplaySync ExpectedFrameRateRange on idle');

  const logo = readEts(path.join(ETS_ROOT, 'components/common/RokLogoMark.ets'));
  assert.ok(logo.includes("$r('app.media.rok_logo')"), 'RokLogoMark must render GPU-cached vector SVG resource');
  assert.equal(logo.includes('CanvasRenderingContext2D'), false, 'RokLogoMark must not allocate imperative Canvas context');
  assert.ok(fs.existsSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/main/resources/base/media/rok_logo.svg')), 'rok_logo.svg resource must exist');

  const usage = readEts(path.join(ETS_ROOT, 'features/usage/UsageDashboardSheet.ets'));
  assert.equal(usage.includes('CanvasRenderingContext2D'), false, 'UsageDashboardSheet must replace imperative Canvas with declarative spring bars');
  assert.ok(usage.includes('NumericTextTransition') && usage.includes('.bindPopup('), 'UsageDashboardSheet must use NumericTextTransition and bindPopup');

  // 5. P2: Vibrator haptics, RCP HTTP/2 pool, NetworkBoost handover, AssetStoreKit, and in-app PDFKit PdfView
  const effects = readEts(path.join(ETS_ROOT, 'theme/RokHarmonyEffects.ets'));
  assert.ok(effects.includes('@kit.SensorServiceKit') && effects.includes('vibrator.startVibration'), 'RokHarmonyEffects must provide native SensorServiceKit haptics');
  assert.ok(effects.includes('expandRevealTransition'), 'RokHarmonyEffects must provide Rosen expandRevealTransition');

  const hostHttp = readEts(path.join(CORE_ROOT, 'network/HostHttp.ets'));
  assert.ok(hostHttp.includes('@kit.RemoteCommunicationKit') && hostHttp.includes('rcp.createSession'), 'HostHttp must pool HTTP/2 sessions with RemoteCommunicationKit');

  const rokCore = readEts(path.join(CORE_ROOT, 'RokCore.ets'));
  const netBoostMon = readEts(path.join(CORE_ROOT, 'network/NetworkBoostMonitor.ets'));
  assert.ok(
    rokCore.includes('NetworkBoostMonitor') &&
    netBoostMon.includes('@kit.NetworkBoostKit') &&
    netBoostMon.includes("netHandover.on('handoverChange'") &&
    netBoostMon.includes("netQuality.on('netSceneChange'") &&
    netBoostMon.includes("netQuality.on('netQosChange'"),
    'RokCore / NetworkBoostMonitor must subscribe to NetworkBoostKit handoverChange, netSceneChange, and netQosChange'
  );

  const secStore = readEts(path.join(CORE_ROOT, 'store/SecureStorage.ets'));
  assert.ok(secStore.includes('@kit.AssetStoreKit') && secStore.includes('asset.query'), 'SecureStorage must integrate hardware AssetStoreKit');

  const docSheet = readEts(path.join(ETS_ROOT, 'components/common/RokAttachmentPreviewSheet.ets'));
  assert.ok(docSheet.includes('@kit.PDFKit') && docSheet.includes('PdfView({'), 'RokAttachmentPreviewSheet must embed native PDFKit PdfView');
});

test('Round-2 P0-P2 native HarmonyOS 7 upgrades: zero main-app ForEach, incremental Markdown streaming, NavigationMode.Auto, PasteButton/SaveButton, viewport anchor & prefetcher, ProgressButtonV2/HdsSnackBar, CoreSpeechKit, CallServiceKit, and FTS5 highlight', async () => {
  // 1. Zero V1 ForEach anywhere in main app .ets files (only FormExtension WidgetCard.ets allowed)
  const mainAppEts = walkFiles(ETS_ROOT, '.ets').filter(f => !f.endsWith('WidgetCard.ets'));
  for (const file of mainAppEts) {
    const src = fs.readFileSync(file, 'utf8');
    const rel = path.relative(ETS_ROOT, file);
    assert.equal(src.includes('ForEach('), false, `${rel} must use ArkUI V2 Repeat instead of ForEach`);
  }

  // 2. Character-by-character streaming equivalence of parseMarkdownIncremental vs parseMarkdownBlocks
  const parserPath = path.join(ETS_ROOT, 'components/markdown/RokMarkdownParser.ets');
  const jsSource = stripTypeScriptTypes(fs.readFileSync(parserPath, 'utf8'));
  const mdMod = await import(`data:text/javascript;base64,${Buffer.from(jsSource, 'utf8').toString('base64')}`);
  const sampleStreamDoc = [
    '# 流式增量解析验证',
    '',
    '第一段包含 **加粗** 与 `inline code`。',
    '',
    '1. 列表第一项',
    '',
    '2. 跨单空行续接列表第二项',
    '  - [x] 子任务完成',
    '',
    '```ts',
    'const x: number = 42;',
    '',
    'console.log(x);',
    '```',
    '',
    '| 指标 | 结果 |',
    '| :--- | :---: |',
    '| 增量缓存 | **100%** |'
  ].join('\n');
  let cache = null;
  for (let len = 1; len <= sampleStreamDoc.length; len += 3) {
    const prefix = sampleStreamDoc.slice(0, len);
    cache = mdMod.parseMarkdownIncremental(prefix, cache);
    assert.deepEqual(cache.blocks, mdMod.parseMarkdownBlocks(prefix), `Incremental Markdown mismatch at length ${len}`);
  }
  cache = mdMod.parseMarkdownIncremental(sampleStreamDoc, cache);
  assert.deepEqual(cache.blocks, mdMod.parseMarkdownBlocks(sampleStreamDoc));
  assert.ok(cache.stableBlocks.length >= 4, 'Expected sealed historical blocks to be cached during streaming');

  // 3. @ObservedV2 RokAppStore + @ComponentV2({ freezeWhenInactive: true }) + reactive RokLocaleManager
  const appStore = readEts(path.join(ETS_ROOT, 'state/RokAppStore.ets'));
  assert.ok(appStore.includes('@ObservedV2') && appStore.includes('@Trace agents:'), 'RokAppStore must be @ObservedV2 with @Trace fields');
  const localize = readEts(path.join(ETS_ROOT, 'theme/RokLocalize.ets'));
  assert.ok(localize.includes('RokUiStateV2.connect()'), 'RokLocaleManager must subscribe directly to RokUiStateV2 @Trace language');

  // 4. P1: NavigationMode.Auto + SideBarContainer, PasteButton, SaveButton, maintainVisibleContentPosition, SelectionContainer, ProgressButtonV2, HdsSnackBar
  const shell = readEts(path.join(ETS_ROOT, 'features/chat/WorkspaceShell.ets'));
  const chatRoute = readEts(path.join(ETS_ROOT, 'features/chat/ChatRoutePage.ets'));
  assert.ok(shell.includes('NavigationMode.Auto') && chatRoute.includes('SideBarContainer('), 'WorkspaceShell + ChatRoutePage must use native NavigationMode.Auto and SideBarContainer');

  const pairing = readEts(path.join(ETS_ROOT, 'features/pairing/PairingScreen.ets'));
  assert.ok(pairing.includes('PasteButton(') && pairing.includes('PasteButtonOnClickResult.SUCCESS'), 'PairingScreen must use native HarmonyOS PasteButton security component');

  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  const attHelper = readEts(path.join(ETS_ROOT, 'features/chat/AttachmentActionHelper.ets'));
  const transcript = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(transcript.includes('SaveButton(') && attHelper.includes('createAsset(photoAccessHelper.PhotoType.IMAGE'), 'Chat image preview must save images directly to gallery via SaveButton');
  assert.ok(transcript.includes('matrix4.identity()') && msgView.includes('SelectionContainer()'), 'Chat must support focal matrix4 zoom and SDK 26 SelectionContainer');
  assert.ok(transcript.includes('.maintainVisibleContentPosition(true)') && transcript.includes('prefetchUpcomingAttachments'), 'TranscriptPane must anchor scroll position and prefetch upcoming attachments');

  const updaterUi = readEts(path.join(ETS_ROOT, 'features/updater/UpdateSheet.ets'));
  assert.ok(updaterUi.includes('ProgressButtonV2('), 'UpdateSheet must use native ProgressButtonV2');

  const effects = readEts(path.join(ETS_ROOT, 'theme/RokHarmonyEffects.ets'));
  assert.ok(effects.includes('HdsSnackBar') && effects.includes('showSnackBar'), 'RokHarmonyEffects must integrate UIDesignKit HdsSnackBar');

  // 5. P2: CoreSpeechKit ASR/TTS, CallServiceKit VoIP, RCP SSE, request.agent, FTS5, and SVG LiveView icon
  const composer = readEts(path.join(ETS_ROOT, 'features/chat/ComposerBar.ets'));
  assert.ok(composer.includes('@kit.CoreSpeechKit') && composer.includes('speechRecognizer.createEngine'), 'ComposerBar must stream live dictation via CoreSpeechKit NPU');

  const voiceOverlay = readEts(path.join(ETS_ROOT, 'features/voice/VoiceCallOverlay.ets'));
  assert.ok(voiceOverlay.includes('@Param audioLevel: number') && voiceOverlay.includes('curves.springMotion'), 'VoiceCallOverlay must animate aura rings from live audioLevel');
  assert.ok(voiceOverlay.includes('TransitionEffect.scale') && voiceOverlay.includes('TextTimer(') && voiceOverlay.includes('ThemeColorMode.DARK'), 'VoiceCallOverlay must use native Rosen TransitionEffect spring, TextTimer, and ThemeColorMode.DARK blur');
  assert.ok(voiceOverlay.includes('speaker_wave_3_fill') && voiceOverlay.includes('onToggleSpeaker'), 'VoiceCallOverlay must provide native speakerphone toggle button');
  const rokAvatarVoice = readEts(path.join(ETS_ROOT, 'components/common/RokAvatar.ets'));
  assert.ok(rokAvatarVoice.includes('stepSmoothAvatarPose') && rokAvatarVoice.includes('hideStatusBadge'), 'RokAvatar must smoothly interpolate pose across moods and hide status dot on call stage');

  const liveView = readEts(path.join(ETS_ROOT, 'features/voice/LiveViewController.ets'));
  assert.ok(liveView.includes('image.createImageSource('), 'LiveViewController must rasterize SVG capsule icon via ImageKit');
  assert.equal(liveView.includes('inTiltedCapsule'), false, 'LiveViewController must not run 128x128 JS trig pixel loops');

  const searchSheet = readEts(path.join(ETS_ROOT, 'features/chat/SearchSheet.ets'));
  assert.ok(searchSheet.includes('MutableStyledString') && searchSheet.includes('scheduleInstantSearch'), 'SearchSheet must highlight FTS matches via MutableStyledString with instant debounce');
});

test('Per-Bot Routines (AutomationsSheet, AutomationScheduleHelper, BotProfilePage Bot details parity, and inline automation-event row)', async () => {
  // 1. Verify AutomationScheduleHelper cron parsing, humanization, and next-run estimation
  const helperPath = path.join(ETS_ROOT, 'features/automations/AutomationScheduleHelper.ets');
  const helperJs = stripTypeScriptTypes(fs.readFileSync(helperPath, 'utf8')).replace(/^import\s+.*$/gm, '');
  const sched = await import(`data:text/javascript;base64,${Buffer.from(helperJs, 'utf8').toString('base64')}`);

  assert.equal(sched.isValidFiveFieldCron('0 9 * * *'), true);
  assert.equal(sched.isValidFiveFieldCron('*/15 * * * 1-5'), true);
  assert.equal(sched.isValidFiveFieldCron('60 9 * * *'), false);
  assert.equal(sched.isValidFiveFieldCron('0 24 * * *'), false);
  assert.equal(sched.isValidFiveFieldCron('bad cron'), false);

  assert.equal(sched.formatScheduleHumanText('cron', '0 9 * * *', true), '每天 09:00');
  assert.equal(sched.formatScheduleHumanText('cron', '30 9 * * 1-5', true), '工作日 09:30');
  assert.equal(sched.formatScheduleHumanText('cron', '0 18 * * 1,3,5', true), '每周一、三、五 18:00');
  assert.equal(sched.formatScheduleHumanText('cron', '*/30 * * * *', true), '每 30 分钟');
  assert.equal(sched.formatScheduleHumanText('webhook', '', true), 'Webhook 外部事件触发');

  const preset = sched.parseScheduleToEditorPreset('cron', '15 8 * * 1-5');
  assert.equal(preset.mode, 'weekly');
  assert.equal(preset.hour, 8);
  assert.equal(preset.minute, 15);
  assert.deepEqual(preset.weekdays, [1, 2, 3, 4, 5]);
  assert.equal(sched.buildCronFromPreset('weekly', 8, 15, [1, 2, 3, 4, 5], '1h', ''), '15 8 * * 1-5');

  const anchorMs = new Date(2026, 5, 1, 8, 0, 0).getTime();
  const nextMs = sched.estimateNextCronRunMs('30 9 * * *', anchorMs);
  assert.equal(nextMs, new Date(2026, 5, 1, 9, 30, 0).getTime());

  assert.equal(sched.countActiveAutomations([
    { isEnabled: true },
    { isEnabled: false },
    { isEnabled: true }
  ]), 2);

  // 2. Verify AutomationsSheet uses native HarmonyOS 7 components & animations
  const autoSheet = readEts(path.join(ETS_ROOT, 'features/automations/AutomationsSheet.ets'));
  assert.ok(autoSheet.includes('@ComponentV2({ freezeWhenInactive: true })'), 'AutomationsSheet must be @ComponentV2 with freezeWhenInactive');
  assert.ok(autoSheet.includes('TimePicker({'), 'AutomationsSheet must use native HarmonyOS TimePicker');
  assert.ok(autoSheet.includes('RokSegmentControl({'), 'AutomationsSheet must use CapsuleSegmentButtonV2 via RokSegmentControl');
  assert.ok(autoSheet.includes('Refresh({ refreshing:'), 'AutomationsSheet must support native pull-to-refresh');
  assert.ok(autoSheet.includes('Repeat<AgentAutomationItem>') && autoSheet.includes('.virtualScroll({'), 'AutomationsSheet must use Repeat + virtualScroll');
  assert.ok(autoSheet.includes('.swipeAction({'), 'AutomationsSheet must provide native swipeAction');
  assert.ok(autoSheet.includes('PulseSymbolEffect'), 'AutomationsSheet must use native PulseSymbolEffect when running');
  assert.ok(autoSheet.includes('NumericTextTransition'), 'AutomationsSheet must animate counts via NumericTextTransition');
  assert.ok(autoSheet.includes('.bindSheet(this.editorOpen'), 'AutomationsSheet must host routine composer in native bindSheet');

  // 3. Verify BotProfilePage matches original project Bot details sections (About, Model & status, Quick actions -> Routines)
  const botProfile = readEts(path.join(ETS_ROOT, 'features/chat/BotProfilePage.ets'));
  for (const label of ['Bot 详情', '简介', '还没有简介，点编辑补充这个 Bot 的用途。', '模型与状态', '连接与配对', '用量', '快捷操作', '定时任务', '已开启']) {
    assert.ok(botProfile.includes(label), `BotProfilePage missing expected Bot details copy: ${label}`);
  }
  assert.ok(botProfile.includes("this.onNavigatePage('automations')"), 'BotProfilePage must navigate to automations page');

  // 4. Verify system route_map.json, ChatRoutePage, and MessageItemView wire automations route and inline automation-event row
  const routeMap = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/main/resources/base/profile/route_map.json'), 'utf8'));
  assert.ok(routeMap.routerMap.some(r => r.name === 'automations' && r.buildFunction === 'AutomationsRouteBuilder'), 'route_map.json must register automations destination');
  const chatRoute = readEts(path.join(ETS_ROOT, 'features/chat/ChatRoutePage.ets'));
  assert.ok(chatRoute.includes("this.ws.secondaryKind === 'automations'") && chatRoute.includes('AutomationsSheet({'), 'ChatRoutePage must support automations in 3-pane split stage');

  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  assert.ok(msgView.includes("this.cur.cardKind === 'automation-event'") && msgView.includes('MessageAutomationEventRow'), 'MessageItemView must render inline automation-event rows');
});

test('Round-3 native de-bloat: zero deprecated getContext(this), pure SymbolGlyph RokIcon, native setColorMode, WidthBreakpoint, SubTabBarStyle, Radio/Checkbox, and secure AppLock', () => {
  for (const file of walkFiles(ETS_ROOT, '.ets')) {
    const src = fs.readFileSync(file, 'utf8');
    const rel = path.relative(ETS_ROOT, file);
    assert.equal(src.includes('getContext(this)'), false, `${rel} must use UIContext.getHostContext() instead of deprecated getContext(this)`);
  }

  const entryAbility = readEts(path.join(ETS_ROOT, 'entryability/EntryAbility.ets'));
  assert.ok(entryAbility.includes('.setColorMode('), 'EntryAbility must sync system component theme via ApplicationContext.setColorMode');

  const shell = readEts(path.join(ETS_ROOT, 'features/chat/WorkspaceShell.ets'));
  assert.ok(shell.includes('getWindowWidthBreakpoint()') && shell.includes('WidthBreakpoint.WIDTH_LG'), 'WorkspaceShell must use native UIContext.getWindowWidthBreakpoint()');
  assert.ok(shell.includes('SheetType.CENTER'), 'WorkspaceShell bindSheet must use adaptive SheetType.CENTER');

  const icon = readEts(path.join(ETS_ROOT, 'components/common/RokIcon.ets'));
  assert.equal(icon.includes('Path('), false, 'RokIcon must use 100% GPU SymbolGlyph without runtime regex Path scaling');

  const choiceSheet = readEts(path.join(ETS_ROOT, 'components/common/RokChoiceSheet.ets'));
  assert.ok(choiceSheet.includes('Checkbox(') && choiceSheet.includes('Radio('), 'RokChoiceSheet must use native Checkbox and Radio');

  const docSheet = readEts(path.join(ETS_ROOT, 'components/common/RokAttachmentPreviewSheet.ets'));
  assert.ok(docSheet.includes('SubTabBarStyle.of('), 'RokAttachmentPreviewSheet must use native SubTabBarStyle');

  const appLock = readEts(path.join(ETS_ROOT, 'features/privacy/AppLockOverlay.ets'));
  assert.ok(appLock.includes('userAuth.getAvailableStatus('), 'AppLockOverlay must check getAvailableStatus instead of unlocking unconditionally on catch');

  const intentExec = readEts(path.join(ETS_ROOT, 'extensions/intents/RokInsightIntentExecutor.ets'));
  assert.ok(intentExec.includes('this.context') && intentExec.includes('RokUiStateV2.connect()'), 'RokInsightIntentExecutor must use native this.context and sync RokUiStateV2');

  assert.ok(fs.existsSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/main/resources/en_US/element/string.json')), 'English en_US string.json resource must exist');

  // Handoff auto-resume, background task visibility & active-chat wakeup reconciliation parity
  const storeBgSrc = readEts(path.join(ETS_ROOT, 'state/RokAppStore.ets'));
  assert.ok(storeBgSrc.includes('ensureBotResumedAfterHandoff'), 'RokAppStore must resume Bot automatically after remote screen handoff');
  assert.ok(storeBgSrc.includes('activateAgentSession'), 'RokAppStore must activate Host session via openAgent when viewing a chat');
  assert.ok(storeBgSrc.includes('probeBackgroundTasksForAgent'), 'RokAppStore must probe background tasks via Host tail/subagent RPCs');
  assert.ok(storeBgSrc.includes('hostHasNewerUnseen'), 'RokAppStore must reconcile active chat when background wake writes newer server preview');

  const paneBgSrc = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(paneBgSrc.includes('isBackgroundTaskRunning') && paneBgSrc.includes('effectiveRemoteSuggestions'), 'TranscriptPane must render background-running banner and suppress premature follow-up suggestion pills while background work runs');
});

test('Host v2026.12.01 -> v2026.12.03 parity: version 0.1.0 (Beta 1), account-first login + invite onboarding + password change, member 403 gating, multi-Box/No-Box + 401 ticket renewal, group routines, async turn error banner, today usage & multi-image SaveButton', () => {
  const appJson = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'AppScope/app.json5'), 'utf8'));
  assert.equal(appJson.app.versionName, '0.1.0');
  assert.equal(appJson.app.versionCode, 10001);

  const updateSheet = readEts(path.join(ETS_ROOT, 'features/updater/UpdateSheet.ets'));
  assert.ok(updateSheet.includes("versionName: '0.1.0'") && updateSheet.includes('versionCode: 10001'));

  const pairing = readEts(path.join(ETS_ROOT, 'features/pairing/PairingScreen.ets'));
  assert.ok(pairing.includes('InputType.USER_NAME') && pairing.includes('InputType.Password'), 'PairingScreen must default to native username + password login');
  assert.ok(pairing.includes('usePairingCode') && showsText(pairing, '改用设备码配对', 'Use a pairing code instead'), 'PairingScreen must fold pairing code behind collapsible link');
  assert.ok(pairing.includes('inviteUrl') && pairing.includes('openLink('), 'PairingScreen must detect /invite/<token> links and launch browser onboarding');

  const profileSheet = readEts(path.join(ETS_ROOT, 'features/profile/ProfileSheet.ets'));
  assert.ok(profileSheet.includes('changeAccountPassword'), 'ProfileSheet must support self-service password change');

  const connSettings = readEts(path.join(ETS_ROOT, 'features/pairing/ConnectionSettingsSheet.ets'));
  assert.ok(connSettings.includes('this.store.canConfigureModels()') && connSettings.includes('this.store.isMemberRole()'), 'ConnectionSettingsSheet must gate model configuration and display role badge');

  const modelSheet = readEts(path.join(ETS_ROOT, 'features/models/ModelConfigSheet.ets'));
  assert.ok(modelSheet.includes('forbiddenForMember') && showsText(modelSheet, '当前账号为普通成员，模型与上级路由由管理员统一管理', 'Signed in as a member — model routing is managed by your Host administrator'), 'ModelConfigSheet must distinguish member 403 from admin step-up password');

  const computers = readEts(path.join(ETS_ROOT, 'features/computers/ComputersSheet.ets'));
  assert.ok(computers.includes('isNoBoxMode') && computers.includes('renewTicketAndReloadViewer') && computers.includes('onHttpErrorReceive'), 'ComputersSheet must support No-Box mode and 401 VNC ticket auto-renewal');
  assert.ok(computers.includes('httpCode === 503'), 'ComputersSheet must surface 503 box unavailability diagnostics');

  const botProfile = readEts(path.join(ETS_ROOT, 'features/chat/BotProfilePage.ets'));
  assert.equal(/if\s*\(!this\.agent\.isGroup\)\s*\{\s*this\.buildHubRow\(\s*'clock'/s.test(botProfile), false, 'Group chats must also expose the Routines entry (#159)');

  const transcript = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(transcript.includes('activeAsyncTurnError') && showsText(transcript, '上一轮后台回复未能完成', 'Background turn failed to complete'), 'TranscriptPane must render dismissible async turn failure banner');

  const usage = readEts(path.join(ETS_ROOT, 'features/usage/UsageDashboardSheet.ets'));
  assert.ok(usage.includes("@Local period: string = 'today'") && usage.includes("id: 'today'") && usage.includes('formatSeriesLabel'), 'UsageDashboardSheet must default to today with hourly series formatting');

  const connectors = readEts(path.join(ETS_ROOT, 'features/connectors/ConnectorsSheet.ets'));
  assert.ok(connectors.includes('oauthAdded') && showsText(connectors, '已添加待授权', 'Added (Needs Auth)'), 'ConnectorsSheet must distinguish OAuth Added vs Connected');

  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  assert.ok(msgView.includes('saveMultipleAttachmentImagesToGallery') && msgView.includes('SaveButton({'), 'MessageItemView must support multi-image batch save via native HarmonyOS SaveButton');
});

test('Official HarmonyOS NEXT architecture governance: Three-Layer @rokbot/core HAR, system route_map.json, DIP components, code-linter, ArkGuard, and Stage multi-process security', () => {
  // 1. Official code-linter.json5 & aligned 0.1.0 package versions + ArkGuard release obfuscation
  const linterPath = path.join(HARMONY_NEXT_ROOT, 'code-linter.json5');
  assert.ok(fs.existsSync(linterPath), 'harmony-next/code-linter.json5 must exist');
  const linterJson = JSON.parse(fs.readFileSync(linterPath, 'utf8'));
  assert.ok(linterJson.ruleSet.includes('plugin:@performance/recommended'), 'code-linter.json5 must enable @performance rules');
  assert.ok(linterJson.ruleSet.includes('plugin:@typescript-eslint/recommended'), 'code-linter.json5 must enable @typescript-eslint rules');

  for (const pkgRel of [
    'entry/oh-package.json5',
    'commons/core/oh-package.json5',
    'entry/src/main/cpp/types/librokbot_native/oh-package.json5'
  ]) {
    const pkgJson = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, pkgRel), 'utf8'));
    assert.equal(pkgJson.version, '0.1.0', `${pkgRel} version must align with AppScope 0.1.0`);
    assert.equal(pkgJson.license, 'SEE LICENSE IN LICENSE', `${pkgRel} must reference LICENSE`);
  }
  for (const requiredFile of [
    '.gitignore',
    'LICENSE',
    'LICENSES/ProkBot-Noncommercial-1.0.txt',
    'NOTICE',
    '.github/workflows/ci.yml',
    '.github/workflows/build-hap.yml'
  ]) {
    assert.ok(fs.existsSync(path.join(HARMONY_NEXT_ROOT, requiredFile)), `Standalone repo file ${requiredFile} must exist`);
  }

  const entryBuildProfile = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'entry/build-profile.json5'), 'utf8'));
  const relOpt = entryBuildProfile.buildOptionSet.find(b => b.name === 'release');
  assert.equal(relOpt?.arkOptions?.obfuscation?.ruleOptions?.enable, true, 'Release build must enable ArkGuard obfuscation');
  assert.ok(fs.existsSync(path.join(HARMONY_NEXT_ROOT, 'entry/obfuscation-rules.txt')), 'entry/obfuscation-rules.txt must exist');

  // 2. Three-Layer HAR boundary: commons/core must never import entry/ or UI decorators
  const coreFiles = walkFiles(CORE_ROOT, '.ets');
  assert.ok(coreFiles.length >= 15, 'Expected @rokbot/core HAR source files under commons/core');
  for (const file of coreFiles) {
    const src = fs.readFileSync(file, 'utf8');
    const rel = path.relative(HARMONY_NEXT_ROOT, file);
    assert.equal(/from\s+['"][^'"]*entry\//.test(src), false, `${rel} must not reverse-import from entry`);
    assert.equal(/@ComponentV2|@ObservedV2|\$r\(/.test(src), false, `${rel} in commons/core must remain UI-free`);
  }
  assert.equal(fs.existsSync(path.join(ETS_ROOT, 'core')), false, 'Legacy monolithic entry/src/main/ets/core must be removed');

  // 3. Pure DIP boundary on components/: zero RokAppStore imports anywhere in entry/src/main/ets/components/
  for (const file of walkFiles(path.join(ETS_ROOT, 'components'), '.ets')) {
    const src = fs.readFileSync(file, 'utf8');
    const rel = path.relative(HARMONY_NEXT_ROOT, file);
    assert.equal(src.includes('RokAppStore'), false, `${rel} must use DIP host bridge instead of importing RokAppStore`);
  }

  // 4. Official System Route Map (`route_map.json`) & decoupled WorkspaceShell
  const modJson = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/main/module.json5'), 'utf8'));
  assert.equal(modJson.module.routerMap, '$profile:route_map', 'module.json5 must declare $profile:route_map');
  const routeMap = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/main/resources/base/profile/route_map.json'), 'utf8'));
  assert.ok(routeMap.routerMap.length >= 22, 'Expected all 22 workspace destinations in route_map.json');
  for (const route of routeMap.routerMap) {
    const targetFile = path.join(HARMONY_NEXT_ROOT, 'entry', route.pageSourceFile);
    assert.ok(fs.existsSync(targetFile), `Missing route_map pageSourceFile: ${route.pageSourceFile}`);
    const routeSrc = fs.readFileSync(targetFile, 'utf8');
    assert.ok(routeSrc.includes(`export function ${route.buildFunction}`), `${route.pageSourceFile} must export @Builder ${route.buildFunction}`);
  }
  const shellSrc = fs.readFileSync(path.join(ETS_ROOT, 'features/chat/WorkspaceShell.ets'), 'utf8');
  assert.equal(shellSrc.includes('.navDestination('), false, 'WorkspaceShell must delegate route resolution to system routerMap');

  // 5. Stage multi-process & AppLock lifecycle guarantees
  const mainPages = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/main/resources/base/profile/main_pages.json'), 'utf8'));
  assert.ok(mainPages.src.includes('extensions/share/ShareTargetPage'), 'main_pages.json must register ShareTargetPage for Clean Build');

  const sharePage = fs.readFileSync(path.join(ETS_ROOT, 'extensions/share/ShareTargetPage.ets'), 'utf8');
  assert.ok(sharePage.includes('initExtension(') && sharePage.includes('AppLockOverlay('), 'ShareTargetPage must use initExtension and enforce AppLock');

  const intentExec = fs.readFileSync(path.join(ETS_ROOT, 'extensions/intents/RokInsightIntentExecutor.ets'), 'utf8');
  assert.ok(intentExec.includes('initExtension(') && intentExec.includes('biometricLockEnabled') && intentExec.includes('isMainWindowContentLoaded()'),
    'RokInsightIntentExecutor must isolate background mode, respect biometricLockEnabled, and guard warm WindowStage');

  const storeSrc = fs.readFileSync(path.join(ETS_ROOT, 'state/RokAppStore.ets'), 'utf8');
  assert.ok(storeSrc.includes('backgroundEnteredAtMs') && storeSrc.includes('this.appUnlocked = false'),
    'RokAppStore must re-lock biometric AppLock across background transitions');

  const entryAbSrc = fs.readFileSync(path.join(ETS_ROOT, 'entryability/EntryAbility.ets'), 'utf8');
  const bgIdx = entryAbSrc.indexOf('onBackground(): void');
  const fgFalseIdx = entryAbSrc.indexOf('appInForeground = false', bgIdx);
  const enterBgIdx = entryAbSrc.indexOf('onAppEnteringBackground()', bgIdx);
  assert.ok(bgIdx >= 0 && fgFalseIdx > bgIdx && enterBgIdx > fgFalseIdx,
    'EntryAbility.onBackground must set appInForeground=false BEFORE onAppEnteringBackground so AppLockOverlay never triggers biometrics while exiting');
  const appLockSrc = fs.readFileSync(path.join(ETS_ROOT, 'features/privacy/AppLockOverlay.ets'), 'utf8');
  assert.ok(appLockSrc.includes("@Monitor('ui.appInForeground')") && appLockSrc.includes('cancelActiveAuth()'),
    'AppLockOverlay must gate userAuth on appInForeground, cancel on background, and auto-prompt on foreground resume');

  // 6. Standard HarmonyOS Hypium unit test suite presence
  assert.ok(fs.existsSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/test/List.test.ets')), 'Expected entry/src/test/List.test.ets Hypium entrypoint');
});

test('Official HarmonyOS SDK 26 Kits & ArkTS V2 OHPM packages de-wheeling parity (Official UIContext ImageCache + ImageKit + PreviewKit, ArkWeb onInterceptRequest, Prism, Formula LaTeX, HdsColorPicker, AppLinking, showAssetsCreationDialog, AVRecorder, NaturalLanguageKit, RCP)', async () => {
  const rootPkg = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'oh-package.json5'), 'utf8'));
  assert.ok(rootPkg.devDependencies['@ohos/hypium'], 'Root oh-package.json5 must declare @ohos/hypium');
  assert.ok(rootPkg.devDependencies['@ohos/hamock'], 'Root oh-package.json5 must declare @ohos/hamock');

  const entryPkg = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'entry/oh-package.json5'), 'utf8'));
  for (const dep of [
    '@cangjie-tpc/prism_hybrid',
    '@cangjie-tpc/formula_hybrid'
  ]) {
    assert.ok(entryPkg.dependencies[dep], `entry/oh-package.json5 must depend on ${dep}`);
  }
  assert.equal(Boolean(entryPkg.dependencies['@ohos/imageknife']), false, 'Use official ArkUI Image + UIContext image cache instead of @ohos/imageknife');
  assert.equal(Boolean(entryPkg.dependencies['@ohos/subsampling-scale-image-view']), false, 'Use official ArkUI Image + @kit.PreviewKit instead of @ohos/subsampling-scale-image-view');

  // 1. Official HarmonyOS SDK 26 ImageKit + UIContext cache + pure @ComponentV2 RokCachedImage with zero RokAppStore DIP violation
  const cachedImg = readEts(path.join(ETS_ROOT, 'components/common/RokCachedImage.ets'));
  assert.ok(cachedImg.includes('@ComponentV2') && cachedImg.includes('ImageRotateOrientation.AUTO') && cachedImg.includes('@kit.ImageKit'));
  assert.equal(cachedImg.includes('RokAppStore'), false, 'RokCachedImage in components/ must stay decoupled from RokAppStore');

  const entryAbility = readEts(path.join(ETS_ROOT, 'entryability/EntryAbility.ets'));
  assert.ok(entryAbility.includes('setImageCacheCount') && entryAbility.includes('setImageRawDataCacheSize'),
    'EntryAbility must configure official UIContext decoded and raw image caches');

  const avatar = readEts(path.join(ETS_ROOT, 'components/common/RokAvatar.ets'));
  const msgView = readEts(path.join(ETS_ROOT, 'features/chat/MessageItemView.ets'));
  assert.ok(avatar.includes('RokCachedImage({'), 'RokAvatar custom photo must render through V2 RokCachedImage');
  assert.ok(msgView.includes('computeBubbleImageLayout') && msgView.includes('ImageRotateOrientation.AUTO'),
    'MessageItemView image attachments must compute true proportional layout via official Image + ImageKit');

  // 2. Prism syntax highlighting & Formula LaTeX rendering + incremental math streaming
  const codeView = readEts(path.join(ETS_ROOT, 'components/common/RokCodeView.ets'));
  assert.ok(codeView.includes('@cangjie-tpc/prism_hybrid') && codeView.includes('codeStringToColorString'));

  const mdView = readEts(path.join(ETS_ROOT, 'components/markdown/RokMarkdownView.ets'));
  assert.ok(mdView.includes('@cangjie-tpc/formula_hybrid') && mdView.includes('latexStringToImageWithError'));
  assert.equal(mdView.includes('TextDataDetectorType.DATE_TIME'), false, 'Plain prose must not underline Chinese time words');
  assert.equal(mdView.includes('TextDataDetectorType.ADDRESS'), false, 'Plain prose must not underline place names');

  const inlineWeb = readEts(path.join(ETS_ROOT, 'components/common/RokInlineWebCard.ets'));
  assert.ok(inlineWeb.includes('RenderMode.SYNC_RENDER'), 'RokInlineWebCard must use RenderMode.SYNC_RENDER inside List');
  assert.ok(inlineWeb.includes('onInterceptRequest') && inlineWeb.includes('WebResourceResponse'),
    'RokInlineWebCard must serve inline HTML via official ArkWeb onInterceptRequest + WebResourceResponse without occlusion deadlock');
  assert.equal(inlineWeb.includes('!this.pageReady'), false, 'RokInlineWebCard must not cover SYNC_RENDER Web with an opaque pageReady overlay');

  const parserPath = path.join(ETS_ROOT, 'components/markdown/RokMarkdownParser.ets');
  const mdMod = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(fs.readFileSync(parserPath, 'utf8')), 'utf8').toString('base64')}`);
  const mathDoc = '# 公式验证\n\n$$\n\\int_0^1 x^2 dx = \\frac{1}{3}\n$$\n\n正文段落。';
  let cache = null;
  for (let i = 1; i <= mathDoc.length; i++) {
    const slice = mathDoc.slice(0, i);
    cache = mdMod.parseMarkdownIncremental(slice, cache);
    assert.deepEqual(cache.blocks, mdMod.parseMarkdownBlocks(slice), `Incremental math markdown mismatch at char ${i}`);
  }
  assert.equal(cache.blocks[1].kind, 'math');

  // 3. Official high-res full-screen Image + PreviewKit fallback, HdsColorPicker V2, showAssetsCreationDialog, AVRecorder, AppLinking, and crease-aware split
  const transcript = readEts(path.join(ETS_ROOT, 'features/chat/TranscriptPane.ets'));
  assert.ok(
    transcript.includes('ImageInterpolation.High') &&
    transcript.includes('DynamicRangeMode.HIGH') &&
    transcript.includes('.autoResize(false)') &&
    transcript.includes('openAttachmentInHarmonySystemPreview'),
    'TranscriptPane full-screen preview must use official high-res HDR ArkUI Image with @kit.PreviewKit fallback'
  );

  const botProfile = readEts(path.join(ETS_ROOT, 'features/chat/BotProfilePage.ets'));
  assert.ok(botProfile.includes('HdsColorPicker({') && botProfile.includes('HdsColorPickerTabType.SPECTRUM'));

  const attHelper = readEts(path.join(ETS_ROOT, 'features/chat/AttachmentActionHelper.ets'));
  assert.ok(attHelper.includes('showAssetsCreationDialog('), 'AttachmentActionHelper must fall back to ACL-free showAssetsCreationDialog');
  assert.equal(attHelper.includes("case 'docx':"), false, 'AttachmentActionHelper must delegate MIME lookup to @rokbot/core instead of duplicating switch');

  const composer = readEts(path.join(ETS_ROOT, 'features/chat/ComposerBar.ets'));
  assert.equal(composer.includes('function writeWavHeader'), false, 'ComposerBar must use @rokbot/core encodePcm16MonoWav instead of local writeWavHeader');
  assert.ok(composer.includes('media.createAVRecorder()'), 'ComposerBar must support official MediaKit AVRecorder fallback');

  const modJson = JSON.parse(fs.readFileSync(path.join(HARMONY_NEXT_ROOT, 'entry/src/main/module.json5'), 'utf8'));
  const entrySkills = modJson.module.abilities[0].skills;
  assert.ok(entrySkills.some(s => s.domainVerify === true), 'EntryAbility skills must include official HarmonyOS App Linking domainVerify');

  const chatRoute = readEts(path.join(ETS_ROOT, 'features/chat/ChatRoutePage.ets'));
  assert.ok(chatRoute.includes('getCurrentFoldCreaseRegion'), 'ChatRoutePage must align secondary pane with foldable crease region');

  // 4. Extended official SDK 26 capabilities: VisionKit AI Analyzer & DocumentScanner, ServiceCollaborationKit,
  //    ShareKit harmonyShare (knockShare / gesturesShare), multi-image PreviewKit gallery, inline Video, PasteButtons,
  //    SpeechKit TextReader, NetworkBoostKit netQuality, and ArkTSUtils.ASON
  assert.ok(transcript.includes('.enableAnalyzer('), 'TranscriptPane full-screen Image must enable official VisionKit AI analyzer');
  assert.ok(attHelper.includes('openAttachmentGalleryInHarmonySystemPreview') && attHelper.includes('filePreview.openPreview(ctx, previewList, mappedActiveIndex)'),
    'AttachmentActionHelper must support official multi-file PreviewKit gallery swipe');
  const harmonyShareCtrl = readEts(path.join(ETS_ROOT, 'features/chat/RokHarmonyShareController.ets'));
  assert.ok(harmonyShareCtrl.includes("harmonyShare.on('knockShare'") && harmonyShareCtrl.includes("harmonyShare.on('gesturesShare'"),
    'RokHarmonyShareController must register official ShareKit knockShare and gesturesShare');
  assert.ok(composer.includes('DocumentScanner(') && composer.includes('createCollaborationServiceMenuItems(') && composer.includes('CollaborationServiceStateDialog('),
    'ComposerBar must integrate official VisionKit DocumentScanner and ServiceCollaborationKit cross-device continuity');
  assert.ok(msgView.includes('Video({ src:') && msgView.includes('isMessageVideoAttachment('),
    'MessageItemView must support inline ArkUI Video playback for video attachments');
  const modelSheet = readEts(path.join(ETS_ROOT, 'features/models/ModelConfigSheet.ets'));
  const vaultSheet = readEts(path.join(ETS_ROOT, 'features/vault/VaultSheet.ets'));
  assert.ok(modelSheet.includes('PasteButton({') && vaultSheet.includes('PasteButton({'),
    'ModelConfigSheet and VaultSheet must provide official permission-free PasteButton capsules');

  // 5. Zero-blank inline HTML preview on chat entry: CSS #RRGGBB conversion, Frame-1 ArkWeb prewarm,
  //    ComponentSnapshot PNG disk/RAM cache, zero-occlusion underlay + opacity(0.01 -> 1.0), and proactive transcript prefetch
  const rokTheme = readEts(path.join(ETS_ROOT, 'theme/RokTheme.ets'));
  assert.ok(rokTheme.includes('static cssHex('), 'RokTheme must expose cssHex() so #AARRGGBB is converted to CSS #RRGGBB/rgba()');
  assert.ok(entryAbility.includes('postFrameCallback(new WebEnginePrewarmFrameCallback())') &&
    entryAbility.includes('enableWholeWebPageDrawing()') &&
    entryAbility.includes('initRokInlineWebCache(this.context)'),
    'EntryAbility must prewarm ArkWeb on Frame 1 and initialize inline web disk cache');
  assert.equal(inlineWeb.includes('RokAppStore'), false, 'RokInlineWebCard in components/ must stay decoupled from RokAppStore');
  assert.ok(inlineWeb.includes('getComponentSnapshot().get(this.webNodeId)') &&
    inlineWeb.includes('RokTheme.cssHex(') &&
    inlineWeb.includes('.opacity(this.webContentReady ? 1.0 : 0.01)') &&
    inlineWeb.includes('.backgroundColor(Color.Transparent)'),
    'RokInlineWebCard must cache ComponentSnapshot previews and keep Web at non-occluded 0.01 opacity until painted');
  assert.ok(inlineWeb.includes('triggerOpenFull()') && !/\.clip\(true\)\s*\n\s*\.onClick\(/.test(inlineWeb),
    'RokInlineWebCard must use debounced leaf click zones without a duplicate root Column.onClick');
  assert.ok(msgView.includes('useExternalDocSheet') && transcript.includes('TranscriptDocPreviewController') &&
    transcript.includes('DismissReason.SLIDE_DOWN') && transcript.includes('DismissReason.TOUCH_OUTSIDE'),
    'TranscriptPane must host root-level document preview sheet decoupled from Repeat items and guard opening-spring TOUCH_OUTSIDE + SLIDE_DOWN');
  const appStore = readEts(path.join(ETS_ROOT, 'state/RokAppStore.ets'));
  assert.ok(appStore.includes('warmInlineWebCardsForEntries(') && transcript.includes('warmInlineWebCardsForEntries('),
    'RokAppStore and TranscriptPane must proactively warm inline HTML/Canvas cards before or during chat entry');

  // 6. ArkTS V2 reactivity guard: dynamic text/badges/toggles must use reactive @ComponentV2 sub-structs instead of by-value @Builder primitives
  assert.ok(botProfile.includes('struct BotProfileFactRow') && botProfile.includes('struct BotProfileHubRow') &&
    !botProfile.includes('private buildStatusFactRow(') && !botProfile.includes('private buildHubRow('),
    'BotProfilePage must render reactive status facts and hub badges via @ComponentV2 @Param instead of by-value @Builder');
  const computersSheet = readEts(path.join(ETS_ROOT, 'features/computers/ComputersSheet.ets'));
  assert.ok(computersSheet.includes('struct StageIconButton') && !computersSheet.includes('private buildStageIconButton('),
    'ComputersSheet must render reactive highlighted stage buttons via @ComponentV2 @Param');
  const connSettings = readEts(path.join(ETS_ROOT, 'features/pairing/ConnectionSettingsSheet.ets'));
  assert.ok(connSettings.includes('struct SettingsSectionGroup') && !connSettings.includes('private buildSectionGroup('),
    'ConnectionSettingsSheet must render settings groups via @ComponentV2 @Param so live language toggles update immediately');
});

test('Long-term maintenance modularization: MessageItemView, TranscriptPane, and RokAppStore split into pure ArkTS V2 sub-cards and unidirectional domain engines', () => {
  const countLines = rel => fs.readFileSync(path.join(ETS_ROOT, rel), 'utf8').split('\n').length;

  assert.ok(countLines('features/chat/MessageItemView.ets') <= 1560,
    'MessageItemView.ets coordinator must stay <= 1560 lines after sub-card extraction');
  assert.ok(countLines('features/chat/TranscriptPane.ets') <= 1700,
    'TranscriptPane.ets coordinator must stay <= 1700 lines after overlay/helper extraction');
  assert.ok(countLines('state/RokAppStore.ets') <= 1980,
    'RokAppStore.ets coordinator must stay <= 1980 lines after domain engine extraction');

  const uiSubCards = [
    'features/chat/cards/MessageToolAndTrailCards.ets',
    'features/chat/cards/MessageInteractiveCards.ets',
    'features/chat/cards/MessageAttachmentsGrid.ets',
    'features/chat/TranscriptHeaderOverlay.ets',
    'features/chat/TranscriptImagePreviewOverlay.ets'
  ];
  for (const rel of uiSubCards) {
    const src = fs.readFileSync(path.join(ETS_ROOT, rel), 'utf8');
    assert.ok(src.split('\n').length <= 750, `${rel} must stay focused (<= 750 lines)`);
    assert.ok(src.includes('@ComponentV2'), `${rel} must declare pure ArkTS V2 @ComponentV2 sub-cards`);
    assert.equal(/from\s+['"]\.\.?\/MessageItemView['"]|from\s+['"]\.\/TranscriptPane['"]/.test(src), false,
      `${rel} must not reverse-import its parent coordinator`);
  }

  const pureHelpersAndEngines = [
    'features/chat/cards/BubbleImageLayoutHelper.ets',
    'features/chat/TranscriptDisplayHelper.ets',
    'state/RokTranscriptMergeHelper.ets',
    'state/RokBackgroundAndBoxTracker.ets',
    'state/RokWidgetAndNotificationHelper.ets',
    'state/RokRealtimeDeltaProcessor.ets'
  ];
  for (const rel of pureHelpersAndEngines) {
    const src = fs.readFileSync(path.join(ETS_ROOT, rel), 'utf8');
    assert.ok(src.split('\n').length <= 650, `${rel} must stay focused (<= 650 lines)`);
    assert.equal(/from\s+['"][^'"]*RokAppStore['"]|from\s+['"][^'"]*MessageItemView['"]|from\s+['"][^'"]*TranscriptPane['"]/.test(src), false,
      `${rel} must remain unidirectionally decoupled from parent coordinators`);
  }

  // Every $r('app.string.*') reference across entry/src/main/ets must exist in base + en_US string.json
  for (const file of walkFiles(ETS_ROOT, '.ets')) {
    const src = fs.readFileSync(file, 'utf8');
    const rel = path.relative(ETS_ROOT, file);
    for (const m of src.matchAll(/\$r\(['"]app\.string\.(\w+)['"]\)/g)) {
      assert.ok(Object.hasOwn(zhStrings, m[1]) && Object.hasOwn(enStrings, m[1]),
        `${rel} references missing string resource app.string.${m[1]}`);
    }
  }
});
