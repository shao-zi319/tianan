// The launch particles and the settled wordmark share these same centre lines.
class WordStroke {
  weight: number;
  points: number[];

  constructor(weight: number, points: number[]) {
    this.weight = weight;
    this.points = points;
  }

  draw(c: CanvasRenderingContext2D): void {
    c.lineWidth = this.weight;
    c.beginPath();
    c.moveTo(this.points[0], this.points[1]);
    for (let i = 2; i < this.points.length; i += 2) c.lineTo(this.points[i], this.points[i + 1]);
    c.stroke();
  }
}

const STROKES: WordStroke[] = [
  // 题 · 是
  new WordStroke(22, [27, 8, 27, 87]),
  new WordStroke(21, [27, 18, 85, 18, 85, 87]),
  new WordStroke(17, [36, 47, 76, 47]),
  new WordStroke(19, [27, 78, 85, 78]),
  new WordStroke(21, [7, 108, 103, 108]),
  new WordStroke(22, [64, 107, 64, 181]),
  new WordStroke(20, [64, 144, 100, 144]),
  new WordStroke(21, [29, 126, 26, 147, 22, 165, 17, 180, 10, 197]),
  new WordStroke(22, [26, 143, 38, 158, 51, 171, 67, 181, 87, 186, 120, 188, 162, 189, 206, 187]),
  // 题 · 页
  new WordStroke(21, [106, 20, 204, 20]),
  new WordStroke(22, [156, 24, 150, 51]),
  new WordStroke(21, [121, 44, 121, 128]),
  new WordStroke(21, [121, 55, 189, 55, 189, 128]),
  new WordStroke(21, [154, 67, 154, 102, 152, 119, 147, 131, 136, 143, 123, 154, 107, 165]),
  new WordStroke(21, [153, 130, 173, 144, 198, 167]),
  // 岸 · 山
  new WordStroke(26, [330, 0, 330, 41]),
  new WordStroke(24, [260, 9, 260, 41, 400, 41]),
  new WordStroke(26, [400, 9, 400, 53]),
  // 岸 · 厂、干
  new WordStroke(24, [246, 76, 420, 76]),
  new WordStroke(26, [258, 76, 257, 116, 255, 140, 251, 160, 244, 179, 233, 197]),
  new WordStroke(23, [282, 112, 410, 112]),
  new WordStroke(22, [273, 154, 421, 154]),
  new WordStroke(26, [345, 113, 345, 203])
];

const SCALE: number = 0.273;
const COLORS: string[] = ['#E5FFF8', '#A4F5D9', '#FFDEAC', '#FFFFFF'];
const CLOUD: WordParticle[][] = [[], [], [], []];

function ease(u: number): number {
  const t = Math.min(1, Math.max(0, u));
  return t * t * (3 - 2 * t);
}

// Stable samples prevent flicker when the canvas is resized or frames are skipped.
function sample(seed: number): number {
  const n = Math.sin(seed * 12.9898 + 78.233) * 43758.5453;
  return n - Math.floor(n);
}

class WordParticle {
  x: number;
  y: number;
  dx: number;
  dy: number;
  bend: number;
  start: number;
  duration: number;
  size: number;

  constructor(x: number, y: number, seed: number) {
    this.x = x;
    this.y = y;
    const angle = seed * 2.39996323;
    const distance = 0.14 + 0.86 * Math.sqrt(sample(seed + 1));
    this.dx = Math.cos(angle) * distance;
    this.dy = Math.sin(angle) * distance;
    this.bend = 0.23 + 0.42 * sample(seed + 2);
    this.start = 0.15 * sample(seed + 3);
    this.duration = 0.66 + 0.22 * sample(seed + 4) - this.start * 0.6;
    this.size = 3.5 + 6 * sample(seed + 5);
  }

  append(c: CanvasRenderingContext2D, progress: number, centre: number, spread: number): void {
    const u = ease((progress - this.start) / this.duration);
    const travel = (1 - u) * spread;
    const arc = u * this.bend;
    const x = centre + (this.x - centre) * u + travel * (this.dx - this.dy * arc);
    const y = 102 + (this.y - 102) * u + travel * (this.dy + this.dx * arc);
    const radius = this.size + (5.7 - this.size) * u;
    c.moveTo(x + radius, y);
    c.arc(x, y, radius, 0, Math.PI * 2);
  }
}

// Place particles in parallel rows across each stroke, including the short
// segments at bends. Their destination stays within the actual glyph.
function seedCloud(): void {
  let seed = 0;
  for (let i = 0; i < STROKES.length; i++) {
    const stroke = STROKES[i];
    const p = stroke.points;
    const rows = Math.round(stroke.weight / 10);
    for (let j = 2; j < p.length; j += 2) {
      const dx = p[j] - p[j - 2], dy = p[j + 1] - p[j - 1];
      const length = Math.sqrt(dx * dx + dy * dy);
      if (length === 0) continue;
      const steps = Math.ceil(length / 10);
      for (let k = 0; k < steps; k++) {
        const along = (k + 0.5) / steps;
        for (let row = 0; row < rows; row++) {
          const across = ((row + 0.5) / rows - 0.5) * stroke.weight / length;
          const x = p[j - 2] + along * dx - across * dy;
          const y = p[j - 1] + along * dy + across * dx;
          const tint = sample(seed + 6);
          const group = tint < 0.22 ? 0 : tint < 0.47 ? 1 : tint < 0.55 ? 2 : 3;
          CLOUD[group].push(new WordParticle(x, y, seed));
          seed++;
        }
      }
    }
  }
}

export function drawShoreWord(c: CanvasRenderingContext2D, progress: number, centreX: number,
  spread: number, opacity: number): void {
  if (progress <= 0) return;
  c.save();
  c.translate(60, -30);
  c.scale(SCALE, SCALE);
  const solid = ease((progress - 0.76) / 0.24);
  if (progress < 1) {
    if (CLOUD[0].length === 0) seedCloud();
    const centre = (centreX - 60) / SCALE;
    for (let i = 0; i < CLOUD.length; i++) {
      const group = CLOUD[i];
      c.globalAlpha = opacity * ease((progress - i * 0.018) / 0.16) * (1 - solid);
      c.fillStyle = COLORS[i];
      c.beginPath();
      for (let j = 0; j < group.length; j++) group[j].append(c, progress, centre, spread / SCALE);
      c.fill();
    }
  }
  if (solid > 0) {
    c.globalAlpha = opacity * solid;
    c.strokeStyle = '#FFFFFF';
    c.lineCap = 'butt';
    c.lineJoin = 'miter';
    for (let i = 0; i < STROKES.length; i++) STROKES[i].draw(c);
  }
  c.restore();
}
