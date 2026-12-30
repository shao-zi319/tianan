import { Workspace } from '../services/Workspace';
import { TopicExample, topicExamples } from '../domain/PaperStudy';
import { questionName } from '../model/Validation';
import { displayStem } from '../model/Feedback';
import { IllustratedStem } from '../pages/IllustratedStem';
import { ReviewText } from '../pages/ReviewText';
import { Action, ItemRow, LineText, SectionTitle, panel, pale } from './Controls';
import { DropChoice } from './DropChoice';

// Local previews never start a session. Sending a stem to the separate lesson
// workflow requires opening it explicitly and confirming the complete request.
@Component
export struct BankExamples {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop topic: string;
  @Prop reader: boolean = false;
  @State private index: number = 0;
  @State private open: boolean = false;
  private rows: TopicExample[] = [];
  private labels: string[] = [];

  aboutToAppear(): void {
    this.rows = topicExamples(this.ws.space, this.topic);
    this.labels = this.rows.map((r: TopicExample) => r.paper + ' · 第 ' + r.number + ' 题');
    this.open = this.reader;
  }

  @Builder
  Example(item: TopicExample) {
    Column({space: 10}) {
      SectionTitle({title: (item.remote ? '远端题库' : '本机题库') + ' · ' + questionName(item.row.type),
        dark: this.dark, action: '查看原卷', onAction: () => this.ws.go('题库详情', item.row.paper)})
      if (this.rows.length > 1) {
        DropChoice({title: '例题', selected: this.index, labels: this.labels, dark: this.dark, tag: 'example-list',
          choose: (i: number) => { this.index = i; }})
      } else {
        LineText({text: this.labels[0], dark: this.dark, tone: 'accent'})
      }
      if (item.row.stemImages?.length) {
        IllustratedStem({question: item.row, dark: this.dark, textSize: 17})
      } else {
        ReviewText({content: displayStem(item.row), dark: this.dark, textSize: 17})
      }
      LineText({text: '先想想解题步骤。预读不会计入练习和成绩。', dark: this.dark})
      Action({label: '用这道题准备课堂', tag: 'example-lesson', kind: 'soft', dark: this.dark,
        onTap: () => this.ws.go('互动课堂', this.topic, 'bank/' + item.row.key)})
      Action({label: '生成同类变式', tag: 'example-variant', kind: 'text', dark: this.dark,
        onTap: () => this.ws.go('AI 出题', this.topic, 'bank/' + item.row.key)})
    }.width('100%').padding(16).borderRadius(17).alignItems(HorizontalAlign.Start)
      .backgroundColor(this.reader ? pale(this.dark) : panel(this.dark))
  }

  build() {
    Column({space: 10}) {
      if (this.rows.length) {
        if (!this.reader) {
          ItemRow({title: '从例题开始 · ' + this.rows.length + ' 题', subtitle: this.labels[this.index],
            icon: $r('app.media.ic_book'), tag: 'topic-examples', arrow: false, dark: this.dark,
            value: this.open ? '收起' : '展开', onTap: () => { this.open = !this.open; }})
        }
        if (this.open) {
          ForEach(this.rows.slice(this.index, this.index + 1), (item: TopicExample) => {
            this.Example(item)
          }, (r: TopicExample) => r.row.key)
        }
      } else {
        ItemRow({title: '补充学习资料', subtitle: '没有匹配的资料，可先按目标自行学习', dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => this.ws.go('添加资料')})
      }
    }.width('100%')
  }
}
