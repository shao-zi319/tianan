import { LengthMetrics } from '@kit.ArkUI';
import { accentColor, iconFilter, selectionColor } from '../model/Theme';
import { SelectionAccessibility } from '../pages/SelectionAccessibility';

export function ink(dark: boolean): string { return dark ? '#F2F6F5' : '#152120'; }
export function dim(dark: boolean): string { return dark ? '#B0BFBB' : '#566864'; }
export function canvas(dark: boolean): string { return dark ? '#101516' : '#F9FBFA'; }
export function panel(dark: boolean): string { return dark ? '#1E2425' : '#FFFFFF'; }
export function layer(dark: boolean): string { return dark ? '#252B2C' : '#EFF3F2'; }
export function edge(dark: boolean): string { return dark ? '#343A3B' : '#E5EAE9'; }
export function accent(dark: boolean): string { return accentColor(dark); }
export function pale(dark: boolean): string { return selectionColor(dark); }
export function warn(dark: boolean): string { return dark ? '#FFCA82' : '#975107'; }
export function sand(dark: boolean): string { return dark ? '#473625' : '#FFF1DA'; }
export function danger(dark: boolean): string { return dark ? '#FFACA7' : '#AD3632'; }
export function rose(dark: boolean): string { return dark ? '#472826' : '#FCE8E5'; }
export function contrast(dark: boolean): string { return dark ? '#082D25' : '#FFFFFF'; }

export function pressEffect(motion: boolean, scale: number = 0.97): ClickEffect | null {
  return motion ? {level: ClickEffectLevel.LIGHT, scale: scale} : null;
}

// Draw the original 24-unit chevron as geometry. High-density phone renderers
// can clip its SVG mask when the button has an immersive material.
@Component
export struct BackMark {
  @Prop color: string = '#006F60';

  build() {
    Polyline().width(22).height(22).points([[13.75, 4.58], [7.33, 11], [13.75, 17.42]])
      .fill(Color.Transparent).stroke(this.color).strokeWidth(1.7)
      .strokeLineCap(LineCapStyle.Round).strokeLineJoin(LineJoinStyle.Round).accessibilityLevel('no')
  }
}

@Component
export struct Icon {
  @Prop src: Resource;
  @Prop color: string = '#006F60';
  @Prop scaleVp: number = 21;

  build() {
    Image(this.src).width(this.scaleVp).height(this.scaleVp).objectFit(ImageFit.Contain)
      .colorFilter(iconFilter(this.color)).draggable(false).accessibilityLevel('no')
  }
}

@Component
export struct SectionTitle {
  @StorageProp('shoreMotion') motion: boolean = true;
  @Prop title: string;
  @Prop action: string = '';
  @Prop dark: boolean = false;
  onAction: () => void = () => {};

  build() {
    Row({space: 8}) {
      Text(this.title).fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).layoutWeight(1)
      if (this.action) {
        Row({space: 3}) {
          Text(this.action).fontSize(14).fontWeight(FontWeight.Medium).fontColor(accent(this.dark))
          Icon({src: $r('app.media.ic_arrow'), scaleVp: 15, color: accent(this.dark)})
        }.constraintSize({minHeight: 38}).clickEffect(pressEffect(this.motion)).onClick(this.onAction).accessibilityGroup(true)
      }
    }.width('100%').constraintSize({minHeight: 32}).margin({top: 6})
  }
}

@Component
export struct LineText {
  @Prop text: string;
  @Prop dark: boolean = false;
  @Prop tone: string = '';
  @Prop scaleVp: number = 14;

  build() {
    Text(this.text).width('100%').fontSize(this.scaleVp).lineHeight(Math.ceil(this.scaleVp * 1.55)).fontColor(
      this.tone === 'warn' ? warn(this.dark) : this.tone === 'danger' ? danger(this.dark) :
      this.tone === 'accent' ? accent(this.dark) : this.tone === 'ink' ? ink(this.dark) : dim(this.dark))
  }
}

@Component
export struct Action {
  @StorageProp('shoreMotion') motion: boolean = true;
  @Prop label: string;
  @Prop dark: boolean = false;
  @Prop kind: string = 'primary';
  @Prop compact: boolean = false;
  @Prop disabled: boolean = false;
  @Prop tag: string = '';
  onTap: () => void = () => {};

