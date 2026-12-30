import { DropChoice } from './DropChoice';
import { AIForm } from '../domain/AIForms';
import { Workspace } from '../services/Workspace';
import { current, Space, Edition, Paper, DIFFICULTY, TYPES, topicTitle, Topic } from '../domain/Types';
import { available, currentQuestions, coverage, Coverage, paperOf } from '../domain/Bank';
import { BuildPlan, bankQueue, emptyBuild } from '../domain/BankQueue';
import { catalogTasks, PaperTask, lastScore, bindUnused, linkableKeys } from '../domain/CatalogPlan';
import { brief, normalized, requireThat } from '../domain/Common';
import { CatalogFields, catalogFields, classify, batchUpdate, exportLocal, matchingSession, suggestTopics } from '../domain/LocalCatalog';
import { questionName } from '../model/Validation';
import { writtenLabel, WRITTEN_FORMS } from '../domain/ExtendedQuestion';
import { saveText } from '../services/Files';
import { TopicPicker } from './BankImport';
import { BankDirectory } from './BankDirectory';
import { CatalogEditor } from './CatalogEditor';
import { CoverageGrid } from './CoverageGrid';
import { Action, Field, LineText, ItemRow, SectionTitle, Hint, Chip, Choice, Metric, ink, panel, pale, accent, SwitchRow,
  warn } from './Controls';

@Component
export struct BankViews {
  @ObjectLink @Watch('checkDate') ws: Workspace;
  @Prop viewport: number = 0;
  @Prop portrait: boolean = false;
  @Prop nativeBar: boolean = false;
  scroller: Scroller = new Scroller();
  @State linked: PaperTask[] = [];
  @State unassigned: string[] = [];
  @State binding: boolean = false;
  @State target: string[] = [];
  private day: string = '';
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State query: string = '';
  @State filter: string = '全部';
  @State paper: Paper | undefined = undefined;
  @State items: Edition[] = [];
  @State usable: Edition[] = [];
  @State matrix: Coverage[] = [];
  @State private queue: BuildPlan = emptyBuild();
  @State paperName: string = '';
  @State catalog: CatalogFields = catalogFields();
  @State editing: boolean = false;
  @State bulk: boolean = false;
  @State bulkMode: string = '';
  @State newName: string = '';
  @State moveTo: string = '';
  @State level: number = 1;
  @State chosen: string[] = [];
  @State topics: string[] = [];
  @State visible: number = 18;
  @State private detailView: string = '练习';
  @State private questionBase: number = 0;
  @State private linkIndex: number = 0;
  @State private managing: boolean = false;
  @State pending: Edition[] = [];
  @State pendingKind: string = '待核验';
  @State showGaps: boolean = false;
  @State private section: string = '建设';
  @State private startAt: number = 0;
  @State private tuning: boolean = false;
  @State expanded: string = '';
  private gridChanged: boolean = false;
  private kinds: string[] = ['全部', '待核验', '已排除'].concat(TYPES.map((kind: string) => questionName(kind)));

  aboutToAppear(): void {
    if (this.ws.router.page === '题库详情' || this.ws.router.page === '题库建设') this.refresh();
    if (this.paper && this.compactPaper()) {
      const form = this.ws.router.form;
      this.detailView = form?.mode || (this.paper.archived ? '题目' : '练习');
      this.query = form?.query || '';
      this.filter = form?.listing && this.kinds.includes(form.listing) ? form.listing : '全部';
      this.questionBase = Math.min(form?.shown || 0, Math.max(0, Math.floor((this.matching().length - 1) / 3) * 3));
      this.ws.captureForm = (): AIForm => ({mode: this.detailView, query: this.query,
        listing: this.filter, shown: this.questionBase});
    }
    if (this.ws.router.page === '题库建设') {
      const saved = this.ws.router.form;
      this.section = saved?.buildSection || '建设';
      this.pendingKind = saved?.pendingKind || '待核验';
      this.showGaps = !!saved?.gapsOnly;
      this.query = saved?.query || '';
      this.expanded = saved?.coverageTopic || '';
      this.refreshPending();
      const last = this.section === '核验' ? this.pending.length : this.filteredRows().length;
      this.startAt = Math.min(saved?.shown || 0, Math.max(0, Math.floor((last - 1) / 2) * 2));
      this.ws.captureForm = (): AIForm => ({buildSection: this.section, pendingKind: this.pendingKind,
        gapsOnly: this.showGaps, query: this.query, shown: this.startAt, coverageTopic: this.expanded});
    }
    this.ws.hasEdits = () => this.gridChanged || (!!this.paper && this.editing &&
      (this.paperName !== this.paper.name || JSON.stringify(this.catalog) !== JSON.stringify(catalogFields(this.paper))));
    this.ws.backHandler = () => {
      if (this.ws.router.page === '题库建设' && this.expanded) {
        this.leaveGrid(() => { if (this.tuning) this.tuning = false; else this.expanded = ''; });
        return true;
      }
      if (this.binding) { this.binding = false; return true; }
      if (this.managing) { this.managing = false; this.ws.jump(); return true; }
      if (this.bulk) { this.closeBatch(); return true; }
      if (this.editing && !this.ws.hasEdits()) { this.editing = false; return true; }
      return false;
    };
  }

