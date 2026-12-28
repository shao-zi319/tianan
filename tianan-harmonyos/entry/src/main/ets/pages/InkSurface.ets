import { InkColorPicker } from './InkOptions';
import { deviceInfo } from '@kit.BasicServicesKit';
import { stylusInteraction } from '@kit.Penkit';
import { InkPad } from '../model/InkPad';
import { InkCommands, InkPreferences, NIB_NAMES, isBrush, maxInkWidth, minInkWidth } from '../model/InkPreferences';
import { InkWheel, wheelTransition } from './InkWheel';
import { Tool, TOOL_NAMES } from '../model/InkDrawing';
import { InkInspector } from './InkInspector';
import { chooseImages, readInkPhoto } from '../services/StemMedia';

const SELECTION_ACTIONS: string[] = ['剪切', '复制', '删除', '调整大小', '颜色'];
const STICKERS: string[] = ['✓', '✗', '★', '♥', '⚑', '!', '?', '①', '②', '③', '重点', '易错'];
const STICKER_COLORS: string[] = ['#1AAD82', '#EE4759', '#F5AD16', '#E44880', '#2C8BD9', '#FA7338'];

// Squeeze events have no coordinates. Prefer the hovering nib, then the last pen contact.
class NibPosition implements AttributeModifier<CommonAttribute> {
  x: number = -1;
  y: number = -1;

  applyNormalAttribute(node: CommonAttribute): void {
    if (deviceInfo.apiAvailable(15)) {
      node.onHoverMove((event: HoverEvent) => {
        if (event.sourceTool === SourceTool.Pen && event.x !== undefined && event.y !== undefined) {
          this.x = event.x;
          this.y = event.y;
        }
      });
    }
  }
}

@Component
export struct InkSurface {
  pad: InkPad = new InkPad();
  @Prop @Watch('refreshInk') dark: boolean = false;
  @Prop canUndo: boolean = false;
  @Prop canRedo: boolean = false;
  @Prop reducedMotion: boolean = false;
  @Link wheel: boolean;
  @Link tool: Tool;
  @Link panel: string;
  @Link preferences: InkPreferences;
  commands: InkCommands = new InkCommands();
  onPreferencesChange: () => void = () => {};
  onClearInk: () => void = () => {};
  @State private sampling: boolean = false;
  @State private showZoomHint: boolean = false;
  @State private showHorizontal: boolean = false;
  @State private showVertical: boolean = false;
  @State private thumbLeft: number = 10;
  @State private thumbWidth: number = 24;
  private panStartX: number = 0;
  private panStartY: number = 0;
  @State private zoomPercent: number = 100;
  @State private thumbTop: number = 10;
  @State private thumbHeight: number = 24;
  @State private eraserSize: number = 20;
  @State private pressing: boolean = false;
  private pressureTimer: number = -1;
  private forceValue: number = 0;
  private holdStarted: number = 0;
  @State private draft: string = '';
  @State private chosen: number = 0;
  @State private selectionBox: number[] = [];
  @State private sizePercent: number = 100;
  @State private pendingColor: string = '';
  private sampleSlot: number = -1;
  private sampleSelection: boolean = false;
  @State private tintable: boolean = false;
  @State private pasteReady: boolean = false;
  @State private settingsTool: Tool = Tool.Pen;
  private requestId: number = 0;
  private textX: number = 0;
  private textY: number = 0;
  onEdit: () => void = () => {};
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private readonly nib: NibPosition = new NibPosition();
  private listening: boolean = false;
  @State boardWidth: number = 0;
  @State boardHeight: number = 0;
  @State eraserX: number = -1;
  @State eraserY: number = -1;

  private readonly doubleTap: () => void = (): void => {
    if (!this.listening || this.panel) return;
    this.cancelPressure();
    this.pad.endStroke();
    this.wheel = false;
    this.eraserX = -1;
    this.activate(this.tool === Tool.Eraser ? this.preferences.brush : Tool.Eraser);
  };

