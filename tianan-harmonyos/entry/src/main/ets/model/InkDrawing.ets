import { image } from '@kit.ImageKit';

// Values match the slots on the wheel, including the two compact shortcuts.
export enum Tool {
  Grip, Undo, Pen, Pencil, Highlight, Eraser, Select, Text, Shape, Photo, Sticker, Laser = 12, Width, Color, Redo
}

export const TOOL_NAMES: string[] = ['展开', '撤销', '圆珠笔', '铅笔', '荧光笔', '橡皮', '套索', '文字',
  '形状', '图片', '贴纸', '', '激光笔', '粗细', '颜色', '重做'];
export const SHAPES: string[] = ['智能', '直线', '折线', '箭头', '弧线', '正方形',
  '矩形', '直角三角形', '等腰三角形', '三角形', '五边形', '六边形', '圆', '椭圆', '扇形', '坐标轴'];
export const SNAP_NAMES: string[] = ['顶点吸附', '垂直吸附', '边界吸附', '平行等长吸附', '特殊角吸附'];

export interface Point { x: number; y: number; force?: number; }

export class InkItem {
  tool: Tool;
  width: number;
  color: string;
  points: Point[] = [];
  left: number = Infinity;
  top: number = Infinity;
  right: number = -Infinity;
  bottom: number = -Infinity;
  text: string = '';
  photo?: image.PixelMap;
  photoWidth: number = 0;
  photoHeight: number = 0;
  rotation: number = 0;
  laserPoint: boolean = false;
  attachment: boolean = false;
  nib: number = 0;
  opacity: number = 1;
  figure: string = '';
  figureId: number = 0;
  linked: number[] = [];

  constructor(tool: Tool, width: number, color: string) {
    this.tool = tool;
    this.width = width;
    this.color = color;
  }

  get boxed(): boolean {
    return this.tool === Tool.Text || this.tool === Tool.Sticker || this.tool === Tool.Photo;
  }

  add(p: Point): void {
    this.points.push(p);
    const r = this.boxed ? 0 : this.width / 2;
    this.left = Math.min(this.left, p.x - r);
    this.top = Math.min(this.top, p.y - r);
    this.right = Math.max(this.right, p.x + r);
    this.bottom = Math.max(this.bottom, p.y + r);
  }

  get category(): number {
    if (this.attachment) return 3;
    if (this.tool === Tool.Photo || this.tool === Tool.Sticker) return 0;
    if (this.tool === Tool.Text) return 1;
    return 2;
  }

  copyStyle(scale: number = 1): InkItem {
    const item = new InkItem(this.tool, this.width * scale, this.color);
    item.text = this.text;
    item.photo = this.photo;
    item.photoWidth = this.photoWidth * scale;
    item.photoHeight = this.photoHeight * scale;
    item.rotation = this.rotation;

    item.attachment = this.attachment;
    item.nib = this.nib;
    item.opacity = this.opacity;
    item.figure = this.figure;
    item.figureId = this.figureId;
    item.linked = this.linked.slice();
    return item;
  }

  transform(dx: number = 0, dy: number = 0, scale: number = 1): InkItem {
    const item = this.copyStyle(scale);
    for (const p of this.points) item.add({x: p.x * scale + dx, y: p.y * scale + dy, force: p.force});
    return item;
  }
}

export function bounds(items: InkItem[]): number[] {
  let x = Infinity, y = Infinity, right = 0, bottom = 0;
  for (const item of items) {
    x = Math.min(x, item.left);
    y = Math.min(y, item.top);
    right = Math.max(right, item.right);
    bottom = Math.max(bottom, item.bottom);
  }
  return [x, y, right, bottom];
}

// Pressure, travel and tapered ends are replayed identically for the canvas and PNG.
function tipRadii(item: InkItem, start: number): number[] {
  const pts = item.points;
  const result: number[] = [];
  const soft = item.nib === 3;
  let distance = 0, previous = pts[start].force ?? 0.5;
  for (let i = start; i < pts.length; i++) {
    const p = pts[i], a = pts[Math.max(start, i - 1)];
    const step = Math.sqrt((p.x - a.x) ** 2 + (p.y - a.y) ** 2);
    distance += step;
    const force = previous * 0.28 + (p.force ?? 0.5) * 0.72;
    previous = force;
    const spread = soft ? 0.045 + 0.455 * Math.pow(force, 0.78) : 0.10 + 0.4 * force;
    const lead = pts.length < 3 ? 1 : Math.min(1, 0.38 + distance / item.width);
    const drag = soft ? 1 - 0.22 * Math.min(1, step / item.width) : 1;
    result.push(item.width * (item.nib === 1 ? 0.17 : spread * lead * drag));
  }
  if (item.nib >= 2 && pts.length > 2) {
    let tail = 0;
    const fade = Math.max(0.01, Math.min(distance * 0.42, item.width * (soft ? 2.1 : 1.35)));
    for (let j = pts.length - 1; j > start && tail < fade; j--) {
      result[j - start] *= Math.max(0.065, Math.pow(tail / fade, 0.78));
      tail += Math.sqrt((pts[j].x - pts[j - 1].x) ** 2 + (pts[j].y - pts[j - 1].y) ** 2);
    }
  }
  return result;
}

