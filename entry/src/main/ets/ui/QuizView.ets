import { Workspace } from '../services/Workspace';
import { ResponseItem, Session, Edition, Space, newSpace } from '../domain/Types';
import { copy, pad } from '../domain/Common';
import { sessionOf, choose, recordRating, finish, answered, answerText, toggleFavorite, scoreItems } from '../domain/Practice';
import { editionOf } from '../domain/Bank';
import { InkPad } from '../model/InkPad';
import { ProgressTrack } from './ProgressTrack';
import { StudyQuestion } from './StudyQuestion';
import { Handwriting } from './Handwriting';
import { Action, Icon, LineText, ink, dim, panel, pale, accent, layer, edge, sand, warn, danger, rose } from './Controls';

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
  @Prop wide: boolean = false;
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
  private card: Scroller = new Scroller();
  private pages: QuizPages = new QuizPages([]);
  private record: Session = {id: '', title: '', mode: '刷题', task: '', items: [], cursor: 0, started: 0,
    finished: 0, instant: true, limit: 0};
  private lastStart: number = 0;
  private tick: number = -1;
  private advance: number = -1;
  private delayed: number = -1;
  private leaving: boolean = false;
  private confirming: boolean = false;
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
    this.cursor = this.reviewing ? Math.max(0, Math.min(this.questions.length - 1, Number(this.ws.router.detail) || 0)) : this.record.cursor;
    this.lastStart = Date.now();
    this.ws.backHandler = (): boolean => {
      if (this.writing) { this.finishInk(true); return true; }
      if (this.showCard) { this.showCard = false; return true; }
      if (!this.reviewing && !this.flush()) return true;
      this.leaving = true;
      return false;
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
  }

  private secondsLeft(): number {
    return Math.max(0, Math.ceil((this.record.started + this.record.limit * 60000 - Date.now()) / 1000));
  }

  private countdown(): void {
    if (this.leaving) return;
    this.remaining = this.secondsLeft();
    if (!this.remaining) {
      if (this.writing) this.finishInk(true);
      this.submit();
    }
  }

  private cancelAdvance(): void {
    if (this.advance >= 0) clearTimeout(this.advance);
    this.advance = -1;
  }

  private bumpTime(): void {
    if (this.reviewing || !this.answers.length) return;
    const now = Date.now();
    const elapsed = this.lastStart ? Math.max(0, Math.round((now - this.lastStart) / 1000)) : 0;
    this.record.items[this.cursor].seconds += elapsed;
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
    if (page !== this.cursor || this.reviewing || this.answers[page].checked || this.writing) return;
    const a = copy(this.answers[page]);
    choose(this.record, this.questions[page], a, i);
    this.change(page, a, false);
    if (a.checked && this.ws.prefs.advance && page + 1 < this.questions.length) {
      this.advance = setTimeout(() => { if (!this.leaving && this.cursor === page) this.move(page + 1); }, 1100);
    }
  }

  private move(page: number, animate: boolean = true): void {
    if (this.leaving || this.writing || page < 0 || page >= this.questions.length) return;
    this.showCard = false;
    if (this.cursor === page) return;
    this.getUIContext().getFocusController().clearFocus();
    this.cancelAdvance();
    this.pager.changeIndex(page, animate && this.ws.prefs.motion);
  }

  private onPage(page: number): void {
    if (this.cursor === page || this.writing || this.leaving || page < 0 || page >= this.questions.length) return;
    this.bumpTime();
    this.cursor = page;
    if (this.reviewing) this.ws.remember(String(page));
    if (!this.reviewing) {
      const a = copy(this.answers[page]);
      a.seen = true;
      this.change(page, a, false);
    }
    if (this.wide) this.card.scrollToIndex(page, false, ScrollAlign.AUTO);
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
    this.writing = true;
  }

  private saveInk(value: string, close: boolean): void {
    const a = copy(this.answers[this.cursor]);
    if (value !== a.ink) {
      a.ink = value;
      this.change(this.cursor, a, false);
    }
    if (close) {
      this.pads.set(a.key, this.pad);
      this.writing = false;
    }
  }

  private consult(page: number, kind: string): void {
    if (page !== this.cursor || !this.flush()) return;
    const q = this.questions[page];
    this.ws.tutorAnswer = answerText(this.answers[page]);
    this.ws.tutorSession = this.record.id;
    this.ws.tutor(kind, q.topics[0] || '', q.citation, q.key);
  }

  private confirm(): void {
    if (this.leaving || this.confirming) return;
    if (this.reviewing) { this.ws.pop(); return; }
    if (this.record.mode === '背题') { this.submit(); return; }
    this.cancelAdvance();
    const rest = this.answers.filter((a: ResponseItem) => !answered(a)).length;
    this.confirming = true;
    this.getUIContext().showAlertDialog({title: rest ? '还有 ' + rest + ' 道未答' : '确认交卷？',
      message: (rest ? '未作答的计分题将计错。' : '') + '本机判分，简答题可在复盘时自评。交卷不会请求模型。',
      primaryButton: {value: '继续答题', action: () => { this.confirming = false; }},
      secondaryButton: {value: '确认交卷', action: () => { this.confirming = false; this.submit(); }},
      cancel: () => { this.confirming = false; }});
  }

  private submit(): void {
    if (this.leaving || this.reviewing || !this.flush()) return;
    const id = this.record.id;
    const recite = this.record.mode === '背题';
    if (this.ws.commit((s: Space) => finish(s, sessionOf(s, id)))) {
      this.leaving = true;
      if (this.tick >= 0) clearInterval(this.tick);
      if (recite) { this.ws.toast('已完成背题，不计入成绩。'); this.ws.pop(); }
      else this.ws.go('学习复盘', id, '', true);
    } else {
      this.record = sessionOf(this.ws.space, id);
      this.answers = this.record.items.slice();
    }
  }

  private cardColor(i: number): string {
    const item = this.answers[i];
    if (item.verdict === 'right') return pale(this.dark);
    if (item.verdict === 'wrong') return rose(this.dark);
    if (item.verdict) return sand(this.dark);
    return answered(item) ? pale(this.dark) : layer(this.dark);
  }

  private cardTone(i: number): string {
    const item = this.answers[i];
    if (item.verdict === 'wrong') return danger(this.dark);
    if (['partial', 'self'].includes(item.verdict)) return warn(this.dark);
    return item.verdict === 'right' || this.cursor === i ? accent(this.dark) : ink(this.dark);
  }

  @Builder
  Top() {
    Row({space: 10}) {
      Stack() {
        Icon({src: $r('app.media.ic_back'), color: ink(this.dark), scaleVp: 22})
      }.width(42).height(42).borderRadius(21).backgroundColor(panel(this.dark)).id('quiz-back')
        .accessibilityText('保存并退出').onClick(() => { this.ws.back(); })
      Column({space: 5}) {
        Text(this.record.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).maxLines(1)
          .textOverflow({overflow: TextOverflow.Ellipsis})
        Text((this.reviewing ? '复盘' : this.record.mode) + '　' + (this.cursor + 1) + ' / ' + this.questions.length +
          (this.record.instant && !this.reviewing ? '　即时判题' : '')).fontSize(14).fontColor(dim(this.dark)).id('quiz-count')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (!this.reviewing && this.record.limit) {
        Text(pad(Math.floor(this.remaining / 60)) + ':' + pad(this.remaining % 60))
          .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.remaining < 120 ? danger(this.dark) : accent(this.dark))
      }
      if (!this.wide) {
        Action({label: this.showCard ? '收起' : '答题卡', dark: this.dark, compact: true, kind: 'soft', tag: 'answer-card',
          onTap: () => { this.cancelAdvance(); this.showCard = !this.showCard; }})
      }
    }.width('100%').padding({top: 8, bottom: 17})
    ProgressTrack({dark: this.dark, reducedMotion: !this.ws.prefs.motion, cursor: this.cursor, questions: this.answers,
      instant: this.record.instant || this.reviewing, onJump: (i: number) => this.move(i, false), onCancel: () => this.cancelAdvance()})
      .zIndex(3)
    if (this.fault) {
      Action({label: '未保存，点击重试', kind: 'danger', dark: this.dark, onTap: () => { this.flush(); }})
    }
  }

  @Builder
  CardGrid() {
    Column({space: 15}) {
      Text('答题卡').fontColor(ink(this.dark)).fontWeight(FontWeight.Bold).fontSize(19)
      LineText({text: this.reviewing ? '得分率 ' + scoreItems(this.answers).rate + ' · 待自评 ' + scoreItems(this.answers).self + ' 题' :
        '已作答 ' + this.answers.filter((a: ResponseItem) => answered(a)).length + ' / ' + this.answers.length, dark: this.dark})
      Grid(this.card) {
        ForEach(this.questions, (q: Edition, i: number) => {
          GridItem() {
            Button(String(i + 1), {type: ButtonType.Normal}).width('100%').height(43).padding(0).borderRadius(12)
              .fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.cardTone(i)).backgroundColor(this.cardColor(i))
              .border({width: this.cursor === i ? 2 : 0, radius: 12, color: accent(this.dark)})
              .id('jump-' + i).accessibilityText('第' + (i + 1) + '题').onClick(() => this.move(i, false))
          }
        }, (q: Edition) => q.key)
      }.columnsTemplate('1fr 1fr 1fr 1fr 1fr').columnsGap(8).rowsGap(9).width('100%').layoutWeight(1)
        .onSizeChange(() => { this.card.scrollToIndex(this.cursor, false, ScrollAlign.AUTO); })
      if (this.record.instant || this.reviewing) {
        LineText({text: '红色为错误，黄色为半对或待自评。', dark: this.dark, scaleVp: 13})
      }
      Action({label: this.reviewing ? '返回复盘' : this.record.mode === '背题' ? '结束背题' : '交卷',
        dark: this.dark, tag: 'submit-grid', onTap: () => this.confirm()})
    }.width('100%').height('100%').padding(18).backgroundColor(panel(this.dark)).borderRadius(20)
      .alignItems(HorizontalAlign.Start)
  }

  @Builder
  QuizPager() {
    Swiper(this.pager) {
      LazyForEach(this.pages, (q: Edition, page: number) => {
        Scroll() {
          StudyQuestion({ws: this.ws, dark: this.dark, q: q, item: this.answers[page], instant: this.record.instant,
            mode: this.record.mode, reviewing: this.reviewing, wide: this.wide, active: this.cursor === page,
            favorite: this.favorites.includes(q.id), pick: (i: number) => this.select(page, i),
            edit: (a: ResponseItem, typing: boolean) => this.change(page, a, typing), star: () => this.favorite(page),
            write: () => this.write(page), consult: (kind: string) => this.consult(page, kind),
            leave: () => { this.flush(); }})
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).id('question-' + page)
      }, (q: Edition) => q.key)
    }.width('100%').layoutWeight(1).index(this.cursor).loop(false).indicator(false)
      .disableSwipe(this.writing || this.showCard).cachedCount(1).itemSpace(16)
      .duration(this.ws.prefs.motion ? 220 : 0).curve(Curve.EaseOut)
      .onGestureSwipe(() => this.cancelAdvance()).onChange((page: number) => this.onPage(page))
  }

  @Builder
  Actions() {
    Row({space: 10}) {
      Action({label: '上一题', kind: 'neutral', dark: this.dark, tag: 'previous', disabled: !this.cursor,
        onTap: () => this.move(this.cursor - 1)}).layoutWeight(1)
      if (this.cursor + 1 < this.questions.length) {
        Action({label: '下一题', dark: this.dark, tag: 'next', onTap: () => this.move(this.cursor + 1)}).layoutWeight(1)
      } else {
        Action({label: this.reviewing ? '完成复盘' : this.record.mode === '背题' ? '结束背题' : '交卷',
          dark: this.dark, tag: 'submit', onTap: () => this.confirm()}).layoutWeight(1)
      }
    }.width('100%').padding({top: 9, bottom: 9})
  }

  build() {
    Stack() {
      if (this.questions.length) {
        Row({space: 24}) {
          Column() {
            this.Top()
            if (!this.wide && this.showCard) {
              Column() { this.CardGrid() }.layoutWeight(1).width('100%').padding({top: 12, bottom: 9})
            } else {
              this.QuizPager()
              this.Actions()
            }
          }.layoutWeight(1).height('100%')
          if (this.wide) {
            Column() { this.CardGrid() }.width(310).height('100%').padding({top: 12, bottom: 9})
          }
        }.width('100%').height('100%').padding({left: this.wide ? 28 : 17, right: this.wide ? 28 : 17})
          .constraintSize({maxWidth: 1240}).visibility(this.writing ? Visibility.Hidden : Visibility.Visible)
        if (this.writing) {
          Handwriting({ws: this.ws, dark: this.dark, stem: this.questions[this.cursor].stem, startImage: this.answers[this.cursor].ink,
            pad: this.pad, register: (handler: (close: boolean) => void) => { this.finishInk = handler; },
            done: (value: string, close: boolean) => this.saveInk(value, close)})
        }
      }
    }.width('100%').height('100%')
  }
}
