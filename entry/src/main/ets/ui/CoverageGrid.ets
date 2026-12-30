import { Workspace } from '../services/Workspace';
import { Coverage } from '../domain/Bank';
import { Space, TYPES, DIFFICULTY } from '../domain/Types';
import { questionName } from '../model/Validation';
import { saveMinima } from '../domain/LocalCatalog';
import { Action, LineText, Field, ink, dim, accent, pale, layer, sand, warn, pressEffect } from './Controls';

@Component
export struct CoverageGrid {
  @ObjectLink ws: Workspace;
  @Prop row: Coverage;
  @Prop dark: boolean = false;
  @State private selected: number = -1;
  @State private group: number = -1;
  @State private values: number[] = [];
  saved: () => void = () => {};
  dirty: (changed: boolean) => void = () => {};

  aboutToAppear(): void { this.reset(); }

  private reset(): void {
    this.values = this.row.topic.minima?.slice() || this.row.cells.map(() => 0);
    this.selected = -1;
    this.group = -1;
    this.dirty(false);
  }

  private total(): number { return this.values.reduce((sum: number, n: number) => sum + n, 0); }

  private changed(): boolean {
    return this.values.some((n: number, i: number) => n !== (this.row.topic.minima?.[i] || 0));
  }

  private set(n: string): void {
    const next = this.values.slice();
    next[this.selected] = Number(n);
    this.values = next;
    this.dirty(this.changed());
  }

  private save(): void {
    if (!this.changed() || this.total() > this.row.topic.target) return;
    if (this.ws.commit((s: Space) => saveMinima(s, this.row.topic.id, this.values), '最低题量已保存，可从计划版本回退。')) {
      this.dirty(false);
      this.saved();
    }
  }

  private name(i: number): string {
    return DIFFICULTY[i % DIFFICULTY.length] + questionName(TYPES[Math.floor(i / DIFFICULTY.length)]);
  }

  private deficit(i: number): number { return Math.max(0, this.values[i] - this.row.cells[i]); }

  @Builder
  Cell(i: number) {
    Text(this.row.cells[i] + ' / ' + this.values[i]).layoutWeight(1).height(44)
      .fontSize(14).maxFontScale(1.18).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
      .fontColor(this.selected === i ? accent(this.dark) : this.deficit(i) ? warn(this.dark) : ink(this.dark))
      .backgroundColor(this.selected === i ? pale(this.dark) : this.deficit(i) ? sand(this.dark) : layer(this.dark))
      .border({width: 1, color: this.selected === i ? accent(this.dark) : Color.Transparent, radius: 10})
      .animation({duration: this.ws.prefs.motion ? 150 : 0, curve: Curve.EaseOut})
      .clickEffect(pressEffect(this.ws.prefs.motion))
      .accessibilityText(this.name(i) + '，可练 ' + this.row.cells[i] + ' 题，最低 ' + this.values[i] + ' 题')
      .id('coverage-' + this.row.topic.id + '-' + i)
      .onClick(() => { this.selected = i; })
  }

  build() {
    Column({space: 8}) {
      LineText({text: this.group < 0 ? '可练题量 / 最低题量　先选择要调整的题型。' : '选择难度，再填写最低题量。0 表示不限。', dark: this.dark})
      Row({space: 5}) {
        Text('题型').fontSize(13).fontColor(dim(this.dark)).width(46)
        ForEach(DIFFICULTY, (level: string) => {
          Text(level).fontSize(14).fontColor(dim(this.dark)).layoutWeight(1).textAlign(TextAlign.Center)
        })
      }.width('100%')
      if (this.group < 0) {
        ForEach(TYPES, (type: string, i: number) => {
          Row({space: 5}) {
            Text(questionName(type)).fontSize(14).fontColor(ink(this.dark)).width(46)
            ForEach(DIFFICULTY, (level: string, j: number) => {
              Text(this.row.cells[i * 3 + j] + ' / ' + this.values[i * 3 + j]).layoutWeight(1).height(44)
                .fontSize(14).textAlign(TextAlign.Center)
                .fontColor(this.deficit(i * 3 + j) ? warn(this.dark) : ink(this.dark))
                .backgroundColor(this.deficit(i * 3 + j) ? sand(this.dark) : layer(this.dark)).borderRadius(10)
            }, (level: string) => level)
          }.width('100%').clickEffect(pressEffect(this.ws.prefs.motion))
            .id('coverage-type-' + type).accessibilityGroup(true).onClick(() => { this.group = i; })
        }, (type: string) => type)
      } else {
        Row({space: 5}) {
          Text(questionName(TYPES[this.group])).fontSize(14).fontColor(ink(this.dark)).width(46)
          ForEach(DIFFICULTY, (level: string, j: number) => {
            this.Cell(this.group * DIFFICULTY.length + j)
          }, (level: string) => level)
        }.width('100%')
        Action({label: '更换题型', kind: 'text', dark: this.dark, compact: true,
          onTap: () => { this.group = -1; this.selected = -1; }})
      }
      if (this.selected >= 0) {
        Field({title: this.name(this.selected) + '最低题量', value: String(this.values[this.selected]),
          numeric: true, max: 3, dark: this.dark, tag: 'coverage-minimum', edit: (v: string) => this.set(v)})
        if (!this.changed() && this.deficit(this.selected) && !this.row.topic.skipped) {
          Action({label: '定向补题 · ' + Math.min(60, this.deficit(this.selected)) + ' 题', dark: this.dark, kind: 'soft',
            onTap: () => this.ws.go('AI 出题', this.row.topic.id, 'cell-' + this.selected)})
        }
      }
      if (this.changed()) {
        LineText({text: '已分配 ' + this.total() + ' / ' + this.row.topic.target +
          (this.total() > this.row.topic.target ? ' 题，超过目标题量。' : ' 题。保存会新增计划版本，保留原日程与作答。'),
          tone: this.total() > this.row.topic.target ? 'warn' : '', dark: this.dark})
        Row({space: 8}) {
          Action({label: '重置', dark: this.dark, kind: 'neutral', onTap: () => this.reset()}).layoutWeight(1)
          Action({label: '保存最低题量', dark: this.dark, disabled: this.total() > this.row.topic.target,
            onTap: () => this.save()}).layoutWeight(2)
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
