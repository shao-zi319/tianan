import { Workspace } from '../services/Workspace';
import { daily, DayPlan } from '../domain/Planner';
import { current, newSpace, Session, Task, Topic, Space, Activity } from '../domain/Types';
import { selection, candidates, summarize, Mastery } from '../domain/Practice';
import { available, coverage, Coverage } from '../domain/Bank';
import { shortDay } from '../domain/Common';
import { PracticeWaves } from '../pages/ShoreFlow';
import { SectionTitle, Action, ItemRow, LineText, Metric, Hint, Icon, ink, accent, panel, pale } from './Controls';

@Component
export struct StudyHome {
  @ObjectLink @Watch('refresh') ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @Prop across: boolean = false;
  @State agenda: DayPlan = daily(newSpace());
  @State resume: Session | undefined = undefined;
  @State ready: number = 0;
  @State wrong: number = 0;
  @State gaps: number = 0;
  @State learned: number = 0;
  @State stable: number = 0;
  @State total: number = 0;
  @State shown: number = 6;
  private last: Space | undefined = undefined;
  private day: string = '';

  aboutToAppear(): void { this.refresh(); }

  private refresh(): void {
    if (!this.ws.hasSpace() || (this.last === this.ws.space && this.day === this.ws.today)) return;
    this.last = this.ws.space;
    this.day = this.ws.today;
    const s = this.ws.space;
    this.agenda = daily(s, this.ws.today);
    this.resume = s.sessions.find((r: Session) => !r.finished);
    this.ready = available(s).length;
    this.wrong = candidates(s, selection('错题')).length;
    this.gaps = coverage(s).reduce((n: number, c: Coverage) => n + c.gap, 0);
    this.stable = summarize(s).filter((m: Mastery) => m.label === '稳定掌握').length;
    this.total = current(s).topics.length;
    const topics = new Set<string>();
    s.activity.forEach((a: Activity) => { if (a.kind === '学习') topics.add(a.topic); });
    this.learned = current(s).topics.filter((t: Topic) => topics.has(t.id)).length;
  }

  private openTask(task: Task): void {
    if (task.kind === '学习') this.ws.go('学习任务', task.topic, task.id);
    else this.ws.compose('专项', '', task.topic, task.count, task.id);
  }

  private primaryLabel(): string {
    if (this.resume) return '继续' + this.resume.mode;
    if (this.ws.space.state === '草稿') return '继续规划';
    if (this.agenda.paused) return '查看目标';
    if (this.agenda.reviewLimit) return '复习到期题';
    if (this.agenda.cardLimit) return '复习卡片';
    if (this.agenda.tasks.length) return this.agenda.tasks[0].kind === '学习' ? '开始学习' : '开始练习';
    return '查看计划';
  }

  private primary(): void {
    if (this.resume) this.ws.go('答题', this.resume.id);
    else if (this.ws.space.state === '草稿') this.ws.go('调整目标', 'map');
    else if (this.agenda.paused) this.ws.go('目标详情');
    else if (this.agenda.reviewLimit) this.ws.compose('到期', '', '', this.agenda.reviewLimit);
    else if (this.agenda.cardLimit) this.ws.go('复习卡片', 'today', String(this.agenda.cardLimit));
    else if (this.agenda.tasks.length) this.openTask(this.agenda.tasks[0]);
    else this.ws.go('学习计划');
  }

  private summaryText(): string {
    if (this.agenda.paused) return this.ws.space.state === '草稿' ? '补充资料和知识点，确认后开始学习。' : '目标' + this.ws.space.state + '，保留已有进度。';
    if (!this.agenda.budget) return '今天休息，任务将留待下个学习日。';
    if (!this.agenda.planned) return this.agenda.pending || this.agenda.cards || this.agenda.reviews ? '今日时间不足，可调整后续计划。' : '今日计划已完成，可自由练习。';
    return '还需 ' + this.agenda.planned + ' 分钟   ·   已完成 ' + this.agenda.completed.length + ' 项';
  }

  @Builder
  Illustration() {
    Image(this.across ? $r('app.media.bay_wide') : $r('app.media.bay'))
      .width('100%').height('100%').objectFit(ImageFit.Cover).draggable(false).accessibilityLevel('no')
  }

