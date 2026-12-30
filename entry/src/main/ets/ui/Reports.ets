import { Workspace } from '../services/Workspace';
import { current, Space, Edition, Session, ResponseItem, Note, REASONS, topicTitle } from '../domain/Types';
import { summarize, Mastery, Evidence, evidence, selection, candidates, score, sessionOf, answered, answerText } from '../domain/Practice';
import { Report, WeekRow, ResultRow, resultGroups, studyReport } from '../domain/Report';
import { available, editionOf } from '../domain/Bank';
import { shortDay, stamp, proportion, brief, plusDays, dateKey } from '../domain/Common';
import { questionName } from '../model/Validation';
import { pointsLabel } from '../model/Feedback';
import { Action, ItemRow, LineText, SectionTitle, Hint, Metric, Choice, ink, dim, accent, pale, panel, layer,
  danger, warn, sand, rose } from './Controls';

@Component
export struct Reports {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private record: Session | undefined = undefined;
  @State private report: Report | undefined = undefined;
  @State private mastered: Mastery[] = [];
  @State private by: string = '知识点';
  @State private kind: string = '全部';
  @State private queue: string = '到期';
  @State private visible: number = 25;
  @State private due: Edition[] = [];
  @State private wrong: Edition[] = [];
  @State private favorites: Edition[] = [];
  private stats: Map<string, Evidence> = new Map<string, Evidence>();
  private catalog: Map<string, Edition> = new Map<string, Edition>();

