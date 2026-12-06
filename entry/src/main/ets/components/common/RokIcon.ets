// Pure HarmonyOS SDK 26 GPU SymbolGlyph icon component (zero runtime regex/path scaling).
import { RokColor } from '../../theme/RokTheme';

function resolveSystemSymbol(name: string): Resource {
  switch (name) {
    case 'plus': return $r('sys.symbol.plus');
    case 'search': return $r('sys.symbol.magnifyingglass');
    case 'send':
    case 'arrowUp': return $r('sys.symbol.arrow_up');
    case 'arrowDown': return $r('sys.symbol.arrow_down');
    case 'stop': return $r('sys.symbol.stop_circle_fill');
    case 'mic': return $r('sys.symbol.mic');
    case 'phone': return $r('sys.symbol.phone');
    case 'phoneOff': return $r('sys.symbol.phone_down_fill');
    case 'paperclip': return $r('sys.symbol.paperclip');
    case 'folder': return $r('sys.symbol.folder');
    case 'chevronRight': return $r('sys.symbol.chevron_right');
    case 'chevronLeft': return $r('sys.symbol.chevron_left');
    case 'chevronDown': return $r('sys.symbol.chevron_down');
    case 'chevronUp': return $r('sys.symbol.chevron_up');
    case 'close': return $r('sys.symbol.xmark');
    case 'check': return $r('sys.symbol.checkmark');
    case 'monitor': return $r('sys.symbol.display');
    case 'globe': return $r('sys.symbol.globe_badge_heart');
    case 'lock': return $r('sys.symbol.lock');
    case 'share': return $r('sys.symbol.share');
    case 'copy': return $r('sys.symbol.plus_square_on_square');
    case 'refresh': return $r('sys.symbol.arrow_clockwise');
    case 'trash': return $r('sys.symbol.trash');
    case 'pin': return $r('sys.symbol.pin');
    case 'bell': return $r('sys.symbol.bell');
    case 'sparkles': return $r('sys.symbol.wand_and_stars');
    case 'scan': return $r('sys.symbol.qrcode');
    case 'scanFrame': return $r('sys.symbol.barcode_viewfinder');
    case 'shield': return $r('sys.symbol.shield_checkered');
    case 'chart': return $r('sys.symbol.histogram');
    case 'trendLine': return $r('sys.symbol.data_line');
    case 'layers': return $r('sys.symbol.square_stack_3d');
    case 'code': return $r('sys.symbol.code');
    case 'terminal': return $r('sys.symbol.code_square');
    case 'play': return $r('sys.symbol.play_fill');
    case 'users': return $r('sys.symbol.person_2');
    case 'download': return $r('sys.symbol.download');
    case 'upload': return $r('sys.symbol.upload');
    case 'more': return $r('sys.symbol.dot_grid_1x2');
    case 'clock': return $r('sys.symbol.clock');
    case 'reply': return $r('sys.symbol.arrowshape_turn_up_left');
    case 'pencil': return $r('sys.symbol.pencil_line');
    case 'grid': return $r('sys.symbol.square_grid_2x2');
    case 'bolt': return $r('sys.symbol.bolt');
    case 'eye': return $r('sys.symbol.eye');
    case 'alert': return $r('sys.symbol.exclamationmark_triangle');
    case 'link': return $r('sys.symbol.link');
    case 'tabArrow': return $r('sys.symbol.arrow_right_to_line');
    case 'wrap': return $r('sys.symbol.return_down_left');
    case 'cpu':
    case 'bot': return $r('sys.symbol.robot');
    default: return $r('sys.symbol.wand_and_stars');
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokIcon {
  @Param name: string = 'bot';
  @Param iconSize: number = 18;
  @Param color: ResourceColor = RokColor.textPrimary;
  @Param weight: FontWeight = FontWeight.Regular;

  build() {
    SymbolGlyph(resolveSystemSymbol(this.name))
      .fontSize(this.iconSize)
      .fontColor([this.color])
      .fontWeight(this.weight)
      .renderingStrategy(SymbolRenderingStrategy.SINGLE)
  }
}
