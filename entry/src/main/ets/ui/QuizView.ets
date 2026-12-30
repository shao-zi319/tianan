import { curves } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { ResponseItem, Session, Edition, Space, DIFFICULTY, Paper } from '../domain/Types';
import { copy, pad } from '../domain/Common';
import { sessionOf, choose, recordRating, finish, answered, answerText, toggleFavorite, scoreItems, markChecked } from '../domain/Practice';
import { canChangeMode, visitQuestion, nextMistake, retryRows, taskResult, reviewStart,
  checkBeforeMoving, submissionNote } from '../domain/QuizInteraction';
import { taskMatches } from '../domain/PlanCredit';
import { objective } from '../model/Quiz';
import { writtenLabel } from '../domain/ExtendedQuestion';
import { subjectTitle } from '../domain/LocalCatalog';
import { pointsLabel } from '../model/Feedback';
import { QuizCard } from './QuizCard';
import { QuizReference } from './QuizReference';
import { shoreSurface } from './ShoreSurface';
import { PaperConfirm } from './PaperConfirm';
import { PaperMode } from './PaperMode';
import { editionOf } from '../domain/Bank';
import { InkPad } from '../model/InkPad';
import { ProgressTrack } from './ProgressTrack';
import { StudyQuestion } from './StudyQuestion';
import { Handwriting } from './Handwriting';
import { Action, BackMark, Icon, LineText, ink, dim, panel, canvas, edge, pale, accent, layer, danger, pressEffect } from './Controls';

class QuizPages implements IDataSource {
  private items: Edition[];
  constructor(items: Edition[]) { this.items = items; }
  totalCount(): number { return this.items.length; }
  getData(index: number): Edition { return this.items[index]; }
  registerDataChangeListener(listener: DataChangeListener): void {}
  unregisterDataChangeListener(listener: DataChangeListener): void {}
}

@Component
export struct QuizView {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop @Watch('closeFloatingControls') wide: boolean = false;
  @Prop @Watch('closeFloatingControls') portrait: boolean = false;
  @Prop compact: boolean = false;
  inkFullChange: (full: boolean) => void = () => {};
  @State private mode: string = '';
  @State private instant: boolean = false;
  @State private modeOpen: boolean = false;
  @State private showConfirm: boolean = false;
  @State private leavingPaper: boolean = false;
  @State private progressPage: number = 0;
  @State private scrubOpen: boolean = false;
  @State private inkExpanded: boolean = false;
  @State private inkFull: boolean = false;
  @State private heightVp: number = 680;
  @State private darkInk: string[] = [];
  private inkCardCurve: ICurve = curves.cubicBezierCurve(0.30, 0, 0.20, 1);
  private exitTab: string = '';
  private subject: string = '';
  private fromSubmission: boolean = false;
  private planNotice: string = '';
  @State private questions: Edition[] = [];
  @State private answers: ResponseItem[] = [];
  @State private favorites: string[] = [];
  @State private cursor: number = 0;
  @State private showCard: boolean = false;
  @State private reviewing: boolean = false;
  @State private remaining: number = 0;
  @State private writing: boolean = false;
  @State private fault: boolean = false;
  private pager: SwiperController = new SwiperController();
  private pages: QuizPages = new QuizPages([]);
  private record: Session = {id: '', title: '', mode: '刷题', task: '', items: [], cursor: 0, started: 0,
    finished: 0, instant: true, limit: 0};
  private lastStart: number = 0;
  private carriedMs: Map<number, number> = new Map<number, number>();
  private tick: number = -1;
  private advance: number = -1;
  private delayed: number = -1;
  private leaving: boolean = false;
  private pads: Map<string, InkPad> = new Map<string, InkPad>();
  private pad: InkPad = new InkPad();
  private finishInk: (close: boolean) => void = () => {};

