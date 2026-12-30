import { DropChoice } from './DropChoice';
import { SelectionAccessibility } from '../pages/SelectionAccessibility';
import { draftPaperIds } from '../domain/PaperPlanning';
import { preparation } from '../domain/Preparation';
import { PlanSetup } from './PlanSetup';
import { openPlanTask, reviewPlanTask } from './PlanActions';
import { Reflection, noReflection, reflection, summaryNote } from '../domain/StudyFlow';
import { topicAliases } from '../domain/TopicMap';
import { practiceGaps } from '../domain/PlanCredit';
import { Workspace } from '../services/Workspace';
import { daily, DayPlan } from '../domain/Planner';
import { current, newSpace, Job, Session, Task, Topic, Space, Activity, activePlan, topicTitle } from '../domain/Types';
import { selection, candidates, summarize, Mastery } from '../domain/Practice';
import { available, coverage, Coverage } from '../domain/Bank';
import { shortDay } from '../domain/Common';
import { PracticeWaves } from '../pages/ShoreFlow';
import { SectionTitle, Action, ItemRow, LineText, Metric, Hint, Icon, ink, accent, panel, pale, dim, canvas, pressEffect, edge } from './Controls';

@Component
export struct StudyHome {
  @ObjectLink @Watch('refresh') ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @Prop across: boolean = false;
  @State agenda: DayPlan = daily(newSpace());
  @State private followup: Reflection = noReflection();
  @State private wrongDue: number = 0;
  @State private selectedBanks: number = 0;
  @State private planJob: string = '';
  @State resume: Session | undefined = undefined;
  @State ready: number = 0;
  @State wrong: number = 0;
  @State gaps: number = 0;
  @State learned: number = 0;
  @State stable: number = 0;
  @State private budgetProgress: string = '';
  @State private covered: number = 0;
  @State private measured: number = 0;
  @State private scheduleLabel: string = '';
  @State total: number = 0;
  @State private section: string = '今日';
  @State private group: string = '课程';
  @State private rowStart: number = 0;
  @State private rows: string[] = [];
  private sections: string[] = ['今日', '学习工具', '进度'];
  private groups: string[] = ['课程', '练习', '助手'];
  private last: Space | undefined = undefined;
  private shortages: Map<string, number> = new Map<string, number>();
  private day: string = '';

  aboutToAppear(): void {
    const saved = this.ws.router.detail.split('/');
    if (saved[0] === 'home' && this.sections.concat(['全部任务']).includes(saved[1])) {
      this.section = saved[1];
      this.group = this.groups.includes(saved[2]) ? saved[2] : '课程';
      this.rowStart = Math.max(0, Number(saved[3]) || 0);
    }
    this.refresh();
    this.ws.backHandler = () => {
      if (this.section === '今日') return false;
      this.selectPage('今日');
      return true;
    };
  }

  private selectPage(section: string, group: string = this.group, offset: number = 0): void {
    this.section = section;
    this.group = group;
    this.rowStart = offset;
    this.ws.remember('home/' + section + '/' + group + '/' + offset);
    this.ws.jump();
  }

