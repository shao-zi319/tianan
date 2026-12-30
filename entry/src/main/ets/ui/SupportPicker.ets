import { TextLink } from '../domain/Types';
import { supportingChoices } from '../domain/SourcePositions';
import { chunkOf, cite } from '../domain/Library';
import { brief } from '../domain/Common';
import { Workspace } from '../services/Workspace';
import { LineText } from './Controls';
import { DropChoice } from './DropChoice';

@Component
export struct SupportPicker {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop topic: string = '';
  @Prop primary: string = '';
  @Prop link: TextLink | undefined = undefined;
  choose: (link: TextLink | undefined) => void = () => {};
  search: () => void = () => {};

  private rows(): TextLink[] {
    return supportingChoices(this.ws.space, this.topic, this.primary, this.link);
  }

  private select(i: number): void {
    const options = this.rows();
    if (i === 0) this.choose(undefined);
    else if (i <= options.length) this.choose(options[i - 1]);
    else this.search();
  }

  build() {
    Column({space: 9}) {
      DropChoice({title: '补充依据', tag: 'support-pick', selected: this.link ? 1 : 0, dark: this.dark,
        labels: ['只用主要原文'].concat(this.rows().map((row: TextLink) => cite(this.ws.space, row.id)))
          .concat(['检索其他段落…']), choose: (i: number) => this.select(i)})
      if (this.link) {
        LineText({text: '另附至多 1600 字 · ' +
          brief(chunkOf(this.ws.space, this.link.id)?.text.slice(this.link.offset) || '引用已失效，请重新选择。', 96),
          dark: this.dark, tone: 'accent'})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
