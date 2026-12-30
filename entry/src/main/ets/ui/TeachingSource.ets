import { Workspace } from '../services/Workspace';
import { Chunk } from '../domain/Types';
import { searchChunks, chunkOf, cite } from '../domain/Library';
import { brief } from '../domain/Common';
import { Action, SectionTitle, Field, LineText, ItemRow } from './Controls';

@Component
export struct TeachingSource {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop chosen: string = '';
  @Prop suggestion: string = '';
  @State private term: string = '';
  @State private end: number = 3;
  @State private rows: Chunk[] = [];
  change: (id: string) => void = () => {};
  close: () => void = () => {};

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    const rows = searchChunks(this.ws.space, this.term, '', this.end + 2);
    if (!this.term && this.suggestion) {
      const preferred = chunkOf(this.ws.space, this.suggestion);
      if (preferred) this.rows = [preferred].concat(rows.filter((c: Chunk) => c.id !== preferred.id));
      else this.rows = rows;
    } else this.rows = rows;
  }

  build() {
    Column({space: 12}) {
      SectionTitle({title: '选择本机资料', action: '返回', dark: this.dark, onAction: this.close})
      if (this.chosen) {
        LineText({text: cite(this.ws.space, this.chosen), dark: this.dark, tone: 'accent'})
        Action({label: '不附原文', dark: this.dark, kind: 'soft', onTap: () => this.change('')})
      }
      Field({hint: '搜索原文', value: this.term, dark: this.dark, edit: (v: string) => {
        this.term = v; this.end = 3; this.refresh();
      }})
      ForEach(this.rows.slice(this.end - 3, this.end), (c: Chunk) => {
        ItemRow({title: brief(c.text, 100), subtitle: cite(this.ws.space, c.id), dark: this.dark,
          value: c.id === this.chosen ? '已选' : c.id === this.suggestion ? '推荐' : '选用', showIcon: false,
          onTap: () => this.change(c.id)})
      }, (c: Chunk) => c.id)
      if (!this.rows.length) { LineText({text: this.term ? '没有找到对应段落。' : '请先在资料库添加可阅读的资料。', dark: this.dark}) }
      if (this.end > 3 || this.rows.length > this.end) {
        Row({space: 10}) {
          Action({label: '上一组', kind: 'soft', dark: this.dark, disabled: this.end <= 3, onTap: () => {
            this.end = Math.max(3, this.end - 3); this.refresh(); this.ws.jump();
          }}).layoutWeight(1)
          Action({label: '下一组', kind: 'soft', dark: this.dark, disabled: this.rows.length <= this.end, onTap: () => {
            if (this.end < this.rows.length) { this.end += 3; this.refresh(); this.ws.jump(); }
          }}).layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
