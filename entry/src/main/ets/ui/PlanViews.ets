import { Workspace } from '../services/Workspace';
import { current, GoalVersion, Plan, Space, Task, Topic, activePlan, Activity, Edition, Note,
  newNote, newTopic, topicTitle } from '../domain/Types';
import { changesSince } from '../domain/PlanDiff';
import { markLearned, restorePlan } from '../domain/Planner';
import { searchChunks, cite, chunkOf } from '../domain/Library';
import { available, coverage, Coverage } from '../domain/Bank';
import { summarize, Mastery, practiceProgress, remainingTask } from '../domain/Practice';
import { dateKey, shortDay, stamp, copy, brief, plusDays, dayNumber, weekDay, WEEK, unique } from '../domain/Common';
import { ReviewText } from '../pages/ReviewText';
import { Action, ItemRow, LineText, Field, Hint, Chip, Choice, SectionTitle, Metric, SwitchRow,
  ink, dim, panel, pale, accent, warn, layer } from './Controls';

@Component
export struct PlanViews {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State scope: string = '全部';
  @State pageSize: number = 21;
  @State selected: string = dateKey();
  @State display: string = '目录';
  @State expanded: boolean = false;
  @State topic: Topic = newTopic();
  @State task: Task | undefined = undefined;
  @State stats: Mastery[] = [];
  @State coverageRows: Coverage[] = [];
  @State done: string[] = [];
  @State checked: boolean = false;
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
    this.topic = current(this.ws.space).topics.find((t: Topic) => t.id === this.ws.router.id) || newTopic();
    this.task = this.plan?.tasks.find((t: Task) => t.id === this.ws.router.detail);
    this.done = this.ws.space.activity.map((a: Activity) => a.task);
    this.checked = !!this.task && this.done.includes(this.task.id);
  }

  private metric(id: string): string {
    return this.stats.find((m: Mastery) => m.topic === id)?.label || '未诊断';
  }

  private tasks(): Task[] {
    if (!this.plan) return [];
    if (this.scope === '全部') return this.plan.tasks;
    if (this.scope === '未完成') return this.plan.tasks.filter((t: Task) => !this.done.includes(t.id));
    const left = plusDays(this.selected, -weekDay(this.selected));
    return this.plan.tasks.filter((t: Task) => this.scope === '月历' ?
      t.date.startsWith(this.selected.slice(0, 7)) : t.date >= left && t.date < plusDays(left, 7));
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
    if (this.done.includes(t.id)) this.ws.go('知识点详情', t.topic);
    else if (t.kind === '练习') this.ws.compose('专项', '', t.topic, t.count, t.id);
    else this.ws.go('学习任务', t.topic, t.id);
  }

  private sourceText(t: Topic): string {
    if (t.source) return chunkOf(this.ws.space, t.source)?.text || '';
    return searchChunks(this.ws.space, t.title, '', 1)[0]?.text || '';
  }

  private citation(t: Topic): string {
    return t.source || searchChunks(this.ws.space, t.title, '', 1)[0]?.id || '';
  }

  private matching(t: Topic): number {
    return this.coverageRows.find((c: Coverage) => c.topic.id === t.id)?.ready || 0;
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
      Metric({label: '已完成', value: p.tasks.filter((t: Task) => this.done.includes(t.id)).length + '/' + p.tasks.length, dark: this.dark}).layoutWeight(1)
      Metric({label: '预计分钟', value: String(p.required), dark: this.dark}).layoutWeight(1)
      Metric({label: '未完整覆盖', value: String(p.missing.length), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(14).backgroundColor(panel(this.dark)).borderRadius(17)
    if (p.missing.length) {
      Hint({text: '待调整：' + p.missing.map((id: string) => topicTitle(this.ws.space, id)).join('、'), warning: true, dark: this.dark})
    }
    Row({space: 10}) {
      Action({label: '重排未来', dark: this.dark, onTap: () => this.ws.go('调整目标', 'replan')}).layoutWeight(1)
      Action({label: '改期或请假', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('调整目标', 'today')}).layoutWeight(1)
    }
    SectionTitle({title: '学习日程', action: '历史版本', dark: this.dark, onAction: () => this.ws.go('计划版本')})
    Choice({options: ['全部', '本周', '月历', '未完成'], selected: this.scope, dark: this.dark,
      select: (v: string) => { this.scope = v; this.pageSize = 21; }})
    if (this.scope === '月历') {
      Row() {
        Action({label: '上月', compact: true, kind: 'neutral', dark: this.dark,
          onTap: () => { this.selected = plusDays(this.selected.slice(0, 8) + '01', -1); }})
        Text(this.selected.slice(0, 7)).textAlign(TextAlign.Center).layoutWeight(1).fontSize(17).fontColor(ink(this.dark))
        Action({label: '下月', compact: true, kind: 'neutral', dark: this.dark,
          onTap: () => { this.selected = plusDays(this.selected.slice(0, 8) + '01', 32); }})
      }.width('100%')
    }
    if (!this.tasks().length) { LineText({text: '这段时间暂无匹配的安排。', dark: this.dark}) }
    ForEach(this.tasks().slice(0, this.pageSize), (t: Task, i: number) => {
      if (i === 0 || this.tasks()[i - 1].date !== t.date) {
        Text(shortDay(t.date) + (t.date === this.ws.today ? '　今天' : '')).fontColor(accent(this.dark))
          .fontSize(15).fontWeight(FontWeight.Medium).margin({top: 8})
      }
      ItemRow({title: t.kind + ' · ' + t.title, subtitle: t.minutes + ' 分钟' + (t.count ? ' · ' + t.count + ' 题' : '') +
        (t.locked ? ' · 固定' : ''), dark: this.dark, value: this.done.includes(t.id) ? '已完成' : t.date < this.ws.today ? '待补' : '',
        showIcon: false, onTap: () => this.open(t)})
    }, (t: Task, i: number) => this.scope + i + t.id)
    if (this.tasks().length > this.pageSize) {
      Action({label: '更多日程', kind: 'text', dark: this.dark, onTap: () => { this.pageSize += 21; }})
    }
  }

  @Builder
  Versions() {
    Hint({text: '恢复计划会同时恢复当时的目标档案和知识结构。练习历史与笔记仍可查看。', dark: this.dark})
    ForEach(this.ws.space.plans.slice().reverse(), (p: Plan, i: number) => {
      Column({space: 9}) {
        Text('版本 ' + (this.ws.space.plans.length - i) + ' · ' + p.reason).fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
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
  }

  @Builder
  MapView() {
    Row({space: 10}) {
      Action({label: '编辑结构', dark: this.dark, onTap: () => this.ws.go('调整目标', 'map')}).layoutWeight(1)
      Action({label: 'AI 拟稿', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('AI 规划')}).layoutWeight(1)
    }
    Choice({options: ['目录', '前置图', '薄弱点'], selected: this.display, dark: this.dark, select: (v: string) => { this.display = v; }})
    if (this.display === '前置图') {
      LineText({text: '从左到右依次学习，双指缩放或横向滑动。', dark: this.dark})
      Scroll() {
        Column({space: 16}) {
          ForEach(this.graphRows(), (t: Topic) => {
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
            }
          }, (t: Topic) => t.id)
        }.alignItems(HorizontalAlign.Start)
      }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start)
        .gesture(PinchGesture().onActionStart(() => { this.anchorScale = this.zoom; })
          .onActionUpdate((e: GestureEvent) => { this.zoom = Math.max(0.8, Math.min(2, this.anchorScale * e.scale)); }))
    } else {
      ForEach(this.graphRows(), (t: Topic, i: number) => {
        if (i === 0 || this.graphRows()[i - 1].module !== t.module) {
          SectionTitle({title: t.module || '未分组', dark: this.dark})
        }
        ItemRow({title: t.title, subtitle: (t.source ? '有资料' : '待补资料') + ' · ' + this.matching(t) + ' 道题' +
          (t.skipped ? ' · 已跳过' : ''), dark: this.dark, value: this.metric(t.id), showIcon: false,
          onTap: () => this.ws.go('知识点详情', t.id)})
      }, (t: Topic) => this.display + t.id)
    }
    if (!this.graphRows().length) {
      Hint({text: this.display === '薄弱点' ? '暂无待巩固的知识点。' : '还没有知识点，可手工添加或让 AI 根据资料拟稿。', dark: this.dark})
    }
  }

  @Builder
  TopicDetail(t: Topic) {
    LineText({text: t.module + ' · ' + t.minutes + ' 分钟 · ' + this.metric(t.id), dark: this.dark, tone: 'accent'})
    Text(t.title).fontSize(25).fontColor(ink(this.dark)).fontWeight(FontWeight.Bold)
    LineText({text: t.objective || '完成本节学习后，尝试不看资料独立解答相关练习。', dark: this.dark, tone: 'ink', scaleVp: 16})
    ForEach(t.requires, (id: string) => {
      ItemRow({title: '前置 · ' + topicTitle(this.ws.space, id), dark: this.dark, showIcon: false,
        value: this.metric(id), onTap: () => this.ws.go('知识点详情', id)})
    })
    if (this.sourceText(t)) {
      Column({space: 13}) {
        LineText({text: (t.source ? '指定资料 · ' : '关键词匹配 · ') + cite(this.ws.space, this.citation(t)),
          dark: this.dark, tone: 'accent'})
        ReviewText({content: this.sourceText(t), dark: this.dark, textSize: 17})
        Action({label: '定位原文', kind: 'soft', compact: true, dark: this.dark,
          onTap: () => this.ws.go('阅读资料', chunkOf(this.ws.space, this.citation(t))?.source || '', this.citation(t))})
      }.padding(18).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(17)
    } else {
      ItemRow({title: '补充学习资料', subtitle: '没有匹配的资料，可先按目标自行学习', dark: this.dark,
        icon: $r('app.media.ic_book'), onTap: () => this.ws.go('添加资料')})
    }
    if (this.task && !this.checked) {
      Action({label: '确认完成本次学习 · ' + this.task.minutes + ' 分钟', dark: this.dark, tag: 'learned', onTap: () => {
        const task = this.task;
        if (task && this.ws.commit((s: Space) => markLearned(s, task), '已记录本次学习')) this.ws.pop();
      }})
    }
    Row({space: 10}) {
      Action({label: '写笔记', dark: this.dark, kind: 'soft', onTap: () => {
        this.ws.pendingNote = newNote(t.id, this.citation(t)); this.ws.go('编辑笔记');
      }}).layoutWeight(1)
      Action({label: '问 AI 导师', dark: this.dark, kind: 'neutral',
        onTap: () => this.ws.tutor('分步讲解', t.id, this.citation(t))}).layoutWeight(1)
    }
    if (this.matching(t)) {
      Action({label: '专项练习 · ' + this.matching(t) + ' 题', dark: this.dark,
        onTap: () => this.ws.compose('专项', '', t.id, this.matching(t))})
    } else {
      Action({label: '为本节补题', dark: this.dark, onTap: () => this.ws.go('题库建设', t.id)})
    }
    SectionTitle({title: '掌握证据', dark: this.dark})
    ForEach(this.stats.filter((m: Mastery) => m.topic === t.id), (m: Mastery) => {
      LineText({text: '自评 · ' + t.confidence + '\n独立作答 ' + m.samples + ' 次，正确 ' + m.right + ' 次。已独立答对 ' +
        m.variants + ' 道不同题目，完成延迟复查 ' + m.delayed + ' 道。', dark: this.dark})
    })
    ForEach(this.ws.space.notes.filter((n: Note) => n.topic === t.id), (note: Note) => {
      ItemRow({title: note.title, subtitle: brief(note.body), dark: this.dark,
        icon: $r('app.media.ic_book'), onTap: () => this.ws.go('编辑笔记', note.id)})
    }, (n: Note) => n.id)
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
