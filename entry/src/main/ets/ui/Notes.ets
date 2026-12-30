import { Workspace } from '../services/Workspace';
import { Space, newNote, Note, current, topicTitle, Chunk, Edition } from '../domain/Types';
import { brief, dateKey, copy, stamp } from '../domain/Common';
import { cite, chunkOf, recordCard, saveNote, searchChunks } from '../domain/Library';
import { editionOf } from '../domain/Bank';
import { nextCard } from '../domain/Practice';
import { saveText } from '../services/Files';
import { TopicPicker } from './BankImport';
import { ReviewText } from '../pages/ReviewText';
import { Action, Hint, Field, ItemRow, SwitchRow, LineText, SectionTitle, panel, ink } from './Controls';

@Component
export struct NoteEditor {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State note: Note = newNote();
  @State preview: boolean = false;
  @State picking: boolean = false;
  @State searchText: string = '';
  @State citation: Chunk | undefined = undefined;
  @State question: Edition | undefined = undefined;
  private initial: string = '';

  aboutToAppear(): void {
    const existing = this.ws.space.notes.find((n: Note) => n.id === this.ws.router.id);
    this.note = copy(existing || this.ws.pendingNote || newNote());
    this.ws.pendingNote = undefined;
    this.initial = JSON.stringify(this.note);
    this.citation = chunkOf(this.ws.space, this.note.citation);
    if (this.note.key) this.question = editionOf(this.ws.space, this.note.key);
    this.ws.hasEdits = () => this.dirty();
    this.ws.backHandler = (): boolean => {
      if (this.picking) { this.picking = false; return true; }
      if (!this.dirty()) return false;
      this.getUIContext().showAlertDialog({title: '保存笔记？', message: '放弃后，本次编辑内容将丢失。',
        primaryButton: {value: '保存', action: () => this.save()},
        secondaryButton: {value: '放弃修改', action: () => { this.ws.pop(); }}});
      return true;
    };
  }

  private dirty(): boolean { return JSON.stringify(this.note) !== this.initial; }

  private save(): void {
    const note = copy(this.note);
    note.title = note.title.trim();
    note.body = note.body.trim();
    const before = this.ws.space.notes.find((n: Note) => n.id === note.id);
    if (note.card && !before?.card) {
      note.due = dateKey();
      note.interval = 0;
    }
    if (this.ws.commit((s: Space) => saveNote(s, note), note.card ? '已保存为复习卡片' : '笔记已保存')) this.ws.pop();
  }

  private drop(): void {
    this.getUIContext().showAlertDialog({title: '删除这篇笔记？', message: '同时移除对应卡片，保留关联的题目和资料。',
      primaryButton: {value: '保留', action: () => {}}, secondaryButton: {value: '删除', action: () => {
        if (this.ws.commit((s: Space) => { s.notes = s.notes.filter((n: Note) => n.id !== this.note.id); })) this.ws.pop();
      }}});
  }

  private async exportNote(): Promise<void> {
    await this.ws.run('正在导出笔记', async () => {
      let text = '# ' + this.note.title + '\n\n' + this.note.body;
      if (this.note.topic) text += '\n\n知识点 · ' + topicTitle(this.ws.space, this.note.topic);
      if (this.citation) text += '\n\n出处 · ' + cite(this.ws.space, this.citation.id);
      if (this.question) text += '\n\n关联题目 · v' + this.question.revision + '\n\n' + this.question.stem;
      if (await saveText((this.note.title.trim() || '学习笔记') + '.md', text + '\n')) this.ws.toast('已导出 Markdown 笔记');
    });
  }

  private attach(id: string): void {
    this.note.citation = id;
    this.citation = chunkOf(this.ws.space, id);
    this.picking = false;
  }

  private openCitation(c: Chunk): void {
    if (this.dirty() || !this.ws.router.id) { this.ws.toast('请先保存当前笔记，再跳转到原文。'); return; }
    this.ws.go('阅读资料', c.source, c.id);
  }

