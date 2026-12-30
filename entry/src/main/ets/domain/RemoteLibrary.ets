import { BankServer, BankProblem, bankURL, bankUserName, CATALOG, HEALTH, IMAGE, LOGIN, LOGOUT, ME,
  OPEN, REGISTER, SELECT } from './BankServer';
import { RemoteUser, RemoteInfo, RemoteCourse, RemoteCatalog, RemoteLabel, RemoteSchool, RemoteSummary,
  RemotePreview, OpenedPaper, checkedUser, checkedInfo, checkedCatalog, hasProgram, previewBank } from './RemoteBank';
import { UserError, requireThat } from './Common';
import { Goal, Topic, Space } from './Types';
import { pickRemote, startGoalImport, stageRemote, finishGoalImport, GoalImport } from './RemoteGoal';
import { StemImage } from '../model/Quiz';

export interface BankTransport {
  request(server: BankServer, path: string, token: string, body: string): Promise<Object>;
}

interface LoginResult { token: string; user: RemoteUser; }
interface OpenResult { bank: OpenedPaper; unchanged?: boolean; }
interface Selected { user: RemoteUser; }

// A session has exactly one immutable destination. Only its public connection settings are persisted.
export class RemoteLibrary {
  private server: BankServer;
  private wire: BankTransport;
  private bearer: string = '';
  private owner: string = '';
  private epoch: number = 0;
  private stagedGoal: string = '';
  info: RemoteInfo | undefined = undefined;
  courses: RemoteCourse[] = [];

  constructor(server: BankServer, wire: BankTransport) {
    this.server = {origin: server.origin, ca: server.ca, pin: server.pin};
    this.wire = wire;
  }

  signedIn(): boolean { return !!this.bearer; }

  clear(): void {
    this.epoch++;
    this.stagedGoal = '';
    this.bearer = '';
    this.owner = '';
    this.info = undefined;
    this.courses = [];
  }

  private async call(path: string, body: string = '{}'): Promise<Object> {
    const epoch = this.epoch;
    const key = [HEALTH, LOGIN, REGISTER].includes(path) ? '' : this.bearer;
    bankURL(this.server, path, key);
    try {
      const result = await this.wire.request(this.server, path, key, body);
      requireThat(epoch === this.epoch && (!key || key === this.bearer), '登录状态已变更，请重试。');
      return result;
    } catch (e) {
      if (epoch === this.epoch && e instanceof BankProblem) {
        if ([2004, 2005, 2006].includes(e.code)) this.clear();
        else if ([3001, 3002, 3003, 3005, 3006, 4001, 4002, 4003, 4004].includes(e.code)) this.courses = [];
      }
      throw e as Error;
    }
  }

  async check(): Promise<void> {
    await this.call(HEALTH);
  }

  async signIn(name: string, digest: string, register: boolean): Promise<void> {
    requireThat(!this.signedIn() && /^[a-f0-9]{64}$/.test(digest), '请检查登录状态和账号。');
    const login = await this.call(register ? REGISTER : LOGIN,
      JSON.stringify({ username: bankUserName(name), passwordHash: digest })) as LoginResult;
    requireThat(typeof login.token === 'string' && /^[a-f0-9]{64}$/.test(login.token) &&
      checkedUser(login.user).username.toLowerCase() === name.trim().toLowerCase(), '题库登录结果不正确。');
    this.owner = login.user.id;
    this.bearer = login.token;
    await this.refresh();
  }

  async refresh(): Promise<void> {
    this.stagedGoal = '';
    this.info = undefined;
    this.courses = [];
    const account = checkedInfo(await this.call(ME) as RemoteInfo, this.owner);
    this.info = account;
    if (account.user.role === 'guest' || !hasProgram(account)) return;
    this.courses = checkedCatalog(await this.call(CATALOG) as RemoteCatalog, account.user);
  }

