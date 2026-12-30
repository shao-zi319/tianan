import { SelectionAccessibility } from '../pages/SelectionAccessibility';
import { deviceInfo } from '@kit.BasicServicesKit';
import { ink, layer, panel, accent, dim, pressEffect } from './Controls';
import { shoreSurface, shoreGlass, shoreThumb, nativeSurfaceAvailable } from './ShoreSurface';

// Original 108 vp picker. A held finger stays attached to the same parent
// while the compact phone label expands into the two-option control.
@Component
export struct PaperMode {
  @Prop dark: boolean = false;
  @Prop motion: boolean = true;
  @Prop wide: boolean = false;
  @Prop current: string = '刷题';
  @Link open: boolean;
  @State private dragOffset: number = 0;
  @State private pressed: boolean = false;
  private heldFinger: number = -1;
  private nativeBar: boolean = nativeSurfaceAvailable();
  onSelect: (mode: string) => void = () => {};
  onTouchMode: () => void = () => {};

  private trackModeHold(event: TouchEvent): void {
    if (this.heldFinger < 0) return;
    if (event.type === TouchType.Cancel || !this.open || event.type === TouchType.Down) {
      this.heldFinger = -1;
      this.open = false;
      return;
    }
    const point = event.changedTouches.find((touch: TouchObject) => touch.id === this.heldFinger);
    if (!point) return;
    this.dragOffset = Math.max(0, Math.min(50, point.x - 29));
    if (event.type === TouchType.Up) {
      this.heldFinger = -1;
      this.pick(this.dragOffset >= 25 ? '背题' : '刷题');
    }
  }

  private pick(mode: string): void {
    this.open = false;
    this.onSelect(mode);
  }

  private modeFade(trigger: boolean = false): TransitionEffect {
    if (!this.motion) return TransitionEffect.IDENTITY;
    const fade = trigger ? 70 : 210;
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).animation({duration: fade, delay: trigger ? 210 : 70, curve: Curve.EaseInOut}),
      TransitionEffect.opacity(0).animation({duration: fade, curve: Curve.EaseInOut}));
  }

  @Builder
  WideMode(label: string) {
    Button(label, {type: ButtonType.Normal}).height(44).width(74).fontSize(16).borderRadius(12)
      .fontColor(this.current === label ? accent(this.dark) : ink(this.dark))
      .fontWeight(this.current === label ? FontWeight.Bold : FontWeight.Medium)
      .attributeModifier(shoreSurface(this.dark, this.motion, true, true, this.current === label))
      .clickEffect(pressEffect(this.motion)).id(label === '刷题' ? 'mode-practice' : 'mode-recite')
      .accessibilityText(label + (this.current === label ? '，已选择' : ''))
      .onClick(() => this.pick(label))
  }

  @Builder
  Option(label: string) {
    Text(label).width(50).height(44).textAlign(TextAlign.Center).maxLines(1)
      .fontSize(16).maxFontScale(1.25).fontWeight(FontWeight.Medium)
      .fontColor((this.dragOffset >= 25 ? '背题' : '刷题') === label ? accent(this.dark) : dim(this.dark))
      .hitTestBehavior(HitTestMode.Transparent)
      .id(label === '刷题' ? 'mode-practice' : 'mode-recite')
      .attributeModifier(new SelectionAccessibility(label, this.current === label))
      .onClick(() => this.pick(label))
  }

  @Builder
  Picker() {
    Stack({alignContent: Alignment.Start}) {
      if (this.open && this.nativeBar) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          Row().width(108).height(44).borderRadius(16).backgroundColor(Color.Transparent)
            .systemMaterial(shoreGlass(this.dark, this.motion, false)).id('mode-glass').transition(this.modeFade())
        }
      } else if (this.open) {
        Row().width(108).height(44).borderRadius(16).backgroundColor(layer(this.dark))
          .hitTestBehavior(HitTestMode.None).transition(this.modeFade())
      }
      // Keep the thumb mounted during the long press. The native material can
      // then follow the same contact as the expanding labels.
      if (this.nativeBar) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          Row().width(50).height(36).borderRadius(12).backgroundColor(Color.Transparent)
            .systemMaterial(shoreThumb(this.dark, this.motion))
            .scale({x: this.pressed && this.open && this.motion ? 1.05 : 1, y: this.pressed && this.open && this.motion ? 1.05 : 1})
            .animation({duration: this.motion ? 120 : 0, curve: Curve.EaseOut})
            .opacity(this.open ? 1 : 0)
            .animation({duration: this.motion ? 210 : 0, delay: this.motion && this.open ? 70 : 0, curve: Curve.EaseInOut})
            .translate({x: this.open ? 4 + this.dragOffset : 0})
            .responseRegion({x: -4, y: -4, width: 58, height: 44})
            .id(this.pressed ? 'mode-thumb-active' : 'mode-thumb')
        }
      } else if (this.open) {
        Row().width(50).height(36).borderRadius(12).backgroundColor(panel(this.dark))
          .translate({x: 4 + this.dragOffset}).hitTestBehavior(HitTestMode.None).transition(this.modeFade())
      }
      if (this.open) {
        Row() {
          this.Option('刷题')
          this.Option('背题')
        }.width(108).height(44).padding({left: 4, right: 4}).id('mode-picker')
          .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 5})
            .onActionUpdate((event: GestureEvent) => {
              this.dragOffset = Math.max(0, Math.min(50, (this.current === '刷题' ? 0 : 50) + event.offsetX));
            })
            .onActionEnd(() => this.pick(this.dragOffset >= 25 ? '背题' : '刷题'))
            .onActionCancel(() => { this.dragOffset = this.current === '刷题' ? 0 : 50; }))
          .hitTestBehavior(HitTestMode.Transparent).transition(this.modeFade())
      } else {
        Text(this.current).fontSize(18).maxFontScale(1.16).fontWeight(FontWeight.Bold)
          .fontColor(ink(this.dark)).height(44).width(44).maxLines(1).textAlign(TextAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(this.modeFade(true)).id('mode-trigger').accessibilityText('切换模式，当前' + this.current)
          .gesture(GestureGroup(GestureMode.Exclusive,
            LongPressGesture({duration: 350, repeat: false}).onAction((event: GestureEvent) => {
              if (!event.fingerList.length) return;
              const finger = event.fingerList[0];
              this.heldFinger = finger.id;
              this.dragOffset = Math.max(0, Math.min(50, finger.localX - 29));
              this.open = true;
            }),
            TapGesture({count: 2}).onAction(() => this.pick(this.current === '刷题' ? '背题' : '刷题')),
            TapGesture({count: 1}).onAction(() => {
              this.dragOffset = this.current === '刷题' ? 0 : 50;
              this.open = true;
            })
          ))
      }
    }.height(44).borderRadius(16).clip(true).width(this.open ? 108 : 44)
      .animation({duration: this.motion ? 280 : 0, curve: Curve.EaseInOut})
      .flexShrink(0)
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) this.onTouchMode();
        this.pressed = event.type === TouchType.Down || event.type === TouchType.Move;
        this.trackModeHold(event);
      })
  }

  build() {
    if (this.wide) {
      Row() {
        this.WideMode('刷题')
        this.WideMode('背题')
      }.padding(4).borderRadius(16).attributeModifier(shoreSurface(this.dark, this.motion, false))
        .id('tablet-mode-picker').onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) this.onTouchMode();
        })
    } else {
      this.Picker()
    }
  }
}
