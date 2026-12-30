import { Lesson, averageValue, medianValue, curveValue, dataValues } from '../domain/Lesson';
import { accent, dim, ink, edge, layer, warn, panel } from './Controls';

// All coordinates come from a closed set of local formulas, never model code.
@Component
export struct LessonGraph {
  @Link @Watch('redraw') unit: Lesson;
  @Prop @Watch('redraw') dark: boolean = false;
  @Prop wide: boolean = false;
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private ready: boolean = false;
  private widthVp: number = 0;
  private heightVp: number = 0;

  private caption(): string {
    if (this.unit.demo === '数据图') {
      return '平均数 ' + averageValue(this.unit.x).toFixed(1) + '　中位数 ' + medianValue(this.unit.x);
    }
    const a = this.unit.a;
    const b = this.unit.b;
    return 'y = ' + a + (this.unit.demo === '二次函数' ? 'x²' : 'x') + (b < 0 ? ' − ' : ' + ') + Math.abs(b)
      + '　点 (' + this.unit.x + ', ' + curveValue(this.unit, this.unit.x) + ')';
  }

  private line(x: number, y: number, endX: number, endY: number, color: string, weight = 1): void {
    const c = this.ctx;
    c.beginPath();
    c.lineWidth = weight;
    c.strokeStyle = color;
    c.moveTo(x, y);
    c.lineTo(endX, endY);
    c.stroke();
  }

  private text(label: string, x: number, y: number): void {
    this.ctx.fillStyle = dim(this.dark);
    this.ctx.font = '13vp sans-serif';
    this.ctx.fillText(label, x, y);
  }

  private bars(w: number, h: number): void {
    const values = dataValues(this.unit.x);
    const left = 30;
    const base = h - 26;
    const span = (w - 42) / values.length;
    const scale = (base - 24) / 30;
    for (let i = 0; i <= 30; i += 10) {
      this.line(left, base - i * scale, w - 8, base - i * scale, edge(this.dark));
      this.text(String(i), 4, base - i * scale + 4);
    }
    values.forEach((v: number, i: number) => {
      const x = left + span * i;
      this.ctx.fillStyle = i === 4 ? warn(this.dark) : accent(this.dark);
      this.ctx.fillRect(x + span * 0.21, base - scale * v, span * 0.58, scale * v);
      this.text(String(v), x + span / 2 - (v >= 10 ? 7 : 4), base - scale * v - 6);
      this.text(i === 4 ? 'x' : String(i + 1), x + span / 2 - 4, base + 18);
    });
    const y = base - averageValue(this.unit.x) * scale;
    for (let x = left; x < w - 8; x += 9) this.line(x, y, x + 5, y, ink(this.dark), 1.6);
  }

  private curve(w: number, h: number): void {
    const left = 30;
    const right = w - 12;
    // These two supported functions attain all extrema on [-4, 4] at the
    // endpoints or zero. Leave one unit of space and always include both axes.
    const start = curveValue(this.unit, -4);
    const end = curveValue(this.unit, 4);
    const low = Math.min(0, start, end, this.unit.b);
    const high = Math.max(0, start, end, this.unit.b);
    const tick = Math.max(1, Math.ceil((high - low) / 5));
    const bottom = Math.floor((low - 1) / tick) * tick;
    const top = Math.ceil((high + 1) / tick) * tick;
    const sy = (h - 40) / (top - bottom);
    const baseline = 20 + top * sy;
    const sx = (right - left) / 8;
    for (let value = bottom; value <= top; value += tick) {
      const y = baseline - value * sy;
      this.line(left, y, right, y, value === 0 ? dim(this.dark) : edge(this.dark));
      this.text(String(value), 2, y + 4);
    }
    for (let i = -2; i <= 2; i++) {
      const x = left + (i * 2 + 4) * sx;
      this.line(x, 20, x, h - 20, i === 0 ? dim(this.dark) : edge(this.dark));
      this.text(String(i * 2), x - 4, h - 4);
    }
    const c = this.ctx;
    c.beginPath();
    c.strokeStyle = accent(this.dark);
    c.lineWidth = 2.8;
    for (let i = 0; i <= 128; i++) {
      const x = i / 16 - 4;
      const y = baseline - curveValue(this.unit, x) * sy;
      if (!i) c.moveTo(left, y);
      else c.lineTo(left + (x + 4) * sx, y);
    }
    c.stroke();
    const px = left + (this.unit.x + 4) * sx;
    const py = baseline - curveValue(this.unit, this.unit.x) * sy;
    this.line(px, baseline, px, py, warn(this.dark), 1.2);
    c.beginPath();
    c.fillStyle = warn(this.dark);
    c.arc(px, py, 5.5, 0, Math.PI * 2);
    c.fill();
  }

  private redraw(): void {
    if (!this.ready || this.widthVp < 80 || this.heightVp < 100) return;
    this.ctx.clearRect(0, 0, this.widthVp, this.heightVp);
    if (this.unit.demo === '数据图') this.bars(this.widthVp, this.heightVp);
    else this.curve(this.widthVp, this.heightVp);
  }

  private edit(label: string, value: number): void {
    if (label === 'a') this.unit.a = value;
    else if (label === 'b') this.unit.b = value;
    else this.unit.x = value;
    this.redraw();
  }

  private currentValue(label: string): number {
    return label === 'a' ? this.unit.a : label === 'b' ? this.unit.b : this.unit.x;
  }

  @Builder
  Handle(label: string, min: number, max: number) {
    Row({space: 10}) {
      Text(label + ' = ' + this.currentValue(label)).fontColor(ink(this.dark)).fontSize(15).width(72)
      Slider({value: this.currentValue(label), min: min, max: max, step: 1, style: SliderStyle.OutSet})
        .layoutWeight(1).height(40).trackColor(edge(this.dark)).selectedColor(accent(this.dark))
        .blockColor(accent(this.dark)).id('lesson-slider-' + label)
        .accessibilityText('调节 ' + label + '，当前 ' + this.currentValue(label))
        .onChange((v: number) => this.edit(label, Math.round(v)))
    }.width('100%')
  }

  build() {
    Column({space: 6}) {
      Text(this.caption()).fontSize(18).fontColor(accent(this.dark)).fontWeight(FontWeight.Bold).id('lesson-values')
      Canvas(this.ctx).width('100%').height(this.wide ? 258 : 200)
        .onReady(() => { this.ready = true; this.redraw(); })
        .onAreaChange((old: Area, area: Area) => {
          this.widthVp = Number(area.width);
          this.heightVp = Number(area.height);
          this.redraw();
        }).accessibilityText(this.caption())
      if (this.unit.demo === '数据图') {
        Text('前四个读数固定，拖动 x 改变第五个读数，虚线表示平均数。').fontSize(14).fontColor(dim(this.dark))
        this.Handle('x', 0, 30)
      } else {
        this.Handle('a', -4, 4)
        this.Handle('b', -6, 6)
        this.Handle('x', -4, 4)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).backgroundColor(panel(this.dark)).borderRadius(20)
  }
}
