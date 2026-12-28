import { accentColor } from './Theme';
import { AnimatorResult, UIContext } from '@kit.ArkUI';
import { PanVelocity, ScrollAxis, resistEdge } from './InkScroll';
import { InkPreferences, isBrush } from './InkPreferences';
import { image } from '@kit.ImageKit';
import { InkItem, Point, Tool, bounds, layer, paint, replay } from './InkDrawing';
import { Snap, paintGuide, shapeOf, snapPoint } from './InkGeometry';

// Squared distance to a finite segment, including the single-dot case.
function distanceSquared(p: Point, a: Point, b: Point): number {
  const dx = b.x - a.x, dy = b.y - a.y;
  const length = dx * dx + dy * dy;
  const t = length ? Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0;
  const x = p.x - a.x - t * dx, y = p.y - a.y - t * dy;
  return x * x + y * y;
}

function side(p: Point, a: Point, b: Point): number {
  return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
}

// Sweep the whole eraser path between events so fast movements cannot skip a thin line.
function touches(line: InkItem, a: Point, b: Point, radius: number): boolean {
  const r = radius + line.width / 2;
  if (line.left > Math.max(a.x, b.x) + r || line.right < Math.min(a.x, b.x) - r ||
    line.top > Math.max(a.y, b.y) + r || line.bottom < Math.min(a.y, b.y) - r) return false;
  let prev = line.points[0];
  for (const p of line.points) {
    if (distanceSquared(p, a, b) <= r * r || distanceSquared(a, prev, p) <= r * r ||
      distanceSquared(b, prev, p) <= r * r ||
      (side(p, a, b) * side(prev, a, b) < 0 && side(a, prev, p) * side(b, prev, p) < 0)) return true;
    prev = p;
  }
  return false;
}

function inside(p: Point, polygon: Point[]): boolean {
  let found = false;
  let a = polygon[polygon.length - 1];
  for (const b of polygon) {
    if ((b.y > p.y) !== (a.y > p.y) && p.x < (a.x - b.x) * (p.y - b.y) / (a.y - b.y) + b.x) {
      found = !found;
    }
    a = b;
  }
  return found;
}

function contains(box: number[], p: Point, margin: number): boolean {
  return p.x >= box[0] - margin && p.x <= box[2] + margin &&
    p.y >= box[1] - margin && p.y <= box[3] + margin;
}

function rectangle(a: Point, b: Point): Point[] {
  return [a, {x: b.x, y: a.y}, b, {x: a.x, y: b.y}, a];
}

// Resample only candidate strokes. Long segments (especially shape edges) may
// cross the eraser without either original endpoint touching it.
function cutStroke(item: InkItem, removed: (p: Point) => boolean, step: number): InkItem[] {
  const parts: InkItem[] = [];
  let fragment: InkItem | null = null;
  let changed = false;
  let a = item.points[0];
  for (const b of item.points) {
    const dx = b.x - a.x, dy = b.y - a.y;
    const n = Math.max(1, Math.ceil(Math.sqrt(dx * dx + dy * dy) / step));
    let previous = a;
    for (let j = 1; j <= n; j++) {
      const p: Point = j === n ? b : {x: a.x + dx * j / n, y: a.y + dy * j / n, force: b.force};
      if (removed(p)) {
        changed = true;
        if (fragment && j > 1) fragment.add(previous);
        fragment = null;
      } else if (!fragment) {
        fragment = item.copyStyle();
        fragment.add(p);
        parts.push(fragment);
      } else if (j === n) fragment.add(p);
      previous = p;
    }
    a = b;
  }
  return changed ? parts : [item];
}

function erasable(item: InkItem, prefs: InkPreferences): boolean {
  if (item.boxed) return false;
  return !prefs.highlightsOnly || item.tool === Tool.Highlight;
}

class Sheet {
  items: InkItem[] = [];
  history: InkItem[][] = [];
  future: InkItem[][] = [];
}

export class InkPad {
  // History shares finished items and photo buffers. Only changed items are replaced.
  private sheets: Sheet[] = [new Sheet()];
  private sheet: number = 0;
  private get items(): InkItem[] { return this.sheets[this.sheet].items; }
  private set items(value: InkItem[]) { this.sheets[this.sheet].items = value; }
  private get history(): InkItem[][] { return this.sheets[this.sheet].history; }
  private get future(): InkItem[][] { return this.sheets[this.sheet].future; }
  get sheetNumber(): number { return this.sheet + 1; }
  get sheetCount(): number { return this.sheets.length; }
  private selected: InkItem[] = [];
  private clipboard: InkItem[] = [];
  private lasers: InkItem[] = [];
  private timers: number[] = [];
  private active: number = -1;
  private drawing: InkItem | null = null;
  private previous: Point = {x: 0, y: 0};
  private origin: Point = {x: 0, y: 0};
  private moving: InkItem[] = [];
  private movingIndices: number[] = [];
  private resizing: boolean = false;
  private recorded: boolean = false;
  private fromPen: boolean = false;
  private pendingTip: boolean = false;