  private refresh(): void {
    if (!this.ws.hasSpace() || (this.last === this.ws.space && this.day === this.ws.today)) return;
    this.last = this.ws.space;
    this.day = this.ws.today;
    const s = this.ws.space;
    this.agenda = daily(s, this.ws.today);
    this.selectedBanks = draftPaperIds(s).length;
    this.planJob = this.selectedBanks ? preparation(s).resume : '';
    this.shortages = practiceGaps(s, this.agenda.tasks);
    this.followup = reflection(s, this.agenda, this.ws.today);
    const plan = activePlan(s);
    const scheduled = new Set<string>(plan?.tasks.map((t: Task) => t.id) || []);
    this.resume = s.sessions.find((r: Session) => !r.finished && scheduled.has(r.task)) ||
      s.sessions.find((r: Session) => !r.finished);
    this.ready = available(s).length;
    const mistakes = new Set<string>();
    for (const q of candidates(s, selection('错题'))) mistakes.add(q.key);
    this.wrong = mistakes.size;
    this.wrongDue = 0;
    if (this.agenda.reviewLimit) {
      for (const q of candidates(s, selection('到期'), this.ws.today).slice(0, this.agenda.reviewLimit)) {
        if (mistakes.has(q.key)) this.wrongDue++;
      }
    }
    const active = current(s).topics.filter((t: Topic) => !t.skipped);
    const used = new Set<string>(active.map((t: Topic) => t.id));
    const bank = coverage(s).filter((c: Coverage) => used.has(c.topic.id));
    this.gaps = bank.reduce((n: number, c: Coverage) => n + c.gap, 0);
    this.covered = bank.filter((c: Coverage) => !c.gap).length;
    const evidence = summarize(s).filter((m: Mastery) => used.has(m.topic));
    this.stable = evidence.filter((m: Mastery) => m.label === '稳定掌握').length;
    this.measured = evidence.filter((m: Mastery) => m.samples > 0).length;
    this.total = active.length;
    const completed = new Set<string>(s.activity.map((a: Activity) => a.task));
    const tasks = plan?.tasks || [];
    const minutes = tasks.reduce((n: number, t: Task) => n + t.minutes, 0);
    const paid = tasks.reduce((n: number, t: Task) => n + (completed.has(t.id) ? t.minutes : 0), 0);
    this.budgetProgress = '已完成任务的预计时长　' + paid + ' / ' + minutes + ' 分钟';
    this.scheduleLabel = (plan?.routine || '灵活推荐') + (plan?.checkins?.length ? ' · 已排 ' + plan.checkins.length + ' 项' : ' · 可按周安排小结和测验');
    const topics = new Set<string>();
    const aliases = topicAliases(current(s).topics);
    s.activity.forEach((a: Activity) => { if (a.kind === '学习') topics.add(aliases.get(a.topic) || a.topic); });
    this.learned = active.filter((t: Topic) => topics.has(t.id)).length;
    const rows: string[] = [];
    if (this.resume) rows.push('继续');
    if (this.agenda.reviewLimit) rows.push('复习');
    if (this.agenda.cardLimit) rows.push('卡片');
    this.agenda.tasks.forEach((t: Task, i: number) => rows.push('待办' + i));
    if (this.followup.note || this.followup.minutes) rows.push('小结');
    if (this.followup.test) rows.push('测验');
    this.agenda.completed.forEach((t: Task, i: number) => rows.push('完成' + i));
    this.rows = rows;
    if (this.rowStart >= rows.length) this.rowStart = Math.max(0, Math.floor((rows.length - 1) / 5) * 5);
  }

  private hasDailyPaper(): boolean {
    return this.agenda.reviewLimit > 0 || this.agenda.tasks.some((t: Task) => t.kind === '练习' &&
      this.shortages.get(t.id) !== t.count && !this.ws.space.sessions.some((r: Session) => !r.finished && r.task === t.id));
  }

  private pendingText(): string {
    const parts: string[] = [];
    const d = this.agenda;
    if (d.pending) parts.push(d.pending + ' 项任务');
    if (d.reviews > d.reviewLimit) parts.push((d.reviews - d.reviewLimit) + ' 道到期题');
    if (d.cards > d.cardLimit) parts.push((d.cards - d.cardLimit) + ' 张卡片');
    return '还有 ' + parts.join('、') + ' 未排进今天。';
  }

  private openTask(task: Task): void {
    openPlanTask(this.ws, task, !!task.count && this.shortages.get(task.id) === task.count);
  }

  private summary(): void {
    if (this.followup.note) {
      this.ws.go('编辑笔记', this.followup.note);
      return;
    }
    this.ws.pendingNote = summaryNote(this.ws.space, this.followup.topic, this.ws.today);
    this.ws.go('编辑笔记', '', 'summary/' + this.ws.today);
  }

  private exam(): void {
    const f = this.followup;
    const filter = selection(f.test, f.count);
    filter.selected = f.keys.slice();
    this.ws.criteria = filter;
    this.ws.go('组卷', '', String(f.limit));
  }

