import { accentColor, selectionColor } from '../model/Theme';
import { Tool } from '../model/InkDrawing';
import { InkPreferences, ERASERS } from '../model/InkPreferences';
import { Action, InkGlyph } from './InkGlyph';

const LASSOS: string[] = ['自由套索', '矩形套索'];
const LASER_COLORS: string[] = ['#FF252D', '#FFDC00', '#27CB08'];

function hsvHex(h: number, s: number, v: number): string {
  let result = '#';
  for (const shift of [5, 3, 1]) {
    const k = (h / 60 + shift) % 6;
    const c = v * (1 - s * Math.max(0, Math.min(k, 4 - k, 1)));
    result += Math.round(255 * c).toString(16).padStart(2, '0');
  }
  return result.toUpperCase();
}

@Component
export struct InkColorPicker {
  @Prop initial: string = '';
  @Prop dark: boolean = false;
  onPick: (color: string) => void = () => {};
  onClose: () => void = () => {};
  onSample: () => void = () => {};
  @State private hue: number = 360;
  @State private saturation: number = 0;
  @State private inkValue: number = 0;
  @State private hexText: string = '';
  private side: number = 176;

  aboutToAppear(): void {
    this.readHex(this.initial || (this.dark ? '#F2F6F5' : '#142523'));
  }

  private readHex(hex: string): void {
    const r = parseInt(hex.slice(1, 3), 16) / 255;
    const g = parseInt(hex.slice(3, 5), 16) / 255;
    const b = parseInt(hex.slice(5, 7), 16) / 255;
    const peak = Math.max(r, g, b), d = peak - Math.min(r, g, b);
    if (d > 0) {
      const t = peak === r ? (g - b) / d : peak === g ? 2 + (b - r) / d : 4 + (r - g) / d;
      this.hue = (t + 6) % 6 * 60;
    }
    this.inkValue = peak;
    this.saturation = peak > 0 ? d / peak : 0;
    this.hexText = hex.toUpperCase();
  }

  private pickAt(e: TouchEvent, strip: boolean): void {
    e.stopPropagation();
    const p = e.changedTouches[0];
    if (!p || e.type === TouchType.Cancel) return;
    const y = Math.max(0, Math.min(1, p.y / this.side));
    if (strip) this.hue = 360 * (1 - y);
    else {
      this.saturation = Math.max(0, Math.min(1, p.x / this.side));
      this.inkValue = 1 - y;
    }
    this.hexText = hsvHex(this.hue, this.saturation, this.inkValue);
    if (e.type === TouchType.Up) this.onPick(this.hexText);
  }

  @Builder
  Marker(strip: boolean) {
    Row().width(18).height(18).borderRadius(9).border({width: 2, color: Color.White})
      .shadow({radius: 3, color: '#66000000'}).position({
        x: (strip ? 18 : this.saturation * this.side) - 9,
        y: (1 - (strip ? this.hue / 360 : this.inkValue)) * this.side - 9
      }).hitTestBehavior(HitTestMode.None)
  }

  build() {
    Column({space: 12}) {
      Row() {
        Button('‹', {type: ButtonType.Normal}).fontSize(30).width(38).height(32).padding(0)
          .backgroundColor(Color.Transparent).fontColor(this.dark ? '#FFFFFF' : '#192321')
          .accessibilityText('返回').onClick(() => { this.onClose(); })
        Blank()
        Button('自动墨色').height(30).fontSize(13).fontColor(accentColor(this.dark)).backgroundColor(selectionColor(this.dark))
          .onClick(() => { this.onPick(''); this.onClose(); })
      }.width('100%')
      Row({space: 20}) {
        Stack({alignContent: Alignment.TopStart}) {
          Row().width('100%').height('100%').linearGradient({direction: GradientDirection.Right,
            colors: [['#FFFFFF', 0], [hsvHex(this.hue, 1, 1), 1]]})
          Row().width('100%').height('100%').linearGradient({direction: GradientDirection.Bottom,
            colors: [['#00000000', 0], ['#FF000000', 1]]})
          this.Marker(false)
        }.width(this.side).height(this.side).clip(true)
          .onTouch((e: TouchEvent) => { this.pickAt(e, false); })
        Stack({alignContent: Alignment.TopStart}) {
          Row().width(36).height(this.side).linearGradient({direction: GradientDirection.Bottom,
            colors: [['#FF0000', 0], ['#FF00FF', 1 / 6], ['#0000FF', 2 / 6], ['#00FFFF', 0.5],
              ['#00FF00', 4 / 6], ['#FFFF00', 5 / 6], ['#FF0000', 1]]})
          this.Marker(true)
        }.width(36).height(this.side).clip(true).onTouch((e: TouchEvent) => { this.pickAt(e, true); })
      }
      Row({space: 12}) {
        Row().width(76).height(28).borderRadius(3).backgroundColor(hsvHex(this.hue, this.saturation, this.inkValue))
          .border({width: 0.5, color: '#508F9DAE'})
        TextInput({text: this.hexText}).width(96).height(32).borderRadius(5).fontSize(14).padding(4)
          .textAlign(TextAlign.Center).maxLength(7).fontColor(this.dark ? '#FFFFFF' : '#142523')
          .backgroundColor(this.dark ? '#43494A' : '#F0F1F1').onChange((value: string) => {
            this.hexText = value;
            if (/^#?[0-9a-fA-F]{6}$/.test(value)) {
              this.readHex(value.startsWith('#') ? value : '#' + value);
              this.onPick(this.hexText);
            }
          })
        Button({type: ButtonType.Normal}) { InkGlyph({code: Action.Dropper, dark: this.dark}) }
          .width(36).height(36).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('从画布取色').onClick(() => { this.onSample(); })
      }
    }.width('100%').padding({top: 6, bottom: 10})
  }
}