  @Builder
  Welcome() {
    // Let the content determine height when the user enlarges text. The illustration is decorative.
    Column({space: this.wide ? 18 : 10}) {
      Text('从一个目标开始').fontWeight(FontWeight.Bold).fontColor(Color.White)
        .maxLines(1).minFontSize(this.wide ? 23 : 18).maxFontSize(this.wide ? 36 : 25)
      Text(this.wide ? '选好方向，安排每天的学习，用练习检验掌握程度。' :
        (this.across ? '安排每天的学习，用练习检验掌握程度。' : '安排每日学习，\n练习后及时复盘。'))
        .fontSize(this.wide ? 18 : 15).fontColor('#DBF8EF').lineHeight(this.wide ? 28 : 23)
      Row() {
        Action({label: '新建学习目标', kind: 'white', compact: !this.wide, onTap: () => this.ws.go('新建目标')})
      }.width(this.wide ? 178 : 165).margin({top: this.across && !this.wide ? 3 : 13})
    }.width('100%').alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center)
      .padding({left: this.wide ? 42 : 21, right: this.across ? '34%' : '12%', top: 16, bottom: this.across ? 17 : 32})
      .constraintSize({minHeight: this.wide ? 309 : (this.across ? 191 : 232)})
      .backgroundColor('#07554F').background(this.Illustration())
      .borderRadius(23).clip(true)
  }

  @Builder
  GetStarted() {
    SectionTitle({title: '快速开始', dark: this.dark})
    Flex({direction: this.wide ? FlexDirection.Row : FlexDirection.Column}) {
      ItemRow({title: '导入已有题库', subtitle: '支持题岸 Markdown、JSON 和 CSV', icon: $r('app.media.ic_layers'),
        dark: this.dark, onTap: () => this.ws.go('导入题库')}).width(this.wide ? '49%' : '100%')
      ItemRow({title: '试学定量分析', subtitle: '5 道示例题 · 3 个知识点 · 含讲义', icon: $r('app.media.ic_book'),
        dark: this.dark, kind: 'warn', onTap: () => { this.ws.demo(); }}).width(this.wide ? '49%' : '100%')
        .margin(this.wide ? {left: '2%'} : {top: 12})
    }.width('100%')
    if (this.wide) {
      SectionTitle({title: '本机数据', dark: this.dark})
      Row({space: 16}) {
        ItemRow({title: '从备份恢复', subtitle: '校验原始资料、学习记录和计划', dark: this.dark,
          icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('备份与恢复')}).layoutWeight(1)
        ItemRow({title: '模型服务', subtitle: '可选 · 使用自己的兼容 API', dark: this.dark,
          icon: $r('app.media.ic_review'), onTap: () => this.ws.go('模型设置')}).layoutWeight(1)
      }.width('100%')
    }
    LineText({text: '无需注册，学习记录保存在设备上。仅在你主动使用 AI 时连接指定的模型服务。', dark: this.dark, scaleVp: 13})
  }

  @Builder
  Hero() {
    Stack({alignContent: Alignment.Center}) {
      PracticeWaves({running: this.ws.prefs.motion}).width('100%').height(this.wide ? 234 : 203)
      Column({space: 10}) {
        Row() {
          Text(shortDay(this.ws.today)).fontSize(14).fontColor('#CEEFE6').layoutWeight(1)
          Row({space: 5}) {
            Text('目标详情').fontColor('#E6FFF5').fontSize(14)
            Icon({src: $r('app.media.ic_arrow'), color: '#E6FFF5', scaleVp: 14})
          }.padding(5).id('goal-detail').onClick(() => this.ws.go('目标详情'))
        }.width('100%')
        Text(this.ws.space.title).fontSize(this.wide ? 28 : 24).fontColor(Color.White)
          .fontWeight(FontWeight.Bold).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
        Text(this.summaryText()).fontSize(15).lineHeight(22).fontColor('#CBF3E9')
        Row({space: 12}) {
          Action({label: this.primaryLabel(), compact: true, kind: 'white', tag: 'primary-study', onTap: () => this.primary()})
          if (this.ws.space.state === '学习中') {
            Text('调整今天').fontColor('#EDFFF9').fontSize(14).padding(10).id('change-day')
              .onClick(() => this.ws.go('调整目标', 'today'))
          }
        }.margin({top: 9})
      }.alignItems(HorizontalAlign.Start).padding(this.wide ? 27 : 20).width('100%')
    }.width('100%').linearGradient({angle: 126, colors: [['#07554F', 0], ['#087569', 0.74], ['#137E73', 1]]})
      .borderRadius(23).clip(true)
  }

  @Builder
  Agenda() {
    Column({space: 11}) {
      if (this.resume) {
        ItemRow({title: '继续 · ' + this.resume.title, subtitle: this.resume.mode + ' · 第 ' + (this.resume.cursor + 1) +
          ' / ' + this.resume.items.length + ' 题', icon: $r('app.media.ic_clock'), dark: this.dark,
          onTap: () => this.primary()})
      }
      if (this.ws.space.state === '草稿') {
        SectionTitle({title: '准备学习', dark: this.dark})
        ItemRow({title: '添加课程资料', subtitle: '导入教材或粘贴自己的笔记', icon: $r('app.media.ic_book'),
          dark: this.dark, onTap: () => this.ws.go('添加资料')})
        ItemRow({title: '用 AI 拟定知识点', subtitle: '查看将发送的资料，生成可编辑初稿', icon: $r('app.media.ic_review'),
          dark: this.dark, onTap: () => this.ws.go('AI 规划')})
      } else {
        SectionTitle({title: '今日任务', action: '全部计划', dark: this.dark, onAction: () => this.ws.go('学习计划')})
        if (this.agenda.reviewLimit > 0) {
          ItemRow({title: '到期复习', subtitle: '优先巩固上次作答薄弱的内容', value: this.agenda.reviewLimit + ' 题',
            icon: $r('app.media.ic_clock'), dark: this.dark, kind: 'warn',
            onTap: () => this.ws.compose('到期', '', '', this.agenda.reviewLimit)})
        }
        if (this.agenda.cardLimit) {
          ItemRow({title: '记忆卡片', subtitle: '每张预计 1 分钟，先回忆再翻面', value: this.agenda.cardLimit + ' 张',
            icon: $r('app.media.ic_book'), dark: this.dark,
            onTap: () => this.ws.go('复习卡片', 'today', String(this.agenda.cardLimit))})
        }
        ForEach(this.agenda.tasks.slice(0, this.shown), (t: Task, i: number) => {
          ItemRow({title: t.title, subtitle: t.kind + (t.count ? ' · ' + t.count + ' 题' : '') +
            (t.date < this.ws.today ? ' · 前期未完成' : ''), value: t.minutes + ' 分钟', dark: this.dark,
            icon: t.kind === '学习' ? $r('app.media.ic_book') : $r('app.media.ic_layers'),
            tag: 'today-' + i, onTap: () => this.openTask(t)})
        }, (t: Task) => t.id)
        if (this.agenda.tasks.length > this.shown) {
          Action({label: '展开更多任务', kind: 'text', dark: this.dark, onTap: () => { this.shown += 10; }})
        }
        if (!this.agenda.tasks.length && !this.agenda.reviewLimit && !this.agenda.cardLimit) {
          Hint({text: this.summaryText(), dark: this.dark})
        }
        if (this.agenda.pending > 0 || this.agenda.reviews > this.agenda.reviewLimit || this.agenda.cards > this.agenda.cardLimit) {
          ItemRow({title: '重新安排后续任务', subtitle: '还有 ' + this.agenda.pending + ' 项任务、' +
            (this.agenda.reviews - this.agenda.reviewLimit) + ' 道到期题、' + (this.agenda.cards - this.agenda.cardLimit) + ' 张卡片超出今日预算。', dark: this.dark,
            icon: $r('app.media.ic_clock'), kind: 'warn', onTap: () => this.ws.go('调整目标', 'replan')})
        }
        ForEach(this.agenda.completed, (t: Task) => {
          ItemRow({title: '已完成 · ' + t.title, subtitle: t.kind, dark: this.dark, showIcon: false, value: '✓',
            arrow: false, onTap: () => this.ws.go('知识点详情', t.topic)})
        }, (t: Task) => t.id)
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
        .onClick(() => this.ws.go('复习队列'))
      if (this.ready) {
        Row({space: 10}) {
          Action({label: '今日组卷', kind: 'soft', dark: this.dark,
            onTap: () => this.ws.compose('今日')}).layoutWeight(1)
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
        LineText({text: '稳定掌握 ' + this.stable + ' 个 · ' + (this.gaps ? '题库还缺 ' + this.gaps + ' 题' : '查看知识点覆盖'), dark: this.dark})
      }.padding(18).borderRadius(18).backgroundColor(panel(this.dark)).width('100%').onClick(() => this.ws.go('知识结构'))
      if (!this.wide && this.total > 0 && this.ready > 0) {
        ItemRow({title: '基线诊断', subtitle: '优先从不同知识点抽题，了解当前水平', dark: this.dark,
          icon: $r('app.media.ic_review'), onTap: () => this.ws.compose('诊断')})
      }
      ItemRow({title: 'AI 导师', subtitle: '提问、查看会话与整理笔记', icon: $r('app.media.ic_review'),
        dark: this.dark, onTap: () => this.ws.go('导师会话')})
      if (this.agenda.cards > 0) {
        ItemRow({title: '记忆卡片', value: this.agenda.cards + ' 张到期', icon: $r('app.media.ic_book'),
          dark: this.dark, onTap: () => this.ws.go('复习卡片')})
      }
    }.width('100%')
  }

  build() {
    Column({space: 15}) {
      if (!this.ws.hasSpace()) {
        this.Welcome()
        this.GetStarted()
      } else if (this.wide) {
        Row({space: 22}) {
          Column({space: 15}) {
            this.Hero()
            this.Agenda()
          }.layoutWeight(3)
          Column({space: 15}) {
            this.Overview()
            ItemRow({title: '基线诊断', subtitle: '优先从不同知识点抽题，了解当前水平', dark: this.dark,
              icon: $r('app.media.ic_review'), onTap: () => this.ws.compose('诊断')})
          }.layoutWeight(2)
        }.width('100%').alignItems(VerticalAlign.Top)
      } else {
        this.Hero()
        this.Agenda()
        this.Overview()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
