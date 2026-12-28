import { Tool } from '../model/InkDrawing';

const RAINBOW: string[] = [
  '#F5CE06', '#FF9400', '#F45112', '#FF164D', '#D80F87', '#A425D5', '#5836E4', '#0059EF',
  '#007CFF', '#009CED', '#00BFD2', '#08B79C', '#03B86C', '#3BB743', '#8FC228', '#C7CF08'
];

export function disc(ctx: CanvasRenderer, x: number, y: number, radius: number, fill: string): void {
  ctx.beginPath();
  ctx.arc(x, y, radius, 0, Math.PI * 2);
  ctx.fillStyle = fill;
  ctx.fill();
}

function ring(ctx: CanvasRenderer, x: number, y: number, radius: number): void {
  ctx.beginPath();
  ctx.arc(x, y, radius, 0, 2 * Math.PI);
  ctx.stroke();
}

function colorPicker(ctx: CanvasRenderer, color: string): void {
  ctx.lineWidth = 7;
  ctx.lineCap = 'butt';
  for (let i = 0; i < RAINBOW.length; i++) {
    const a = i * Math.PI / 8 - Math.PI / 2;
    const b = a + Math.PI / 8;
    const gradient = ctx.createLinearGradient(12 * Math.cos(a), 12 * Math.sin(a), 12 * Math.cos(b), 12 * Math.sin(b));
    gradient.addColorStop(0, RAINBOW[i]);
    gradient.addColorStop(1, RAINBOW[(i + 1) % RAINBOW.length]);
    ctx.beginPath();
    ctx.arc(0, 0, 12, a - 0.012, b + 0.012);
    ctx.strokeStyle = gradient;
    ctx.stroke();
  }
  disc(ctx, 0, 0, 7.5, color);
}

function roundedSquare(ctx: CanvasRenderer, inset: number): void {
  const end = 24 - inset;
  ctx.moveTo(inset + 2, inset);
  ctx.lineTo(end - 2, inset);
  ctx.quadraticCurveTo(end, inset, end, inset + 2);
  ctx.lineTo(end, end - 2);
  ctx.quadraticCurveTo(end, end, end - 2, end);
  ctx.lineTo(inset + 2, end);
  ctx.quadraticCurveTo(inset, end, inset, end - 2);
  ctx.lineTo(inset, inset + 2);
  ctx.quadraticCurveTo(inset, inset, inset + 2, inset);
  ctx.closePath();
}

// The main pen and the four tips on its outer arc share the same 24 vp grid.
export function drawNib(ctx: CanvasRenderer, nib: number, ink: string): void {
  ctx.strokeStyle = ink;
  ctx.fillStyle = ink;
  ctx.lineWidth = 1.45;
  ctx.lineJoin = 'round';
  ctx.lineCap = 'round';
  ctx.beginPath();
  if (nib === 1) {
    ctx.moveTo(0, -10);
    ctx.lineTo(-5, 0);
    ctx.lineTo(-4, 5);
    ctx.lineTo(4, 5);
    ctx.lineTo(5, 0);
    ctx.closePath();
    ctx.moveTo(0, -9);
    ctx.lineTo(0, -2);
    ctx.stroke();
    disc(ctx, 0, -1, 1.1, ink);
    ctx.strokeRect(-5, 6, 10, 4);
  } else if (nib === 3) {
    ctx.moveTo(-5.5, 4);
    ctx.bezierCurveTo(-7, -3, -3, -6, 0, -10);
    ctx.bezierCurveTo(0, -5, 9, -5, 5.5, 4);
    ctx.closePath();
    ctx.fill();
    ctx.strokeRect(-5.5, 4, 11, 5);
  } else {
    ctx.moveTo(-5.5, 10);
    ctx.lineTo(-4, 0);
    ctx.lineTo(0, -10);
    ctx.lineTo(4, 0);
    ctx.lineTo(5.5, 10);
    ctx.closePath();
    ctx.moveTo(-4, 0);
    ctx.lineTo(4, 0);
    ctx.moveTo(-4.5, nib === 2 ? 5 : 2);
    ctx.lineTo(4.5, nib === 2 ? 5 : 2);
    ctx.stroke();
    if (nib === 2) {
      ctx.beginPath();
      ctx.moveTo(-4, 0);
      ctx.lineTo(0, -10);
      ctx.lineTo(4, 0);
      ctx.fill();
    } else disc(ctx, 0, -8.5, 1.35, ink);
  }
}

