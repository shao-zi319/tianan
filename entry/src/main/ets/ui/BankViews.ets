import { Workspace } from '../services/Workspace';
import { current, Space, Edition, Paper, Topic, DIFFICULTY, TYPES, Session, ResponseItem, topicTitle } from '../domain/Types';
import { available, assignTopics, currentQuestions, coverage, Coverage, exportPaper, paperOf } from '../domain/Bank';
import { selection, candidates, score } from '../domain/Practice';
import { brief, copy, dateKey, normalized, requireThat, stamp } from '../domain/Common';
import { questionName } from '../model/Validation';
import { saveText } from '../services/Files';
import { TopicPicker } from './BankImport';
import { Action, Field, LineText, ItemRow, SectionTitle, Hint, Chip, Choice, Metric,
  ink, dim, panel, pale, accent, warn, layer, edge } from './Controls';

@Component
export struct BankViews {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State query: string = '';
  @State filter: string = '全部';
  @State paper: Paper | undefined = undefined;
  @State items: Edition[] = [];
  @State usable: Edition[] = [];
  @State matrix: Coverage[] = [];
  @State paperName: string = '';
  @State sectionName: string = '';
  @State editing: boolean = false;
  @State bulk: boolean = false;
  @State chosen: string[] = [];
  @State topics: string[] = [];
  @State visible: number = 18;
  @State wrong: number = 0;
  @State starred: number = 0;
  @State due: number = 0;
  @State recite: boolean = false;
  @State includeArchived: boolean = false;
  @State showGaps: boolean = false;
  private kinds: string[] = ['全部', '待核验', '已排除'].concat(TYPES.map((kind: string) => questionName(kind)));

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    const s = this.ws.space;
    if (this.ws.router.page === '题库详情') {
      this.paper = paperOf(s, this.ws.router.id);
      this.paperName = this.paper.name;
      this.sectionName = this.paper.chapter;
    }
    this.items = currentQuestions(s, this.paper?.id || '', !!this.paper);
    this.usable = available(s, this.paper?.id || '');
    this.matrix = coverage(s);
    this.wrong = candidates(s, selection('错题')).length;
    this.starred = candidates(s, selection('收藏')).length;
    this.due = candidates(s, selection('到期')).length;
  }

  private papers(): Paper[] {
    return this.ws.space.papers.filter((p: Paper) => p.archived === this.includeArchived);
  }

  private matching(): Edition[] {
    const query = normalized(this.query);
    return this.items.filter((q: Edition) => {
      if (this.filter === '待核验' && q.verified) return false;
      if (this.filter === '已排除' && !this.ws.space.excluded.includes(q.key)) return false;
      if (this.kinds.indexOf(this.filter) >= 3 && questionName(q.type) !== this.filter) return false;
      if (!query) return true;
      return normalized(q.stem + ' ' + q.analysis + ' ' + q.options.join(' ') + ' ' +
        q.topics.map((t: string) => topicTitle(this.ws.space, t)).join(' ')).includes(query);
    });
  }

  private paperLabel(p: Paper): string {
    const count = this.usable.filter((q: Edition) => q.paper === p.id).length;
    const finished = this.ws.space.sessions.find((r: Session) => !!r.finished && r.mode !== '背题' &&
      r.items.length === p.keys.length && r.items.every((item: ResponseItem, i: number) => item.key === p.keys[i]));
    return (p.chapter ? p.chapter + ' · ' : '') + (p.archived ? '已归档' : count + ' 道可练习') +
      (finished ? ' · 上次 ' + score(finished).rate : '') + (!p.archived && count < p.keys.length ? ' · ' + (p.keys.length - count) + ' 道待处理' : '');
  }

  private rowLabel(q: Edition): string {
    return questionName(q.type) + ' · ' + DIFFICULTY[q.level - 1] + ' · ' + q.origin + ' · v' + q.revision +
      (q.topics.length ? ' · ' + q.topics.map((t: string) => topicTitle(this.ws.space, t)).join('、') : '');
  }

  private edit(q: Edition): void {
    if (this.bulk) {
      this.chosen = this.chosen.includes(q.key) ? this.chosen.filter((k: string) => k !== q.key) : this.chosen.concat([q.key]);
    } else this.ws.go('编辑题目', q.paper, q.key);
  }

  private async exportOne(markdown: boolean): Promise<void> {
    const p = this.paper;
    if (!p) return;
    await this.ws.run('正在准备导出', async () => {
      const text = exportPaper(this.ws.space, p, markdown, this.chosen);
      if (await saveText(p.name.slice(0, 60) + (markdown ? '.md' : '.json'), text)) this.ws.toast('已导出核验通过的题目。');
    });
  }

  private apply(): void {
    const p = this.paper;
    if (!p) return;
    if (this.ws.commit((s: Space) => {
      requireThat(!!this.paperName.trim() && this.paperName.length <= 160, '请填写题库名称。');
      const item = paperOf(s, p.id);
      item.name = this.paperName.trim();
      item.chapter = this.sectionName.trim();
      item.updated = Date.now();
    }, '题库名称已保存')) {
      this.editing = false;
      this.refresh();
    }
  }

  private archive(p: Paper): void {
    this.getUIContext().showAlertDialog({title: p.archived ? '恢复题库？' : '归档题库？',
      message: p.archived ? '恢复后已核验的题目会重新进入练习。' : '从新练习中移除，原有作答和题目版本保留。可在已归档中恢复。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '确认', action: () => {
        if (this.ws.commit((s: Space) => { paperOf(s, p.id).archived = !p.archived; })) this.ws.pop();
      }}
    });
  }

  private assign(): void {
    const p = this.paper;
    if (!p) return;
    this.getUIContext().showAlertDialog({title: '更新知识点归属？',
      message: '将为' + (this.chosen.length ? '选中的 ' + this.chosen.length + ' 题' : '整套题库') +
        '建立新版本。旧版仍可复盘，原掌握证据不会自动转移到其他知识点。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '确认', action: () => {
        if (this.ws.commit((s: Space) => assignTopics(s, p.id, this.topics, this.chosen), '已更新题目归属')) {
          this.bulk = false; this.chosen = []; this.refresh();
        }
      }}
    });
  }

  @Builder
  Shortcuts() {
    Row({space: 10}) {
      Action({label: '导入题库', dark: this.dark, tag: 'bank-import', onTap: () => this.ws.go('导入题库')}).layoutWeight(1)
      Action({label: '手动出题', kind: 'soft', dark: this.dark, tag: 'bank-create', onTap: () => this.ws.go('新建题目')}).layoutWeight(1)
    }
    if (this.ws.hasSpace()) {
      Row() {
        Column() { Metric({label: '错题重练', value: String(this.wrong), dark: this.dark}) }
          .layoutWeight(1).id('mistakes').onClick(() => this.ws.compose('错题'))
        Column() { Metric({label: '我的收藏', value: String(this.starred), dark: this.dark}) }
          .layoutWeight(1).id('favorites').onClick(() => this.ws.compose('收藏'))
        Column() { Metric({label: '到期题', value: String(this.due), dark: this.dark}) }
          .layoutWeight(1).id('due').onClick(() => this.ws.compose('到期'))
      }.width('100%').padding(15).backgroundColor(panel(this.dark)).borderRadius(18)
      Row({space: 10}) {
        Action({label: '自定义组卷', dark: this.dark, kind: 'neutral', onTap: () => this.ws.compose('综合')}).layoutWeight(1)
        Action({label: '覆盖与补题', dark: this.dark, kind: 'neutral', onTap: () => this.ws.go('题库建设')}).layoutWeight(1)
      }
    }
  }

  @Builder
  ListPapers() {
    Column({space: 12}) {
      SectionTitle({title: this.includeArchived ? '已归档' : '本地题库', dark: this.dark, action: this.includeArchived ? '返回列表' : '已归档',
        onAction: () => { this.includeArchived = !this.includeArchived; this.query = ''; }})
      if (this.papers().length || this.query) {
        Field({hint: '搜索题库、章节、题干或解析', value: this.query, dark: this.dark, tag: 'bank-search',
          edit: (x: string) => { this.query = x; this.visible = 18; }})
      }
      ForEach(this.papers().filter((p: Paper) => normalized(p.name + ' ' + p.chapter).includes(normalized(this.query))), (p: Paper) => {
        ItemRow({title: p.name, subtitle: this.paperLabel(p), value: p.keys.length + ' 题', dark: this.dark,
          icon: $r('app.media.ic_book'), tag: 'paper-' + p.id, onTap: () => this.ws.go('题库详情', p.id)})
      }, (p: Paper) => p.id + p.name + p.updated)
      if (!this.papers().length) {
        Hint({text: this.includeArchived ? '没有已归档的题库。' : '还没有本地题库。可导入标准题库或自己录题。', dark: this.dark})
        if (!this.includeArchived) {
          ItemRow({title: '试学定量分析', subtitle: '另建示例空间，包含五种题型', dark: this.dark, kind: 'warn',
            icon: $r('app.media.ic_book'), onTap: () => { this.ws.demo(); }})
        }
      }
      if (this.query && !this.includeArchived) {
        SectionTitle({title: '题目匹配 · ' + this.matching().length, dark: this.dark})
        this.Items()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  Items() {
    ForEach(this.matching().slice(0, this.visible), (q: Edition, index: number) => {
      ItemRow({title: (this.bulk ? this.chosen.includes(q.key) ? '✓  ' : '○  ' : (index + 1) + '. ') +
        brief(q.stem || '图片题', 80), subtitle: this.rowLabel(q), showIcon: false, dark: this.dark,
        value: !q.verified ? '待核验' : this.ws.space.excluded.includes(q.key) ? '已排除' : '',
        kind: q.verified ? '' : 'warn', arrow: !this.bulk, tag: 'item-' + index, onTap: () => this.edit(q)})
    }, (q: Edition, i: number) => q.key + '-' + i + '-' + this.chosen.includes(q.key) + this.bulk)
    if (this.matching().length > this.visible) {
      Action({label: '继续显示', kind: 'text', dark: this.dark, onTap: () => { this.visible += 25; }})
    }
  }

  @Builder
  PaperView(p: Paper) {
    Text(p.name).fontSize(24).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
    LineText({text: this.paperLabel(p), dark: this.dark})
    if (!p.archived) {
      Row({space: 10}) {
        Action({label: '开始刷题', tag: 'practice-paper', disabled: !this.usable.length, dark: this.dark,
          onTap: () => this.ws.start(this.usable, p.name, '刷题')}).layoutWeight(1)
        Action({label: '背题', dark: this.dark, kind: 'soft', disabled: !this.usable.length,
          onTap: () => this.ws.start(this.usable, p.name, '背题')}).layoutWeight(1)
        Action({label: '组卷', kind: 'neutral', dark: this.dark, onTap: () => this.ws.compose('原卷', p.id, '', this.usable.length)}).layoutWeight(1)
      }
    }
    Row({space: 9}) {
      Action({label: '编辑题库', compact: true, kind: 'soft', dark: this.dark, onTap: () => { this.editing = !this.editing; }})
      Action({label: '批量操作', compact: true, kind: 'neutral', dark: this.dark,
        onTap: () => { this.bulk = !this.bulk; this.chosen = []; }})
      Action({label: '追加题目', compact: true, kind: 'neutral', dark: this.dark, onTap: () => this.ws.go('新建题目', p.id)})
    }.width('100%')
    if (this.editing) {
      Field({title: '题库名称', value: this.paperName, dark: this.dark, edit: (x: string) => { this.paperName = x; }})
      Field({title: '科目或章节', value: this.sectionName, dark: this.dark, edit: (x: string) => { this.sectionName = x; }})
      Row({space: 10}) {
        Action({label: '保存', dark: this.dark, onTap: () => this.apply()}).layoutWeight(1)
        Action({label: p.archived ? '恢复题库' : '归档题库', kind: 'danger', dark: this.dark, onTap: () => this.archive(p)}).layoutWeight(1)
      }
    }
    if (this.bulk) {
      Hint({text: this.chosen.length ? '已选 ' + this.chosen.length + ' 道题。' : '在下方点选题目。不选择时操作整套题库。', dark: this.dark})
      TopicPicker({options: current(this.ws.space).topics, chosen: this.topics, dark: this.dark,
        change: (ids: string[]) => { this.topics = ids; }})
      Action({label: this.topics.length ? '更改知识点归属' : '解除知识点归属', kind: 'soft', dark: this.dark, onTap: () => this.assign()})
      if (this.chosen.length) {
        Action({label: '用选中题目组卷', dark: this.dark, onTap: () => {
          this.ws.compose('手选', p.id, '', this.chosen.length);
          this.ws.criteria.selected = this.chosen.slice();
        }})
      }
    }
    Row({space: 9}) {
      Action({label: '导出 Markdown', compact: true, kind: 'text', dark: this.dark, onTap: () => { this.exportOne(true); }})
      Action({label: '导出 JSON', compact: true, kind: 'text', dark: this.dark, onTap: () => { this.exportOne(false); }})
    }
    Field({hint: '查找题干、选项或解析', value: this.query, dark: this.dark, edit: (x: string) => { this.query = x; }})
    Scroll() {
      Row({space: 8}) {
        ForEach(this.kinds, (v: string) => {
          Chip({label: v, active: v === this.filter, dark: this.dark, onTap: () => { this.filter = v; this.visible = 18; }})
        })
      }
    }.width('100%').scrollable(ScrollDirection.Horizontal).align(Alignment.Start).scrollBar(BarState.Off)
    this.Items()
    if (!this.matching().length) { LineText({text: '没有匹配的题目。', dark: this.dark}) }
  }

  @Builder
  Matrix() {
    LineText({text: '仅计入当前版本中已核验、未排除的题目。生成题须经人工确认才能练习。', dark: this.dark})
    Row({space: 9}) {
      Action({label: '导入题库', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('导入题库', this.ws.router.id)}).layoutWeight(1)
      Action({label: '手动补题', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('新建题目', '', this.ws.router.id)}).layoutWeight(1)
    }
    ItemRow({title: 'AI 分批出题', subtitle: '按知识点缺口规划，可预览资料范围和请求次数',
      dark: this.dark, icon: $r('app.media.ic_review'), onTap: () => this.ws.go('AI 出题', this.ws.router.id)})
    ItemRow({title: '任务中心', subtitle: '查看生成记录、重试未完成批次', value: String(this.ws.space.jobs.length),
      dark: this.dark, icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('任务中心')})
    if (this.items.some((q: Edition) => !q.verified)) {
      SectionTitle({title: '待人工核验', dark: this.dark})
      ForEach(this.items.filter((q: Edition) => !q.verified).slice(0, this.visible), (q: Edition) => {
        ItemRow({title: brief(q.stem), subtitle: this.rowLabel(q), value: '核验', showIcon: false, dark: this.dark,
          onTap: () => this.edit(q)})
      }, (q: Edition) => q.key)
    }
    SectionTitle({title: '知识点覆盖', action: '编辑目标', dark: this.dark, onAction: () => this.ws.go('调整目标', 'map')})
    if (!this.matrix.length) {
      Hint({text: '先添加知识点，再按实际题量检查覆盖。', dark: this.dark})
    }
    ForEach(this.matrix, (c: Coverage) => {
      Column({space: 10}) {
        Row() {
          Text(c.topic.title).fontColor(ink(this.dark)).fontWeight(FontWeight.Bold).fontSize(17).layoutWeight(1)
          Text(c.ready + ' / ' + c.topic.target + ' 题').fontColor(accent(this.dark)).fontSize(15)
        }.width('100%').onClick(() => this.ws.go('知识点详情', c.topic.id))
        Progress({value: c.ready, total: Math.max(1, c.topic.target), type: ProgressType.Linear})
          .color(accent(this.dark)).backgroundColor(pale(this.dark)).width('100%')
        LineText({text: DIFFICULTY.map((name: string, i: number) => name + ' ' + c.byLevel[i]).join('　') +
          '\n' + TYPES.map((v: string, i: number) => questionName(v) + ' ' + c.byType[i]).join('　'), dark: this.dark, scaleVp: 13})
        LineText({text: (c.sources ? c.sources + ' 处引用' : '待补资料') + ' · 待处理 ' + c.pending + ' · 缺 ' + c.gap + ' 题',
          dark: this.dark, tone: c.gap ? 'warn' : 'accent'})
        Row({space: 10}) {
          Action({label: '补题', compact: true, kind: 'soft', dark: this.dark, onTap: () => this.ws.go('AI 出题', c.topic.id)})
          Action({label: '练习', compact: true, kind: 'neutral', dark: this.dark, disabled: !c.ready,
            onTap: () => this.ws.compose('专项', '', c.topic.id)})
        }
      }.padding(17).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(17)
    }, (c: Coverage) => c.topic.id)
  }

  build() {
    Column({space: 13}) {
      if (this.ws.router.page === '题库建设') { this.Matrix() }
      else if (this.paper) { this.PaperView(this.paper) }
      else if (this.wide) {
        Row({space: 23}) {
          Column({space: 14}) { this.Shortcuts() }.layoutWeight(2)
          Column() { this.ListPapers() }.layoutWeight(3)
        }.width('100%').alignItems(VerticalAlign.Top)
      } else {
        this.Shortcuts()
        this.ListPapers()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
