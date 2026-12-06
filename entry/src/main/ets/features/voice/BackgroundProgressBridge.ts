import { common } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';

export interface RokTransferProgressInfo {
  title: string;
  fileName: string;
  progressValue: number;
  isMute: boolean;
}

export interface RokDataTransferProgress {
  continuousTaskId: number;
  wantAgent?: Object;
  progressInfo: RokTransferProgressInfo;
}

export function updateDataTransferProgressIfSupported(
  ctx: common.UIAbilityContext,
  progress: RokDataTransferProgress
): void {
  const mgr = (backgroundTaskManager as unknown) as Record<string, unknown>;
  const fn = mgr['updateDataTransferProgress'];
  if (typeof fn === 'function') {
    (fn as (c: common.UIAbilityContext, p: RokDataTransferProgress) => void)(ctx, progress);
  }
}
