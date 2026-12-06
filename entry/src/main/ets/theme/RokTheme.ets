import { RokUiStateV2 } from '../state/RokUiStateV2';
import { RokResources } from './RokResources';

// Sand tokens (aligned with iOS RBTheme.m, Android UiChrome.java and android.css). The values live in
// resources/base and resources/dark color.json, so the system applies light or dark by itself.
export class RokColor {
  static readonly bgPrimary: Resource = $r('app.color.rok_bg_primary');
  static readonly bgSecondary: Resource = $r('app.color.rok_bg_secondary');
  static readonly bgSidebar: Resource = $r('app.color.rok_bg_sidebar');
  static readonly bgElevated: Resource = $r('app.color.rok_bg_elevated');
  static readonly glassBg: Resource = $r('app.color.rok_glass_bg');
  static readonly glassBorder: Resource = $r('app.color.rok_glass_border');
  static readonly glassShadow: Resource = $r('app.color.rok_glass_shadow');
  static readonly cardBg: Resource = $r('app.color.rok_card_bg');
  static readonly cardBorder: Resource = $r('app.color.rok_card_border');
  static readonly inputBg: Resource = $r('app.color.rok_input_bg');
  static readonly textPrimary: Resource = $r('app.color.rok_text_primary');
  static readonly textSecondary: Resource = $r('app.color.rok_text_secondary');
  static readonly textTertiary: Resource = $r('app.color.rok_text_tertiary');
  static readonly accent: Resource = $r('app.color.rok_accent');
  static readonly accentText: Resource = $r('app.color.rok_accent_text');
  static readonly accentSoft: Resource = $r('app.color.rok_accent_soft');
  static readonly blueAccent: Resource = $r('app.color.rok_blue_accent');
  static readonly purpleSwitch: Resource = $r('app.color.rok_purple_switch');
  static readonly bubbleUserBg: Resource = $r('app.color.rok_bubble_user_bg');
  static readonly bubbleUserText: Resource = $r('app.color.rok_bubble_user_text');
  static readonly bubbleBotBg: Resource = $r('app.color.rok_bubble_bot_bg');
  static readonly codeBg: Resource = $r('app.color.rok_code_bg');
  static readonly codeHeaderBg: Resource = $r('app.color.rok_code_header_bg');
  static readonly divider: Resource = $r('app.color.rok_divider');
  static readonly success: Resource = $r('app.color.rok_success');
  static readonly successSoft: Resource = $r('app.color.rok_success_soft');
  static readonly warning: Resource = $r('app.color.rok_warning');
  static readonly warningSoft: Resource = $r('app.color.rok_warning_soft');
  static readonly danger: Resource = $r('app.color.rok_danger');
  static readonly dangerSoft: Resource = $r('app.color.rok_danger_soft');
  static readonly overlayScrim: Resource = $r('app.color.rok_overlay_scrim');
  static readonly groupedBg: Resource = $r('app.color.rok_grouped_bg');
  static readonly groupedCard: Resource = $r('app.color.rok_grouped_card');
  static readonly groupedFill: Resource = $r('app.color.rok_grouped_fill');
  static readonly stageButton: Resource = $r('app.color.rok_stage_button');
  static readonly noticeBg: Resource = $r('app.color.rok_notice_bg');
  static readonly chipShadow: Resource = $r('app.color.rok_chip_shadow');
  static readonly chartBar: Resource = $r('app.color.rok_chart_bar');
  static readonly chartBarActive: Resource = $r('app.color.rok_chart_bar_active');
  static readonly blueTint: Resource = $r('app.color.rok_blue_tint');
  static readonly previewBg: Resource = $r('app.color.rok_preview_bg');
  static readonly codeGutter: Resource = $r('app.color.rok_code_gutter');
  static readonly webCardBg: Resource = $r('app.color.rok_web_card_bg');
  static readonly webCardFrame: Resource = $r('app.color.rok_web_card_frame');
  static readonly webText: Resource = $r('app.color.rok_web_text');
  static readonly codeSpanText: Resource = $r('app.color.rok_code_span_text');
  static readonly codeSpanBg: Resource = $r('app.color.rok_code_span_bg');
  static readonly glassFloating: Resource = $r('app.color.rok_glass_floating');
  static readonly glassComposer: Resource = $r('app.color.rok_glass_composer');
  static readonly glassChip: Resource = $r('app.color.rok_glass_chip');
  static readonly glassChipBorder: Resource = $r('app.color.rok_glass_chip_border');
  static readonly glassPhrase: Resource = $r('app.color.rok_glass_phrase');
  static readonly glassPhraseBorder: Resource = $r('app.color.rok_glass_phrase_border');
}

export const AVATAR_COLORS: Array<string> = [
  '#2563EB',
  '#7C3AED',
  '#059669',
  '#D97706',
  '#DB2777',
  '#0891B2',
  '#4F46E5'
];

export class RokTheme {
  private static readonly hexCache: Map<string, string> = new Map<string, string>();
  private static hexCacheRev: number = 0;

  /**
   * The #AARRGGBB value of a token in an explicit mode, for Canvas, StyledString and HTML, which
   * cannot take a Resource.
   */
  static hex(token: Resource, isDark: boolean): string {
    const rev = RokUiStateV2.connect().resourceRev;
    if (rev !== RokTheme.hexCacheRev) {
      RokTheme.hexCache.clear();
      RokTheme.hexCacheRev = rev;
    }
    const key = String(token.id) + (isDark ? ':dark' : ':light');
    const cached = RokTheme.hexCache.get(key);
    if (cached !== undefined) {
      return cached;
    }
    let argb: number;
    try {
      argb = RokResources.forColorMode(isDark).getColorSync(token.id);
    } catch {
      // A drawing helper must never throw out of build(): fall back to the mode the system is in,
      // then to a mid-grey that stays legible on either background.
      try {
        argb = RokResources.current().getColorSync(token.id);
      } catch {
        return '#FF808080';
      }
    }
    const value = '#' + (argb >>> 0).toString(16).padStart(8, '0').toUpperCase();
    RokTheme.hexCache.set(key, value);
    return value;
  }

  /**
   * Standard CSS color string (#RRGGBB or rgba(...)) converted from HarmonyOS #AARRGGBB token.
   */
  static cssHex(token: Resource, isDark: boolean): string {
    const aarrggbb = RokTheme.hex(token, isDark);
    if (aarrggbb.length === 9 && aarrggbb.startsWith('#')) {
      const aa = parseInt(aarrggbb.slice(1, 3), 16);
      const rrggbb = aarrggbb.slice(3);
      if (aa >= 255) {
        return '#' + rrggbb;
      }
      const r = parseInt(rrggbb.slice(0, 2), 16);
      const g = parseInt(rrggbb.slice(2, 4), 16);
      const b = parseInt(rrggbb.slice(4, 6), 16);
      return 'rgba(' + String(r) + ',' + String(g) + ',' + String(b) + ',' + (aa / 255).toFixed(3) + ')';
    }
    return aarrggbb;
  }

  static pickAvatarColor(seed: string, explicitColor: string): string {
    if (explicitColor && explicitColor.startsWith('#') && explicitColor.length >= 4) {
      return explicitColor;
    }
    let hash = 0;
    for (let i = 0; i < seed.length; i++) {
      hash = ((hash << 5) - hash + seed.charCodeAt(i)) | 0;
    }
    const idx = Math.abs(hash) % AVATAR_COLORS.length;
    return AVATAR_COLORS[idx];
  }
}