  private primaryLabel(): string {
    if (this.selectedBanks) return this.planJob ? '继续上次规划' : '用题库规划';
    if (this.ws.space.state === '草稿') return current(this.ws.space).guideStep !== undefined ? '继续制定' : '制定计划';
    if (this.resume) return '继续' + this.resume.mode;
    if (this.agenda.paused) return '查看目标';
    if (this.agenda.reviewLimit) return '复习到期题';
    if (this.agenda.cardLimit) return '复习卡片';
    const next = this.agenda.tasks[0];
    if (next && next.count && this.shortages.get(next.id) === next.count) return '为本节补题';
    if (this.agenda.tasks.length) return this.agenda.tasks[0].kind === '学习' ? '开始学习' : '开始练习';
    if (this.followup.minutes) return '写今日小结';
    if (this.followup.test) return this.followup.test;
    return this.ws.hasPlan() ? '每日回顾' : '查看计划';
  }

  private primary(): void {
    if (this.ws.space.state === '草稿') {
      if (this.selectedBanks) {
        if (this.planJob) this.ws.go('任务详情', this.planJob);
        else this.ws.go('AI 规划', 'bank');
      } else if (current(this.ws.space).guideStep !== undefined) this.ws.go('调整目标', 'resume');
      else this.ws.go('新建目标', 'existing');
    }
    else if (this.resume) this.ws.go('答题', this.resume.id);
    else if (this.agenda.paused) this.ws.go('目标详情');
    else if (this.agenda.reviewLimit) this.ws.compose('到期', '', '', this.agenda.reviewLimit);
    else if (this.agenda.cardLimit) this.ws.go('复习卡片', 'today', String(this.agenda.cardLimit));
    else if (this.agenda.tasks.length) this.openTask(this.agenda.tasks[0]);
    else if (this.followup.minutes) this.summary();
    else if (this.followup.test) this.exam();
    else this.ws.go(this.ws.hasPlan() ? '每日回顾' : '学习计划');
  }

  private summaryText(): string {
    if (this.selectedBanks) return this.selectedBanks + ' 套试卷已保存在本机。可用 AI 拆解考点，或直接按试卷排期。';
    if (this.agenda.paused) return this.ws.space.state === '草稿' ? '补充资料和知识点，确认后开始学习。' : '目标' + this.ws.space.state + '，保留已有进度。';
    if (!this.agenda.budget) return '今天休息，任务将留待下个学习日。';
    if (!this.agenda.planned && (this.followup.minutes || this.followup.test)) {
      const extra = this.followup.minutes ? '写一份小结' : '试试' + this.followup.test;
      return '今日安排已完成，还可以' + extra + '。';
    }
    if (!this.agenda.planned) return this.agenda.pending || this.agenda.cards || this.agenda.reviews ? '今日时间不足，可调整后续计划。' : '今日计划已完成，可自由练习。';
    return '还需 ' + this.agenda.planned + ' 分钟   ·   已完成 ' + this.agenda.completed.length + ' 项';
  }

