import { AgentRun, AgentRunStep, AgentTaskActiveProgress, AgentTaskActivityItem, AgentTaskProgressSnapshot, AgentTaskStepItem,
  AgentTaskWorkerItem, TaskCapsuleSummary, TaskOverviewBotItem } from '../types/RokTypes';
import { Fields, fieldRows, fields, flag, isFields, num, wireText } from './Wire';

const BOOKKEEPING_TOOL_RE: RegExp =
  /^(?:create_?tracked_?tasks|update_?tracked_?tasks|list_?tracked_?tasks|update_?tracked_?task_?tags|todo_?write|set_?status|update_?state|send_?to_?user|send_?message|reply_?user|react_?to_?message)(?:toolcall)?$/i;
const BOOKKEEPING_LABEL_RE: RegExp =
  /^(?:任务清单已更新|新增任务[:：]|清理已结束任务|清空当前任务|更新任务\s+T-\d+[:：]|发送消息回复$|Sending message$)/;
const PREFIX_TAG_RE: RegExp = /^\[(?:running|done|error|pending)\]\s*/i;
const TOOL_PREFIX_RE: RegExp = /^执行工具[:：]\s*/i;
const LOCAL_PREFIX_RE: RegExp = /^local_[a-z0-9]+_[a-z0-9]+-/i;
const MCP_PREFIX_RE: RegExp = /^mcp__[^_]+__/i;
const TRAILING_TOOL_PAREN_RE: RegExp =
  /\s*\((?:shell|bash|mcpToolCall|sendMessageToolCall|执行工具[:：]\s*shell|正在执行终端命令)\)\s*$/i;
const SINGLE_TOKEN_RE: RegExp = /^[A-Za-z0-9_.-]+$/;
const BG_CMD_PREFIX_RE: RegExp = /^Background\s+command\b/i;
const BG_CMD_ID_RE: RegExp = /^shell[-_a-z0-9]+$/i;
const GENERIC_ACTIVITY_LABELS: Set<string> = new Set<string>([
  '正在执行终端命令',
  '正在处理当前请求',
  '正在分析与思考',
  '查看文件内容',
  '编辑文件',
  '搜索代码与文件',
  '检索网络信息',
  '调度后台子任务',
  '操作浏览器/桌面',
  '调用外部工具',
  '发送消息回复',
  '生成媒体内容',
  '收到用户消息',
  'Running command',
  'Processing request',
  'Thinking',
  'Reading file',
  'Editing file',
  'Searching files',
  'Searching web',
  'Running subagent',
  'Using browser/desktop',
  'Calling external tool',
  'Sending message',
  'Generating media'
]);

function clipText(raw: string, maxLen: number): string {
  const clean = raw.replace(/\s+/g, ' ').trim();
  if (clean.length <= maxLen) {
    return clean;
  }
  return clean.slice(0, Math.max(1, maxLen - 1)).trim() + '…';
}

