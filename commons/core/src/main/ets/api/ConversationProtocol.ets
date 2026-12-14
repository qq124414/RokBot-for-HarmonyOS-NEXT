import { CoreLogger } from '../store/CoreLogger';
import { attachmentBasename, attachmentMime } from '../store/FileTypes';
import { BackgroundTaskInfo, BoxHandoffLive, BoxHandoffView, RealtimeStreamDelta, RokAgentSummary, SseFrame, TranscriptAttachment, TranscriptAutomationRef, TranscriptCanvasRef, TranscriptEntry, TranscriptToolCall, TranscriptWindowPage, UserFormFieldSpec } from '../types/RokTypes';
import { Fields, fields, flag, isFields, isList, list, num, str, strings, timestamp } from './Wire';
import { parseTaskSnapshot } from './TaskProgress';
import { parseTranscriptReactions } from './BoxSpeedAuditProtocol';
import { readVoiceCallDescription, readVoiceCallRecord, readVoiceCallTurnCount } from './VoiceProtocol';

export { attachmentBasename, attachmentMime };

export function applyTaskProgressFrame(frame: SseFrame, data: Fields, payload: Fields, delta: RealtimeStreamDelta): boolean {
  if (frame.channel !== 'task-progress' && frame.event !== 'task-progress' &&
    data['channel'] !== 'task-progress' && payload['channel'] !== 'task-progress') return false;
  const envelope = data['payload'] === undefined ? data : payload;
  const body = envelope['channel'] === 'task-progress' && envelope['payload'] !== undefined ? fields(envelope['payload']) : envelope;
  delta.kind = 'task_progress_updated';
  delta.agentId = str(body['agentId']) || str(envelope['agentId']) || str(data['agentId']) || delta.agentId;
  if (body['snapshot'] !== undefined || body['tasks'] !== undefined || body['workers'] !== undefined ||
    body['activity'] !== undefined || body['activeProgress'] !== undefined || body['isRunning'] !== undefined || body['name'] !== undefined) {
    const snapshot = parseTaskSnapshot(body, delta.agentId);
    if (snapshot) { delta.taskSnapshot = snapshot; delta.agentId = snapshot.agentId; }
  }
  return true;
}

export function groupName(names: Array<string>, account: string, chinese: boolean): string {
  const clean = names.map((name: string): string => name.trim()).filter((name: string): boolean => !!name);
  if (!clean.length) return '';
  let text: string = '';
  if (account.trim()) {
    if (clean.length === 1) clean.push(account.trim()); else clean.unshift(account.trim());
    text = clean.join(chinese ? '、' : ', ');
  } else if (clean.length === 1) { text = clean[0]; } else {
    const last = clean.pop() ?? '';
    text = clean.join(chinese ? '、' : ', ') + (chinese ? '和' : clean.length === 1 ? ' and ' : ', and ') + last;
  }
  return text.replace(/\s+/g, ' ').slice(0, 72).replace(/[\uD800-\uDBFF]$/, '').trim();
}

export function habitMatches(draft: string, candidates: Array<string>, max: number): Array<string> {
  const keyOf = (text: string): string => text.replace(/[\s\u200b]+/g, ' ').trim().toLowerCase();
  const query = keyOf(draft);
  if (!query || max <= 0) return [];
  const ranks: Array<Array<string>> = [[], [], []]; const seen = new Set<string>();
  for (const text of candidates) {
    const key = keyOf(text);
    if (key.length <= query.length || seen.has(key)) continue;
    seen.add(key);
    if (key.startsWith(query)) ranks[0].push(text.trim());
    else if (key.includes(query)) ranks[1].push(text.trim());
    else if (Array.from(query).length >= 2) {
      let at: number = 0;
      for (const char of Array.from(query.replace(/ /g, ''))) {
        at = key.indexOf(char, at); if (at < 0) break; at++;
      }
      if (at >= 0) ranks[2].push(text.trim());
    }
  }
  return ranks[0].concat(ranks[1], ranks[2]).slice(0, max);
}

export function agentSummary(raw: Object): RokAgentSummary {
  const item = fields(raw);
  const rawPreview = str(item['lastMessagePreview']) || str(fields(item['lastEntry'])['text']);
  const bgRunning = flag(item['hasRunningBackgroundWork']) || num(item['runningSubagentCount'] ?? item['backgroundTaskCount'], 0) > 0;
  const pending = fields(item['pendingAction']); const awaiting = fields(item['awaitingUserResponse']);
  // The Host raises awaitingUserResponse for approvals as well; only its `box` tab is a screen handoff.
  const tab = str(awaiting['tabId']);
  const pendingKind = tab === 'box' || (!tab && !!awaiting['reason']) ? 'handoff' : str(pending['kind'], tab ? 'approval' : '');
  const agent: RokAgentSummary = { id: str(item['id']), name: str(item['name'], str(item['id'])), title: str(item['title']),
    description: str(item['description']), role: str(item['role']), avatarShape: str(item['avatarShape']), avatarColor: str(item['avatarColor']),
    avatarUrl: str(item['avatarUrl']), avatarDataUrl: str(item['avatarDataUrl']), isGroup: flag(item['isGroup']),
    memberIds: strings(item['memberIds'] ?? item['memberAgentIds']), pinned: flag(item['isPinned'] ?? item['pinned']),
    muted: !(item['notifyOnUpdatesEnabled'] !== undefined ? flag(item['notifyOnUpdatesEnabled'], true) : flag(item['notificationsEnabled'], true)), unreadCount: item['hasUnread'] === false ? 0 : Math.max(0, num(item['unreadThreadCount'] ?? item['unreadCount'], flag(item['hasUnread']) ? 1 : 0)),
    running: flag(item['isRunning']) || flag(item['isRunningTurn']) || flag(item['isComposingMessage']) || flag(item['isRetrying']),
    awaitingApproval: ['approval', 'handoff', 'secret', 'credential', 'form'].includes(pendingKind),
    pendingActionKind: pendingKind, handoffReason: pendingKind === 'handoff' ? str(awaiting['reason']) : '',
    hasCustomAvatar: num(item['avatarVersion'], 0) > 0 || str(item['avatarDataUrl']).length > 0,
    lastMessagePreview: rawPreview.trimStart().startsWith('<system_reminder>') ? '' : rawPreview, createdAtMs: timestamp(item['createdAtMs'] ?? item['createdAt']),
    updatedAtMs: timestamp(item['updatedAtMs'] ?? item['updatedAt'] ?? item['lastActivityAt']) };
  if (bgRunning) agent.backgroundRunning = true;
  const activeGroupMemberId = str(item['activeGroupMemberId']);
  if (activeGroupMemberId.length > 0) agent.activeGroupMemberId = activeGroupMemberId;
  return agent;
}