  private readonly squeeze: () => void = (): void => {
    if (!this.listening || this.panel) return;
    this.cancelPressure();
    this.pad.endStroke();
    this.eraserX = -1;
    this.wheel = !this.wheel;
  };

  private listen(enabled: boolean): void {
    if (this.listening === enabled) return;
    if (deviceInfo.apiAvailable(19) && canIUse('SystemCapability.Stylus.StylusService')) {
      this.listening = enabled;
      // Some pencils only support double-tap. Subscribe independently and keep the on-screen picker.
      if (enabled) {
        try { stylusInteraction.on('doubleTap', this.doubleTap); } catch (_) {}
        try { stylusInteraction.on('squeeze', this.squeeze); } catch (_) {}
      } else {
        try { stylusInteraction.off('doubleTap', this.doubleTap); } catch (_) {}
        try { stylusInteraction.off('squeeze', this.squeeze); } catch (_) {}
      }
    }
  }

  aboutToAppear(): void {
    this.commands.choose = (tool: Tool) => {
      this.sampling = false;
      this.wheel = false;
      if (tool === Tool.Shape) this.activate(tool);
      else this.choose(tool, tool === Tool.Select || isBrush(tool) || tool === Tool.Eraser);
    };
    this.commands.sample = (slot: number = -1) => { this.startSample(slot); };
    this.pasteReady = this.pad.canPaste;
    this.pad.onViewMotion = (moving: boolean) => {
      if (this.chosen) this.selectionBox = this.pad.selectionFrame();
      this.refreshScrollbars();
      if (!moving) this.clearViewHints();
    };
    this.pad.onTextTap = (text: string) => {
      this.draft = text;
      this.panel = '编辑文字';
    };
    this.pad.onSelection = (count: number, tint: boolean) => {
      this.chosen = count;
      this.selectionBox = this.pad.selectionFrame();
      this.tintable = tint;
    };
  }

  aboutToDisappear(): void {
    if (this.pressureTimer !== -1) clearTimeout(this.pressureTimer);
    this.commands.choose = () => {};
    this.commands.sample = () => {};
    this.requestId++;
    this.listen(false);
    this.pad.detach();
  }

  private refreshInk(): void {
    this.pad.attach(this.ctx, this.dark, this.preferences.guides);
  }

  private cancelPressure(): void {
    if (this.pressureTimer !== -1) clearTimeout(this.pressureTimer);
    this.pressureTimer = -1;
    this.pressing = false;
    this.eraserX = -1;
  }

  private watchPressure(x: number, y: number): void {
    this.pressureTimer = setTimeout(() => {
      this.pressureTimer = -1;
      if (this.wheel || this.panel || !this.pad.waitingForPressure || !this.preferences.pressureEraser) return;
      const threshold = 0.85 - 0.006 * this.preferences.sensitivity;
      if (this.forceValue < threshold || !isBrush(this.tool)) return;
      this.pressing = true;
      this.eraserSize = this.preferences.widths[Tool.Eraser];
      this.eraserX = x;
      this.eraserY = y;
      if (this.pad.pressureHold(this.preferences)) this.onEdit();
    }, Math.max(0, 360 - (Date.now() - this.holdStarted)));
  }

  private startSample(slot: number = -1): void {
    this.sampleSlot = slot;
    this.sampleSelection = this.panel === '选区颜色';
    this.panel = '';
    this.sampling = true;
  }

  private clearViewHints(): void {
    this.showHorizontal = false;
    this.showVertical = false;
    this.showZoomHint = false;
  }

