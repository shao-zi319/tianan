import { accentColor, selectionColor } from '../model/Theme';
import { InkColorPicker, InkModes, LaserControls } from './InkOptions';
import { Tool, TOOL_NAMES } from '../model/InkDrawing';
import { InkCommands, InkPreferences, FavoritePen, NIB_NAMES, isBrush, minInkWidth, maxInkWidth } from '../model/InkPreferences';
import { InkPad } from '../model/InkPad';
import { InkInspector } from './InkInspector';
import { InkGlyph, Action } from './InkGlyph';

const MAIN: number[] = [Tool.Pen, Tool.Pencil, Tool.Highlight, Tool.Eraser, Tool.Select, Tool.Shape];
// Size from the viewport and the regular pen layout, independent of the active shortcuts.
const STRIP_CELLS: number = 17;

interface PopupVisibility { isVisible: boolean; }

@Component
export struct InkStrip {
  @Link prefs: InkPreferences;
  @Link tool: Tool;
  @Link wheel: boolean;
  @Prop dark: boolean = false;
  @Prop canUndo: boolean = false;
  @Prop canRedo: boolean = false;
  @Prop screenHeight: number = 700;
  pad: InkPad = new InkPad();
  commands: InkCommands = new InkCommands();
  onSave: () => void = () => {};
  onEdit: () => void = () => {};
  @State private opened: number = -1;
  @State private available: number = 0;
  @State private widthSlot: number = -1;
  @State private colorSlot: number = -1;

  private penShortcuts(): boolean {
    return isBrush(this.tool) || this.tool === Tool.Shape;
  }

  private cell(): number {
    return Math.min(66, Math.max(46, (this.available - 32) / STRIP_CELLS));
  }

  private fg(): string { return this.dark ? '#F0F5F5' : '#131619'; }
  private target(): Tool { return this.penShortcuts() ? this.tool : this.prefs.brush; }
  private iconCode(id: number): number {
    if (id === Tool.Select && !this.prefs.rectangle) return Action.Free;
    if (id === Tool.Eraser && this.prefs.eraserMode === 0) return Action.Point;
    if (id === Tool.Eraser && this.prefs.eraserMode === 1) return Action.Stroke;
    return id;
  }

  private label(id: number): string {
    if (id === Tool.Pen) return NIB_NAMES[this.prefs.nib];
    if (id === Action.Finger) return this.prefs.fingers ? '手指书写已开启' : '手指书写已关闭，双指缩放，单指上下拖动，放大后可左右平移';
    if (id === Action.Wheel) return '手写轮盘';
    if (id === Tool.Shape) return this.prefs.shape === '智能' ? '一笔成形' : this.prefs.shape;
    return TOOL_NAMES[id];
  }

  private chosen(id: number): boolean {
    if (id === Action.Finger) return !this.prefs.fingers;
    if (id === Action.Wheel) return this.wheel;
    return this.opened === id || id === this.tool;
  }

  private usable(id: number): boolean {
    if (id === Tool.Undo) return this.canUndo;
    if (id === Tool.Redo) return this.canRedo;
    return true;
  }

  private clearLines(): void {
    this.opened = -1;
    this.getUIContext().showAlertDialog({
      title: '清空本页笔划？', message: '保留文字框、图片、附件和贴纸，可以撤销。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '清空笔划', action: () => { if (this.pad.clearStrokes()) this.onEdit(); }}
    });
  }

  private pressTool(id: number): void {
    this.pad.endStroke();
    if (id === Action.Wheel) { this.wheel = !this.wheel; return; }
    this.wheel = false;
    if (id === Tool.Shape || (id === this.tool && ((id >= Tool.Pen && id <= Tool.Select) || id === Tool.Laser))) {
      if (id === Tool.Shape && this.tool !== Tool.Shape) this.commands.choose(Tool.Shape);
      this.opened = this.opened === id ? -1 : id;
    } else if (id === Action.Finger) {
      this.prefs.fingers = !this.prefs.fingers;
      this.onSave();
    } else {
      this.commands.choose(id as Tool);
    }
  }

  private selectFavorite(f: FavoritePen): void {
    if (this.tool !== f.tool) this.commands.choose(f.tool);
    if (f.tool === Tool.Pen) this.prefs.nib = f.nib;
    this.prefs.setWidth(f.tool, f.width);
    this.prefs.setColor(f.tool, f.color);
    this.prefs.setOpacity(f.tool, f.opacity);
    this.onSave();
  }

