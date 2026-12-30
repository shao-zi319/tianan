import { DropChoice } from './DropChoice';
import { CatalogFields, SECTIONS, SECTION_NAMES } from '../domain/LocalCatalog';
import { Paper } from '../domain/Types';
import { copy, unique } from '../domain/Common';
import { Field, Choice, SectionTitle, Chip } from './Controls';

@Component
export struct CatalogEditor {
  @Prop value: CatalogFields;
  @Prop dark: boolean = false;
  @Prop compact: boolean = false;
  @Prop papers: Paper[] = [];
  @State private more: boolean = false;
  change: (item: CatalogFields) => void = () => {};

  private set(field: string, value: string): void {
    const next = copy(this.value);
    if (field === 'section') next.section = value;
    else if (field === 'chapter') next.chapter = value;
    else if (field === 'semester') next.semester = value;
    else next.major = value;
    this.change(next);
  }

  private options(): string[] {
    return unique(this.papers.filter((p: Paper) => !p.archived && !!p.chapter)
      .map((p: Paper) => p.chapter.split(' · ')[0])).slice(0, 12);
  }

  build() {
    Column({space: 10}) {
      Field({title: '科目（选填）', hint: '例如，定量分析', value: this.value.chapter, dark: this.dark,
        edit: (x: string) => this.set('chapter', x)})
      if (this.options().length && this.compact) {
        DropChoice({title: '已有科目', labels: this.options(), selected: this.options().indexOf(this.value.chapter),
          dark: this.dark, choose: (i: number) => this.set('chapter', this.options()[i])})
      } else if (this.options().length) {
        Scroll() {
          Row({space: 8}) {
            ForEach(this.options(), (option: string) => {
              Chip({label: option, dark: this.dark, active: this.value.chapter === option,
                onTap: () => this.set('chapter', option === this.value.chapter ? '' : option)})
            }, (option: string) => option)
          }
        }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      }
      SectionTitle({title: '试卷分类', action: this.more ? '收起' : '学期和专业', dark: this.dark,
        onAction: () => { this.more = !this.more; }})
      if (this.compact) {
        DropChoice({labels: SECTION_NAMES, selected: SECTIONS.indexOf(this.value.section), tag: 'catalog-class',
          dark: this.dark, choose: (i: number) => this.set('section', SECTIONS[i])})
      } else {
        Choice({options: SECTION_NAMES, dark: this.dark, selected: SECTION_NAMES[SECTIONS.indexOf(this.value.section)],
          select: (x: string) => this.set('section', SECTIONS[SECTION_NAMES.indexOf(x)])})
      }
      if (this.more) {
        Field({title: '学期（选填）', hint: '例如，2026 秋季', value: this.value.semester, dark: this.dark, max: 80,
          edit: (x: string) => this.set('semester', x)})
        Field({title: '专业（选填）', hint: '例如，应用化学', value: this.value.major, dark: this.dark, max: 80,
          edit: (x: string) => this.set('major', x)})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
