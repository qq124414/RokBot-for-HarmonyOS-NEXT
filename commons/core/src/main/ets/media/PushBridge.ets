import { getActiveBundleName } from '../api/RokHostApi';
import { bundleManager, common, Want, wantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { pushService } from '@kit.PushKit';
import { http } from '@kit.NetworkKit';
import { HostError, HostHttp } from '../network/HostHttp';
import { SecureStorage } from '../store/SecureStorage';
import { CoreLogger } from '../store/CoreLogger';
import { PushConfigData } from '../types/RokTypes';
import { argument, fields, flag, messageOf } from '../api/Wire';

export class PushBridge {
  private readonly storage: SecureStorage;
  private readonly client: HostHttp;
  private readonly seen: Set<string> = new Set();
  constructor(storage: SecureStorage, client: HostHttp) { this.storage = storage; this.client = client; }
  async config(): Promise<PushConfigData> {
    const config = await this.storage.loadPushConfig(); config.notificationAuthorized = await notificationManager.isNotificationEnabled(); return config;
  }
  async register(config: PushConfigData): Promise<PushConfigData> {
    const device = await this.storage.loadConnection(); config.registrationError = '';
    config.notificationAuthorized = await notificationManager.isNotificationEnabled();
    if (config.provider === 'huawei') {
      try { config.huaweiToken = await pushService.getToken(); }
      catch (error) {
        config.registrationError = CoreLogger.redact(messageOf(error as Error)).slice(0, 260);
        CoreLogger.warn('push', 'getToken', error as Error);
      }
    }
    if (device.token) {
      const push = argument('provider', config.provider);
      if (config.provider === 'huawei') {
        if (config.huaweiToken) push['huaweiToken'] = config.huaweiToken; else push['provider'] = 'none';
      } else if (config.provider === 'bark') push['barkUrl'] = config.barkUrl;
      else if (config.provider === 'ntfy') push['ntfyUrl'] = config.ntfyUrl;
      else if (config.provider === 'webhook') push['webhookUrl'] = config.webhookUrl;
      push['registrationError'] = config.registrationError;
      const body = argument('kind', 'desktop'); body['clientKind'] = 'harmonyos'; body['bundleId'] = getActiveBundleName();
      body['appVersion'] = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
      body['clientDeviceId'] = device.clientDeviceId; body['pushCapable'] = true; body['authorization'] = config.notificationAuthorized ? 'granted' : 'denied'; body['push'] = push;
      try { await this.client.json('/local/device', http.RequestMethod.PUT, body); }
      catch (error) {
        config.registrationError = CoreLogger.redact(messageOf(error as Error)).slice(0, 260);
        CoreLogger.warn('push', 'register', error as Error);
        if (error instanceof HostError && error.code === 400 && push['provider'] === 'huawei') {
          push['provider'] = 'none';
          push['registrationError'] = config.registrationError;
          try { await this.client.json('/local/device', http.RequestMethod.PUT, body); }
          catch (retryError) {
            config.registrationError = CoreLogger.redact(messageOf(retryError as Error)).slice(0, 260);
            CoreLogger.warn('push', 'registerFallback', retryError as Error);
          }
        }
      }
    }
    await this.storage.savePushConfig(config); return config;
  }
  async test(agentId: string): Promise<boolean> {
    const body = argument('agentId', agentId); body['bypassForeground'] = true;
    return flag(fields(await this.client.json('/local/device/push/test', http.RequestMethod.POST, body))['ok']);
  }
  async publish(context: common.Context, title: string, body: string, agentId: string, eventId: string): Promise<void> {
    if (this.seen.has(eventId) || !await notificationManager.isNotificationEnabled()) return;
    const rules = await this.storage.read('notificationRules'); if (rules && flag(fields(JSON.parse(rules) as Object)[agentId])) return;
    let hash: number = 0; for (let index = 0; index < eventId.length; index++) hash = (hash * 31 + eventId.charCodeAt(index)) | 0;
    const id = hash & 0x7fffffff;
    const want: Want = { bundleName: context.applicationInfo.name, abilityName: 'EntryAbility', action: 'ohos.want.action.viewData', uri: 'rokbot-local://agent/' + encodeURIComponent(agentId) };
    const info: wantAgent.WantAgentInfo = { wants: [want], actionType: wantAgent.OperationType.START_ABILITY, requestCode: id, actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG] };
    const basic: notificationManager.NotificationBasicContent = { title: title || 'RokBot', text: body };
    const content: notificationManager.NotificationContent = { notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT, normal: basic };
    const req: notificationManager.NotificationRequest = { id: id, wantAgent: await wantAgent.getWantAgent(info), content: content,
      notificationSlotType: notificationManager.SlotType?.SOCIAL_COMMUNICATION, appMessageId: eventId || undefined };
    await notificationManager.publish(req);
    if (eventId) { this.seen.add(eventId); if (this.seen.size > 512) this.seen.delete(Array.from(this.seen)[0]); }
  }
}
