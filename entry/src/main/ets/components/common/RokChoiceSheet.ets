import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokBotAvatar } from './RokBotComponents';

export interface RokChoiceOption {
  id: string;
  title: string;
  subtitle: string;
  badgeText?: string;
  agentId?: string;
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokChoiceSheet {
  @Param subtitle: string = '';
  @Param multiSelect: boolean = false;
  @Param options: Array<RokChoiceOption> = [];
  @Param selectedIds: Array<string> = [];
  @Event onSelectSingle: (selectedId: string) => void = () => {};
  @Event onConfirmMulti: (selectedIds: Array<string>) => void = () => {};
  @Event onClose: () => void = () => {};

  @Local filterText: string = '';
  @Local workingSelected: Array<string> = [];

  aboutToAppear(): void {
    this.workingSelected = this.selectedIds.slice();
  }

  @Monitor('selectedIds')
  onSelectedIdsChanged(): void {
    this.workingSelected = this.selectedIds.slice();
  }


  private isSelected(id: string): boolean {
    return this.workingSelected.includes(id);
  }

  private toggleItem(id: string): void {
    if (!this.multiSelect) {
      this.workingSelected = [id];
      this.onSelectSingle(id);
      this.onClose();
      return;
    }
    if (this.workingSelected.includes(id)) {
      this.workingSelected = this.workingSelected.filter((item: string): boolean => item !== id);
    } else {
      this.workingSelected = this.workingSelected.concat([id]);
    }
  }

  @Computed
  get filteredOptions(): Array<RokChoiceOption> {
    const q = this.filterText.trim().toLowerCase();
    if (q.length === 0) {
      return this.options;
    }
    return this.options.filter((opt: RokChoiceOption): boolean =>
      opt.title.toLowerCase().includes(q) ||
      opt.subtitle.toLowerCase().includes(q) ||
      opt.id.toLowerCase().includes(q)
    );
  }

  build() {
    Column() {
      if (this.multiSelect) {
        Row() {
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(13)
              .fontColor(RokColor.textSecondary)
              .layoutWeight(1)
          } else {
            Blank()
          }
          Button(RBL($r('app.string.done')))
            .height(34)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(RokColor.accentText)
            .backgroundColor(RokColor.accent)
            .borderRadius(17)
            .onClick(() => {
              this.onConfirmMulti(this.workingSelected);
              this.onClose();
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 10 })
      }

      if (this.options.length > 6) {
        Search({
          value: this.filterText,
          placeholder: RBL($r('app.string.filter_options'))
        })
          .width('90%')
          .height(38)
          .backgroundColor(RokColor.inputBg)
          .fontColor(RokColor.textPrimary)
          .placeholderColor(RokColor.textTertiary)
          .margin({ bottom: 10 })
          .onChange((val: string) => {
            this.filterText = val;
          })
      }

      List({ space: 8 }) {
        Repeat<RokChoiceOption>(this.filteredOptions)
          .each((ri: RepeatItem<RokChoiceOption>) => {
            ListItem() {
              Row({ space: 12 }) {
                if (ri.item.agentId && ri.item.agentId.length > 0) {
                  RokBotAvatar({
                    agentId: ri.item.agentId,
                    fallbackName: ri.item.title,
                    avatarSize: 34,
                    animate: false,
                    hideStatusBadge: true
                  })
                }
                Column() {
                  Row({ space: 8 }) {
                    Text(ri.item.title)
                      .fontSize(15)
                      .fontWeight(this.isSelected(ri.item.id) ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(RokColor.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (ri.item.badgeText && ri.item.badgeText.length > 0) {
                      Text(ri.item.badgeText)
                        .fontSize(11)
                        .fontColor(RokColor.textSecondary)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .backgroundColor(RokColor.accentSoft)
                        .borderRadius(6)
                    }
                  }
                  if (ri.item.subtitle.length > 0) {
                    Text(ri.item.subtitle)
                      .fontSize(12)
                      .fontColor(RokColor.textSecondary)
                      .margin({ top: 3 })
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (this.multiSelect) {
                  Checkbox({ name: ri.item.id, group: 'rokChoiceMulti' })
                    .select(this.isSelected(ri.item.id))
                    .selectedColor(RokColor.accent)
                    .shape(CheckBoxShape.CIRCLE)
                    .hitTestBehavior(HitTestMode.None)
                } else {
                  Radio({ value: ri.item.id, group: 'rokChoiceSingle' })
                    .checked(this.isSelected(ri.item.id))
                    .hitTestBehavior(HitTestMode.None)
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 13, bottom: 13 })
              .backgroundColor(RokColor.cardBg)
              .borderRadius(18)
              .border({
                width: 1,
                color: this.isSelected(ri.item.id) ? RokColor.accent : RokColor.cardBorder
              })
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => this.toggleItem(ri.item.id))
            }
          })
          .key((opt: RokChoiceOption) => opt.id)
          .virtualScroll({
            totalCount: this.filteredOptions.length,
            reusable: true,
            memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 24 })
      .edgeEffect(EdgeEffect.Spring)
      .constraintSize({ maxHeight: 380 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .backgroundColor(RokColor.bgElevated)
  }
}