  aboutToAppear(): void {
    this.record = sessionOf(this.ws.space, this.ws.router.id);
    this.reviewing = !!this.record.finished;
    const qs = new Map<string, Edition>();
    this.ws.space.questions.forEach((q: Edition) => qs.set(q.key, q));
    this.questions = this.record.items.map((a: ResponseItem) => qs.get(a.key) || editionOf(this.ws.space, a.key));
    this.pages = new QuizPages(this.questions);
    this.answers = this.record.items.slice();
    this.favorites = this.ws.space.favorites.slice();
    const detail = this.ws.router.detail;
    this.fromSubmission = this.reviewing && (detail.startsWith('result-') || (!detail && this.record.mode !== '背题'));
    const reviewPage = Number(this.fromSubmission ? detail.slice(7) : detail);
    this.cursor = this.reviewing ? Math.max(0, Math.min(this.questions.length - 1, Math.floor(reviewPage) || 0)) : this.record.cursor;
    if (this.reviewing && this.ws.hasPlan()) {
      this.planNotice = taskResult(this.ws.space, this.record);
      if (!this.planNotice && taskMatches(this.ws.space, this.record).length) this.planNotice = '可计入今日计划';
    }
    const paper = this.ws.space.papers.find((p: Paper) => p.id === this.questions[this.cursor]?.paper);
    this.subject = paper && this.questions.every((q: Edition) => q.paper === paper.id) ?
      subjectTitle(paper.chapter, paper.name) : '综合练习';
    this.progressPage = this.cursor;
    this.mode = !this.reviewing && this.ws.router.detail === '背题' ? '背题' : this.record.mode;
    this.instant = this.record.instant;
    this.lastStart = Date.now();
    this.ws.quizNavigate = (tab: string) => this.exit(tab);
    this.ws.backHandler = (): boolean => {
      if (this.showConfirm) { this.showConfirm = false; return true; }
      if (this.modeOpen) { this.modeOpen = false; return true; }
      if (this.writing) { this.finishInk(true); return true; }
      if (this.showCard) { this.showCard = false; return true; }
      this.exit('');
      return true;
    };
    this.ws.flush = () => {
      if (this.writing) this.finishInk(false);
      this.flush();
      this.lastStart = 0;
    };
    this.ws.resume = () => {
      if (this.leaving || this.reviewing) return;
      this.lastStart = Date.now();
      if (this.record.limit > 0) this.countdown();
    };
    if (!this.reviewing && this.record.limit > 0) {
      this.remaining = this.secondsLeft();
      this.tick = setInterval(() => this.countdown(), 1000);
    }
  }

  aboutToDisappear(): void {
    this.leaving = true;
    this.cancelAdvance();
    if (this.delayed >= 0) clearTimeout(this.delayed);
    if (this.tick >= 0) clearInterval(this.tick);
    this.pads.clear();
    if (this.inkFull) this.inkFullChange(false);
  }

  private secondsLeft(): number {
    return Math.max(0, Math.ceil((this.record.started + this.record.limit * 60000 - Date.now()) / 1000));
  }

  private countdown(): void {
    if (this.leaving) return;
    this.remaining = this.secondsLeft();
    if (!this.remaining) {
      if (this.writing) {
        this.finishInk(true);
        if (this.writing) this.finishInk(false);
      }
      this.submit();
    }
  }

  private cancelAdvance(): void {
    if (this.advance >= 0) clearTimeout(this.advance);
    this.advance = -1;
  }

  private closeFloatingControls(): void {
    this.showCard = false;
    this.modeOpen = false;
    this.scrubOpen = false;
    this.cancelAdvance();
  }

  private bumpTime(): void {
    if (this.reviewing || !this.answers.length) return;
    const now = Date.now();
    // Text edits checkpoint every 200 ms. Keep the fractional part per page
    // so that saving often does not round an entire answer down to zero.
    const elapsed = (this.carriedMs.get(this.cursor) || 0) +
      (this.lastStart ? Math.max(0, now - this.lastStart) : 0);
    this.record.items[this.cursor].seconds += Math.floor(elapsed / 1000);
    this.carriedMs.set(this.cursor, elapsed % 1000);
    this.lastStart = now;
  }

  private flush(): boolean {
    this.cancelAdvance();
    if (this.delayed >= 0) clearTimeout(this.delayed);
    this.delayed = -1;
    if (this.leaving) return true;
    this.bumpTime();
    if (!this.reviewing) this.record.cursor = this.cursor;
    this.fault = !this.ws.checkpoint(this.record);
    return !this.fault;
  }

  private change(page: number, updated: ResponseItem, typing: boolean): void {
    if (this.leaving || page !== this.cursor) return;
    if (!this.reviewing && this.record.limit > 0 && !this.secondsLeft() && !this.writing) return;
    this.cancelAdvance();
    if (this.record.items[page].self !== updated.self) {
      this.bumpTime();
      const id = this.record.id;
      const ok = this.ws.commit((s: Space) => recordRating(s, sessionOf(s, id), page, updated.self));
      this.record = sessionOf(this.ws.space, id);
      this.answers = this.record.items.slice();
      this.fault = !ok;
      return;
    }
    const next = this.answers.slice();
    updated.seconds = this.record.items[page].seconds;
    this.record.items[page] = updated;
    next[page] = updated;
    this.answers = next;
    if (typing) {
      if (this.delayed >= 0) clearTimeout(this.delayed);
      this.delayed = setTimeout(() => { this.flush(); }, 200);
    } else this.flush();
  }

