import { drawShoreWord } from './ShoreWord';

// All paths are drawn in vp. The launch, sheet and registration wipe share the
// same time coordinate, even when frames are dropped or a gesture is reversed.
export function phase(t: number, start: number, end: number): number {
  const u = Math.max(0, Math.min(1, (t - start) / (end - start)));
  return u * u * (3 - 2 * u);
}

function mix(a: number, b: number, t: number): number { return a + (b - a) * t; }

// Integral of a smoothstep velocity ramp. Position, speed and acceleration
// stay continuous at the joins, with a longer coast into the resting pose.
function ramp(u: number): number {
  return u * u * u * (1 - 0.5 * u);
}

export function glide(t: number, start: number, end: number): number {
  if (t <= start) return 0;
  if (t >= end) return 1;
  const u = (t - start) / (end - start);
  const rise = 0.29, fall = 0.55;
  const speed = 1 / (1 - (rise + fall) / 2);
  if (u < rise) return speed * rise * ramp(u / rise);
  if (u > 1 - fall) return 1 - speed * fall * ramp((1 - u) / fall);
  return speed * (u - rise / 2);
}

export function sheetLift(t: number): number { return glide(t, 0.49, 1); }

// Keep the lettering cadence identical for both launch destinations. The
// existing post-logo transitions keep their own independent durations.
export const LOGO_MS: number = 1490;
export const LOGO_END: number = 0.405;

export function launchProgress(t: number, duration: number): number {
  if (t >= 1) return 1;
  const ms = t * duration;
  if (ms <= LOGO_MS) return LOGO_END * ms / LOGO_MS;
  return LOGO_END + (1 - LOGO_END) * (ms - LOGO_MS) / (duration - LOGO_MS);
}

const TIDE: string[] = ['#075565', '#05777D', '#11A69C', '#43D2B5', '#96EBCB', '#FFDCAC'];
const FOAM: string[] = ['#087E80', '#13AA9E', '#5BD8BA', '#A1F0D8', '#FFDEB6'];
// Overlap the form's 32 vp corners, including antialiasing at fractional pixels.
const OVERLAP: number = 36;

export class ShoreArt {
  readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private angle: number = 0;

  private swell(delay: number): number {
    return Math.sin(this.angle + delay) - Math.sin(delay);
  }

  private sea(w: number, h: number, intro: number, turn: number): void {
    const c = this.ctx;
    const opening = glide(intro, 0.388, 0.81);
    const bottom = h + OVERLAP;
    c.fillStyle = '#007B71';
    c.fillRect(0, 0, w, h);
    if (opening === 0) return;
    c.save();
    // The leading edge comes from the lower left. Each trailing crest lags
    // slightly, then settles into the shallow double wave of the app mark.
    c.beginPath();
    c.moveTo(0, bottom);
    c.lineTo(0, h * (1 - 1.88 * opening));
    c.bezierCurveTo(w * 0.31, h * (1.64 - 2.3 * opening), w * 0.74, h * (1.33 - 1.81 * opening),
      w, h * (1.72 - 1.8 * opening));
    c.lineTo(w, bottom);
    c.closePath();
    c.clip();
    const sky = c.createLinearGradient(0, 0, w, h * 0.6);
    sky.addColorStop(0, '#062E40');
    sky.addColorStop(1, '#054B52');
    c.fillStyle = sky;
    c.fillRect(0, 0, w, bottom);
    c.globalAlpha = 1 - phase(turn, 0.15, 0.63);
    for (let i = 0; i < TIDE.length; i++) {
      const t = glide(intro, 0.426 + i * 0.015, 0.9 + i * 0.018);
      const rise = (1 - t) * 1.15;
      const offset = i * 0.069 - turn * 0.42;
      const lag = -0.075 * i;
      c.beginPath();
      c.moveTo(0, h * (0.18 + offset * 0.54 + rise * 0.55 + 0.017 * this.swell(lag + 1.4)));
      c.bezierCurveTo(w * (0.34 + 0.027 * this.swell(lag)), h * (0.57 + offset * 0.64 + rise * 1.25 + 0.041 * this.swell(lag + 0.4)),
        w * (0.65 + 0.025 * this.swell(lag - 0.5)), h * (-0.13 + offset + rise * 1.38 + 0.04 * this.swell(lag - 0.9)),
        w, h * (-0.06 + offset * 1.45 + rise * 1.8 + 0.02 * this.swell(lag - 2)));
      c.lineTo(w, bottom);
      c.lineTo(0, bottom);
      c.closePath();
      c.fillStyle = TIDE[i];
      c.fill();
    }
    // Cut back through the trailing bands to reveal the deep water behind the title.
    c.globalAlpha = 1;
    const settle = glide(intro, 0.55, 0.98);
    c.beginPath();
    c.moveTo(0, h * (1.25 - 0.83 * settle - turn * 0.27 + 0.017 * this.swell(0.95)));
    c.bezierCurveTo(w * (0.34 + 0.027 * this.swell(-0.45)), h * (1.8 - 1.05 * settle - turn * 0.35 + 0.041 * this.swell(-0.05)),
      w * (0.65 + 0.025 * this.swell(-0.95)), h * (2.1 - 1.8 * settle - turn * 0.4 + 0.04 * this.swell(-1.35)),
      w, h * (2.2 - 1.69 * settle - turn * 0.42 + 0.02 * this.swell(-2.45)));
    c.lineTo(w, bottom);
    c.lineTo(0, bottom);
    c.closePath();
    c.fillStyle = sky;
    c.fill();
    c.restore();
  }