// Use the same 24 x 24 vp grid for outlines and accents. SVG path strings use
// physical pixels, which displaced outlines from their Canvas anchors on tablets.
export function drawIcon(ctx: CanvasRenderer, index: number, color: string, ink: string, weight: number, nib: number = 0): void {
  if (index === Tool.Pen) { drawNib(ctx, nib, ink); return; }
  if (index === Tool.Color) {
    colorPicker(ctx, color);
    return;
  }
  ctx.translate(-12, -12);
  ctx.strokeStyle = ink;
  ctx.lineWidth = 1.35;
  ctx.lineJoin = 'round';
  ctx.lineCap = 'round';
  ctx.beginPath();
  switch (index) {
    case Tool.Grip:
      for (let i = 0; i < 4; i++) disc(ctx, 6.5 + (i % 2) * 11, i < 2 ? 6.5 : 17.5, 1.8, ink);
      return;
    case Tool.Undo:
      ctx.moveTo(6, 6);
      ctx.lineTo(3, 9);
      ctx.lineTo(16, 9);
      ctx.bezierCurveTo(22, 9, 23, 19, 16, 19);
      ctx.lineTo(3, 19);
      ctx.moveTo(3, 9);
      ctx.lineTo(6, 12);
      break;
    case Tool.Pencil:
      ctx.fillStyle = ink;
      ctx.moveTo(8, 10);
      ctx.lineTo(12, 1);
      ctx.lineTo(16, 10);
      ctx.fill();
      ctx.beginPath();
      ctx.moveTo(7, 20);
      ctx.lineTo(7, 10);
      ctx.lineTo(12, 1);
      ctx.lineTo(17, 10);
      ctx.lineTo(17, 20);
      ctx.quadraticCurveTo(17, 22, 15, 22);
      ctx.lineTo(9, 22);
      ctx.quadraticCurveTo(7, 22, 7, 20);
      ctx.closePath();
      ctx.moveTo(7, 10);
      ctx.lineTo(17, 10);
      ctx.moveTo(9, 7);
      ctx.lineTo(15, 7);
      ctx.moveTo(10, 12);
      ctx.lineTo(10, 20);
      ctx.moveTo(14, 12);
      ctx.lineTo(14, 20);
      break;
    case Tool.Highlight:
      disc(ctx, 12, 5, 2.5, '#F7D566');
      ctx.beginPath();
      ctx.moveTo(5, 22);
      ctx.lineTo(5, 18);
      ctx.lineTo(9.5, 7);
      ctx.lineTo(9.5, 4);
      ctx.quadraticCurveTo(12, 0, 14.5, 4);
      ctx.lineTo(14.5, 7);
      ctx.lineTo(19, 18);
      ctx.lineTo(19, 22);
      ctx.closePath();
      ctx.moveTo(5, 18);
      ctx.lineTo(19, 18);
      ctx.moveTo(9.5, 7);
      ctx.lineTo(14.5, 7);
      break;
    case Tool.Eraser:
      ctx.save();
      ctx.setLineDash([1.4, 2.2]);
      ctx.moveTo(2, 16);
      ctx.bezierCurveTo(-1, 26, 27, 25, 21, 15);
      ctx.stroke();
      ctx.restore();
      ctx.beginPath();
      ctx.moveTo(3, 12);
      ctx.lineTo(13, 2);
      ctx.quadraticCurveTo(14, 1, 15, 2);
      ctx.lineTo(21, 8);
      ctx.quadraticCurveTo(22, 9, 21, 10);
      ctx.lineTo(11, 20);
      ctx.quadraticCurveTo(10, 21, 9, 20);
      ctx.lineTo(3, 14);
      ctx.quadraticCurveTo(2, 13, 3, 12);
      ctx.closePath();
      ctx.moveTo(6, 9);
      ctx.lineTo(14, 17);
      break;
    case Tool.Select:
      ctx.setLineDash([3, 4]);
      roundedSquare(ctx, 3);
      break;
    case Tool.Text:
      ring(ctx, 3, 12, 2);
      ring(ctx, 21, 12, 2);
      ctx.beginPath();
      ctx.moveTo(3, 10);
      ctx.lineTo(3, 5);
      ctx.quadraticCurveTo(3, 3, 5, 3);
      ctx.lineTo(19, 3);
      ctx.quadraticCurveTo(21, 3, 21, 5);
      ctx.lineTo(21, 10);
      ctx.moveTo(21, 14);
      ctx.lineTo(21, 19);
      ctx.quadraticCurveTo(21, 21, 19, 21);
      ctx.lineTo(5, 21);
      ctx.quadraticCurveTo(3, 21, 3, 19);
      ctx.lineTo(3, 14);
      ctx.moveTo(8, 10);
      ctx.lineTo(8, 8);
      ctx.lineTo(16, 8);
      ctx.lineTo(16, 10);
      ctx.moveTo(12, 8);
      ctx.lineTo(12, 17);
      ctx.moveTo(10, 17);
      ctx.lineTo(14, 17);
      break;
    case Tool.Shape:
      disc(ctx, 8, 16, 6, '#000000');
      ring(ctx, 8, 16, 6);
      ctx.beginPath();
      ctx.moveTo(8, 7);
      ctx.lineTo(8, 5);
      ctx.quadraticCurveTo(8, 3, 10, 3);
      ctx.lineTo(21, 3);
      ctx.quadraticCurveTo(23, 3, 23, 5);
      ctx.lineTo(23, 16);
      ctx.quadraticCurveTo(23, 18, 21, 18);
      ctx.lineTo(17, 18);
      break;
    case Tool.Photo:
      disc(ctx, 8, 9, 1.6, ink);
      ctx.beginPath();
      roundedSquare(ctx, 3);
      ctx.moveTo(3, 17);
      ctx.lineTo(11, 11);
      ctx.quadraticCurveTo(13, 10, 15, 11);
      ctx.lineTo(21, 16);
      break;
    case Tool.Sticker:
      ctx.arc(12, 12, 10, Math.PI / 2, 2 * Math.PI);
      ctx.closePath();
      ctx.moveTo(12, 22);
      ctx.quadraticCurveTo(10, 10, 22, 12);
      break;
    case Tool.Laser:
      ctx.fillStyle = '#FF334E';
      ctx.moveTo(2, 17);
      ctx.lineTo(6, 13);
      ctx.lineTo(12, 18);
      ctx.lineTo(7, 23);
      ctx.closePath();
      ctx.fill();
      ctx.beginPath();
      ctx.moveTo(2, 17);
      ctx.lineTo(11, 8);
      ctx.quadraticCurveTo(13, 6, 16, 9);
      ctx.quadraticCurveTo(18, 11, 16, 14);
      ctx.lineTo(8, 22);
      ctx.quadraticCurveTo(7, 23, 6, 22);
      ctx.lineTo(2, 18);
      ctx.closePath();
      ctx.moveTo(6, 13);
      ctx.lineTo(12, 18);
      ctx.moveTo(16, 4);
      ctx.lineTo(16, 2);
      ctx.moveTo(20, 5);
      ctx.lineTo(22, 3);
      ctx.moveTo(21, 9);
      ctx.lineTo(23, 9);
      break;
    case Tool.Width:
      ctx.strokeStyle = color;
      ctx.lineWidth = Math.max(1, Math.min(5, weight * 0.65));
      ctx.moveTo(4, 13);
      ctx.bezierCurveTo(9, 10, 17, 4, 12, 12);
      ctx.bezierCurveTo(7, 20, 13, 19, 20, 11);
      break;
    default:
      return;
  }
  ctx.stroke();
}