export function stripInlineMarkdown(raw: string): string {
  let text = raw.replace(/\r\n/g, '\n').trim();
  if (text.length === 0) {
    return '';
  }
  text = text.replace(/```[a-zA-Z0-9_-]*\n?/g, ' ').replace(/```/g, ' ');
  text = text.replace(/!\[([^\]]*)\]\([^)]+\)/g, '$1');
  text = text.replace(/\[([^\]]+)\]\([^)]+\)/g, '$1');
  text = text.replace(/`([^`]+)`/g, '$1');
  text = text.replace(/\*\*([^*]+)\*\*/g, '$1');
  text = text.replace(/__([^_]+)__/g, '$1');
  text = text.replace(/~~([^~]+)~~/g, '$1');
  text = text.replace(/(^|[\s(\[【,:;，：；])\*([^*\s][^*]*?)\*(?=[\s)\]】.,:;!?，。：；！？]|$)/g, '$1$2');
  text = text.replace(/(^|\n)\s{0,3}#{1,6}\s+/g, '$1');
  text = text.replace(/(^|\n)\s*>\s+/g, '$1');
  text = text.replace(/\s+/g, ' ').trim();
  return text;
}

function normalizeToolKey(name: string): string {
  return name
    .trim()
    .replace(LOCAL_PREFIX_RE, '')
    .replace(MCP_PREFIX_RE, '')
    .replace(/[^a-z0-9]/gi, '')
    .toLowerCase();
}

export function isBookkeepingActivity(raw: string): boolean {
  const text = raw.trim();
  if (text.length === 0) {
    return true;
  }
  if (BOOKKEEPING_LABEL_RE.test(text)) {
    return true;
  }
  const stripped = text
    .replace(PREFIX_TAG_RE, '')
    .replace(TOOL_PREFIX_RE, '')
    .trim();
  const parts = stripped.split(/[:：\s]/);
  const toolHead = parts.length > 0 ? parts[0] : '';
  return BOOKKEEPING_TOOL_RE.test(toolHead);
}

export function isGenericActivityLabel(label: string): boolean {
  const clean = label.trim();
  return clean.length === 0 || GENERIC_ACTIVITY_LABELS.has(clean);
}

function summarizeShellCommand(cmd: string, isZh: boolean): string {
  const clean = stripInlineMarkdown(cmd);
  if (clean.length === 0) {
    return isZh ? '正在执行终端命令' : 'Running command';
  }
  const low = clean.toLowerCase();
  if (/(?:^|[;&|\s])(?:scp|rsync|sftp)\b/.test(low)) {
    return isZh ? '传输同步文件' : 'Transferring files';
  }
  if (/(?:^|[;&|\s])docker(?:\s+compose)?\b/.test(low)) {
    return isZh ? '操作 Docker 容器' : 'Managing Docker';
  }
  if (/(?:^|[;&|\s])(?:apt-get|apt|yum|dnf|brew|pip3?|npm\s+install|pnpm\s+install|yarn\s+add)\b/.test(low)) {
    return isZh ? '安装依赖环境' : 'Installing packages';
  }
  if (/(?:^|[;&|\s])(?:systemctl|service|caddy|nginx|supervisorctl)\b/.test(low)) {
    return isZh ? '配置与重启服务' : 'Configuring service';
  }
  if (/(?:^|[;&|\s])ssh\b/.test(low)) {
    return isZh ? '远程服务器操作' : 'Remote SSH operation';
  }
  if (/(?:^|[;&|\s])git\b/.test(low)) {
    return isZh ? '执行 Git 操作' : 'Running Git';
  }
  if (/(?:^|[;&|\s])(?:curl|wget)\b/.test(low)) {
    return isZh ? '请求接口/下载文件' : 'Fetching URL';
  }
  if (/(?:^|[;&|\s])(?:pytest|vitest|jest|bun\s+test|npm\s+test|node\s+--test)\b/.test(low)) {
    return isZh ? '运行测试验证' : 'Running tests';
  }
  return (isZh ? '执行命令: ' : 'Command: ') + clipText(clean, 44);
}

function splitToolAndDetail(text: string): Array<string> {
  const asciiIdx = text.indexOf(':');
  const fullIdx = text.indexOf('：');
  let colonIdx = -1;
  if (asciiIdx >= 0 && fullIdx >= 0) {
    colonIdx = Math.min(asciiIdx, fullIdx);
  } else if (asciiIdx >= 0) {
    colonIdx = asciiIdx;
  } else if (fullIdx >= 0) {
    colonIdx = fullIdx;
  }
  if (colonIdx < 0) {
    return [text.trim(), ''];
  }
  return [text.slice(0, colonIdx).trim(), text.slice(colonIdx + 1).trim()];
}

export function humanizeTaskActivity(raw: string, isZh: boolean = true): string {
  const original = raw.replace(/\s+/g, ' ').trim();
  if (original.length === 0) {
    return '';
  }
  const withoutTrailing = original.replace(TRAILING_TOOL_PAREN_RE, '').trim();
  const hadMcpPrefix = MCP_PREFIX_RE.test(
    withoutTrailing.replace(PREFIX_TAG_RE, '').replace(TOOL_PREFIX_RE, '').trim()
  );
  const text = withoutTrailing
    .replace(PREFIX_TAG_RE, '')
    .replace(TOOL_PREFIX_RE, '')
    .replace(LOCAL_PREFIX_RE, '')
    .replace(MCP_PREFIX_RE, '')
    .trim();
  if (text.length === 0) {
    return '';
  }

  const pair = splitToolAndDetail(text);
  const rawHead = pair[0];
  const detail = stripInlineMarkdown(pair[1]);

  if (SINGLE_TOKEN_RE.test(rawHead)) {
    const key = normalizeToolKey(rawHead);
    const baseKey = key.endsWith('toolcall') && key.length > 8 ? key.slice(0, key.length - 8) : key;

    if (
      baseKey === 'shell' || baseKey === 'bash' || baseKey === 'runshell' || baseKey === 'exec' ||
      baseKey === 'terminal' || baseKey === 'command' || baseKey === 'runcommand' || baseKey === 'backgroundcommand'
    ) {
      return detail.length > 0 ? summarizeShellCommand(detail, isZh) : (isZh ? '正在执行终端命令' : 'Running command');
    }
    if (
      baseKey === 'read' || baseKey === 'readfile' || baseKey === 'viewfile' || baseKey === 'readnote' ||
      baseKey === 'listfiles' || baseKey === 'listdir' || baseKey === 'glob' || baseKey === 'ls'
    ) {
      return detail.length > 0
        ? (isZh ? '读取文件: ' : 'Read: ') + clipText(detail, 40)
        : (isZh ? '查看文件内容' : 'Reading file');
    }
    if (
      baseKey === 'write' || baseKey === 'writefile' || baseKey === 'edit' || baseKey === 'editfile' ||
      baseKey === 'strreplace' || baseKey === 'applypatch' || baseKey === 'patchfile' ||
      baseKey === 'createnote' || baseKey === 'editnote' || baseKey === 'deletefile'
    ) {
      return detail.length > 0
        ? (isZh ? '修改文件: ' : 'Edit: ') + clipText(detail, 40)
        : (isZh ? '编辑文件' : 'Editing file');
    }
    if (
      baseKey === 'grep' || baseKey === 'search' || baseKey === 'searchnotes' ||
      baseKey === 'contentsearch' || baseKey === 'findinfiles' || baseKey === 'ripgrep' ||
      baseKey === 'codebasesearch'
    ) {
      return detail.length > 0
        ? (isZh ? '搜索内容: ' : 'Search: ') + clipText(detail, 40)
        : (isZh ? '搜索代码与文件' : 'Searching files');
    }
    if (
      baseKey === 'websearch' || baseKey === 'webfetch' || baseKey === 'fetchurl' ||
      baseKey === 'searchweb' || baseKey === 'httpfetch' || baseKey === 'fetch'
    ) {
      return detail.length > 0
        ? (isZh ? '检索网页: ' : 'Web: ') + clipText(detail, 40)
        : (isZh ? '检索网络信息' : 'Searching web');
    }
    if (
      baseKey === 'task' || baseKey === 'dispatchsubagent' || baseKey === 'checksubagent' ||
      baseKey === 'messagesubagent' || baseKey === 'subagent' || baseKey === 'spawnagent' ||
      baseKey === 'invokesubagent'
    ) {
      return detail.length > 0
        ? (isZh ? '调度子任务: ' : 'Subagent: ') + clipText(detail, 36)
        : (isZh ? '调度后台子任务' : 'Running subagent');
    }
    if (
      baseKey.startsWith('browser') || baseKey.startsWith('computer') ||
      baseKey === 'screenshot' || baseKey === 'click' || baseKey === 'navigate' || baseKey === 'openurl'
    ) {
      return detail.length > 0
        ? (isZh ? '操作页面: ' : 'Action: ') + clipText(detail, 38)
        : (isZh ? '操作浏览器/桌面' : 'Using browser/desktop');
    }
    if (baseKey === 'generateimage' || baseKey === 'generatevideo' || baseKey === 'image' || baseKey === 'video') {
      return isZh ? '生成媒体内容' : 'Generating media';
    }
    if (
      baseKey === 'sendmessage' || baseKey === 'sendtouser' || baseKey === 'postmessage' ||
      baseKey === 'reply' || baseKey === 'messageuser'
    ) {
      return detail.length > 0
        ? (isZh ? '发送消息: ' : 'Message: ') + clipText(detail, 40)
        : (isZh ? '发送消息回复' : 'Sending message');
    }
    if (
      baseKey === 'mcp' || baseKey === 'callmcptool' || baseKey === 'mcptool' || baseKey === 'externaltool'
    ) {
      return detail.length > 0
        ? (isZh ? '调用工具: ' : 'Tool: ') + clipText(detail, 38)
        : (isZh ? '调用外部工具' : 'Calling external tool');
    }
    if (
      baseKey === 'askquestion' || baseKey === 'askuser' || baseKey === 'requestapproval' ||
      baseKey === 'userform' || baseKey === 'form'
    ) {
      return detail.length > 0
        ? (isZh ? '等待确认: ' : 'Awaiting: ') + clipText(detail, 38)
        : (isZh ? '等待用户确认' : 'Waiting for confirmation');
    }
    if (baseKey.startsWith('memory') || baseKey.startsWith('recall') || baseKey.startsWith('remember') || baseKey === 'searchmemory') {
      return isZh ? '检索与更新记忆' : 'Updating memory';
    }
    if (baseKey.startsWith('automation') || baseKey.startsWith('schedule') || baseKey === 'cron') {
      return isZh ? '管理定时自动化' : 'Managing automation';
    }
    if (baseKey.startsWith('canvas') || baseKey === 'createcanvas' || baseKey === 'updatecanvas') {
      return isZh ? '更新画布内容' : 'Updating canvas';
    }
    if (baseKey === 'thinking' || baseKey === 'reasoning' || baseKey === 'thought') {
      return isZh ? '正在分析与思考' : 'Thinking';
    }
    if (key.endsWith('toolcall')) {
      return detail.length > 0
        ? (isZh ? '调用工具: ' : 'Tool: ') + clipText(detail, 38)
        : (isZh ? '调用外部工具' : 'Calling external tool');
    }
    if (hadMcpPrefix) {
      return (isZh ? '调用工具: ' : 'Tool: ') + clipText(detail.length > 0 ? detail : rawHead, 38);
    }
  }

  if (BG_CMD_PREFIX_RE.test(text)) {
    const rest = text.replace(/^Background\s+command\s*[:：]?\s*/i, '').trim();
    if (rest.length > 0 && !BG_CMD_ID_RE.test(rest)) {
      return summarizeShellCommand(rest, isZh);
    }
    return isZh ? '正在执行后台命令' : 'Running command';
  }

  return clipText(stripInlineMarkdown(text), 160);
}

export function humanizeWorkerKind(kind: string, isZh: boolean = true): string {
  const clean = kind.trim().toLowerCase();
  if (clean === 'shell') {
    return isZh ? '后台命令' : 'Command';
  }
  if (clean === 'subagent') {
    return isZh ? '后台子任务' : 'Subagent';
  }
  return kind.trim().length > 0 ? kind.trim() : (isZh ? '后台任务' : 'Worker');
}

export function filterVisibleTaskWorkers(workers: Array<AgentTaskWorkerItem>): Array<AgentTaskWorkerItem> {
  const out: Array<AgentTaskWorkerItem> = [];
  for (let i = 0; i < workers.length; i++) {
    if (workers[i].kind !== 'turn') {
      out.push(workers[i]);
    }
  }
  return out;
}

export function humanizeWorkerTitle(worker: AgentTaskWorkerItem, isZh: boolean = true): string {
  const raw = worker.title.trim();
  if (raw.length === 0 || /^(?:shell|bash|Background\s+command\b.*|shell[-_a-z0-9]+)$/i.test(raw)) {
    const act = humanizeTaskActivity(worker.lastActivity, isZh);
    if (act.length > 0 && !isGenericActivityLabel(act)) {
      return act;
    }
    return worker.kind === 'shell'
      ? (isZh ? '后台命令执行中' : 'Running background command')
      : (worker.workId.length > 0 ? worker.workId : (isZh ? '后台子任务' : 'Background worker'));
  }
  const cleaned = humanizeTaskActivity(raw, isZh);
  return cleaned.length > 0 ? cleaned : raw;
}

const TOOL_HUMANIZED_PREFIX_RE: RegExp =
  /^(?:执行命令|读取文件|修改文件|搜索内容|检索网页|调用工具|操作页面|调度子任务|正在执行终端命令|正在执行后台命令|正在分析与思考|查看文件内容|编辑文件|搜索代码与文件|检索网络信息|调度后台子任务|操作浏览器\/桌面|调用外部工具|生成媒体内容|检索与更新记忆|管理定时自动化|更新画布内容|传输同步文件|操作\s*Docker\s*容器|安装依赖环境|配置与重启服务|远程服务器操作|执行\s*Git\s*操作|请求接口\/下载文件|运行测试验证|Command:|Read:|Edit:|Search:|Web:|Tool:|Action:|Subagent:|Running command|Reading file|Editing file|Searching files|Searching web|Running subagent|Using browser\/desktop|Calling external tool|Generating media|Updating memory|Managing automation|Updating canvas|Thinking|Transferring files|Managing Docker|Installing packages|Configuring service|Remote SSH operation|Running Git|Fetching URL|Running tests)/i;
const RAW_TOOL_CALL_RE: RegExp =
  /^(?:shell|bash|run_?shell|exec|terminal|command|run_?command|background_?command|read|read_?file|view_?file|read_?note|list_?files|list_?dir|glob|ls|write|write_?file|edit|edit_?file|str_?replace|apply_?patch|patch_?file|create_?note|edit_?note|delete_?file|grep|search|search_?notes|content_?search|find_?in_?files|ripgrep|codebase_?search|web_?search|web_?fetch|fetch_?url|search_?web|http_?fetch|fetch|task|dispatch_?subagent|check_?subagent|message_?subagent|subagent|spawn_?agent|invoke_?subagent|browser[a-z0-9_]*|computer[a-z0-9_]*|screenshot|click|navigate|open_?url|generate_?image|generate_?video|mcp|call_?mcp_?tool|mcp_?tool|external_?tool|memory[a-z0-9_]*|recall[a-z0-9_]*|remember[a-z0-9_]*|search_?memory|automation[a-z0-9_]*|schedule[a-z0-9_]*|cron|canvas[a-z0-9_]*|create_?canvas|update_?canvas|thinking|reasoning|thought|[a-z0-9_.-]+toolcall)$/i;

export function isToolCallLabel(raw: string): boolean {
  const original = raw.replace(/\s+/g, ' ').trim();
  if (original.length === 0) {
    return false;
  }
  if (TOOL_PREFIX_RE.test(original) || PREFIX_TAG_RE.test(original) || BG_CMD_PREFIX_RE.test(original)) {
    return true;
  }
  if (TOOL_HUMANIZED_PREFIX_RE.test(original)) {
    return true;
  }
  const stripped = original
    .replace(PREFIX_TAG_RE, '')
    .replace(TOOL_PREFIX_RE, '')
    .replace(LOCAL_PREFIX_RE, '')
    .replace(MCP_PREFIX_RE, '')
    .trim();
  if (stripped.length === 0) {
    return false;
  }
  if (MCP_PREFIX_RE.test(original) || LOCAL_PREFIX_RE.test(original)) {
    return true;
  }
  const pair = splitToolAndDetail(stripped);
  const head = pair[0];
  return SINGLE_TOKEN_RE.test(head) && RAW_TOOL_CALL_RE.test(head);
}

export function isToolCallActivity(item: AgentTaskActivityItem): boolean {
  if (item.kind === 'tool') {
    return true;
  }
  if (item.kind === 'nudge' || item.kind === 'proactive' || item.kind === 'form' || item.kind === 'approval' || item.kind === 'worker') {
    return false;
  }
  return isToolCallLabel(item.label);
}

export function stripToolCallSummarySuffix(raw: string, isZh: boolean = true): string {
  const clean = raw.replace(/\s+/g, ' ').trim();
  if (clean.length === 0) {
    return '';
  }
  const parenMatch = /^(.*?)\s*\(([^()]+)\)\s*$/.exec(clean);
  if (parenMatch !== null) {
    const base = parenMatch[1].trim();
    const inner = parenMatch[2].trim();
    if (base.length > 0 && (isToolCallLabel(inner) || isGenericActivityLabel(inner))) {
      return isToolCallLabel(base) ? '' : stripInlineMarkdown(base);
    }
  }
  const dotIdx = clean.lastIndexOf(' · ');
  if (dotIdx > 0) {
    const base = clean.slice(0, dotIdx).trim();
    const tail = clean.slice(dotIdx + 3).trim();
    if (base.length > 0 && (isToolCallLabel(tail) || isGenericActivityLabel(tail))) {
      return isToolCallLabel(base) ? '' : stripInlineMarkdown(base);
    }
  }
  if (isToolCallLabel(clean)) {
    return '';
  }
  const humanized = humanizeTaskActivity(clean, isZh);
  return isToolCallLabel(humanized) ? '' : humanized;
}

export function extractToolActivityLabels(
  activities: Array<AgentTaskActivityItem>,
  isZh: boolean = true,
  limit: number = 8
): Array<string> {
  const out: Array<string> = [];
  let prev = '';
  for (let i = Math.max(0, activities.length - 16); i < activities.length; i++) {
    const item = activities[i];
    if (!isToolCallActivity(item) || isBookkeepingActivity(item.label)) {
      continue;
    }
    const label = humanizeTaskActivity(item.label, isZh);
    if (label.length === 0 || label === prev) {
      continue;
    }
    prev = label;
    out.push(label);
  }
  return out.length > limit ? out.slice(out.length - limit) : out;
}

export function formatDisplayTaskActivities(
  activities: Array<AgentTaskActivityItem>,
  isZh: boolean = true,
  limit: number = 12
): Array<AgentTaskActivityItem> {
  const out: Array<AgentTaskActivityItem> = [];
  let prevLabel = '';
  for (let i = activities.length - 1; i >= 0 && out.length < limit; i--) {
    const item = activities[i];
    if (isBookkeepingActivity(item.label) || isToolCallActivity(item)) {
      continue;
    }
    const label = humanizeTaskActivity(item.label, isZh);
    if (label.length === 0 || isToolCallLabel(label) || label === prevLabel) {
      continue;
    }
    prevLabel = label;
    const normalized: AgentTaskActivityItem = {
      kind: item.kind,
      label: label,
      atMs: item.atMs
    };
    out.push(normalized);
  }
  return out;
}

function activeProgress(raw?: Object): AgentTaskActiveProgress | null {
  if (!isFields(raw)) return null;
  const row = fields(raw);
  const progress: AgentTaskActiveProgress = {
    summary: wireText(row['summary']), phase: wireText(row['phase'], 'idle'), done: num(row['done']),
    total: num(row['total']), open: num(row['open']), blocked: num(row['blocked']), runningWorkers: num(row['runningWorkers'])
  };
  return progress;
}

function taskStep(row: Fields): AgentTaskStepItem {
  const step: AgentTaskStepItem = {
    key: wireText(row['key']), title: wireText(row['title']), status: wireText(row['status'], 'queued'),
    notes: wireText(row['notes']), updatedAtMs: num(row['updatedAtMs'])
  };
  return step;
}

function taskWorker(row: Fields): AgentTaskWorkerItem {
  const worker: AgentTaskWorkerItem = {
    kind: wireText(row['kind'], 'subagent'), workId: wireText(row['workId']), title: wireText(row['title']),
    status: wireText(row['status'], 'running'), elapsedMs: num(row['elapsedMs']), toolCallCount: num(row['toolCallCount']),
    lastActivity: wireText(row['lastActivity']), stalled: flag(row['stalled'])
  };
  return worker;
}

function taskActivity(row: Fields): AgentTaskActivityItem {
  const activity: AgentTaskActivityItem = { kind: wireText(row['kind'], 'activity'), label: wireText(row['label']), atMs: num(row['atMs']) };
  return activity;
}

function runStep(row: Fields): AgentRunStep {
  const step: AgentRunStep = { title: wireText(row['title']), status: wireText(row['status'], 'pending') };
  return step;
}

/** A Host 1.2.0 run (run-ledger.mjs); null for anything that is not one. */
export function parseRun(raw?: Object | null): AgentRun | null {
  if (!isFields(raw)) return null;
  const row = fields(raw);
  const runId = wireText(row['runId']);
  if (!runId) return null;
  const plan = fields(row['plan']);
  const run: AgentRun = {
    runId: runId, source: wireText(row['source'], 'other'), routineId: wireText(row['routineId']),
    routineName: wireText(row['routineName']), title: wireText(row['title']), startedAtMs: num(row['startedAtMs']),
    endedAtMs: num(row['endedAtMs']), state: wireText(row['state'], 'ended'), outcome: wireText(row['outcome']),
    steps: fieldRows(plan['steps']).map(runStep)
  };
  return run;
}

export function parseTaskSnapshot(raw: Object, fallbackAgentId: string = ''): AgentTaskProgressSnapshot | null {
  const outer = fields(raw);
  const row = outer['snapshot'] === undefined ? outer : fields(outer['snapshot']);
  const agentId = wireText(row['agentId'], fallbackAgentId);
  if (!agentId || Object.keys(row).length === 0) return null;
  const snapshot: AgentTaskProgressSnapshot = {
    agentId: agentId, name: wireText(row['name'], agentId), isRunning: flag(row['isRunning']),
    activeProgress: activeProgress(row['activeProgress']), tasks: fieldRows(row['tasks']).map(taskStep),
    workers: fieldRows(row['workers']).map(taskWorker), activity: fieldRows(row['activity']).map(taskActivity)
  };
  if (row['planTasks'] !== undefined) {
    snapshot.planTasks = fieldRows(row['planTasks']).map(taskStep);
  }
  // The key itself says the Host has runs (null: none yet); older Hosts leave it out.
  if (Object.keys(row).includes('run')) {
    snapshot.run = parseRun(row['run']);
  }
  if (row['runTasks'] !== undefined) {
    snapshot.runTasks = fieldRows(row['runTasks']).map(taskStep);
  }
  if (row['recentRuns'] !== undefined) {
    const runs: Array<AgentRun> = [];
    for (const item of fieldRows(row['recentRuns'])) {
      const parsed = parseRun(item);
      if (parsed !== null) runs.push(parsed);
    }
    snapshot.recentRuns = runs;
  }
  return snapshot;
}

export function parseTasksOverview(raw: Object): Array<TaskOverviewBotItem> {
  const items: Array<TaskOverviewBotItem> = [];
  for (const row of fieldRows(fields(raw)['items'])) {
    const agentId = wireText(row['agentId']);
    if (!agentId) continue;
    const bot: TaskOverviewBotItem = {
      agentId: agentId, name: wireText(row['name'], agentId), isRunning: flag(row['isRunning']), isGroup: flag(row['isGroup']),
      openTaskCount: num(row['openTaskCount']), blockedTaskCount: num(row['blockedTaskCount']),
      runningWorkerCount: num(row['runningWorkerCount']), activeProgress: activeProgress(row['activeProgress'])
    };
    items.push(bot);
  }
  return items;
}

function running(worker: AgentTaskWorkerItem): boolean { return worker.status === 'running'; }
function runningVisible(worker: AgentTaskWorkerItem): boolean { return worker.status === 'running' && worker.kind !== 'turn'; }
function openTask(task: AgentTaskStepItem): boolean { return task.status !== 'done' && task.status !== 'canceled'; }
function taskStatusRank(status: string): number { return status === 'in_progress' || status === 'for_review' ? 0 : 1; }

export function filterCurrentAgentTasks(snapshot: AgentTaskProgressSnapshot | null, nowMs: number = Date.now()): Array<AgentTaskStepItem> {
  if (!snapshot) return [];
  const activeRun = snapshot.isRunning || snapshot.workers.some(running);
  return snapshot.tasks.filter((task: AgentTaskStepItem): boolean => {
    if (!openTask(task)) return false;
    if (task.updatedAtMs <= 0 || nowMs <= 0) return true;
    const maxAge = task.status === 'in_progress' && !activeRun ? 6 * 3600_000 : 24 * 3600_000;
    return nowMs - task.updatedAtMs <= maxAge;
  }).sort((left: AgentTaskStepItem, right: AgentTaskStepItem): number => {
    const rankDiff = taskStatusRank(left.status) - taskStatusRank(right.status);
    return rankDiff !== 0 ? rankDiff : right.updatedAtMs - left.updatedAtMs;
  });
}

export function computeTaskCapsuleSummary(
  snapshot: AgentTaskProgressSnapshot | null,
  nowMs: number = Date.now(),
  isZh: boolean = true
): TaskCapsuleSummary {
  const current = filterCurrentAgentTasks(snapshot, nowMs);
  const visibleWorkers = snapshot ? snapshot.workers.filter(runningVisible).length : 0;
  const anyRunningWorker = snapshot ? snapshot.workers.some(running) : false;
  const fresh = snapshot !== null && (current.length > 0 || anyRunningWorker || snapshot.isRunning) &&
    current.length === snapshot.tasks.filter(openTask).length;
  const progress = fresh && snapshot ? snapshot.activeProgress : null;
  const task = current.find((step: AgentTaskStepItem): boolean => step.status === 'in_progress') ?? current[0];
  const total = progress ? progress.total : current.length;
  const done = progress ? progress.done : 0;
  const cleanedSummary = progress ? stripToolCallSummarySuffix(progress.summary, isZh) : '';
  const headline = cleanedSummary.length > 0 ? cleanedSummary : (task ? stripInlineMarkdown(task.title) : '');
  const blockedCount = progress?.blocked ?? current.filter((step: AgentTaskStepItem): boolean => step.status === 'for_review').length;
  const runningWorkers = Math.max(visibleWorkers, progress?.runningWorkers ?? 0);
  const result: TaskCapsuleSummary = {
    visible: current.length > 0 || runningWorkers > 0 || blockedCount > 0 || (progress !== null && progress.total > 0),
    ratioText: total > 0 ? `${done}/${total}` : '',
    headline: headline,
    phase: progress?.phase ?? '',
    openCount: progress?.open ?? current.length,
    doneCount: done,
    totalCount: total,
    blockedCount: blockedCount,
    runningWorkerCount: runningWorkers
  };
  return result;
}

export function runStepsDone(run: AgentRun): number {
  return run.steps.filter((step: AgentRunStep): boolean => step.status === 'completed').length;
}

/**
 * What a run may be called on screen: the user's own message or the routine's name. A run the Host
 * started itself (`other`: proactive check-ins, background-task callbacks) has only an internal
 * prompt for a title, so it gets none.
 */
export function runDisplayTitle(run: AgentRun | null): string {
  if (run === null || run.source === 'other') {
    return '';
  }
  return stripInlineMarkdown(run.title.length > 0 ? run.title : run.routineName).trim();
}

/**
 * The run's to-do: its plan when the model kept one (UpdatePlan), else the tracked tasks of the batch
 * (`runTasks`). Canceled tasks are left out; for_review counts as still in progress.
 */
export function runTodoSteps(snapshot: AgentTaskProgressSnapshot | null): Array<AgentRunStep> {
  const run = snapshot?.run ?? null;
  if (run !== null && run.steps.length > 0) {
    return run.steps;
  }
  const out: Array<AgentRunStep> = [];
  for (const task of (snapshot?.runTasks ?? [])) {
    if (task.status === 'canceled') {
      continue;
    }
    const status = task.status === 'done' ? 'completed' : (task.status === 'queued' ? 'pending' : 'in_progress');
    const step: AgentRunStep = { title: task.title.length > 0 ? task.title : task.key, status: status };
    out.push(step);
  }
  return out;
}

/**
 * Capsule for a Host that reports runs: steps, counts and state come from the run as the Host
 * recorded it, nothing is inferred. `showEnded` is the caller's call on whether a just-ended run
 * is still worth showing (the Store keeps that window on the device clock).
 * Phases: working | background | blocked (waiting for the user) | done | incomplete | interrupted | failed.
 */
export function computeRunCapsuleSummary(
  snapshot: AgentTaskProgressSnapshot | null,
  showEnded: boolean,
  isZh: boolean = true
): TaskCapsuleSummary {
  const run = snapshot?.run ?? null;
  const steps = runTodoSteps(snapshot);
  const total = steps.length;
  const done = steps.filter((step: AgentRunStep): boolean => step.status === 'completed').length;
  const runningWorkers = snapshot ? snapshot.workers.filter(runningVisible).length : 0;
  let phase = '';
  let headline = '';
  if (run !== null && run.state === 'running') {
    phase = 'working';
    const current = steps.find((step: AgentRunStep): boolean => step.status === 'in_progress');
    if (current !== undefined) {
      headline = stripInlineMarkdown(current.title);
    } else if (total === 0 && snapshot !== null && snapshot.activeProgress !== null) {
      headline = stripToolCallSummarySuffix(snapshot.activeProgress.summary, isZh);
    }
  } else if (run !== null && run.state === 'background') {
    phase = 'background';
  } else if (run !== null && run.state === 'needs_input') {
    phase = 'blocked';
  } else if (run !== null && showEnded) {
    phase = run.outcome === 'completed' || run.outcome.length === 0 ? 'done' : run.outcome;
  }
  const visible = run !== null && phase.length > 0 && !(run.source === 'other' && total === 0);
  const result: TaskCapsuleSummary = {
    visible: visible,
    ratioText: visible && total > 0 ? `${done}/${total}` : '',
    headline: visible ? headline : '',
    phase: visible ? phase : '',
    openCount: visible ? total - done : 0,
    doneCount: visible ? done : 0,
    totalCount: visible ? total : 0,
    blockedCount: visible && phase === 'blocked' ? 1 : 0,
    runningWorkerCount: visible ? runningWorkers : 0,
    source: run !== null ? run.source : ''
  };
  return result;
}
