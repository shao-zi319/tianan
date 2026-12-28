import { InkItem, Point, Tool, SNAP_NAMES } from './InkDrawing';
import { InkPreferences } from './InkPreferences';

function length(a: Point, b: Point): number {
  const dx = b.x - a.x, dy = b.y - a.y;
  return Math.sqrt(dx * dx + dy * dy);
}

function projected(p: Point, a: Point, b: Point): Point {
  const dx = b.x - a.x, dy = b.y - a.y;
  const t = Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / Math.max(0.0001, dx * dx + dy * dy)));
  return {x: a.x + t * dx, y: a.y + t * dy};
}

// Preserve the user's turning points, including folds in a single open stroke.
function simplify(points: Point[], tolerance: number): Point[] {
  const result: Point[] = [points[0]];
  const pending: number[] = [points.length - 1];
  let first = 0;
  while (pending.length > 0) {
    const last = pending[pending.length - 1];
    let greatest = tolerance, at = -1;
    for (let i = first + 1; i < last; i++) {
      const d = length(points[i], projected(points[i], points[first], points[last]));
      if (d > greatest) { greatest = d; at = i; }
    }
    if (at >= 0) pending.push(at);
    else {
      result.push(points[last]);
      first = last;
      pending.pop();
    }
  }
  return result;
}

function arrow(path: InkItem, a: Point, b: Point): void {
  const dx = b.x - a.x, dy = b.y - a.y;
  const k = Math.min(0.33, Math.max(10, path.width * 4) / Math.max(1, length(a, b)));
  path.add(b);
  path.add({x: b.x - k * (dx + dy / 2), y: b.y - k * (dy - dx / 2)});
  path.add(b);
  path.add({x: b.x - k * (dx - dy / 2), y: b.y - k * (dy + dx / 2)});
  path.add(b);
}

function recognize(raw: InkItem): InkItem {
  const pts = raw.points;
  const a = pts[0], b = pts[pts.length - 1], r = raw.width / 2;
  const x = raw.left + r, y = raw.top + r;
  const w = raw.right - x - r, h = raw.bottom - y - r;
  const size = Math.max(w, h);
  if (size < 2 * r) return raw;
  const corners = simplify(pts, Math.max(r, size * 0.055));
  const box = new InkItem(Tool.Shape, raw.width, raw.color);
  box.opacity = raw.opacity;
  box.add({x: x, y: y});
  box.add({x: x + w, y: y + h});
  if (length(a, b) > size * 0.27 || Math.min(w, h) < size * 0.1) {
    let tip = a;
    for (const p of corners) if (length(a, p) > length(a, tip)) tip = p;
    if (length(a, tip) > length(a, b) * 1.09 && corners.length <= 6) {
      const result = new InkItem(Tool.Shape, raw.width, raw.color);
      result.opacity = raw.opacity;
      result.add(a);
      result.add(tip);
      return shapeOf(result, '箭头');
    }
    if (corners.length <= 2) return shapeOf(raw, '直线');
    // A smooth bend turns the same way at every sample, unlike a zigzag.
    if (corners.length >= 4 && corners.length <= 8 && length(a, b) >= size * 0.85) {
      let turn = 0, smooth = true;
      for (let i = 2; i < corners.length; i++) {
        const u = corners[i - 2], v = corners[i - 1], z = corners[i];
        const cross = (v.x - u.x) * (z.y - v.y) - (v.y - u.y) * (z.x - v.x);
        const dot = (v.x - u.x) * (z.x - v.x) + (v.y - u.y) * (z.y - v.y);
        if (cross * turn < 0 || dot < 0.35 * length(u, v) * length(v, z)) smooth = false;
        turn = cross;
      }
      if (smooth) return shapeOf(raw, '弧线');
    }
    return corners.length <= 10 ? shapeOf(raw, '折线') : raw;
  }
  const vertices = corners.slice(0, corners.length - 1);
  if (vertices.length > 3 && length(a, projected(a, vertices[1], vertices[vertices.length - 1])) < size * 0.08) {
    vertices.shift();
  }
  if (vertices.length === 3) {
    const triangle = raw.copyStyle();
    triangle.figure = '三角形';
    for (const v of vertices) triangle.add(v);
    triangle.add(vertices[0]);
    return triangle;
  }
  if (vertices.length === 4) return shapeOf(box, '矩形');
  if (vertices.length === 5) return shapeOf(box, '五边形');
  if (vertices.length === 6) return shapeOf(box, '六边形');
  return shapeOf(box, Math.abs(w - h) < size * 0.12 ? '圆' : '椭圆');
}

