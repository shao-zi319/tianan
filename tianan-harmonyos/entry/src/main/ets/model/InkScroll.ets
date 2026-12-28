// Coordinates are canvas vp, times are milliseconds. TouchEvent.timestamp is in ns.
const DECAY_MS: number = 225;
const RETURN_MS: number = 380;
const EDGE_LIMIT: number = 44;

// Limit overdrag without accumulating an invisible distance at the boundary.
export function resistEdge(current: number, proposed: number, minimum: number): number {
  if (minimum >= 0) return 0;
  const edge = Math.max(minimum, Math.min(0, proposed));
  if (edge === proposed) return proposed;
  const side = proposed > 0 ? 1 : -1;
  const past = Math.max(0, (current - edge) * side);
  const delta = Math.abs(proposed - edge) - past;
  if (delta <= 0) return proposed;
  const remaining = Math.max(0, EDGE_LIMIT - past);
  return edge + side * (past + remaining * (1 - Math.exp(-0.38 * delta / EDGE_LIMIT)));
}

export class PanVelocity {
  private lastTime: number = 0;
  private x: number = 0;
  private y: number = 0;

  reset(time: number): void {
    this.lastTime = time;
    this.x = 0;
    this.y = 0;
  }

  track(dx: number, dy: number, time: number): void {
    const dt = time - this.lastTime;
    if (dt <= 0) return;
    if (dt > 100) {
      this.reset(time);
      return;
    }
    const weight = 1 - Math.exp(-dt / 32);
    this.x += (dx / dt - this.x) * weight;
    this.y += (dy / dt - this.y) * weight;
    this.lastTime = time;
  }

  release(horizontal: boolean, time: number): number {
    // A brief pause before lifting is a deliberate stop.
    const age = Math.max(0, time - this.lastTime);
    const speed = (horizontal ? this.x : this.y) * Math.max(0, Math.min(1, (95 - age) / 65));
    return Math.abs(speed) < 0.07 ? 0 : Math.max(-3.8, Math.min(3.8, speed));
  }
}

// Each axis coasts independently. Solve the impact time so that a dropped frame
// cannot skip the edge or change the distance travelled.
export class ScrollAxis {
  duration: number = 0;
  private start: number;
  private travel: number;
  private impact: number = Infinity;
  private edge: number = 0;
  private stretch: number = 0;
  private springSpeed: number = 0;

  constructor(start: number, speed: number, minimum: number) {
    this.start = start;
    this.travel = speed * DECAY_MS;
    if (minimum >= 0) {
      this.start = 0;
      this.travel = 0;
      return;
    }
    if (start > 0 || start < minimum) {
      this.impact = 0;
      this.edge = start > 0 ? 0 : minimum;
      this.stretch = start - this.edge;
      this.springSpeed = this.stretch * speed > 0 ? speed * 0.22 : 0;
      this.duration = RETURN_MS;
      return;
    }
    if (!speed) return;
    this.duration = DECAY_MS * Math.log(Math.abs(speed) / 0.008);
    this.edge = speed > 0 ? 0 : minimum;
    const fraction = (this.edge - start) / this.travel;
    if (fraction >= 1) return;
    const hit = -DECAY_MS * Math.log(1 - fraction);
    if (hit > this.duration) return;
    this.impact = hit;
    this.springSpeed = speed * (1 - fraction) * 0.55;
    this.duration = hit + RETURN_MS;
  }

  position(ms: number): number {
    const elapsed = Math.min(ms, this.duration);
    if (elapsed < this.impact) return this.start + this.travel * (1 - Math.exp(-elapsed / DECAY_MS));
    if (elapsed >= this.duration) return this.edge;
    // Critically damped return, with zero displacement at the end of the animation.
    const t = elapsed - this.impact;
    const displacement = (this.stretch * (1 + 0.022 * t) + this.springSpeed * t) * Math.exp(-0.022 * t);
    return this.edge + Math.max(-EDGE_LIMIT, Math.min(EDGE_LIMIT, displacement));
  }
}
