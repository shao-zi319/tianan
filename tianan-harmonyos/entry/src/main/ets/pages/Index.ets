import { syncImages, trackImages } from '../services/StemMedia';
import { IllustratedStem } from './IllustratedStem';
import { StemToken, stemTokens, fillParts, fillState, fillSummary, richFill, displayStem, optionState, resolved, progressState, progressIndex,
  submissionState, credit, pointsLabel, scoreLabel, latestScores, previousScore } from '../model/Feedback';
import { deviceInfo } from '@kit.BasicServicesKit';
import { curves, window, uiMaterial } from '@kit.ArkUI';
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { Attempt, PaperScore, Bank, BankSummary, Question, SubjectGroup, StudyMark, MarkGroup, groupMarks, correct, toggle, validBank, subjectId, subjectName, paperTitle, sectionKind, objective, visibleAttempts } from '../model/Quiz';
import { CategoryLabel, CourseDirectory, SemesterGroup, buildDirectory, matchingPapers, semesterGroups } from '../model/Catalog';
import { catalog, download } from '../services/BankApi';
import { syncPractice } from '../services/Practice';
import { Account, School, roleName, managesBanks, passwordHash, accountInfo, blankAccount, hasProgram, programName, readToken, signOut, storeToken } from '../services/Account';
import { ApiError, expired, problemText } from '../services/Gateway';
import { ReviewText } from './ReviewText';
import { Discussion } from './Discussion';

import { bankName, readLocal, writeLocal } from '../services/Local';
import { AccountPanel } from './AccountPanel';
import { PracticeWaves } from './ShoreFlow';
import { ProgramPanel } from './ProgramPicker';
import { AdminPanel } from './AdminPanel';
import { Review, reviewable, reviewMessage, pendingShorts } from '../model/Review';
import { InkPad } from '../model/InkPad';
import { accentColor, selectionColor, interfaceTheme, iconFilter } from '../model/Theme';
import { InkCommands, InkPreferences } from '../model/InkPreferences';
import { InkStrip } from './InkStrip';
import { Tool as InkTool } from '../model/InkDrawing';
import { InkSurface } from './InkSurface';
import { ReviewRequest } from '../services/ReviewApi';
import { ReviewProfile, readReviewConfig } from '../services/ReviewConfig';
import { ReviewSettings } from './ReviewSettings';
import { SelectionAccessibility } from './SelectionAccessibility';
import { withPersonalPapers } from '../model/Catalog';
import { PersonalLibrary, isPersonal } from '../services/PersonalLibrary';
import { PaperUpload } from './PaperUpload';
import { ReviewError } from '../model/Review';

interface OfflineMenu {
  sessionHash: string;
  user: Account;
  schools: School[];
  directory: CourseDirectory;
}

// Only keep detailed answers in memory. Persistent history remains a score summary.
interface SessionReview {
  version: string;
  subject: string;
  questions: Question[];
  choices: number[][];
  written: string[];
  inkImages: string[];
  inkDarkImages: string[];
  states: string[];
  origins?: StudyMark[];
}

// Apply material directly to the touch target so ArkUI can track the finger.
class TabletSurface implements AttributeModifier<CommonAttribute> {
  private native: boolean;
  private material: uiMaterial.ImmersiveMaterial | undefined;
  private dark: boolean;
  private active: boolean;
  private tinted: boolean;

  constructor(native: boolean, material: uiMaterial.ImmersiveMaterial | undefined,
    dark: boolean, active: boolean, tinted: boolean) {
    this.native = native;
    this.material = material;
    this.dark = dark;
    this.active = active;
    this.tinted = tinted;
  }

  applyNormalAttribute(node: CommonAttribute): void {
    // Keep edges readable on flat backgrounds and renderers without dynamic highlights.
    if (this.native) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        node.systemMaterial(this.material);
      }
    } else {
      node.backgroundBlurStyle(this.active ? BlurStyle.COMPONENT_THIN : BlurStyle.NONE,
        {colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT});
    }
    const tint = this.tinted ? (this.dark ? '#5036BDA5' : '#35139680') :
      (this.dark ? '#CE212C2C' : '#CFFFFFFF');
    node.backgroundColor(this.active ? tint : Color.Transparent)
      .shadow({radius: this.active ? 14 : 0, color: this.dark ? '#40000000' : '#190A5248', offsetY: 3});
  }
}

class ReviewState {
  pending: boolean = false;
  result: Review | null = null;
  error: string = '';
}

// Pass filtered data to ArkUI builders by reference so search and refresh update mounted tabs.
interface CourseListData { subjects: SubjectGroup[]; }
interface SemesterListData { groups: SemesterGroup[]; }
interface PaperListData { subject: SubjectGroup; papers: BankSummary[]; }

// A session has a fixed question order. Swiper only builds the visible and adjacent pages.
class QuizPages implements IDataSource {
  private items: Question[];
  constructor(items: Question[]) { this.items = items; }
  totalCount(): number { return this.items.length; }
  getData(index: number): Question { return this.items[index]; }
  registerDataChangeListener(listener: DataChangeListener): void {}
  unregisterDataChangeListener(listener: DataChangeListener): void {}
}

@Entry
@Component
struct Index {
  @State @Watch('updateBars') gate: string = 'checking';
  @State @Watch('updateBars') private launching: boolean = true;
  @State @Watch('updateBars') private loginReveal: boolean = false;
  @State private foregroundPage: boolean = true;
  private loginBack: () => boolean = () => false;
  @State account: Account = blankAccount();
  @State schools: School[] = [];
  @State accountHint: string = '';
  @State adminVerified: boolean = false;
  @State token: string = '';
  private epoch: number = 0;
  private adminBack: () => void = () => { this.closeAdmin(); };
  @State view: string = 'home';
  @State dark: boolean = false;
  @State theme: string = 'system';
  @StorageProp('tiananDark') @Watch('applyAppearance') appDark: boolean = false;
  @State directory: CourseDirectory = buildDirectory({ banks: [] });
  private remoteDirectory: CourseDirectory = buildDirectory({ banks: [] });
  @State private personalPapers: BankSummary[] = [];
  @State history: Attempt[] = [];
  @State lastScores: PaperScore[] = [];
  @State submitted: string[] = [];
  private allHistory: Attempt[] = [];
  private recentReviews: Map<string, SessionReview> = new Map();
  private currentBank: string = '';
  private currentCode: string = '';
  private currentVersion: string = '';
  private reviewOrigin: string = 'banks';
  @State questions: Question[] = [];
  @State choices: number[][] = [];
  @State cursor: number = 0;
  @State progressPage: number = 0;
  @State seen: boolean[] = [];
  @State progressWidth: number = 0;
  @State scrubOpen: boolean = false;
  @State scrubX: number = 0;
  @State scrubY: number = 0;
  private scrubSpring: ICurve = curves.springMotion(0.24, 0.66, 0.08);
  private scrubFinger: number = -1;
  private scrubStart: number = 0;
  private scrubTarget: number = -1;
  @State score: number = 0;
  @State gradedTotal: number = 0;
  @State blanks: string[][] = [];
  @State checkedFills: boolean[] = [];
  @State written: string[] = [];
  @State inkImages: string[] = [];
  @State inkDarkImages: string[] = [];
  @State inkPage: number = -1;
  @State private inkExpanded: boolean = false;
  private inkCardCurve: ICurve = curves.cubicBezierCurve(0.30, 0, 0.20, 1);
  @State inkFull: boolean = false;
  @State inkCount: number = 0;
  @State canRedoInk: boolean = false;
  @State canUndoInk: boolean = false;
  @State inkWheel: boolean = false;
  @State inkTool: InkTool = InkTool.Pen;
  @State inkPanel: string = '';
  @State inkPreferences: InkPreferences = new InkPreferences();
  private readonly inkCommands: InkCommands = new InkCommands();
  private inkEdited: boolean = false;
  @State inkError: string = '';
  private readonly pads: Map<number, InkPad> = new Map();
  private pad: InkPad = new InkPad();
  @State reviews: ReviewState[] = [];
  @State reviewProfile: ReviewProfile = { endpoint: '', model: '' };
  @State reviewSheet: boolean = false;
  @State reviewAfterSave: number = -1;
  private reviewTasks: Map<number, ReviewRequest> = new Map();
  @State submitting: boolean = false;
  private gradingRequest: ReviewRequest | null = null;
  @State title: string = '';
  @State search: string = '';
  @State activeMajor: string = '';
  @State activeSubject: string = '';
  @State activeKind: string = '';
  private directorySearch: string = '';
  private directoryOffset: number = -1;
  @State quizSubject: string = '';
  @State modeOpen: boolean = false;
  private heldFinger: number = -1;
  @State thumbPressed: boolean = false;
  @State modeOffset: number = 0;
  @State mode: string = 'practice';
  @State busy: boolean = false;
  @State status: string = '';
  @State notice: string = '';
  @State autoNext: boolean = false;
  private readonly delays: number[] = [100, 500, 1000, 2000, 3000];
  @State delayIndex: number = 2;
  @State instant: boolean = false;
  dir: string = '';
  @State commentsOn: boolean = true;
  @State marks: StudyMark[] = [];
  @State markError: string = '';
  @State expandedSections: string[] = [];
  private readonly previewSize: number = 5;
  private allMarks: StudyMark[] = [];
  private quizOrigin: string = 'banks';
  private collectionOrigins: StudyMark[] = [];

  private loadMarks(): void {
    try {
      const items = JSON.parse(readLocal(this.dir, this.personal('study.json')) || '[]') as StudyMark[];
      if (!Array.isArray(items) || !items.every((r: StudyMark) => !!r && typeof r.bank === 'string' &&
        typeof r.version === 'string' && typeof r.qid === 'string' && typeof r.title === 'string' &&
        typeof r.stem === 'string' && (r.kind === 'wrong' || r.kind === 'favorite'))) {
        throw new Error('Invalid local collection');
      }
      this.allMarks = items;
      this.markError = '';
      this.filterMarks();
    } catch (_) {
      this.markError = '本机记录读取失败';
    }
  }

  private filterMarks(): void {
    const banks = this.directory.snapshot.banks;
    this.marks = this.allMarks.filter((r: StudyMark) =>
      banks.some((b: BankSummary) => b.canPractice && b.id === r.bank && (!!r.question || b.version === r.version)));
  }

  private mark(kind: string, ids: string[], enabled: boolean, cleared: string[] = []): void {
    if ((!ids.length && !cleared.length) || this.markError || !this.account.id) return;
    const selected = new Set<string>(ids);
    const removed = new Set<string>(cleared);
    const byOrigin = new Set<string>();
    const added: StudyMark[] = [];
    this.questions.forEach((q: Question, pos: number) => {
      if (!selected.has(q.id) && !removed.has(q.id)) return;
      const origin = this.collectionOrigins[pos];
      const bank = origin ? origin.bank : this.currentBank;
      const version = origin ? origin.version : this.currentVersion;
      const qid = origin ? origin.qid : q.id;
      byOrigin.add(this.markKey(bank, version, qid));
      if (enabled && selected.has(q.id) && !removed.has(q.id)) {
        added.push({bank: bank, version: version, qid: qid, stem: q.stem.slice(0, 100) || '图片题',
          title: origin ? origin.title : this.title, kind: kind, question: this.copyCollectionQuestion(q, qid)});
      }
    });
    const next = added.concat(this.allMarks.filter((r: StudyMark) =>
      r.kind !== kind || !byOrigin.has(this.markKey(r.bank, r.version, r.qid))));
    if (!added.length && next.length === this.allMarks.length) return;
    try {
      if (!this.dir) throw new Error('Missing app directory');
      writeLocal(this.dir, this.personal('study.json'), JSON.stringify(next));
      this.allMarks = next;
      this.filterMarks();
    } catch (_) {
      this.notice = '本机记录保存失败，请检查存储空间后重试。';
    }
  }

  private markKey(bank: string, version: string, qid: string): string {
    return JSON.stringify([bank, version, qid]);
  }

  private copyCollectionQuestion(q: Question, id: string): Question {
    return { id: id, type: q.type, stem: q.stem, stemImages: q.stemImages, options: q.options.slice(), answer: q.answer.slice(),
      analysis: q.analysis, reference: q.reference, answerSource: q.answerSource };
  }

  private collectionQuestion(mark: StudyMark): Question | undefined {
    if (mark.question && mark.question.id === mark.qid && typeof mark.question.stem === 'string' &&
      Array.isArray(mark.question.options) && Array.isArray(mark.question.answer)) return mark.question;
    const item = this.directory.snapshot.banks.find((b: BankSummary) =>
      b.canPractice && b.id === mark.bank && b.version === mark.version);
    if (!item) return undefined;
    try {
      const bank = JSON.parse(readLocal(this.dir, this.personal(bankName(item.id)))) as Bank;
      if (validBank(bank, item)) return bank.questions.find((q: Question) => q.id === mark.qid);
    } catch (_) {}
    return undefined;
  }

  private openCollection(group: MarkGroup, kind: string): void {
    if (!this.token || this.busy) return;
    const questions: Question[] = [];
    const origins: StudyMark[] = [];
    group.items.forEach((mark: StudyMark) => {
      const question = this.collectionQuestion(mark);
      if (!question) return;
      questions.push(this.copyCollectionQuestion(question, this.markKey(mark.bank, mark.version, mark.qid)));
      origins.push(mark);
    });
    if (!questions.length) {
      this.notice = '旧收藏没有题目正文缓存；重新下载原题库一次后即可生成独立练习卷。';
      return;
    }
    this.collectionOrigins = origins;
    this.currentBank = 'local-collection:' + kind + ':' + group.subject;
    this.currentCode = '';
    this.currentVersion = 'local';
    this.reviewOrigin = 'me';
    this.quizOrigin = 'me';
    this.questions = questions;
    this.resetReviews();
    this.choices = questions.map((): number[] => []);
    this.blanks = questions.map((q: Question): string[] =>
      fillParts(q).filter((part: string, index: number) => index % 2 === 1).map((): string => ''));
    this.checkedFills = questions.map((): boolean => false);
    this.resetInk();
    this.written = questions.map((): string => '');
    this.seen = questions.map((): boolean => false);
    this.pages = new QuizPages(questions);
    this.cursor = 0;
    this.title = group.subject + (kind === 'wrong' ? ' · 错题练习' : ' · 收藏练习');
    this.quizSubject = group.subject;
    this.mode = 'practice';
    this.notice = questions.length < group.items.length ? '部分旧题缺少正文，本次不纳入练习。' : '';
    this.go('quiz');
  }

  private wrongCollection(): boolean {
    return this.currentBank.startsWith('local-collection:wrong:');
  }

  private recordJudgment(q: Question, state: string): void {
    if (state === 'wrong') this.mark('wrong', [q.id], true);
    else if (state === 'right' && this.wrongCollection()) this.mark('wrong', [q.id], false);
  }

  private hasMark(q: Question, kind: string): boolean {
    const index = this.questions.findIndex((item: Question) => item.id === q.id);
    const origin = this.collectionOrigins[index];
    const bank = origin ? origin.bank : this.currentBank;
    const version = origin ? origin.version : this.currentVersion;
    const qid = origin ? origin.qid : q.id;
    return this.marks.some((r: StudyMark) => r.bank === bank && r.version === version &&
      r.qid === qid && r.kind === kind);
  }

  private favorite(q: Question): boolean {
    return this.hasMark(q, 'favorite');
  }

  private showComments(q: Question, page: number): boolean {
    if (!this.commentsOn || !this.token || this.view !== 'quiz' || this.cursor !== page) return false;
    if (this.mode === 'recite') return true;
    if (!this.instant) return false;
    if (objective(q)) return resolved(q, this.choices[page]);
    if (q.type === 'fill' && this.canCheckFill(q)) {
      return this.checkedFills[page] && this.blanks[page].every((s: string) => !!s.trim());
    }
    return this.hasAnswer(page) && this.checkedFills[page];
  }

  private fillJudgment(q: Question, page: number): string {
    return this.canCheckFill(q) ? progressState(q, true, [], this.blanks[page], true, '') : 'seen';
  }

  @Builder
  FavoriteButton(q: Question, inline: boolean = false) {
    Button(this.markError ? '重试读取收藏' : this.favorite(q) ? '★  取消收藏' : '☆  收藏本题',
      {type: ButtonType.Normal}).height(inline ? 32 : 36).borderRadius(inline ? 10 : 18).fontSize(14)
      .padding({left: inline ? 12 : 16, right: inline ? 12 : 16})
      .backgroundColor(this.favorite(q) ? this.soft() : this.neutral()).fontColor(this.accent())
      .onClick(() => {
        this.cancelAdvance();
        if (this.markError) this.loadMarks();
        else this.mark('favorite', [q.id], !this.favorite(q));
      })
  }

  private subjectCards(kind: string): MarkGroup[] {
    return groupMarks(this.marks, this.directory.snapshot.banks, kind);
  }

  private sectionSize(kind: string): number {
    return kind === 'history' ? this.history.length : this.subjectCards(kind).length;
  }

  private cardLimit(kind: string): number {
    return this.expandedSections.includes(kind) ? this.sectionSize(kind) : this.previewSize;
  }

  private toggleSection(kind: string): void {
    if (this.expandedSections.includes(kind)) {
      this.expandedSections = this.expandedSections.filter((key: string) => key !== kind);
    } else {
      this.expandedSections = this.expandedSections.concat([kind]);
    }
  }