  private quickWidth(i: number): number {
    return this.prefs.quickWidths[this.prefs.slot(this.target(), Math.max(0, i))];
  }

  private quickColor(i: number): string {
    return this.prefs.quickColors[this.prefs.slot(this.target(), Math.max(0, i))];
  }

  private widthChosen(index: number): boolean {
    return Math.abs(this.prefs.widths[this.target()] - this.quickWidth(index)) < 0.05;
  }

  private colorChosen(index: number): boolean {
    return this.prefs.colors[this.target()] === this.quickColor(index);
  }

  @Builder
  WidthMenu() {
    Column() {
      Row() {
        Text('粗细').fontSize(16).fontColor(this.fg())
        Blank()
        Text(String(Number(this.quickWidth(this.widthSlot).toFixed(1)))).fontColor(this.fg()).opacity(0.7)
      }.width('100%')
      Slider({value: this.quickWidth(this.widthSlot), min: minInkWidth(this.target()),
        max: maxInkWidth(this.target()), step: this.target() === Tool.Highlight ? 1 : 0.1})
        .height(38).width('100%').selectedColor(accentColor(this.dark))
        .onChange((value: number, mode: SliderChangeMode) => {
          if (this.widthSlot < 0) return;
          this.prefs.updatePreset(this.target(), this.widthSlot, value);
          if (mode === SliderChangeMode.Click || mode === SliderChangeMode.End) this.onSave();
        })
    }.padding(16).width('100%')
  }

  @Builder
  ColorMenu() {
    Column() {
      InkColorPicker({initial: this.quickColor(this.colorSlot), dark: this.dark,
        onPick: (color: string) => {
          if (this.colorSlot < 0) return;
          this.prefs.setColor(this.target(), color, this.colorSlot);
          this.onSave();
        },
        onClose: () => { this.colorSlot = -1; },
        onSample: () => { this.commands.sample(this.colorSlot); this.colorSlot = -1; }})
    }.width('100%').padding({left: 16, right: 16, bottom: 8})
  }

  @Builder
  Menu() {
    InkInspector({prefs: $prefs, targetTool: this.opened < 0 ? Tool.Pen : this.opened as Tool, dark: this.dark,
      limitHeight: Math.max(160, this.screenHeight * 0.62),
      onSave: () => { this.onSave(); },
      onFilter: () => { this.pad.deselect(); },
      onSample: () => { this.opened = -1; this.commands.sample(); },
      onPickShape: () => { this.opened = -1; },
      onClearLines: () => { this.clearLines(); }})
  }

  @Builder
  Item(code: number) {
    Button({type: ButtonType.Normal}) {
      InkGlyph({code: this.iconCode(code), nib: this.prefs.nib, diagram: this.prefs.shape, dark: this.dark,
        tint: this.chosen(code) ? accentColor(this.dark) : '', marked: code === Action.Finger && !this.prefs.fingers})
        .scale({x: 1.16, y: 1.16})
    }.height(42).width(42).borderRadius(11).padding(0)
      .backgroundColor(this.chosen(code) ? selectionColor(this.dark) : Color.Transparent)
      .opacity(this.usable(code) ? 1 : 0.23).enabled(this.usable(code))
      .margin({left: (this.cell() - 42) / 2, right: (this.cell() - 42) / 2})
      .accessibilityText(this.label(code)).id('ink-strip-' + code).onClick(() => { this.pressTool(code); })
      .bindPopup(this.opened === code, {
        builder: this.Menu, placement: Placement.Bottom, enableArrow: false, autoCancel: true,
        width: code === Tool.Shape ? 320 : 286, radius: 22, targetSpace: 8, popupColor: this.dark ? '#292E32' : '#FFFFFF',
        onStateChange: (state: PopupVisibility) => { if (!state.isVisible && this.opened === code) this.opened = -1; }
      })
  }

  @Builder
  Separator() {
    Divider().vertical(true).height(24).strokeWidth(0.7).color(this.dark ? '#4D5255' : '#DCDFE1')
      .margin({left: 4, right: 4})
  }

