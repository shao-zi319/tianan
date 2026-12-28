import { accentColor, selectionColor } from '../model/Theme';
import { Tool } from '../model/InkDrawing';
import { AnimatorResult } from '@kit.ArkUI';
import { disc, drawIcon, drawOption } from './InkWheelIcons';

const DEG: number = Math.PI / 180;
const RADIUS: number = 155;
const CENTER: number = 202;
const WIDTH: number = 404;
const HEIGHT: number = 396;
const EXPAND: number = 99;
const OPTION: number = 100;
const CLEAR: number = 3;

function fit(width: number, height: number): number {
  return Math.max(0.01, Math.min(1.2, width / WIDTH, height / HEIGHT));
}

function origin(point: number, extent: number, size: number, scale: number): number {
  const room = Math.max(0, extent - size * scale);
  return point < 0 ? room / 2 : Math.max(0, Math.min(room, point - CENTER * scale));
}

// Scale the overlay around the clamped centre, including when the nib is near a corner.
export function wheelTransition(w: number, h: number, x: number, y: number, reduced: boolean): TransitionEffect {
  if (reduced) return TransitionEffect.IDENTITY;
  const scale = fit(w, h);
  const cx = origin(x, w, WIDTH, scale) + CENTER * scale;
  const cy = origin(y, h, HEIGHT, scale) + CENTER * scale;
  return TransitionEffect.asymmetric(
    TransitionEffect.opacity(0).combine(TransitionEffect.scale({x: 0.35, y: 0.35, centerX: cx, centerY: cy}))
      .animation({duration: 300, curve: Curve.EaseOut}),
    TransitionEffect.opacity(0).combine(TransitionEffect.scale({x: 0.32, y: 0.32, centerX: cx, centerY: cy}))
      .animation({duration: 190, curve: Curve.EaseIn}));
}

function presets(tool: Tool): number[] {
  if (tool === Tool.Pen) return [0, 1, 2, 3];
  if (tool === Tool.Pencil) return [1.4, 3];
  if (tool === Tool.Highlight) return [9, 16, 28];
  if (tool === Tool.Eraser) return [10, 16, 20, 0];
  return [0, 0];
}

class WheelSlot {
  id: number;
  x: number;
  y: number;

  constructor(id: number, x: number, y: number) {
    this.id = id;
    this.x = x;
    this.y = y;
  }
}

@Component
export struct InkWheel {
  @Prop boardWidth: number = 0;
  @Prop boardHeight: number = 0;
  anchorX: number = -1;
  anchorY: number = -1;
  @Prop @Watch('paint') selected: Tool = Tool.Pen;
  @Prop @Watch('paint') color: string = '#142523';
  @Prop @Watch('paint') nib: number = 0;
  @Prop @Watch('paint') weight: number = 2.2;
  @Prop @Watch('paint') dark: boolean = false;
  @Prop @Watch('paint') canUndo: boolean = false;
  @Prop @Watch('paint') canRedo: boolean = false;
  @Prop @Watch('paint') guides: boolean = false;
  reducedMotion: boolean = false;
  onTool: (index: Tool) => void = () => {};
  onQuick: (index: Tool) => void = () => {};
  onNib: (nib: number) => void = () => {};
  onPreset: (index: Tool, width: number) => void = () => {};
  onGuides: () => void = () => {};
  onClear: () => void = () => {};
  onDismiss: () => void = () => {};

  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private wheelAnimator: AnimatorResult | null = null;
  private slots: WheelSlot[] = [];
  private full: number = 0;
  private nested: number = 0;
  private trimmed: number = 0;
  private submenu: Tool = Tool.Grip;
  private pointer: number = -1;
  private startX: number = 0;
  private startY: number = 0;
  private startIndex: number = -1;
  private startTime: number = 0;
  private startFull: number = 0;
  private dragged: boolean = false;
  private held: boolean = false;
  private holdTimer: number = -1;
  private slide: number = 0;
  private ready: boolean = false;

  aboutToAppear(): void {
    this.trimmed = this.selected === Tool.Eraser ? 1 : 0;
  }

  aboutToDisappear(): void {
    this.ready = false;
    this.cancelHold();
    this.stopMotion();
  }

  private stopMotion(): void {
    const motion = this.wheelAnimator;
    this.wheelAnimator = null;
    motion?.cancel();
  }

  private cancelHold(): void {
    if (this.holdTimer !== -1) clearTimeout(this.holdTimer);
    this.holdTimer = -1;
  }

  private scaleFactor(): number { return fit(this.boardWidth, this.boardHeight); }

