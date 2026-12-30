import { Topic } from '../domain/Types';
import { belongsTo } from '../domain/TopicMap';
import { daily } from '../domain/Planner';
import { resumeFor, recordSummary } from '../domain/StudyFlow';
import { openPlanTask } from './PlanActions';
import { Handwriting } from './Handwriting';
import { InkPad } from '../model/InkPad';
import { TeachingSource } from './TeachingSource';
import { teachingSource } from '../domain/LessonGuide';
import { NoteAssistant } from './NoteAssistant';
import { isLesson } from '../domain/Lesson';
import { cloze, matchedRecall, verifyRecall } from '../domain/NoteTools';
import { Workspace } from '../services/Workspace';
import { Space, newNote, Note, current, topicTitle, Chunk, Edition } from '../domain/Types';
import { brief, dateKey, copy } from '../domain/Common';
import { cite, chunkOf, recordCard, saveNote } from '../domain/Library';
import { editionOf } from '../domain/Bank';
import { nextCard } from '../domain/Practice';
import { saveText } from '../services/Files';
import { TopicPicker } from './BankImport';
import { ReviewText } from '../pages/ReviewText';
import { Action, Hint, Field, ItemRow, SwitchRow, LineText, SectionTitle, panel, ink, layer, accent } from './Controls';

