import { DropChoice } from './DropChoice';
import { DailyReview } from './DailyReview';
import { FollowPractice, followPractice, noFollowPractice } from '../domain/DailyCycle';
import { linkPractice, canUnlink, taskMatches, groupedMatches, TaskMatch } from '../domain/PlanCredit';
import { Workspace } from '../services/Workspace';
import { Space, Edition, Session, ResponseItem, Note, topicTitle } from '../domain/Types';
import { summarize, Mastery, Evidence, evidence, selection, candidates, score, sessionOf, answered, answerText, toggleFavorite } from '../domain/Practice';
import { Report, WeekRow, ResultRow, resultGroups, studyReport } from '../domain/Report';
import { retryRows, taskResult, reviewStart } from '../domain/QuizInteraction';
import { answerColor, answerTone, answerLabel, answerLegend } from './QuizCard';
import { QuizOptionText, QuizReference } from './QuizReference';
import { IllustratedStem } from '../pages/IllustratedStem';
import { editionOf } from '../domain/Bank';
import { stamp, proportion, brief } from '../domain/Common';
import { errorClues } from '../domain/ErrorReview';
import { writtenLabel } from '../domain/ExtendedQuestion';
import { objective } from '../model/Quiz';
import { pointsLabel } from '../model/Feedback';
import { Action, ItemRow, LineText, SectionTitle, Hint, Metric, Choice, ink, dim, accent, panel, layer,
  warn, pale, edge, pressEffect } from './Controls';

@Component
export struct Reports {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private record: Session | undefined = undefined;
  @State private report: Report | undefined = undefined;
  @State private mastered: Mastery[] = [];
  @State private resultView: number = 0;
  @State private by: string = '知识点';
  @State private kind: string = '全部';
  @State private listStart: number = 0;
  @State private queue: string = '到期';
  @State private visible: number = 25;
  @State private due: Edition[] = [];
  @State private wrong: Edition[] = [];
  @State private favorites: Edition[] = [];
  @State private resultLimit: number = 50;
  @State private filter: string = '全部';
  @State private focus: number[] = [];
  @State private samePaper: Edition[] = [];
  @State private groups: TaskMatch[] = [];
  @State private groupTotal: number = 0;
  @State private matches: TaskMatch[] = [];
  @State private linked: number = 0;
  @State private statusText: string = '';
  @State private reversible: boolean = false;
  @State private paperMistakes: Edition[] = [];
  @State private follow: FollowPractice = noFollowPractice();
  private attempts: Map<string, number> = new Map<string, number>();
  private stats: Map<string, Evidence> = new Map<string, Evidence>();
  private catalog: Map<string, Edition> = new Map<string, Edition>();

  aboutToAppear(): void {
    const s = this.ws.space;
    if (this.ws.router.page === '每日回顾') return;
    if (this.ws.router.page === '学习复盘') {
      const record = sessionOf(s, this.ws.router.id);
      this.record = record;
      if (this.ws.hasPlan()) this.follow = followPractice(s, record, this.ws.today);
      this.checkTasks(record);
      this.samePaper = retryRows(s, record, false);
      this.paperMistakes = this.samePaper.filter((q: Edition) => record.items.some((a: ResponseItem) =>
        a.key === q.key && (a.verdict === 'wrong' || a.verdict === 'partial')));
      const wanted = new Set<string>();
      record.items.forEach((a: ResponseItem, index: number) => {
        wanted.add(a.key);
        this.attempts.set(a.key, 1);
        if (a.verdict !== 'right') this.focus.push(index);
      });
      s.sessions.forEach((other: Session) => {
        if (other.mode === '背题' || other.started >= record.started) return;
        other.items.forEach((a: ResponseItem) => {
          if (wanted.has(a.key) && answered(a)) this.attempts.set(a.key, (this.attempts.get(a.key) || 1) + 1);
        });
      });
      this.filter = this.focus.length ? '错题与自评' : '全部';
      if (!this.ws.hasPlan()) this.by = '题型';
      s.questions.forEach((q: Edition) => this.catalog.set(q.key, q));
      return;
    }
    if (this.ws.router.page === '练习记录') return;
    if (this.ws.router.page === '学习报告') {
      this.report = studyReport(s);
      this.mastered = summarize(s);
    }
    this.due = candidates(s, selection('到期'));
    this.wrong = candidates(s, selection('错题'));
    this.favorites = candidates(s, selection('收藏'));
    this.stats = evidence(s);
    s.questions.forEach((q: Edition) => this.catalog.set(q.key, q));
  }

