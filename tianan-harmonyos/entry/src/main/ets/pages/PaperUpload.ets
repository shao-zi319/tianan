import { BankSummary } from '../model/Quiz';
import { ReviewError } from '../model/Review';
import { accentColor, selectionColor, iconFilter } from '../model/Theme';
import { ApiError } from '../services/Gateway';
import { PersonalLibrary } from '../services/PersonalLibrary';
import { ReviewRequest } from '../services/ReviewApi';
import { ReviewProfile } from '../services/ReviewConfig';
import { SelectedMaterial, chooseMaterials, loadMaterials, chooseMarkdown, exportMarkdown } from '../services/PaperMaterials';

@Component
export struct PaperUpload {
  @Prop dark: boolean = false;
  @Prop profile: ReviewProfile = {endpoint: '', model: ''};
  @Prop papers: BankSummary[] = [];
  @Prop notice: string = '';
  accountId: string = '';
  @Require library: PersonalLibrary;
  onClose: () => void = () => {};
  onConfigure: () => void = () => {};
  onChanged: (id: string, item?: BankSummary) => void = () => {};
  onPractice: (item: BankSummary) => void = () => {};

  @State private files: SelectedMaterial[] = [];
  @State private notes: string = '';
  @State private progress: string = '';
  @State private generating: boolean = false;
  @State private message: string = '';
  @State private failed: boolean = false;
  @State private action: string = '';
  @State private selected: string = '';
  @State private title: string = '';
  @State private query: string = '';
  private request: ReviewRequest | null = null;
  private mounted: boolean = false;

  aboutToAppear(): void { this.mounted = true; }
  aboutToDisappear(): void {
    this.mounted = false;
    this.request?.cancel();
    this.request = null;
  }

  private ink(): string { return this.dark ? '#F2F6F5' : '#152120'; }
  private sub(): string { return this.dark ? '#B0BFBB' : '#566864'; }
  private card(): string { return this.dark ? '#1E2425' : '#FFFFFF'; }
  private red(): string { return this.dark ? '#FFAAA7' : '#AB2929'; }
  private accent(): string { return accentColor(this.dark); }
  private soft(): string { return selectionColor(this.dark); }

  private feedback(message: string = '', failed: boolean = false): void {
    this.message = message;
    this.failed = failed;
  }

  private error(e: Error): void {
    this.feedback(e instanceof ReviewError || e instanceof ApiError ? e.message :
      '操作未完成，请检查文件和本机存储空间。', true);
  }

  private added(markdown: string, ai: boolean): void {
    const item = this.library.save(markdown);
    this.onChanged(item.id, item);
    this.query = '';
    this.selected = '';
    if (ai) {
      this.files = [];
      this.notes = '';
    }
    this.feedback('已添加《' + item.title + '》共 ' + item.count + ' 题。' + (ai ? '请核对 AI 识别的题目和答案。' : ''));
  }

  private async pick(source: string): Promise<void> {
    if (this.progress) return;
    this.progress = '正在选择材料…';
    this.feedback();
    try {
      if (source === 'markdown') {
        const text = await chooseMarkdown();
        if (this.mounted && text) this.added(text, false);
      } else {
        const files = await chooseMaterials(source === 'album', 8 - this.files.length);
        if (!this.mounted) return;
        const seen = new Set<string>(this.files.map((f: SelectedMaterial) => f.uri));
        this.files = this.files.concat(files.filter((f: SelectedMaterial) => !seen.has(f.uri))).slice(0, 8);
      }
    } catch (e) {
      if (this.mounted) this.error(e as Error);
    } finally { if (this.mounted) this.progress = ''; }
  }

  private cancel(): void {
    this.request?.cancel();
    this.request = null;
    this.generating = false;
    this.progress = '';
    this.feedback('已取消，未添加试卷。');
  }

  private async generate(): Promise<void> {
    if (this.progress || (!this.files.length && !this.notes.trim())) return;
    const request = new ReviewRequest(this.accountId);
    const profile = this.profile;
    this.request = request;
    this.generating = true;
    this.progress = '正在整理材料…';
    this.feedback();
    try {
      const inputs = await loadMaterials(this.files, this.notes, () => this.request === request);
      if (this.request !== request) return;
      this.progress = 'AI 正在识别并整理试卷…';
      const markdown = await request.generatePaper(inputs, profile);
      if (this.request === request) this.added(markdown, true);
    } catch (e) {
      if (this.request === request) this.error(e as Error);
    } finally {
      if (this.request === request) {
        this.progress = '';
        this.request = null;
        this.generating = false;
      }
    }
  }

