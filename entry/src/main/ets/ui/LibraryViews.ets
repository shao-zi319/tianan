import { Workspace } from '../services/Workspace';
import { Source, Chunk, Note, Topic, Space, current, newNote, topicTitle } from '../domain/Types';
import { searchChunks, sourceOf, chunkOf, cite, references, deleteSource, CATEGORIES, archiveSource, sourceName, changeSourceLabel } from '../domain/Library';
import { brief, dateKey, stamp, normalized } from '../domain/Common';
import { original, saveBytes } from '../services/Files';
import { ReviewText } from '../pages/ReviewText';
import { Action, Field, Choice, ItemRow, Hint, LineText, SectionTitle, panel, ink, accent } from './Controls';

@Component
export struct LibraryViews {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State view: string = '资料库';
  @State query: string = '';
  @State shown: number = 18;
  @State hits: Chunk[] = [];
  @State notes: Note[] = [];
  @State files: Source[] = [];
  @State due: number = 0;
  private timer: number = -1;

  aboutToAppear(): void {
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
    this.hits = k && this.view === '资料库' ? searchChunks(s, k, '', this.shown + 1) : [];
  }

  private search(text: string): void {
    this.query = text;
    this.shown = 18;
    if (this.timer >= 0) clearTimeout(this.timer);
    this.timer = setTimeout(() => this.refresh(), 170);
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
    ForEach(this.files.slice(0, this.shown), (f: Source) => {
      ItemRow({title: f.name, dark: this.dark, subtitle: f.tag + ' · ' + f.kind.toUpperCase() + ' · v' + f.version +
        (f.warnings.length ? ' · ' + f.warnings.length + ' 页需检查' : ''), value: Math.ceil(f.size / 1024) + ' KiB',
        icon: $r('app.media.ic_book'), tag: 'source-' + f.id, onTap: () => this.ws.go('阅读资料', f.id)})
    }, (f: Source) => f.id)
    if (this.query && this.view === '资料库') {
      SectionTitle({title: '正文片段', dark: this.dark})
      ForEach(this.hits.slice(0, this.shown), (c: Chunk) => {
        ItemRow({title: brief(c.text, 110), dark: this.dark, subtitle: cite(this.ws.space, c.id), showIcon: false,
          onTap: () => this.ws.go('阅读资料', c.source, c.id)})
      }, (c: Chunk) => c.id)
    }
    if (this.query && !this.hits.length && !this.files.length) {
      Hint({text: '没有匹配的资料。可用空格分隔关键词检索正文。', dark: this.dark})
    }
  }

  @Builder
  NoteList() {
    if (!this.notes.length) {
      Hint({text: this.query ? '没有匹配的笔记。' : '从原文、答题解析或导师对话中记下要点，也可以直接新建。', dark: this.dark})
    }
    ForEach(this.notes.slice(0, this.shown), (n: Note) => {
      ItemRow({title: n.title, dark: this.dark, subtitle: topicTitle(this.ws.space, n.topic) + ' · ' + brief(n.body),
        value: n.card ? n.due <= this.ws.today ? '待复习' : '卡片' : '', icon: $r('app.media.ic_book'),
        onTap: () => this.ws.go('编辑笔记', n.id)})
    }, (n: Note) => n.id + n.changed)
  }

