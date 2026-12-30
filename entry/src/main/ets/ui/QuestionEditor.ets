import { Workspace } from '../services/Workspace';
import { current, Space, Edition, Paper, newGoal, newSpace, newTopic, Topic, TYPES, DIFFICULTY } from '../domain/Types';
import { newPaper, saveQuestion, editionOf, paperOf, info, questionMeta, removeQuestion } from '../domain/Bank';
import { copy, messageOf, requireThat, brief } from '../domain/Common';
import { Question, StemImage, objective } from '../model/Quiz';
import { questionIssue, blankQuestion, questionName } from '../model/Validation';
import { selectImage } from '../services/Files';
import { IllustratedStem, StemPicture } from '../pages/IllustratedStem';
import { ReviewText } from '../pages/ReviewText';
import { SourceChoice } from './AIControls';
import { TopicPicker } from './BankImport';
import { cite } from '../domain/Library';
import { Action, Field, LineText, ItemRow, SectionTitle, Hint, Chip, Choice, SwitchRow, ink, dim, panel, accent, pale } from './Controls';

@Component
export struct QuestionEditor {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State q: Question = blankQuestion();
  @State name: string = '';
  @State chapter: string = '';
  @State selected: string[] = [];
  @State level: number = 1;
  @State failure: string = '';
  @State preview: boolean = false;
  @State previous: Edition | undefined = undefined;
  @State source: string = '';
  private paper: string = '';
  private initial: string = '';

  private snapshot(): string {
    return JSON.stringify(this.q) + JSON.stringify(this.selected) + '/' + this.level + '/' + this.source +
      '/' + this.name + '/' + this.chapter;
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
    else if (this.ws.hasSpace() && current(this.ws.space).topics.length === 1) this.selected = [current(this.ws.space).topics[0].id];
    this.initial = this.snapshot();
    this.ws.hasEdits = () => this.initial !== this.snapshot();
    this.ws.backHandler = () => {
      if (!this.preview) return false;
      this.preview = false;
      this.ws.jump();
      return true;
    };
  }

  private changeType(name: string): void {
    const kind = TYPES[this.types.indexOf(name)];
    if (this.q.type === kind) return;
    const q = copy(this.q);
    q.type = kind;
    q.options = kind === 'judge' ? ['正确', '错误'] : objective(q) ? ['', ''] : [];
    q.answer = [];
    q.reference = '';
    q.answerSource = 'source_reference';
    this.q = q;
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
    this.q = q;
  }

  private async addImage(album: boolean): Promise<void> {
    await this.ws.run('正在处理图片', async () => {
      const img = await selectImage(album);
      if (img) this.q.stemImages = (this.q.stemImages || []).concat([img]);
    });
  }

