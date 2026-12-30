import { TutorViews } from '../ui/TutorViews';
import { AIJobs } from '../ui/AIJobs';
import { ModelSettings } from '../ui/ModelSettings';
import { Cards } from '../ui/Notes';
import { NoteEditor } from '../ui/Notes';
import { SourceReader } from '../ui/LibraryViews';
import { LibraryViews } from '../ui/LibraryViews';
import { SourceImport } from '../ui/SourceImport';
import { Profile } from '../ui/Profile';
import { Reports } from '../ui/Reports';
import { QuizView } from '../ui/QuizView';
import { BankImport } from '../ui/BankImport';
import { QuestionEditor } from '../ui/QuestionEditor';
import { BankViews } from '../ui/BankViews';
import { Compose } from '../ui/Compose';
import { PlanViews } from '../ui/PlanViews';
import { GoalEditor } from '../ui/GoalEditor';
import { dateKey, untilNextDay } from '../domain/Common';
import { window } from '@kit.ArkUI';
import { interfaceTheme } from '../model/Theme';
import { Workspace, TABS } from '../services/Workspace';
import { Action, Icon, LineText, accent, canvas, dim, edge, ink, pale, panel } from '../ui/Controls';
import { StudyHome } from '../ui/StudyHome';

@Entry
@Component
struct Index {
  @State private ws: Workspace = new Workspace();
  @State private widthVp: number = 0;
  @State private heightVp: number = 0;
  @StorageProp('tiananDark') @Watch('bars') systemDark: boolean = false;
  private dayTimer: number = -1;
  private scroller: Scroller = new Scroller();
  private icons: Resource[] = [$r('app.media.ic_home'), $r('app.media.ic_layers'),
    $r('app.media.ic_book'), $r('app.media.ic_user')];