  private band(radius: number, first: number, last: number, alpha: number): void {
    const ctx = this.ctx;
    ctx.save();
    ctx.globalAlpha = alpha;
    ctx.shadowBlur = 23;
    ctx.shadowOffsetY = 3;
    ctx.shadowColor = this.dark ? 'rgba(0,0,0,0.38)' : 'rgba(0,0,0,0.22)';
    ctx.lineCap = 'round';
    ctx.strokeStyle = this.dark ? '#303336' : '#FFFFFF';
    ctx.lineWidth = 40;
    ctx.beginPath();
    ctx.arc(0, 0, radius, (180 + first) * DEG, (180 + last + 0.001) * DEG);
    ctx.stroke();
    ctx.restore();
  }

  private icon(id: number, radius: number, angle: number, alpha: number, active: boolean, size: number = 0): void {
    if (alpha <= 0) return;
    const ctx = this.ctx;
    const x = -radius * Math.cos(angle * DEG), y = -radius * Math.sin(angle * DEG);
    if (alpha >= 0.5) this.slots.push(new WheelSlot(id, x, y));
    const ink = active ? accentColor(this.dark) : this.dark ? '#F6F7F9' : '#171B20';
    ctx.save();
    ctx.translate(x, y);
    ctx.globalAlpha = alpha;
    if (active) disc(ctx, 0, 0, 16, selectionColor(this.dark));
    if (this.pointer >= 0 && !this.dragged && id === this.startIndex) {
      disc(ctx, 0, 0, 16, this.dark ? '#30FFFFFF' : '#16000000');
      ctx.scale(0.91, 0.91);
    }
    if (id === Tool.Undo && !this.canUndo) {
      if (this.canRedo) ctx.scale(-1, 1);
      else ctx.globalAlpha = 0.18 * alpha;
    }
    if (id >= OPTION) drawOption(ctx, this.submenu, id - OPTION, ink, size);
    else drawIcon(ctx, id, this.color, ink, this.weight, this.nib);
    ctx.restore();
  }

  private divider(radius: number, angle: number): void {
    const ctx = this.ctx;
    const x = -Math.cos(angle * DEG), y = -Math.sin(angle * DEG);
    ctx.beginPath();
    ctx.moveTo((radius - 12) * x, (radius - 12) * y);
    ctx.lineTo((radius + 12) * x, (radius + 12) * y);
    ctx.lineWidth = 0.55;
    ctx.strokeStyle = this.dark ? '#A3A6A9' : '#C6C9CE';
    ctx.stroke();
  }

  private outerArc(): void {
    const values = presets(this.submenu);
    let first = -60;
    if (this.submenu === Tool.Pen) first = -45;
    if (this.submenu === Tool.Pencil) first = -9;
    if (this.submenu === Tool.Highlight) first = 6;
    if (this.submenu === Tool.Eraser) first = 20;
    const last = first + 15 * (values.length - 1);
    const t = this.nested;
    const radius = RADIUS - 22 * (1 - t);
    this.band(radius, first, first + (last - first) * t, t);
    for (let i = 0; i < values.length; i++) {
      const active = this.submenu === Tool.Grip ? i === 1 && this.guides :
        this.submenu === Tool.Pen ? i === this.nib : values[i] > 0 && Math.abs(this.weight - values[i]) < 0.05;
      const reveal = Math.max(0, Math.min(t, (t * (values.length - 1) - i + 0.75) / 0.75));
      this.icon(OPTION + i, radius, first + i * 15, reveal, active, values[i]);
    }
  }