  private save(next: boolean): void {
    try {
      const problem = questionIssue(this.q);
      requireThat(!problem, problem);
      const old = this.previous;
      const meta = old ? questionMeta(old) : info();
      meta.verified = true;
      meta.topics = this.selected;
      meta.level = this.level;
      meta.citation = this.source;
      const change = (s: Space): void => {
        const paper = this.paper ? paperOf(s, this.paper) : newPaper(s, this.name, this.chapter);
        saveQuestion(s, paper, this.q, meta, old?.key);
        this.paper = paper.id;
      };
      if (!this.ws.hasSpace()) {
        const t = newTopic(this.name.trim().slice(0, 100));
        const space = newSpace(newGoal(this.name.trim().slice(0, 80)), [t]);
        meta.topics = [t.id];
        change(space);
        if (this.ws.create(space, '题库')) this.ws.go('题库详情', this.paper);
        return;
      }
      if (!this.ws.commit(change, old ? '已保存新版本，历史作答保留。' : '题目已加入本地题库。')) return;
      if (next) {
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

  @Builder
  Options() {
    LineText({text: this.q.type === 'multiple' ? '点击字母标出全部正确选项，至少两项。' : '点击字母选择正确答案。', dark: this.dark})
    ForEach(this.q.options, (option: string, i: number) => {
      Row({space: 9}) {
        Chip({label: this.letter(i), active: this.q.answer.includes(this.letter(i)), dark: this.dark, onTap: () => this.chooseAnswer(i)})
        if (this.q.type === 'judge') {
          Text(this.q.options[i]).layoutWeight(1).fontColor(ink(this.dark)).fontSize(16).onClick(() => this.chooseAnswer(i))
        } else {
          Field({value: this.q.options[i], hint: '选项 ' + this.letter(i), dark: this.dark, max: 6000,
            edit: (x: string) => this.editOption(i, x)}).layoutWeight(1)
          if (this.q.options.length > 2) {
            Text('−').fontSize(24).fontColor(dim(this.dark)).width(34).height(42).textAlign(TextAlign.Center)
              .accessibilityText('删除选项 ' + this.letter(i)).onClick(() => this.deleteOption(i))
          }
        }
      }.width('100%')
    }, (v: string, i: number) => this.q.type + '-' + i)
    if (this.q.type !== 'judge' && this.q.options.length < 26) {
      Action({label: '添加选项', kind: 'soft', compact: true, dark: this.dark, onTap: () => { this.q.options = this.q.options.concat(['']); }})
    }
  }

  @Builder
  Form() {
    Choice({options: this.types, selected: questionName(this.q.type), dark: this.dark, select: (value: string) => this.changeType(value)})
    Field({title: '题干', value: this.q.stem, hint: this.q.type === 'fill' ? '用 ___ 表示一个空' : '支持 Markdown 和 $公式$',
      dark: this.dark, lines: 4, max: 16000, tag: 'question-stem', edit: (x: string) => { this.q.stem = x; }})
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
    if (objective(this.q)) { this.Options() }
    else {
      Field({title: '参考答案', value: this.q.reference || '', hint: this.q.type === 'fill' ? '每个空的答案用中文分号隔开' : '填写参考答案或评分要点',
        dark: this.dark, lines: 3, max: 16000, edit: (x: string) => { this.q.reference = x; }})
      if (this.q.answerSource === 'student_reference') {
        SwitchRow({title: '保留为待自评参考', dark: this.dark, active: true, change: (value: boolean) => {
          this.q.answerSource = value ? 'student_reference' : 'source_reference';
        }})
      }
    }
    Field({title: '解析（选填）', value: this.q.analysis, dark: this.dark, lines: 3, max: 24000,
      edit: (x: string) => { this.q.analysis = x; }})
    Choice({options: DIFFICULTY, selected: DIFFICULTY[this.level - 1], dark: this.dark,
      select: (value: string) => { this.level = DIFFICULTY.indexOf(value) + 1; }})
    if (this.ws.hasSpace() && (this.ws.space.chunks.length || this.source)) {
      SourceChoice({ws: this.ws, chosen: this.source, dark: this.dark, localLink: true, maxChars: 32000,
        change: (id: string) => { this.source = id; }})
    }
    if (this.ws.hasSpace() && current(this.ws.space).topics.length) {
      SectionTitle({title: '关联知识点', dark: this.dark})
      TopicPicker({options: current(this.ws.space).topics, chosen: this.selected, dark: this.dark,
        change: (ids: string[]) => { this.selected = ids; }})
    }
  }

  @Builder
  Preview() {
    Column({space: 12}) {
      IllustratedStem({question: this.q, dark: this.dark})
      ForEach(this.q.options, (s: string, i: number) => { ReviewText({content: this.letter(i) + '　' + s, dark: this.dark}) })
      ReviewText({content: '答案　' + (this.q.answer.join('、') || this.q.reference || ''), tone: accent(this.dark), dark: this.dark})
      if (this.q.analysis) { ReviewText({content: this.q.analysis, dark: this.dark}) }
    }.padding(18).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
  }

  build() {
    Column({space: 14}) {
      if (!this.paper) {
        Field({title: '题库名称', value: this.name, hint: '为这套题起个名字', dark: this.dark, edit: (x: string) => { this.name = x; }})
        Field({title: '科目或章节（选填）', value: this.chapter, dark: this.dark, edit: (x: string) => { this.chapter = x; }})
      } else {
        LineText({text: paperOf(this.ws.space, this.paper).name + (this.previous ? ' · ' + this.previous.origin +
          ' · v' + this.previous.revision + (this.previous.model ? ' · ' + this.previous.model : '') : ''), dark: this.dark, tone: 'accent'})
      }
      if (this.previous && !this.previous.verified) {
        Hint({text: '待人工复核。请对照资料确认题干、答案和解析，保存后才会进入练习。', warning: true, dark: this.dark})
      }
      if (this.preview && this.source) { LineText({text: cite(this.ws.space, this.source), dark: this.dark}) }
      if (this.preview) { this.Preview() }
      else { this.Form() }
      if (this.failure) { Hint({text: this.failure, dark: this.dark, warning: true}) }
      Row({space: 10}) {
        Action({label: this.preview ? '继续编辑' : '预览', kind: 'neutral', dark: this.dark, onTap: () => {
          this.preview = !this.preview; this.ws.jump();
        }}).layoutWeight(1)
        Action({label: this.previous ? '核验并保存新版本' : '保存题目', dark: this.dark, tag: 'question-save',
          onTap: () => this.save(false)}).layoutWeight(2)
      }
      if (!this.previous && this.ws.hasSpace()) {
        Action({label: '保存并再出一题', kind: 'soft', dark: this.dark, onTap: () => this.save(true)})
      }
      if (this.previous) { Action({label: '移除这道题', kind: 'danger', dark: this.dark, onTap: () => this.drop()}) }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
