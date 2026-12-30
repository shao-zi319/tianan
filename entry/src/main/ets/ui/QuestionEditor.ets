import { DropChoice } from './DropChoice';
import { Workspace } from '../services/Workspace';
import { current, Space, Edition, TYPES, DIFFICULTY, topicTitle } from '../domain/Types';
import { CatalogEditor } from './CatalogEditor';
import { QuestionReview } from './QuestionReview';
import { CatalogFields, catalogFields, classify, suggestTopics, practiceSpace, swapChoice } from '../domain/LocalCatalog';
import { WRITTEN_FORMS, writtenRule, writtenLabel, writtenGuidance } from '../domain/ExtendedQuestion';
import { newPaper, saveQuestion, editionOf, paperOf, info, questionMeta, removeQuestion } from '../domain/Bank';
import { copy, messageOf, requireThat } from '../domain/Common';
import { Question, StemImage, objective } from '../model/Quiz';
import { questionIssue, blankQuestion, questionName } from '../model/Validation';
import { selectImage } from '../services/Files';
import { IllustratedStem, StemPicture } from '../pages/IllustratedStem';
import { ReviewText } from '../pages/ReviewText';
import { SourceChoice } from './AIControls';
import { TopicPicker } from './BankImport';
import { cite } from '../domain/Library';
import { Action, Field, LineText, SectionTitle, Hint, Choice, SwitchRow, panel, accent } from './Controls';

@Component
export struct QuestionEditor {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State q: Question = blankQuestion();
  @State name: string = '';
  @State catalog: CatalogFields = catalogFields();
  @State suggested: boolean = false;
  @State private part: string = '题干';
  @State private optionIndex: number = 0;
  @State private checking: boolean = false;
  private explicitTopicChoice: boolean = false;
  @State selected: string[] = [];
  @State level: number = 1;
  @State failure: string = '';
  @State preview: boolean = false;
  @State previous: Edition | undefined = undefined;
  @State source: string = '';
  @State private paper: string = '';
  private initial: string = '';

  private snapshot(): string {
    return JSON.stringify(this.q) + JSON.stringify(this.selected) + '/' + this.level + '/' + this.source +
      '/' + this.name + '/' + JSON.stringify(this.catalog);
  }
  private types: string[] = TYPES.map((kind: string) => questionName(kind));

  aboutToAppear(): void {
    this.paper = this.ws.router.id;
    if (this.ws.router.page === '编辑题目') {
      const q = editionOf(this.ws.space, this.ws.router.detail);
      this.previous = q;

      this.q = copy(q);
      this.selected = q.topics.slice();
      this.level = q.level;
      this.source = q.citation;
    } else if (this.ws.router.detail) this.selected = [this.ws.router.detail];
    else if (this.planTopics()) this.suggest(false);
    if (!this.paper && this.planTopics() && this.selected.length) {
      this.name = topicTitle(this.ws.space, this.selected[0]).slice(0, 90) + ' · 配套练习';
    }
    this.initial = this.snapshot();
    this.ws.hasEdits = () => this.initial !== this.snapshot();
    this.ws.backHandler = () => {
      if (!this.preview) return false;
      this.preview = false;
      this.ws.jump();
      return true;
    };
  }

  private planTopics(): boolean {
    return this.ws.hasPlan() || this.ws.tab === '计划' && this.ws.hasSpace();
  }

  private suggest(explicit: boolean): void {
    const topics = current(this.ws.space).topics;
    const title = this.paper ? paperOf(this.ws.space, this.paper).name : this.name + ' ' + this.catalog.chapter;
    const found = topics.length === 1 && !topics[0].skipped ? [topics[0].id] : suggestTopics(topics, title, this.q.stem);
    if (!found.length && explicit) this.ws.toast('没有匹配的名称，请手动选择关联知识点。');
    if (found.length) {
      this.selected = found;
      this.suggested = true;
    }
  }

