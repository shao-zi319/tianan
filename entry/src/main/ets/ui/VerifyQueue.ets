import { questionReview } from '../domain/Collaboration';
import { Workspace } from '../services/Workspace';
import { Space, Edition, topicTitle, DIFFICULTY } from '../domain/Types';
import { preparation, reviewQueue, verifyEdition, newlyVerified } from '../domain/Preparation';
import { paperOf, currentQuestions } from '../domain/Bank';
import { similarExercise } from '../domain/SimilarStems';
import { brief } from '../domain/Common';
import { cite, chunkOf } from '../domain/Library';
import { questionName } from '../model/Validation';
import { IllustratedStem } from '../pages/IllustratedStem';
import { ReviewText } from '../pages/ReviewText';
import { QuestionReview } from './QuestionReview';
import { Action, Hint, LineText, SectionTitle, ItemRow, accent, panel } from './Controls';

@Component
export struct VerifyQueue {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private rows: Edition[] = [];
  @State private cursor: number = 0;
  @State private comparison: string = '';
  @State private previous: string = '';
  @State private checking: boolean = false;
  @State private busy: boolean = false;
  @State private remaining: number = 0;
  @State private ready: Edition[] = [];
  private accepted: string[] = [];
  private lastTap: number = 0;

  aboutToAppear(): void {
    this.load(this.ws.router.detail);
  }

  private compare(): void {
    const q = this.rows[this.cursor];
    const match = q?.origin.startsWith('AI ') ? similarExercise(q, currentQuestions(this.ws.space), this.ws.space.excluded) : undefined;
    this.comparison = match ? '有一道相似题 · ' + paperOf(this.ws.space, match.paper).name +
      (match.verified ? '（可练习）' : '（待核验）') + '\n' + brief(match.stem, 140) +
      '\n请对比条件和问法，有训练价值的变式可以保留。' : '';
  }

  private load(focus: string = ''): void {
    this.rows = reviewQueue(this.ws.space, this.ws.router.id);
    if (focus) this.cursor = Math.max(0, this.rows.findIndex((q: Edition) => q.key === focus));
    if (this.cursor >= this.rows.length) this.cursor = 0;
    this.compare();
    if (!this.rows.length) {
      this.remaining = preparation(this.ws.space).gap;
      this.ready = newlyVerified(this.ws.space, this.accepted);
    }
  }

  private approve(q: Edition): void {
    const mark = questionReview(this.ws.space, q.key);
    if (!mark || mark.status !== '答案分歧') { this.decide(q, true); return; }
    this.getUIContext().showAlertDialog({
      title: '答案不一致，已核对原题吗？',
      message: '原答案为 ' + q.answer.join('、') + '，' + mark.model + ' 独立作答为 ' + mark.answer +
        '。确认原答案无误后再加入练习。如需改正，请返回并点「修改」。',
      primaryButton: {value: '返回核对', action: () => {}},
      secondaryButton: {value: '保留原答案', action: () => this.decide(q, true)}
    });
  }

  private decide(q: Edition, pass: boolean): void {
    const now = Date.now();
    if (this.busy || now - this.lastTap < 500 || q.key !== this.rows[this.cursor]?.key) return;
    this.lastTap = now;
    this.busy = true;
    let approved = '';
    if (this.ws.commit((s: Space) => { approved = verifyEdition(s, q.key, pass); }, pass ? '已加入练习题库' : '已移入「已排除」')) {
      if (approved) this.accepted.push(approved);
      this.previous = pass ? '' : q.key;
      this.load();
      this.ws.jump();
    }
    this.busy = false;
  }

  private undo(): void {
    if (this.previous && this.ws.commit((s: Space) => {
      s.excluded = s.excluded.filter((id: string) => id !== this.previous);
    })) {
      this.load(this.previous);
      this.previous = '';
      this.ws.jump();
    }
  }

  @Builder
  Content(q: Edition) {
    Column({space: 12}) {
      LineText({text: questionName(q.type) + ' · ' + DIFFICULTY[q.level - 1] + ' · ' + q.origin +
        (q.model ? ' · ' + q.model : ''), tone: 'accent', dark: this.dark})
      IllustratedStem({question: q, dark: this.dark})
      ForEach(q.options, (opt: string, i: number) => {
        ReviewText({content: String.fromCharCode(65 + i) + '　' + opt, dark: this.dark})
      })
      ReviewText({content: '答案　' + (q.answer.join('、') || q.reference || '请人工核对'), tone: accent(this.dark), dark: this.dark})
      if (q.analysis) { ReviewText({content: q.analysis, dark: this.dark}) }
    }.padding(18).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(20)
  }

  private crossCheck(q: Edition): string {
    const mark = questionReview(this.ws.space, q.key);
    if (!mark) return '';
    return mark.model + (mark.same ? ' · 自查' : ' · 复核') + ' · ' + mark.status +
      (mark.answer ? '\n独立作答 · ' + mark.answer : '') + '\n' + mark.reason;
  }

