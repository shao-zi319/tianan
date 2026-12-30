import { DropChoice } from './DropChoice';
import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { current, Space, Topic } from '../domain/Types';
import { CatalogEditor } from './CatalogEditor';
import { CatalogFields, catalogFields, importFields, practiceSpace, classify, suggestTopics } from '../domain/LocalCatalog';
import { importPaper, checkImport, decodePaper, info, ImportCheck, currentQuestions } from '../domain/Bank';
import { similarStems } from '../domain/SimilarStems';
import { Draft } from '../model/PaperImport';
import { Question } from '../model/Quiz';
import { writtenGuidance, writtenLabel } from '../domain/ExtendedQuestion';
import { messageOf } from '../domain/Common';
import { context, selectFiles, loadBytes, MIB, decode } from '../services/Files';
import { ReviewText } from '../pages/ReviewText';
import { Action, Field, LineText, ItemRow, SectionTitle, Hint, Chip, Metric, panel, accent, SwitchRow } from './Controls';

@Component
export struct TopicPicker {
  @Prop options: Topic[];
  @Prop chosen: string[];
  @Prop dark: boolean = false;
  @Prop multiple: boolean = true;
  @Prop inline: boolean = false;
  change: (value: string[]) => void = () => {};
  @State query: string = '';
  @State private choosing: boolean = false;
  @State private startRow: number = 0;

  private match(): Topic[] {
    return this.options.filter((t: Topic) => !this.query || (t.title + t.module).toLowerCase().includes(this.query.toLowerCase()));
  }

  private labels(): string[] {
    return ['暂不关联'].concat(this.options.map((t: Topic) => t.title));
  }