  private leaveGrid(action: () => void): void {
    if (this.gridChanged) {
      this.ws.confirmLeave(() => { this.gridChanged = false; action(); });
    } else action();
  }

  private fromGrid(page: string, id: string = '', detail: string = ''): void {
    this.leaveGrid(() => this.ws.go(page, id, detail));
  }

  private toggleGrid(id: string): void {
    this.leaveGrid(() => { this.expanded = this.expanded === id ? '' : id; });
  }

  private gapsOnly(value: boolean): void {
    if (value && this.expanded && !this.matrix.some((c: Coverage) => c.topic.id === this.expanded && c.gap > 0)) {
      this.leaveGrid(() => { this.expanded = ''; this.showGaps = true; });
    } else this.showGaps = value;
  }

  private filteredRows(): Coverage[] {
    const query = normalized(this.query);
    return this.matrix.filter((c: Coverage) => (!this.showGaps || c.gap > 0) &&
      normalized(c.topic.title + ' ' + c.topic.module).includes(query));
  }

  private refresh(): void {
    const s = this.ws.space;
    if (this.ws.router.page === '题库详情') {
      this.paper = paperOf(s, this.ws.router.id);
      this.paperName = this.paper.name;
      this.catalog = catalogFields(this.paper);
      this.refreshLinks();
    }
    this.items = currentQuestions(s, this.paper?.id || '', !!this.paper);
    this.kinds = ['全部', '待核验', '已排除'].concat(TYPES.map((kind: string) => questionName(kind))).concat(
      WRITTEN_FORMS.filter((name: string) => this.items.some((q: Edition) => q.written?.form === name)));
    this.usable = available(s, this.paper?.id || '');
    if (!this.paper) {
      this.matrix = coverage(s);
      this.queue = bankQueue(s);
      this.refreshPending();
    }
  }

  private checkDate(): void {
    if (this.paper && this.day !== this.ws.today && this.ws.router.page === '题库详情') this.refreshLinks();
  }

  private refreshLinks(): void {
    this.day = this.ws.today;
    this.unassigned = this.paper ? linkableKeys(this.ws.space, this.paper.id) : [];
    this.linkIndex = 0;
    this.linked = catalogTasks(this.ws.space, this.day).filter((t: PaperTask) => t.paper === this.paper?.id);
  }

  private chooseBinding(p: Paper): void {
    const names = suggestTopics(current(this.ws.space).topics, p.name + ' ' + p.chapter, '');
    this.target = names.length === 1 ? names : [];
    this.binding = true;
  }