// Secondary arc uses the same nib silhouettes as the main arc.
export function drawOption(ctx: CanvasRenderer, tool: Tool, index: number, ink: string, weight: number): void {
  ctx.lineWidth = 1.45;
  ctx.strokeStyle = ink;
  ctx.fillStyle = ink;
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  ctx.beginPath();
  if (tool === Tool.Pen) { drawNib(ctx, index, ink); return; }
  if (tool === Tool.Grip) {
    if (index === 0) {
      for (let y = -8; y <= 8; y += 8) {
        ctx.moveTo(-9, y);
        ctx.lineTo(-8, y);
        ctx.moveTo(-4, y);
        ctx.lineTo(9, y);
      }
    } else {
      ctx.translate(-12, -12);
      roundedSquare(ctx, 3);
      for (let x = 3; x <= 15; x += 6) {
        ctx.moveTo(x, 21);
        ctx.lineTo(21, x);
        if (x > 3) {
          ctx.moveTo(3, x);
          ctx.lineTo(x, 3);
        }
      }
    }
  } else if (tool === Tool.Eraser && index === 3) {
    ctx.moveTo(-8, 10);
    ctx.lineTo(-7, -3);
    ctx.lineTo(-2, -3);
    ctx.lineTo(-2, -9);
    ctx.quadraticCurveTo(0, -13, 2, -9);
    ctx.lineTo(2, -3);
    ctx.lineTo(7, -3);
    ctx.lineTo(8, 10);
    ctx.closePath();
    ctx.moveTo(-7, 1);
    ctx.lineTo(7, 1);
    ctx.moveTo(-3, 10);
    ctx.lineTo(-3, 5);
    ctx.moveTo(3, 10);
    ctx.lineTo(3, 5);
  } else if (tool === Tool.Eraser) {
    ctx.scale(0.72 + index * 0.14, 0.72 + index * 0.14);
    drawIcon(ctx, tool, ink, ink, weight);
    return;
  } else {
    const half = Math.min(7, 3 + weight * (tool === Tool.Highlight ? 0.14 : 0.65));
    ctx.moveTo(-half, 10);
    ctx.lineTo(-half, -2);
    ctx.lineTo(0, -10);
    ctx.lineTo(half, -2);
    ctx.lineTo(half, 10);
    ctx.closePath();
    ctx.moveTo(-half, -2);
    ctx.lineTo(half, -2);
    ctx.moveTo(-half, 6);
    ctx.lineTo(half, 6);
    if (tool === Tool.Pencil || tool === Tool.Highlight || weight > 3) {
      ctx.fillStyle = tool === Tool.Highlight ? '#E9BC36' : ink;
      ctx.fillRect(-half + 1, -2, half * 2 - 2, 7);
    }
  }
  ctx.stroke();
}
