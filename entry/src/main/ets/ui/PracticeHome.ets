import { shoreSurface } from './ShoreSurface';
import { Workspace } from '../services/Workspace';
import { Edition, Session, Paper, Space, newGoal, newTopic, newSpace } from '../domain/Types';
import { stamp } from '../domain/Common';
import { available, importPaper, info, decodePaper } from '../domain/Bank';
import { score, Score } from '../domain/Practice';
import { daily } from '../domain/Planner';
import { catalogTasks, PaperTask, lastScore } from '../domain/CatalogPlan';
import { pointsLabel } from '../model/Feedback';
import { context, decode } from '../services/Files';
import { PracticeWaves } from '../pages/ShoreFlow';
import { localSubjects, LocalSubject } from '../domain/LocalCatalog';
import { CourseList } from './CourseList';
import { ItemRow, SectionTitle, Icon, ink, canvas, panel, pale, edge, dim, accent, pressEffect } from './Controls';

// Original SectionHeading, shared by the three independent profile previews.
@Component
export struct CollectionHeading {
  @Prop label: string;
  @Prop kind: string;
  @Prop itemCount: number;
  @Prop expanded: boolean = false;
  @Prop dark: boolean = false;
  @Prop motion: boolean = true;
  @Prop action: string = '';
  toggle: () => void = () => {};
  open: () => void = () => {};

  build() {
    Row({space: 10}) {
      Text(this.label).fontSize(18).fontWeight(FontWeight.Medium).fontColor(ink(this.dark)).layoutWeight(1)
      if (this.action) {
        Text(this.action).fontSize(14).fontColor(accent(this.dark)).height(36)
          .clickEffect(pressEffect(this.motion)).onClick(this.open)
      }
      if (this.itemCount > 5) {
        Row({space: 3}) {
          Text(this.expanded ? '收起' : '查看全部').fontSize(14).fontColor(dim(this.dark))
          Row() { Icon({src: $r('app.media.ic_right'), color: dim(this.dark), scaleVp: 15}) }
            .rotate({angle: this.expanded ? -90 : 0})
            .animation({duration: this.motion ? 180 : 0, curve: Curve.EaseOut})
        }.height(36).id('more-' + this.kind).accessibilityGroup(true)
          .accessibilityText((this.expanded ? '收起' : '查看全部') + this.label)
          .clickEffect(pressEffect(this.motion)).onClick(this.toggle)
      }
    }.width('100%').margin({top: 10})
  }
}

@Component
export struct Records {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop recent: boolean = false;
  @Prop wide: boolean = false;
  @State private expanded: boolean = false;

  private label(r: Session, result: Score): string {
    if (!r.finished) return '继续' + r.mode;
    if (r.mode === '背题') return '已背完';
    return pointsLabel(result.points, result.graded);
  }

