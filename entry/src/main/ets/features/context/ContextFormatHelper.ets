import { BotContextSnapshot } from '@rokbot/core';
import { formatCompactTokens, RBL } from '../../theme/RokLocalize';
import { RokBadgeTone } from '../../components/common/RokSurfaceKit';

export const CTX_COLOR_SYSTEM: string = '#6366F1';
export const CTX_COLOR_TOOLS: string = '#F59E0B';
export const CTX_COLOR_RESULTS: string = '#10B981';
export const CTX_COLOR_CHAT: string = '#3B82F6';

export function contextHealthTone(health: string): RokBadgeTone {
  if (health === 'over_threshold') return 'danger';
  if (health === 'near_threshold') return 'warning';
  if (health === 'elevated') return 'info';
  if (health === 'healthy') return 'success';
  return 'neutral';
}

export function contextHealthLabel(health: string): string {
  if (health === 'over_threshold') return RBL($r('app.string.ctx_health_over'));
  if (health === 'near_threshold') return RBL($r('app.string.ctx_health_near'));
  if (health === 'elevated') return RBL($r('app.string.ctx_health_elevated'));
  if (health === 'healthy') return RBL($r('app.string.ctx_health_healthy'));
  return RBL($r('app.string.ctx_health_unknown'));
}

export function contextSourceLabel(snap: BotContextSnapshot): string {
  if (snap.compaction.compacting) return RBL($r('app.string.ctx_compacting_btn'));
  if (snap.inFlight) return RBL($r('app.string.ctx_source_inflight'));
  if (snap.source === 'live') return RBL($r('app.string.ctx_source_live'));
  if (snap.source === 'post-compaction') return RBL($r('app.string.ctx_source_compacted'));
  if (snap.source === 'cached') return RBL($r('app.string.ctx_source_cached'));
  if (snap.source === 'transcript') return RBL($r('app.string.ctx_source_transcript'));
  return '';
}

export function contextThresholdDetail(snap: BotContextSnapshot): string {
  const c = snap.compaction;
  if (c.thresholdTokens <= 0) return '--';
  const src = c.thresholdSource === 'model' ? RBL($r('app.string.ctx_th_src_model'))
    : c.thresholdSource === 'percent' ? RBL($r('app.string.ctx_th_src_percent'))
      : c.thresholdSource === 'absolute' ? RBL($r('app.string.ctx_th_src_absolute'))
        : c.thresholdSource === 'default-90%' ? RBL($r('app.string.ctx_th_src_default'))
          : c.thresholdSource;
  const parts: Array<string> = [];
  if (c.thresholdPercentOfWindow > 0) parts.push(c.thresholdPercentOfWindow.toFixed(1) + '%');
  if (src.length > 0 && src !== 'none') parts.push(src);
  if (c.capped) parts.push(RBL($r('app.string.ctx_th_capped')));
  return formatCompactTokens(c.thresholdTokens) + (parts.length > 0 ? (' (' + parts.join(' · ') + ')') : '');
}

export function contextIdleDetail(snap: BotContextSnapshot): string {
  const ms = snap.compaction.idleMs;
  if (ms <= 0) return RBL($r('app.string.ctx_idle_immediate'));
  const sec = Math.max(1, Math.round(ms / 1000));
  return sec < 60
    ? RBL($r('app.string.ctx_idle_sec_fmt'), String(sec))
    : RBL($r('app.string.ctx_idle_min_fmt'), String(Math.round(sec / 60)));
}

export function contextBudgetDetail(snap: BotContextSnapshot): string {
  const c = snap.compaction;
  const budget = c.inputBudget > 0 ? formatCompactTokens(c.inputBudget) : formatCompactTokens(snap.contextWindowTokens);
  return c.outputReserve > 0
    ? (budget + ' · ' + RBL($r('app.string.ctx_output_reserve_fmt'), formatCompactTokens(c.outputReserve)))
    : budget;
}