  private registerWave(w: number, h: number, progress: number, side: boolean): void {
    if (progress === 0) return;
    const c = this.ctx;
    const green = c.createLinearGradient(0, 0, w * 0.7, h);
    // In split layout the clock and the right-hand icons share one tint.
    if (side) green.addColorStop(0.06, '#062E40');
    green.addColorStop(side ? 0.32 : 0, '#00978A');
    green.addColorStop(1, '#00645F');
    for (let i = 0; i <= FOAM.length; i++) {
      // The animator already eases the switch. Fan out only in mid-flight
      // so every band arrives with the sheet, also when travelling back.
      const u = progress + (2.5 - i) * 0.19 * progress * (1 - progress);
      const d = 0.066 * i;
      const lag = -i * 0.08;
      const x = mix(-0.58, 0.69 - d + 0.018 * this.swell(lag), u);
      c.beginPath();
      c.moveTo(0, 0);
      c.lineTo(w * x, 0);
      c.bezierCurveTo(w * (x + 0.22), h * (0.38 + 0.04 * this.swell(lag - 0.8)),
        w * mix(-0.2, 1.11 - d * 0.6 + 0.035 * this.swell(lag - 1.9), u),
        h * mix(0.5, 0.02 + d + 0.03 * this.swell(lag - 2.5), u), w * mix(-0.03, 1.26 - d * 0.78, u), h);
      c.lineTo(w * mix(-0.03, 1.26 - d * 0.78, u), h + OVERLAP);
      c.lineTo(0, h + OVERLAP);
      c.closePath();
      if (i === FOAM.length) c.fillStyle = green;
      else c.fillStyle = FOAM[i];
      c.fill();
    }
  }

  private mark(w: number, h: number, side: boolean, t: number, turn: number): void {
    const c = this.ctx;
    const sun = glide(t, 0, 0.14);
    const word = glide(t, 0.145, 0.339);
    const dock = glide(t, LOGO_END, 0.925);
    const size = mix(52, side ? 35 : 29, dock);
    const x = mix(w / 2 - 36 * word, (side ? w * 0.059 : 26) + size / 2, dock);
    const y = mix(h / 2, side ? 54 : 38, dock);
    c.save();
    c.translate(x, y);
    c.scale(size / 96, size / 96);
    const opacity = phase(t, 0.008, 0.093) * (1 - phase(turn, 0.04, 0.32));
    c.globalAlpha = opacity;
    c.lineWidth = 9;
    c.lineCap = 'round';
    for (let i = 0; i < 2; i++) {
      const travel = 1 - glide(t, 0.008 + i * 0.018, 0.125 + i * 0.02);
      c.save();
      c.translate(0, i * 19 + travel * 72);
      c.strokeStyle = i === 0 ? '#FFFFFF' : '#A4F5D9';
      c.beginPath();
      c.moveTo(-40, -8);
      c.bezierCurveTo(-10, -8, -7, 27, 38, 4);
      c.stroke();
      c.restore();
    }
    c.fillStyle = '#FFDEAC';
    c.beginPath();
    c.arc(15, -19 - 68 * (1 - sun), 12 * sun, 0, Math.PI * 2);
    c.fill();
    const spread = Math.min(350, Math.min(w, h) * 0.46);
    drawShoreWord(c, (t - 0.038) / 0.326, (w / 2 - x) * 96 / size, spread * 96 / size, opacity);
    c.restore();
  }

