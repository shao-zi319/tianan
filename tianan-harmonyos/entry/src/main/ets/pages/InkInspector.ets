import { accentColor, selectionColor } from '../model/Theme';
import { InkColorPicker, InkModes, LaserControls } from './InkOptions';
import { Tool, TOOL_NAMES, SHAPES, SNAP_NAMES } from '../model/InkDrawing';
import { InkPreferences, NIB_NAMES, TARGETS, minInkWidth, maxInkWidth } from '../model/InkPreferences';
import { Action, InkGlyph, PenTip } from './InkGlyph';

const CONTROL_GREEN: string = '#007868';
const SWATCHES: string[] = ['', '#E7A3A5', '#DC8889', '#9A220C', '#FFFFFF'];
const SHAPE_COLORS: string[] = ['', '#EF402C', '#FFCF08', '#61B65D', '#43ABE6'];


@Component
struct EraserExample {
  @Prop @Watch('paintSample') mode: number = 0;
  @Prop @Watch('paintSample') dark: boolean = false;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private paintSample(): void {
    const c = this.ctx;
    c.clearRect(0, 0, 220, 78);
    c.save();
    c.lineWidth = 6;
    c.lineCap = 'round';
    c.strokeStyle = this.dark ? '#FFFFFF' : '#08080A';
    c.globalAlpha = this.mode === 1 ? 0.35 : 1;
    c.beginPath();
    c.moveTo(50, 42);
    c.bezierCurveTo(87, 23, 123, -2, 103, 33);
    c.bezierCurveTo(74, 86, 138, 39, 163, 18);
    c.stroke();
    c.globalAlpha = 1;
    if (this.mode === 2) {
      c.setLineDash([5, 6]);
      c.lineWidth = 1.5;
      c.strokeStyle = '#96A0AB';
      c.beginPath();
      c.ellipse(110, 39, 85, 33, 0, 0, Math.PI * 2);
      c.stroke();
    }
    c.beginPath();
    c.setLineDash([]);
    c.fillStyle = '#E2E6EA';
    c.strokeStyle = '#A7ACB3';
    c.lineWidth = 1;
    c.arc(this.mode === 2 ? 195 : 101, this.mode === 2 ? 39 : 35, 9, 0, Math.PI * 2);
    c.fill();
    c.stroke();
    c.restore();
  }

  build() {
    Canvas(this.ctx).width(220).height(78).onReady(() => { this.paintSample(); })
  }
}

@Component
struct SnapExample {
  kind: number = 0;
  @Prop @Watch('paintSample') dark: boolean = false;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private segment(x: number, y: number, u: number, v: number): void {
    this.ctx.beginPath();
    this.ctx.moveTo(x, y);
    this.ctx.lineTo(u, v);
    this.ctx.stroke();
  }

  private paintSample(): void {
    const c = this.ctx;
    c.clearRect(0, 0, 112, 72);
    c.save();
    c.lineWidth = 1.5;
    c.strokeStyle = this.dark ? '#D8E0E4' : '#505965';
    if (this.kind === 0) {
      this.segment(14, 56, 94, 56);
      this.segment(40, 6, 94, 56);
    } else if (this.kind === 1) {
      this.segment(12, 58, 103, 58);
      this.segment(50, 7, 50, 58);
    } else if (this.kind === 2) {
      this.segment(20, 6, 20, 65);
      this.segment(20, 40, 100, 23);
    } else if (this.kind === 3) {
      this.segment(11, 62, 48, 9);
      this.segment(64, 62, 101, 9);
    } else {
      this.segment(9, 45, 62, 45);
      this.segment(85, 10, 85, 64);
    }
    c.strokeStyle = accentColor(this.dark);
    c.lineWidth = 1;
    if (this.kind === 0 || this.kind === 2) {
      c.beginPath();
      c.arc(this.kind === 0 ? 94 : 20, this.kind === 0 ? 56 : 40, 3, 0, Math.PI * 2);
      c.stroke();
    } else if (this.kind === 3) {
      for (const x of [24, 77]) {
        this.segment(x, 33, x + 10, 40);
        this.segment(x + 2, 30, x + 12, 37);
      }
    } else {
      if (this.kind === 1) c.strokeRect(50, 51, 7, 7);
      c.setLineDash([2, 2]);
      if (this.kind === 4) this.segment(9, 44, 62, 40);
      this.segment(this.kind === 1 ? 50 : 85, 58, this.kind === 1 ? 54 : 89, 7);
    }
    c.restore();
  }