  private updateThumb(horizontal: boolean): void {
    const viewport = horizontal ? this.boardWidth : this.boardHeight;
    const content = horizontal ? this.pad.scrollWidth : this.pad.scrollHeight;
    const offset = horizontal ? this.pad.scrollX : this.pad.scrollY;
    const track = viewport - 20;
    const range = content - viewport;
    if (track <= 0 || content <= 0 || (range <= 0 && !this.pad.pinchingView)) return;
    // Keep the thumb attached to the edge as the canvas stretches and returns.
    const overshoot = Math.max(0, 0 - offset, offset - range);
    const normal = Math.min(track, Math.max(24, track * viewport / content));
    const length = normal - Math.min(normal * 0.35, overshoot * 0.5);
    const progress = range > 0 ? Math.max(0, Math.min(1, offset / range)) : 0;
    const position = 10 + (track - length) * progress;
    if (horizontal) {
      this.thumbWidth = length;
      this.thumbLeft = position;
      this.showHorizontal = true;
    } else {
      this.thumbHeight = length;
      this.thumbTop = position;
      this.showVertical = true;
    }
  }

  private refreshScrollbars(): void {
    // Keep an active thumb visible until both axes have settled, including the spring return.
    if (this.showHorizontal || Math.abs(this.pad.scrollX - this.panStartX) >= 2) this.updateThumb(true);
    if (this.showVertical || Math.abs(this.pad.scrollY - this.panStartY) >= 2) this.updateThumb(false);
  }

  private navigateCanvas(event: TouchEvent): void {
    this.pad.navigateView(event, this.getUIContext(), this.reducedMotion);
    if (this.chosen) this.selectionBox = this.pad.selectionFrame();
    if (this.pad.pinchingView) {
      this.updateThumb(true);
      this.updateThumb(false);
      this.zoomPercent = this.pad.zoomPercent;
      this.showZoomHint = true;
      return;
    }
    this.showZoomHint = false;
    if (this.pad.slidingView) {
      this.refreshScrollbars();
    } else if (!this.pad.draggingView) {
      this.clearViewHints();
    } else if (event.type === TouchType.Move) {
      this.refreshScrollbars();
    } else {
      if (event.type === TouchType.Down) this.clearViewHints();
      this.panStartX = this.pad.scrollX;
      this.panStartY = this.pad.scrollY;
    }
  }

  private write(event: TouchEvent): void {
    // Stop before mapping the new contact to the page, including eyedropper and text placement.
    if (event.type === TouchType.Down && (this.pad.slidingView || event.sourceTool === SourceTool.Pen)) {
      this.pad.stopViewMotion();
      this.clearViewHints();
    }
    if (this.wheel || this.panel) return;
    const p = event.changedTouches[0];
    const finger = event.sourceTool === SourceTool.Finger;
    if (!finger && event.sourceTool !== SourceTool.Pen) return;
    event.stopPropagation();
    // Locked fingers can change the view only, even with the dropper or lasso active.
    if (finger && !this.preferences.fingers) {
      this.navigateCanvas(event);
      return;
    }
    if (this.sampling) {
      if (p && event.type === TouchType.Down) {
        try {
          const color = this.pad.sample(p.x, p.y);
          if (this.sampleSelection && this.pad.hasSelection) {
            this.pad.recolor(color);
            this.onEdit();
          } else {
            this.preferences.setColor(this.styleTarget(), color, this.sampleSlot);
            this.onPreferencesChange();
          }
        } catch (_) {
          this.getUIContext().getPromptAction().showToast({message: '无法读取该位置的颜色'});
        }
        this.sampling = false;
      }
      return;
    }
    if (finger && this.tool === Tool.Select && this.chosen) {
      if (this.pad.pinchPhoto(event)) this.onEdit();
      if (this.chosen) this.selectionBox = this.pad.selectionFrame();
      return;
    }
    if (p) { this.nib.x = p.x; this.nib.y = p.y; }
    if (this.tool === Tool.Text) {
      if (p && event.type === TouchType.Down) {
        this.textX = p.x;
        this.textY = p.y;
        this.draft = '';
        this.panel = '插入文字';
      }
      return;
    }
    if (!finger && event.type === TouchType.Down) {
      this.cancelPressure();
      this.forceValue = 0;
      this.holdStarted = Date.now();
    }
    if (finger && (this.pressing || this.pad.waitingForPressure)) return;
    // BaseEvent is normally normalized. Some styluses only populate the raw contact field.
    const raw = !finger && deviceInfo.apiAvailable(15) && p ? (p.pressure ?? 0) : 0;
    const pressure = event.pressure > 0 ? event.pressure : raw;
    const force = Math.min(1, pressure > 2 ? pressure / 65535 : pressure);
    if (!finger && force > 0) this.forceValue = force;
    const activeTool = this.pressing ? Tool.Eraser : this.tool;
    const width = this.preferences.widths[activeTool];
    if (activeTool === Tool.Eraser && p &&
      (event.type === TouchType.Down || event.type === TouchType.Move)) {
      this.eraserSize = width;
      this.eraserX = p.x;
      this.eraserY = p.y;
    } else if (this.eraserX >= 0) {
      this.eraserX = -1;
    }
    if (this.pad.touch(event, activeTool, width, this.preferences.colors[activeTool], this.preferences, force)) this.onEdit();
    if (!finger && this.pad.waitingForPressure && this.pressureTimer === -1 && p &&
      (event.type === TouchType.Down || this.forceValue >= 0.85 - 0.006 * this.preferences.sensitivity)) {
      this.watchPressure(p.x, p.y);
    } else if (!finger && (event.type === TouchType.Up || event.type === TouchType.Cancel ||
      (!this.pad.waitingForPressure && this.pressureTimer !== -1))) {
      this.cancelPressure();
    }
    if (this.tool === Tool.Eraser && this.preferences.autoReturn && event.type === TouchType.Up) {
      this.activate(this.preferences.brush);
    }
    if (this.chosen) this.selectionBox = this.pad.selectionFrame();
  }