const BACKGROUND_WAIT_PATTERNS: Array<RegExp> = [
  /(?:正在|已经在|还在|仍在)(?:后台|远程(?:桌面|屏幕)?|浏览器(?:里)?|自动|继续|帮(?:你|您))?(?:提交|发布|发帖|点(?:击|按)?|操作|执行|拉取|抓取|下载|安装|编译|构建|部署|跑|走|处理|测试|尝试|创建|填写|编辑|绑定|授权|登录|搜索|查找|读取|生成|上传|同步|整理|分析|验证|检查|核实)/,
  /(?:发|提交|写|弄|做|跑|下|拉|拉取|抓取|执行|处理|编译|构建|测试|验证|绑定|安装|部署|整理|检查|走)完(?:了|成|之后|以后|后)?[^。！？\n]{0,44}(?:发(?:给)?(?:你|您)|贴(?:给)?(?:你|您)|告诉(?:你|您)|通知(?:你|您)|同步给?(?:你|您)|汇报|反馈)/,
  /(?:我|刚|已经)?(?:让它|叫它|催它|通知它)[^。！？\n]{0,56}(?:汇报|收尾|继续|提交|完成|加快|抓紧|处理|直接)/,
  /(?:跑了|执行了|运行了)(?:快\s*)?(?:\d+|[一二两三四五六七八九十百千万半]+)\s*(?:分钟|秒|小时|步|次)[\s\S]{0,80}(?:还没|尚未|仍在|还在)/,
  /(?:^\s*|\b(?:am|is|are|I['’]m|we['’]re|it['’]s)\s+)(?:(?:still|currently|now)\s+)?(?:submitting|posting|clicking|running|uploading|compiling|deploying|testing)\b/i,
  /\b(?:told|asked|instructed)\s+it\s+to\b[^.!?\n]{0,80}\b(?:wrap up|report|finish|submit|continue)\b/i,
  /我(?:这就|现在就|先)(?:去)?(?:走一遍|试一下|检查一下)[^。！？\n]{1,48}[，,](?:看|确认|检查)/,
  /我(?:先去|这就去|正在)(?:拉取|抓取|下载)[^。！？\n]{1,80}/,
  /我(?:先|现在)?(?:查|看|检查)一下(?:当前的?)?[^。！？\n]{0,24}(?:进度|进展)/,
  /(?:继续下|继续拉取|继续执行)[^。！？\n]{0,48}(?:下完|完成|跑完)[^。！？\n]{0,36}(?:告诉|通知|反馈给)(?:你|您)/,
  /\bI(?:['’]m| am)\s+(?:now\s+)?(?:clicking|checking|fetching|downloading|testing|binding)\b[^\n]{1,160}\b(?:if|to (?:see|check|verify)|then I['’]ll|I['’]ll (?:report|let you know|update you))\b/i,
  /\bI(?:['’]ll| will)\s+(?:first\s+)?(?:check (?:on )?(?:the |its )?(?:download |fetch )?progress|(?:fetch|download|retrieve)\b[^.!?\n]{1,80}\bto (?:read|understand|check))\b/i,
  /\b(?:dispatched|launched|started|spawned|delegated|running)\b[^.!?\n]{0,140}\b(?:the\s+)?(?:(computerUse|browserUse|generalPurpose|watchVideo|videoReview)\s+)?(?:subagent|background\s+(?:task|job|command|shell|process|worker|agent))\b/i,
  /\b(?:(computerUse|browserUse|generalPurpose|watchVideo|videoReview)\s+)?(?:subagent|background\s+(?:task|job|command|shell|process))\b[^.!?\n]{0,120}\b(?:is\s+(?:still\s+|currently\s+)?(?:running|working|fetching|processing|executing|in\s+progress)|has\s+been\s+(?:dispatched|launched|started))\b/i,
  /\bwaiting\s+for\s+(?:its\s+completion|(?:the\s+)?(?:subagent|background\s+(?:task|job|command|shell)|task|fetch|download)\s+to\s+(?:complete|finish)|it\s+to\s+(?:complete|finish))\b/i,
  /(?:已(?:派发|派出|启动|开启|发起|交给|调度)|正在(?:后台|调用|使用)?(?:运行|执行|拉取|处理|抓取))[^。！？\n]{0,60}?(?:(computerUse|browserUse|generalPurpose|watchVideo|videoReview)\s*)?(?:子代理|子智能体|子任务|后台(?:任务|命令|脚本|进程|子代理|工作))/i,
  /(?:(computerUse|browserUse|generalPurpose|watchVideo|videoReview)\s*)?(?:子代理|子智能体|子任务|后台(?:任务|命令|脚本|进程))[^。！？\n]{0,60}?(?:正在|还在|仍在)(?:后台)?(?:运行|执行|拉取|处理|工作|抓取|进行)/i,
  /(?:等待|正在等|等)(?:它|该?(?:子代理|子智能体|子任务|后台任务)|拉取|抓取|执行)(?:完成|结束|返回结果)/,
  /(?:完成后|跑完后|拉取完(?:成)?后|执行完(?:成)?后|出结果后|有结果后)[^。！？\n]{0,28}(?:告诉|通知|发给|同步给?|汇报|反馈|发)(?:你|您)/,
  /\b(?:i'?ll|i\s+will)\s+(?:report\s+back|let\s+you\s+know|update\s+you|send\s+(?:you\s+)?(?:the\s+)?(?:results?|summary|details))\s+(?:once|when|as\s+soon\s+as)\s+(?:it|the\s+\w+)\s+(?:finishes|completes|is\s+done|returns)\b/i
];

function matchBackgroundWaitText(text: string): boolean {
  if (/[？?]\s*$|你可以(?:任选|选择)|请(?:选择|把.*发给我)|\b(?:please (?:choose|provide|send me)|you (?:can|may) (?:choose|pick))\b/i.test(text)) return false;
  if (/(?:后台任务已(?:完成|结束|停止|取消)|子代理已(?:完成|结束|停止|取消)|subagent\s+(?:has\s+)?(?:completed|finished|failed|stopped|aborted))/i.test(text) &&
    !/waiting\s+for|等待.*完成|正在运行|still\s+running/i.test(text)) return false;
  return BACKGROUND_WAIT_PATTERNS.some((pattern: RegExp): boolean => pattern.test(text));
}

function backgroundSubagentType(text: string): string {
  const match = /\b(computerUse|browserUse|generalPurpose|watchVideo|videoReview)\b/i.exec(text);
  if (!match) return '';
  return ['computerUse', 'browserUse', 'generalPurpose', 'watchVideo', 'videoReview'].find((name: string): boolean =>
    name.toLowerCase() === match[1].toLowerCase()) ?? '';
}

function requiresUserAttention(entry: TranscriptEntry): boolean {
  return entry.toolCalls.some((call: TranscriptToolCall): boolean => call.status === 'awaiting_approval') ||
    ((!!entry.boxRequestId || entry.cardKind === 'box-handoff') && !entry.boxResolution) ||
    (entry.cardKind === 'user-form' && !entry.formResolution) || (entry.cardKind === 'secret-request' && !entry.secretProvided) ||
    (entry.cardKind === 'credential-request' && !entry.credentialResolved) || (entry.cardKind === 'widget' &&
    entry.widgetOptions !== undefined && entry.widgetOptions.length > 0 && !entry.widgetRespondedValue && !entry.widgetDismissed);
}

export function derivePendingBackgroundTask(entries: Array<TranscriptEntry>, nowMs: number = Date.now()): BackgroundTaskInfo | null {
  let dispatch: TranscriptToolCall | undefined = undefined;
  for (let index = entries.length - 1; index >= 0; index--) {
    const entry = entries[index];
    if (entry.cardKind === 'voice-call' || entry.role === 'user') continue;
    if (entry.isInternalActivity || entry.role === 'tool') {
      if (!dispatch) {
        for (let pos = entry.toolCalls.length - 1; pos >= 0; pos--) {
          const call = entry.toolCalls[pos];
          if (/^(Task|dispatch_subagent|BackgroundShellSpawn)$/i.test(call.name)) { dispatch = call; break; }
        }
      }
      continue;
    }
    if (entry.role !== 'assistant' && !entry.cardKind) continue;
    if (nowMs > 0 && entry.timestampMs > 0 && nowMs - entry.timestampMs > 45 * 60 * 1000) return null;
    if (entry.status === 'failed' || entry.status === 'error' || requiresUserAttention(entry)) return null;
    const text = entry.text;
    if (entry.automations.length || entry.cardKind === 'automation-event' || entry.cardKind === 'automation-suggestion' ||
      /(?:定时任务|每日|每天|每周|每小时|提醒我|闹钟|\bcron\b|\broutine\b|\bevery\s+(?:day|morning|evening|night|hour|week|monday|tuesday|wednesday|thursday|friday|saturday|sunday))/i.test(text)) return null;
    if (entry.cardKind === 'cursor-agent') {
      const cloud: BackgroundTaskInfo = { id: 'card:' + entry.id, kind: 'cloud', subagentType: 'cursor-agent',
        title: entry.cardTitle || text.trim().slice(0, 80), startedAtMs: entry.timestampMs };
      return cloud;
    }
    if (matchBackgroundWaitText(text)) {
      let subagentType = backgroundSubagentType(text);
      let title = text;
      if (dispatch) {
        let input = fields();
        try { input = fields(JSON.parse(dispatch.inputJson) as Object); } catch (error) { CoreLogger.warn('ConversationProtocol', 'derivePendingBackgroundTask', 'Invalid payload'); }
        subagentType = subagentType || backgroundSubagentType(str(input['subagentType']) || str(input['subagent_type']) || dispatch.summary);
        title = str(input['title']) || str(input['description']) || str(input['command']) || dispatch.summary || text;
      }
      if (!subagentType && /(?:远程(?:屏幕|桌面)|已经在点|正在点|绑定并去|登录页|扫码|编辑页开着|正在提交|Issue)/i.test(text)) subagentType = 'computerUse';
      const task: BackgroundTaskInfo = { id: 'transcript:' + (entry.id || String(entry.seq)),
        kind: subagentType || /subagent|子代理|子智能体/i.test(text) ? 'subagent' : 'task', subagentType: subagentType,
        title: title.trim().replace(/\s+/g, ' ').slice(0, 72), startedAtMs: entry.timestampMs };
      return task;
    }
    if (text.trim().length || entry.attachments.length || entry.canvases.length) return null;
  }
  return null;
}

interface TailDispatch {
  task: BackgroundTaskInfo;
  callId: string;
  requestId: string;
  userTurn: number;
}

function tailArguments(raw?: Object): Fields {
  if (typeof raw === 'string') {
    try { return fields(JSON.parse(str(raw)) as Object); } catch { return fields(); }
  }
  return fields(raw);
}

function tailCalls(item: Fields, msg: Fields, kind: string): Array<Object> {
  const calls: Array<Object> = [];
  if (item['toolCall'] || kind === 'tool-call') calls.push(item['toolCall'] ?? item);
  for (const raw of list(item['toolCalls']).concat(list(msg['toolCalls']))) calls.push(raw);
  const blocks = list(item['blocks']).concat(list(msg['blocks']), list(item['content']), list(msg['content']));
  for (const raw of blocks) {
    const block = fields(raw);
    if (/^(tool_use|tool-call|toolCall)$/.test(str(block['type'] ?? block['kind']))) calls.push(block['toolCall'] ?? block);
  }
  return calls;
}

function removeTailDispatch(active: Array<TailDispatch>, id: string): void {
  for (let index = active.length - 1; index >= 0; index--) {
    if (!id || active[index].task.id === id || active[index].callId === id) active.splice(index, 1);
  }
}

function applyTailCall(active: Array<TailDispatch>, raw: Object, item: Fields, fallbackId: string, ts: number, userTurn: number): boolean {
  const call = fields(raw); const fn = fields(call['function']);
  let name = str(call['toolName'] ?? call['name'] ?? fn['name']);
  let args = tailArguments(call['input'] ?? call['args'] ?? call['arguments'] ?? fn['arguments']);
  if (name === 'CallDynamicTool') { name = str(args['toolName']); args = tailArguments(args['arguments']); }
  const callId = str(call['toolCallId']) || str(call['id']) || fallbackId;
  const output = call['output'] ?? call['result'] ?? item['output'] ?? item['result'];
  const status = str(call['status'] ?? item['status']).toLowerCase();
  const failed = flag(call['isError']) || flag(item['isError']) || flag(fields(output)['isError']) || /^(failed|error)$/.test(status) || /^(failed|error)$/.test(str(item['status']));
  if (/^(AbortSubagent|StopBackgroundShell|KillBackgroundShell)$/i.test(name)) {
    if (!failed) removeTailDispatch(active, str(args['subagent_id'] ?? args['subagentId'] ?? args['task_id'] ?? args['shell_id'] ?? args['id']));
    return true;
  }
  const shell = name === 'BackgroundShellSpawn';
  if (!shell && !/^(Task|dispatch_subagent|Subagent)$/i.test(name)) return false;
  if (failed) { removeTailDispatch(active, callId); return true; }
  const result = typeof output === 'string' ? str(output) : output ? JSON.stringify(output) : '';
  const sandId = /\bsand-subagent-[0-9a-f-]+/i.exec(result);
  if (!shell && !sandId && !/running in background|dispatched/i.test(result) && !/^(running|in_progress|in-progress|pending)$/.test(status) &&
    !flag(args['run_in_background']) && !flag(args['runInBackground']) && !flag(args['background'])) return false;
  const id = sandId ? sandId[0] : str(fields(output)['shell_id'] ?? fields(output)['task_id'] ?? args['shell_id']) || callId;
  const type = str(args['subagent_type'] ?? args['subagentType']);
  const title = str(args['description']) || str(args['title']) || str(args['prompt']) || str(args['command']);
  const task: BackgroundTaskInfo = { id: id, kind: shell ? 'task' : 'subagent', subagentType: shell ? 'shell' : backgroundSubagentType(type) || type,
    title: title, startedAtMs: ts };
  removeTailDispatch(active, callId); removeTailDispatch(active, id);
  const dispatch: TailDispatch = { task: task, callId: callId, requestId: str(item['requestId']), userTurn: userTurn };
  active.push(dispatch); return true;
}

function tailMessageText(item: Fields, msg: Fields): string {
  const content = item['content'] ?? msg['content'];
  const text = str(item['text']) || str(msg['text']) || str(content) || str(item['message']) || str(item['prompt']);
  if (text) return text;
  return list(content ?? msg['blocks'] ?? item['blocks']).map((block: Object): string => str(fields(block)['text'])).join('\n');
}

function savedVoiceCallPayload(item: Fields, msg: Fields, kind: string, type: string): Fields | null {
  const inline = kind === 'voice-call' || type === 'voice-call' || item['type'] === 'voice-call';
  const event = fields(item['event']);
  const itemCall = isFields(item['call']) ? fields(item['call']) : null;
  const msgCall = isFields(msg['call']) ? fields(msg['call']) : null;
  const eventCall = isFields(event['call']) ? fields(event['call']) : null;
  const hasNestedCall = (itemCall !== null && itemCall['callId'] !== undefined) ||
    (msgCall !== null && msgCall['callId'] !== undefined) ||
    (eventCall !== null && eventCall['callId'] !== undefined);
  if (!inline && !hasNestedCall && event['type'] !== 'voice-call' && item['voiceCall'] === undefined && msg['voiceCall'] === undefined &&
    fields(item['record'])['callId'] === undefined) return null;
  const data = item['voiceCall'] ?? msg['voiceCall'] ?? item['record'];
  if (data !== undefined) {
    const wrapped = fields(data);
    if (item['conversation'] !== undefined && wrapped['conversation'] === undefined) {
      const combined: Fields = {};
      for (const k of Object.keys(wrapped)) combined[k] = wrapped[k];
      combined['conversation'] = item['conversation'];
      return combined;
    }
    return wrapped;
  }
  const nestedCall = itemCall ?? msgCall ?? eventCall;
  if (nestedCall !== null) {
    const combined: Fields = {};
    combined['call'] = nestedCall;
    const conv = item['conversation'] ?? msg['conversation'] ?? event['conversation'];
    if (conv !== undefined) combined['conversation'] = conv;
    const turns = item['turns'] ?? msg['turns'] ?? event['turns'];
    if (turns !== undefined) combined['turns'] = turns;
    const nudges = item['nudges'] ?? msg['nudges'] ?? event['nudges'];
    if (nudges !== undefined) combined['nudges'] = nudges;
    if (item['agentId'] !== undefined) combined['agentId'] = item['agentId'];
    return combined;
  }
  if (inline) return item['message'] ? msg : item;
  return fields(event['voiceCall'] ?? event['record'] ?? (event['callId'] === undefined && item['callId'] !== undefined ? item : event));
}

export function deriveBackgroundTasksFromRawTail(rawEntries: Array<Object>, nowMs: number = Date.now()): Array<BackgroundTaskInfo> {
  const active: Array<TailDispatch> = []; let userTurn: number = 0;
  for (let index = 0; index < rawEntries.length; index++) {
    const row = fields(rawEntries[index]); const item = fields(row['entry'] ?? row); const msg = fields(item['message']);
    const ts = timestamp(item['timestampMs'] ?? item['createdAtMs'] ?? item['createdAt'] ?? item['timestamp'] ?? row['timestampMs']);
    if (nowMs > 0 && ts > 0 && nowMs - ts > 25 * 60 * 1000) continue;
    const kind = str(item['kind'] ?? item['type']); const role = str(item['role'] ?? msg['role']);
    if (savedVoiceCallPayload(item, msg, kind, str(msg['type']))) continue;
    const text = tailMessageText(item, msg);
    if (/\[A background task just completed\]|interrupted by a Host restart|stopped running without delivering a result/i.test(text)) {
      const ids = text.match(/\bsand-subagent-[0-9a-f-]+/gi);
      if (ids) { for (const id of ids) removeTailDispatch(active, id); } else active.length = 0;
      continue;
    }
    if (role === 'user' || kind === 'user-message' || kind === 'user-attachment') {
      if (!text.trimStart().startsWith('<system_reminder>') && !reminderFlags(item['providerOptions']) && !reminderFlags(msg['providerOptions'])) userTurn++;
      continue;
    }
    const calls = tailCalls(item, msg, kind);
    const assistant = kind === 'send-message' || ((role === 'assistant' || kind === 'message' || kind === 'assistant') && (!calls.length || !!text.trim()));
    const streaming = index === rawEntries.length - 1 && (flag(item['isStreaming']) ||
      [str(item['status']), str(item['state'])].some((state: string): boolean => /^(running|in_progress|in-progress|pending|streaming)$/i.test(state)));
    const entry = assistant || streaming ? normalizeEntry(item, '', '') : null;
    if (entry && requiresUserAttention(entry)) { active.length = 0; continue; }
    const request = str(item['requestId']);
    if (assistant && !matchBackgroundWaitText(text)) {
      for (let pos = active.length - 1; pos >= 0; pos--) {
        const prev = active[pos];
        const later = request && prev.requestId ? request !== prev.requestId : prev.task.startedAtMs > 0 && ts > prev.task.startedAtMs + 4000;
        if (later || userTurn > prev.userTurn) active.splice(pos, 1);
      }
    }
    const entryId = str(item['id']) || 'tail:' + String(row['seq'] ?? item['seq'] ?? ts) + ':' + String(index);
    let handled: boolean = false;
    for (let pos = 0; pos < calls.length; pos++) {
      const fallback = pos === 0 ? entryId : entryId + ':' + String(pos);
      if (applyTailCall(active, calls[pos], item, fallback, ts, userTurn)) handled = true;
    }
    if (streaming && !handled) {
      const task: BackgroundTaskInfo = { id: entryId, kind: 'task', subagentType: '', title: text.trim().replace(/\s+/g, ' ').slice(0, 72), startedAtMs: ts };
      removeTailDispatch(active, entryId);
      const dispatch: TailDispatch = { task: task, callId: entryId, requestId: request, userTurn: userTurn };
      active.push(dispatch);
    }
  }
  return active.reverse().map((dispatch: TailDispatch): BackgroundTaskInfo => dispatch.task);
}

/**
 * The screen handoff a Bot is waiting on, or null. The request the Host reports as live wins; otherwise
 * only the newest handoff card counts (older open cards are stale), and a roster flag alone counts only
 * while no card is loaded. `ended` names requests already handed back in this session.
 */
export function pendingBoxHandoff(agentId: string, entries: Array<TranscriptEntry>, agent: RokAgentSummary | null,
  live: BoxHandoffLive | null, ended: (requestId: string) => boolean): BoxHandoffView | null {
  let hasCard: boolean = false; let cardOpen: boolean = false;
  let cardId: string = ''; let cardRequest: string = ''; let cardText: string = '';
  for (let i = entries.length - 1; i >= 0; i--) {
    const request = entries[i].boxRequestId ?? '';
    if (!request) continue;
    hasCard = true; cardId = entries[i].id; cardRequest = request;
    cardText = entries[i].boxInstruction || entries[i].boxReason || '';
    cardOpen = !entries[i].boxResolution && !ended(request);
    break;
  }
  const waiting = agent !== null && agent.pendingActionKind === 'handoff';
  const reason = waiting ? agent?.handoffReason ?? '' : '';
  let requestId: string = ''; let instruction: string = '';
  if (live !== null && live.requestId && !ended(live.requestId)) { requestId = live.requestId; instruction = live.instruction; }
  else if (cardOpen) requestId = cardRequest;
  else if (!waiting || hasCard) return null;
  const mine = hasCard && cardRequest === requestId;
  const view: BoxHandoffView = { agentId: agentId, requestId: requestId, instruction: instruction || (mine ? cardText : '') || reason,
    entryId: mine ? cardId : '', returning: false };
  return view;
}

function attachment(raw: Object, name: string = '', defaultMime: string = ''): TranscriptAttachment {
  const item = fields(raw); const source = fields(item['source']); const sourcePath = str(item['source_path'], str(item['sourcePath']));
  const path = str(item['path'], str(item['filePath'], str(item['file_path'], defaultMime ? '' : str(raw))));
  let url = str(item['url']) || str(item['src']) || str(item['dataUrl']) || str(item['fileUrl']) || str(source['url']) || str(fields(item['image_url'])['url']) || (defaultMime ? str(raw) : '');
  const basename = attachmentBasename(path || url) || attachmentBasename(sourcePath);
  const alt = str(item['alt']).trim();
  const sourceLeaf = attachmentBasename(sourcePath);
  const isHashBasename = /^[a-f0-9]{16,}\.[a-z0-9]+$/i.test(basename);
  const label = str(item['name']) || str(item['fileName']) || str(item['file_name']) || name ||
    (isHashBasename && sourceLeaf ? sourceLeaf : basename);
  const fileName = alt && (!attachmentMime(label) || isHashBasename) ? alt : label;
  const inlineMime = /^data:([^;,]+)/i.exec(url);
  const mime = str(item['mimeType']) || str(item['contentType']) || str(source['media_type']) || (inlineMime ? inlineMime[1] : '') ||
    (name && defaultMime ? attachmentMime(basename) || defaultMime : attachmentMime(fileName) || attachmentMime(basename) || defaultMime);
  const data = str(item['data']) || (source['type'] === 'base64' ? str(source['data']) : '');
  if (!url && data && mime.startsWith('image/')) url = 'data:' + mime + ';base64,' + data;
  const value: TranscriptAttachment = { path: path, name: fileName, mimeType: mime,
    sizeBytes: num(item['sizeBytes'] ?? item['byteSize'] ?? item['size']), url: url, localUri: '' };
  if (sourcePath) value.sourcePath = sourcePath;
  return value;
}
function addAttachment(refs: Array<TranscriptAttachment>, ref: TranscriptAttachment): void {
  const location = (value: string): string => value.replace(/^file:\/\//i, '');
  const path = location(ref.path); const url = location(ref.url); const src = location(ref.sourcePath || '');
  const existing = refs.find((existing: TranscriptAttachment): boolean => {
    const ePath = location(existing.path);
    const eUrl = location(existing.url);
    const eSrc = location(existing.sourcePath || '');
    return (!!path && (ePath === path || eUrl === path || eSrc === path)) ||
      (!!url && (ePath === url || eUrl === url || eSrc === url)) ||
      (!!src && (ePath === src || eUrl === src || eSrc === src));
  });
  if (!existing) { refs.push(ref); return; }
  if (!existing.sourcePath && ref.sourcePath) existing.sourcePath = ref.sourcePath;
  if (!existing.url) existing.url = ref.url;
  if (!existing.mimeType) existing.mimeType = ref.mimeType;
}
function toolSummary(input?: Object): string {
  let args = fields(input);
  if (typeof input === 'string') { try { args = fields(JSON.parse(str(input)) as Object); } catch (error) { CoreLogger.warn('ConversationProtocol', 'toolSummary', 'Invalid payload'); } }
  for (const key of ['command', 'url', 'query', 'path', 'file_path', 'action', 'instruction', 'canvasId']) {
    const detail = str(args[key]).replace(/\s+/g, ' ').trim();
    if (detail) return detail.length > 140 ? detail.slice(0, 139) + '…' : detail;
  }
  return '';
}
const APPROVAL_CARD_TYPES: ReadonlyArray<string> = [
  'auto-review-approval',
  'local-tool-permission',
  'meeting-join-consent',
  'virtual-card-approval',
  'cookie-origin-approval',
  'publish-approval',
  'connector-grant'
];

export function normalizeApprovalStatus(raw: string): string {
  const s = raw.trim().toLowerCase();
  if (s === 'pending' || s === 'awaiting_approval' || s === 'waiting') return 'awaiting_approval';
  if (s === 'always' || s === 'always-allow' || s === 'always_allow') return 'always';
  if (s === 'approved' || s === 'allowed' || s === 'allow-once' || s === 'allow_once' || s === 'confirmed') return 'approved';
  if (s === 'denied' || s === 'never' || s === 'deny' || s === 'refused' || s === 'rejected') return 'denied';
  if (s === 'expired' || s === 'stale' || s === 'interrupted' || s === 'cancelled' || s === 'canceled' || s === 'timeout') return 'expired';
  return s;
}

export function isSettledApprovalStatus(raw: string): boolean {
  const norm = normalizeApprovalStatus(raw);
  return norm === 'approved' || norm === 'always' || norm === 'denied' || norm === 'expired';
}

export function normalizeFormResolution(raw: string): string {
  const s = raw.trim().toLowerCase();
  if (!s) return '';
  if (s === 'submitted' || s === 'filled' || s === 'completed' || s === 'accepted' || s === 'ok') return 'submitted';
  if (s === 'fill_failed' || s === 'fill-failed' || s === 'partial' || s === 'partial_fill') return 'fill_failed';
  if (s === 'escalated' || s === 'escalated_to_box' || s === 'escalated-to-box') return 'escalated';
  if (s === 'dismissed' || s === 'skipped' || s === 'cancelled' || s === 'canceled' || s === 'declined') return 'dismissed';
  return s;
}

function tool(raw: Object, entryId: string, kind: string, entryStatusOverride: string = ''): TranscriptToolCall {
  const item = fields(raw); const fn = fields(item['function']);
  const input = item['input'] ?? item['args'] ?? fn['arguments']; const output = item['output'] ?? item['result'];
  const meta = fields(item['approval'] ?? item['ask'] ?? item);
  const approval = APPROVAL_CARD_TYPES.includes(kind) || !!item['approval'] || !!item['ask'];
  const rawStatus = str(meta['status'] ?? item['status'], 'completed');
  let resolvedStatus = rawStatus;
  if (approval) {
    const normMeta = normalizeApprovalStatus(rawStatus);
    if (normMeta === 'awaiting_approval' && isSettledApprovalStatus(entryStatusOverride)) {
      resolvedStatus = normalizeApprovalStatus(entryStatusOverride);
    } else if (normMeta === 'awaiting_approval' || isSettledApprovalStatus(normMeta)) {
      resolvedStatus = normMeta;
    }
  }
  const expiresAtMs = timestamp(meta['expiresAtMs']);
  if (approval && resolvedStatus === 'awaiting_approval' && expiresAtMs > 0 && Date.now() >= expiresAtMs) {
    resolvedStatus = 'expired';
  }
  const value: TranscriptToolCall = { id: str(item['id'], str(item['toolCallId'], entryId)),
    name: str(item['toolName'], str(item['name'], str(fn['name'], str(item['action'], kind)))),
    status: resolvedStatus, summary: str(item['summary']) || str(item['target']) || str(meta['summary']) || str(meta['title']) || toolSummary(input),
    inputJson: typeof input === 'string' ? str(input) : input ? JSON.stringify(input) : '',
    outputText: typeof output === 'string' ? str(output) : output ? JSON.stringify(output) : '',
    approvalId: str(meta['requestId'] ?? item['approvalId'] ?? item['requestId']), riskReason: str(meta['reason'] ?? meta['cardReason']),
    surface: str(meta['surface']), command: str(meta['command']), fullRequest: str(meta['fullRequest']),
    cardTarget: str(meta['cardTarget'] ?? meta['target']), cardDescription: str(meta['cardDescription']),
    actionDescription: str(meta['actionDescription'] ?? meta['cardDescription'] ?? meta['description']),
    cautionNote: str(meta['cautionNote']), proposedRule: str(meta['proposedRule']), expiresAtMs: expiresAtMs,
    approvalKind: approval ? kind : '' };
  return value;
}
function canvas(refs: Array<TranscriptCanvasRef>, id: string, title: string, origin: string, isPublic: boolean, path: string = ''): void {
  if (!/^[\w-]+$/.test(id) || refs.some((ref: TranscriptCanvasRef): boolean => ref.canvasId === id)) return;
  const ref: TranscriptCanvasRef = { canvasId: id, title: title || 'Canvas', url: origin + (path || '/canvas/app/' + id), isPublic: isPublic };
  refs.push(ref);
}
function canvasLinks(entry: TranscriptEntry, text: string, title: string, origin: string): boolean {
  const pattern = /\/(?:local\/canvas\/(?:app\/)?|canvas\/app\/)([\w-]+)(?:[/?#][^\s<>"'`()[\]]*)?/gi;
  let match = pattern.exec(text); const found = !!match;
  while (match) {
    canvas(entry.canvases, match[1], title, origin, false, match[0]); match = pattern.exec(text);
  }
  return found;
}
function addMedia(entry: TranscriptEntry, raw: Object, origin: string, image: boolean, name: string = ''): void {
  const ref = attachment(raw, name, image ? 'image/png' : '');
  const url = ref.url || ref.path || ref.sourcePath || '';
  if (!canvasLinks(entry, url, name || str(fields(raw)['alt']), origin) && (url || ref.name)) addAttachment(entry.attachments, ref);
}
function addTool(entry: TranscriptEntry, raw: Object, kind: string, origin: string): void {
  const parsed = tool(raw, entry.id, kind);
  if (parsed.status !== 'failed' && /^(send_?to_?user|todo_?write|set_?status|update_state)$/i.test(parsed.name)) return;
  entry.toolCalls.push(parsed);
  const call = fields(raw);
  if (parsed.name === 'request_user_handoff') {
    let args = fields(call['input'] ?? call['args']);
    if (parsed.inputJson) { try { args = fields(JSON.parse(parsed.inputJson) as Object); } catch (error) { CoreLogger.warn('ConversationProtocol', 'addTool', 'Invalid payload'); } }
    handoffCard(entry, args, call);
  }
  for (const output of [call['output'], call['result']]) {
    for (const block of list(fields(output)['content'])) {
      if (/^(image|image_url)$/.test(str(fields(block)['type']))) addMedia(entry, block, origin, true);
    }
  }
}
function resolution(raw?: Object): string { return str(raw, str(fields(raw)['kind'] ?? fields(raw)['status'])); }
function handoffCard(entry: TranscriptEntry, detail: Fields, item: Fields): void {
  entry.cardKind = 'box-handoff';
  entry.boxRequestId = str(item['boxRequestId']) || str(detail['boxRequestId']) || str(detail['requestId']) || str(item['requestId']);
  entry.boxInstruction = str(item['boxInstruction']) || str(detail['boxInstruction']) || str(detail['instruction']);
  entry.boxReason = str(item['boxReason']) || str(detail['boxReason']) || str(detail['reason']);
  entry.boxResolution = resolution(item['boxResolution'] ?? detail['boxResolution'] ?? detail['resolution']);
}
function card(entry: TranscriptEntry, type: string, item: Fields, msg: Fields, origin: string): void {
  if (type === 'widget') {
    const widget = fields(msg['widget'] ?? item['widget']);
    entry.cardKind = type; entry.widgetPrompt = str(widget['prompt'], str(widget['title'], str(widget['question'])));
    entry.widgetMultiSelect = flag(widget['multiSelect']);
    entry.widgetOptions = list(widget['options']).map((raw: Object): string => {
      const option = fields(raw); return str(raw, str(option['label'], str(option['title'], str(option['value'])))).trim();
    }).filter((option: string): boolean => !!option);
    entry.widgetRespondedValue = str(item['respondedValue'] ?? msg['respondedValue'] ?? widget['respondedValue']);
    entry.widgetDismissed = flag(item['widgetDismissed'] ?? msg['widgetDismissed'] ?? widget['dismissed']);
    for (const image of list(widget['images'])) addMedia(entry, image, origin, true);
    if (!entry.text) entry.text = entry.widgetPrompt;
  } else if (/^(email|slack|meeting-chat|imessage)-draft$/.test(type)) {
    entry.cardKind = type; entry.cardTitle = str(msg['subject'], str(msg['channel'], str(msg['target'])));
    entry.cardMeta = str(msg['to'], str(msg['recipient'], str(msg['workspace'])));
    if (!entry.text) entry.text = str(msg['body'], str(msg['text'], str(msg['content'])));
  } else if (/^(cursor-agent|user-form|secret-request|credential-request|permission-request|connector|connectors|connector-grant|bot-template-share)$/.test(type)) {
    entry.cardKind = type; entry.cardTitle = str(msg['title'], str(msg['name'], str(msg['serverName'], str(msg['pluginName']))));
    if (!entry.text) entry.text = str(msg['prompt'], str(msg['description'], str(msg['summary'], entry.cardTitle)));
    if (type === 'secret-request') {
      const secret = fields(msg['secretRequest'] ?? msg);
      entry.secretName = str(fields(secret['target'])['name']) || str(secret['target']) || str(secret['name']);
      entry.secretLabel = str(secret['label']) || entry.secretName;
      entry.secretDescription = str(secret['description']);
      entry.secretProvided = flag(item['secretProvided'] ?? secret['secretProvided']);
    } else if (type === 'credential-request') {
      const credential = fields(msg['credentialRequest'] ?? msg);
      entry.cardTitle = str(credential['title'], entry.cardTitle);
      entry.secretLabel = str(credential['label'], entry.cardTitle);
      entry.secretDescription = str(credential['description']);
      entry.credentialExpiresAtMs = timestamp(credential['expiresAtMs']);
      entry.credentialResolved = !!(item['credentialResolution'] ?? credential['resolution']);
    } else if (type === 'user-form') {
      const form = fields(msg['formRequest'] ?? msg);
      entry.formRequestId = str(item['formRequestId'] ?? form['formRequestId'] ?? form['requestId']);
      entry.formResolution = normalizeFormResolution(resolution(item['formResolution'] ?? form['formResolution'] ?? form['resolution']));
      entry.cardTitle = str(form['title'], entry.cardTitle); entry.text = str(form['instruction'], entry.text);
      entry.formFields = list(form['fields']).map((raw: Object): UserFormFieldSpec => {
        const spec = fields(raw); const fieldType = str(spec['fieldType'] ?? spec['type'], 'text');
        const field: UserFormFieldSpec = { id: str(spec['id']), label: str(spec['label']), fieldType: fieldType,
          placeholder: str(spec['placeholder']), required: flag(spec['required']), secret: flag(spec['secret']) || fieldType === 'password',
          defaultValue: str(spec['defaultValue']), options: strings(spec['options']) }; return field;
      });
    }
  }
  const awaiting = item['awaitingUserResponse'] ?? msg['awaitingUserResponse'];
  if (type === 'box-handoff' || type === 'request_user_handoff' || type === 'awaitingUserResponse' || awaiting || item['boxRequestId']) {
    handoffCard(entry, fields(awaiting ?? msg['boxHandoff'] ?? msg), item);
  }
}
function htmlMentions(entry: TranscriptEntry): void {
  const mentions = /(?:^|[\s(`"'：，、])(?:`([^`/\\\n]+\.html?)`|((?:\/workspace\/)?[\w\u0080-\uFFFF.-]+\.html?))(?=$|[\s)`"'.,;:!?，。；：！？、])/gi;
  let match = mentions.exec(entry.text);
  while (match) {
    const name = attachmentBasename(match[1] || match[2]);
    if (!entry.attachments.some((ref: TranscriptAttachment): boolean => [ref.name, ref.path, ref.sourcePath || '', ref.url].some((part: string): boolean => attachmentBasename(part) === name))) {
      const ref: TranscriptAttachment = { name: name, path: '/workspace/' + name, mimeType: 'text/html', sizeBytes: 0, url: '', localUri: '' };
      entry.attachments.push(ref);
    }
    match = mentions.exec(entry.text);
  }
}
function textMedia(entry: TranscriptEntry, origin: string): void {
  const markdown = /!\[([^\]]*)\]\(\s*([^)\s]+)(?:\s+"[^"]*")?\s*\)/g;
  const cleaned = entry.text.replace(markdown, (token: string, alt: string, url: string): string => {
    addMedia(entry, url, origin, true, alt.trim() || attachmentBasename(url) || 'image.png');
    return /^(file:\/\/|\/(?!\/)|data:)/i.test(url) ? '' : token;
  });
  if (cleaned !== entry.text) entry.text = cleaned.replace(/\n[ \t]*\n(?:[ \t]*\n)+/g, '\n\n').trim();
  if (entry.streaming || entry.role !== 'assistant') return;
  const files = /(file:\/\/\/[^\s"'`<>|)\],;]+)|(?:^|[\s"'`(])(\/(?:tmp|workspace|home|root|data\/runtime\/host-data\/agents)\/[^\s"'`<>|)\],;]+)/gi;
  let match = files.exec(entry.text);
  while (match) {
    const path = (match[1] || match[2]).replace(/[.,;:!?)\]}]+$/, '');
    if (attachmentMime(path) && !/\/(?:sand-data\/|agent-data\/|\.grokbot\/|\.cursor\/sand)/i.test(path)) addAttachment(entry.attachments, attachment(path));
    match = files.exec(entry.text);
  }
}
function automation(raw: Object, refs: Array<TranscriptAutomationRef>, fallbackId: string = ''): void {
  const item = fields(raw); const id = str(item['automationId'], str(item['id'], fallbackId));
  const title = str(item['automationName'], str(item['title'], str(item['name'])));
  if (!id && !title) return;
  const resolvedId = id || title;
  if (refs.some((existing: TranscriptAutomationRef): boolean => existing.automationId === resolvedId)) return;
  const value: TranscriptAutomationRef = { automationId: resolvedId, title: title,
    scheduleText: str(item['schedule'], str(fields(item['trigger'])['schedule'])) };
  refs.push(value);
}
function reminderFlags(value?: Object): boolean {
  const cursor = fields(fields(value)['cursor']);
  return ['isReminder', 'sandSendMessageReminder', 'sandEarlyResultReminder', 'sandStartOfTurnAckReminder', 'sandDiskPressureReminder',
    'loopReminder', 'projectSendMessageReminder'].some((key: string): boolean => flag(cursor[key]));
}
export function dedupeRepeatedProse(raw: string): string {
  if (raw.length < 16) return raw;
  const trimmed = raw.trim();
  const match = /^([\s\S]{8,}?)(?:(?:\r?\n){1,2}\1)+$/.exec(trimmed);
  return match ? match[1] : raw;
}
export function normalizeEntry(raw: Object, agentId: string, origin: string): TranscriptEntry | null {
  const row = fields(raw); const item = fields(row['entry'] ?? raw); const msg = fields(item['message']);
  const kind = str(item['kind'], str(item['type'])); const type = str(msg['type'], kind); const sender = fields(item['fromAgent']);
  const content = msg['content'] ?? item['content']; const reply = fields(item['replyTo']);
  const value: TranscriptEntry = { id: str(item['id']), seq: num(row['seq'] ?? item['seq']), agentId: agentId,
    clientNonce: str(item['clientNonce'], str(row['clientNonce'])),
    senderName: str(sender['name']) || str(item['senderName']) || str(fields(item['author'])['name']), senderAgentId: str(sender['id']) || str(item['senderAgentId']) || str(fields(item['author'])['id']),
    role: str(item['role'], str(msg['role'], kind === 'user-message' || kind === 'user-attachment' ? 'user' : kind === 'tool-call' ? 'tool' : kind === 'event' || kind === 'notice' ? 'system' : 'assistant')),
    text: str(item['text'], str(content, str(msg['text'], str(item['message'], str(item['prompt']))))),
    reasoningText: str(item['reasoning'] ?? item['thinking'] ?? msg['thinking']), streaming: flag(item['isStreaming'] ?? item['streaming'] ?? msg['isStreaming'] ?? msg['streaming']),
    status: str(item['status'], 'sent'), replyToId: str(item['replyToId'], str(reply['id'])), replyPreview: str(item['replyPreview'], str(reply['text'])),
    timestampMs: timestamp(item['timestampMs'] ?? item['createdAtMs'] ?? item['createdAt']), attachments: [], toolCalls: [], canvases: [], automations: [] };
  const reactions = item['reactions'] ?? msg['reactions'] ?? row['reactions'];
  if (isList(reactions)) value.reactions = parseTranscriptReactions(list(reactions));
  let hasToolStep = !!item['toolCall']; let hasThinking = !!value.reasoningText;
  const blockSources: Array<Array<Object>> = [list(item['blocks']), list(content), list(msg['blocks'])];
  let capturedBlockProse = false;
  let capturedBlockReasoning = false;
  for (let sIdx = 0; sIdx < blockSources.length; sIdx++) {
    const srcBlocks = blockSources[sIdx];
    const proseParts: Array<string> = [];
    const reasoningParts: Array<string> = [];
    for (const block of srcBlocks) {
      const part = fields(block); const blockType = str(part['type'], str(part['kind']));
      const text = str(block, str(part['text'], str(part['thinking'], str(part['content']))));
      if (/reasoning|thinking/.test(blockType)) {
        hasThinking = true;
        if (text) reasoningParts.push(text);
      } else if (/^tool[_-](use|call)$/.test(blockType)) {
        hasToolStep = true; addTool(value, block, blockType, origin);
      } else if (/image|attachment|file/.test(blockType)) {
        addMedia(value, block, origin, blockType.includes('image'));
      } else if (text) {
        proseParts.push(text);
      }
    }
    if (!capturedBlockReasoning && reasoningParts.length > 0) {
      capturedBlockReasoning = true;
      const joinedReasoning = reasoningParts.join('\n');
      const curTrim = value.reasoningText.trim();
      const nextTrim = joinedReasoning.trim();
      if (!curTrim) value.reasoningText = joinedReasoning;
      else if (nextTrim && curTrim !== nextTrim && !curTrim.includes(nextTrim)) {
        value.reasoningText = nextTrim.includes(curTrim) ? joinedReasoning : (value.reasoningText + '\n' + joinedReasoning);
      }
    }
    if (!capturedBlockProse && proseParts.length > 0) {
      capturedBlockProse = true;
      const joinedProse = proseParts.join('\n');
      const curTrim = value.text.trim();
      const nextTrim = joinedProse.trim();
      if (!curTrim) value.text = joinedProse;
      else if (nextTrim && curTrim !== nextTrim && !curTrim.includes(nextTrim)) {
        value.text = nextTrim.includes(curTrim) ? joinedProse : (value.text + '\n' + joinedProse);
      }
    }
  }
  for (const ref of list(item['attachments'] ?? msg['attachments'])) addMedia(value, ref, origin, false);
  if (kind === 'user-attachment' && (item['file_path'] || item['file_name'] || item['byteSize'] !== undefined || item['mimeType'])) {
    addAttachment(value.attachments, attachment(item));
  }
  const paths = strings(item['attachmentPaths'] ?? msg['attachmentPaths']); const names = strings(item['attachmentNames'] ?? msg['attachmentNames']);
  for (let index = 0; index < paths.length; index++) addAttachment(value.attachments, attachment(paths[index], names[index] || ''));
  for (const image of list(item['images']).concat(list(msg['images']))) addMedia(value, image, origin, true);
  if (/^(file|image|image_url|attachment)$/.test(type)) addMedia(value, msg, origin, type.includes('image'));
  if (item['toolCall'] || kind === 'tool-call' || kind === 'mcp-app') addTool(value, item['toolCall'] ?? item, kind, origin);
  const uses = item['tool_use'] ?? msg['tool_use'];
  if (uses && !isList(uses)) { hasToolStep = true; addTool(value, uses, 'tool_use', origin); }
  for (const call of list(item['toolCalls']).concat(list(msg['toolCalls']), list(uses))) { hasToolStep = true; addTool(value, call, 'tool-call', origin); }
  const approvalMeta = msg['approval'] ?? msg['ask'] ?? (APPROVAL_CARD_TYPES.includes(type) ? msg : undefined);
  if (approvalMeta) {
    const entryOverride = str(item['resolution'] ?? item['status']);
    value.toolCalls.push(tool(approvalMeta, value.id, type, entryOverride));
  }
  if (!value.text) value.text = str(item['textDelta']) || str(item['delta']);
  if (kind === 'message' && value.role === 'user' && (value.text.trimStart().startsWith('<system_reminder>') ||
    reminderFlags(item['providerOptions']) || reminderFlags(msg['providerOptions']))) return null;
  const payload = savedVoiceCallPayload(item, msg, kind, type);
  if (payload) {
    const record = readVoiceCallRecord(payload, item['callId']);
    value.cardKind = 'voice-call'; value.isInternalActivity = false;
    value.voiceCallId = record.callId; value.voiceCallDurationMs = record.durationMs;
    value.voiceCallEnding = record.ending; value.voiceCallTurns = record.turns;
    const desc = readVoiceCallDescription(payload);
    if (desc) value.cardTitle = desc;
    const expectedTurns = readVoiceCallTurnCount(payload);
    if (expectedTurns > 0) value.cardMeta = String(expectedTurns);
    if (!value.timestampMs && (record.endedAtMs > 0 || record.startedAtMs > 0)) {
      value.timestampMs = record.endedAtMs > 0 ? record.endedAtMs : record.startedAtMs;
    }
    return value;
  }
  card(value, type, item, item['message'] ? msg : item, origin);
  value.isInternalActivity = ['tool-call', 'reasoning', 'thinking'].includes(kind) || (kind === 'message' && value.role === 'assistant' &&
    (hasToolStep || hasThinking || !value.text.trim()));
  if (value.isInternalActivity) {
    value.role = 'tool';
    if (value.text && kind !== 'tool-call' && value.text !== value.reasoningText) value.reasoningText += (value.reasoningText ? '\n' : '') + value.text;
    value.text = '';
    return value;
  }
  if (!value.streaming && value.text.length >= 16) value.text = dedupeRepeatedProse(value.text);
  textMedia(value, origin);
  if (!value.streaming && value.text.length >= 16) value.text = dedupeRepeatedProse(value.text);
  if (kind === 'send-message' && value.role === 'assistant') htmlMentions(value);
  canvasLinks(value, value.text, '', origin);
  canvasLinks(value, str(msg['appUrl'] ?? msg['url']), str(msg['title']), origin);
  if (msg['canvasId']) canvas(value.canvases, str(msg['canvasId']), str(msg['title']), origin, flag(msg['isPublic']));
  const event = fields(item['event']);
  const eventType = str(event['type']);
  if (kind === 'event') {
    if (eventType === 'dev-event' && !value.text) return null;
    if (eventType === 'automation-changed' || eventType === 'automation-run' || eventType === 'automation-started' || !!event['automationId'] || !!event['automationName']) {
      value.cardKind = 'automation-event';
      value.cardTitle = str(event['automationName'], str(event['title'], str(event['name'])));
      value.cardMeta = str(event['action'], (eventType === 'automation-run' || eventType === 'automation-started') ? 'run' : 'updated');
      automation(event, value.automations, value.id);
      return value;
    }
  }
  if (event['automationId']) automation(event, value.automations);
  if (type === 'automation-suggestion') {
    value.cardKind = 'automation-suggestion';
    automation(msg['automation'] ?? msg, value.automations, value.id);
  } else if (msg['automationId'] || msg['automation']) {
    automation(msg['automation'] ?? msg, value.automations);
  }
  for (const ref of list(item['automations'])) automation(ref, value.automations);
  return value;
}
export function transcriptPage(raw: Object, agentId: string, origin: string): TranscriptWindowPage {
  const data = fields(raw);
  if (!Array.isArray(data['entries'])) throw new Error('Invalid transcript window');
  const page: TranscriptWindowPage = { entries: [],
    hasMore: typeof data['nextBeforeSeq'] === 'number', nextBeforeSeq: num(data['nextBeforeSeq']) };
  for (const row of list(data['entries'])) {
    const entry = normalizeEntry(row, agentId, origin); if (entry) page.entries.push(entry);
  }
  return page;
}