// Every diagram is a real path, shared by preview, selection, erasure and export.
export function shapeOf(raw: InkItem, kind: string): InkItem {
  if (raw.points.length < 2) return raw;
  if (kind === '智能') return recognize(raw);
  const path = raw.copyStyle();
  path.figure = kind;
  const a = raw.points[0], b = raw.points[raw.points.length - 1];
  const dx = b.x - a.x, dy = b.y - a.y, span = length(a, b);
  let w = Math.abs(dx), h = Math.abs(dy);
  if (kind === '正方形' || kind === '圆') {
    w = Math.min(w, h);
    h = w;
  }
  const x = dx < 0 ? a.x - w : a.x, y = dy < 0 ? a.y - h : a.y;
  const cx = x + w / 2, cy = y + h / 2;
  if (kind === '直线' || kind === '箭头') {
    path.add(a);
    if (kind === '箭头') arrow(path, a, b);
    else path.add(b);
  } else if (kind === '折线') {
    for (const vertex of simplify(raw.points, Math.max(raw.width, span * 0.035))) path.add(vertex);
  } else if (kind === '弧线') {
    let bend = 0;
    for (const p of raw.points) {
      const d = ((p.y - a.y) * dx - (p.x - a.x) * dy) / Math.max(span, 0.01);
      if (Math.abs(d) > Math.abs(bend)) bend = d;
    }
    if (Math.abs(bend) < span * 0.08) bend = -span * 0.32;
    for (let i = 0; i <= 48; i++) {
      const t = i / 48, k = 4 * t * (1 - t) * bend / Math.max(span, 0.01);
      path.add({x: a.x + t * dx - k * dy, y: a.y + t * dy + k * dx});
    }
  } else if (kind === '坐标轴') {
    const start: Point = {x: x + w * 0.18, y: y + h * 0.82};
    path.add({x: x, y: start.y});
    path.add(start);
    arrow(path, start, {x: x + w, y: start.y});
    path.add(start);
    path.add({x: start.x, y: y + h});
    arrow(path, start, {x: start.x, y: y});
  } else if (kind === '五边形' || kind === '六边形') {
    const sides = kind === '五边形' ? 5 : 6;
    for (let i = 0; i < sides; i++) {
      const angle = 2 * Math.PI * i / sides - (sides === 5 ? Math.PI / 2 : 0);
      path.add({x: cx + w / 2 * Math.cos(angle), y: cy + h / 2 * Math.sin(angle)});
    }
    path.add(path.points[0]);
  } else if (kind === '圆' || kind === '椭圆' || kind === '扇形') {
    const sector = kind === '扇形';
    if (sector) path.add({x: cx, y: cy});
    for (let i = 0; i <= (sector ? 56 : 80); i++) {
      const t = Math.PI * i / 40;
      path.add({x: cx + w * Math.cos(t) / 2, y: cy - h * Math.sin(t) / 2});
    }
    if (sector) path.add({x: cx, y: cy});
  } else {
    if (kind === '三角形') {
      path.add({x: x + 0.35 * w, y: y});
      path.add({x: x + w, y: y + h * 0.68});
    } else {
      path.add({x: kind === '等腰三角形' ? cx : x, y: y});
      if (kind === '矩形' || kind === '正方形') path.add({x: x + w, y: y});
      path.add({x: x + w, y: y + h});
    }
    path.add({x: x, y: y + h});
    path.add(path.points[0]);
  }
  return path;
}

export class Snap {
  point: Point;
  relation: number;
  owner: number;
  edge: Point[];

