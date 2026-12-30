import { manualPosition } from '../domain/TextIndex';
import { Workspace } from '../services/Workspace';
import { Chunk, Source } from '../domain/Types';
import { cite, searchChunks, chunkOf } from '../domain/Library';
import { planExcerptLimit } from '../domain/PlanningAI';
import { ReadingHint, recommendedEvidence, referenceAlert } from '../domain/PlanningGuide';
import { brief } from '../domain/Common';
import { Action, ItemRow, SectionTitle, LineText, Field, Hint } from './Controls';

@Component
export struct PlanEvidence {
  @ObjectLink ws: Workspace;
  @Prop chosen: string[] = [];
  @Prop offsets: number[] = [];
  @Prop papers: string[] = [];
  retrieve: () => void = () => {};
  @Prop dark: boolean = false;
  @State private query: string = '';
  @State private shown: number = 0;
  @Link expanded: boolean;
  private hints: ReadingHint[] = [];
  @State private source: string = '';
  @State private filesShown: number = 0;
  @State private fileList: boolean = false;
  change: (ids: string[], offsets?: number[]) => void = () => {};
  next: () => void = () => {};
  previous: () => void = () => {};
  private files: Source[] = [];

  aboutToAppear(): void {
    this.hints = recommendedEvidence(this.ws.space, this.papers);
    this.files = this.ws.space.sources.filter((s: Source) => !s.archived).reverse();
  }

  private title(): string {
    return this.files.find((f: Source) => f.id === this.source)?.name || '全部资料';
  }

  private select(id: string): void {
    this.source = id;
    this.shown = 0;
    this.query = '';
    this.fileList = false;
  }

  private choices(): Chunk[] {
    return searchChunks(this.ws.space, this.query, this.source, this.shown + this.chosen.length + 5)
      .filter((c: Chunk) => !this.chosen.includes(c.id));
  }

  private add(c: Chunk): void {
    if (this.chosen.length >= 6 || this.chosen.includes(c.id)) return;
    const offsets = this.chosen.map((id: string, i: number) => this.offsets[i] || 0);
    this.change(this.chosen.concat([c.id]), offsets.concat([manualPosition(c, this.query)]));
    this.ws.jump();
    this.expanded = false;
  }

  private verify(): void {
    const risk = referenceAlert(this.ws.space, this.chosen, this.offsets);
    if (!risk) { this.next(); return; }
    this.getUIContext().showAlertDialog({title: '原文和目标是否适用？',
      message: risk + '\n可以更换片段，也可以继续预览。生成内容仍需核对。',
      primaryButton: {value: '重新选段', action: () => {}},
      secondaryButton: {value: '继续预览', action: this.next}});
  }

  private useHints(): void {
    this.change(this.hints.map((hint: ReadingHint) => hint.id), this.hints.map((hint: ReadingHint) => hint.offset || 0));
    this.ws.jump();
  }

  @Builder
  Suggestions() {
    LineText({text: '已在本机找到以下片段。选择后可移除，预览确认才会发送。', dark: this.dark})
    ForEach(this.hints, (hint: ReadingHint) => {
      Column({space: 6}) {
        LineText({text: hint.reason + ' · ' + cite(this.ws.space, hint.id), dark: this.dark, tone: 'accent'})
        LineText({text: brief(chunkOf(this.ws.space, hint.id)?.text.slice(hint.offset || 0) || '', 64), dark: this.dark})
      }.width('100%').alignItems(HorizontalAlign.Start)
    }, (hint: ReadingHint) => hint.id)
    Action({label: this.hints.length === 1 ? '选用这段原文' : '选用这 ' + this.hints.length + ' 段原文',
      tag: 'plan-recommended', dark: this.dark, onTap: () => this.useHints()})
  }

