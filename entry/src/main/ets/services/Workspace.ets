import { recoverJobs } from '../domain/Jobs';
import { ModelBook, modelBook } from '../domain/Model';
import { dateKey, uid, copy, messageOf, requireThat, UserError } from '../domain/Common';
import { Preferences, preferences, Space, SpaceHeader, newSpace, Session, Edition, Note, GoalVersion } from '../domain/Types';
import { StudyRepository } from './StudyRepository';
import { expectedFiles } from '../domain/Integrity';
import { collectOrphans } from './Backup';
import { context } from './Files';
import { exampleSpace } from './Example';
import { createSession, selection, Selection, examEnd, finishExpired } from '../domain/Practice';

export const TABS: string[] = ['学习', '题库', '资料', '我的'];

interface Route {
  page: string;
  id: string;
  detail: string;
}

export function initialRoute(page: string = '学习'): Route {
  return { page: page, id: '', detail: '' };
}

function refreshed(s: Space): Space {
  return { id: s.id, title: s.title, created: s.created, state: s.state, versions: s.versions,
    planId: s.planId, plans: s.plans, activity: s.activity, papers: s.papers, questions: s.questions,
    sessions: s.sessions, favorites: s.favorites, excluded: s.excluded, sources: s.sources, chunks: s.chunks,
    notes: s.notes, jobs: s.jobs, usage: s.usage, chats: s.chats };
}

// One observed container, one writer. Views request a mutation; a failed transaction reloads the committed rows.
@Observed
export class Workspace {
  private repo: StudyRepository = new StudyRepository();
  private stack: Route[] = [];
  private returnDetail: string = '';
  private toastId: number = -1;
  private examTimer: number = -1;
  router: Route = initialRoute();
  tab: string = '学习';
  today: string = dateKey();
  ready: boolean = false;
  error: string = '';
  message: string = '';
  working: string = '';
  models: ModelBook = modelBook();
  canCancel: boolean = false;
  canPause: boolean = false;
  streamText: string = '';
  interrupt: (pause: boolean) => void = () => {};
  spaces: SpaceHeader[] = [];
  prefs: Preferences = preferences();
  space: Space = newSpace();
  backHandler: () => boolean = () => false;
  hasEdits: () => boolean = () => false;
  confirmLeave: (discard: () => void) => void = () => {};
  flush: () => void = () => {};
  resume: () => void = () => {};
  criteria: Selection = selection();
  pendingNote: Note | undefined = undefined;
  pendingVersion: GoalVersion | undefined = undefined;
  tutorAnswer: string = '';
  tutorSession: string = '';
  tutorCitation: string = '';
  tutorQuestion: string = '';
  tutorTopic: string = '';
  tutorMode: string = '';
  jump: () => void = () => {};

  async open(): Promise<void> {
    this.ready = false;
    this.error = '';
    try {
      await this.repo.open(context());
      this.prefs = this.repo.readPrefs();
      try { this.models = this.repo.readModels(); } catch (_) { this.toast('模型配置读取失败，仍可使用本地学习。'); }
      this.spaces = this.repo.list();
      if (this.spaces.length > 0) {
        const id = this.spaces.some((s: SpaceHeader) => s.id === this.prefs.active) ? this.prefs.active : this.spaces[0].id;
        this.space = this.repo.read(id);
        this.prefs.active = id;
        this.recoverJobs();
      }
      this.ready = true;
      this.scheduleExams();
    } catch (e) {
      this.error = e instanceof UserError ? e.message : '无法打开学习数据。请确认存储空间充足后重试，原有记录会保留。';
    }
  }

  private recoverJobs(): void {
    if (recoverJobs(this.space)) this.repo.save(this.space);
  }

  stopExamTimer(): void {
    if (this.examTimer >= 0) clearTimeout(this.examTimer);
    this.examTimer = -1;
  }

