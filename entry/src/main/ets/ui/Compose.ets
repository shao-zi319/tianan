import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { current, Edition, MODES, DIFFICULTY, TYPES, topicTitle, activePlan, Task, Session } from '../domain/Types';
import { candidates, selection, Selection, practiceProgress, remainingTask } from '../domain/Practice';
import { daily } from '../domain/Planner';
import { paperOf } from '../domain/Bank';
import { questionName } from '../model/Validation';
import { copy, brief } from '../domain/Common';
import { TopicPicker } from './BankImport';
import { Action, Field, LineText, ItemRow, SectionTitle, Hint, Chip, Choice, ink, dim, panel, accent } from './Controls';

@Component
export struct Compose {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State filter: Selection = selection();
  @State mode: string = '刷题';
  @State minutes: number = 60;
  @State pool: Edition[] = [];
  @State manual: boolean = false;
  @State chosen: string[] = [];
  @State visible: number = 20;
  @State advanced: boolean = false;
  @State taskTip: string = '';
  private attempted: Set<string> = new Set<string>();
  private taskLimit: number = 0;
  @State unfinished: Session | undefined = undefined;
  private levels: string[] = ['不限难度'].concat(DIFFICULTY);

  aboutToAppear(): void {
    this.filter = copy(this.ws.criteria);
    if (this.filter.collection === '诊断') this.mode = '诊断';
    if (this.filter.collection === '今日') {
      const agenda = daily(this.ws.space);
      this.filter.focus = agenda.focus;
      if (agenda.planned) this.filter.count = Math.min(this.filter.count, Math.max(1, Math.floor(agenda.planned / 2)));
    }
    if (this.ws.router.id) {
      const progress = practiceProgress(this.ws.space);
      const task = progress.tasks.get(this.ws.router.id);
      if (task) {
        this.attempted = progress.byTopic.get(task.topic) || new Set<string>();
        const left = remainingTask(task, progress).count;
        this.filter.count = left;
        this.taskLimit = left;
        this.taskTip = '本项还需 ' + left + ' / ' + task.count + ' 题。仅累计实际作答的不同题目，背题不计入。';
      }
      this.unfinished = this.ws.space.sessions.find((r: Session) => !r.finished && r.task === this.ws.router.id);
    }
    this.advanced = this.filter.collection === '综合';
    this.refresh();
  }

  private refresh(): void {
    this.pool = candidates(this.ws.space, this.filter, this.ws.today, this.mode === '诊断').filter((q: Edition) => !this.attempted.has(q.id));
    this.chosen = [];
    this.visible = 20;
  }

  private titleText(): string {
    if (this.filter.paper) return paperOf(this.ws.space, this.filter.paper).name;
    if (this.filter.topic) return topicTitle(this.ws.space, this.filter.topic) + ' · 专项';
    if (this.filter.collection === '诊断') return '基线诊断';
    return this.filter.collection + '练习';
  }

  private actual(): number {
    return this.manual ? this.chosen.length : Math.min(this.pool.length, this.filter.count);
  }

  private start(): void {
    if (this.ws.router.id && this.actual() > this.taskLimit) {
      this.ws.toast('本次任务最多 ' + this.taskLimit + ' 题。需要更多题目时可使用自由组卷。');
      return;
    }
    if (!this.actual() || this.actual() > 500) { this.ws.toast('请选择 1 至 500 道题。'); return; }
    if (this.mode === '模拟' && (!this.minutes || this.minutes > 480)) { this.ws.toast('模拟时间应为 1 至 480 分钟。'); return; }
    const items = this.manual ? this.pool.filter((q: Edition) => this.chosen.includes(q.key)) :
      this.pool.slice(0, this.filter.count);
    this.ws.start(items, this.titleText(), this.mode, this.ws.router.id, this.minutes, true);
  }

