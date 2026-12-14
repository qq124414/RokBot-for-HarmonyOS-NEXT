// Pure HarmonyOS SDK 26 native visual, material, singleton pointLight, native C++ Rosen
// TransitionEffect singletons, and tactile click helpers.
// Zero hand-rolled JS timers, zero animateTo loops — relies 100% on native ArkUI
// Navigation/NavDestination, showAlertDialog, bindSheet, bindMenu, and Rosen TransitionEffect.

import { curves, SymbolGlyphModifier, UIContext } from '@kit.ArkUI';
import { vibrator } from '@kit.SensorServiceKit';
import {
  DualEdgeFlowLightWithMaskParam,
  hdsEffect,
  HdsSceneController,
  HdsSnackBar,
  SnackBarOperationType
} from '@kit.UIDesignKit';
import uiMaterial from '@ohos.arkui.uiMaterial';
import { RokColor } from './RokTheme';

export class RokHarmonyEffects {
  private static immersiveChecked: boolean = false;
  private static immersiveSupported: boolean = false;

  private static cachedBrightBorderEffect: VisualEffect | null = null;
  private static cachedDarkMaterial: SystemUiMaterial | undefined = undefined;
  private static darkMaterialBuilt: boolean = false;
  private static cachedLightPillMaterial: SystemUiMaterial | undefined = undefined;
  private static cachedDarkPillMaterial: SystemUiMaterial | undefined = undefined;
  private static cachedLightPhraseMaterial: SystemUiMaterial | undefined = undefined;
  private static cachedDarkPhraseMaterial: SystemUiMaterial | undefined = undefined;
  private static pillMaterialsBuilt: boolean = false;
  private static cachedUserBubbleTransition: TransitionEffect | null = null;
  private static cachedBotBubbleTransition: TransitionEffect | null = null;
  private static cachedInlineCardTransition: TransitionEffect | null = null;
  private static cachedCapsuleTransition: TransitionEffect | null = null;
  private static cachedSuggestionTransition: TransitionEffect | null = null;
  private static cachedExpandRevealTransition: TransitionEffect | null = null;
  private static cachedContextPopoverTransition: TransitionEffect | null = null;
  private static cachedUserActionPopoverTransition: TransitionEffect | null = null;
  private static cachedBotActionPopoverTransition: TransitionEffect | null = null;

  static supportsImmersiveMaterial(): boolean {
    if (!RokHarmonyEffects.immersiveChecked) {
      RokHarmonyEffects.immersiveChecked = true;
      try {
        RokHarmonyEffects.immersiveSupported = uiMaterial.isImmersiveMaterialSupported();
      } catch {
        RokHarmonyEffects.immersiveSupported = false;
      }
    }
    return RokHarmonyEffects.immersiveSupported;
  }

  static suggestionGlassBorder(isPhrase: boolean = false): Resource {
    return isPhrase ? RokColor.glassPhraseBorder : RokColor.glassChipBorder;
  }

