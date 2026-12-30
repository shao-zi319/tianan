import { topicOffset } from '../domain/SourcePositions';
import { BankExamples } from './BankExamples';
import { DropChoice } from './DropChoice';
import { PlanActions, openPlanTask, reviewPlanTask } from './PlanActions';
import { planWindow, PlanWindow, periodGoal } from '../domain/Schedule';
import { ScheduleGrid } from './ScheduleGrid';
import { TopicAudit } from './TopicAudit';
import { TopicEdge } from '../domain/Types';
import { Branch, branches, pathsOf, traitLabel, belongsTo } from '../domain/TopicMap';
import { Workspace } from '../services/Workspace';
import { current, GoalVersion, Plan, Space, Task, Topic, Paper, activePlan, Activity, Note, newNote, newTopic,
  topicTitle } from '../domain/Types';
import { changesSince } from '../domain/PlanDiff';
import { restorePlan } from '../domain/Planner';
import { searchChunks, cite, chunkOf } from '../domain/Library';
import { coverage, Coverage } from '../domain/Bank';
import { summarize, Mastery, practiceProgress, remainingTask } from '../domain/Practice';
import { dateKey, shortDay, stamp, copy, brief, plusDays, validDay } from '../domain/Common';
import { ReviewText } from '../pages/ReviewText';
import { Action, ItemRow, LineText, Hint, SectionTitle, Metric, ink, dim, panel, pale, accent,
  warn } from './Controls';

@Component
export struct PlanViews {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State scope: string = '全部';
  @State private windowRows: PlanWindow = planWindow([], [], '全部', dateKey());
  @State private completedCount: number = 0;
  private scopes: string[] = ['全部', '周历', '月历', '未完成'];
  @State private startRow: number = 0;
  @State private editingDates: boolean = false;
  private pageSize: number = 2;
  @State selected: string = dateKey();
  @State display: string = '目录';
  @State tree: Branch[] = [];
  private structures: string[] = ['目录', '前置图', '薄弱点', '覆盖检查'];
  @State private chapterIndex: number = 0;
  @State private catalogStart: number = 0;
  @State private detailIndex: number = 0;
  @State private detailPage: number = 0;
  private detailSections: string[] = ['本节学习', '知识点档案', '关联资料', '笔记与课堂'];
  @State topic: Topic = newTopic();
  @State task: Task | undefined = undefined;
  @State stats: Mastery[] = [];
  @State coverageRows: Coverage[] = [];
  @State done: string[] = [];
  @State zoom: number = 1;
  @State private anchorScale: number = 1;
  @State plan: Plan | undefined = undefined;
  @State compareId: string = '';
  @State changes: string[] = [];
  @State changeCount: number = 10;

  private comparePlan(p: Plan): void {
    const currentPlan = activePlan(this.ws.space);
    if (!currentPlan) return;
    if (this.compareId === p.id) { this.compareId = ''; return; }
    this.changes = changesSince(this.ws.space, p, currentPlan);
    this.changeCount = 10;
    this.compareId = p.id;
  }

  aboutToAppear(): void {
    if (this.ws.router.page === '学习计划') {
      const saved = this.ws.router.detail.split('/');
      if (saved[0] === 'schedule' && this.scopes.includes(saved[1]) && validDay(saved[2])) {
        this.scope = saved[1];
        this.selected = saved[2];
        this.startRow = Math.max(0, Number(saved[3]) || 0);
      }
    }
    this.refreshPlan();
    if (this.ws.router.page === '知识结构') {
      this.tree = branches(current(this.ws.space).topics);
      const saved = this.ws.router.detail.split('/');
      if (this.structures.includes(saved[0])) this.display = saved[0];
      this.chapterIndex = this.tree[Number(saved[1])] ? Number(saved[1]) : 0;
      this.catalogStart = Math.max(0, Number(saved[2]) || 0);
      if (this.catalogStart >= (this.display === '目录' ? this.tree[this.chapterIndex]?.topics.length || 0 : this.graphRows().length)) {
        this.catalogStart = 0;
      }
    }
  }