  aboutToAppear(): void {
    const s = this.ws.space;
    if (this.ws.router.page === '学习复盘') this.record = sessionOf(s, this.ws.router.id);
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

  private q(key: string): Edition { return this.catalog.get(key) || editionOf(this.ws.space, key); }

  private rows(): Edition[] {
    if (this.queue === '到期') return this.due;
    if (this.queue === '错题') return this.wrong;
    return this.favorites;
  }

  private resultLabel(a: ResponseItem): string {
    if (a.verdict === 'self') return '待自评';
    if (a.verdict === 'partial') return '半对';
    if (a.verdict === 'right') return a.assisted ? '提示后答对' : '正确';
    return answered(a) ? '错误' : '未答';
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

  @Builder
  Summary(r: Session) {
    Text(r.title).fontSize(23).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
    LineText({text: stamp(r.finished) + ' · ' + r.mode + ' · ' + score(r).seconds + ' 秒', dark: this.dark})
    Column({space: 15}) {
      Text(this.labelSession(r)).fontSize(38).fontWeight(FontWeight.Bold).fontColor(accent(this.dark))
      LineText({text: '折算 ' + score(r).points + ' / ' + score(r).graded + ' 题 · 共 ' + score(r).total +
        ' 题，未答计错，半对计 0.5，待自评暂不计分。', dark: this.dark})
      Row() {
        Metric({label: '独立作答', value: String(score(r).independent), dark: this.dark}).layoutWeight(1)
        Metric({label: '错误', value: String(score(r).wrong), dark: this.dark}).layoutWeight(1)
        Metric({label: '半对', value: String(score(r).partial), dark: this.dark}).layoutWeight(1)
        Metric({label: '待自评', value: String(score(r).self), dark: this.dark}).layoutWeight(1)
      }.width('100%')
    }.width('100%').padding(20).backgroundColor(panel(this.dark)).borderRadius(20)
    if (score(r).self) {
      Action({label: '完成自评', dark: this.dark, onTap: () => this.ws.go('复盘', r.id,
        String(r.items.findIndex((a: ResponseItem) => a.verdict === 'self')))})
    }
    Row({space: 10}) {
      Action({label: '逐题复盘', dark: this.dark, onTap: () => this.ws.go('复盘', r.id)}).layoutWeight(1)
      Action({label: '回到学习', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('学习')}).layoutWeight(1)
    }
    if (this.wrong.length) {
      ItemRow({title: '错题重练', subtitle: '本空间 ' + this.wrong.length + ' 题 · 预计 ' + this.wrong.length * 2 + ' 分钟',
        dark: this.dark, icon: $r('app.media.ic_mistake'), kind: 'warn', onTap: () => this.ws.compose('错题')})
    }
    SectionTitle({title: '掌握情况', action: '重排计划', dark: this.dark, onAction: () => this.ws.go('调整目标', 'replan')})
    Choice({options: ['知识点', '题型'], selected: this.by, dark: this.dark, select: (s: string) => { this.by = s; }})
    ForEach(resultGroups(this.ws.space, r, this.by === '题型'), (row: ResultRow) => {
      Column({space: 10}) {
        Row() {
          Text(row.name).layoutWeight(1).fontSize(16).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
          Text(proportion(row.points, row.total - row.self)).fontSize(16).fontColor(accent(this.dark))
        }.width('100%')
        Progress({value: row.points * 2, total: Math.max(1, (row.total - row.self) * 2), type: ProgressType.Linear})
          .width('100%').color(accent(this.dark)).backgroundColor(layer(this.dark))
        LineText({text: row.total + ' 题 · 需巩固 ' + row.wrong + ' · 用过提示 ' + row.assisted + ' · 待自评 ' + row.self, dark: this.dark})
      }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(16)
    }, (row: ResultRow) => this.by + row.name)
    SectionTitle({title: '逐题记录', dark: this.dark})
    ForEach(r.items.slice(0, this.visible), (a: ResponseItem, i: number) => {
      ItemRow({title: (i + 1) + '. ' + brief(this.q(a.key).stem), subtitle: 'v' + this.q(a.key).revision + ' · ' +
        (a.reason || answerText(a) || '未作答') + ' · ' + a.seconds + ' 秒', showIcon: false, dark: this.dark,
        value: this.resultLabel(a), kind: a.verdict === 'right' ? '' : 'warn',
        onTap: () => this.ws.go('复盘', r.id, String(i))})
    }, (a: ResponseItem) => a.key)
    if (this.visible < r.items.length) { this.More() }
  }

  @Builder
  More() {
    Action({label: '加载更多', dark: this.dark, kind: 'text', onTap: () => { this.visible += 25; }})
  }

  @Builder
  History() {
    Choice({options: ['全部', '未完成', '已完成'], selected: this.kind, dark: this.dark, select: (v: string) => { this.kind = v; }})
    if (!this.history().length) { Hint({text: '暂无对应的练习记录。', dark: this.dark}) }
    ForEach(this.history().slice(0, this.visible), (r: Session) => {
      ItemRow({title: r.title, subtitle: stamp(r.started) + ' · ' + r.mode + ' · ' + r.items.length + ' 题',
        dark: this.dark, value: this.labelSession(r), icon: $r('app.media.ic_clock'),
        onTap: () => this.ws.go(r.finished ? r.mode === '背题' ? '复盘' : '学习复盘' : '答题', r.id)})
    }, (r: Session) => r.id)
    if (this.visible < this.history().length) { this.More() }
  }

  @Builder
  Queue() {
    ItemRow({title: '复习记忆卡片', value: this.ws.space.notes.filter((n: Note) => n.card && n.due <= this.ws.today).length + ' 张',
      icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.ws.go('复习卡片')})
    Choice({options: ['到期', '错题', '收藏'], selected: this.queue, dark: this.dark, select: (x: string) => { this.queue = x; }})
    if (this.rows().length) {
      Action({label: this.queue + '练习 · ' + this.rows().length + ' 题可选', dark: this.dark, onTap: () => this.ws.compose(this.queue)})
    } else {
      Hint({text: '目前没有' + this.queue + '题，可去题库选择其他练习。', dark: this.dark})
      Action({label: '前往题库', dark: this.dark, onTap: () => this.ws.go('题库')})
    }
    LineText({text: '错题答对后自动移出活动列表，历史错误保留。同日重复答对不会反复延长复习间隔。', dark: this.dark})
    ForEach(this.rows().slice(0, this.visible), (q: Edition) => {
      ItemRow({title: brief(q.stem || '图片题'), subtitle: questionName(q.type) + ' · ' + topicTitle(this.ws.space, q.topics[0] || '') +
        ' · ' + (this.stats.get(q.key)?.due || '尚未练习'), value: '重练', showIcon: false, dark: this.dark,
        onTap: () => this.ws.start([q], this.queue + '练习', '刷题')})
    }, (q: Edition) => q.key)
    if (this.visible < this.rows().length) { this.More() }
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
    SectionTitle({title: '知识点证据', action: '调整计划', dark: this.dark, onAction: () => this.ws.go('调整目标', 'replan')})
    LineText({text: '背题、看过提示、自评不计入独立正确率。至少两道变式独立答对并分别通过延迟复查后，才标记稳定掌握。', dark: this.dark})
    ForEach(this.mastered, (m: Mastery) => {
      ItemRow({title: topicTitle(this.ws.space, m.topic), subtitle: '独立正确 ' + m.right + '/' + m.samples +
        ' · 变式 ' + m.variants + ' · 延迟复查 ' + m.delayed, value: m.label, showIcon: false,
        kind: m.wrong ? 'warn' : '', dark: this.dark, onTap: () => this.ws.go('知识点详情', m.topic)})
    }, (m: Mastery) => m.topic)
  }

  build() {
    Column({space: 14}) {
      if (this.record) { this.Summary(this.record) }
      else if (this.report) { this.Analytics(this.report) }
      else if (this.ws.router.page === '练习记录') { this.History() }
      else { this.Queue() }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}