  build() {
    Column({space: 13}) {
      SectionTitle({title: this.note.card ? '记忆卡片' : this.ws.router.id ? '我的笔记' : '新笔记', dark: this.dark,
        action: this.preview ? '继续编辑' : '预览', onAction: () => { this.preview = !this.preview; }})
      if (this.preview) {
        Column({space: 12}) {
          LineText({text: this.note.title || '还没有标题', dark: this.dark, tone: 'ink', scaleVp: 20})
          ReviewText({content: this.note.body || '还没有正文', textSize: 16, dark: this.dark})
        }.padding(18).borderRadius(18).backgroundColor(panel(this.dark)).width('100%')
      } else {
        Field({title: this.note.card ? '正面 · 提问' : '标题', value: this.note.title, max: 160, dark: this.dark,
          hint: '给这个知识点起个名字', edit: (v: string) => { this.note.title = v; }})
        Field({title: this.note.card ? '背面 · 答案' : '正文', hint: '支持 Markdown 和数学公式', value: this.note.body,
          max: 32000, lines: 7, dark: this.dark, edit: (v: string) => { this.note.body = v; }})
      }
      SwitchRow({title: '加入复习卡片', note: '用标题提问，翻面查看正文。', active: this.note.card,
        dark: this.dark, change: (v: boolean) => { this.note.card = v; }})
      Action({label: '保存笔记', dark: this.dark, onTap: () => this.save()})
      if (this.question) {
        SectionTitle({title: '关联题目 · v' + this.question.revision, dark: this.dark})
        ReviewText({content: this.question.stem, dark: this.dark})
      }
      if (current(this.ws.space).topics.length) {
        SectionTitle({title: '关联知识点', dark: this.dark})
        TopicPicker({options: current(this.ws.space).topics, chosen: [this.note.topic], multiple: false, dark: this.dark,
          change: (ids: string[]) => { this.note.topic = ids[0] || ''; }})
      }
      SectionTitle({title: '资料引用', dark: this.dark, action: this.picking ? '收起' : '选择原文',
        onAction: () => { this.picking = !this.picking; }})
      if (this.picking) {
        Field({hint: '输入原文关键词', value: this.searchText, dark: this.dark, edit: (v: string) => { this.searchText = v; }})
        ForEach(searchChunks(this.ws.space, this.searchText, '', 12), (c: Chunk) => {
          ItemRow({title: brief(c.text), subtitle: cite(this.ws.space, c.id), dark: this.dark, showIcon: false,
            onTap: () => this.attach(c.id)})
        }, (c: Chunk) => c.id)
        if (!searchChunks(this.ws.space, this.searchText, '', 1).length) {
          LineText({text: '未找到匹配正文。', dark: this.dark})
        }
      } else if (this.citation) {
        ItemRow({title: brief(this.citation.text, 140), subtitle: cite(this.ws.space, this.citation.id), dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => { if (this.citation) this.openCitation(this.citation); }})
        Action({label: '解除引用', kind: 'text', dark: this.dark, onTap: () => this.attach('')})
      } else { LineText({text: '未关联资料', dark: this.dark}) }
      Action({label: '导出 Markdown', dark: this.dark, kind: 'neutral', onTap: () => { this.exportNote(); }})
      if (this.ws.router.id) {
        Action({label: '删除笔记', dark: this.dark, kind: 'danger', onTap: () => this.drop()})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct Cards {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State due: Note[] = [];
  @State upcoming: Note[] = [];
  @State flipped: boolean = false;
  @State shown: number = 15;
  @State count: number = 0;
  @State reviewed: number = 0;
  @State extra: number = 0;
  private limit: number = 0;

  aboutToAppear(): void {
    this.limit = this.ws.router.id === 'today' ? Number(this.ws.router.detail) : 0;
    this.refresh();
  }

  private refresh(): void {
    const cards = this.ws.space.notes.filter((n: Note) => n.card).sort((a: Note, b: Note) =>
      a.due.localeCompare(b.due) || a.changed - b.changed);
    const due = cards.filter((n: Note) => n.due <= dateKey());
    this.due = this.limit ? due.slice(0, Math.max(0, this.limit - this.reviewed)) : due;
    this.extra = due.length - this.due.length;
    this.upcoming = cards.filter((n: Note) => n.due > dateKey());
    this.flipped = false;
  }

  private rate(n: Note, remembered: boolean): void {
    if (!this.flipped) return;
    if (this.ws.commit((s: Space) => {
      recordCard(s, n.id, remembered);
    })) {
      this.reviewed++;
      if (remembered) this.count++;
      this.refresh();
      this.ws.jump();
    }
  }

  @Builder
  Card(n: Note) {
    SectionTitle({title: '待复习 · ' + this.due.length + ' 张', dark: this.dark, action: '编辑',
      onAction: () => this.ws.go('编辑笔记', n.id)})
    Column({space: 22}) {
      LineText({text: topicTitle(this.ws.space, n.topic), tone: 'accent', dark: this.dark})
      ReviewText({content: n.title, dark: this.dark, textSize: 20, medium: true})
      if (this.flipped) {
        Divider()
        ReviewText({content: n.body, dark: this.dark, textSize: 17})
        if (n.citation) { LineText({text: cite(this.ws.space, n.citation), dark: this.dark}) }
      } else {
        LineText({text: '先在心里回答，再翻面检查。', dark: this.dark})
      }
    }.width('100%').padding(22).constraintSize({minHeight: 220}).borderRadius(20).backgroundColor(panel(this.dark))
    if (!this.flipped) {
      Action({label: '翻面查看答案', dark: this.dark, onTap: () => { this.flipped = true; }})
    } else {
      Row({space: 10}) {
        Action({label: '还没记住 · 明天再看', kind: 'neutral', dark: this.dark, onTap: () => this.rate(n, false)}).layoutWeight(1)
        Action({label: '记住了 · ' + nextCard(n.interval, true) + ' 天后', dark: this.dark, onTap: () => this.rate(n, true)}).layoutWeight(1)
      }.width('100%')
    }
  }

  build() {
    Column({space: 13}) {
      if (this.due.length) {
        ForEach([this.due[0]], (n: Note) => { this.Card(n) }, (n: Note) => n.id)
      } else {
        Hint({text: this.reviewed ? '本次复习 ' + this.reviewed + ' 张，记住了 ' + this.count + ' 张。' +
          (this.extra ? '还有 ' + this.extra + ' 张未列入本次安排。' : '未记住的卡片将在明天再次出现。') : '目前没有到期的卡片。', dark: this.dark})
        if (this.extra) {
          Action({label: '继续自由复习', dark: this.dark, onTap: () => { this.limit = 0; this.refresh(); }})
        }
      }
      Action({label: '新建卡片', dark: this.dark, kind: 'soft', onTap: () => {
        const note = newNote();
        note.card = true;
        this.ws.pendingNote = note;
        this.ws.go('编辑笔记');
      }})
      if (this.upcoming.length) {
        SectionTitle({title: '接下来', dark: this.dark})
        ForEach(this.upcoming.slice(0, this.shown), (n: Note) => {
          ItemRow({title: n.title, subtitle: topicTitle(this.ws.space, n.topic), dark: this.dark, value: n.due,
            icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('编辑笔记', n.id)})
        }, (n: Note) => n.id)
        if (this.upcoming.length > this.shown) {
          Action({label: '加载更多', kind: 'neutral', dark: this.dark, onTap: () => { this.shown += 15; }})
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
