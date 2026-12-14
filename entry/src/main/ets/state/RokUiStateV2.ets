import { AppStorageV2 } from '@kit.ArkUI';

@ObservedV2
export class RokUiStateV2 {
  @Trace effectiveDark: boolean = false;
  @Trace themeMode: string = 'system';
  @Trace systemColorDark: boolean = false;
  @Trace appLanguage: string = 'system';
  @Trace systemLanguage: string = '';
  @Trace avatarStyle: string = 'chassis';
  @Trace avatarMoodRev: number = 0;
  @Trace appInForeground: boolean = true;
  // Bumped when the system applies a new configuration (language, color mode): resource lookups re-read.
  @Trace resourceRev: number = 0;
  @Trace avoidTopVp: number = 0;
  @Trace avoidBottomVp: number = 0;
  @Trace keyboardHeightVp: number = 0;
  @Trace onlineSeq: number = 0;
  @Trace agentsRev: number = 0;
  @Trace profileRev: number = 0;
  @Trace suggestionSettingsRev: number = 0;
  @Trace pendingAgentId: string = '';
  @Trace pendingAgentSeq: number = 0;
  @Trace pendingSettingsRoute: string = '';
  @Trace pendingSettingsSeq: number = 0;
  @Trace pendingPairUri: string = '';
  @Trace autoOpenComputerViewer: boolean = false;
  @Trace botMetaRev: number = 0;

  static connect(): RokUiStateV2 {
    return AppStorageV2.connect(RokUiStateV2, 'RokUiStateV2', (): RokUiStateV2 => new RokUiStateV2())!;
  }

  recomputeEffectiveDark(): boolean {
    const dark = this.themeMode === 'dark'
      ? true
      : (this.themeMode === 'light' ? false : this.systemColorDark);
    this.effectiveDark = dark;
    return dark;
  }
}