  private activate(tool: Tool): void {
    this.cancelPressure();
    this.sampling = false;
    this.pad.deselect();
    this.tool = tool;
    if (isBrush(tool) && tool !== this.preferences.brush) {
      this.preferences.brush = tool;
      this.onPreferencesChange();
    }
  }

  private styleTarget(): Tool {
    return this.tool === Tool.Select || this.tool === Tool.Eraser ? this.preferences.brush : this.tool;
  }

  private toggleGuides(): void {
    this.preferences.guides = !this.preferences.guides;
    this.onPreferencesChange();
    this.refreshInk();
  }

  private choosePreset(tool: Tool, width: number): void {
    if (this.tool !== tool) this.activate(tool);
    this.preferences.setWidth(tool, width);
    this.onPreferencesChange();
  }

  private choose(tool: Tool, keepWheel: boolean = false): void {
    this.pad.endStroke();
    if (!keepWheel) this.wheel = false;
    this.eraserX = -1;
    if (tool === Tool.Undo || tool === Tool.Redo) {
      this.pad.undo(tool === Tool.Redo);
      this.onEdit();
    } else if (tool === Tool.Width || tool === Tool.Color) {
      if (tool === Tool.Color && this.chosen && this.tintable) {
        this.openColor(true);
        return;
      }
      this.settingsTool = tool === Tool.Width && this.tool === Tool.Eraser ? Tool.Eraser : this.styleTarget();
      if (this.tool !== this.settingsTool) this.activate(this.settingsTool);
      if (tool === Tool.Width) this.panel = '粗细';
      else this.openColor(false);
    } else if (tool === Tool.Photo || tool === Tool.Sticker) {
      this.panel = tool === Tool.Photo ? '插入图片' : '插入贴纸';
    } else if (tool === Tool.Shape) {
      this.activate(Tool.Shape);
      this.panel = '作图';
    } else if (tool === Tool.Laser && this.tool === tool) {
      this.panel = '激光笔';
    } else if (!keepWheel && this.tool === tool && tool !== Tool.Select) {
      this.settingsTool = tool;
      this.panel = '粗细';
    } else {
      this.activate(tool);
    }
  }