  private paint(): void {
    if (!this.ready) return;
    const ctx = this.ctx;
    const scale = this.scaleFactor();
    const t = this.full, n = this.nested, trim = this.trimmed;
    const radius = RADIUS - n * 50;
    const step = 15 + 6.5 * n + (180 / 11 - 15) * t;
    const first = -11.25 * (1 - t) - 56.25 * n + (15 + 7 * n) * trim;
    const last = 101.25 + 78.75 * t - 3.75 * n - (18 + 7 * n) * trim;
    this.slots = [];
    ctx.clearRect(0, 0, WIDTH * scale, HEIGHT * scale);
    ctx.save();
    ctx.scale(scale, scale);
    ctx.translate(CENTER, CENTER);
    if (n > 0) this.outerArc();
    this.band(radius, first, last, 1);
    this.divider(radius, first + step * 1.5);

    // Only the tool strip scrolls. Keep the handle, undo and colour controls clear.
    this.icon(Tool.Grip, radius, first, 1, n > 0 && this.submenu === Tool.Grip);
    this.icon(Tool.Undo, radius, first + step, 1, false);
    const shortcuts = Math.max(0, 1 - t * 5 - trim * 2);
    const left = first + step * 1.5;
    const shortcutEdge = last - step * 1.5;
    const right = shortcuts > 0 ? Math.max(shortcutEdge, first + step * 5 + 7) : last + 8;
    // The glimpse of the next tool beside the width shortcut is also an expand target.
    if (shortcuts > 0.5 && this.slide === 0) {
      this.slots.push(new WheelSlot(EXPAND, -radius * Math.cos(shortcutEdge * DEG),
        -radius * Math.sin(shortcutEdge * DEG)));
    }
    ctx.save();
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.arc(0, 0, radius + 24, (180 + left) * DEG, (180 + right) * DEG);
    ctx.closePath();
    ctx.clip();
    for (let i: number = Tool.Pen; i <= Tool.Laser; i++) {
      // Preserve the saved laser tool ID while closing the gap in the expanded arc.
      if (i > Tool.Sticker && i < Tool.Laser) continue;
      const angle = first + step * (i === Tool.Laser ? 11 : i) - this.slide;
      const margin = Math.min(angle - left, right - angle);
      if (margin <= -5) continue;
      const alpha = Math.min(1, (margin + 5) / 12);
      this.icon(i, radius, angle, alpha, i === this.selected);
    }
    ctx.restore();
    if (shortcuts > 0) {
      ctx.save();
      ctx.globalAlpha = shortcuts;
      this.divider(radius, shortcutEdge);
      ctx.restore();
      this.icon(Tool.Width, radius, last - step, shortcuts, true);
      this.icon(Tool.Color, radius, last, shortcuts, false);
    }
    ctx.restore();
  }

