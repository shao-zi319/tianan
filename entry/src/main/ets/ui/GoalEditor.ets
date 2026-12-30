import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { changesSince } from '../domain/PlanDiff';
import { activePlan, newGoal, newTopic, newSpace, Goal, Topic, Plan, GoalVersion, current, Space, GOAL_TYPES, Task, DayOverride, Chunk } from '../domain/Types';
import { activate, describeChange, draftPlan, version, dayOverride, validateGoal, orderTopics } from '../domain/Planner';
import { WEEK, dateKey, stamp, shortDay, uid, copy, plusDays, requireThat, normalized, brief } from '../domain/Common';
import { searchChunks, cite } from '../domain/Library';
import { Action, ItemRow, LineText, Field, Hint, Chip, Choice, SectionTitle, Metric, SwitchRow,
  ink, dim, panel, pale, accent, warn } from './Controls';

const STEPS: string[] = ['目标与时间', '知识点', '确认计划'];

@Component
export struct GoalEditor {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State step: number = 0;
  @State goal: Goal = newGoal();
  @State topics: Topic[] = [];
  @State advanced: boolean = false;
  @State input: string = '';
  @State day: string = dateKey();
  @State special: number = 0;
  @State focus: number = -1;
  @State point: Topic = newTopic();
  @State query: string = '';
  @State linking: boolean = false;
  @State preview: Plan | undefined = undefined;
  @State proposed: GoalVersion | undefined = undefined;
  @State visible: number = 14;
  @State changes: string[] = [];
  @State shownChanges: number = 5;
  private isNew: boolean = false;
  private origin: string = '手动';
  private initial: string = '';

  aboutToAppear(): void {
    this.isNew = this.ws.router.page === '新建目标';
    if (!this.isNew) {
      const v = this.ws.pendingVersion || current(this.ws.space);
      this.goal = copy(v.goal);
      this.topics = copy(v.topics);
      this.origin = this.ws.pendingVersion ? v.origin : '手动修订';
      this.ws.pendingVersion = undefined;
    }
    this.initial = JSON.stringify(this.goal) + JSON.stringify(this.topics);
    this.ws.hasEdits = () => this.focus >= 0 || !!this.input.trim() ||
      this.initial !== JSON.stringify(this.goal) + JSON.stringify(this.topics);
    this.ws.backHandler = (): boolean => {
      if (this.focus >= 0) { this.focus = -1; this.ws.jump(); return true; }
      if (this.step > 0) { this.navigate(this.step - 1); return true; }
      if (this.initial === JSON.stringify(this.goal) + JSON.stringify(this.topics) && !this.input.trim()) return false;
      this.getUIContext().showAlertDialog({ title: '保留这次编辑？', message: this.isNew ?
        '保存为草稿后，可以从学习空间继续。' : '返回将放弃本次修改，已确认的计划不变。',
        primaryButton: { value: this.isNew ? '保存草稿' : '继续编辑', action: () => { if (this.isNew) this.saveDraft(); } },
        secondaryButton: { value: '放弃修改', action: () => { this.ws.pop(); } }
      });
      return true;
    };
    if (this.ws.router.id === 'map') this.step = 1;
    if (this.ws.router.id === 'today') this.advanced = true;
    if (this.ws.router.id === 'replan' && this.topics.length) this.navigate(2);
  }

  private newVersion(): GoalVersion {
    this.goal.title = this.goal.title.trim();
    if (this.goal.verified && !this.goal.source.trim()) this.goal.verified = '';
    return version(this.goal, this.topics, this.origin);
  }

  private convertInput(): void {
    if (!this.input.trim()) return;
    const batch: Topic[] = [];
    for (const line of this.input.trim().split('\n')) {
      if (!line.trim()) continue;
      const pieces = line.split(/[|｜]/).map((s: string) => s.trim());
      const title = pieces.length > 1 ? pieces[1] : pieces[0];
      const item = newTopic(title, pieces.length > 1 && pieces[0] ? pieces[0] : '核心知识');
      if (pieces.length > 2) item.minutes = Number(pieces[2]);
      batch.push(item);
    }
    const result = this.topics.concat(batch);
    orderTopics(result);
    this.topics = result;
    this.input = '';
  }