  private select(item: BankSummary, action: string): void {
    this.selected = item.id;
    this.action = action;
    this.title = item.title;
    this.feedback();
  }

  private async manage(item: BankSummary, action: string): Promise<void> {
    if (this.progress) return;
    this.feedback();
    try {
      if (action === 'export') {
        this.progress = '正在导出…';
        const saved = await exportMarkdown(item.title, this.library.read(item.id));
        if (this.mounted && saved) this.feedback('已导出 Markdown 题库文档。');
      } else if (action === 'rename') {
        const updated = this.library.rename(item, this.title);
        this.onChanged(item.id, updated);
        this.query = '';
        this.feedback('已保存新名称。');
      } else if (action === 'delete') {
        this.library.remove(item.id);
        this.onChanged(item.id);
        this.feedback('已删除本地试卷。');
      }
      if (this.mounted) this.selected = '';
    } catch (e) {
      if (this.mounted) this.error(e as Error);
    } finally { if (this.mounted) this.progress = ''; }
  }

  @Builder
  Action(label: string, fn: () => void, danger: boolean = false) {
    Button(label, {type: ButtonType.Normal}).fontSize(14).fontColor(danger ? this.red() : this.accent())
      .height(42).layoutWeight(1).borderRadius(12).padding({left: 3, right: 3})
      .backgroundColor(danger ? Color.Transparent : this.soft()).onClick(fn)
  }

  @Builder
  SourceCard() {
    Column({space: 14}) {
      Text('AI 整理试卷').fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.ink())
      Text('每次一套，按页序选择试卷和答案。最多 8 份，照片压缩后与文档合计不超过 8 MiB，文本合计不超过 128 KiB。')
        .fontSize(14).lineHeight(21).fontColor(this.sub())
      Row({space: 10}) {
        this.Action('选择照片', () => { this.pick('album'); })
        this.Action('选择文档', () => { this.pick('document'); })
      }.width('100%').enabled(this.files.length < 8).opacity(this.files.length < 8 ? 1 : 0.5)
      Text('TXT、MD、JSON、CSV 和纯文字 DOCX 发送正文。照片需图片模型，PDF 需接口支持文件输入。')
        .fontSize(13).lineHeight(20).fontColor(this.sub())
      ForEach(this.files, (file: SelectedMaterial, i: number) => {
        Row({space: 8}) {
          Text((i + 1).toString()).fontSize(14).fontColor(this.accent())
          if (file.kind === 'image') {
            Image(file.uri).width(40).height(48).borderRadius(6).objectFit(ImageFit.Cover).draggable(false)
          }
          Text(file.name).layoutWeight(1).fontColor(this.ink()).fontSize(14).maxLines(2)
            .textOverflow({overflow: TextOverflow.Ellipsis})
          Button('移除').fontSize(14).fontColor(this.red()).backgroundColor(Color.Transparent)
            .onClick(() => { this.files = this.files.filter((s: SelectedMaterial) => s.uri !== file.uri); })
        }.width('100%')
      })
      TextArea({placeholder: '也可直接粘贴试题、答案或补充材料', text: this.notes})
        .fontSize(15).fontColor(this.ink()).height(100).maxLength(30000).borderRadius(14)
        .id('paper-notes').onChange((value: string) => { this.notes = value; })
      Row({space: 8}) {
        Column({space: 4}) {
          Text(this.profile.model || '请先配置 AI 接口').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.ink())
          if (this.profile.endpoint) {
            Text(this.profile.endpoint).fontSize(13).fontColor(this.sub()).wordBreak(WordBreak.BREAK_ALL)
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button('配置 AI').fontSize(14).backgroundColor(this.soft()).fontColor(this.accent()).onClick(this.onConfigure)
      }.width('100%')
      Text('点击上传后，所选材料和文字会发送给上述服务，可能产生费用。请先遮盖姓名、学号等隐私。通过格式检查后自动加入本地题库。')
        .fontSize(13).lineHeight(20).fontColor(this.sub())
      Button('上传并生成题库', {type: ButtonType.Normal}).id('generate-paper')
        .height(48).width('100%').borderRadius(14).backgroundColor('#007563').fontColor(Color.White).fontSize(16)
        .enabled(!!this.profile.endpoint && (!!this.files.length || !!this.notes.trim()))
        .opacity(this.profile.endpoint && (this.files.length || this.notes.trim()) ? 1 : 0.45)
        .onClick(() => { this.generate(); })
    }.width('100%').padding(18).alignItems(HorizontalAlign.Start).backgroundColor(this.card()).borderRadius(22)
      .enabled(!this.progress)
  }

