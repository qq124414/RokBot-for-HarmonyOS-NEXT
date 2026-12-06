import { application, common } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';

/**
 * Resource lookups for an explicit color mode or language. Separate override managers are kept for
 * color-mode and locale variants so interleaved Canvas/HTML color lookups and RBL() string lookups
 * never clobber each other's Configuration state.
 */
export class RokResources {
  private static context: common.Context | null = null;
  private static colorManager: resourceManager.ResourceManager | null = null;
  private static colorConfig: resourceManager.Configuration | null = null;
  private static localeManager: resourceManager.ResourceManager | null = null;
  private static localeConfig: resourceManager.Configuration | null = null;

  static attach(context: common.Context): void {
    RokResources.context = context;
    RokResources.colorManager = null;
    RokResources.colorConfig = null;
    RokResources.localeManager = null;
    RokResources.localeConfig = null;
  }

  static current(): resourceManager.ResourceManager {
    return (RokResources.context ?? application.getApplicationContext()).resourceManager;
  }

  static forColorMode(isDark: boolean): resourceManager.ResourceManager {
    let manager = RokResources.colorManager;
    let config = RokResources.colorConfig;
    if (manager === null || config === null) {
      config = RokResources.current().getOverrideConfiguration();
      manager = RokResources.current().getOverrideResourceManager(config);
      RokResources.colorManager = manager;
      RokResources.colorConfig = config;
    }
    const mode = isDark ? resourceManager.ColorMode.DARK : resourceManager.ColorMode.LIGHT;
    if (config.colorMode !== mode) {
      config.colorMode = mode;
      manager.updateOverrideConfiguration(config);
    }
    return manager;
  }

  static forLocale(locale: string): resourceManager.ResourceManager {
    let manager = RokResources.localeManager;
    let config = RokResources.localeConfig;
    if (manager === null || config === null) {
      config = RokResources.current().getOverrideConfiguration();
      manager = RokResources.current().getOverrideResourceManager(config);
      RokResources.localeManager = manager;
      RokResources.localeConfig = config;
    }
    if (config.locale !== locale) {
      config.locale = locale;
      manager.updateOverrideConfiguration(config);
    }
    return manager;
  }
}