  private async photo(album: boolean, attachment: boolean = false): Promise<void> {
    const request = ++this.requestId;
    this.panel = '读取图片';
    try {
      const uris = await chooseImages(1, album);
      if (request !== this.requestId || this.panel !== '读取图片') return;
      if (!uris.length) { this.panel = ''; return; }
      const bitmap = await readInkPhoto(uris[0]);
      let inserted = false;
      try {
        const info = await bitmap.getImageInfo();
        if (request !== this.requestId || this.panel !== '读取图片') return;
        this.activate(Tool.Select);
        this.pad.insertPhoto(bitmap, info.size.width, info.size.height, attachment);
        inserted = true;
        this.panel = '';
        this.onEdit();
      } finally {
        if (!inserted) await bitmap.release();
      }
    } catch (_) {
      if (request === this.requestId && this.panel === '读取图片') this.panel = '图片未插入';
    }
  }

  private insertSticker(label: string, index: number): void {
    this.activate(Tool.Select);
    this.pad.insertText(label, this.nib.x < 0 ? this.boardWidth / 2 : this.nib.x,
      this.nib.y < 0 ? this.boardHeight / 2 : this.nib.y, this.preferences.widths[Tool.Sticker],
      STICKER_COLORS[index % STICKER_COLORS.length], true, false);
    this.panel = '';
    this.onEdit();
  }

  private confirmText(): void {
    if (!this.draft.trim()) return;
    this.pad.insertText(this.draft, this.textX, this.textY, this.preferences.widths[Tool.Text],
      this.preferences.colors[Tool.Text], false, this.panel === '编辑文字');
    this.tool = Tool.Select;
    this.panel = '';
    this.onEdit();
  }

  private openColor(selection: boolean): void {
    this.pendingColor = selection ? this.pad.selectionColor() : this.preferences.colors[this.settingsTool];
    this.panel = selection ? '选区颜色' : '颜色';
  }

  private setColor(color: string): void {
    if (this.panel === '选区颜色') {
      this.pad.recolor(color);
      this.onEdit();
    } else {
      this.preferences.setColor(this.settingsTool, color);
      this.onPreferencesChange();
    }
    this.panel = '';
  }

