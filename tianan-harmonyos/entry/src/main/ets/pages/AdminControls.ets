import { BankSummary, paperTitle } from '../model/Quiz';
import { covers, scopeLabel, toggleGrant } from '../model/Management';
import { Course } from '../services/BankApi';

export class AdminColors {
  ink: string = '#152120';
  sub: string = '#566864';
  card: string = '#FFFFFF';
  field: string = '#EEF4F2';
  soft: string = '#DDF4EC';
  accent: string = '#006F60';
  red: string = '#A63D22';
  line: string = '#DBE7E4';

  constructor(dark: boolean) {
    if (dark) {
      this.ink = '#F2F6F5';
      this.sub = '#B0BFBB';
      this.card = '#1E2425';
      this.field = '#293231';
      this.soft = '#183B35';
      this.accent = '#82E3CB';
      this.red = '#FFBBAA';
      this.line = '#394544';
    }
  }
}

@Component
export struct AdminHeader {
  @Prop title: string = '';
  @Prop dark: boolean = false;
  @Prop action: string = '';
  onBack: () => void = () => {};
  onAction: () => void = () => {};

  build() {
    Row({space: 12}) {
      Button({type: ButtonType.Normal}) {
        Image($r('app.media.ic_back')).width(21).height(21).colorFilter(new ColorFilter([
          0, 0, 0, 0, (this.dark ? 242 : 21) / 255, 0, 0, 0, 0, (this.dark ? 246 : 33) / 255,
          0, 0, 0, 0, (this.dark ? 245 : 32) / 255, 0, 0, 0, 1, 0]))
      }.width(44).height(44).borderRadius(14).id('admin-back').accessibilityText('返回')
        .backgroundColor(this.dark ? '#293231' : '#FFFFFF').onClick(this.onBack)
      Text(this.title).fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.dark ? '#F2F6F5' : '#152120')
        .layoutWeight(1).maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
      if (this.action) {
        Button(this.action, {type: ButtonType.Normal}).height(44).borderRadius(14).fontSize(15)
          .fontColor(this.dark ? '#82E3CB' : '#006F60').backgroundColor(this.dark ? '#183B35' : '#DDF4EC')
          .id('admin-action').onClick(this.onAction)
      }
    }.width('100%').height(64)
  }
}

@Component
export struct GrantPicker {
  @Prop dark: boolean = false;
  courses: Course[] = [];
  @Link grants: string[];
  @State expanded: string = '';
  @State colors: AdminColors = new AdminColors(false);

  aboutToAppear(): void { this.colors = new AdminColors(this.dark); }

  private summary(course: Course): string {
    if (covers(this.grants, course.code)) return '整门课程';
    const n = course.banks.filter((b: BankSummary) => covers(this.grants, b.code || '')).length;
    return n + ' / ' + course.banks.length + ' 套';
  }

  @Builder
  Mark(selected: boolean, partial: boolean = false) {
    Text(selected ? '✓' : partial ? '−' : '').fontSize(15).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
      .textAlign(TextAlign.Center).width(22).height(22).borderRadius(7)
      .backgroundColor(selected || partial ? '#087A69' : Color.Transparent)
      .border({width: 1.2, color: selected || partial ? '#087A69' : this.colors.sub})
  }

  @Builder
  CourseGrant(course: Course) {
    Column() {
      Row({space: 4}) {
        Row() {
          this.Mark(covers(this.grants, course.code), this.grants.some((s: string) => s.startsWith(course.code + '-')))
        }.height(54).width(42).justifyContent(FlexAlign.Center).id('grant-' + course.code)
          .accessibilityText('整门选择' + course.name)
          .onClick(() => { this.grants = toggleGrant(this.grants, this.courses, course); })
        Row({space: 8}) {
          Column({space: 5}) {
            Text(course.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
            Text(course.code).fontSize(13).fontColor(this.colors.accent)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text(this.summary(course)).fontSize(13).fontColor(this.colors.accent)
          Text(this.expanded === course.code ? '−' : '＋').fontSize(18).fontColor(this.colors.sub)
        }.padding({top: 14, bottom: 14, right: 10}).layoutWeight(1).id('expand-' + course.code)
          .onClick(() => { this.expanded = this.expanded === course.code ? '' : course.code; })
      }.width('100%')
      if (this.expanded === course.code) {
        ForEach(course.banks, (bank: BankSummary) => {
          Divider().color(this.colors.line)
          Row({space: 12}) {
            this.Mark(covers(this.grants, bank.code || ''))
            Column({space: 4}) {
              Text(paperTitle(bank)).fontSize(15).fontColor(this.colors.ink)
              Text(bank.code || '').fontSize(12).fontColor(this.colors.sub)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text(bank.count + ' 题').fontSize(13).fontColor(this.colors.sub)
          }.padding({top: 14, bottom: 14, left: 18, right: 12}).width('100%').id('grant-' + bank.code)
            .onClick(() => { this.grants = toggleGrant(this.grants, this.courses, course, bank.code || ''); })
        }, (b: BankSummary) => (b.code || '') + (covers(this.grants, b.code || '') ? '1' : '0'))
      }
    }.width('100%').backgroundColor(this.colors.card).borderRadius(16).padding({left: 5, right: 4})
  }

  build() {
    Column({space: 10}) {
      Row({space: 8}) {
        Text(scopeLabel(this.grants)).fontSize(16).fontColor(this.colors.accent).layoutWeight(1)
        Button('全部', {type: ButtonType.Normal}).height(42).fontSize(15).borderRadius(13)
          .backgroundColor(this.colors.soft).fontColor(this.colors.accent).id('grant-all')
          .onClick(() => { this.grants = ['*']; })
        Button('清空', {type: ButtonType.Normal}).height(42).fontSize(15).borderRadius(13)
          .backgroundColor(this.colors.field).fontColor(this.colors.ink).id('grant-none')
          .onClick(() => { this.grants = []; })
      }.width('100%')
      Text('勾选整门课程会包含以后新增的试卷。点课程名可逐套选择。')
        .fontSize(14).lineHeight(21).fontColor(this.colors.sub)
      ForEach(this.courses, (course: Course) => {
        this.CourseGrant(course)
      }, (c: Course) => c.code + ':' + this.summary(c))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
