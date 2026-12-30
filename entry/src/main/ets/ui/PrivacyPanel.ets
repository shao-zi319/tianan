import { authenticate, enablePin, setMask } from '../services/PrivacyProtection';
import { validPin } from '../domain/PinPolicy';
import { Action, Hint, ItemRow, LineText, SectionTitle, accent, panel, edge, ink, dim, warn } from './Controls';

@Component
export struct PinPanel {
  @Prop dark: boolean = false;
  @Prop mode: string = '解锁';
  @Prop @Watch('clearInput') cycle: number = 0;
  done: () => void = () => {};
  @State private entryValue: string = '';
  @State private repeated: string = '';
  @State private confirmed: boolean = false;
  @State private busy: boolean = false;
  @State private issue: string = '';
  @State private seconds: number = 0;
  private timer: number = -1;
  private live: boolean = true;

  aboutToDisappear(): void {
    this.live = false;
    this.clearInput();
  }

  private clearInput(): void {
    if (this.timer >= 0) clearInterval(this.timer);
    this.timer = -1;
    this.entryValue = '';
    this.repeated = '';
    this.confirmed = false;
    this.seconds = 0;
    this.issue = '';
  }

  private canCheck(): boolean {
    return !this.busy && !this.seconds && validPin(this.entryValue) &&
      (this.mode !== '启用' || this.confirmed && validPin(this.repeated));
  }

  private countdown(wait: number): void {
    this.seconds = wait;
    const until = Date.now() + wait * 1000;
    this.timer = setInterval(() => {
      this.seconds = Math.max(0, Math.min(wait, Math.ceil((until - Date.now()) / 1000)));
      if (!this.seconds) { clearInterval(this.timer); this.timer = -1; }
    }, 1000);
  }

  private async check(): Promise<void> {
    if (!this.canCheck()) return;
    this.issue = '';
    if (this.mode === '启用' && this.entryValue !== this.repeated) {
      this.repeated = '';
      this.issue = '两次输入不同，请再确认一次。';
      return;
    }
    this.busy = true;
    const before = this.cycle;
    const active = (): boolean => this.live && this.cycle === before;
    const value = this.entryValue;
    this.entryValue = '';
    this.repeated = '';
    try {
      if (this.mode === '启用') {
        if (await enablePin(value, active) && active()) this.done();
      } else {
        const result = await authenticate(value, this.mode === '关闭', active);
        if (!active()) return;
        if (result.allowed) this.done();
        else if (result.wait) this.countdown(result.wait);
        else this.issue = 'PIN 不正确，还可尝试 ' + result.remaining + ' 次。';
      }
    } catch (_) {
      if (active()) this.issue = '无法核验本机安全资产。请先解锁设备，再重试。';
    } finally {
      if (this.live) this.busy = false;
    }
  }

  @Builder
  EntryLine(again: boolean) {
    TextInput({text: again ? this.repeated : this.entryValue,
      placeholder: again ? '再输入一次' : this.mode === '启用' ? '设置六位数字 PIN' : '输入六位数字 PIN'})
      .type(InputType.NUMBER_PASSWORD).enableAutoFill(false).copyOption(CopyOptions.None)
      .showPasswordIcon(false).inputFilter('[0-9]').maxLength(6).height(54).fontSize(17)
      .backgroundColor(panel(this.dark)).fontColor(ink(this.dark)).caretColor(accent(this.dark))
      .placeholderColor(dim(this.dark)).border({width: 1, color: edge(this.dark), radius: 14})
      .enabled(!this.busy && !this.seconds).id(again ? 'pin-confirm' : 'pin-entry')
      .onChange((value: string) => {
        if (again) this.repeated = value;
        else this.entryValue = value;
        this.issue = '';
      })
      .onSubmit(() => { this.check(); })
  }

  build() {
    Column({space: 14}) {
      if (this.mode === '启用') {
        LineText({text: '启用前请先备份学习空间。忘记 PIN 或安全资产失效后无法找回，清除应用数据会丢失未备份的内容。', dark: this.dark, tone: 'warn'})
      }
      this.EntryLine(false)
      if (this.mode === '启用') {
        this.EntryLine(true)
        Row({space: 9}) {
          Checkbox().select(this.confirmed).selectedColor(accent(this.dark)).id('pin-aware')
            .accessibilityText('已了解忘记 PIN 无法找回').onChange((checked: boolean) => { this.confirmed = checked; })
          Text('我已了解忘记 PIN 无法找回').fontSize(15).fontColor(ink(this.dark)).layoutWeight(1)
            .onClick(() => { this.confirmed = !this.confirmed; })
        }.width('100%')
      }
      if (this.issue || this.seconds) {
        Text(this.seconds ? '请在 ' + this.seconds + ' 秒后重试' : this.issue)
          .fontSize(14).width('100%').fontColor(warn(this.dark))
      }
      Action({label: this.busy ? '正在核验' : this.mode === '解锁' ? '解锁题岸' : this.mode + '本机 PIN',
        dark: this.dark, tag: 'pin-submit', disabled: !this.canCheck(), onTap: () => { this.check(); }})
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct PrivacyPanel {
  @Prop dark: boolean = false;
  @Prop guarded: boolean = false;
  @Prop maskRequested: boolean = false;
  @Prop @Watch('resetPanel') cycle: number = 0;
  changed: () => void = () => {};
  lockNow: () => void = () => {};
  @State private editing: boolean = false;
  @State private notice: string = '';

  private resetPanel(): void { this.editing = false; this.notice = ''; }

  private toggleMask(): void {
    try {
      setMask(!this.maskRequested);
      this.changed();
      this.notice = '';
    } catch (_) { this.notice = '无法保存设置，请检查本机存储。'; }
  }

  build() {
    Column({space: 14}) {
      if (this.editing) {
        SectionTitle({title: this.guarded ? '确认关闭本机 PIN' : '设置本机 PIN', dark: this.dark})
        PinPanel({mode: this.guarded ? '关闭' : '启用', dark: this.dark, cycle: this.cycle, done: () => {
          this.notice = this.guarded ? '已关闭本机 PIN。' : '已启用。下次启动或从后台返回时需要输入 PIN。';
          this.editing = false;
          this.changed();
        }})
        Action({label: '取消', kind: 'neutral', dark: this.dark, onTap: () => { this.resetPanel(); }})
      } else {
        ItemRow({title: '本机 PIN', subtitle: '启动和从后台返回时验证，连续输错五次需等待一分钟。',
          icon: $r('app.media.ic_settings'), value: this.guarded ? '已启用' : '已关闭', dark: this.dark,
          onTap: () => { this.editing = true; this.notice = ''; }})
        if (this.guarded) {
          Action({label: '立即锁定', kind: 'soft', dark: this.dark, onTap: this.lockNow})
          LineText({text: '已同时启用后台遮挡。关闭 PIN 需要验证当前 PIN。', dark: this.dark})
        } else {
          ItemRow({title: '后台遮挡', subtitle: '切入后台时隐藏应用页面，返回后自动显示。',
            icon: $r('app.media.ic_layers'), value: this.maskRequested ? '已开启' : '已关闭', dark: this.dark,
            onTap: () => { this.toggleMask(); }})
        }
        LineText({text: '仅保护本机界面。PIN 保存在系统安全资产中，不随学习备份转移。学习文件和备份不会因此加密。', dark: this.dark})
        LineText({text: '遮挡在系统通知应用暂停时生效，无法阻止截屏、录屏或清除系统此前保存的缩略图。', dark: this.dark, scaleVp: 13})
      }
      if (this.notice) { Hint({text: this.notice, dark: this.dark}) }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
