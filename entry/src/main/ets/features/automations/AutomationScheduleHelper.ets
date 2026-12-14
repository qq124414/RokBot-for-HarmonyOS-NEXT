// Pure strict-ArkTS schedule parser, validator, humanizer, and next-run estimator for per-Bot Routines.

import { AgentAutomationItem } from '@rokbot/core';

export interface ScheduleEditorPreset {
  mode: string; // 'daily' | 'weekly' | 'interval' | 'cron' | 'webhook'
  hour: number;
  minute: number;
  weekdays: Array<number>; // 1=Mon .. 6=Sat, 0=Sun
  intervalCode: string; // '15m' | '30m' | '1h' | '2h' | '6h' | '12h'
  rawCron: string;
}

export interface WeekdayChipItem {
  day: number;
  zh: string;
  en: string;
}

export interface IntervalPresetItem {
  code: string;
  cron: string;
  zh: string;
  en: string;
}

export const WEEKDAY_CHIPS: Array<WeekdayChipItem> = [
  { day: 1, zh: '一', en: 'Mon' },
  { day: 2, zh: '二', en: 'Tue' },
  { day: 3, zh: '三', en: 'Wed' },
  { day: 4, zh: '四', en: 'Thu' },
  { day: 5, zh: '五', en: 'Fri' },
  { day: 6, zh: '六', en: 'Sat' },
  { day: 0, zh: '日', en: 'Sun' }
];

export const INTERVAL_PRESETS: Array<IntervalPresetItem> = [
  { code: '15m', cron: '*/15 * * * *', zh: '每 15 分钟', en: 'Every 15 min' },
  { code: '30m', cron: '*/30 * * * *', zh: '每 30 分钟', en: 'Every 30 min' },
  { code: '1h', cron: '0 * * * *', zh: '每 1 小时', en: 'Every 1 hr' },
  { code: '2h', cron: '0 */2 * * *', zh: '每 2 小时', en: 'Every 2 hr' },
  { code: '6h', cron: '0 */6 * * *', zh: '每 6 小时', en: 'Every 6 hr' },
  { code: '12h', cron: '0 */12 * * *', zh: '每 12 小时', en: 'Every 12 hr' }
];

function padTwo(n: number): string {
  const clean = Math.max(0, Math.floor(n));
  return clean < 10 ? '0' + String(clean) : String(clean);
}

function parseFieldSet(expr: string, min: number, max: number, foldSevenToZero: boolean): Set<number> | null {
  const result = new Set<number>();
  const parts = expr.split(',');
  if (parts.length === 0) {
    return null;
  }
  for (let i = 0; i < parts.length; i++) {
    const rawPart = parts[i].trim();
    if (rawPart.length === 0) {
      return null;
    }
    const slashParts = rawPart.split('/');
    if (slashParts.length > 2) {
      return null;
    }
    let step = 1;
    if (slashParts.length === 2) {
      if (!/^\d+$/.test(slashParts[1])) {
        return null;
      }
      step = Number(slashParts[1]);
      if (!Number.isInteger(step) || step <= 0) {
        return null;
      }
    }
    const rangeExpr = slashParts[0];
    let start = min;
    let end = max;
    if (rangeExpr === '*') {
      start = min;
      end = max;
    } else if (rangeExpr.indexOf('-') >= 0) {
      const bounds = rangeExpr.split('-');
      if (bounds.length !== 2 || !/^\d+$/.test(bounds[0]) || !/^\d+$/.test(bounds[1])) {
        return null;
      }
      start = Number(bounds[0]);
      end = Number(bounds[1]);
      if (!Number.isInteger(start) || !Number.isInteger(end) || start > end) {
        return null;
      }
    } else {
      if (!/^\d+$/.test(rangeExpr)) {
        return null;
      }
      start = Number(rangeExpr);
      end = slashParts.length === 2 ? max : start;
    }
    if (start < min || end > max) {
      return null;
    }
    for (let v = start; v <= end; v += step) {
      result.add(foldSevenToZero && v === 7 ? 0 : v);
    }
  }
  return result.size > 0 ? result : null;
}

interface ParsedFiveFieldCron {
  minutes: Set<number>;
  hours: Set<number>;
  days: Set<number>;
  months: Set<number>;
  weekdays: Set<number>;
  dayWildcard: boolean;
  weekdayWildcard: boolean;
}