  static suggestionGlassEffect(isDark: boolean, isPhrase: boolean = false): BackgroundEffectOptions {
    return {
      radius: 22,
      saturation: 1.25,
      brightness: isDark ? 1.02 : 1.04,
      color: isPhrase ? RokColor.glassPhrase : RokColor.glassChip,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  static suggestionGlassMaterial(isDark: boolean, isPhrase: boolean = false): SystemUiMaterial | undefined {
    if (!RokHarmonyEffects.supportsImmersiveMaterial()) {
      return undefined;
    }
    if (!RokHarmonyEffects.pillMaterialsBuilt) {
      RokHarmonyEffects.pillMaterialsBuilt = true;
      try {
        RokHarmonyEffects.cachedLightPillMaterial = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
          materialColor: '#30FFFFFF',
          applyShadow: false,
          interactive: true
        });
        RokHarmonyEffects.cachedDarkPillMaterial = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
          materialColor: '#33181C26',
          applyShadow: false,
          interactive: true
        });
        RokHarmonyEffects.cachedLightPhraseMaterial = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
          materialColor: '#241677FF',
          applyShadow: false,
          interactive: true
        });
        RokHarmonyEffects.cachedDarkPhraseMaterial = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
          materialColor: '#332563EB',
          applyShadow: false,
          interactive: true
        });
      } catch {
        RokHarmonyEffects.cachedLightPillMaterial = undefined;
        RokHarmonyEffects.cachedDarkPillMaterial = undefined;
        RokHarmonyEffects.cachedLightPhraseMaterial = undefined;
        RokHarmonyEffects.cachedDarkPhraseMaterial = undefined;
      }
    }
    if (isPhrase) {
      return isDark ? RokHarmonyEffects.cachedDarkPhraseMaterial : RokHarmonyEffects.cachedLightPhraseMaterial;
    }
    return isDark ? RokHarmonyEffects.cachedDarkPillMaterial : RokHarmonyEffects.cachedLightPillMaterial;
  }

  static headerGlassEffect(isDark: boolean): BackgroundEffectOptions {
    return {
      radius: 26,
      saturation: 1.2,
      brightness: isDark ? 1.0 : 1.02,
      color: RokColor.glassFloating,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  static composerGlassEffect(isDark: boolean): BackgroundEffectOptions {
    return {
      radius: 26,
      saturation: 1.25,
      brightness: isDark ? 1.02 : 1.03,
      color: RokColor.glassComposer,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  static darkImmersiveMaterial(): SystemUiMaterial | undefined {
    if (!RokHarmonyEffects.supportsImmersiveMaterial()) {
      return undefined;
    }
    if (!RokHarmonyEffects.darkMaterialBuilt) {
      RokHarmonyEffects.darkMaterialBuilt = true;
      try {
        RokHarmonyEffects.cachedDarkMaterial = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.THIN,
          materialColor: '#4D1E2430',
          applyShadow: true,
          interactive: true,
          lightEffect: {
            color: '#BAE6FD'
          }
        });
      } catch {
        RokHarmonyEffects.cachedDarkMaterial = undefined;
      }
    }
    return RokHarmonyEffects.cachedDarkMaterial;
  }

  static featherBorderLight(): VisualEffect {
    if (RokHarmonyEffects.cachedBrightBorderEffect === null) {
      RokHarmonyEffects.cachedBrightBorderEffect = new hdsEffect.HdsEffectBuilder()
        .pointLight({
          sourceType: hdsEffect.PointLightSourceType.NONE,
          illuminatedType: hdsEffect.PointLightIlluminatedType.DEFAULT_FEATHERING_BORDER,
          options: {
            color: '#BAE6FD',
            intensity: 0.28,
            height: 88,
            bloom: 0.06
          }
        })
        .buildEffect();
    }
    return RokHarmonyEffects.cachedBrightBorderEffect;
  }

  static configureDualEdgeFlowLight(
    controller: HdsSceneController,
    primaryColor: ResourceColor,
    secondaryColor: ResourceColor,
    maskColor: ResourceColor
  ): HdsSceneController {
    const softenHex = (col: ResourceColor, alphaHex: string): ResourceColor => {
      if (typeof col === 'string' && /^#[0-9a-fA-F]{6}$/.test(col)) {
        return '#' + alphaHex + col.slice(1);
      }
      return col;
    };
    const params: DualEdgeFlowLightWithMaskParam = {
      backgroundMaskColors: [maskColor, maskColor],
      firstEdgeFlowLight: {
        startPos: 0.12,
        endPos: 0.38,
        color: softenHex(primaryColor, '59')
      },
      secondEdgeFlowLight: {
        startPos: 0.62,
        endPos: 0.88,
        color: softenHex(secondaryColor, '4D')
      }
    };
    return controller.setSceneParams(params);
  }

  static tactileLight(): ClickEffect {
    return {
      level: ClickEffectLevel.LIGHT,
      scale: 0.96
    };
  }

  static tactileFirm(): ClickEffect {
    return {
      level: ClickEffectLevel.MIDDLE,
      scale: 0.94
    };
  }

  static chatBubbleTransition(isUser: boolean): TransitionEffect {
    if (isUser) {
      if (RokHarmonyEffects.cachedUserBubbleTransition === null) {
        const appear = TransitionEffect.OPACITY
          .combine(TransitionEffect.translate({ y: 18 }))
          .combine(TransitionEffect.scale({ x: 0.92, y: 0.92, centerX: '100%', centerY: '100%' }))
          .animation({ curve: curves.springMotion(0.32, 0.82) });
        RokHarmonyEffects.cachedUserBubbleTransition = TransitionEffect.asymmetric(appear, TransitionEffect.IDENTITY);
      }
      return RokHarmonyEffects.cachedUserBubbleTransition;
    }
    if (RokHarmonyEffects.cachedBotBubbleTransition === null) {
      const appear = TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 18 }))
        .combine(TransitionEffect.scale({ x: 0.92, y: 0.92, centerX: '0%', centerY: '100%' }))
        .animation({ curve: curves.springMotion(0.34, 0.80) });
      RokHarmonyEffects.cachedBotBubbleTransition = TransitionEffect.asymmetric(appear, TransitionEffect.IDENTITY);
    }
    return RokHarmonyEffects.cachedBotBubbleTransition;
  }

  static inlineCardTransition(): TransitionEffect {
    if (RokHarmonyEffects.cachedInlineCardTransition === null) {
      RokHarmonyEffects.cachedInlineCardTransition = TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 6 }))
        .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
        .animation({ curve: curves.springMotion(0.24, 0.90) });
    }
    return RokHarmonyEffects.cachedInlineCardTransition;
  }

  static dynamicCapsuleTransition(): TransitionEffect {
    if (RokHarmonyEffects.cachedCapsuleTransition === null) {
      RokHarmonyEffects.cachedCapsuleTransition = TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.62, y: 0.62, centerX: '50%', centerY: '0%' }))
        .combine(TransitionEffect.translate({ y: -8 }))
        .animation({ curve: curves.springMotion(0.28, 0.82) });
    }
    return RokHarmonyEffects.cachedCapsuleTransition;
  }

  static suggestionStripTransition(): TransitionEffect {
    if (RokHarmonyEffects.cachedSuggestionTransition === null) {
      RokHarmonyEffects.cachedSuggestionTransition = TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 8 }))
        .animation({ curve: curves.springMotion(0.26, 0.88) });
    }
    return RokHarmonyEffects.cachedSuggestionTransition;
  }

  static expandRevealTransition(): TransitionEffect {
    if (RokHarmonyEffects.cachedExpandRevealTransition === null) {
      RokHarmonyEffects.cachedExpandRevealTransition = TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: -4 }))
        .animation({ curve: curves.springMotion(0.24, 0.90) });
    }
    return RokHarmonyEffects.cachedExpandRevealTransition;
  }

  static contextPopoverTransition(): TransitionEffect {
    if (RokHarmonyEffects.cachedContextPopoverTransition === null) {
      const appear = TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.72, y: 0.58, centerX: '88%', centerY: '100%' }))
        .combine(TransitionEffect.translate({ y: 14 }))
        .animation({ curve: curves.springMotion(0.30, 0.74) });
      const disappear = TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.72, centerX: '88%', centerY: '100%' }))
        .combine(TransitionEffect.translate({ y: 10 }))
        .animation({ curve: curves.springMotion(0.22, 0.88) });
      RokHarmonyEffects.cachedContextPopoverTransition = TransitionEffect.asymmetric(appear, disappear);
    }
    return RokHarmonyEffects.cachedContextPopoverTransition;
  }

  static actionPopoverTransition(isUser: boolean): TransitionEffect {
    if (isUser) {
      if (RokHarmonyEffects.cachedUserActionPopoverTransition === null) {
        const appear = TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.78, y: 0.66, centerX: '82%', centerY: '100%' }))
          .combine(TransitionEffect.translate({ y: 10 }))
          .animation({ curve: curves.springMotion(0.28, 0.74) });
        const disappear = TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.86, y: 0.76, centerX: '82%', centerY: '100%' }))
          .combine(TransitionEffect.translate({ y: 6 }))
          .animation({ curve: curves.springMotion(0.20, 0.90) });
        RokHarmonyEffects.cachedUserActionPopoverTransition = TransitionEffect.asymmetric(appear, disappear);
      }
      return RokHarmonyEffects.cachedUserActionPopoverTransition;
    }
    if (RokHarmonyEffects.cachedBotActionPopoverTransition === null) {
      const appear = TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.78, y: 0.66, centerX: '18%', centerY: '100%' }))
        .combine(TransitionEffect.translate({ y: 10 }))
        .animation({ curve: curves.springMotion(0.28, 0.74) });
      const disappear = TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.86, y: 0.76, centerX: '18%', centerY: '100%' }))
        .combine(TransitionEffect.translate({ y: 6 }))
        .animation({ curve: curves.springMotion(0.20, 0.90) });
      RokHarmonyEffects.cachedBotActionPopoverTransition = TransitionEffect.asymmetric(appear, disappear);
    }
    return RokHarmonyEffects.cachedBotActionPopoverTransition;
  }

  static hapticTap(): void {
    try {
      void vibrator.startVibration(
        { type: 'preset', effectId: vibrator.HapticFeedback.EFFECT_SOFT, count: 1 },
        { usage: 'physicalFeedback' }
      );
    } catch {}
  }

  static hapticSuccess(): void {
    try {
      void vibrator.startVibration(
        { type: 'preset', effectId: vibrator.HapticFeedback.EFFECT_NOTICE_SUCCESS, count: 1 },
        { usage: 'physicalFeedback' }
      );
    } catch {}
  }

  static hapticWarning(): void {
    try {
      void vibrator.startVibration(
        { type: 'preset', effectId: vibrator.HapticFeedback.EFFECT_NOTICE_WARNING, count: 1 },
        { usage: 'physicalFeedback' }
      );
    } catch {}
  }

  static showSnackBar(uiCtx: UIContext, title: string, isError: boolean = false): void {
    try {
      const snack = new HdsSnackBar(uiCtx);
      const sym = isError ? $r('sys.symbol.exclamationmark_circle_fill') : $r('sys.symbol.checkmark_circle_fill');
      snack.show(
        { iconSymbolModifier: new SymbolGlyphModifier(sym).fontSize(18) },
        { title: title },
        { operationType: SnackBarOperationType.CLOSE_BUTTON_ONLY }
      );
      return;
    } catch {}
    try {
      uiCtx.getPromptAction().showToast({ message: title });
    } catch {}
  }
}