  private refreshPlan(): void {
    const active = activePlan(this.ws.space);
    if (active) {
      const progress = practiceProgress(this.ws.space);
      const p = copy(active);
      p.tasks = p.tasks.map((t: Task) => t.kind === '练习' &&
        (progress.byTask.get(t.id)?.size || 0) < t.count ? remainingTask(t, progress) : t);
      this.plan = p;
    }
    this.stats = summarize(this.ws.space);
    this.coverageRows = coverage(this.ws.space);
    this.topic = current(this.ws.space).topics.find((t: Topic) => belongsTo(t, this.ws.router.id)) || newTopic();
    this.task = this.plan?.tasks.find((t: Task) => t.id === this.ws.router.detail);
    this.done = this.ws.space.activity.map((a: Activity) => a.task);
    if (this.plan && this.ws.router.page === '学习计划') {
      const completed = new Set<string>(this.done);
      this.completedCount = this.plan.tasks.filter((t: Task) => completed.has(t.id)).length;
      this.windowRows = planWindow(this.plan.tasks, this.done, this.scope, this.selected);
      if (this.startRow >= this.windowRows.rows.length) this.startRow = 0;
    }
  }

  private metric(id: string): string {
    return this.stats.find((m: Mastery) => m.topic === id)?.label || '未诊断';
  }

  private rememberDate(): void {
    this.ws.remember('schedule/' + this.scope + '/' + this.selected + '/' + this.startRow);
  }

  private move(scope: string, date: string): void {
    if (!this.plan || !validDay(date)) return;
    this.scope = scope;
    this.selected = date;
    this.startRow = 0;
    this.windowRows = planWindow(this.plan.tasks, this.done, scope, date);
    this.rememberDate();
  }

  private target(p: Plan): string {
    const original = activePlan(this.ws.space) || p;
    return (this.scope === '周历' ? '周目标 · ' : '月目标 · ') +
      periodGoal(original, this.windowRows, current(this.ws.space).topics);
  }

  private totals(): string {
    const r = this.windowRows;
    if (!r.rows.length) return '这段时间暂无学习安排。';
    return '已完成 ' + r.completed + ' / ' + r.rows.length + ' 项 · 还需 ' + r.left + ' 分钟' +
      (r.count ? ' · ' + r.count + ' 题' : '');
  }

  private changeState(state: string): void {
    if (this.ws.commit((s: Space) => { s.state = state; })) this.ws.go('学习');
  }