@Component
export struct NoteEditor {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State note: Note = newNote();
  @State private writing: boolean = false;
  @State private assistant: boolean = false;
  private pad: InkPad = new InkPad();
  private finishInk: (close: boolean) => void = () => {};
  @State preview: boolean = false;
  @State picking: boolean = false;
  @State private tools: boolean = false;
  private assistantBack: () => boolean = () => false;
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
    this.ws.hasEdits = () => this.dirty() || this.assistant || this.writing;
    this.ws.flush = () => { if (this.writing) this.finishInk(false); };
    this.ws.backHandler = (): boolean => {
      if (this.writing) { this.finishInk(true); return true; }
      if (this.assistant) {
        if (!this.assistantBack()) this.stopAssistant();
        return true;
      }
      if (this.picking) { this.picking = false; this.ws.jump(); return true; }
      if (this.tools) { this.tools = false; this.ws.jump(); return true; }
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
    if (!note.body && note.ink) note.body = '手写笔记';
    const before = this.ws.space.notes.find((n: Note) => n.id === note.id);
    if (note.card && !before?.card) {
      note.due = dateKey();
      note.interval = 0;
    }
    if (this.ws.commit((s: Space) => {
      verifyRecall(note);
      saveNote(s, note);
      const day = dateKey();
      if (!before && this.ws.router.detail === 'summary/' + day) recordSummary(s, note, day);
    }, note.card ? '已保存为复习卡片' : '笔记已保存')) this.ws.pop();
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
      if (this.note.ink) text += '\n\n![手写笔记](' + this.note.ink + ')';
      if (this.note.topic) text += '\n\n知识点 · ' + topicTitle(this.ws.space, this.note.topic);
      if (this.citation) text += '\n\n出处 · ' + cite(this.ws.space, this.citation.id);
      if (this.question) text += '\n\n关联题目 · v' + this.question.revision + '\n\n' + this.question.stem;
      if (await saveText((this.note.title.trim() || '学习笔记') + '.md', text + '\n')) this.ws.toast('已导出 Markdown 笔记');
    });
  }

  private attach(id: string): void {
    if (this.note.citation !== id && this.note.sourceOffset) this.note.sourceOffset = 0;
    this.note.citation = id;
    this.citation = chunkOf(this.ws.space, id);
    this.picking = false;
  }

  private openCitation(c: Chunk): void {
    if (this.dirty() || !this.ws.router.id) { this.ws.toast('请先保存当前笔记，再跳转到原文。'); return; }
    this.ws.go('阅读资料', c.source, c.id, false, this.note.sourceOffset || 0);
  }

  private stopAssistant(): void {
    this.assistantBack = () => false;
    this.assistant = false;
    this.ws.jump();
  }

  private openLesson(): void {
    if (this.dirty()) {
      this.ws.toast('请先保存笔记，再打开课堂。');
      return;
    }
    this.ws.go('互动课堂', this.note.topic, this.note.id);
  }

  @Builder
  InkPage() {
    Handwriting({ws: this.ws, noteMode: true, startImage: this.note.ink || '',
      pad: this.pad, dark: this.dark, register: (f: (close: boolean) => void) => { this.finishInk = f; },
      done: (value: string, close: boolean, dark: string) => {
        if (value !== (this.note.ink || '')) this.note.ink = value;
        if (close) this.writing = false;
      }})
  }

  @Builder
  Content() {
    Column({space: 13}) {
      if (this.ws.router.detail.startsWith('summary/')) {
        Hint({text: '试着用自己的话写下今天最难的概念和下一次要验证的想法。保存后可从计划页回看，最多计入 5 分钟。', dark: this.dark})
      }
      if (this.ws.router.id && isLesson(this.note)) {
        ItemRow({title: '重放互动课堂', subtitle: '查看图示与自测，编辑课堂请在播放器中操作。', dark: this.dark,
          icon: $r('app.media.ic_review'), onTap: () => this.openLesson()})
      }
      SectionTitle({title: this.note.card ? '记忆卡片' : this.ws.router.id ? '我的笔记' : '新笔记', dark: this.dark,
        action: this.preview ? '继续编辑' : '预览', onAction: () => { this.preview = !this.preview; }})
      if (this.preview) {
        Column({space: 12}) {
          LineText({text: this.note.title || '还没有标题', dark: this.dark, tone: 'ink', scaleVp: 20})
          ReviewText({content: this.note.cloze ? cloze(this.note.body).front || '请检查填空标记' :
            this.note.body || '还没有正文', textSize: 16, dark: this.dark})
        }.padding(18).borderRadius(18).backgroundColor(panel(this.dark)).width('100%')
      } else {
        Field({title: this.note.card ? '正面 · 提问' : '标题', value: this.note.title, max: 160, dark: this.dark,
          hint: '给这个知识点起个名字', edit: (v: string) => { this.note.title = v; }})
        Field({title: this.note.cloze ? '填空内容' : this.note.card ? '背面 · 答案' : '正文', hint: '支持 Markdown 和数学公式', value: this.note.body,
          max: 32000, lines: 7, dark: this.dark, edit: (v: string) => { this.note.body = v; }})
      }
      if (this.note.ink) {
        Image(this.note.ink).width('100%').height(190).objectFit(ImageFit.Contain)
          .backgroundColor(Color.White).borderRadius(16).draggable(false).accessibilityText('附加笔迹')
      }
      if (!this.preview) {
        Row({space: 10}) {
          Action({label: this.note.ink ? '继续手写' : '手写笔记', dark: this.dark, kind: 'soft', tag: 'write-note',
            onTap: () => { this.getUIContext().getFocusController().clearFocus(); this.writing = true; }}).layoutWeight(1)
          Action({label: '导师整理', dark: this.dark, kind: 'neutral', tag: 'note-ai', onTap: () => {
            this.getUIContext().getFocusController().clearFocus();
            this.assistant = true;
            this.ws.jump();
          }}).layoutWeight(1)
        }.width('100%')
      }
      SwitchRow({title: '加入复习卡片', note: '用标题提问，翻面查看正文。', active: this.note.card,
        dark: this.dark, change: (v: boolean) => { this.note.card = v; if (!v && this.note.cloze) this.note.cloze = false; }})
      if (this.note.card) {
        SwitchRow({title: '填空回忆', note: '用 {{答案}} 标注正文中的关键字，例如「3 + 4 = {{7}}」。',
          active: !!this.note.cloze, dark: this.dark, change: (v: boolean) => { this.note.cloze = v; }})
      }
      Action({label: '保存笔记', dark: this.dark, onTap: () => this.save()})
      ItemRow({title: '引用与更多操作', subtitle: this.citation ? cite(this.ws.space, this.citation.id) :
        this.ws.router.id ? '关联知识点、资料、备课与导出' : '关联知识点、资料与导出',
        dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => {
          this.getUIContext().getFocusController().clearFocus();
          this.tools = true;
          this.ws.jump();
        }})
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  Options() {
    Column({space: 13}) {
      SectionTitle({title: '引用与更多操作', action: '返回笔记', dark: this.dark, onAction: () => {
        this.tools = false; this.ws.jump();
      }})
      if (this.question) {
        SectionTitle({title: '关联题目 · v' + this.question.revision, dark: this.dark})
        ReviewText({content: this.question.stem, dark: this.dark})
      }
      if (current(this.ws.space).topics.length) {
        SectionTitle({title: '关联知识点', dark: this.dark})
        TopicPicker({options: current(this.ws.space).topics, chosen: [this.note.topic], multiple: false, dark: this.dark,
          change: (ids: string[]) => { this.note.topic = ids[0] || ''; }})
      }
      if (this.note.trace?.length && this.ws.router.id) {
        ItemRow({title: '回看摘要依据', subtitle: '按问答轮次查阅当时提供的 ' + (this.note.trace?.length || 0) + ' 段原文',
          tag: 'summary-references', dark: this.dark, icon: $r('app.media.ic_book'),
          onTap: () => {
            if (this.dirty()) { this.ws.toast('请先保存修改。'); return; }
            this.ws.go('摘要依据', this.note.id);
          }})
      }
      SectionTitle({title: '资料引用', dark: this.dark, action: '选择原文',
        onAction: () => { this.picking = true; this.ws.jump(); }})
      if (this.citation) {
        ItemRow({title: brief(this.citation.text.slice(this.note.sourceOffset || 0), 140), subtitle: cite(this.ws.space, this.citation.id), dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => { if (this.citation) this.openCitation(this.citation); }})
        Action({label: '解除引用', kind: 'text', dark: this.dark, onTap: () => this.attach('')})
      } else if (this.note.topic && teachingSource(this.ws.space, this.note.topic)) {
        Action({label: '关联本节原文', dark: this.dark, kind: 'soft',
          onTap: () => this.attach(teachingSource(this.ws.space, this.note.topic))})
      } else { LineText({text: '未关联资料', dark: this.dark}) }
      if (this.dirty()) {
        Action({label: '保存笔记', dark: this.dark, onTap: () => this.save()})
      }
      Action({label: '导出 Markdown', dark: this.dark, kind: 'neutral', onTap: () => { this.exportNote(); }})
      if (this.ws.router.id) {
        if (!isLesson(this.note)) {
          Action({label: '用这篇笔记备课', dark: this.dark, kind: 'neutral', onTap: () => this.openLesson()})
        }
        Action({label: '删除笔记', dark: this.dark, kind: 'danger', onTap: () => this.drop()})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      if (this.assistant) {
        NoteAssistant({ws: this.ws, source: this.note, dark: this.dark, close: () => this.stopAssistant(),
          registerBack: (fn: () => boolean) => { this.assistantBack = fn; }})
      } else if (this.picking) {
        TeachingSource({ws: this.ws, chosen: this.note.citation, suggestion: teachingSource(this.ws.space, this.note.topic),
          dark: this.dark, change: (id: string) => { this.attach(id); this.ws.jump(); },
          close: () => { this.picking = false; this.ws.jump(); }})
      } else if (this.tools) { this.Options() }
      else { this.Content() }
    }.width('100%').bindContentCover($$this.writing, this.InkPage(), {
      modalTransition: this.ws.prefs.motion ? ModalTransition.DEFAULT : ModalTransition.NONE,
      onWillDismiss: (action: DismissContentCoverAction) => { this.finishInk(true); }
    })
  }
}

@Component
export struct Cards {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State due: Note[] = [];
  @State upcoming: Note[] = [];
  @State flipped: boolean = false;
  @State private typed: string[] = [];
  @State private firstBlank: number = 0;
  @State private cardStart: number = 0;
  @State count: number = 0;
  @State reviewed: number = 0;
  @State extra: number = 0;
  private limit: number = 0;
  @State private topic: string = '';
  @State private nextLabel: string = '';

  private next(): void {
    const agenda = daily(this.ws.space);
    const task = agenda.tasks[0];
    if (agenda.reviewLimit) this.ws.compose('到期', '', '', agenda.reviewLimit);
    else if (task) openPlanTask(this.ws, task);
    else this.ws.go('计划');
  }

  aboutToAppear(): void {
    this.limit = this.ws.router.id === 'today' ? Number(this.ws.router.detail) : 0;
    this.topic = this.ws.router.id === 'topic' ? this.ws.router.detail : '';
    this.refresh();
  }

  private refresh(): void {
    const topic = current(this.ws.space).topics.find((t: Topic) => t.id === this.topic);
    const cards = this.ws.space.notes.filter((n: Note) => n.card && (!this.topic ||
      (!!topic && belongsTo(topic, n.topic)))).sort((a: Note, b: Note) =>
      a.due.localeCompare(b.due) || a.changed - b.changed);
    const due = cards.filter((n: Note) => n.due <= dateKey());
    this.due = this.limit ? due.slice(0, Math.max(0, this.limit - this.reviewed)) : due;
    this.extra = due.length - this.due.length;
    this.upcoming = cards.filter((n: Note) => n.due > dateKey());
    this.cardStart = 0;
    this.flipped = false;
    this.firstBlank = 0;
    this.typed = [];
    if (!this.due.length && this.ws.hasPlan()) {
      const agenda = daily(this.ws.space);
      const task = agenda.tasks[0];
      this.nextLabel = agenda.reviewLimit ? '复习到期题 · ' + agenda.reviewLimit + ' 题' : task ? (resumeFor(this.ws.space, task.id) ? '续答' : task.kind) + ' · ' + task.title : '回到计划';
    }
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

  private matches(n: Note): number {
    return matchedRecall(cloze(n.body).keys, this.typed);
  }

  private type(index: number, value: string): void {
    const next = this.typed.slice();
    next[index] = value;
    this.typed = next;
  }

  private turn(): void {
    this.getUIContext().getFocusController().clearFocus();
    if (!this.ws.prefs.motion) this.flipped = true;
    else this.getUIContext().animateTo({duration: 200, curve: Curve.EaseOut}, () => { this.flipped = true; });
  }

  @Builder
  Recall(n: Note) {
    ReviewText({content: cloze(n.body).front, dark: this.dark, textSize: 17})
    ForEach(cloze(n.body).keys.map((key: string, i: number) => i).slice(this.firstBlank, this.firstBlank + 4), (i: number) => {
      TextInput({text: this.typed[i] || '', placeholder: '第 ' + (i + 1) + ' 空'})
        .maxLength(160).height(46).width('100%').fontColor(ink(this.dark)).caretColor(accent(this.dark))
        .borderRadius(12).backgroundColor(layer(this.dark)).id('cloze-' + i)
        .accessibilityText('第 ' + (i + 1) + ' 空').onChange((v: string) => this.type(i, v))
    }, (i: number) => n.id + '-' + i)
    if (cloze(n.body).keys.length > 4) {
      Row({space: 10}) {
        Action({label: '上一组', dark: this.dark, kind: 'neutral', disabled: !this.firstBlank,
          onTap: () => { this.firstBlank = Math.max(0, this.firstBlank - 4); }}).layoutWeight(1)
        Action({label: '下一组', dark: this.dark, kind: 'soft', disabled: this.firstBlank + 4 >= cloze(n.body).keys.length,
          onTap: () => { if (this.firstBlank + 4 < cloze(n.body).keys.length) this.firstBlank += 4; }}).layoutWeight(1)
      }.width('100%')
    }
    LineText({text: '逐空按文字核对，忽略首尾空白。也可以在翻面后自行评分。', dark: this.dark, scaleVp: 13})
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
        if (n.cloze && cloze(n.body).valid) {
          Text('答对 ' + this.matches(n) + ' / ' + cloze(n.body).keys.length + ' 空')
            .fontSize(17).fontWeight(FontWeight.Medium).fontColor(accent(this.dark))
          ForEach(cloze(n.body).keys, (key: string, i: number) => {
            LineText({text: '第 ' + (i + 1) + ' 空　' + (this.typed[i]?.trim() || '未填') +
              (this.typed[i]?.trim() === key ? '  ✓' : '   →   ' + key),
              tone: this.typed[i]?.trim() === key ? 'accent' : 'warn', dark: this.dark})
          }, (key: string, i: number) => n.id + '-' + i)
        }
        ReviewText({content: n.cloze ? cloze(n.body).back : n.body, dark: this.dark, textSize: 17})
        if (n.ink) {
          Image(n.ink).width('100%').height(205).objectFit(ImageFit.Contain)
            .backgroundColor(Color.White).borderRadius(16).accessibilityText('手写笔记').draggable(false)
        }
        if (n.citation) {
          ItemRow({title: '对照原文', subtitle: cite(this.ws.space, n.citation), dark: this.dark, tag: 'card-source',
            icon: $r('app.media.ic_book'), onTap: () => {
              const c = chunkOf(this.ws.space, n.citation);
              if (c) this.ws.go('阅读资料', c.source, c.id, false, n.sourceOffset || 0);
            }})
        }
      } else if (n.cloze && cloze(n.body).valid) {
        this.Recall(n)
      } else {
        LineText({text: '先在心里回答，再翻面检查。', dark: this.dark})
      }
    }.width('100%').padding(22).constraintSize({minHeight: 220}).borderRadius(20).backgroundColor(panel(this.dark))
    if (!this.flipped && (!n.cloze || !cloze(n.body).valid || this.firstBlank + 4 >= cloze(n.body).keys.length)) {
      Action({label: n.cloze ? '核对填空' : '翻面查看答案', dark: this.dark, tag: 'flip-card', onTap: () => this.turn()})
    } else if (this.flipped) {
      if (n.cloze && cloze(n.body).valid) {
        Action({label: '按核对结果记录 · ' + (this.matches(n) === cloze(n.body).keys.length ? '记住了' : '明天再看'),
          kind: 'soft', dark: this.dark, tag: 'rate-cloze',
          onTap: () => this.rate(n, this.matches(n) === cloze(n.body).keys.length)})
      }
      Row({space: 10}) {
        Action({label: '还没记住 · 明天再看', kind: 'neutral', dark: this.dark, onTap: () => this.rate(n, false)}).layoutWeight(1)
        Action({label: '记住了 · ' + nextCard(n.interval, true) + ' 天后', dark: this.dark, onTap: () => this.rate(n, true)}).layoutWeight(1)
      }.width('100%')
    }
  }

  build() {
    Column({space: 13}) {
      if (this.topic) {
        SectionTitle({title: topicTitle(this.ws.space, this.topic), dark: this.dark, action: '查看本节',
          onAction: () => this.ws.go('学习台', this.topic)})
      }
      if (this.due.length) {
        ForEach(this.due.slice(0, 1), (n: Note) => { this.Card(n) }, (n: Note) => n.id)
      } else {
        Hint({text: this.reviewed ? '本次复习 ' + this.reviewed + ' 张，记住了 ' + this.count + ' 张。' +
          (this.extra ? '还有 ' + this.extra + ' 张未列入本次安排。' : '未记住的卡片将在明天再次出现。') : '目前没有到期的卡片。', dark: this.dark})
        if (this.nextLabel && this.reviewed > 0) {
          Action({label: this.nextLabel, dark: this.dark, tag: 'cards-next', onTap: () => this.next()})
        }
        if (this.ws.hasPlan() && this.ws.space.state === '学习中' && this.reviewed) {
          Action({label: '查看明日复习', dark: this.dark, kind: 'text', onTap: () => this.ws.go('每日回顾', '', '未来七天')})
        }
        if (this.extra) {
          Action({label: '继续自由复习', dark: this.dark, onTap: () => { this.limit = 0; this.refresh(); }})
        }
      }
      Action({label: '新建卡片', dark: this.dark, kind: 'soft', onTap: () => {
        const note = newNote(this.topic);
        note.card = true;
        this.ws.pendingNote = note;
        this.ws.go('编辑笔记');
      }})
      if (!this.due.length && this.upcoming.length) {
        SectionTitle({title: '接下来', dark: this.dark})
        ForEach(this.upcoming.slice(this.cardStart, this.cardStart + 3), (n: Note) => {
          ItemRow({title: n.title, subtitle: topicTitle(this.ws.space, n.topic), dark: this.dark, value: n.due,
            icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('编辑笔记', n.id)})
        }, (n: Note) => n.id)
        if (this.upcoming.length > 3) {
          Row({space: 8}) {
            Action({label: '上一组', kind: 'neutral', disabled: !this.cardStart, dark: this.dark,
              onTap: () => { this.cardStart -= 3; }}).layoutWeight(1)
            Action({label: '下一组', kind: 'soft', disabled: this.cardStart + 3 >= this.upcoming.length, dark: this.dark,
              onTap: () => { this.cardStart += 3; }}).layoutWeight(1)
          }.width('100%')
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
