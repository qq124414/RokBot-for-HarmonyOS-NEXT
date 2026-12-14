import { randomBytes } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { makeLocalHarnessTool } from './local-state-tools.mjs';

/**
 * Runs and plans (.agents/designs/run-plan-design.md).
 *
 * A run is the work one trigger causes (a user message, a routine, anything else). It can span
 * several turns: a form answer or a background-result wake continues the run it belongs to.
 * A plan is that run's step list, replaced whole by the model through UpdatePlan and sealed
 * when the run ends. State changes come only from definite signals: turn start/end, abort,
 * a thrown turn, a card raised in the turn, and whether background work is still live.
 * Nothing here infers progress from text, and nothing here touches tracked tasks.
 */

const RUNS_FILE = 'runs.json';
const KEEP_ENDED = 50;
const RECENT_DEFAULT = 20;
const MAX_STEPS = 12;
const MAX_STEP_TITLE = 80;
const MAX_RUN_TITLE = 60;
export const PLAN_STEP_STATUSES = ['pending', 'in_progress', 'completed'];

/** Turns that continue the run they answer instead of starting one. */
const CONTINUING_SOURCES = new Set(['user-form', 'secret-request', 'follow-up-check']);
const USER_SOURCES = new Set(['', 'turn', 'user-send']);
const AUTOMATION_PROMPT_RE = /^\[automation:([^:\]\s]+):([^\]\s]+)\]\s*/;

function taskStampMs(task) {
  return Number(task?.updatedAtMs || task?.createdAtMs || 0);
}

/**
 * The tracked tasks of the batch in hand, in file order, finished ones included so a client can show
 * them checked off instead of dropping them: the current open tasks plus the tasks closed since the
 * batch began (the earliest current task's creation, or the current run's start if that is earlier).
 */
export function selectRunTasks(tasks = [], currentTasks = [], run = null) {
  const list = Array.isArray(tasks) ? tasks : [];
  const open = new Set(currentTasks);
  const starts = currentTasks.map((t) => Number(t?.createdAtMs || 0)).filter((v) => v > 0);
  if (Number(run?.startedAtMs) > 0) starts.push(Number(run.startedAtMs));
  const since = starts.length ? Math.min(...starts) : Infinity;
  return list.filter((t) => t && (open.has(t) ||
    ((t.status === 'done' || t.status === 'canceled') && taskStampMs(t) >= since))).slice(-30);
}

/**
 * A run's to-do as plan steps, from the tracked tasks it worked on (created or updated since it
 * began): its batch with finished ones checked off. A run that touched no task has none.
 */
export function runTodoFromTasks(tasks = [], run = null, nowMs = Date.now(), selectCurrentTasks = null) {
  const list = Array.isArray(tasks) ? tasks : [];
  const startedAtMs = Number(run?.startedAtMs) || 0;
  if (startedAtMs <= 0 || !list.some((t) => t && taskStampMs(t) >= startedAtMs)) return [];
  const currentTasks = typeof selectCurrentTasks === 'function'
    ? selectCurrentTasks(list, { nowMs })
    : list.filter((t) => t && t.status !== 'done' && t.status !== 'canceled');
  return selectRunTasks(list, currentTasks, run)
    .filter((t) => t.status !== 'canceled')
    .map((t) => ({
      title: String(t.title || t.key || ''),
      status: t.status === 'done' ? 'completed' : (t.status === 'queued' ? 'pending' : 'in_progress'),
    }));
}

/**
 * 'user' | 'routine' | 'other', or null for a turn that continues the current run.
 * Background wakes (runBackgroundWake: completion, revival, notices, task-progress-nudge) are
 * hidden and carry no requestSource; proactive check-ins say 'proactive' and start their own.
 */
export function runSourceOf(options = {}, { group = false } = {}) {
  const requestSource = typeof options?.requestSource === 'string' ? options.requestSource : '';
  if (options?.inAutomationRun === true || requestSource.startsWith('automation')) return 'routine';
  if (CONTINUING_SOURCES.has(requestSource)) return null;
  if (options?.hidden === true && !requestSource) return null;
  if (group) return 'other';
  if (options?.hidden !== true && USER_SOURCES.has(requestSource)) return 'user';
  return 'other';
}

function clip(text, max) {
  const line = String(text ?? '').split('\n').map((s) => s.trim()).find(Boolean) ?? '';
  return line.length > max ? `${line.slice(0, max - 1)}…` : line;
}