// Fill the whole nib footprint in one pass so translucent strokes have no dark seams.
function penPath(ctx: CanvasRenderer, item: InkItem, start: number): void {
  const pts = item.points;
  const radii = tipRadii(item, start);
  ctx.beginPath();
  for (let i = start; i < pts.length; i++) {
    const p = pts[i], prev = pts[Math.max(0, i - 1)];
    const dx = p.x - prev.x, dy = p.y - prev.y;
    const distance = Math.sqrt(dx * dx + dy * dy);
    const force = p.force === undefined ? 0.55 : p.force;
    const width = item.width;
    if (item.nib === 1) {
      // Orient the slanted nib consistently when the stroke reverses direction.
      const rx = width * (0.21 + force * 0.23) * (dy + dx * 0.75 < 0 ? -1 : 1);
      const ry = rx * 0.75;
      ctx.moveTo(prev.x - rx, prev.y + ry);
      ctx.lineTo(prev.x + rx, prev.y - ry);
      ctx.lineTo(p.x + rx, p.y - ry);
      ctx.lineTo(p.x - rx, p.y + ry);
      ctx.closePath();
    }
    const r = radii[i - start];
    if (i > start && distance > 0) {
      const nx = -dy / distance, ny = dx / distance;
      const r0 = radii[i - start - 1];
      ctx.moveTo(prev.x + nx * r0, prev.y + ny * r0);
      ctx.lineTo(prev.x - nx * r0, prev.y - ny * r0);
      ctx.lineTo(p.x - nx * r, p.y - ny * r);
      ctx.lineTo(p.x + nx * r, p.y + ny * r);
      ctx.closePath();
    }
    ctx.moveTo(p.x + r, p.y);
    ctx.arc(p.x, p.y, r, 0, 2 * Math.PI);
  }
  ctx.fill();
  // A small separated tuft trails the outer edge of the soft brush on fast lifts.
  // Follow the local normal rather than jittering the path on each replay.
  if (item.nib === 3 && pts.length > 3 && item.width >= 4) {
    ctx.beginPath();
    ctx.lineWidth = Math.min(0.8, item.width * 0.055);
    ctx.globalAlpha = item.opacity * 0.48;
    let travel = 0;
    for (let j = pts.length - 1; j > start && travel < item.width * 2.4; j--) {
      const a = pts[j - 1], b = pts[j];
      const d = Math.sqrt((a.x - b.x) ** 2 + (a.y - b.y) ** 2);
      if (d === 0) continue;
      const spread = Math.sin(Math.PI * travel / (item.width * 2.4));
      const r = Math.min(item.width * 0.48, radii[j - start] + item.width * 0.12 * spread);
      const x = b.x + (a.y - b.y) * r / d, y = b.y + (b.x - a.x) * r / d;
      if (!travel) ctx.moveTo(x, y);
      else ctx.lineTo(x, y);
      travel += d;
    }
    ctx.stroke();
  }
}

export function paint(ctx: CanvasRenderer, item: InkItem, dark: boolean, start: number = 0): void {
  ctx.save();
  const color = item.color || (dark ? '#F2F6F5' : '#142523');
  ctx.fillStyle = color;
  ctx.strokeStyle = color;
  const w = item.right - item.left, h = item.bottom - item.top;
  if (item.photo) {
    ctx.translate(item.left + w / 2, item.top + h / 2);
    ctx.rotate(item.rotation);
    ctx.drawImage(item.photo, -item.photoWidth / 2, -item.photoHeight / 2, item.photoWidth, item.photoHeight);
  } else if (item.boxed) {
    ctx.font = item.width + 'vp sans-serif';
    ctx.textBaseline = 'middle';
    const rows = item.text.split('\n');
    for (let i = 0; i < rows.length; i++) {
      ctx.fillText(rows[i], item.left, item.top + (i + 0.5) * h / rows.length, w);
    }
  } else {
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.lineWidth = item.width;
    ctx.globalAlpha = item.opacity;
    if (item.tool === Tool.Pen && item.nib !== 0) {
      penPath(ctx, item, start);
      ctx.restore();
      return;
    }
    if (item.tool === Tool.Laser) {
      ctx.shadowBlur = 9;
      ctx.shadowColor = color;
      if (item.laserPoint) {
        const tip = item.points[item.points.length - 1];
        ctx.beginPath();
        ctx.arc(tip.x, tip.y, Math.max(4, item.width * 1.5), 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
        return;
      }
    }
    if (item.tool === Tool.Select) ctx.setLineDash([5, 4]);
    const line = item.points;
    ctx.beginPath();
    if (line.length === 1) {
      ctx.arc(line[0].x, line[0].y, item.width / 2, 0, 2 * Math.PI);
      ctx.fill();
    } else {
      ctx.moveTo(line[start].x, line[start].y);
      for (let i = start + 1; i < line.length; i++) ctx.lineTo(line[i].x, line[i].y);
      ctx.stroke();
    }
  }
  ctx.restore();
}

export function layer(item: InkItem): number {
  if (item.tool === Tool.Photo) return 0;
  if (item.tool === Tool.Highlight) return 1;
  return 2;
}

export function replay(ctx: CanvasRenderer, items: InkItem[], dark: boolean): void {
  for (const item of items) paint(ctx, item, dark);
}
