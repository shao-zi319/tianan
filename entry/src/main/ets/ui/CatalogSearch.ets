import { shoreSurface } from './ShoreSurface';
import { Workspace } from '../services/Workspace';
import { Icon, accent, dim, ink, panel } from './Controls';

// Header and legacy scroll-body layouts share a single search field and the same remembered filter.
@Component
export struct CatalogSearch {
  @ObjectLink ws: Workspace;
  @Consume catalogQuery: string;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @Prop header: boolean = true;

  build() {
    Row({space: this.wide ? 8 : this.header ? 4 : 6}) {
      Icon({src: $r('app.media.ic_search'), color: dim(this.dark), scaleVp: 19})
      TextInput({placeholder: this.ws.router.page === '科目题库' ? '搜索试卷或章节' : '搜索学期、科目或试卷',
        text: this.catalogQuery}).layoutWeight(1).height(44)
        .padding(4).fontSize(15).fontColor(ink(this.dark)).placeholderColor(dim(this.dark))
        .backgroundColor(Color.Transparent).caretColor(accent(this.dark))
        .cancelButton({style: CancelButtonStyle.INPUT}).id('query')
        .defaultFocus(this.ws.router.page === '搜索题库' && !this.ws.router.detail).maxLength(160)
        .accessibilityText('搜索学期、科目、试卷、章节或题目')
        .onChange((v: string) => { this.catalogQuery = v; })
    }.width('100%').height(44).padding({left: this.wide ? 14 : this.header ? 12 : 16, right: this.header ? 6 : 10})
      .borderRadius(this.header && !this.wide ? 14 : 16)
      .backgroundColor(panel(this.dark))
      .attributeModifier(this.header ? shoreSurface(this.dark, this.ws.prefs.motion, false) : undefined)
  }
}