  private checkTasks(record: Session): void {
    this.matches = taskMatches(this.ws.space, record);
    this.groups = this.matches.length ? groupedMatches(this.ws.space, record) : [];
    this.groupTotal = this.groups.reduce((n: number, m: TaskMatch) => n + m.keys.length, 0);
    this.linked = record.planKeys?.length || 0;
    this.statusText = taskResult(this.ws.space, record);
    this.reversible = canUnlink(this.ws.space, record);
  }

  private credit(id: string, task: string): void {
    this.ws.commit((s: Space) => linkPractice(s, id, task));
    this.record = sessionOf(this.ws.space, id);
    this.checkTasks(this.record);
  }

  private confirmGroups(r: Session): void {
    const summary = this.groups.slice(0, 6).map((m: TaskMatch) => brief(m.task.title, 24) + ' · ' + m.keys.length + ' 题');
    if (this.groups.length > 6) summary.push('另有 ' + (this.groups.length - 6) + ' 项');
    this.getUIContext().showAlertDialog({title: '计入 ' + this.groups.length + ' 项练习？',
      message: summary.join('\n') + '\n同一题只计一次，保留原成绩和用时。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '确认计入', action: () => this.credit(r.id, '*')}
    });
  }

  @Builder
  PracticeLink(r: Session) {
    if (this.matches.length) {
      SectionTitle({title: '也可以计入今日计划', dark: this.dark})
      if (this.groups.length > 1) {
        Action({label: '按知识点分配 ' + this.groupTotal + ' 题 · 计入 ' + this.groups.length + ' 项练习',
          kind: 'soft', tag: 'credit-plan-tasks', dark: this.dark, onTap: () => this.confirmGroups(r)})
        LineText({text: '也可以只选择下方一项。每道题和整卷用时都只计算一次。', dark: this.dark})
      }
      if (this.matches.length > 1) {
        DropChoice({title: '选择一项计入', selected: -1, tag: 'credit-single', dark: this.dark,
          labels: this.matches.map((m: TaskMatch) => m.task.title + ' · 计入 ' + m.keys.length + ' 题'),
          choose: (i: number) => this.credit(r.id, this.matches[i].task.id)})
      } else {
        ForEach(this.matches, (m: TaskMatch) => {
          ItemRow({title: m.task.title, subtitle: '还需 ' + m.left + ' 题 · 只计本次作答的不同题目',
            icon: $r('app.media.ic_plan'), dark: this.dark, value: '计入 ' + m.keys.length + ' 题',
            onTap: () => this.credit(r.id, m.task.id)})
        }, (m: TaskMatch) => m.task.id)
      }
      if (this.matches.length > 1 && this.groups.length < 2) {
        LineText({text: '这些任务匹配到了相同的题，请选择其中一项。', dark: this.dark})
      }
    } else if (this.linked || this.statusText) {
      ItemRow({title: this.linked ? '已计入计划 · ' + this.linked + ' 题' : this.statusText,
        subtitle: this.linked && this.statusText ? this.statusText + ' · 查看计划' : '查看计划与后续练习',
        icon: $r('app.media.ic_plan'), dark: this.dark, onTap: () => this.ws.go('计划')})
      if (this.reversible) {
        Action({label: '撤销关联，保留成绩', dark: this.dark, kind: 'text', onTap: () => this.credit(r.id, '')})
      }
    }
  }

  private q(key: string): Edition { return this.catalog.get(key) || editionOf(this.ws.space, key); }

  private rows(): Edition[] {
    if (this.queue === '到期') return this.due;
    if (this.queue === '错题') return this.wrong;
    return this.favorites;
  }