function newRunId(nowMs) {
  return `run_${nowMs.toString(36)}_${randomBytes(3).toString('hex')}`;
}

function planCounts(plan) {
  const steps = plan?.steps ?? [];
  return { done: steps.filter((s) => s.status === 'completed').length, total: steps.length };
}

/** Public copy of a run; the ledger's own bookkeeping stays inside. */
function publicRun(run) {
  if (!run) return null;
  const out = {
    runId: run.runId,
    source: run.source,
    ...(run.routineId ? { routineId: run.routineId } : {}),
    ...(run.routineName ? { routineName: run.routineName } : {}),
    title: run.title,
    startedAtMs: run.startedAtMs,
    ...(run.endedAtMs ? { endedAtMs: run.endedAtMs } : {}),
    state: run.state,
    ...(run.outcome ? { outcome: run.outcome } : {}),
  };
  if (run.plan) {
    out.plan = { steps: run.plan.steps.map((s) => ({ title: s.title, status: s.status })), updatedAtMs: run.plan.updatedAtMs };
  }
  return out;
}

/** Validates an UpdatePlan step list; returns { steps } or { error }. */
export function validatePlanSteps(raw) {
  if (!Array.isArray(raw) || raw.length === 0) return { error: 'steps must be a non-empty list' };
  if (raw.length > MAX_STEPS) return { error: `at most ${MAX_STEPS} steps` };
  const steps = [];
  for (const [i, item] of raw.entries()) {
    const title = clip(item?.title, MAX_STEP_TITLE);
    if (!title) return { error: `step ${i + 1} has no title` };
    if (!PLAN_STEP_STATUSES.includes(item?.status)) return { error: `step ${i + 1} status must be one of ${PLAN_STEP_STATUSES.join(', ')}` };
    steps.push({ title, status: item.status });
  }
  if (steps.filter((s) => s.status === 'in_progress').length > 1) return { error: 'only one step can be in_progress' };
  return { steps };
}

