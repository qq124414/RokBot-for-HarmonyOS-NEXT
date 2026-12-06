import { hilog } from '@kit.PerformanceAnalysisKit';

export class CoreLogger {
  static redact(value: string): string {
    return value.replace(/Bearer\s+[^\s,;"']+/gi, 'Bearer [redacted]')
      .replace(/([?&][^?#&=\s]*(?:token|secret|key|ticket|password|signature|credential)[^?#&=\s]*=)[^&#\s"']*/gi, '$1[redacted]');
  }

  static warn(component: string, operation: string, error?: Object): void {
    if (typeof hilog?.warn !== 'function') return;
    const detail = error instanceof Error ? error.message : String(error ?? '');
    hilog.warn(0x0D00, 'RokCore', '%{public}s.%{public}s: %{private}s', CoreLogger.redact(component), CoreLogger.redact(operation), CoreLogger.redact(detail));
  }
}
