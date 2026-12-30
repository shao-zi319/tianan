import { Lesson, lessonSteps } from '../domain/Lesson';
import { ReviewText } from '../pages/ReviewText';
import { Action, LineText, SectionTitle, accent, panel, layer, pale, ink, dim } from './Controls';

@Component
export struct LessonSteps {
  @Prop unit: Lesson;
  @Prop dark: boolean = false;
  @Prop motion: boolean = true;
  @Prop wide: boolean = false;
  @Link step: number;
  @State private hint: boolean = false;

  private steps(): string[] { return lessonSteps(this.unit); }
  private heading(): string {
    if (this.unit.demo === '概念图') return '展开知识分支';
    if (this.unit.demo === '流程图') return '跟着流程走一遍';
    if (this.unit.demo === '对照表') return '逐项对比';
    return '分步拆解';
  }

  private reveal(): void {
    if (this.step >= this.steps().length) this.step = 0;
    else this.step++;
  }

  private enter(): TransitionEffect {
    if (!this.motion) return TransitionEffect.IDENTITY;
    return TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 12}))
      .animation({duration: 220, curve: Curve.EaseOut});
  }

  @Builder
  Flow(text: string, index: number) {
    Column({space: 6}) {
      if (index > 0) {
        Text('↓').fontSize(22).fontWeight(FontWeight.Medium).fontColor(accent(this.dark))
      }
      ReviewText({content: text, dark: this.dark, textSize: 16})
        .width('100%').padding(14).backgroundColor(index + 1 === this.step ? pale(this.dark) : layer(this.dark)).borderRadius(14)
    }.width('100%').transition(this.enter())
  }

  @Builder
  Table(text: string, index: number) {
    Row({space: 10}) {
      Text(text.includes('｜') ? text.split('｜')[0] : String(index + 1))
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor(accent(this.dark)).layoutWeight(1)
      ReviewText({content: text.includes('｜') ? text.slice(text.indexOf('｜') + 1) : text,
        dark: this.dark, textSize: 16}).layoutWeight(2)
    }.width('100%').padding(14).borderRadius(12).backgroundColor(index % 2 ? layer(this.dark) : pale(this.dark))
      .transition(this.enter())
  }

  @Builder
  Numbered(text: string, index: number) {
    Row({space: 12}) {
      Text(String(index + 1)).height(30).width(30).textAlign(TextAlign.Center).borderRadius(15)
        .fontWeight(FontWeight.Medium).fontSize(15).fontColor(accent(this.dark)).backgroundColor(pale(this.dark))
      ReviewText({content: text, dark: this.dark, textSize: 16}).layoutWeight(1)
    }.width('100%').alignItems(VerticalAlign.Top).transition(this.enter())
  }

  @Builder
  Branches() {
    Column() {
      Text(this.unit.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor(accent(this.dark))
        .padding(12).backgroundColor(pale(this.dark)).borderRadius(12)
      if (this.step) {
        Row().height(18).width(2).backgroundColor(accent(this.dark))
        Row().height(2).width('50%').backgroundColor(accent(this.dark))
        Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween}) {
          ForEach(this.steps().slice(0, this.step), (text: string, i: number) => {
            Column() {
              Row().height(16).width(2).backgroundColor(accent(this.dark))
              ReviewText({content: text, dark: this.dark, textSize: 15})
                .width('100%').padding(12).borderRadius(12).backgroundColor(layer(this.dark))
            }.width('49%').transition(this.enter())
          }, (text: string, i: number) => String(i))
        }.width('100%')
      }
    }.width('100%')
  }

  build() {
    Column({space: 12}) {
      if (this.unit.example) {
        Text('试一试').fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
        ReviewText({content: this.unit.example, dark: this.dark, textSize: this.wide ? 19 : 17})
      }
      if (this.unit.hint) {
        Action({label: this.hint ? '收起提示' : '给我一点提示', compact: true, kind: 'soft', dark: this.dark,
          onTap: () => { this.hint = !this.hint; }})
        if (this.hint) {
          ReviewText({content: this.unit.hint, dark: this.dark, textSize: 16}).transition(this.enter())
        }
      }
      if (this.steps().length) {
        SectionTitle({title: this.heading(), dark: this.dark, action: this.step + ' / ' + this.steps().length,
          onAction: () => this.reveal()})
        if (this.unit.demo === '概念图') {
          this.Branches()
        } else {
          ForEach(this.steps().slice(0, this.step), (text: string, i: number) => {
            if (this.unit.demo === '流程图') { this.Flow(text, i) }
            else if (this.unit.demo === '对照表') { this.Table(text, i) }
            else { this.Numbered(text, i) }
          }, (text: string, i: number) => String(i))
        }
        Action({label: !this.step ? '揭示第一步' : this.step < this.steps().length ? '下一步' : '从头演示',
          kind: this.step === this.steps().length ? 'neutral' : 'soft', dark: this.dark, tag: 'lesson-next',
          onTap: () => this.reveal()})
      } else {
        LineText({text: '尝试口头复述概念，再进入自测。', dark: this.dark})
      }
    }.width('100%').padding(18).borderRadius(20).backgroundColor(panel(this.dark)).alignItems(HorizontalAlign.Start)
  }
}