  build() {
    Canvas(this.ctx).width(112).height(72).onReady(() => { this.paintSample(); }).hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct InkInspector {
  @Link prefs: InkPreferences;
  @Prop targetTool: Tool = Tool.Pen;
  @Prop dark: boolean = false;
  @Prop limitHeight: number = 500;
  onSave: () => void = () => {};
  onSample: () => void = () => {};
  onClearLines: () => void = () => {};
  onFilter: () => void = () => {};
  onPickShape: () => void = () => {};
  @State private assisting: boolean = false;
  @State private custom: boolean = false;


  private fg(): string { return this.dark ? '#F1F3F5' : '#141518'; }
  private secondary(): string { return this.dark ? '#ACB4B7' : '#6B6E72'; }
  private subtle(): string { return this.dark ? '#383D41' : '#F5F5F6'; }
  private pigment(): string { return this.prefs.colors[this.targetTool] || this.fg(); }

  private storeSlider(mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Click || mode === SliderChangeMode.End) this.onSave();
  }

  @Builder
  Rule() {
    Divider().color(this.dark ? '#454B50' : '#E7E8EA').strokeWidth(0.6)
  }

  @Builder
  Setting(label: string, checked: boolean, update: (value: boolean) => void) {
    Row() {
      Text(label).fontSize(15).fontColor(this.fg()).layoutWeight(1)
      Toggle({type: ToggleType.Switch, isOn: checked}).selectedColor(CONTROL_GREEN)
        .accessibilityText(label).onChange((value: boolean) => { update(value); this.onSave(); })
    }.height(46).width('100%')
  }

  @Builder
  WidthSlider() {
    Column() {
      Row() {
        Text('粗细').fontSize(15).fontColor(this.fg())
        Blank()
        Text(String(Number(this.prefs.widths[this.targetTool].toFixed(1)))).fontSize(15).fontColor(this.secondary())
      }.width('100%')
      Slider({min: minInkWidth(this.targetTool), max: maxInkWidth(this.targetTool),
        step: maxInkWidth(this.targetTool) > 12 ? 1 : 0.1, value: this.prefs.widths[this.targetTool]})
        .selectedColor(CONTROL_GREEN).width('100%').height(34)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.prefs.setWidth(this.targetTool, value);
          this.storeSlider(mode);
        })
    }.padding({left: 12, right: 12, top: 10, bottom: 4}).width('100%')
      .borderRadius(16).backgroundColor(this.subtle()).margin({top: 10})
  }

  @Builder
  ColorPanel() {
    if (this.targetTool !== Tool.Shape) {
      Text('颜色').fontSize(14).fontColor(this.secondary()).width('100%').margin({top: 12, bottom: 10})
    }
    Column({space: 6}) {
      Row() {
        Text('不透明度').fontSize(15).fontColor(this.fg())
        Blank()
        Text(Math.round(this.prefs.opacity[this.targetTool] * 100) + '%').fontSize(15).fontColor(this.secondary())
      }.width('100%')
      Stack() {
        Row().width('100%').height(20).borderRadius(10)
          .linearGradient({direction: GradientDirection.Right, colors: [['#20999999', 0], [this.pigment(), 1]]})
        Slider({min: 1, max: 100, step: 1, value: this.prefs.opacity[this.targetTool] * 100})
          .trackColor(Color.Transparent).selectedColor(Color.Transparent).blockColor(Color.White)
          .width('100%').height(30).onChange((v: number, mode: SliderChangeMode) => {
            this.prefs.setOpacity(this.targetTool, v / 100);
            this.storeSlider(mode);
          })
      }.width('100%')
      Row() {
        Button() { InkGlyph({code: Action.Dropper, dark: this.dark}) }
          .width(30).height(32).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('从画布取色').onClick(() => { this.onSample(); })
        Button() { InkGlyph({code: Tool.Color}) }
          .width(30).height(32).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('自定义颜色').onClick(() => { this.custom = true; })
        ForEach(this.targetTool === Tool.Shape ? SHAPE_COLORS : SWATCHES, (c: string) => {
          Button({type: ButtonType.Circle}) {
            if (this.prefs.colors[this.targetTool] === c) {
              Row().width(12).height(12).borderRadius(6).backgroundColor(c === '#FFFFFF' || (!c && this.dark) ? '#303438' : '#FFFFFF')
            }
          }.width(24).height(24).backgroundColor(c || this.fg()).border({width: 0.5, color: '#28888888'})
            .accessibilityText(c || '自动墨色').onClick(() => {
              this.prefs.setColor(this.targetTool, c);
              this.custom = false;
              this.onSave();
            })
        })
      }.width('100%').justifyContent(FlexAlign.SpaceBetween)
    }.padding(12).width('100%').borderRadius(16).backgroundColor(this.subtle()).margin({top: 4, bottom: 12})
  }

  @Builder
  PenOptions() {
    Row() {
      Text(this.targetTool === Tool.Pen ? NIB_NAMES[this.prefs.nib] : TOOL_NAMES[this.targetTool])
        .fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.fg())
      Blank()
      Button() {
        InkGlyph({code: Action.Star, dark: this.dark, marked: this.prefs.favoriteIndex(this.targetTool) >= 0})
      }.backgroundColor(Color.Transparent).width(36).height(36).padding(0)
        .accessibilityText('收藏或取消收藏当前笔型').onClick(() => {
          this.prefs.toggleFavorite(this.targetTool);
          this.onSave();
        })
    }.height(42).width('100%')
    this.Rule()
    if (this.targetTool === Tool.Pen) {
      Row() {
        ForEach(NIB_NAMES, (name: string, i: number) => {
          Column() {
            PenTip({kind: i, chosen: this.prefs.nib === i, tint: this.pigment()})
          }.layoutWeight(1).height(99).borderRadius(11)
            .backgroundColor(this.prefs.nib === i ? selectionColor(this.dark) : Color.Transparent)
            .accessibilityText(name)
            .onClick(() => { this.prefs.nib = i; this.onSave(); })
        })
      }.width('100%')
      this.Rule()
    }
    this.WidthSlider()
    this.ColorPanel()
    this.Rule()
    this.Setting('显示收藏工具栏', this.prefs.showFavorites, (v: boolean) => { this.prefs.showFavorites = v; })
  }

  @Builder
  EraserOptions() {
    Text('橡皮擦').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.fg()).width('100%').height(42)
    this.Rule()
    EraserExample({mode: this.prefs.eraserMode, dark: this.dark})
    InkModes({prefs: $prefs, dark: this.dark, erasing: true, onSave: () => { this.onSave(); }})
      .margin({bottom: 8})
    this.Rule()
    if (this.prefs.eraserMode !== 2) { this.WidthSlider() }
    this.Setting('仅擦除荧光笔', this.prefs.highlightsOnly, (v: boolean) => {
      this.prefs.highlightsOnly = v;
    })
    this.Rule()
    this.Setting('压感橡皮擦', this.prefs.pressureEraser, (v: boolean) => { this.prefs.pressureEraser = v; })
    if (this.prefs.pressureEraser) {
      Row() {
        Text('压感灵敏度').fontSize(15).fontColor(this.fg())
        Blank()
        Text(this.prefs.sensitivity >= 65 ? '高' : this.prefs.sensitivity > 35 ? '中' : '低')
          .fontSize(15).fontColor(this.secondary())
      }.width('100%').margin({top: 6})
      Slider({min: 0, max: 100, value: this.prefs.sensitivity}).selectedColor(CONTROL_GREEN).height(36)
        .onChange((v: number, mode: SliderChangeMode) => { this.prefs.sensitivity = v; this.storeSlider(mode); })
    }
    this.Rule()
    this.Setting('圈选整笔擦除', this.prefs.wholeLoop, (v: boolean) => { this.prefs.wholeLoop = v; })
    this.Rule()
    this.Setting('自动取消选择', this.prefs.autoReturn, (v: boolean) => { this.prefs.autoReturn = v; })
    Button('清空笔划').width('100%').height(39).backgroundColor(this.subtle()).fontColor(accentColor(this.dark))
      .onClick(() => { this.onClearLines(); })
  }

  @Builder
  LassoOptions() {
    Text('套索').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.fg()).width('100%').height(42)
    this.Rule()
    InkModes({prefs: $prefs, dark: this.dark, onSave: () => { this.onSave(); }})
      .margin({top: 10, bottom: 16})
    Text('可圈选').fontSize(14).fontColor(this.secondary()).width('100%')
    ForEach(TARGETS, (label: string, index: number) => {
      this.Setting(label, this.prefs.targets[index], (value: boolean) => {
        const targets = this.prefs.targets.slice();
        targets[index] = value;
        this.prefs.targets = targets;
        this.onFilter();
      })
      if (index < TARGETS.length - 1) { this.Rule() }
    })
  }

  @Builder
  DiagramTab(label: string, smart: boolean) {
    Button(label, {type: ButtonType.Normal}).layoutWeight(1).height(32).borderRadius(10).fontSize(15).padding(0)
      .fontColor((this.prefs.shape === '智能') === smart ? accentColor(this.dark) : this.secondary())
      .backgroundColor((this.prefs.shape === '智能') === smart ?
        selectionColor(this.dark) : Color.Transparent)
      .onClick(() => {
        this.prefs.shape = smart ? '智能' : this.prefs.manualShape;
        this.onSave();
      })
  }

  @Builder
  AssistSwitch(label: string, note: string, checked: boolean, update: (value: boolean) => void) {
    Row() {
      Column({space: 4}) {
        Text(label).fontSize(16).fontColor(this.fg())
        Text(note).fontSize(12).fontColor(this.secondary())
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Toggle({type: ToggleType.Switch, isOn: checked}).selectedColor(CONTROL_GREEN).accessibilityText(label)
        .onChange((v: boolean) => { update(v); this.onSave(); })
    }.padding(12).width('100%').borderRadius(16).backgroundColor(this.subtle())
  }

  @Builder
  Assistance() {
    Row() {
      Text('辅助作图').fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.fg())
      Blank()
      Button('×', {type: ButtonType.Circle}).fontSize(24).width(34).height(34).padding(0)
        .fontColor(this.fg()).backgroundColor(this.subtle()).accessibilityText('返回作图菜单')
        .onClick(() => { this.assisting = false; })
    }.width('100%').height(48)
    this.AssistSwitch('辅助线作图', '绘制时提示线段锚点吸附与特殊关系', this.prefs.assist,
      (v: boolean) => { this.prefs.assist = v; })
    Text('辅助关系说明').fontColor(this.secondary()).fontSize(13).width('100%').margin({top: 14, bottom: 8})
    this.AssistSwitch('锚点锁定', '锁定关联图形位置，移动和缩放时保留关系', this.prefs.anchorLock,
      (v: boolean) => { this.prefs.anchorLock = v; })
    Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween}) {
      ForEach(SNAP_NAMES, (name: string, i: number) => {
        Column() {
          SnapExample({kind: i, dark: this.dark})
          Row() {
            Text(name).fontSize(13).fontColor(this.fg()).layoutWeight(1)
            Text(this.prefs.snaps[i] ? '✓' : '').fontSize(14).fontColor(Color.White).height(20).width(20)
              .borderRadius(10).textAlign(TextAlign.Center).backgroundColor(this.prefs.snaps[i] ? CONTROL_GREEN : '#668B949B')
          }.width('100%')
        }.width('48.5%').padding(10).margin({top: 8}).borderRadius(16).backgroundColor(this.subtle())
          .onClick(() => {
            const next = this.prefs.snaps.slice();
            next[i] = !next[i];
            this.prefs.snaps = next;
            this.onSave();
          })
      })
    }.width('100%').enabled(this.prefs.assist).opacity(this.prefs.assist ? 1 : 0.5)
  }

  @Builder
  DiagramOptions() {
    if (this.assisting) {
      this.Assistance()
    } else {
      Row() {
        this.DiagramTab('自由作图', false)
        this.DiagramTab('一笔成形', true)
      }.padding(2).width('100%').borderRadius(12).backgroundColor(this.subtle()).margin({top: 8, bottom: 6})
      if (this.prefs.shape === '智能') {
        this.WidthSlider()
        this.ColorPanel()
        this.Rule()
        this.Setting('一笔停顿成形', this.prefs.pauseShape, (v: boolean) => { this.prefs.pauseShape = v; })
      } else {
        Flex({wrap: FlexWrap.Wrap}) {
          ForEach(SHAPES.slice(1), (kind: string) => {
            Column() {
              Button({type: ButtonType.Normal}) {
                InkGlyph({code: Tool.Shape, diagram: kind, dark: this.dark,
                  tint: this.prefs.shape === kind ? accentColor(this.dark) : ''})
              }.width(40).height(40).borderRadius(10).padding(0).accessibilityText(kind)
                .backgroundColor(this.prefs.shape === kind ? selectionColor(this.dark) : Color.Transparent)
                .onClick(() => {
                  this.prefs.shape = kind;
                  this.prefs.manualShape = kind;
                  this.onSave();
                  this.onPickShape();
                })
            }.width('20%').height(48).justifyContent(FlexAlign.Center)
          })
        }.width('100%')
        Row() {
          Text('辅助作图').fontColor(this.fg()).fontSize(17).fontWeight(FontWeight.Medium)
          Blank()
          Text('›').fontColor(this.secondary()).fontSize(24)
        }.width('100%').height(44).onClick(() => { this.assisting = true; })
      }
    }
  }

  build() {
    Scroll() {
      Column() {
        if (this.custom) {
          InkColorPicker({initial: this.pigment(), dark: this.dark,
            onClose: () => { this.custom = false; }, onSample: () => { this.onSample(); },
            onPick: (color: string) => { this.prefs.setColor(this.targetTool, color); this.onSave(); }})
        } else if (this.targetTool === Tool.Laser) {
          Text('激光笔').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.fg()).width('100%').height(46)
          this.Rule()
          LaserControls({prefs: $prefs, dark: this.dark, onSave: () => { this.onSave(); }})
            .margin({top: 14, bottom: 6})
        } else if (this.targetTool === Tool.Shape) { this.DiagramOptions() }
        else if (this.targetTool === Tool.Eraser) { this.EraserOptions() }
        else if (this.targetTool === Tool.Select) { this.LassoOptions() }
        else { this.PenOptions() }
      }.padding({left: 16, right: 16, top: 6, bottom: 12}).width('100%')
    }.width('100%').constraintSize({maxHeight: this.limitHeight}).scrollBar(BarState.Auto)
  }
}