  @Builder
  Evidence(q: Edition) {
    Column({space: 10}) {
      LineText({text: q.topics.length ? q.topics.map((id: string) => topicTitle(this.ws.space, id)).join(' · ') :
        '尚未关联知识点，可在修改中选择', dark: this.dark, tone: 'ink', scaleVp: 17})
      if (q.citation) {
        ItemRow({title: '核对原文', subtitle: cite(this.ws.space, q.citation), dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => {
            const c = chunkOf(this.ws.space, q.citation);
            if (c) { this.ws.remember(q.key); this.ws.go('阅读资料', c.source, c.id, false, q.sourceOffset || 0); }
          }})
        Text(chunkOf(this.ws.space, q.citation)?.text.slice(q.sourceOffset || 0) || '').fontSize(15).lineHeight(23)
          .fontColor(accent(this.dark)).maxLines(5).textOverflow({overflow: TextOverflow.Ellipsis}).width('100%')
      } else {
        LineText({text: '没有关联原文，请核对答案和解析后再通过。', dark: this.dark, tone: 'warn'})
      }
      if (q.support) {
        ItemRow({title: '核对补充依据', subtitle: cite(this.ws.space, q.support.id), tag: 'verify-support',
          dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => {
            if (!q.support) return;
            const c = chunkOf(this.ws.space, q.support.id);
            if (c) { this.ws.remember(q.key); this.ws.go('阅读资料', c.source, c.id, false, q.support.offset); }
          }})
      }
      if (this.crossCheck(q)) {
        Hint({text: this.crossCheck(q), dark: this.dark,
          warning: questionReview(this.ws.space, q.key)?.status !== '答案一致'})
      }
      if (this.comparison) {
        Hint({text: this.comparison, dark: this.dark})
      }
      if (q.example) {
        LineText({text: '变式依据 · ' + (this.ws.space.questions.find((item: Edition) => item.key === q.example)?.stem || '原题已失效'),
          dark: this.dark})
      }
      QuestionReview({ws: this.ws, question: q, previous: q, dark: this.dark, opened: (v: boolean) => { this.checking = v; }})
      if (!this.checking) {
        Action({label: questionReview(this.ws.space, q.key)?.status === '答案分歧' ? '已核对分歧，确认答案' :
          this.rows.length > 1 ? '通过并看下一题' : '通过并完成核验', tag: 'verify-yes',
          dark: this.dark, onTap: () => this.approve(q)})
        Row({space: 10}) {
          Action({label: '修改', tag: 'verify-edit', kind: 'soft', dark: this.dark, onTap: () => {
            this.ws.remember(q.key);
            this.ws.go('编辑题目', q.paper, q.key);
          }}).layoutWeight(1)
          if (this.rows.length > 1) {
            Action({label: '稍后看', tag: 'verify-skip', kind: 'neutral', dark: this.dark, onTap: () => {
              this.cursor = (this.cursor + 1) % this.rows.length;
              this.compare();
              this.ws.jump();
            }}).layoutWeight(1)
          }
          Action({label: '排除', tag: 'verify-no', kind: 'neutral', dark: this.dark, onTap: () => this.decide(q, false)}).layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({space: 14}) {
      if (this.previous && !this.checking) {
        SectionTitle({title: '已排除上一题', dark: this.dark, action: '撤销', onAction: () => this.undo()})
      }
      if (this.rows.length) {
        ForEach(this.rows.slice(this.cursor, this.cursor + 1), (q: Edition) => {
          Column({space: 13}) {
            SectionTitle({title: '待核验 · ' + this.rows.length + ' 题', dark: this.dark})
            LineText({text: paperOf(this.ws.space, q.paper).name, dark: this.dark})
            if (this.wide) {
              Row({space: 18}) {
                Column() { this.Content(q) }.layoutWeight(11)
                Column() { this.Evidence(q) }.layoutWeight(9)
              }.width('100%').alignItems(VerticalAlign.Top)
            } else {
              this.Content(q)
              this.Evidence(q)
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
            .transition(this.ws.prefs.motion ? TransitionEffect.opacity(0).combine(TransitionEffect.translate({x: 12}))
              .animation({duration: 180, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
        }, (q: Edition) => q.key)
      } else {
        SectionTitle({title: '本轮核验结束', dark: this.dark})
        LineText({text: this.remaining ? '按当前计划，还缺 ' + this.remaining + ' 道可练习的题。' : '已通过的题目可以用于刷题和复习。', dark: this.dark})
        if (this.ready.length) {
          LineText({text: '本轮通过 ' + this.accepted.length + ' 题。刚看过答案，本次练习计为辅助作答，稍后再独立复习。', dark: this.dark})
          Action({label: '练习刚通过的' + (this.accepted.length > 10 ? '前 ' : ' ') + this.ready.length + ' 题',
            tag: 'verify-practice', dark: this.dark,
            onTap: () => this.ws.start(this.ready, '核验后练习', '刷题', '', 0, true, true)})
        }
        Action({label: '回到今日计划', tag: 'verify-plan', kind: this.ready.length ? 'soft' : 'primary', dark: this.dark, onTap: () => this.ws.go('计划')})
        if (this.ws.router.id) {
          Action({label: '查看这套题', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('题库详情', this.ws.router.id, '', true)})
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
