import { shoreSurface } from './ShoreSurface';
import { Workspace } from '../services/Workspace';
import { Edition, Paper, topicTitle } from '../domain/Types';
import { available, currentQuestions } from '../domain/Bank';
import { brief, normalized, unique } from '../domain/Common';
import { CatalogSearch } from './CatalogSearch';
import { catalogTasks, PaperTask, lastScore, displayPaperTitle } from '../domain/CatalogPlan';
import { LocalSubject, LocalTerm, localTerms, matchingSession, paperMatches, sectionOf, subjectTitle,
  SECTIONS, SECTION_NAMES } from '../domain/LocalCatalog';
import { CourseList } from './CourseList';
import { Action, ItemRow, Icon, SectionTitle, pressEffect, accent, canvas, ink, dim, panel, layer, edge, pale } from './Controls';
import { writtenLabel } from '../domain/ExtendedQuestion';

interface CatalogFilter {
  major: string;
  term: string;
  kind: string;
  query: string;
  archived: boolean;
  mode: string;
  offset: number;
  limit: number;
}

function emptyFilter(): CatalogFilter {
  return { major: '', term: '*', kind: '', query: '', archived: false, mode: '刷题', offset: 0, limit: 20 };
}

@Component
export struct BankDirectory {
  @ObjectLink @Watch('checkDate') ws: Workspace;
  @Consume @Watch('queryChanged') catalogQuery: string;
  @Prop viewport: number = 0;
  @Prop portrait: boolean = false;
  @Prop nativeBar: boolean = false;
  scroller: Scroller = new Scroller();
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private filter: CatalogFilter = emptyFilter();
  @State private subject: string = '';
  @State private visible: number = 20;
  @State private papers: Paper[] = [];
  @State private terms: LocalTerm[] = [];
  @State private majors: string[] = [];
  @State private kinds: string[] = [];
  @State private matches: Edition[] = [];
  @State private searching: boolean = false;
  @State private links: PaperTask[] = [];
  @State private assigned: string[] = [];
  private owningRoute: string = '';
  private day: string = '';
  private initialOffset: number = 0;
  private pool: Edition[] = [];
  private ready: Map<string, Edition[]> = new Map<string, Edition[]>();
  private search: Map<string, string> = new Map<string, string>();
  private pending: number = -1;

  aboutToAppear(): void {
    if (this.ws.router.page === '科目题库') this.subject = this.ws.router.id;
    if (this.ws.router.detail.startsWith('{')) {
      try { this.filter = JSON.parse(this.ws.router.detail) as CatalogFilter; } catch (_) {}
    }
    this.owningRoute = this.route();
    this.initialOffset = this.filter.offset || 0;
    this.checkDate();
    this.pool = currentQuestions(this.ws.space, '', true);
    available(this.ws.space).forEach((q: Edition) => {
      const rows = this.ready.get(q.paper) || [];
      rows.push(q);
      this.ready.set(q.paper, rows);
    });
    this.refresh();
    this.visible = this.filter.limit || 20;
    this.ws.backHandler = () => {
      if (this.filter.archived && !this.subject) {
        this.toggleArchived();
        return true;
      }
      return false;
    };
  }

  aboutToDisappear(): void {
    this.owningRoute = '';
    if (this.pending >= 0) clearTimeout(this.pending);
  }

  private route(): string {
    return this.ws.router.page + '/' + this.ws.router.id + '/' + this.ws.space.id;
  }

  private checkDate(): void {
    if (this.route() !== this.owningRoute || this.day === this.ws.today) return;
    this.day = this.ws.today;
    this.links = catalogTasks(this.ws.space, this.day);
    this.assigned = unique(this.links.map((l: PaperTask) => l.paper));
  }

  private queryChanged(): void {
    // Old and new pages can overlap briefly during the original entrance animation.
    if (this.route() !== this.owningRoute || this.filter.query === this.catalogQuery) return;
    this.filter.query = this.catalogQuery;
    this.initialOffset = 0;
    this.refresh();
    try { this.scroller.scrollTo({xOffset: 0, yOffset: 0}); } catch (_) {}
  }

  private remember(): void {
    this.getUIContext().getFocusController().clearFocus();
    try { this.filter.offset = this.scroller.currentOffset().yOffset; } catch (_) { this.filter.offset = 0; }
    this.filter.limit = this.visible;
    this.ws.remember(JSON.stringify(this.filter));
  }