export function createRunLedger({
  resolveAgentDir = () => null,
  getLiveWork = () => [],
  onChange = () => {},
  now = () => Date.now(),
  getRunTodo = () => [],
} = {}) {
  /** agentId -> { open: run|null, ended: run[] (oldest first), loaded: boolean } */
  const byAgent = new Map();

  function stateOf(agentId) {
    let entry = byAgent.get(agentId);
    if (!entry) {
      entry = { open: null, ended: [], loaded: false };
      byAgent.set(agentId, entry);
    }
    if (!entry.loaded) {
      entry.loaded = true;
      const dir = resolveAgentDir(agentId);
      if (dir) {
        try {
          const file = join(dir, RUNS_FILE);
          if (existsSync(file)) {
            const data = JSON.parse(readFileSync(file, 'utf8'));
            if (Array.isArray(data?.runs)) entry.ended = data.runs.filter((r) => r && r.runId && r.state === 'ended').slice(-KEEP_ENDED);
          }
        } catch {}
      }
    }
    return entry;
  }

  function persist(agentId, entry) {
    const dir = resolveAgentDir(agentId);
    if (!dir) return;
    try {
      mkdirSync(dir, { recursive: true });
      const file = join(dir, RUNS_FILE);
      const tmp = `${file}.tmp`;
      writeFileSync(tmp, `${JSON.stringify({ version: 1, runs: entry.ended }, null, 2)}\n`, { mode: 0o600 });
      renameSync(tmp, file);
    } catch (error) {
      console.warn('[run-ledger] could not save runs:', error?.code ?? error?.name);
    }
  }

  const hasLiveWork = (agentId) => (getLiveWork(agentId) ?? []).some((w) => w && w.status === 'running' && w.kind !== 'turn');

  function seal(agentId, entry, outcome) {
    const run = entry.open;
    if (!run) return;
    if (!run.plan) {
      // No UpdatePlan: the run's record keeps the tracked tasks it worked on, as the client showed them.
      let todo = [];
      try { todo = getRunTodo(agentId, publicRun(run)) ?? []; } catch { todo = []; }
      const steps = todo.map((s) => ({ title: clip(s?.title, MAX_STEP_TITLE), status: s?.status }))
        .filter((s) => s.title && PLAN_STEP_STATUSES.includes(s.status));
      if (steps.length > 0) run.plan = { steps, updatedAtMs: now() };
    }
    const { done, total } = planCounts(run.plan);
    run.state = 'ended';
    run.endedAtMs = now();
    run.outcome = outcome ?? (done < total ? 'incomplete' : 'completed');
    delete run.turns;
    delete run.cardRaised;
    entry.open = null;
    entry.ended = [...entry.ended, run].slice(-KEEP_ENDED);
    persist(agentId, entry);
  }

  /**
   * A turn starts. Returns the run it belongs to. `prompt`/`userText` give the title, `options`
   * are the runner.run options (requestSource, hidden, inAutomationRun, automationId, automationName).
   */
  function beginTurn(agentId, { options = {}, prompt = '', userText = '', group = false } = {}) {
    if (!agentId) return null;
    const entry = stateOf(agentId);
    const source = runSourceOf(options, { group });
    if (source === null && entry.open) {
      const run = entry.open;
      run.turns = (run.turns ?? 0) + 1;
      run.cardRaised = false;
      run.state = 'running';
      onChange(agentId);
      return publicRun(run);
    }
    if (entry.open) seal(agentId, entry);
    const startedAtMs = now();
    const promptText = typeof prompt === 'string' ? prompt : '';
    const automation = AUTOMATION_PROMPT_RE.exec(promptText);
    const resolvedSource = source ?? 'other';
    const run = {
      runId: resolvedSource === 'routine' && automation ? automation[2] : newRunId(startedAtMs),
      source: resolvedSource,
      title: '',
      startedAtMs,
      state: 'running',
      turns: 1,
      cardRaised: false,
    };
    if (resolvedSource === 'routine') {
      const routineId = options.automationId ?? automation?.[1];
      if (routineId) run.routineId = String(routineId);
      if (options.automationName) run.routineName = clip(options.automationName, MAX_RUN_TITLE);
      run.title = run.routineName ?? clip(promptText.replace(AUTOMATION_PROMPT_RE, ''), MAX_RUN_TITLE);
    } else {
      run.title = clip(userText || promptText.replace(/^\[[^\]]*\]\s*/, ''), MAX_RUN_TITLE);
    }
    entry.open = run;
    onChange(agentId);
    return publicRun(run);
  }

  /** The bridge saw this turn put a card (form, widget, secret request, approval) in front of the user. */
  function noteCard(agentId) {
    const run = byAgent.get(agentId)?.open;
    if (run) run.cardRaised = true;
  }

  /**
   * A turn ended. `runId`: what beginTurn returned (a turn whose run was already sealed by a newer
   * run changes nothing). `aborted`: the user stopped it; `failed`: it threw; `awaitingUser`: the
   * kernel is waiting on a selection.
   */
  function endTurn(agentId, { runId, aborted = false, failed = false, awaitingUser = false } = {}) {
    const entry = byAgent.get(agentId);
    const run = entry?.open;
    if (!run || (runId && run.runId !== runId)) return null;
    run.turns = Math.max(0, (run.turns ?? 1) - 1);
    if (run.turns > 0) return publicRun(run);
    if (failed) seal(agentId, entry, 'failed');
    else if (aborted) seal(agentId, entry, 'interrupted');
    else if (awaitingUser || run.cardRaised) run.state = 'needs_input';
    else if (hasLiveWork(agentId)) run.state = 'background';
    else seal(agentId, entry);
    onChange(agentId);
    return publicRun(entry.open ?? entry.ended.at(-1));
  }

  /** Background work changed: a run waiting only on it ends once nothing is live and no turn runs. */
  function onWorkChanged(agentId) {
    const entry = byAgent.get(agentId);
    const run = entry?.open;
    if (!run || run.state !== 'background' || (run.turns ?? 0) > 0 || hasLiveWork(agentId)) return;
    seal(agentId, entry);
    onChange(agentId);
  }

  function updatePlan(agentId, rawSteps) {
    const run = byAgent.get(agentId)?.open;
    if (!run) return { ok: false, error: 'no active run' };
    const checked = validatePlanSteps(rawSteps);
    if (checked.error) return { ok: false, error: checked.error };
    run.plan = { steps: checked.steps, updatedAtMs: now() };
    onChange(agentId);
    return { ok: true, ...planCounts(run.plan) };
  }

  /** The open run, or else the latest ended one. */
  function current(agentId) {
    if (!agentId) return null;
    const entry = stateOf(agentId);
    return publicRun(entry.open ?? entry.ended.at(-1) ?? null);
  }

  /** Ended runs, newest first. */
  function recent(agentId, limit = RECENT_DEFAULT) {
    if (!agentId) return [];
    const entry = stateOf(agentId);
    return entry.ended.slice(-Math.max(0, limit)).reverse().map(publicRun);
  }

  return { beginTurn, endTurn, noteCard, onWorkChanged, updatePlan, current, recent };
}

