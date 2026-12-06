import { common, InsightIntentExecutor, insightIntent } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { getRokCore } from '@rokbot/core';
import { isMainWindowContentLoaded, mainAbilityContext } from '../../entryability/EntryAbility';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';

function readStringParam(param: Record<string, Object>, key: string): string {
  const raw = param[key];
  return typeof raw === 'string' ? raw.trim() : '';
}

// Celia (小艺) & System Search Intent Executor — HarmonyOS parity with iOS RBAppIntents.
export default class RokInsightIntentExecutor extends InsightIntentExecutor {
  private resolveHostContext(): common.Context {
    return mainAbilityContext() ?? (this.context as Object as common.Context);
  }

  private async dispatchIntentCore(name: string, agentId: string, prompt: string, isBackground: boolean): Promise<boolean> {
    const core = getRokCore();
    if (isBackground) {
      await core.initExtension(this.resolveHostContext());
    } else {
      await core.init(this.resolveHostContext());
    }
    const settings = await core.loadAppSettings();
    if (settings.biometricLockEnabled && (isBackground || !RokAppStore.getInstance().appUnlocked)) {
      return false;
    }
    await core.ensureTransportReady();
    if (name === 'SendBotMessage' && agentId.length > 0 && prompt.length > 0) {
      return await core.sendQuickIntentMessage(agentId, prompt, [], []);
    }
    return true;
  }

  async onExecuteInUIAbilityForegroundMode(
    name: string,
    param: Record<string, Object>,
    pageLoader: window.WindowStage
  ): Promise<insightIntent.ExecuteResult> {
    const agentId = readStringParam(param, 'agentId');
    const prompt = readStringParam(param, 'prompt');
    if (agentId.length > 0) {
      const ui = RokUiStateV2.connect();
      ui.pendingAgentId = agentId;
      ui.pendingAgentSeq = Date.now();
    }
    let ok = true;
    if (name === 'SendBotMessage' && agentId.length > 0 && prompt.length > 0) {
      try {
        ok = await this.dispatchIntentCore(name, agentId, prompt, false);
      } catch {
        ok = false;
      }
    }
    if (!isMainWindowContentLoaded()) {
      pageLoader.loadContent('pages/Index');
    }
    const resultInfo: Record<string, Object> = { 'dispatched': ok };
    return { code: ok ? 0 : 1, result: resultInfo };
  }

  async onExecuteInUIAbilityBackgroundMode(
    name: string,
    param: Record<string, Object>
  ): Promise<insightIntent.ExecuteResult> {
    const resultPayload: Record<string, Object> = {};
    try {
      const core = getRokCore();
      await core.initExtension(this.resolveHostContext());
      const settings = await core.loadAppSettings();
      if (settings.biometricLockEnabled) {
        resultPayload['ok'] = false;
        resultPayload['error'] = 'RokBot is locked';
        return { code: 1, result: resultPayload };
      }
      const agentId = readStringParam(param, 'agentId');
      const prompt = readStringParam(param, 'prompt');
      if (name === 'SendBotMessage' && agentId.length > 0 && prompt.length > 0) {
        await core.ensureTransportReady();
        const ok = await core.sendQuickIntentMessage(agentId, prompt, [], []);
        resultPayload['ok'] = ok;
        return { code: ok ? 0 : 1, result: resultPayload };
      }
      await core.ensureTransportReady();
      const agents = await core.listAgents();
      resultPayload['count'] = agents.length;
      return { code: 0, result: resultPayload };
    } catch (err) {
      resultPayload['ok'] = false;
      resultPayload['error'] = (err as Error).message || 'Intent execution failed';
      return { code: 1, result: resultPayload };
    }
  }
}
