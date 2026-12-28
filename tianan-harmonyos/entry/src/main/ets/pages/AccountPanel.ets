import { iconFilter } from '../model/Theme';
import { changePassword, signIn } from '../services/Account';
import { ApiError, expired, problemText } from '../services/Gateway';
import { AnimatorResult, window } from '@kit.ArkUI';
import { LOGO_END, LOGO_MS, ShoreArt, glide, launchProgress, phase, sheetLift } from './ShoreArt';
import { ShoreFlow } from './ShoreFlow';

@Component
export struct AccountPanel {
  @Prop @Watch('redraw') dark: boolean = false;
  @Prop @Watch('syncFlow') reducedMotion: boolean = false;
  @Prop @Watch('syncFlow') foreground: boolean = true;
  @Prop @Watch('revealHome') leaving: boolean = false;
  launch: boolean = false;
  home: boolean = false;
  onLaunchEnd: () => void = () => {};
  onBrowse: () => void = () => {};
  setBack: (fn: () => boolean) => void = () => {};
  @Prop token: string = '';
  @Prop hint: string = '';
  onSuccess: (token: string) => Promise<void> = async () => {};
  onExit: (message: string) => void = () => {};
  @State register: boolean = false;
  @State username: string = '';
  @State password: string = '';
  @State current: string = '';
  @State confirmation: string = '';
  @State message: string = '';
  @State untouched: boolean = true;
  @State busy: boolean = false;
  @State private intro: number = 0;
  @State private turn: number = 0;
  @State private exitTime: number = 0;
  private flow: ShoreFlow = new ShoreFlow();
  private visible: boolean = false;
  @State private pageWidth: number = 0;
  @State private pageHeight: number = 0;
  private art: ShoreArt = new ShoreArt();
  private motion: AnimatorResult | null = null;
  private ready: boolean = false;
  @State private statusHeight: number = 0;
  @State private navigationHeight: number = 0;
  private scroll: Scroller = new Scroller();

  private ink(): string { return this.dark ? '#F2F6F5' : '#152120'; }
  private sub(): string { return this.dark ? '#B0BFBB' : '#566864'; }
  private accent(): string { return this.dark ? '#82E3CB' : '#006F60'; }
  private input(): string { return this.dark ? '#293231' : '#F0F5F3'; }
  private changing(): boolean { return this.token.length > 0; }

  private clearSecrets(): void {
    this.password = '';
    this.current = '';
    this.confirmation = '';
  }

