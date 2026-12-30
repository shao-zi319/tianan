import { PdfText } from '../services/PdfText';
import { Workspace } from '../services/Workspace';
import { PreparedSource, prepareSource, loadBytes, selectFiles, encode, storeBlob, MIB } from '../services/Files';
import { addSource, sourceOf, CATEGORIES } from '../domain/Library';
import { Space, Source, newSpace, newGoal } from '../domain/Types';
import { brief, messageOf, requireThat } from '../domain/Common';
import { Action, Field, Choice, Hint, LineText, SectionTitle, panel } from './Controls';

@Component
export struct SourceImport {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State pasted: string = '';
  @State filename: string = '';
  @State tagName: string = '教材';
  @State mode: string = '本机文件';
  @State target: string = '';
  @State files: PreparedSource[] = [];
  @State errors: string[] = [];
  @State needPdf: boolean = false;
  private pdf: PdfText = new PdfText();

  private async extractPdf(data: ArrayBuffer): Promise<string[]> {
    this.needPdf = true;
    return this.pdf.extract(data);
  }

  aboutToAppear(): void {
    this.ws.hasEdits = () => !!this.pasted.trim() || !!this.filename.trim();
    if (this.ws.router.id) this.tagName = sourceOf(this.ws.space, this.ws.router.id).tag;
  }

  private async pick(): Promise<void> {
    this.errors = [];
    this.files = [];
    await this.ws.run('正在本机解析资料', async () => {
      const rows: PreparedSource[] = [];
      const issues: string[] = [];
      if (this.mode === '粘贴文字') {
        requireThat(!!this.pasted.trim(), '请填写正文。');
        const name = (this.filename.trim() || '我的学习资料').replace(/\.md$/i, '') + '.md';
        rows.push(await prepareSource(name, encode(this.pasted.trim()).buffer as ArrayBuffer));
      } else {
        const paths = await selectFiles('学习资料|.txt,.md,.pdf,.docx,.csv,.json', this.ws.router.id ? 1 : 6);
        let size = 0;
        for (const path of paths) {
          try {
            const data = await loadBytes(path.uri, 16 * MIB);
            requireThat(size + data.byteLength <= 32 * MIB, '单批最多 32 MiB，请分批添加。');
            const row = await prepareSource(path.name, data, (bytes: ArrayBuffer) => this.extractPdf(bytes));
            size += data.byteLength;
            rows.push(row);
          } catch (e) { issues.push(path.name + ' · ' + messageOf(e as Error)); }
        }
      }
      const known = new Set<string>(this.ws.space.sources.filter((s: Source) => !s.archived).map((s: Source) => s.digest));
      this.files = rows.filter((r: PreparedSource) => {
        if (known.has(r.draft.source.digest)) {
          issues.push(r.draft.source.name + ' · 内容重复，已跳过');
          return false;
        }
        known.add(r.draft.source.digest);
        return true;
      });
      this.errors = issues;
      if (this.files.length && !this.ws.hasSpace()) this.target = this.files[0].draft.source.name.replace(/\.[a-z]+$/i, '').slice(0, 80);
    });
    this.needPdf = false;
    this.pdf.ready = false;
    if (this.errors.length || this.files.length) this.ws.jump();
  }

  private async accept(): Promise<void> {
    if (!this.files.length || this.ws.working) return;
    if (!this.ws.hasSpace() && !this.target.trim()) { this.ws.toast('请填写学习目标名称。'); return; }
    let ok = false;
    await this.ws.run('正在保存原件和检索片段', async () => {
      for (const f of this.files) {
        await storeBlob(f.draft.source.digest, f.bytes);
        f.draft.source.tag = this.tagName;
      }
      ok = true;
    });
    if (!ok) return;
    const replace = this.ws.router.id;
    const save = (s: Space): void => {
      this.files.forEach((f: PreparedSource) => addSource(s, f.draft, replace));
    };
    const id = this.files[0].draft.source.id;
    if (this.ws.hasSpace()) {
      if (!this.ws.commit(save)) return;
    } else {
      const draft = newSpace(newGoal(this.target.trim()));
      try { save(draft); } catch (e) { this.ws.fail(e as Error); return; }
      if (!this.ws.create(draft, '资料')) return;
    }
    this.ws.go('资料');
    if (this.files.length === 1) this.ws.go('阅读资料', id);
    this.ws.toast(replace ? '已保存新版本，旧引用保留原文。' : '已在本机保存 ' + this.files.length + ' 份资料。');
  }