  private bind(p: Paper): void {
    if (!this.target.length) return;
    const topic = this.target[0];
    const keys = this.unassigned.slice();
    this.getUIContext().showAlertDialog({title: '关联到「' + topicTitle(this.ws.space, topic) + '」？',
      message: '将本卷中 ' + keys.length + ' 道未使用且没有知识点的可练习题加入该知识点。已有作答和原计划日程保持不变。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '确认关联', action: () => {
        if (this.ws.commit((s: Space) => bindUnused(s, p.id, topic, keys), '已关联 ' + keys.length + ' 题')) {
          this.binding = false;
          this.refresh();
        }
      }}
    });
  }

  private task(link: PaperTask): void {
    if (link.resume) this.ws.go('答题', link.resume);
    else this.ws.compose('专项', link.paper, link.task.topic, link.count, link.task.id);
  }

  private refreshPending(): void {
    const excluded = new Set<string>(this.ws.space.excluded);
    this.pending = this.items.filter((q: Edition) => this.pendingKind === '待核验' ? !q.verified && !excluded.has(q.key) :
      excluded.has(q.key));
    this.visible = 18;
  }

  private matching(): Edition[] {
    const query = normalized(this.query);
    return this.items.filter((q: Edition) => {
      if (this.filter === '待核验' && (q.verified || this.ws.space.excluded.includes(q.key))) return false;
      if (this.filter === '已排除' && !this.ws.space.excluded.includes(q.key)) return false;
      if (this.kinds.indexOf(this.filter) >= 3 && writtenLabel(q) !== this.filter) return false;
      if (!query) return true;
      return normalized(q.stem + ' ' + q.analysis + ' ' + q.options.join(' ') + ' ' +
        q.topics.map((t: string) => topicTitle(this.ws.space, t)).join(' ')).includes(query);
    });
  }

  private paperLabel(p: Paper): string {
    const finished = matchingSession(this.ws.space, this.usable, true);
    return (p.chapter ? p.chapter + ' · ' : '') + (p.archived ? '已归档' : this.usable.length + ' 道可练习') +
      (finished ? ' · ' + lastScore(finished) : '') + (!p.archived && this.usable.length < p.keys.length ?
      ' · ' + (p.keys.length - this.usable.length) + ' 道待处理' : '') +
      (p.remoteCode ? '\n远端来源 · ' + p.remoteCode + ' · 导入版本 ' + (p.remoteVersion || '') : '');
  }

  private rowLabel(q: Edition): string {
    return writtenLabel(q) + ' · ' + DIFFICULTY[q.level - 1] + ' · ' + q.origin + ' · v' + q.revision +
      (this.ws.hasPlan() && q.topics.length ? ' · ' + q.topics.map((t: string) => topicTitle(this.ws.space, t)).join('、') : '');
  }

  private open(p: Paper, mode: string): void {
    const active = matchingSession(this.ws.space, this.usable, false, mode);
    if (!active) { this.ws.start(this.usable, p.name, mode); return; }
    this.getUIContext().showAlertDialog({title: '继续上次' + mode + '？',
      message: '已经练到第 ' + (active.cursor + 1) + ' 题。重新开始会保留原记录。',
      primaryButton: {value: '继续', action: () => this.ws.go('答题', active.id)},
      secondaryButton: {value: '重新开始', action: () => this.ws.start(this.usable, p.name, mode)}
    });
  }

  private edit(q: Edition): void {
    if (this.bulk) {
      this.chosen = this.chosen.includes(q.key) ? this.chosen.filter((k: string) => k !== q.key) : this.chosen.concat([q.key]);
    } else this.fromGrid('编辑题目', q.paper, q.key);
  }

  private keys(): string[] {
    return this.chosen.length ? this.chosen : this.matching().map((q: Edition) => q.key);
  }

  private async exportOne(markdown: boolean): Promise<void> {
    const p = this.paper;
    if (!p) return;
    await this.ws.run('正在准备导出', async () => {
      const keys = this.keys();
      requireThat(keys.length > 0, '请先选择题目。');
      const text = exportLocal(this.ws.space, p, markdown, keys);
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
      classify(item, this.catalog);
      item.updated = Date.now();
    }, '题库设置已保存')) {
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

  private closeBatch(): void {
    this.bulk = false;
    this.managing = false;
    this.questionBase = 0;
    this.bulkMode = '';
    this.chosen = [];
    this.topics = [];
    this.newName = '';
    this.moveTo = '';
  }

  private suggest(): void {
    const found = suggestTopics(current(this.ws.space).topics, this.paperName + ' ' + this.catalog.chapter, '');
    if (found.length) this.topics = found;
    else this.ws.toast('题库名与科目中未找到匹配的知识点，请手动选择。');
  }

  private targetPapers(): Paper[] {
    return this.ws.space.papers.filter((p: Paper) => !p.archived && p.id !== this.paper?.id);
  }

  private batch(): void {
    const p = this.paper;
    if (!p) return;
    const keys = this.keys();
    if (!keys.length) { this.ws.toast('当前筛选没有题目。'); return; }
    const split = this.bulkMode === '拆分' ? this.newName.trim() : '';
    const move = this.bulkMode === '移动' ? this.moveTo : '';
    const level = this.bulkMode === '难度' ? this.level : 0;
    const link = this.bulkMode === '知识点';
    if (this.bulkMode === '拆分' && !split) { this.ws.toast('请输入新题库名。'); return; }
    if (this.bulkMode === '移动' && !move) { this.ws.toast('请选择目标题库。'); return; }
    const action = move ? '移入「' + paperOf(this.ws.space, move).name + '」' :
      split ? '移入新题库「' + split + '」' : level ? '难度改为' + DIFFICULTY[level - 1] :
      this.topics.length ? '替换知识点归属' : '解除知识点归属';
    this.getUIContext().showAlertDialog({title: '确认' + action + '？',
      message: '将对' + (this.chosen.length ? '选中' : '当前筛选的全部') + ' ' + keys.length +
        ' 题生效。修改会生成新版本，旧试卷、作答和原掌握证据保留。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '确认', action: () => {
        let changed = 0;
        if (this.ws.commit((s: Space) => {
          changed = batchUpdate(s, p.id, keys, move, split, this.topics, link, level);
        })) {
          this.ws.toast(changed ? '已更新 ' + changed + ' 道题' : '所选题目无需修改');
          this.closeBatch();
          this.refresh();
        }
      }}
    });
  }

  private compactPaper(): boolean {
    return this.ws.tab === '计划' || this.ws.hasPlan();
  }

  private bulkChoices(): string[] {
    return this.compactPaper() ? ['知识点', '难度', '移动', '拆分', '导出'] : ['难度', '移动', '拆分', '导出'];
  }

  @Builder
  ExportFiles() {
    Row({space: 9}) {
      Action({label: '导出 Markdown', compact: true, kind: 'text', dark: this.dark, onTap: () => { this.exportOne(true); }})
      Action({label: '导出 JSON', compact: true, kind: 'text', dark: this.dark, onTap: () => { this.exportOne(false); }})
    }
  }

  @Builder
  BatchPanel(p: Paper) {
    if (!this.managing) {
      SectionTitle({title: this.chosen.length ? '选中 ' + this.chosen.length + ' 题' : '筛选 · ' + this.matching().length + ' 题',
        action: this.chosen.length ? '取消选择' : '全选', dark: this.dark,
        onAction: () => { this.chosen = this.chosen.length ? [] : this.matching().map((q: Edition) => q.key); }})
      LineText({text: '轻点题目多选。未选择时，操作应用于全部筛选结果。', dark: this.dark})
      Action({label: '下一步 · 编辑或导出', tag: 'paper-bulk-next', dark: this.dark, disabled: !this.keys().length,
        onTap: () => { this.managing = true; this.ws.jump(); }})
    } else {
      SectionTitle({title: '处理 ' + this.keys().length + ' 题', action: '重新选题', dark: this.dark,
        onAction: () => { this.managing = false; this.ws.jump(); }})
      DropChoice({title: '批量操作', labels: this.bulkChoices(), dark: this.dark,
        selected: this.bulkChoices().indexOf(this.bulkMode), choose: (i: number) => {
          this.bulkMode = this.bulkChoices()[i];
          if (this.bulkMode === '知识点' && !this.topics.length) this.suggest();
        }})
      if (this.bulkMode === '知识点') {
        TopicPicker({options: current(this.ws.space).topics, chosen: this.topics, dark: this.dark,
          change: (ids: string[]) => { this.topics = ids; }})
        Action({label: this.topics.length ? '替换知识点归属' : '解除知识点归属', kind: 'soft', dark: this.dark,
          onTap: () => this.batch()})
      } else if (this.bulkMode === '难度') {
        Choice({options: DIFFICULTY, selected: DIFFICULTY[this.level - 1], dark: this.dark,
          select: (value: string) => { this.level = DIFFICULTY.indexOf(value) + 1; }})
        Action({label: '调整难度', kind: 'soft', dark: this.dark, onTap: () => this.batch()})
      } else if (this.bulkMode === '移动') {
        if (!this.targetPapers().length) {
          Hint({text: '尚无其他题库，可以使用拆分建立一套新题库。', dark: this.dark})
        }
        if (this.targetPapers().length) {
          DropChoice({title: '目标题库', labels: this.targetPapers().map((p: Paper) =>
            (p.chapter ? p.chapter + ' · ' : '') + p.name + ' · ' + p.keys.length + ' 题'), dark: this.dark,
            selected: this.targetPapers().findIndex((p: Paper) => p.id === this.moveTo),
            choose: (i: number) => { this.moveTo = this.targetPapers()[i].id; }})
        }
        if (this.moveTo) {
          Action({label: '移入所选题库', kind: 'soft', dark: this.dark, onTap: () => this.batch()})
        }
      } else if (this.bulkMode === '拆分') {
        Field({title: '新题库名称', value: this.newName, dark: this.dark, edit: (x: string) => { this.newName = x; }})
        Action({label: '拆分为新题库', kind: 'soft', dark: this.dark, onTap: () => this.batch()})
      }
      if (this.bulkMode === '导出') { this.ExportFiles() }
      if (this.chosen.length && this.bulkMode !== '知识点') {
        Action({label: '用选中题目组卷', dark: this.dark, onTap: () => {
          this.ws.compose('手选', p.id, '', this.chosen.length);
          this.ws.criteria.selected = this.chosen.slice();
        }})
      }
    }
  }

  @Builder
  Items() {
    ForEach(this.matching().slice(this.questionBase, this.bulk || this.compactPaper() ? this.questionBase + 3 : this.visible), (q: Edition, index: number) => {
      ItemRow({title: (this.bulk ? this.chosen.includes(q.key) ? '✓  ' : '○  ' : (this.questionBase + index + 1) + '. ') +
        brief(q.stem || '图片题', 80), subtitle: this.rowLabel(q), showIcon: false, dark: this.dark,
        value: this.ws.space.excluded.includes(q.key) ? '已排除' : !q.verified ? '待核验' : '',
        kind: q.verified ? '' : 'warn', arrow: !this.bulk, tag: 'item-' + index, onTap: () => this.edit(q)})
    }, (q: Edition, i: number) => q.key + '-' + i + '-' + this.chosen.includes(q.key) + this.bulk + '-' + q.topics.join(','))
    if (this.bulk || this.compactPaper()) {
      if (this.matching().length > 3) {
        Row({space: 8}) {
          Action({label: '上一页', disabled: this.questionBase === 0, dark: this.dark, kind: 'soft',
            onTap: () => { this.questionBase = Math.max(0, this.questionBase - 3); }}).layoutWeight(1)
          Text((1 + this.questionBase / 3) + ' / ' + Math.ceil(this.matching().length / 3)).fontColor(ink(this.dark)).fontSize(14)
          Action({label: '下一页', disabled: this.matching().length <= this.questionBase + 3,
            dark: this.dark, kind: 'soft', onTap: () => { this.questionBase += 3; }}).layoutWeight(1)
        }.width('100%')
      }
    } else if (this.matching().length > this.visible) {
      Action({label: '继续显示', kind: 'text', dark: this.dark, onTap: () => { this.visible += 25; }})
    }
  }

  @Builder
  PaperView(p: Paper) {
    Text(p.name).fontSize(24).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
    LineText({text: this.paperLabel(p), dark: this.dark})
    if (this.compactPaper() && !this.editing && !this.bulk && !this.binding) {
      Choice({options: p.archived ? ['题目', '管理'] : ['练习', '题目', '管理'], selected: this.detailView,
        dark: this.dark, select: (v: string) => { this.detailView = v; this.ws.jump(); }})
    }
    if (!this.editing && !this.bulk && !p.archived && !this.binding && (!this.compactPaper() || this.detailView === '练习')) {
      if (this.items.some((q: Edition) => !q.verified && !this.ws.space.excluded.includes(q.key))) {
        Action({label: '逐题核验', tag: 'verify-paper', dark: this.dark,
          onTap: () => this.ws.go('逐题核验', p.id)})
      }
      if (this.linked.length) {
        SectionTitle({title: '今日计划', dark: this.dark, action: '查看计划', onAction: () => this.ws.go('计划')})
        if (this.linked.length > 1) {
          DropChoice({title: '任务', labels: this.linked.map((t: PaperTask) => t.task.title + ' · ' + t.count + ' 题'),
            dark: this.dark, selected: this.linkIndex, choose: (i: number) => { this.linkIndex = i; }})
        }
        ForEach(this.linked.slice(this.linkIndex, this.linkIndex + 1), (link: PaperTask) => {
          ItemRow({title: link.task.title, subtitle: link.resume ? '保留原题和进度' :
            '还需 ' + link.task.count + ' 题 · 本卷可练 ' + link.count + ' 题',
            value: link.resume ? '继续练习' : '专项练习', tag: 'linked-task-' + link.task.id,
            dark: this.dark, icon: $r('app.media.ic_plan'), onTap: () => this.task(link)})
        }, (link: PaperTask) => link.task.id + '-' + link.count + '-' + link.resume)
        SectionTitle({title: '整套试卷', dark: this.dark})
      }
      Row({space: 8}) {
        Action({label: '开始刷题', tag: 'practice-paper', disabled: !this.usable.length, dark: this.dark,
          onTap: () => this.open(p, '刷题')}).layoutWeight(1)
        Action({label: '背题', dark: this.dark, kind: 'soft', disabled: !this.usable.length,
          onTap: () => this.open(p, '背题')}).layoutWeight(1)
        Action({label: '组卷', kind: 'neutral', dark: this.dark, onTap: () => this.ws.compose('原卷', p.id, '', this.usable.length)}).layoutWeight(1)
      }
    }
    if (!this.editing && !this.bulk && !p.archived && this.unassigned.length && (!this.compactPaper() || this.detailView === '管理')) {
      if (this.binding) {
        SectionTitle({title: '关联知识点', action: '取消', dark: this.dark, onAction: () => { this.binding = false; }})
        LineText({text: '只关联未使用的可练习题。若需要逐题指定，请使用批量操作。', dark: this.dark})
        TopicPicker({options: current(this.ws.space).topics.filter((t: Topic) => !t.skipped), multiple: false,
          chosen: this.target, dark: this.dark, change: (ids: string[]) => { this.target = ids; }})
        Action({label: '关联 ' + this.unassigned.length + ' 题', disabled: !this.target.length,
          dark: this.dark, tag: 'link-unused-confirm', onTap: () => this.bind(p)})
      } else {
        Action({label: '关联到计划 · ' + this.unassigned.length + ' 题可用', kind: 'soft', tag: 'link-unused',
          dark: this.dark, onTap: () => this.chooseBinding(p)})
      }
    }
    if (this.editing) {
      Field({title: '题库名称', value: this.paperName, dark: this.dark, edit: (x: string) => { this.paperName = x; }})
      CatalogEditor({value: this.catalog, compact: this.compactPaper(), papers: this.ws.space.papers, dark: this.dark,
        change: (data: CatalogFields) => { this.catalog = data; }})
      Row({space: 10}) {
        Action({label: '保存', dark: this.dark, onTap: () => this.apply()}).layoutWeight(1)
        Action({label: '取消', dark: this.dark, kind: 'neutral', onTap: () => { this.editing = false; this.refresh(); }}).layoutWeight(1)
      }
      Action({label: p.archived ? '恢复题库' : '归档题库', kind: 'danger', dark: this.dark, onTap: () => this.archive(p)})
    } else if (!this.bulk && !this.binding && (!this.compactPaper() || this.detailView === '管理')) {
      if (!p.archived && this.usable.length && this.ws.space.state !== '已归档') {
        ItemRow({title: '用本卷调整学习计划', subtitle: 'AI 归纳考点，保留原有关联和成绩', dark: this.dark,
          tag: 'paper-plan', icon: $r('app.media.ic_plan'), onTap: () => this.ws.go('AI 规划', 'paper', p.id)})
      }
      Row({space: 6}) {
        Action({label: '编辑题库', kind: 'soft', dark: this.dark, onTap: () => { this.editing = true; }}).layoutWeight(1)
        if (!p.archived) {
          Action({label: '批量操作', kind: 'neutral', dark: this.dark,
            onTap: () => { this.bulk = true; this.questionBase = 0; }}).layoutWeight(1)
          Action({label: '追加题目', kind: 'neutral', dark: this.dark, disabled: p.keys.length >= 500,
            onTap: () => this.ws.go('新建题目', p.id)}).layoutWeight(1)
        } else {
          Action({label: '恢复题库', kind: 'neutral', dark: this.dark, onTap: () => this.archive(p)}).layoutWeight(1)
        }
      }.width('100%')
    } else if (this.bulk) {
      Action({label: '结束批量操作', kind: 'neutral', dark: this.dark, onTap: () => this.closeBatch()})
      this.BatchPanel(p)
    }
    if (!this.editing && !this.binding && !this.managing && (this.bulk || !this.compactPaper() || this.detailView === '题目')) {
      if (p.archived) { this.ExportFiles() }
      Field({hint: '查找题干、选项或解析', value: this.query, dark: this.dark,
        edit: (x: string) => { this.query = x; this.questionBase = 0; }})
      if (this.bulk || this.compactPaper()) {
        DropChoice({title: '筛选', labels: this.kinds, selected: this.kinds.indexOf(this.filter), dark: this.dark,
          choose: (i: number) => { this.filter = this.kinds[i]; this.questionBase = 0; }})
      } else {
        Scroll() {
          Row({space: 8}) {
            ForEach(this.kinds, (v: string) => {
              Chip({label: v, active: v === this.filter, dark: this.dark, onTap: () => { this.filter = v; this.visible = 18; }})
            })
          }
        }.width('100%').scrollable(ScrollDirection.Horizontal).align(Alignment.Start).scrollBar(BarState.Off)
      }
      this.Items()
      if (!this.matching().length) { LineText({text: '没有匹配的题目。', dark: this.dark}) }
    }
  }

  @Builder
  StartBuilding() {
    LineText({text: '仅计入当前版本中已核验、未排除的题目。生成题须经人工确认才能练习。', dark: this.dark})
    Row() {
      Metric({label: '本地题量', value: String(this.items.length), dark: this.dark}).layoutWeight(1)
      Metric({label: 'AI 生成', value: String(this.items.filter((q: Edition) => q.origin.startsWith('AI ')).length), dark: this.dark}).layoutWeight(1)
      Metric({label: '核验通过', value: String(this.items.filter((q: Edition) => q.verified).length), dark: this.dark}).layoutWeight(1)
      Metric({label: '可练习', value: String(this.usable.length), dark: this.dark, colorful: true}).layoutWeight(1)
    }.width('100%').padding(13).borderRadius(18).backgroundColor(panel(this.dark))
    Row({space: 9}) {
      Action({label: '导入题库', dark: this.dark, kind: 'soft', onTap: () => this.fromGrid('导入题库', this.ws.router.id)}).layoutWeight(1)
      Action({label: '手动补题', dark: this.dark, kind: 'soft', onTap: () => this.fromGrid('新建题目', '', this.ws.router.id)}).layoutWeight(1)
    }
    if (this.queue.count) {
      ItemRow({title: '按计划补齐题库', subtitle: '优先近期任务，预览批次、资料和费用', value: '补 ' + this.queue.count + ' 题',
        dark: this.dark, tag: 'build-queue', icon: $r('app.media.ic_review'), onTap: () => this.fromGrid('AI 出题', '', 'coverage')})
    } else if (this.queue.gap > 0) {
      Hint({text: '缺口已由待核验题和未完成批次预留。请先核验，或到任务中心继续出题。', dark: this.dark})
    }
    if (this.queue.jobs.length) {
      ItemRow({title: '继续上次出题', subtitle: '预览后继续，已接收的题目会保留',
        dark: this.dark, icon: $r('app.media.ic_clock'), onTap: () => this.fromGrid('任务详情', this.queue.jobs[0])})
    }
    ItemRow({title: 'AI 分批出题', subtitle: '指定知识点、题量和题型',
      dark: this.dark, icon: $r('app.media.ic_review'), onTap: () => this.fromGrid('AI 出题', this.ws.router.id)})
    ItemRow({title: '任务中心', subtitle: '查看生成记录、重试未完成批次', value: String(this.ws.space.jobs.length),
      dark: this.dark, icon: $r('app.media.ic_clock'), onTap: () => this.fromGrid('任务中心')})
  }

  @Builder
  BuildPager(total: number, step: number) {
    if (total > step || this.startAt > 0) {
      Row({space: 10}) {
        Action({label: '上一页', kind: 'soft', compact: true, dark: this.dark, disabled: !this.startAt,
          onTap: () => { this.startAt = Math.max(0, this.startAt - step); }})
        Text((this.startAt + 1) + '–' + Math.min(total, this.startAt + step) + ' / ' + total).fontSize(14).fontColor(ink(this.dark))
        Action({label: '下一页', kind: 'soft', compact: true, dark: this.dark, disabled: this.startAt + step >= total,
          onTap: () => { this.startAt += step; }})
      }.width('100%').justifyContent(FlexAlign.Center)
    }
  }

  @Builder
  ReviewQueue() {
    Choice({options: ['待核验', '已排除'], selected: this.pendingKind, dark: this.dark,
      select: (k: string) => { this.pendingKind = k; this.startAt = 0; this.refreshPending(); }})
    if (this.pending.length) {
      if (this.pendingKind === '待核验') {
        Action({label: '逐题核验 · ' + this.pending.length + ' 题', tag: 'verify-bank', dark: this.dark,
          onTap: () => this.fromGrid('逐题核验')})
      } else {
        SectionTitle({title: this.pendingKind + ' · ' + this.pending.length + ' 题', dark: this.dark})
      }
      ForEach(this.pending.slice(this.startAt, this.startAt + 2), (q: Edition) => {
        ItemRow({title: brief(q.stem), subtitle: this.rowLabel(q), value: '核验', showIcon: false, dark: this.dark,
          onTap: () => this.edit(q)})
      }, (q: Edition) => q.key)
      this.BuildPager(this.pending.length, 2)
    } else { LineText({text: '没有' + this.pendingKind + '题目。', dark: this.dark}) }
  }

  @Builder
  CoverageList() {
    SectionTitle({title: '知识点覆盖', action: '编辑目标', dark: this.dark, onAction: () => this.fromGrid('调整目标', 'map')})
    if (!this.matrix.length) {
      Hint({text: '先添加知识点，再按实际题量检查覆盖。', dark: this.dark})
    }
    if (this.matrix.length) {
      SwitchRow({title: '只看缺口', active: this.showGaps, dark: this.dark,
        change: (v: boolean) => { this.startAt = 0; this.gapsOnly(v); }})
      if (this.matrix.length > 2) {
        Field({hint: '搜索模块或知识点', value: this.query, dark: this.dark,
          edit: (v: string) => { this.query = v; this.startAt = 0; }})
      }
      if (!this.filteredRows().length) {
        Hint({text: this.query.trim() ? '没有匹配的知识点。' : '所有知识点都已满足题量要求。', dark: this.dark})
      }
    }
    ForEach(this.filteredRows().slice(this.startAt, this.startAt + 2), (c: Coverage) => {
      ItemRow({title: c.topic.title, subtitle: '可练 ' + c.ready + ' / ' + c.topic.target + ' 题 · 待处理 ' + c.pending,
        value: c.gap ? '缺 ' + c.gap + ' 题' : '已齐', dark: this.dark, showIcon: false,
        tag: 'coverage-item-' + c.topic.id, onTap: () => { this.toggleGrid(c.topic.id); this.ws.jump(); }})
    }, (c: Coverage) => c.topic.id)
    this.BuildPager(this.filteredRows().length, 2)
  }

  @Builder
  CoverageDetail() {
    ForEach(this.matrix.filter((c: Coverage) => c.topic.id === this.expanded), (c: Coverage) => {
      SectionTitle({title: this.tuning ? c.topic.title : '覆盖详情', action: this.tuning ? '返回详情' : '全部知识点',
        dark: this.dark, onAction: () => this.leaveGrid(() => {
          if (this.tuning) this.tuning = false;
          else this.expanded = '';
        })})
      Column({space: 10}) {
        if (!this.tuning) {
          Row() {
            Text(c.topic.title).fontColor(ink(this.dark)).fontWeight(FontWeight.Bold).fontSize(17).layoutWeight(1)
            Text(c.ready + ' / ' + c.topic.target + ' 题').fontColor(accent(this.dark)).fontSize(15)
          }.width('100%').onClick(() => this.fromGrid('知识点详情', c.topic.id))
          Progress({value: c.ready, total: Math.max(1, c.topic.target), type: ProgressType.Linear})
            .color(accent(this.dark)).backgroundColor(pale(this.dark)).width('100%')
          LineText({text: DIFFICULTY.map((name: string, i: number) => name + ' ' + c.byLevel[i]).join('　') +
            '\n' + TYPES.map((v: string, i: number) => questionName(v) + ' ' + c.byType[i]).join('　'), dark: this.dark, scaleVp: 13})
          LineText({text: (c.sources ? c.sources + ' 处引用' : '待补资料') + ' · 待处理 ' + c.pending + ' · 缺 ' + c.gap + ' 题',
            dark: this.dark, tone: c.gap ? 'warn' : 'accent'})
          Row({space: 10}) {
            Action({label: '补题', disabled: c.topic.skipped, compact: true, kind: 'soft', dark: this.dark,
              onTap: () => this.fromGrid('AI 出题', c.topic.id)})
            Action({label: '练习', compact: true, kind: 'neutral', dark: this.dark, disabled: !c.ready,
              onTap: () => this.leaveGrid(() => this.ws.compose('专项', '', c.topic.id))})
          }
          if (this.ws.hasPlan()) {
            Action({label: '调整分项最低题量', kind: 'text', dark: this.dark, onTap: () => { this.tuning = true; }})
          }
        } else {
          CoverageGrid({ws: this.ws, row: c, dark: this.dark, dirty: (v: boolean) => { this.gridChanged = v; }, saved: () => {
            this.matrix = coverage(this.ws.space);
            this.queue = bankQueue(this.ws.space);
            this.tuning = false;
            this.startAt = 0;
          }})
        }
      }.padding(17).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(17)
    }, (c: Coverage) => c.topic.id + '-' + (c.topic.minima?.join() || ''))
  }

  @Builder
  Matrix() {
    if (this.expanded) {
      this.CoverageDetail()
    } else {
      Choice({options: ['建设', '核验', '覆盖'], selected: this.section, dark: this.dark,
        select: (v: string) => { this.section = v; this.startAt = 0; this.query = ''; }})
      if (this.section === '建设') { this.StartBuilding() }
      else if (this.section === '核验') { this.ReviewQueue() }
      else { this.CoverageList() }
    }
  }

  build() {
    Column({space: 13}) {
      if (this.ws.router.page === '题库建设') { this.Matrix() }
      else if (this.paper) { this.PaperView(this.paper) }
      else {
        BankDirectory({ws: this.ws, dark: this.dark, wide: this.wide, viewport: this.viewport,
          nativeBar: this.nativeBar, portrait: this.portrait, scroller: this.scroller})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
