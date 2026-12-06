import { i18n } from '@kit.LocalizationKit';
import { RokUiStateV2 } from '../state/RokUiStateV2';
import { RokResources } from './RokResources';

export class RokLocaleManager {
  static setLanguageMode(mode: string): void {
    if (mode !== 'zh' && mode !== 'en' && mode !== 'system') {
      return;
    }
    const ui = RokUiStateV2.connect();
    if (ui.appLanguage !== mode) {
      ui.appLanguage = mode;
    }
    try {
      const preferred = mode === 'zh' ? 'zh-Hans' : (mode === 'en' ? 'en-Latn-US' : 'default');
      i18n.System.setAppPreferredLanguage(preferred);
    } catch {}
  }

  static getLanguageMode(): string {
    const mode = RokUiStateV2.connect().appLanguage;
    return (mode === 'zh' || mode === 'en' || mode === 'system') ? mode : 'system';
  }

  static isChinese(): boolean {
    const ui = RokUiStateV2.connect();
    const activeMode = RokLocaleManager.getLanguageMode();
    if (activeMode === 'zh') {
      return true;
    }
    if (activeMode === 'en') {
      return false;
    }
    const sysHint = ui.systemLanguage.toLowerCase();
    if (sysHint.length > 0) {
      return sysHint.startsWith('zh');
    }
    try {
      return i18n.System.getSystemLanguage().toLowerCase().startsWith('zh');
    } catch {
      return true;
    }
  }
}

const textCache: Map<string, string> = new Map<string, string>();
let textCacheRev: number = 0;

/**
 * The text of a string resource in the app language (Chinese or English, by the user's setting or
 * else the system), with %s / %d arguments filled in. Reading it in build() follows language changes.
 */
export function RBL(text: Resource, ...args: Array<string | number>): string {
  const chinese = RokLocaleManager.isChinese();
  const rev = RokUiStateV2.connect().resourceRev;
  if (rev !== textCacheRev) {
    textCache.clear();
    textCacheRev = rev;
  }
  const key = String(text.id) + (chinese ? ':zh' : ':en');
  if (args.length === 0) {
    const cached = textCache.get(key);
    if (cached !== undefined) {
      return cached;
    }
  }
  let value: string = '';
  try {
    value = RokResources.forLocale(chinese ? 'zh-Hans-CN' : 'en-Latn-US').getStringSync(text.id, ...args);
  } catch {
    try {
      value = RokResources.current().getStringSync(text.id, ...args);
    } catch {
      return '';
    }
  }
  if (args.length === 0) {
    textCache.set(key, value);
  }
  return value;
}

const zhTimeFmt = new Intl.DateTimeFormat('zh-CN', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });
const zhWeekdayFmt = new Intl.DateTimeFormat('zh-CN', { weekday: 'short' });
const enWeekdayFmt = new Intl.DateTimeFormat('en-US', { weekday: 'short' });
const zhMonthDayFmt = new Intl.DateTimeFormat('zh-CN', { month: 'short', day: 'numeric' });
const enMonthDayFmt = new Intl.DateTimeFormat('en-US', { month: 'numeric', day: 'numeric' });
const zhFullDateFmt = new Intl.DateTimeFormat('zh-CN', { year: 'numeric', month: 'numeric', day: 'numeric' });
const enFullDateFmt = new Intl.DateTimeFormat('en-US', { year: 'numeric', month: 'numeric', day: 'numeric' });
const zhRelativeDayFmt = new Intl.RelativeTimeFormat('zh-CN', { numeric: 'auto' });
const enRelativeDayFmt = new Intl.RelativeTimeFormat('en-US', { numeric: 'auto' });
const compactTokenFmt = new Intl.NumberFormat('en-US', {
  notation: 'compact',
  maximumFractionDigits: 2
});
const oneDecimalFmt = new Intl.NumberFormat('en-US', {
  minimumFractionDigits: 1,
  maximumFractionDigits: 1,
  useGrouping: false
});
const twoDecimalFmt = new Intl.NumberFormat('en-US', {
  minimumFractionDigits: 2,
  maximumFractionDigits: 2,
  useGrouping: false
});

export function formatActivityTime(timestampMs: number): string {
  if (timestampMs <= 0) {
    return '';
  }
  const target = new Date(timestampMs);
  const now = new Date();
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const targetStart = new Date(target.getFullYear(), target.getMonth(), target.getDate()).getTime();
  const diffDays = Math.round((todayStart - targetStart) / 86400000);
  const isZh = RokLocaleManager.isChinese();
  if (diffDays <= 0) {
    return zhTimeFmt.format(target);
  }
  if (diffDays === 1) {
    try {
      const rel = (isZh ? zhRelativeDayFmt : enRelativeDayFmt).format(-1, 'day');
      if (rel.length > 0) {
        return isZh ? rel : (rel.charAt(0).toUpperCase() + rel.slice(1));
      }
    } catch {}
    return RBL($r('app.string.yesterday'));
  }
  if (diffDays < 7) {
    return (isZh ? zhWeekdayFmt : enWeekdayFmt).format(target);
  }
  if (target.getFullYear() === now.getFullYear()) {
    return (isZh ? zhMonthDayFmt : enMonthDayFmt).format(target);
  }
  return (isZh ? zhFullDateFmt : enFullDateFmt).format(target);
}

export function formatShortTime(timestampMs: number): string {
  if (timestampMs <= 0) {
    return '';
  }
  const target = new Date(timestampMs);
  const now = new Date();
  const timePart = zhTimeFmt.format(target);
  if (
    target.getFullYear() === now.getFullYear() &&
    target.getMonth() === now.getMonth() &&
    target.getDate() === now.getDate()
  ) {
    return timePart;
  }
  const isZh = RokLocaleManager.isChinese();
  if (target.getFullYear() === now.getFullYear()) {
    return (isZh ? zhMonthDayFmt : enMonthDayFmt).format(target) + ' ' + timePart;
  }
  return (isZh ? zhFullDateFmt : enFullDateFmt).format(target);
}

export function formatBytes(bytes: number): string {
  if (bytes <= 0) {
    return '0 B';
  }
  const fromByte: i18n.UnitInfo = { unit: 'byte', measureSystem: 'SI' };
  if (bytes < 1024) {
    try {
      const converted = i18n.I18NUtil.unitConvert(fromByte, fromByte, Math.round(bytes), 'en-US', 'short');
      if (converted.length > 0) {
        return converted.replace(/byte/i, 'B');
      }
    } catch {}
    return String(Math.round(bytes)) + ' B';
  }
  if (bytes < 1024 * 1024) {
    return oneDecimalFmt.format(bytes / 1024) + ' KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return oneDecimalFmt.format(bytes / (1024 * 1024)) + ' MB';
  }
  return twoDecimalFmt.format(bytes / (1024 * 1024 * 1024)) + ' GB';
}

export function formatCompactTokens(tokens: number): string {
  const safe = Math.max(0, Math.round(tokens));
  if (safe < 1000) {
    return String(safe);
  }
  try {
    const formatted = compactTokenFmt.format(safe);
    if (formatted.length > 0) {
      return formatted;
    }
  } catch {}
  if (safe < 1000000) {
    return oneDecimalFmt.format(safe / 1000) + 'K';
  }
  return twoDecimalFmt.format(safe / 1000000) + 'M';
}