  @Builder
  Preview(f: PreparedSource) {
    Column({space: 9}) {
      LineText({text: f.draft.source.name, dark: this.dark, tone: 'ink', scaleVp: 17})
      LineText({text: f.draft.source.kind.toUpperCase() + ' · ' + Math.ceil(f.bytes.byteLength / 1024) + ' KiB · ' +
        f.draft.chunks.length + ' 个片段', dark: this.dark, tone: 'accent'})
      if (f.draft.source.warnings.length) {
        Hint({text: f.draft.source.warnings.slice(0, 5).join('\n') + (f.draft.source.warnings.length > 5 ?
          '\n共 ' + f.draft.source.warnings.length + ' 页未提取' : ''), warning: true, dark: this.dark})
      }
      if (f.draft.chunks.length) {
        LineText({text: brief(f.draft.chunks[0].text, 220), dark: this.dark})
      } else {
        LineText({text: '可保留原件，暂时无法检索或引用。', dark: this.dark, tone: 'warn'})
      }
      Action({label: '移除此项', kind: 'text', compact: true, dark: this.dark, onTap: () => {
        this.files = this.files.filter((item: PreparedSource) => item.draft.source.id !== f.draft.source.id);
      }})
    }.padding(18).width('100%').alignItems(HorizontalAlign.Start).borderRadius(18).backgroundColor(panel(this.dark))
  }

  build() {
    Column({space: 13}) {
      if (this.needPdf) {
        Web({src: $rawfile('pdf-text.html'), controller: this.pdf.controller})
          .width(1).height(1).opacity(0).focusable(false).hitTestBehavior(HitTestMode.None)
          .blockNetwork(true).domStorageAccess(false).fileAccess(false)
          .onPageEnd(() => { this.pdf.ready = true; })
      }
      if (this.ws.router.id) {
        Hint({text: '替换「' + sourceOf(this.ws.space, this.ws.router.id).name + '」。原版本将归档，历史引用保持不变。', dark: this.dark})
      }
      if (this.errors.length) {
        Hint({text: this.errors.join('\n'), warning: true, dark: this.dark})
      }
      if (this.files.length) {
        SectionTitle({title: '确认导入 · ' + this.files.length + ' 份', dark: this.dark})
        if (!this.ws.hasSpace()) {
          Field({title: '新学习空间', hint: '填写目标名称', max: 80, value: this.target, dark: this.dark,
            edit: (v: string) => { this.target = v; }})
        }
        LineText({text: '资料分类', dark: this.dark})
        Choice({options: CATEGORIES, selected: this.tagName,
          dark: this.dark, select: (v: string) => { this.tagName = v; }})
        ForEach(this.files, (file: PreparedSource) => { this.Preview(file) }, (f: PreparedSource) => f.draft.source.id)
        Action({label: '确认保存到本机', dark: this.dark, onTap: () => { this.accept(); }})
        Action({label: '重新选择', dark: this.dark, kind: 'neutral', onTap: () => { this.files = []; this.errors = []; }})
      } else {
        Choice({options: ['本机文件', '粘贴文字'], selected: this.mode, dark: this.dark,
          select: (v: string) => { this.mode = v; this.errors = []; }})
        if (this.mode === '本机文件') {
          SectionTitle({title: '从设备添加资料', dark: this.dark})
          LineText({text: '支持 TXT、Markdown、PDF、DOCX、CSV 和 JSON。每份至多 16 MiB，单批最多 6 份、32 MiB。', dark: this.dark})
          LineText({text: 'PDF 最多 500 页，仅在本机提取文字层。扫描件不会自动识别。文本请保存为 UTF-8。', dark: this.dark})
        } else {
          Field({title: '资料名', hint: '例如 第一章 · 数据处理', max: 140, value: this.filename,
            dark: this.dark, edit: (v: string) => { this.filename = v; }})
          Field({title: '正文', hint: '可用 Markdown 标题和空行区分章节与段落', lines: 9, max: 60000, value: this.pasted,
            dark: this.dark, edit: (v: string) => { this.pasted = v; }})
        }
        Action({label: this.mode === '本机文件' ? '选择本机文件' : '预览分段', dark: this.dark, onTap: () => { this.pick(); }})
        Hint({text: '请使用你有权处理的资料。解析和检索都在本机完成。导入资料不会向模型发送任何内容。', dark: this.dark})
        Action({label: '要直接刷题？导入题库', kind: 'text', dark: this.dark, onTap: () => this.ws.go('导入题库')})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
