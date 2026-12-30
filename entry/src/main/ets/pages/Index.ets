import { RemoteBanks } from '../ui/RemoteBanks';
import { RecapSchedule } from '../ui/RecapSchedule';
import { lockEnabled, maskEnabled } from '../services/PrivacyProtection';
import { PinPanel, PrivacyPanel } from '../ui/PrivacyPanel';
import { Diagnostics } from '../ui/Diagnostics';
import { VerifyQueue } from '../ui/VerifyQueue';
import { LinkPaper } from '../ui/LinkPaper';
import { StudyDesk } from '../ui/StudyDesk';
import { LessonStudio } from '../ui/LessonStudio';
import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { PracticeHome } from '../ui/PracticeHome';
import { TutorViews } from '../ui/TutorViews';
import { AIJobs } from '../ui/AIJobs';
import { ModelSettings } from '../ui/ModelSettings';
import { Cards } from '../ui/Notes';
import { NoteEditor } from '../ui/Notes';
import { SourceReader } from '../ui/LibraryViews';
import { BankExamples } from '../ui/BankExamples';
import { ConversationSummary } from '../ui/ConversationSummary';
import { RevisionAdvice } from '../ui/RevisionAdvice';
import { PeerReview } from '../ui/PeerReview';
import { SemanticSearch } from '../ui/SemanticSearch';
import { LibraryViews } from '../ui/LibraryViews';
import { SourceImport } from '../ui/SourceImport';
import { Profile } from '../ui/Profile';
import { Reports } from '../ui/Reports';
import { QuizView } from '../ui/QuizView';
import { BankImport } from '../ui/BankImport';
import { QuestionEditor } from '../ui/QuestionEditor';
import { BankViews } from '../ui/BankViews';
import { Compose } from '../ui/Compose';
import { PlanBanks } from '../ui/PlanBanks';
import { PlanViews } from '../ui/PlanViews';
import { GoalEditor } from '../ui/GoalEditor';
import { dateKey, untilNextDay } from '../domain/Common';
import { window } from '@kit.ArkUI';
import { interfaceTheme, iconFilter } from '../model/Theme';
import { Workspace, TABS } from '../services/Workspace';
import { Action, BackMark, Icon, LineText, accent, canvas, dim, edge, ink, pale, panel } from '../ui/Controls';
import { StudyHome } from '../ui/StudyHome';

import { shoreGlass, nativeSurfaceAvailable, shoreSurface, TabletSurface } from '../ui/ShoreSurface';
import { CatalogSearch } from '../ui/CatalogSearch';

@Entry
@Component
struct Index {
  @Provide catalogQuery: string = '';
  @State private ws: Workspace = new Workspace();
  @State private widthVp: number = 0;
  @State private heightVp: number = 0;
  @StorageProp('tiananDark') @Watch('bars') systemDark: boolean = false;
  private dayTimer: number = -1;
  private scroller: Scroller = new Scroller();
  private nativeBar: boolean = false;
  @State private titleRaised: boolean = false;
  @State private inkFull: boolean = false;

  @State private guarded: boolean = false;
  @State private maskRequested: boolean = false;
  @State private concealedPage: boolean = false;
  @State private locked: boolean = false;
  @State private lockCycle: number = 0;
  private stageChanged = (event: window.WindowStageEventType): void => {
    if (event === window.WindowStageEventType.PAUSED) {
      this.hidePrivateContent(false);
    } else if (event === window.WindowStageEventType.HIDDEN) {
      this.hidePrivateContent(true);
    } else if (event === window.WindowStageEventType.RESUMED || event === window.WindowStageEventType.SHOWN) {
      this.concealedPage = false;
    }
  };

  private refreshPrivacy(): void {
    this.guarded = lockEnabled();
    this.maskRequested = maskEnabled();
    if (!this.guarded) this.locked = false;
  }

  private hidePrivateContent(background: boolean): void {
    if (!this.guarded && !this.maskRequested && this.ws.router.page !== '隐私保护') return;
    this.lockCycle++;
    if (this.guarded || this.maskRequested) this.concealedPage = true;
    if (this.guarded && background) this.locked = true;
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
  }

