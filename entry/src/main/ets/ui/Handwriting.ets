import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { Workspace } from '../services/Workspace';
import { InkPad } from '../model/InkPad';
import { InkCommands, InkPreferences } from '../model/InkPreferences';
import { Tool as InkTool } from '../model/InkDrawing';
import { InkStrip } from '../pages/InkStrip';
import { InkSurface } from '../pages/InkSurface';
import { Edition } from '../domain/Types';
import { IllustratedStem } from '../pages/IllustratedStem';
import { Action, LineText, ink, panel, layer, dim, edge, pale, canvas, accent, pressEffect } from './Controls';
import { copy } from '../domain/Common';

@Component
export struct Handwriting {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop question: Edition | undefined = undefined;
  @Prop noteMode: boolean = false;
  @Prop wide: boolean = false;
  @Prop portrait: boolean = false;
  @Prop page: number = 0;
  @Prop total: number = 0;
  @Prop reviewAllowed: boolean = false;
  @Prop hasText: boolean = false;
  turn: (previous: boolean) => void = () => {};
  review: () => void = () => {};
  @Prop startImage: string = '';
  @State private prefs: InkPreferences = new InkPreferences();
  @State private tool: InkTool = InkTool.Pen;
  @State private wheel: boolean = false;
  @State private dialog: string = '';
  @State private canUndo: boolean = false;
  @State private canRedo: boolean = false;
  @State private hasInk: boolean = false;
  @State private full: boolean = false;
  @State private h: number = 720;
  @State private error: string = '';
  @State private available: boolean = false;
  private readonly commands: InkCommands = new InkCommands();
  pad: InkPad = new InkPad();
  fullChange: (full: boolean) => void = () => {};
  done: (value: string, close: boolean, dark: string) => void = () => {};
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
    this.hasInk = this.pad.count > 0;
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
    if (!this.alive || (close && this.dialog)) return;
    if (this.saving >= 0) clearTimeout(this.saving);
    this.saving = -1;
    try {
      if (close) this.pad.endStroke();
      if (this.changed && this.available) {
        const value = this.pad.png(this.getUIContext().vp2px(1));
        if (value.length > 4194304) {
          this.error = '手写图片过大，请减少插图或分段书写。';
          return;
        }
        this.error = '';
        this.original = value;
        this.changed = false;
      }
      let dark = '';
      if (close && this.original && this.available && !this.noteMode) {
        try { dark = this.pad.png(this.getUIContext().vp2px(1), true); } catch (_) {}
      }
      this.done(this.original, close, dark);
    } catch (_) { this.error = '手写图片保存失败，请稍后重试。'; }
  }

  private toolbarFade(): TransitionEffect {
    if (!this.ws.prefs.motion) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).animation({duration: 240, delay: 80, curve: Curve.EaseInOut}),
      TransitionEffect.opacity(0).animation({duration: 160, curve: Curve.EaseInOut}));
  }

  @Builder
  PaperActions() {
    Row({space: 12}) {
      Button('上一题', {type: ButtonType.Normal}).height(this.portrait ? 64 : 48).borderRadius(14)
        .constraintSize({minWidth: this.portrait ? 184 : 0}).backgroundColor(layer(this.dark)).fontColor(ink(this.dark))
        .enabled(this.page > 0).opacity(this.page > 0 ? 1 : 0.5).id('ink-previous')
        .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.turn(true))
      Blank()
      if (this.reviewAllowed) {
        Button('AI 审查', {type: ButtonType.Normal}).height(44).borderRadius(14)
          .fontColor(accent(this.dark)).backgroundColor(pale(this.dark)).id('ink-review')
          .enabled(this.hasText || this.hasInk).opacity(this.hasText || this.hasInk ? 1 : 0.5)
          .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(this.review)
        Text('确认后可附手写图片').fontSize(14).fontColor(dim(this.dark))
        Blank()
      }
      Button(this.page + 1 < this.total ? '下一题  →' : '交卷', {type: ButtonType.Normal})
        .height(this.portrait ? 64 : 48).borderRadius(14).constraintSize({minWidth: this.portrait ? 184 : 0})
        .backgroundColor(ink(this.dark)).fontColor(canvas(this.dark)).id('ink-next')
        .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.turn(false))
    }.width('100%').enabled(!this.dialog && this.available)
  }

  build() {
    Column({space: this.wide ? 6 : 10}) {
      Row({space: 8}) {
        Text(this.noteMode ? '手写笔记' : this.wide ? '手写作答　' + (this.page + 1) + ' / ' + this.total : '手写作答')
          .fontSize(17).fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).layoutWeight(1).maxLines(1)
          .textOverflow({overflow: TextOverflow.Ellipsis})
        Action({label: this.full ? '退出全屏' : '全屏手写', dark: this.dark, tag: 'ink-full', kind: 'soft', compact: true, onTap: () => {
          this.pad.endStroke(); this.wheel = false; this.full = !this.full; this.fullChange(this.full);
        }})
        Action({label: '完成手写', dark: this.dark, tag: 'ink-done', compact: true, onTap: () => this.finish(true)})
      }.width('100%').enabled(!this.dialog).transition(this.toolbarFade())
      if (this.error) { LineText({text: this.error, dark: this.dark, tone: 'danger'}) }
      InkStrip({prefs: $prefs, tool: $tool, wheel: $wheel, pad: this.pad, commands: this.commands,
        dark: this.dark, screenHeight: this.h, canUndo: this.canUndo, canRedo: this.canRedo,
        onSave: () => this.savePrefs(), onEdit: () => this.edit()})
        .width('100%').height(48).enabled(!this.dialog && this.available).transition(this.toolbarFade())
      if ((!this.full || this.wide) && this.question && !this.noteMode) {
        Scroll() {
          Column() {
            IllustratedStem({question: this.question, dark: this.dark, textSize: this.portrait ? 28 : this.wide ? 21 : 18})
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').constraintSize({maxHeight: this.h < 530 ? 48 : this.h * 0.22}).align(Alignment.TopStart)
      }
      InkSurface({pad: this.pad, dark: this.dark, reducedMotion: !this.ws.prefs.motion, wheel: $wheel, tool: $tool,
        panel: $dialog, preferences: $prefs, commands: this.commands, onPreferencesChange: () => this.savePrefs(),
        onClearInk: () => this.clearInk(), canUndo: this.canUndo, canRedo: this.canRedo, onEdit: () => this.edit()})
        .width('100%').layoutWeight(1).enabled(this.available)
      if (this.wide && !this.noteMode && this.h >= 440) {
        Divider().color(edge(this.dark))
        this.PaperActions()
      }
    }.padding(this.full ? 8 : this.portrait ? 38 : this.wide && this.h >= 530 ? 26 : 14)
      .width('100%').height('100%').backgroundColor(panel(this.dark))
      .onAreaChange((a: Area, b: Area) => { this.h = Number(b.height); })
  }
}