  aboutToAppear(): void {
    this.ws.confirmLeave = (discard: () => void) => {
      this.getUIContext().showAlertDialog({ title: '放弃未保存的内容？', message: '离开后本次修改将丢失。',
        primaryButton: {value: '继续编辑', action: () => {}},
        secondaryButton: {value: '放弃并离开', action: discard} });
    };
    this.ws.jump = () => {
      this.bars();
      try { this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); } catch (_) {}
    };
    this.ws.open().then(() => { this.bars(); });
  }

  onBackPress(): boolean { return this.ws.ready && this.ws.back(); }
  onPageHide(): void { this.suspend(); }
  onPageShow(): void { this.updateDate(); this.ws.scheduleExams(); this.ws.resume(); this.bars(); }
  aboutToDisappear(): void { this.suspend(); }

  private suspend(): void {
    if (this.dayTimer >= 0) clearTimeout(this.dayTimer);
    this.dayTimer = -1;
    this.ws.flush();
    this.ws.stopExamTimer();
  }

  private updateDate(): void {
    if (this.dayTimer >= 0) clearTimeout(this.dayTimer);
    const now = Date.now();
    const day = dateKey(now);
    if (this.ws.today !== day) this.ws.today = day;
    this.dayTimer = setTimeout(() => this.updateDate(), untilNextDay(now) + 100);
  }

  private wide(): boolean { return this.widthVp >= 800 && this.heightVp >= 420; }
  private dark(): boolean { return this.ws.prefs.theme === '深色' || this.ws.prefs.theme === '跟随系统' && this.systemDark; }
  private main(): boolean { return TABS.includes(this.ws.router.page); }

  private async bars(): Promise<void> {
    try {
      const stage = AppStorage.get<window.WindowStage>('mainStage');
      if (stage) await stage.getMainWindowSync().setWindowSystemBarProperties({
        statusBarContentColor: ink(this.dark()), navigationBarContentColor: ink(this.dark())
      });
    } catch (_) {}
  }

  @Builder
  Brand() {
    Row({space: 9}) {
      Image($r('app.media.entry_icon')).width(34).height(34).borderRadius(10).draggable(false)
      Text('题岸').fontSize(22).maxFontScale(1.2).fontWeight(FontWeight.Bold).fontColor(ink(this.dark()))
      if (this.widthVp >= 360) {
        Text('Offline').fontSize(13).maxFontScale(1.15).fontWeight(FontWeight.Medium).fontColor(accent(this.dark()))
          .padding({left: 7, right: 7, top: 3, bottom: 3}).backgroundColor(pale(this.dark())).borderRadius(7)
      }
    }
  }

  @Builder
  NavItem(label: string, index: number, rail: boolean) {
    if (rail) {
      Row({space: 14}) {
        Icon({src: this.icons[index], color: this.ws.tab === label ? accent(this.dark()) : dim(this.dark()), scaleVp: 22})
        Text(label).fontSize(17).fontWeight(this.ws.tab === label ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.ws.tab === label ? accent(this.dark()) : dim(this.dark()))
      }.padding({left: 21}).width('100%').height(53).borderRadius(16)
        .backgroundColor(this.ws.tab === label ? pale(this.dark()) : Color.Transparent)
        .id('tab-' + index).accessibilityGroup(true).onClick(() => this.ws.switchTab(label))
    } else {
      Column({space: 4}) {
        Stack() {
          Icon({src: this.icons[index], color: this.ws.tab === label ? accent(this.dark()) : dim(this.dark()), scaleVp: 22})
        }.width(53).height(31).borderRadius(16)
          .backgroundColor(this.ws.tab === label ? pale(this.dark()) : Color.Transparent)
        Text(label).fontSize(12).fontWeight(this.ws.tab === label ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.ws.tab === label ? accent(this.dark()) : dim(this.dark()))
      }.layoutWeight(1).height(67).justifyContent(FlexAlign.Center).id('tab-' + index)
        .accessibilityGroup(true).onClick(() => this.ws.switchTab(label))
    }
  }

  @Builder
  Rail() {
    Column({space: 9}) {
      Row() { this.Brand() }.width('100%').margin({top: 13, bottom: 33, left: 10})
      ForEach(TABS, (tab: string, i: number) => { this.NavItem(tab, i, true) }, (tab: string) => tab)
      Blank()
      Row({space: 10}) {
        Icon({src: $r('app.media.ic_right'), color: accent(this.dark()), scaleVp: 17})
        Text('数据保存在本机').fontSize(13).fontColor(dim(this.dark()))
      }.padding(14)
    }.padding(18).width(204).height('100%').backgroundColor(panel(this.dark()))
  }

  @Builder
  Header() {
    Row({space: 10}) {
      if (!this.main()) {
        Stack() {
          Icon({src: $r('app.media.ic_back'), color: ink(this.dark()), scaleVp: 23})
        }.width(40).height(40).backgroundColor(panel(this.dark())).borderRadius(20)
          .accessibilityText('返回').id('back').onClick(() => { this.ws.back(); })
      }
      if (!this.wide() && this.ws.router.page === '学习') {
        this.Brand()
      } else {
        Text(this.ws.router.page === '学习' ? '今日学习' : this.ws.router.page)
          .fontColor(ink(this.dark())).fontSize(this.main() ? 25 : 21).fontWeight(FontWeight.Bold)
          .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis}).layoutWeight(1)
      }
      if (this.main()) {
        if (!this.wide() && this.ws.router.page === '学习') { Blank() }
        Row({space: 6}) {
          Icon({src: $r('app.media.ic_layers'), color: accent(this.dark()), scaleVp: 17})
          Text(this.ws.hasSpace() ? '切换目标' : '学习空间').fontSize(14)
            .fontWeight(FontWeight.Medium).fontColor(accent(this.dark()))
        }.padding({left: 12, right: 12, top: 10, bottom: 10}).borderRadius(20)
          .backgroundColor(panel(this.dark())).id('spaces').onClick(() => this.ws.go('学习空间'))
      }
    }.width('100%').constraintSize({minHeight: this.wide() ? 86 : 66})
      .padding({left: this.wide() ? 32 : 19, right: this.wide() ? 32 : 19})
  }

  @Builder
  Content() {
    if (this.ws.router.page === '学习') {
      StudyHome({ws: this.ws, dark: this.dark(), wide: this.wide(), across: this.widthVp >= 600})
    } else if (this.ws.router.page === '新建目标' || this.ws.router.page === '调整目标') {
      GoalEditor({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '目标详情' || this.ws.router.page === '计划版本' || this.ws.router.page === '学习计划' || this.ws.router.page === '知识结构' || this.ws.router.page === '知识点详情' || this.ws.router.page === '学习任务') {
      PlanViews({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '组卷') {
      Compose({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '题库' || this.ws.router.page === '题库详情' || this.ws.router.page === '题库建设') {
      BankViews({ws: this.ws, dark: this.dark(), wide: this.wide()})
    } else if (this.ws.router.page === '新建题目' || this.ws.router.page === '编辑题目') {
      QuestionEditor({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '导入题库') {
      BankImport({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '学习复盘' || this.ws.router.page === '学习报告' || this.ws.router.page === '练习记录' || this.ws.router.page === '复习队列') {
      Reports({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '我的' || this.ws.router.page === '学习空间' || this.ws.router.page === '偏好设置' || this.ws.router.page === '关于与隐私' || this.ws.router.page === '许可声明' || this.ws.router.page === '备份与恢复') {
      Profile({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '添加资料') {
      SourceImport({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '资料') {
      LibraryViews({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '阅读资料') {
      SourceReader({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '编辑笔记') {
      NoteEditor({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '复习卡片') {
      Cards({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '模型设置' || this.ws.router.page === '添加模型' || this.ws.router.page === '编辑模型' || this.ws.router.page === '模型用量') {
      ModelSettings({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === 'AI 规划' || this.ws.router.page === 'AI 出题' || this.ws.router.page === '任务中心' || this.ws.router.page === '任务详情') {
      AIJobs({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === 'AI 导师' || this.ws.router.page === '导师会话') {
      TutorViews({ws: this.ws, dark: this.dark()})
    } else {
      Action({label: '返回今日学习', dark: this.dark(), onTap: () => this.ws.go('学习')})
    }
  }

  @Builder
  Body() {
    Row() {
      if (this.wide()) { this.Rail() }
      Column() {
        Column() {
          this.Header()
          Scroll(this.scroller) {
            Column({space: 13}) {
              ForEach([this.ws.router.page + "/" + this.ws.router.id + "/" + this.ws.router.detail], (key: string) => {
                this.Content()
              }, (key: string) => key)
            }.width('100%').alignItems(HorizontalAlign.Start)
              .padding({left: this.wide() ? 32 : 18, right: this.wide() ? 32 : 18, top: 5, bottom: 46})
          }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
        }.width('100%').constraintSize({maxWidth: this.main() ? 1180 : 900}).layoutWeight(1)
        if (this.main() && !this.wide()) {
          Row() {
            ForEach(TABS, (tab: string, index: number) => { this.NavItem(tab, index, false) }, (tab: string) => tab)
          }.width('100%').backgroundColor(panel(this.dark())).border({width: {top: 0.5}, color: edge(this.dark())})
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        }
      }.layoutWeight(1).height('100%')
    }.width('100%').height('100%')
  }

  build() {
    Stack({alignContent: Alignment.Bottom}) {
      Column().width('100%').height('100%').backgroundColor(canvas(this.dark()))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      WithTheme({theme: interfaceTheme(this.dark()), colorMode: this.dark() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT}) {
        Stack({alignContent: Alignment.Center}) {
          Stack() {
          if (this.ws.ready) {
            if (this.ws.router.page === '答题' || this.ws.router.page === '复盘') {
              QuizView({ws: this.ws, dark: this.dark(), wide: this.wide()})
            } else { this.Body() }
          } else if (this.ws.error) {
            Column({space: 18}) {
              this.Brand()
              LineText({text: this.ws.error, dark: this.dark()})
              Action({label: '重新打开', dark: this.dark(), onTap: () => { this.ws.open(); }})
            }.width('86%').constraintSize({maxWidth: 460})
          } else {
            this.Brand()
          }
          }.width('100%').height('100%').enabled(!this.ws.working)
          if (this.ws.working) {
            Column({space: 14}) {
              LoadingProgress().width(34).height(34).color(accent(this.dark()))
              Text(this.ws.working).fontSize(15).fontColor(ink(this.dark()))
              if (this.ws.streamText) {
                Text(this.ws.streamText.slice(-360)).fontSize(15).lineHeight(23).maxLines(10)
                  .fontColor(ink(this.dark())).width('100%')
              }
              if (this.ws.canCancel) {
                if (this.ws.canPause) {
                  Action({label: '暂停任务', dark: this.dark(), kind: 'soft', onTap: () => this.ws.interrupt(true)})
                }
                Action({label: '取消请求', dark: this.dark(), kind: 'danger', onTap: () => this.ws.interrupt(false)})
              }
            }.padding(24).width('86%').constraintSize({maxWidth: 460}).borderRadius(22)
              .backgroundColor(panel(this.dark())).shadow({radius: 38, color: '#33152724', offsetY: 9})
          }
        }.width('100%').height('100%')
      }
      if (this.ws.message) {
        Text(this.ws.message).fontSize(15).fontColor('#FFFFFF').backgroundColor('#EE183C35')
          .constraintSize({maxWidth: '90%'}).padding(15).borderRadius(16)
          .margin({bottom: this.main() ? 80 : 24}).onClick(() => { this.ws.message = ''; })
      }
    }.width('100%').height('100%').onAreaChange((old: Area, area: Area) => {
      this.widthVp = Number(area.width);
      this.heightVp = Number(area.height);
    })
  }
}