  private fill(): string {
    if (this.kind === 'danger') return rose(this.dark);
    if (this.kind === 'soft') return pale(this.dark);
    if (this.kind === 'white') return '#FFFFFF';
    if (this.kind === 'neutral') return layer(this.dark);
    if (this.kind === 'text') return '#00000000';
    return accent(this.dark);
  }

  private color(): string {
    if (this.kind === 'danger') return danger(this.dark);
    if (this.kind === 'white') return '#075E53';
    if (this.kind === 'neutral') return ink(this.dark);
    if (this.kind === 'primary') return contrast(this.dark);
    return accent(this.dark);
  }

  build() {
    Button({type: ButtonType.Normal}) {
      Text(this.label).fontColor(this.color()).fontSize(this.compact ? 14 : 16)
        .fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
        .maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
    }.id(this.tag || this.label).width(this.compact ? 'auto' : '100%')
      .padding({left: this.compact ? 13 : 12, right: this.compact ? 13 : 12, top: 8, bottom: 8})
      .constraintSize({minHeight: this.compact ? 38 : 48}).borderRadius(this.compact ? 12 : 15)
      .backgroundColor(this.fill()).opacity(this.disabled ? 0.46 : 1).enabled(!this.disabled)
      .accessibilityText(this.label).clickEffect(pressEffect(this.motion)).onClick(this.onTap)
  }
}

@Component
export struct Chip {
  @StorageProp('shoreMotion') motion: boolean = true;
  @Prop label: string;
  @Prop active: boolean = false;
  @Prop dark: boolean = false;
  @Prop disabled: boolean = false;
  onTap: () => void = () => {};

  build() {
    Button({type: ButtonType.Normal}) {
      Text(this.label).fontSize(14).fontWeight(this.active ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.active ? accent(this.dark) : dim(this.dark)).maxLines(2)
    }.padding({left: 13, right: 13, top: 7, bottom: 7}).constraintSize({minHeight: 37})
      .borderRadius(12).backgroundColor(this.active ? pale(this.dark) : layer(this.dark))
      .border({width: 1, radius: 12, color: this.active ? accent(this.dark) : Color.Transparent})
      .enabled(!this.disabled).opacity(this.disabled ? 0.5 : 1)
      .attributeModifier(new SelectionAccessibility(this.label, this.active))
      .clickEffect(pressEffect(this.motion)).onClick(this.onTap).id(this.label)
  }
}

@Component
export struct Choice {
  @Prop options: string[];
  @Prop selected: string;
  @Prop dark: boolean = false;
  select: (value: string) => void = () => {};

  build() {
    Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
      ForEach(this.options, (option: string) => {
        Chip({label: option, dark: this.dark, active: this.selected === option, onTap: () => this.select(option)})
      }, (option: string) => option)
    }.width('100%')
  }
}

@Component
export struct Field {
  @Prop title: string = '';
  @Prop value: string = '';
  @Prop hint: string = '';
  @Prop dark: boolean = false;
  @Prop lines: number = 1;
  @Prop max: number = 160;
  @Prop secret: boolean = false;
  @Prop numeric: boolean = false;
  @Prop tag: string = '';
  edit: (value: string) => void = () => {};

