import { manualPosition } from '../domain/TextIndex';
import { DropChoice } from './DropChoice';
import { sourceDraft } from '../domain/Preparation';
import { Workspace } from '../services/Workspace';
import { Source, Chunk, Note, Topic, Space, current, newNote, topicTitle } from '../domain/Types';
import { searchChunks, sourceOf, cite, references, deleteSource, CATEGORIES, archiveSource, sourceName,
  changeSourceLabel, missingPages } from '../domain/Library';
import { IMAGES, positionLabel } from '../domain/DocumentText';
import { SourceCorrection } from './SourceCorrection';
import { brief, dateKey, stamp, normalized } from '../domain/Common';
import { original, saveBytes, sha256, encode, saveText } from '../services/Files';
import { ReviewText } from '../pages/ReviewText';
import { Action, Field, Choice, ItemRow, Hint, LineText, SectionTitle, panel, pale, ink, accent } from './Controls';

@Component
export struct LibraryViews {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State view: string = '资料库';
  @State query: string = '';
  @State shown: number = 0;
  @State private listing: string = '文件';
  @State hits: Chunk[] = [];
  @State notes: Note[] = [];
  @State files: Source[] = [];
  @State due: number = 0;
  @State mode: string = '精确查找';
  private timer: number = -1;

  aboutToAppear(): void {
    const form = this.ws.router.form;
    this.shown = form?.shown || 0;
    this.query = form?.query || '';
    this.view = this.ws.router.detail || '资料库';
    this.listing = form?.listing || '文件';
    this.mode = form?.mode || '精确查找';
    this.ws.captureForm = () => ({query: this.query, shown: this.shown, listing: this.listing, mode: this.mode});
    this.due = this.ws.space.notes.filter((n: Note) => n.card && n.due <= dateKey()).length;
    this.refresh();
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) clearTimeout(this.timer);
  }

  private refresh(): void {
    const s = this.ws.space;
    const k = normalized(this.query);
    const search = (value: string): boolean => !k || normalized(value).includes(k);
    this.files = s.sources.filter((f: Source) => f.archived === (this.view === '已归档') && search(f.name + ' ' + f.tag)).reverse();
    this.notes = s.notes.filter((n: Note) => search(n.title + ' ' + n.body + ' ' + topicTitle(s, n.topic)))
      .sort((a: Note, b: Note) => b.changed - a.changed);
    this.hits = k && this.view === '资料库' ? searchChunks(s, k, '', this.shown + 5, this.mode === '混合查找') : [];
  }

  private search(text: string): void {
    this.query = text;
    this.shown = 0;
    this.listing = text.trim() && this.view === '资料库' ? '正文' : '文件';
    if (this.timer >= 0) clearTimeout(this.timer);
    this.timer = setTimeout(() => this.refresh(), 170);
  }

  private pageCount(): number {
    return this.view === '笔记' ? this.notes.length : this.listing === '正文' ? this.hits.length : this.files.length;
  }

  @Builder
  FileList() {
    if (!this.files.length && !this.hits.length && !this.query) {
      if (this.view === '已归档') {
        Hint({text: '归档和已替换的版本会保留在这里，原有引用仍然可以打开。', dark: this.dark})
      } else {
        Column({space: 16}) {
          Image($r('app.media.ic_book')).width(36).height(36).fillColor(accent(this.dark)).draggable(false)
          Text('把学习资料带到这里').fontSize(20).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
          LineText({text: '添加讲义、考试大纲或自己整理的文字，按关键词找到原文，关联到知识点或做成复习卡片。', dark: this.dark})
        }.padding(23).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
      }
    }
    ForEach((this.listing === '文件' ? this.files : []).slice(this.shown, this.shown + 4), (f: Source) => {
      ItemRow({title: f.name, dark: this.dark, subtitle: f.tag + ' · ' + f.kind.toUpperCase() + ' · v' + f.version +
        (f.warnings.length ? ' · ' + f.warnings.length + ' 处需检查' : ''), value: Math.ceil(f.size / 1024) + ' KiB',
        icon: $r('app.media.ic_book'), tag: 'source-' + f.id, onTap: () => this.ws.go('阅读资料', f.id)})
    }, (f: Source) => f.id)
    if (this.listing === '正文' && this.query && this.view === '资料库') {
      SectionTitle({title: '正文片段', dark: this.dark})
      ForEach(this.hits.slice(this.shown, this.shown + 4), (c: Chunk) => {
        ItemRow({title: brief(c.text.slice(manualPosition(c, this.query)), 110), dark: this.dark,
          subtitle: cite(this.ws.space, c.id), showIcon: false,
          onTap: () => this.ws.go('阅读资料', c.source, c.id, false, manualPosition(c, this.query))})
      }, (c: Chunk) => c.id + '/' + manualPosition(c, this.query))
    }
    if (this.query && !(this.listing === '正文' ? this.hits.length : this.files.length)) {
      Hint({text: '没有匹配的资料。可用空格分隔关键词检索正文。', dark: this.dark})
    }
  }

  @Builder
  NoteList() {
    if (!this.notes.length) {
      Hint({text: this.query ? '没有匹配的笔记。' : '从原文、答题解析或导师对话中记下要点，也可以直接新建。', dark: this.dark})
    }
    ForEach(this.notes.slice(this.shown, this.shown + 4), (n: Note) => {
      ItemRow({title: n.title, dark: this.dark, subtitle: topicTitle(this.ws.space, n.topic) + ' · ' + brief(n.body),
        value: n.card ? n.due <= this.ws.today ? '待复习' : '卡片' : '', icon: $r('app.media.ic_book'),
        onTap: () => this.ws.go('编辑笔记', n.id)})
    }, (n: Note) => n.id + n.changed)
  }

  build() {
    Column({space: 13}) {
      if (this.ws.hasSpace()) {
        DropChoice({title: '查看', tag: 'library-section', labels: ['资料库', '笔记', '已归档'],
          selected: ['资料库', '笔记', '已归档'].indexOf(this.view), dark: this.dark, choose: (i: number) => {
            this.view = ['资料库', '笔记', '已归档'][i]; this.shown = 0; this.query = '';
            this.listing = '文件'; this.ws.remember(this.view); this.refresh();
          }})
        if (this.view === '资料库') {
          Row({space: 10}) {
            Action({label: '添加资料', dark: this.dark, onTap: () => this.ws.go('添加资料')}).layoutWeight(1)
            Action({label: '向量检索', tag: 'library-vectors', kind: 'soft', dark: this.dark,
              onTap: () => this.ws.go('查找依据', '', this.query)}).layoutWeight(1)
          }.width('100%')
        } else if (this.view === '笔记') {
          Row({space: 10}) {
            Action({label: '写笔记', dark: this.dark, onTap: () => this.ws.go('编辑笔记')}).layoutWeight(1)
            Action({label: this.due ? '到期卡片 · ' + this.due : '复习卡片', kind: 'soft', dark: this.dark,
              onTap: () => this.ws.go('复习卡片')}).layoutWeight(1)
          }.width('100%')
        }
        Field({hint: this.view === '资料库' ? '搜索名称、分类或正文关键词' : this.view === '笔记' ?
          '搜索笔记或知识点' : '搜索历史文件名', value: this.query, dark: this.dark, edit: (v: string) => this.search(v)})
        if (this.view === '资料库' && this.query.trim()) {
          DropChoice({title: '范围', labels: ['文件名与分类', '正文 · 精确', '正文 · 混合'],
            selected: this.listing === '文件' ? 0 : this.mode === '精确查找' ? 1 : 2, dark: this.dark, choose: (i: number) => {
              this.listing = i ? '正文' : '文件'; this.mode = i === 2 ? '混合查找' : '精确查找'; this.shown = 0; this.refresh();
            }})
        }
        if (this.view === '笔记') { this.NoteList() } else { this.FileList() }
        if (this.shown || this.pageCount() > 4) {
          Row({space: 10}) {
            Action({label: '上一页', disabled: !this.shown, kind: 'soft', dark: this.dark,
              onTap: () => { this.shown -= 4; this.refresh(); this.ws.jump(); }}).layoutWeight(1)
            Text(String(this.shown / 4 + 1)).fontColor(ink(this.dark))
            Action({label: '下一页', disabled: this.pageCount() <= this.shown + 4, kind: 'soft', dark: this.dark,
              onTap: () => { this.shown += 4; this.refresh(); this.ws.jump(); }}).layoutWeight(1)
          }.width('100%')
        }
        if (this.view === '资料库' && !this.query.trim()) {
          Action({label: '向 AI 导师提问', kind: 'text', dark: this.dark, onTap: () => this.ws.go('导师会话')})
        }
      } else {
        this.FileList()
        Action({label: '添加第一份资料', dark: this.dark, onTap: () => this.ws.go('添加资料')})
        Action({label: '新建学习目标', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('新建目标')})
      }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}

@Component
export struct SourceReader {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State file: Source | undefined = undefined;
  @State results: Chunk[] = [];
  @State cursor: number = 0;
  @State private readerTab: string = '阅读';
  @State private targetIndex: number = 0;
  @State private makePrimary: boolean = true;
  @State query: string = '';
  @State managing: boolean = false;
  @State numberText: string = '';
  @State usageCount: number = 0;
  @State showWarnings: boolean = false;
  @State pageStart: number = 0;
  @State private currentOffset: number = 0;
  @State private matchedQuery: string = '';
  private all: Chunk[] = [];
  @State labeling: boolean = false;
  @State draftName: string = '';
  @State draftTag: string = '';
  @State correcting: boolean = false;
  @State editPage: number = 1;
  @State editPiece: string = '';
  @State draftText: string = '';
  @State failedLink: boolean = false;
  @State missing: number[] = [];
  @State verified: string = '';
  private initial: string = '';

  private edit(page: number, piece?: Chunk): void {
    this.editPage = page;
    this.editPiece = piece?.id || '';
    this.initial = piece?.text || '';
    this.draftText = this.initial;
    this.correcting = true;
    this.ws.jump();
  }

  private leaveEdit(): void {
    if (this.draftText !== this.initial) this.ws.confirmLeave(() => { this.correcting = false; });
    else this.correcting = false;
  }

  private async verify(f: Source, c: Chunk): Promise<void> {
    this.verified = '';
    await this.ws.run('正在核对原件与片段', async () => {
      await original(f);
      const hash = await sha256(encode(c.text).buffer as ArrayBuffer);
      this.verified = (c.hash ? c.hash === hash ? '片段指纹与索引一致' : '片段指纹与索引不一致，请核对原件' :
        '旧版资料未记录片段指纹') + '\n原件已通过校验 · ' + stamp(f.created) + ' 索引\n片段 SHA-256  ' + hash;
    });
  }

  private label(f: Source): void {
    this.draftName = f.name.replace(/\.[^.]+$/, '');
    this.draftTag = f.tag;
    this.labeling = true;
  }

  private applyLabel(f: Source): void {
    if (this.ws.commit((s: Space) => changeSourceLabel(s, f.id, this.draftName, this.draftTag), '名称和分类已更新，原文与引用保持不变。')) {
      this.file = sourceOf(this.ws.space, f.id);
      this.labeling = false;
    }
  }

  aboutToAppear(): void {
    try {
      const id = this.ws.router.id;
      this.file = sourceOf(this.ws.space, id);
      this.missing = missingPages(this.file);
      this.ws.hasEdits = () => this.labeling || (this.correcting && this.initial !== this.draftText);
      this.ws.backHandler = () => {
        if (this.correcting) { this.leaveEdit(); return true; }
        if (this.labeling) { this.labeling = false; return true; }
        if (this.readerTab !== '阅读') { this.tab('阅读'); return true; }
        return false;
      };
      this.usageCount = references(this.ws.space, id);
      this.all = searchChunks(this.ws.space, '', id, 5000);
      this.results = this.all;
      const index = this.results.findIndex((c: Chunk) => c.id === this.ws.router.detail);
      this.failedLink = !!this.ws.router.detail && index < 0;
      this.cursor = Math.max(0, index);
      if (index >= 0) this.currentOffset = this.ws.router.anchor || 0;
      this.pageStart = Math.floor(this.cursor / 3) * 3;
    } catch (e) { this.ws.fail(e as Error); }
  }

  private async exportFile(f: Source): Promise<void> {
    await this.ws.run('正在校验本地原件', async () => {
      if (await saveBytes(sourceName(f.name, f.kind), await original(f))) this.ws.toast('已导出资料原件');
    });
  }

  private async exportText(f: Source): Promise<void> {
    await this.ws.run('正在整理文字稿', async () => {
      const value = this.all.map((c: Chunk) => '## ' + positionLabel(f.kind, c.page) +
        (c.revised ? ' · 人工校订' : '') + '\n\n' + c.text).join('\n\n');
      if (await saveText(f.name + '.v' + f.version + '.md', value)) this.ws.toast('已导出文字稿');
    });
  }

  private remove(f: Source): void {
    this.getUIContext().showAlertDialog({title: '删除「' + f.name + '」？',
      message: '本空间将移除此版本的原件和检索片段。此操作无法撤销。',
      primaryButton: {value: '保留', action: () => {}},
      secondaryButton: {value: '删除', action: () => {
        if (this.ws.commit((s: Space) => deleteSource(s, f.id))) {
          this.ws.go('资料');
          try { this.ws.cleanup(); } catch (_) {}
        }
      }}});
  }

  private move(to: number): void {
    if (to < 0 || to >= this.results.length) return;
    this.cursor = to;
    this.verified = '';
    const c = this.results[to];
    this.currentOffset = this.matchedQuery ? manualPosition(c, this.matchedQuery) :
      (this.ws.router.detail === c.id ? this.ws.router.anchor || 0 : 0);
    this.ws.remember(c.id, this.currentOffset);
    this.pageStart = Math.floor(to / 3) * 3;
    this.ws.jump();
  }

  private find(f: Source): void {
    this.verified = '';
    this.matchedQuery = this.query.trim();
    this.results = searchChunks(this.ws.space, this.matchedQuery, f.id, 5000);
    this.cursor = 0;
    if (this.results.length) {
      this.currentOffset = manualPosition(this.results[0], this.matchedQuery);
      this.ws.remember(this.results[0].id, this.currentOffset);
    }
    this.pageStart = 0;
    this.ws.jump();
  }

  private location(f: Source): void {
    const n = Number(this.numberText);
    const i = this.all.findIndex((c: Chunk) => n === c.page);
    if (i < 0) { this.ws.toast('该位置没有可用文字。'); return; }
    this.query = '';
    this.matchedQuery = '';
    this.results = this.all;
    this.move(i); this.tab('阅读');
  }

  @Builder
  Manage(f: Source) {
    LineText({text: stamp(f.created) + ' · ' + (f.acquired || '本机资料') + ' · ' + f.tag + ' · ' + this.usageCount + ' 处引用\nSHA-256  ' + f.digest,
      dark: this.dark})
    if (f.warnings.length) {
      Hint({text: (this.showWarnings ? f.warnings : f.warnings.slice(0, 6)).join('\n'), dark: this.dark, warning: true})
      if (f.warnings.length > 6) {
        Action({label: this.showWarnings ? '收起页码' : '查看所有异常页', kind: 'text', dark: this.dark,
          onTap: () => { this.showWarnings = !this.showWarnings; }})
      }
    }
    if (this.labeling) {
      Field({title: '资料名称（不含扩展名）', max: 150, value: this.draftName, dark: this.dark,
        edit: (v: string) => { this.draftName = v; }})
      DropChoice({title: '分类', labels: CATEGORIES, selected: CATEGORIES.indexOf(this.draftTag),
        dark: this.dark, choose: (i: number) => { this.draftTag = CATEGORIES[i]; }})
      Row({space: 8}) {
        Action({label: '取消', kind: 'neutral', dark: this.dark, onTap: () => { this.labeling = false; }}).layoutWeight(1)
        Action({label: '保存', dark: this.dark, onTap: () => this.applyLabel(f)}).layoutWeight(1)
      }.width('100%')
    } else {
      Action({label: '更改名称和分类', kind: 'neutral', dark: this.dark, onTap: () => this.label(f)})
    }
    if (!this.labeling) {
      Action({label: '导出原件', dark: this.dark, onTap: () => { this.exportFile(f); }})
      if (this.all.length) {
        Action({label: '导出当前文字稿', kind: 'soft', dark: this.dark, onTap: () => { this.exportText(f); }})
      }
      if (!f.archived) {
        Action({label: '替换为新版本', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('添加资料', f.id)})
      }
      Action({label: f.archived ? '恢复到资料库' : '归档并保留引用', dark: this.dark, kind: 'neutral', onTap: () => {
        if (this.ws.commit((s: Space) => archiveSource(s, f.id, !f.archived))) this.ws.go('资料');
      }})
      if (!this.usageCount) {
        Action({label: '删除此版本', kind: 'danger', dark: this.dark, onTap: () => this.remove(f)})
      } else {
        LineText({text: '这个版本仍被学习记录或计划引用。归档后仍可从引用打开。', dark: this.dark})
      }
    }
  }

  @Builder
  Passage(c: Chunk, f: Source) {
    Column({space: 14}) {
      LineText({text: cite(this.ws.space, c.id), dark: this.dark, tone: 'accent'})
      if (c.section && !c.text.startsWith('#')) {
        LineText({text: /^第\s*\d+\s*(段|页|节|张幻灯片|条字幕)$/.test(c.section) ?
          '原文小标题 · ' + c.section : c.section, dark: this.dark, tone: 'ink', scaleVp: 18})
      }
      if (this.currentOffset > 0) {
        Column({space: 8}) {
          LineText({text: '引用位置 · 第 ' + (this.currentOffset + 1) + ' 字起', tone: 'accent', dark: this.dark})
          LineText({text: brief(c.text.slice(this.currentOffset), 520), tone: 'ink', dark: this.dark, scaleVp: 16})
        }.width('100%').padding(15).backgroundColor(pale(this.dark)).borderRadius(16)
        LineText({text: '完整段落', dark: this.dark, tone: 'accent'})
      }
      ReviewText({content: c.text, textSize: 17, dark: this.dark})
      Row({space: 12}) {
        Action({label: '核对指纹', dark: this.dark, kind: 'text', compact: true, onTap: () => { this.verify(f, c); }})
        if (!f.archived || IMAGES.includes(f.kind) || f.kind === 'pdf') {
          Action({label: f.archived ? '查看原页' : IMAGES.includes(f.kind) || f.kind === 'pdf' ? '对照原件校订' : '校订文字',
            dark: this.dark, kind: 'text', compact: true, onTap: () => this.edit(c.page, c)})
        }
      }.width('100%').justifyContent(FlexAlign.SpaceBetween)
      if (this.verified) {
        LineText({text: this.verified, dark: this.dark, tone: this.verified.includes('不一致') ? 'warn' : 'accent'})
      }
      Row({space: 10}) {
        Action({label: '摘录为笔记', kind: 'soft', dark: this.dark, onTap: () => {
          const t = current(this.ws.space).topics.find((p: Topic) => p.source === c.id);
          const n = newNote(t?.id || '', c.id);
          const start = this.currentOffset;
          if (start) n.sourceOffset = start;
          n.body = c.text.slice(start);
          n.title = c.section || brief(n.body, 32);
          this.ws.pendingNote = n;
          this.ws.go('编辑笔记');
        }}).layoutWeight(1)
        Action({label: '问 AI 导师', kind: 'neutral', dark: this.dark, onTap: () => {
          const t = current(this.ws.space).topics.find((p: Topic) => p.source === c.id);
          this.ws.tutor('依据资料', t?.id || '', c.id, '', '', this.currentOffset);
        }}).layoutWeight(1)
      }.width('100%')
    }.padding(18).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
    Row({space: 8}) {
      Action({label: '上一段', kind: 'soft', disabled: !this.cursor, dark: this.dark, onTap: () => this.move(this.cursor - 1)}).layoutWeight(1)
      Text((this.cursor + 1) + ' / ' + this.results.length).fontSize(14).fontColor(ink(this.dark))
      Action({label: '下一段', kind: 'soft', disabled: this.cursor + 1 >= this.results.length, dark: this.dark,
        onTap: () => this.move(this.cursor + 1)}).layoutWeight(1)
    }.width('100%')
  }

  private tab(label: string): void {
    this.readerTab = label;
    this.managing = label === '管理';
    this.labeling = false;
    this.ws.jump();
  }

  private selectTab(label: string): void {
    if (this.labeling) this.ws.confirmLeave(() => this.tab(label));
    else this.tab(label);
  }

  private link(c: Chunk): void {
    try {
      const t = current(this.ws.space).topics[this.targetIndex];
      this.ws.pendingVersion = sourceDraft(this.ws.space, t.id, c.id, this.makePrimary,
        this.currentOffset || -1);
      this.ws.go('调整目标', 'map');
    } catch (e) { this.ws.fail(e as Error); }
  }

  @Builder
  PlanFrom(f: Source, c: Chunk) {
    LineText({text: cite(this.ws.space, c.id) + (this.currentOffset ? ' · 第 ' + (this.currentOffset + 1) + ' 字起' : '') +
      ' · ' + brief(c.text.slice(this.currentOffset), 125), dark: this.dark})
    ItemRow({title: '按章节加入计划', subtitle: '选择这份资料里的章节，在本机整理成知识点',
      icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.ws.go('调整目标', 'chapters', f.id)})
    ItemRow({title: '用本段做 AI 规划', subtitle: '可再选其他原文，确认后发送', icon: $r('app.media.ic_plan'),
      dark: this.dark, onTap: () => this.ws.go('AI 规划', '', c.id, false, this.currentOffset)})
    if (current(this.ws.space).topics.length) {
      SectionTitle({title: '关联已有知识点', dark: this.dark})
      DropChoice({title: '知识点', labels: current(this.ws.space).topics.map((t: Topic) => t.title),
        selected: this.targetIndex, dark: this.dark, choose: (i: number) => { this.targetIndex = i; }})
      DropChoice({title: '用途', labels: ['作为主讲义', '加入补充阅读'], selected: this.makePrimary ? 0 : 1,
        dark: this.dark, choose: (i: number) => { this.makePrimary = i === 0; }})
      LineText({text: '先预览再确认。原有讲义和历史引用会保留。', dark: this.dark})
      Action({label: '预览关联', tag: 'source-link', dark: this.dark, onTap: () => this.link(c)})
    }
  }

  @Builder
  Read(f: Source) {
    SectionTitle({title: f.name + ' · v' + f.version, dark: this.dark})
    DropChoice({title: '查看', tag: 'reader-pane', labels: ['阅读', '定位原文', '用于计划', '管理'],
      selected: ['阅读', '定位原文', '用于计划', '管理'].indexOf(this.readerTab), dark: this.dark,
      choose: (i: number) => this.selectTab(['阅读', '定位原文', '用于计划', '管理'][i])})
    if (f.archived || f.warnings.length) {
      Hint({text: (f.archived ? '这是已归档的历史版本。' : '') + (f.warnings.length ?
        '资料有 ' + f.warnings.length + ' 处需核对，可在管理中查看。' : ''), dark: this.dark, warning: true})
    }
    if (!this.labeling && (this.readerTab === '管理' || !this.all.length && !this.managing) && this.missing.length && (!f.archived || IMAGES.includes(f.kind) || f.kind === 'pdf')) {
      LineText({text: f.archived ? '查看缺失文字的原件' : IMAGES.includes(f.kind) || f.kind === 'pdf' ?
        '选择缺页，可查看原件、本机识别或手动录入。' : '选择缺失位置，手动补充文字。', dark: this.dark})
      DropChoice({title: '缺失位置', tag: 'source-missing', dark: this.dark, selected: -1,
        labels: this.missing.map((page: number) => positionLabel(f.kind, page)), choose: (i: number) => this.edit(this.missing[i])})
    }
    if (this.managing) { this.Manage(f) }
    else if (this.failedLink) {
      Hint({text: '没有找到引用的原文片段。', dark: this.dark, warning: true})
      Action({label: '从头阅读本版本', dark: this.dark, onTap: () => { this.failedLink = false; this.move(0); }})
    }
    else if (this.all.length) {
      if (this.readerTab === '用于计划') {
        if (f.archived || !this.results.length) { Hint({text: '请在当前版本中选一段可用文字。', dark: this.dark}) }
        else { this.PlanFrom(f, this.results[this.cursor]) }
      } else if (this.readerTab === '阅读' && this.results.length) {
        this.Passage(this.results[this.cursor], f)
        if (!f.archived) {
          Action({label: '用于学习计划', kind: 'soft', tag: 'source-plan', dark: this.dark, onTap: () => this.tab('用于计划')})
        }
      }
      else if (!this.results.length) { Hint({text: '没有匹配片段，请更换关键词或清空后查找。', dark: this.dark}) }
      if (this.readerTab === '定位原文') {
      Row({space: 10}) {
        Field({hint: '在本文内搜索', value: this.query, dark: this.dark, edit: (v: string) => { this.query = v; }}).layoutWeight(1)
        Action({label: '查找', compact: true, kind: 'soft', dark: this.dark, onTap: () => this.find(f)})
      }.width('100%')
      Row({space: 10}) {
        Field({hint: f.kind === 'pdf' ? '输入页码' : f.kind === 'pptx' ? '幻灯片序号' : f.kind === 'epub' ?
          '章节序号' : '输入段落序号', value: this.numberText, dark: this.dark, numeric: true,
          max: 5, edit: (v: string) => { this.numberText = v; }}).layoutWeight(1)
        Action({label: '跳转', compact: true, kind: 'soft', dark: this.dark, onTap: () => this.location(f)})
      }.width('100%')
      ForEach(this.results.slice(this.pageStart, this.pageStart + 3), (piece: Chunk, i: number) => {
        ItemRow({title: brief(piece.text.slice(manualPosition(piece, this.matchedQuery)).replace(/^#+\s*/, '')), subtitle: positionLabel(f.kind, piece.page),
          dark: this.dark, showIcon: false, value: i + this.pageStart === this.cursor ? '正在读' : '',
          onTap: () => { this.move(i + this.pageStart); this.tab('阅读'); }})
      }, (piece: Chunk, i: number) => piece.id + '/' + i + '/' + manualPosition(piece, this.matchedQuery))
      if (this.results.length > 3) {
        Row({space: 8}) {
          Action({label: '上三段', kind: 'neutral', dark: this.dark, disabled: this.pageStart < 3,
            onTap: () => this.move(this.pageStart - 3)}).layoutWeight(1)
          Action({label: '下三段', kind: 'neutral', dark: this.dark, disabled: this.pageStart + 3 >= this.results.length,
            onTap: () => this.move(this.pageStart + 3)}).layoutWeight(1)
        }.width('100%')
      }
      }
    } else {
      LineText({text: '原件已保留。补充正文后就可以检索和引用。', dark: this.dark})
      Action({label: '导出原件', dark: this.dark, onTap: () => { this.exportFile(f); }})
    }
  }

  build() {
    Column({space: 13}) {
      if (this.file && this.correcting) {
        SourceCorrection({ws: this.ws, dark: this.dark, sourceId: this.file.id, page: this.editPage,
          piece: this.editPiece, body: $draftText, onClose: () => this.leaveEdit()})
      }
      else if (this.file) { this.Read(this.file) }
      else { Hint({text: '找不到对应的资料版本。', dark: this.dark, warning: true}) }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
