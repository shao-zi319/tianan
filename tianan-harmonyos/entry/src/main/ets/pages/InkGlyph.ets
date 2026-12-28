import { InkItem, Tool, paint } from '../model/InkDrawing';
import { shapeOf } from '../model/InkGeometry';
import { drawIcon, disc } from './InkWheelIcons';

export enum Action {
  Finger = 20, Wheel, Dropper, Free, Point, Stroke, Star, Trail
}

function line(ctx: CanvasRenderer, pts: number[]): void {
  ctx.moveTo(pts[0], pts[1]);
  for (let i = 2; i < pts.length; i += 2) ctx.lineTo(pts[i], pts[i + 1]);
}

function drawDiagram(ctx: CanvasRenderer, kind: string, ink: string): void {
  ctx.strokeStyle = ink;
  ctx.fillStyle = ink;
  ctx.lineWidth = 1.5;
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  ctx.beginPath();
  if (kind === '折线') line(ctx, [-9, 5, -3, -5, 3, 5, 9, -5]);
  else if (kind === '弧线') {
    ctx.moveTo(-10, 5);
    ctx.quadraticCurveTo(0, -16, 10, 5);
  } else if (kind === '箭头') {
    line(ctx, [-10, 0, 5, 0]);
    ctx.stroke();
    ctx.beginPath();
    line(ctx, [4, -4, 11, 0, 4, 4]);
    ctx.fill();
    return;
  } else if (kind === '直线') line(ctx, [-10, 0, 10, 0]);
  else {
    const raw = new InkItem(Tool.Shape, 1.45, ink);
    const halfHeight: number = kind === '椭圆' || kind === '矩形' ? 6 : 9;
    raw.add({x: -9, y: 0 - halfHeight});
    raw.add({x: 9, y: halfHeight});
    paint(ctx, shapeOf(raw, kind), false);
    return;
  }
  ctx.stroke();
}

function extra(ctx: CanvasRenderer, id: number, ink: string): void {
  ctx.translate(-12, -12);
  ctx.strokeStyle = ink;
  ctx.lineWidth = 1.55;
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  ctx.beginPath();
  switch (id) {
    case Action.Trail: {
      const fade = ctx.createLinearGradient(2, 0, 22, 0);
      fade.addColorStop(0, ink);
      fade.addColorStop(1, '#308B9299');
      ctx.strokeStyle = fade;
      ctx.lineWidth = 5;
      ctx.moveTo(3, 14);
      ctx.bezierCurveTo(20, 1, 4, 25, 21, 11);
      break;
    }
    case Action.Finger:
      line(ctx, [10, 12, 10, 4]);
      ctx.bezierCurveTo(10, 1, 14, 1, 14, 4);
      line(ctx, [14, 4, 14, 10, 19, 11, 20, 14, 18, 21, 10, 21, 4, 15]);
      ctx.quadraticCurveTo(2, 11, 6, 12);
      ctx.lineTo(10, 14);
      break;
    case Action.Dropper:
      line(ctx, [3, 21, 4, 17, 14, 7, 17, 10, 7, 20, 3, 21]);
      line(ctx, [12, 5, 19, 12]);
      ctx.stroke();
      ctx.beginPath();
      ctx.lineWidth = 5;
      line(ctx, [16, 8, 20, 4]);
      break;
    case Action.Free:
      ctx.setLineDash([2.5, 3]);
      ctx.arc(12, 12, 9.5, 0, Math.PI * 2);
      break;
    case Action.Stroke:
    case Action.Point:
      line(ctx, [3, 13, 14, 2, 22, 10, 12, 20, 9, 20, 3, 14, 3, 13]);
      line(ctx, [7, 9, 15, 17]);
      if (id === Action.Point) line(ctx, [12, 23, 18, 23]);
      break;
    case Action.Star:
      for (let i = 0; i < 10; i++) {
        const a = (i * 36 - 90) * Math.PI / 180;
        const r = i % 2 === 0 ? 11 : 5.7;
        if (!i) ctx.moveTo(12, 1);
        else ctx.lineTo(12 + r * Math.cos(a), 12 + r * Math.sin(a));
      }
      ctx.closePath();
      break;
    default:
      ctx.arc(12, 16, 9, Math.PI, Math.PI * 2);
      ctx.stroke();
      for (let i = 0; i < 3; i++) disc(ctx, 6 + i * 6, i === 1 ? 10 : 13, 1.4, ink);
      return;
  }
  ctx.stroke();
}

