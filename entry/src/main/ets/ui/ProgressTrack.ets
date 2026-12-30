import { curves } from '@kit.ArkUI';
import { progressIndex } from '../model/Feedback';
import { ResponseItem } from '../domain/Types';
import { accent, edge, ink } from './Controls';
import { rightTone, wrongTone, pendingColor } from './QuizCard';
import { shoreSurface } from './ShoreSurface';

@Component
export struct ProgressTrack {
  @Prop dark: boolean = false;
  @Prop reducedMotion: boolean = false;
  @Prop cursor: number = 0;
  @Prop value: number = 0;
  onScrub: (open: boolean) => void = () => {};
  @Prop instant: boolean = false;
  @Prop questions: ResponseItem[];
  onJump: (index: number) => void = () => {};
  onCancel: () => void = () => {};
  @State progressWidth: number = 0;
  @State scrubOpen: boolean = false;
  @State scrubX: number = 0;
  @State scrubY: number = 0;
  private scrubSpring: ICurve = curves.springMotion(0.24, 0.66, 0.08);
  private scrubFinger: number = -1;
  private scrubStart: number = 0;
  private scrubTarget: number = -1;

  private progressColor(index: number): string {
    const a = this.questions[index];
    if (a.verdict === 'right') return rightTone(this.dark);
    if (a.verdict === 'wrong') return wrongTone(this.dark);
    return a.seen || !!a.verdict ? pendingColor(this.dark) : edge(this.dark);
  }

  // Duplicate each boundary to keep the track continuous with no blended edges.
  private progressStops(): Array<[ResourceColor, number]> {
    const stops: Array<[ResourceColor, number]> = [];
    const count = this.questions.length;
    let previous = '';
    for (let i = 0; i < count; i++) {
      const color = this.progressColor(i);
      if (color === previous) continue;
      if (previous) stops.push([previous, i / count]);
      stops.push([color, i / count]);
      previous = color;
    }
    stops.push([previous, 1]);
    return stops;
  }

  private endScrub(): void {
    this.scrubFinger = -1;
    this.scrubTarget = -1;
    // Keep the last destination during the return animation, including any spring travel.
    this.revealScrub(false);
  }

  private followScrub(x: number): void {
    if (x === this.scrubX) return;
    if (this.reducedMotion) {
      this.scrubX = x;
      return;
    }
    this.getUIContext().animateTo({curve: this.scrubSpring}, () => {
      this.scrubX = x;
    });
  }

  private trackScrub(event: TouchEvent): void {
    if (event.type === TouchType.Down || event.type === TouchType.Cancel) {
      this.endScrub();
      return;
    }
    if (this.scrubFinger < 0) return;
    const point = event.changedTouches.find((touch: TouchObject) => touch.id === this.scrubFinger);
    if (!point) return;
    // A stationary hold only shows the current number, even far from the current segment.
    if (this.scrubTarget >= 0 || Math.abs(point.x - this.scrubStart) >= 3) {
      const x = Math.max(0, Math.min(this.progressWidth, point.x));
      // Only the badge trails the finger. Navigation always uses the actual touch.
      const page = progressIndex(x, this.progressWidth, this.questions.length);
      this.followScrub(x);
      if (page >= 0 && page !== this.scrubTarget) {
        this.scrubTarget = page;
        this.onJump(page);
      }
    }
    if (event.type === TouchType.Up) this.endScrub();
  }

  private scrubWidth(): number {
    return Math.max(44, String(this.questions.length).length * 12 + 12);
  }

  private scrubOffset(): number {
    const width = this.scrubWidth();
    return Math.max(0, Math.min(this.progressWidth - width, this.scrubX - width / 2));
  }

  private revealScrub(open: boolean): void {
    if (this.scrubOpen === open) return;
    if (this.reducedMotion) {
      this.onScrub(open);
      this.scrubOpen = open;
      return;
    }
    // Mirrored easing keeps the upward reveal and downward return on the same path.
    this.getUIContext().animateTo({
      duration: 250,
      curve: open ? curves.cubicBezierCurve(0.24, 0.58, 0.34, 1) :
        curves.cubicBezierCurve(0.66, 0, 0.76, 0.42)
    }, () => {
      this.onScrub(open);
      this.scrubOpen = open;
    });
  }

  private scrubLightX(): number {
    if (this.reducedMotion || this.progressWidth <= 0) return this.scrubWidth() / 2;
    return this.scrubWidth() * (0.08 + 0.84 * this.scrubX / this.progressWidth);
  }

  @Builder
  ScrubBadge() {
    // A single centered transform for the number, material, highlight and shadow.
    Stack({alignContent: Alignment.Center}) {
      Stack({alignContent: Alignment.Center}) {
        Row().width('100%').height('100%').borderRadius(16).id('quiz-progress-glass')
          .attributeModifier(shoreSurface(this.dark, !this.reducedMotion, false))
        Row().width('100%').height('100%').borderRadius(16)
          .radialGradient({center: [this.scrubLightX(), 1], radius: 25, colors: [
            [this.dark ? '#42FFFFFF' : '#C0FFFFFF', 0],
            ['#00FFFFFF', 1]
          ]})
          .border({width: 0.7, radius: 16, color: this.dark ? '#35FFFFFF' : '#EAFFFFFF'})
        Text(String(this.cursor + 1)).width('100%').height('100%').align(Alignment.Center)
          .fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
          .maxLines(1).textAlign(TextAlign.Center).id('quiz-progress-number')
      }.width('100%').height(44).borderRadius(16)
        .shadow({radius: 10, color: this.dark ? '#38000000' : '#14000000', offsetY: 3})
        .scale({x: this.scrubOpen ? 1 : 0.14, y: this.scrubOpen ? 1 : 0.14})
        .translate({x: this.scrubOpen ? 0 : this.scrubX - this.scrubOffset() - this.scrubWidth() / 2,
          y: this.scrubOpen ? -27 : this.scrubY})
        .opacity(this.scrubOpen ? 1 : 0)
    }.width(this.scrubWidth()).height(44).translate({x: this.scrubOffset()})
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }

  build() {
    Stack({alignContent: Alignment.Start}) {
      if (this.instant) {
        Row().width('100%').height(4).borderRadius(2)
          .linearGradient({direction: GradientDirection.Right, colors: this.progressStops()})
      } else {
        Progress({value: (this.value + 1) * 1000, total: this.questions.length * 1000, type: ProgressType.Linear})
          .color(accent(this.dark)).backgroundColor(edge(this.dark)).width('100%')
          .style({strokeWidth: 4, enableSmoothEffect: false})
      }
      this.ScrubBadge()
    }.width('100%').height(4).id('quiz-progress')
      .accessibilityText('第' + (this.cursor + 1) + '题，共' + this.questions.length + '题，长按并左右拖动切换题目')
      .responseRegion({x: 0, y: -12, width: '100%', height: 28})
      .onAreaChange((before: Area, area: Area) => { this.progressWidth = Number(area.width); })
      .onTouch((event: TouchEvent) => { this.trackScrub(event); })
      .gesture(LongPressGesture({duration: 350, repeat: false}).onAction((event: GestureEvent) => {
        if (!event.fingerList.length || this.progressWidth <= 0) return;
        this.onCancel();
        const finger = event.fingerList[0];
        this.scrubFinger = finger.id;
        this.scrubStart = finger.localX;
        // Wait for a confirmed hold so a quick second touch cannot move a closing badge.
        this.scrubX = finger.localX;
        this.scrubY = finger.localY - 2;
        this.revealScrub(true);
      }))
  }
}
