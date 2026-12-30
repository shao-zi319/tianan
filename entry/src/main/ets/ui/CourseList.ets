import { shoreSurface } from './ShoreSurface';
import { Paper } from '../domain/Types';
import { LocalSubject } from '../domain/LocalCatalog';
import { Icon, ink, dim, panel, pale, edge, accent, pressEffect } from './Controls';

@Component
export struct CourseList {
  @Prop subjects: LocalSubject[];
  @Prop wide: boolean = false;
  @Prop motion: boolean = true;
  @Prop dark: boolean = false;
  @Prop portrait: boolean = false;
  @Prop viewport: number = 0;
  @Prop assigned: string[] = [];
  onSubject: (subject: LocalSubject) => void = () => {};

  private three(): boolean { return this.wide && !this.portrait && this.viewport >= 1320; }

  private planned(s: LocalSubject): boolean {
    return this.assigned.length > 0 && s.papers.some((p: Paper) => this.assigned.includes(p.id));
  }

  private stats(s: LocalSubject): string {
    return s.papers.length + ' 套题库   ·   ' + s.count + ' 道题';
  }

  build() {
    Flex({wrap: FlexWrap.Wrap, justifyContent: this.three() ? FlexAlign.Start : FlexAlign.SpaceBetween}) {
      ForEach(this.subjects, (s: LocalSubject, i: number) => {
        if (i > 0 && !this.wide && this.viewport < 600) {
          Divider().color(edge(this.dark)).width('90%').margin({left: '5%'})
        }
        Row({space: 14}) {
          Row() {
            Icon({src: this.planned(s) ? $r('app.media.ic_plan') : $r('app.media.ic_layers'), color: accent(this.dark), scaleVp: 22})
          }.width(44).height(44).justifyContent(FlexAlign.Center)
            .backgroundColor(pale(this.dark)).borderRadius(15)
          Column({space: 5}) {
            Text(s.title).fontSize(this.wide ? 20 : 17).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
              .maxLines(3).textOverflow({overflow: TextOverflow.Ellipsis})
            Text(this.stats(s)).fontSize(this.wide ? 16 : 14).fontColor(dim(this.dark))
            if (this.planned(s)) {
              Text('今日有练习').fontSize(14).fontWeight(FontWeight.Medium).fontColor(accent(this.dark))
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Icon({src: $r('app.media.ic_right'), color: dim(this.dark), scaleVp: 18})
        }.width(this.three() ? '32%' : this.wide ? '48.8%' : this.viewport >= 600 ? '49%' : '100%')
          .padding(this.wide ? 21 : 17).constraintSize({minHeight: this.wide ? 112 : 78})
          .attributeModifier(this.wide ? shoreSurface(this.dark, this.motion) : undefined)
          .margin({bottom: this.wide ? 16 : 0, right: this.three() && i % 3 !== 2 ? '2%' : 0})
          .border({width: {bottom: this.viewport >= 600 && !this.wide ? 0.5 : 0},
            color: edge(this.dark), radius: this.wide ? 22 : 0}).clickEffect(pressEffect(this.motion, 0.985))
          .accessibilityGroup(true).accessibilityText(s.title + '，' + this.stats(s) + (this.planned(s) ? '，今日有练习' : ''))
          .id('course-' + s.title).onClick(() => this.onSubject(s))
      }, (s: LocalSubject) => s.title + '-' + s.count + '-' + s.papers.length + '-' + this.planned(s))
    }.width('100%').backgroundColor(this.wide ? Color.Transparent : panel(this.dark)).borderRadius(22)
  }
}