  private changeType(name: string): void {
    const extra = WRITTEN_FORMS.includes(name);
    const kind = extra ? 'short' : TYPES[this.types.indexOf(name)];
    if (writtenLabel(this.q) === name) return;
    const q = copy(this.q);
    const preserveWritten = kind === 'short' && this.q.type === 'short';
    q.type = kind;
    q.written = extra ? writtenRule(name) : undefined;
    q.options = kind === 'judge' ? ['正确', '错误'] : objective(q) ? ['', ''] : [];
    q.answer = [];
    if (!preserveWritten) {
      q.reference = '';
      q.answerSource = 'source_reference';
    }
    this.q = q;
    this.optionIndex = 0;
  }

  private setRule(field: string, value: string): void {
    if (!this.q.written) return;
    const rule = copy(this.q.written);
    if (field === 'unit') rule.unit = value.trim();
    else if (field === 'digits') rule.digits = Number(value);
    else rule.tolerance = value.trim();
    this.q.written = rule;
  }

  private letter(i: number): string { return String.fromCharCode(65 + i); }

  private chooseAnswer(i: number): void {
    const letter = this.letter(i);
    this.q.answer = this.q.answer.includes(letter) ? this.q.answer.filter((v: string) => v !== letter) :
      this.q.type === 'multiple' ? this.q.answer.concat([letter]).sort() : [letter];
  }

  private editOption(index: number, text: string): void {
    const values = this.q.options.slice();
    values[index] = text;
    this.q.options = values;
  }

  private deleteOption(index: number): void {
    const q = copy(this.q);
    q.options.splice(index, 1);
    q.answer = q.answer.filter((v: string) => v !== this.letter(index)).map((v: string) => {
      const pos = v.charCodeAt(0) - 65;
      return this.letter(pos > index ? pos - 1 : pos);
    });
    this.optionIndex = Math.min(index, q.options.length - 1);
    this.q = q;
  }

  private async addImage(album: boolean): Promise<void> {
    await this.ws.run('正在处理图片', async () => {
      const img = await selectImage(album);
      if (img) this.q.stemImages = (this.q.stemImages || []).concat([img]);
    });
  }

  private save(next: boolean, verify: boolean = true): void {
    try {
      const problem = questionIssue(this.q);
      requireThat(!problem, problem);
      const old = this.previous;
      const meta = old ? questionMeta(old) : info();
      meta.verified = verify;
      meta.topics = this.selected;
      meta.level = this.level;
      if (meta.citation !== this.source) { meta.sourceOffset = 0; meta.support = undefined; }
      meta.citation = this.source;
      if (!old && this.planTopics() && !this.selected.length && !this.preview && !this.explicitTopicChoice) {
        this.suggest(false);
        if (this.selected.length) {
          this.preview = true;
          this.ws.toast('已找到匹配的知识点。请确认归属后再保存。');
          this.ws.jump();
          return;
        }
      }
      let paperId = this.paper;
      const change = (s: Space): void => {
        const paper = this.paper ? paperOf(s, this.paper) : newPaper(s, this.name, this.catalog.chapter);
        if (!this.paper) classify(paper, this.catalog);
        saveQuestion(s, paper, this.q, meta, old?.key);
        paperId = paper.id;
      };
      if (!this.ws.hasSpace()) {
        const space = practiceSpace(this.name, this.catalog.chapter);
        meta.topics = [current(space).topics[0].id];
        change(space);
        if (this.ws.create(space, '题库')) this.ws.go('题库详情', paperId);
        return;
      }
      if (!this.ws.commit(change, !verify ? '已保存到待核验，暂不参与练习。' :
        old ? '已保存新版本，历史作答保留。' : '题目已加入本地题库。')) return;
      this.paper = paperId;
      if (next) {
        this.part = '题干';
        this.optionIndex = 0;
        this.q = blankQuestion();
        this.source = '';
        this.initial = this.snapshot();
        this.preview = false;
        this.failure = '';
        this.ws.jump();
      } else if (this.ws.router.id) this.ws.pop();
      else this.ws.go('题库详情', this.paper, '', true);
    } catch (e) { this.failure = messageOf(e as Error); this.ws.toast(this.failure); }
  }