  private select(page: number, i: number): void {
    if (page !== this.cursor || this.reviewing || this.answers[page].checked || this.writing || this.mode === '背题' || this.showConfirm) return;
    const a = copy(this.answers[page]);
    choose(this.record, this.questions[page], a, i);
    this.change(page, a, false);
    if (a.checked) this.scheduleNext(page);
  }

  private scheduleNext(page: number): void {
    if (!this.ws.prefs.advance || !this.record.instant || this.fault || page + 1 >= this.questions.length) return;
    this.cancelAdvance();
    this.advance = setTimeout(() => {
      this.advance = -1;
      if (!this.leaving && !this.showConfirm && !this.showCard && this.cursor === page) this.move(page + 1);
    }, this.ws.prefs.delayMs);
  }

  private selectMode(mode: string): void {
    if (!canChangeMode(this.record) || this.writing || this.mode === mode || this.showConfirm) return;
    this.getUIContext().getFocusController().clearFocus();
    this.cancelAdvance();
    this.showCard = false;
    if (!visitQuestion(this.record, this.cursor, mode, this.ws.prefs.instant)) return;
    this.mode = mode;
    this.instant = this.record.instant;
    this.ws.remember(this.mode);
    this.answers = this.record.items.slice();
    this.flush();
  }

  private trackPage(selected: number, page: number, position: number): void {
    if (!this.ws.prefs.motion || (this.mode !== '背题' && (this.reviewing || this.instant)) || page !== selected) return;
    const t = Math.min(1, Math.abs(position));
    const eased = t * t * (3 - 2 * t);
    const current = selected + (position < 0 ? eased : -eased);
    this.progressPage = Math.max(0, Math.min(this.questions.length - 1, current));
  }

  private next(submit: boolean = false): void {
    if (this.writing || this.showConfirm || this.leaving) return;
    this.cancelAdvance();
    this.modeOpen = false;
    this.showCard = false;
    const q = this.questions[this.cursor];
    const a = this.answers[this.cursor];
    if (checkBeforeMoving(this.record, this.mode, q, a)) {
      this.getUIContext().getFocusController().clearFocus();
      const graded = copy(a);
      markChecked(q, graded);
      this.change(this.cursor, graded, false);
      if (submit && !this.fault) this.ws.toast('本题已核对，再点交卷确认提交。');
      else if (!submit) this.scheduleNext(this.cursor);
      return;
    }
    if (!submit && this.cursor + 1 < this.questions.length) this.move(this.cursor + 1);
    else this.confirm();
  }

  private move(page: number, animate: boolean = true): void {
    if (this.leaving || this.writing || page < 0 || page >= this.questions.length) return;
    this.showCard = false;
    this.modeOpen = false;
    if (this.cursor === page) return;
    this.getUIContext().getFocusController().clearFocus();
    this.cancelAdvance();
    if (!animate || !this.ws.prefs.motion) this.progressPage = page;
    this.pager.changeIndex(page, animate && this.ws.prefs.motion);
  }

  private onPage(page: number): void {
    if (this.cursor === page || this.writing || this.leaving || page < 0 || page >= this.questions.length) return;
    this.bumpTime();
    this.cursor = page;
    if (this.reviewing) this.ws.remember((this.fromSubmission ? 'result-' : '') + page);
    if (!this.reviewing && visitQuestion(this.record, page, this.mode, this.ws.prefs.instant)) {
      this.answers = this.record.items.slice();
      this.flush();
    }
    this.modeOpen = false;
    if (!this.ws.prefs.motion) this.progressPage = page;
  }

  private favorite(page: number): void {
    if (page !== this.cursor) return;
    toggleFavorite(this.ws.space, this.questions[page]);
    this.favorites = this.ws.space.favorites.slice();
    this.flush();
  }

  private write(page: number): void {
    if (this.reviewing || this.writing || page !== this.cursor || this.answers[page].checked) return;
    this.getUIContext().getFocusController().clearFocus();
    this.cancelAdvance();
    this.pad = this.pads.get(this.questions[page].key) || new InkPad();
    this.showInk(true);
  }

  private showInk(open: boolean): void {
    this.showCard = false;
    this.modeOpen = false;
    this.writing = open;
    if (this.inkFull) {
      this.inkFull = false;
      this.inkFullChange(false);
    }
    if (!this.ws.prefs.motion || !this.wide) this.inkExpanded = open;
    else {
      this.getUIContext().animateTo({duration: 360, curve: this.inkCardCurve}, () => { this.inkExpanded = open; });
    }
  }

  private saveInk(value: string, close: boolean, dark: string): void {
    const a = copy(this.answers[this.cursor]);
    if (value !== a.ink) {
      a.ink = value;
      this.change(this.cursor, a, false);
    }
    if (close) {
      if (value) this.pads.set(a.key, this.pad);
      else this.pads.delete(a.key);
      this.darkInk[this.cursor] = dark;
      this.showInk(false);
    }
  }

