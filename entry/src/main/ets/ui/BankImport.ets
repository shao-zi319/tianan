import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { current, Space, newSpace, newGoal, newTopic, Topic } from '../domain/Types';
import { importPaper, checkImport, decodePaper, info, ImportCheck } from '../domain/Bank';
import { Question } from '../model/Quiz';
import { questionName } from '../model/Validation';
import { messageOf, brief } from '../domain/Common';
import { context, selectFiles, loadBytes, MIB, decode } from '../services/Files';
import { ReviewText } from '../pages/ReviewText';
import { Action, Field, LineText, ItemRow, SectionTitle, Hint, Chip, Metric, ink, dim, panel, accent } from './Controls';

@Component
export struct TopicPicker {
  @Prop options: Topic[];
  @Prop chosen: string[];
  @Prop dark: boolean = false;
  @Prop multiple: boolean = true;
  change: (value: string[]) => void = () => {};
  @State query: string = '';
  @State shown: number = 15;

  private match(): Topic[] {
    return this.options.filter((t: Topic) => !this.query || (t.title + t.module).toLowerCase().includes(this.query.toLowerCase()));
  }

  build() {
    Column({space: 10}) {
      if (this.options.length > 10) {
        Field({hint: '筛选知识点', value: this.query, dark: this.dark, edit: (x: string) => { this.query = x; }})
      }
      Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
        ForEach(this.match().slice(0, this.shown), (t: Topic) => {
          Chip({label: t.title, dark: this.dark, active: this.chosen.includes(t.id), onTap: () => {
            this.change(this.chosen.includes(t.id) ? this.chosen.filter((id: string) => id !== t.id) :
              this.multiple ? this.chosen.concat([t.id]) : [t.id]);
          }})
        }, (t: Topic) => t.id)
      }
      if (this.match().length > this.shown) {
        Action({label: '展开更多知识点', kind: 'text', compact: true, dark: this.dark, onTap: () => { this.shown += 30; }})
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
  @State chapter: string = '';
  @State scan: ImportCheck | undefined = undefined;
  @State topicIds: string[] = [];
  @State titleText: string = '';
  @State failure: string = '';
  @State visible: number = 4;
  @State showRaw: boolean = false;
  private loadedText: string = '';

  aboutToAppear(): void {
    this.ws.hasEdits = () => this.raw !== this.loadedText;
    if (this.ws.router.id) this.topicIds = [this.ws.router.id];
    else if (this.ws.hasSpace() && current(this.ws.space).topics.length === 1) this.topicIds = [current(this.ws.space).topics[0].id];
  }

  private preview(data: string, filename: string): void {
    this.failure = '';
    this.name = filename;
    this.scan = undefined;
    try {
      const draft = decodePaper(data, filename);
      this.titleText = draft.title;
      this.scan = checkImport(this.ws.space, draft);
      this.visible = 4;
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
    preview.draft.title = this.titleText.trim();
    const meta = info('', '本地导入');
    meta.topics = this.topicIds;
    try {
      if (!this.ws.hasSpace()) {
        const topic = newTopic(this.titleText.trim().slice(0, 100) || '基础练习');
        const s = newSpace(newGoal(this.titleText.trim().slice(0, 80) || '我的练习'), [topic]);
        meta.topics = [topic.id];
        const p = importPaper(s, preview.draft, meta, this.chapter);
        if (this.ws.create(s, '题库')) this.ws.go('题库详情', p.id);
      } else {
        let paper = '';
        if (this.ws.commit((s: Space) => { paper = importPaper(s, preview.draft, meta, this.chapter).id; })) {
          this.ws.go('题库详情', paper, '', true);
        }
      }
    } catch (e) { this.failure = messageOf(e as Error); }
  }

  @Builder
  InputPanel() {
    LineText({text: '导入你有权使用的本地题库。可选择 UTF-8 文件，或直接粘贴内容。每套最多 500 题、1 MiB。', dark: this.dark})
    Action({label: '选择本地文件', dark: this.dark, tag: 'pick-paper', onTap: () => { this.file(false); }})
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
      Metric({label: '可导入', value: String(scan.accepted.length), dark: this.dark, colorful: true}).layoutWeight(1)
      Metric({label: '重复跳过', value: String(scan.repeated.length), dark: this.dark}).layoutWeight(1)
      Metric({label: '答案冲突', value: String(scan.conflicts.length), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(15).borderRadius(17).backgroundColor(panel(this.dark))
    if (scan.conflicts.length) {
      Hint({text: '第 ' + scan.conflicts.slice(0, 18).join('、') + ' 题与已有答案冲突，已跳过。请到原题核实。', warning: true, dark: this.dark})
    }
    if (scan.similar.length) {
      Hint({text: '第 ' + scan.similar.slice(0, 18).join('、') + ' 题题干相同、选项不同。请核对是否为变式。', warning: true, dark: this.dark})
    }
    Field({title: '题库名称', value: this.titleText, dark: this.dark, edit: (v: string) => { this.titleText = v; }})
    Field({title: '科目或章节（选填）', value: this.chapter, dark: this.dark, hint: '例如，统计学 · 第 1 章',
      edit: (v: string) => { this.chapter = v; }})
    if (this.ws.hasSpace()) {
      if (current(this.ws.space).topics.length) {
        SectionTitle({title: '关联知识点', dark: this.dark})
        TopicPicker({options: current(this.ws.space).topics, chosen: this.topicIds, dark: this.dark,
          change: (ids: string[]) => { this.topicIds = ids; }})
      }
      LineText({text: '保存到「' + this.ws.space.title + '」。请确认题目和答案可作为练习依据。', dark: this.dark})
    } else {
      Hint({text: '将以题库名称创建一个本地空间，导入后可直接练习或继续制定计划。', dark: this.dark})
    }
    Action({label: '确认导入 ' + scan.accepted.length + ' 题', disabled: !scan.accepted.length, dark: this.dark,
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
        LineText({text: (i + 1) + ' · ' + questionName(q.type) + (scan.repeated.includes(i + 1) ? ' · 重复' :
          scan.conflicts.includes(i + 1) ? ' · 冲突' : ''), tone: 'accent', dark: this.dark})
        ReviewText({content: q.stem, textSize: 16, dark: this.dark})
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
      if (this.scan) { this.Preview(this.scan) }
      else { this.InputPanel() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
