import { LengthMetrics } from '@kit.ArkUI';
import { Chip, ItemRow, SectionTitle, Action, Field, LineText, Hint, pale, panel, ink, accent } from './Controls';
import { Topic, TopicEdge, DIFFICULTY } from '../domain/Types';
import { CONCEPTS, RELATIONS, listTerms, traitLabel } from '../domain/TopicMap';
import { normalized, unique } from '../domain/Common';

@Component
export struct TopicStructure {
  @Link point: Topic;
  @Link topics: Topic[];
  @Prop scope: string = '';
  @Prop dark: boolean = false;
  @State tool: string = '';
  @State chapterText: string = '';
  @State skillText: string = '';
  @State query: string = '';
  @State target: string = '';
  @State childName: string = '';
  @State duration: string = '';
  @State relation: string = '前置';
  @State shown: number = 0;
  @State shownOutline: number = 0;
  onMerge: (id: string) => void = () => {};
  onSplit: (name: string, minutes: number) => void = () => {};

  aboutToAppear(): void {
    this.chapterText = (this.point.chapters || []).join('、');
    this.skillText = (this.point.skills || []).join('、');
    this.duration = String(Math.max(1, Math.floor(this.point.minutes / 2)));
  }

  private rows(): Topic[] {
    const q = normalized(this.query);
    return this.topics.filter((t: Topic) => t.id !== this.point.id &&
      (!q || normalized(t.title + ' ' + t.module).includes(q)));
  }

  private selected(id: string): boolean {
    if (this.tool === '合并') return this.target === id;
    if (this.relation === '前置') return this.point.requires.includes(id);
    return !!this.point.links?.some((link: TopicEdge) => link.target === id && link.kind === this.relation);
  }

  private pick(id: string): void {
    if (this.tool === '合并') { this.target = id; return; }
    if (this.relation === '前置') {
      this.point.requires = this.selected(id) ? this.point.requires.filter((x: string) => x !== id) :
        this.point.requires.concat([id]);
      return;
    }
    const links = this.point.links || [];
    const fresh: TopicEdge = {target: id, kind: this.relation};
    this.point.links = this.selected(id) ? links.filter((edge: TopicEdge) =>
      edge.kind !== this.relation || edge.target !== id) : links.concat([fresh]);
  }

  private show(tool: string): void {
    this.tool = this.tool === tool ? '' : tool;
    this.shown = 0;
    this.target = '';
    this.query = '';
    if (this.tool === '拆分') this.duration = String(Math.max(1, Math.floor(this.point.minutes / 2)));
  }

  private relationNote(): string {
    if (this.relation === '前置') return '勾选需要先学的知识点，排期时会按这个顺序安排。';
    if (this.relation === '组成') return '选择构成当前知识点的子项。组成关系只表示结构，不改变学习顺序。';
    if (this.relation === '应用') return '选择当前知识点可以用在哪些场景。';
    return '选中的关系会显示在知识结构和详情中。';
  }

  private outlines(): string[] {
    return unique(listTerms(this.scope).concat(this.point.outlines || []));
  }

  @Builder
  Menu(label: string, options: string[], value: string, change: (index: number) => void) {
    Row({space: 12}) {
      Text(label).fontSize(16).fontColor(ink(this.dark))
      Select(options.map((name: string): SelectOption => ({value: name})))
        .selected(options.indexOf(value)).value(value).layoutWeight(1).height(46)
        .optionWidth(OptionWidthMode.FIT_TRIGGER).backgroundColor(pale(this.dark)).menuBackgroundColor(panel(this.dark))
        .fontColor(accent(this.dark)).optionFontColor(ink(this.dark)).selectedOptionFontColor(accent(this.dark))
        .selectedOptionBgColor(pale(this.dark)).onSelect((i: number) => { if (options[i]) change(i); })
    }.width('100%')
  }

  @Builder
  Traits() {
    Field({title: '科目或能力领域', hint: '如 数学、数据分析', max: 100, value: this.point.area || '',
      dark: this.dark, edit: (v: string) => { this.point.area = v; }})
    Field({title: '收录在哪些章节？', hint: '如 描述统计、数据可视化，用顿号分隔', max: 2000, value: this.chapterText,
      dark: this.dark, edit: (v: string) => { this.chapterText = v; this.point.chapters = listTerms(v); }})
    LineText({text: '同一个知识点可以出现在多章，计划只安排一次。', dark: this.dark})
    Field({title: '想练会哪些小技能？', hint: '如 读取表格、计算均值，用顿号分隔', max: 3000, value: this.skillText,
      dark: this.dark, edit: (v: string) => { this.skillText = v; this.point.skills = listTerms(v); }})
    this.Menu('知识类型', ['未设置'].concat(CONCEPTS), this.point.concept || '未设置',
      (i: number) => { this.point.concept = CONCEPTS[i - 1] || ''; })
    this.Menu('难度', ['未设置'].concat(DIFFICULTY), this.point.level ? DIFFICULTY[this.point.level - 1] : '未设置',
      (i: number) => { this.point.level = i || undefined; })
    Field({title: '怎样考核？', hint: '例如，独立完成一道计算题并说明依据', value: this.point.assessment || '',
      max: 300, dark: this.dark, edit: (v: string) => { this.point.assessment = v; }})
  }