  private settle(expanded: boolean, options: boolean, tool: Tool): void {
    this.stopMotion();
    const full = expanded ? 1 : 0;
    const nested = options ? 1 : 0;
    const trimmed = !expanded && tool === Tool.Eraser ? 1 : 0;
    const start = this.full, inner = this.nested, short = this.trimmed, shift = this.slide;
    if (this.reducedMotion || (start === full && inner === nested && short === trimmed && shift === 0)) {
      this.full = full;
      this.nested = nested;
      this.trimmed = trimmed;
      this.slide = 0;
      this.paint();
      return;
    }
    const motion = this.getUIContext().createAnimator({
      duration: inner !== nested ? 285 : start !== full ? 325 : 230,
      easing: 'ease-out', delay: 0, fill: 'forwards',
      direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    this.wheelAnimator = motion;
    motion.onFrame = (t: number) => {
      if (this.wheelAnimator !== motion) return;
      this.full = start + (full - start) * t;
      this.nested = inner + (nested - inner) * t;
      this.trimmed = short + (trimmed - short) * t;
      this.slide = shift * (1 - t);
      this.paint();
    };
    motion.onFinish = () => {
      if (this.wheelAnimator !== motion) return;
      this.wheelAnimator = null;
      this.full = full;
      this.nested = nested;
      this.trimmed = trimmed;
      this.slide = 0;
      this.paint();
    };
    motion.play();
  }

  private hit(x: number, y: number): number {
    const dx = x / this.scaleFactor() - CENTER;
    const dy = y / this.scaleFactor() - CENTER;
    let best = 24 * 24, id = -1;
    for (const slot of this.slots) {
      const d = (dx - slot.x) * (dx - slot.x) + (dy - slot.y) * (dy - slot.y);
      if (d < best) { best = d; id = slot.id; }
    }
    return id;
  }

  private openOptions(tool: Tool): void {
    if (tool !== Tool.Grip && tool !== this.selected) this.onQuick(tool);
    this.submenu = tool;
    this.settle(false, true, tool === Tool.Grip ? this.selected : tool);
  }

  private chooseOption(index: number): void {
    if (this.submenu === Tool.Grip) {
      if (index === 1) this.onGuides();
      this.settle(index === 0, false, this.selected);
    } else if (this.submenu === Tool.Pen) {
      this.onNib(index);
      this.settle(false, false, Tool.Pen);
    } else if (this.submenu === Tool.Eraser && index === CLEAR) {
      this.onClear();
    } else {
      const width = presets(this.submenu)[index];
      if (Math.abs(width - this.weight) < 0.05) {
        this.onTool(Tool.Width);
        return;
      }
      this.onPreset(this.submenu, width);
      this.settle(false, false, this.submenu);
    }
  }

  private chooseSlot(id: number): void {
    if (id < 0) {
      if (this.nested > 0) this.settle(false, false, this.selected);
      else this.onDismiss();
      return;
    }
    if (id === EXPAND) {
      this.settle(true, false, this.selected);
      return;
    }
    if (id >= OPTION) {
      this.chooseOption(id - OPTION);
      return;
    }
    const tool = id as Tool;
    if (tool === Tool.Grip) {
      if (this.nested > 0) this.settle(false, false, this.selected);
      else if (this.full > 0.5) this.openOptions(Tool.Grip);
      else this.settle(true, false, this.selected);
    } else if (tool === Tool.Undo) {
      const redo = this.canRedo && (!this.canUndo || Date.now() - this.startTime >= 450);
      if (this.canUndo || redo) this.onQuick(redo ? Tool.Redo : Tool.Undo);
    } else if (tool >= Tool.Pen && tool <= Tool.Eraser) {
      if (this.nested > 0 && this.submenu === tool) this.settle(false, false, this.selected);
      else if (tool === this.selected) this.openOptions(tool);
      else {
        this.onQuick(tool);
        this.settle(false, false, tool);
      }
    } else {
      this.onTool(tool);
    }
  }

  private press(p: TouchObject): void {
    this.pointer = p.id;
    this.startX = p.x;
    this.startY = p.y;
    this.startTime = Date.now();
    this.startIndex = this.hit(p.x, p.y);
    this.startFull = this.full;
    this.dragged = false;
    this.held = false;
    this.paint();
    if (this.startIndex === Tool.Grip || (this.startIndex >= Tool.Pen && this.startIndex <= Tool.Eraser)) {
      this.holdTimer = setTimeout(() => {
        this.holdTimer = -1;
        if (this.pointer < 0 || this.dragged) return;
        this.held = true;
        this.openOptions(this.startIndex as Tool);
      }, 400);
    }
  }

  private contact(event: TouchEvent): void {
    event.stopPropagation();
    const p = event.changedTouches[0];
    if (event.type === TouchType.Cancel) {
      this.cancelHold();
      this.pointer = -1;
      this.settle(this.startFull > 0.5, false, this.selected);
      return;
    }
    if (!p) return;
    if (event.type === TouchType.Down) {
      if (this.pointer < 0) this.press(p);
      return;
    }
    if (p.id !== this.pointer) return;
    const dx = p.x - this.startX, dy = p.y - this.startY;
    if (!this.dragged && dx * dx + dy * dy >= 36) {
      this.dragged = true;
      this.cancelHold();
    }
    if (this.dragged && !this.held && this.startIndex >= 0 && this.startIndex < OPTION &&
      this.nested === 0 && !this.reducedMotion) {
      this.stopMotion();
      const travel = Math.sqrt(dx * dx + dy * dy) / this.scaleFactor();
      // Drag tools past the fixed undo button, then unfurl the remaining arc.
      const fraction = Math.max(0, Math.min(1, (travel - 50) / 110));
      this.full = this.startFull + ((this.startFull < 0.5 ? 1 : 0) - this.startFull) * fraction;
      this.trimmed = this.selected === Tool.Eraser ? 1 - this.full : 0;
      this.slide = this.startFull < 0.5 ? Math.min(32, travel * 0.55) * (1 - fraction) : 0;
      this.paint();
    }
    if (event.type !== TouchType.Up) return;
    this.cancelHold();
    this.pointer = -1;
    this.paint();
    if (this.held) {
      const landing = this.hit(p.x, p.y);
      if (this.dragged && landing >= OPTION) this.chooseOption(landing - OPTION);
    } else if (this.dragged) {
      if (this.startIndex >= 0 && this.startIndex < OPTION) {
        this.settle(this.startFull < 0.5, false, this.selected);
      }
    } else {
      this.chooseSlot(this.startIndex);
    }
  }

  build() {
    Stack({alignContent: Alignment.TopStart}) {
      Row().width('100%').height('100%').backgroundColor(Color.Transparent)
        .onClick(() => { this.chooseSlot(-1); })
      Canvas(this.ctx).width(WIDTH * this.scaleFactor()).height(HEIGHT * this.scaleFactor())
        .position({x: origin(this.anchorX, this.boardWidth, WIDTH, this.scaleFactor()),
          y: origin(this.anchorY, this.boardHeight, HEIGHT, this.scaleFactor())})
        .id('ink-wheel').accessibilityText('手写工具轮盘，拖动展开，再点当前画笔查看选项')
        .onReady(() => { this.ready = true; this.paint(); })
        .onTouch((event: TouchEvent) => { this.contact(event); })
    }.width('100%').height('100%')
  }
}
