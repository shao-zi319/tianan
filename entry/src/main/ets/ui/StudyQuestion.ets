import { Workspace } from '../services/Workspace';
import { ResponseItem, Edition, Space, DIFFICULTY, REASONS, newNote, topicTitle } from '../domain/Types';
import { copy } from '../domain/Common';
import { cite, chunkOf } from '../domain/Library';
import { answered, answerText, needsSelf, markChecked, rateAnswer } from '../domain/Practice';
import { objective } from '../model/Quiz';
import { optionState, fillParts, fillState } from '../model/Feedback';
import { questionName } from '../model/Validation';
import { IllustratedStem } from '../pages/IllustratedStem';
import { ReviewText } from '../pages/ReviewText';
import { Action, Chip, Choice, SectionTitle, Hint, LineText, Icon, ink, dim, accent, pale, canvas,
  edge, layer, panel, danger, rose, warn, sand } from './Controls';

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
  @State private reasonOpen: boolean = false;
  pick: (i: number) => void = () => {};
  edit: (a: ResponseItem, typing: boolean) => void = () => {};
  star: () => void = () => {};
  write: () => void = () => {};
  consult: (kind: string) => void = () => {};
  leave: () => void = () => {};

  private revealed(): boolean { return this.item.checked || this.mode === '背题' || this.reviewing; }

  private responseState(i: number): string {
    if (this.revealed()) {
      if (this.q.answer.includes(String.fromCharCode(65 + i))) return 'right';
      return this.item.picked.includes(i) ? 'wrong' : 'idle';
    }
    return optionState(this.q, this.item.picked, i, this.instant, false);
  }

  private tone(state: string): string {
    if (state === 'wrong') return danger(this.dark);
    if (state === 'partial' || state === 'self') return warn(this.dark);
    if (state === 'right' || state === 'selected') return accent(this.dark);
    return dim(this.dark);
  }

  private fillColor(state: string): string {
    if (state === 'wrong') return rose(this.dark);
    if (state === 'right' || state === 'selected') return pale(this.dark);
    if (state === 'partial' || state === 'self') return sand(this.dark);
    return panel(this.dark);
  }

  private label(): string {
    if (this.item.verdict === 'right') return this.item.assisted ? '提示后答对' : '回答正确';
    if (this.item.verdict === 'partial') return '部分正确 · 计半分';
    if (this.item.verdict === 'self') return '请对照参考答案自评';
    return answered(this.item) ? '回答错误' : '未作答 · 计错';
  }

  private blank(slot: number): string {
    if (this.q.answerSource === 'student_reference') return 'idle';
    return fillState(this.item.blanks[slot], fillParts(this.q)[2 * slot + 1] || '', this.item.checked);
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
      Text(String.fromCharCode(65 + i)).width(33).height(33).borderRadius(11)
        .textAlign(TextAlign.Center).fontSize(16).fontWeight(FontWeight.Medium)
        .backgroundColor(this.responseState(i) === 'idle' ? layer(this.dark) : this.tone(this.responseState(i)))
        .fontColor(this.responseState(i) === 'idle' ? dim(this.dark) : canvas(this.dark))
      ReviewText({content: value, dark: this.dark, textSize: this.wide ? 18 : 17, selectable: this.revealed()}).layoutWeight(1)
        .hitTestBehavior(HitTestMode.None)
      if (this.responseState(i) === 'right' || this.responseState(i) === 'wrong') {
        Text(this.responseState(i) === 'right' ? '✓' : '✕').fontColor(this.tone(this.responseState(i)))
          .fontSize(20).fontWeight(FontWeight.Bold)
      }
    }.width('100%').padding(this.wide ? 16 : 13).borderRadius(15)
      .backgroundColor(this.fillColor(this.responseState(i)))
      .border({width: 1, color: this.responseState(i) === 'idle' ? edge(this.dark) : this.tone(this.responseState(i))})
      .animation({duration: this.ws.prefs.motion ? 145 : 0, curve: Curve.EaseOut})
      .accessibilityGroup(true).accessibilityText(String.fromCharCode(65 + i) + ' ' + value +
        (this.item.picked.includes(i) ? ' 已选' : ''))
      .id('option-' + i + '-' + this.responseState(i))
      .onClick(() => { if (this.active && !this.revealed()) this.pick(i); })
  }

  @Builder
  Written() {
    if (this.item.ink) {
      Image(this.item.ink).width('100%').height(this.wide ? 230 : 165).objectFit(ImageFit.Contain)
        .backgroundColor(Color.White).borderRadius(16).draggable(false).accessibilityText('本题手写答案')
    }
    if (this.q.type === 'fill') {
      ForEach(this.item.blanks, (value: string, i: number) => {
        Row({space: 10}) {
          Text('第 ' + (i + 1) + ' 空').fontSize(15).fontColor(dim(this.dark))
          TextInput({text: this.item.blanks[i], placeholder: '填写答案'}).layoutWeight(1).height(49)
            .fontColor(this.revealed() ? this.tone(this.blank(i)) : ink(this.dark)).caretColor(accent(this.dark))
            .backgroundColor(this.fillColor(this.blank(i))).border({width: 1, radius: 13, color: edge(this.dark)})
            .maxLength(1000).id('blank-' + i).enabled(!this.revealed())
            .onChange((value: string) => this.input(value, i))
        }.width('100%')
      }, (v: string, i: number) => this.q.key + '-' + i)
    } else if (!this.revealed()) {
      TextArea({text: this.item.text, placeholder: this.item.ink ? '补充文字答案（可选）' :
        this.wide ? '输入答案，或用手写笔轻触此处开始书写' : '写下你的答案'})
        .id('short-answer').maxLength(6000).height(this.item.ink ? 85 : this.wide ? 210 : 140)
        .fontSize(17).fontColor(ink(this.dark)).placeholderColor(dim(this.dark)).caretColor(accent(this.dark))
        .padding(15).backgroundColor(panel(this.dark)).border({width: 1, color: edge(this.dark), radius: 16})
        .onChange((value: string) => this.input(value))
        .onTouchIntercept((event: TouchEvent) => event.sourceTool === SourceTool.Pen ? HitTestMode.Block : HitTestMode.Default)
        .onTouch((event: TouchEvent) => {
          if (event.sourceTool === SourceTool.Pen && event.type === TouchType.Down) this.write();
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
          .padding({top: 7, bottom: 7, left: 10, right: 10}).backgroundColor(this.fillColor(this.item.verdict)).borderRadius(10)
        if (objective(this.q)) {
          LineText({text: '你的答案　' + (answerText(this.item) || '未作答'), dark: this.dark})
        }
      }
      LineText({text: '参考答案', dark: this.dark, tone: 'accent', scaleVp: 15})
      if (objective(this.q)) {
        ForEach(this.q.answer, (key: string) => {
          ReviewText({content: key + '　' + this.q.options[key.charCodeAt(0) - 65], dark: this.dark, textSize: 16})
        })
      } else {
        ReviewText({content: this.q.reference || '未提供', dark: this.dark, textSize: 16})
      }
      if (this.mode !== '背题' && needsSelf(this.q) && answered(this.item)) {
        Choice({options: ['正确', '部分正确', '错误'], selected: this.item.self, dark: this.dark,
          select: (mark: string) => this.rate(mark)})
        LineText({text: '自评单独记录，未自评时不计入成绩。', dark: this.dark, scaleVp: 13})
      }
      if (this.q.analysis) {
        LineText({text: '解析', dark: this.dark, tone: 'accent', scaleVp: 15})
        ReviewText({content: this.q.analysis, dark: this.dark, textSize: 16})
      }
      if (this.q.citation) {
        Text(cite(this.ws.space, this.q.citation)).fontSize(14).fontColor(accent(this.dark)).onClick(() => {
          this.leave();
          this.ws.go('阅读资料', chunkOf(this.ws.space, this.q.citation)?.source || '', this.q.citation);
        })
      }
      if (this.item.verdict === 'wrong' || this.item.verdict === 'partial') {
        Action({label: this.item.reason ? '错因 · ' + this.item.reason : '记录错因', compact: true,
          kind: 'neutral', dark: this.dark, onTap: () => { this.reasonOpen = !this.reasonOpen; }})
        if (this.reasonOpen) {
          Choice({options: REASONS, selected: this.item.reason, dark: this.dark, select: (x: string) => {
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
      Row({space: 10}) {
        Action({label: needsSelf(this.q) && answered(this.item) ? 'AI 评阅' : 'AI 讲解', dark: this.dark, compact: true, kind: 'soft',
          onTap: () => this.consult(needsSelf(this.q) && answered(this.item) ? '评阅作答' : '答后讲解')})
        Action({label: '记笔记', dark: this.dark, compact: true, kind: 'neutral', onTap: () => {
          this.leave();
          this.ws.pendingNote = newNote(this.q.topics[0] || '', this.q.citation, this.q.key);
          this.ws.go('编辑笔记');
        }})
        Action({label: '报错', dark: this.dark, compact: true, kind: 'text', onTap: () => this.flag()})
      }
    }.padding(18).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(17)
  }

  build() {
    Column({space: 13}) {
      Row({space: 9}) {
        Column({space: 4}) {
          Text(questionName(this.q.type) + '题　' + DIFFICULTY[this.q.level - 1]).fontSize(16)
            .fontColor(accent(this.dark)).fontWeight(FontWeight.Bold)
          Text(this.q.origin + ' · v' + this.q.revision + (this.q.topics.length ? ' · ' + topicTitle(this.ws.space, this.q.topics[0]) : ''))
            .fontSize(13).fontColor(dim(this.dark)).maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Row({space: 5}) {
          if (this.favorite) { Text('★').fontSize(23).fontColor(warn(this.dark)) }
          else { Icon({src: $r('app.media.ic_favorite'), color: dim(this.dark), scaleVp: 22}) }
          Text(this.favorite ? '已收藏' : '收藏').fontSize(14).fontColor(this.favorite ? warn(this.dark) : dim(this.dark))
        }.height(44).padding({left: 12, right: 7}).accessibilityGroup(true).id('favorite').onClick(this.star)
      }.width('100%')
      IllustratedStem({question: this.q, dark: this.dark, textSize: this.wide ? 20 : 18}).margin({bottom: 6})
      if (objective(this.q)) {
        if (this.instant && this.q.type === 'multiple' && !this.revealed()) {
          LineText({text: '多选题，选全或选错时即时判定。', dark: this.dark})
        }
        ForEach(this.q.options, (value: string, i: number) => { this.Option(value, i) },
          (value: string, i: number) => this.q.key + '-' + i)
      } else if (this.mode !== '背题') {
        this.Written()
      }
      if (this.revealed()) {
        this.Feedback()
      } else if (this.mode === '刷题') {
        if (!objective(this.q) && answered(this.item)) {
          Action({label: needsSelf(this.q) ? '完成作答，核对自评' : '核对填空', kind: 'soft', dark: this.dark, tag: 'check-answer',
            onTap: () => this.reveal()})
        }
        Row({space: 10}) {
          Action({label: '只要提示', compact: true, kind: 'text', dark: this.dark, onTap: () => this.consult('只给提示')})
          Action({label: answered(this.item) ? '提交本题' : '查看答案', compact: true, kind: 'text', dark: this.dark,
            onTap: () => this.reveal()})
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({top: 9, bottom: 26})
  }
}
