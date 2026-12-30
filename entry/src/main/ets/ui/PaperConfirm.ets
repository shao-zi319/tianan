import { ResponseItem } from '../domain/Types';
import { answered } from '../domain/Practice';
import { unfinishedIndex } from '../domain/QuizInteraction';
import { ink, panel, layer, dim, pale, accent, canvas, warn, pressEffect } from './Controls';

@Component
export struct PaperConfirm {
  @Prop items: ResponseItem[];
  @Prop dark: boolean = false;
  @Prop leaving: boolean = false;
  @Prop recite: boolean = false;
  @Prop timer: string = '';
  @Prop note: string = '';
  @Prop motion: boolean = true;
  onContinue: () => void = () => {};
  onConfirm: () => void = () => {};
  onJump: (index: number) => void = () => {};

  private amount(): string {
    const done = this.items.filter((a: ResponseItem) => this.recite ? a.seen : answered(a)).length;
    if (this.recite) return '已看 ' + done + ' 题，共 ' + this.items.length + ' 题。';
    const partial = this.items.filter((a: ResponseItem) =>
      !a.checked && answered(a) && a.blanks.some((v: string) => !v.trim())).length;
    return '已答 ' + done + ' 题' + (partial ? '（含 ' + partial + ' 道未填完的题）' : '') +
      (done < this.items.length ? '，还有 ' + (this.items.length - done) + ' 题未答。' : '。');
  }

  private detail(): string {
    if (this.leaving) return '已保存当前进度，可从「我的」里的练习记录继续。';
    return this.note;
  }

  private enter(): TransitionEffect {
    if (!this.motion) return TransitionEffect.IDENTITY;
    return TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 16}))
      .animation({duration: 210, curve: Curve.EaseOut});
  }

  build() {
    Scroll() {
      Column({space: 18}) {
        Text(this.leaving ? '退出本次练习？' : '准备好交卷了吗？').fontSize(25).fontWeight(FontWeight.Bold)
          .fontColor(ink(this.dark)).id('paper-confirm-title')
        Text(this.amount()).fontSize(17).fontColor(ink(this.dark))
        Text(this.detail()).fontSize(16).fontColor(dim(this.dark)).lineHeight(25)
        if (this.timer) {
          Text('剩余 ' + this.timer + '，退出后仍会计时，到时自动交卷。').fontSize(15).fontColor(warn(this.dark))
        }
        if (!this.recite && unfinishedIndex(this.items) >= 0) {
          Button('跳到首道未答题', {type: ButtonType.Normal}).borderRadius(14).height(46)
            .backgroundColor(pale(this.dark)).fontColor(accent(this.dark)).id('jump-unanswered')
            .clickEffect(pressEffect(this.motion)).onClick(() => this.onJump(unfinishedIndex(this.items)))
        }
        Row({space: 10}) {
          Button(this.recite ? '继续背题' : '继续答题', {type: ButtonType.Normal})
            .borderRadius(14).height(50).layoutWeight(1)
            .backgroundColor(layer(this.dark)).fontColor(ink(this.dark)).id('resume-paper')
            .clickEffect(pressEffect(this.motion)).onClick(this.onContinue)
          Button(this.leaving ? '保存并退出' : '确认交卷', {type: ButtonType.Normal})
            .borderRadius(14).height(50).layoutWeight(1).padding({left: 6, right: 6})
            .backgroundColor(ink(this.dark)).fontColor(canvas(this.dark)).id('confirm-paper')
            .clickEffect(pressEffect(this.motion)).onClick(this.onConfirm)
        }.width('100%')
      }.padding(24).width('94%').constraintSize({maxWidth: 510}).alignItems(HorizontalAlign.Start)
        .backgroundColor(panel(this.dark)).borderRadius(26).transition(this.enter())
    }.width('100%').height('100%').align(Alignment.Center).backgroundColor('#55122B25')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
