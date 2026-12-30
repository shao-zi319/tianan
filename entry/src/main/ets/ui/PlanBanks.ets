import { Workspace } from '../services/Workspace';
import { progressByPaper, PaperProgress, PaperPoint } from '../domain/PaperProgress';
import { shortDay } from '../domain/Common';
import { Action, LineText, Metric, ItemRow, SectionTitle, ink, panel, dim, accent, pale } from './Controls';
import { DropChoice } from './DropChoice';

@Component
export struct PlanBanks {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private index: number = 0;
  @State private start: number = 0;
  private pageSize: number = 3;
  private rows: PaperProgress[] = [];
  private labels: string[] = [];

  aboutToAppear(): void {
    this.rows = progressByPaper(this.ws.space, this.ws.today);
    this.labels = this.rows.map((row: PaperProgress) => row.paper.name + ' · ' + row.total + ' 题');
    const saved = this.ws.router.detail.split('/');
    this.index = Math.max(0, this.rows.findIndex((r: PaperProgress) => r.paper.id === saved[0]));
    const start = Number(saved[1]);
    this.start = Number.isInteger(start) && start > 0 && start < (this.rows[this.index]?.points.length || 0) ? start : 0;
  }

  private change(index: number, start: number): void {
    this.index = index;
    this.start = start;
    this.ws.remember(this.rows[index].paper.id + '/' + start);
    this.ws.jump();
  }

  private status(t: PaperPoint): string {
    const prefix = t.priority === 3 ? '优先 · ' : '';
    const remaining = t.next ? (t.next.date < this.ws.today ? '待补' : t.next.date === this.ws.today ?
      '今天' : shortDay(t.next.date)) + ' · ' + t.next.kind : '暂无待办';
    return prefix + '本卷已答 ' + t.attempted + ' / ' + t.linked + (t.due ? ' · 到期 ' + t.due : '') +
      '\n' + remaining;
  }

  @Builder
  OnePaper(item: PaperProgress) {
    Column({space: 12}) {
      SectionTitle({title: item.remote ? '远端题库 · 本机副本' : '本机题库', action: '查看原卷',
        dark: this.dark, onAction: () => this.ws.go('题库详情', item.paper.id)})
      Text(item.paper.name).fontSize(21).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
      LineText({text: (item.paper.chapter ? item.paper.chapter + ' · ' : '') + '可练习 ' + item.total + ' 题',
        dark: this.dark})
      Row() {
        Metric({label: '已关联', value: String(item.linked), dark: this.dark}).layoutWeight(1)
        Metric({label: '已作答', value: String(item.attempted), dark: this.dark}).layoutWeight(1)
        Metric({label: '到期复习', value: String(item.due), dark: this.dark, colorful: !!item.due}).layoutWeight(1)
      }.width('100%')
      Progress({value: item.attempted, total: item.total, type: ProgressType.Linear})
        .width('100%').style({strokeWidth: 7}).color(accent(this.dark)).backgroundColor(pale(this.dark))
      if (item.due) {
        Action({label: '复习本卷 · ' + item.due + ' 题', tag: 'paper-due', dark: this.dark,
          onTap: () => this.ws.compose('到期', item.paper.id, '', item.due)})
      }
    }.padding(18).borderRadius(18).backgroundColor(panel(this.dark)).width('100%').alignItems(HorizontalAlign.Start)
    if (item.linked < item.total) {
      LineText({text: (item.total - item.linked) + ' 题未关联当前学习范围。已用过的题目会保留原记录。', dark: this.dark})
      if (this.ws.space.state !== '已归档') {
        Action({label: '用本卷调整计划', tag: 'paper-adjust', kind: 'soft', dark: this.dark,
          onTap: () => this.ws.go('AI 规划', 'paper', item.paper.id)})
      }
    }
    if (item.points.length) {
      SectionTitle({title: '关联知识点 · ' + item.points.length, dark: this.dark})
      ForEach(item.points.slice(this.start, this.start + this.pageSize), (t: PaperPoint) => {
        ItemRow({title: t.title, subtitle: this.status(t), showIcon: false, dark: this.dark, tag: 'paper-point-' + t.id,
          onTap: () => this.ws.go('知识点详情', t.id)})
      }, (t: PaperPoint) => item.paper.id + '/' + t.id)
      if (item.points.length > this.pageSize) {
        Row({space: 8}) {
          Action({label: '上一页', compact: true, kind: 'neutral', dark: this.dark, disabled: !this.start,
            onTap: () => this.change(this.index, this.start - this.pageSize)})
          Text((Math.floor(this.start / this.pageSize) + 1) + ' / ' + Math.ceil(item.points.length / this.pageSize))
            .layoutWeight(1).textAlign(TextAlign.Center).fontSize(14).fontColor(dim(this.dark))
          Action({label: '下一页', compact: true, kind: 'soft', dark: this.dark,
            disabled: this.start + this.pageSize >= item.points.length, onTap: () => this.change(this.index, this.start + this.pageSize)})
        }.width('100%')
      }
    }
    LineText({text: '只统计本卷当前可练习的题目。重复作答按一题计，背题和预读不计入。知识点的下一项任务可使用多套试卷。',
      dark: this.dark})
  }

  build() {
    Column({space: 14}) {
      if (this.rows.length > 1) {
        DropChoice({title: '试卷', labels: this.labels, selected: this.index, tag: 'progress-paper', dark: this.dark,
          choose: (i: number) => this.change(i, 0)})
      }
      if (!this.rows.length) {
        LineText({text: '当前空间没有可练习的试卷。', dark: this.dark})
      }
      ForEach(this.rows.slice(this.index, this.index + 1), (item: PaperProgress) => {
        this.OnePaper(item)
      }, (r: PaperProgress) => r.paper.id + '/' + this.start)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