  @Builder
  PaperCard(item: BankSummary) {
    Column({space: 12}) {
      Row({space: 8}) {
        Column({space: 5}) {
          Text(item.title).fontSize(17).fontColor(this.ink()).fontWeight(FontWeight.Medium)
          Text(item.count + ' 题 · Markdown').fontSize(13).fontColor(this.sub())
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button('练习').backgroundColor(this.soft()).fontColor(this.accent()).fontSize(15)
          .onClick(() => { this.onPractice(item); })
      }.width('100%')
      if (this.selected === item.id) {
        if (this.action === 'rename') {
          TextInput({text: this.title, placeholder: '试卷名称'}).maxLength(160).fontColor(this.ink())
            .onChange((value: string) => { this.title = value; })
        } else {
          Text('将同时移除这套试卷的错题、收藏和成绩。删除后无法恢复。')
            .fontSize(14).lineHeight(21).fontColor(this.red())
        }
        Row({space: 8}) {
          this.Action('取消', () => { this.selected = ''; })
          this.Action(this.action === 'rename' ? '保存名称' : '确认删除',
            () => { this.manage(item, this.action); }, this.action === 'delete')
        }.width('100%')
      } else {
        Row({space: 8}) {
          this.Action('重命名', () => { this.select(item, 'rename'); })
          this.Action('导出', () => { this.manage(item, 'export'); })
          this.Action('删除', () => { this.select(item, 'delete'); }, true)
        }.width('100%')
      }
    }.width('100%').padding(16).backgroundColor(this.card()).borderRadius(18).enabled(!this.progress)
  }

  build() {
    Column({space: 10}) {
      Row({space: 10}) {
        Image($r('app.media.ic_back')).width(44).height(44).padding(10).colorFilter(iconFilter(this.ink()))
          .accessibilityText('返回设置').onClick(this.onClose)
        Text('题库上传').fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.ink()).layoutWeight(1)
        Button('导入标准 MD').fontSize(14).fontColor(this.accent()).backgroundColor(this.soft())
          .id('import-md').enabled(!this.progress).onClick(() => { this.pick('markdown'); })
      }.height(56).width('100%')
      if (this.progress) {
        Row({space: 10}) {
          LoadingProgress().width(22).height(22).color(this.accent())
          Text(this.progress).fontSize(15).fontColor(this.ink()).layoutWeight(1)
          if (this.generating) {
            Button('取消').backgroundColor(this.soft()).fontColor(this.accent()).onClick(() => { this.cancel(); })
          }
        }.width('100%')
      } else if (this.message || this.notice) {
        Text(this.message || this.notice).fontColor(this.failed || !this.message ? this.red() : this.accent())
          .width('100%').fontSize(14).lineHeight(21).maxLines(4).textOverflow({overflow: TextOverflow.Ellipsis})
      }
      Scroll() {
        Column({space: 14}) {
          this.SourceCard()
          Text('本地题库 · ' + this.papers.length + ' 套').fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.ink())
          Text('仅当前账号和专业可见，不同步到学校。已有标准 Markdown 可点右上角直接导入，无需联网。')
            .fontSize(14).lineHeight(21).fontColor(this.sub())
          if (this.papers.length > 1 || this.query) {
            TextInput({placeholder: '搜索本地试卷', text: this.query}).fontColor(this.ink()).backgroundColor(this.card())
              .onChange((value: string) => { this.query = value; })
          }
          ForEach(this.papers.filter((p: BankSummary) => p.title.toLowerCase().includes(this.query.trim().toLowerCase())),
            (item: BankSummary) => { this.PaperCard(item) }, (item: BankSummary) => item.id + item.title)
        }.width('100%').padding({bottom: 24}).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.TopStart)
    }.width('100%').constraintSize({maxWidth: 760}).height('100%').padding({left: 16, right: 16})
  }
}
