import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { Workspace } from '../services/Workspace';
import { InkPad } from '../model/InkPad';
import { InkCommands, InkPreferences } from '../model/InkPreferences';
import { Tool as InkTool } from '../model/InkDrawing';
import { InkStrip } from '../pages/InkStrip';
import { InkSurface } from '../pages/InkSurface';
import { ReviewText } from '../pages/ReviewText';
import { Action, LineText, ink, panel } from './Controls';
import { copy } from '../domain/Common';

@Component
export struct Handwriting {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop stem: string;
  @Prop startImage: string = '';
  @State private prefs: InkPreferences = new InkPreferences();
  @State private tool: InkTool = InkTool.Pen;
  @State private wheel: boolean = false;
  @State private dialog: string = '';
  @State private canUndo: boolean = false;
  @State private canRedo: boolean = false;
  @State private full: boolean = false;
  @State private h: number = 720;
  @State private error: string = '';
  @State private available: boolean = false;
  private readonly commands: InkCommands = new InkCommands();
  pad: InkPad = new InkPad();
  done: (value: string, close: boolean) => void = () => {};
  register: (f: (close: boolean) => void) => void = () => {};
  private changed: boolean = false;
  private original: string = '';
  private saving: number = -1;
  private alive: boolean = true;

  aboutToAppear(): void {
    this.prefs = InkPreferences.restore(this.ws.prefs.ink);
    this.tool = this.prefs.brush;
    this.original = this.startImage;
    this.register((close: boolean) => { this.finish(close); });
    this.update();
    this.available = !this.original || this.pad.count > 0;
    if (!this.available) setTimeout(() => { this.loadImage(); }, 240);
  }

  aboutToDisappear(): void {
    this.alive = false;
    if (this.saving >= 0) clearTimeout(this.saving);
    this.pad.detach();
  }

  private async loadImage(): Promise<void> {
    if (!this.alive) return;
    try {
      const data = await new util.Base64Helper().decode(this.original.slice(this.original.indexOf(',') + 1));
      const src = image.createImageSource(data.buffer as ArrayBuffer);
      try {
        const info = await src.getImageInfo();
        const pixels = await src.createPixelMap();
        if (!this.alive) { await pixels.release(); return; }
        this.pad.insertPhoto(pixels, info.size.width, info.size.height);
        this.update();
        this.available = true;
      } finally { await src.release(); }
    } catch (_) {
      this.error = '无法重新载入手写图。返回将保留原图。';
    }
  }

  private update(): void {
    this.canUndo = this.pad.canUndo;
    this.canRedo = this.pad.canRedo;
  }

  private edit(): void {
    this.update();
    this.changed = true;
    if (this.saving >= 0) clearTimeout(this.saving);
    this.saving = setTimeout(() => { this.finish(false); }, 1200);
  }

  private savePrefs(): void {
    const prefs = copy(this.ws.prefs);
    prefs.ink = JSON.stringify(this.prefs);
    this.ws.savePrefs(prefs);
  }

  private clearInk(): void {
    this.wheel = false;
    this.getUIContext().showAlertDialog({title: '清空当前答题纸？', message: '本页笔迹和插入内容会一起清空，其他页与补充文字保留。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '清空', action: () => { this.pad.clear(); this.edit(); } }
    });
  }

  private finish(close: boolean): void {
    if (close && this.dialog) return;
    try {
      if (close) this.pad.endStroke();
      if (this.changed && this.available) {
        const value = this.pad.png(this.getUIContext().vp2px(1));
        if (value.length > 4194304) {
          this.error = '手写图片过大，请减少插图或分段书写。';
          return;
        }
        this.original = value;
        this.changed = false;
      }
      this.done(this.original, close);
    } catch (_) { this.error = '手写图片保存失败，请稍后重试。'; }
  }

  build() {
    Column({space: 10}) {
      Row({space: 8}) {
        Text('手写作答').fontSize(17).fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).layoutWeight(1)
        Action({label: this.full ? '退出全屏' : '全屏手写', dark: this.dark, kind: 'soft', compact: true, onTap: () => {
          this.pad.endStroke(); this.wheel = false; this.full = !this.full;
        }})
        Action({label: '完成手写', dark: this.dark, tag: 'ink-done', compact: true, onTap: () => this.finish(true)})
      }.width('100%').enabled(!this.dialog)
      if (!this.full) {
        Scroll() {
          Column() { ReviewText({content: this.stem, dark: this.dark, textSize: 16}) }.width('100%')
        }.width('100%').constraintSize({maxHeight: this.h * 0.19})
      }
      if (this.error) { LineText({text: this.error, dark: this.dark, tone: 'danger'}) }
      InkStrip({prefs: $prefs, tool: $tool, wheel: $wheel, pad: this.pad, commands: this.commands,
        dark: this.dark, screenHeight: this.h, canUndo: this.canUndo, canRedo: this.canRedo,
        onSave: () => this.savePrefs(), onEdit: () => this.edit()})
        .width('100%').height(48).enabled(!this.dialog && this.available)
      InkSurface({pad: this.pad, dark: this.dark, reducedMotion: !this.ws.prefs.motion, wheel: $wheel, tool: $tool,
        panel: $dialog, preferences: $prefs, commands: this.commands, onPreferencesChange: () => this.savePrefs(),
        onClearInk: () => this.clearInk(), canUndo: this.canUndo, canRedo: this.canRedo, onEdit: () => this.edit()})
        .width('100%').layoutWeight(1).enabled(this.available)
    }.padding(14).width('100%').height('100%').backgroundColor(panel(this.dark))
      .onAreaChange((a: Area, b: Area) => { this.h = Number(b.height); })
  }
}