  @Builder
  SectionHeading(kind: string, label: string) {
    Row() {
      Text(label).fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.ink())
      Blank()
      if (this.sectionSize(kind) > this.previewSize) {
        Row({space: 3}) {
          Text(this.expandedSections.includes(kind) ? '收起' : '查看全部').fontSize(14).fontColor(this.sub())
          Row() { this.icon($r('app.media.ic_right'), 'sub', 15) }
            .rotate({angle: this.expandedSections.includes(kind) ? -90 : 0})
        }.height(32).id('more-' + kind).accessibilityGroup(true)
          .accessibilityText(this.expandedSections.includes(kind) ? '收起' + label : '查看全部' + label)
          .onClick(() => { this.toggleSection(kind); })
      }
    }.width('100%').margin({top: 10})
  }

  @Builder
  MarkSection(kind: string, label: string, symbol: Resource) {
    this.SectionHeading(kind, label)
    if (this.markError) {
      Text(this.markError + '  点击重试').fontColor(this.red()).onClick(() => { this.loadMarks(); })
    } else if (!this.marks.some((r: StudyMark) => r.kind === kind)) {
      Row({space: 12}) {
        this.icon(symbol, 'sub', 19)
        Text(kind === 'wrong' ? '暂无错题' : '暂无收藏').fontSize(16).fontColor(this.sub()).layoutWeight(1)
        Text('0 题').fontColor(this.sub()).fontWeight(FontWeight.Medium)
      }.padding(16).width('100%').backgroundColor(this.card()).borderRadius(20)
    } else {
      Column({space: 10}) {
        ForEach(this.subjectCards(kind).slice(0, this.cardLimit(kind)), (group: MarkGroup) => {
          Row({space: 12}) {
            this.icon(symbol, 'sub', 19)
            Column({space: 6}) {
              Text(group.subject).fontColor(this.ink()).fontSize(16).maxLines(2)
                .textOverflow({overflow: TextOverflow.Ellipsis})
              Text('独立练习卷').fontSize(13).fontColor(this.sub())
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Text(group.items.length + ' 题').fontColor(this.accent()).fontWeight(FontWeight.Medium)
            Row() { this.icon($r('app.media.ic_right'), 'sub', 18) }
          }.width('100%').padding(16).backgroundColor(this.card()).borderRadius(20)
            .id(kind + ':' + group.subject).accessibilityGroup(true)
            .accessibilityText(label + '，' + group.subject + '，' + group.items.length + ' 题，开始练习')
            .clickEffect(this.press(0.985)).onClick(() => { this.openCollection(group, kind); })
        }, (group: MarkGroup) => kind + ':' + group.subject + ':' +
          group.items.map((r: StudyMark) => r.bank + '/' + r.version + '/' + r.qid).join('|'))
      }.width('100%')
    }
  }

  @Builder
  Collections() {
    this.MarkSection('wrong', '错题集', $r('app.media.ic_mistake'))
    this.MarkSection('favorite', '题目收藏', $r('app.media.ic_favorite'))
  }

  // Keep the API version guards separate from this device capability check for the ArkTS compiler.
  private nativeBar: boolean = false;
  private homeScroll: Scroller = new Scroller();
  private bankScroll: Scroller = new Scroller();
  private profileScroll: Scroller = new Scroller();

  aboutToAppear(): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      try {
        this.nativeBar = uiMaterial.isImmersiveMaterialSupported();
      } catch (_) {
        this.nativeBar = false;
      }
    }
    const ctx = AppStorage.get<common.UIAbilityContext>('tiananContext');
    if (ctx) this.dir = ctx.filesDir;
    this.reducedMotion = readLocal(this.dir, 'motion.txt') === 'reduced';
    this.launching = !this.reducedMotion;
    this.autoNext = readLocal(this.dir, 'autoNext.txt') === 'on';
    const delay = this.delays.indexOf(Number(readLocal(this.dir, 'delayMs.txt')));
    this.delayIndex = delay < 0 ? 2 : delay;
    this.instant = readLocal(this.dir, 'instant.txt') === 'on';
    this.commentsOn = readLocal(this.dir, 'comments.txt') !== 'off';
    const savedTheme = readLocal(this.dir, 'theme.txt');
    this.chooseTheme(savedTheme === 'light' || savedTheme === 'dark' ? savedTheme : 'system', false);
    this.openLocalMenu();
  }

  private sessionHash: string = '';

  private async openLocalMenu(): Promise<void> {
    const stamp = ++this.epoch;
    try {
      const token = await readToken();
      if (stamp !== this.epoch) return;
      this.token = token;
      if (token) {
        const hash = await passwordHash(token);
        if (stamp !== this.epoch) return;
        this.sessionHash = hash;
        const raw = readLocal(this.dir, 'offline-menu.json');
        if (raw) {
          const local = JSON.parse(raw) as OfflineMenu;
          if (local.sessionHash === hash && local.user.id && local.user.role !== 'guest' && hasProgram(local.user, local.schools) &&
            Array.isArray(local.directory.snapshot.banks) && Array.isArray(local.directory.subjects) &&
            Array.isArray(local.directory.placements) && Array.isArray(local.directory.majors)) {
            this.schools = local.schools;
            if (!local.directory.snapshot.banks.every((b: BankSummary) => /^C[0-9]{6}-P[0-9]{6}$/.test(b.code || ''))) {
              this.enterProgram(local.user, buildDirectory({banks: []}));
              this.status = '课程编码已更新，请联网刷新一次题库';
              return;
            }
            this.enterProgram(local.user, local.directory);
            return;
          }
        }
      }
    } catch (_) {
      if (stamp !== this.epoch) return;
      this.notice = '本机资料读取失败，可刷新题库重新加载。';
    }
    this.status = this.token ? '刷新后可在本机保存题库目录' : '登录后可获取题库';
    this.gate = this.token ? 'active' : 'login';
  }

  private cacheMenu(): void {
    if (!this.sessionHash || !this.account.id) return;
    const menu: OfflineMenu = {sessionHash: this.sessionHash, user: this.account,
      schools: this.schools, directory: this.remoteDirectory};
    this.persist('offline-menu.json', JSON.stringify(menu));
  }

  private clearStudy(): void {
    this.allMarks = [];
    this.marks = [];
    this.expandedSections = [];
    this.markError = '';
    this.cancelAdvance();
    this.cancelReviewTasks();
    this.adminBack = () => { this.closeAdmin(); };
    this.adminVerified = false;
    this.reviewProfile = { endpoint: '', model: '' };
    this.reviewSheet = false;
    this.reviewAfterSave = -1;
    this.recentReviews.clear();
    this.allHistory = [];
    this.history = [];
    this.lastScores = [];
    this.submitted = [];
    this.lastId = '';
    this.currentBank = '';
    this.currentCode = '';
    this.currentVersion = '';
    this.questions = [];
    this.pages = new QuizPages([]);
    this.choices = [];
    this.blanks = [];
    this.checkedFills = [];
    this.resetInk();
    this.written = [];
    this.reviews = [];
    this.seen = [];
    this.title = '';
    this.quizSubject = '';
    this.cursor = 0;
    this.clearDirectory();
    this.personalPapers = [];
    this.remoteDirectory = buildDirectory({banks: []});
    this.directory = buildDirectory({banks: []});
    this.online = false;
    this.busy = false;
    this.loadingId = '';
    this.status = '';
    this.notice = '';
    this.view = 'home';
    this.modeOpen = false;
    this.titleRaised = false;
    this.cardExpanded = false;
  }

  private async restoreSession(issued: string = '', signingIn: boolean = false): Promise<void> {
    const stamp = ++this.epoch;
    // Keep the current form mounted until the destination is known.
    if (!signingIn) this.gate = 'checking';
    this.accountHint = '';
    try {
      const token = issued || await readToken();
      if (stamp !== this.epoch) return;
      if (!token) { this.gate = 'login'; return; }
      const hash = await passwordHash(token);
      if (stamp !== this.epoch) return;
      this.sessionHash = hash;
      this.token = token;
      const info = await accountInfo(token);
      if (stamp !== this.epoch) return;
      this.account = info.user;
      this.schools = info.schools;
      if (info.user.role === 'guest') { this.clearStudy(); this.gate = 'guest'; }
      else if (info.user.role === 'admin' && !info.schools.length) {
        if (signingIn) this.loginReveal = !this.reducedMotion;
        this.enterProgram(info.user, buildDirectory({banks: []}));
      } else if (hasProgram(info.user, info.schools)) {
        if (signingIn) this.loginReveal = !this.reducedMotion;
        this.enterProgram(info.user);
      } else this.gate = 'program';
    } catch (e) {
      if (stamp !== this.epoch) return;
      const error = e as Error;
      if (expired(error)) { this.endSession(problemText(error)); return; }
      this.accountHint = problemText(error);
      this.status = this.accountHint;
      this.gate = 'active';
    }
  }

  private enterProgram(user: Account, local?: CourseDirectory): void {
    this.epoch++;
    this.clearStudy();
    this.account = user;
    this.gate = 'active';
    this.inkPreferences = InkPreferences.restore(readLocal(this.dir, this.inkPreferencesFile()));
    this.lastId = readLocal(this.dir, this.personal('last.txt'));
    this.loadHistory();
    this.loadReviewProfile();
    if (local) this.remoteDirectory = local;
    try { this.personalPapers = this.library().list(); }
    catch (_) { this.notice = '读取本地题库目录失败。'; }
    this.directory = withPersonalPapers(this.remoteDirectory, this.personalPapers);
    this.loadMarks();
    if (local) {
      this.filterHistory();
      this.status = '本机目录 · ' + local.subjects.length + ' 门课程 · ' + local.snapshot.banks.length + ' 套题库';
    } else {
      if (this.personalPapers.length) this.history = visibleAttempts(this.allHistory, this.personalPapers);
      this.cacheMenu();
      this.refresh();
    }
  }

  private personal(name: string): string { return this.account.id + '-' + this.account.major + '-' + name; }

  private library(): PersonalLibrary {
    return new PersonalLibrary(this.dir, this.account.id, this.account.major);
  }

  private paperChanged(id: string, item?: BankSummary): void {
    const others = this.personalPapers.filter((b: BankSummary) => b.id !== id);
    this.personalPapers = item ? [item].concat(others) : others;
    this.directory = withPersonalPapers(this.remoteDirectory, this.personalPapers);
    this.clearDirectory();
    if (!item) {
      if (this.allHistory.some((a: Attempt) => a.bankId === id)) {
        this.allHistory = this.allHistory.filter((a: Attempt) => a.bankId !== id);
        this.persist(this.personal('history.json'), JSON.stringify(this.allHistory));
      }
      if (this.lastScores.some((s: PaperScore) => s.bankId === id)) {
        this.lastScores = this.lastScores.filter((s: PaperScore) => s.bankId !== id);
        this.persist(this.personal('last-scores.json'), JSON.stringify(this.lastScores));
      }
      if (this.lastId === id) this.persist(this.personal('last.txt'), '');
      if (!this.markError && this.allMarks.some((m: StudyMark) => m.bank === id)) {
        this.allMarks = this.allMarks.filter((m: StudyMark) => m.bank !== id);
        this.persist(this.personal('study.json'), JSON.stringify(this.allMarks));
      }
      this.recentReviews.forEach((review: SessionReview, key: string) => {
        if (review.origins?.some((m: StudyMark) => m.bank === id)) this.recentReviews.delete(key);
      });
    }
    this.filterMarks();
    this.filterHistory();
  }

  private loadHistory(): void {
    try {
      const h = JSON.parse(readLocal(this.dir, this.personal('history.json')) || '[]') as Attempt[];
      if (Array.isArray(h)) this.allHistory = h.slice(0, 50);
    } catch (_) {}
    try {
      const saved = JSON.parse(readLocal(this.dir, this.personal('last-scores.json')) || '[]') as PaperScore[];
      if (Array.isArray(saved)) this.lastScores = latestScores(saved);
    } catch (_) {}
  }

  private filterHistory(): void {
    const banks = this.directory.snapshot.banks;
    if (!banks.some((b: BankSummary) => b.id === this.lastId && b.canPractice)) this.lastId = '';
    let migrated = false;
    this.allHistory.forEach((a: Attempt) => {
      if (a.bankCode && a.bankCode.startsWith(this.account.major + '-')) {
        const matches = banks.filter((b: BankSummary) => b.id === a.bankId && b.canPractice);
        if (matches.length === 1 && matches[0].code) {
          a.bankCode = matches[0].code || '';
          migrated = true;
        }
      }
    });
    if (migrated) this.persist(this.personal('history.json'), JSON.stringify(this.allHistory));
    this.history = visibleAttempts(this.allHistory, banks);
    this.lastScores = latestScores(this.allHistory, this.lastScores);
    const keep = new Set(this.history.map((a: Attempt) => a.attemptId));
    this.recentReviews.forEach((r: SessionReview, id: string) => {
      if (!keep.has(id)) this.recentReviews.delete(id);
    });
  }

  private async endSession(message: string = ''): Promise<void> {
    const token = this.token;
    ++this.epoch;
    this.gate = 'checking';
    this.token = '';
    this.sessionHash = '';
    this.persist('offline-menu.json', '');
    this.adminVerified = false;
    this.clearStudy();
    this.schools = [];
    this.account = blankAccount();
    this.accountHint = message || '已退出登录';
    try {
      if (message) await storeToken('');
      else await signOut(token);
    } catch (e) {
      const error = e as Error;
      this.accountHint = error instanceof ApiError && error.code === 5004 ? error.message :
        '已退出本机登录，服务暂时无法连接。';
    }
    this.gate = 'login';
  }

  private async checkSession(choose: boolean = false): Promise<void> {
    const stamp = this.epoch;
    if (!this.token) return;
    try {
      const info = await accountInfo(this.token);
      if (stamp !== this.epoch) return;
      const changed = info.user.revision !== this.account.revision;
      this.account = info.user;
      this.schools = info.schools;
      this.adminVerified = managesBanks(info.user.role);
      if (info.user.role === 'guest') { this.clearStudy(); this.gate = 'guest'; return; }
      if (info.user.role === 'admin' && !info.schools.length) return;
      if (!hasProgram(info.user, info.schools)) {
        ++this.epoch;
        this.clearStudy();
        this.gate = 'program';
      } else if (changed) {
        this.enterProgram(info.user);
      }
      if (choose) this.gate = 'program';
    } catch (e) {
      if (stamp !== this.epoch) return;
      const error = e as Error;
      if (expired(error)) this.endSession(problemText(error));
      else {
        this.adminVerified = false;
        if (this.gate === 'admin') this.closeAdmin();
        this.notice = problemText(error);
      }
    }
  }

  private closeAdmin(): void {
    this.adminBack = () => { this.closeAdmin(); };
    this.gate = 'active';
    this.view = 'settings';
    this.refresh();
  }

  card(): string { return this.dark ? '#1E2425' : '#FFFFFF'; }
  bg(): string { return this.dark ? '#101516' : '#F9FBFA'; }
  ink(): string { return this.dark ? '#F2F6F5' : '#152120'; }
  sub(): string { return this.dark ? '#B0BFBB' : '#566864'; }
  persist(name: string, value: string): void {
    try { writeLocal(this.dir, name, value); } catch (_) { this.notice = '本机保存失败'; }
  }
  async refresh(): Promise<void> {
    if (this.busy || this.gate !== 'active') return;
    if (!this.token) { this.gate = 'login'; return; }
    if (!this.account.id) { await this.restoreSession(this.token); return; }
    const stamp = this.epoch;
    this.busy = true;
    this.notice = '';
    this.status = '正在连接题库…';
    try {
      const result = await catalog(this.token);
      if (stamp !== this.epoch) return;
      if (result.user.major !== this.account.major) { this.restoreSession(this.token); return; }
      this.account = result.user;
      this.remoteDirectory = result.directory;
      const next = withPersonalPapers(this.remoteDirectory, this.personalPapers);
      this.directory = next;
      if (!next.majors.some((major: CategoryLabel) => major.code === this.activeMajor)) this.activeMajor = '';
      if (this.activeSubject && !next.subjects.some((subject: SubjectGroup) => subject.id === this.activeSubject)) {
        this.clearDirectory();
      }
      this.online = true;
      this.cacheMenu();
      this.reportPractice();
      this.loadMarks();
      this.filterHistory();
      const count = result.directory.snapshot.banks.length;
      this.status = count ? '已同步 ' + result.directory.subjects.length + ' 门课程，' + count + ' 套题库' : '当前专业暂无云端题库';
    } catch (e) {
      if (stamp !== this.epoch) return;
      const error = e as Error;
      if (expired(error)) { this.endSession(problemText(error)); return; }
      if (error instanceof ApiError && [3002, 3003].includes(error.code)) {
        this.restoreSession(this.token);
        return;
      }
      this.online = false;
      this.status = problemText(error);
    } finally { if (stamp === this.epoch) { this.loadingId = ''; this.busy = false; } }
  }
  private reportPractice(bank?: BankSummary): void {
    const key = this.personal('pending-practice.json');
    const dir = this.dir;
    syncPractice(this.token, this.account.major, () => readLocal(dir, key),
      (value: string) => { writeLocal(dir, key, value); }, bank);
  }
  async start(item: BankSummary, qid: string = ''): Promise<void> {
    if (this.busy || !this.token || !item.canPractice) return;
    const stamp = this.epoch;
    this.busy = true;
    this.imageProgress = '';
    this.loadingId = item.id;
    this.notice = '';
    try {
      let saved: Bank | undefined = undefined;
      const key = this.personal(bankName(item.id));
      const personal = isPersonal(item.id);
      if (personal) saved = this.library().open(item);
      const cached = personal ? '' : readLocal(this.dir, key);
      if (cached) {
        try {
          const parsed = JSON.parse(cached) as Bank;
          if (validBank(parsed, item)) saved = parsed;
        } catch (_) {}
      }
      const bank = saved || await download(this.token, item);
      if (stamp !== this.epoch) return;
      if (!personal) await syncImages(this.token, bank.questions, item.code || '', '', item.id, item.version,
        (s: string) => { if (stamp === this.epoch) this.imageProgress = s; });
      if (stamp !== this.epoch) return;
      if (bank !== saved) {
        try { writeLocal(this.dir, key, JSON.stringify(bank)); }
        catch (_) { throw new ApiError(5004, '无法保存题库，请检查本机存储空间'); }
        trackImages(key, bank.questions);
      }
      this.collectionOrigins = [];
      this.currentBank = item.id;
      this.currentCode = item.code || '';
      this.currentVersion = item.version;
      this.reviewOrigin = 'banks';
      this.questions = bank.questions;
      this.resetReviews();
      this.choices = bank.questions.map((): number[] => []);
      this.blanks = bank.questions.map((q: Question): string[] =>
        fillParts(q).filter((part: string, i: number) => i % 2 === 1).map((): string => ''));
      this.checkedFills = bank.questions.map((): boolean => false);
      this.resetInk();
      this.written = bank.questions.map((): string => '');
      this.pages = new QuizPages(bank.questions);
      this.cursor = qid ? Math.max(0, bank.questions.findIndex((q: Question) => q.id === qid)) : 0;
      this.quizOrigin = qid ? 'me' : 'banks';
      this.seen = bank.questions.map((): boolean => false);
      this.title = bank.title;
      this.quizSubject = subjectName(item);
      if (this.view === 'home' || this.view === 'result' || this.view === 'upload') {
        this.clearDirectory();
        this.activeSubject = subjectId(item);
      }
      this.mode = qid ? 'recite' : 'practice';
      this.lastId = item.id;
      this.persist(this.personal('last.txt'), item.id);
      this.go('quiz');
      if (!qid && !personal) this.reportPractice(item);
    } catch (err) {
      if (stamp !== this.epoch) return;
      const error = err as Error;
      if (expired(error)) { this.endSession(problemText(error)); return; }
      if (error instanceof ApiError && [4001, 4002, 4003].includes(error.code)) {
        this.busy = false;
        this.loadingId = '';
        await this.refresh();
      }
      if (stamp === this.epoch) this.notice = error instanceof ReviewError ? error.message : problemText(error);
    } finally { if (stamp === this.epoch) { this.loadingId = ''; this.busy = false; } }
  }
  private pages: QuizPages = new QuizPages([]);
  private cardScroll: Scroller = new Scroller();
  private pager: SwiperController = new SwiperController();
  private advanceTimer: number = -1;

  cancelAdvance(): void {
    if (this.advanceTimer !== -1) clearTimeout(this.advanceTimer);
    this.advanceTimer = -1;
  }
  onPageShow(): void { this.foregroundPage = true; }
  onPageHide(): void { this.foregroundPage = false; this.cancelAdvance(); this.endScrub(); }
  aboutToDisappear(): void {
    this.cancelAdvance();
    this.cancelReviewTasks();
  }

  private async loadReviewProfile(): Promise<void> {
    const stamp = this.epoch;
    try {
      const saved = await readReviewConfig(this.account.id);
      if (stamp === this.epoch && saved) this.reviewProfile = { endpoint: saved.endpoint, model: saved.model };
    } catch (_) {
      // Storage problems must not prevent local practice. The form can still save a new configuration.
    }
  }

  private openReviewSettings(page: number = -1): void {
    this.reviewAfterSave = page;
    this.reviewSheet = true;
  }

  private applyReviewProfile(profile: ReviewProfile): void {
    const page = this.reviewSheet ? this.reviewAfterSave : -1;
    if (profile.endpoint !== this.reviewProfile.endpoint || profile.model !== this.reviewProfile.model) {
      this.resetReviews();
    }
    this.reviewProfile = profile;
    this.reviewSheet = false;
    if (profile.endpoint && page >= 0) this.reviewAnswer(page);
  }

  private cancelReviewTasks(): void {
    this.gradingRequest?.cancel();
    this.gradingRequest = null;
    this.submitting = false;
    this.reviewTasks.forEach((request: ReviewRequest) => { request.cancel(); });
    this.reviewTasks.clear();
  }

  private resetReviews(): void {
    this.cancelReviewTasks();
    this.reviews = this.questions.map(() => new ReviewState());
  }

  private cancelReview(page: number, keepPrevious: boolean = false): void {
    const request = this.reviewTasks.get(page);
    this.reviewTasks.delete(page);
    if (request) request.cancel();
    const idle = new ReviewState();
    if (keepPrevious) idle.result = this.reviews[page].result;
    this.reviews[page] = idle;
  }

  private inkPreferencesFile(): string {
    return 'ink-preferences-' + encodeURIComponent(this.account.id) + '.json';
  }

  private saveInkPreferences(): void {
    if (this.account.id) this.persist(this.inkPreferencesFile(), JSON.stringify(this.inkPreferences));
  }

  private resetInk(): void {
    this.pads.clear();
    this.pad = new InkPad();
    this.inkWheel = false;
    this.inkFull = false;
    this.inkPage = -1;
    this.inkExpanded = false;
    this.inkImages = this.questions.map((): string => '');
    this.inkDarkImages = this.inkImages.slice();
    this.inkPanel = '';
  }

  private hasAnswer(page: number): boolean {
    return !!this.written[page].trim() || (page === this.inkPage ? this.inkCount > 0 : !!this.inkImages[page]);
  }

  private startInk(page: number): void {
    if (!this.wide() || this.view !== 'quiz' || this.mode !== 'practice' || page !== this.cursor ||
      this.questions[page].type !== 'short' || this.inkPage >= 0) return;
    this.cancelAdvance();
    this.getUIContext().getFocusController().clearFocus();
    this.pad = this.pads.get(page) || new InkPad();
    this.inkEdited = false;
    this.inkWheel = false;
    this.inkTool = this.inkPreferences.brush;
    this.inkPanel = '';
    this.inkError = '';
    this.syncInk();
    this.cardExpanded = false;
    this.showInkPage(page);
  }

  private showInkPage(page: number): void {
    // Mount the editor and its controls outside the layout animation. Only move the
    // cards and fade the existing pager, so new controls never tween their colors.
    this.inkPage = page;
    const expanded = page >= 0;
    if (this.reducedMotion || !this.wide()) {
      this.inkExpanded = expanded;
      this.inkFull = false;
      return;
    }
    this.getUIContext().animateTo({duration: 360, curve: this.inkCardCurve}, () => {
      this.inkExpanded = expanded;
      this.inkFull = false;
    });
  }

  private syncInk(): void {
    this.inkCount = this.pad.count;
    this.canUndoInk = this.pad.canUndo;
    this.canRedoInk = this.pad.canRedo;
  }

  private inkChanged(): void {
    if (this.inkPage < 0) return;
    if (!this.inkEdited && this.reviewTasks.has(this.inkPage)) this.cancelReview(this.inkPage);
    this.inkEdited = true;
    this.syncInk();
  }

  private clearInk(): void {
    const page = this.inkPage;
    this.inkWheel = false;
    this.getUIContext().showAlertDialog({title: '清空当前答题纸？', message: '本页笔迹和插入内容会一起清空，其他页与补充文字保留。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '清空', action: () => {
        if (page === this.inkPage) { this.pad.clear(); this.inkChanged(); }
      }}});
  }

  private finishInk(): boolean {
    const page = this.inkPage;
    if (page < 0) return true;
    if (this.inkPanel) return false;
    this.pad.endStroke();
    let url = this.inkImages[page];
    try {
      if (this.inkEdited) {
        const density = this.getUIContext().vp2px(1);
        url = this.pad.png(density);
        this.inkDarkImages[page] = this.pad.png(density, true);
      }
    } catch (_) {
      this.inkError = '未能生成手写图片，请重试。';
      return false;
    }
    if (url !== this.inkImages[page]) {
      this.cancelReview(page);
      this.checkedFills[page] = false;
      this.inkImages[page] = url;
    }
    this.inkWheel = false;
    this.pad.detach();
    if (url) this.pads.set(page, this.pad);
    else this.pads.delete(page);
    this.showInkPage(-1);
    return true;
  }

  private writeAnswer(page: number, text: string): void {
    if (text === this.written[page]) return;
    const state = this.reviews[page];
    if (state.pending || state.error || state.result) this.cancelReview(page);
    const values = this.written.slice();
    values[page] = text;
    this.written = values;
    this.checkedFills[page] = false;
  }

  private async reviewAnswer(page: number): Promise<void> {
    if (this.view !== 'result' && (this.view !== 'quiz' || this.cursor !== page)) return;
    const q = this.questions[page];
    if (!q || this.reviewTasks.has(page)) return;
    const explain = objective(q);
    if (explain && !this.showComments(q, page)) return;
    const answer = explain ? this.choices[page].map((option: number) => String.fromCharCode(option + 65)).join('、') :
      this.written[page];
    if (!explain && (!reviewable(q) || q.stemImages?.length || !this.hasAnswer(page))) return;
    if (!this.reviewProfile.endpoint) {
      this.openReviewSettings(page);
      return;
    }
    const request = new ReviewRequest(this.account.id);
    this.reviewTasks.set(page, request);
    const busy = new ReviewState();
    busy.pending = true;
    busy.result = this.reviews[page].result;
    this.reviews[page] = busy;
    const done = new ReviewState();
    try {
      done.result = await request.run(q, answer, undefined, explain, this.inkImages[page]);
    } catch (e) {
      done.result = busy.result;
      done.error = reviewMessage(e as Error);
    }
    // The user may have edited the answer or started another bank with the same page index.
    if (this.reviewTasks.get(page) !== request) return;
    this.reviewTasks.delete(page);
    this.reviews[page] = done;
    if (!explain && done.result && !done.error) {
      this.checkedFills[page] = true;
      this.recordJudgment(q, done.result.verdict === '正确' ? 'right' :
        done.result.verdict === '错误' ? 'wrong' : 'seen');
    }
  }

  move(n: number): void {
    this.cancelAdvance();
    if (n < 0 || n >= this.questions.length || n === this.cursor) return;
    // Confirmation can change the destination before the pager resumes.
    if (this.view !== 'quiz' && !(this.wide() && this.view === 'result')) this.cursor = n;
    else this.pager.changeIndex(n, !this.reducedMotion);
  }
  pick(i: number, page: number): void {
    if (this.view !== 'quiz' || this.mode !== 'practice' || page !== this.cursor) return;
    const q = this.questions[page];
    if (this.instant && resolved(q, this.choices[page])) return;
    const next = this.choices.slice();
    next[page] = toggle(next[page], i, q.type === 'multiple');
    this.choices = next;
    if (!this.instant || !resolved(q, next[page])) return;
    this.recordJudgment(q, correct(next[page], q.answer) ? 'right' : 'wrong');
    if (this.autoNext) this.scheduleNext(page, q);
  }

  private scheduleNext(page: number, q: Question): void {
    if (!this.instant || !this.autoNext || this.mode !== 'practice' || page + 1 >= this.questions.length) return;
    this.cancelAdvance();
    this.advanceTimer = setTimeout(() => {
      this.advanceTimer = -1;
      if (this.view === 'quiz' && this.cursor === page && this.questions[page] === q) {
        this.move(page + 1);
      }
    }, this.delays[this.delayIndex]);
  }
  private async submitPaper(): Promise<void> {
    if (this.view !== 'confirm' || this.submitting || this.awaitingVerdict()) return;
    const verdicts = this.reviews.map((r: ReviewState) => r.result?.verdict || '');
    const pending = pendingShorts(this.questions, this.written, verdicts, this.inkImages);
    if (pending.length) {
      this.submitting = true;
      const request = new ReviewRequest(this.account.id);
      this.gradingRequest = request;
      try {
        const results = await request.gradeShorts(pending);
        results.forEach((v: string, i: number) => { verdicts[pending[i].page] = v; });
      } catch (_) {
        // No retry at submission. The unresolved items receive half credit and enter the wrong book.
      }
      if (this.gradingRequest !== request) return;
      this.gradingRequest = null;
      this.submitting = false;
      if (this.view !== 'confirm') return;
    }
    this.grade(verdicts);
  }

  grade(verdicts: string[]): void {
    const mistakes: string[] = [];
    const corrected: string[] = [];
    const states = this.questions.map((q: Question, i: number) =>
      submissionState(q, this.choices[i], this.written[i], verdicts[i], this.blanks[i], !!this.inkImages[i]));
    this.submitted = states;
    this.questions.forEach((q: Question, i: number) => {
      if (objective(q) && !this.choices[i].length) return;
      const state = states[i];
      if (state === 'wrong' || state === 'fallback') mistakes.push(q.id);
      else if (state === 'right' && this.wrongCollection()) corrected.push(q.id);
    });
    this.mark('wrong', mistakes, true, corrected);
    this.score = states.reduce((n: number, state: string) => n + credit(state), 0);
    this.gradedTotal = states.filter((state: string) => state !== 'self').length;
    const entry: Attempt = { bankId: this.currentBank, bankCode: this.currentCode, attemptId: Date.now().toString(),
      title: this.title, correct: this.score, version: this.currentVersion, graded: this.gradedTotal,
      total: this.questions.length, date: new Date().toISOString().slice(0, 10) };
    this.recentReviews.set(entry.attemptId, {version: this.currentVersion, subject: this.quizSubject,
      questions: this.questions, choices: this.choices, written: this.written, inkImages: this.inkImages,
      inkDarkImages: this.inkDarkImages,
      states: states, origins: this.collectionOrigins.slice()});
    this.allHistory = [entry].concat(this.allHistory).slice(0, 50);
    this.filterHistory();
    this.persist(this.personal('history.json'), JSON.stringify(this.allHistory));
    this.persist(this.personal('last-scores.json'), JSON.stringify(this.lastScores));
    this.showReview();
  }

  private showReview(): void {
    this.cursor = Math.max(0, this.submitted.findIndex((state: string) => state !== 'right'));
    this.go('result');
    if (this.wide()) {
      setTimeout(() => {
        if (this.cardVisible() && this.view === 'result') this.cardScroll.scrollToIndex(this.cursor, false, ScrollAlign.AUTO);
      }, 0);
    }
  }

  private async reopenReview(record: Attempt): Promise<void> {
    const saved = this.recentReviews.get(record.attemptId);
    if (!this.wide() || !saved || this.busy || !this.token) return;
    const item = this.directory.snapshot.banks.find((b: BankSummary) =>
      b.code === record.bankCode && b.id === record.bankId && b.canPractice);
    if (!item && !record.bankId.startsWith('local-collection:')) return;
    if (saved.origins && saved.origins.some((mark: StudyMark) =>
      !this.directory.snapshot.banks.some((b: BankSummary) => b.id === mark.bank && b.canPractice))) return;
    this.collectionOrigins = saved.origins || [];
    if (item && item.version !== saved.version) { this.notice = '这份试卷已更新，请重新练习。'; return; }
    this.reviewOrigin = this.view;
    this.currentBank = record.bankId;
    this.currentCode = record.bankCode;
    this.currentVersion = saved.version;
    this.title = record.title;
    this.quizSubject = saved.subject;
    this.score = record.correct;
    this.gradedTotal = record.graded ?? record.total;
    this.submitted = saved.states;
    this.questions = saved.questions;
    this.choices = saved.choices;
    this.resetInk();
    this.inkImages = saved.inkImages;
    this.inkDarkImages = saved.inkDarkImages;
    this.written = saved.written;
    this.pages = new QuizPages(this.questions);
    this.resetReviews();
    this.showReview();
  }

  questionCount(banks: BankSummary[]): number {
    return banks.reduce((total: number, b: BankSummary) => total + b.count, 0);
  }
  clearDirectory(): void {
    this.activeMajor = '';
    this.activeSubject = '';
    this.activeKind = '';
    this.search = '';
    this.directorySearch = '';
    this.directoryOffset = -1;
  }
  openDirectory(): void {
    this.clearDirectory();
    this.go('banks');
  }
  openSubject(subject: SubjectGroup): void {
    if (this.view === 'banks') {
      this.getUIContext().getFocusController().clearFocus();
      this.directorySearch = this.search;
      this.directoryOffset = (this.nativeBar && !this.wide() ? this.bankScroll : this.scroll).currentOffset().yOffset;
    } else {
      this.clearDirectory();
    }
    const matches = matchingPapers(subject, '', this.directorySearch);
    this.search = matches.length && matches.length < subject.banks.length ? this.directorySearch : '';
    this.activeKind = '';
    this.activeSubject = subject.id;
    this.go('banks');
  }
  closeSubject(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.directoryOffset = Math.max(0, this.directoryOffset);
    this.activeSubject = '';
    this.activeKind = '';
    this.search = this.directorySearch;
  }
  restoreDirectoryPosition(): void {
    // Wait for the semester rows to be laid out before scrolling beyond a short paper list.
    if (this.view !== 'banks' || this.activeSubject || this.directoryOffset < 0) return;
    const controller = this.nativeBar && !this.wide() ? this.bankScroll : this.scroll;
    const offset = this.directoryOffset;
    this.directoryOffset = -1;
    controller.scrollTo({ xOffset: 0, yOffset: offset });
  }
  private scroll: Scroller = new Scroller();
  @State lastId: string = '';
  @State imageProgress: string = '';
  @State loadingId: string = '';
  @State online: boolean = false;
  @State titleRaised: boolean = false;
  private readonly headerHeight: number = 66;

  trackHeader(page: string, controller: Scroller): void {
    if (page !== this.view) return;
    const y = controller.currentOffset().yOffset;
    const raised = y > (this.titleRaised ? 1 : 5);
    if (raised !== this.titleRaised) this.titleRaised = raised;
  }

  @State viewportWidth: number = 0;
  @State viewportHeight: number = 0;
  @State cardExpanded: boolean = false;

  // Leave the system material viewport full width. Only inset the visible content.
  contentInset(): number {
    return this.viewportWidth >= 600 ? 36 : 18;
  }

  accent(): string { return accentColor(this.dark); }
  soft(): string { return selectionColor(this.dark); }
  line(): string { return this.dark ? '#343A3B' : '#E5EAE9'; }
  neutral(): string { return this.dark ? '#252B2C' : '#EFF3F2'; }
  featured(): SubjectGroup {
    return this.directory.subjects.find((s: SubjectGroup) =>
      s.banks.some((b: BankSummary) => b.id === this.lastId)) || this.directory.subjects[0];
  }
  recentBank(subject: SubjectGroup): BankSummary | undefined {
    return subject.banks.find((b: BankSummary) => b.id === this.lastId);
  }
  go(page: string): void {
    this.cancelAdvance();
    this.endScrub();
    if (!this.isMain() && (page === 'home' || page === 'banks' || page === 'me')) this.resetReviews();
    this.heldFinger = -1;
    this.thumbPressed = false;
    this.modeOpen = false;
    if (page === 'quiz') {
      this.progressPage = this.cursor;
      this.seen[this.cursor] = true;
    }
    const fromQuiz = this.view === 'quiz';
    const fromMain = this.isMain();
    this.titleRaised = false;
    this.cardExpanded = false;
    this.view = page;
    if (page === 'result' || this.isMain()) {
      this.pads.clear();
      this.pad = new InkPad();
    }
    if (this.wide()) {
      if (this.isMain() || page === 'settings') this.scroll.scrollEdge(Edge.Top);
    } else if (fromMain && this.isMain() && this.nativeBar) {
      this.pageScroll(page).scrollEdge(Edge.Top);
    } else if (!fromQuiz && page !== 'quiz' && fromMain === this.isMain()) {
      this.scroll.scrollTo({ xOffset: 0, yOffset: 0 });
    }
  }
  onBackPress(): boolean {
    if (this.loginReveal || (this.launching && this.gate === 'active')) return true;
    if (this.submitting) return true;
    if (this.gate === 'login') {
      if (this.loginBack()) return true;
      this.launching = false;
      this.gate = 'active';
      this.status = '登录后可获取题库';
      return true;
    }
    if (this.gate === 'admin') { this.adminBack(); return true; }
    if (this.gate === 'password') { this.gate = 'active'; return true; }
    if (this.gate === 'program' && hasProgram(this.account, this.schools)) {
      this.gate = 'active';
      return true;
    }
    if (this.gate !== 'active') return false;
    if (this.reviewSheet) { this.reviewSheet = false; return true; }
    if (this.inkPanel) { this.inkPanel = ''; return true; }
    if (this.inkWheel) { this.inkWheel = false; return true; }
    if (this.inkFull) { this.inkFull = false; return true; }
    if (this.inkPage >= 0) { this.finishInk(); return true; }
    if (this.modeOpen) { this.modeOpen = false; return true; }
    if (this.loadingId) return true;
    if (this.portraitTablet() && this.cardExpanded) { this.cardExpanded = false; return true; }
    if (this.view === 'home') return false;
    if (this.view === 'upload') this.go('settings');
    else if (this.view === 'settings') this.go('me');
    else if (this.view === 'banks' && this.activeSubject) this.closeSubject();
    else if (this.view === 'quiz' && this.mode === 'practice') { this.leaveTarget = 'banks'; this.go('leave'); }
    else if (this.view === 'confirm' || this.view === 'leave') this.go('quiz');
    else if (this.view === 'result') this.go(this.reviewOrigin);
    else if (this.view === 'quiz') this.go(this.quizOrigin);
    else this.go('home');
    return true;
  }
  answered(): number {
    return this.questions.filter((q: Question, i: number) =>
      objective(q) ? this.choices[i].length > 0 : this.hasAnswer(i)).length;
  }
  @Builder
  icon(pic: Resource, tint: string, size: number = 21) {
    Image(pic).width(size).height(size).colorFilter(iconFilter(tint === 'ink' ? this.ink() :
      tint === 'accent' ? this.accent() : tint === 'bg' ? this.bg() : this.sub())).draggable(false)
  }
  @Builder
  Heading(label: string) {
    Text(label).fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.ink()).margin({ top: 10 })
  }
  isMain(): boolean {
    return this.view === 'home' || this.view === 'banks' || this.view === 'me';
  }
  pageScroll(page: string): Scroller {
    return page === 'home' ? this.homeScroll : page === 'banks' ? this.bankScroll : this.profileScroll;
  }
  selectTab(page: string): void {
    if (page === 'banks' && this.view !== 'banks') this.openDirectory();
    else this.go(page);
  }
  // Concentric corners on both material and blur variants.
  private readonly barHeight: number = 60;
  private readonly barRadius: number = 20;
  private readonly tabInset: number = 8;
  private readonly tabHeight: number = this.barHeight - 2 * this.tabInset;

  @State navWidth: number = 0;
  @State navDrag: number = -1;

  navPosition(): number {
    return this.navDrag >= 0 ? this.navDrag : (this.view === 'home' ? 0 : this.view === 'banks' ? 1 : 2);
  }

  followNav(event: GestureEvent, index: number = 0): void {
    if (this.navWidth <= 0 || !event.fingerList.length) return;
    this.navDrag = Math.max(0, Math.min(2, index + event.fingerList[0].localX * 3 / this.navWidth - 0.5));
  }

  finishNav(): void {
    if (this.navDrag < 0) return;
    const target = Math.round(this.navDrag);
    this.navDrag = -1;
    const page = target === 0 ? 'home' : target === 1 ? 'banks' : 'me';
    if (this.isMain() && page !== this.view) this.selectTab(page);
  }

  @Builder
  NavItem(index: number, page: string, label: string, pic: Resource) {
    Row({space: 6}) {
      Image(pic).width(21).height(21).draggable(false)
        .colorFilter(iconFilter(Math.round(this.navPosition()) === index ? this.accent() : this.ink()))
      Text(label).fontSize(14).fontWeight(Math.round(this.navPosition()) === index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(Math.round(this.navPosition()) === index ? this.accent() : this.ink()).maxLines(1)
    }.layoutWeight(1).height(48).justifyContent(FlexAlign.Center).id('nav-' + page)
      .accessibilityGroup(true).accessibilityText(label + (this.view === page ? '，已选中' : ''))
      .onClick(() => { this.selectTab(page); })
  }

  @Builder
  NavTrack() {
    Stack({alignContent: Alignment.Start}) {
      Row().width('33.3333%').height(this.tabHeight).borderRadius(this.barRadius - this.tabInset)
        .backgroundColor(this.dark ? '#5036BDA5' : '#30139680')
        .translate({x: this.navPosition() * this.navWidth / 3})
        .animation({duration: this.navDrag >= 0 ? 0 : this.duration(180), curve: Curve.EaseOut})
        .id('nav-slider').hitTestBehavior(HitTestMode.None)
      Row() {
        this.NavItem(0, 'home', '首页', $r('app.media.ic_home'))
        this.NavItem(1, 'banks', '题库', $r('app.media.ic_book'))
        this.NavItem(2, 'me', '我的', $r('app.media.ic_user'))
      }.width('100%').height(this.barHeight)
    }.width('calc(100% - 16vp)').height(this.barHeight)
      .onAreaChange((oldArea: Area, area: Area) => { this.navWidth = Number(area.width); })
      .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 4})
        .onActionStart((event: GestureEvent) => { this.followNav(event); })
        .onActionUpdate((event: GestureEvent) => { this.followNav(event); })
        .onActionEnd(() => { this.finishNav(); })
        .onActionCancel(() => { this.navDrag = -1; }))
  }

  @Builder
  BottomNav() {
      Stack() { this.NavTrack() }
        .width('calc(100% - 8vp)').constraintSize({maxWidth: 420}).height(this.barHeight)
        .borderRadius(this.barRadius)
        .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, {colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT})
        .backgroundColor(this.dark ? '#B51B2526' : '#BBFFFFFF')
        .shadow({radius: 22, color: this.dark ? '#48000000' : '#230C5349', offsetY: 4})
        .margin({bottom: 12})

  }

  private readonly nativeInset: number = 12;
  private readonly nativeSelectionHeight: number = this.barHeight - 2 * this.nativeInset;

  // All three clipped fragments must use the same moving outline during a drag.
  navCorners(): BorderRadiuses {
    const position = this.navPosition();
    const inner = 12;
    const extra = this.nativeSelectionHeight / 2 - inner;
    const left = inner + extra * Math.max(0, 1 - position);
    const right = inner + extra * Math.max(0, position - 1);
    return {topLeft: left, bottomLeft: left, topRight: right, bottomRight: right};
  }

  @Builder
  NativeTab(index: number, page: string, label: string, pic: Resource) {
    Stack({alignContent: Alignment.Start}) {
      Row().width('100%').height(this.nativeSelectionHeight).borderRadius(this.navCorners())
        .backgroundColor(this.dark ? '#5036BDA5' : '#30139680')
        .translate({x: ((this.navPosition() - index) * 100) + '%'})
        .hitTestBehavior(HitTestMode.None)
      Row({space: 6}) {
        Image(pic).width(21).height(21).draggable(false)
          .colorFilter(iconFilter(Math.round(this.navPosition()) === index ? this.accent() : this.ink()))
        Text(label).fontSize(14).fontWeight(Math.round(this.navPosition()) === index ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(Math.round(this.navPosition()) === index ? this.accent() : this.ink()).maxLines(1)
      }.justifyContent(FlexAlign.Center).width('100%').height(48)
    }.width('100%').height(48).clip(true).id('nav-' + page)
      .accessibilityGroup(true).accessibilityText(label + (this.view === page ? '，已选中' : ''))
      .onAreaChange((before: Area, area: Area) => { this.navWidth = Number(area.width) * 3; })
      .parallelGesture(PanGesture({direction: PanDirection.Horizontal, distance: 4})
        .onActionStart((event: GestureEvent) => { this.followNav(event, index); })
        .onActionUpdate((event: GestureEvent) => { this.followNav(event, index); })
        .onActionEnd(() => { this.finishNav(); })
        .onActionCancel(() => { this.navDrag = -1; }))
  }

  @Builder
  MainTabs() {
    if (this.nativeBar) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        Tabs({barPosition: BarPosition.End, index: this.view === 'home' ? 0 : this.view === 'banks' ? 1 : 2}) {
          TabContent() { this.MainFeed('home', this.homeScroll) }
            .tabBar(this.NativeTab(0, 'home', '首页', $r('app.media.ic_home')))
          TabContent() { this.MainFeed('banks', this.bankScroll) }
            .tabBar(this.NativeTab(1, 'banks', '题库', $r('app.media.ic_book')))
          TabContent() { this.MainFeed('me', this.profileScroll) }
            .tabBar(this.NativeTab(2, 'me', '我的', $r('app.media.ic_user')))
        }.width('100%').height('100%').vertical(false).barOverlap(true).scrollable(false)
          .id('nav-material').barHeight(this.barHeight).animationDuration(this.duration(200))
          .barFloatingStyle({
            barWidth: {smallBarWidth: 344, mediumBarWidth: 400, largeBarWidth: 420},
            barSideMargin: this.contentInset() + 4, barBottomMargin: 12, maskHeight: 96,
            maskColor: this.dark ? '#99101516' : '#99F9FBFA', systemMaterial: this.glass()
          })
          .onChange((index: number) => {
            const page = index === 0 ? 'home' : index === 1 ? 'banks' : 'me';
            if (this.isMain() && this.view !== page) this.selectTab(page);
          })
      }
    } else {
      this.MainFeed(this.view, this.scroll)
      Row() { this.BottomNav() }.width('100%').justifyContent(FlexAlign.Center)
        .padding({left: this.contentInset(), right: this.contentInset()})
    }
  }
  openSearch(): void {
    this.openDirectory();
    setTimeout(() => {
      if (this.view === 'banks') focusControl.requestFocus('query');
    }, 120);
  }

  @State reducedMotion: boolean = false;

  duration(ms: number): number { return this.reducedMotion ? 0 : ms; }

  press(scale: number = 0.97): ClickEffect | null {
    if (this.reducedMotion) return null;
    return {level: ClickEffectLevel.LIGHT, scale: scale};
  }
  arrival(x: number, y: number, duration: number): TransitionEffect {
    if (this.reducedMotion) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({x: x, y: y}))
        .animation({duration: duration, curve: Curve.EaseOut}),
      TransitionEffect.IDENTITY);
  }
  glass(interact: boolean = true): uiMaterial.ImmersiveMaterial | undefined {
    if (!this.nativeBar) return undefined;
    if (deviceInfo.apiAvailable('26.0.0')) {
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THIN, applyShadow: true,
        interactive: interact && !this.reducedMotion,
        lightEffect: this.reducedMotion ? null : {color: this.dark ? '#ADFFEB' : '#FFFFFF'}
      });
    }
    return undefined;
  }
  private tabletSurface(interactive: boolean = true, tinted: boolean = false,
    active: boolean = true): TabletSurface | undefined {
    if (!this.wide()) return undefined;
    const material = this.nativeBar && active ? (tinted ? this.thumbGlass() : this.glass(interactive)) : undefined;
    return new TabletSurface(this.nativeBar, material, this.dark, active, tinted);
  }

  @Builder
  Tool(key: string, label: string, pic: Resource, action: () => void) {
    if (this.wide()) {
      Button({type: ButtonType.Normal}) {
        this.icon(pic, 'ink', 22)
      }.width(44).height(44).padding(0).borderRadius(13).attributeModifier(this.tabletSurface())
        .id(key).accessibilityText(label).enabled(key !== 'refresh' || !this.busy).onClick(action)
    } else if (this.nativeBar) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        Button({type: ButtonType.Normal}) {
          this.icon(pic, 'ink', 22)
        }.width(44).height(44).padding(0).borderRadius(13).backgroundColor(Color.Transparent)
          .systemMaterial(this.glass()).id(key).accessibilityText(label)
          .enabled(key !== 'refresh' || !this.busy).onClick(action)
      }
    } else {
      Button({type: ButtonType.Normal}) {
        this.icon(pic, 'ink', 22)
      }.width(44).height(44).padding(0).borderRadius(13).backgroundColor(this.card())
        .clickEffect(this.press()).id(key).accessibilityText(label)
        .enabled(key !== 'refresh' || !this.busy).onClick(action)
    }
  }
  @Builder
  SearchInput() {
    this.icon($r('app.media.ic_search'), 'sub', 19)
    TextInput({placeholder: this.activeSubject ? '搜索试卷或章节' : '搜索学期、科目或试卷', text: this.search}).layoutWeight(1).height(44)
      .padding(4).fontSize(15).fontColor(this.ink()).placeholderColor(this.sub()).backgroundColor(Color.Transparent)
      .cancelButton({style: CancelButtonStyle.INPUT}).id('query').onChange((s: string) => { this.search = s; })
  }
  // The text is replaced on expansion. Track the original touch on the persistent parent.
  followMode(x: number): void {
    // Segment centers are 29 and 79 vp inside the padded track.
    this.modeOffset = Math.max(0, Math.min(50, x - 29));
  }

  trackModeHold(event: TouchEvent): void {
    if (this.heldFinger < 0) return;
    if (event.type === TouchType.Cancel || !this.modeOpen || event.type === TouchType.Down) {
      this.heldFinger = -1;
      this.modeOpen = false;
      return;
    }
    const point = event.changedTouches.find((touch: TouchObject) => touch.id === this.heldFinger);
    if (!point) return;
    this.followMode(point.x);
    if (event.type === TouchType.Up) {
      this.heldFinger = -1;
      this.selectMode(this.modeOffset >= 25 ? 'recite' : 'practice');
    }
  }

  selectMode(value: string): void {
    this.cancelAdvance();
    this.endScrub();
    if (this.inkPage >= 0 && value !== this.mode && !this.finishInk()) return;
    this.mode = value;
    this.modeOpen = false;
  }

  @Builder
  ModeOption(label: string, value: string) {
    Text(label).width(50).height(44).textAlign(TextAlign.Center).maxLines(1)
      .fontSize(16).fontWeight(FontWeight.Medium)
      .fontColor((this.modeOffset >= 25 ? 'recite' : 'practice') === value ? this.accent() : this.sub())
      .hitTestBehavior(HitTestMode.Transparent)
      .id('mode-' + value).attributeModifier(new SelectionAccessibility(label, this.mode === value))
      .onClick(() => { this.selectMode(value); })
  }

  // Keep the outgoing surface mounted while the parent clips it from the right.
  modeFade(trigger: boolean = false): TransitionEffect {
    // Stagger the two labels so the outgoing text never overlaps its replacement.
    const fade = this.duration(trigger ? 70 : 210);
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).animation({
        duration: fade, delay: this.duration(trigger ? 210 : 70), curve: Curve.EaseInOut
      }),
      TransitionEffect.opacity(0).animation({duration: fade, curve: Curve.EaseInOut}));
  }

  thumbGlass(): uiMaterial.ImmersiveMaterial | undefined {
    if (!this.nativeBar) return undefined;
    if (deviceInfo.apiAvailable('26.0.0')) {
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.REGULAR,
        materialColor: this.dark ? '#4546C9AC' : '#3610B99A',
        applyShadow: true, interactive: !this.reducedMotion,
        lightEffect: this.reducedMotion ? null : {color: this.dark ? '#AAFFE7' : '#FFFFFF'}
      });
    }
    return undefined;
  }

  @Builder
  ModeGlass(width: Length, picker: boolean) {
    if (this.nativeBar) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        Row().width(width).height(44).borderRadius(16).backgroundColor(Color.Transparent)
          .systemMaterial(this.glass(false)).id(picker ? 'mode-glass' : 'quiz-progress-glass')
          .transition(picker ? this.modeFade() : TransitionEffect.IDENTITY)
      }
    } else {
      Row().width(width).height(44).borderRadius(16).backgroundColor(this.neutral())
        .transition(picker ? this.modeFade() : TransitionEffect.IDENTITY)
    }
  }

  @Builder
  ModePicker() {
    Stack({alignContent: Alignment.Start}) {
      if (this.modeOpen) {
        this.ModeGlass(108, true)
      }
      // Keep the material mounted before long press so it sees the initial touch.
      if (this.nativeBar) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          Row().width(50).height(36).borderRadius(12).backgroundColor(Color.Transparent)
            .systemMaterial(this.thumbGlass())
            .scale({x: this.thumbPressed && this.modeOpen && !this.reducedMotion ? 1.05 : 1,
              y: this.thumbPressed && this.modeOpen && !this.reducedMotion ? 1.05 : 1})
            .animation({duration: this.duration(120), curve: Curve.EaseOut})
            .opacity(this.modeOpen ? 1 : 0)
            .animation({duration: this.duration(210), delay: this.duration(this.modeOpen ? 70 : 0), curve: Curve.EaseInOut})
            .translate({x: this.modeOpen ? 4 + this.modeOffset : 0})
            .responseRegion({x: -4, y: -4, width: 58, height: 44})
            .id(this.thumbPressed ? 'mode-thumb-active' : 'mode-thumb')
            .onTouch((event: TouchEvent) => {
              this.thumbPressed = event.type === TouchType.Down || event.type === TouchType.Move;
            })
        }
      } else if (this.modeOpen) {
        Row().width(50).height(36).borderRadius(12).backgroundColor(this.card())
          .translate({x: 4 + this.modeOffset}).hitTestBehavior(HitTestMode.None).transition(this.modeFade())
      }
      if (this.modeOpen) {
        Row() {
          this.ModeOption('刷题', 'practice')
          this.ModeOption('背题', 'recite')
        }.width(108).height(44).padding({left: 4, right: 4}).id('mode-picker')
          .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 5})
            .onActionUpdate((event: GestureEvent) => {
              this.modeOffset = Math.max(0, Math.min(50, (this.mode === 'practice' ? 0 : 50) + event.offsetX));
            })
            .onActionEnd(() => { this.selectMode(this.modeOffset >= 25 ? 'recite' : 'practice'); })
            .onActionCancel(() => { this.modeOffset = this.mode === 'practice' ? 0 : 50; }))
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(this.modeFade())
      } else {
        Text(this.mode === 'practice' ? '刷题' : '背题').fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(this.ink()).height(44).width(44).maxLines(1).textAlign(TextAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(this.modeFade(true))
          .id('mode-trigger').accessibilityText('切换模式，当前' + (this.mode === 'practice' ? '刷题' : '背题'))
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) this.cancelAdvance();
          })
          .gesture(GestureGroup(GestureMode.Exclusive,
            LongPressGesture({duration: 350, repeat: false}).onAction((event: GestureEvent) => {
              if (this.view !== 'quiz' || !event.fingerList.length) return;
              const finger = event.fingerList[0];
              this.heldFinger = finger.id;
              this.followMode(finger.localX);
              this.modeOpen = true;
            }),
            TapGesture({count: 2}).onAction(() => {
              this.selectMode(this.mode === 'practice' ? 'recite' : 'practice');
            }),
            TapGesture({count: 1}).onAction(() => {
              if (this.view !== 'quiz') return;
              this.modeOffset = this.mode === 'practice' ? 0 : 50;
              this.modeOpen = true;
            })
          ))
      }
    }.height(44).borderRadius(16).clip(true).width(this.modeOpen ? 108 : 44)
      .animation({duration: this.duration(280), curve: Curve.EaseInOut})
      .flexShrink(0)
      .onTouch((event: TouchEvent) => { this.trackModeHold(event); })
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
              .backgroundColor(this.card()).backgroundBlurStyle(BlurStyle.COMPONENT_THIN)
          }
        }.width(70).height(44)
          .opacity(this.titleRaised ? 1 : 0)
          .scale({x: this.titleRaised ? 1 : 0.92, y: this.titleRaised ? 1 : 0.86})
          .animation({duration: this.duration(280), curve: Curve.EaseInOut})
        Text(this.view === 'home' ? '题岸' : '我的')
          .fontWeight(FontWeight.Bold).fontColor(this.ink()).fontSize(24).maxLines(1)
          .scale({x: this.titleRaised ? 0.875 : 1, y: this.titleRaised ? 0.875 : 1})
          .animation({duration: this.duration(300), curve: Curve.EaseInOut})
          .id(this.titleRaised ? 'raised-title' : 'plain-title')
      }.width(70).height(44)
        .translate({x: this.titleRaised ? 0 : -11})
        .animation({duration: this.duration(300), curve: Curve.EaseInOut})
        .id('title-anchor')
    }.layoutWeight(1).hitTestBehavior(HitTestMode.None)
  }

  @Builder
  Header() {
    Row({space: 10}) {
      if (this.view !== 'home' && this.view !== 'me') {
        this.Tool('page-back', '返回', $r('app.media.ic_back'), () => { this.onBackPress(); })
      }
      if (this.view === 'banks' && this.nativeBar) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          Row({space: 4}) { this.SearchInput() }
            .layoutWeight(1).height(44).padding({left: 12, right: 6}).borderRadius(14)
            .backgroundColor(Color.Transparent).systemMaterial(this.glass(false))
            .transition(this.arrival(0, 5, 170))
        }
      } else if (this.view === 'quiz') {
        Flex({alignItems: ItemAlign.Center}) {
          Text(this.quizSubject).fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.ink())
            .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis}).flexShrink(1)
          Text(' · ').fontSize(18).fontColor(this.ink()).flexShrink(0)
          this.ModePicker()
        }.layoutWeight(1).height(48)
      } else if (this.isMain() && this.view !== 'banks') {
        this.MainTitle()
      } else {
        Text(this.view === 'banks' ? '题库' :
          this.view === 'settings' ? '设置' : this.view === 'result' ? '练习复盘' : this.quizSubject)
          .fontSize(24).fontWeight(FontWeight.Bold).fontColor(this.ink())
          .layoutWeight(1).maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
      }
      if (this.view === 'home') {
        this.Tool('open-search', '搜索题库', $r('app.media.ic_search'), () => { this.openSearch(); })
      } else if (this.view === 'me') {
        this.Tool('open-settings', '设置', $r('app.media.ic_settings'), () => { this.go('settings'); })
      } else if (this.view === 'banks') {
        this.Tool('refresh', '刷新题库', $r('app.media.ic_sync'), () => { this.refresh(); })
      } else if (this.view === 'quiz' && this.mode === 'practice') {
        if (this.nativeBar) {
          if (deviceInfo.apiAvailable('26.0.0')) {
            Button('交卷', {type: ButtonType.Normal}).borderRadius(14).height(44).fontSize(15)
              .fontColor(this.accent()).backgroundColor(Color.Transparent).systemMaterial(this.glass())
              .onClick(() => { this.nextOrSubmit(true); })
          }
        } else {
          Button('交卷', {type: ButtonType.Normal}).borderRadius(14).height(44).fontSize(15)
            .fontColor(this.accent()).backgroundColor(this.soft()).clickEffect(this.press())
            .onClick(() => { this.nextOrSubmit(true); })
        }
      }
    }.width('100%').height(this.headerHeight)
      .padding({left: this.contentInset(), right: this.contentInset()})
      .hitTestBehavior(this.isMain() ? HitTestMode.Transparent : HitTestMode.Default)
      .onClick(() => { if (this.modeOpen) this.modeOpen = false; })
  }

  @Builder
  Hero() {
    Stack({alignContent: Alignment.BottomEnd}) {
      PracticeWaves({running: this.foregroundPage && this.view === 'home' && !this.reducedMotion})
        .width('100%').height(this.portraitTablet() ? 300 : this.wide() ? 222 : 155)
        .opacity(this.dark ? 0.62 : this.portraitTablet() ? 0.68 : 0.9)
      Column({space: this.portraitTablet() ? 16 : 9}) {
        Text(this.recentBank(this.featured()) ? '最近练习' : '从这里开始')
          .fontSize(this.portraitTablet() ? 17 : 14).fontColor(this.accent()).fontWeight(FontWeight.Medium)
        Text(this.featured().title).fontSize(this.portraitTablet() ? 39 : this.wide() ? 32 : 25).fontWeight(FontWeight.Bold).fontColor(this.ink())
          .maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
        Text(previousScore(this.lastScores, this.recentBank(this.featured())) || this.courseStats(this.featured()))
          .fontSize(this.portraitTablet() ? 17 : 14).fontColor(this.sub())
        Row({space: 9}) {
          Text(this.loadingId ? '正在打开…' : this.recentBank(this.featured()) ? '再练一次' : '查看试卷')
            .fontSize(16).fontColor(this.bg()).fontWeight(FontWeight.Medium)
          this.icon($r('app.media.ic_arrow'), 'bg', 18)
        }.height(this.portraitTablet() ? 56 : 46).padding({left: 20, right: 17}).backgroundColor(this.ink()).borderRadius(15)
          .margin({top: 10}).clickEffect(this.press()).enabled(!this.busy).onClick(() => {
            const subject = this.featured();
            const recent = this.recentBank(subject);
            if (recent) this.start(recent);
            else this.openSubject(subject);
          })
      }.width('100%').padding(this.portraitTablet() ? 42 : this.wide() ? 32 : 22).alignItems(HorizontalAlign.Start)
      if (this.wide()) {
        Row() {
          this.Tool('open-search', '搜索题库', $r('app.media.ic_search'), () => { this.openSearch(); })
        }.borderRadius(14).position({right: 22, top: 22})
      }
    }.width('100%').linearGradient({angle: 125, colors: [[this.card(), 0], [this.soft(), 0.7],
      [this.dark ? '#16524C' : '#BEEDE4', 1]]}).borderRadius(26).clip(true)
  }
  @Builder
  Tile(pic: Resource) {
    Row() { this.icon(pic, 'accent', 22) }.width(44).height(44).justifyContent(FlexAlign.Center)
      .backgroundColor(this.soft()).borderRadius(15)
  }
  courseStats(subject: SubjectGroup): string {
    return subject.banks.length + ' 套题库   ·   ' + this.questionCount(subject.banks) + ' 道题';
  }
  private threeCourseColumns(): boolean {
    return this.wide() && !this.portraitTablet() && this.viewportWidth >= 1320;
  }

  @Builder
  CourseList($$: CourseListData) {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: this.threeCourseColumns() ? FlexAlign.Start : FlexAlign.SpaceBetween }) {
      ForEach($$.subjects, (subject: SubjectGroup, i: number) => {
        if (i > 0 && this.viewportWidth < 600) { Divider().color(this.line()).width('90%') }
        Row({space: 14}) {
          this.Tile($r('app.media.ic_layers'))
          Column({space: 5}) {
            Text(subject.title).fontSize(this.wide() ? 20 : 17).fontWeight(FontWeight.Medium).fontColor(this.ink())
            Text(this.courseStats(subject)).fontSize(this.wide() ? 16 : 14).fontColor(this.sub())
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          this.icon($r('app.media.ic_right'), 'sub', 18)
        }.width(this.threeCourseColumns() ? '32%' : this.wide() ? '48.8%' : this.catalogItemWidth())
          .padding(this.wide() ? 21 : 17).constraintSize({minHeight: this.wide() ? 112 : 78})
          .attributeModifier(this.tabletSurface())
          .margin({bottom: this.wide() ? 16 : 0, right: this.threeCourseColumns() && i % 3 !== 2 ? '2%' : 0})
          .border({width: {bottom: this.viewportWidth >= 600 && !this.wide() ? 0.5 : 0},
            color: this.line(), radius: this.wide() ? 22 : 0}).clickEffect(this.press(0.985))
          .accessibilityGroup(true).accessibilityText(subject.title + '，' + this.courseStats(subject))
          .onClick(() => { this.openSubject(subject); })
      })
    }.width('100%').backgroundColor(this.wide() ? Color.Transparent : this.card()).borderRadius(22)
  }
  @Builder
  Home() {
    if (this.directory.subjects.length > 0) {
      this.Hero()
      Row() {
        Text('按科目练习').fontSize(this.portraitTablet() ? 24 : 19).fontWeight(FontWeight.Bold).fontColor(this.ink()).layoutWeight(1)
        Button('全部题库', {type: ButtonType.Normal}).clickEffect(this.press()).borderRadius(13).backgroundColor(this.soft()).fontSize(14).fontColor(this.accent()).height(44).onClick(() => { this.openDirectory(); })
      }.width('100%')
      this.CourseList({ subjects: this.directory.subjects })
    }
    if (this.history.length > 0) { this.Records(true) }
  }
  @Builder
  Segment(label: string, value: string) {
    Text(label).fontSize(14).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
      .height(44).layoutWeight(1).borderRadius(12)
      .fontColor(this.activeKind === value ? this.bg() : this.sub())
      .backgroundColor(this.activeKind === value ? this.ink() : Color.Transparent)
      .animation({duration: this.duration(160), curve: Curve.EaseOut})
      .clickEffect(this.press())
      .onClick(() => {
        this.activeKind = value;
      })
  }
  @Builder
  MajorButton(code: string, label: string) {
    Button(label, {type: ButtonType.Normal}).height(44).borderRadius(14).fontSize(15)
      .padding({left: 16, right: 16}).clickEffect(this.press())
      .backgroundColor(this.activeMajor === code ? this.soft() : this.card())
      .fontColor(this.activeMajor === code ? this.accent() : this.sub())
      .accessibilityText(label + (this.activeMajor === code ? '，已选中' : ''))
      .onClick(() => { this.activeMajor = code; })
  }
  @Builder
  EmptyMatches() {
    if (!this.busy && this.directory.subjects.length > 0) {
      Column({space: 12}) {
        Text(this.activeSubject ? '没有匹配的试卷或章节' : '没有匹配的科目').fontColor(this.sub())
        Button('清空筛选', {type: ButtonType.Normal}).borderRadius(14).height(44)
          .clickEffect(this.press()).backgroundColor(this.soft()).fontColor(this.accent())
          .onClick(() => {
            this.search = '';
            this.activeKind = '';
            if (!this.activeSubject) this.activeMajor = '';
          })
      }.width('100%').margin({top: 32})
    }
  }
  @Builder
  SemesterList($$: SemesterListData) {
    if (this.directory.majors.length > 1) {
      Scroll() {
        Row({space: 8}) {
          this.MajorButton('', '全部专业')
          ForEach(this.directory.majors, (major: CategoryLabel) => {
            this.MajorButton(major.code, major.name)
          })
        }
      }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
    }
    if (!$$.groups.length) { this.EmptyMatches() }
    ForEach($$.groups, (term: SemesterGroup, index: number) => {
      Row({space: 8}) {
        Text(term.name).fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.ink()).layoutWeight(1)
        Text(term.subjects.length + ' 门').fontSize(14).fontColor(this.sub())
      }.width('100%').margin({top: 8})
        .onSizeChange(() => { if (index === 0) this.restoreDirectoryPosition(); })
      this.CourseList({ subjects: term.subjects })
    })
  }
  hasKind(subject: SubjectGroup, kind: string): boolean {
    return subject.banks.some((b: BankSummary) => sectionKind(b) === kind);
  }
  @Builder
  PaperList($$: PaperListData) {
    Row({space: 8}) {
      Text($$.subject.title).fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.ink()).layoutWeight(1)
      Text($$.papers.length + ' 套' + (this.wide() ? ' · ' + this.questionCount($$.papers) + ' 道题' : '')).fontSize(14).fontColor(this.sub())
    }.width('100%').margin({top: 8}).padding(this.wide() ? 28 : 0)
      .backgroundColor(this.wide() ? this.soft() : Color.Transparent).borderRadius(22)
    if ($$.subject.banks.some((b: BankSummary) => sectionKind(b) !== sectionKind($$.subject.banks[0]))) {
      Row() {
        this.Segment('全部', '')
        if (this.hasKind($$.subject, 'chapter')) { this.Segment('章节', 'chapter') }
        if (this.hasKind($$.subject, 'assessment')) { this.Segment('测验', 'assessment') }
        if (this.hasKind($$.subject, 'other')) { this.Segment('其他', 'other') }
      }.padding(4).backgroundColor(this.neutral()).borderRadius(16).width('100%')
    }
    if (!$$.papers.length) {
      this.EmptyMatches()
    } else {
      Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween}) {
        ForEach($$.papers, (b: BankSummary, i: number) => {
          if (i > 0 && this.viewportWidth < 600) { Divider().width('90%').color(this.line()) }
          Row({space: 12}) {
            if (this.wide()) { this.Tile($r('app.media.ic_book')) }
            Column({space: 6}) {
              Text(paperTitle(b)).fontSize(this.portraitTablet() ? 20 : 17).fontWeight(FontWeight.Medium).fontColor(this.ink())
              Text((sectionKind(b) === 'chapter' ? '章节' : sectionKind(b) === 'assessment' ? '测验' : '其他') +
                '   ·   ' + b.count + ' 题' + (!b.canPractice ? '   ·   仅可见' :
                (this.loadingId === b.id ? '   ·   ' + (this.imageProgress || '正在打开…') : '')))
                .fontSize(14).fontColor(this.sub())
              if (previousScore(this.lastScores, b)) {
                Text(previousScore(this.lastScores, b)).fontSize(14).fontWeight(FontWeight.Medium)
                  .fontColor(this.accent()).lineHeight(20).id('last-score-' + b.id)
              }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            if (b.canPractice) { this.icon($r('app.media.ic_arrow'), 'accent') }
          }.padding(17).width(this.catalogItemWidth())
            .constraintSize({minHeight: this.portraitTablet() ? 144 : this.wide() ? 100 : 78})
            .backgroundColor(this.card()).attributeModifier(this.tabletSurface(true, false, this.wide()))
            .borderRadius(18).margin({bottom: this.viewportWidth >= 600 ? 16 : 0}).clickEffect(this.press(0.985))
            .accessibilityGroup(true).enabled(!this.busy && !!b.canPractice).onClick(() => { this.start(b); })
        })
      }.backgroundColor(this.viewportWidth >= 600 ? Color.Transparent : this.card()).borderRadius(22).width('100%')
    }
  }
  @Builder
  GroupedBanks() {
    if (!this.nativeBar && !this.wide()) {
      Row({space: 6}) { this.SearchInput() }
        .padding({left: 16, right: 10}).backgroundColor(this.card()).borderRadius(16).width('100%')
    }
    if (!this.activeSubject) {
      this.SemesterList({ groups: semesterGroups(this.directory, this.activeMajor, this.search) })
    } else {
      ForEach(this.directory.subjects.filter((s: SubjectGroup) => s.id === this.activeSubject), (s: SubjectGroup) => {
        this.PaperList({ subject: s, papers: matchingPapers(s, this.activeKind, this.search) })
      })
    }
  }
  @Builder
  AnswerOption(q: Question, letter: string) {
    Row({space: 8}) {
      Text(letter).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.accent())
      ReviewText({content: q.options[letter.charCodeAt(0) - 65], dark: this.dark, textSize: 16}).layoutWeight(1)
    }.width('100%').alignItems(VerticalAlign.Top)
  }
  @Builder
  Reference(q: Question) {
    Text('参考答案').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.accent())
    if (objective(q)) {
      ForEach(q.answer, (v: string) => { this.AnswerOption(q, v) })
    } else {
      ReviewText({content: (q.reference || '').trim() || '原题库未提供参考答案', dark: this.dark, textSize: 16})
    }
    this.Explanation(q)
  }
  stateFor(q: Question, i: number, page: number): string {
    if (this.view === 'result') {
      if (q.answer.includes(String.fromCharCode(65 + i))) return 'right';
      return this.choices[page].includes(i) ? 'wrong' : 'idle';
    }
    return optionState(q, this.choices[page], i, this.instant, this.mode === 'recite');
  }
  green(): string { return this.dark ? '#8FE8AB' : '#146436'; }
  red(): string { return this.dark ? '#FFAAA7' : '#AB2929'; }
  greenBg(): string { return this.dark ? '#163B2A' : '#DEFAE6'; }
  optionBg(state: string): string {
    if (state === 'right') return this.greenBg();
    if (state === 'wrong') return this.dark ? '#492528' : '#FFE5E5';
    if (state === 'selected') return this.soft();
    return this.wide() ? this.neutral() : this.card();
  }
  optionTone(state: string): string {
    if (state === 'right') return this.green();
    if (state === 'wrong') return this.red();
    return state === 'selected' ? this.accent() : this.sub();
  }
  optionMark(state: string): string {
    return state === 'right' ? '✓' : state === 'wrong' ? '✕' : '';
  }
  optionLabel(state: string): string {
    return state === 'right' ? '正确答案' : state === 'wrong' ? '选择错误' : state === 'selected' ? '已选中' : '';
  }
  @Builder
  Option(q: Question, option: string, i: number, page: number) {
    Row({space: 12}) {
      Text(String.fromCharCode(65 + i)).width(this.portraitTablet() ? 38 : 32).height(this.portraitTablet() ? 38 : 32)
        .borderRadius(this.portraitTablet() ? 19 : 10)
        .textAlign(TextAlign.Center).fontSize(this.portraitTablet() ? 18 : 16).fontWeight(FontWeight.Medium)
        .backgroundColor(this.stateFor(q, i, page) === 'idle' ? (this.portraitTablet() ? this.card() : this.neutral()) : this.optionTone(this.stateFor(q, i, page)))
        .fontColor(this.stateFor(q, i, page) === 'idle' ? this.sub() : this.bg())
      // Keep the tap recognizer active over both selectable Text and embedded Web content.
      // HitTestMode.None skips this recognizer but still lets child Text consume the tap.
      ReviewText({content: option, dark: this.dark, textSize: this.portraitTablet() ? 22 : 17})
        .layoutWeight(1)
        .priorityGesture(TapGesture().onAction(() => { this.pick(i, page); }))
      if (this.optionMark(this.stateFor(q, i, page))) {
        Text(this.optionMark(this.stateFor(q, i, page))).fontColor(this.optionTone(this.stateFor(q, i, page)))
          .fontSize(20).fontWeight(FontWeight.Bold)
          .transition(this.arrival(0, 4, 150))
      }
    }.width('100%').padding(this.portraitTablet() ? 22 : 14).borderRadius(this.portraitTablet() ? 20 : 15)
      .backgroundColor(this.optionBg(this.stateFor(q, i, page)))
      .border({width: 1, color: this.stateFor(q, i, page) === 'idle' ? this.line() : this.optionTone(this.stateFor(q, i, page))})
      .animation({duration: this.duration(145), curve: Curve.EaseOut})
      .clickEffect(this.mode === 'practice' && !(this.instant && resolved(q, this.choices[page])) ? this.press(0.985) : null)
      .accessibilityGroup(true).accessibilityText(String.fromCharCode(65 + i) + ' ' + option + ' ' +
        this.optionLabel(this.stateFor(q, i, page))).id('option-' + i + '-' + this.stateFor(q, i, page))
      .onClick(() => { this.pick(i, page); })
  }
  private editBlank(page: number, slot: number, value: string): void {
    if (this.mode !== 'practice' || page !== this.cursor || this.blanks[page][slot] === value) return;
    this.cancelAdvance();
    const rows = this.blanks.slice();
    rows[page] = rows[page].slice();
    rows[page][slot] = value;
    this.blanks = rows;
    this.checkedFills[page] = false;
    this.writeAnswer(page, fillSummary(rows[page]));
  }

  private blankState(page: number, slot: number, key: string): string {
    return fillState(this.blanks[page][slot], key, this.checkedFills[page]);
  }

  private canCheckFill(q: Question): boolean {
    return q.type === 'fill' && q.answerSource !== 'student_reference' &&
      fillParts(q).every((part: string, i: number) => i % 2 === 0 || !!part);
  }

  private nextOrSubmit(submit: boolean): void {
    const page = this.cursor;
    const q = this.questions[page];
    if (this.view !== 'quiz' || !q || !this.finishInk()) return;
    this.cancelAdvance();
    if (this.mode === 'practice' && this.canCheckFill(q) && !this.checkedFills[page]) {
      this.getUIContext().getFocusController().clearFocus();
      this.checkedFills[page] = true;
      if (this.instant) {
        const state = this.fillJudgment(q, page);
        this.recordJudgment(q, state);
        if (state === 'right' || state === 'wrong') this.scheduleNext(page, q);
        return;
      }
      this.advanceTimer = setTimeout(() => {
        this.advanceTimer = -1;
        if (this.view === 'quiz' && this.mode === 'practice' && this.cursor === page &&
          this.questions[page] === q && this.checkedFills[page]) {
          if (submit) this.go('confirm');
          else this.move(page + 1);
        }
      }, 1000);
      return;
    }
    if (submit) this.go(this.mode === 'practice' ? 'confirm' : this.quizOrigin);
    else this.move(page + 1);
  }

  @Builder
  FillKey(key: string) {
    Text(key || '未提供').fontColor(this.green()).fontSize(21).fontWeight(FontWeight.Medium).lineHeight(33)
      .padding({left: 10, right: 10, top: 2.5, bottom: 2.5}).flexShrink(1).margin(3).backgroundColor(this.greenBg()).borderRadius(10)
  }

  @Builder
  BlankInput(page: number, slot: number, key: string) {
    if (this.checkedFills[page] && this.blankState(page, slot, key) === 'idle') {
      Text(key).fontColor(this.dark ? '#FFE195' : '#735100').fontSize(21).fontWeight(FontWeight.Medium).lineHeight(33)
        .padding({left: 10, right: 10, top: 2.5, bottom: 2.5}).flexShrink(1).margin(3)
        .backgroundColor(this.unansweredBg()).borderRadius(10).id('blank-key-' + page + '-' + slot)
        .accessibilityText('第' + (slot + 1) + '空未填，参考答案 ' + key)
        .onClick(() => {
          this.cancelAdvance();
          this.checkedFills[page] = false;
        })
    } else {
      Column() {
        TextInput({text: this.blanks[page][slot], placeholder: '填空'})
          .id('blank-' + page + '-' + slot).width('100%')
          .height(36).padding({left: 5, right: 5, top: 4, bottom: 0}).borderRadius(10).fontSize(21)
          .fontWeight(FontWeight.Medium).textAlign(TextAlign.Center).maxLength(2000)
          .placeholderFont({size: 21, weight: FontWeight.Medium}).placeholderColor(this.sub()).caretColor(this.accent())
          .backgroundColor(Color.Transparent).fontColor(this.optionTone(this.blankState(page, slot, key)))
          .accessibilityText('第' + (slot + 1) + '空 ' + this.optionLabel(this.blankState(page, slot, key)))
          .onChange((value: string) => { this.editBlank(page, slot, value); })
      }.width(Math.max(68, 16 + this.blanks[page][slot].length * 21))
        .constraintSize({maxWidth: '100%'}).flexShrink(1).margin(3).borderRadius(10)
        .backgroundColor(this.optionBg(this.blankState(page, slot, key)))
        .border({width: 1, color: this.blankState(page, slot, key) === 'idle' ? this.line() :
          this.optionTone(this.blankState(page, slot, key))})
    }
  }

  @Builder
  QuestionStem(q: Question) {
    if (q.stemImages?.length) {
      IllustratedStem({question: q, dark: this.dark, textSize: this.portraitTablet() ? 28 : 21})
    } else {
      ReviewText({content: displayStem(q), dark: this.dark, textSize: this.portraitTablet() ? 28 : 21, medium: true})
    }
  }

  @Builder
  MarkdownFill(q: Question, page: number) {
    this.QuestionStem(q)
    if (this.mode === 'practice') {
      ForEach(fillParts(q), (part: string, i: number) => {
        if (i % 2 === 1) {
          Row({ space: 8 }) {
            Text('第' + ((i + 1) / 2) + '空').fontSize(15).fontColor(this.sub())
            if (this.checkedFills[page] && this.blankState(page, (i - 1) / 2, part) === 'idle') {
              ReviewText({content: part, dark: this.dark, textSize: 18}).layoutWeight(1)
                .backgroundColor(this.unansweredBg()).padding(8).borderRadius(10)
                .onClick(() => { this.cancelAdvance(); this.checkedFills[page] = false; })
            } else {
              this.BlankInput(page, (i - 1) / 2, part)
            }
          }.width('100%')
        }
      })
      if (this.checkedFills[page] && this.canCheckFill(q)) {
        Text('参考答案').fontSize(14).fontColor(this.accent())
        ReviewText({content: q.reference || '', dark: this.dark, textSize: 17})
      }
    }
  }

  @Builder
  FilledStem(q: Question, page: number) {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      ForEach(stemTokens(fillParts(q)), (token: StemToken, i: number) => {
        if (token.slot < 0) {
          Text(token.text + token.suffix).fontColor(this.ink()).fontSize(21).fontWeight(FontWeight.Medium).lineHeight(33)
        } else {
          Row() {
            if (this.mode === 'practice') {
              this.BlankInput(page, token.slot, token.text)
            } else {
              this.FillKey(token.text)
            }
            if (token.suffix) {
              Text(token.suffix).fontColor(this.ink()).fontSize(21).fontWeight(FontWeight.Medium).lineHeight(33)
                .flexShrink(0)
            }
          }.constraintSize({ maxWidth: '100%' }).alignItems(VerticalAlign.Center)
        }
      }, (token: StemToken, i: number) => page + '-' + i + '-' + token.text)
    }.width('100%').margin({top: 8, bottom: 8})
    if (this.mode === 'practice' && this.checkedFills[page]) {
      ForEach(fillParts(q), (part: string, i: number) => {
        if (i % 2 === 1 && this.blankState(page, (i - 1) / 2, part) === 'wrong') {
          Row({ space: 8 }) {
            Text('第' + ((i + 1) / 2) + '空').fontSize(15).fontColor(this.sub()).flexShrink(0)
            Text(part).fontSize(21).fontWeight(FontWeight.Medium).lineHeight(33).fontColor(this.green())
              .padding({ left: 10, right: 10, top: 3, bottom: 3 }).backgroundColor(this.greenBg()).borderRadius(10)
              .flexShrink(1).id('blank-key-' + page + '-' + ((i - 1) / 2)).accessibilityText('参考答案 ' + part)
          }.width('100%')
        }
      })
    }
  }
  @Builder
  Explanation(q: Question) {
    if (q.analysis) { ReviewText({ content: q.analysis, dark: this.dark }) }
  }

  questionType(): string {
    const type = this.questions[this.cursor].type;
    return type === 'fill' ? '填空题' : type === 'short' ? '简答题' : type === 'multiple' ? '多选题' :
      type === 'judge' ? '判断题' : '单选题';
  }

  reviewTone(verdict: string): string {
    if (verdict === '正确') return this.green();
    if (verdict === '错误') return this.red();
    if (verdict === '部分正确') return this.dark ? '#FFD28C' : '#89500B';
    return this.sub();
  }

  @Builder
  ReviewDetail(result: Review, page: number) {
    Column({space: 8}) {
      Row({space: 9}) {
        Text(objective(this.questions[page]) ? '讲解' : result.verdict).fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.reviewTone(result.verdict))
          .id('ai-verdict-' + page)
        Text(objective(this.questions[page]) ? 'AI 讲解仅供参考，不改判分' :
          this.view === 'result' ? '复盘审查不修改交卷成绩' : '交卷时按审查结果计分，部分正确计 0.5 题')
          .fontSize(13).fontColor(this.sub()).layoutWeight(1)
      }.width('100%')
      ReviewText({ content: result.reason, dark: this.dark }).id('ai-reason-' + page)
      if (result.suggestion) {
        Divider().color(this.line()).margin({top: 3, bottom: 3})
        Text('建议').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.accent())
        ReviewText({ content: result.suggestion, dark: this.dark }).id('ai-suggestion-' + page)
      }
    }.alignItems(HorizontalAlign.Start).width('100%').padding(this.view === 'result' ? 0 : 16)
      .borderRadius(18).backgroundColor(this.card()).transition(this.arrival(0, 5, 160))
  }

  @Builder
  ReviewPanel(page: number) {
    Column({space: 8}) {
      Row({space: 10}) {
        Button({type: ButtonType.Normal}) {
          Row({space: 7}) {
            if (this.reviews[page].pending) {
              LoadingProgress().color(this.accent()).width(18).height(18)
            } else {
              this.icon($r('app.media.ic_review'), 'accent', 19)
            }
            Text(objective(this.questions[page]) ?
              (this.reviews[page].pending ? '取消讲解' : this.reviews[page].result ? '重新讲解' : 'AI 讲解') :
              (this.reviews[page].pending ? '取消审查' : this.reviews[page].result ? '重新审查' :
                this.reviews[page].error ? '重试审查' : 'AI 审查'))
              .fontColor(this.accent()).fontSize(15).fontWeight(FontWeight.Medium)
          }
        }.height(44).padding({left: 15, right: 15}).borderRadius(14).backgroundColor(this.soft())
          .clickEffect(this.press()).id('ai-review-' + page)
          .enabled(objective(this.questions[page]) || this.hasAnswer(page))
          .onClick(() => {
            if (this.reviews[page].pending) this.cancelReview(page, true);
            else this.reviewAnswer(page);
          })
        Row({space: 6}) {
          Text(this.reviewProfile.model || '配置接口').fontSize(14).fontColor(this.sub())
            .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis}).layoutWeight(1).textAlign(TextAlign.End)
          this.icon($r('app.media.ic_settings'), 'sub', 18)
        }.layoutWeight(1).height(44).id('ai-config-' + page).clickEffect(this.press())
          .accessibilityGroup(true).accessibilityText('AI 审查设置')
          .onClick(() => { this.openReviewSettings(); })
      }.width('100%')
      if (this.reviews[page].pending) {
        Text(this.view === 'result' ? '正在审查本题…' : '正在审查本题，可继续翻题…')
          .fontColor(this.sub()).fontSize(14).id('ai-pending-' + page)
      } else if (this.reviews[page].error) {
        Text(this.reviews[page].error).fontColor(this.red()).fontSize(14).lineHeight(22).id('ai-error-' + page)
        if (this.reviews[page].result) {
          Text('已保留上次审查结果').fontColor(this.sub()).fontSize(13)
        }
      } else if (!objective(this.questions[page]) && !this.reviews[page].result && this.view === 'quiz' && this.mode === 'practice') {
        Text(this.inkImages[page] ? '手写答案将以图片发送，请使用支持图片输入的模型。' : '空白计错。交卷时自动审查未判定的作答，无法判定时计 0.5 题并加入错题集。').fontColor(this.sub()).fontSize(14)
      }
      if (!this.reviews[page].pending && this.reviews[page].result) {
        this.ReviewDetail(this.reviews[page].result as Review, page)
      }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }

  // Swiper reports fractional page offsets for every visible page. Sample only
  // the selected page and ease its displacement without queuing frame animations.
  trackPage(selected: number, page: number, position: number): void {
    if (this.reducedMotion || this.view !== 'quiz' || page !== selected) return;
    const t = Math.min(1, Math.abs(position));
    const eased = t * t * (3 - 2 * t);
    const current = selected + (position < 0 ? eased : -eased);
    this.progressPage = Math.max(0, Math.min(this.questions.length - 1, current));
  }

  unansweredBg(): string { return this.dark ? '#483A1B' : '#FFF2C2'; }

  private questionState(page: number): string {
    const result = this.reviews[page].result;
    return progressState(this.questions[page], this.seen[page], this.choices[page], this.blanks[page],
      this.checkedFills[page], result ? result.verdict : '');
  }

  private progressColor(page: number): string {
    const state = this.questionState(page);
    if (state === 'idle') return this.line();
    if (state === 'right') return this.green();
    if (state === 'wrong') return this.red();
    return this.unansweredBg();
  }

  // Duplicate each boundary to keep the track continuous with no blended edges.
  private progressStops(): Array<[ResourceColor, number]> {
    const stops: Array<[ResourceColor, number]> = [];
    const count = this.questions.length;
    let previous = '';
    for (let i = 0; i < count; i++) {
      const color = this.progressColor(i);
      if (color === previous) continue;
      if (previous) stops.push([previous, i / count]);
      stops.push([color, i / count]);
      previous = color;
    }
    stops.push([previous, 1]);
    return stops;
  }

  private endScrub(): void {
    this.scrubFinger = -1;
    this.scrubTarget = -1;
    // Keep the last destination during the return animation, including any spring travel.
    this.revealScrub(false);
  }

  private followScrub(x: number): void {
    if (x === this.scrubX) return;
    if (this.reducedMotion) {
      this.scrubX = x;
      return;
    }
    this.getUIContext().animateTo({curve: this.scrubSpring}, () => {
      this.scrubX = x;
    });
  }

  private trackScrub(event: TouchEvent): void {
    if (event.type === TouchType.Down || event.type === TouchType.Cancel) {
      this.endScrub();
      return;
    }
    if (this.scrubFinger < 0) return;
    const point = event.changedTouches.find((touch: TouchObject) => touch.id === this.scrubFinger);
    if (!point) return;
    // A stationary hold only shows the current number, even far from the current segment.
    if (this.scrubTarget >= 0 || Math.abs(point.x - this.scrubStart) >= 3) {
      const x = Math.max(0, Math.min(this.progressWidth, point.x));
      // Only the badge trails the finger. Navigation always uses the actual touch.
      const page = progressIndex(x, this.progressWidth, this.questions.length);
      this.followScrub(x);
      if (page >= 0 && page !== this.scrubTarget) {
        this.scrubTarget = page;
        this.progressPage = page;
        this.pager.changeIndex(page, false);
      }
    }
    if (event.type === TouchType.Up) this.endScrub();
  }

  private scrubWidth(): number {
    return Math.max(44, String(this.questions.length).length * 12 + 12);
  }

  private scrubOffset(): number {
    const width = this.scrubWidth();
    return Math.max(0, Math.min(this.progressWidth - width, this.scrubX - width / 2));
  }

  private revealScrub(open: boolean): void {
    if (this.scrubOpen === open) return;
    if (this.reducedMotion) {
      this.scrubOpen = open;
      return;
    }
    // Mirrored easing keeps the upward reveal and downward return on the same path.
    this.getUIContext().animateTo({
      duration: 250,
      curve: open ? curves.cubicBezierCurve(0.24, 0.58, 0.34, 1) :
        curves.cubicBezierCurve(0.66, 0, 0.76, 0.42)
    }, () => {
      this.scrubOpen = open;
    });
  }

  private scrubLightX(): number {
    if (this.reducedMotion || this.progressWidth <= 0) return this.scrubWidth() / 2;
    return this.scrubWidth() * (0.08 + 0.84 * this.scrubX / this.progressWidth);
  }

  @Builder
  ScrubBadge() {
    // A single centered transform for the number, material, highlight and shadow.
    Stack({alignContent: Alignment.Center}) {
      Stack({alignContent: Alignment.Center}) {
        this.ModeGlass('100%', false)
        Row().width('100%').height('100%').borderRadius(16)
          .radialGradient({center: [this.scrubLightX(), 1], radius: 25, colors: [
            [this.dark ? '#42FFFFFF' : '#C0FFFFFF', 0],
            ['#00FFFFFF', 1]
          ]})
          .border({width: 0.7, radius: 16, color: this.dark ? '#35FFFFFF' : '#EAFFFFFF'})
        Text(String(this.cursor + 1)).width('100%').height('100%').align(Alignment.Center)
          .fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.ink())
          .maxLines(1).textAlign(TextAlign.Center).id('quiz-progress-number')
      }.width('100%').height(44).borderRadius(16)
        .backgroundColor(this.nativeBar ? (this.dark ? '#57292929' : '#76FFFFFF') : Color.Transparent)
        .shadow({radius: 10, color: this.dark ? '#38000000' : '#14000000', offsetY: 3})
        .scale({x: this.scrubOpen ? 1 : 0.14, y: this.scrubOpen ? 1 : 0.14})
        .translate({x: this.scrubOpen ? 0 : this.scrubX - this.scrubOffset() - this.scrubWidth() / 2,
          y: this.scrubOpen ? -27 : this.scrubY})
        .opacity(this.scrubOpen ? 1 : 0)
    }.width(this.scrubWidth()).height(44).translate({x: this.scrubOffset()})
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }

  @Builder
  QuizProgress() {
    Stack({alignContent: Alignment.Start}) {
      if (this.instant && this.mode === 'practice') {
        Row().width('100%').height(4).borderRadius(2)
          .linearGradient({direction: GradientDirection.Right, colors: this.progressStops()})
      } else {
        Progress({value: (this.progressPage + 1) * 1000, total: this.questions.length * 1000, type: ProgressType.Linear})
          .color(this.accent()).backgroundColor(this.line()).width('100%')
          .style({strokeWidth: 4, enableSmoothEffect: false})
      }
      this.ScrubBadge()
    }.width('100%').height(4).id('quiz-progress')
      .accessibilityText('第' + (this.cursor + 1) + '题，共' + this.questions.length + '题，长按并左右拖动切换题目')
      .responseRegion({x: 0, y: -12, width: '100%', height: 28})
      .onAreaChange((before: Area, area: Area) => { this.progressWidth = Number(area.width); })
      .onTouch((event: TouchEvent) => { this.trackScrub(event); })
      .gesture(LongPressGesture({duration: 350, repeat: false}).onAction((event: GestureEvent) => {
        if (this.view !== 'quiz' || !event.fingerList.length || this.progressWidth <= 0) return;
        this.cancelAdvance();
        const finger = event.fingerList[0];
        this.scrubFinger = finger.id;
        this.scrubStart = finger.localX;
        // Wait for a confirmed hold so a quick second touch cannot move a closing badge.
        this.scrubX = finger.localX;
        this.scrubY = finger.localY - 2;
        this.revealScrub(true);
      }))
  }

  @Builder
  QuizStatus() {
    Column({space: 12}) {
      Text(this.title).fontColor(this.sub()).fontSize(15).maxLines(2)
        .textOverflow({overflow: TextOverflow.Ellipsis}).id('quiz-title')
        .translate({y: this.scrubOpen ? -8 : 0})
      Row() {
        Text(this.questionType()).fontColor(this.accent()).fontSize(15).layoutWeight(1).id('quiz-type')
        Text((this.cursor + 1) + ' / ' + this.questions.length).fontColor(this.sub()).fontSize(15)
          .width(112).textAlign(TextAlign.End).id('quiz-count')
      }.width('100%').opacity(this.scrubOpen ? 0 : 1)
        .animation({duration: this.duration(95), delay: this.duration(this.scrubOpen ? 0 : 205),
          curve: Curve.EaseInOut})
      this.QuizProgress()
    }.width('100%').alignItems(HorizontalAlign.Start).padding({top: 8, bottom: 12}).id('quiz-status')
  }
  @Builder
  InkPreview(page: number) {
    Image(this.dark ? this.inkDarkImages[page] : this.inkImages[page]).objectFit(ImageFit.Contain).width('100%')
      .height(this.portraitTablet() ? 378 : this.wide() ? 258 : 210).padding(10)
      .backgroundColor(this.dark ? '#252B2C' : Color.White)
      .border({width: 1, color: this.line(), radius: 16}).draggable(false)
      .accessibilityText('第 ' + (page + 1) + ' 题手写答案').id('ink-preview-' + page)
  }

  @Builder
  ShortAnswer(page: number) {
    Column({space: 8}) {
      if (this.inkImages[page]) {
        this.InkPreview(page)
      }
      TextArea({placeholder: this.inkImages[page] ? '补充文字答案（可选）' :
        this.wide() ? '写下你的答案，或用手写笔直接在此书写' : '写下你的答案', text: this.written[page] || ''})
        .id('answer-' + page).maxLength(2000)
        .height(this.inkImages[page] ? 70 : this.portraitTablet() ? 428 : this.wide() ? (this.viewportHeight > 640 ? 278 : 208) : 160)
        .fontColor(this.ink()).placeholderColor(this.sub()).caretColor(this.accent())
        .backgroundColor(this.wide() ? this.neutral() : this.card()).borderRadius(18).padding(16)
        .onChange((text: string) => { this.writeAnswer(page, text); })
    }.width('100%')
      .onTouchIntercept((event: TouchEvent) =>
        this.wide() && event.sourceTool === SourceTool.Pen ? HitTestMode.Block : HitTestMode.Default)
      .onTouch((event: TouchEvent) => {
        if (!this.wide() || event.sourceTool !== SourceTool.Pen) return;
        // This contact only opens the editor. No point from it is sent to the canvas.
        event.stopPropagation();
        if (event.type === TouchType.Down) this.startInk(page);
      })
    if (this.wide() && this.inkImages[page]) {
      Button('继续手写').backgroundColor(this.soft()).fontColor(this.accent()).id('ink-edit-' + page)
        .onClick(() => { this.startInk(page); })
    }
  }

  private inkToolbarFade(): TransitionEffect {
    if (this.reducedMotion) return TransitionEffect.IDENTITY;
    // Let the card open before revealing the tools. Clear them early on the return trip.
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).animation({duration: 240, delay: 80, curve: Curve.EaseInOut}),
      TransitionEffect.opacity(0).animation({duration: 160, curve: Curve.EaseInOut}));
  }

  @Builder
  InkToolbar() {
    InkStrip({prefs: $inkPreferences, tool: $inkTool, wheel: $inkWheel,
      pad: this.pad, commands: this.inkCommands, dark: this.dark, screenHeight: this.viewportHeight,
      canUndo: this.canUndoInk, canRedo: this.canRedoInk,
      onSave: () => { this.saveInkPreferences(); }, onEdit: () => { this.inkChanged(); }})
      .width('100%').height(48).enabled(!this.inkPanel)
      .transition(this.inkToolbarFade())
  }

  @Builder
  InkActions() {
    Row({space: 8}) {
      Button(this.inkFull ? '退出全屏' : '全屏手写', {type: ButtonType.Normal})
        .height(32).borderRadius(10).fontSize(14).padding({left: 10, right: 10})
        .fontColor(this.accent()).backgroundColor(this.soft()).id('ink-full').onClick(() => {
          this.inkWheel = false;
          this.pad.endStroke();
          this.inkFull = !this.inkFull;
        })
      Button('完成手写', {type: ButtonType.Normal}).height(32).borderRadius(10).fontSize(14)
        .padding({left: 10, right: 10}).fontColor(this.bg()).backgroundColor(this.ink()).id('ink-done')
        .onClick(() => { this.finishInk(); })
    }.margin({right: 16}).enabled(!this.inkPanel)
      .transition(this.inkToolbarFade())
  }

  @Builder
  InkWorkspace(page: number) {
    Column({space: this.portraitTablet() ? 22 : 12}) {
      Scroll() {
        Column() { this.QuestionStem(this.questions[page]) }.width('100%').alignItems(HorizontalAlign.Start)
      }.width('100%').constraintSize({maxHeight: this.viewportHeight < 530 ? 48 : this.viewportHeight * 0.22})
        .align(Alignment.TopStart)
        .margin({bottom: 8})
      if (this.inkError) { Text(this.inkError).fontColor(this.red()) }
      InkSurface({pad: this.pad, dark: this.dark, reducedMotion: this.reducedMotion,
        wheel: $inkWheel, tool: $inkTool, panel: $inkPanel,
        preferences: $inkPreferences, commands: this.inkCommands, onPreferencesChange: () => { this.saveInkPreferences(); },
        onClearInk: () => { this.clearInk(); },
        canUndo: this.canUndoInk, canRedo: this.canRedoInk, onEdit: () => { this.inkChanged(); }})
        .width('100%').layoutWeight(1)
    }.width('100%').height('100%').backgroundColor(this.card())
  }

  @Builder
  Quiz(q: Question, page: number) {
    if (richFill(q)) {
      this.MarkdownFill(q, page)
    } else if (q.type === 'fill' && (this.mode === 'practice' || this.canCheckFill(q))) {
      this.FilledStem(q, page)
    } else {
      Column() { this.QuestionStem(q) }.width('100%').margin({top: 8, bottom: 8})
    }
    if (objective(q)) {
      if (this.mode === 'practice' && this.instant && q.type === 'multiple' &&
        !resolved(q, this.choices[page])) {
        Text(this.choices[page].length ? '已选项正确，请继续选择' : '选全正确项或选错任一项时判题')
          .fontSize(14).fontColor(this.sub())
      }
      ForEach(q.options, (option: string, i: number) => {
        this.Option(q, option, i, page)
      }, (option: string, i: number) => page + '-' + i + option)
      if (this.mode === 'recite' || (this.instant && resolved(q, this.choices[page]))) {
        if (this.mode === 'practice') {
          Text(correct(this.choices[page], q.answer) ? '回答正确' : '回答错误  ·  正确答案 ' + q.answer.join('、'))
            .fontWeight(FontWeight.Medium).fontSize(16).transition(this.arrival(0, 6, 160))
            .fontColor(correct(this.choices[page], q.answer) ? this.green() : this.red())
        }
        if (this.portraitTablet() && this.mode === 'recite') {
          Column({space: 10}) { this.Reference(q) }
            .width('100%').alignItems(HorizontalAlign.Start).padding(22).backgroundColor(this.soft()).borderRadius(18)
        } else if (!this.wide() || this.mode === 'practice' || this.viewportHeight < 630) { this.Explanation(q) }
      }
    } else if (this.mode === 'practice') {
      if (q.type === 'fill') {
        if (this.checkedFills[page]) {
          this.Explanation(q)
        } else if (!this.canCheckFill(q)) {
          Text('参考答案无法逐空匹配，交卷后可自行对照。').fontColor(this.sub()).fontSize(14)
        } else {
          if (this.instant) {
            Button(this.commentsOn ? '核对答案，查看评论' : '核对答案').backgroundColor(this.soft()).fontColor(this.accent())
              .enabled(this.blanks[page].every((s: string) => !!s.trim()))
              .onClick(() => { this.nextOrSubmit(false); })
          } else {
            Text('按标准答案逐空核对，全部填对才得分。').fontColor(this.sub()).fontSize(14)
          }
        }
      } else {
        this.ShortAnswer(page)
      }
      if (reviewable(q) && !q.stemImages?.length) { this.ReviewPanel(page) }
      if (this.instant && this.commentsOn && !this.canCheckFill(q) && !this.checkedFills[page]) {
        Button('完成作答，查看评论').enabled(this.hasAnswer(page))
          .backgroundColor(this.soft()).fontColor(this.accent()).onClick(() => { this.checkedFills[page] = true; })
      }
    } else {
      if (q.type === 'short' || richFill(q) || !this.canCheckFill(q)) {
        ReviewText({content: (q.reference || '').trim() || '原题库未提供参考答案', textSize: 18, dark: this.dark,
          tone: q.type === 'fill' ? this.green() : this.ink()}).width('100%')
          .constraintSize({minHeight: q.type === 'short' ? 160 : 54}).align(Alignment.TopStart)
          .backgroundColor(q.type === 'fill' ? this.greenBg() : this.card()).borderRadius(15).padding(16)
      }
      this.Explanation(q)
      if (this.hasAnswer(page)) {
        Text('我的答案  ' + (this.written[page].trim() || '手写')).fontColor(this.sub()).fontSize(15).lineHeight(24)
        if (this.inkImages[page]) { this.InkPreview(page) }
        if (reviewable(q) && !q.stemImages?.length) { this.ReviewPanel(page) }
      }
    }
  }
  @Builder
  QuizPager() {
    Swiper(this.pager) {
      LazyForEach(this.pages, (q: Question, page: number) => {
        Scroll() {
          Column({space: this.portraitTablet() ? 22 : 12}) {
            if (!this.wide() || q.type !== 'short') { this.FavoriteButton(q) }
            if (this.wrongCollection() && !this.markError && !this.hasMark(q, 'wrong')) {
              Text('已移出错题集').fontSize(13).fontColor(this.accent()).id('wrong-removed')
            }
            if (this.view === 'result') { this.ReviewQuestion(q, page) }
            else { this.Quiz(q, page) }
            if (objective(q) && !q.stemImages?.length && this.showComments(q, page)) { this.ReviewPanel(page) }
            if (!isPersonal(this.currentBank) && !this.currentBank.startsWith('local-collection:') && this.showComments(q, page)) {
              Discussion({admin: managesBanks(this.account.role), token: this.token, bank: this.currentBank, code: this.currentCode,
                version: this.currentVersion, qid: q.id, dark: this.dark, reducedMotion: this.reducedMotion,
                onExpired: (message: string) => { this.endSession(message); }})
            }
          }
            .width('100%').padding({top: 8, bottom: 22}).alignItems(HorizontalAlign.Start)
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).id('question-' + page)
          .onGestureJudgeBegin((info: GestureInfo, event: BaseGestureEvent) =>
            this.inkPage >= 0 && event.sourceTool === SourceTool.Pen ? GestureJudgeResult.REJECT : GestureJudgeResult.CONTINUE)
      }, (q: Question, page: number) => page + '-' + q.id)
    }.width('100%').layoutWeight(1).index(this.cursor).loop(false).indicator(false)
      .disableSwipe(this.inkPage >= 0)
      .cachedCount(1).itemSpace(16).duration(this.duration(220)).curve(Curve.EaseOut)
      .onContentDidScroll((selected: number, page: number, position: number) => {
        this.trackPage(selected, page, position);
      })
      .onAnimationEnd((page: number) => {
        if (this.view === 'quiz') this.progressPage = page;
      })
      .onGestureSwipe(() => { this.cancelAdvance(); })
      .onChange((page: number) => {
        if ((this.view !== 'quiz' && this.view !== 'result') || page === this.cursor) return;
        this.cancelAdvance();
        this.cursor = page;
        if (this.cardVisible()) this.cardScroll.scrollToIndex(page, false, ScrollAlign.AUTO);
        this.seen[page] = true;
        if (this.reducedMotion) this.progressPage = page;
      })
  }
  @Builder
  Actions() {
    Row({space: 10}) {
      if (this.view === 'quiz') {
        Button('上一题', {type: ButtonType.Normal}).borderRadius(14).constraintSize({minHeight: 44}).clickEffect(this.press()).layoutWeight(1).height(50).fontColor(this.ink()).backgroundColor(this.neutral())
          .enabled(this.cursor > 0).opacity(this.cursor > 0 ? 1 : 0.45).onClick(() => { this.move(this.cursor - 1); })
        Button(this.cursor + 1 < this.questions.length ? '下一题' : this.mode === 'practice' ? '交卷' : '完成背题', {type: ButtonType.Normal}).borderRadius(14).constraintSize({minHeight: 44}).clickEffect(this.press())
          .layoutWeight(1.5).height(50).backgroundColor(this.ink()).fontColor(this.bg()).onClick(() => {
            this.nextOrSubmit(this.cursor + 1 >= this.questions.length);
          })
      } else if (this.view === 'result') {
        Button('返回题库', {type: ButtonType.Normal}).borderRadius(14).constraintSize({minHeight: 44}).clickEffect(this.press()).layoutWeight(1).height(50).backgroundColor(this.ink()).fontColor(this.bg())
          .onClick(() => { this.go('banks'); })
      } else {
        Button(this.submitting ? '取消审查' : '继续答题', {type: ButtonType.Normal}).borderRadius(14).constraintSize({minHeight: 44}).clickEffect(this.press()).layoutWeight(1).height(50).backgroundColor(this.neutral()).fontColor(this.ink())
          .onClick(() => {
            if (this.submitting) this.gradingRequest?.cancel();
            else this.go('quiz');
          })
        Button(this.view === 'leave' ? '放弃练习' : this.submitting ? '正在判分…' : this.awaitingVerdict() ? '等待审查…' : '确认交卷', {type: ButtonType.Normal})
          .enabled(!this.submitting && (this.view === 'leave' || !this.awaitingVerdict())).borderRadius(14).constraintSize({minHeight: 44}).clickEffect(this.press()).layoutWeight(1).height(50)
          .backgroundColor(this.ink()).fontColor(this.bg()).onClick(() => {
            if (this.view === 'leave') this.go(this.leaveTarget);
            else this.submitPaper();
          })
      }
    }.width('100%').onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) this.cancelAdvance();
    })
  }
  private awaitingVerdict(): boolean {
    return this.reviews.some((r: ReviewState, i: number) => r.pending && this.questions[i].type === 'short');
  }
  confirmationNote(): string {
    if (this.view === 'leave') return '退出后，本次作答不会保存。';
    const objectiveNote = this.questions.some((q: Question) => objective(q)) ? '未答的客观题计错。' : '';
    const fillNote = this.questions.some((q: Question) => q.type === 'fill') ? '填空题须逐空答对。' : '';
    const shortNote = this.questions.some((q: Question) => reviewable(q)) ?
      '简答题空白计错，部分正确计 0.5 题。已配置 AI 时，确认交卷将发送已答且未判定的简答题、作答和可用参考答案，可能产生费用。' +
      (this.inkImages.some((url: string) => !!url) ? '手写作答以图片分批发送，需模型支持图片输入。' : '') +
      '无法审查时按半对计入错题集。' : '';
    const imageNote = this.questions.some((q: Question) => q.type === 'short' && !!q.stemImages?.length) ?
      '题干含图的简答题不发送给模型，已作答按未审查规则计半分。' : '';
    return objectiveNote + fillNote + shortNote + imageNote + (this.awaitingVerdict() ? '可返回答题页取消审查。' : '');
  }
  @Builder
  Confirm() {
    Text(this.view === 'leave' ? '退出本次练习？' : '准备好交卷了吗？').fontSize(25).fontWeight(FontWeight.Bold)
      .fontColor(this.ink()).margin({top: 30})
    Text('已答 ' + this.answered() + ' 题，还有 ' + (this.questions.length - this.answered()) + ' 题未答。')
      .fontSize(17).fontColor(this.ink())
    Text(this.confirmationNote())
      .fontSize(16).fontColor(this.sub()).lineHeight(25)
    if (this.submitting) {
      Text('取消审查将按半对处理未判定的作答并完成交卷。').fontColor(this.sub()).fontSize(14)
    } else if (this.answered() < this.questions.length) {
      Button('跳到首道未答题', {type: ButtonType.Normal}).borderRadius(14).constraintSize({minHeight: 44}).clickEffect(this.press()).backgroundColor(this.soft()).fontColor(this.accent()).height(46).onClick(() => {
        this.move(this.questions.findIndex((q: Question, i: number) =>
          objective(q) ? !this.choices[i].length : !this.hasAnswer(i)));
        this.go('quiz');
      })
    }
  }
  @Builder
  Result() {
    Column({space: 9}) {
      Text(this.title).fontSize(16).fontColor(this.sub())
      Text(pointsLabel(this.score, this.gradedTotal))
        .fontSize(42).fontWeight(FontWeight.Bold).fontColor(this.accent())
      Text(this.resultCount())
        .fontColor(this.ink()).fontSize(16)
      if (this.submitted.includes('fallback')) {
        Text('未能判定的简答题按半对计分，已加入错题集。').fontColor(this.sub()).fontSize(14)
      }
      if (this.gradedTotal < this.questions.length) {
        Text('按 ' + this.gradedTotal + ' 道已判定题计分，另有 ' + (this.questions.length - this.gradedTotal) + ' 题待自评')
          .fontColor(this.sub()).fontSize(14)
      }
    }.width('100%').padding(24).backgroundColor(this.soft()).borderRadius(24)
      .transition(this.arrival(0, 16, 260))
    if (this.questions.some((q: Question) => q.type === 'short')) {
      this.Heading('答题卡')
      Flex({wrap: FlexWrap.Wrap}) {
        ForEach(this.submitted, (state: string, i: number) => {
          Text(String(i + 1)).width(38).height(38).margin(3).borderRadius(10)
            .fontSize(15).fontColor(this.sheetInk(i)).textAlign(TextAlign.Center)
            .backgroundColor(this.sheetColor(i)).id('result-cell-' + i)
        }, (state: string, i: number) => String(i) + state)
      }.width('100%')
      this.CardLegend()
    }
    if (this.score === this.questions.length) { this.Heading('全部答对了！') }
    else { this.Heading('错题与自评') }
    ForEach(this.questions, (q: Question, i: number) => {
      if (this.submitted[i] !== 'right') {
        Column({space: 10}) {
          this.FavoriteButton(q)
          if (q.type === 'short') { this.SubmittedVerdict(i) }
          Row({space: 6}) {
            Text((i + 1) + '.').fontSize(18).fontColor(this.ink())
            IllustratedStem({question: q, dark: this.dark, textSize: 18}).layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Top)
          if (objective(q) && this.choices[i].length) {
            Text('我的答案').fontSize(15).fontColor(this.sub())
            ForEach(this.choices[i], (v: number) => { this.AnswerOption(q, String.fromCharCode(65 + v)) })
          } else {
            Text('我的答案  ' + (this.written[i].trim() || (this.inkImages[i] ? '手写' : '未作答'))).fontSize(15).fontColor(this.sub())
            if (this.inkImages[i]) { this.InkPreview(i) }
          }
          Divider().color(this.line())
          this.Reference(q)
          if (reviewable(q) && !q.stemImages?.length) {
            Divider().color(this.line())
            this.ReviewPanel(i)
          }
        }.padding(18).width('100%').backgroundColor(this.card()).alignItems(HorizontalAlign.Start).borderRadius(20)
      }
    })
  }
  @Builder
  Records(recent: boolean = false) {
    if (recent) { this.Heading('最近记录') }
    else { this.SectionHeading('history', '练习记录') }
    if (!this.history.length) { Text('交卷后，练习记录会保存在这里。').fontColor(this.sub()).fontSize(15) }
    else {
      Column({space: recent ? 0 : 10}) {
        ForEach(this.history.slice(0, recent ? 3 : this.cardLimit('history')), (item: Attempt, i: number) => {
          if (recent && i > 0) { Divider().color(this.line()).width('90%') }
          Row({space: 12}) {
            this.icon($r('app.media.ic_clock'), 'sub', 19)
            Column({space: 6}) {
              Text(item.title).fontColor(this.ink()).fontSize(16).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
              Text(item.date).fontSize(13).fontColor(this.sub())
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Column({space: 4}) {
              Text(pointsLabel(item.correct, item.graded ?? item.total)).fontColor(this.accent()).fontWeight(FontWeight.Medium)
              Text(item.correct + ' / ' + item.total + (item.graded === undefined ? ' 客观题' : ' 题'))
                .fontSize(13).fontColor(this.sub())
            }.alignItems(HorizontalAlign.End)
            if (this.wide() && this.recentReviews.has(item.attemptId)) { this.icon($r('app.media.ic_right'), 'sub', 18) }
          }.width('100%').padding(16).backgroundColor(recent ? Color.Transparent : this.card()).borderRadius(20)
            .id((recent ? 'recent-' : 'history-') + i).onClick(() => { this.reopenReview(item); })
        }, (item: Attempt, i: number) => i + JSON.stringify(item))
      }.backgroundColor(recent ? this.card() : Color.Transparent).borderRadius(20).width('100%')
    }
  }
  @Builder
  Profile() {
    this.MemberCard()
    this.Collections()
    this.Records()
  }

  @Builder
  MemberCard() {
    if (!this.account.id) {
      Button(this.token ? '加载账号和题库' : '登录 / 注册').width('100%').height(48)
        .backgroundColor('#007563').fontColor(Color.White)
        .onClick(() => { this.refresh(); })
      if (this.status) { Text(this.status).fontColor(this.sub()).fontSize(14) }
    } else {
      this.SignedMember()
    }
  }

  @Builder
  SignedMember() {
    Column({space: 16}) {
      Row({space: 13}) {
        this.Tile($r('app.media.ic_user'))
        Column({space: 5}) {
          Text(this.account.username).fontSize(21).fontColor(this.ink()).fontWeight(FontWeight.Bold)
            .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
          Text(roleName(this.account.role)).fontSize(14).fontColor(this.accent())
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%')
      Row({space: 10}) {
        Text(programName(this.account, this.schools)).fontSize(15).fontColor(this.ink()).layoutWeight(1)
        this.icon($r('app.media.ic_right'), 'sub', 17)
      }.width('100%').padding(14).backgroundColor(this.neutral()).borderRadius(14).id('change-program')
        .accessibilityGroup(true).onClick(() => { this.checkSession(true); })
      Row({space: 12}) {
        Button('修改密码', {type: ButtonType.Normal}).layoutWeight(1).height(44).borderRadius(14)
          .backgroundColor(this.soft()).fontColor(this.accent()).fontSize(15).id('change-password')
          .onClick(() => { this.gate = 'password'; })
        Button('退出登录', {type: ButtonType.Normal}).layoutWeight(1).height(44).borderRadius(14)
          .backgroundColor(this.neutral()).fontColor(this.ink()).fontSize(15).id('account-logout')
          .onClick(() => { this.endSession(); })
      }.width('100%')
    }.width('100%').padding(18).borderRadius(22).backgroundColor(this.card()).enabled(!this.busy)
  }

  @Builder
  ManagementSetting() {
    if (managesBanks(this.account.role)) {
      this.Heading('管理')
      Row({space: 12}) {
        this.icon($r('app.media.ic_layers'), 'accent', 23)
        Column({space: 5}) {
          Text('管理中心').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.ink())
          Text(this.account.role === 'bank_admin' ? '新增和编辑本校题库' : '账号权限、目录和题库管理').fontSize(14).fontColor(this.sub())
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.icon($r('app.media.ic_right'), 'sub', 18)
      }.width('100%').padding(16).backgroundColor(this.card()).borderRadius(18)
        .id('open-admin').clickEffect(this.press()).enabled(!this.busy).onClick(async () => {
          this.adminVerified = false;
          await this.checkSession();
          if (this.gate === 'active' && this.view === 'settings' && this.adminVerified) this.gate = 'admin';
        })
    }
  }
  @Builder
  Settings() {
    this.ManagementSetting()
    this.PracticeSettings()
    this.AppearanceSettings()
    this.SyncSettings()
  }

  private expandPracticeSetting(instantSwitch: boolean, enabled: boolean): void {
    this.getUIContext().animateTo({
      duration: this.duration(enabled ? 320 : 240),
      curve: curves.cubicBezierCurve(0.25, 0.1, 0.25, 1)
    }, () => {
      if (instantSwitch) this.instant = enabled;
      else this.autoNext = enabled;
    });
  }

  @Builder
  PracticeSettings() {
    this.Heading('刷题')
    Column() {
      Row({space: 12}) {
        Column({space: 6}) {
          Text('即时判题').fontSize(17).fontColor(this.ink()).fontWeight(FontWeight.Medium)
          Text(this.instant ? '选择题判定后锁定答案。' : '刷题时可修改答案，交卷后查看结果。')
            .fontSize(14).lineHeight(21).fontColor(this.sub())
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({type: ToggleType.Switch, isOn: this.instant}).selectedColor('#088374')
          .id('instant').accessibilityText('即时判题').onChange((value: boolean) => {
            this.expandPracticeSetting(true, value);
            this.persist('instant.txt', value ? 'on' : 'off');
          })
      }.padding(16).width('100%').backgroundColor(this.card()).borderRadius(18)
        .onAreaChange((before: Area, after: Area) => {
          // Measure before opening so the selection starts at the saved delay.
          this.delayWidth = Math.max(0, Number(after.width) - 32);
        })
      // Keep the clipping surface mounted so both levels reveal from the top at natural text height.
      Column() {
        if (this.instant) {
          Column({space: 10}) {
            Row({space: 12}) {
              Column({space: 6}) {
                Text('判题后自动翻页').fontSize(17).fontColor(this.ink())
                Text('最后一题停留在当前页，由你手动交卷。').fontSize(14).fontColor(this.sub())
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({type: ToggleType.Switch, isOn: this.autoNext}).selectedColor('#088374')
                .id('autoNext').accessibilityText('判题后自动翻页').onChange((value: boolean) => {
                  this.expandPracticeSetting(false, value);
                  this.persist('autoNext.txt', value ? 'on' : 'off');
                })
            }.width('100%')
            if (this.autoNext) {
              Column({space: 10}) {
                Text('翻页等待时间').fontSize(15).fontColor(this.ink())
                this.SettingChoice(false)
              }.width('100%').alignItems(HorizontalAlign.Start).transition(TransitionEffect.opacity(0.35))
            }
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).transition(TransitionEffect.opacity(0.35))
        }
      }.width('100%').backgroundColor(this.card()).borderRadius(18).clip(true)
        .margin({top: this.instant ? (this.wide() ? 14 : 12) : 0})
    }.width('100%')
    Row({space: 12}) {
      Column({space: 6}) {
        Text('题目评论区').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.ink())
        Text('背题时直接显示，即时判题时作答后显示。').fontSize(14).lineHeight(21).fontColor(this.sub())
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({type: ToggleType.Switch, isOn: this.commentsOn}).selectedColor('#088374')
        .id('comments').accessibilityText('题目评论区').onChange((value: boolean) => {
          this.commentsOn = value;
          this.persist('comments.txt', value ? 'on' : 'off');
        })
    }.padding(16).width('100%').backgroundColor(this.card()).borderRadius(18)

    Row({space: 12}) {
      this.icon($r('app.media.ic_review'), 'accent', 22)
      Column({space: 5}) {
        Text('AI 审查').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.ink())
        Text(this.reviewProfile.model || '使用 DeepSeek 或自定义接口')
          .fontSize(14).lineHeight(21).fontColor(this.sub()).maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      this.icon($r('app.media.ic_right'), 'sub', 18)
    }.width('100%').padding(16).backgroundColor(this.card()).borderRadius(18)
      .clickEffect(this.press(0.985)).id('ai-settings').onClick(() => { this.openReviewSettings(); })

  }

  private applyAppearance(): void {
    this.dark = this.theme === 'system' ? this.appDark : this.theme === 'dark';
    this.systemBars();
  }

  private chooseTheme(value: string, save: boolean = true): void {
    const ctx = AppStorage.get<common.UIAbilityContext>('tiananContext');
    const mode = value === 'dark' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
      value === 'light' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT :
        ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    try {
      if (ctx) ctx.getApplicationContext().setColorMode(mode);
    } catch (_) {
      this.notice = '外观切换失败，请重试。';
      return;
    }
    this.theme = value;
    this.applyAppearance();
    if (save) this.persist('theme.txt', value);
  }

  private readonly themeValues: string[] = ['system', 'light', 'dark'];
  @State delayWidth: number = 0;
  @State themeWidth: number = 0;
  @State draggingChoice: string = '';
  @State choicePosition: number = 0;

  private choiceIndex(theme: boolean): number {
    return theme ? this.themeValues.indexOf(this.theme) : this.delayIndex;
  }

  private choiceStep(theme: boolean): number {
    return Math.max(0, ((theme ? this.themeWidth : this.delayWidth) - 4) /
      (theme ? this.themeValues.length : this.delays.length));
  }

  private choiceOffset(theme: boolean): number {
    return this.draggingChoice === (theme ? 'theme' : 'delay') ? this.choicePosition : this.choiceIndex(theme);
  }

  private selectChoice(theme: boolean, index: number): void {
    this.draggingChoice = '';
    if (this.choiceIndex(theme) === index) return;
    if (theme) {
      this.chooseTheme(this.themeValues[index]);
    } else {
      this.delayIndex = index;
      this.persist('delayMs.txt', String(this.delays[index]));
    }
  }

  @Builder
  SettingChoice(theme: boolean) {
    Stack({alignContent: Alignment.Start}) {
      Row().height(40).width(Math.max(0, this.choiceStep(theme) - 4)).borderRadius(11)
        .backgroundColor(this.soft()).hitTestBehavior(HitTestMode.None)
        .translate({x: 4 + this.choiceStep(theme) * this.choiceOffset(theme)})
        .animation({duration: this.draggingChoice ? 0 : this.duration(180), curve: Curve.EaseOut})
      Row({space: 4}) {
        ForEach(theme ? ['跟随系统', '亮色', '暗色'] : this.delays.map((ms: number) => ms / 1000 + 's'),
          (label: string, index: number) => {
            Button(label, {type: ButtonType.Normal}).layoutWeight(1).height(40).borderRadius(11)
              .padding(0).fontSize(15).labelStyle({maxFontSize: 15, minFontSize: 12, maxLines: 1})
              .fontWeight(Math.round(this.choiceOffset(theme)) === index ? FontWeight.Medium : FontWeight.Regular)
              .backgroundColor(Color.Transparent)
              .fontColor(Math.round(this.choiceOffset(theme)) === index ? this.accent() : this.sub())
              .id(theme ? 'theme-' + this.themeValues[index] : 'delay-' + this.delays[index])
              .attributeModifier(new SelectionAccessibility(theme ? label : this.delays[index] / 1000 + ' 秒',
                this.choiceIndex(theme) === index))
              .onClick(() => { this.selectChoice(theme, index); })
          })
      }.width('100%').padding(4)
    }.width('100%').height(48).id(theme ? 'theme' : 'delayMs').borderRadius(14).backgroundColor(this.neutral())
      .onAreaChange((before: Area, after: Area) => {
        if (theme) this.themeWidth = Number(after.width);
      })
      .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 5})
        .onActionUpdate((event: GestureEvent) => {
          const step = this.choiceStep(theme);
          if (!event.fingerList.length || step <= 0) return;
          const x = event.fingerList[0].localX;
          this.choicePosition = Math.max(0, Math.min((theme ? this.themeValues.length : this.delays.length) - 1,
            (x - 2) / step - 0.5));
          this.draggingChoice = theme ? 'theme' : 'delay';
        })
        .onActionEnd(() => {
          if (this.draggingChoice) this.selectChoice(theme, Math.round(this.choicePosition));
        })
        .onActionCancel(() => { this.draggingChoice = ''; }))
  }

  @Builder
  AppearanceSettings() {
    this.Heading('外观')
    Column({space: 14}) {
      Row({space: 12}) {
        this.icon($r('app.media.ic_moon'), 'ink')
        Text('颜色模式').layoutWeight(1).fontSize(17).fontColor(this.ink())
        if (this.theme === 'system') {
          Text(this.dark ? '当前为暗色' : '当前为亮色').fontSize(14).fontColor(this.sub())
        }
      }.width('100%')
      this.SettingChoice(true)
    }.padding(16).width('100%').backgroundColor(this.card()).borderRadius(20)
    Row({space: 12}) {
      Column({space: 5}) {
        Text('减少动态效果').fontSize(17).fontColor(this.ink())
        Text('减少页面滑动、缩放和按压动效').fontSize(14).lineHeight(21).fontColor(this.sub())
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({type: ToggleType.Switch, isOn: this.reducedMotion}).id('motion').accessibilityText('减少动态效果')
        .selectedColor('#088374').onChange((value: boolean) => {
          this.reducedMotion = value;
          this.persist('motion.txt', value ? 'reduced' : 'full');
        })
    }.padding(16).width('100%').backgroundColor(this.card()).borderRadius(20)
  }

  @Builder
  SyncSettings() {
    this.Heading('题库')
    Row({space: 12}) {
      this.icon($r('app.media.ic_book'), 'accent', 22)
      Column({space: 5}) {
        Text('题库上传').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.ink())
        Text(!this.account.id ? '登录后上传和管理本地题库' :
          '照片、文档转试卷 · 本地 ' + this.personalPapers.length + ' 套').fontSize(14).lineHeight(21).fontColor(this.sub())
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      this.icon($r('app.media.ic_right'), 'sub', 18)
    }.width('100%').padding(16).backgroundColor(this.card()).borderRadius(18).id('paper-upload')
      .clickEffect(this.press()).enabled(!this.busy).onClick(() => {
        if (!this.account.id) { this.refresh(); return; }
        this.notice = '';
        this.go('upload');
      })
    Row({space: 12}) {
      this.icon($r('app.media.ic_sync'), 'ink', 20)
      Column({space: 6}) {
        Text('题库同步').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.ink())
        Text(this.status).fontSize(14).lineHeight(21).fontColor(this.sub())
        Text('管理员可查看最近练习的 5 套云端题库和开始时间。本地题库、作答和成绩不参与同步。')
          .fontSize(13).lineHeight(20).fontColor(this.sub())
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Button(this.busy ? '同步中' : '刷新', {type: ButtonType.Normal})
        .clickEffect(this.press()).id('sync-catalog').height(44).borderRadius(13).backgroundColor(this.soft())
        .fontColor(this.accent()).fontSize(15).enabled(!this.busy).onClick(() => { this.refresh(); })
    }.padding(16).width('100%').backgroundColor(this.card()).borderRadius(18)
  }
  private landscapeLoginSize(): boolean {
    return this.viewportWidth >= 740 && this.viewportWidth > this.viewportHeight;
  }
  private updateBars(): void { this.systemBars(); }
  async systemBars(): Promise<void> {
    const stage = AppStorage.get<window.WindowStage>('mainStage');
    if (!stage) return;
    try {
      const lightSplit = this.gate === 'login' && !this.dark && !this.launching && this.landscapeLoginSize();
      await stage.getMainWindowSync().setWindowSystemBarProperties({
        statusBarContentColor: lightSplit ? '#748994' :
          this.launching || this.loginReveal || this.gate === 'login' ? '#FFFFFF' : this.ink(),
        navigationBarContentColor: this.ink()
      });
    } catch (_) {
      // The window may be unavailable during a stage transition. Keep the page usable.
    }
  }
  @Builder
  MainFeed(page: string, controller: Scroller) {
    Scroll(controller) {
      Column({space: 12}) {
        if (this.notice) { Text(this.notice).fontSize(14).fontColor(this.dark ? '#FFBCAB' : '#A63D22').padding(8) }
        if ((this.nativeBar ? page : this.view) === 'home' || (this.nativeBar ? page : this.view) === 'banks') {
          if (!this.online || this.busy || !this.directory.subjects.length) {
            Row({space: 9}) {
              if (this.busy) { LoadingProgress().color(this.accent()).width(20).height(20) }
              Text(this.loadingId ? (this.imageProgress || '正在打开题库…') : this.status).fontColor(this.sub()).fontSize(14).layoutWeight(1)
              if (!this.busy) {
                Button(this.token ? '刷新' : '登录', {type: ButtonType.Normal}).borderRadius(14).constraintSize({minHeight: 44}).clickEffect(this.press()).fontColor(this.accent()).backgroundColor(this.soft()).height(44).onClick(() => { this.refresh(); })
              }
            }.width('100%')
            if (this.online && !this.busy && !this.directory.subjects.length) {
              Text('请在「我的」核对学校和专业，或联系管理员分配题库权限。')
                .fontColor(this.sub()).fontSize(15).lineHeight(24).width('100%')
            }
          }
          if ((this.nativeBar ? page : this.view) === 'home') { this.Home() }
          else { this.GroupedBanks() }
        } else { this.Profile() }
      }.width('100%').padding({top: this.headerHeight + 8, bottom: 104, left: this.contentInset(), right: this.contentInset()}).alignItems(HorizontalAlign.Start)
    }.height('100%').width('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
      .onDidScroll(() => { this.trackHeader(this.nativeBar ? page : this.view, controller); })
  }
  @Builder
  PageBody() {
    Column() {
      if (this.notice && !this.isMain()) { Text(this.notice).fontSize(14).fontColor(this.dark ? '#FFBCAB' : '#A63D22').padding(8) }
      if (this.isMain()) {
        Stack({alignContent: Alignment.Bottom}) {
          this.MainTabs()
        }.width('100%').layoutWeight(1)
      } else if (this.view === 'quiz') {
        this.QuizStatus()
        this.QuizPager()
        this.Actions()
      } else {
        Scroll(this.scroll) {
          Column({space: 12}) {
            if (this.view === 'confirm' || this.view === 'leave') { this.Confirm() }
            else if (this.view === 'result') { this.Result() }
            else if (this.view === 'settings') { this.Settings() }
          }.width('100%').padding({top: 8, bottom: 22}).alignItems(HorizontalAlign.Start)
            .transition(this.arrival(0, 12, 210))
        }.layoutWeight(1).width('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
        if (this.view !== 'settings') { this.Actions() }
      }
    }.width('100%').layoutWeight(1)
      .padding({left: this.isMain() ? 0 : this.contentInset(), right: this.isMain() ? 0 : this.contentInset()})
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down && this.modeOpen) this.modeOpen = false;
      })
  }
  reviewSheetTransition(): TransitionEffect {
    if (this.reducedMotion) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(
      TransitionEffect.move(TransitionEdge.BOTTOM).animation({duration: 320, curve: Curve.FastOutSlowIn}),
      TransitionEffect.move(TransitionEdge.BOTTOM).animation({duration: 240, curve: Curve.EaseIn}));
  }

  @Builder
  ReviewSheetContent() {
    Column().width('100%').height('100%').backgroundColor('#66000000')
      .transition(this.reducedMotion ? TransitionEffect.IDENTITY :
        TransitionEffect.opacity(0).animation({duration: 240, curve: Curve.EaseOut}))
      .onClick(() => { this.reviewSheet = false; })
    // Move the full-height container so the centered tablet form also starts offscreen.
    Stack({alignContent: this.viewportWidth >= 600 ? Alignment.Center : Alignment.Bottom}) {
      Column() {
        ReviewSettings({
          accountId: this.account.id, dark: this.dark, profile: this.reviewProfile, reviewNow: this.reviewAfterSave >= 0,
          onClose: () => { this.reviewSheet = false; },
          onSaved: (profile: ReviewProfile) => { this.applyReviewProfile(profile); }
        })
      }.width(this.viewportWidth >= 600 ? '90%' : '100%').height('94%')
        .constraintSize({maxWidth: 650, maxHeight: 760})
        .padding({top: 12}).borderRadius(this.viewportWidth >= 600 ? 24 : {topLeft: 24, topRight: 24})
        .backgroundColor(this.bg()).clip(true)
    }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)
      .transition(this.reviewSheetTransition())
  }
  // Window breakpoints are in vp. A tablet in a narrow split uses the phone navigation.
  private leaveTarget: string = 'banks';
  private catalogItemWidth(): string {
    if (this.portraitTablet()) return '48.8%';
    return this.viewportWidth >= 1600 ? '32%' : this.viewportWidth >= 600 ? '49%' : '100%';
  }

  private wide(): boolean { return this.viewportWidth >= 840 && this.viewportHeight >= 400; }
  private portraitTablet(): boolean {
    return this.wide() && this.viewportHeight > this.viewportWidth;
  }

  private compactRail(): boolean { return this.portraitTablet() || this.viewportWidth < 1080; }
  private cardVisible(): boolean { return this.inkPage < 0 && this.wide() && (!this.portraitTablet() || this.cardExpanded); }
  private inPaper(): boolean { return this.view === 'quiz' || this.view === 'result' || this.confirming(); }
  private confirming(): boolean { return this.view === 'confirm' || this.view === 'leave'; }

  private railSelect(page: string): void {
    if (!this.finishInk()) return;
    if (this.view === 'quiz' && this.mode === 'practice') {
      this.leaveTarget = page;
      this.go('leave');
    } else if (page === 'banks') this.openDirectory();
    else this.go(page);
  }

  private railSelected(page: string): boolean {
    return this.view === page || (page === 'banks' && this.inPaper());
  }

  @Builder
  RailIcon(page: string, pic: Resource, size: number) {
    Image(pic).width(size).height(size).draggable(false)
      .colorFilter(iconFilter(this.railSelected(page) ? this.accent() : this.ink()))
  }

  @Builder
  RailItem(page: string, label: string, pic: Resource) {
    Row({space: 14}) {
      if (this.portraitTablet()) {
        Column({space: 7}) {
          this.RailIcon(page, pic, 26)
          Text(label).fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor(this.railSelected(page) ? this.accent() : this.ink())
        }
      } else {
        this.RailIcon(page, pic, 23)
        if (!this.compactRail()) {
          Text(label).fontSize(18).fontWeight(FontWeight.Medium)
            .fontColor(this.railSelected(page) ? this.accent() : this.ink())
        }
      }
    }.width('100%').height(this.portraitTablet() ? 88 : 54).borderRadius(16)
      .justifyContent(this.compactRail() ? FlexAlign.Center : FlexAlign.Start)
      .padding({left: this.compactRail() ? 0 : 21})
      .attributeModifier(this.tabletSurface(true, true, this.railSelected(page)))
      .accessibilityGroup(true).accessibilityText(label).id('rail-' + page)
      .clickEffect(this.press()).onClick(() => { this.railSelect(page); })
  }

  @Builder
  Rail() {
    Column({space: this.portraitTablet() ? 18 : 12}) {
      Row({space: 12}) {
        Image($r('app.media.entry_icon')).width(40).height(40)
        if (!this.compactRail()) {
          Text('题岸').fontSize(26).fontWeight(FontWeight.Bold).fontColor(this.ink())
        }
      }.width('100%').justifyContent(this.compactRail() ? FlexAlign.Center : FlexAlign.Start)
        .padding({left: this.compactRail() ? 0 : 16}).margin({bottom: this.portraitTablet() ? 48 : 30})
      this.RailItem('home', '首页', $r('app.media.ic_home'))
      this.RailItem('banks', '题库', $r('app.media.ic_book'))
      this.RailItem('me', '我的', $r('app.media.ic_user'))
      Blank()
      this.RailItem('settings', '设置', $r('app.media.ic_settings'))
    }.width(this.portraitTablet() ? 112 : this.compactRail() ? 84 : 206).height('100%')
      .padding({top: 30, bottom: 24, left: this.compactRail() ? 10 : 20, right: this.compactRail() ? 10 : 20})
      .backgroundColor(this.dark ? '#BA182526' : '#ACFFFFFF')
      .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, {colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT})
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  WideMode(key: string, label: string) {
    Button(label, {type: ButtonType.Normal}).height(44).width(74).fontSize(16).borderRadius(12)
      .fontColor(this.mode === key ? this.accent() : this.ink())
      .fontWeight(this.mode === key ? FontWeight.Bold : FontWeight.Medium)
      .attributeModifier(this.tabletSurface(true, true, this.mode === key))
      .onClick(() => { this.selectMode(key); })
  }

  @Builder
  WideHeader() {
    Row({space: 14}) {
      if (!this.isMain() || (this.view === 'banks' && this.activeSubject)) {
        this.Tool('page-back', '返回', $r('app.media.ic_back'), () => { this.onBackPress(); })
      }
      Column({space: 4}) {
        Text(this.view === 'banks' ? '题库' : this.view === 'me' ? '我的' : this.view === 'settings' ? '设置' :
          this.view === 'result' ? '练习复盘' : this.quizSubject)
          .fontSize(26).fontWeight(FontWeight.Bold).fontColor(this.ink()).maxLines(1)
          .textOverflow({overflow: TextOverflow.Ellipsis})
        if (this.inPaper()) {
          Text(this.title).fontSize(14).fontColor(this.sub()).maxLines(1)
            .textOverflow({overflow: TextOverflow.Ellipsis}).id('tablet-quiz-title')
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.view === 'banks') {
        Row({space: 8}) { this.SearchInput() }
          .width('58%').padding({left: 14, right: 6}).borderRadius(16)
          .attributeModifier(this.tabletSurface(false))
        this.Tool('refresh', '刷新题库', $r('app.media.ic_sync'), () => { this.refresh(); })
      } else if (this.view === 'quiz' || this.confirming()) {
        Row() {
          this.WideMode('practice', '刷题')
          this.WideMode('recite', '背题')
        }.padding(4).borderRadius(16).attributeModifier(this.tabletSurface(false))
        Button(this.mode === 'practice' ? '交卷' : '完成背题', {type: ButtonType.Normal})
          .height(46).fontSize(16).fontColor(this.accent()).borderRadius(14)
          .attributeModifier(this.tabletSurface(true, true))
          .onClick(() => { this.nextOrSubmit(true); })
      } else if (this.view === 'result') {
        Button('再练一次', {type: ButtonType.Normal}).fontColor(this.accent())
          .attributeModifier(this.tabletSurface(true, true))
          .height(46).borderRadius(14).onClick(() => {
            const item = this.directory.snapshot.banks.find((b: BankSummary) => b.code === this.currentCode);
            if (item) this.start(item);
            else this.go('banks');
          })
        Button('返回题库', {type: ButtonType.Normal}).backgroundColor(this.ink()).fontColor(this.bg())
          .height(46).borderRadius(14).onClick(() => { this.go('banks'); })
      }
    }.width('100%').height(60)
  }

  @Builder
  WideFeed() {
    Scroll(this.scroll) {
      Column({space: 18}) {
        if (this.view === 'home' || this.view === 'banks') {
          if (!this.online || this.busy || !this.directory.subjects.length) {
            Row({space: 12}) {
              if (this.busy) { LoadingProgress().width(22).height(22).color(this.accent()) }
              Text(this.loadingId ? (this.imageProgress || '正在打开题库…') : this.status).fontSize(15).fontColor(this.sub()).layoutWeight(1)
              if (!this.busy) {
                Button(this.token ? '刷新' : '登录').backgroundColor(this.soft()).fontColor(this.accent()).onClick(() => { this.refresh(); })
              }
            }.width('100%')
            if (this.online && !this.busy && !this.directory.subjects.length) {
              Text('请在「我的」核对学校和专业，或联系管理员分配题库权限。')
                .fontColor(this.sub()).fontSize(16).lineHeight(24).width('100%')
            }
          }
          if (this.view === 'home') { this.Home() }
          else { this.GroupedBanks() }
        } else if (this.view === 'settings') {
          Row({space: 22}) {
            Column({space: 14}) {
              this.PracticeSettings()
              this.SyncSettings()
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Column({space: 14}) {
              this.ManagementSetting()
              this.AppearanceSettings()
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(VerticalAlign.Top)
        } else {
          Row({space: 24}) {
            Column({space: 16}) {
              Column({space: 12}) {
                this.Tile($r('app.media.ic_user'))
                Text('本机练习').fontColor(this.ink()).fontSize(24).fontWeight(FontWeight.Bold)
                Text('共 ' + this.history.length + ' 次练习记录').fontColor(this.sub()).fontSize(16)
              }.width('100%').padding(26).backgroundColor(this.soft()).borderRadius(22).alignItems(HorizontalAlign.Start)
              this.MemberCard()
            }.width('39%')
            Column({space: 14}) {
              this.Collections()
              this.Records()
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(VerticalAlign.Top)
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({bottom: 24})
    }.width('100%').layoutWeight(1).align(Alignment.TopStart).scrollBar(BarState.Auto)
  }

  private wrongAt(i: number): boolean {
    return objective(this.questions[i]) ? !correct(this.choices[i], this.questions[i].answer) : this.submitted[i] === 'wrong';
  }

  private resultCount(): string {
    return '答对 ' + this.score + ' / ' + this.questions.length + ' 题';
  }

  private halfAt(i: number): boolean {
    if (this.view === 'result') return credit(this.submitted[i]) === 0.5;
    return this.questions[i].type === 'short' && this.reviews[i].result?.verdict === '部分正确';
  }

  private sheetWrong(i: number): boolean {
    if (this.view === 'result') return this.wrongAt(i);
    return (this.instant || this.questions[i].type === 'short') && this.questionState(i) === 'wrong';
  }

  private sheetInk(i: number): string {
    if (this.halfAt(i)) return this.reviewTone('部分正确');
    if (this.sheetWrong(i)) return this.red();
    return this.cursor === i ? this.accent() : this.ink();
  }

  private sheetColor(i: number): string {
    if (this.halfAt(i)) return this.unansweredBg();
    if (this.sheetWrong(i)) return this.optionBg('wrong');
    if (this.view === 'result' && this.submitted[i] === 'self') return this.neutral();
    if (this.view === 'result' || (objective(this.questions[i]) ? this.choices[i].length > 0 :
      this.hasAnswer(i))) return this.soft();
    return this.neutral();
  }

  @Builder
  CardLegend() {
    Text('绿色 正确　黄色 半对　红色 错误' + (this.submitted.includes('self') ? '　灰色 自评' : ''))
      .fontSize(13).fontColor(this.sub())
  }

  @Builder
  SubmittedVerdict(page: number) {
    Text(this.submitted[page] === 'fallback' ? '未能判定 · 计 0.5 题，已加入错题集' :
      this.submitted[page] === 'partial' ? '部分正确 · 计 0.5 题' :
      this.submitted[page] === 'self' ? '无可用标准答案 · 待自评' :
      this.submitted[page] === 'right' ? '回答正确' : this.hasAnswer(page) ? '回答错误' : '未作答 · 计错')
      .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.sheetInk(page))
      .backgroundColor(this.sheetColor(page)).borderRadius(10).padding(8)
  }

  @Builder
  CardNumbers() {
    Grid(this.cardScroll) {
      ForEach(this.questions, (q: Question, i: number) => {
        GridItem() {
          Button((i + 1).toString(), {type: ButtonType.Normal}).width('100%').height(44).padding(0)
            .borderRadius(12).fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor(this.sheetInk(i))
            .backgroundColor(this.sheetColor(i))
            .border({width: this.cursor === i ? 2 : 0, color: this.sheetWrong(i) ? this.red() : this.accent(), radius: 12})
            .id('jump-' + i).accessibilityText('第' + (i + 1) + '题')
            .onClick(() => {
              if (this.portraitTablet()) this.cardExpanded = false;
              this.move(i);
            })
        }
      }, (q: Question, i: number) => i + '-' + q.id)
    }.columnsTemplate(this.portraitTablet() ? 'repeat(10, 1fr)' : this.compactRail() ? '1fr 1fr 1fr 1fr' : '1fr 1fr 1fr 1fr 1fr')
      .columnsGap(8).rowsGap(10).width('100%').layoutWeight(1).scrollBar(BarState.Auto)
      .onSizeChange(() => { this.cardScroll.scrollToIndex(this.cursor, false, ScrollAlign.AUTO); })
    if (this.view === 'result') {
      this.CardLegend()
    }
  }

  @Builder
  PortraitProgress() {
    Column({space: 12}) {
      Row({space: 12}) {
        Text(this.view === 'result' ? scoreLabel(this.score, this.questions.length, this.gradedTotal) :
          (this.mode === 'practice' ? '已答 ' + this.answered() : '当前 ' + (this.cursor + 1)) + ' / ' + this.questions.length)
          .fontSize(18).fontColor(this.sub()).layoutWeight(1)
        Button(this.cardExpanded ? '收起答题卡  ↑' : '展开答题卡  ↓', {type: ButtonType.Normal})
          .id('portrait-card-toggle').fontSize(18).fontColor(this.accent()).height(46)
          .backgroundColor(Color.Transparent).onClick(() => {
            this.getUIContext().getFocusController().clearFocus();
            if (this.finishInk()) this.cardExpanded = !this.cardExpanded;
          })
      }.width('100%')
      Progress({value: this.view === 'result' ? this.score : this.mode === 'practice' ?
        this.answered() : this.cursor + 1, total: this.view === 'result' ? Math.max(1, this.gradedTotal) :
        this.questions.length, type: ProgressType.Linear})
        .width('100%').color(this.accent()).backgroundColor(this.neutral()).style({strokeWidth: 7})
      if (this.cardExpanded) {
        Column({space: 12}) { this.CardNumbers() }
          .width('100%').height(Math.min(4, Math.ceil(this.questions.length / 10)) * 54 + 32)
      }
    }.width('100%').padding({left: 24, right: 24, top: 12, bottom: 20})
      .borderRadius(24).attributeModifier(this.tabletSurface(false))
  }

  @Builder
  AnswerCard() {
    Column({space: 16}) {
      Row() {
        Text(this.view === 'result' ? '答题结果' : '答题卡').fontSize(19).fontWeight(FontWeight.Bold)
          .fontColor(this.ink()).layoutWeight(1)
        Text(this.view === 'result' ? this.resultCount() : this.mode === 'practice' ?
          '已答 ' + this.answered() : '第 ' + (this.cursor + 1)).fontSize(14).fontColor(this.sub())
      }.width('100%')
      Progress({value: this.view === 'result' ? this.score : this.mode === 'practice' ?
        this.answered() : this.cursor + 1, total: this.view === 'result' ? Math.max(1, this.gradedTotal) : this.questions.length, type: ProgressType.Linear})
        .width('100%').color(this.accent()).backgroundColor(this.neutral()).style({strokeWidth: 6})
      this.CardNumbers()
    }.layoutWeight(1).width('100%').padding(this.compactRail() ? 14 : 22)
      .borderRadius(24).attributeModifier(this.tabletSurface(false))
  }

  @Builder
  PaperSummary() {
    Column({space: 10}) {
      if (this.view === 'result') {
        Text('本次得分').fontColor(this.accent()).fontSize(16)
        Text(pointsLabel(this.score, this.gradedTotal)).fontSize(36)
          .fontWeight(FontWeight.Bold).fontColor(this.accent())
        Text(this.resultCount()).fontColor(this.sub()).fontSize(15)
        if (this.submitted.includes('fallback')) {
          Text('未能判定的简答题按半对计入错题集').fontColor(this.sub()).fontSize(13)
        }
        if (this.gradedTotal < this.questions.length) {
          Text('另有 ' + (this.questions.length - this.gradedTotal) + ' 题待自评').fontColor(this.sub()).fontSize(13)
        }
      } else if (this.mode === 'recite' && objective(this.questions[this.cursor])) {
        Scroll() {
          Column({space: 8}) { this.Reference(this.questions[this.cursor]) }
            .width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').constraintSize({maxHeight: 146})
      } else {
        Text(this.quizSubject).fontSize(15).fontColor(this.accent()).maxLines(1)
        Text(this.mode === 'practice' ? '刷题模式' : '背题模式').fontSize(20)
          .fontWeight(FontWeight.Bold).fontColor(this.ink())
        Text(this.mode === 'recite' ? '对照参考答案学习' : this.instant ? '即时判题已开启' : '交卷前可修改答案')
          .fontSize(15).fontColor(this.sub())
      }
    }.width('100%').padding(20).alignItems(HorizontalAlign.Start).backgroundColor(this.soft()).borderRadius(22)
  }

  @Builder
  ReviewQuestion(q: Question, page: number) {
    if (!objective(q)) { this.SubmittedVerdict(page) }
    this.QuestionStem(q)
    if (objective(q)) {
      ForEach(q.options, (option: string, i: number) => { this.Option(q, option, i, page) })
    }
    Text('我的答案  ' + ((objective(q) ? this.choices[page].map((v: number) =>
      String.fromCharCode(65 + v)).join('、') : this.written[page].trim()) || (this.inkImages[page] ? '手写' : '未作答')))
      .fontSize(16).fontColor(this.sub())
    if (this.inkImages[page]) { this.InkPreview(page) }
    this.Reference(q)
    if (reviewable(q) && !q.stemImages?.length) { this.ReviewPanel(page) }
  }

  @Builder
  PaperActions() {
    Row() {
      Button('上一题', {type: ButtonType.Normal}).height(this.portraitTablet() ? 64 : 48).constraintSize({minWidth: this.portraitTablet() ? 184 : 0}).borderRadius(14).backgroundColor(this.neutral())
        .fontColor(this.ink()).enabled(this.cursor > 0).opacity(this.cursor > 0 ? 1 : 0.5)
        .onClick(() => { if (this.finishInk()) this.move(this.cursor - 1); })
      Blank()
      if (this.inkPage >= 0 && !this.questions[this.cursor].stemImages?.length) {
        Button('AI 审查', {type: ButtonType.Normal}).fontColor(this.accent()).backgroundColor(this.soft())
          .height(44).borderRadius(14).id('ink-review')
          .enabled(this.inkCount > 0 || !!this.written[this.cursor].trim())
          .onClick(() => { if (this.finishInk()) this.reviewAnswer(this.cursor); })
        Text('以图片发送手写答案').fontSize(14).fontColor(this.sub()).margin({left: 12})
        Blank()
      }
      if (this.view === 'result' && this.score < this.gradedTotal) {
        Button('下一道错题').backgroundColor(Color.Transparent).fontColor(this.accent())
          .onClick(() => {
            for (let k = 1; k <= this.questions.length; k++) {
              const i = (this.cursor + k) % this.questions.length;
              if (this.wrongAt(i) || this.halfAt(i)) { this.move(i); break; }
            }
          })
        Blank()
      }
      Button(this.cursor + 1 < this.questions.length ? '下一题  →' : this.view === 'result' ? '返回题库' :
        this.mode === 'practice' ? '交卷' : '完成背题', {type: ButtonType.Normal})
        .height(this.portraitTablet() ? 64 : 48).constraintSize({minWidth: this.portraitTablet() ? 184 : 0}).borderRadius(14).backgroundColor(this.ink()).fontColor(this.bg())
        .onClick(() => {
          if (this.view === 'quiz') this.nextOrSubmit(this.cursor + 1 >= this.questions.length);
          else if (this.cursor + 1 < this.questions.length) this.move(this.cursor + 1);
          else this.go('banks');
        })
    }.width('100%').padding({top: this.inkFull ? 0 : 14})
  }

  @Builder
  PaperBody() {
    Row() {
      Column({space: this.inkPage >= 0 ? 6 : this.portraitTablet() ? 22 : 10}) {
        Row() {
          Text(this.questionType()).fontSize(15).fontColor(this.accent()).backgroundColor(this.soft())
            .padding({left: 12, right: 12, top: 7, bottom: 7}).borderRadius(10).id('tablet-quiz-type')
          if (this.questions[this.cursor].type === 'short') {
            Row() { this.FavoriteButton(this.questions[this.cursor], true) }.margin({left: 10})
          }
          Blank()
          if (this.inkPage >= 0) { this.InkActions() }
          Text('第 ' + (this.cursor + 1) + ' / ' + this.questions.length + ' 题')
            .fontSize(15).fontColor(this.sub()).id('tablet-quiz-count')
        }.width('100%')
        if (this.inkPage >= 0) { this.InkToolbar() }
        Stack() {
          Column() { this.QuizPager() }
            .width('100%').height('100%').enabled(this.inkPage < 0).opacity(this.inkExpanded ? 0 : 1)
            .accessibilityLevel(this.inkPage >= 0 ? 'no-hide-descendants' : 'auto')
          if (this.inkPage >= 0) { this.InkWorkspace(this.inkPage) }
        }.width('100%').layoutWeight(1)
        Divider().color(this.line())
        this.PaperActions()
      }.height('100%').layoutWeight(1)
        .padding(this.inkFull ? 8 : this.portraitTablet() ? 38 : this.compactRail() ? 16 : 26)
        .backgroundColor(this.card()).borderRadius(this.inkFull ? 0 : 24)
    }.width('100%').height('100%')
      .padding({right: this.portraitTablet() || this.inkExpanded ? 0 : this.answerPanelSpan()})
  }

  private answerPanelSpan(): number {
    return this.compactRail() ? 232 + 14 : 300 + 22;
  }

  @Builder
  WidePaper() {
    Stack({alignContent: Alignment.TopEnd}) {
      this.PaperBody()
      // Keep the grid mounted at its final width so the buttons and progress bar
      // retain their colors and scroll offset through both directions of travel.
      if (!this.portraitTablet()) {
        Column({space: 18}) {
          this.AnswerCard()
          if (this.viewportHeight >= 630) { this.PaperSummary() }
        }.width(this.compactRail() ? 232 : 300).height('100%')
          .translate({x: this.inkExpanded ? this.answerPanelSpan() : 0})
          .opacity(this.inkExpanded ? 0 : 1)
          .enabled(this.inkPage < 0)
          .hitTestBehavior(this.inkPage < 0 ? HitTestMode.Default : HitTestMode.None)
          .accessibilityLevel(this.inkPage < 0 ? 'auto' : 'no-hide-descendants')
      }
    }.width('100%').layoutWeight(1)
  }

  @Builder
  Tablet() {
    Stack() {
      Row() {
        if (!this.inkFull && (!this.portraitTablet() || !this.inPaper())) { this.Rail() }
        Column({space: 18}) {
          if (this.notice) { Text(this.notice).fontSize(15).fontColor(this.red()) }
          if (!this.inkFull && this.view !== 'home') { this.WideHeader() }
          if (this.inPaper()) {
            if (this.portraitTablet() && !this.inkFull) { this.PortraitProgress() }
            this.WidePaper()
          }
          else { this.WideFeed() }
        }.height('100%').layoutWeight(1).padding(this.inkFull ? 0 : {top: this.portraitTablet() ? 32 : 24, bottom: this.portraitTablet() ? 26 : 16,
          left: this.portraitTablet() ? 34 : this.compactRail() ? 18 : 36,
          right: this.portraitTablet() ? 34 : this.compactRail() ? 18 : 36})
      }.width('100%').height('100%').enabled(!this.confirming())
        .accessibilityLevel(this.confirming() ? 'no-hide-descendants' : 'auto')
      if (this.confirming()) {
        Scroll() {
          Column({space: 18}) {
            this.Confirm()
            this.Actions()
          }.padding(28).width('94%').constraintSize({maxWidth: 510}).backgroundColor(this.card()).borderRadius(26)
        }.width('100%').height('100%').align(Alignment.Center).backgroundColor('#55122B25')
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      }
    }.width('100%').height('100%')
  }

  @Builder
  AccountFlow() {
    if (this.gate === 'admin' && managesBanks(this.account.role) && this.adminVerified) {
      AdminPanel({dark: this.dark, token: this.token, selfId: this.account.id, actorRole: this.account.role,
        setBack: (fn: () => void) => { this.adminBack = fn; },
        onClose: () => { this.closeAdmin(); },
        onExpired: (message: string) => { this.endSession(message); }})
    } else if (this.gate === 'guest') {
      Column({space: 16}) {
        Text('访客').fontSize(24).fontColor(this.ink()).fontWeight(FontWeight.Bold)
        Text('当前账号暂无使用权限，请联系管理员授权。').fontSize(16).fontColor(this.sub())
        Button('重新检查权限').onClick(() => { this.restoreSession(this.token); })
        Button('退出登录').backgroundColor(this.neutral()).fontColor(this.ink()).onClick(() => { this.endSession(); })
      }.width('100%').height('100%').padding(28).justifyContent(FlexAlign.Center)
    } else if (this.gate === 'password') {
      AccountPanel({dark: this.dark, token: this.token,
        onExit: (message: string) => { if (message) this.endSession(message); else this.gate = 'active'; }})
    } else if (this.gate === 'program') {
      ProgramPanel({dark: this.dark, token: this.token, user: this.account, schools: this.schools,
        onSelect: (user: Account) => { this.enterProgram(user); },
        onReload: () => { this.restoreSession(this.token); },
        onExit: (message: string) => {
          if (message || !hasProgram(this.account, this.schools)) this.endSession(message);
          else this.gate = 'active';
        }})
    } else if (this.launching) {
      Column().width('100%').height('100%').backgroundColor('#007B71')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    } else {
      Column({space: 16}) {
        Image($r('app.media.entry_icon')).width(56).height(56)
        LoadingProgress().color(this.accent()).width(32).height(32)
      }.width('100%').height('100%').padding(28).justifyContent(FlexAlign.Center)
    }
  }

  build() {
    Stack() {
      Column().width('100%').height('100%').backgroundColor(this.bg())
        .radialGradient({center: ['85%', '0%'], radius: '85%', colors: [
          [this.dark ? '#1B3735' : '#DDF5EF', 0], [this.bg(), 0.85]]})
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      WithTheme({theme: interfaceTheme(this.dark), colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT}) {
        Stack() {
          Column() {
            if (this.gate !== 'active') {
              if (this.gate !== 'login') { this.AccountFlow() }
            } else if (this.view === 'upload') {
              PaperUpload({dark: this.dark, profile: this.reviewProfile, papers: this.personalPapers,
                accountId: this.account.id, library: this.library(), notice: this.notice,
                onClose: () => { this.onBackPress(); },
                onConfigure: () => { this.openReviewSettings(); },
                onChanged: (id: string, item?: BankSummary) => { this.paperChanged(id, item); },
                onPractice: (paper: BankSummary) => { this.start(paper); }})
            } else if (this.wide()) {
              this.Tablet()
            } else if (this.nativeBar) {
              Navigation() {
                Column() { this.PageBody() }.width('100%').height('100%')
              }.mode(NavigationMode.Stack).width('100%').height('100%')
                .title({builder: this.Header(), height: this.headerHeight}, {
                  backgroundColor: Color.Transparent, barStyle: this.isMain() ? BarStyle.STACK : BarStyle.STANDARD
                })
                .titleMode(NavigationTitleMode.Mini).hideBackButton(true).hideToolBar(true)
                .backgroundColor(Color.Transparent)
            } else if (this.isMain()) {
              Stack({alignContent: Alignment.Top}) {
                Column() { this.PageBody() }.width('100%').height('100%')
                this.Header()
              }.width('100%').height('100%')
            } else {
              this.Header()
              this.PageBody()
            }
          }.width('100%').height('100%')
            .padding({bottom: this.isMain() || this.gate === 'login' ? 0 : 12})
            .enabled(!this.loadingId && !this.reviewSheet && !this.launching && !this.loginReveal)
            .accessibilityLevel(this.reviewSheet || this.launching || this.loginReveal ? 'no-hide-descendants' : 'auto')
          if (this.gate === 'active' && this.reviewSheet) { this.ReviewSheetContent() }
          if (this.gate === 'login' || this.loginReveal) {
            AccountPanel({dark: this.dark, hint: this.accountHint, launch: this.launching,
              foreground: this.foregroundPage, reducedMotion: this.reducedMotion, leaving: this.loginReveal,
              setBack: (fn: () => boolean) => { this.loginBack = fn; },
              onBrowse: () => {
                this.status = '登录后可获取题库';
                this.loginReveal = !this.reducedMotion;
                this.gate = 'active';
              },
              onLaunchEnd: () => { this.launching = false; this.loginReveal = false; },
              onSuccess: (token: string) => this.restoreSession(token, true)})
          }
          if (this.gate === 'active' && this.launching) {
            AccountPanel({home: true, launch: true, dark: this.dark, reducedMotion: this.reducedMotion,
              onLaunchEnd: () => { this.launching = false; }})
          }
        }.width('100%').height('100%')
      }
    }.width('100%').height('100%')
      .onAreaChange((oldArea: Area, area: Area) => {
        const wasSplit = this.landscapeLoginSize();
        this.viewportWidth = Number(area.width);
        this.viewportHeight = Number(area.height);
        if (this.gate === 'login' && wasSplit !== this.landscapeLoginSize()) this.systemBars();
        if (!this.wide() && this.inkPage >= 0) {
          this.inkPanel = '';
          this.finishInk();
        }
        if (!this.portraitTablet() && this.cardExpanded) this.cardExpanded = false;
      })
  }
}