  aboutToAppear(): void {
    this.refreshPrivacy();
    this.locked = this.guarded;
    try { AppStorage.get<window.WindowStage>('mainStage')?.on('windowStageEvent', this.stageChanged); } catch (_) {}

    this.nativeBar = nativeSurfaceAvailable();
    AppStorage.setOrCreate('shoreMotion', true);
    this.ws.confirmLeave = (discard: () => void) => {
      this.getUIContext().showAlertDialog({ title: '放弃未保存的内容？', message: '离开后本次修改将丢失。',
        primaryButton: {value: '继续编辑', action: () => {}},
        secondaryButton: {value: '放弃并离开', action: discard} });
    };
    this.ws.updateBars = () => { this.bars(); };
    this.ws.jump = () => {
      this.titleRaised = false;
      if (this.ws.router.page !== '答题' && this.ws.router.page !== '复盘') this.inkFull = false;
      this.bars();
      try { this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); } catch (_) {}
    };
    this.ws.open().then(() => { this.bars(); AppStorage.setOrCreate('shoreMotion', this.ws.prefs.motion); });
  }

  onBackPress(): boolean {
    if (this.locked || this.concealedPage) return true;
    return this.ws.ready && this.ws.back();
  }

  onPageHide(): void {
    this.hidePrivateContent(true);
    this.ws.foreground = false;
    this.suspend();
  }

  onPageShow(): void {
    this.concealedPage = false;
    this.ws.foreground = !this.locked;
    this.updateDate();
    this.ws.scheduleExams();
    if (!this.locked) this.ws.resume();
    this.bars();
  }

  aboutToDisappear(): void {
    try { AppStorage.get<window.WindowStage>('mainStage')?.off('windowStageEvent', this.stageChanged); } catch (_) {}
    this.ws.foreground = false;
    this.suspend();
  }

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

  private wide(): boolean { return this.widthVp >= 840 && this.heightVp >= 400; }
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
    }
  }

  duration(ms: number): number { return !this.ws.prefs.motion ? 0 : ms; }

  press(scale: number = 0.97): ClickEffect | null {
    if (!this.ws.prefs.motion) return null;
    return {level: ClickEffectLevel.LIGHT, scale: scale};
  }
  arrival(x: number, y: number, duration: number): TransitionEffect {
    if (!this.ws.prefs.motion) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({x: x, y: y}))
        .animation({duration: duration, curve: Curve.EaseOut}),
      TransitionEffect.IDENTITY);
  }
  glass(interact: boolean = true): uiMaterial.ImmersiveMaterial | undefined {
    return shoreGlass(this.dark(), this.ws.prefs.motion, interact);
  }

  private tabletSurface(interactive: boolean = true, tinted: boolean = false,
    active: boolean = true): TabletSurface | undefined {
    return this.wide() ? shoreSurface(this.dark(), this.ws.prefs.motion, interactive, tinted, active) : undefined;
  }

  private readonly barHeight: number = 60;
  private readonly barRadius: number = 20;
  private readonly tabInset: number = 8;
  private readonly tabHeight: number = this.barHeight - 2 * this.tabInset;

  @State navWidth: number = 0;
  @State navDrag: number = -1;

  navPosition(): number {
    return this.navDrag >= 0 ? this.navDrag : TABS.indexOf(this.ws.tab);
  }

  followNav(event: GestureEvent, index: number = 0): void {
    if (this.navWidth <= 0 || !event.fingerList.length) return;
    this.navDrag = Math.max(0, Math.min(3, index + event.fingerList[0].localX * 4 / this.navWidth - 0.5));
  }

  finishNav(): void {
    if (this.navDrag < 0) return;
    const target = Math.round(this.navDrag);
    this.navDrag = -1;
    if (this.main() && TABS[target] !== this.ws.tab) this.ws.switchTab(TABS[target]);
  }

  @Builder
  NavItem(index: number, page: string, label: string, pic: Resource) {
    Row({space: this.widthVp < 380 ? 3 : 6}) {
      Image(pic).width(this.widthVp < 380 ? 18 : 21).height(this.widthVp < 380 ? 18 : 21).draggable(false)
        .colorFilter(iconFilter(Math.round(this.navPosition()) === index ? accent(this.dark()) : ink(this.dark())))
      Text(label).fontSize(this.widthVp < 350 ? 12 : 14).maxFontScale(1.15).fontWeight(Math.round(this.navPosition()) === index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(Math.round(this.navPosition()) === index ? accent(this.dark()) : ink(this.dark())).maxLines(1)
    }.layoutWeight(1).height(48).justifyContent(FlexAlign.Center).id('nav-' + page)
      .accessibilityGroup(true).accessibilityText(label + (this.ws.tab === label ? '，已选中' : ''))
      .onClick(() => { this.ws.switchTab(label); })
  }

  @Builder
  NavTrack() {
    Stack({alignContent: Alignment.Start}) {
      Row().width('25%').height(this.tabHeight).borderRadius(this.barRadius - this.tabInset)
        .backgroundColor(this.dark() ? '#5036BDA5' : '#30139680')
        .translate({x: this.navPosition() * this.navWidth / 4})
        .animation({duration: this.navDrag >= 0 ? 0 : this.duration(180), curve: Curve.EaseOut})
        .id('nav-slider').hitTestBehavior(HitTestMode.None)
      Row() {
        this.NavItem(0, 'home', '首页', $r('app.media.ic_home'))
        this.NavItem(1, 'banks', '题库', $r('app.media.ic_book'))
        this.NavItem(2, 'me', '我的', $r('app.media.ic_user'))
        this.NavItem(3, 'plan', '计划', $r('app.media.ic_plan'))
      }.width('100%').height(this.barHeight)
    }.width('calc(100% - 16vp)').height(this.barHeight)
      .onAreaChange((oldArea: Area, area: Area) => { this.navWidth = Number(area.width); })
      .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 4})
        .onActionStart((event: GestureEvent) => { this.followNav(event); })
        .onActionUpdate((event: GestureEvent) => { this.followNav(event); })
        .onActionEnd(() => { this.finishNav(); })
        .onActionCancel(() => { this.navDrag = -1; }))
  }

  private readonly nativeInset: number = 12;
  private readonly nativeSelectionHeight: number = this.barHeight - 2 * this.nativeInset;

  // All four clipped fragments must use the same moving outline during a drag.
  navCorners(): BorderRadiuses {
    const position = this.navPosition();
    const inner = 12;
    const extra = this.nativeSelectionHeight / 2 - inner;
    const left = inner + extra * Math.max(0, 1 - position);
    const right = inner + extra * Math.max(0, position - 2);
    return {topLeft: left, bottomLeft: left, topRight: right, bottomRight: right};
  }

  @Builder
  NativeTab(index: number, page: string, label: string, pic: Resource) {
    Stack({alignContent: Alignment.Start}) {
      Row().width('100%').height(this.nativeSelectionHeight).borderRadius(this.navCorners())
        .backgroundColor(this.dark() ? '#5036BDA5' : '#30139680')
        .translate({x: ((this.navPosition() - index) * 100) + '%'})
        .hitTestBehavior(HitTestMode.None)
      Row({space: this.widthVp < 380 ? 3 : 6}) {
        Image(pic).width(this.widthVp < 380 ? 18 : 21).height(this.widthVp < 380 ? 18 : 21).draggable(false)
          .colorFilter(iconFilter(Math.round(this.navPosition()) === index ? accent(this.dark()) : ink(this.dark())))
        Text(label).fontSize(this.widthVp < 350 ? 12 : 14).maxFontScale(1.15).fontWeight(Math.round(this.navPosition()) === index ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(Math.round(this.navPosition()) === index ? accent(this.dark()) : ink(this.dark())).maxLines(1)
      }.justifyContent(FlexAlign.Center).width('100%').height(48)
    }.width('100%').height(48).clip(true).id('nav-' + page)
      .accessibilityGroup(true).accessibilityText(label + (this.ws.tab === label ? '，已选中' : ''))
      .onAreaChange((before: Area, area: Area) => { this.navWidth = Number(area.width) * 4; })
      .parallelGesture(PanGesture({direction: PanDirection.Horizontal, distance: 4})
        .onActionStart((event: GestureEvent) => { this.followNav(event, index); })
        .onActionUpdate((event: GestureEvent) => { this.followNav(event, index); })
        .onActionEnd(() => { this.finishNav(); })
        .onActionCancel(() => { this.navDrag = -1; }))
  }


  @Builder
  NativeFeed(label: string) {
    if (this.ws.router.page === label) {
      Scroll(this.scroller) {
        Column({space: 12}) { this.Content() }
          .width('100%').alignItems(HorizontalAlign.Start)
          .padding({top: 74, bottom: 104, left: this.inset(), right: this.inset()})
      }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
        .onDidScroll(() => {
          if (this.ws.router.page === label) this.titleRaised = this.scroller.currentOffset().yOffset > (this.titleRaised ? 1 : 5);
        })
    }
  }

  @Builder
  NativeTabs() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      Tabs({barPosition: BarPosition.End, index: TABS.indexOf(this.ws.tab)}) {
        TabContent() { this.NativeFeed('首页') }
          .tabBar(this.NativeTab(0, 'home', '首页', $r('app.media.ic_home')))
        TabContent() { this.NativeFeed('题库') }
          .tabBar(this.NativeTab(1, 'banks', '题库', $r('app.media.ic_book')))
        TabContent() { this.NativeFeed('我的') }
          .tabBar(this.NativeTab(2, 'me', '我的', $r('app.media.ic_user')))
        TabContent() { this.NativeFeed('计划') }
          .tabBar(this.NativeTab(3, 'plan', '计划', $r('app.media.ic_plan')))
      }.width('100%').height('100%').vertical(false).barOverlap(true).scrollable(false)
        .id('nav-material').barHeight(this.barHeight).animationDuration(this.duration(200))
        .barFloatingStyle({
          barWidth: {smallBarWidth: 344, mediumBarWidth: 400, largeBarWidth: 420},
          barSideMargin: this.inset() + 4, barBottomMargin: 12, maskHeight: 96,
          maskColor: this.dark() ? '#99101516' : '#99F9FBFA', systemMaterial: this.glass()
        })
        .onChange((index: number) => {
          if (this.main() && TABS[index] && TABS[index] !== this.ws.tab) this.ws.switchTab(TABS[index]);
        })
    }
  }

  @Builder
  BottomNav() {
      Stack() { this.NavTrack() }
        .width('calc(100% - 8vp)').constraintSize({maxWidth: 420}).height(this.barHeight)
        .borderRadius(this.barRadius)
        .attributeModifier(new TabletSurface(this.nativeBar, this.glass(), this.dark(), true, false))
        .shadow({radius: 22, color: this.dark() ? '#48000000' : '#230C5349', offsetY: 4})
        .margin({bottom: 12})

  }

  private portraitTablet(): boolean {
    return this.wide() && this.heightVp > this.widthVp;
  }

  private compactRail(): boolean { return this.portraitTablet() || this.widthVp < 1080; }
  private railSelected(page: string): boolean {
    if (this.ws.inSettings()) return page === 'settings';
    if (this.isPaper() || this.catalogPage() || this.ws.router.page === '学习复盘') return page === 'banks';
    return ['home', 'banks', 'me', 'plan'][TABS.indexOf(this.ws.tab)] === page;
  }

  @Builder
  RailIcon(page: string, pic: Resource, size: number) {
    Image(pic).width(size).height(size).draggable(false)
      .colorFilter(iconFilter(this.railSelected(page) ? accent(this.dark()) : ink(this.dark())))
  }

  @Builder
  RailItem(page: string, label: string, pic: Resource) {
    Row({space: 14}) {
      if (this.portraitTablet()) {
        Column({space: 7}) {
          this.RailIcon(page, pic, 26)
          Text(label).fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor(this.railSelected(page) ? accent(this.dark()) : ink(this.dark()))
        }
      } else {
        this.RailIcon(page, pic, 23)
        if (!this.compactRail()) {
          Text(label).fontSize(18).fontWeight(FontWeight.Medium)
            .fontColor(this.railSelected(page) ? accent(this.dark()) : ink(this.dark()))
        }
      }
    }.width('100%').height(this.portraitTablet() ? 88 : this.heightVp < 490 ? 46 : 54).borderRadius(16)
      .justifyContent(this.compactRail() ? FlexAlign.Center : FlexAlign.Start)
      .padding({left: this.compactRail() ? 0 : 21})
      .attributeModifier(this.tabletSurface(true, true, this.railSelected(page)))
      .animation({duration: this.duration(190), curve: Curve.EaseOut})
      .accessibilityGroup(true).accessibilityText(label + (this.railSelected(page) ? '，已选中' : '')).id('rail-' + page)
      .clickEffect(this.press()).onClick(() => { if (this.ws.router.page !== label) this.ws.switchTab(label); })
  }

  @Builder
  Rail() {
    Column({space: this.portraitTablet() ? 18 : this.heightVp < 490 ? 6 : 12}) {
      Row({space: 12}) {
        Image($r('app.media.entry_icon')).width(40).height(40)
        if (!this.compactRail()) {
          Text('题岸').fontSize(26).fontWeight(FontWeight.Bold).fontColor(ink(this.dark()))
        }
      }.width('100%').justifyContent(this.compactRail() ? FlexAlign.Center : FlexAlign.Start)
        .padding({left: this.compactRail() ? 0 : 16}).margin({bottom: this.portraitTablet() ? 48 : this.heightVp < 490 ? 9 : 30})
      this.RailItem('home', '首页', $r('app.media.ic_home'))
      this.RailItem('banks', '题库', $r('app.media.ic_book'))
      this.RailItem('me', '我的', $r('app.media.ic_user'))
      this.RailItem('plan', '计划', $r('app.media.ic_plan'))
      Blank()
      this.RailItem('settings', '设置', $r('app.media.ic_settings'))
    }.width(this.portraitTablet() ? 112 : this.compactRail() ? 84 : 206).height('100%')
      .padding({top: this.heightVp < 490 ? 14 : 30, bottom: this.heightVp < 490 ? 12 : 24, left: this.compactRail() ? 10 : 20, right: this.compactRail() ? 10 : 20})
      .backgroundColor(this.dark() ? '#BA182526' : '#ACFFFFFF')
      .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, {colorMode: this.dark() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT})
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  Tool(key: string, label: string, pic: Resource, action: () => void) {
    Button({type: ButtonType.Normal}) {
      if (key === 'page-back') { BackMark({color: ink(this.dark())}) }
      else { Icon({src: pic, color: ink(this.dark()), scaleVp: 22}) }
    }.width(44).height(44).padding(0).borderRadius(13)
      .attributeModifier(new TabletSurface(this.nativeBar, this.glass(), this.dark(), true, false))
      .clickEffect(this.press()).id(key).accessibilityText(label).onClick(action)
  }

  @Builder
  MainTitle() {
    Row() {
      Stack({alignContent: Alignment.Center}) {
        // Both layers scale about one center. Only their parent moves.
        Stack() {
          if (this.nativeBar) {
            if (deviceInfo.apiAvailable('26.0.0')) {
              Row().width('100%').height('100%').borderRadius(14)
                .systemMaterial(this.glass(false)).id('header-glass')
            }
          } else {
            Row().width('100%').height('100%').borderRadius(14)
              .backgroundColor(panel(this.dark())).backgroundBlurStyle(BlurStyle.COMPONENT_THIN)
          }
        }.width(70).height(44)
          .opacity(this.titleRaised ? 1 : 0)
          .scale({x: this.titleRaised ? 1 : 0.92, y: this.titleRaised ? 1 : 0.86})
          .animation({duration: this.duration(280), curve: Curve.EaseInOut})
        Text(this.ws.router.page === '首页' ? '题岸' : this.ws.router.page)
          .fontWeight(FontWeight.Bold).fontColor(ink(this.dark())).fontSize(24).maxLines(1).maxFontScale(1.3)
          .scale({x: this.titleRaised ? 0.875 : 1, y: this.titleRaised ? 0.875 : 1})
          .animation({duration: this.duration(300), curve: Curve.EaseInOut})
          .id(this.titleRaised ? 'raised-title' : 'plain-title')
      }.width(70).height(44)
        .translate({x: this.titleRaised ? 0 : -11})
        .animation({duration: this.duration(300), curve: Curve.EaseInOut})
        .id('title-anchor')
    }.layoutWeight(1).hitTestBehavior(HitTestMode.None)
  }

  private catalogPage(): boolean {
    return ['题库', '科目题库', '搜索题库'].includes(this.ws.router.page);
  }

  @Builder
  Header() {
    Row({space: this.wide() ? 14 : 10}) {
      if (!this.main() || (!this.wide() && this.ws.router.page === '题库')) {
        this.Tool('page-back', '返回', $r('app.media.ic_back'), () => { this.ws.back(); })
      }
      if (this.catalogPage() && !this.wide() && this.nativeBar) {
        CatalogSearch({ws: this.ws, dark: this.dark(), wide: false}).layoutWeight(1)
          .transition(this.arrival(0, 5, 170))
      } else if (this.main() && !this.wide() && !this.catalogPage()) {
        this.MainTitle()
      } else {
        Text(this.catalogPage() ? '题库' : this.ws.router.page).fontSize(this.wide() ? 26 : this.main() ? 24 : 21)
          .fontWeight(FontWeight.Bold).fontColor(ink(this.dark())).layoutWeight(1)
          .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
      }
      if (this.wide() && this.catalogPage()) {
        CatalogSearch({ws: this.ws, dark: this.dark(), wide: true}).width('58%')
      }
      if (this.ws.router.page === '首页') {
        this.Tool('open-search', '搜索题库', $r('app.media.ic_search'), () => this.ws.go('搜索题库'))
      } else if (this.ws.router.page === '我的' && !this.wide()) {
        this.Tool('open-settings', '设置', $r('app.media.ic_settings'), () => this.ws.go('设置'))
      } else if (this.ws.router.page === '题库') {
        if (this.ws.spaces.length > 1) {
          this.Tool('catalog-space', '切换练习空间', $r('app.media.ic_layers'), () => this.ws.go('切换练习空间'))
        }
      } else if (this.ws.router.page === '计划') {
        Button({type: ButtonType.Normal}) {
          Row({space: 6}) {
            Icon({src: $r('app.media.ic_layers'), color: accent(this.dark()), scaleVp: 17})
            Text(this.ws.hasSpace() ? '切换空间' : '学习空间').fontSize(14)
              .fontWeight(FontWeight.Medium).fontColor(accent(this.dark()))
          }
        }.height(44).padding({left: 12, right: 12}).borderRadius(14).clickEffect(this.press()).backgroundColor(panel(this.dark()))
          .id('spaces').onClick(() => this.ws.go('学习空间'))
      }
    }.width('100%').height(this.wide() ? 78 : 66)
      .padding({left: this.inset(), right: this.inset()})
      .backgroundBlurStyle(this.main() && !this.wide() && this.titleRaised ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE,
        {colorMode: this.dark() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT})
      .backgroundColor(this.main() && !this.wide() && this.titleRaised ?
        (this.dark() ? '#D9101516' : '#E5F9FBFA') : Color.Transparent)
      .hitTestBehavior(this.main() && !this.titleRaised ? HitTestMode.Transparent : HitTestMode.Default)
  }

  private inset(): number {
    return this.wide() ? (this.portraitTablet() ? 34 : this.compactRail() ? 18 : 36) : this.widthVp >= 600 ? 36 : this.widthVp < 360 ? 14 : 18;
  }

  @Builder
  Content() {
    if (this.ws.router.page === '首页') {
      PracticeHome({ws: this.ws, dark: this.dark(), wide: this.wide(), portrait: this.portraitTablet(), viewport: this.widthVp})
    } else if (this.ws.router.page === '计划') {
      StudyHome({ws: this.ws, dark: this.dark(), wide: this.wide(), across: this.widthVp >= 600})
    } else if (this.ws.router.page === '新建目标' || this.ws.router.page === '调整目标') {
      GoalEditor({ws: this.ws, dark: this.dark(), wide: this.wide()})
    } else if (this.ws.router.page === '用卷进度') {
      PlanBanks({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '复习日程') {
      RecapSchedule({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '目标详情' || this.ws.router.page === '计划版本' || this.ws.router.page === '学习计划' || this.ws.router.page === '知识结构' || this.ws.router.page === '知识点详情' || this.ws.router.page === '学习任务') {
      PlanViews({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '远端题库') {
      RemoteBanks({ws: this.ws, dark: this.dark(), wide: this.wide()})
    } else if (this.ws.router.page === '引入题库') {
      LinkPaper({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '互动课堂') {
      LessonStudio({ws: this.ws, dark: this.dark(), wide: this.wide()})
    } else if (this.ws.router.page === '组卷') {
      Compose({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '题库' || this.ws.router.page === '搜索题库' || this.ws.router.page === '科目题库' || this.ws.router.page === '题库详情' || this.ws.router.page === '题库建设') {
      BankViews({ws: this.ws, dark: this.dark(), wide: this.wide(), portrait: this.portraitTablet(),
        viewport: this.widthVp, nativeBar: this.nativeBar, scroller: this.scroller})
    } else if (this.ws.router.page === '逐题核验') {
      VerifyQueue({ws: this.ws, dark: this.dark(), wide: this.wide()})
    } else if (this.ws.router.page === '新建题目' || this.ws.router.page === '编辑题目') {
      QuestionEditor({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '导入题库') {
      BankImport({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '学习复盘' || this.ws.router.page === '学习报告' || this.ws.router.page === '练习记录' || this.ws.router.page === '复习队列' || this.ws.router.page === '每日回顾') {
      Reports({ws: this.ws, dark: this.dark(), wide: this.wide()})
    } else if (this.ws.router.page === '我的' || this.ws.router.page === '切换练习空间' || this.ws.router.page === '学习空间' || this.ws.router.page === '设置' || this.ws.router.page === '关于与隐私' || this.ws.router.page === '许可声明' || this.ws.router.page === '备份与恢复') {
      Profile({ws: this.ws, dark: this.dark(), wide: this.wide()})
    } else if (this.ws.router.page === '隐私保护') {
      PrivacyPanel({dark: this.dark(), guarded: this.guarded, maskRequested: this.maskRequested, cycle: this.lockCycle,
        changed: () => { this.refreshPrivacy(); }, lockNow: () => {
          this.lockCycle++;
          this.locked = true;
          this.ws.foreground = false;
        }})
    } else if (this.ws.router.page === '本地诊断') {
      Diagnostics({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '添加资料') {
      SourceImport({ws: this.ws, dark: this.dark()})
    } else if (['会话摘要', '摘要依据'].includes(this.ws.router.page)) {
      ConversationSummary({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '本节例题') {
      BankExamples({ws: this.ws, dark: this.dark(), topic: this.ws.router.id, reader: true})
    } else if (this.ws.router.page === '复习建议') {
      RevisionAdvice({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '协作复核') {
      PeerReview({ws: this.ws, dark: this.dark()})
    } else if (this.ws.router.page === '查找依据') {
      SemanticSearch({ws: this.ws, dark: this.dark()})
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

  private isPaper(): boolean {
    return this.ws.router.page === '答题' || this.ws.router.page === '复盘';
  }

  @Builder
  Body() {
    Row() {
      if (this.wide() && !this.inkFull && (!this.portraitTablet() || !this.isPaper())) { this.Rail() }
      Stack({alignContent: Alignment.Top}) {
        if (this.isPaper()) {
          ForEach([this.ws.router.page + '/' + this.ws.router.id], (session: string) => {
            QuizView({ws: this.ws, dark: this.dark(), wide: this.wide(), portrait: this.portraitTablet(),
            compact: this.compactRail(), inkFullChange: (full: boolean) => { this.inkFull = full; }})
          }, (session: string) => session)
        } else if (this.main() && this.nativeBar && !this.wide()) {
          this.NativeTabs()
          this.Header()
        } else {
          Column() {
            if ((!this.main() || this.wide()) && this.ws.router.page !== '首页') { this.Header() }
            if (this.ws.router.page === '学习台') {
              StudyDesk({ws: this.ws, dark: this.dark()}).padding({left: this.inset(), right: this.inset(), bottom: 16}).layoutWeight(1)
            } else {
            Scroll(this.scroller) {
              Column() {
                ForEach([this.ws.router.page + "/" + this.ws.router.id + "/" + this.ws.router.detail + "/" + this.ws.space.id], (key: string) => {
                  Column({space: 13}) {
                    this.Content()
                  }.width('100%').alignItems(HorizontalAlign.Start)
                    .transition(this.arrival(this.main() ? 0 : 12, this.main() ? 10 : 0, 215))
                }, (key: string) => key)
              }.width('100%').alignItems(HorizontalAlign.Start)
                .padding({left: this.inset(), right: this.inset(),
                  top: this.main() && !this.wide() ? 74 : this.ws.router.page === '首页' ? 24 : 7,
                  bottom: this.main() && !this.wide() ? 104 : 42})
            }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(this.main() ? BarState.Off : BarState.Auto)
              .edgeEffect(EdgeEffect.Spring)
              .onDidScroll(() => {
                if (this.main() && !this.wide()) this.titleRaised = this.scroller.currentOffset().yOffset > (this.titleRaised ? 1 : 5);
              })
            }
          }.width('100%').constraintSize({maxWidth: this.main() || this.catalogPage() || ['学习台', '设置'].includes(this.ws.router.page) ? 1480 : 960}).height('100%')
          if (this.main() && !this.wide()) {
            Column() {
              this.Header()
              Blank()
              Row() { this.BottomNav() }.width('100%').justifyContent(FlexAlign.Center)
                .padding({left: this.inset(), right: this.inset()})
            }.height('100%').width('100%').hitTestBehavior(HitTestMode.Transparent)
          }
        }
      }.layoutWeight(1).height('100%')
    }.width('100%').height('100%')
  }

  @Builder
  LockScreen() {
    Stack() {
      if (!this.concealedPage) {
        Scroll() {
          Column({space: 22}) {
            this.Brand()
            LineText({text: '请使用本机 PIN 继续学习。', dark: this.dark()})
            PinPanel({dark: this.dark(), cycle: this.lockCycle, done: () => {
              if (!this.concealedPage && this.locked) {
                this.locked = false;
                this.ws.foreground = true;
                this.ws.scheduleExams();
                this.ws.resume();
              }
            }})
          }.width('90%').constraintSize({maxWidth: 390}).padding({top: 52, bottom: 42, left: 12, right: 12})
        }.width('100%').height('100%').align(Alignment.Center).scrollBar(BarState.Off)
      } else { this.Brand() }
    }.width('100%').height('100%').backgroundColor(canvas(this.dark()))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  build() {
    Stack({alignContent: Alignment.Bottom}) {
      Column().width('100%').height('100%').backgroundColor(canvas(this.dark()))
        .radialGradient({center: ['85%', '0%'], radius: '85%', colors: [
          [this.dark() ? '#1B3735' : '#DDF5EF', 0], [canvas(this.dark()), 0.85]]})
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      WithTheme({theme: interfaceTheme(this.dark()), colorMode: this.dark() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT}) {
        Stack({alignContent: Alignment.Center}) {
          Stack() {
          if (this.ws.ready) {
            this.Body()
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
          .visibility(this.locked || this.concealedPage ? Visibility.Hidden : Visibility.Visible)
          .enabled(!this.locked && !this.concealedPage)
          .accessibilityLevel(this.locked || this.concealedPage ? 'no-hide-descendants' : 'auto')
      }
      if (this.ws.message && !this.locked && !this.concealedPage) {
        Text(this.ws.message).fontSize(15).fontColor('#FFFFFF').backgroundColor('#EE183C35')
          .constraintSize({maxWidth: '90%'}).padding(15).borderRadius(16)
          .margin({bottom: this.main() ? 80 : 24}).onClick(() => { this.ws.message = ''; })
      }
    }.width('100%').height('100%').onAreaChange((old: Area, area: Area) => {
      this.widthVp = Number(area.width);
      this.heightVp = Number(area.height);
    }).bindContentCover(this.locked || this.concealedPage, this.LockScreen(),
      { modalTransition: ModalTransition.NONE, onWillDismiss: () => {} })
  }
}
