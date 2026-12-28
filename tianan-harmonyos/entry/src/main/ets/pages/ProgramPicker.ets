import { CategoryLabel } from '../model/Catalog';
import { Account, School, blankAccount, hasProgram, selectProgram } from '../services/Account';
import { expired, problemText } from '../services/Gateway';

@Component
export struct ProgramPicker {
  @Prop dark: boolean = false;
  @Prop schools: School[] = [];
  @Link school: string;
  @Link major: string;

  private majors(): CategoryLabel[] {
    return this.schools.find((item: School) => item.code === this.school)?.majors || [];
  }

  @Builder
  Choice(item: CategoryLabel, selected: boolean, onTap: () => void) {
    Row({space: 12}) {
      Text(item.name).fontSize(17).fontWeight(FontWeight.Medium).layoutWeight(1)
        .fontColor(this.dark ? '#F2F6F5' : '#152120')
      Stack() {
        Row().width(22).height(22).borderRadius(11)
          .border({width: 1.6, color: selected ? '#0A9E84' : '#94AAA5'})
        if (selected) { Row().width(12).height(12).borderRadius(6).backgroundColor('#0A9E84') }
      }
    }.width('100%').padding(17).borderRadius(17).id('select-' + item.code)
      .border({width: 1.2, color: selected ? '#0A9E84' : (this.dark ? '#344541' : '#DBE7E4')})
      .backgroundColor(selected ? (this.dark ? '#183B35' : '#E5F8F2') : (this.dark ? '#1E2425' : '#FFFFFF'))
      .accessibilityGroup(true).accessibilityText(item.name + (selected ? '，已选中' : ''))
      .onClick(onTap)
  }

  build() {
    Column({space: 10}) {
      Text('学校').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.dark ? '#B0BFBB' : '#566864')
      ForEach(this.schools, (s: School) => {
        this.Choice(s, this.school === s.code, () => {
          this.school = s.code;
          this.major = s.majors.length === 1 ? s.majors[0].code : '';
        })
      }, (s: School) => s.code + (this.school === s.code ? '1' : '0'))
      Text('专业').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.dark ? '#B0BFBB' : '#566864')
        .margin({top: 10})
      if (!this.school) {
        Text('请先选择学校').fontSize(15).fontColor(this.dark ? '#B0BFBB' : '#566864')
      }
      ForEach(this.majors(), (m: CategoryLabel) => {
        this.Choice(m, this.major === m.code, () => { this.major = m.code; })
      }, (m: CategoryLabel) => m.code + (this.major === m.code ? '1' : '0'))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct ProgramPanel {
  @Prop dark: boolean = false;
  @Prop schools: School[] = [];
  user: Account = blankAccount();
  token: string = '';
  onSelect: (account: Account) => void = () => {};
  onExit: (message: string) => void = () => {};
  onReload: () => void = () => {};
  @State school: string = '';
  @State major: string = '';
  @State busy: boolean = false;
  @State message: string = '';

  aboutToAppear(): void {
    if (hasProgram(this.user, this.schools)) {
      this.school = this.user.school;
      this.major = this.user.major;
    } else if (this.schools.length === 1) {
      this.school = this.schools[0].code;
      if (this.schools[0].majors.length === 1) this.major = this.schools[0].majors[0].code;
    }
  }

  private async confirm(): Promise<void> {
    if (this.busy || !this.school || !this.major) return;
    this.busy = true;
    try {
      this.onSelect(await selectProgram(this.token, this.school, this.major));
    } catch (e) {
      const error = e as Error;
      if (expired(error)) this.onExit(problemText(error));
      else this.message = problemText(error);
    } finally {
      this.busy = false;
    }
  }

  build() {
    Scroll() {
      Column({space: 20}) {
        Image($r('app.media.entry_icon')).width(50).height(50)
        Column({space: 9}) {
          Text('选择学校与专业').fontSize(29).fontWeight(FontWeight.Bold).fontColor(this.dark ? '#F2F6F5' : '#152120')
          Text(this.schools.length ? '确认后，将同步该专业的课程和题库。' : '暂无可选专业，请联系管理员或重新获取。')
            .fontSize(15).lineHeight(23).fontColor(this.dark ? '#B0BFBB' : '#566864')
        }.alignItems(HorizontalAlign.Start)
        if (this.schools.length) {
          ProgramPicker({dark: this.dark, schools: this.schools, school: $school, major: $major})
        }
        if (this.message) {
          Text(this.message).fontSize(14).fontColor(this.dark ? '#FFBBAA' : '#A33A28')
        }
        if (this.schools.length && !this.message) {
          Button(this.busy ? '保存中…' : '确认并同步题库', {type: ButtonType.Normal})
            .backgroundColor('#007666').fontColor('#FFFFFF').width('100%').height(50).borderRadius(15)
            .id('program-confirm').enabled(!!this.school && !!this.major).onClick(() => { this.confirm(); })
        } else {
          Button('重新获取列表').width('100%').backgroundColor('#007666').onClick(this.onReload)
        }
        Button(hasProgram(this.user, this.schools) ? '取消' : '退出登录').id('program-cancel')
          .fontColor(this.dark ? '#82E3CB' : '#006F60').width('100%').height(44)
          .backgroundColor(Color.Transparent).onClick(() => { this.onExit(''); })
      }.width('100%').constraintSize({maxWidth: 502}).alignItems(HorizontalAlign.Start)
        .padding({left: 26, right: 26, top: 24, bottom: 34}).enabled(!this.busy)
    }.width('100%').height('100%').align(Alignment.Center).scrollBar(BarState.Off)
  }
}