  scheduleExams(): void {
    this.stopExamTimer();
    if (!this.ready || !this.hasSpace()) return;
    // The visible test owns the ink pad and its timer. This alarm only handles other sessions.
    const activeId = this.router.page === '答题' ? this.router.id : '';
    let deadline = 0;
    for (const r of this.space.sessions) {
      const end = examEnd(r);
      if (r.id !== activeId && end && (!deadline || deadline > end)) deadline = end;
    }
    if (!deadline) return;
    const now = Date.now();
    if (deadline <= now && !this.working) {
      const ok = this.commit((s: Space) => { finishExpired(s, now, activeId); }, '模拟时间已到，已自动交卷。可在练习记录中复盘。');
      if (ok) { this.scheduleExams(); return; }
    }
    this.examTimer = setTimeout(() => this.scheduleExams(), deadline > now ? Math.min(28800000, deadline - now) : 1500);
  }

  hasSpace(): boolean { return this.spaces.length > 0; }

  toast(message: string): void {
    if (this.toastId >= 0) clearTimeout(this.toastId);
    this.message = message;
    this.toastId = setTimeout(() => { this.message = ''; }, message.length > 28 ? 5200 : 2900);
  }

  fail(e: Error): void { this.toast(messageOf(e)); }

  remember(detail: string): void {
    this.returnDetail = detail;
  }

  private show(route: Route): void {
    this.returnDetail = route.detail;
    this.backHandler = () => false;
    this.hasEdits = () => false;
    this.flush = () => {};
    this.resume = () => {};
    this.today = dateKey();
    this.router = route;
    this.scheduleExams();
    this.jump();
  }

  go(page: string, id: string = '', detail: string = '', replace: boolean = false): void {
    if (this.working) return;
    if (TABS.includes(page)) {
      this.stack = [];
      this.tab = page;
      this.show(initialRoute(page));
      return;
    }
    if (page === '答题') {
      const r = this.space.sessions.find((item: Session) => item.id === id);
      if (r && examEnd(r) && examEnd(r) <= Date.now()) {
        if (!this.commit((s: Space) => { finishExpired(s); }, '模拟时间已到，已自动交卷。')) return;
        page = '学习复盘';
      }
    }
    if (!replace) this.stack.push({page: this.router.page, id: this.router.id, detail: this.returnDetail});
    this.show({ page: page, id: id, detail: detail });
  }

  switchTab(label: string): void {
    if (this.working) return;
    if (this.hasEdits()) this.confirmLeave(() => this.go(label));
    else this.go(label);
  }

  back(): boolean {
    if (this.working) return true;
    if (this.backHandler()) return true;
    if (this.hasEdits()) {
      this.confirmLeave(() => { this.pop(); });
      return true;
    }
    return this.pop();
  }

  pop(): boolean {
    const last = this.stack.pop();
    if (last) { this.show(last); return true; }
    if (this.router.page !== '学习') { this.go('学习'); return true; }
    return false;
  }

  async run(label: string, action: () => Promise<void>): Promise<void> {
    if (this.working) return;
    this.working = label;
    try { await action(); }
    catch (e) { this.fail(e as Error); }
    finally { this.working = ''; }
  }

  async demo(): Promise<void> {
    if (this.working) return;
    this.working = '正在准备本地资料';
    try {
      const s = await exampleSpace();
      this.working = '';
      if (this.create(s)) this.toast('已创建独立的示例空间，可在空间管理中移除。');
    } catch (e) { this.fail(e as Error); }
    finally { this.working = ''; }
  }

  writeModels(next: ModelBook): void {
    try {
      this.repo.writeModels(next);
      this.models = next;
    } catch (_) { throw new UserError('无法保存模型配置或用量，已停止后续请求。'); }
  }

  savePrefs(next: Preferences): boolean {
    try {
      this.repo.writePrefs(next);
      this.prefs = next;
      return true;
    } catch (_) {
      this.toast('偏好未保存，请检查可用空间。');
      return false;
    }
  }