  get waitingForPressure(): boolean { return this.pendingTip; }
  private pinching: InkItem | null = null;
  private pinchAngle: number = 0;
  private pinchSpan: number = 0;
  private width: number = 0;
  private height: number = 0;
  // Fit changes the page layout. Zoom changes only the viewport and never the exported ink.
  private scale: number = 1;
  private zoom: number = 1;
  private viewX: number = 0;
  private viewY: number = 0;
  private zoomSpan: number = 0;
  private zoomStart: number = 1;
  private zoomAnchor: Point = {x: 0, y: 0};
  private panId: number = -1;
  private panX: number = 0;
  private panY: number = 0;
  private readonly panVelocity: PanVelocity = new PanVelocity();
  private viewMotion: AnimatorResult | null = null;
  onViewMotion: (moving: boolean) => void = () => {};

  get slidingView(): boolean { return this.viewMotion !== null; }
  get draggingView(): boolean { return this.panId >= 0; }

  // The canvas backing store stays viewport-sized, even when scrolling a long answer.
  private get paperHeight(): number {
    return Math.max(this.height, Math.min(2400, 3 * this.height));
  }

  get zoomPercent(): number { return Math.round(this.zoom * 100); }
  get pinchingView(): boolean { return this.zoomSpan > 0; }
  get scrollX(): number { return 0 - this.viewX; }
  get scrollWidth(): number { return this.width * this.zoom; }
  get scrollY(): number { return 0 - this.viewY; }
  get scrollHeight(): number { return this.paperHeight * this.zoom; }

  private get displayScale(): number { return this.scale * this.zoom; }
  private pageX(x: number): number { return (x - this.viewX) / this.zoom; }
  private pageY(y: number): number { return (y - this.viewY) / this.zoom; }

  private dark: boolean = false;
  private guides: boolean = false;
  private ctx: CanvasRenderingContext2D | null = null;
  private shape: string = '直线';
  private nextFigure: number = 1;
  private startSnap: Snap | null = null;
  private endSnap: Snap | null = null;
  private recognitionTimer: number = -1;
  private pausedFigure: InkItem | null = null;
  private pausedAt: Point | null = null;
  onSelection: (count: number, tint: boolean) => void = () => {};
  onTextTap: (text: string) => void = () => {};

  get count(): number { return this.sheets.reduce((total: number, page: Sheet) => total + page.items.length, 0); }
  get hasSelection(): boolean { return this.selected.length > 0; }

  switchSheet(number: number): void {
    if (number < 1 || number > this.sheets.length + 1) return;
    this.deselect();
    this.lasers = [];
    if (number > this.sheets.length) this.sheets.push(new Sheet());
    this.sheet = number - 1;
    this.resetView();
    this.layout(this.width, this.height);
  }

  arrange(front: boolean): void {
    if (!this.selected.length) return;
    this.record();
    const rest = this.items.filter((item: InkItem) => !this.selected.includes(item));
    const ordered = front ? rest.concat(this.selected) : this.selected.concat(rest);
    this.items = [];
    for (const item of ordered) this.insert(item);
    this.redraw();
  }

  sample(x: number, y: number): string {
    if (!this.ctx) return '';
    const rgba = this.ctx.getImageData(x, y, 1, 1).data;
    if (rgba.length < 4 || rgba[3] === 0) return this.dark ? '#252B2C' : '#EFF3F2';
    return '#' + [rgba[0], rgba[1], rgba[2]].map((c: number) => c.toString(16).padStart(2, '0')).join('');
  }

  clearStrokes(): boolean {
    this.deselect();
    const kept = this.items.filter((item: InkItem) => item.boxed);
    if (kept.length === this.items.length) return false;
    this.record();
    this.items = kept;
    this.redraw();
    return true;
  }

  get canUndo(): boolean { return this.history.length > 0; }
  get canRedo(): boolean { return this.future.length > 0; }
  get canPaste(): boolean { return this.clipboard.length > 0; }

  selectionFrame(): number[] {
    if (!this.selected.length) return [];
    const box = bounds(this.selected);
    return [box[0] * this.displayScale + this.viewX, box[1] * this.displayScale + this.viewY,
      box[2] * this.displayScale + this.viewX, box[3] * this.displayScale + this.viewY];
  }

  selectionColor(): string {
    const item = this.selected.find((entry: InkItem) => !entry.photo);
    return item ? item.color : '';
  }

  attach(ctx: CanvasRenderingContext2D, dark: boolean, guides: boolean = false): void {
    this.guides = guides;
    this.ctx = ctx;
    this.dark = dark;
    this.redraw();
  }

  endStroke(): void {
    this.stopViewMotion();
    if (this.recognitionTimer !== -1) clearTimeout(this.recognitionTimer);
    this.recognitionTimer = -1;
    this.pausedFigure = null;
    this.pausedAt = null;
    this.startSnap = null;
    this.endSnap = null;
    const line = this.drawing;
    const pending = this.pendingTip;
    this.pendingTip = false;
    this.active = -1;
    this.drawing = null;
    this.moving = [];
    this.movingIndices = [];
    this.pinching = null;
    this.recorded = false;
    if (line && line.tool === Tool.Laser && line.laserPoint) this.redraw();
    if (line && line.tool === Tool.Laser && !line.laserPoint) {
      this.lasers.push(line);
      const timer: number = setTimeout(() => {
        this.lasers = this.lasers.filter((item: InkItem) => item !== line);
        this.timers = this.timers.filter((id: number) => id !== timer);
        this.redraw();
      }, 2000);
      this.timers.push(timer);
    }
    if (pending || (line && (line.tool === Tool.Select || line.tool === Tool.Shape))) this.redraw();
  }