  @Builder
  OutlineItems() {
    if (this.outlines().length) {
      Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
        ForEach(this.outlines().slice(this.shownOutline, this.shownOutline + 5), (item: string) => {
          Chip({label: item, active: this.point.outlines?.includes(item) || false, dark: this.dark,
            disabled: item.length > 160, onTap: () => {
              const old = this.point.outlines || [];
              this.point.outlines = old.includes(item) ? old.filter((v: string) => v !== item) : old.concat([item]);
            }})
        }, (item: string) => item)
      }.width('100%')
      if (this.outlines().length > 5) {
        Action({label: this.shownOutline + 5 < this.outlines().length ? '下一页条目' : '回到开头', dark: this.dark,
          kind: 'text', onTap: () => { this.shownOutline = this.shownOutline + 5 < this.outlines().length ? this.shownOutline + 5 : 0; }})
      }
    } else {
      LineText({text: '在「起点」里填写学习范围后，可以将大纲条目对应到这里。', dark: this.dark})
    }
  }

  @Builder
  TopicOptions() {
    if (this.topics.length > 4) {
      Field({hint: '搜索名称或模块', value: this.query, dark: this.dark, edit: (v: string) => {
        this.query = v; this.shown = 0;
      }})
    }
    Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
      ForEach(this.rows().slice(this.shown, this.shown + 4), (t: Topic) => {
        Chip({label: t.title, dark: this.dark, active: this.selected(t.id), onTap: () => this.pick(t.id)})
      }, (t: Topic) => this.tool + this.relation + t.id)
    }.width('100%')
    if (!this.rows().length) {
      LineText({text: '未找到相关知识点。', dark: this.dark})
    }
    if (this.rows().length > 4) {
      Action({label: this.shown + 4 < this.rows().length ? '下一页知识点' : '回到开头', dark: this.dark,
        kind: 'text', onTap: () => { this.shown = this.shown + 4 < this.rows().length ? this.shown + 4 : 0; }})
    }
  }

  @Builder
  Relations() {
    this.Menu('关系类型', ['前置'].concat(RELATIONS), this.relation,
      (i: number) => { this.relation = RELATIONS[i - 1] || '前置'; this.shown = 0; })
    LineText({text: this.relationNote(), dark: this.dark})
    this.TopicOptions()
  }

  @Builder
  Reorganize() {
    if (this.tool === '合并') {
      Hint({text: '选一个知识点并入当前项。名称和考核方式沿用当前项，学习时长与题量相加。原题和笔记随计划版本关联。', dark: this.dark})
      this.TopicOptions()
      Action({label: '合并到这个知识点', disabled: !this.target, dark: this.dark, kind: 'soft', onTap: () => this.onMerge(this.target)})
    } else if (this.tool === '拆分') {
      Hint({text: '原知识点保留题目、笔记和作答记录。新项排在它之后，需单独关联题目并验证掌握情况。', dark: this.dark})
      Field({title: '新知识点名称', hint: '要独立学习的内容', value: this.childName, max: 100, dark: this.dark,
        edit: (v: string) => { this.childName = v; }})
      Field({title: '从 ' + this.point.minutes + ' 分钟中分出多少？', numeric: true, max: 4,
        value: this.duration, dark: this.dark, edit: (v: string) => { this.duration = v; }})
      Action({label: '拆为两项', disabled: !this.childName.trim(), dark: this.dark, kind: 'soft',
        onTap: () => this.onSplit(this.childName, Number(this.duration))})
    }
  }

  build() {
    Column({space: 12}) {
      if (!this.tool) {
        ItemRow({title: '章节、技能与考核', subtitle: traitLabel(this.point) || '选填，可同时归入多个章节',
          dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => this.show('属性')})
        if (this.outlines().length) {
          ItemRow({title: '对应大纲条目', subtitle: '已选 ' + (this.point.outlines?.length || 0) + ' 项',
            dark: this.dark, onTap: () => this.show('大纲')})
        }
        if (this.topics.some((t: Topic) => t.id !== this.point.id)) {
          ItemRow({title: '前置要求和关联', dark: this.dark, subtitle: this.point.requires.length + ' 个前置 · ' +
            (this.point.links?.length || 0) + ' 条关系', onTap: () => this.show('关系')})
        }
        if (this.topics.some((t: Topic) => t.id === this.point.id)) {
          Row({space: 10}) {
            if (this.topics.length > 1) {
              Action({label: '合并知识点', dark: this.dark, kind: 'neutral', onTap: () => this.show('合并')}).layoutWeight(1)
            }
            Action({label: '拆分知识点', dark: this.dark, kind: 'neutral', onTap: () => this.show('拆分')}).layoutWeight(1)
          }.width('100%')
        }
      } else {
        SectionTitle({title: this.tool, action: '返回关联设置', dark: this.dark, onAction: () => this.show('')})
        if (this.tool === '属性') { this.Traits() }
        else if (this.tool === '大纲') { this.OutlineItems() }
        else if (this.tool === '关系') { this.Relations() }
        else { this.Reorganize() }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
