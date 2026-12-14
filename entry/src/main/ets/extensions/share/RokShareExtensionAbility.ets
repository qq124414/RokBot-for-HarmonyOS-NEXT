import { Configuration, ConfigurationConstant, ShareExtensionAbility, UIExtensionContentSession, Want } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokResources } from '../../theme/RokResources';

export interface SharedFileMeta {
  uri: string;
  utd: string;
  title: string;
}

export default class RokShareExtensionAbility extends ShareExtensionAbility {
  onSessionCreate(want: Want, session: UIExtensionContentSession): void {
    RokResources.attach(this.context);
    const ui = RokUiStateV2.connect();
    ui.systemColorDark = this.context.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    ui.recomputeEffectiveDark();
    const storage = new LocalStorage();
    storage.setOrCreate<UIExtensionContentSession>('shareSession', session);
    void systemShare.getSharedData(want).then((sharedData: systemShare.SharedData) => {
      const records = sharedData.getRecords();
      const items: Array<SharedFileMeta> = [];
      const texts: Array<string> = [];
      for (let i = 0; i < records.length; i++) {
        const r = records[i];
        if (r.uri && r.uri.length > 0) {
          items.push({
            uri: r.uri,
            utd: r.utd ?? '',
            title: r.title ?? ''
          });
        }
        if (r.content && r.content.length > 0) {
          texts.push(r.content);
        }
      }
      storage.setOrCreate<Array<SharedFileMeta>>('sharedItems', items);
      storage.setOrCreate<string>('sharedText', texts.join('\n'));
    }).catch(() => {
      storage.setOrCreate<Array<SharedFileMeta>>('sharedItems', []);
      storage.setOrCreate<string>('sharedText', '');
    }).finally(() => {
      session.loadContent('extensions/share/ShareTargetPage', storage);
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    RokResources.attach(this.context);
    const ui = RokUiStateV2.connect();
    if (newConfig.colorMode !== undefined) {
      ui.systemColorDark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      ui.recomputeEffectiveDark();
    }
    ui.resourceRev += 1;
  }
}
