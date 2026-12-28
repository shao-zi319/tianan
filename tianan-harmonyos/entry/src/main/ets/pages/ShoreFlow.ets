import { AnimatorResult, UIContext } from '@kit.ArkUI';

// Only the Canvas changes during idle animation. Keep its clock outside ArkUI
// state and resume at the same phase after scrolling or switching pages.
export class ShoreFlow {
  angle: number = 0;
  private animator: AnimatorResult | null = null;

  start(ui: UIContext, paint: () => void): void {
    if (this.animator) return;
    const origin = this.angle;
    const motion = ui.createAnimator({
      duration: 10500, easing: 'linear', delay: 0, fill: 'none', direction: 'normal',
      iterations: -1, begin: 0, end: 1
    });
    this.animator = motion;
    let last = -1;
    motion.onFrame = (t: number) => {
      if (this.animator !== motion || Math.abs(t - last) < 0.003) return;
      last = t;
      this.angle = (origin + t * 2 * Math.PI) % (2 * Math.PI);
      paint();
    };
    motion.play();
  }

  stop(): void {
    const old = this.animator;
    this.animator = null;
    old?.cancel();
  }
}

@Component
export struct PracticeWaves {
  @Prop @Watch('syncFlow') running: boolean = false;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private flow: ShoreFlow = new ShoreFlow();
  private visible: boolean = false;
  private ready: boolean = false;

  private syncFlow(): void {
    if (this.ready && this.visible && this.running) {
      this.flow.start(this.getUIContext(), () => { this.paint(); });
    } else this.flow.stop();
  }

  aboutToDisappear(): void {
    this.ready = false;
    this.flow.stop();
  }

  private paint(): void {
    const c = this.ctx;
    if (c.width <= 0 || c.height <= 0) return;
    c.clearRect(0, 0, c.width, c.height);
    c.save();
    // Original shore.svg viewBox and 24 cubic paths, with a travelling crest.
    c.scale(c.width / 400, c.height / 160);
    c.strokeStyle = '#42BDA9';
    c.lineWidth = 1;
    for (let i = 0; i < 24; i++) {
      const a = this.flow.angle - i * 0.043;
      const x = 261 + 8 * Math.sin(a);
      const y = 75 + i * 2 + 6 * Math.cos(a);
      const shoulder = 190 - 2 * i + 9 * Math.sin(a + 0.8);
      c.globalAlpha = 0.28 + i * 0.019;
      c.beginPath();
      c.moveTo(-5, 98 + 3 * i + 4 * Math.sin(a + 2.2));
      c.bezierCurveTo(120, 62 + 6 * i + 7 * Math.sin(a + 1.6), 166, shoulder, x, y);
      c.bezierCurveTo(2 * x - 166, 2 * y - shoulder, 385, 10 + i * 5 + 8 * Math.sin(a - 1.4),
        430, 38 + i * 5 + 5 * Math.sin(a - 2));
      c.stroke();
    }
    c.restore();
  }

  build() {
    Canvas(this.ctx).width('100%').height('100%').hitTestBehavior(HitTestMode.None)
      .onReady(() => { this.ready = true; this.paint(); this.syncFlow(); })
      .onVisibleAreaChange([0], (visible: boolean) => { this.visible = visible; this.syncFlow(); })
  }
}