  private restorePosition(): void {
    if (this.initialOffset <= 0 || this.searching || this.route() !== this.owningRoute) return;
    try {
      this.scroller.scrollTo({xOffset: 0, yOffset: this.initialOffset});
      this.initialOffset = 0;
    } catch (_) {}
  }

  private linksFor(p: Paper): PaperTask[] {
    return this.links.filter((l: PaperTask) => l.paper === p.id);
  }

  private linkedLabel(p: Paper): string {
    const linked = this.linksFor(p);
    if (!linked.length) return '';
    if (linked.length > 1) return '今日练习 · ' + linked.length + ' 项';
    const link = linked[0];
    return (link.resume ? '继续任务 · ' : '今日练习 · ') + link.task.title + ' · ' + link.count + ' 题';
  }

  private openLinked(p: Paper): void {
    this.remember();
    const linked = this.linksFor(p);
    if (linked.length !== 1) { this.ws.go('题库详情', p.id); return; }
    const link = linked[0];
    if (link.resume) this.ws.go('答题', link.resume);
    else this.ws.compose('专项', p.id, link.task.topic, link.count, link.task.id);
  }

  private rows(p: Paper): Edition[] { return this.ready.get(p.id) || []; }

  private detail(p: Paper): string {
    const n = this.rows(p).length;
    return SECTION_NAMES[SECTIONS.indexOf(sectionOf(p))] + '   ·   ' + p.keys.length + ' 题' +
      (p.archived ? '   ·   已归档' : n < p.keys.length ? '   ·   ' + n + ' 题可练' : '');
  }

  private previous(p: Paper): string {
    const rows = this.rows(p);
    const unfinished = matchingSession(this.ws.space, rows, false, this.filter.mode);
    if (unfinished) return '继续' + this.filter.mode + ' · 第 ' + (unfinished.cursor + 1) + ' 题';
    const last = matchingSession(this.ws.space, rows, true);
    return last ? lastScore(last) : '';
  }

  private refresh(): void {
    this.visible = 20;
    const f = this.filter;
    if (this.catalogQuery !== f.query) this.catalogQuery = f.query;
    f.offset = 0;
    const all = this.ws.space.papers.filter((p: Paper) => p.archived === f.archived);
    this.majors = unique(all.map((p: Paper) => p.major || '').filter((x: string) => !!x));
    const list = all.filter((p: Paper) => (!this.subject || subjectTitle(p.chapter, p.name) === this.subject) &&
      (!f.major || p.major === f.major) && (f.term === '*' || (p.semester || '') === f.term));
    this.kinds = SECTIONS.filter((kind: string) => list.some((p: Paper) => sectionOf(p) === kind));
    const selected = list.filter((p: Paper) => !f.kind || sectionOf(p) === f.kind);
    this.papers = selected.filter((p: Paper) => paperMatches(p, f.query));
    this.terms = localTerms(this.papers);
    this.ws.remember(JSON.stringify(f));
    this.matches = [];
    if (this.pending >= 0) clearTimeout(this.pending);
    const query = normalized(f.query);
    this.searching = !!query;
    if (!query) return;
    const ids = new Set<string>(selected.map((p: Paper) => p.id));
    this.pending = setTimeout(() => {
      this.pending = -1;
      this.searching = false;
      this.matches = this.pool.filter((q: Edition) => {
        if (!ids.has(q.paper)) return false;
        let words = this.search.get(q.key);
        if (words === undefined) {
          words = normalized(q.stem + ' ' + q.options.join(' ') + ' ' + q.analysis + ' ' +
            q.topics.map((id: string) => topicTitle(this.ws.space, id)).join(' '));
          this.search.set(q.key, words);
        }
        return words.includes(query);
      });
      // If the body search added no results, the semester list may keep its old size.
      if (!this.matches.length) this.restorePosition();
    }, 160);
  }

  private openSubject(subject: LocalSubject, term: string): void {
    const next = emptyFilter();
    next.archived = this.filter.archived;
    next.term = term;
    next.major = this.filter.major;
    next.mode = this.filter.mode;
    const all = this.ws.space.papers.filter((p: Paper) => p.archived === next.archived &&
      (p.semester || '') === term && (!next.major || p.major === next.major) &&
      subjectTitle(p.chapter, p.name) === subject.title);
    next.query = subject.papers.length < all.length ? this.filter.query : '';
    this.remember();
    this.ws.go('科目题库', subject.title, JSON.stringify(next));
  }

