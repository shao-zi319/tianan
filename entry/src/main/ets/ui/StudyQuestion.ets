import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { ResponseItem, Edition, Space, newNote, topicTitle } from '../domain/Types';
import { ERROR_REASONS } from '../domain/ErrorReview';
import { ErrorReviewPanel } from './ErrorReviewPanel';
import { copy } from '../domain/Common';
import { cite, chunkOf } from '../domain/Library';
import { answered, answerText, needsSelf, markChecked, rateAnswer } from '../domain/Practice';
import { writtenGuidance, numericRule } from '../domain/ExtendedQuestion';
import { QuizReference } from './QuizReference';
import { wrongTone, rightTone, wrongColor, pendingColor } from './QuizCard';
import { objective } from '../model/Quiz';
import { optionState, displayStem } from '../model/Feedback';
import { IllustratedStem } from '../pages/IllustratedStem';
import { ReviewText } from '../pages/ReviewText';
import { PaperNotes } from './PaperNotes';
import { PaperFill } from './PaperFill';
import { Action, Choice, LineText, pressEffect, ink, dim, accent, pale, canvas, edge, layer, panel,
  warn } from './Controls';

@Component
export struct StudyQuestion {
  @ObjectLink ws: Workspace;
  @Prop q: Edition;
  @Prop item: ResponseItem;
  @Prop mode: string = '刷题';
  @Prop dark: boolean = false;
  @Prop reviewing: boolean = false;
  @Prop instant: boolean = true;
  @Prop wide: boolean = false;
  @Prop favorite: boolean = false;
  @Prop active: boolean = false;
  @Prop portrait: boolean = false;
  @Prop compactHeight: boolean = false;
  @Prop referenceOnSide: boolean = false;
  @Prop inkDark: string = '';
  @State private reasonOpen: boolean = false;
  pick: (i: number) => void = () => {};
  edit: (a: ResponseItem, typing: boolean) => void = () => {};
  star: () => void = () => {};
  write: () => void = () => {};
  requestReview: () => void = () => {};
  consult: (kind: string) => void = () => {};
  leave: () => boolean = () => true;