function parseCronInternal(cron: string): ParsedFiveFieldCron | null {
  const tokens = cron.trim().split(/\s+/);
  if (tokens.length !== 5) {
    return null;
  }
  const minutes = parseFieldSet(tokens[0], 0, 59, false);
  const hours = parseFieldSet(tokens[1], 0, 23, false);
  const days = parseFieldSet(tokens[2], 1, 31, false);
  const months = parseFieldSet(tokens[3], 1, 12, false);
  const weekdays = parseFieldSet(tokens[4], 0, 7, true);
  if (minutes === null || hours === null || days === null || months === null || weekdays === null) {
    return null;
  }
  const parsed: ParsedFiveFieldCron = {
    minutes: minutes,
    hours: hours,
    days: days,
    months: months,
    weekdays: weekdays,
    dayWildcard: tokens[2] === '*',
    weekdayWildcard: tokens[4] === '*'
  };
  return parsed;
}

export function isValidFiveFieldCron(cron: string): boolean {
  return parseCronInternal(cron) !== null;
}

export function countActiveAutomations(items: Array<AgentAutomationItem>): number {
  let active = 0;
  for (let i = 0; i < items.length; i++) {
    if (items[i].isEnabled) {
      active += 1;
    }
  }
  return active;
}

function orderedWeekdays(daysSet: Set<number>): Array<number> {
  const order: Array<number> = [1, 2, 3, 4, 5, 6, 0];
  const out: Array<number> = [];
  for (let i = 0; i < order.length; i++) {
    if (daysSet.has(order[i])) {
      out.push(order[i]);
    }
  }
  return out;
}

export function parseScheduleToEditorPreset(triggerType: string, schedule: string): ScheduleEditorPreset {
  const clean = schedule.trim();
  const base: ScheduleEditorPreset = {
    mode: 'daily',
    hour: 9,
    minute: 0,
    weekdays: [1, 2, 3, 4, 5],
    intervalCode: '1h',
    rawCron: clean.length > 0 ? clean : '0 9 * * *'
  };
  if (triggerType === 'webhook') {
    base.mode = 'webhook';
    return base;
  }
  for (let i = 0; i < INTERVAL_PRESETS.length; i++) {
    if (INTERVAL_PRESETS[i].cron === clean) {
      base.mode = 'interval';
      base.intervalCode = INTERVAL_PRESETS[i].code;
      return base;
    }
  }
  const tokens = clean.split(/\s+/);
  if (tokens.length === 5 && /^\d+$/.test(tokens[0]) && /^\d+$/.test(tokens[1]) && tokens[2] === '*' && tokens[3] === '*') {
    const m = Number(tokens[0]);
    const h = Number(tokens[1]);
    if (m >= 0 && m <= 59 && h >= 0 && h <= 23) {
      base.hour = h;
      base.minute = m;
      if (tokens[4] === '*') {
        base.mode = 'daily';
        return base;
      }
      const dow = parseFieldSet(tokens[4], 0, 7, true);
      if (dow !== null && dow.size > 0 && dow.size < 7) {
        base.mode = 'weekly';
        base.weekdays = orderedWeekdays(dow);
        return base;
      }
      if (dow !== null && dow.size === 7) {
        base.mode = 'daily';
        return base;
      }
    }
  }
  if (clean.length > 0) {
    base.mode = 'cron';
  }
  return base;
}

export function buildCronFromPreset(
  mode: string,
  hour: number,
  minute: number,
  weekdays: Array<number>,
  intervalCode: string,
  rawCron: string
): string {
  const safeHour = Math.max(0, Math.min(23, Math.floor(hour)));
  const safeMinute = Math.max(0, Math.min(59, Math.floor(minute)));
  if (mode === 'daily') {
    return String(safeMinute) + ' ' + String(safeHour) + ' * * *';
  }
  if (mode === 'weekly') {
    const daySet = new Set<number>();
    for (let i = 0; i < weekdays.length; i++) {
      const d = weekdays[i];
      if (d >= 0 && d <= 6) {
        daySet.add(d);
      }
    }
    const sorted = orderedWeekdays(daySet);
    if (sorted.length === 0 || sorted.length === 7) {
      return String(safeMinute) + ' ' + String(safeHour) + ' * * *';
    }
    if (sorted.length === 5 && sorted[0] === 1 && sorted[1] === 2 && sorted[2] === 3 && sorted[3] === 4 && sorted[4] === 5) {
      return String(safeMinute) + ' ' + String(safeHour) + ' * * 1-5';
    }
    const labels: Array<string> = [];
    for (let i = 0; i < sorted.length; i++) {
      labels.push(String(sorted[i]));
    }
    return String(safeMinute) + ' ' + String(safeHour) + ' * * ' + labels.join(',');
  }
  if (mode === 'interval') {
    for (let i = 0; i < INTERVAL_PRESETS.length; i++) {
      if (INTERVAL_PRESETS[i].code === intervalCode) {
        return INTERVAL_PRESETS[i].cron;
      }
    }
    return '0 * * * *';
  }
  return rawCron.trim();
}