  private consult(page: number, kind: string): void {
    if (page !== this.cursor || !this.flush()) return;
    const q = this.questions[page];
    this.ws.tutorAnswer = answerText(this.answers[page]);
    this.ws.tutorSession = this.record.id;
    this.ws.tutor(kind, q.topics[0] || '', q.citation, q.key);
  }

  private requestReview(page: number): void {
    if (this.writing) this.finishInk(true);
    if (this.writing || this.leaving || this.fault || this.mode !== '刷题' || page !== this.cursor ||
      this.answers[page].checked || !answered(this.answers[page])) return;
    this.getUIContext().showAlertDialog({title: '提交本题并评阅？',
      message: '提交后将锁定作答。下一步可预览发送内容，并选择是否附上手写图片。',
      primaryButton: {value: '继续作答', action: () => {}},
      secondaryButton: {value: '提交本题', action: () => {
        if (this.leaving || page !== this.cursor || this.answers[page].checked) return;
        const graded = copy(this.answers[page]);
        markChecked(this.questions[page], graded);
        this.change(page, graded, false);
        if (!this.fault) this.consult(page, '评阅作答');
      }}
    });
  }

  private turnFromInk(previous: boolean): void {
    if (!this.writing) return;
    this.finishInk(true);
    if (this.writing || this.fault) return;
    if (previous) this.move(this.cursor - 1);
    else this.next();
  }

  private exit(tab: string): void {
    if (this.leaving || this.showConfirm) return;
    if (this.writing) {
      this.finishInk(true);
      if (this.writing) return;
    }
    this.exitTab = tab;
    if (this.reviewing) { this.leave(); return; }
    this.getUIContext().getFocusController().clearFocus();
    if (!this.flush()) return;
    this.leavingPaper = true;
    this.showConfirm = true;
  }

  private leave(): void {
    if (this.leaving || !this.flush()) return;
    this.leaving = true;
    // Settings belongs outside the quiz. Do not leave an editable copy on the back stack.
    if (this.exitTab) this.ws.go(this.exitTab, '', '', this.exitTab === '设置');
    else if (this.fromSubmission) this.ws.go('学习复盘', this.record.id, '', true);
    else this.ws.pop();
  }

  private retry(): void {
    const rows = retryRows(this.ws.space, this.record, false);
    if (!rows.length) { this.ws.toast('原卷题目已归档、修订或排除，可在题库重新组卷。'); return; }
    if (rows.length < this.questions.length) this.ws.toast('仅重练原卷中仍可用的 ' + rows.length + ' 题。');
    this.ws.start(rows, this.record.title, '刷题', '', 0, true);
  }

  private confirm(): void {
    if (this.leaving || this.showConfirm || this.writing) return;
    this.modeOpen = false;
    this.showCard = false;
    if (this.reviewing) { this.exit(''); return; }
    if (this.record.mode === '背题') { this.submit(); return; }
    if (this.mode === '背题') { this.selectMode('刷题'); return; }
    this.getUIContext().getFocusController().clearFocus();
    this.cancelAdvance();
    this.leavingPaper = false;
    this.showConfirm = true;
  }

  private submit(): void {
    this.showConfirm = false;
    if (this.leaving || this.reviewing || !this.flush()) return;
    const id = this.record.id;
    const recite = this.record.mode === '背题';
    if (this.ws.commit((s: Space) => finish(s, sessionOf(s, id)))) {
      this.leaving = true;
      if (this.tick >= 0) clearInterval(this.tick);
      if (recite) { this.ws.toast('已完成背题，不计入成绩。'); this.ws.pop(); }
      else if (this.wide) this.ws.go('复盘', id, 'result-' + reviewStart(sessionOf(this.ws.space, id).items), true);
      else this.ws.go('学习复盘', id, '', true);
    } else {
      this.record = sessionOf(this.ws.space, id);
      this.answers = this.record.items.slice();
    }
  }

  private side(): boolean { return this.wide && !this.portrait; }
  private referenceOnSide(q: Edition): boolean {
    return this.side() && this.heightVp >= 630 && this.mode === '背题' && objective(q);
  }

  private landscapePhone(): boolean { return !this.wide && this.heightVp < 465; }
  private modeLabel(): string {
    if (this.reviewing) return '返回复盘';
    if (this.mode === '背题') return this.record.mode === '背题' ? '完成背题' : '返回刷题';
    return '交卷';
  }

  private timerText(): string {
    return !this.reviewing && this.record.limit ? pad(Math.floor(this.remaining / 60)) + ':' + pad(this.remaining % 60) : '';
  }