@Component
export struct InkModes {
  @Link prefs: InkPreferences;
  @Prop erasing: boolean = false;
  @Prop dark: boolean = false;
  @Prop compact: boolean = false;
  onSave: () => void = () => {};
  @State private rowWidth: number = 0;

  private modeIndex(): number {
    return this.erasing ? this.prefs.eraserMode : (this.prefs.rectangle ? 1 : 0);
  }

  private setMode(i: number): void {
    if (this.modeIndex() === i) return;
    if (this.erasing) this.prefs.eraserMode = i;
    else this.prefs.rectangle = i === 1;
    this.onSave();
  }

  private symbolFor(i: number): number {
    if (!this.erasing) return i === 0 ? Action.Free : Tool.Select;
    return i === 0 ? Action.Point : i === 1 ? Action.Stroke : Tool.Eraser;
  }

  build() {
    Stack({alignContent: Alignment.Start}) {
      Row().width(Math.max(0, this.rowWidth / (this.erasing ? 3 : 2) - 4))
        .height(this.compact ? 42 : 65).borderRadius(11).backgroundColor(selectionColor(this.dark))
        .translate({x: 2 + this.modeIndex() * this.rowWidth / (this.erasing ? 3 : 2)})
        .animation({duration: 145, curve: Curve.EaseOut}).hitTestBehavior(HitTestMode.None)
      Row() {
        ForEach(this.erasing ? ERASERS : LASSOS, (name: string, i: number) => {
          Column({space: 5}) {
            InkGlyph({code: this.symbolFor(i), dark: this.dark, tint: this.modeIndex() === i ? accentColor(this.dark) : ''})
            if (!this.compact) {
              Text(name).fontSize(14).fontColor(this.modeIndex() === i ? accentColor(this.dark) :
                (this.dark ? '#F2F6F5' : '#142523'))
            }
          }.justifyContent(FlexAlign.Center).layoutWeight(1).height(this.compact ? 42 : 65)
            .accessibilityText(name).onClick(() => { this.setMode(i); })
        })
      }.width('100%')
    }.width('100%').height(this.compact ? 42 : 65)
      .onAreaChange((old: Area, area: Area) => { this.rowWidth = Number(area.width); })
      .onTouch((e: TouchEvent) => {
        if (this.compact || !this.rowWidth || !e.changedTouches.length || e.type === TouchType.Cancel) return;
        const count = this.erasing ? 3 : 2;
        const i = Math.max(0, Math.min(count - 1, Math.floor(e.changedTouches[0].x * count / this.rowWidth)));
        if (i !== this.modeIndex()) this.setMode(i);
      })
  }
}

@Component
export struct LaserControls {
  @Link prefs: InkPreferences;
  @Prop dark: boolean = false;
  onSave: () => void = () => {};

  @Builder
  LaserMode(point: boolean) {
    Button({type: ButtonType.Normal}) {
      if (point) {
        Row().width(12).height(12).borderRadius(6).backgroundColor(this.dark ? '#F8FBFB' : '#121615')
          .shadow({radius: 6, color: this.dark ? '#AAFFFFFF' : '#88000000'})
      } else {
        InkGlyph({code: Action.Trail, dark: this.dark})
      }
    }.width(42).height(42).padding(0).borderRadius(11)
      .backgroundColor(this.prefs.laserPoint === point ? selectionColor(this.dark) : Color.Transparent)
      .accessibilityText(point ? '激光光点' : '激光轨迹')
      .onClick(() => { this.prefs.laserPoint = point; this.onSave(); })
  }

  build() {
    Row() {
      this.LaserMode(true)
      this.LaserMode(false)
      ForEach(LASER_COLORS, (color: string) => {
        Button({type: ButtonType.Circle}) {
          if (this.prefs.colors[Tool.Laser] === color) {
            Row().width(16).height(16).borderRadius(8).backgroundColor('#FFFFFF')
          }
        }.width(this.prefs.colors[Tool.Laser] === color ? 32 : 23)
          .height(this.prefs.colors[Tool.Laser] === color ? 32 : 23).padding(0).backgroundColor(color)
          .accessibilityText(color).onClick(() => { this.prefs.setColor(Tool.Laser, color); this.onSave(); })
      })
    }.width('100%').height(44).justifyContent(FlexAlign.SpaceAround)
  }
}