function weekdayName(day: number, isZh: boolean): string {
  for (let i = 0; i < WEEKDAY_CHIPS.length; i++) {
    if (WEEKDAY_CHIPS[i].day === day) {
      return isZh ? WEEKDAY_CHIPS[i].zh : WEEKDAY_CHIPS[i].en;
    }
  }
  return '';
}

export function formatScheduleHumanText(triggerType: string, schedule: string, isZh: boolean): string {
  if (triggerType === 'webhook') {
    return isZh ? 'Webhook 外部事件触发' : 'Webhook event trigger';
  }
  const clean = schedule.trim();
  if (clean.length === 0) {
    return isZh ? '未设置周期' : 'Unscheduled';
  }
  for (let i = 0; i < INTERVAL_PRESETS.length; i++) {
    if (INTERVAL_PRESETS[i].cron === clean) {
      return isZh ? INTERVAL_PRESETS[i].zh : INTERVAL_PRESETS[i].en;
    }
  }
  const everyMin = /^\*\/(\d+)\s+\*\s+\*\s+\*\s+\*$/.exec(clean);
  if (everyMin !== null) {
    return isZh ? ('每 ' + everyMin[1] + ' 分钟') : ('Every ' + everyMin[1] + ' min');
  }
  const everyHr = /^0\s+\*\/(\d+)\s+\*\s+\*\s+\*$/.exec(clean);
  if (everyHr !== null) {
    return isZh ? ('每 ' + everyHr[1] + ' 小时') : ('Every ' + everyHr[1] + ' hr');
  }
  const tokens = clean.split(/\s+/);
  if (tokens.length === 5 && /^\d+$/.test(tokens[0]) && /^\d+$/.test(tokens[1]) && tokens[2] === '*' && tokens[3] === '*') {
    const m = Number(tokens[0]);
    const h = Number(tokens[1]);
    if (m >= 0 && m <= 59 && h >= 0 && h <= 23) {
      const hhmm = padTwo(h) + ':' + padTwo(m);
      if (tokens[4] === '*') {
        return isZh ? ('每天 ' + hhmm) : ('Daily at ' + hhmm);
      }
      const dow = parseFieldSet(tokens[4], 0, 7, true);
      if (dow !== null) {
        const days = orderedWeekdays(dow);
        if (days.length === 7) {
          return isZh ? ('每天 ' + hhmm) : ('Daily at ' + hhmm);
        }
        if (days.length === 5 && days[0] === 1 && days[1] === 2 && days[2] === 3 && days[3] === 4 && days[4] === 5) {
          return isZh ? ('工作日 ' + hhmm) : ('Weekdays at ' + hhmm);
        }
        if (days.length === 2 && days[0] === 6 && days[1] === 0) {
          return isZh ? ('周末 ' + hhmm) : ('Weekends at ' + hhmm);
        }
        const names: Array<string> = [];
        for (let i = 0; i < days.length; i++) {
          names.push(weekdayName(days[i], isZh));
        }
        return isZh
          ? ('每周' + names.join('、') + ' ' + hhmm)
          : (names.join(', ') + ' at ' + hhmm);
      }
    }
  }
  return 'Cron · ' + clean;
}

export function estimateNextCronRunMs(cron: string, fromMs: number): number {
  const parsed = parseCronInternal(cron);
  if (parsed === null) {
    return 0;
  }
  const startMinuteMs = Math.floor(fromMs / 60000) * 60000 + 60000;
  const maxCheckMinutes = 14 * 24 * 60;
  for (let offset = 0; offset < maxCheckMinutes; offset++) {
    const candidateMs = startMinuteMs + offset * 60000;
    const d = new Date(candidateMs);
    if (!parsed.months.has(d.getMonth() + 1)) {
      continue;
    }
    if (!parsed.hours.has(d.getHours())) {
      continue;
    }
    if (!parsed.minutes.has(d.getMinutes())) {
      continue;
    }
    const domOk = parsed.days.has(d.getDate());
    const dowOk = parsed.weekdays.has(d.getDay());
    const dayMatches = (!parsed.dayWildcard && !parsed.weekdayWildcard)
      ? (domOk || dowOk)
      : (domOk && dowOk);
    if (dayMatches) {
      return candidateMs;
    }
  }
  return 0;
}

/** When an enabled timed routine runs next (0: paused, webhook, or unknown). Shared by the routine list and the task drawer. */
export function automationNextRunMs(item: AgentAutomationItem, nowMs: number): number {
  if (!item.isEnabled || item.triggerType === 'webhook') {
    return 0;
  }
  return item.nextRunAtMs > nowMs ? item.nextRunAtMs : estimateNextCronRunMs(item.schedule, nowMs);
}