  private questionType(): string {
    const q = this.questions[this.cursor];
    return writtenLabel(q) + '题  ·  ' + DIFFICULTY[q.level - 1];
  }

  private toggleCard(): void {
    this.cancelAdvance();
    this.modeOpen = false;
    this.getUIContext().getFocusController().clearFocus();
    if (this.ws.prefs.motion && this.portrait) {
      this.getUIContext().animateTo({duration: 230, curve: Curve.EaseInOut}, () => { this.showCard = !this.showCard; });
    } else this.showCard = !this.showCard;
  }

  @Builder
  Timer() {
    if (this.timerText()) {
      Text(this.timerText()).fontSize(16).fontWeight(FontWeight.Bold)
        .fontColor(this.remaining < 120 ? danger(this.dark) : accent(this.dark))
    }
  }

  @Builder
  Header() {
    Row({space: this.wide ? 14 : 8}) {
      Stack() {
        BackMark({color: ink(this.dark)})
      }.width(44).height(44).borderRadius(14).backgroundColor(panel(this.dark)).id('quiz-back')
        .clickEffect(pressEffect(this.ws.prefs.motion)).accessibilityText('返回').onClick(() => { this.ws.back(); })
      if (this.wide) {
        Column({space: 4}) {
          Text(this.reviewing ? '练习复盘' : this.subject)
            .fontSize(26).maxFontScale(1.25).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
            .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
          Text((this.planNotice ? this.planNotice + ' · ' : '') + this.record.title)
            .fontSize(14).fontColor(this.planNotice ? accent(this.dark) : dim(this.dark)).maxLines(1)
            .textOverflow({overflow: TextOverflow.Ellipsis}).id('tablet-quiz-title')
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (canChangeMode(this.record)) {
          this.Mode()
        } else if (!this.reviewing) {
          Text(this.mode).fontSize(16).fontColor(accent(this.dark))
        }
      } else if (this.reviewing) {
        Text('练习复盘').fontSize(24).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
          .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis}).layoutWeight(1)
      } else {
        Flex({alignItems: ItemAlign.Center}) {
          Text(this.subject).fontSize(18).maxFontScale(1.16).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
            .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis}).flexShrink(1)
          Text(' · ').fontSize(18).fontColor(ink(this.dark)).flexShrink(0)
          if (canChangeMode(this.record)) {
            this.Mode()
          } else {
            Text(this.mode).fontSize(16).fontColor(accent(this.dark)).flexShrink(0)
          }
        }.layoutWeight(1).height(48)
      }
      this.Timer()
      if (!this.wide && this.showCard) {
        Button('收起', {type: ButtonType.Normal}).height(44).borderRadius(14).fontSize(15)
          .padding({left: 10, right: 10}).fontColor(accent(this.dark)).backgroundColor(panel(this.dark)).id('close-card')
          .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.toggleCard())
      }
      if (this.reviewing && this.wide) {
        if (this.mode !== '背题') {
          Button(this.planNotice ? '计划与汇总' : '本卷汇总', {type: ButtonType.Normal}).fontColor(accent(this.dark))
            .attributeModifier(shoreSurface(this.dark, this.ws.prefs.motion, true, !!this.planNotice))
            .height(46).borderRadius(14).id('review-summary').clickEffect(pressEffect(this.ws.prefs.motion))
            .onClick(() => this.exit(''))
        }
        Button('再练一次', {type: ButtonType.Normal}).fontColor(accent(this.dark))
          .attributeModifier(shoreSurface(this.dark, this.ws.prefs.motion, true, true))
          .height(46).borderRadius(14).id('repeat-paper').clickEffect(pressEffect(this.ws.prefs.motion))
          .onClick(() => this.retry())
        Button('返回题库', {type: ButtonType.Normal}).backgroundColor(ink(this.dark)).fontColor(canvas(this.dark))
          .height(46).borderRadius(14).clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.exit('题库'))
      } else if (!this.reviewing && (this.wide || this.mode !== '背题')) {
        Button(this.modeLabel(), {type: ButtonType.Normal}).height(this.wide ? 46 : 44).borderRadius(14)
          .padding({left: this.wide ? 20 : 16, right: this.wide ? 20 : 16}).fontSize(this.wide ? 16 : 15)
          .fontColor(accent(this.dark)).backgroundColor(pale(this.dark))
          .attributeModifier(this.wide ? shoreSurface(this.dark, this.ws.prefs.motion, true, true) : undefined)
          .clickEffect(pressEffect(this.ws.prefs.motion)).id('submit-grid').onClick(() => this.next(true))
      }
    }.width('100%').height(this.wide ? 60 : this.landscapePhone() ? 48 : 58)
  }

  @Builder
  Mode() {
    PaperMode({current: this.mode, wide: this.wide, dark: this.dark, motion: this.ws.prefs.motion,
      open: $modeOpen, onSelect: (mode: string) => this.selectMode(mode), onTouchMode: () => this.cancelAdvance()})
  }

  @Builder
  PhoneStatus() {
    Column({space: this.landscapePhone() ? 5 : 12}) {
      if (!this.landscapePhone()) {
        Text(this.record.title).fontColor(dim(this.dark)).fontSize(15).maxLines(2)
          .textOverflow({overflow: TextOverflow.Ellipsis}).id('quiz-title')
          .translate({y: this.scrubOpen ? -8 : 0})
      }
      Row() {
        Text(this.questionType()).fontColor(accent(this.dark)).fontSize(15).layoutWeight(1).id('quiz-type')
        Row({space: 8}) {
          Text((this.cursor + 1) + ' / ' + this.questions.length).fontColor(dim(this.dark)).fontSize(15)
            .textAlign(TextAlign.End).id('quiz-count')
          Text('答题卡').fontSize(14).fontColor(accent(this.dark))
        }.id('answer-card').borderRadius(10).padding({left: 8, right: 4}).height(this.landscapePhone() ? 30 : 36)
          .accessibilityGroup(true).accessibilityText('打开答题卡，第' + (this.cursor + 1) + '题，共' + this.questions.length + '题')
          .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.toggleCard())
      }.width('100%').opacity(this.scrubOpen ? 0 : 1)
        .animation({duration: this.ws.prefs.motion ? 95 : 0, delay: this.ws.prefs.motion && !this.scrubOpen ? 205 : 0,
          curve: Curve.EaseInOut})
      ProgressTrack({dark: this.dark, reducedMotion: !this.ws.prefs.motion, cursor: this.cursor,
        value: this.progressPage, questions: this.answers, instant: this.mode !== '背题' && (this.instant || this.reviewing),
        onJump: (i: number) => this.move(i, false), onCancel: () => this.cancelAdvance(),
        onScrub: (open: boolean) => { this.scrubOpen = open; }})
    }.width('100%').alignItems(HorizontalAlign.Start).padding({top: this.landscapePhone() ? 0 : 8, bottom: 12})
      .id('quiz-status').zIndex(3)
  }

  @Builder
  Card() {
    QuizCard({dark: this.dark, motion: this.ws.prefs.motion, portrait: this.portrait && this.wide,
      compact: this.compact, wide: this.wide, reviewing: this.reviewing, recite: this.mode === '背题',
      items: this.answers, cursor: this.cursor, expanded: $showCard, jump: (i: number) => this.move(i),
      onToggle: () => this.toggleCard()})
  }

  @Builder
  PaperSummary() {
    Column({space: 10}) {
      if (this.reviewing && this.mode !== '背题') {
        Text('本次得分').fontColor(accent(this.dark)).fontSize(16)
        Text(pointsLabel(scoreItems(this.answers).points, scoreItems(this.answers).graded)).fontSize(36)
          .fontWeight(FontWeight.Bold).fontColor(accent(this.dark))
        Text('错误 ' + scoreItems(this.answers).wrong + '　半对 ' + scoreItems(this.answers).partial)
          .fontColor(dim(this.dark)).fontSize(15)
        if (scoreItems(this.answers).self) {
          Text('另有 ' + scoreItems(this.answers).self + ' 题待自评').fontColor(dim(this.dark)).fontSize(13)
        }
      } else if (this.referenceOnSide(this.questions[this.cursor])) {
        Scroll() {
          QuizReference({q: this.questions[this.cursor], dark: this.dark})
        }.width('100%').constraintSize({maxHeight: 146}).align(Alignment.TopStart)
      } else {
        Text(this.subject).fontSize(15).fontColor(accent(this.dark)).maxLines(1)
        Text(this.mode + '模式').fontSize(20).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
        Text(this.mode === '背题' ? '对照参考答案学习' : this.instant ? '即时判题已开启' : '交卷前可修改未核对的答案')
          .fontSize(15).fontColor(dim(this.dark))
      }
    }.width('100%').padding(20).alignItems(HorizontalAlign.Start).backgroundColor(pale(this.dark)).borderRadius(22)
  }

  @Builder
  QuizPager() {
    Swiper(this.pager) {
      LazyForEach(this.pages, (q: Edition, page: number) => {
        Scroll() {
          StudyQuestion({ws: this.ws, dark: this.dark, q: q, item: this.answers[page], instant: this.instant,
            mode: this.mode, portrait: this.portrait, compactHeight: this.heightVp <= 640, inkDark: this.darkInk[page] || '',
            reviewing: this.reviewing, wide: this.wide, active: this.cursor === page, referenceOnSide: this.referenceOnSide(q),
            favorite: this.favorites.includes(q.id), pick: (i: number) => this.select(page, i),
            edit: (a: ResponseItem, typing: boolean) => this.change(page, a, typing), star: () => this.favorite(page),
            requestReview: () => this.requestReview(page),
            write: () => this.write(page), consult: (kind: string) => this.consult(page, kind),
            leave: () => this.flush()})
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).id('question-' + page)
          .onGestureJudgeBegin((info: GestureInfo, event: BaseGestureEvent) =>
            this.writing && event.sourceTool === SourceTool.Pen ? GestureJudgeResult.REJECT : GestureJudgeResult.CONTINUE)
      }, (q: Edition) => q.key)
    }.width('100%').layoutWeight(1).index(this.cursor).loop(false).indicator(false)
      .disableSwipe(this.writing || this.showCard || this.showConfirm).cachedCount(1).itemSpace(16)
      .duration(this.ws.prefs.motion ? 220 : 0).curve(Curve.EaseOut)
      .onContentDidScroll((selected: number, page: number, position: number) => this.trackPage(selected, page, position))
      .onAnimationEnd((page: number) => { this.progressPage = page; })
      .onGestureSwipe(() => this.cancelAdvance()).onChange((page: number) => this.onPage(page))
  }

  @Builder
  Actions() {
    Row({space: 10}) {
      Button('上一题', {type: ButtonType.Normal})
        .height(this.portrait ? 64 : this.wide ? 48 : 50).borderRadius(14)
        .layoutWeight(this.wide ? 0 : 1).constraintSize({minWidth: this.portrait ? 184 : 0})
        .clickEffect(pressEffect(this.ws.prefs.motion)).backgroundColor(layer(this.dark)).fontColor(ink(this.dark))
        .enabled(this.cursor > 0).opacity(this.cursor > 0 ? 1 : 0.45).id('previous')
        .onClick(() => this.move(this.cursor - 1))
      if (this.wide) { Blank() }
      if (this.reviewing && nextMistake(this.answers, this.cursor) >= 0) {
        Button(this.wide ? '下一道错题' : '下道错题', {type: ButtonType.Normal})
          .height(44).padding({left: 4, right: 4}).fontSize(15).backgroundColor(Color.Transparent)
          .fontColor(accent(this.dark)).id('next-mistake')
          .clickEffect(pressEffect(this.ws.prefs.motion))
          .onClick(() => this.move(nextMistake(this.answers, this.cursor)))
        if (this.wide) { Blank() }
      }
      Button(this.cursor + 1 < this.questions.length ? (this.wide ? '下一题  →' : '下一题') :
        this.reviewing ? '完成复盘' : this.modeLabel(), {type: ButtonType.Normal})
        .height(this.portrait ? 64 : this.wide ? 48 : 50).borderRadius(14)
        .layoutWeight(this.wide ? 0 : 1.5).constraintSize({minWidth: this.portrait ? 184 : 0})
        .clickEffect(pressEffect(this.ws.prefs.motion)).backgroundColor(ink(this.dark)).fontColor(canvas(this.dark))
        .id(this.cursor + 1 < this.questions.length ? 'next' : 'submit').onClick(() => this.next())
    }.width('100%').padding({top: this.wide ? 14 : 8, bottom: this.wide ? 0 : 8})
      .onTouch((event: TouchEvent) => { if (event.type === TouchType.Down) this.cancelAdvance(); })
  }

  @Builder
  AnswerArea() {
    Stack() {
      Column({space: this.wide ? (this.portrait ? 22 : 10) : 0}) {
        if (this.wide) {
          Row({space: 8}) {
            Text(this.questionType()).fontSize(15).fontColor(accent(this.dark)).backgroundColor(pale(this.dark))
              .padding({left: 12, right: 12, top: 7, bottom: 7}).borderRadius(10).id('tablet-quiz-type')
            if (this.questions[this.cursor].type === 'short') {
              Button(this.favorites.includes(this.questions[this.cursor].id) ? '★  取消收藏' : '☆  收藏本题', {type: ButtonType.Normal})
                .height(32).borderRadius(10).fontSize(14).padding({left: 12, right: 12}).id('tablet-written-favorite')
                .backgroundColor(this.favorites.includes(this.questions[this.cursor].id) ? pale(this.dark) : layer(this.dark))
                .fontColor(accent(this.dark)).clickEffect(pressEffect(this.ws.prefs.motion))
                .onClick(() => this.favorite(this.cursor))
            }
            Blank()
            Text('第 ' + (this.cursor + 1) + ' / ' + this.questions.length + ' 题')
              .fontSize(15).fontColor(dim(this.dark)).id('tablet-quiz-count')
          }.width('100%')
        } else {
          this.PhoneStatus()
        }
        this.QuizPager()
        if (this.wide) { Divider().color(edge(this.dark)) }
        this.Actions()
      }.height('100%').width('100%')
        .padding(this.wide ? (this.portrait ? 38 : this.compact ? 16 : 26) : 0)
        .backgroundColor(this.wide ? panel(this.dark) : Color.Transparent).borderRadius(this.wide ? 24 : 0)
        .align(Alignment.TopStart)
        .enabled(!this.writing && (this.wide || !this.showCard))
        .hitTestBehavior(this.writing ? HitTestMode.None : HitTestMode.Default).opacity(this.inkExpanded ? 0 : 1)
        .accessibilityLevel(this.writing || (!this.wide && this.showCard) ? 'no-hide-descendants' : 'auto')
      if (this.writing) {
        Handwriting({ws: this.ws, dark: this.dark, question: this.questions[this.cursor], startImage: this.answers[this.cursor].ink,
          wide: this.wide, portrait: this.portrait, page: this.cursor, total: this.questions.length,
          reviewAllowed: this.mode === '刷题', hasText: !!this.answers[this.cursor].text.trim(),
          turn: (previous: boolean) => this.turnFromInk(previous), review: () => this.requestReview(this.cursor),
          pad: this.pad, register: (handler: (close: boolean) => void) => { this.finishInk = handler; },
          fullChange: (full: boolean) => { this.inkFull = full; this.inkFullChange(full); },
          done: (value: string, close: boolean, dark: string) => this.saveInk(value, close, dark)})
          .borderRadius(this.inkFull ? 0 : 24).clip(true)
      }
    }.width('100%').height('100%').padding({right: this.side() && !this.inkExpanded ? (this.compact ? 246 : 322) : 0})
  }

  @Builder
  Body() {
    Stack({alignContent: Alignment.TopEnd}) {
      this.AnswerArea()
      if (this.side()) {
        Column({space: 18}) {
          Column() { this.Card() }.layoutWeight(1).width('100%')
          if (this.heightVp >= 630) { this.PaperSummary() }
        }.width(this.compact ? 232 : 300).height('100%')
          .translate({x: this.inkExpanded ? (this.compact ? 246 : 322) : 0})
          .opacity(this.inkExpanded ? 0 : 1).enabled(!this.writing)
          .hitTestBehavior(this.writing ? HitTestMode.None : HitTestMode.Default)
          .accessibilityLevel(this.writing ? 'no-hide-descendants' : 'auto')
      }
      if (!this.wide && this.showCard) {
        Column() { this.Card() }.width('100%').height('100%').padding({top: 8, bottom: 12})
          .backgroundColor(canvas(this.dark))
          .transition(this.ws.prefs.motion ? TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 16}))
            .animation({duration: 190, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
      }
    }.width('100%').layoutWeight(1)
  }

  private inset(): number { return this.inkFull ? 0 : this.portrait ? 34 : this.compact || !this.wide ? 18 : 36; }

  build() {
    Stack() {
      if (this.questions.length) {
        Column({space: this.wide && !this.inkFull ? 18 : 0}) {
          if (!this.inkFull && (this.wide || !this.writing)) { Column() { this.Header() }.width('100%').enabled(!this.writing) }
          if (this.fault) {
            Action({label: '未保存，点击重试', kind: 'danger', dark: this.dark, onTap: () => { this.flush(); }})
          }
          if (this.wide && this.portrait && !this.writing) { this.Card() }
          this.Body()
        }.width('100%').height('100%').enabled(!this.showConfirm)
          .accessibilityLevel(this.showConfirm ? 'no-hide-descendants' : 'auto')
          .padding({top: !this.wide || this.inkFull ? 0 : this.portrait ? 32 : 24,
            bottom: !this.wide || this.inkFull ? 0 : this.portrait ? 26 : 16, left: this.inset(), right: this.inset()})
        if (this.showConfirm) {
          PaperConfirm({items: this.answers, dark: this.dark, motion: this.ws.prefs.motion, leaving: this.leavingPaper,
            timer: this.timerText(), recite: this.record.mode === '背题', note: submissionNote(this.questions),
            onContinue: () => { this.showConfirm = false; },
            onConfirm: () => { if (this.leavingPaper) this.leave(); else this.submit(); },
            onJump: (page: number) => { this.showConfirm = false; this.move(page, false); }})
        }
      }
    }.width('100%').height('100%').onAreaChange((old: Area, area: Area) => {
      this.heightVp = Number(area.height);
    }).onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) this.cancelAdvance();
    })
  }
}