  private detail(a: ResponseItem): string {
    const proof = a.self ? '自评' : !answered(a) ? '未作答' : a.assisted ? '使用辅助' : a.verdict === 'self' ? '待自评' : '独立作答';
    return 'v' + this.q(a.key).revision + ' · 第 ' + this.attempts.get(a.key) + ' 次 · ' +
      proof + ' · ' + a.seconds + ' 秒' + (a.reason ? ' · ' + a.reason : '');
  }

  private pages(r: Session): number[] {
    return this.filter === '全部' ? r.items.map((a: ResponseItem, i: number) => i) : this.focus;
  }

  private history(): Session[] {
    return this.ws.space.sessions.filter((r: Session) => this.kind === '全部' ||
      (this.kind === '未完成' ? !r.finished : !!r.finished));
  }

  private labelSession(r: Session): string {
    if (r.mode === '背题') return r.finished ? '已背题' : '继续背题';
    if (r.finished) {
      const sc = score(r);
      return pointsLabel(sc.points, sc.graded);
    }
    return '继续';
  }

  private openRecord(r: Session): void {
    if (!r.finished) this.ws.go('答题', r.id);
    else if (r.mode === '背题') this.ws.go('复盘', r.id);
    else if (this.wide) this.ws.go('复盘', r.id, 'result-' + reviewStart(r.items));
    else this.ws.go('学习复盘', r.id);
  }

  private sheetIndexes(r: Session): number[] {
    const start = this.ws.hasPlan() ? this.listStart : 0;
    return r.items.slice(start, start + (this.ws.hasPlan() ? 6 : this.resultLimit))
      .map((a: ResponseItem, i: number) => start + i);
  }

  private records(r: Session): number[] {
    if (!this.ws.hasPlan()) return this.pages(r).slice(0, this.visible);
    return this.pages(r).slice(this.listStart, this.listStart + (this.filter === '全部' ? 5 : 2));
  }