  private arrival(y: number, duration: number): TransitionEffect {
    if (!this.ws.prefs.motion) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: y}))
        .animation({duration: duration, curve: Curve.EaseOut}),
      TransitionEffect.IDENTITY);
  }

  private press(): ClickEffect | null {
    if (!this.ws.prefs.motion || this.revealed()) return null;
    return {level: ClickEffectLevel.LIGHT, scale: 0.985};
  }

  private revealed(): boolean { return this.item.checked || (this.mode === '背题' && this.active) || this.reviewing; }

  private responseState(i: number): string {
    if (this.revealed()) {
      if (this.q.answer.includes(String.fromCharCode(65 + i))) return 'right';
      return this.mode !== '背题' && this.item.picked.includes(i) ? 'wrong' : 'idle';
    }
    return optionState(this.q, this.item.picked, i, this.instant, false);
  }

  private tone(state: string): string {
    if (state === 'wrong') return wrongTone(this.dark);
    if (state === 'right') return rightTone(this.dark);
    if (state === 'partial') return warn(this.dark);
    if (state === 'self') return dim(this.dark);
    if (state === 'selected') return accent(this.dark);
    return dim(this.dark);
  }

  private fillColor(state: string): string {
    if (state === 'wrong') return wrongColor(this.dark);
    if (state === 'right') return this.dark ? '#163B2A' : '#DEFAE6';
    if (state === 'selected') return pale(this.dark);
    if (state === 'partial') return pendingColor(this.dark);
    if (state === 'self') return layer(this.dark);
    return this.wide ? layer(this.dark) : panel(this.dark);
  }

  private label(): string {
    if (this.item.verdict === 'right') return this.item.assisted ? '辅助后答对' : '回答正确';
    if (this.item.verdict === 'partial') return '部分正确 · 计半分';
    if (this.item.verdict === 'self') return '请对照参考答案自评';
    if (!answered(this.item)) return '未作答 · 计错';
    return objective(this.q) && !this.reviewing ? '回答错误  ·  正确答案 ' + this.q.answer.join('、') : '回答错误';
  }

  private input(value: string, slot: number = -1): void {
    if (!this.active || this.revealed()) return;
    const a = copy(this.item);
    if (slot >= 0) a.blanks[slot] = value;
    else a.text = value;
    this.edit(a, true);
  }

  private reveal(): void {
    if (!this.active || this.revealed()) return;
    this.getUIContext().getFocusController().clearFocus();
    const a = copy(this.item);
    if (!answered(a)) a.assisted = true;
    markChecked(this.q, a);
    this.edit(a, false);
  }

  private rate(mark: string): void {
    try {
      const a = copy(this.item);
      if (a.self === mark) return;
      rateAnswer(this.q, a, mark);
      this.edit(a, false);
    } catch (e) { this.ws.fail(e as Error); }
  }

  private flag(): void {
    this.getUIContext().showAlertDialog({title: '排除疑似错题？', message: '将停止在新练习中抽取这道题。已有作答保留，可在题库中修订并重新核验。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '排除', action: () => {
        this.ws.commit((s: Space) => {
          if (!s.excluded.includes(this.q.key)) s.excluded.push(this.q.key);
        }, '已从新练习中排除');
      }}
    });
  }

  @Builder
  Option(value: string, i: number) {
    Row({space: 12}) {
      Text(String.fromCharCode(65 + i)).width(this.portrait ? 38 : 32).height(this.portrait ? 38 : 32)
        .borderRadius(this.portrait ? 19 : 10)
        .textAlign(TextAlign.Center).fontSize(this.portrait ? 18 : 16).fontWeight(FontWeight.Medium)
        .backgroundColor(this.responseState(i) === 'idle' ? (this.portrait ? panel(this.dark) : layer(this.dark)) : this.tone(this.responseState(i)))
        .fontColor(this.responseState(i) === 'idle' ? dim(this.dark) : canvas(this.dark))
      ReviewText({content: value, dark: this.dark, textSize: this.portrait ? 22 : 17, selectable: this.revealed()}).layoutWeight(1)
        .priorityGesture(TapGesture().onAction(() => { if (this.active && !this.revealed()) this.pick(i); }))
      if (this.responseState(i) === 'right' || this.responseState(i) === 'wrong') {
        Text(this.responseState(i) === 'right' ? '✓' : '✕').fontColor(this.tone(this.responseState(i)))
          .fontSize(20).fontWeight(FontWeight.Bold).transition(this.arrival(4, 150))
      }
    }.width('100%').padding(this.portrait ? 22 : 14).borderRadius(this.portrait ? 20 : 15)
      .backgroundColor(this.fillColor(this.responseState(i)))
      .border({width: 1, color: this.responseState(i) === 'idle' ? edge(this.dark) : this.tone(this.responseState(i))})
      .animation({duration: this.ws.prefs.motion ? 145 : 0, curve: Curve.EaseOut})
      .clickEffect(this.press())
      .accessibilityGroup(true).accessibilityText(String.fromCharCode(65 + i) + ' ' + value +
        (this.item.picked.includes(i) ? ' 已选' : '') +
        (this.responseState(i) === 'right' ? ' 正确答案' : this.responseState(i) === 'wrong' ? ' 选择错误' : ''))
      .id('option-' + i + '-' + this.responseState(i))
      .onClick(() => { if (this.active && !this.revealed()) this.pick(i); })
  }

  @Builder
  Written() {
    if (this.item.ink) {
      Image(this.dark && this.inkDark ? this.inkDark : this.item.ink)
        .width('100%').height(this.portrait ? 378 : this.wide ? 258 : 210).objectFit(ImageFit.Contain).padding(10)
        .backgroundColor(this.dark && this.inkDark ? '#252B2C' : Color.White)
        .border({width: 1, color: edge(this.dark), radius: 16}).draggable(false).accessibilityText('本题手写答案')
        .onClick(() => { if (!this.revealed()) this.write(); })
    }
    if (!this.revealed()) {
      TextArea({text: this.item.text, placeholder: this.item.ink ? '补充文字答案（可选）' :
        this.wide ? '输入答案，或用手写笔轻触此处开始书写' : '写下你的答案'})
        .id('short-answer').maxLength(6000).height(this.item.ink ? 70 : this.portrait ? 428 : this.wide ? (this.compactHeight ? 208 : 278) : 160)
        .fontSize(17).fontColor(ink(this.dark)).placeholderColor(dim(this.dark)).caretColor(accent(this.dark))
        .padding(16).backgroundColor(this.wide ? layer(this.dark) : panel(this.dark)).borderRadius(18)
        .onChange((value: string) => this.input(value))
        .onTouchIntercept((event: TouchEvent) => event.sourceTool === SourceTool.Pen ? HitTestMode.Block : HitTestMode.Default)
        .onTouch((event: TouchEvent) => {
          if (event.sourceTool !== SourceTool.Pen) return;
          event.stopPropagation();
          if (event.type === TouchType.Down) this.write();
        })
      Action({label: this.item.ink ? '继续手写' : '手写作答', compact: true, kind: 'soft', dark: this.dark, onTap: this.write})
    } else if (this.item.text) {
      LineText({text: '我的作答', dark: this.dark})
      ReviewText({content: this.item.text, dark: this.dark, textSize: 16})
    }
  }

  @Builder
  Feedback() {
    Column({space: 12}) {
      if (this.mode !== '背题') {
        Text(this.label()).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.tone(this.item.verdict))
          .transition(this.arrival(6, 160))
          .padding({top: 7, bottom: 7, left: 10, right: 10}).backgroundColor(this.fillColor(this.item.verdict)).borderRadius(10)
        if (objective(this.q) && this.reviewing) {
          LineText({text: '我的答案　' + (answerText(this.item) || '未作答'), dark: this.dark})
        }
      }
      if (!this.referenceOnSide && (!objective(this.q) || this.reviewing || this.mode === '背题')) {
        QuizReference({q: this.q, dark: this.dark, withAnalysis: false})
      }
      if (this.mode !== '背题' && needsSelf(this.q) && answered(this.item)) {
        Choice({options: ['正确', '部分正确', '错误'], selected: this.item.self, dark: this.dark,
          select: (mark: string) => this.rate(mark)})
        LineText({text: numericRule(this.q) && this.item.text.trim() ?
          '已按数值规则判定，可在此更正。' : '自评单独记录，未自评时不计入成绩。', dark: this.dark, scaleVp: 13})
      }
      if (this.q.analysis && !this.referenceOnSide) {
        LineText({text: '解析', dark: this.dark, tone: 'accent', scaleVp: 15})
        ReviewText({content: this.q.analysis, dark: this.dark, textSize: 16})
      }
      if (this.q.citation) {
        Text(cite(this.ws.space, this.q.citation)).fontSize(14).fontColor(accent(this.dark)).onClick(() => {
          if (!this.leave()) return;
          this.ws.go('阅读资料', chunkOf(this.ws.space, this.q.citation)?.source || '', this.q.citation, false, this.q.sourceOffset || 0);
        })
      }
      if (this.q.support) {
        Text('补充依据 · ' + cite(this.ws.space, this.q.support.id)).fontSize(14).fontColor(accent(this.dark))
          .onClick(() => {
            if (!this.q.support || !this.leave()) return;
            this.ws.go('阅读资料', chunkOf(this.ws.space, this.q.support.id)?.source || '', this.q.support.id, false, this.q.support.offset);
          })
      }
      if (this.reviewing && this.active && this.mode !== '背题' &&
        (this.item.verdict === 'wrong' || this.item.verdict === 'partial')) {
        ErrorReviewPanel({ws: this.ws, q: this.q, item: this.item, dark: this.dark, beforeLeave: this.leave,
          saveReason: (reason: string) => {
            const a = copy(this.item);
            a.reason = reason;
            this.edit(a, false);
          }})
      } else if (!this.reviewing && (this.item.verdict === 'wrong' || this.item.verdict === 'partial')) {
        Action({label: this.item.reason ? '错因 · ' + this.item.reason : '记录错因', compact: true,
          kind: 'neutral', dark: this.dark, onTap: () => { this.reasonOpen = !this.reasonOpen; }})
        if (this.reasonOpen) {
          Choice({options: ERROR_REASONS, selected: this.item.reason, dark: this.dark, select: (x: string) => {
            const a = copy(this.item);
            a.reason = a.reason === x ? '' : x;
            this.edit(a, false);
            this.reasonOpen = false;
          }})
        }
      }
      if (this.item.advice) {
        LineText({text: 'AI 建议 · 仅供参考', dark: this.dark, tone: 'warn'})
        ReviewText({content: this.item.advice, dark: this.dark})
      }
      Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
        Action({label: needsSelf(this.q) && answered(this.item) && this.mode !== '背题' ? 'AI 评阅' : 'AI 讲解', dark: this.dark, compact: true, kind: 'soft',
          onTap: () => this.consult(needsSelf(this.q) && answered(this.item) && this.mode !== '背题' ? '评阅作答' : '答后讲解')})
        Action({label: '记笔记', dark: this.dark, compact: true, kind: 'neutral', onTap: () => {
          if (!this.leave()) return;
          const note = newNote(this.q.topics[0] || '', this.q.citation, this.q.key);
          if (this.q.sourceOffset) note.sourceOffset = this.q.sourceOffset;
          this.ws.pendingNote = note;
          this.ws.go('编辑笔记');
        }})
        Action({label: '报错', dark: this.dark, compact: true, kind: 'text', onTap: () => this.flag()})
      }
    }.padding(this.portrait ? 22 : 16).width('100%').alignItems(HorizontalAlign.Start)
      .backgroundColor(this.portrait && this.mode === '背题' ? pale(this.dark) :
        this.wide ? layer(this.dark) : panel(this.dark)).borderRadius(18)
      .transition(this.arrival(6, 160))
  }

  @Builder
  QuestionHeader() {
    Row({space: 10}) {
      if (!this.wide || this.q.type !== 'short') {
        Button(this.favorite ? '★  取消收藏' : '☆  收藏本题', {type: ButtonType.Normal})
          .height(this.portrait ? 44 : 36).borderRadius(18).fontSize(14)
          .padding({left: 16, right: 16}).id('favorite')
          .backgroundColor(this.favorite ? pale(this.dark) : layer(this.dark)).fontColor(accent(this.dark))
          .animation({duration: this.ws.prefs.motion ? 145 : 0, curve: Curve.EaseOut})
          .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(this.star)
      }
      Text(this.q.origin + ' · v' + this.q.revision +
        (this.q.topics.length && this.ws.hasPlan() ? ' · ' + topicTitle(this.ws.space, this.q.topics[0]) : ''))
        .layoutWeight(1).fontSize(13).fontColor(dim(this.dark)).maxLines(1)
        .textOverflow({overflow: TextOverflow.Ellipsis}).textAlign(this.wide && this.q.type === 'short' ? TextAlign.Start : TextAlign.End)
    }.width('100%')
    if (this.item.assisted && !this.revealed()) {
      Text('本题已看过答案或提示，单独记录掌握情况。').fontSize(14).fontColor(warn(this.dark))
    }
  }

  @Builder
  PracticeTools() {
    if (!objective(this.q) && answered(this.item)) {
      Row({space: 10}) {
        Action({label: needsSelf(this.q) && !numericRule(this.q) ? '核对答案并自评' : '核对答案', kind: 'soft', dark: this.dark, tag: 'check-answer',
          onTap: () => this.reveal()}).layoutWeight(1)
        if (needsSelf(this.q)) {
          Action({label: 'AI 审查', kind: 'neutral', dark: this.dark, tag: 'review-answer',
            onTap: () => this.requestReview()})
        }
      }.width('100%')
    }
    Row({space: 10}) {
      Action({label: '只要提示', compact: true, kind: 'text', dark: this.dark, onTap: () => this.consult('只给提示')})
      if (objective(this.q) || !answered(this.item)) {
        Action({label: answered(this.item) ? '提交本题' : '查看答案', compact: true, kind: 'text', dark: this.dark,
          onTap: () => this.reveal()})
      }
    }.width('100%')
  }

  build() {
    Column({space: this.portrait ? 22 : 12}) {
      this.QuestionHeader()
      if (this.q.type === 'fill') {
        PaperFill({q: this.q, item: this.item, dark: this.dark, wide: this.wide, portrait: this.portrait,
          revealed: this.revealed(), reciting: this.mode === '背题' && this.active, input: (s: string, i: number) => this.input(s, i)})
      } else if (this.q.stemImages?.length) {
        IllustratedStem({question: this.q, dark: this.dark, textSize: this.portrait ? 28 : 21}).margin({top: 8, bottom: 8})
      } else {
        ReviewText({content: displayStem(this.q), dark: this.dark, textSize: this.portrait ? 28 : 21, medium: true})
          .width('100%').margin({top: 8, bottom: 8})
      }
      if (writtenGuidance(this.q)) {
        LineText({text: writtenGuidance(this.q), dark: this.dark, tone: 'accent'})
      }
      if (objective(this.q)) {
        if (this.instant && this.q.type === 'multiple' && !this.revealed()) {
          LineText({text: this.item.picked.length ? '已选项正确，请继续选择' : '选全正确项或选错任一项时判题', dark: this.dark})
        }
        ForEach(this.q.options, (value: string, i: number) => { this.Option(value, i) },
          (value: string, i: number) => this.q.key + '-' + i)
      } else if (this.q.type === 'short' && (this.mode !== '背题' || (this.active && answered(this.item)))) {
        this.Written()
      }
      if (this.revealed()) {
        this.Feedback()
        if (this.active && this.ws.prefs.comments) {
          PaperNotes({ws: this.ws, dark: this.dark, q: this.q, beforeLeave: this.leave})
        }
      } else if (this.mode === '刷题') {
        this.PracticeTools()
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({top: 8, bottom: 22})
  }
}