  async select(school: string, major: string): Promise<void> {
    const info = this.info;
    if (!info || info.user.role === 'guest' || !info.schools.some((s: RemoteSchool) =>
      s.code === school && s.majors.some((m: RemoteLabel) => m.code === major))) throw new UserError('请重新选择学校和专业。');
    this.courses = [];
    const result = await this.call(SELECT, JSON.stringify({ school: school, major: major })) as Selected;
    requireThat(checkedUser(result.user).id === this.owner && result.user.major === major, '专业已变更，请刷新目录。');
    await this.refresh();
  }

  async logout(): Promise<void> {
    try { if (this.bearer) await this.call(LOGOUT); }
    finally { this.clear(); }
  }

  private authorized(course: RemoteCourse, item: RemoteSummary): void {
    const place = this.courses.find((c: RemoteCourse) => c.code === course.code && c.termCode === course.termCode);
    requireThat(!!place && place.banks.some((b: RemoteSummary) => b.canPractice && b.code === item.code &&
      b.id === item.id && b.version === item.version && b.count === item.count && b.title === item.title),
      '当前目录无此试卷的练习权限，请刷新。');
  }

  async open(s: Space, course: RemoteCourse, item: RemoteSummary): Promise<RemotePreview> {
    this.authorized(course, item);
    const result = await this.call(OPEN, JSON.stringify({code: item.code, id: item.id,
      version: item.version, cachedVersion: ''})) as OpenResult;
    requireThat(!result.unchanged && !!result.bank, '没有收到本卷内容，请刷新目录。');
    return previewBank(s, course, item, result.bank);
  }

  async previewGoal(goal: Goal, topics: Topic[], selection: string[], progress: (n: number) => void): Promise<GoalImport> {
    this.stagedGoal = '';
    const picks = pickRemote(this.courses, selection);
    const result = startGoalImport(goal, topics, picks);
    for (const pick of picks) {
      progress(result.previews.length + 1);
      const preview = await this.open(result.space, pick.course, pick.paper);
      stageRemote(result, preview);
    }
    finishGoalImport(result);
    this.stagedGoal = result.space.id;
    return result;
  }

  // Verify the whole selection before downloading images or creating a space.
  // A fresh login (even to the same account) requires a fresh preview.
  async confirmGoal(result: GoalImport, progress: (n: number) => void): Promise<void> {
    requireThat(this.signedIn() && this.stagedGoal === result.space.id && result.previews.length > 0,
      '题库会话或选卷已变化，请重新预览。');
    let index = 0;
    for (const preview of result.previews) {
      requireThat(preview.space === result.space.id, '试卷预览与当前目标不匹配。');
      progress(++index);
      await this.confirm(preview);
    }
    requireThat(this.stagedGoal === result.space.id, '题库目录已刷新，请重新预览。');
  }

  // A preview can stay open while the administrator replaces the paper or withdraws access.
  // Ask the gateway to confirm the cached version without downloading a second copy.
  async confirm(preview: RemotePreview): Promise<void> {
    const b = preview.summary;
    this.authorized(preview.course, b);
    const result = await this.call(OPEN, JSON.stringify({code: b.code, id: b.id,
      version: b.version, cachedVersion: b.version})) as OpenResult;
    requireThat(result.unchanged === true && !result.bank, '试卷已发生变化，请重新打开预览。');
  }

  async image(preview: RemotePreview, image: StemImage): Promise<ArrayBuffer> {
    const b = preview.summary;
    this.authorized(preview.course, b);
    requireThat(preview.images.some((picture: StemImage) => picture.id === image.id && picture.sha256 === image.sha256),
      '题图与所选版本不符。');
    const result = await this.call(IMAGE, JSON.stringify({code: b.code, id: b.id,
      version: b.version, imageId: image.id})) as ArrayBuffer;
    requireThat(result instanceof ArrayBuffer && result.byteLength === image.size, '题图不完整，请重试。');
    return result;
  }
}
