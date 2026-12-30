import { DropChoice } from './DropChoice';
import { reflection, dailyPaper } from '../domain/StudyFlow';
import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { current, Edition, MODES, DIFFICULTY, TYPES, topicTitle, Session, Task } from '../domain/Types';
import { candidates, selection, Selection, practiceProgress, remainingTask } from '../domain/Practice';
import { daily } from '../domain/Planner';
import { paperOf } from '../domain/Bank';
import { questionName } from '../model/Validation';
import { pickSheet } from '../domain/PaperBuilder';
import { WRITTEN_FORMS, writtenLabel } from '../domain/ExtendedQuestion';
import { dateKey, copy, brief } from '../domain/Common';
import { TopicPicker } from './BankImport';
import { Action, Field, LineText, ItemRow, SectionTitle, Hint, Chip, ink } from './Controls';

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
  @State private first: number = 0;
  @State private typesOpen: boolean = false;
  private collections: string[] = ['综合', '新题', '错题', '收藏', '到期', '诊断'];
  private forms: string[] = ['全部主观题', '简答'].concat(WRITTEN_FORMS);
  @State advanced: boolean = false;
  @State form: string = '全部主观题';
  @State taskTip: string = '';
  private attempted: Set<string> = new Set<string>();
  private taskLimit: number = 0;
  private openedDay: string = '';
  @State unfinished: Session | undefined = undefined;
  private levels: string[] = ['不限难度'].concat(DIFFICULTY);

  aboutToAppear(): void {
    this.openedDay = this.ws.today;
    this.filter = copy(this.ws.criteria);
    if (this.filter.collection === '诊断' || this.filter.collection === '阶段测验') this.mode = '诊断';
    if (this.filter.collection === '限时模拟') {
      this.mode = '模拟';
      this.minutes = Number(this.ws.router.detail) || 10;
    }
    if (this.followup()) this.taskTip = '从已学习的知识点按可用时间推荐题量。可调整规则，确认开始后才会出卷。';
    if (this.filter.collection === '今日') {
      const agenda = daily(this.ws.space);
      this.filter.focus = agenda.focus;
      const target = agenda.reviewLimit + agenda.tasks.reduce((total: number, t: Task) => total + t.count, 0);
      this.filter.count = Math.min(this.filter.count, Math.max(1, target));
      this.taskTip = '按今日到期题和未完成练习选题。同题只取一次，已开卷的任务请续答。交卷后可按知识点分配作答，计入匹配任务。';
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
    if (this.filter.collection === '今日') this.collections.unshift('今日');
    this.ws.backHandler = () => {
      if (this.typesOpen) this.typesOpen = false;
      else if (this.advanced) this.advanced = false;
      else if (this.manual) this.manual = false;
      else return false;
      this.ws.jump();
      return true;
    };
    this.refresh();
  }

  private followup(): boolean {
    return this.filter.collection === '限时模拟' || this.filter.collection === '阶段测验';
  }

  private refresh(): void {
    const source = this.filter.collection === '今日' ?
      dailyPaper(this.ws.space, daily(this.ws.space, this.ws.today), this.ws.today, this.filter) :
      candidates(this.ws.space, this.filter, this.ws.today, this.mode === '诊断');
    this.pool = source.filter((q: Edition) =>
      !this.attempted.has(q.id) && (q.type !== 'short' || this.form === '全部主观题' || writtenLabel(q) === this.form));
    this.chosen = [];
    this.first = 0;
  }

  private titleText(): string {
    if (this.followup()) return this.filter.collection;
    if (this.filter.paper) return paperOf(this.ws.space, this.filter.paper).name;
    if (this.filter.topic) return topicTitle(this.ws.space, this.filter.topic) + ' · 专项';
    if (this.filter.collection === '诊断') return '基线诊断';
    return this.filter.collection + '练习';
  }

  private actual(): number {
    return this.manual ? this.chosen.length : Math.min(this.pool.length, this.filter.count);
  }

  private start(): void {
    if (this.unfinished) {
      this.ws.go('答题', this.unfinished.id, '', true);
      return;
    }
    if (this.ws.router.id && this.actual() > this.taskLimit) {
      this.ws.toast('本次任务最多 ' + this.taskLimit + ' 题。需要更多题目时可使用自由组卷。');
      return;
    }
    if (!this.actual() || this.actual() > 500) { this.ws.toast('请选择 1 至 500 道题。'); return; }
    if (this.followup()) {
      const now = dateKey();
      const f = reflection(this.ws.space, daily(this.ws.space, now), now);
      if (now !== this.openedDay || f.test !== this.filter.collection || this.actual() > f.count ||
        (this.mode === '模拟' && this.minutes > f.limit)) {
        this.ws.toast('日期、进度或可用时间已变化，请回到今日计划重新选择。');
        return;
      }
    }
    if (this.followup() && (this.actual() > this.ws.criteria.count ||
      (this.mode === '模拟' && this.minutes > Number(this.ws.router.detail)))) {
      this.ws.toast('本次复习最多 ' + this.ws.criteria.count + ' 题。需要更多时间时请用自由组卷。');
      return;
    }
    if (this.mode === '模拟' && (!this.minutes || this.minutes > 480)) { this.ws.toast('模拟时间应为 1 至 480 分钟。'); return; }
    const items = this.manual ? this.pool.filter((q: Edition) => this.chosen.includes(q.key)) :
      pickSheet(this.pool, this.filter.count, this.filter.types);
    this.ws.start(items, this.titleText(), this.mode, this.ws.router.id, this.minutes, true);
  }

  @Builder
  FilterPanel() {
    if (!this.filter.paper && !this.ws.router.id && !this.followup()) {
      DropChoice({title: '题目范围', labels: this.collections, selected: this.collections.indexOf(this.filter.collection),
        dark: this.dark, choose: (i: number) => {
          this.filter.collection = this.collections[i];
          if (this.filter.collection === '诊断') this.mode = '诊断';
          this.refresh();
        }})
      if ((this.ws.hasPlan() || this.ws.tab === '计划') && current(this.ws.space).topics.length) {
        TopicPicker({options: current(this.ws.space).topics, dark: this.dark, multiple: false,
          chosen: this.filter.topic ? [this.filter.topic] : [], change: (ids: string[]) => {
            this.filter.topic = ids[0] || ''; this.refresh();
          }})
      }
    }
    DropChoice({title: '难度', labels: this.levels, selected: this.filter.level, dark: this.dark,
      choose: (i: number) => { this.filter.level = i; this.refresh(); }})
    ItemRow({title: '题型', value: '选择', subtitle: this.filter.types.length ?
      this.filter.types.map((type: string) => type === 'short' ? this.form : questionName(type)).join('、') : '全部题型',
      dark: this.dark, onTap: () => { this.typesOpen = true; this.ws.jump(); }})
    Action({label: '完成筛选 · ' + this.pool.length + ' 题', dark: this.dark,
      onTap: () => { this.advanced = false; this.ws.jump(); }})
  }

  @Builder
  TypesPanel() {
    SectionTitle({title: '要练哪些题型？', dark: this.dark})
    Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
      ForEach(TYPES, (v: string) => {
        Chip({label: v === 'short' ? '主观题' : questionName(v), dark: this.dark, active: this.filter.types.includes(v), onTap: () => {
          this.filter.types = this.filter.types.includes(v) ? this.filter.types.filter((k: string) => k !== v) : this.filter.types.concat([v]);
          if (v === 'short') this.form = '全部主观题';
          this.refresh();
        }})
      })
    }.width('100%')
    if (this.filter.types.includes('short')) {
      DropChoice({title: '主观题', labels: this.forms, selected: this.forms.indexOf(this.form), dark: this.dark,
        choose: (i: number) => { this.form = this.forms[i]; this.refresh(); }})
    }
    LineText({text: '未指定题型时包含全部题型。题量足够时优先覆盖所选题型。', dark: this.dark, scaleVp: 13})
    Action({label: '完成选择', dark: this.dark, onTap: () => { this.typesOpen = false; this.ws.jump(); }})
  }

  @Builder
  ManualPanel() {
    SectionTitle({title: '已选 ' + this.chosen.length + ' / ' + this.pool.length + ' 题', action: '改为自动组卷',
      dark: this.dark, onAction: () => { this.manual = false; this.ws.jump(); }})
    ForEach(this.pool.slice(this.first, this.first + 4), (q: Edition) => {
      ItemRow({title: brief(q.stem), subtitle: writtenLabel(q) + ' · ' + DIFFICULTY[q.level - 1],
        arrow: false, showIcon: false, value: this.chosen.includes(q.key) ? '✓ 已选' : '选择', dark: this.dark, onTap: () => {
          if (this.chosen.includes(q.key)) this.chosen = this.chosen.filter((k: string) => k !== q.key);
          else if (this.chosen.length < (this.taskLimit || (this.followup() ? this.ws.criteria.count : 500))) this.chosen = this.chosen.concat([q.key]);
          else this.ws.toast('本次最多可选 ' + (this.taskLimit || (this.followup() ? this.ws.criteria.count : 500)) + ' 题。');
        }})
    }, (q: Edition) => q.key)
    if (this.pool.length > 4) {
      Row({space: 12}) {
        Action({label: '上一页', dark: this.dark, compact: true, kind: 'soft', disabled: !this.first,
          onTap: () => { this.first -= 4; this.ws.jump(); }})
        Text((this.first / 4 + 1) + ' / ' + Math.ceil(this.pool.length / 4)).fontColor(ink(this.dark))
          .textAlign(TextAlign.Center).layoutWeight(1)
        Action({label: '下一页', dark: this.dark, compact: true, kind: 'soft', disabled: this.first + 4 >= this.pool.length,
          onTap: () => { this.first += 4; this.ws.jump(); }})
      }.width('100%')
    }
    Action({label: '开始' + this.mode + ' · ' + this.actual() + ' 题', dark: this.dark, tag: 'begin-sheet',
      disabled: !this.actual(), onTap: () => this.start()})
  }

  build() {
    Column({space: 14}) {
      Text(this.titleText()).fontSize(24).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
      if (this.taskTip && (this.ws.criteria.collection !== '今日' || this.filter.collection === '今日')) {
        Hint({text: this.taskTip, dark: this.dark})
      }
      if (this.unfinished) {
        ItemRow({title: '继续本任务未完成的练习', subtitle: '第 ' + (this.unfinished.cursor + 1) + ' 题', dark: this.dark,
          icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('答题', this.unfinished?.id || '', '', true)})
      } else if (this.typesOpen) { this.TypesPanel() }
      else if (this.advanced) { this.FilterPanel() }
      else if (this.manual) { this.ManualPanel() }
      else {
        if (!this.followup()) {
          DropChoice({title: '作答模式', labels: MODES, selected: MODES.indexOf(this.mode), dark: this.dark, choose: (i: number) => {
            const x = MODES[i];
            if (this.mode === x) return;
            this.mode = x;
            if (x !== '诊断' && this.filter.collection === '诊断') this.filter.collection = '综合';
            if (!this.manual) this.refresh();
          }})
        }
        if (this.mode === '模拟') {
          Field({title: '考试时长（分钟）', numeric: true, value: String(this.minutes), dark: this.dark, max: 3,
            edit: (x: string) => { this.minutes = Number(x); }})
          LineText({text: '开始后计时，离开页面仍会计时。到时交卷，简答题交卷后自评。', dark: this.dark})
        } else {
          LineText({text: this.mode === '背题' ? '直接显示答案，不计成绩或掌握证据。' : this.mode === '诊断' ?
            '按知识点抽样，交卷后查看薄弱点。' : this.ws.prefs.instant ? '即时判题已开启，作答后可查看解析。' : '交卷时判题。', dark: this.dark})
        }
        SectionTitle({title: '可选 ' + this.pool.length + ' 题', action: '筛选题目', dark: this.dark,
          onAction: () => { this.advanced = true; this.ws.jump(); }})
        if (!this.manual) {
          Field({title: '目标题数', value: String(this.filter.count), numeric: true, max: 3, tag: 'sheet-count',
            dark: this.dark, edit: (x: string) => { this.filter.count = Number(x); }})
        }
        if (!this.pool.length || (!this.manual && this.pool.length < this.filter.count)) {
          Hint({text: this.pool.length ? '还缺 ' + (this.filter.count - this.pool.length) + ' 题，将按实际数量出卷，不重复凑数。' :
            '暂无满足条件的题目。可以调整筛选，或导入和补充题目。', warning: true, dark: this.dark})
          Row({space: 10}) {
            Action({label: '导入题库', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('导入题库', this.filter.topic)}).layoutWeight(1)
            if (this.ws.tab === '计划') {
              Action({label: '补题与核验', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('题库建设', this.filter.topic)}).layoutWeight(1)
            } else {
              Action({label: '手动出题', kind: 'soft', dark: this.dark,
                onTap: () => this.ws.go('新建题目', this.filter.paper, this.filter.topic)}).layoutWeight(1)
            }
          }
        }
        if (this.pool.length) {
          Action({label: '开始' + this.mode + ' · ' + this.actual() + ' 题', dark: this.dark, tag: 'begin-sheet',
            disabled: !this.actual() || this.actual() > 500, onTap: () => this.start()})
          Action({label: this.chosen.length ? '继续挑题 · 已选 ' + this.chosen.length + ' 题' : '手动挑选题目',
            kind: 'neutral', tag: 'sheet-manual', dark: this.dark,
            onTap: () => { this.manual = true; this.ws.jump(); }})
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