  private drop(): void {
    const previous = this.previous;
    if (!previous) return;
    this.getUIContext().showAlertDialog({title: '移除这道题？', message: '从后续练习中移除，已经保存的作答和试卷版本保留。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '移除', action: () => {
        if (this.ws.commit((s: Space) => removeQuestion(s, previous.key))) this.ws.pop();
      }}
    });
  }

  private parts(): string[] {
    const items = ['题干', '答案', '解析与难度', '题图'];
    if (this.planTopics() && current(this.ws.space).topics.length) items.push('关联知识点');
    if (this.planTopics() && (this.ws.space.chunks.length || this.source)) items.push('原文');
    if (!this.paper) items.push('题库信息');
    return items;
  }

  private changePart(name: string): void {
    this.getUIContext().getFocusController().clearFocus();
    this.part = name;
    this.ws.jump();
  }

  private showPreview(): void {
    if (!this.previous && !this.selected.length && this.planTopics() && !this.explicitTopicChoice) this.suggest(false);
    this.checking = false;
    this.preview = true;
    this.ws.jump();
  }

  @Builder
  Options() {
    if (this.q.type === 'judge') {
      Choice({options: ['正确', '错误'], selected: this.q.answer[0] === 'A' ? '正确' : this.q.answer[0] === 'B' ? '错误' : '',
        dark: this.dark, select: (v: string) => { this.q.answer = [v === '正确' ? 'A' : 'B']; }})
    } else {
      LineText({text: '当前答案　' + (this.q.answer.join('、') || '未选') +
        (this.q.type === 'multiple' ? '　多选至少两项' : ''), dark: this.dark})
      DropChoice({title: '编辑选项', dark: this.dark, selected: this.optionIndex,
        labels: this.q.options.map((text: string, i: number) => this.letter(i) + '　' + (text.slice(0, 24) || '待填写')),
        choose: (i: number) => { this.optionIndex = i; }})
      ForEach(this.q.options.slice(this.optionIndex, this.optionIndex + 1), (option: string) => {
        Field({value: this.q.options[this.optionIndex], hint: '选项 ' + this.letter(this.optionIndex),
          dark: this.dark, max: 6000, lines: 3, edit: (x: string) => this.editOption(this.optionIndex, x)})
      }, (option: string) => this.q.type + '-' + this.optionIndex)
      SwitchRow({title: '选项 ' + this.letter(this.optionIndex) + ' 为正确答案', dark: this.dark,
        active: this.q.answer.includes(this.letter(this.optionIndex)), change: (v: boolean) => {
          if (v !== this.q.answer.includes(this.letter(this.optionIndex))) this.chooseAnswer(this.optionIndex);
        }})
      Row({space: 8}) {
        if (this.optionIndex > 0) {
          Action({label: '上移', kind: 'neutral', dark: this.dark, compact: true, onTap: () => {
            this.q = swapChoice(this.q, this.optionIndex, this.optionIndex - 1);
            this.optionIndex--;
          }})
        }
        if (this.q.options.length > 2) {
          Action({label: '删除', kind: 'text', dark: this.dark, compact: true, onTap: () => this.deleteOption(this.optionIndex)})
        }
        if (this.optionIndex + 1 < this.q.options.length) {
          Action({label: '下一选项', dark: this.dark, kind: 'soft', onTap: () => { this.optionIndex++; }}).layoutWeight(1)
        } else if (this.q.options.length < 26) {
          Action({label: '添加选项', kind: 'soft', dark: this.dark, onTap: () => {
            this.q.options = this.q.options.concat(['']); this.optionIndex++;
          }}).layoutWeight(1)
        }
      }.width('100%')
    }
  }

  @Builder
  Stem() {
    DropChoice({title: '题型', labels: this.types.concat(WRITTEN_FORMS),
      selected: this.types.concat(WRITTEN_FORMS).indexOf(writtenLabel(this.q)), dark: this.dark,
      choose: (i: number) => this.changeType(this.types.concat(WRITTEN_FORMS)[i])})
    if (this.q.written) {
      LineText({text: writtenGuidance(this.q), dark: this.dark})
    }
    Field({title: '题干', value: this.q.stem, hint: this.q.type === 'fill' ? '用 ___ 表示一个空' : '支持 Markdown 和 $公式$',
      dark: this.dark, lines: 4, max: 16000, tag: 'question-stem', edit: (x: string) => { this.q.stem = x; }})
  }

  @Builder
  Pictures() {
    if ((this.q.stemImages?.length || 0) < 6) {
      Row({space: 10}) {
        Action({label: '从相册选图', compact: true, kind: 'neutral', dark: this.dark, onTap: () => { this.addImage(true); }})
        Action({label: '从文件选图', compact: true, kind: 'neutral', dark: this.dark, onTap: () => { this.addImage(false); }})
      }
    }
    ForEach(this.q.stemImages || [], (img: StemImage, i: number) => {
      StemPicture({asset: img})
      Action({label: '移除图片 ' + (i + 1), kind: 'danger', compact: true, dark: this.dark, onTap: () => {
        const list = this.q.stemImages?.slice() || [];
        list.splice(i, 1);
        this.q.stemImages = list;
      }})
    }, (img: StemImage, i: number) => img.id + i)
  }

  @Builder
  Solution() {
    if (objective(this.q)) { this.Options() }
    else {
      Field({title: this.q.written ? '参考答案与评分要点' : '参考答案', value: this.q.reference || '',
        hint: this.q.type === 'fill' ? '每个空的答案用中文分号隔开' : this.q.written?.form === '计算' ?
          '自动判题时只填数值和单位，例如 12.0 mL' : '填写参考答案或评分要点',
        dark: this.dark, lines: 3, max: 16000, edit: (x: string) => { this.q.reference = x; }})
      if (this.q.written && this.q.written.form === '计算') {
        LineText({text: '绝对容差留空时使用自评。填 0 精确匹配，填 0.1 表示允许相差 0.1。自动判题时请把过程写在解析中。', dark: this.dark})
        Field({title: '绝对容差', value: this.q.written.tolerance, hint: '留空时自评', dark: this.dark, max: 32,
          edit: (v: string) => this.setRule('tolerance', v)})
        Field({title: '单位（选填）', value: this.q.written.unit, hint: '例如 mL，作答时需完全一致', dark: this.dark, max: 32,
          edit: (v: string) => this.setRule('unit', v)})
        Field({title: '有效数字位数（选填）', value: this.q.written.digits ? String(this.q.written.digits) : '',
          hint: '最多 14 位，0 表示不限', numeric: true, dark: this.dark, max: 2, edit: (v: string) => this.setRule('digits', v)})
      }
      if (this.q.answerSource === 'student_reference') {
        SwitchRow({title: '保留为待自评参考', dark: this.dark, active: true, change: (value: boolean) => {
          this.q.answerSource = value ? 'student_reference' : 'source_reference';
        }})
      }
    }
  }

  @Builder
  Explanation() {
    Field({title: '解析（选填）', value: this.q.analysis, dark: this.dark, lines: 3, max: 24000,
      edit: (x: string) => { this.q.analysis = x; }})
    Choice({options: DIFFICULTY, selected: DIFFICULTY[this.level - 1], dark: this.dark,
      select: (value: string) => { this.level = DIFFICULTY.indexOf(value) + 1; }})
  }

  @Builder
  Form() {
    DropChoice({title: '编辑内容', tag: 'question-part', labels: this.parts(),
      selected: this.parts().indexOf(this.part), dark: this.dark, choose: (i: number) => this.changePart(this.parts()[i])})
    if (this.part === '题干') {
      this.Stem()
      if (!this.paper) {
        Field({title: '题库名称', value: this.name, hint: '为这套题起个名字', dark: this.dark, edit: (x: string) => { this.name = x; }})
      }
      Action({label: '下一步 · 填写答案', tag: 'question-answer', dark: this.dark, onTap: () => this.changePart('答案')})
    } else if (this.part === '答案') {
      this.Solution()
      Action({label: '下一步 · 解析与难度', dark: this.dark, onTap: () => this.changePart('解析与难度')})
    } else if (this.part === '解析与难度') {
      this.Explanation()
    } else if (this.part === '题图') {
      this.Pictures()
    } else if (this.part === '原文') {
      SourceChoice({ws: this.ws, chosen: this.source, dark: this.dark, localLink: true, maxChars: 32000,
        change: (id: string) => { this.source = id; }})
    } else if (this.part === '关联知识点') {
      SectionTitle({title: '已选 ' + this.selected.length + ' 项', action: '按题干匹配', dark: this.dark,
        onAction: () => this.suggest(true)})
      TopicPicker({options: current(this.ws.space).topics, chosen: this.selected, inline: true, dark: this.dark,
        change: (ids: string[]) => { this.selected = ids; this.suggested = false; this.explicitTopicChoice = true; }})
    } else {
      CatalogEditor({value: this.catalog, dark: this.dark, papers: this.ws.space.papers, compact: true,
        change: (data: CatalogFields) => { this.catalog = data; }})
    }
    Action({label: '预览与保存', dark: this.dark, kind: ['题干', '答案'].includes(this.part) ? 'soft' : 'primary',
      tag: 'question-preview', onTap: () => this.showPreview()})
  }

  @Builder
  Preview() {
    Column({space: 12}) {
      if (this.q.written) {
        LineText({text: writtenLabel(this.q) + '题 · ' + writtenGuidance(this.q), dark: this.dark, tone: 'accent'})
      }
      IllustratedStem({question: this.q, dark: this.dark})
      ForEach(this.q.options, (s: string, i: number) => { ReviewText({content: this.letter(i) + '　' + s, dark: this.dark}) })
      ReviewText({content: '答案　' + (this.q.answer.join('、') || this.q.reference || ''), tone: accent(this.dark), dark: this.dark})
      if (this.q.analysis) { ReviewText({content: this.q.analysis, dark: this.dark}) }
    }.padding(18).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
  }

  build() {
    Column({space: 14}) {
      if (this.paper) {
        LineText({text: paperOf(this.ws.space, this.paper).name + (this.previous ? ' · ' + this.previous.origin +
          ' · v' + this.previous.revision + (this.previous.model ? ' · ' + this.previous.model : '') : ''), dark: this.dark, tone: 'accent'})
      }
      if (this.previous && !this.previous.verified) {
        Hint({text: '待人工复核。请对照资料确认题干、答案和解析，核验后才会进入练习。' +
          (this.planTopics() && !this.preview ? '预览时可选择模型辅助复核。' : ''), warning: true, dark: this.dark})
      }
      if (this.previous && this.ws.space.excluded.includes(this.previous.key)) {
        Hint({text: '这道题已被排除。核验并保存新版本后，修订题会重新进入练习。', dark: this.dark, warning: true})
      }
      if (this.preview) {
        LineText({text: (this.paper ? '' : this.name + ' · ') + DIFFICULTY[this.level - 1] +
          (this.selected.length ? ' · ' + this.selected.map((id: string) => topicTitle(this.ws.space, id)).join('、') : ''),
          dark: this.dark, tone: 'accent'})
        if (this.source) { LineText({text: cite(this.ws.space, this.source), dark: this.dark}) }
        if (this.suggested && this.selected.length) {
          LineText({text: '已按题目预选知识点，可以返回「关联知识点」修改。', dark: this.dark})
        }
        this.Preview()
        if (this.previous && !this.previous.verified && this.planTopics()) {
          QuestionReview({ws: this.ws, question: this.q, previous: this.previous, dark: this.dark,
            opened: (v: boolean) => { this.checking = v; }})
        }
      } else { this.Form() }
      if (this.failure) { Hint({text: this.failure, dark: this.dark, warning: true}) }
      if (this.preview && !this.checking) {
        Row({space: 10}) {
          Action({label: '继续编辑', kind: 'neutral', dark: this.dark, onTap: () => {
            this.preview = !this.preview; this.ws.jump();
          }}).layoutWeight(1)
          Action({label: this.previous ? '核验并保存新版本' : '保存题目', dark: this.dark, tag: 'question-save',
            onTap: () => this.save(false)}).layoutWeight(2)
        }
        if (!this.previous && this.ws.hasSpace()) {
          Action({label: '保存并再出一题', kind: 'soft', dark: this.dark, onTap: () => this.save(true)})
        }
        if (!this.previous || !this.previous.verified) {
          Action({label: '存为待核验', dark: this.dark, kind: 'text', onTap: () => this.save(false, false)})
        }
        if (this.previous) { Action({label: '移除这道题', kind: 'danger', dark: this.dark, onTap: () => this.drop()}) }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