  constructor(point: Point, relation: number = -1, owner: number = 0, edge: Point[] = []) {
    this.point = point;
    this.relation = relation;
    this.owner = owner;
    this.edge = edge;
  }
}

export function snapPoint(p: Point, start: Point | null, drawings: InkItem[], prefs: InkPreferences,
  scale: number, directional: boolean): Snap {
  let match = new Snap(p);
  if (!prefs.assist) return match;
  const tolerance = 10 / scale;
  const span = start ? length(start, p) : 0;
  let best = tolerance;
  const consider = (point: Point, kind: number, item: InkItem, edge: Point[]): void => {
    const d = length(p, point);
    if (d > tolerance || (start && length(start, point) < tolerance * 0.5)) return;
    const score = d * (kind === 0 ? 0.45 : 1);
    // An edge projected closer than its endpoint must not take that vertex back.
    if (kind === 2 && match.relation === 0) return;
    if (score < best || (kind === 0 && match.relation === 2)) {
      best = score;
      match = new Snap(point, kind, item.figureId, edge);
    }
  };
  for (const item of drawings) {
    if (item.tool !== Tool.Shape) continue;
    const curved = ['圆', '椭圆', '弧线', '扇形'].includes(item.figure);
    for (let j = 0; j < item.points.length; j++) {
      const b = item.points[j];
      if (prefs.snaps[0] && (!curved || j === 0 || j === item.points.length - 1 || j % 20 === 0)) {
        consider(b, 0, item, []);
      }
      if (!j) continue;
      const a = item.points[j - 1], dist = length(a, b);
      if (dist < 0.01) continue;
      if (prefs.snaps[2]) consider(projected(p, a, b), 2, item, [a, b]);
      if (!start || !directional || curved || span < tolerance * 1.5) continue;
      const dx = b.x - a.x, dy = b.y - a.y;
      if (prefs.snaps[1]) {
        const amount = ((p.y - start.y) * dx - (p.x - start.x) * dy) / (dist * dist);
        if (Math.abs(amount) * dist > span * 0.98) {
          consider({x: start.x - dy * amount, y: start.y + dx * amount}, 1, item, [a, b]);
        }
      }
      if (prefs.snaps[3] && Math.abs(span - dist) <= tolerance) {
        consider({x: start.x + dx, y: start.y + dy}, 3, item, [a, b]);
        consider({x: start.x - dx, y: start.y - dy}, 3, item, [a, b]);
      }
    }
  }
  if (start && directional && prefs.snaps[4] && span > tolerance && match.relation < 0) {
    const theta = Math.atan2(p.y - start.y, p.x - start.x);
    const angle = Math.round(theta / (Math.PI / 12)) * Math.PI / 12;
    if (Math.abs(theta - angle) < 0.065) {
      match = new Snap({x: start.x + span * Math.cos(angle), y: start.y + span * Math.sin(angle)}, 4);
    }
  }
  return match;
}

export function paintGuide(ctx: CanvasRenderer, snap: Snap, start: Point, scale: number, tint: string): void {
  if (snap.relation < 0) return;
  const p = snap.point;
  ctx.save();
  ctx.lineWidth = 1.2 / scale;
  ctx.strokeStyle = tint;
  ctx.fillStyle = tint;
  ctx.setLineDash([4 / scale, 3 / scale]);
  ctx.beginPath();
  if (snap.edge.length === 2) {
    ctx.moveTo(snap.edge[0].x, snap.edge[0].y);
    ctx.lineTo(snap.edge[1].x, snap.edge[1].y);
  }
  ctx.moveTo(start.x, start.y);
  ctx.lineTo(p.x, p.y);
  ctx.stroke();
  ctx.setLineDash([]);
  ctx.beginPath();
  ctx.arc(p.x, p.y, 4 / scale, 0, Math.PI * 2);
  ctx.stroke();
  ctx.font = (12 / scale) + 'vp sans-serif';
  ctx.fillText(SNAP_NAMES[snap.relation], p.x + 9 / scale, p.y - 8 / scale);
  ctx.restore();
}
