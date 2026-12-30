import { accent, panel, pale, ink } from './Controls';

@Component
export struct DropChoice {
  @Prop title: string = '';
  @Prop selected: number = 0;
  @Prop labels: string[] = [];
  @Prop tag: string = '';
  @Prop dark: boolean = false;
  choose: (index: number) => void = () => {};

  build() {
    Row({space: 12}) {
      if (this.title) {
        Text(this.title).fontSize(15).fontColor(ink(this.dark)).fontWeight(FontWeight.Medium)
      }
      Select(this.labels.map((v: string): SelectOption => ({value: v})))
        .id(this.tag || this.title).layoutWeight(1).height(46)
        .value(this.labels[this.selected] || '请选择').selected(this.selected)
        .font({size: 15, weight: FontWeight.Medium}).fontColor(accent(this.dark))
        .backgroundColor(pale(this.dark)).menuBackgroundColor(panel(this.dark))
        .optionWidth(OptionWidthMode.FIT_TRIGGER).optionFontColor(ink(this.dark))
        .selectedOptionBgColor(pale(this.dark)).selectedOptionFontColor(accent(this.dark))
        .accessibilityText(this.title + '，' + (this.labels[this.selected] || '请选择'))
        .onSelect((i: number) => {
          this.getUIContext().getFocusController().clearFocus();
          if (i >= 0 && i < this.labels.length) this.choose(i);
        })
    }.width('100%')
  }
}