  private navigate(next: number): void {
    try {
      if (next > 0) validateGoal(this.goal);
      if (next === 2) {
        this.convertInput();
        const v = this.newVersion();
        this.proposed = v;
        this.preview = draftPlan(this.isNew ? newSpace(v.goal, v.topics) : this.ws.space,
          v, dateKey(), this.isNew ? '初次规划' : this.origin);
        const previous = activePlan(this.ws.space);
        this.changes = !this.isNew && previous && this.preview ? changesSince(this.ws.space, previous, this.preview, v) : [];
        this.shownChanges = 5;
      }
      this.step = next;
      this.focus = -1;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private saveDraft(): void {
    try {
      this.convertInput();
      const v = this.newVersion();
      if (this.ws.create(newSpace(v.goal, v.topics, v.origin))) this.ws.toast('草稿已保存，可稍后补充资料和知识点。');
    } catch (e) { this.ws.fail(e as Error); }
  }

  private confirmPlan(): void {
    const plan = this.preview;
    const v = this.proposed;
    if (!plan || !v) return;
    if (plan.start !== dateKey()) {
      this.navigate(2);
      this.ws.toast('日期已变化，请核对更新后的计划。');
      return;
    }
    if (this.isNew) {
      const s = newSpace(v.goal, v.topics, v.origin);
      s.versions = [v];
      activate(s, v, plan);
      if (!this.ws.create(s)) return;
    } else {
      if (!this.ws.commit((s: Space) => activate(s, v, plan))) return;
      this.ws.go('学习');
    }
    this.ws.toast(plan.missing.length ? '已启用部分计划，可随时调整未覆盖的知识点。' : '已启用新计划');
  }

  private editPoint(index: number): void {
    this.focus = index;
    this.point = index < this.topics.length ? copy(this.topics[index]) : newTopic();
    this.query = '';
    this.linking = false;
    this.ws.jump();
  }

  private savePoint(): void {
    try {
      const next = this.topics.slice();
      this.point.title = this.point.title.trim();
      next[this.focus] = copy(this.point);
      orderTopics(next);
      this.topics = next;
      this.focus = -1;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private movePoint(step: number): void {
    const idx = this.focus;
    const to = idx + step;
    if (to < 0 || to >= this.topics.length) return;
    const next = this.topics.slice();
    const moved = next.splice(idx, 1)[0];
    next.splice(to, 0, moved);
    this.topics = next;
    this.focus = to;
  }

  private dropPoint(): void {
    const title = this.point.title;
    const id = this.point.id;
    this.getUIContext().showAlertDialog({ title: '移除「' + title + '」？',
      message: '从新计划和其他节点的前置条件中移除。历史计划、题目与笔记保留。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '移除', action: () => {
        const next = copy(this.topics).filter((t: Topic) => t.id !== id);
        next.forEach((t: Topic) => { t.requires = t.requires.filter((v: string) => v !== id); });
        this.topics = next;
        this.focus = -1;
      }}
    });
  }

  @Builder
  Steps() {
    Row({space: 8}) {
      ForEach(STEPS, (label: string, i: number) => {
        Column({space: 9}) {
          Text((i + 1) + '  ' + label).fontSize(14).fontWeight(this.step === i ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.step === i ? accent(this.dark) : dim(this.dark))
          Column().height(3).width('100%').borderRadius(3).backgroundColor(this.step >= i ? accent(this.dark) : pale(this.dark))
        }.layoutWeight(1).onClick(() => { this.navigate(i); })
      })
    }.width('100%').margin({bottom: 9})
  }

  @Builder
  Basics() {
    Field({title: '想学会什么？', value: this.goal.title, hint: '例如，掌握数据分析基础', max: 80,
      tag: 'goal-title', dark: this.dark, edit: (x: string) => { this.goal.title = x; }})
    Choice({options: GOAL_TYPES, selected: this.goal.type, dark: this.dark, select: (x: string) => { this.goal.type = x; }})
    Field({title: '验收目标（选填）', hint: '写下能独立完成的具体任务', value: this.goal.ability, lines: 2,
      max: 2000, dark: this.dark, edit: (x: string) => { this.goal.ability = x; }})
    Field({title: '目标日期（选填）', hint: 'YYYY-MM-DD，留空按 90 天滚动安排', value: this.goal.deadline,
      dark: this.dark, max: 10, tag: 'goal-date', edit: (x: string) => { this.goal.deadline = x.trim(); }})
    SectionTitle({title: '每周学习时间', dark: this.dark})
    Row({space: 12}) {
      Field({title: '工作日（分钟）', value: String(this.goal.weekdays), numeric: true, max: 3,
        dark: this.dark, edit: (x: string) => { this.goal.weekdays = Number(x); }}).layoutWeight(1)
      Field({title: '周末（分钟）', value: String(this.goal.weekends), numeric: true, max: 3,
        dark: this.dark, edit: (x: string) => { this.goal.weekends = Number(x); }}).layoutWeight(1)
    }.width('100%')
    Row({space: 5}) {
      ForEach(WEEK, (w: string, i: number) => {
        Text(w).layoutWeight(1).height(43).textAlign(TextAlign.Center).fontWeight(FontWeight.Medium).fontSize(15)
          .fontColor(this.goal.days.includes(i) ? accent(this.dark) : dim(this.dark))
          .backgroundColor(this.goal.days.includes(i) ? pale(this.dark) : panel(this.dark)).borderRadius(12)
          .accessibilityText('星期' + w + (this.goal.days.includes(i) ? '学习' : '休息')).onClick(() => {
            this.goal.days = this.goal.days.includes(i) ? this.goal.days.filter((n: number) => n !== i) : this.goal.days.concat([i]);
          })
      })
    }.width('100%')
    LineText({text: '选中的日期安排学习，每天预留 ' + this.goal.reserve + '% 机动时间。', dark: this.dark})
    ItemRow({title: this.advanced ? '收起更多设置' : '学习基础、考试范围与请假', icon: $r('app.media.ic_settings'),
      subtitle: this.advanced ? '' : '选填 · 可随时调整', dark: this.dark, onTap: () => { this.advanced = !this.advanced; }})
    if (this.advanced) { this.More() }
    Action({label: '下一步 · 知识点', tag: 'goal-next', dark: this.dark, onTap: () => this.navigate(1)})
    if (this.isNew) {
      Action({label: '先存草稿，稍后规划', kind: 'text', dark: this.dark, onTap: () => this.saveDraft()})
    }
  }

  @Builder
  More() {
    SectionTitle({title: '临时改期或请假', dark: this.dark})
    Row({space: 9}) {
      Field({title: '日期', value: this.day, hint: 'YYYY-MM-DD', dark: this.dark, max: 10,
        edit: (x: string) => { this.day = x; }}).layoutWeight(3)
      Field({title: '可用分钟', value: String(this.special), dark: this.dark, numeric: true, max: 3,
        edit: (x: string) => { this.special = Number(x); }}).layoutWeight(2)
    }
    Action({label: this.special ? '添加临时安排' : '标记为休息日', dark: this.dark, kind: 'soft', onTap: () => {
      try {
        const next = copy(this.goal);
        dayOverride(next, this.day, this.special);
        validateGoal(next);
        this.goal = next;
      } catch (e) { this.ws.fail(e as Error); }
    }})
    ForEach(this.goal.overrides, (o: DayOverride) => {
      ItemRow({title: o.date + ' · ' + (o.minutes ? o.minutes + ' 分钟' : '休息'), value: '撤销', arrow: false,
        showIcon: false, dark: this.dark, onTap: () => { dayOverride(this.goal, o.date, -1); }})
    }, (o: DayOverride) => o.date + '-' + o.minutes)
    Row({space: 12}) {
      Field({title: '机动时间（%）', value: String(this.goal.reserve), numeric: true, max: 2, dark: this.dark,
        edit: (x: string) => { this.goal.reserve = Number(x); }}).layoutWeight(1)
      Field({title: '最短时段（分钟）', value: String(this.goal.minTask), numeric: true, max: 2, dark: this.dark,
        edit: (x: string) => { this.goal.minTask = Number(x); }}).layoutWeight(1)
    }
    SectionTitle({title: '目标档案', dark: this.dark})
    Field({title: '当前基础', value: this.goal.basis, dark: this.dark, hint: '例如，已学完第一章', max: 500,
      edit: (x: string) => { this.goal.basis = x; }})
    Choice({options: ['理解优先', '应试优先', '先看示例'], selected: this.goal.preference, dark: this.dark,
      select: (x: string) => { this.goal.preference = x; }})
    Field({title: '目标学校、专业或考试', value: this.goal.target, dark: this.dark, hint: '请填写年份和版本',
      edit: (x: string) => { this.goal.target = x; this.goal.verified = ''; }})
    Field({title: '学习范围', value: this.goal.scope, lines: 3, max: 4000, dark: this.dark,
      edit: (x: string) => { this.goal.scope = x; this.goal.verified = ''; }})
    Field({title: '依据', value: this.goal.source, hint: '年份、资料页码或来源链接', max: 1000, dark: this.dark,
      edit: (x: string) => { this.goal.source = x; this.goal.verified = ''; }})
    SwitchRow({title: '我已核对来源和版本', note: this.goal.verified || '未经核对的信息将标为待确认。', active: !!this.goal.verified,
      dark: this.dark, change: (v: boolean) => {
        if (v && !this.goal.source.trim()) { this.ws.toast('请先填写信息来源。'); return; }
        this.goal.verified = v ? dateKey() : '';
      }})
  }

  @Builder
  Outline() {
    SectionTitle({title: '知识点 · ' + this.topics.length, dark: this.dark, action: '逐个添加', onAction: () => this.editPoint(this.topics.length)})
    if (this.origin.startsWith('AI')) {
      Hint({text: '这是 AI 初稿。请核实范围和前置要求，确认后才会进入计划。', dark: this.dark, warning: true})
    }
    Field({title: '批量录入', hint: '每行一个知识点，也可以这样写\n统计基础 | 平均值 | 20\n统计基础 | 标准差 | 30',
      value: this.input, lines: 4, max: 12000, dark: this.dark, tag: 'outline', edit: (x: string) => { this.input = x; }})
    Row({space: 10}) {
      Action({label: '加入列表', kind: 'soft', dark: this.dark, disabled: !this.input.trim(), onTap: () => {
        try { this.convertInput(); } catch (e) { this.ws.fail(e as Error); }
      }}).layoutWeight(1)
      if (!this.topics.length) {
        Action({label: '以目标为起点', kind: 'neutral', dark: this.dark, onTap: () => {
          this.topics = [newTopic(this.goal.title)];
        }}).layoutWeight(1)
      }
    }
    LineText({text: '点开知识点可设置前置条件、预计时间、题量和指定日期。', dark: this.dark})
    ForEach(this.topics, (t: Topic, i: number) => {
      ItemRow({title: (i + 1) + '. ' + t.title, subtitle: t.module + ' · ' + t.minutes + ' 分钟 · ' + t.target + ' 题' +
        (t.locked ? ' · ' + t.locked : ''), dark: this.dark, value: t.skipped ? '已跳过' : t.requires.length ? t.requires.length + ' 项前置' : '',
        showIcon: false, onTap: () => this.editPoint(i)})
    }, (t: Topic, i: number) => i + JSON.stringify(t))
    Action({label: '预览学习计划', tag: 'plan-preview', dark: this.dark, onTap: () => this.navigate(2)})
    if (this.isNew) {
      Action({label: '存为草稿，可导入资料或用 AI 规划', kind: 'text', dark: this.dark, onTap: () => this.saveDraft()})
    }
  }

  @Builder
  PointForm() {
    SectionTitle({title: this.focus < this.topics.length ? '编辑知识点' : '添加知识点', dark: this.dark})
    Field({title: '名称', value: this.point.title, hint: '例如，极差', max: 100, dark: this.dark, edit: (x: string) => { this.point.title = x; }})
    Field({title: '所属模块', value: this.point.module, max: 100, dark: this.dark, edit: (x: string) => { this.point.module = x; }})
    Field({title: '学习内容与达成标准', hint: '例如，能解释极差与数据分布的关系', value: this.point.objective, dark: this.dark,
      lines: 3, max: 4000, edit: (x: string) => { this.point.objective = x; }})
    Row({space: 12}) {
      Field({title: '预计学习分钟', value: String(this.point.minutes), numeric: true, max: 4,
        dark: this.dark, edit: (x: string) => { this.point.minutes = Number(x); }}).layoutWeight(1)
      Field({title: '目标题量', value: String(this.point.target), numeric: true, max: 3,
        dark: this.dark, edit: (x: string) => { this.point.target = Number(x); }}).layoutWeight(1)
    }
    Choice({options: ['低优先', '普通', '高优先'], selected: ['低优先', '普通', '高优先'][this.point.priority - 1], dark: this.dark,
      select: (x: string) => { this.point.priority = ['低优先', '普通', '高优先'].indexOf(x) + 1; }})
    Choice({options: ['未自评', '完全不会', '听过', '能独立解题'], selected: this.point.confidence, dark: this.dark,
      select: (x: string) => { this.point.confidence = x; }})
    Field({title: '固定开始日（选填）', value: this.point.locked, hint: 'YYYY-MM-DD', max: 10, dark: this.dark,
      edit: (x: string) => { this.point.locked = x; }})
    if (this.topics.some((t: Topic) => t.id !== this.point.id)) {
      SectionTitle({title: '先学哪些知识点', dark: this.dark})
      Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
        ForEach(this.topics, (t: Topic) => {
          if (t.id !== this.point.id) {
            Chip({label: t.title, dark: this.dark, active: this.point.requires.includes(t.id), onTap: () => {
              this.point.requires = this.point.requires.includes(t.id) ? this.point.requires.filter((v: string) => v !== t.id) :
                this.point.requires.concat([t.id]);
            }})
          }
        }, (t: Topic) => t.id)
      }.width('100%')
    }
    if (!this.isNew && this.ws.space.chunks.length) {
      ItemRow({title: '资料引用', subtitle: cite(this.ws.space, this.point.source), dark: this.dark,
        onTap: () => { this.linking = !this.linking; }})
      if (this.linking) {
        Field({value: this.query, hint: '搜索本空间资料', dark: this.dark, edit: (x: string) => { this.query = x; }})
        ForEach(searchChunks(this.ws.space, this.query, '', 6), (c: Chunk) => {
          ItemRow({title: brief(c.text), subtitle: cite(this.ws.space, c.id), dark: this.dark, showIcon: false,
            onTap: () => { this.point.source = c.id; this.linking = false; }})
        }, (c: Chunk) => c.id)
        Action({label: '解除引用', dark: this.dark, kind: 'text', onTap: () => { this.point.source = ''; this.linking = false; }})
      }
    }
    SwitchRow({title: '暂不排入计划', active: this.point.skipped, dark: this.dark, change: (x: boolean) => { this.point.skipped = x; }})
    if (this.focus < this.topics.length) {
      Row({space: 8}) {
        Action({label: '前移', dark: this.dark, kind: 'neutral', disabled: this.focus < 1,
          onTap: () => this.movePoint(-1)}).layoutWeight(1)
        Action({label: '后移', dark: this.dark, kind: 'neutral', disabled: this.focus + 1 >= this.topics.length,
          onTap: () => this.movePoint(1)}).layoutWeight(1)
        Action({label: '移除', dark: this.dark, kind: 'danger', onTap: () => this.dropPoint()}).layoutWeight(1)
      }
    }
    Action({label: '保存知识点', dark: this.dark, onTap: () => this.savePoint()})
  }

  @Builder
  Preview(p: Plan) {
    Text(this.goal.title).fontSize(23).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
    LineText({text: p.start + ' 至 ' + p.end + ' · 已扣除休息日和机动时间', dark: this.dark})
    Row() {
      Metric({label: '可用分钟', value: String(p.capacity), dark: this.dark}).layoutWeight(1)
      Metric({label: '预计需要', value: String(p.required), dark: this.dark}).layoutWeight(1)
      Metric({label: '未覆盖', value: String(p.missing.length), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(14).backgroundColor(panel(this.dark)).borderRadius(17)
    Hint({text: this.isNew ? '预计安排 ' + p.tasks.length + ' 项任务。确认后才会开始执行。' :
      describeChange(this.ws.space, p), dark: this.dark})
    if (this.changes.length) {
      Column({space: 8}) {
        SectionTitle({title: '与当前计划相比', dark: this.dark})
        ForEach(this.changes.slice(0, this.shownChanges), (text: string) => {
          LineText({text: text, dark: this.dark, tone: 'ink'})
        }, (text: string, i: number) => i + '/' + text)
        if (this.shownChanges < this.changes.length) {
          Action({label: '更多变化', kind: 'text', compact: true, dark: this.dark, onTap: () => { this.shownChanges += 15; }})
        }
      }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).padding(16).borderRadius(16)
    }
    if (p.missing.length) {
      LineText({text: '未完整安排：' + this.topics.filter((t: Topic) => p.missing.includes(t.id))
        .map((t: Topic) => t.title).join('、') + '。可延长期限或调整时间。', dark: this.dark, tone: 'warn'})
    }
    ForEach(p.warnings, (w: string) => { LineText({text: w, dark: this.dark, tone: 'warn'}) })
    LineText({text: '每个知识点先安排至多 10 道练习，每题按 2 分钟估算。无题时可手动建题、导入或请求 AI 补题。', dark: this.dark})
    Action({label: p.missing.length ? '确认可执行部分' : '确认并启用计划', tag: 'plan-activate', dark: this.dark,
      disabled: !p.tasks.length && !!p.missing.length, onTap: () => this.confirmPlan()})
    Action({label: '返回调整', kind: 'neutral', dark: this.dark, onTap: () => this.navigate(0)})
    SectionTitle({title: '每日安排', dark: this.dark})
    ForEach(p.tasks.slice(0, this.visible), (t: Task) => {
      ItemRow({title: t.kind + ' · ' + t.title, subtitle: shortDay(t.date) + (t.locked ? ' · 已固定' : '') +
        (t.count ? ' · ' + t.count + ' 题' : ''), value: t.minutes + ' 分钟', dark: this.dark, arrow: false,
        icon: t.kind === '练习' ? $r('app.media.ic_layers') : $r('app.media.ic_book')})
    }, (t: Task) => t.id)
    if (p.tasks.length > this.visible) {
      Action({label: '查看更多安排', kind: 'text', dark: this.dark, onTap: () => { this.visible += 20; }})
    }
  }

  build() {
    Column({space: 15}) {
      if (this.focus >= 0) {
        this.PointForm()
      } else {
        this.Steps()
        if (this.step === 0) { this.Basics() }
        else if (this.step === 1) { this.Outline() }
        else if (this.preview) { this.Preview(this.preview) }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
