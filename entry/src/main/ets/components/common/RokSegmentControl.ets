import {
  CapsuleSegmentButtonV2,
  ColorMetrics,
  LengthMetrics,
  SegmentButtonV2ItemOptions,
  SegmentButtonV2Items
} from '@kit.ArkUI';
import { RokColor } from '../../theme/RokTheme';

export interface RokSegmentItem {
  id: string;
  label: string;
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokSegmentControl {
  @Param items: Array<RokSegmentItem> = [];
  @Param selectedId: string = '';
  // Use the shared floating-glass surface tokens (same as search pill / floating buttons).
  @Param glass: boolean = false;
  @Event onChange: (id: string) => void = () => {};


  @Computed
  get segmentItems(): SegmentButtonV2Items {
    const opts: Array<SegmentButtonV2ItemOptions> = [];
    for (let i = 0; i < this.items.length; i++) {
      const opt: SegmentButtonV2ItemOptions = { text: this.items[i].label };
      opts.push(opt);
    }
    return new SegmentButtonV2Items(opts);
  }

  @Computed
  get selectedIdx(): number {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === this.selectedId) {
        return i;
      }
    }
    return 0;
  }

  build() {
    if (this.items.length >= 2) {
      CapsuleSegmentButtonV2({
        items: this.segmentItems,
        selectedIndex: this.selectedIdx,
        itemFontSize: LengthMetrics.fp(13),
        itemFontColor: ColorMetrics.resourceColor(RokColor.textSecondary),
        itemSelectedFontColor: ColorMetrics.resourceColor(RokColor.textPrimary),
        itemSelectedBackgroundColor: ColorMetrics.resourceColor(RokColor.bgElevated),
        buttonBackgroundColor: ColorMetrics.resourceColor(this.glass ? RokColor.glassFloating : RokColor.inputBg),
        buttonMinHeight: LengthMetrics.vp(38),
        buttonBorderRadius: LengthMetrics.vp(13),
        onItemClicked: (idx: number) => {
          if (idx >= 0 && idx < this.items.length && this.items[idx].id !== this.selectedId) {
            this.onChange(this.items[idx].id);
          }
        }
      })
    }
  }
}