  private restore(p: Plan): void {
    this.getUIContext().showAlertDialog({title: '恢复这份计划？',
      message: '将恢复 ' + stamp(p.created) + ' 的目标、知识点和日期。当前计划也会保留为历史版本，作答记录不变。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '恢复', action: () => {
        if (this.ws.commit((s: Space) => restorePlan(s, p), '已恢复计划')) this.ws.go('学习');
      }}
    });
  }

  private open(t: Task): void {
    if (this.done.includes(t.id)) reviewPlanTask(this.ws, t);
    else openPlanTask(this.ws, t);
  }

  private sourceText(t: Topic): string {
    if (t.source) return chunkOf(this.ws.space, t.source)?.text.slice(t.sourceOffset || 0) || '';
    return searchChunks(this.ws.space, t.title, '', 1)[0]?.text || '';
  }

  private citation(t: Topic): string {
    return t.source || searchChunks(this.ws.space, t.title, '', 1)[0]?.id || '';
  }

  private matching(t: Topic): number {
    return this.coverageRows.find((c: Coverage) => c.topic.id === t.id)?.ready || 0;
  }

  private sources(t: Topic): string {
    const count = this.coverageRows.find((c: Coverage) => c.topic.id === t.id)?.sources || 0;
    return count > 0 ? count + ' 处引用' : '待补资料';
  }

  private planLabel(p: Plan): string {
    const v = this.ws.space.versions.find((v: GoalVersion) => v.id === p.goalVersion);
    return (v?.goal.title || '') + ' · ' + (v?.goal.weekdays || 0) + ' 分钟/工作日 · ' +
      p.tasks.length + ' 项任务 · 缺 ' + p.missing.length + ' 个知识点';
  }

  private graphRows(): Topic[] {
    const topics = current(this.ws.space).topics;
    if (this.display !== '薄弱点') return topics;
    return topics.filter((t: Topic) => !['稳定掌握', '初步掌握'].includes(this.metric(t.id)));
  }

  @Builder
  Details(v: GoalVersion) {
    Text(v.goal.title).fontColor(ink(this.dark)).fontSize(25).fontWeight(FontWeight.Bold)
    LineText({text: v.goal.type + ' · ' + this.ws.space.state + ' · ' + (v.goal.deadline || '长期学习'), dark: this.dark})
    if (v.goal.ability) { LineText({text: v.goal.ability, tone: 'ink', dark: this.dark, scaleVp: 16}) }
    Row({space: 10}) {
      Action({label: '调整目标', dark: this.dark, onTap: () => this.ws.go('调整目标')}).layoutWeight(1)
      Action({label: 'AI 规划', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('AI 规划')}).layoutWeight(1)
    }.width('100%')
    ItemRow({title: '学习计划', dark: this.dark, icon: $r('app.media.ic_clock'),
      subtitle: '工作日 ' + v.goal.weekdays + ' 分钟 · 周末 ' + v.goal.weekends + ' 分钟 · 预留 ' + v.goal.reserve + '%',
      onTap: () => this.ws.go('学习计划')})
    ItemRow({title: '知识结构', dark: this.dark, subtitle: '共 ' + v.topics.length + ' 个知识点 · 目录、前置关系与薄弱点',
      onTap: () => this.ws.go('知识结构')})
    ItemRow({title: '基线诊断', dark: this.dark, icon: $r('app.media.ic_review'),
      subtitle: '优先覆盖不同知识点，独立作答后可据此重排', onTap: () => this.ws.compose('诊断')})
    SectionTitle({title: '目标档案', dark: this.dark})
    Column({space: 10}) {
      LineText({text: v.origin + ' · ' + stamp(v.time), dark: this.dark, tone: 'accent'})
      if (v.goal.target) { LineText({text: '目标　' + v.goal.target, dark: this.dark, tone: 'ink'}) }
      LineText({text: '基础　' + (v.goal.basis || '待诊断') + ' · ' + v.goal.preference, dark: this.dark})
      LineText({text: '范围　' + (v.goal.scope || '尚未指定'), dark: this.dark})
      LineText({text: '来源　' + (v.goal.source || '尚未添加'), dark: this.dark})
      LineText({text: v.goal.verified ? '已由本人核对 · ' + v.goal.verified : '外部考试信息待本人核实',
        dark: this.dark, tone: v.goal.verified ? 'accent' : 'warn'})
    }.width('100%').padding(18).backgroundColor(panel(this.dark)).borderRadius(17)
    SectionTitle({title: '空间管理', dark: this.dark})
    if (this.ws.space.planId) {
      Row({space: 10}) {
        Action({label: this.ws.space.state === '学习中' ? '暂停学习' : '恢复学习', dark: this.dark, kind: 'neutral',
          onTap: () => this.changeState(this.ws.space.state === '学习中' ? '已暂停' : '学习中')}).layoutWeight(1)
        if (this.ws.space.state !== '已归档') {
          Action({label: '完成并归档', dark: this.dark, kind: 'neutral',
            onTap: () => this.changeState('已归档')}).layoutWeight(1)
        }
      }
    }
    Action({label: '备份与恢复', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('备份与恢复')})
  }

  @Builder
  Schedule(p: Plan) {
    Text(this.ws.space.title).fontColor(ink(this.dark)).fontSize(23).fontWeight(FontWeight.Bold)
    LineText({text: p.start + ' 至 ' + p.end + ' · ' + p.reason, dark: this.dark})
    Row() {
      Metric({label: '已完成', value: this.completedCount + '/' + p.tasks.length, dark: this.dark}).layoutWeight(1)
      Metric({label: '预计分钟', value: String(p.required), dark: this.dark}).layoutWeight(1)
      Metric({label: '未完整覆盖', value: String(p.missing.length), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(14).backgroundColor(panel(this.dark)).borderRadius(17)
    if (p.stages?.length) {
      LineText({text: '学习阶段 · AI 建议\n' + (p.stages || []).join('\n'), dark: this.dark})
    }
    if (p.missing.length) {
      Hint({text: '待调整：' + p.missing.map((id: string) => topicTitle(this.ws.space, id)).join('、'), warning: true, dark: this.dark})
    }
    SectionTitle({title: '学习日程', action: this.editingDates ? '收起调整' : '管理计划', dark: this.dark,
      onAction: () => { this.editingDates = !this.editingDates; }})
    if (this.editingDates) {
      ItemRow({title: '重排未来', subtitle: '根据作答记录和可用时间重新规划', dark: this.dark,
        icon: $r('app.media.ic_plan'), onTap: () => this.ws.go('调整目标', 'replan')})
      ItemRow({title: '改期或请假', subtitle: '调整某天的可用时间', dark: this.dark,
        icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('调整目标', 'today')})
      ItemRow({title: '复习日程', subtitle: p.routine || '灵活推荐', dark: this.dark,
        icon: $r('app.media.ic_review'), onTap: () => this.ws.go('复习日程')})
      if (this.ws.space.papers.some((p: Paper) => !p.archived)) {
        ItemRow({title: '用卷进度', subtitle: '按卷查看关联考点、已答题目和到期复习', tag: 'schedule-banks',
          icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.ws.go('用卷进度')})
      }
      ItemRow({title: '历史版本', subtitle: '比较或恢复保留的计划', dark: this.dark,
        icon: $r('app.media.ic_layers'), onTap: () => this.ws.go('计划版本')})
    } else {
      DropChoice({title: '查看', labels: this.scopes, selected: this.scopes.indexOf(this.scope), dark: this.dark,
        tag: 'schedule-view', choose: (i: number) => this.move(this.scopes[i], ['周历', '月历'].includes(this.scope) &&
          ['周历', '月历'].includes(this.scopes[i]) ? this.selected : this.ws.today)})
      if (this.scope === '周历') {
        Row({space: 6}) {
          Action({label: '上周', compact: true, kind: 'neutral', dark: this.dark,
            onTap: () => this.move('周历', plusDays(this.selected, -7))})
          Text(this.windowRows.start.slice(5) + ' 至 ' + this.windowRows.end.slice(5))
            .textAlign(TextAlign.Center).layoutWeight(1).fontSize(16).fontColor(ink(this.dark))
            .fontWeight(FontWeight.Bold).onClick(() => this.move('周历', this.ws.today)).accessibilityText('回到本周')
          Action({label: '下周', compact: true, kind: 'neutral', dark: this.dark,
            onTap: () => this.move('周历', plusDays(this.selected, 7))})
        }.width('100%')
      }
      if (this.scope === '周历' || this.scope === '月历') {
        if (this.windowRows.rows.length) {
          LineText({text: this.target(p), dark: this.dark, tone: 'ink'})
        }
        LineText({text: this.totals(), dark: this.dark, tone: 'accent'})
      }
      if (this.scope === '月历') {
        ScheduleGrid({ws: this.ws, dark: this.dark, monthDate: this.selected, tasks: p.tasks, completed: this.done,
          viewed: (date: string) => this.move('月历', date), open: (task: Task) => this.open(task),
          changed: (date: string) => { this.selected = date; this.refreshPlan(); this.rememberDate(); }})
      } else {
        if (!this.windowRows.rows.length && this.scope !== '周历') {
          LineText({text: this.scope === '未完成' ? '所有已排任务都完成了。' : '暂无匹配的安排。', dark: this.dark})
        }
        ForEach(this.windowRows.rows.slice(this.startRow, this.startRow + this.pageSize), (t: Task, i: number) => {
          if (i === 0 || this.windowRows.rows[this.startRow + i - 1]?.date !== t.date) {
            Text(shortDay(t.date) + (t.date === this.ws.today ? '　今天' : '')).fontColor(accent(this.dark))
              .fontSize(15).fontWeight(FontWeight.Medium).margin({top: 8})
          }
          ItemRow({title: t.kind + ' · ' + t.title, subtitle: t.minutes + ' 分钟' + (t.count ? ' · ' + t.count + ' 题' : '') +
            (t.locked ? ' · 固定' : ''), dark: this.dark, value: this.done.includes(t.id) ? t.kind === '练习' ?
              '已完成 · 复盘' : '已完成' : t.date < this.ws.today ? '待补' : '',
            showIcon: false, onTap: () => this.open(t)})
        }, (t: Task, i: number) => this.scope + i + t.id + t.date + t.minutes)
        if (this.windowRows.rows.length > this.pageSize) {
          Row({space: 10}) {
            Action({label: '上一页', compact: true, kind: 'neutral', dark: this.dark, disabled: !this.startRow,
              onTap: () => { this.startRow -= this.pageSize; this.rememberDate(); }})
            Text((Math.floor(this.startRow / this.pageSize) + 1) + ' / ' + Math.ceil(this.windowRows.rows.length / this.pageSize))
              .textAlign(TextAlign.Center).layoutWeight(1).fontSize(14).fontColor(dim(this.dark))
            Action({label: '下一页', compact: true, kind: 'soft', dark: this.dark,
              disabled: this.startRow + this.pageSize >= this.windowRows.rows.length,
              onTap: () => { this.startRow += this.pageSize; this.rememberDate(); }})
          }.width('100%')
        }
      }
    }
  }

  @Builder
  Versions() {
    Hint({text: '恢复计划会同时恢复当时的目标档案和知识结构。练习历史与笔记仍可查看。', dark: this.dark})
    ForEach(this.ws.space.plans.slice().reverse().slice(this.catalogStart, this.catalogStart + 3), (p: Plan, i: number) => {
      Column({space: 9}) {
        Text('版本 ' + (this.ws.space.plans.length - this.catalogStart - i) + ' · ' + p.reason).fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
        LineText({text: stamp(p.created) + ' · 截至 ' + p.end, dark: this.dark})
        LineText({text: this.planLabel(p), dark: this.dark, tone: 'ink'})
        if (p.id === this.ws.space.planId) { LineText({text: '当前版本', dark: this.dark, tone: 'accent'}) }
        else {
          Row({space: 6}) {
            Action({label: this.compareId === p.id ? '收起对比' : '与当前对比', kind: 'soft', dark: this.dark, compact: true,
              onTap: () => this.comparePlan(p)})
            Action({label: '恢复此计划', kind: 'neutral', dark: this.dark, compact: true, onTap: () => this.restore(p)})
          }.width('100%')
          if (this.compareId === p.id) {
            LineText({text: '从这个版本到当前计划', dark: this.dark, tone: 'accent'})
            ForEach(this.changes.slice(0, this.changeCount), (row: string) => { LineText({text: row, dark: this.dark}) },
              (row: string, j: number) => j + '/' + row)
            if (this.changeCount < this.changes.length) {
              Action({label: '更多变化', kind: 'text', dark: this.dark, onTap: () => { this.changeCount += 20; }})
            }
          }
        }
      }.padding(18).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(17)
    }, (p: Plan) => p.id)
    this.CatalogPages(this.ws.space.plans.length, 3)
  }

  private showPage(start: number): void {
    this.catalogStart = start;
    this.compareId = '';
    this.ws.remember(this.display + '/' + this.chapterIndex + '/' + this.catalogStart);
    this.ws.jump();
  }

  @Builder
  CatalogPages(total: number, size: number) {
    if (total > size) {
      Row({space: 10}) {
        Action({label: '上一页', kind: 'neutral', compact: true, dark: this.dark, disabled: !this.catalogStart,
          onTap: () => this.showPage(this.catalogStart - size)})
        Text((Math.floor(this.catalogStart / size) + 1) + ' / ' + Math.ceil(total / size)).fontSize(14)
          .fontColor(dim(this.dark)).textAlign(TextAlign.Center).layoutWeight(1)
        Action({label: '下一页', kind: 'soft', compact: true, dark: this.dark, disabled: this.catalogStart + size >= total,
          onTap: () => this.showPage(this.catalogStart + size)})
      }.width('100%')
    }
  }

  @Builder
  Directory() {
    if (this.tree.length) {
      DropChoice({title: '章节', labels: this.tree.map((row: Branch) => row.path + ' · ' + row.topics.length + ' 项'),
        selected: this.chapterIndex, dark: this.dark, tag: 'chapter-view', choose: (index: number) => {
          this.chapterIndex = index;
          this.showPage(0);
        }})
      ForEach(this.tree[this.chapterIndex].topics.slice(this.catalogStart, this.catalogStart + 3), (t: Topic) => {
        ItemRow({title: t.title, showIcon: false, dark: this.dark, value: this.metric(t.id),
          subtitle: (t.concept ? t.concept + ' · ' : '') + this.matching(t) + ' 道题' +
            (t.skills?.length ? ' · ' + t.skills.length + ' 项技能' : '') +
            ' · ' + this.sources(t) + (t.skipped ? ' · 已跳过' : ''),
          onTap: () => this.ws.go('知识点详情', t.id)})
      }, (t: Topic) => this.chapterIndex + '/' + t.id)
      this.CatalogPages(this.tree[this.chapterIndex].topics.length, 3)
    }
  }

  @Builder
  MapView() {
    Row({space: 10}) {
      Action({label: '编辑结构', dark: this.dark, onTap: () => this.ws.go('调整目标', 'map')}).layoutWeight(1)
      Action({label: 'AI 拟稿', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('AI 规划')}).layoutWeight(1)
    }
    DropChoice({title: '查看', labels: this.structures, selected: this.structures.indexOf(this.display),
      dark: this.dark, tag: 'structure-view', choose: (index: number) => {
        this.display = this.structures[index];
        this.showPage(0);
      }})
    if (this.display === '目录') { this.Directory() }
    else if (this.display === '覆盖检查') {
      TopicAudit({ws: this.ws, dark: this.dark, rows: this.coverageRows, evidence: this.stats})
    } else if (this.display === '前置图') {
      LineText({text: '从左到右依次学习，双指缩放或横向滑动。', dark: this.dark})
      Scroll() {
        Column({space: 16}) {
          ForEach(this.graphRows().slice(this.catalogStart, this.catalogStart + 3), (t: Topic) => {
            Row({space: 10}) {
              Column({space: 6}) {
                if (!t.requires.length) {
                  Text('起点').fontColor(dim(this.dark)).fontSize(14 * this.zoom)
                }
                ForEach(t.requires, (id: string) => {
                  Text(topicTitle(this.ws.space, id)).fontSize(14 * this.zoom).fontColor(ink(this.dark))
                    .backgroundColor(panel(this.dark)).borderRadius(12).padding(12).onClick(() => this.ws.go('知识点详情', id))
                })
              }.width(134 * this.zoom)
              Text('⟶').fontSize(20 * this.zoom).fontColor(accent(this.dark))
              Text(t.title).fontSize(15 * this.zoom).fontWeight(FontWeight.Bold).fontColor(accent(this.dark))
                .width(157 * this.zoom).padding(15).borderRadius(13).backgroundColor(pale(this.dark))
                .onClick(() => this.ws.go('知识点详情', t.id))
              if (t.links?.length) {
                Column({space: 6}) {
                  ForEach(t.links || [], (link: TopicEdge) => {
                    Text(link.kind + ' · ' + topicTitle(this.ws.space, link.target)).fontSize(14 * this.zoom)
                      .fontColor(ink(this.dark)).backgroundColor(panel(this.dark)).borderRadius(12).padding(12)
                      .onClick(() => this.ws.go('知识点详情', link.target))
                  }, (link: TopicEdge) => link.kind + link.target)
                }.width(168 * this.zoom)
              }
            }
          }, (t: Topic) => t.id)
        }.alignItems(HorizontalAlign.Start)
      }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start)
        .gesture(PinchGesture().onActionStart(() => { this.anchorScale = this.zoom; })
          .onActionUpdate((e: GestureEvent) => { this.zoom = Math.max(0.8, Math.min(2, this.anchorScale * e.scale)); }))
      this.CatalogPages(this.graphRows().length, 3)
    } else {
      ForEach(this.graphRows().slice(this.catalogStart, this.catalogStart + 5), (t: Topic, i: number) => {
        if (i === 0 || this.graphRows()[this.catalogStart + i - 1].module !== t.module) {
          SectionTitle({title: t.module || '未分组', dark: this.dark})
        }
        ItemRow({title: t.title, subtitle: this.sources(t) + ' · ' + this.matching(t) + ' 道题' +
          (t.skipped ? ' · 已跳过' : ''), dark: this.dark, value: this.metric(t.id), showIcon: false,
          onTap: () => this.ws.go('知识点详情', t.id)})
      }, (t: Topic) => this.display + t.id)
      this.CatalogPages(this.graphRows().length, 4)
    }
    if (this.display !== '覆盖检查' && !this.graphRows().length) {
      Hint({text: this.display === '薄弱点' ? '暂无待巩固的知识点。' : '还没有知识点，可手工添加或让 AI 根据资料拟稿。', dark: this.dark})
    }
  }

  @Builder
  Excerpt(t: Topic) {
    if (this.sourceText(t)) {
      Column({space: 13}) {
        LineText({text: (t.source ? '指定资料 · ' : '关键词匹配 · ') + cite(this.ws.space, this.citation(t)),
          dark: this.dark, tone: 'accent'})
        ReviewText({content: this.sourceText(t), dark: this.dark, textSize: 17})
        Action({label: '定位原文', kind: 'soft', compact: true, dark: this.dark,
          onTap: () => this.ws.go('阅读资料', chunkOf(this.ws.space, this.citation(t))?.source || '', this.citation(t), false, topicOffset(t, this.citation(t)))})
      }.padding(18).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(17)
    } else {
      BankExamples({ws: this.ws, dark: this.dark, topic: t.id})
    }
  }

  @Builder
  TopicDetail(t: Topic) {
    LineText({text: pathsOf(t).join('\n') + ' · ' + t.minutes + ' 分钟 · ' + this.metric(t.id),
      dark: this.dark, tone: 'accent'})
    Text(t.title).fontSize(25).fontColor(ink(this.dark)).fontWeight(FontWeight.Bold)
    DropChoice({title: '查看', tag: 'topic-view', dark: this.dark, labels: this.detailSections, selected: this.detailIndex,
      choose: (index: number) => { this.detailIndex = index; this.detailPage = 0; this.ws.jump(); }})
    if (this.detailIndex === 0) {
      Row({space: 10}) {
        Action({label: '进入学习台', tag: 'open-topic-desk', kind: 'soft', dark: this.dark,
          onTap: () => this.ws.go('学习台', t.id, t.id + '///' + (this.task?.id || ''))}).layoutWeight(1)
        Action({label: '互动课堂', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('互动课堂', t.id)}).layoutWeight(1)
      }.width('100%')
      LineText({text: t.objective || '完成本节学习后，尝试不看资料独立解答相关练习。', dark: this.dark, tone: 'ink', scaleVp: 16})
      this.Excerpt(t)
      PlanActions({ws: this.ws, dark: this.dark, topic: t.id, task: this.task?.id || ''})
    } else if (this.detailIndex === 1) {
      SectionTitle({title: '知识点档案', action: '调整', dark: this.dark,
        onAction: () => this.ws.go('调整目标', 'map', t.id)})
      LineText({text: '目标 v' + this.ws.space.versions.length + (this.plan?.goalVersion === current(this.ws.space).id ?
        ' · 已确认' : ' · 待确认') + ' · ' + current(this.ws.space).origin, dark: this.dark})
      if (traitLabel(t)) { LineText({text: traitLabel(t), dark: this.dark, tone: 'ink'}) }
      if (t.skills?.length) { LineText({text: '技能 · ' + (t.skills || []).join('、'), dark: this.dark}) }
      if (t.outlines?.length) { LineText({text: '大纲 · ' + (t.outlines || []).join('、'), dark: this.dark}) }
      SectionTitle({title: '掌握证据', dark: this.dark})
      ForEach(this.stats.filter((m: Mastery) => m.topic === t.id), (m: Mastery) => {
        LineText({text: '自评 · ' + t.confidence + '\n独立作答 ' + m.samples + ' 次，正确 ' + m.right + ' 次。已独立答对 ' +
          m.variants + ' 道不同题目，完成延迟复查 ' + m.delayed + ' 道。', dark: this.dark})
      })
      ForEach(this.references(t).slice(this.detailPage, this.detailPage + 4), (link: TopicEdge) => {
        ItemRow({title: link.kind + ' · ' + topicTitle(this.ws.space, link.target), dark: this.dark, showIcon: false,
          value: this.metric(link.target), onTap: () => this.ws.go('知识点详情', link.target)})
      }, (link: TopicEdge) => link.kind + link.target)
      this.DetailPages(this.references(t).length)
    } else if (this.detailIndex === 2) {
      this.Excerpt(t)
      ForEach((t.extraSources || []).slice(this.detailPage, this.detailPage + 4), (key: string) => {
        ItemRow({title: cite(this.ws.space, key), dark: this.dark, icon: $r('app.media.ic_book'),
          onTap: () => this.ws.go('阅读资料', chunkOf(this.ws.space, key)?.source || '', key, false, topicOffset(t, key))})
      }, (key: string) => key)
      this.DetailPages(t.extraSources?.length || 0)
      Action({label: '资料与笔记', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('资料')})
    } else {
      Row({space: 10}) {
        Action({label: '写笔记', dark: this.dark, kind: 'soft', onTap: () => {
          const note = newNote(t.id, this.citation(t));
          if (note.citation) note.sourceOffset = topicOffset(t, note.citation);
          this.ws.pendingNote = note;
          this.ws.go('编辑笔记');
        }}).layoutWeight(1)
        Action({label: '问 AI 导师', dark: this.dark, kind: 'neutral',
          onTap: () => this.ws.tutor('分步讲解', t.id, this.citation(t))}).layoutWeight(1)
      }
      ForEach(this.topicNotes(t).slice(this.detailPage, this.detailPage + 4), (note: Note) => {
        ItemRow({title: note.title, subtitle: brief(note.body), dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => { if (note.title.startsWith('课堂 · ')) this.ws.go('互动课堂', t.id, note.id); else this.ws.go('编辑笔记', note.id); }})
      }, (n: Note) => n.id)
      if (!this.topicNotes(t).length) { LineText({text: '还没有本节笔记。可以先记下疑问，或从课堂保存内容。', dark: this.dark}) }
      this.DetailPages(this.topicNotes(t).length)
    }
  }

  private references(t: Topic): TopicEdge[] {
    const links = (t.links || []).slice();
    for (const id of t.requires) links.push({kind: '前置', target: id});
    return links;
  }

  private topicNotes(t: Topic): Note[] {
    return this.ws.space.notes.filter((n: Note) => belongsTo(t, n.topic));
  }

  @Builder
  DetailPages(total: number) {
    if (total > 4) {
      DropChoice({title: '翻页', dark: this.dark, selected: Math.floor(this.detailPage / 4),
        labels: this.detailLabels(total), choose: (i: number) => { this.detailPage = 4 * i; this.ws.jump(); }})
    }
  }

  private detailLabels(total: number): string[] {
    const labels: string[] = [];
    for (let i = 0; i < total; i += 4) labels.push('第 ' + (i + 1) + ' 至 ' + Math.min(total, i + 4) + ' 项');
    return labels;
  }

  build() {
    Column({space: 14}) {
      if (this.ws.router.page === '目标详情') { this.Details(current(this.ws.space)) }
      else if (this.ws.router.page === '计划版本') { this.Versions() }
      else if (this.ws.router.page === '学习计划') {
        if (this.plan) { this.Schedule(this.plan) }
        else { Action({label: '制定计划', dark: this.dark, onTap: () => this.ws.go('调整目标')}) }
      } else if (this.ws.router.page === '知识结构') { this.MapView() }
      else { this.TopicDetail(this.topic) }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
