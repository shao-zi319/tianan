import { ResponseItem } from '../domain/Types';
import { answered, scoreItems } from '../domain/Practice';
import { pointsLabel, scoreLabel } from '../model/Feedback';
import { accent, dim, ink, layer, panel, pale, pressEffect } from './Controls';
import { shoreSurface } from './ShoreSurface';

export function wrongTone(dark: boolean): string { return dark ? '#FFAAA7' : '#AB2929'; }
export function rightTone(dark: boolean): string { return dark ? '#8FE8AB' : '#146436'; }
export function pendingColor(dark: boolean): string { return dark ? '#483A1B' : '#FFF2C2'; }
export function wrongColor(dark: boolean): string { return dark ? '#492528' : '#FFE5E5'; }

export function answerLegend(items: ResponseItem[]): string {
  return '绿色 正确　黄色 半对　红色 错误' +
    (items.some((a: ResponseItem) => a.verdict === 'self') ? '　灰色 待自评' : '');
}

export function answerColor(item: ResponseItem, dark: boolean, recite: boolean = false): string {
  if (item.verdict === 'right') return pale(dark);
  if (item.verdict === 'wrong') return wrongColor(dark);
  if (item.verdict === 'partial') return pendingColor(dark);
  if (item.verdict === 'self') return layer(dark);
  return (recite ? item.seen : answered(item)) ? pale(dark) : layer(dark);
}

export function answerTone(item: ResponseItem, dark: boolean, current: boolean = false): string {
  if (item.verdict === 'wrong') return wrongTone(dark);
  if (item.verdict === 'partial') return dark ? '#FFDA86' : '#895600';
  return current || item.verdict === 'right' ? accent(dark) : ink(dark);
}

export function answerLabel(item: ResponseItem, recite: boolean = false): string {
  if (item.verdict === 'self') return '待自评';
  if (item.verdict === 'partial') return '部分正确';
  if (item.verdict === 'right') return item.assisted ? '辅助后答对' : '正确';
  if (item.verdict === 'wrong') return answered(item) ? '错误' : '未答计错';
  if (recite) return item.seen ? '已看' : '未看';
  return answered(item) ? '已答' : '未答';
}

@Component
export struct QuizCard {
  @Prop dark: boolean = false;
  @Prop motion: boolean = true;
  @Prop portrait: boolean = false;
  @Prop compact: boolean = false;
  @Prop wide: boolean = false;
  @Prop reviewing: boolean = false;
  @Prop recite: boolean = false;
  @Prop items: ResponseItem[];
  @Prop @Watch('follow') cursor: number = 0;
  @Link expanded: boolean;
  private card: Scroller = new Scroller();
  jump: (index: number) => void = () => {};
  onToggle: () => void = () => {};

  private follow(): void {
    if (this.portrait && !this.expanded) return;
    this.card.scrollToIndex(this.cursor, false, ScrollAlign.AUTO);
  }

  private progress(): number {
    if (this.reviewing && !this.recite) return scoreItems(this.items).points;
    return this.items.filter((a: ResponseItem) => this.recite ? a.seen : answered(a)).length;
  }

  private count(): string {
    if (this.reviewing && !this.recite) {
      const sc = scoreItems(this.items);
      if (this.portrait) return scoreLabel(sc.points, this.items.length, sc.graded);
      return this.wide ? '答对 ' + sc.points + ' / ' + this.items.length + ' 题' : pointsLabel(sc.points, sc.graded);
    }
    return (this.recite ? '已看 ' : '已答 ') + this.progress() + ' / ' + this.items.length;
  }

  @Builder
  Numbers() {
    Grid(this.card) {
      ForEach(this.items, (a: ResponseItem, i: number) => {
        GridItem() {
          Button(String(i + 1), {type: ButtonType.Normal}).width('100%').height(44).padding(0)
            .borderRadius(12).fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor(answerTone(this.items[i], this.dark, this.cursor === i))
            .backgroundColor(answerColor(this.items[i], this.dark, this.recite))
            .border({width: this.cursor === i ? 2 : 0, radius: 12,
              color: this.items[i].verdict === 'wrong' ? wrongTone(this.dark) : accent(this.dark)})
            .clickEffect(pressEffect(this.motion))
            .id('jump-' + i).accessibilityText('第' + (i + 1) + '题，' +
              answerLabel(this.items[i], this.recite) + (this.cursor === i ? '，当前题' : ''))
            .onClick(() => this.jump(i))
        }
      }, (a: ResponseItem, i: number) => i + '-' + a.key)
    }.columnsTemplate(this.portrait ? 'repeat(10, 1fr)' : this.compact && this.wide ? 'repeat(4, 1fr)' : 'repeat(5, 1fr)')
      .columnsGap(8).rowsGap(10).width('100%').layoutWeight(1).scrollBar(BarState.Auto)
      .onSizeChange(() => { this.follow(); })
    if (this.reviewing && !this.recite) {
      Text(answerLegend(this.items)).fontColor(dim(this.dark)).fontSize(13)
    }
  }

  build() {
    Column({space: this.portrait ? 12 : 16}) {
      Row({space: 6}) {
        if (!this.portrait) {
          Text(this.reviewing ? '答题结果' : '答题卡').fontSize(19).maxFontScale(1.25)
            .fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).layoutWeight(1)
        }
        Text(this.count()).fontSize(this.portrait ? 18 : 14).maxFontScale(1.25).fontColor(dim(this.dark))
          .maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis}).flexShrink(1)
        if (this.portrait) {
          Blank()
          Button(this.expanded ? '收起答题卡  ↑' : '展开答题卡  ↓', {type: ButtonType.Normal})
            .id('portrait-card-toggle').fontSize(18).fontColor(accent(this.dark)).height(46)
            .backgroundColor(Color.Transparent).clickEffect(pressEffect(this.motion)).onClick(this.onToggle)
        }
      }.width('100%')
      Progress({value: this.progress() * 2, total: Math.max(1, this.reviewing && !this.recite ?
        scoreItems(this.items).graded : this.items.length) * 2, type: ProgressType.Linear})
        .width('100%').color(accent(this.dark)).backgroundColor(layer(this.dark))
        .style({strokeWidth: this.portrait ? 7 : 6, enableSmoothEffect: this.motion})
      if (this.portrait) {
        if (this.expanded) {
          Column({space: 12}) { this.Numbers() }
            .width('100%').height(Math.min(4, Math.ceil(this.items.length / 10)) * 54 + 32)
        }
      } else {
        this.Numbers()
      }
    }.width('100%').height(this.portrait ? 'auto' : '100%')
      .padding(this.portrait ? {left: 24, right: 24, top: 12, bottom: 20} : this.compact && this.wide ? 14 : 22)
      .backgroundColor(this.wide ? Color.Transparent : panel(this.dark)).borderRadius(24)
      .attributeModifier(this.wide ? shoreSurface(this.dark, this.motion, false) : undefined)
      .alignItems(HorizontalAlign.Start)
  }
}