  detach(): void {
    this.onViewMotion = () => {};
    this.endStroke();
    this.ctx = null;
    this.width = 0;
    this.height = 0;
    this.onSelection = () => {};
    this.onTextTap = () => {};
    this.selected = [];
    for (const timer of this.timers) clearTimeout(timer);
    this.timers = [];
    this.lasers = [];
  }

  private resetView(): void {
    this.stopViewMotion();
    this.zoom = 1;
    this.viewX = 0;
    this.viewY = 0;
  }

  private placeView(zoom: number, x: number, y: number): void {
    if (zoom === this.zoom && x === this.viewX && y === this.viewY) return;
    this.zoom = zoom;
    this.viewX = x;
    this.viewY = y;
    this.redraw();
  }

  private updateView(zoom: number, x: number, y: number, elastic: boolean): void {
    const minX = this.width - this.width * zoom;
    const minY = this.height - this.paperHeight * zoom;
    const left = elastic ? resistEdge(this.viewX, x, minX) : Math.max(minX, Math.min(0, x));
    const top = elastic ? resistEdge(this.viewY, y, minY) : Math.max(minY, Math.min(0, y));
    this.placeView(zoom, left, zoom === 1 && this.zoom > 1 ? 0 : top);
  }

  stopViewMotion(): void {
    const motion = this.viewMotion;
    const navigating = this.pinchingView || this.draggingView || this.slidingView;
    this.viewMotion = null;
    this.zoomSpan = 0;
    this.panId = -1;
    motion?.cancel();
    if (!navigating) return;
    this.updateView(this.zoom, this.viewX, this.viewY, false);
    this.onViewMotion(false);
  }