  @Builder
  PenShortcuts() {
    ForEach([0, 1, 2], (i: number) => {
      Button({type: ButtonType.Normal}) {
        InkGlyph({code: Tool.Width, dark: this.dark, weight: [1, 3, 6][i], tint: this.widthChosen(i) ? accentColor(this.dark) : ''})
      }.height(42).width(42).borderRadius(11).padding(0)
        .margin({left: (this.cell() - 42) / 2, right: (this.cell() - 42) / 2})
        .backgroundColor(this.widthChosen(i) ?
          selectionColor(this.dark) : Color.Transparent)
        .accessibilityText('笔宽 ' + this.quickWidth(i)).onClick(() => {
          this.wheel = false;
          if (this.widthChosen(i)) this.widthSlot = i;
          else { this.prefs.setWidth(this.target(), this.quickWidth(i)); this.onSave(); }
        })
        .bindPopup(this.widthSlot === i, {
          builder: this.WidthMenu, placement: Placement.Bottom, enableArrow: false, autoCancel: true,
          width: 272, radius: 20, targetSpace: 8, popupColor: this.dark ? '#292E32' : '#FFFFFF',
          onStateChange: (state: PopupVisibility) => { if (!state.isVisible && this.widthSlot === i) this.widthSlot = -1; }
        })
    })
    ForEach([0, 1, 2], (i: number) => {
      Button({type: ButtonType.Normal}) {
        Stack() {
          Row().width(this.colorChosen(i) ? 32 : 24).height(this.colorChosen(i) ? 32 : 24)
            .borderRadius(16).backgroundColor(this.quickColor(i) || this.fg()).border({width: 0.5, color: '#508F9DAE'})
          if (this.colorChosen(i)) {
            Row().width(16).height(16).borderRadius(8).backgroundColor(this.dark ? '#292E32' : '#FFFFFF')
              .border({width: 0.5, color: '#508F9DAE'})
          }
        }
      }.width(42).height(42).borderRadius(11).padding(0).backgroundColor(Color.Transparent)
        .margin({left: (this.cell() - 42) / 2, right: (this.cell() - 42) / 2})
        .accessibilityText(this.quickColor(i) || '自动墨色').onClick(() => {
          this.wheel = false;
          if (this.colorChosen(i)) this.colorSlot = i;
          else { this.prefs.setColor(this.target(), this.quickColor(i)); this.onSave(); }
        })
        .bindPopup(this.colorSlot === i, {
          builder: this.ColorMenu, placement: Placement.Bottom, enableArrow: false, autoCancel: true,
          width: 278, radius: 20, targetSpace: 8, popupColor: this.dark ? '#292E32' : '#FFFFFF',
          onStateChange: (state: PopupVisibility) => { if (!state.isVisible && this.colorSlot === i) this.colorSlot = -1; }
        })
    })
  }

  @Builder
  Favorites() {
    ForEach(this.prefs.favorites, (f: FavoritePen, i: number) => {
      Button({type: ButtonType.Normal}) {
        InkGlyph({code: f.tool, nib: f.nib, dark: this.dark, tint: f.color}).opacity(Math.max(0.25, f.opacity))
      }.width(42).height(42).borderRadius(11).padding(0)
        .margin({left: (this.cell() - 42) / 2, right: (this.cell() - 42) / 2})
        .backgroundColor(this.tool === f.tool && this.prefs.favoriteIndex(f.tool) === i ?
          selectionColor(this.dark) : Color.Transparent)
        .accessibilityText('收藏的' + (f.tool === Tool.Pen ? NIB_NAMES[f.nib] : TOOL_NAMES[f.tool]))
        .onClick(() => { this.selectFavorite(f); })
    })
  }

  build() {
    Scroll() {
      Row() {
        this.Item(Tool.Undo)
        this.Item(Tool.Redo)
        this.Separator()
        ForEach(MAIN, (id: number) => { this.Item(id) })
        this.Separator()
        this.Item(Tool.Laser)
        this.Item(Action.Finger)
        this.Item(Action.Wheel)
        if (this.tool === Tool.Eraser || this.tool === Tool.Select) {
          this.Separator()
          InkModes({prefs: $prefs, dark: this.dark, compact: true, erasing: this.tool === Tool.Eraser,
            onSave: () => { this.wheel = false; this.onSave(); }})
            .width(this.cell() * (this.tool === Tool.Eraser ? 3 : 2))
        } else if (this.tool === Tool.Laser) {
          this.Separator()
          LaserControls({prefs: $prefs, dark: this.dark, onSave: () => { this.onSave(); }})
            .width(this.cell() * 5)
        } else if (this.penShortcuts()) {
          this.Separator()
          this.PenShortcuts()
          if (this.prefs.showFavorites) { this.Favorites() }
        }
      }.height(48)
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).height(48).width('100%')
      .align(Alignment.Start)
      .onAreaChange((old: Area, area: Area) => { this.available = Number(area.width); })
  }
}
