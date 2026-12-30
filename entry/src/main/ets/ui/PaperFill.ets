import { Edition, ResponseItem } from '../domain/Types';
import { fillParts, fillState, stemTokens, StemToken, richFill } from '../model/Feedback';
import { IllustratedStem } from '../pages/IllustratedStem';
import { ReviewText } from '../pages/ReviewText';
import { ink, dim, accent, panel, edge, layer, warn, sand, danger, rose, pale } from './Controls';

@Component
export struct PaperFill {
  @Prop q: Edition;
  @Prop item: ResponseItem;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @Prop portrait: boolean = false;
  @Prop revealed: boolean = false;
  @Prop reciting: boolean = false;
  input: (s: string, slot: number) => void = () => {};

  private state(slot: number, key: string): string {
    if (this.reciting) return key ? 'right' : 'idle';
    const value = this.item.blanks[slot] || '';
    if (this.revealed && !value.trim()) return 'missing';
    const checked = this.item.checked && this.q.answerSource !== 'student_reference';
    return fillState(value, key, checked);
  }

  private color(state: string): string {
    if (state === 'right') return this.dark ? '#8FE8AB' : '#146436';
    if (state === 'wrong') return danger(this.dark);
    if (state === 'missing') return warn(this.dark);
    return state === 'selected' ? accent(this.dark) : ink(this.dark);
  }

  private fill(state: string): string {
    if (state === 'right') return this.dark ? '#163B2A' : '#DEFAE6';
    if (state === 'wrong') return rose(this.dark);
    if (state === 'missing') return sand(this.dark);
    if (state === 'selected') return pale(this.dark);
    return this.wide ? layer(this.dark) : panel(this.dark);
  }

  private answer(slot: number, key: string): string {
    if (this.reciting) return key || '未提供';
    return this.item.blanks[slot]?.trim() || '未填';
  }

  private font(): number { return this.portrait ? 26 : 21; }

  @Builder
  Slot(slot: number, key: string) {
    if (this.revealed) {
      Text(this.answer(slot, key)).fontColor(this.color(this.state(slot, key)))
        .fontSize(this.font()).fontWeight(FontWeight.Medium).lineHeight(this.font() + 12)
        .padding({left: 10, right: 10, top: 4, bottom: 4}).flexShrink(1).margin(3)
        .backgroundColor(this.fill(this.state(slot, key))).borderRadius(10).id('blank-' + slot)
        .accessibilityText('第' + (slot + 1) + '空 ' + this.answer(slot, key))
    } else {
      TextInput({text: this.item.blanks[slot], placeholder: '填空'})
        .id('blank-' + slot).height(this.portrait ? 52 : 44).padding({left: 6, right: 6}).borderRadius(10)
        .fontSize(this.font()).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center).maxLength(1000)
        .placeholderFont({size: this.font(), weight: FontWeight.Medium}).placeholderColor(dim(this.dark))
        .caretColor(accent(this.dark)).fontColor(ink(this.dark))
        .width(Math.max(this.portrait ? 96 : 80, 24 + (this.item.blanks[slot]?.length || 0) * this.font()))
        .constraintSize({maxWidth: '100%'}).flexShrink(1).margin(3).backgroundColor(this.fill('idle'))
        .border({width: 1, color: this.item.blanks[slot]?.trim() ? accent(this.dark) : edge(this.dark)})
        .accessibilityText('第' + (slot + 1) + '空')
        .onChange((value: string) => this.input(value, slot))
    }
  }

  @Builder
  Reference(slot: number, key: string) {
    if (this.revealed && !this.reciting && key && this.q.answerSource !== 'student_reference' &&
      this.state(slot, key) !== 'right') {
      Row({space: 8}) {
        Text('第' + (slot + 1) + '空').fontSize(15).fontColor(dim(this.dark)).flexShrink(0)
        ReviewText({content: key, textSize: 18, dark: this.dark, tone: this.color('right')})
          .layoutWeight(1).id('blank-key-' + slot)
          .padding({left: 10, right: 10, top: 3, bottom: 3}).backgroundColor(this.fill('right')).borderRadius(10)
      }.width('100%')
    }
  }

  build() {
    Column({space: 10}) {
      if (richFill(this.q) || this.q.stem.length > 240 || /[a-zA-Z] [a-zA-Z]|\n/.test(this.q.stem)) {
        IllustratedStem({question: this.q, dark: this.dark, textSize: this.font()})
        if (!this.reciting) {
          ForEach(fillParts(this.q), (part: string, i: number) => {
            if (i % 2 === 1) {
              Row({space: 8}) {
                Text('第' + ((i + 1) / 2) + '空').fontSize(15).fontColor(dim(this.dark)).flexShrink(0)
                this.Slot((i - 1) / 2, part)
              }.width('100%')
            }
          }, (part: string, i: number) => this.q.key + '-' + i)
        }
      } else {
        Flex({wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center}) {
          ForEach(stemTokens(fillParts(this.q)), (token: StemToken, i: number) => {
            if (token.slot < 0) {
              Text(token.text + token.suffix).fontColor(ink(this.dark)).fontSize(this.font())
                .fontWeight(FontWeight.Medium).lineHeight(this.font() + 12)
            } else {
              Row() {
                this.Slot(token.slot, token.text)
                if (token.suffix) {
                  Text(token.suffix).fontColor(ink(this.dark)).fontSize(this.font())
                    .fontWeight(FontWeight.Medium).lineHeight(this.font() + 12).flexShrink(0)
                }
              }.constraintSize({maxWidth: '100%'}).alignItems(VerticalAlign.Center)
            }
          }, (token: StemToken, i: number) => this.q.key + '-' + i)
        }.width('100%')
      }
      if (this.revealed && !this.reciting) {
        ForEach(fillParts(this.q), (part: string, i: number) => {
          if (i % 2 === 1) { this.Reference((i - 1) / 2, part) }
        }, (part: string, i: number) => this.q.key + '-' + i)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