  @Builder
  Record(r: Session, result: Score, i: number) {
    Row({space: 12}) {
      Icon({src: $r('app.media.ic_clock'), color: dim(this.dark), scaleVp: 19})
      Column({space: 6}) {
        Text(r.title).fontColor(ink(this.dark)).fontSize(16).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
        Text(stamp(r.started)).fontSize(13).fontColor(dim(this.dark))
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Column({space: 4}) {
        Text(this.label(r, result)).fontSize(16).fontColor(accent(this.dark)).fontWeight(FontWeight.Medium)
        Text(!r.finished ? '第 ' + (r.cursor + 1) + ' / ' + r.items.length + ' 题' :
          r.mode === '背题' ? r.items.length + ' 题' : result.points + ' / ' + result.total + ' 题')
          .fontSize(13).fontColor(dim(this.dark))
      }.alignItems(HorizontalAlign.End)
      if (this.wide) { Icon({src: $r('app.media.ic_right'), color: dim(this.dark), scaleVp: 18}) }
    }.width('100%').padding(16).backgroundColor(this.recent ? Color.Transparent : panel(this.dark))
      .borderRadius(20).clickEffect(pressEffect(this.ws.prefs.motion, 0.985))
      .id((this.recent ? 'recent-' : 'history-') + i).accessibilityGroup(true)
      .onClick(() => this.ws.go(r.finished ? r.mode === '背题' ? '复盘' : '学习复盘' : '答题', r.id))
  }

  build() {
    Column({space: 12}) {
      if (this.recent) {
        Text('最近记录').fontSize(18).fontWeight(FontWeight.Medium).fontColor(ink(this.dark)).margin({top: 10})
      } else {
        CollectionHeading({label: '练习记录', kind: 'history', itemCount: this.ws.space.sessions.length, expanded: this.expanded,
          dark: this.dark, motion: this.ws.prefs.motion, action: this.ws.space.sessions.length ? '筛选' : '',
          open: () => this.ws.go('练习记录'), toggle: () => { this.expanded = !this.expanded; }})
      }
      if (this.ws.space.sessions.length) {
        Column({space: this.recent ? 0 : 10}) {
          ForEach(this.ws.space.sessions.slice(0, this.recent ? 3 : this.expanded ? this.ws.space.sessions.length : 5),
            (r: Session, i: number) => {
              if (this.recent && i > 0) { Divider().color(edge(this.dark)).width('90%') }
              this.Record(r, score(r), i)
            }, (r: Session) => r.id + '-' + r.finished + '-' + r.cursor)
        }.width('100%').backgroundColor(this.recent ? panel(this.dark) : Color.Transparent).borderRadius(20)
      } else {
        Text('交卷后，练习记录会保存在这里。').fontColor(dim(this.dark)).fontSize(15)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct PracticeHome {
  @ObjectLink @Watch('refresh') ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @Prop portrait: boolean = false;
  @Prop viewport: number = 0;
  @State assigned: string[] = [];
  @State subjects: LocalSubject[] = [];
  @State recent: Session | undefined = undefined;
  @State today: string = '';
  private last: Space | undefined = undefined;
  private day: string = '';
  private retryRows: Edition[] = [];

  aboutToAppear(): void { this.refresh(); }

  private refresh(): void {
    const s = this.ws.space;
    if (this.last === s && this.day === this.ws.today) return;
    this.last = s;
    this.day = this.ws.today;
    this.subjects = localSubjects(s);
    this.recent = s.sessions[0];
    this.retryRows = [];
    if (this.recent?.finished) {
      const byKey = new Map<string, Edition>();
      for (const q of available(s)) byKey.set(q.key, q);
      for (const item of this.recent.items) {
        const q = byKey.get(item.key);
        if (!q) { this.retryRows = []; break; }
        this.retryRows.push(q);
      }
    }
    if (this.ws.hasPlan() && s.state === '学习中') {
      const d = daily(s, this.day);
      this.assigned = catalogTasks(s, this.day, d).map((link: PaperTask) => link.paper);
      this.today = d.planned ? '还需 ' + d.planned + ' 分钟' +
        (d.reviewLimit + d.cardLimit ? ' · ' + (d.reviewLimit + d.cardLimit) + ' 项到期' : '') :
        d.pending ? '还有任务待安排' : d.budget ? '今日任务已完成' : '今天休息';
    } else {
      this.assigned = [];
      this.today = '';
    }
  }

  private heroTitle(): string {
    if (this.recent) {
      const r = this.recent;
      // A full paper features the course, like the original app. Mixed and task papers keep their own title.
      if (!r.task && r.items.length) {
        const first = r.items[0].key;
        const course = this.subjects.find((s: LocalSubject) => s.papers.some((p: Paper) =>
          p.keys[0] === first && p.keys.length === r.items.length && p.keys.every((key: string, i: number) => r.items[i].key === key)));
        if (course) return course.title;
      }
      return r.title;
    }
    return this.subjects.length ? this.subjects[0].title : '导入你的第一套题';
  }

  private summary(): string {
    if (this.recent) {
      const r = this.recent;
      if (!r.finished) return r.mode + '   ·   第 ' + (r.cursor + 1) + ' / ' + r.items.length + ' 题';
      if (r.mode === '背题') return '已完成背题   ·   共 ' + r.items.length + ' 题';
      return lastScore(r);
    }
    if (!this.subjects.length) return '支持题岸 Markdown、JSON 和 CSV';
    return this.subjects[0].papers.length + ' 套题库   ·   ' + this.subjects[0].count + ' 道题';
  }

  private label(): string {
    if (!this.recent) return this.subjects.length ? '查看试卷' : '导入题库';
    if (!this.recent.finished) return '继续' + this.recent.mode;
    return this.retryRows.length ? (this.recent.mode === '背题' ? '再背一次' : '再练一次') : '回看原卷';
  }

  private start(): void {
    const r = this.recent;
    if (!r && !this.subjects.length) this.ws.go('导入题库');
    else if (!r) this.ws.go('科目题库', this.subjects[0].title);
    else if (!r.finished) this.ws.go('答题', r.id);
    else if (!this.retryRows.length) this.ws.go('复盘', r.id);
    else this.ws.start(this.retryRows, r.title, r.mode === '背题' ? '背题' : '刷题');
  }

  private async trial(): Promise<void> {
    const t = newTopic('数据处理', '定量分析');
    const s = newSpace(newGoal('本地题库'), [t], '题库导入');
    let paper: Paper | undefined = undefined;
    await this.ws.run('正在打开示例', async () => {
      const bytes = await context().resourceManager.getRawFileContent('sample.md');
      paper = importPaper(s, decodePaper(decode(bytes.buffer as ArrayBuffer)), info(t.id, '示例'), '定量分析');
    });
    if (paper && this.ws.create(s, '首页')) this.ws.start(available(s), s.papers[0].name, '刷题');
  }

  @Builder
  Hero() {
    Stack({alignContent: Alignment.BottomEnd}) {
      PracticeWaves({running: this.ws.foreground && this.ws.prefs.motion})
        .width('100%').height(this.portrait ? 300 : this.wide ? 222 : 155)
        .opacity(this.dark ? 0.62 : this.portrait ? 0.68 : 0.9)
      Column({space: this.portrait ? 16 : 9}) {
        Text(this.recent ? '最近练习' : '从这里开始')
          .fontSize(this.portrait ? 17 : 14).fontColor(accent(this.dark)).fontWeight(FontWeight.Medium)
        Text(this.heroTitle()).fontSize(this.portrait ? 39 : this.wide ? 32 : 25)
          .fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
        Text(this.summary()).fontSize(this.portrait ? 17 : 14).fontColor(dim(this.dark))
        Row({space: 9}) {
          Text(this.label()).fontSize(16).fontColor(canvas(this.dark)).fontWeight(FontWeight.Medium)
          Icon({src: $r('app.media.ic_arrow'), color: canvas(this.dark), scaleVp: 18})
        }.height(this.portrait ? 56 : 46).padding({left: 20, right: 17}).backgroundColor(ink(this.dark)).borderRadius(15)
          .margin({top: 10}).clickEffect(pressEffect(this.ws.prefs.motion)).id('home-start')
          .accessibilityGroup(true).onClick(() => this.start())
      }.width('100%').padding(this.portrait ? 42 : this.wide ? 32 : 22).alignItems(HorizontalAlign.Start)
      if (this.wide) {
        Button({type: ButtonType.Normal}) {
          Icon({src: $r('app.media.ic_search'), color: ink(this.dark), scaleVp: 22})
        }.width(44).height(44).padding(0).borderRadius(13)
          .attributeModifier(shoreSurface(this.dark, this.ws.prefs.motion))
          .position({right: 22, top: 22}).accessibilityText('搜索题库').id('open-search')
          .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.ws.go('搜索题库'))
      }
    }.width('100%').linearGradient({angle: 125, colors: [[panel(this.dark), 0], [pale(this.dark), 0.7],
      [this.dark ? '#16524C' : '#BEEDE4', 1]]}).borderRadius(26).clip(true)
  }

  build() {
    Column({space: this.wide ? 18 : 14}) {
      this.Hero()
      if (this.today) {
        ItemRow({title: this.ws.space.title, subtitle: this.today, value: '今日计划', dark: this.dark,
          icon: $r('app.media.ic_plan'), onTap: () => this.ws.go('计划')})
      }
      Row() {
        Text(this.subjects.length ? '按科目练习' : '开始练习').fontSize(this.portrait ? 24 : 19)
          .fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).layoutWeight(1)
        Button('全部题库', {type: ButtonType.Normal}).clickEffect(pressEffect(this.ws.prefs.motion)).borderRadius(13)
          .backgroundColor(pale(this.dark)).fontSize(14).fontColor(accent(this.dark)).height(44)
          .onClick(() => this.ws.go('题库'))
      }.width('100%')
      if (this.subjects.length) {
        CourseList({subjects: this.subjects, wide: this.wide, dark: this.dark, motion: this.ws.prefs.motion,
          assigned: this.assigned, viewport: this.viewport, portrait: this.portrait,
          onSubject: (s: LocalSubject) => this.ws.go('科目题库', s.title)})
      } else {
        Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween}) {
          if (!this.ws.hasSpace()) {
            ItemRow({title: '定量分析', subtitle: '示例试卷 · 5 道题', dark: this.dark, icon: $r('app.media.ic_book'),
              tag: 'trial-paper', onTap: () => { this.trial(); }}).width(this.wide ? '49%' : '100%')
          } else {
            ItemRow({title: '导入示例题库', subtitle: '预览后可关联知识点', dark: this.dark,
              onTap: () => this.ws.go('导入题库', '', 'sample')}).width(this.wide ? '49%' : '100%')
          }
          ItemRow({title: '自己出题', subtitle: '编写题目、答案和解析', dark: this.dark,
            icon: $r('app.media.ic_layers'), onTap: () => this.ws.go('新建题目')})
            .width(this.wide ? '49%' : '100%').margin({top: this.wide ? 0 : 12})
        }.width('100%')
      }
      if (this.ws.space.sessions.length) {
        Records({ws: this.ws, dark: this.dark, recent: true, wide: this.wide})
      } else if (!this.ws.hasSpace()) {
        SectionTitle({title: '本机资料', dark: this.dark})
        ItemRow({title: '从备份恢复', subtitle: '导入之前保存的题库与练习记录', dark: this.dark,
          icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('备份与恢复')})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
