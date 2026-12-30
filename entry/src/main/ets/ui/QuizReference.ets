import { Edition } from '../domain/Types';
import { referenceText } from '../domain/QuizInteraction';
import { objective } from '../model/Quiz';
import { ReviewText } from '../pages/ReviewText';
import { accent } from './Controls';

// Keep letters separate from the answer text so a Markdown table or a
// displayed formula can begin on the first line, as it did in the original.
@Component
export struct QuizOptionText {
  @Prop dark: boolean = false;
  @Prop letter: string;
  @Prop content: string;

  build() {
    Row({space: 8}) {
      Text(this.letter).fontSize(16).fontWeight(FontWeight.Medium).fontColor(accent(this.dark))
      ReviewText({content: this.content, dark: this.dark, textSize: 16}).layoutWeight(1)
    }.width('100%').alignItems(VerticalAlign.Top)
  }
}

@Component
export struct QuizReference {
  @Prop dark: boolean = false;
  @Prop q: Edition;
  @Prop withAnalysis: boolean = true;

  build() {
    Column({space: 8}) {
      Text('参考答案').fontSize(14).fontWeight(FontWeight.Medium).fontColor(accent(this.dark))
      if (objective(this.q)) {
        ForEach(this.q.answer, (letter: string) => {
          QuizOptionText({letter: letter, content: this.q.options[letter.charCodeAt(0) - 65], dark: this.dark})
        }, (letter: string) => this.q.key + '-' + letter)
      } else {
        ReviewText({content: referenceText(this.q), dark: this.dark, textSize: 16})
      }
      if (this.withAnalysis && this.q.analysis) {
        ReviewText({content: this.q.analysis, dark: this.dark, textSize: 16})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