/** Overview form: no step list, counts instead. */
export function summarizeRun(run) {
  if (!run) return null;
  const { plan, ...rest } = run;
  if (!plan) return rest;
  const { done, total } = planCounts(plan);
  const active = plan.steps.find((s) => s.status === 'in_progress');
  return { ...rest, planDone: done, planTotal: total, ...(active ? { planCurrent: active.title } : {}) };
}

/**
 * Wraps an unmodified upstream TaskProgressHub with run-ledger tracking, `runTasks`,
 * optional `recentRuns`, tool-call activity filtering, card signaling, and SSE snapshot enrichment.
 */
export function attachRunLedger(hub, {
  tm,
  resolveAgentDir,
  now = () => Date.now(),
  readTrackedTasksFile,
  selectCurrentTasks,
}) {
  const runs = createRunLedger({
    resolveAgentDir,
    getLiveWork: (agentId) => tm?.rokbotBackgroundRecovery?.getLiveWork?.(agentId) ?? [],
    onChange: (agentId) => hub.invalidateAndEmit?.(agentId),
    now,
    getRunTodo: (agentId, run) => runTodoFromTasks(
      readTrackedTasksFile(resolveAgentDir(agentId)).tasks,
      run,
      now(),
      selectCurrentTasks,
    ),
  });

  const unsubWork = tm?.rokbotBackgroundRecovery?.subscribe?.((agentId) => {
    runs.onWorkChanged(agentId);
  });

  const enrichSnapshot = (snap, { history = false } = {}) => {
    if (!snap || typeof snap !== 'object') return snap;
    const agentId = snap.agentId;
    const run = runs.current(agentId);
    const tracked = readTrackedTasksFile(resolveAgentDir(agentId));
    return {
      ...snap,
      run,
      runTasks: selectRunTasks(tracked.tasks, snap.tasks ?? [], run),
      ...(history ? { recentRuns: runs.recent(agentId) } : {}),
    };
  };

  const origGetSnapshot = hub.getSnapshot;
  const origGetOverview = hub.getOverview;
  const origSubscribe = hub.subscribe;
  const origNoteActivity = hub.noteActivity;
  const origReconcileStoppedTurn = hub.reconcileStoppedTurn;
  const origMutateTask = hub.mutateTask;
  const origNudge = hub.nudge;
  const origDispose = hub.dispose;
  const suppressedStopDepth = new Map();
  runs.enterManagedTurn = (agentId) => {
    if (!agentId) return;
    suppressedStopDepth.set(agentId, (suppressedStopDepth.get(agentId) ?? 0) + 1);
  };
  runs.leaveManagedTurn = (agentId) => {
    if (!agentId) return;
    const next = (suppressedStopDepth.get(agentId) ?? 0) - 1;
    if (next > 0) suppressedStopDepth.set(agentId, next);
    else suppressedStopDepth.delete(agentId);
  };

  return {
    ...hub,
    runs,
    getSnapshot(agentId, { history = false } = {}) {
      return enrichSnapshot(origGetSnapshot(agentId), { history });
    },
    getOverview(agentIds = null) {
      return origGetOverview(agentIds).map((item) => ({
        ...item,
        run: summarizeRun(runs.current(item.agentId)),
      }));
    },
    subscribe(listener) {
      if (typeof listener !== 'function') return () => {};
      return origSubscribe((frame) => {
        if (frame?.type === 'snapshot' && frame.snapshot?.agentId) {
          listener({ ...frame, snapshot: enrichSnapshot(frame.snapshot) });
        } else {
          listener(frame);
        }
      });
    },
    noteActivity(agentId, event = {}) {
      if (event?.kind === 'form' || event?.kind === 'approval') {
        runs.noteCard(agentId);
      }
      if (event?.kind === 'tool') return;
      return origNoteActivity(agentId, event);
    },
    reconcileStoppedTurn(agentId, opts) {
      if ((suppressedStopDepth.get(agentId) ?? 0) > 0) return { changed: false };
      return origReconcileStoppedTurn ? origReconcileStoppedTurn(agentId, opts) : { changed: false };
    },
    mutateTask(agentId, payload) {
      const res = origMutateTask(agentId, payload);
      return res?.snapshot ? { ...res, snapshot: enrichSnapshot(res.snapshot) } : res;
    },
    async nudge(agentId, opts = {}) {
      const openRun = runs.current(agentId);
      const steps = openRun && openRun.state !== 'ended' ? (openRun.plan?.steps ?? []) : [];
      let nextOpts = opts;
      if (steps.length > 0 && opts?.kind !== 'cancel_worker') {
        const planSummary = steps.map((s, i) => `${i + 1}. [${s.status}] ${s.title}`).join('\n');
        const note = String(opts?.message ?? '').trim();
        nextOpts = { ...opts, message: [note, `Current plan:\n${planSummary}`].filter(Boolean).join('\n\n') };
      }
      const res = await origNudge(agentId, nextOpts);
      return res?.snapshot ? { ...res, snapshot: enrichSnapshot(res.snapshot) } : res;
    },
    dispose() {
      try { unsubWork?.(); } catch {}
      return origDispose();
    },
  };
}