  @Builder
  FilterPanel() {
    if (!this.filter.paper && !this.ws.router.id) {
      Choice({options: ['综合', '新题', '错题', '收藏', '到期', '诊断'], selected: this.filter.collection, dark: this.dark,
        select: (v: string) => {
          this.filter.collection = v;
          if (v === '诊断') this.mode = '诊断';
          this.refresh();
        }})
      if (current(this.ws.space).topics.length) {
        TopicPicker({options: current(this.ws.space).topics, dark: this.dark, multiple: false,
          chosen: this.filter.topic ? [this.filter.topic] : [], change: (ids: string[]) => {
            this.filter.topic = ids[0] || ''; this.refresh();
          }})
      }
    }
    Choice({options: this.levels, selected: this.levels[this.filter.level], dark: this.dark,
      select: (v: string) => { this.filter.level = this.levels.indexOf(v); this.refresh(); }})
    Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
      ForEach(TYPES, (v: string) => {
        Chip({label: questionName(v), dark: this.dark, active: this.filter.types.includes(v), onTap: () => {
          this.filter.types = this.filter.types.includes(v) ? this.filter.types.filter((k: string) => k !== v) : this.filter.types.concat([v]);
          this.refresh();
        }})
      })
    }.width('100%')
    LineText({text: '未指定题型时包含全部题型。', dark: this.dark, scaleVp: 13})
  }

  build() {
    Column({space: 14}) {
      Text(this.titleText()).fontSize(24).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
      if (this.taskTip) { Hint({text: this.taskTip, dark: this.dark}) }
      if (this.unfinished) {
        ItemRow({title: '继续本任务未完成的练习', subtitle: '第 ' + (this.unfinished.cursor + 1) + ' 题', dark: this.dark,
          icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('答题', this.unfinished?.id || '', '', true)})
      }
      Choice({options: MODES, selected: this.mode, dark: this.dark, select: (x: string) => {
        if (this.mode === x) return;
        this.mode = x;
        if (x !== '诊断' && this.filter.collection === '诊断') this.filter.collection = '综合';
        if (!this.manual) this.refresh();
      }})
      if (this.mode === '模拟') {
        Field({title: '考试时长（分钟）', numeric: true, value: String(this.minutes), dark: this.dark, max: 3,
          edit: (x: string) => { this.minutes = Number(x); }})
        LineText({text: '开始后计时，离开页面仍会计时。到时交卷，简答题交卷后自评。', dark: this.dark})
      } else {
        LineText({text: this.mode === '背题' ? '直接显示答案，不计成绩或掌握证据。' : this.mode === '诊断' ?
          '按知识点抽样，交卷后查看薄弱点。' : this.ws.prefs.instant ? '即时判题已开启，作答后可查看解析。' : '交卷时判题。', dark: this.dark})
      }
      SectionTitle({title: '可选 ' + this.pool.length + ' 题', action: this.advanced ? '收起筛选' : '筛选题目', dark: this.dark,
        onAction: () => { this.advanced = !this.advanced; }})
      if (this.advanced) { this.FilterPanel() }
      if (!this.manual) {
        Field({title: '目标题数', value: String(this.filter.count), numeric: true, max: 3, tag: 'sheet-count',
          dark: this.dark, edit: (x: string) => { this.filter.count = Number(x); }})
      }
      if (!this.pool.length || (!this.manual && this.pool.length < this.filter.count)) {
        Hint({text: this.pool.length ? '还缺 ' + (this.filter.count - this.pool.length) + ' 题，将按实际数量出卷，不重复凑数。' :
          '暂无满足条件的题目。可以调整筛选，或导入和补充题目。', warning: true, dark: this.dark})
        Row({space: 10}) {
          Action({label: '导入题库', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('导入题库', this.filter.topic)}).layoutWeight(1)
          Action({label: '补题与核验', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('题库建设', this.filter.topic)}).layoutWeight(1)
        }
      }
      if (this.pool.length) {
        Action({label: '开始' + this.mode + ' · ' + this.actual() + ' 题', dark: this.dark, tag: 'begin-sheet',
          disabled: !this.actual() || this.actual() > 500, onTap: () => this.start()})
        Action({label: this.manual ? '改为自动组卷' : '手动挑选题目', kind: 'neutral', dark: this.dark,
          onTap: () => { this.manual = !this.manual; this.chosen = []; }})
        if (this.manual) {
          ForEach(this.pool.slice(0, this.visible), (q: Edition) => {
            ItemRow({title: brief(q.stem), subtitle: questionName(q.type) + ' · ' + DIFFICULTY[q.level - 1],
              arrow: false, showIcon: false, value: this.chosen.includes(q.key) ? '✓ 已选' : '选择', dark: this.dark, onTap: () => {
                this.chosen = this.chosen.includes(q.key) ? this.chosen.filter((k: string) => k !== q.key) : this.chosen.concat([q.key]);
              }})
          }, (q: Edition) => q.key)
          if (this.visible < this.pool.length) {
            Action({label: '更多题目', kind: 'text', dark: this.dark, onTap: () => { this.visible += 25; }})
          }
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
