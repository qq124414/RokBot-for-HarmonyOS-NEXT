import { BusinessError } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { userAuth } from '@kit.UserAuthenticationKit';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';

const CANDIDATE_AUTH_TYPES: Array<userAuth.UserAuthType> = [
  userAuth.UserAuthType.FACE,
  userAuth.UserAuthType.FINGERPRINT,
  userAuth.UserAuthType.PIN
];

@ComponentV2
export struct AppLockOverlay {
  @Event onUnlocked: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local errorMessage: string = '';

  private activeAuth: userAuth.UserAuthInstance | null = null;
  private authInFlight: boolean = false;
  private resumePromptTimer: number = -1;

  aboutToAppear(): void {
    this.errorMessage = '';
    if (this.ui.appInForeground) {
      this.scheduleForegroundPrompt(80);
    }
  }

  aboutToDisappear(): void {
    this.clearPromptTimer();
    this.cancelActiveAuth();
  }

  @Monitor('ui.appInForeground')
  onForegroundStateChanged(): void {
    if (!this.ui.appInForeground) {
      // Leaving foreground: silently cancel any active prompt and clear stale error text
      this.clearPromptTimer();
      this.cancelActiveAuth();
      this.errorMessage = '';
      return;
    }
    // Returning to foreground while locked: wait briefly for window focus settle, then prompt automatically
    this.errorMessage = '';
    this.scheduleForegroundPrompt(160);
  }

  private clearPromptTimer(): void {
    if (this.resumePromptTimer !== -1) {
      clearTimeout(this.resumePromptTimer);
      this.resumePromptTimer = -1;
    }
  }

  private cancelActiveAuth(): void {
    const inst = this.activeAuth;
    this.activeAuth = null;
    this.authInFlight = false;
    if (inst !== null) {
      try { inst.off('result'); } catch {}
      try { inst.cancel(); } catch {}
    }
  }

  private scheduleForegroundPrompt(delayMs: number): void {
    this.clearPromptTimer();
    this.resumePromptTimer = setTimeout(() => {
      this.resumePromptTimer = -1;
      if (this.ui.appInForeground && !this.authInFlight) {
        this.startBiometricPrompt();
      }
    }, delayMs);
  }

  private resolveAvailableAuthTypes(): Array<userAuth.UserAuthType> {
    const supported: Array<userAuth.UserAuthType> = [];
    for (let i = 0; i < CANDIDATE_AUTH_TYPES.length; i++) {
      const candidate = CANDIDATE_AUTH_TYPES[i];
      try {
        userAuth.getAvailableStatus(candidate, userAuth.AuthTrustLevel.ATL2);
        supported.push(candidate);
      } catch (err) {
        const code = (err as BusinessError).code;
        if (
          code !== userAuth.UserAuthResultCode.NOT_ENROLLED &&
          code !== userAuth.UserAuthResultCode.TYPE_NOT_SUPPORT &&
          code !== userAuth.UserAuthResultCode.TRUST_LEVEL_NOT_SUPPORT
        ) {
          // Unexpected system error on capability check: keep candidate so auth prompt still guards access
          supported.push(candidate);
        }
      }
    }
    return supported;
  }

  private startBiometricPrompt(): void {
    if (!this.ui.appInForeground) {
      return;
    }
    this.clearPromptTimer();
    this.cancelActiveAuth();
    this.errorMessage = '';
    const availableTypes = this.resolveAvailableAuthTypes();
    if (availableTypes.length === 0) {
      // Only bypass lock when the device/emulator has zero PIN or biometrics enrolled
      this.onUnlocked();
      return;
    }
    try {
      const challenge = cryptoFramework.createRandom().generateRandomSync(16).data;
      const authParam: userAuth.AuthParam = {
        challenge: challenge,
        authType: availableTypes,
        authTrustLevel: userAuth.AuthTrustLevel.ATL2
      };
      const widgetParam: userAuth.WidgetParam = {
        title: RBL($r('app.string.verify_identity_to_unlock_rokbot'))
      };
      const authInstance = userAuth.getUserAuthInstance(authParam, widgetParam);
      this.activeAuth = authInstance;
      this.authInFlight = true;
      authInstance.on('result', {
        onResult: (res: userAuth.UserAuthResult) => {
          if (this.activeAuth === authInstance) {
            this.activeAuth = null;
          }
          this.authInFlight = false;
          try { authInstance.off('result'); } catch {}
          if (!this.ui.appInForeground) {
            this.errorMessage = '';
            return;
          }
          if (res.result === userAuth.UserAuthResultCode.SUCCESS) {
            this.errorMessage = '';
            this.onUnlocked();
          } else {
            this.errorMessage = RBL($r('app.string.verification_canceled_or_failed_tap_to_retry'));
          }
        }
      });
      authInstance.start();
    } catch {
      this.activeAuth = null;
      this.authInFlight = false;
      if (this.ui.appInForeground) {
        this.errorMessage = RBL($r('app.string.authentication_unavailable_tap_to_retry'));
      }
    }
  }

  build() {
    Column({ space: 20 }) {
      Row() {
        RokIcon({ name: 'lock', iconSize: 32, color: RokColor.accentText })
      }
      .width(72)
      .height(72)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(RokColor.accent)
      .borderRadius(24)

      Text(RBL($r('app.string.rokbot_locked')))
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.textPrimary)

      if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontSize(13)
          .fontColor(RokColor.danger)
      }

      Button(RBL($r('app.string.unlock_with_biometrics_pin')))
        .height(46)
        .padding({ left: 24, right: 24 })
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(RokColor.accentText)
        .backgroundColor(RokColor.accent)
        .borderRadius(23)
        .onClick(() => this.startBiometricPrompt())
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(RokColor.bgPrimary)
  }
}