  private paper(): string { return this.dark ? '#152323' : '#FFFFFF'; }
  private side(): boolean { return this.pageWidth >= 740 && this.pageWidth > this.pageHeight; }
  private edge(turn: number = this.turn): number {
    if (this.side()) return this.pageWidth * 0.48;
    const desired = this.pageHeight * (0.46 - 0.043 * turn);
    return Math.max(130, Math.min(desired, this.pageHeight - 322 - 65 * turn, 470));
  }
  private copyOpacity(): number {
    return 1 - phase(this.turn, 0.12, 0.42) + phase(this.turn, 0.44, 0.8);
  }
  private redraw(): void {
    if (!this.ready) return;
    this.art.draw(this.side(), this.edge(), this.intro, this.turn, this.paper(), this.home, this.statusHeight, this.flow.angle);
    if (this.home) this.art.reveal(glide(this.intro, LOGO_END, 1));
    else if (this.leaving) this.art.reveal(glide(this.exitTime, 0, 1));
  }
  private syncFlow(): void {
    if (this.ready && this.visible && this.foreground && !this.home && !this.leaving &&
      !this.motion && this.intro === 1 && !this.reducedMotion) {
      this.flow.start(this.getUIContext(), () => { this.redraw(); });
    } else this.flow.stop();
  }
  private revealHome(): void {
    if (!this.leaving || !this.ready) return;
    this.run(1150, 'linear', (t: number) => { this.exitTime = t; }, () => { this.onLaunchEnd(); });
  }
  private stop(): void {
    this.flow.stop();
    const old = this.motion;
    this.motion = null;
    old?.cancel();
  }
  private run(duration: number, easing: string, frame: (t: number) => void, finish: () => void): void {
    this.stop();
    if (this.reducedMotion || duration <= 0) {
      frame(1);
      this.redraw();
      finish();
      this.syncFlow();
      return;
    }
    const motion = this.getUIContext().createAnimator({
      duration: duration, easing: easing, delay: 0, fill: 'forwards',
      direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    this.motion = motion;
    motion.onFrame = (t: number) => {
      if (this.motion !== motion) return;
      frame(t);
      this.redraw();
    };
    motion.onFinish = () => {
      if (this.motion !== motion) return;
      this.motion = null;
      frame(1);
      this.redraw();
      finish();
      this.syncFlow();
    };
    motion.play();
  }
  private readInsets(): void {
    try {
      const stage = AppStorage.get<window.WindowStage>('mainStage');
      if (stage) {
        const main = stage.getMainWindowSync();
        const area = main.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        const nav = main.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
        this.statusHeight = this.getUIContext().px2vp(area.topRect.height);
        this.navigationHeight = this.getUIContext().px2vp(Math.max(area.bottomRect.height, nav.bottomRect.height));
      }
    } catch (_) {
      this.statusHeight = 0;
      this.navigationHeight = 0;
    }
  }
  private openScene(): void {
    if (!this.pageWidth) this.pageWidth = this.art.ctx.width;
    if (!this.pageHeight) this.pageHeight = this.art.ctx.height - this.statusHeight - this.navigationHeight;
    if (this.ready) { this.redraw(); return; }
    this.ready = true;
    if (this.leaving) { this.revealHome(); return; }
    this.redraw();
    const from = this.intro;
    // Keep a uniform clock for the separately eased logo, waves and sheet.
    const duration = this.launch ? LOGO_MS + (this.home ? 1260 : 1580) : 860;
    this.run(duration, 'linear',
      (t: number) => { this.intro = this.launch ? launchProgress(t, duration) : from + (1 - from) * t; }, () => {
        if (this.launch) this.onLaunchEnd();
      });
  }
  private switchMode(): void {
    if (this.busy || this.leaving || this.intro < 1) return;
    this.getUIContext().getFocusController().clearFocus();
    this.scroll.scrollEdge(Edge.Top);
    this.register = !this.register;
    this.untouched = false;
    this.clearSecrets();
    this.message = '';
    const from = this.turn;
    const to = this.register ? 1 : 0;
    this.run(Math.round(Math.sqrt(Math.abs(to - from)) * 940), 'ease-in-out', (t: number) => {
      this.turn = from + (to - from) * t;
    }, () => { this.turn = to; });
  }
  aboutToAppear(): void {
    this.readInsets();
    if (this.changing() || this.home) return;
    this.intro = this.launch ? 0 : 0.388;
    this.setBack((): boolean => {
      if (this.busy) return true;
      if (!this.register) return false;
      this.switchMode();
      return true;
    });
  }
  aboutToDisappear(): void {
    this.stop();
    this.ready = false;
    this.clearSecrets();
    if (!this.changing() && !this.home) this.setBack((): boolean => false);
  }

  private async submit(): Promise<void> {
    if (this.busy || (!this.changing() && (this.intro < 1 || this.turn !== (this.register ? 1 : 0)))) return;
    this.untouched = false;
    this.message = '';
    if ((this.register || this.changing()) && this.password !== this.confirmation) {
      this.message = '两次输入的密码不一致';
      return;
    }
    this.busy = true;
    try {
      if (this.changing()) {
        await changePassword(this.token, this.current, this.password);
        this.clearSecrets();
        this.onExit('密码已更新，请重新登录');
      } else {
        const token = await signIn(this.username.trim(), this.password, this.register);
        this.clearSecrets();
        this.getUIContext().getFocusController().clearFocus();
        await this.onSuccess(token);
      }
    } catch (e) {
      const error = e as Error;
      if (expired(error) && this.changing()) {
        this.onExit(problemText(error));
        return;
      }
      this.message = problemText(error);
      if (error instanceof ApiError && error.code === 2002) {
        if (this.changing()) this.current = '';
        else this.password = '';
      }
    } finally {
      this.busy = false;
    }
  }

  @Builder
  Password(label: string, key: string, edit: (value: string) => void) {
    Column({space: 8}) {
      Text(label).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.sub())
      TextInput({placeholder: key === 'password' && (this.register || this.changing()) ?
        '请设置 8–128 位密码' : '请输入' + label, text: key === 'password' ? this.password :
          key === 'current-password' ? this.current : this.confirmation})
        .type(InputType.Password).id(key).maxLength(128).height(50).borderRadius(14)
        .passwordIcon({onIconSrc: $r('app.media.ic_reveal'), offIconSrc: $r('app.media.ic_conceal')})
        .backgroundColor(this.input()).fontColor(this.ink()).placeholderColor(this.sub())
        .onChange(edit).onSubmit(() => { this.submit(); })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  ChangePassword() {
    Scroll() {
      Column({space: 22}) {
        Stack({alignContent: Alignment.BottomStart}) {
          Row() {
            Blank()
            Image($r('app.media.shore')).width('61%').height(108).objectFit(ImageFit.Cover)
          }.width('100%')
          Column({space: 16}) {
            Row({space: 10}) {
              Image($r('app.media.entry_icon')).width(40).height(40)
              Text('题岸').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.ink())
            }
            Text('修改密码')
              .fontSize(31).fontWeight(FontWeight.Bold).fontColor(this.ink())
          }.alignItems(HorizontalAlign.Start).padding({left: 4, bottom: 4})
        }.width('100%')
        Column({space: 17}) {
          this.Password('当前密码', 'current-password', (v: string) => { this.current = v; })
          this.Password('新密码', 'password',
            (v: string) => {
              this.password = v;
              if (v) { this.untouched = false; this.message = ''; }
            })
          this.Password('确认密码', 'confirm-password', (v: string) => { this.confirmation = v; })
          if (this.message || (this.untouched && this.hint && !this.register)) {
            Text(this.message || this.hint).fontSize(14).lineHeight(21).id('change-password-message')
              .fontColor(this.message ? (this.dark ? '#FFBBAA' : '#A33A28') : this.accent())
          }
          Button(this.busy ? '请稍候…' : '保存并重新登录',
            {type: ButtonType.Normal}).width('100%').height(50).borderRadius(15).fontSize(17)
            .fontWeight(FontWeight.Medium).backgroundColor('#007666').fontColor('#FFFFFF')
            .id('change-password-submit').margin({top: 4}).onClick(() => { this.submit(); })
          Button('取消',
            {type: ButtonType.Normal}).width('100%').height(44).fontSize(15).backgroundColor(Color.Transparent)
            .fontColor(this.accent()).id('change-password-switch').onClick(() => { this.onExit(''); })
        }.padding({left: 22, right: 22, top: 24, bottom: 12}).width('100%').borderRadius(24)
          .backgroundColor(this.dark ? '#1E2425' : '#FFFFFF').alignItems(HorizontalAlign.Start)
          .shadow({radius: 26, offsetY: 8, color: '#09114436'}).enabled(!this.busy)
      }.width('100%').constraintSize({maxWidth: 478}).padding({left: 22, right: 22, top: 24, bottom: 36})
    }.width('100%').height('100%').align(Alignment.Center).scrollBar(BarState.Off)
  }

  @Builder
  AccessField(key: string) {
    Row({space: 14}) {
      Image(key === 'username' ? $r('app.media.ic_user') : $r('app.media.ic_account_lock'))
        .width(21).height(21).colorFilter(iconFilter(this.accent())).accessibilityLevel('no')
      TextInput({placeholder: key === 'username' ? (this.turn > 0.43 ? '账号（2–32 位）' : '账号') :
        key === 'password' ? (this.turn > 0.43 ? '设置密码（8–128 位）' : '密码') : '确认密码',
        text: key === 'username' ? this.username :
        key === 'password' ? this.password : this.confirmation})
        .type(key === 'username' ? InputType.Normal : InputType.Password)
        .passwordIcon({onIconSrc: $r('app.media.ic_reveal'), offIconSrc: $r('app.media.ic_conceal')})
        .id(key).accessibilityText(key === 'username' ? '账号' : key === 'password' ? '密码' : '确认密码')
        .maxLength(key === 'username' ? 32 : 128).height(52).layoutWeight(1).padding(0)
        .backgroundColor(Color.Transparent).fontColor(this.ink()).caretColor(this.accent())
        .placeholderColor(this.sub()).fontSize(16)
        .opacity(key === 'password' || (key === 'username' && !this.username) ? this.copyOpacity() : 1)
        .enterKeyType(key === 'username' || (key === 'password' && this.register) ? EnterKeyType.Next : EnterKeyType.Done)
        .onChange((v: string) => {
          if (key === 'username') this.username = v;
          else if (key === 'password') this.password = v;
          else this.confirmation = v;
          this.untouched = false;
          this.message = '';
        })
        .onSubmit(() => {
          if (key === 'username' || (key === 'password' && this.register)) {
            this.getUIContext().getFocusController().requestFocus(key === 'username' ? 'password' : 'confirm-password');
          } else this.submit();
        })
    }.width('100%').height(66).border({width: {bottom: 1}, color: this.dark ? '#354646' : '#DFEAE7'})
  }

  @Builder
  AccessForm() {
    Column() {
      this.AccessField('username')
      this.AccessField('password')
      if (this.register || this.turn > 0) {
        Column() { this.AccessField('confirm-password') }
          .width('100%').height(66 * this.turn).clip(true)
          .opacity(phase(this.turn, 0.25, 0.8)).enabled(this.register)
      }
      if (this.message || (this.untouched && this.hint && !this.register)) {
        Text(this.message || this.hint).fontSize(14).lineHeight(21).id('account-message')
          .width('100%').margin({top: 12})
          .fontColor(this.message ? (this.dark ? '#FFBBAA' : '#A33A28') : this.accent())
      }
      Button({type: ButtonType.Normal}) {
        Text(this.busy ? '请稍候…' : this.turn > 0.43 ? '注册并登录' : '登录')
          .fontSize(18).fontWeight(FontWeight.Medium).fontColor(Color.White).opacity(this.copyOpacity())
      }.width('100%').height(52).borderRadius(14).backgroundColor('#00786D')
        .linearGradient({angle: 108, colors: [['#009A88', 0], ['#006960', 1]]})
        .shadow({radius: 16, color: '#22057669', offsetY: 6})
        .margin({top: 34}).id('account-submit').onClick(() => { this.submit(); })
      Row({space: 4}) {
        Text(this.turn > 0.43 ? '已有账号？' : '还没有账号？').fontSize(15).fontColor(this.sub())
        Text(this.turn > 0.43 ? '返回登录' : '立即注册').fontSize(15).fontColor(this.accent()).fontWeight(FontWeight.Medium)
      }.height(48).margin({top: 12}).id('account-switch').accessibilityGroup(true)
        .opacity(this.copyOpacity())
        .onClick(() => { this.switchMode(); })
    }.width('100%').constraintSize({maxWidth: 450}).padding({top: 6, bottom: 20})
      .enabled(!this.busy)
  }

  @Builder
  WelcomeTitle() {
    Column({space: 8}) {
      Text(this.turn > 0.43 ? '创建账号' : '欢迎回来')
        .fontSize(this.side() ? 46 : 34).fontWeight(FontWeight.Medium).fontColor(Color.White)
      if (this.edge(1) > 200) {
        Text(this.turn > 0.43 ? '注册题岸，开启练习' : '登录题岸，继续上次的练习')
          .fontSize(this.side() ? 18 : 15).fontColor('#D6F4ED')
      }
    }.alignItems(HorizontalAlign.Start)
      .position({x: this.side() ? this.pageWidth * 0.059 : 26,
        y: this.side() ? this.pageHeight * 0.61 : this.edge() - (this.edge(1) > 200 ? 116 : 65)})
      .translate({y: 22 * (1 - glide(this.intro, 0.675, 0.99)) + 10 * (1 - this.copyOpacity())})
      .opacity(phase(this.intro, 0.76, 0.97) * this.copyOpacity())
  }

  @Builder
  AccessScene() {
    Stack({alignContent: Alignment.TopStart}) {
      Canvas(this.art.ctx).width('100%')
        .height('calc(100% + ' + (this.statusHeight + this.navigationHeight) + 'vp)')
        .position({x: 0, y: -this.statusHeight}).hitTestBehavior(HitTestMode.None)
        .onReady(() => { this.openScene(); })
      if (!this.home && this.exitTime < 0.32) {
        Stack({alignContent: Alignment.TopStart}) {
          this.WelcomeTitle()
          if (this.register || this.turn > 0) {
            Row({space: 6}) {
              Image($r('app.media.ic_back')).width(20).height(20)
                .colorFilter(iconFilter('#FFFFFF'))
              Text('返回').fontSize(16).fontColor(Color.White)
            }.height(44).position({x: this.side() ? this.pageWidth * 0.059 : 22, y: this.side() ? 32 : 16})
              .opacity(phase(this.turn, 0.36, 0.76)).id('account-back').enabled(this.register && !this.busy)
              .onClick(() => { this.switchMode(); })
          }
          if (this.turn < 0.36) {
            Row() {
              Row() {
                Text('先逛逛').fontSize(14).fontColor(Color.White).maxLines(1)
              }.height(34).padding({left: 13, right: 13}).backgroundColor('#5400242A').borderRadius(17).clip(true)
            }.height(44).position({x: (this.side() ? this.edge() : this.pageWidth) - 94, y: this.side() ? 32 : 16})
              .opacity(phase(this.intro, 0.83, 1) * (1 - phase(this.turn, 0, 0.35)))
              .id('account-browse').enabled(this.intro === 1 && !this.busy && !this.register)
              .onClick(() => { this.onBrowse(); })
          }
          Scroll(this.scroll) {
            this.AccessForm()
          }.width(this.side() ? '52%' : '100%').height(this.side() ? this.pageHeight : Math.max(0, this.pageHeight - this.edge()))
            .padding({left: this.side() ? 50 : 26, right: this.side() ? 42 : 26})
            .position({x: this.side() ? this.edge() : 0, y: this.side() ? 0 : this.edge()})
            .align(this.side() ? Alignment.Center : Alignment.Top).scrollBar(BarState.Off)
            .translate({x: this.side() ? (this.pageWidth - this.edge()) * (1 - sheetLift(this.intro)) : 0,
              y: this.side() ? 0 : (this.pageHeight - this.edge()) * (1 - sheetLift(this.intro))})
            .opacity(phase(this.intro, 0.56, 0.93)).enabled(this.intro === 1)
        }.width('100%').height('100%').opacity(1 - phase(this.exitTime, 0, 0.28))
      }
    }.width('100%').height('100%')
      .backgroundColor(this.home || this.leaving ? Color.Transparent : '#007B71')
      .hitTestBehavior(this.home || this.leaving ? HitTestMode.Block : HitTestMode.Default)
      .onVisibleAreaChange([0], (visible: boolean) => { this.visible = visible; this.syncFlow(); })
      .onAreaChange((_: Area, area: Area) => {
        this.readInsets();
        this.pageWidth = Number(area.width);
        this.pageHeight = Number(area.height);
        this.redraw();
      })
  }

  build() {
    if (this.changing()) {
      this.ChangePassword()
    } else {
      this.AccessScene()
    }
  }
}