  @Builder
  Hero(welcome: boolean) {
    Stack({alignContent: Alignment.BottomEnd}) {
      PracticeWaves({running: this.ws.foreground && this.ws.prefs.motion}).width('100%').height(this.wide ? 235 : 155)
        .opacity(this.dark ? 0.55 : 0.86)
      Column({space: this.wide ? 14 : 10}) {
        Row({space: 8}) {
          Text(welcome ? '学习目标' : shortDay(this.ws.today)).fontSize(14)
            .fontWeight(FontWeight.Medium).fontColor(accent(this.dark)).layoutWeight(1)
          if (!welcome) {
            Row({space: 5}) {
              Text('目标详情').fontColor(accent(this.dark)).fontSize(14)
              Icon({src: $r('app.media.ic_right'), color: accent(this.dark), scaleVp: 15})
            }.height(38).id('goal-detail').clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.ws.go('目标详情'))
          }
        }.width('100%')
        Text(welcome ? '想学点什么？' : this.ws.space.title).fontSize(this.wide ? 32 : 25)
          .fontColor(ink(this.dark)).fontWeight(FontWeight.Bold).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
        Text(welcome ? '选一个方向，按每天能用的时间安排练习。' : this.summaryText())
          .fontSize(this.wide ? 16 : 15).lineHeight(24).fontColor(dim(this.dark))
        Row({space: 10}) {
          Row({space: 9}) {
            Text(welcome ? '新建目标' : this.primaryLabel()).fontSize(16).fontWeight(FontWeight.Medium)
              .fontColor(canvas(this.dark)).maxLines(1)
            Icon({src: $r('app.media.ic_arrow'), color: canvas(this.dark), scaleVp: 18})
          }.height(48).padding({left: 18, right: 15}).backgroundColor(ink(this.dark)).borderRadius(15)
            .id('primary-study').accessibilityGroup(true).clickEffect(pressEffect(this.ws.prefs.motion))
            .onClick(() => { if (welcome) this.ws.go('新建目标'); else this.primary(); })
        }.margin({top: 10})
      }.width('100%').padding(this.wide ? 30 : 21).alignItems(HorizontalAlign.Start)
    }.width('100%').linearGradient({angle: 125, colors: [[panel(this.dark), 0], [pale(this.dark), 0.7],
      [this.dark ? '#16524C' : '#BEEDE4', 1]]}).borderRadius(26).clip(true)
  }

  @Builder
  GetStarted() {
    SectionTitle({title: '也可以从这里开始', dark: this.dark})
    ItemRow({title: '试学定量分析', subtitle: '体验从讲义、练习到复习的一天', icon: $r('app.media.ic_book'),
      dark: this.dark, onTap: () => { this.ws.demo(); }})
    ItemRow({title: '添加学习资料', subtitle: '导入教材、课件或自己的笔记', icon: $r('app.media.ic_layers'),
      dark: this.dark, onTap: () => this.ws.go('添加资料')})
    ItemRow({title: '从备份恢复', subtitle: '继续之前的学习计划', dark: this.dark,
      icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('备份与恢复')})
    this.Model()
  }

  @Builder
  Model() {
    ItemRow({title: '模型设置', subtitle: this.ws.models.paused ? '所有模型请求已暂停' : '可选 · 自带 API、用量与预算',
      icon: $r('app.media.ic_settings'), dark: this.dark, onTap: () => this.ws.go('模型设置')})
  }

  @Builder
  Segments() {
    Row({space: 4}) {
      ForEach(this.sections, (label: string) => {
        Button({type: ButtonType.Normal}) {
          Text(label).fontSize(15).maxLines(1).minFontSize(12).maxFontSize(15).fontWeight(FontWeight.Medium)
            .fontColor(label === this.section ? accent(this.dark) : dim(this.dark))
        }.height(41).borderRadius(12).layoutWeight(1).padding({left: 4, right: 4})
          .backgroundColor(label === this.section ? pale(this.dark) : Color.Transparent)
          .animation({duration: this.ws.prefs.motion ? 180 : 0, curve: Curve.EaseOut})
          .attributeModifier(new SelectionAccessibility(label, label === this.section)).id('section-' + label)
          .clickEffect(pressEffect(this.ws.prefs.motion))
          .onClick(() => this.selectPage(label))
      }, (label: string) => label)
    }.width('100%').padding(4).backgroundColor(panel(this.dark)).borderRadius(16)
  }

  @Builder
  Tools() {
    Column({space: 11}) {
      DropChoice({title: '工具分类', tag: 'tools-category', labels: ['课程 · 资料与课堂', '练习 · 题库与复习', '助手 · AI 与任务'],
        selected: this.groups.indexOf(this.group), dark: this.dark, choose: (i: number) => this.selectPage('学习工具', this.groups[i])})
      if (this.group === '课程') {
        if (this.total > 0) {
          ItemRow({title: '学习台', subtitle: '按章节阅读、记笔记与练习', icon: $r('app.media.ic_book'),
            dark: this.dark, onTap: () => this.ws.go('学习台')})
        }
        ItemRow({title: '资料与笔记', subtitle: this.ws.space.sources.length + ' 份资料 · ' + this.ws.space.notes.length + ' 篇笔记',
          icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.ws.go('资料')})
        ItemRow({title: '互动课堂', subtitle: '分步讲解、动手实验与自测', icon: $r('app.media.ic_review'),
          dark: this.dark, onTap: () => this.ws.go('互动课堂')})
        ItemRow({title: '知识结构', subtitle: '目录、前置关系和薄弱点', icon: $r('app.media.ic_layers'),
          dark: this.dark, onTap: () => this.ws.go('知识结构')})
      } else if (this.group === '练习') {
        ItemRow({title: '题库建设', subtitle: '查看覆盖、补题和核验', icon: $r('app.media.ic_review'),
          dark: this.dark, onTap: () => this.ws.go('题库建设')})
        if (this.ws.bankServer.origin && this.ws.space.state !== '已归档') {
          ItemRow({title: '从远端题库选卷', subtitle: '导入练习或按新卷调整当前计划', icon: $r('app.media.ic_remote'),
            tag: 'plan-remote', dark: this.dark, onTap: () => this.ws.go('远端题库')})
        }
        if (this.ws.spaces.length > 1) {
          ItemRow({title: '引入已有题库', subtitle: '选择其他空间的试卷，关联本计划', icon: $r('app.media.ic_layers'),
            dark: this.dark, onTap: () => this.ws.go('引入题库')})
        }
        if (this.total && this.ready) {
          ItemRow({title: '基线诊断', subtitle: '从不同知识点抽题，了解当前水平', dark: this.dark,
            icon: $r('app.media.ic_review'), onTap: () => this.ws.compose('诊断')})
        }
        ItemRow({title: '记忆卡片', value: this.agenda.cards + ' 张到期', icon: $r('app.media.ic_book'),
          dark: this.dark, onTap: () => this.ws.go('复习卡片')})
      } else {
        ItemRow({title: 'AI 规划', subtitle: '按已下载的试卷或教材拟定内容和日程', icon: $r('app.media.ic_plan'),
          dark: this.dark, onTap: () => this.ws.go('AI 规划')})
        ItemRow({title: 'AI 导师', subtitle: '提问、查看会话与整理笔记', icon: $r('app.media.ic_review'),
          dark: this.dark, onTap: () => this.ws.go('导师会话')})
        if (this.ws.hasPlan()) {
          ItemRow({title: '复习建议', subtitle: '从作答记录找薄弱点，接着听课或练习', dark: this.dark,
            icon: $r('app.media.ic_review'), tag: 'plan-advice', onTap: () => this.ws.go('复习建议')})
        }
        ItemRow({title: '任务中心', subtitle: '生成进度、暂停与恢复', dark: this.dark, icon: $r('app.media.ic_clock'),
          onTap: () => this.ws.go('任务中心')})
        this.Model()
      }
    }.width('100%')
  }

  @Builder
  TaskRow(t: Task, i: number) {
    ItemRow({title: t.title, subtitle: t.kind + (t.count ? ' · ' + t.count + ' 题' : '') +
      (this.shortages.has(t.id) ? ' · 待补 ' + this.shortages.get(t.id) + ' 题' : '') +
      (t.date < this.ws.today ? ' · 前期未完成' : ''), value: t.minutes + ' 分钟', dark: this.dark,
      icon: t.kind === '学习' ? $r('app.media.ic_book') : $r('app.media.ic_layers'),
      tag: 'today-' + i, onTap: () => this.openTask(t)})
  }

  @Builder
  DoneRow(t: Task) {
    ItemRow({title: '已完成 · ' + t.title, subtitle: t.kind === '练习' ? '查看交卷复盘' : '回看本节', dark: this.dark,
      showIcon: false, value: '✓', onTap: () => reviewPlanTask(this.ws, t)})
  }

  @Builder
  ActivityRow(key: string) {
    if (key === '继续' && this.resume) {
      ItemRow({title: '继续 · ' + this.resume.title, subtitle: this.resume.mode + ' · 第 ' + (this.resume.cursor + 1) +
        ' / ' + this.resume.items.length + ' 题', icon: $r('app.media.ic_clock'), dark: this.dark,
        onTap: () => { if (this.resume) this.ws.go('答题', this.resume.id); }})
    } else if (key === '复习') {
      ItemRow({title: '到期复习', subtitle: this.wrongDue ? '含 ' + this.wrongDue + ' 道错题，交卷后更新间隔' :
        '优先巩固上次作答薄弱的内容', value: this.agenda.reviewLimit + ' 题',
        icon: $r('app.media.ic_clock'), dark: this.dark, kind: 'warn',
        onTap: () => this.ws.compose('到期', '', '', this.agenda.reviewLimit)})
    } else if (key === '卡片') {
      ItemRow({title: '记忆卡片', subtitle: '先回忆再翻面', value: this.agenda.cardLimit + ' 张',
        icon: $r('app.media.ic_book'), dark: this.dark,
        onTap: () => this.ws.go('复习卡片', 'today', String(this.agenda.cardLimit))})
    } else if (key === '小结') {
      ItemRow({title: this.followup.note ? '今日小结' : '写今日小结', subtitle: this.followup.note ?
        '回看今天的学习笔记' : topicTitle(this.ws.space, this.followup.topic) + ' · 写下最难的地方',
        icon: $r('app.media.ic_book'), tag: 'daily-summary', dark: this.dark,
        value: this.followup.note ? '已保存' : '选做 · 5 分钟', onTap: () => this.summary()})
    } else if (key === '测验') {
      ItemRow({title: this.followup.test, subtitle: '从学过的知识点选 ' + this.followup.count + ' 题',
        icon: $r('app.media.ic_review'), tag: 'daily-test', dark: this.dark,
        value: '选做 · ' + this.followup.limit + ' 分钟', onTap: () => this.exam()})
    } else if (key.startsWith('待办')) {
      this.TaskRow(this.agenda.tasks[Number(key.slice(2))], Number(key.slice(2)))
    } else if (key.startsWith('完成')) {
      this.DoneRow(this.agenda.completed[Number(key.slice(2))])
    }
  }

  private previewRows(): number {
    return this.gaps || this.ws.space.jobs.some((j: Job) => j.state === '已暂停') ? 1 : 2;
  }

  @Builder
  Agenda(full: boolean) {
    Column({space: 11}) {
      if (full) {
        SectionTitle({title: '今日任务 · ' + this.rows.length + ' 项', action: '收起', dark: this.dark,
          onAction: () => this.selectPage('今日')})
      } else {
        SectionTitle({title: '今日任务', action: this.rows.length > this.previewRows() ? '全部 ' + this.rows.length + ' 项' : '全部计划',
          dark: this.dark, onAction: () => {
            if (this.rows.length > this.previewRows()) this.selectPage('全部任务');
            else this.ws.go('学习计划');
          }})
      }
      ForEach(this.rows.slice(full ? this.rowStart : 0, full ? this.rowStart + 5 : this.previewRows()), (key: string) => {
        this.ActivityRow(key)
      }, (key: string) => key + this.ws.today)
      if (full && this.rows.length > 5) {
        Row({space: 10}) {
          Action({label: '上一页', disabled: !this.rowStart, kind: 'neutral', dark: this.dark,
            onTap: () => this.selectPage('全部任务', this.group, this.rowStart - 5)}).layoutWeight(1)
          Action({label: '下一页', disabled: this.rowStart + 5 >= this.rows.length, kind: 'soft', dark: this.dark,
            onTap: () => this.selectPage('全部任务', this.group, this.rowStart + 5)}).layoutWeight(1)
        }.width('100%')
      }
      if (full) {
        Action({label: '全部计划', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('学习计划')})
      } else if (!this.agenda.paused) {
        ItemRow({title: '每日回顾', subtitle: this.agenda.pending || this.agenda.reviews > this.agenda.reviewLimit ||
          this.agenda.cards > this.agenda.cardLimit ? this.pendingText() : '已用 ' + this.agenda.spent + ' 分钟 · 查看明日安排',
          icon: $r('app.media.ic_plan'), tag: 'daily-retrospect', dark: this.dark, onTap: () => this.ws.go('每日回顾')})
      }
    }.width('100%')
  }

  @Builder
  Overview() {
    Column({space: 11}) {
      Row() {
        Metric({label: '可练习题', value: String(this.ready), dark: this.dark}).layoutWeight(1)
        Metric({label: '活动错题', value: String(this.wrong), dark: this.dark}).layoutWeight(1)
        Metric({label: '到期复习', value: String(this.agenda.reviews + this.agenda.cards), dark: this.dark, colorful: true}).layoutWeight(1)
      }.padding(15).width('100%').borderRadius(18).backgroundColor(panel(this.dark))
      if (this.ready) {
        Row({space: 10}) {
          Action({label: this.hasDailyPaper() ? '今日组卷' : '自由组卷', kind: 'soft', dark: this.dark,
            onTap: () => this.ws.compose(this.hasDailyPaper() ? '今日' : '综合')}).layoutWeight(1)
          Action({label: '复习队列', kind: 'neutral', dark: this.dark,
            onTap: () => this.ws.go('复习队列')}).layoutWeight(1)
        }
      } else {
        Action({label: '导入本地题库', dark: this.dark, onTap: () => this.ws.go('导入题库')})
      }
      SectionTitle({title: '学习进度', dark: this.dark, action: '查看报告', onAction: () => this.ws.go('学习报告')})
      Column({space: 12}) {
        Row() {
          Text('已学习的知识点').fontSize(15).fontColor(ink(this.dark)).layoutWeight(1)
          Text(this.learned + ' / ' + this.total).fontWeight(FontWeight.Bold).fontSize(16).fontColor(accent(this.dark))
        }.width('100%')
        Progress({value: this.learned, total: Math.max(1, this.total), type: ProgressType.Linear})
          .width('100%').style({strokeWidth: 8}).color(accent(this.dark)).backgroundColor(pale(this.dark))
        LineText({text: this.budgetProgress, dark: this.dark})
        LineText({text: '题量达标 ' + this.covered + ' / ' + this.total + '　·　独立作答证据 ' + this.measured + ' / ' + this.total,
          dark: this.dark})
        LineText({text: '稳定掌握 ' + this.stable + ' 个' + (this.gaps ? ' · 还缺 ' + this.gaps + ' 题' : ''), dark: this.dark, tone: 'accent'})
      }.padding(18).borderRadius(18).backgroundColor(panel(this.dark)).width('100%')
      if (this.ws.hasPlan()) {
        if (this.ready) {
          ItemRow({title: '用卷进度', subtitle: '按卷查看关联考点、已答题目和到期复习', tag: 'plan-bank-progress',
            icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.ws.go('用卷进度')})
        }
        ItemRow({title: '复习日程', subtitle: this.scheduleLabel, tag: 'review-routine', dark: this.dark,
          icon: $r('app.media.ic_review'), onTap: () => this.ws.go('复习日程')})
        ItemRow({title: '全部计划', subtitle: '周历、月历和任务改期', icon: $r('app.media.ic_plan'), dark: this.dark,
          onTap: () => this.ws.go('学习计划')})
      }
      Action({label: '新建目标', kind: 'text', dark: this.dark, onTap: () => this.ws.go('新建目标')})
    }.width('100%')
  }

  @Builder
  Today() {
    if (this.wide) {
      Row({space: 20}) {
        Column({space: 13}) {
          this.Hero(false)
          if (this.ws.space.state !== '草稿') { PlanSetup({ws: this.ws, dark: this.dark, wide: this.wide}) }
        }.layoutWeight(1)
        Column({space: 13}) {
          if (this.ws.space.state === '草稿') { PlanSetup({ws: this.ws, dark: this.dark, wide: this.wide}) }
          else { this.Agenda(false) }
        }.layoutWeight(1)
      }.width('100%').alignItems(VerticalAlign.Top)
    } else {
      this.Hero(false)
      PlanSetup({ws: this.ws, dark: this.dark, wide: this.wide})
      if (this.ws.space.state !== '草稿') { this.Agenda(false) }
    }
  }

  build() {
    Column({space: 15}) {
      if (!this.ws.hasSpace()) {
        this.Hero(true)
        this.GetStarted()
      } else {
        if (this.section !== '全部任务') { this.Segments() }
        ForEach([this.section + this.group], (key: string) => {
          Column({space: 14}) {
            if (this.section === '今日') { this.Today() }
            else if (this.section === '全部任务') { this.Agenda(true) }
            else if (this.section === '学习工具') { this.Tools() }
            else { this.Overview() }
          }.width('100%').transition(this.ws.prefs.motion ?
            TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 8}))
              .animation({duration: 190, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
        }, (key: string) => key)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