  build() {
    Column({space: 8}) {
      if (this.title) {
        Text(this.title).fontColor(ink(this.dark)).fontSize(15).fontWeight(FontWeight.Medium)
      }
      if (this.lines > 1) {
        TextArea({text: this.value, placeholder: this.hint}).height(this.lines * 23 + 28)
          .fontSize(15).lineHeight(23).fontColor(ink(this.dark)).placeholderColor(dim(this.dark)).caretColor(accent(this.dark))
          .backgroundColor(panel(this.dark)).border({width: 1, color: edge(this.dark), radius: 14})
          .padding(14).maxLength(this.max).onChange(this.edit).id(this.tag || this.title || this.hint)
          .accessibilityText(this.title || this.hint)
      } else {
        TextInput({text: this.value, placeholder: this.hint}).height(49).fontSize(15)
          .type(this.secret ? InputType.Password : this.numeric ? InputType.Number : InputType.Normal)
          .enableAutoFill(!this.secret).copyOption(this.secret ? CopyOptions.None : CopyOptions.LocalDevice)
          .fontColor(ink(this.dark)).placeholderColor(dim(this.dark)).caretColor(accent(this.dark))
          .backgroundColor(panel(this.dark)).border({width: 1, color: edge(this.dark), radius: 14})
          .padding({left: 14, right: 14}).maxLength(this.max).onChange(this.edit).id(this.tag || this.title || this.hint)
          .accessibilityText(this.title || this.hint)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct ItemRow {
  @StorageProp('shoreMotion') motion: boolean = true;
  @Prop title: string;
  @Prop subtitle: string = '';
  @Prop value: string = '';
  @Prop dark: boolean = false;
  @Prop icon: Resource = $r('app.media.ic_layers');
  @Prop kind: string = '';
  @Prop flat: boolean = false;
  @Prop showIcon: boolean = true;
  @Prop arrow: boolean = true;
  @Prop tag: string = '';
  onTap: () => void = () => {};

  build() {
    Row({space: 12}) {
      if (this.showIcon) {
        Stack() {
          Icon({src: this.icon, color: this.kind === 'warn' ? warn(this.dark) : this.kind === 'danger' ?
            danger(this.dark) : accent(this.dark), scaleVp: 21})
        }.width(40).height(40).borderRadius(13)
          .backgroundColor(this.kind === 'warn' ? sand(this.dark) : this.kind === 'danger' ?
            rose(this.dark) : pale(this.dark))
      }
      Column({space: 5}) {
        Text(this.title).fontSize(16).fontColor(ink(this.dark)).fontWeight(FontWeight.Medium).maxLines(2)
          .textOverflow({overflow: TextOverflow.Ellipsis})
        if (this.subtitle) {
          Text(this.subtitle).fontSize(13).lineHeight(19).fontColor(dim(this.dark)).maxLines(3)
            .textOverflow({overflow: TextOverflow.Ellipsis})
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.value) {
        Text(this.value).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.kind === 'warn' ?
          warn(this.dark) : accent(this.dark)).constraintSize({maxWidth: '31%'}).maxLines(2)
      }
      if (this.arrow) { Icon({src: $r('app.media.ic_arrow'), color: dim(this.dark), scaleVp: 16}) }
    }.padding({left: this.flat ? 0 : 16, right: this.flat ? 0 : 15, top: 15, bottom: 15})
      .width('100%').backgroundColor(this.flat ? Color.Transparent : panel(this.dark)).borderRadius(this.flat ? 0 : 18)
      .id(this.tag || this.title).clickEffect(pressEffect(this.motion)).onClick(this.onTap).accessibilityGroup(true)
  }
}

@Component
export struct Metric {
  @Prop label: string;
  @Prop value: string;
  @Prop dark: boolean = false;
  @Prop colorful: boolean = false;

  build() {
    Column({space: 6}) {
      Text(this.value).fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.colorful ? accent(this.dark) : ink(this.dark))
        .maxLines(1).minFontSize(15).maxFontSize(23)
      Text(this.label).fontSize(13).fontColor(dim(this.dark)).maxLines(2).textAlign(TextAlign.Center)
    }.width('100%').padding({top: 4, bottom: 4})
  }
}

@Component
export struct SwitchRow {
  @Prop title: string;
  @Prop note: string = '';
  @Prop active: boolean = false;
  @Prop dark: boolean = false;
  change: (value: boolean) => void = () => {};

  build() {
    Row({space: 14}) {
      Column({space: 4}) {
        Text(this.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
        if (this.note) { LineText({text: this.note, dark: this.dark, scaleVp: 13}) }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({type: ToggleType.Switch, isOn: this.active}).selectedColor(accent(this.dark))
        .onChange(this.change).accessibilityText(this.title)
    }.width('100%').padding(16).backgroundColor(panel(this.dark)).borderRadius(16)
  }
}

@Component
export struct Hint {
  @Prop text: string;
  @Prop dark: boolean = false;
  @Prop warning: boolean = false;
  build() {
    Row() {
      LineText({text: this.text, dark: this.dark, tone: this.warning ? 'warn' : 'accent'})
    }.width('100%').padding(15).backgroundColor(this.warning ? sand(this.dark) : pale(this.dark)).borderRadius(15)
  }
}
