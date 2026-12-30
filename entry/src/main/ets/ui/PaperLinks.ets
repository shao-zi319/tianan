import { Workspace } from '../services/Workspace';
import { Paper, Topic } from '../domain/Types';
import { TopicBinding } from '../domain/GoalGuide';
import { PaperLinkRow, editPaperLink, paperLinkRows } from '../domain/PaperPlanning';
import { normalized, copy, brief } from '../domain/Common';
import { DropChoice } from './DropChoice';
import { Action, Field, LineText, SectionTitle, dim, panel } from './Controls';

@Component
export struct PaperLinks {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  getKeys: () => string[] = () => [];
  getTopics: () => Topic[] = () => [];
  getLinks: () => TopicBinding[] = () => [];
  apply: (items: TopicBinding[]) => void = () => {};
  close: () => void = () => {};
  private options: Topic[] = [];
  private titles: string[] = [];
  private papers: Map<string, string> = new Map<string, string>();
  private original: PaperLinkRow[] = [];
  private links: TopicBinding[] = [];
  @State private rows: PaperLinkRow[] = [];
  @State private start: number = 0;
  @State private assigned: number = 0;
  @State private query: string = '';

  aboutToAppear(): void {
    this.options = this.getTopics();
    this.titles = ['暂不关联'].concat(this.options.map((t: Topic) => t.title + (t.skipped ? '（跳过）' : '')));
    this.links = copy(this.getLinks());
    for (const p of this.ws.space.papers) this.papers.set(p.id, p.name);
    this.original = paperLinkRows(this.ws.space, this.getKeys(), this.links);
    this.refresh();
  }

  private index(row: PaperLinkRow): number {
    return this.options.findIndex((t: Topic) => t.id === row.topic) + 1;
  }

  private refresh(): void {
    const key = normalized(this.query);
    this.assigned = this.original.filter((r: PaperLinkRow) => !!r.topic).length;
    this.rows = this.original.filter((r: PaperLinkRow) => !key ||
      normalized(r.question + ' 第' + r.number + '题 ' + this.papers.get(r.paper) + ' ' + this.titles[this.index(r)]).includes(key));
    if (this.start >= this.rows.length) this.start = Math.max(0, this.start - 3);
  }

  private change(row: PaperLinkRow, i: number): void {
    const topic = this.options[i - 1]?.id || '';
    this.links = editPaperLink(this.links, row, topic);
    this.original = this.original.map((r: PaperLinkRow): PaperLinkRow => r.key !== row.key ? r :
      {key: r.key, paper: r.paper, number: r.number, question: r.question, topic: topic});
    this.refresh();
  }

  build() {
    Column({space: 12}) {
      SectionTitle({title: '核对题目关联', action: '取消', dark: this.dark, onAction: () => this.close()})
      LineText({text: '已分配 ' + this.assigned + ' / ' + this.original.length + ' 题。可更换知识点或暂不关联。启用计划后生效。',
        dark: this.dark})
      if (this.original.length > 3) {
        Field({value: this.query, hint: '按题干、试卷或知识点查找', tag: 'paper-link-search', dark: this.dark,
          edit: (v: string) => { this.query = v; this.start = 0; this.refresh(); }})
      }
      ForEach(this.rows.slice(this.start, this.start + 3), (r: PaperLinkRow, i: number) => {
        Column({space: 7}) {
          LineText({text: (this.papers.get(r.paper) || '所选试卷') + ' · 第 ' + r.number + ' 题', dark: this.dark})
          LineText({text: brief(r.question, 150), tone: 'ink', scaleVp: 16, dark: this.dark})
          DropChoice({tag: 'paper-link-' + (this.start + i), dark: this.dark, labels: this.titles,
            selected: this.index(r), choose: (n: number) => this.change(r, n)})
        }.width('100%').padding(15).borderRadius(18).backgroundColor(panel(this.dark))
      }, (r: PaperLinkRow, i: number) => r.key + '/' + r.topic + '/' + (this.start + i))
      if (!this.rows.length) {
        LineText({text: '没有符合条件的题目。', dark: this.dark})
      }
      if (this.rows.length > 3) {
        Row({space: 10}) {
          Action({label: '上一页', kind: 'neutral', disabled: !this.start, dark: this.dark,
            onTap: () => { this.start -= 3; this.ws.jump(); }}).layoutWeight(1)
          Text((this.start / 3 + 1) + ' / ' + Math.ceil(this.rows.length / 3)).fontColor(dim(this.dark)).fontSize(14)
          Action({label: '下一页', kind: 'soft', disabled: this.start + 3 >= this.rows.length, dark: this.dark,
            onTap: () => { this.start += 3; this.ws.jump(); }}).layoutWeight(1)
        }.width('100%')
      }
      Action({label: '更新安排', tag: 'paper-link-apply', dark: this.dark, onTap: () => this.apply(this.links)})
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