  private adjustWidth(value: number, mode: SliderChangeMode): void {
    this.preferences.setWidth(this.settingsTool, value);
    // Avoid synchronous file writes on every movement of the slider.
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) this.onPreferencesChange();
  }

  private foreground(): string { return this.dark ? '#F2F6F5' : '#142523'; }
  private card(): string { return this.dark ? '#353C3D' : '#FFFFFF'; }
  private soft(): string { return this.dark ? '#214B46' : '#DDF4EF'; }
  private accent(): string { return this.dark ? '#86E8D4' : '#006F61'; }

  private selectionAction(label: string): void {
    if (label === '颜色') {
      this.openColor(true);
    } else if (label === '调整大小') {
      this.sizePercent = 100;
      this.panel = label;
    } else {
      if (label !== '删除') {
        this.pad.copy();
        this.pasteReady = true;
      }
      if (label === '复制') this.pad.deselect();
      else { this.pad.removeSelected(); this.onEdit(); }
    }
  }

  private selectionVisible(): boolean {
    const box = this.selectionBox;
    return box.length === 4 && box[2] >= 0 && box[0] <= this.boardWidth &&
      box[3] >= 0 && box[1] <= this.boardHeight;
  }

  private menuLeft(): number {
    if (!this.selectionVisible()) return 8;
    const center = (this.selectionBox[0] + this.selectionBox[2]) / 2;
    const width = Math.min(356, this.boardWidth - 16);
    return Math.max(8, Math.min(this.boardWidth - width - 8, center - width / 2));
  }

  private menuTop(): number {
    if (!this.selectionVisible()) return 6;
    const top = this.selectionBox[1] - 62;
    const below = this.selectionBox[3] + 14;
    return Math.max(6, Math.min(this.boardHeight - 54, top >= 6 ? top :
      (below + 54 <= this.boardHeight ? below : 6)));
  }

  @Builder
  SelectionBar() {
    Row() {
      ForEach(SELECTION_ACTIONS, (label: string) => {
        Button(label, {type: ButtonType.Normal}).height(36).borderRadius(9).padding(0)
          .layoutWeight(label === '调整大小' ? 1.65 : 1).fontSize(15)
          .fontColor(label === '删除' ? '#E4565B' : this.foreground()).backgroundColor(Color.Transparent)
          .enabled(label !== '颜色' || this.tintable).opacity(label === '颜色' && !this.tintable ? 0.4 : 1)
          .onClick(() => { this.selectionAction(label); })
      })
    }.padding(6).width(Math.max(1, Math.min(356, this.boardWidth - 16))).height(48)
      .borderRadius(14).backgroundColor(this.card()).shadow({radius: 16, color: '#25000000', offsetY: 4})
      .position({x: this.menuLeft(), y: this.menuTop()})
      .transition(TransitionEffect.translate({y: 10}).combine(TransitionEffect.OPACITY)
        .animation({duration: this.reducedMotion ? 0 : 160, curve: Curve.EaseOut}))
  }

  @Builder
  ResizePanel() {
    Text(this.sizePercent + '%').fontSize(18).fontColor(this.foreground())
    Slider({min: 10, max: 300, value: this.sizePercent, step: 5}).width('100%').selectedColor(this.accent())
      .onChange((value: number) => { this.sizePercent = value; })
    Button('应用').height(36).fontColor(this.accent()).backgroundColor(this.soft())
      .onClick(() => {
        if (this.pad.resizeSelection(this.sizePercent / 100, this.preferences.assist && this.preferences.anchorLock)) {
          this.selectionBox = this.pad.selectionFrame();
          this.onEdit();
        }
        this.panel = '';
      })
  }

  @Builder
  SizePanel() {
    Text((this.settingsTool === Tool.Pen ? NIB_NAMES[this.preferences.nib] : TOOL_NAMES[this.settingsTool]) + '  ·  ' + this.preferences.widths[this.settingsTool].toFixed(1) + ' vp')
      .fontSize(15).fontColor(this.foreground())
    Slider({min: minInkWidth(this.settingsTool),
      max: maxInkWidth(this.settingsTool), step: maxInkWidth(this.settingsTool) > 12 ? 1 : 0.1, value: this.preferences.widths[this.settingsTool]})
      .selectedColor(this.accent()).blockColor(this.accent()).width('100%')
      .onChange((value: number, mode: SliderChangeMode) => { this.adjustWidth(value, mode); })
    Row({space: 12}) {
      if (this.settingsTool !== Tool.Eraser) {
        Button('颜色').height(36).fontColor(this.accent()).backgroundColor(this.soft())
          .onClick(() => { this.openColor(false); })
      }
      Button('完成').height(36).backgroundColor('#007868').fontColor(Color.White)
        .onClick(() => { this.panel = ''; })
    }
  }

  @Builder
  Palette() {
    InkColorPicker({initial: this.pendingColor, dark: this.dark,
      onPick: (color: string) => {
        this.pendingColor = color;
        if (!color) this.setColor(color);
      },
      onClose: () => { this.panel = ''; },
      onSample: () => { this.startSample(); }})
    Button('应用颜色').height(36).fontColor(this.accent()).backgroundColor(this.soft())
      .onClick(() => { this.setColor(this.pendingColor); })
  }

  @Builder
  ToolPanel() {
    Stack() {
      Row().width('100%').height('100%').backgroundColor('#44000000')
        .onClick(() => {
          if (this.panel !== '编辑文字' && this.panel !== '插入文字') this.panel = '';
        })
      Scroll() {
        Column({space: 12}) {
          Row() {
            Text(this.panel).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.foreground())
            Blank()
            Button('关闭').height(32).fontSize(14).backgroundColor(this.soft()).fontColor(this.accent())
              .onClick(() => { this.panel = ''; })
          }.width('100%')
          if (this.panel === '插入文字' || this.panel === '编辑文字') {
            TextArea({text: this.draft, placeholder: '输入文字，可换行'}).width('100%').height(88)
              .maxLength(500).fontColor(this.foreground()).backgroundColor(this.soft()).defaultFocus(true)
              .onChange((value: string) => { this.draft = value; })
            Button('确定').height(36).enabled(!!this.draft.trim()).backgroundColor('#007868').fontColor(Color.White)
              .onClick(() => { this.confirmText(); })
          } else if (this.panel === '插入图片' || this.panel === '图片未插入') {
            Text(this.panel === '图片未插入' ? '可重新选择尺寸较小的本地图片。' : '图片会随手写答案一起发送给 AI 审查。')
              .fontSize(14).fontColor(this.foreground())
            Row({space: 12}) {
              Button('相册').fontColor(this.accent()).backgroundColor(this.soft()).onClick(() => { this.photo(true); })
              Button('文件').fontColor(this.accent()).backgroundColor(this.soft()).onClick(() => { this.photo(false); })
            }
          } else if (this.panel === '读取图片') {
            LoadingProgress().width(36).height(36).color(this.accent())
          } else if (this.panel === '插入贴纸') {
            Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center}) {
              ForEach(STICKERS, (label: string, index: number) => {
                Button(label, {type: ButtonType.Normal}).fontSize(label.length > 1 ? 18 : 26)
                  .fontColor(STICKER_COLORS[index % STICKER_COLORS.length]).backgroundColor(this.card())
                  .padding(0).width(65).height(42).onClick(() => { this.insertSticker(label, index); })
              })
            }.width('100%')
          } else if (this.panel === '调整大小') {
            this.ResizePanel()
          } else if (this.panel === '粗细') {
            this.SizePanel()
          } else {
            this.Palette()
          }
        }.padding(16).width('100%').backgroundColor(this.card())
      }.width(Math.max(1, Math.min(332, this.boardWidth - 8))).constraintSize({maxHeight: '96%'}).borderRadius(18).clip(true)
    }.width('100%').height('100%')
  }

  private thumbVisible(horizontal: boolean): boolean {
    return horizontal ? this.showHorizontal : this.showVertical;
  }

  @Builder
  ScrollThumb(horizontal: boolean) {
    Row()
      .opacity(this.thumbVisible(horizontal) ? 1 : 0)
      .animation({duration: this.reducedMotion || this.thumbVisible(horizontal) ? 0 : 220,
        delay: this.showZoomHint || this.thumbVisible(horizontal) ? 0 : 260, curve: Curve.EaseOut})
      .width(horizontal ? this.thumbWidth : 4).height(horizontal ? 4 : this.thumbHeight).borderRadius(2)
      .backgroundColor(this.dark ? '#A682E3CB' : '#99006F60')
      .position({x: horizontal ? this.thumbLeft : Math.max(0, this.boardWidth - 9),
        y: horizontal ? Math.max(0, this.boardHeight - 9) : this.thumbTop})
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  ViewHints() {
    this.ScrollThumb(false)
    this.ScrollThumb(true)
    Text(this.zoomPercent + '%')
      .opacity(this.showZoomHint ? 1 : 0)
      .animation({duration: this.reducedMotion || this.showZoomHint ? 0 : 220,
        delay: this.showZoomHint || this.showHorizontal || this.showVertical ? 0 : 260, curve: Curve.EaseOut})
      .width(72).height(32).borderRadius(11).textAlign(TextAlign.Center)
      .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.accent())
      .backgroundColor(this.dark ? '#F0183B35' : '#F0E3F8F1')
      .shadow({radius: 8, color: '#1C000000', offsetY: 2})
      .position({x: Math.max(0, (this.boardWidth - 72) / 2), y: 12})
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  build() {
    Stack({alignContent: Alignment.TopStart}) {
      Canvas(this.ctx).width('100%').height('100%').id('ink-canvas')
        .backgroundColor(this.dark ? '#252B2C' : '#EFF3F2').borderRadius(16).clip(true)
        .attributeModifier(this.nib)
        .onReady(() => { this.refreshInk(); })
        .onAreaChange((old: Area, area: Area) => {
          if (this.boardWidth !== Number(area.width) || this.boardHeight !== Number(area.height)) this.clearViewHints();
          this.boardWidth = Number(area.width);
          this.boardHeight = Number(area.height);
          this.pad.layout(this.boardWidth, this.boardHeight);
          this.selectionBox = this.pad.selectionFrame();
        })
        .onTouch((event: TouchEvent) => { this.write(event); })
      this.ViewHints()
      if (this.sampling) {
        Button('轻点画布取色 · 取消').height(34).fontSize(14).backgroundColor(this.soft()).fontColor(this.accent())
          .margin(8).onClick(() => { this.sampling = false; })
      }
      if ((this.pressing || this.tool === Tool.Eraser) && this.eraserX >= 0 && !this.wheel) {
        Row().width(this.eraserSize).height(this.eraserSize).borderRadius(40)
          .backgroundColor('#40FFFFFF').border({width: 1, color: this.accent()})
          .position({x: this.eraserX - this.eraserSize / 2, y: this.eraserY - this.eraserSize / 2})
          .hitTestBehavior(HitTestMode.None)
      }
      if (this.wheel) {
        InkWheel({boardWidth: this.boardWidth, boardHeight: this.boardHeight,
          anchorX: this.nib.x, anchorY: this.nib.y, reducedMotion: this.reducedMotion,
          selected: this.tool, nib: this.preferences.nib, color: this.preferences.colors[this.styleTarget()] || this.foreground(),
          weight: this.preferences.widths[this.tool === Tool.Eraser ? Tool.Eraser : this.styleTarget()],
          dark: this.dark, guides: this.preferences.guides, canUndo: this.canUndo, canRedo: this.canRedo,
          onTool: (index: Tool) => { this.choose(index); },
          onQuick: (index: Tool) => { this.choose(index, true); },
          onNib: (nib: number) => {
            this.activate(Tool.Pen);
            this.preferences.nib = nib;
            this.onPreferencesChange();
          },
          onPreset: (index: Tool, width: number) => { this.choosePreset(index, width); },
          onGuides: () => { this.toggleGuides(); },
          onClear: () => { this.onClearInk(); },
          onDismiss: () => { this.wheel = false; }})
          .width('100%').height('100%')
          .transition(wheelTransition(this.boardWidth, this.boardHeight, this.nib.x, this.nib.y, this.reducedMotion))
      } else if (this.panel === '作图' || this.panel === '激光笔') {
        Stack() {
          Row().width('100%').height('100%').backgroundColor('#33000000').onClick(() => { this.panel = ''; })
          Column() {
            InkInspector({prefs: $preferences, targetTool: this.tool, dark: this.dark, limitHeight: this.boardHeight - 12,
              onSave: () => { this.onPreferencesChange(); }, onPickShape: () => { this.panel = ''; },
              onSample: () => { this.startSample(); }})
          }.width(Math.min(336, this.boardWidth)).backgroundColor(this.card()).borderRadius(18).clip(true)
        }.width('100%').height('100%')
      } else if (this.panel) {
        this.ToolPanel()
      } else if (!this.sampling && this.tool === Tool.Select && this.chosen && this.selectionVisible()) {
        this.SelectionBar()
      } else if (!this.sampling && this.tool === Tool.Select && !this.chosen && this.pasteReady) {
        Button('粘贴', {type: ButtonType.Normal}).height(36).borderRadius(10).fontSize(14)
          .fontColor(this.accent()).backgroundColor(this.card()).margin(10)
          .onClick(() => { this.pad.paste(); this.selectionBox = this.pad.selectionFrame(); this.onEdit(); })
      }
    }.width('100%').height('100%').clip(true)
      .onVisibleAreaChange([0], (visible: boolean) => {
        if (!visible) this.pad.stopViewMotion();
        this.listen(visible);
      })
  }
}