  private clearContext(): void {
    this.pendingNote = undefined;
    this.pendingVersion = undefined;
    this.criteria = selection('综合', this.prefs.dailySize);
    this.tutorAnswer = '';
    this.tutorSession = '';
    this.tutorCitation = '';
    this.tutorQuestion = '';
    this.tutorTopic = '';
    this.tutorMode = '';
  }

  create(s: Space, tab: string = '学习'): boolean {
    try {
      const prefs = copy(this.prefs);
      prefs.active = s.id;
      this.repo.save(s, prefs);
      this.prefs = prefs;
      this.space = s;
      this.spaces = this.repo.list();
      this.clearContext();
      this.go(tab);
      return true;
    } catch (e) { this.fail(e as Error); return false; }
  }

  switchTo(id: string): void {
    try {
      const selected = this.repo.read(id);
      const prefs = copy(this.prefs);
      prefs.active = id;
      if (!this.savePrefs(prefs)) {
        this.repo.read(this.space.id);
        return;
      }
      this.space = selected;
      this.clearContext();
      this.go('学习');
      this.recoverJobs();
    } catch (_) { this.toast('暂时无法打开这个空间，请检查本机数据。'); }
  }

  cleanup(): number {
    const keep = new Set<string>();
    this.spaces.forEach((head: SpaceHeader) => {
      const s = head.id === this.space.id ? this.space : this.repo.read(head.id, false);
      expectedFiles(s).forEach((size: number, digest: string) => { keep.add(digest); });
    });
    return collectOrphans(keep);
  }

  removeSpace(id: string): void {
    try {
      const prefs = copy(this.prefs);
      if (id === prefs.active) prefs.active = this.spaces.find((h: SpaceHeader) => h.id !== id)?.id || '';
      this.repo.remove(id, prefs);
      this.prefs = prefs;
      this.spaces = this.repo.list();
      this.space = prefs.active ? this.repo.read(prefs.active) : newSpace();
      this.clearContext();
      this.go('学习');
      this.recoverJobs();
      try { this.cleanup(); }
      catch (_) { this.toast('已移除空间，可稍后清理未引用附件。'); return; }
      this.toast('已移除学习空间');
    } catch (e) { this.fail(e as Error); }
  }

  commit(change: (s: Space) => void, message: string = ''): boolean {
    try {
      requireThat(this.hasSpace(), '请先创建学习目标。');
      const s = this.space;
      change(s);
      this.repo.save(s);
      this.space = refreshed(s);
      this.spaces = this.repo.list();
      if (message) this.toast(message);
      return true;
    } catch (e) {
      try { if (this.hasSpace()) this.space = this.repo.read(this.prefs.active); } catch (_) {}
      this.fail(e as Error);
      return false;
    }
  }

  checkpoint(r: Session): boolean {
    try {
      this.repo.checkpoint(this.space, r);
      this.space = refreshed(this.space);
      return true;
    } catch (_) {
      this.toast('作答未保存，请检查存储空间并重试。');
      return false;
    }
  }

  compose(collection: string, paper: string = '', topic: string = '', count: number = 0, task: string = ''): void {
    const filter = selection(collection, count || this.prefs.dailySize);
    filter.paper = paper;
    filter.topic = topic;
    this.criteria = filter;
    this.go('组卷', task);
  }

  start(rows: Edition[], title: string, mode: string, task: string = '', minutes: number = 0,
    replace: boolean = false): void {
    let id = '';
    if (this.commit((s: Space) => {
      id = createSession(s, rows, title, mode, this.prefs.instant, task, minutes).id;
    })) this.go('答题', id, '', replace);
  }

  tutor(mode: string, topic: string = '', citation: string = '', question: string = '', thread: string = ''): void {
    if (!question) { this.tutorSession = ''; this.tutorAnswer = ''; }
    this.tutorTopic = topic;
    this.tutorCitation = citation;
    this.tutorQuestion = question;
    this.tutorMode = mode;
    this.go('AI 导师', thread || uid('thread'));
  }
}