/**
 * Wraps `runner.run` in `local-harness-bridge.mjs` with a single 1-line call so turn start/end
 * events feed `tm.rokbotTaskProgress.runs` across both `ab488ba` and latest upstream `f998b54`.
 */
export function wrapRunnerForRuns(runner, { agentId, tm, readUserText, isGroupTurn }) {
  if (!runner || typeof runner.run !== 'function') return runner;
  const origRun = runner.run.bind(runner);
  runner.run = async (prompt, options, ...rest) => {
    const typedText = typeof readUserText === 'function' ? readUserText(prompt, options) : null;
    const userText = typeof typedText === 'string'
      ? typedText
      : (typeof prompt === 'string' ? prompt : '');
    let result;
    let threw = false;
    let stopped = false;
    const runsApi = tm.rokbotTaskProgress?.runs;
    const run = runsApi?.beginTurn?.(agentId, {
      options,
      prompt,
      userText,
      group: typeof isGroupTurn === 'function' ? Boolean(isGroupTurn()) : false,
    });
    runsApi?.enterManagedTurn?.(agentId);
    tm.rokbotTaskProgress?.invalidateAndEmit?.(agentId);
    try {
      result = await origRun(prompt, options, ...rest);
      return result;
    } catch (error) {
      threw = true;
      stopped = error?.name === 'AbortError';
      throw error;
    } finally {
      runsApi?.leaveManagedTurn?.(agentId);
      runsApi?.endTurn?.(agentId, {
        runId: run?.runId,
        failed: threw && !stopped,
        aborted: stopped || Boolean(result?.aborted || result?.pausedForUpgrade),
        awaitingUser: Boolean(result?.awaitingUserSelection),
      });
      tm.rokbotTaskProgress?.invalidateAndEmit?.(agentId);
    }
  };
  return runner;
}

export function createUpdatePlanTool(library, { agentId, ledger }) {
  return makeLocalHarnessTool(library, {
    name: 'UpdatePlan',
    description: 'Record the step plan for the work you are doing right now so the user can follow progress. Send the COMPLETE list every time; it replaces the previous one. Use it for work with 3 or more distinct steps; skip it for quick answers. Keep exactly one step in_progress while working and mark a step completed as soon as it is actually done. The plan covers the current run only; use tracked tasks for work that must continue in later runs.',
    schema: {
      type: 'object',
      additionalProperties: false,
      required: ['steps'],
      properties: {
        steps: {
          type: 'array',
          minItems: 1,
          maxItems: MAX_STEPS,
          items: {
            type: 'object',
            additionalProperties: false,
            required: ['title', 'status'],
            properties: {
              title: { type: 'string', maxLength: MAX_STEP_TITLE },
              status: { type: 'string', enum: PLAN_STEP_STATUSES },
            },
          },
        },
      },
    },
    run: async (args) => {
      const result = ledger?.updatePlan?.(agentId, args?.steps);
      if (!result) return 'Plan rejected: progress tracking is unavailable.';
      if (!result.ok) return `Plan rejected: ${result.error}. The previous plan is unchanged.`;
      return `Plan updated (${result.done}/${result.total} completed).`;
    },
  });
}