  private toggleArchived(): void {
    const next = emptyFilter();
    next.archived = !this.filter.archived;
    this.filter = next;
    this.refresh();
    this.ws.jump();
  }

  private start(p: Paper): void {
    this.remember();
    const rows = this.rows(p);
    if (!rows.length) { this.ws.go('题库详情', p.id); return; }
    const active = matchingSession(this.ws.space, rows, false, this.filter.mode);
    if (active) this.ws.go('答题', active.id);
    else this.ws.start(rows, p.name, this.filter.mode);
  }

  private first(): boolean {
    return !this.subject && this.ws.router.page === '题库' && !this.filter.archived && !this.filter.query &&
      !this.ws.space.papers.some((p: Paper) => !p.archived);
  }

  private paperWidth(): string {
    if (this.portrait) return '48.8%';
    return this.viewport >= 1600 ? '32%' : this.viewport >= 600 ? '49%' : '100%';
  }

  @Builder
  Segment(label: string, kind: string) {
    Text(label).fontSize(14).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
      .height(44).layoutWeight(1).borderRadius(12)
      .fontColor(this.filter.kind === kind ? canvas(this.dark) : dim(this.dark))
      .backgroundColor(this.filter.kind === kind ? ink(this.dark) : Color.Transparent)
      .animation({duration: this.ws.prefs.motion ? 160 : 0, curve: Curve.EaseOut})
      .clickEffect(pressEffect(this.ws.prefs.motion))
      .accessibilityText(label + (this.filter.kind === kind ? '，已选中' : ''))
      .onClick(() => { this.filter.kind = kind; this.refresh(); })
  }

  @Builder
  Major(value: string) {
    Button(value || '全部专业', {type: ButtonType.Normal}).height(44).borderRadius(14).fontSize(15)
      .padding({left: 16, right: 16}).clickEffect(pressEffect(this.ws.prefs.motion))
      .backgroundColor(this.filter.major === value ? pale(this.dark) : panel(this.dark))
      .fontColor(this.filter.major === value ? accent(this.dark) : dim(this.dark))
      .accessibilityText((value || '全部专业') + (value === this.filter.major ? '，已选中' : ''))
      .onClick(() => { this.filter.major = value; this.refresh(); })
  }