  @Builder
  ResultSheet(r: Session) {
    Row() {
      Text('答题卡').fontSize(18).fontWeight(FontWeight.Medium).fontColor(ink(this.dark)).layoutWeight(1)
      Text('点题号查看解析').fontSize(14).fontColor(dim(this.dark))
    }.width('100%')
    Flex({wrap: FlexWrap.Wrap}) {
      ForEach(this.sheetIndexes(r), (i: number) => {
        Button(String(i + 1), {type: ButtonType.Normal}).width(42).height(42).margin(3).padding(0).borderRadius(10)
          .fontSize(15).fontColor(answerTone(r.items[i], this.dark)).backgroundColor(answerColor(r.items[i], this.dark))
          .id('result-cell-' + i).accessibilityText('第' + (i + 1) + '题，' + answerLabel(r.items[i]))
          .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.ws.go('复盘', r.id, String(i)))
      }, (i: number) => r.items[i].key)
    }.width('100%')
    if (this.ws.hasPlan()) { this.Page(r.items.length, 6) }
    else if (this.resultLimit < r.items.length) {
      Action({label: '再看 50 题', compact: true, kind: 'text', dark: this.dark, onTap: () => { this.resultLimit += 50; }})
    }
    Text(answerLegend(r.items)).fontSize(13).fontColor(dim(this.dark))
  }

  @Builder
  Mistake(r: Session, i: number, a: ResponseItem, q: Edition) {
    Column({space: 10}) {
      Row({space: 6}) {
        Text((i + 1) + '. ' + answerLabel(a)).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(answerTone(a, this.dark)).backgroundColor(answerColor(a, this.dark))
          .borderRadius(10).padding(8)
        Blank()
        Button(this.ws.space.favorites.includes(q.id) ? '★  取消收藏' : '☆  收藏本题', {type: ButtonType.Normal})
          .height(38).borderRadius(18).fontSize(14)
          .backgroundColor(this.ws.space.favorites.includes(q.id) ? pale(this.dark) : layer(this.dark))
          .fontColor(accent(this.dark)).clickEffect(pressEffect(this.ws.prefs.motion))
          .onClick(() => { this.ws.commit((s: Space) => toggleFavorite(s, q)); })
      }.width('100%')
      IllustratedStem({question: q, dark: this.dark, textSize: 18})
      if (objective(q) && a.picked.length) {
        Text('我的答案').fontColor(dim(this.dark)).fontSize(15)
        ForEach(a.picked, (index: number) => {
          QuizOptionText({letter: String.fromCharCode(65 + index), content: q.options[index], dark: this.dark})
        }, (index: number) => q.key + '-' + index)
      } else {
        Text('我的答案　' + (answerText(a) || '未作答')).fontColor(dim(this.dark)).fontSize(15).lineHeight(24)
        if (a.ink) {
          Image(a.ink).width('100%').height(210).padding(10).objectFit(ImageFit.Contain).backgroundColor(Color.White)
            .border({width: 1, color: edge(this.dark), radius: 16}).draggable(false).accessibilityText('我的手写答案')
        }
      }
      Divider().color(edge(this.dark))
      QuizReference({q: q, dark: this.dark})
      if (a.verdict === 'wrong' || a.verdict === 'partial') {
        LineText({text: '本机核对　' + errorClues(q, a, r), tone: 'warn', dark: this.dark, scaleVp: 14})
      }
      Text(this.detail(a)).fontSize(13).fontColor(dim(this.dark))
      Action({label: a.verdict === 'self' ? '核对并自评' : '逐题复盘与错因', compact: true, kind: 'soft',
        dark: this.dark, onTap: () => this.ws.go('复盘', r.id, String(i))})
    }.width('100%').alignItems(HorizontalAlign.Start).padding(18).borderRadius(20).backgroundColor(panel(this.dark))
  }

  @Builder
  Summary(r: Session) {
    Column({space: 9}) {
      Text(r.title).fontSize(16).fontColor(dim(this.dark))
      Text(this.labelSession(r)).fontSize(42).fontWeight(FontWeight.Bold).fontColor(accent(this.dark))
      Text('折算 ' + score(r).points + ' / ' + score(r).graded + ' 题　·　共 ' + score(r).total + ' 题')
        .fontColor(ink(this.dark)).fontSize(16)
      if (score(r).self) {
        Text('另有 ' + score(r).self + ' 题待自评，暂不计分').fontColor(dim(this.dark)).fontSize(14)
      }
      Text(stamp(r.finished) + ' · ' + r.mode + ' · ' + score(r).seconds + ' 秒')
        .fontColor(dim(this.dark)).fontSize(14)
    }.width('100%').padding(24).backgroundColor(pale(this.dark)).borderRadius(24)
      .transition(this.ws.prefs.motion ? TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 16}))
        .animation({duration: 260, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
    if (this.ws.hasPlan()) {
      DropChoice({tag: 'result-view', labels: ['成绩与下一步', '答题卡', '逐题记录', '掌握情况'], selected: this.resultView,
        dark: this.dark, choose: (i: number) => { this.listStart = 0; this.resultView = i; }})
    }
    if (this.resultView === 0) { this.ScoreActions(r) }
    if (!this.ws.hasPlan() || this.resultView === 1) { this.ResultSheet(r) }
    if (!this.ws.hasPlan() || this.resultView === 2) { this.Records(r) }
    if (!this.ws.hasPlan() || this.resultView === 3) { this.GroupStats(r) }
  }

  @Builder
  ScoreActions(r: Session) {
    this.PracticeLink(r)
    Row() {
      Metric({label: '独立作答', value: String(score(r).independent), dark: this.dark}).layoutWeight(1)
      Metric({label: '错误', value: String(score(r).wrong), dark: this.dark}).layoutWeight(1)
      Metric({label: '半对', value: String(score(r).partial), dark: this.dark}).layoutWeight(1)
      Metric({label: '待自评', value: String(score(r).self), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(16).backgroundColor(panel(this.dark)).borderRadius(18)
    if (score(r).self) {
      Action({label: '完成自评', dark: this.dark, onTap: () => this.ws.go('复盘', r.id,
        String(r.items.findIndex((a: ResponseItem) => a.verdict === 'self')))})
    }
    Row({space: 10}) {
      Action({label: '逐题复盘', dark: this.dark, onTap: () => this.ws.go('复盘', r.id, '0')}).layoutWeight(1)
      if (this.samePaper.length) {
        Action({label: '再练一次', kind: 'soft', dark: this.dark,
          onTap: () => this.ws.start(this.samePaper, r.title, '刷题')}).layoutWeight(1)
      }
    }.width('100%')
    if (this.samePaper.length < r.items.length) {
      LineText({text: '部分原题已归档、排除或修订。历史成绩保留原题版本，仍可重练 ' +
        this.samePaper.length + ' 题。', dark: this.dark})
    }
    if (this.paperMistakes.length) {
      ItemRow({title: '错题重练', subtitle: '本卷 ' + this.paperMistakes.length + ' 题 · 包含半对题',
        dark: this.dark, icon: $r('app.media.ic_mistake'), kind: 'warn',
        onTap: () => this.ws.start(this.paperMistakes, '错题重练 · ' + r.title, '刷题')})
    }
    if (this.ws.hasPlan() && this.ws.space.state === '学习中') {
      SectionTitle({title: '接下来', action: '每日回顾', dark: this.dark, onAction: () => this.ws.go('每日回顾')})
      if (this.follow.due.length) {
        LineText({text: '本卷还有 ' + this.follow.due.length + ' 道到期题，预计 ' +
          this.follow.due.length * 2 + ' 分钟。可在每日回顾里分次复习。', dark: this.dark})
      }
      if (this.follow.upcoming) {
        LineText({text: '下一次复习 · ' + this.follow.upcoming + ' · 本卷 ' + this.follow.upcomingCount + ' 题', dark: this.dark})
      }
      if (this.follow.variants.length) {
        ItemRow({title: '换一道题验证', subtitle: '从薄弱知识点挑了 ' + this.follow.variants.length + ' 道未练过的题',
          tag: 'fresh-variants', dark: this.dark, icon: $r('app.media.ic_review'),
          onTap: () => this.ws.start(this.follow.variants, '变式巩固', '刷题')})
      } else if (this.follow.topic) {
        ItemRow({title: '回看本节', subtitle: topicTitle(this.ws.space, this.follow.topic),
          dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => this.ws.go('学习台', this.follow.topic)})
      }
    }
  }

  @Builder
  Records(r: Session) {
    SectionTitle({title: this.focus.length ? '逐题记录' : '全部答对了！', dark: this.dark})
    if (this.focus.length) {
      if (this.ws.hasPlan()) {
        DropChoice({labels: ['错题与自评', '全部'], selected: this.filter === '全部' ? 1 : 0, dark: this.dark,
          choose: (i: number) => { this.filter = i === 1 ? '全部' : '错题与自评'; this.listStart = 0; }})
      } else {
        Choice({options: ['错题与自评', '全部'], selected: this.filter, dark: this.dark,
          select: (s: string) => { this.filter = s; this.visible = 25; }})
      }
    }
    ForEach(this.records(r), (i: number) => {
      if (this.filter === '全部') {
        ItemRow({title: (i + 1) + '. ' + brief(this.q(r.items[i].key).stem), subtitle: this.detail(r.items[i]),
          showIcon: false, dark: this.dark, value: answerLabel(r.items[i]), kind: r.items[i].verdict === 'right' ? '' : 'warn',
          onTap: () => this.ws.go('复盘', r.id, String(i))})
      } else {
        this.Mistake(r, i, r.items[i], this.q(r.items[i].key))
      }
    }, (i: number) => this.filter + i)
    if (this.ws.hasPlan()) { this.Page(this.pages(r).length, this.filter === '全部' ? 5 : 2) }
    else if (this.visible < this.pages(r).length) { this.More() }
  }

  @Builder
  GroupStats(r: Session) {
    SectionTitle({title: '掌握情况', action: this.ws.hasPlan() ? '重排计划' : '', dark: this.dark,
      onAction: () => this.ws.go('调整目标', 'replan')})
    if (this.ws.hasPlan()) {
      Choice({options: ['知识点', '题型'], selected: this.by, dark: this.dark, select: (s: string) => { this.by = s; }})
    }
    ForEach(resultGroups(this.ws.space, r, this.by === '题型'), (row: ResultRow) => {
      Column({space: 10}) {
        Row() {
          Text(row.name).layoutWeight(1).fontSize(16).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
          Text(proportion(row.points, row.total - row.self)).fontSize(16).fontWeight(FontWeight.Bold).fontColor(accent(this.dark))
        }.width('100%')
        Progress({value: row.points * 2, total: Math.max(1, (row.total - row.self) * 2), type: ProgressType.Linear})
          .width('100%').color(accent(this.dark)).backgroundColor(layer(this.dark))
        LineText({text: row.total + ' 题 · 需巩固 ' + row.wrong + ' · 使用辅助 ' + row.assisted + ' · 待自评 ' + row.self, dark: this.dark})
      }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(16)
    }, (row: ResultRow) => this.by + row.name)
    Row({space: 10}) {
      Action({label: '返回题库', dark: this.dark, onTap: () => this.ws.go('题库')}).layoutWeight(1)
      Action({label: this.ws.hasPlan() ? '回到计划' : '回到首页', kind: 'soft', dark: this.dark,
        onTap: () => this.ws.go(this.ws.hasPlan() ? '计划' : '首页')}).layoutWeight(1)
    }.width('100%')
  }

  @Builder
  More() {
    Action({label: '加载更多', dark: this.dark, kind: 'text', onTap: () => { this.visible += 25; }})
  }

  @Builder
  History() {
    Choice({options: ['全部', '未完成', '已完成'], selected: this.kind, dark: this.dark, select: (v: string) => { this.kind = v; this.listStart = 0; }})
    if (!this.history().length) { Hint({text: '暂无对应的练习记录。', dark: this.dark}) }
    ForEach(this.history().slice(this.listStart, this.listStart + 4), (r: Session) => {
      ItemRow({title: r.title, subtitle: stamp(r.started) + ' · ' + r.mode + ' · ' + r.items.length + ' 题',
        dark: this.dark, value: this.labelSession(r), icon: $r('app.media.ic_clock'),
        onTap: () => this.openRecord(r)})
    }, (r: Session) => r.id)
    this.Page(this.history().length, 4)
  }

  @Builder
  Queue() {
    ItemRow({title: '复习记忆卡片', value: this.ws.space.notes.filter((n: Note) => n.card && n.due <= this.ws.today).length + ' 张',
      icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.ws.go('复习卡片')})
    DropChoice({labels: ['到期', '错题', '收藏'], title: '练习范围', dark: this.dark,
      selected: ['到期', '错题', '收藏'].indexOf(this.queue),
      choose: (i: number) => { this.queue = ['到期', '错题', '收藏'][i]; this.listStart = 0; }})
    if (this.rows().length) {
      Action({label: this.queue + '练习 · ' + this.rows().length + ' 题可选', dark: this.dark, onTap: () => this.ws.compose(this.queue)})
    } else {
      Hint({text: '目前没有' + this.queue + '题，可去题库选择其他练习。', dark: this.dark})
      Action({label: '前往题库', dark: this.dark, onTap: () => this.ws.go('题库')})
    }
    LineText({text: '错题答对后自动移出活动列表，历史错误保留。同日重复答对不会反复延长复习间隔。', dark: this.dark})
    ForEach(this.rows().slice(this.listStart, this.listStart + 3), (q: Edition) => {
      ItemRow({title: brief(q.stem || '图片题'), subtitle: writtenLabel(q) + ' · ' + topicTitle(this.ws.space, q.topics[0] || '') +
        ' · ' + (this.stats.get(q.key)?.due || '尚未练习'), value: '重练', showIcon: false, dark: this.dark,
        onTap: () => this.ws.start([q], this.queue + '练习', '刷题')})
    }, (q: Edition) => q.key)
    this.Page(this.rows().length, 3)
  }

  @Builder
  Ratio(label: string, count: number, total: number) {
    Row() {
      Text(label).fontSize(15).fontColor(ink(this.dark)).layoutWeight(1)
      Text(count + ' / ' + total + '　' + proportion(count, total)).fontSize(14).fontColor(dim(this.dark))
    }.width('100%')
    Progress({value: count, total: Math.max(1, total), type: ProgressType.Linear}).width('100%')
      .color(accent(this.dark)).backgroundColor(layer(this.dark)).style({strokeWidth: 8})
  }

  @Builder
  Analytics(r: Report) {
    Text(this.ws.space.title).fontSize(23).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
    Row() {
      Metric({label: '练习分钟', value: String(r.minutes), dark: this.dark}).layoutWeight(1)
      Metric({label: '独立样本', value: String(r.sample), dark: this.dark}).layoutWeight(1)
      Metric({label: '独立正确率', value: r.rate, dark: this.dark, colorful: true}).layoutWeight(1)
    }.padding(17).width('100%').backgroundColor(panel(this.dark)).borderRadius(19)
    Column({space: 13}) {
      this.Ratio('计划分钟完成', r.completed, r.minutesPlanned)
      this.Ratio('有题知识点', r.covered, r.total)
      this.Ratio('有独立证据', r.diagnosed, r.total)
      this.Ratio('稳定掌握', r.mastered, r.total)
    }.width('100%').padding(18).backgroundColor(panel(this.dark)).borderRadius(17)
    SectionTitle({title: '近七日独立正确率', action: '练习记录', dark: this.dark, onAction: () => this.ws.go('练习记录')})
    Row({space: 5}) {
      ForEach(r.days, (d: WeekRow) => {
        Column({space: 8}) {
          Text(proportion(d.correct, d.tried)).fontSize(12).fontColor(ink(this.dark))
          Stack({alignContent: Alignment.Bottom}) {
            Column().width('100%').height(85).backgroundColor(layer(this.dark)).borderRadius(7)
            Column().width('100%').height(d.tried ? 85 * d.correct / d.tried : 0)
              .backgroundColor(accent(this.dark)).borderRadius(7)
          }.width('68%')
          Text(d.date.slice(5)).fontSize(12).fontColor(dim(this.dark))
        }.layoutWeight(1)
      }, (d: WeekRow) => d.date)
    }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(17)
    LineText({text: '未来 7 日到期量（含今天的积压和卡片）\n' + r.queue.join('　·　'), dark: this.dark})
    if (this.ws.hasPlan()) {
      ItemRow({title: '复习建议', subtitle: '选择知识点，查看证据和下一次练习', icon: $r('app.media.ic_review'),
        dark: this.dark, tag: 'report-advice', onTap: () => this.ws.go('复习建议')})
    }
    SectionTitle({title: '知识点证据', action: '调整计划', dark: this.dark, onAction: () => this.ws.go('调整目标', 'replan')})
    LineText({text: '背题、看过提示、自评不计入独立正确率。至少两道变式独立答对并分别通过延迟复查后，才标记稳定掌握。', dark: this.dark})
    ForEach(this.mastered.slice(this.listStart, this.listStart + 4), (m: Mastery) => {
      ItemRow({title: topicTitle(this.ws.space, m.topic), subtitle: '独立正确 ' + m.right + '/' + m.samples +
        ' · 变式 ' + m.variants + ' · 延迟复查 ' + m.delayed, value: m.label, showIcon: false,
        kind: m.wrong ? 'warn' : '', dark: this.dark, onTap: () => this.ws.go('知识点详情', m.topic)})
    }, (m: Mastery) => m.topic)
    this.Page(this.mastered.length, 4)
  }

  @Builder
  Page(total: number, size: number) {
    if (total > size) {
      Row({space: 10}) {
        Action({label: '上一页', kind: 'neutral', compact: true, dark: this.dark, disabled: !this.listStart,
          onTap: () => { this.listStart -= size; }})
        Text((Math.floor(this.listStart / size) + 1) + ' / ' + Math.ceil(total / size))
          .textAlign(TextAlign.Center).layoutWeight(1).fontSize(14).fontColor(dim(this.dark))
        Action({label: '下一页', kind: 'soft', compact: true, dark: this.dark, disabled: this.listStart + size >= total,
          onTap: () => { this.listStart += size; }})
      }.width('100%')
    }
  }

  build() {
    Column({space: 14}) {
      if (this.ws.router.page === '每日回顾') { DailyReview({ws: this.ws, dark: this.dark, wide: this.wide}) }
      else if (this.record) { this.Summary(this.record) }
      else if (this.report) { this.Analytics(this.report) }
      else if (this.ws.router.page === '练习记录') { this.History() }
      else { this.Queue() }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}