  @Builder
  Picker(rows: Chunk[]) {
    if (this.files.length > 1) {
      ItemRow({title: this.title(), showIcon: false, value: this.fileList ? '收起' : '切换资料', dark: this.dark,
        onTap: () => { this.fileList = !this.fileList; }})
    }
    if (this.fileList) {
      Action({label: '全部资料', kind: 'text', dark: this.dark, onTap: () => this.select('')})
      ForEach(this.files.slice(this.filesShown, this.filesShown + 4), (f: Source) => {
        ItemRow({title: f.name, subtitle: f.tag + ' · v' + f.version, showIcon: false, dark: this.dark,
          onTap: () => this.select(f.id)})
      }, (f: Source) => f.id)
      if (this.filesShown > 0) {
        Action({label: '上一页', dark: this.dark, kind: 'text', onTap: () => { this.filesShown -= 4; }})
      }
      if (this.filesShown + 4 < this.files.length) {
        Action({label: '下一页', dark: this.dark, kind: 'text', onTap: () => { this.filesShown += 4; }})
      }
    } else {
      Field({hint: '搜索章节或正文', value: this.query, dark: this.dark,
        edit: (x: string) => { this.query = x; this.shown = 0; }})
      if (!rows.length) { Hint({text: '没有其他匹配原文。请切换资料或换个关键词。', dark: this.dark}) }
      ForEach(rows.slice(this.shown, this.shown + 4), (c: Chunk, i: number) => {
        ItemRow({title: brief(c.text.slice(manualPosition(c, this.query)), 90), subtitle: cite(this.ws.space, c.id), value: '选择',
          arrow: false, showIcon: false, dark: this.dark, tag: 'plan-excerpt-' + i, onTap: () => this.add(c)})
      }, (c: Chunk) => c.id + '/' + manualPosition(c, this.query))
      if (this.shown > 0) {
        Action({label: '上一页', dark: this.dark, kind: 'text', onTap: () => { this.shown -= 4; }})
      }
      if (rows.length > this.shown + 4) {
        Action({label: '下一页', dark: this.dark, kind: 'text', onTap: () => { this.shown += 4; }})
      }
    }
  }

  build() {
    Column({space: 9}) {
      if (this.expanded) {
        SectionTitle({title: '选择一段原文', action: '返回', dark: this.dark,
          onAction: () => { this.expanded = false; }})
        this.Picker(this.choices())
      } else {
        SectionTitle({title: '参考哪些资料？', action: this.chosen.length ? '继续检索' : '添加资料', dark: this.dark,
          onAction: () => {
            if (this.chosen.length) this.retrieve();
            else this.ws.go('添加资料', '', 'goal');
          }})
        if (this.files.length && !this.chosen.length) {
          Action({label: this.papers.length ? '用试卷内容查找教材' : '按目标查找相关原文', tag: 'plan-retrieve',
            dark: this.dark, kind: 'soft', onTap: this.retrieve})
        }
        if (!this.chosen.length) {
          if (this.hints.length) { this.Suggestions() }
          else { LineText({text: '可以直接按目标拟定，也可先导入自己的教材或大纲。', dark: this.dark}) }
        } else {
          if (referenceAlert(this.ws.space, this.chosen, this.offsets)) {
            Hint({text: referenceAlert(this.ws.space, this.chosen, this.offsets), dark: this.dark, warning: true})
          }
          ForEach(this.chosen, (id: string, i: number) => {
            ItemRow({title: (i + 1) + '. ' + brief(chunkOf(this.ws.space, id)?.text.slice(this.offsets[i] || 0) || '原文已失效', 76),
              subtitle: cite(this.ws.space, id), value: '移除', showIcon: false, arrow: false, dark: this.dark,
              onTap: () => this.change(this.chosen.filter((key: string) => key !== id))})
          }, (id: string, i: number) => id + '/' + i)
          LineText({text: '已选 ' + this.chosen.length + ' / 6 段，从选中位置起每段最多附上 ' +
            planExcerptLimit(this.chosen.length) + ' 字。发送前可查看完整正文。', dark: this.dark})
        }
        if (this.files.length && this.chosen.length < 6) {
          Action({label: this.chosen.length ? '再选一段' : '选择原文片段',
            tag: 'plan-sources', dark: this.dark, kind: 'soft', onTap: () => { this.shown = 0; this.expanded = true; this.ws.jump(); }})
        }
        Action({label: this.chosen.length ? '预览规划请求' : '不附材料，预览请求', tag: 'plan-request',
          kind: this.hints.length && !this.chosen.length ? 'neutral' : 'primary', dark: this.dark, onTap: () => this.verify()})
        Action({label: '上一步', kind: 'text', dark: this.dark, onTap: this.previous})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
