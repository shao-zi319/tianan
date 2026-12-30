import { Workspace } from '../services/Workspace';
import { PaperCandidate, MAX_PLAN_PAPERS, MAX_PLAN_QUESTIONS } from '../domain/PaperPlanning';
import { normalized } from '../domain/Common';
import { Action, Field, ItemRow, LineText, SectionTitle, dim } from './Controls';

@Component
export struct PlanPapers {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop choices: PaperCandidate[] = [];
  @Prop initial: string[] = [];
  @State private selected: string[] = [];
  @State private query: string = '';
  @State private start: number = 0;
  apply: (ids: string[]) => void = () => {};
  close: () => void = () => {};

  aboutToAppear(): void { this.selected = this.initial.slice(); }

  private matching(): PaperCandidate[] {
    const needle = normalized(this.query);
    return this.choices.filter((item: PaperCandidate) => !needle ||
      normalized(item.name + ' ' + item.course + ' ' + (item.remote ? '远端题库' : '本机')).includes(needle));
  }

  private count(): number {
    return this.choices.reduce((n: number, p: PaperCandidate) => this.selected.includes(p.id) ? n + p.count : n, 0);
  }

  private toggle(p: PaperCandidate): void {
    if (this.selected.includes(p.id)) this.selected = this.selected.filter((id: string) => id !== p.id);
    else if (this.selected.length >= MAX_PLAN_PAPERS || this.count() + p.count > MAX_PLAN_QUESTIONS) {
      this.ws.toast('最多选择 30 套、2000 题。');
    } else this.selected = this.selected.concat([p.id]);
  }

  build() {
    Column({space: 12}) {
      SectionTitle({title: '用哪些试卷规划？', action: '取消', dark: this.dark, onAction: () => this.close()})
      LineText({text: '仅使用已核验、可练习的题目。已经关联或作答过的题只供参考，保留原有知识点和成绩。', dark: this.dark})
      if (this.choices.length > 4) {
        Field({value: this.query, hint: '搜索课程、试卷或输入“远端”', tag: 'plan-paper-search', dark: this.dark,
          edit: (v: string) => { this.query = v; this.start = 0; }})
      }
      ForEach(this.matching().slice(this.start, this.start + 4), (p: PaperCandidate) => {
        ItemRow({title: p.name, subtitle: (p.remote ? '远端已下载 · ' : '') + (p.course ? p.course + ' · ' : '') +
          p.count + ' 题 · ' + (p.fresh ? '可关联 ' + p.fresh + ' 题' : '仅供参考'),
          showIcon: false, arrow: false, value: this.selected.includes(p.id) ? '✓ 已选' : '选择', tag: 'plan-paper-' + p.id,
          dark: this.dark, onTap: () => this.toggle(p)})
      }, (p: PaperCandidate) => p.id + '/' + this.selected.includes(p.id))
      if (!this.matching().length) { LineText({text: '暂无匹配的试卷。', dark: this.dark}) }
      if (this.matching().length > 4) {
        Row({space: 10}) {
          Action({label: '上一页', kind: 'neutral', disabled: !this.start, dark: this.dark,
            onTap: () => { this.start -= 4; this.ws.jump(); }}).layoutWeight(1)
          Text((this.start / 4 + 1) + ' / ' + Math.ceil(this.matching().length / 4)).fontColor(dim(this.dark)).fontSize(14)
          Action({label: '下一页', kind: 'soft', disabled: this.start + 4 >= this.matching().length, dark: this.dark,
            onTap: () => { this.start += 4; this.ws.jump(); }}).layoutWeight(1)
        }.width('100%')
      }
      Action({label: this.selected.length ? '使用 ' + this.selected.length + ' 套 · ' + this.count() + ' 题' : '不使用题库',
        tag: 'plan-paper-apply', dark: this.dark, onTap: () => this.apply(this.selected.slice())})
      if (this.selected.length) {
        Action({label: '全部取消选择', kind: 'text', dark: this.dark, onTap: () => { this.selected = []; }})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