  build() {
    Column({space: 9}) {
      if (!this.multiple) {
        DropChoice({labels: this.labels(), tag: 'topic-choice', dark: this.dark,
          selected: this.options.findIndex((t: Topic) => t.id === this.chosen[0]) + 1,
          choose: (i: number) => this.change(i ? [this.options[i - 1].id] : [])})
      } else {
        if (!this.inline) {
          Action({label: this.choosing ? '完成选择 · 已选 ' + this.chosen.length + ' 项' :
            this.chosen.length ? '已选 ' + this.chosen.length + ' 项 · 更改' : '选择知识点', tag: 'pick-topics',
            kind: 'soft', dark: this.dark, onTap: () => { this.choosing = !this.choosing; }})
        }
        if (!this.inline && !this.choosing && this.chosen.length) {
          LineText({text: this.options.filter((t: Topic) => this.chosen.includes(t.id)).map((t: Topic) => t.title)
            .slice(0, 3).join(' · ') + (this.chosen.length > 3 ? ' …' : ''), dark: this.dark})
        }
        if (this.inline || this.choosing) {
          if (this.options.length > 5) {
            Field({hint: '筛选知识点', value: this.query, dark: this.dark,
              edit: (x: string) => { this.query = x; this.startRow = 0; }})
          }
          Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
            ForEach(this.match().slice(this.startRow, this.startRow + 4), (t: Topic) => {
              Chip({label: t.title, dark: this.dark, active: this.chosen.includes(t.id), onTap: () => {
                this.change(this.chosen.includes(t.id) ? this.chosen.filter((id: string) => id !== t.id) : this.chosen.concat([t.id]));
              }})
            }, (t: Topic) => t.id + '-' + this.chosen.includes(t.id))
          }.width('100%')
          if (!this.match().length) { LineText({text: '没有匹配的知识点。', dark: this.dark}) }
          if (this.match().length > 4) {
            Action({label: this.startRow + 4 < this.match().length ? '下一组' : '回到第一组', kind: 'text',
              compact: true, dark: this.dark, onTap: () => { this.startRow = this.startRow + 4 < this.match().length ? this.startRow + 4 : 0; }})
          }
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct BankImport {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State raw: string = '';
  @State name: string = '';
  @State catalog: CatalogFields = catalogFields();
  @State suggestion: boolean = false;
  @State near: number[] = [];
  @State skipNear: boolean = false;
  private initial: string = '';
  @State scan: ImportCheck | undefined = undefined;
  @State topicIds: string[] = [];
  @State titleText: string = '';
  @State failure: string = '';
  @State visible: number = 4;
  @State showRaw: boolean = false;
  @State private panelName: string = '';
  private loadedText: string = '';

  private planTopics(): boolean {
    return this.ws.hasPlan() || this.ws.tab === '计划' && this.ws.hasSpace();
  }

  private snapshot(): string {
    return JSON.stringify(this.catalog) + JSON.stringify(this.topicIds) + this.titleText + this.skipNear;
  }

  aboutToAppear(): void {
    this.ws.hasEdits = () => this.raw !== this.loadedText || this.initial !== this.snapshot();
    if (this.ws.router.id) this.topicIds = [this.ws.router.id];
    this.initial = this.snapshot();
    this.ws.backHandler = () => {
      if (!this.panelName) return false;
      this.panelName = '';
      this.ws.jump();
      return true;
    };
    if (this.ws.router.detail === 'sample') this.file(true);
  }

  private recommend(rows: Question[]): void {
    this.suggestion = false;
    this.topicIds = [];
    if (!this.planTopics()) return;
    if (this.ws.router.id) {
      this.topicIds = [this.ws.router.id];
      return;
    }
    const topics = current(this.ws.space).topics;
    const labels = this.titleText + ' ' + this.catalog.chapter;
    if (topics.length === 1 && !topics[0].skipped) this.topicIds = [topics[0].id];
    else {
      this.topicIds = suggestTopics(topics, labels, '');
      if (!this.topicIds.length) {
        // Match phrases common to all headings, never propagate a single item's tag to the whole set.
        const stems = rows.map((q: Question) => q.stem.toLowerCase());
        this.topicIds = suggestTopics(topics, '', stems[0] || '').filter((id: string) => {
          const word = topics.find((t: Topic) => t.id === id)?.title.toLowerCase() || '';
          return !!word && stems.every((stem: string) => stem.includes(word));
        });
      }
    }
    this.suggestion = !!this.topicIds.length;
  }

  private preview(data: string, filename: string): void {
    this.failure = '';
    this.name = filename;
    this.scan = undefined;
    try {
      const draft = decodePaper(data, filename);
      this.titleText = draft.title;
      this.catalog = importFields(data, draft.sectionType);
      this.scan = checkImport(this.ws.space, draft);
      this.skipNear = false;
      this.near = similarStems(currentQuestions(this.ws.space), draft.questions,
        this.scan.repeated.concat(this.scan.conflicts).concat(this.scan.similar));
      this.recommend(this.scan.accepted);
      this.initial = this.snapshot();
      this.visible = 4;
      this.panelName = '';
      this.showRaw = false;
      this.ws.jump();
    } catch (e) {
      this.failure = messageOf(e as Error);
      this.showRaw = data.length <= 120000;
    }
  }

  private async file(example: boolean): Promise<void> {
    await this.ws.run('正在校验题库', async () => {
      let text = '';
      let name = '';
      if (example) {
        const data = await context().resourceManager.getRawFileContent('sample.md');
        text = decode(data.buffer as ArrayBuffer);
        name = '标准题库示例.md';
      } else {
        const files = await selectFiles('题岸题库|.md,.txt,.json,.csv');
        if (!files.length) return;
        const file = files[0];
        text = decode(await loadBytes(file.uri, MIB));
        name = file.name;
      }
      this.loadedText = text;
      this.raw = text;
      this.preview(text, name);
    });
  }

  private save(): void {
    const preview = this.scan;
    if (!preview) return;
    const skip = new Set<number>(preview.repeated.concat(preview.conflicts).concat(this.skipNear ? this.near : []));
    const draft: Draft = {title: this.titleText.trim(), desc: preview.draft.desc, sectionType: preview.draft.sectionType,
      questions: preview.draft.questions.filter((q: Question, i: number) => !skip.has(i + 1))};
    const meta = info('', '本地导入');
    meta.topics = this.topicIds;
    try {
      if (!this.ws.hasSpace()) {
        const s = practiceSpace(this.titleText, this.catalog.chapter);
        meta.topics = [current(s).topics[0].id];
        const p = importPaper(s, draft, meta, this.catalog.chapter);
        classify(p, this.catalog);
        if (this.ws.create(s, '题库')) this.ws.go('题库详情', p.id);
      } else {
        let paper = '';
        if (this.ws.commit((s: Space) => {
          const p = importPaper(s, draft, meta, this.catalog.chapter);
          classify(p, this.catalog);
          paper = p.id;
        })) {
          this.ws.go('题库详情', paper, '', true);
        }
      }
    } catch (e) { this.failure = messageOf(e as Error); }
  }

  private count(scan: ImportCheck): number {
    return scan.accepted.length - (this.skipNear ? this.near.length : 0);
  }

  @Builder
  InputPanel() {
    LineText({text: '导入你有权使用的本地题库。可选择 UTF-8 文件，或直接粘贴内容。每套最多 500 题、1 MiB。', dark: this.dark})
    Action({label: '选择本地文件', dark: this.dark, tag: 'pick-paper', onTap: () => { this.file(false); }})
    if (this.ws.bankServer.origin && !this.raw) {
      ItemRow({title: '从远端题库取卷', subtitle: '选择课程与试卷，确认后保存到本机', icon: $r('app.media.ic_remote'),
        dark: this.dark, tag: 'remote-import', onTap: () => this.ws.go('远端题库', this.ws.router.id)})
    }
    ItemRow({title: '查看并试用标准示例', subtitle: '五种题型，含公式和表格', icon: $r('app.media.ic_book'), dark: this.dark,
      tag: 'sample-paper', onTap: () => { this.file(true); }})
    SectionTitle({title: '粘贴内容', dark: this.dark})
    Field({value: this.raw, hint: 'Markdown、JSON 或 CSV\n\n# 我的练习\n### 1. [判断题]\n**题干**：0 是偶数。\n**答案**：正确',
      lines: 8, max: 120000, dark: this.dark, tag: 'paper-raw', edit: (v: string) => { this.raw = v; this.failure = ''; }})
    Action({label: '校验并预览', kind: 'soft', disabled: !this.raw.trim(), dark: this.dark,
      onTap: () => this.preview(this.raw, this.name)})
    LineText({text: 'CSV 的表头可使用 type,stem,A,B,C,D,answer,analysis。多选答案如 AC，多个填空答案用中文分号分隔。', dark: this.dark})
  }

  @Builder
  Preview(scan: ImportCheck) {
    Row() {
      Metric({label: '可导入', value: String(this.count(scan)), dark: this.dark, colorful: true}).layoutWeight(1)
      Metric({label: '重复跳过', value: String(scan.repeated.length), dark: this.dark}).layoutWeight(1)
      Metric({label: '答案冲突', value: String(scan.conflicts.length), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(15).borderRadius(17).backgroundColor(panel(this.dark))
    if (scan.repeated.length) {
      LineText({text: '已跳过第 ' + scan.repeated.slice(0, 18).join('、') + (scan.repeated.length > 18 ? ' 等' : '') + ' 题，题干、选项和答案均重复。', dark: this.dark})
    }
    if (scan.conflicts.length) {
      Hint({text: '第 ' + scan.conflicts.slice(0, 18).join('、') + ' 题与已有答案冲突，已跳过。请到原题核实。', warning: true, dark: this.dark})
    }
    if (scan.similar.length) {
      Hint({text: '第 ' + scan.similar.slice(0, 18).join('、') + ' 题题干相同、选项不同。请核对是否为变式。', warning: true, dark: this.dark})
    }
    if (this.near.length) {
      SwitchRow({title: '跳过 ' + this.near.length + ' 道相似题', note: '第 ' + this.near.slice(0, 12).join('、') +
        (this.near.length > 12 ? ' 等' : '') + ' 题与本机或文件内的题干相似，可能是条件不同的变式。默认保留。', dark: this.dark,
        active: this.skipNear, change: (value: boolean) => { this.skipNear = value; }})
    }
    if (scan.accepted.some((q: Question) => !!q.aiOrigin)) {
      Hint({text: '文件标注的 AI 原创或变式题将进入待核验，请逐题确认后使用。', dark: this.dark})
    }
    Field({title: '题库名称', value: this.titleText, dark: this.dark, edit: (v: string) => { this.titleText = v; }})
    if (this.planTopics()) {
      ItemRow({title: '试卷分类', subtitle: this.catalog.chapter || '沿用导入的分类信息', showIcon: false,
        dark: this.dark, value: '调整', onTap: () => { this.panelName = '试卷分类'; this.ws.jump(); }})
      if (current(this.ws.space).topics.length) {
        ItemRow({title: '关联知识点', subtitle: this.topicIds.length ?
          current(this.ws.space).topics.filter((t: Topic) => this.topicIds.includes(t.id)).map((t: Topic) => t.title).join('、') :
          '暂不关联', dark: this.dark, value: this.suggestion ? '已预选' : '选择', showIcon: false,
          onTap: () => { this.panelName = '关联知识点'; this.ws.jump(); }})
      }
      LineText({text: '保存到「' + this.ws.space.title + '」。请确认题目和答案可作为练习依据。', dark: this.dark})
    } else {
      CatalogEditor({value: this.catalog, papers: this.ws.space.papers, dark: this.dark,
        change: (data: CatalogFields) => { this.catalog = data; }})
      LineText({text: '确认题目和答案后保存到本机，可直接开始练习。', dark: this.dark})
    }
    Action({label: '确认导入 ' + this.count(scan) + ' 题', disabled: !this.count(scan), dark: this.dark,
      tag: 'save-paper', onTap: () => this.save()})
    Row({space: 10}) {
      Action({label: '更换文件', kind: 'neutral', dark: this.dark, onTap: () => { this.file(false); }}).layoutWeight(1)
      if (this.raw.length <= 120000) {
        Action({label: '编辑原文', kind: 'soft', dark: this.dark, onTap: () => {
          this.scan = undefined;
          this.ws.jump();
        }}).layoutWeight(1)
      }
    }
    SectionTitle({title: '题目预览', dark: this.dark})
    ForEach(scan.draft.questions.slice(0, this.visible), (q: Question, i: number) => {
      Column({space: 10}) {
        LineText({text: (i + 1) + ' · ' + writtenLabel(q) + (scan.repeated.includes(i + 1) ? ' · 重复' :
          scan.conflicts.includes(i + 1) ? ' · 冲突' : this.near.includes(i + 1) ?
          this.skipNear ? ' · 相似，已跳过' : ' · 相似' : '') + (q.aiOrigin ? ' · ' + q.aiOrigin : ''), tone: 'accent', dark: this.dark})
        ReviewText({content: q.stem, textSize: 16, dark: this.dark})
        if (q.written) { LineText({text: writtenGuidance(q), dark: this.dark}) }
        ForEach(q.options, (option: string, j: number) => {
          ReviewText({content: String.fromCharCode(65 + j) + '　' + option, dark: this.dark})
        })
        ReviewText({content: '参考答案　' + (q.answer.join('、') || q.reference || ''), dark: this.dark, tone: accent(this.dark)})
        if (q.analysis) { ReviewText({content: q.analysis, dark: this.dark}) }
      }.padding(17).width('100%').backgroundColor(panel(this.dark)).borderRadius(16).alignItems(HorizontalAlign.Start)
    }, (q: Question) => q.id + q.stem + q.answer.join(','))
    if (scan.draft.questions.length > this.visible) {
      Action({label: '查看更多', kind: 'text', dark: this.dark, onTap: () => { this.visible += 5; }})
    }
  }

  build() {
    Column({space: 14}) {
      if (this.failure) { Hint({text: this.failure, dark: this.dark, warning: true}) }
      if (this.panelName) {
        SectionTitle({title: this.panelName, dark: this.dark})
        if (this.panelName === '关联知识点') {
          LineText({text: '选择整卷共用的知识点，轻点已选项可取消。', dark: this.dark})
          TopicPicker({options: current(this.ws.space).topics, chosen: this.topicIds, dark: this.dark, inline: true,
            change: (ids: string[]) => { this.topicIds = ids; this.suggestion = false; }})
        } else {
          CatalogEditor({value: this.catalog, compact: true, papers: this.ws.space.papers, dark: this.dark,
            change: (data: CatalogFields) => { this.catalog = data; }})
        }
        Action({label: '回到导入预览', dark: this.dark, onTap: () => { this.panelName = ''; this.ws.jump(); }})
      } else if (this.scan) { this.Preview(this.scan) }
      else { this.InputPanel() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