  @Builder
  Subjects() {
    if (this.majors.length > 1 || this.filter.major || (this.majors.length && this.ws.space.papers.some((p: Paper) => !p.major && p.archived === this.filter.archived))) {
      Scroll() {
        Row({space: 8}) {
          this.Major('')
          ForEach(this.majors, (name: string) => { this.Major(name) }, (name: string) => name)
        }
      }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
    }
    ForEach(this.terms, (term: LocalTerm) => {
      Column({space: this.wide ? 18 : 14}) {
        Row({space: 8}) {
          Text(term.title || (this.filter.archived ? '已归档' : this.terms.length > 1 ? '其他学期' : '本地题库'))
            .fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).layoutWeight(1)
          Text(term.subjects.length + ' 门').fontSize(14).fontColor(dim(this.dark))
        }.width('100%').margin({top: 8})
        CourseList({subjects: term.subjects, wide: this.wide, portrait: this.portrait, viewport: this.viewport,
          assigned: this.filter.archived ? [] : this.assigned, dark: this.dark, motion: this.ws.prefs.motion,
          onSubject: (s: LocalSubject) => this.openSubject(s, term.title)})
      }.width('100%')
    }, (term: LocalTerm) => term.title + JSON.stringify(this.filter))
  }

  @Builder
  Mode(label: string) {
    Text(label).fontSize(14).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
      .height(40).width(56).borderRadius(12)
      .fontColor(this.filter.mode === label ? canvas(this.dark) : dim(this.dark))
      .backgroundColor(this.filter.mode === label ? ink(this.dark) : Color.Transparent)
      .animation({duration: this.ws.prefs.motion ? 160 : 0, curve: Curve.EaseOut})
      .clickEffect(pressEffect(this.ws.prefs.motion))
      .accessibilityText(label + (this.filter.mode === label ? '，已选中' : ''))
      .onClick(() => { this.filter.mode = label; this.ws.remember(JSON.stringify(this.filter)); })
  }

  @Builder
  PaperCard(p: Paper) {
    Column() {
      Row({space: 5}) {
        Row({space: 12}) {
          if (this.wide) {
            Row() {
              Icon({src: $r('app.media.ic_book'), color: accent(this.dark), scaleVp: 22})
            }.width(44).height(44).justifyContent(FlexAlign.Center).backgroundColor(pale(this.dark)).borderRadius(15)
          }
          Column({space: 6}) {
            Text(displayPaperTitle(p)).fontSize(this.portrait ? 20 : 17).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
            Text(this.detail(p)).fontSize(14).fontColor(dim(this.dark))
            if (this.previous(p)) {
              Text(this.previous(p)).fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(accent(this.dark)).lineHeight(20).id('last-score-' + p.id)
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.rows(p).length) {
            Icon({src: $r('app.media.ic_arrow'), color: accent(this.dark), scaleVp: 18})
          }
        }.padding({top: 17, bottom: 17, left: 17}).layoutWeight(1).constraintSize({minHeight: this.portrait ? 144 : this.wide ? 100 : 78})
          .accessibilityGroup(true).accessibilityText(p.name + '，' + this.detail(p) + '，' +
            (this.rows(p).length ? this.previous(p) || '开始' + this.filter.mode : '查看详情'))
          .clickEffect(pressEffect(this.ws.prefs.motion, 0.985)).id('paper-' + p.id).onClick(() => this.start(p))
        Button('详情', {type: ButtonType.Normal}).fontSize(14).height(44).borderRadius(13)
          .margin({right: 9}).padding({left: 10, right: 10}).fontColor(accent(this.dark)).backgroundColor(pale(this.dark))
          .clickEffect(pressEffect(this.ws.prefs.motion)).accessibilityText(p.name + '，详情与管理')
          .onClick(() => { this.remember(); this.ws.go('题库详情', p.id); })
      }.width('100%')
      if (this.assigned.includes(p.id)) {
        Row({space: 8}) {
          Icon({src: $r('app.media.ic_plan'), color: accent(this.dark), scaleVp: 17})
          Text(this.linkedLabel(p)).fontColor(accent(this.dark)).fontSize(14)
            .fontWeight(FontWeight.Medium).layoutWeight(1).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
          Icon({src: $r('app.media.ic_right'), color: accent(this.dark), scaleVp: 16})
        }.width('100%').padding({left: 12, right: 12, top: 8, bottom: 8}).constraintSize({minHeight: 44})
          .borderRadius(13).backgroundColor(pale(this.dark)).id('paper-task-' + p.id)
          .accessibilityGroup(true).accessibilityText(this.linkedLabel(p)).clickEffect(pressEffect(this.ws.prefs.motion))
          .onClick(() => this.openLinked(p))
      }
    }.width(this.paperWidth()).padding({bottom: this.assigned.includes(p.id) ? 10 : 0})
      .backgroundColor(panel(this.dark))
      .attributeModifier(this.wide ? shoreSurface(this.dark, this.ws.prefs.motion) : undefined)
      .borderRadius(18).margin({bottom: this.viewport >= 600 ? 16 : 0})
  }

  @Builder
  Papers() {
    Row({space: 8}) {
      Column({space: 5}) {
        Text(this.subject).fontSize(20).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
        Text((this.filter.term && this.filter.term !== '*' ? this.filter.term + ' · ' : '') + this.papers.length + ' 套' + (this.wide ? ' · ' +
          this.papers.reduce((n: number, p: Paper) => n + p.keys.length, 0) + ' 道题' : ''))
          .fontSize(14).fontColor(dim(this.dark))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (!this.filter.archived) {
        Row() {
          this.Mode('刷题')
          this.Mode('背题')
        }.padding(4).backgroundColor(layer(this.dark)).borderRadius(16)
      }
    }.width('100%').margin({top: 8}).padding(this.wide ? 28 : 0)
      .backgroundColor(this.wide ? pale(this.dark) : Color.Transparent).borderRadius(22)
    if (this.kinds.length > 1 || this.filter.kind) {
      Row() {
        this.Segment('全部', '')
        ForEach(this.kinds, (kind: string) => { this.Segment(SECTION_NAMES[SECTIONS.indexOf(kind)], kind) })
      }.padding(4).backgroundColor(layer(this.dark)).borderRadius(16).width('100%')
    }
    if (this.papers.length) {
      Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween}) {
        ForEach(this.papers.slice(0, this.visible), (p: Paper, i: number) => {
          if (i > 0 && this.viewport < 600) {
            Divider().width('90%').color(edge(this.dark)).margin({left: '5%'})
          }
          this.PaperCard(p)
        }, (p: Paper) => p.id + '-' + this.filter.mode + '-' + this.linkedLabel(p))
      }.backgroundColor(this.viewport >= 600 ? Color.Transparent : panel(this.dark)).borderRadius(22).width('100%')
      if (this.papers.length > this.visible) {
        Action({label: '更多试卷', kind: 'text', dark: this.dark, onTap: () => { this.visible += 25; }})
      }
    }
  }

  @Builder
  Matches() {
    SectionTitle({title: '题目匹配 · ' + this.matches.length, dark: this.dark})
    ForEach(this.matches.slice(0, this.visible), (q: Edition) => {
      ItemRow({title: brief(q.stem || '图片题', 80), subtitle: writtenLabel(q) + ' · ' +
        (this.ws.space.papers.find((p: Paper) => p.id === q.paper)?.name || ''),
        showIcon: false, dark: this.dark, value: q.verified ? '编辑' : '待核验',
        onTap: () => { this.remember(); this.ws.go('编辑题目', q.paper, q.key); }})
    }, (q: Edition) => q.key)
    if (this.matches.length > this.visible) {
      Action({label: '更多匹配', kind: 'text', dark: this.dark, onTap: () => { this.visible += 25; }})
    }
  }

  @Builder
  Actions() {
    Row({space: 8}) {
      Action({label: '导入题库', tag: 'bank-import', dark: this.dark, kind: this.first() ? 'primary' : 'soft',
        onTap: () => this.ws.go('导入题库')}).layoutWeight(1)
      Action({label: '手动出题', tag: 'bank-create', dark: this.dark, kind: 'neutral',
        onTap: () => this.ws.go('新建题目')}).layoutWeight(1)
      if (!this.first()) {
        Action({label: '组卷', dark: this.dark, kind: 'neutral', onTap: () => this.ws.compose('综合')}).layoutWeight(1)
      }
    }.width('100%')
  }

  build() {
    Column({space: this.wide ? 18 : 14}) {
      if (this.first()) {
        Column({space: 13}) {
          Icon({src: $r('app.media.ic_book'), scaleVp: 34, color: accent(this.dark)})
          Text('把第一套题放进题库').fontSize(21).fontColor(ink(this.dark)).fontWeight(FontWeight.Bold)
          Text('从文件导入或自己出题，保存后就能开始练习。').textAlign(TextAlign.Center)
            .fontSize(15).fontColor(dim(this.dark))
          this.Actions()
        }.padding(this.wide ? 32 : 20).backgroundColor(panel(this.dark)).width('100%').borderRadius(22)
        ItemRow({title: '试用示例题库', subtitle: '预览五种题型，确认后导入本机', dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => this.ws.go('导入题库', '', 'sample')})
      } else {
        if (!this.wide && !this.nativeBar) {
          CatalogSearch({ws: this.ws, dark: this.dark, header: false})
        }
        if (this.subject) { this.Papers() }
        else { this.Subjects() }
        if (this.filter.query && this.matches.length) { this.Matches() }
        if (!this.papers.length && !this.matches.length && !this.searching) {
          Column({space: 12}) {
            Text(this.filter.archived && !this.filter.query ? '没有已归档的题库' : '没有匹配的科目、试卷或题目')
              .fontColor(dim(this.dark)).fontSize(15)
            if (this.filter.query || this.filter.kind || (!this.subject && this.filter.major)) {
              Action({label: '清空筛选', dark: this.dark, kind: 'soft', compact: true, onTap: () => {
                this.filter.query = ''; this.filter.kind = ''; if (!this.subject) this.filter.major = ''; this.refresh();
              }})
            }
          }.width('100%').margin({top: 28, bottom: 14})
        }
        if (!this.filter.archived && !this.subject && this.ws.router.page === '题库') { this.Actions() }
      }
      if (!this.subject && (this.filter.archived || this.ws.space.papers.some((p: Paper) => p.archived))) {
        Action({label: this.filter.archived ? '返回本地题库' : '已归档', kind: 'text', dark: this.dark,
          onTap: () => this.toggleArchived()})
      }
    }.width('100%').alignItems(HorizontalAlign.Start).onSizeChange(() => { this.restorePosition(); })
  }
}