@Component
export struct InkGlyph {
  @Prop @Watch('redraw') code: number = 0;
  @Prop @Watch('redraw') dark: boolean = false;
  @Prop @Watch('redraw') tint: string = '';
  @Prop @Watch('redraw') weight: number = 2;
  @Prop @Watch('redraw') nib: number = 0;
  @Prop @Watch('redraw') diagram: string = '直线';
  @Prop @Watch('redraw') marked: boolean = false;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private redraw(): void {
    const ctx = this.ctx;
    const ink = this.tint || (this.dark ? '#F2F4F6' : '#111319');
    ctx.clearRect(0, 0, 24, 24);
    ctx.save();
    ctx.translate(12, 12);
    if (this.code === Tool.Redo) ctx.scale(-1, 1);
    if (this.code === Tool.Color) ctx.scale(0.73, 0.73);
    if (this.code === Tool.Shape && this.diagram !== '智能') drawDiagram(ctx, this.diagram, ink);
    else if (this.code >= Action.Finger) extra(ctx, this.code, ink);
    else drawIcon(ctx, this.code === Tool.Redo ? Tool.Undo : this.code, ink, ink, this.weight, this.nib);
    ctx.restore();
    if (this.marked) {
      ctx.beginPath();
      if (this.code === Action.Star) {
        ctx.save();
        ctx.translate(12, 12);
        extra(ctx, this.code, '#EEAC24');
        ctx.fillStyle = '#EEAC24';
        ctx.fill();
        ctx.restore();
      } else {
        ctx.strokeStyle = ink;
        ctx.lineWidth = 1.7;
        line(ctx, [2, 2, 22, 22]);
        ctx.stroke();
      }
    }
  }

  build() {
    Canvas(this.ctx).width(24).height(24).onReady(() => { this.redraw(); }).hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct PenTip {
  kind: number = 0;
  @Prop @Watch('redraw') chosen: boolean = false;
  @Prop @Watch('redraw') tint: string = '';
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private redraw(): void {
    const ctx = this.ctx;
    ctx.clearRect(0, 0, 52, 99);
    ctx.save();
    ctx.translate(26, this.chosen ? 16 : 35);
    const metal = ctx.createLinearGradient(-12, 0, 12, 0);
    metal.addColorStop(0, '#A7ACB0');
    metal.addColorStop(0.26, '#FAFBFD');
    metal.addColorStop(0.63, '#E9ECEF');
    metal.addColorStop(1, '#B3B8BC');
    ctx.fillStyle = metal;
    ctx.beginPath();
    if (this.kind === 1) {
      line(ctx, [0, 0, 10, 24, 7, 45, -7, 45, -10, 24, 0, 0]);
      ctx.fill();
      ctx.strokeStyle = '#909599';
      ctx.beginPath();
      line(ctx, [0, 0, 0, 27]);
      ctx.stroke();
      disc(ctx, 0, 27, 1.6, '#30343B');
      ctx.fillStyle = metal;
      ctx.fillRect(-10, 45, 20, 60);
    } else if (this.kind === 3) {
      const brush = ctx.createLinearGradient(-10, 0, 10, 20);
      brush.addColorStop(0, '#050505');
      brush.addColorStop(1, '#86878A');
      ctx.fillStyle = brush;
      ctx.moveTo(0, 0);
      ctx.quadraticCurveTo(-14, 28, -9, 43);
      ctx.lineTo(9, 43);
      ctx.quadraticCurveTo(15, 26, 0, 0);
      ctx.fill();
      ctx.fillStyle = metal;
      ctx.fillRect(-11, 43, 22, 60);
    } else {
      line(ctx, [0, 0, 5, 18, 11, 42, 11, 99, -11, 99, -11, 42, -5, 18, 0, 0]);
      ctx.fill();
      ctx.fillStyle = this.tint;
      if (this.kind === 0) disc(ctx, 0, 2, 1.6, this.tint);
      else {
        ctx.beginPath();
        line(ctx, [-3, 9, 0, 0, 3, 9]);
        ctx.fill();
      }
      ctx.fillStyle = '#9CA2A9';
      ctx.fillRect(-5, 15, 10, 1.5);
    }
    if (this.chosen) {
      ctx.strokeStyle = this.tint;
      ctx.lineWidth = 1.6;
      ctx.beginPath();
      ctx.moveTo(2, -4);
      ctx.bezierCurveTo(20, -18, 1, 2, 17, -9);
      ctx.stroke();
    }
    ctx.restore();
  }

  build() {
    Canvas(this.ctx).width(52).height(99).onReady(() => { this.redraw(); }).hitTestBehavior(HitTestMode.None)
  }
}
