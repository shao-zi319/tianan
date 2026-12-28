import { chooseImages, uploadImage } from '../services/StemMedia';
import { IllustratedStem, StemPicture } from './IllustratedStem';
import { Question, StemImage, objective, toggle } from '../model/Quiz';
import { displayStem } from '../model/Feedback';
import { blankQuestion, questionIssue, questionName } from '../model/Management';
import { Draft, PAPER_SAMPLE, parsePaper, paperIssue } from '../model/PaperImport';
import { ApiError, expired, problemText } from '../services/Gateway';
import { deletePaper, newDraft, pickPaper, savePaper } from '../services/AdminApi';
import { AdminColors, AdminHeader } from './AdminControls';
import { ReviewText } from './ReviewText';

// Each preview is an immutable snapshot. Editing happens in a separate form.
class PaperRows implements IDataSource {
  private rows: Question[];
  constructor(rows: Question[]) { this.rows = rows; }
  totalCount(): number { return this.rows.length; }
  getData(index: number): Question { return this.rows[index]; }
  registerDataChangeListener(listener: DataChangeListener): void {}
  unregisterDataChangeListener(listener: DataChangeListener): void {}
}

@Component
export struct PaperEditor {
  @Prop dark: boolean = false;
  token: string = '';
  parent: string = '';
  courseName: string = '';
  code: string = '';
  source: Draft = newDraft();
  onClose: (saved: boolean) => void = () => {};
  onDeleted: () => void = () => {};
  onExpired: (message: string) => void = () => {};
  setBack: (callback: () => void) => void = () => {};
  @State colors: AdminColors = new AdminColors(false);
  @State title: string = '';
  @State desc: string = '';
  @State section: string = 'assessment';
  @State q: Question = blankQuestion();
  @State total: number = 0;
  @State index: number = 0;
  @State page: string = 'import';
  @State format: string = 'md';
  @State showSample: boolean = false;
  @State text: string = '';
  @State busy: boolean = false;
  @State message: string = '';
  @State confirm: string = '';
  @State optionVersion: number = 0;
  @State problems: number = 0;
  private questions: Question[] = [];
  private rows: PaperRows = new PaperRows([]);
  private dirty: boolean = false;
  private changed: boolean = false;
  private list: Scroller = new Scroller();
  private firstRow: number = 0;
  private revision: number = 0;

  aboutToAppear(): void {
    this.colors = new AdminColors(this.dark);
    if (this.code) this.load(this.source);
    this.setBack(() => { this.back(); });
  }

  private load(draft: Draft): void {
    this.title = draft.title;
    this.desc = draft.desc;
    this.section = draft.sectionType;
    this.questions = JSON.parse(JSON.stringify(draft.questions)) as Question[];
    this.preview(0);
  }

  private preview(row: number): void {
    this.total = this.questions.length;
    this.rows = new PaperRows(this.questions);
    this.problems = this.questions.filter((q: Question) => !!questionIssue(q)).length;
    this.revision++;
    this.firstRow = Math.min(this.total, row);
    this.message = '';
    this.confirm = '';
    this.page = 'preview';
  }

  private select(index: number): void {
    if (index >= 500) { this.message = '每套题库最多 500 道题'; return; }
    this.index = index;
    this.q = index === this.total ? blankQuestion() : JSON.parse(JSON.stringify(this.questions[index])) as Question;
    this.optionVersion++;
    this.message = '';
    this.confirm = '';
    this.changed = false;
    this.page = 'edit';
  }

  private edit(): void {
    this.message = '';
    if (this.page === 'edit') this.changed = true;
    else this.dirty = true;
  }

  private cancelEdit(): void {
    if (this.total) this.preview(this.index + 1);
    else { this.page = 'import'; this.message = ''; this.confirm = ''; }
  }

  private back(): void {
    if (this.busy) return;
    if (this.confirm) this.confirm = '';
    else if (this.page === 'edit') {
      if (this.changed) this.confirm = 'cancelEdit';
      else this.cancelEdit();
    } else if (this.page === 'import' && this.total) {
      this.preview(0);
    } else if (this.dirty || this.text.trim()) this.confirm = 'discard';
    else this.onClose(false);
  }

