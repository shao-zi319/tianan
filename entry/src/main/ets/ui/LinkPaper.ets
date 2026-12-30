import { Workspace } from '../services/Workspace';
import { current, Edition, Paper, Space, SpaceHeader, Source } from '../domain/Types';
import { BorrowPreview, borrowPaper, borrowPreview } from '../domain/BorrowPaper';
import { stamp, brief } from '../domain/Common';
import { TopicPicker } from './BankImport';
import { Action, SectionTitle, ItemRow, SwitchRow, Hint, LineText } from './Controls';

@Component
export struct LinkPaper {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State paperStart: number = 0;
  @State spaceStart: number = 0;
  @State sourceTitle: string = '';
  @State papers: Paper[] = [];
  @State preview: BorrowPreview | undefined = undefined;
  @State attached: boolean = false;
  @State topics: string[] = [];
  private origin: Space | undefined = undefined;

  aboutToAppear(): void {
    this.ws.backHandler = () => {
      if (this.preview) { this.preview = undefined; this.ws.jump(); return true; }
      if (this.sourceTitle) { this.origin = undefined; this.sourceTitle = ''; this.ws.jump(); return true; }
      return false;
    };
  }

  private readSpace(h: SpaceHeader): void {
    try {
      this.origin = this.ws.previewSpace(h.id);
      this.paperStart = 0;
      this.sourceTitle = h.title;
      this.papers = this.origin.papers.filter((p: Paper) => !p.archived);
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private choose(p: Paper): void {
    if (!this.origin) return;
    this.preview = borrowPreview(this.origin, this.ws.space, p.id);
    this.attached = false;
    this.topics = this.preview.suggested;
    this.ws.jump();
  }

  private apply(id: string): void {
    const origin = this.origin;
    if (!origin) return;
    let key = '';
    if (this.ws.commit((s: Space) => {
      key = borrowPaper(origin, s, id, this.topics, this.attached).id;
    }, '已引入题库。原空间保持不变。')) this.ws.go('题库详情', key, '', true);
  }

  @Builder
  Confirm(d: BorrowPreview) {
    SectionTitle({title: d.paper.name, dark: this.dark})
    LineText({text: this.sourceTitle + ' → ' + this.ws.space.title, tone: 'accent', dark: this.dark})
    Hint({text: '新增 ' + d.rows.length + ' 题 · 跳过同题干与选项 ' + d.repeated +
      ' 题，未核验或已排除 ' + d.skipped + ' 题。不会覆盖原题。', dark: this.dark})
    if (d.rows.length) {
      ForEach(d.rows.slice(0, 3), (q: Edition) => {
        LineText({text: '· ' + brief(q.stem, 70), dark: this.dark})
      }, (q: Edition) => q.key)
      if (d.rows.some((q: Edition) => q.origin.startsWith('AI'))) {
        Hint({text: '保留 AI 来源。请在新空间再次核验后再练习。', warning: true, dark: this.dark})
      }
      if (current(this.ws.space).topics.length) {
        SectionTitle({title: '关联本计划的知识点', dark: this.dark})
        TopicPicker({options: current(this.ws.space).topics, chosen: this.topics, dark: this.dark,
          change: (ids: string[]) => { this.topics = ids; }})
      }
      if (d.originals.length) {
        SwitchRow({title: '连同整份引用资料一起引入', note: '关闭时不附带资料和段落引用。', dark: this.dark,
          active: this.attached, change: (v: boolean) => { this.attached = v; }})
        ForEach(d.originals, (f: Source) => {
          LineText({text: f.name + ' · v' + f.version + ' · ' + Math.ceil(f.size / 1024) + ' KiB', dark: this.dark})
        }, (f: Source) => f.id)
      }
      LineText({text: '将复制本套题、题图、答案和解析。不会带入练习记录、收藏、个人笔记或会话。', dark: this.dark})
      Action({label: '确认引入 ' + d.rows.length + ' 题', dark: this.dark, onTap: () => this.apply(d.paper.id)})
    }
    Action({label: '重新选择', kind: 'soft', dark: this.dark, onTap: () => { this.ws.back(); }})
  }

  private otherSpaces(): SpaceHeader[] {
    return this.ws.spaces.filter((h: SpaceHeader) => h.id !== this.ws.space.id);
  }

  private turn(delta: number): void {
    if (this.sourceTitle) this.paperStart += delta;
    else this.spaceStart += delta;
    this.ws.jump();
  }

  @Builder
  Pager(start: number, total: number) {
    if (total > 5) {
      Row({space: 12}) {
        Action({label: '上一页', dark: this.dark, kind: 'neutral', disabled: !start, onTap: () => this.turn(-5)}).layoutWeight(1)
        LineText({text: (Math.floor(start / 5) + 1) + ' / ' + Math.ceil(total / 5), dark: this.dark})
        Action({label: '下一页', dark: this.dark, kind: 'soft', disabled: start + 5 >= total, onTap: () => this.turn(5)}).layoutWeight(1)
      }.width('100%')
    }
  }

  build() {
    Column({space: 13}) {
      if (this.preview) { this.Confirm(this.preview) }
      else if (this.sourceTitle) {
        SectionTitle({title: this.sourceTitle, dark: this.dark})
        if (!this.papers.length) { Hint({text: '这个空间还没有可用题库。', dark: this.dark}) }
        ForEach(this.papers.slice(this.paperStart, this.paperStart + 5), (p: Paper) => {
          ItemRow({title: p.name, value: p.keys.length + ' 题', subtitle: p.chapter, dark: this.dark,
            onTap: () => this.choose(p)})
        }, (p: Paper) => p.id)
        this.Pager(this.paperStart, this.papers.length)
      } else {
        SectionTitle({title: '从本机其他空间选择题库', dark: this.dark})
        LineText({text: '确认后在「' + this.ws.space.title + '」保留独立副本。两个空间的修改互不影响。', dark: this.dark})
        ForEach(this.otherSpaces().slice(this.spaceStart, this.spaceStart + 5), (h: SpaceHeader) => {
          ItemRow({title: h.title, subtitle: stamp(h.created), dark: this.dark, onTap: () => this.readSpace(h)})
        }, (h: SpaceHeader) => h.id)
        this.Pager(this.spaceStart, this.otherSpaces().length)
      }
    }.width('100%')
  }
}