  // Clear below the final crest so the mounted home page shows through at
  // full opacity. The same travelling curves cover both the logo and the form.
  reveal(progress: number): void {
    if (progress <= 0) return;
    const c = this.ctx;
    const w = c.width, h = c.height;
    const band = Math.min(32, h * 0.034);
    const amplitude = Math.min(108, h * 0.135);
    const front = mix(h + amplitude + band * TIDE.length, -amplitude, progress);
    for (let i = 0; i <= TIDE.length; i++) {
      const y = front - (TIDE.length - i) * band;
      const a = progress * Math.PI * 2 - i * 0.105;
      c.beginPath();
      c.moveTo(0, y + amplitude * 0.35 * Math.sin(a));
      c.bezierCurveTo(w * 0.32, y - amplitude * (0.78 + 0.2 * Math.sin(a)),
        w * 0.66, y + amplitude * (0.76 + 0.23 * Math.cos(a)), w, y + amplitude * 0.43 * Math.cos(a));
      c.lineTo(w, h);
      c.lineTo(0, h);
      c.closePath();
      if (i < TIDE.length) {
        c.fillStyle = TIDE[i];
        c.fill();
      } else {
        c.save();
        c.clip();
        c.clearRect(0, 0, w, h);
        c.restore();
      }
    }
  }

  draw(side: boolean, edge: number, t: number, r: number, paper: string, home: boolean, top: number, angle: number): void {
    const c = this.ctx;
    const w = c.width, h = c.height;
    if (w <= 0 || h <= 0) return;
    this.angle = angle;
    const lift = sheetLift(t);
    const horizon = side ? h : mix(h, top + edge, lift);
    const span = side ? mix(w, edge * 1.12, lift) : w;
    if (home) {
      c.fillStyle = '#007B71';
      c.fillRect(0, 0, w, h);
    } else {
      this.sea(span, horizon, t, r);
      this.registerWave(span, horizon, r, side);
    }
    c.save();
    c.translate(0, top);
    this.mark(w, h - top, side, home ? Math.min(LOGO_END, t) : t, r);
    c.restore();
    if (home) return;
    const crest = mix(side ? w : h, side ? edge : top + edge, lift);
    c.fillStyle = paper;
    c.beginPath();
    if (side) {
      c.moveTo(crest, 0);
      c.bezierCurveTo(crest + 52 * lift, h * 0.38, crest - 70 * lift, h * 0.64, crest, h);
      c.lineTo(w, h);
      // Fill past the wave layer in one pass. An extra rectangular idle clip
      // leaves a line of partially blended pixels on fractional-density displays.
      c.lineTo(w, 0);
    } else {
      const bend = lift * (1 - phase(r, 0.1, 0.94));
      const round = 32 * phase(r, 0.24, 1);
      c.moveTo(0, crest + round);
      c.quadraticCurveTo(0, crest, round, crest);
      c.bezierCurveTo(w * 0.33, crest, w * 0.7, crest - 37 * bend,
        w - round, crest - 32 * bend);
      c.quadraticCurveTo(w, crest - 32 * bend, w, crest + round - 32 * bend);
      c.lineTo(w, h);
      c.lineTo(0, h);
    }
    c.closePath();
    c.fill();
  }
}