  build() {
    Column({space: 13}) {
      if (this.ws.hasSpace()) {
        Row({space: 10}) {
          Action({label: '添加资料', dark: this.dark, onTap: () => this.ws.go('添加资料')}).layoutWeight(1)
          Action({label: '写笔记', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('编辑笔记')}).layoutWeight(1)
        }.width('100%')
        ItemRow({title: '复习卡片', subtitle: this.due ? '先回想，再翻开答案' : '把笔记设为卡片，按间隔复习',
          value: this.due ? this.due + ' 张到期' : '', dark: this.dark, icon: $r('app.media.ic_clock'),
          onTap: () => this.ws.go('复习卡片')})
        ItemRow({title: 'AI 导师', subtitle: '围绕知识点或指定原文提问', dark: this.dark, icon: $r('app.media.ic_review'),
          onTap: () => this.ws.go('导师会话')})
        Choice({options: ['资料库', '笔记', '已归档'], selected: this.view, dark: this.dark, select: (v: string) => {
          this.view = v; this.shown = 18; this.refresh();
        }})
        Field({hint: this.view === '资料库' ? '搜索名称、分类或正文关键词' : this.view === '笔记' ?
          '搜索笔记或知识点' : '搜索历史文件名', value: this.query, dark: this.dark, edit: (v: string) => this.search(v)})
        if (this.view === '笔记') { this.NoteList() } else { this.FileList() }
        if ((this.view === '笔记' ? this.notes.length : Math.max(this.files.length, this.hits.length)) > this.shown) {
          Action({label: '加载更多', kind: 'soft', dark: this.dark, onTap: () => { this.shown += 18; this.refresh(); }})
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
  @State query: string = '';
  @State managing: boolean = false;
  @State numberText: string = '';
  @State usageCount: number = 0;
  @State showWarnings: boolean = false;
  @State pageStart: number = 0;
  private all: Chunk[] = [];
  @State labeling: boolean = false;
  @State draftName: string = '';
  @State draftTag: string = '';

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
      this.ws.hasEdits = () => this.labeling;
      this.ws.backHandler = () => {
        if (this.labeling) { this.labeling = false; return true; }
        if (this.managing) { this.managing = false; return true; }
        return false;
      };
      this.usageCount = references(this.ws.space, id);
      this.all = searchChunks(this.ws.space, '', id, 5000);
      this.results = this.all;
      this.cursor = Math.max(0, this.results.findIndex((c: Chunk) => c.id === this.ws.router.detail));
      this.pageStart = Math.floor(this.cursor / 10) * 10;
    } catch (e) { this.ws.fail(e as Error); }
  }

  private async exportFile(f: Source): Promise<void> {
    await this.ws.run('正在校验本地原件', async () => {
      if (await saveBytes(sourceName(f.name, f.kind), await original(f))) this.ws.toast('已导出资料原件');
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
    this.ws.remember(this.results[to].id);
    this.pageStart = Math.floor(to / 10) * 10;
    this.ws.jump();
  }

  private find(f: Source): void {
    this.results = searchChunks(this.ws.space, this.query, f.id, 5000);
    this.cursor = 0;
    if (this.results.length) this.ws.remember(this.results[0].id);
    this.pageStart = 0;
    this.ws.jump();
  }

  private location(f: Source): void {
    const n = Number(this.numberText);
    const i = this.all.findIndex((c: Chunk) => n === c.page);
    if (i < 0) { this.ws.toast('该位置没有可用文字。'); return; }
    this.query = '';
    this.results = this.all;
    this.move(i);
  }

  @Builder
  Manage(f: Source) {
    LineText({text: stamp(f.created) + ' · ' + f.tag + ' · ' + this.usageCount + ' 处引用\nSHA-256  ' + f.digest,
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
      Choice({options: CATEGORIES, selected: this.draftTag, dark: this.dark, select: (v: string) => { this.draftTag = v; }})
      Row({space: 8}) {
        Action({label: '取消', kind: 'neutral', dark: this.dark, onTap: () => { this.labeling = false; }}).layoutWeight(1)
        Action({label: '保存', dark: this.dark, onTap: () => this.applyLabel(f)}).layoutWeight(1)
      }.width('100%')
    } else {
      Action({label: '更改名称和分类', kind: 'neutral', dark: this.dark, onTap: () => this.label(f)})
    }
    Action({label: '导出原件', dark: this.dark, onTap: () => { this.exportFile(f); }})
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

  @Builder
  Passage(c: Chunk) {
    Column({space: 14}) {
      LineText({text: cite(this.ws.space, c.id), dark: this.dark, tone: 'accent'})
      if (c.section && !c.text.startsWith('#')) {
        LineText({text: c.section, dark: this.dark, tone: 'ink', scaleVp: 18})
      }
      ReviewText({content: c.text, textSize: 17, dark: this.dark})
      Row({space: 10}) {
        Action({label: '摘录为笔记', kind: 'soft', dark: this.dark, onTap: () => {
          const t = current(this.ws.space).topics.find((p: Topic) => p.source === c.id);
          const n = newNote(t?.id || '', c.id);
          n.title = c.section || brief(c.text, 32);
          n.body = c.text;
          this.ws.pendingNote = n;
          this.ws.go('编辑笔记');
        }}).layoutWeight(1)
        Action({label: '问 AI 导师', kind: 'neutral', dark: this.dark, onTap: () => {
          const t = current(this.ws.space).topics.find((p: Topic) => p.source === c.id);
          this.ws.tutor('依据资料', t?.id || '', c.id);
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

  @Builder
  Read(f: Source) {
    SectionTitle({title: f.name + ' · v' + f.version, action: this.managing ? '阅读' : '管理',
      dark: this.dark, onAction: () => { this.managing = !this.managing; this.labeling = false; this.ws.jump(); }})
    if (f.archived || f.warnings.length) {
      Hint({text: (f.archived ? '这是已归档的历史版本。' : '') + (f.warnings.length ?
        '共 ' + f.warnings.length + ' 页未提取文字，可在管理中查看。' : ''), dark: this.dark, warning: true})
    }
    if (this.managing) { this.Manage(f) }
    else if (this.all.length) {
      if (this.results.length) { this.Passage(this.results[this.cursor]) }
      else { Hint({text: '没有匹配片段，请更换关键词或清空后查找。', dark: this.dark}) }
      SectionTitle({title: '定位原文', dark: this.dark})
      Row({space: 10}) {
        Field({hint: '在本文内搜索', value: this.query, dark: this.dark, edit: (v: string) => { this.query = v; }}).layoutWeight(1)
        Action({label: '查找', compact: true, kind: 'soft', dark: this.dark, onTap: () => this.find(f)})
      }.width('100%')
      Row({space: 10}) {
        Field({hint: f.kind === 'pdf' ? '输入页码' : '输入段落序号', value: this.numberText, dark: this.dark, numeric: true,
          max: 5, edit: (v: string) => { this.numberText = v; }}).layoutWeight(1)
        Action({label: '跳转', compact: true, kind: 'soft', dark: this.dark, onTap: () => this.location(f)})
      }.width('100%')
      ForEach(this.results.slice(this.pageStart, this.pageStart + 10), (piece: Chunk, i: number) => {
        ItemRow({title: brief(piece.text.replace(/^#+\s*/, '')), subtitle: '第 ' + piece.page + (f.kind === 'pdf' ? ' 页' : ' 段'),
          dark: this.dark, showIcon: false, value: i + this.pageStart === this.cursor ? '正在读' : '',
          onTap: () => this.move(i + this.pageStart)})
      }, (piece: Chunk, i: number) => piece.id + i)
      if (this.results.length > 10) {
        Row({space: 8}) {
          Action({label: '上十段', kind: 'neutral', dark: this.dark, disabled: this.pageStart < 10,
            onTap: () => this.move(this.pageStart - 10)}).layoutWeight(1)
          Action({label: '下十段', kind: 'neutral', dark: this.dark, disabled: this.pageStart + 10 >= this.results.length,
            onTap: () => this.move(this.pageStart + 10)}).layoutWeight(1)
        }.width('100%')
      }
    } else {
      Hint({text: '原件已保留，暂时没有可检索内容。可在管理中导出或替换为文字版本。', dark: this.dark})
      Action({label: '导出原件', dark: this.dark, onTap: () => { this.exportFile(f); }})
    }
  }

  build() {
    Column({space: 13}) {
      if (this.file) { this.Read(this.file) }
      else { Hint({text: '找不到对应的资料版本。', dark: this.dark, warning: true}) }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