  private error(e: Error): void {
    if (expired(e) || (e instanceof ApiError && e.code === 3001)) this.onExpired(problemText(e));
    else this.message = problemText(e);
  }

  private async importText(fromFile: boolean): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.message = '';
    try {
      const text = fromFile ? await pickPaper() : this.text;
      if (!text) return;
      const draft = parsePaper(text);
      this.load(draft);
      this.text = '';
      this.dirty = true;
    } catch (e) {
      this.error(e as Error);
    } finally { this.busy = false; }
  }

  private async attach(album: boolean, index: number = -1): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const list = (this.q.stemImages || []).slice();
      const uris = await chooseImages(index >= 0 ? 1 : 6 - list.length, album);
      for (const uri of uris) {
        this.message = '正在上传题图…';
        const asset = await uploadImage(this.token, this.parent, this.code, uri);
        if (index >= 0) list[index] = asset;
        else list.push(asset);
        this.q.stemImages = list.slice();
        this.edit();
      }
    } catch (e) { this.error(e as Error); }
    finally { this.busy = false; }
  }

  private changePicture(i: number, move: boolean): void {
    const list = (this.q.stemImages || []).slice();
    if (move) {
      const swap = list[i - 1];
      list[i - 1] = list[i];
      list[i] = swap;
    } else {
      list.splice(i, 1);
      this.q.stem = this.q.stem.split('{{img:' + (i + 1) + '}}').join('');
      for (let j = i + 2; j <= list.length + 1; j++) {
        this.q.stem = this.q.stem.split('{{img:' + j + '}}').join('{{img:' + (j - 1) + '}}');
      }
    }
    this.q.stemImages = list;
    this.edit();
  }

  private setKind(kind: string): void {
    if (kind === this.q.type) return;
    const free = kind === 'fill' || kind === 'short';
    this.q.type = kind;
    if (!free) {
      this.q.reference = undefined;
      this.q.answerSource = undefined;
    }
    if (free) this.q.options = [];
    else if (kind === 'judge') this.q.options = ['正确', '错误'];
    else if (this.q.options.length < 2) this.q.options = ['', ''];
    this.q.answer = [];
    this.optionVersion++;
    this.edit();
  }

  private setAnswer(i: number): void {
    const picked = this.q.answer.map((a: string) => a.charCodeAt(0) - 65);
    this.q.answer = toggle(picked, i, this.q.type === 'multiple').sort((a: number, b: number) => a - b)
      .map((p: number) => String.fromCharCode(p + 65));
    this.edit();
  }

  private removeOption(index: number): void {
    this.q.options = this.q.options.filter((s: string, i: number) => i !== index);
    this.q.answer = this.q.answer.filter((s: string) => s.charCodeAt(0) - 65 !== index)
      .map((s: string) => s.charCodeAt(0) - 65 > index ? String.fromCharCode(s.charCodeAt(0) - 1) : s);
    this.optionVersion++;
    this.edit();
  }

  private warning(): string {
    if (this.confirm === 'deletePaper') {
      return '永久删除「' + this.courseName + '」中的《' + this.source.title + '》（' + this.code +
        '）？所有关联专业都会失去这份试卷。删除后无法恢复。';
    }
    if (this.confirm === 'remove') return '确定移除第 ' + (this.index + 1) + ' 题？';
    if (this.confirm === 'cancelEdit') return '放弃本题尚未应用的修改？';
    if (this.confirm === 'discard') return '离开后，本次未发布的草稿将丢失。';
    return '「' + this.courseName + '」 · ' + this.title.trim() + ' · 共 ' + this.total + ' 题。' +
      (this.code ? '确认更新服务器上的试卷？共享此卷的课程会同步更新。' : '确认上传并发布到服务器？');
  }

  private buttonText(): string {
    if (this.busy) return '处理中…';
    if (this.confirm === 'deletePaper') return '确认永久删除';
    if (this.confirm === 'discard' || this.confirm === 'cancelEdit') return '放弃修改';
    if (this.confirm === 'remove') return '确认移除';
    if (this.confirm === 'save') return this.code ? '确认更新' : '确认上传';
    if (this.page === 'import') return this.text.trim() ? '解析并预览' : '选择文件并预览';
    if (this.page === 'edit') return '应用并返回预览';
    return this.code ? '保存修改' : '上传题库';
  }

  private async submit(): Promise<void> {
    if (this.busy) return;
    if (this.confirm === 'deletePaper') {
      if (this.page !== 'preview' || !this.code || !this.source.version) return;
      this.busy = true;
      try {
        await deletePaper(this.token, this.parent, this.code, this.source.version);
        this.onDeleted();
      } catch (e) {
        this.error(e as Error);
      } finally {
        this.busy = false;
        this.confirm = '';
      }
      return;
    }
    if (this.confirm === 'discard') { this.onClose(false); return; }
    if (this.confirm === 'cancelEdit') { this.cancelEdit(); return; }
    if (this.confirm === 'remove') {
      this.questions.splice(this.index, 1);
      this.dirty = true;
      this.preview(this.index + 1);
      return;
    }
    if (this.page === 'import') { await this.importText(!this.text.trim()); return; }
    if (this.page === 'edit') {
      const issue = questionIssue(this.q);
      if (issue) { this.message = issue; return; }
      this.questions[this.index] = JSON.parse(JSON.stringify(this.q)) as Question;
      this.dirty = true;
      this.preview(this.total ? this.index + 1 : 0);
      return;
    }
    const draft: Draft = {title: this.title, desc: this.desc, sectionType: this.section,
      questions: this.questions, version: this.source.version};
    const issue = paperIssue(draft);
    if (issue) {
      this.message = issue;
      const index = this.questions.findIndex((q: Question) => !!questionIssue(q));
      this.list.scrollToIndex(issue.startsWith('第 ') ? index + 1 : 0, false, ScrollAlign.START);
      return;
    }
    if (this.confirm !== 'save') { this.confirm = 'save'; this.message = ''; return; }
    this.busy = true;
    try {
      await savePaper(this.token, this.parent, this.code, draft);
      this.onClose(true);
    } catch (e) {
      this.error(e as Error);
    } finally {
      this.busy = false;
      this.confirm = '';
    }
  }

  private sample(): string {
    return this.format === 'md' ? PAPER_SAMPLE : JSON.stringify(parsePaper(PAPER_SAMPLE), null, 2);
  }

  @Builder
  ImportForm() {
    Text('上传到「' + this.courseName + '」').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
    Text('在本机预览和编辑，确认上传后才会发送到服务器。')
      .fontSize(14).lineHeight(21).fontColor(this.colors.sub)
    if (this.dirty) {
      Text('成功导入会替换当前草稿。').fontSize(14).fontColor(this.colors.red)
    }
    Column({space: 10}) {
      Text('题库文件格式').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
      Text('UTF-8 编码，每份文件一套题，1–500 题。文件不超过 1 MiB，解析后的正文约 440 KiB 以内。')
        .fontSize(14).lineHeight(22).fontColor(this.colors.sub)
      Row({space: 8}) {
        ForEach(['md', 'json'], (fmt: string) => {
          Button(fmt === 'md' ? 'Markdown · .md' : 'JSON · .json', {type: ButtonType.Normal})
            .height(40).layoutWeight(1).borderRadius(12).fontSize(14).id('format-' + fmt)
            .backgroundColor(this.format === fmt ? this.colors.soft : this.colors.field)
            .fontColor(this.format === fmt ? this.colors.accent : this.colors.sub)
            .onClick(() => { this.format = fmt; })
        })
      }.width('100%')
      if (this.format === 'md') {
        Text('首行写 # 套卷名称。每道题用三级标题标明题号和题型，例如 ### 1. [单选题]。题干、答案和可选的解析各起一行，按示例保留星号和冒号。')
          .fontSize(14).lineHeight(22).fontColor(this.colors.ink)
        Text('单选题和多选题用 - A. 开始逐行列出 2–26 个选项，多选答案写 A、C。判断题写正确或错误。填空题用 ___ 标空，答案按顺序用分号分隔。简答题直接写参考答案。')
          .fontSize(14).lineHeight(22).fontColor(this.colors.sub)
      } else {
        Text('根对象含 title（套卷名称）和 questions（题目数组）。可选 desc 说明、sectionType 分类，取 assessment、chapter 或 other。')
          .fontSize(14).lineHeight(22).fontColor(this.colors.ink)
        Text('每题填 type 和 stem。single 单选、multiple 多选、judge 判断用 options 文本数组和 answer 字母数组。判断题 A 对 B 错。fill 填空和 short 简答用 reference，多个空用分号分隔。analysis 为可选解析。id 可省略，填写时用 1–100 位不重复的字母、数字、下划线或短横线。')
          .fontSize(14).lineHeight(22).fontColor(this.colors.sub)
      }
      Row({space: 10}) {
        Button(this.showSample ? '收起示例' : '查看完整示例').id('show-example').fontSize(14)
          .backgroundColor(this.colors.field).fontColor(this.colors.ink).layoutWeight(1)
          .onClick(() => { this.showSample = !this.showSample; })
        Button('填入示例').id('use-example').fontSize(14).layoutWeight(1).enabled(!this.text.trim())
          .backgroundColor(this.colors.soft).fontColor(this.colors.accent)
          .onClick(() => { this.text = this.sample(); this.message = ''; this.showSample = false; })
      }.width('100%')
      if (this.showSample) {
        Text(this.sample()).fontSize(14).lineHeight(22).fontColor(this.colors.ink).copyOption(CopyOptions.LocalDevice)
          .width('100%').padding(12).backgroundColor(this.colors.field).borderRadius(12)
      }
    }.padding(16).borderRadius(18).backgroundColor(this.colors.card).width('100%').alignItems(HorizontalAlign.Start)
    Text('或粘贴题库内容').fontSize(16).fontColor(this.colors.ink)
    TextArea({text: this.text, placeholder: '粘贴单套 JSON 或 Markdown'}).height(180).id('paper-text')
      .placeholderColor(this.colors.sub).backgroundColor(this.colors.card).fontColor(this.colors.ink).borderRadius(16)
      .onChange((v: string) => { this.text = v; this.message = ''; })
  }

  @Builder
  Meta() {
    Column({space: 12}) {
      Text(this.courseName).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors.accent)
      TextInput({text: this.title, placeholder: '套卷名称'}).id('paper-title').maxLength(160)
        .placeholderColor(this.colors.sub)
        .fontColor(this.colors.ink).backgroundColor(this.colors.field).height(48).borderRadius(14)
        .onChange((v: string) => { this.title = v; this.edit(); })
      TextInput({text: this.desc, placeholder: '说明（可选）'}).id('paper-description')
        .placeholderColor(this.colors.sub)
        .fontColor(this.colors.ink).backgroundColor(this.colors.field).height(46).borderRadius(14)
        .onChange((v: string) => { this.desc = v; this.edit(); })
      Row({space: 6}) {
        ForEach(['assessment', 'chapter', 'other'], (kind: string) => {
          Button(kind === 'assessment' ? '测验' : kind === 'chapter' ? '章节' : '其他', {type: ButtonType.Normal})
            .fontSize(14).borderRadius(12).height(40).layoutWeight(1).id('section-' + kind)
            .backgroundColor(this.section === kind ? this.colors.soft : this.colors.field)
            .fontColor(this.section === kind ? this.colors.accent : this.colors.sub)
            .onClick(() => { this.section = kind; this.edit(); })
        })
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(15).backgroundColor(this.colors.card).borderRadius(18)
  }

  @Builder
  Options() {
    Text(this.q.type === 'multiple' ? '点字母选择所有正确选项' : '点字母选择正确答案')
      .fontSize(14).fontColor(this.colors.sub)
    ForEach(this.q.options, (option: string, i: number) => {
      Row({space: 8}) {
        Button(String.fromCharCode(65 + i)).height(40).width(40).padding(0).id('answer-key-' + i)
          .fontSize(16).backgroundColor(this.q.answer.includes(String.fromCharCode(65 + i)) ? '#007666' : this.colors.field)
          .fontColor(this.q.answer.includes(String.fromCharCode(65 + i)) ? '#FFFFFF' : this.colors.sub)
          .onClick(() => { this.setAnswer(i); })
        TextArea({text: option, placeholder: '选项内容（Markdown）'}).height(84).layoutWeight(1).borderRadius(14)
          .placeholderColor(this.colors.sub)
          .id('paper-option-' + i).backgroundColor(this.colors.field).fontColor(this.colors.ink)
          .onChange((v: string) => { this.q.options[i] = v; this.edit(); })
        if (this.q.options.length > 2) {
          Button('−').width(38).height(38).padding(0).backgroundColor(this.colors.field).fontColor(this.colors.red)
            .accessibilityText('删除选项' + String.fromCharCode(65 + i)).onClick(() => { this.removeOption(i); })
        }
      }.width('100%')
    }, (item: string, i: number) => this.optionVersion + '-' + i)
    if (this.q.type !== 'judge' && this.q.options.length < 26) {
      Button('＋ 添加选项', {type: ButtonType.Normal}).fontSize(14).width('100%').height(42).borderRadius(12)
        .backgroundColor(this.colors.soft).fontColor(this.colors.accent).onClick(() => {
          this.q.options = this.q.options.concat(['']);
          this.edit();
        })
    }
  }

  @Builder
  QuestionEditor() {
    Column({space: 12}) {
      Row({space: 4}) {
        ForEach(['single', 'multiple', 'judge', 'fill', 'short'], (kind: string) => {
          Button(questionName(kind), {type: ButtonType.Normal}).padding(0).height(40).layoutWeight(1)
            .borderRadius(12).fontSize(14).id('kind-' + kind)
            .backgroundColor(this.q.type === kind ? '#007666' : this.colors.field)
            .fontColor(this.q.type === kind ? '#FFFFFF' : this.colors.sub)
            .onClick(() => { this.setKind(kind); })
        })
      }.width('100%')
      Text('题干、选项、参考答案和解析均支持 Markdown。').fontSize(14).fontColor(this.colors.sub)
      TextArea({text: this.q.stem, placeholder: '题干（Markdown）'}).height(104).borderRadius(14).id('paper-stem')
        .placeholderColor(this.colors.sub)
        .backgroundColor(this.colors.field).fontColor(this.colors.ink)
        .onChange((s: string) => { this.q.stem = s; this.edit(); })
      Row({space: 8}) {
        Text('题图 ' + (this.q.stemImages?.length || 0) + ' / 6').fontSize(15).fontColor(this.colors.sub)
        Blank()
        Button('相册').height(36).fontSize(14).backgroundColor('#007666').id('stem-album')
          .onClick(() => { this.attach(true); })
        Button('文件').height(36).fontSize(14).backgroundColor(this.colors.soft).fontColor(this.colors.accent)
          .id('stem-files').onClick(() => { this.attach(false); })
      }.width('100%').enabled((this.q.stemImages?.length || 0) < 6)
      if (this.q.stemImages?.length) {
        Text('默认显示在题干下方。点击插入后，可移动题干中的图片标记。').fontSize(13).fontColor(this.colors.sub)
        ForEach(this.q.stemImages, (a: StemImage, i: number) => {
          Row({space: 4}) {
            Column() { StemPicture({asset: a}) }.width(62)
            Text('图' + (i + 1)).fontSize(12).fontColor(this.colors.sub)
            Blank()
            Button('插入').fontSize(13).padding(6).height(36).backgroundColor(this.colors.soft).fontColor(this.colors.accent)
              .onClick(() => { this.q.stem += '\n{{img:' + (i + 1) + '}}\n'; this.edit(); })
            Button('前移').fontSize(13).padding(6).height(36).enabled(i > 0)
              .backgroundColor(this.colors.soft).fontColor(this.colors.accent).onClick(() => { this.changePicture(i, true); })
            Button('替换').fontSize(13).padding(6).height(36).backgroundColor(this.colors.soft).fontColor(this.colors.accent)
              .onClick(() => { this.attach(true, i); })
            Button('删除').fontSize(13).padding(6).height(36).backgroundColor(this.colors.field).fontColor(this.colors.red)
              .onClick(() => { this.changePicture(i, false); })
          }.width('100%')
        }, (a: StemImage, i: number) => a.id + '-' + i)
      }
      if (objective(this.q)) {
        this.Options()
      } else {
        TextArea({text: this.q.reference || '', placeholder: '参考答案（Markdown）'}).height(110).borderRadius(14)
          .placeholderColor(this.colors.sub)
          .id('paper-reference').backgroundColor(this.colors.field).fontColor(this.colors.ink)
          .onChange((s: string) => {
            if (this.q.reference !== s) { this.q.reference = s; this.q.answerSource = 'platform'; this.edit(); }
          })
      }
      Text('解析（可选） · Markdown').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
      TextArea({text: this.q.analysis, placeholder: '支持公式、表格、**加粗**、==高亮== 等'}).height(128).borderRadius(14)
        .placeholderColor(this.colors.sub)
        .id('paper-analysis').backgroundColor(this.colors.field).fontColor(this.colors.ink)
        .onChange((s: string) => { this.q.analysis = s; this.edit(); })
      Text('公式用 $x^2$，彩色文字用 <font color="red">重点</font>。点击「应用并返回预览」查看效果。')
        .fontSize(13).lineHeight(20).fontColor(this.colors.sub)
      if (this.total > 1 && this.index < this.total) {
        Button('移除本题').fontSize(15).height(44).width('100%').backgroundColor(this.colors.field)
          .fontColor(this.colors.red).onClick(() => { this.confirm = 'remove'; })
      }
    }.alignItems(HorizontalAlign.Start).width('100%').padding(15).backgroundColor(this.colors.card).borderRadius(18)
  }

  @Builder
  PreviewOption(q: Question, i: number) {
    Row({space: 8}) {
      Text(String.fromCharCode(65 + i) + '.').fontSize(16).fontColor(this.colors.sub)
      ReviewText({content: q.options[i] || '未填写', dark: this.dark, textSize: 16,
        tone: q.answer.includes(String.fromCharCode(65 + i)) ? this.colors.accent : this.colors.ink}).layoutWeight(1)
    }.width('100%').alignItems(VerticalAlign.Top)
  }

  @Builder
  PreviewCard(q: Question, index: number) {
    Column({space: 12}) {
      Row({space: 8}) {
        Text('第 ' + (index + 1) + ' 题').fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors.ink)
        Text(questionName(q.type)).fontSize(13).fontColor(this.colors.accent)
          .backgroundColor(this.colors.soft).padding({left: 9, right: 9, top: 4, bottom: 4}).borderRadius(8)
        Blank()
        Button('编辑').height(38).fontSize(15).backgroundColor(this.colors.field).fontColor(this.colors.accent)
          .id('edit-question-' + index).accessibilityText('编辑第' + (index + 1) + '题')
          .onClick(() => { this.select(index); })
      }.width('100%')
      if (q.stemImages?.length) {
        IllustratedStem({question: q, dark: this.dark})
      } else {
        ReviewText({content: displayStem(q) || '未填写题干', dark: this.dark, textSize: 17, medium: true})
      }
      if (objective(q)) {
        ForEach(q.options, (option: string, i: number) => {
          this.PreviewOption(q, i)
        }, (option: string, i: number) => i.toString())
      }
      Column({space: 6}) {
        Text(objective(q) ? '正确答案' : q.answerSource === 'student_reference' ? '学生作答参考' : '参考答案')
          .fontSize(13).fontColor(this.colors.accent)
        if (objective(q)) {
          if (!q.answer.length) { Text('未选择').fontSize(16).fontColor(this.colors.accent) }
          ForEach(q.answer, (letter: string) => { this.PreviewOption(q, letter.charCodeAt(0) - 65) })
        } else {
          ReviewText({content: (q.reference || '').trim() || '未填写', dark: this.dark, textSize: 16,
            tone: this.colors.accent, medium: true})
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding(12).borderRadius(12).backgroundColor(this.colors.soft)
      if (q.analysis) {
        Text('解析').fontSize(13).fontColor(this.colors.sub)
        ReviewText({ content: q.analysis, dark: this.dark })
      }
      if (questionIssue(q)) {
        Text(questionIssue(q)).fontSize(14).fontColor(this.colors.red)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).backgroundColor(this.colors.card).borderRadius(18)
  }

  @Builder
  Preview() {
    Row({space: 8}) {
      Text('共 ' + this.total + ' 题' + (this.problems ? ' · ' + this.problems + ' 题待完善' : ' · 本机草稿'))
        .layoutWeight(1).fontSize(15).fontColor(this.problems ? this.colors.red : this.colors.sub)
      Button('＋ 新增题目').id('add-question').fontSize(14).height(40).backgroundColor(this.colors.soft)
        .fontColor(this.colors.accent).enabled(this.total < 500).onClick(() => { this.select(this.total); })
    }.width('100%').enabled(!this.busy && !this.confirm)
    List({space: 14, scroller: this.list, initialIndex: this.firstRow}) {
      ListItem() { this.Meta() }
      LazyForEach(this.rows, (q: Question, index: number) => {
        ListItem() { this.PreviewCard(q, index) }
      }, (q: Question, index: number) => this.revision + '-' + index)
    }.layoutWeight(1).width('100%').cachedCount(2).scrollBar(BarState.Auto)
      .enabled(!this.busy && !this.confirm).id('paper-preview')
  }

  build() {
    Column({space: 10}) {
      AdminHeader({dark: this.dark, title: this.page === 'import' ? (this.total ? '导入文件' : '上传题库') :
        this.page === 'edit' ? '编辑第 ' + (this.index + 1) + ' 题' : '题库预览',
        action: this.confirm || this.busy || this.page === 'edit' ? '' :
          this.page === 'preview' ? '重新导入' : this.total ? '返回预览' : '手动录入',
        onBack: () => { this.back(); }, onAction: () => {
          if (this.page === 'preview') { this.page = 'import'; this.message = ''; }
          else if (this.total) this.preview(0);
          else this.select(0);
        }})
      if (this.page === 'preview') {
        this.Preview()
      } else {
        Scroll() {
          Column({space: 14}) {
            if (this.page === 'import') { this.ImportForm() }
            else { this.QuestionEditor() }
          }.width('100%').alignItems(HorizontalAlign.Start).padding({bottom: 14})
        }.layoutWeight(1).width('100%').align(Alignment.TopStart).enabled(!this.busy && !this.confirm)
      }
      if (this.message || this.confirm) {
        Text(this.confirm ? this.warning() : this.message).fontColor(this.confirm === 'save' ? this.colors.ink : this.colors.red)
          .fontSize(14).lineHeight(21).width('100%')
      }
      Row({space: 10}) {
        if (this.confirm || this.page === 'edit') {
          Button('取消').height(48).fontSize(16).backgroundColor(this.colors.field).fontColor(this.colors.ink)
            .enabled(!this.busy).onClick(() => { this.back(); })
        } else if (this.page === 'preview' && this.code && this.source.version) {
          Button('删除试卷').id('delete-paper').height(48).fontSize(16)
            .backgroundColor(this.colors.field).fontColor(this.colors.red).enabled(!this.busy)
            .onClick(() => { this.message = ''; this.confirm = 'deletePaper'; })
        }
        Button(this.buttonText(), {type: ButtonType.Normal}).height(48).borderRadius(15).fontColor('#FFFFFF')
          .backgroundColor(this.confirm === 'deletePaper' ? '#B3261E' : '#007666').layoutWeight(1).enabled(!this.busy)
          .id(this.confirm === 'deletePaper' ? 'confirm-delete-paper' :
            this.page === 'import' && !this.text.trim() && !this.confirm ? 'pick-paper' : 'save-paper')
          .onClick(() => { this.submit(); })
      }.width('100%')
    }.width('100%').height('100%')
  }
}