  private glide(ui: UIContext, time: number): void {
    const x = new ScrollAxis(this.viewX, this.panVelocity.release(true, time), this.width - this.scrollWidth);
    const y = new ScrollAxis(this.viewY, this.panVelocity.release(false, time), this.height - this.scrollHeight);
    const duration = Math.ceil(Math.max(x.duration, y.duration));
    if (!duration) return;
    const motion = ui.createAnimator({
      duration: duration, easing: 'linear', delay: 0, fill: 'forwards',
      direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    this.viewMotion = motion;
    motion.onFrame = (progress: number) => {
      if (this.viewMotion !== motion) return;
      const elapsed = progress * duration;
      this.placeView(this.zoom, x.position(elapsed), y.position(elapsed));
      this.onViewMotion(true);
    };
    motion.onFinish = () => {
      if (this.viewMotion !== motion) return;
      this.viewMotion = null;
      this.updateView(this.zoom, x.position(duration), y.position(duration), false);
      this.onViewMotion(false);
    };
    motion.play();
  }

  navigateView(event: TouchEvent, ui: UIContext, reducedMotion: boolean): void {
    if (this.active !== -1 || event.type === TouchType.Cancel || !this.width || !this.height) {
      this.stopViewMotion();
      return;
    }
    const time = event.timestamp / 1000000;
    // After a pinch, anchor the drag to the remaining finger, not the pinch midpoint.
    const contacts = event.type === TouchType.Up ?
      event.touches.filter((t: TouchObject) => !event.changedTouches.some((up: TouchObject) => up.id === t.id)) :
      event.touches;
    if (!contacts.length && event.type === TouchType.Up) {
      const release = this.pinchingView || this.draggingView;
      this.zoomSpan = 0;
      this.panId = -1;
      if (release && !reducedMotion) this.glide(ui, time);
      else this.updateView(this.zoom, this.viewX, this.viewY, false);
      return;
    }
    if (contacts.length === 1) {
      const wasPinching = this.pinchingView;
      this.zoomSpan = 0;
      const finger = contacts[0];
      if (event.type === TouchType.Down || wasPinching) {
        this.panId = finger.id;
        // A two-finger release often arrives as two successive Up events.
        if (!wasPinching) this.panVelocity.reset(time);
      } else if (event.type === TouchType.Move && finger.id === this.panId) {
        const dx = finger.x - this.panX, dy = finger.y - this.panY;
        this.panVelocity.track(dx, dy, time);
        this.updateView(this.zoom, this.viewX + dx, this.viewY + dy, !reducedMotion);
      } else {
        this.stopViewMotion();
        return;
      }
      this.panX = finger.x;
      this.panY = finger.y;
      return;
    }
    if (contacts.length !== 2) {
      this.stopViewMotion();
      return;
    }
    this.panId = -1;
    const a = contacts[0], b = contacts[1];
    const centerX = (a.x + b.x) / 2, centerY = (a.y + b.y) / 2;
    const span = Math.sqrt((a.x - b.x) ** 2 + (a.y - b.y) ** 2);
    if (event.type === TouchType.Down || event.type === TouchType.Up) {
      this.panVelocity.reset(time);
      this.panX = centerX;
      this.panY = centerY;
      this.zoomSpan = Math.max(8, span);
      this.zoomStart = this.zoom;
      this.zoomAnchor = {x: this.pageX(centerX), y: this.pageY(centerY)};
      return;
    }
    if (event.type !== TouchType.Move || !this.zoomSpan) return;
    const requested = Math.max(1, Math.min(4, this.zoomStart * span / this.zoomSpan));
    // Filter only scale jitter. The midpoint can still move at either zoom limit.
    const next = requested > 1 && requested < 4 && Math.abs(requested - this.zoom) < 0.002 ?
      this.zoom : requested;
    // Only the moving midpoint contributes to inertia, never the zoom-induced displacement.
    if (next === 1 && this.zoom > 1) this.panVelocity.reset(time);
    else this.panVelocity.track(centerX - this.panX, centerY - this.panY, time);
    this.panX = centerX;
    this.panY = centerY;
    this.updateView(next, centerX - this.zoomAnchor.x * next, centerY - this.zoomAnchor.y * next,
      !reducedMotion && next === this.zoom);
    // Re-anchor after edge clamping so reversing direction responds immediately.
    this.zoomAnchor.x = this.pageX(centerX);
    this.zoomAnchor.y = this.pageY(centerY);
  }

  layout(width: number, height: number): void {
    if (this.width !== width || this.height !== height) this.resetView();
    this.width = width;
    this.height = height;
    if (width <= 0 || height <= 0) return;
    const box = bounds(this.items);
    this.scale = Math.min(1, width / (box[2] + 3), this.paperHeight / (box[3] + 3));
    this.redraw();
  }

  private redraw(): void {
    const ctx = this.ctx;
    if (!ctx || !this.width || !this.height) return;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, this.width, this.height);
    ctx.translate(this.viewX, this.viewY);
    ctx.scale(this.zoom, this.zoom);
    // The guide layer is only visible while writing. PNG replay contains answer items only.
    if (this.guides) {
      ctx.save();
      ctx.strokeStyle = this.dark ? '#414A4B' : '#D4E0DD';
      ctx.lineWidth = 0.65;
      ctx.beginPath();
      for (let y = 36; y < this.paperHeight; y += 36) {
        ctx.moveTo(0, y);
        ctx.lineTo(this.width, y);
      }
      ctx.stroke();
      ctx.restore();
    }
    ctx.scale(this.scale, this.scale);
    // Cull off-screen strokes during navigation. PNG export still replays the whole page.
    const top = this.pageY(0) / this.scale;
    const bottom = this.pageY(this.height) / this.scale;
    const left = this.pageX(0) / this.scale;
    const right = this.pageX(this.width) / this.scale;
    for (const item of this.items) {
      if (item.bottom < top || item.top > bottom || item.right < left || item.left > right) continue;
      paint(ctx, item, this.dark);
    }
    replay(ctx, this.lasers, this.dark);
    if (this.pendingTip && this.drawing) paint(ctx, this.drawing, this.dark);
    const line = this.drawing;
    if (line && (line.tool === Tool.Select || line.tool === Tool.Laser || line.tool === Tool.Shape)) {
      if (line.tool === Tool.Shape) {
        const preview = this.shape === '智能' ? (this.pausedFigure || line) : shapeOf(line, this.shape);
        paint(ctx, preview, this.dark);
        if (this.startSnap) paintGuide(ctx, this.startSnap, this.origin, this.displayScale, accentColor(this.dark));
        if (this.endSnap) paintGuide(ctx, this.endSnap, this.origin, this.displayScale, accentColor(this.dark));
      } else paint(ctx, line, this.dark);
    }
    if (this.selected.length > 0) {
      const box = bounds(this.selected);
      const u = 1 / this.displayScale;
      ctx.save();
      ctx.lineWidth = 1.5 * u;
      ctx.strokeStyle = accentColor(this.dark);
      ctx.setLineDash([5 * u, 3 * u]);
      ctx.strokeRect(box[0] - 3 * u, box[1] - 3 * u, box[2] - box[0] + 6 * u, box[3] - box[1] + 6 * u);
      ctx.fillStyle = '#078C7B';
      ctx.beginPath();
      ctx.arc(box[2] + 3 * u, box[3] + 3 * u, 6 * u, 0, 2 * Math.PI);
      ctx.fill();
      ctx.restore();
    }
  }

  private record(): void {
    this.sheets[this.sheet].future = [];
    this.history.push(this.items.slice());
    if (this.history.length > 80) this.history.shift();
  }

  private insert(item: InkItem): void {
    let i = this.items.length;
    while (i && layer(this.items[i - 1]) > layer(item)) i--;
    this.items.splice(i, 0, item);
  }

  private select(items: InkItem[]): void {
    this.selected = items;
    this.onSelection(items.length, items.some((item: InkItem) => !item.photo));
    this.redraw();
  }

  deselect(): void {
    this.endStroke();
    if (this.selected.length) this.select([]);
  }

  undo(redo: boolean = false): void {
    this.endStroke();
    const snapshot = (redo ? this.future : this.history).pop();
    if (!snapshot) return;
    (redo ? this.history : this.future).push(this.items);
    this.items = snapshot;
    this.select([]);
    this.layout(this.width, this.height);
  }

  clear(): void {
    this.endStroke();
    if (!this.items.length) return;
    this.record();
    this.items = [];
    this.scale = 1;
    this.resetView();
    this.select([]);
  }

  copy(): void {
    this.clipboard = this.selected.slice();
  }

  private pasteOffset(first: number, last: number, viewport: number, extent: number, page: number): number {
    const size = last - first;
    const visible = extent / this.displayScale;
    const origin = viewport / this.scale;
    // Keep the usual duplicate offset, but bring a copy from outside the viewport into sight.
    const desired = first + 18 / this.displayScale;
    const placed = size > visible ? origin + (visible - size) / 2 :
      Math.max(origin, Math.min(desired, origin + visible - size));
    return Math.max(0, Math.min(placed, page / this.scale - size)) - first;
  }

  paste(): void {
    if (!this.canPaste) return;
    this.endStroke();
    this.record();
    const box = bounds(this.clipboard);
    const dx = this.pasteOffset(box[0], box[2], this.pageX(0), this.width, this.width);
    const dy = this.pasteOffset(box[1], box[3], this.pageY(0), this.height, this.paperHeight);
    const added = this.clipboard.map((item: InkItem) => item.transform(dx, dy));
    const ids = new Map<number, number>();
    for (const item of added) {
      if (item.figureId) {
        ids.set(item.figureId, this.nextFigure);
        item.figureId = this.nextFigure++;
      }
    }
    for (const item of added) {
      item.linked = item.linked.map((id: number) => ids.get(id) || 0).filter((id: number) => id > 0);
      this.insert(item);
    }
    this.select(added);
    this.layout(this.width, this.height);
  }

  removeSelected(): void {
    this.endStroke();
    this.record();
    this.items = this.items.filter((item: InkItem) => !this.selected.includes(item));
    this.select([]);
  }

  recolor(color: string): void {
    this.endStroke();
    this.record();
    const next: InkItem[] = [];
    for (const item of this.selected) {
      const changed = item.transform();
      if (!changed.photo) changed.color = color;
      this.items[this.items.indexOf(item)] = changed;
      next.push(changed);
    }
    this.select(next);
  }

  // Placement uses page vp after reversing the viewport zoom.
  private place(item: InkItem, x: number, y: number, w: number, h: number): void {
    const left = Math.max(0, Math.min(x, this.width - w));
    const top = Math.max(0, Math.min(y, this.paperHeight - h));
    item.add({x: left / this.scale, y: top / this.scale});
    item.add({x: (left + w) / this.scale, y: (top + h) / this.scale});
    this.record();
    this.insert(item);
    this.select([item]);
  }

  insertPhoto(photo: image.PixelMap, w: number, h: number, attachment: boolean = false): void {
    const item = new InkItem(Tool.Photo, 0, '');
    item.photo = photo;
    item.attachment = attachment;
    const factor = 0.64 * Math.min(this.width / w, this.height / h) / this.zoom;
    item.photoWidth = factor * w / this.scale;
    item.photoHeight = factor * h / this.scale;
    this.place(item, this.pageX(this.width / 2) - factor * w / 2,
      this.pageY(this.height / 2) - factor * h / 2, factor * w, factor * h);
  }

  insertText(text: string, x: number, y: number, size: number, color: string, sticker: boolean, edit: boolean): void {
    const ctx = this.ctx;
    if (!ctx || !text.trim()) return;
    x = this.pageX(x);
    y = this.pageY(y);
    const old = edit ? this.selected[0] : undefined;
    if (old) {
      x = old.left * this.scale;
      y = old.top * this.scale;
      size = old.width * this.scale;
      color = old.color;
    }
    const item = new InkItem(sticker ? Tool.Sticker : Tool.Text, size / this.scale, color);
    item.text = text;
    ctx.save();
    ctx.font = size + 'vp sans-serif';
    let w = size;
    const rows = text.split('\n');
    for (const row of rows) w = Math.max(w, ctx.measureText(row).width + 2);
    ctx.restore();
    const h = size * 1.35 * rows.length;
    const fit = Math.min(1, this.width / w, this.height / h);
    item.width *= fit;
    if (sticker) { x -= w * fit / 2; y -= h * fit / 2; }
    this.place(item, x, y, w * fit, h * fit);
    if (old) {
      this.items.splice(this.items.indexOf(old), 1);
      this.redraw();
    }
  }

  // Two fingers manipulate only a selected photo, never the underlying ink.
  pinchPhoto(event: TouchEvent): boolean {
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.pinching) this.endStroke();
      return false;
    }
    if (this.active !== -1 || this.selected.length !== 1 || !this.selected[0].photo ||
      event.touches.length !== 2) return false;
    const a = event.touches[0], b = event.touches[1];
    const x = this.pageX((a.x + b.x) / 2) / this.scale;
    const y = this.pageY((a.y + b.y) / 2) / this.scale;
    const dx = a.x - b.x, dy = a.y - b.y;
    const span = Math.sqrt(dx * dx + dy * dy);
    if (span < 8) return false;
    const angle = Math.atan2(dy, dx);
    if (event.type === TouchType.Down) {
      if (!contains(bounds(this.selected), {x: x, y: y}, 8 / this.displayScale)) return false;
      this.pinching = this.selected[0];
      this.pinchAngle = angle;
      this.pinchSpan = span;
      this.origin = {x: x, y: y};
      this.recorded = false;
      return false;
    }
    const old = this.pinching;
    if (!old) return false;
    const item = new InkItem(Tool.Photo, 0, '');
    item.photo = old.photo;
    item.attachment = old.attachment;
    item.rotation = old.rotation + angle - this.pinchAngle;
    const cos = Math.abs(Math.cos(item.rotation)), sin = Math.abs(Math.sin(item.rotation));
    const w = old.photoWidth * cos + old.photoHeight * sin;
    const h = old.photoWidth * sin + old.photoHeight * cos;
    const maxX = this.width / this.scale, maxY = this.paperHeight / this.scale;
    const factor = Math.min(maxX / w, maxY / h, Math.max(24 / (this.scale * Math.max(w, h)), span / this.pinchSpan));
    item.photoWidth = old.photoWidth * factor;
    item.photoHeight = old.photoHeight * factor;
    const left = Math.max(0, Math.min(maxX - w * factor, (old.left + old.right - w * factor) / 2 + x - this.origin.x));
    const top = Math.max(0, Math.min(maxY - h * factor, (old.top + old.bottom - h * factor) / 2 + y - this.origin.y));
    item.add({x: left, y: top});
    item.add({x: left + w * factor, y: top + h * factor});
    if (!this.recorded) this.record();
    this.recorded = true;
    this.items[this.items.indexOf(this.selected[0])] = item;
    this.selected[0] = item;
    this.redraw();
    return true;
  }

  private erase(from: Point, to: Point, radius: number, prefs: InkPreferences, loop: Point[] = []): boolean {
    const circling = loop.length > 2;
    let changed = false;
    const result: InkItem[] = [];
    for (const item of this.items) {
      if (!erasable(item, prefs) || (!circling && !touches(item, from, to, radius))) {
        result.push(item);
        continue;
      }
      if (circling || prefs.eraserMode === 0) {
        const r = radius + item.width / 2;
        const parts = cutStroke(item, (p: Point) => circling ? inside(p, loop) :
          distanceSquared(p, from, to) <= r * r, Math.max(0.5, Math.min(2 / this.scale, radius / 2)));
        if (parts[0] === item) {
          result.push(item);
          continue;
        }
        if (!circling || !prefs.wholeLoop) {
          for (const part of parts) result.push(part);
        }
      }
      changed = true;
    }
    if (changed) {
      if (!this.recorded) this.record();
      this.recorded = true;
      this.items = result;
      this.redraw();
    }
    return changed;
  }

  // Move and resize a connected set with one affine transform and one undo entry.
  private includeLocked(): void {
    const ids = new Set<number>();
    for (const item of this.moving) if (item.figureId) ids.add(item.figureId);
    const present = new Set<number>();
    for (const item of this.items) if (item.figureId) present.add(item.figureId);
    if (!ids.size) return;
    let previous = 0;
    while (previous !== ids.size) {
      previous = ids.size;
      for (const item of this.items) {
        if (!item.figureId) continue;
        if (ids.has(item.figureId) || item.linked.some((id: number) => ids.has(id))) {
          ids.add(item.figureId);
          for (const id of item.linked) if (present.has(id)) ids.add(id);
        }
      }
    }
    for (const item of this.items) {
      if (ids.has(item.figureId) && !this.selected.includes(item)) this.moving.push(item);
    }
  }

  private beginSelection(p: Point, lock: boolean): boolean {
    if (this.selected.length) {
      const box = bounds(this.selected);
      this.resizing = Math.abs(box[2] + 3 / this.displayScale - p.x) < 10 / this.displayScale &&
        Math.abs(box[3] + 3 / this.displayScale - p.y) < 10 / this.displayScale;
      if (this.resizing || contains(box, p, 4 / this.displayScale)) {
        // Only transform dependants. Delete, copy and tint still act on the visible lasso.
        this.moving = this.selected.slice();
        if (lock) this.includeLocked();
        this.movingIndices = this.moving.map((item: InkItem) => this.items.indexOf(item));
        return true;
      }
      this.select([]);
    }
    return false;
  }

  private finishSelection(line: InkItem, prefs: InkPreferences): void {
    const box = bounds([line]);
    const tap = Math.max(box[2] - box[0], box[3] - box[1]) * this.displayScale < 8;
    const selected: InkItem[] = [];
    for (let i = this.items.length - 1; i >= 0; i--) {
      const item = this.items[i];
      if (!prefs.targets[item.category]) continue;
      if (tap) {
        if (item.boxed ? contains(bounds([item]), this.origin, 2 / this.displayScale) :
          touches(item, this.origin, this.origin, 6 / this.displayScale)) {
          selected.push(item);
          break;
        }
      } else if (item.boxed ? inside({x: (item.left + item.right) / 2, y: (item.top + item.bottom) / 2}, line.points) :
        (item.points.some((p: Point) => inside(p, line.points)) ||
          line.points.some((p: Point, j: number) => j > 0 && touches(item, line.points[j - 1], p, 0)))) {
        selected.unshift(item);
      }
    }
    this.select(selected);
  }

  resizeSelection(factor: number, lock: boolean): boolean {
    if (!this.selected.length || factor === 1) return false;
    this.endStroke();
    this.moving = this.selected.slice();
    if (lock) this.includeLocked();
    this.movingIndices = this.moving.map((item: InkItem) => this.items.indexOf(item));
    const box = bounds(this.selected);
    this.resizing = true;
    this.origin = {x: box[2], y: box[3]};
    const changed = this.transformSelection({x: box[0] + (box[2] - box[0]) * factor,
      y: box[1] + (box[3] - box[1]) * factor});
    this.endStroke();
    return changed;
  }

  private transformSelection(p: Point): boolean {
    if (!this.recorded) this.record();
    this.recorded = true;
    const box = bounds(this.moving);
    const maxX = this.width / this.scale, maxY = this.paperHeight / this.scale;
    let dx = Math.max(-box[0], Math.min(p.x - this.origin.x, maxX - box[2]));
    let dy = Math.max(-box[1], Math.min(p.y - this.origin.y, maxY - box[3]));
    let factor = 1;
    if (this.resizing) {
      const focus = bounds(this.moving.slice(0, this.selected.length));
      const fw = focus[2] - focus[0], fh = focus[3] - focus[1];
      const delta = ((p.x - this.origin.x) * fw + (p.y - this.origin.y) * fh) / Math.max(1, fw * fw + fh * fh);
      const minimum = Math.min(1, 6 / (this.scale * Math.max(fw, fh)));
      const limit = Math.min((maxX - focus[0]) / (box[2] - focus[0]), (maxY - focus[1]) / (box[3] - focus[1]),
        focus[0] > box[0] ? focus[0] / (focus[0] - box[0]) : Infinity,
        focus[1] > box[1] ? focus[1] / (focus[1] - box[1]) : Infinity);
      factor = Math.min(Math.max(1, limit), Math.max(minimum, 1 + delta));
      dx = focus[0] * (1 - factor);
      dy = focus[1] * (1 - factor);
    }
    for (let i = 0; i < this.moving.length; i++) {
      const next = this.moving[i].transform(dx, dy, factor);
      this.items[this.movingIndices[i]] = next;
      if (i < this.selected.length) this.selected[i] = next;
    }
    this.redraw();
    return true;
  }

  private extendDiagram(line: InkItem, point: Point, prefs: InkPreferences): void {
    if (this.shape !== '智能') {
      const direction = this.shape === '直线' || this.shape === '箭头' || this.shape === '折线';
      this.endSnap = snapPoint(point, this.origin, this.items, prefs, this.displayScale, direction);
      line.add(this.endSnap.point);
      return;
    }
    if (this.pausedAt && distanceSquared(point, this.pausedAt, this.pausedAt) < 16 / (this.displayScale * this.displayScale)) return;
    this.pausedAt = point;
    this.pausedFigure = null;
    line.add(point);
    if (!prefs.pauseShape) return;
    if (this.recognitionTimer !== -1) clearTimeout(this.recognitionTimer);
    this.recognitionTimer = setTimeout(() => {
      this.recognitionTimer = -1;
      if (this.drawing !== line) return;
      this.pausedFigure = shapeOf(line, '智能');
      this.redraw();
    }, 360);
  }

  private finishDiagram(line: InkItem, prefs: InkPreferences): boolean {
    const diagram = this.pausedFigure || shapeOf(line, this.shape);
    if (diagram.figure === '直线' || diagram.figure === '箭头') {
      if (this.shape === '智能') {
        const first = snapPoint(diagram.points[0], null, this.items, prefs, this.displayScale, false);
        const last = snapPoint(diagram.points[1], first.point, this.items, prefs, this.displayScale, true);
        this.startSnap = first;
        this.endSnap = last;
        const raw = line.copyStyle();
        raw.add(first.point);
        raw.add(last.point);
        return this.commitDiagram(shapeOf(raw, diagram.figure), prefs);
      }
    }
    return this.commitDiagram(diagram, prefs);
  }

  private commitDiagram(diagram: InkItem, prefs: InkPreferences): boolean {
    if (Math.max(diagram.right - diagram.left, diagram.bottom - diagram.top) <= diagram.width + 0.1) return false;
    diagram.figureId = this.nextFigure++;
    if (prefs.assist && prefs.anchorLock) {
      if (this.startSnap && this.startSnap.owner) diagram.linked.push(this.startSnap.owner);
      if (this.endSnap && this.endSnap.owner && !diagram.linked.includes(this.endSnap.owner)) {
        diagram.linked.push(this.endSnap.owner);
      }
    }
    this.record();
    this.insert(diagram);
    return true;
  }

  // Keep a stationary nib provisional so a pressure hold leaves no dot or undo entry.
  pressureHold(prefs: InkPreferences): boolean {
    if (!this.pendingTip) return false;
    this.pendingTip = false;
    this.drawing = null;
    this.redraw();
    if (prefs.eraserMode === 2) {
      this.drawing = new InkItem(Tool.Select, 1.5 / this.displayScale, accentColor(this.dark));
      this.drawing.add(this.origin);
      return false;
    }
    return this.erase(this.origin, this.origin, prefs.widths[Tool.Eraser] / (2 * this.displayScale), prefs);
  }

  // Only a new down on this canvas can start a gesture. Tool changes drop trailing moves.
  touch(event: TouchEvent, tool: Tool, width: number, color: string, prefs: InkPreferences, pressure: number): boolean {
    const pen = event.sourceTool === SourceTool.Pen;
    if (!this.ctx || !this.width || !this.height || (!pen && !prefs.fingers)) return false;
    if (this.active >= 0 && !pen && this.fromPen) return false;
    if (event.type !== TouchType.Down && pen !== this.fromPen) return false;
    const shape = prefs.shape;
    const loop = tool === Tool.Eraser && prefs.eraserMode === 2;
    const radius = width / (2 * this.displayScale);
    const input = event.changedTouches[0];
    if (event.type === TouchType.Cancel) { this.endStroke(); return false; }
    if (!input) return false;
    const p: Point = {
      x: Math.max(1, Math.min(this.width - 1, this.pageX(input.x))) / this.scale,
      y: Math.max(1, Math.min(this.paperHeight - 1, this.pageY(Math.min(this.height, Math.max(0, input.y))))) / this.scale,
      force: pressure > 0 ? pressure : (event.type === TouchType.Down ? 0.55 : (this.previous.force ?? 0.55))
    };
    if (event.type === TouchType.Down) {
      this.endStroke();
      this.active = input.id;
      this.fromPen = pen;
      this.origin = p;
      this.previous = p;
      this.shape = shape;
      if (tool === Tool.Shape && shape !== '智能') {
        this.startSnap = snapPoint(p, null, this.items, prefs, this.displayScale, false);
        this.origin = this.startSnap.point;
      }
      if (tool === Tool.Select && this.beginSelection(p, prefs.assist && prefs.anchorLock)) return false;
      if (tool === Tool.Eraser && !loop) return this.erase(p, p, radius, prefs);
      const line = loop || tool === Tool.Select ?
        new InkItem(Tool.Select, (loop ? 1.5 : width) / this.displayScale, accentColor(this.dark)) :
        new InkItem(tool, width / this.scale, color);
      if (tool === Tool.Pen) {
        line.nib = prefs.nib;
        // A soft nib spreads beyond the nominal barrel width under load.
        if (line.nib === 2) line.width *= 1.75;
        if (line.nib === 3) line.width *= 3.6;
      }
      line.opacity = prefs.opacity[tool] ?? 1;
      if (tool === Tool.Laser) line.laserPoint = prefs.laserPoint;
      line.add(this.origin);
      this.drawing = line;
      if (loop || tool === Tool.Select || tool === Tool.Shape || tool === Tool.Laser) {
        this.redraw();
        return false;
      }
      if (pen && prefs.pressureEraser && isBrush(tool)) {
        this.pendingTip = true;
        paint(this.ctx, line, this.dark);
        return false;
      }
      this.record();
      this.insert(line);
      if (this.items[this.items.length - 1] === line && !this.lasers.length) {
        paint(this.ctx, line, this.dark);
      } else {
        this.redraw();
      }
      return true;
    }
    if (this.active !== input.id) return false;
    let changed = false;
    const line = this.drawing;
    if (line && this.pendingTip) {
      if (event.type !== TouchType.Up && distanceSquared(p, this.origin, this.origin) < 16 / (this.displayScale * this.displayScale)) {
        // Keep the initial contact pressure current while waiting for a possible eraser hold.
        if (pressure > 0) this.origin.force = pressure;
        return false;
      }
      this.pendingTip = false;
      this.record();
      this.insert(line);
      changed = true;
      if (p.x === this.previous.x && p.y === this.previous.y) this.redraw();
    }
    if (p.x !== this.previous.x || p.y !== this.previous.y) {
      if (this.moving.length) {
        const jitter = 3 / this.displayScale;
        if (this.recorded || distanceSquared(p, this.origin, this.origin) >= jitter * jitter) {
          changed = this.transformSelection(p);
        }
      } else if (line) {
        if (tool === Tool.Select && prefs.rectangle) {
          const rect = new InkItem(Tool.Select, line.width, line.color);
          for (const corner of rectangle(this.origin, p)) rect.add(corner);
          this.drawing = rect;
        } else if (tool === Tool.Shape) this.extendDiagram(line, p, prefs);
        else if (tool === Tool.Laser && line.laserPoint) line.points[0] = p;
        else line.add(p);
        // Opaque strokes on top can extend in place, even over a large inserted photo.
        if ((tool === Tool.Pen && line.nib < 2 && line.opacity === 1) && this.items[this.items.length - 1] === line &&
          !this.lasers.length) {
          paint(this.ctx, line, this.dark, line.points.length - 2);
        } else {
          this.redraw();
        }
      } else if (tool === Tool.Eraser) {
        changed = this.erase(this.previous, p, radius, prefs);
      }
      this.previous = p;
    }
    if (event.type === TouchType.Up) {
      if (line && tool === Tool.Shape && line.points.length > 1) {
        changed = this.finishDiagram(line, prefs);
      }
      if (!this.recorded && !this.resizing && this.moving.length === 1 && this.moving[0].tool === Tool.Text) {
        this.onTextTap(this.moving[0].text);
      }
      if (this.drawing && tool === Tool.Select) this.finishSelection(this.drawing, prefs);
      if (line && loop && line.points.length >= 3) {
        changed = this.erase(this.origin, p, radius, prefs, line.points);
      }
      this.endStroke();
    }
    return changed;
  }

  // Transient pointers, lasso outlines and selection handles never enter the answer.
  png(density: number, dark: boolean = false): string {
    const pages = this.sheets.filter((page: Sheet) => page.items.length > 0);
    if (!pages.length) return '';
    const boxes = pages.map((page: Sheet) => bounds(page.items));
    let w = 0, h = 0;
    for (const box of boxes) {
      w = Math.max(w, box[2] - box[0] + 32);
      h += box[3] - box[1] + 32;
    }
    const ratio = Math.min(2, 2048 / Math.max(w, h)) / density;
    const width = Math.ceil(w * ratio), height = Math.ceil(h * ratio);
    const canvas = new OffscreenCanvas(width, height);
    const ctx = canvas.getContext('2d', new RenderingContextSettings(true));
    ctx.fillStyle = dark ? '#252B2C' : '#FFFFFF';
    ctx.fillRect(0, 0, width + 1, height + 1);
    ctx.scale(ratio, ratio);
    let top = 16;
    for (let i = 0; i < pages.length; i++) {
      const box = boxes[i];
      ctx.save();
      ctx.translate(16 - box[0], top - box[1]);
      replay(ctx, pages[i].items, dark);
      ctx.restore();
      top += box[3] - box[1] + 32;
    }
    const url = ctx.toDataURL('image/png');
    if (!url.startsWith('data:image/png;base64,iVBOR')) throw new Error('PNG export failed');
    return url;
  }
}
