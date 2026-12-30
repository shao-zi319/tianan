import { MAX_ASSETS } from '../domain/Integrity';
import { ARCHIVE_LIMIT } from '../domain/Archive';
import { Question } from '../model/Quiz';
import { Workspace } from '../services/Workspace';
import { RemoteConnection } from '../services/BankGateway';
import { bankOrigin, bankServer, noServer, readServerFile, sameServer, TEST_ORIGIN } from '../domain/BankServer';
import { RemoteCourse, RemoteInfo, RemoteLabel, RemoteSchool, RemoteSummary, RemotePreview,
  matchesBank, saveRemoteBank, hasProgram } from '../domain/RemoteBank';
import { Goal, newGoal, Space, current, Topic } from '../domain/Types';
import { GoalImport, nameGoalImport, pickRemote, placement } from '../domain/RemoteGoal';
import { practiceSpace } from '../domain/LocalCatalog';
import { requireThat, brief, messageOf } from '../domain/Common';
import { selectFiles, loadBytes, decode } from '../services/Files';
import { TopicPicker } from './BankImport';
import { DropChoice } from './DropChoice';
import { GuideLink, ServerGuide } from './ServerGuide';
import { Action, Choice, Field, Hint, ItemRow, Metric, LineText, SectionTitle, SwitchRow,
  panel, ink, accent, pale, dim, Icon } from './Controls';

@Component
export struct RemoteBanks {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @Prop planning: boolean = false;
  seedGoal: () => Goal = () => newGoal();
  seedTopics: () => Topic[] = () => [];
  bindPicker: (back: () => boolean, dirty: () => boolean) => void = () => {};
  @State private marked: string[] = [];
  @State private goalTitle: string = '';
  @State private goalPage: number = 0;
  private staging: GoalImport | undefined = undefined;
  @State private stage: string = 'server';
  @State private warning: string = '';
  @State private status: string = '';
  @State private address: string = '';
  @State private allowLocal: boolean = false;
  @State private ca: string = '';
  @State private pin: string = '';
  @State private username: string = '';
  @State private pass: string = '';
  @State private intent: string = '登录';
  @State private account: RemoteInfo | undefined = undefined;
  @State private schools: RemoteSchool[] = [];
  @State private schoolAt: number = 0;
  @State private majorAt: number = 0;
  @State private courses: RemoteCourse[] = [];
  @State private courseAt: number = 0;
  @State private query: string = '';
  @State private start: number = 0;
  @State private preview: RemotePreview | undefined = undefined;
  @State private topics: string[] = [];
  private priorPage: string = 'server';
  private connection: RemoteConnection | undefined = undefined;
  private topic: string = '';

  aboutToAppear(): void {
    this.topic = this.ws.router.id;
    this.loadServer();
    this.connection = this.ws.bankConnection;
    if (this.connection?.signedIn()) this.displayAccount();
    else this.stage = this.ws.bankServer.origin ? 'login' : 'server';
    if (this.planning) {
      this.bindPicker(() => this.goBack(), () => this.dirty());
    } else {
      this.ws.backHandler = () => this.goBack();
      this.ws.hasEdits = () => this.dirty();
    }
  }

  aboutToDisappear(): void { this.pass = ''; }

  private show(stage: string): void {
    this.warning = '';
    this.status = '';
    this.stage = stage;
    this.ws.jump();
  }

  private dirty(): boolean {
    if (this.marked.length || this.staging) return true;
    const saved = this.ws.bankServer;
    return (['server', 'trust'].includes(this.stage) || (this.stage === 'guide' && this.priorPage === 'server')) &&
      (this.address !== saved.origin ||
      this.ca.trim() !== saved.ca.trim() || this.pin.trim() !== saved.pin);
  }

  private goBack(): boolean {
    if (this.stage === 'goal') {
      this.staging = undefined;
      this.show(this.planning ? 'papers' : 'preview');
      return true;
    }
    if (this.stage === 'guide') { this.show(this.priorPage); return true; }
    if (this.stage === 'trust') { this.show('server'); return true; }
    if (this.stage === 'server' && this.ws.bankServer.origin) {
      const close = (): void => {
        this.loadServer();
        this.show(this.connection?.signedIn() ? 'account' : 'login');
      };
      if (this.dirty()) this.ws.confirmLeave(close);
      else close();
      return true;
    }
    if (this.stage === 'topics') { this.show('preview'); return true; }
    if (this.stage === 'preview') { this.preview = undefined; this.show('papers'); return true; }
    if (this.stage === 'account' && this.courses.length) { this.show('papers'); return true; }
    if (this.stage === 'program') { this.show('account'); return true; }
    return false;
  }

  private guide(): void {
    this.priorPage = this.stage;
    this.pass = '';
    this.show('guide');
  }

  private loadServer(): void {
    const s = this.ws.bankServer;
    this.address = s.origin;
    this.ca = s.ca;
    this.pin = s.pin;
    this.allowLocal = s.origin.startsWith('http://');
    this.pass = '';
  }

  private editServer(): void { this.loadServer(); this.show('server'); }

  private editAddress(text: string): void {
    if (text !== this.address) { this.ca = ''; this.pin = ''; this.allowLocal = false; }
    this.address = text;
    this.warning = '';
    this.status = '';
  }

  private target(text: string, local: boolean): string {
    if (!text.trim()) return '只填 IP 时默认使用 HTTPS 和 8766 端口。也可以填写完整网址。';
    try { return '将连接  ' + bankOrigin(text, local); }
    catch (e) { return messageOf(e as Error); }
  }

  private async importConnection(): Promise<void> {
    this.warning = '';
    try {
      const files = await selectFiles('题岸连接|.json');
      if (!files.length) return;
      const config = readServerFile(decode(await loadBytes(files[0].uri, 32768)));
      this.editAddress(config.origin);
      this.ca = config.ca;
      this.pin = config.pin;
      this.show('server');
      this.status = config.pin ? '请核对地址和公钥指纹，再测试并保存。' : '请核对地址，再测试并保存。';
    } catch (e) { this.warning = messageOf(e as Error); }
  }

  private async readIssuer(): Promise<void> {
    try {
      const files = await selectFiles('公开签发证书|.pem,.crt,.cer');
      if (!files.length) return;
      const text = decode(await loadBytes(files[0].uri, 16384)).trim();
      requireThat(text.startsWith('-----BEGIN CERTIFICATE-----') && !text.includes('PRIVATE KEY'),
        '请选择 PEM 格式的公开签发证书，不要选择私钥。');
      this.ca = text;
      this.pin = '';
      this.warning = '';
    } catch (e) { this.warning = messageOf(e as Error); }
  }

  private async perform(client: RemoteConnection, label: string, job: () => Promise<void>): Promise<boolean> {
    if (this.ws.working) return false;
    this.warning = '';
    this.status = '';
    this.ws.canPause = false;
    this.ws.canCancel = true;
    this.ws.working = label;
    client.begin();
    this.ws.interrupt = () => client.cancel();
    try {
      await job();
      return true;
    } catch (e) {
      if (client === this.connection) {
        if (!client.signedIn()) {
          this.clearAccount();
          this.show('login');
        } else if (!client.courses.length) {
          this.marked = [];
          this.staging = undefined;
          this.preview = undefined;
          this.courses = [];
          this.account = client.info;
          this.schools = client.info?.schools || [];
          this.show('account');
        }
      }
      this.warning = messageOf(e as Error);
      this.ws.jump();
      return false;
    } finally {
      this.ws.interrupt = () => {};
      this.ws.canCancel = false;
      this.ws.working = '';
    }
  }

  private clearAccount(): void {
    this.marked = [];
    this.staging = undefined;
    this.ws.bankConnection?.clear();
    this.ws.bankConnection = undefined;
    this.connection = undefined;
    this.username = '';
    this.pass = '';
    this.intent = '登录';
    this.account = undefined;
    this.preview = undefined;
    this.courses = [];
    this.schools = [];
    this.start = 0;
    this.query = '';
    this.courseAt = 0;
    this.schoolAt = 0;
    this.majorAt = 0;
  }

  private async saveServer(test: boolean): Promise<void> {
    try {
      const config = bankServer(this.address, this.allowLocal, this.ca, this.pin);
      const changed = !sameServer(config, this.ws.bankServer);
      if (test) {
        const c = new RemoteConnection(config);
        if (!await this.perform(c, '正在检查移动接口', async () => { await c.check(); })) return;
      }
      this.ws.writeBankServer(config);
      if (changed) this.clearAccount();
      this.loadServer();
      this.show(this.connection?.signedIn() ? 'account' : 'login');
      this.status = test ? '移动接口可用，连接已保存。' : '连接已保存在本机。';
    } catch (e) { this.warning = messageOf(e as Error); }
  }

  private remove(): void {
    this.getUIContext().showAlertDialog({title: '移除远端题库连接？',
      message: '清除本机的地址、证书与登录状态。已导入的试卷和练习记录会保留。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '移除', action: () => {
        try {
          this.ws.writeBankServer(noServer());
          this.clearAccount();
          this.loadServer();
          this.show('server');
          this.status = '已移除连接。';
        } catch (e) { this.warning = messageOf(e as Error); }
      }}
    });
  }

  private displayAccount(): void {
    const client = this.connection;
    if (!client) return;
    const a = client.info;
    this.account = a;
    this.schools = a?.schools || [];
    this.marked = [];
    this.staging = undefined;
    this.courses = client.courses;
    this.selectCourse(0);
    this.pass = '';
    if (a && a.user.role !== 'guest' && this.schools.length && !hasProgram(a)) this.program();
    else this.show(this.courses.length ? 'papers' : 'account');
  }

  private async connect(): Promise<void> {
    if (!this.ws.bankServer.origin) return;
    const client = new RemoteConnection(this.ws.bankServer);
    const secret = this.pass;
    this.pass = '';
    const registering = this.intent === '注册';
    const ok = await this.perform(client, registering ? '正在注册并读取目录' : '正在登录并读取目录',
      async () => { await client.login(this.username, secret, registering); });
    if (client.signedIn()) {
      this.connection = client;
      this.ws.bankConnection = client;
      const message = this.warning;
      this.displayAccount();
      if (!ok) this.warning = message;
    }
  }

  private async refresh(): Promise<void> {
    const client = this.connection;
    if (!client) return;
    if (await this.perform(client, '正在刷新账号与目录', async () => { await client.refresh(); })) {
      this.displayAccount();
      this.status = '目录已刷新。';
    }
  }

  private async signOut(): Promise<void> {
    const client = this.connection;
    if (!client) return;
    const ok = await this.perform(client, '正在退出题库账号', async () => { await client.logout(); });
    this.clearAccount();
    this.show('login');
    this.status = ok ? '已退出远端题库。' : '已清除本机登录状态，未能确认服务器注销。';
  }

  private program(): void {
    this.schoolAt = Math.max(0, this.schools.findIndex((s: RemoteSchool) => s.code === this.account?.user.school));
    this.majorAt = Math.max(0, this.majors().findIndex((m: RemoteLabel) => m.code === this.account?.user.major));
    this.show('program');
  }

  private majors(): RemoteLabel[] { return this.schools[this.schoolAt]?.majors || []; }

  private async chooseProgram(): Promise<void> {
    const client = this.connection;
    const school = this.schools[this.schoolAt];
    const major = this.majors()[this.majorAt];
    if (!client || !school || !major) return;
    if (await this.perform(client, '正在保存专业与读取目录', async () => { await client.select(school.code, major.code); })) {
      this.displayAccount();
    }
  }

  private selectCourse(index: number): void {
    this.courseAt = index;
    this.query = '';
    this.start = 0;
    this.ws.jump();
  }

  private papers(): RemoteSummary[] {
    const rows = this.courses[this.courseAt]?.banks || [];
    return rows.filter((b: RemoteSummary) => matchesBank(b, this.query));
  }

  private markedCode(code: string): boolean {
    return this.marked.some((id: string) => id.endsWith('/' + code));
  }

  private selectedCount(): number {
    let total = 0;
    for (const c of this.courses) {
      for (const b of c.banks) if (this.marked.includes(placement(c, b))) total += b.count;
    }
    return total;
  }

  private togglePapers(items: RemoteSummary[]): void {
    const course = this.courses[this.courseAt];
    const choices = items.filter((it: RemoteSummary) => it.canPractice);
    if (!course || !choices.length) return;
    const all = choices.every((it: RemoteSummary) => this.markedCode(it.code));
    const next = this.marked.filter((id: string) => !choices.some((it: RemoteSummary) => id.endsWith('/' + it.code)));
    if (!all) {
      for (const it of choices) next.push(placement(course, it));
    }
    try {
      if (next.length) pickRemote(this.courses, next);
      this.warning = '';
      this.marked = next;
    } catch (e) { this.warning = messageOf(e as Error); this.ws.jump(); }
  }

  private async previewGoal(ids: string[]): Promise<void> {
    const client = this.connection;
    if (!client || !ids.length) return;
    if (await this.perform(client, '正在准备试卷', async () => {
      const result = await client.previewGoal(this.seedGoal(), this.seedTopics(), ids, (n: number) => {
        this.ws.working = '正在读取试卷 · ' + n + ' / ' + ids.length;
      });
      this.staging = result;
      this.goalTitle = result.space.title;
      this.goalPage = 0;
    })) this.show('goal');
  }

  private async saveGoal(result: GoalImport, ai: boolean): Promise<void> {
    const client = this.connection;
    if (!client || !client.signedIn() || this.ws.working || this.staging !== result) return;
    const created = new Set<string>();
    let saved = false;
    try {
      nameGoalImport(result, this.goalTitle);
      if (!await this.perform(client, '正在核对试卷', async () => {
        await client.confirmGoal(result, (index: number) => {
          this.ws.working = '正在确认权限与版本 · ' + index + ' / ' + result.previews.length;
        });
        const total = result.previews.reduce((n: number, p: RemotePreview) => n + p.images.length, 0);
        let done = 0;
        for (const preview of result.previews) {
          if (!preview.images.length) continue;
          await client.receiveImages(preview, created, (n: number) => {
            this.ws.working = '正在校验题图 · ' + (done + n) + ' / ' + total;
          });
          done += preview.images.length;
        }
      })) return;
      this.marked = [];
      if (!this.ws.create(result.space, '计划')) return;
      saved = true;
      this.staging = undefined;
      if (!result.count) this.ws.go('题库');
      else if (ai) this.ws.go('AI 规划', 'bank');
      else this.ws.go('调整目标', 'paper-local', JSON.stringify(result.papers));
    } catch (e) {
      this.warning = messageOf(e as Error);
      this.ws.jump();
    } finally {
      if (!saved && created.size) {
        try { this.ws.cleanup(created); }
        catch (_) { this.ws.toast('可在本机数据中清理未引用的附件。'); }
      }
    }
  }

  private async openPaper(item: RemoteSummary): Promise<void> {
    const course = this.courses[this.courseAt];
    const client = this.connection;
    if (!client || !course) return;
    if (await this.perform(client, '正在读取并核对试卷', async () => {
      const result = await client.open(this.ws.space, course, item);
      this.preview = result;
      this.topics = this.topic && current(this.ws.space).topics.some((t: Topic) => t.id === this.topic && !t.skipped) ?
        [this.topic] : result.topics;
    })) this.show('preview');
  }

  private async download(preview: RemotePreview, forPlan: boolean = false): Promise<void> {
    const client = this.connection;
    if (!client || !client.signedIn() || !preview.scan.accepted.length) return;
    const created = new Set<string>();
    let saved = false;
    try {
      if (!await this.perform(client, '正在确认试卷版本与权限', async () => {
        await client.confirm(preview);
        if (preview.images.length) {
          this.ws.working = '正在校验题图';
          await client.receiveImages(preview, created, (n: number) => {
            this.ws.working = '正在下载题图 · ' + n + ' / ' + preview.images.length;
          });
        }
      })) return;
      let id = '';
      if (!this.ws.hasSpace()) {
        const space = practiceSpace(preview.summary.title, preview.course.name);
        id = saveRemoteBank(space, preview, [current(space).topics[0].id], true).id;
        if (!this.ws.create(space, '题库')) return;
      } else {
        if (!this.ws.commit((s: Space) => { id = saveRemoteBank(s, preview, forPlan ? [] : this.topics).id; })) return;
        this.ws.go(forPlan ? '计划' : '题库');
      }
      saved = true;
      if (forPlan) this.ws.go('AI 规划', 'paper', id);
      else this.ws.go('题库详情', id);
      this.ws.toast('已保存 ' + preview.scan.accepted.length + ' 题，可离线使用。');
    } catch (e) { this.warning = messageOf(e as Error); }
    finally {
      if (!saved && created.size) {
        try { this.ws.cleanup(created); }
        catch (_) { this.ws.toast('可在本机数据中清理未引用的附件。'); }
      }
    }
  }

  @Builder
  Help() {
    ItemRow({title: '如何搭建题库服务', subtitle: '下载、部署、发布试卷与连接设备', value: '图文教程',
      tag: 'bank-guide', icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.guide()})
    GuideLink({dark: this.dark})
  }

  @Builder
  Server() {
    Column({space: 8}) {
      Row({space: 10}) {
        Icon({src: $r('app.media.ic_remote'), color: accent(this.dark), scaleVp: 24})
        Text('连接自己的题库').fontSize(21).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
      }
      LineText({text: '按需下载试卷。练习、错题和学习记录留在本机，断开连接后也可以继续学习。', dark: this.dark})
    }.width('100%').padding(18).alignItems(HorizontalAlign.Start).backgroundColor(pale(this.dark)).borderRadius(20)
    Field({title: '服务器 IP 或域名', value: this.address, hint: 'IP:端口 或完整的 HTTPS 地址', dark: this.dark,
      max: 300, tag: 'bank-host', edit: (v: string) => this.editAddress(v)})
    LineText({text: this.target(this.address, this.allowLocal), dark: this.dark, tone: 'accent'})
    if (/^http:\/\//i.test(this.address.trim())) {
      SwitchRow({title: '仅在可信本机或内网测试', active: this.allowLocal, dark: this.dark,
        note: 'HTTP 不加密，登录摘要和令牌可能被读取。请使用独立测试账号。', change: (v: boolean) => { this.allowLocal = v; this.warning = ''; }})
      Action({label: '导入 HTTPS 连接文件', kind: 'neutral', tag: 'bank-config', dark: this.dark,
        onTap: () => { this.importConnection(); }})
    } else {
      ItemRow({title: 'HTTPS 证书', value: this.ca ? '专用证书' : '系统信任', subtitle: '使用原版部署脚本时可导入配置',
        tag: 'bank-trust', dark: this.dark, showIcon: false, onTap: () => this.show('trust')})
      if (this.pin) {
        Text('公钥指纹  ' + this.pin).fontSize(13).fontColor(dim(this.dark)).width('100%').wordBreak(WordBreak.BREAK_ALL)
          .copyOption(CopyOptions.LocalDevice)
      }
    }
    Row({space: 10}) {
      Action({label: '仅保存', kind: 'soft', tag: 'bank-save', dark: this.dark, disabled: !this.address.trim(),
        onTap: () => { this.saveServer(false); }}).layoutWeight(1)
      Action({label: '测试并保存', tag: 'bank-check', dark: this.dark, disabled: !this.address.trim(),
        onTap: () => { this.saveServer(true); }}).layoutWeight(1.6)
    }.width('100%')
    LineText({text: this.connection?.signedIn() ? '更换地址或证书后需重新登录。已保存的试卷不受影响。' :
      '测试只访问移动接口的 /healthz，不发送账号和本地文件。', dark: this.dark})
    this.Help()
    if (this.ws.bankServer.origin) {
      Action({label: '移除连接', tag: 'bank-remove', kind: 'danger', dark: this.dark, onTap: () => this.remove()})
    }
  }

  @Builder
  Trust() {
    SectionTitle({title: '验证服务器身份', dark: this.dark})
    LineText({text: '使用系统已信任的证书时，无需设置。原版自签部署请从可信渠道取得连接文件，或选择公开签发证书并填写服务器公钥指纹。', dark: this.dark})
    Action({label: '导入连接文件 · JSON', tag: 'bank-config', dark: this.dark,
      onTap: () => { this.importConnection(); }})
    SectionTitle({title: '手动配置', action: '恢复系统信任', dark: this.dark,
      onAction: () => { this.ca = ''; this.pin = ''; this.show('server'); }})
    ItemRow({title: this.ca ? '已选择签发证书' : '选择 issuer.pem', subtitle: '仅使用公开证书，不要选择任何 .key 文件',
      tag: 'bank-issuer', value: this.ca ? '更换' : '选择', dark: this.dark, showIcon: false, onTap: () => { this.readIssuer(); }})
    Field({title: '服务器公钥指纹 · SHA-256', value: this.pin, hint: 'Base64 编码', tag: 'bank-pin',
      max: 64, dark: this.dark, edit: (v: string) => { this.pin = v; }})
    LineText({text: '更改服务器地址会清空专用证书与指纹，请先在上一页填好地址。', dark: this.dark})
    Action({label: '返回连接设置', kind: 'soft', dark: this.dark, onTap: () => this.show('server')})
  }

  @Builder
  Login() {
    ItemRow({title: '题岸移动接口', subtitle: this.ws.bankServer.origin, value: '更改',
      icon: $r('app.media.ic_remote'), tag: 'bank-edit', dark: this.dark, onTap: () => this.editServer()})
    Choice({options: ['登录', '注册'], dark: this.dark, selected: this.intent,
      select: (v: string) => { this.intent = v; this.pass = ''; this.warning = ''; this.status = ''; }})
    Field({title: '题库账号', value: this.username, hint: '服务器的用户名', max: 32, tag: 'bank-user', dark: this.dark,
      edit: (v: string) => { this.username = v; }})
    Field({title: '密码', value: this.pass, hint: this.intent === '注册' ? '请设置 8 至 128 位密码' : '请输入题库密码',
      max: 128, secret: true, tag: 'bank-password', dark: this.dark, edit: (v: string) => { this.pass = v; }})
    if (this.ws.bankServer.origin.startsWith('http://')) {
      Hint({text: '当前使用明文 HTTP，仅适合可信环境和测试账号。', dark: this.dark, warning: true})
    }
    LineText({text: (this.intent === '注册' ? '将在此服务器创建账号，部分题库需要管理员授权。' : '') +
      '仅向上方地址发送账号和密码摘要，再读取可见课程。密码不保存，登录状态仅在本次运行中有效。', dark: this.dark})
    Action({label: this.intent === '注册' ? '确认注册并读取目录' : '登录并读取目录', tag: 'bank-login',
      disabled: !this.username.trim() || !this.pass, dark: this.dark, onTap: () => { this.connect(); }})
    this.Help()
  }

  @Builder
  Account() {
    ItemRow({title: this.account?.user.username || '题库账号', subtitle: this.ws.bankServer.origin,
      icon: $r('app.media.ic_remote'), value: '设置', tag: 'bank-edit', dark: this.dark, onTap: () => this.editServer()})
    if (this.courses.length) {
      Action({label: '查看课程与试卷', dark: this.dark, tag: 'bank-browse', onTap: () => this.show('papers')})
    } else {
      Hint({text: !this.account ? '未能读取账号信息，可重新刷新目录。' :
        this.account.user.role === 'guest' ? '访客暂无使用权限，请联系管理员。' :
          !this.schools.length ? '没有可选的学校与专业。请管理员在本机后台建立并启用目录。' :
          !hasProgram(this.account) ? '请先选择学校和专业。' :
          '当前专业没有可见试卷。请核对专业、授权和试卷发布状态，再刷新目录。', dark: this.dark})
    }
    if (this.schools.length) {
      ItemRow({title: '学校与专业', subtitle: '按账号的可见范围选择课程', tag: 'bank-program', dark: this.dark,
        showIcon: false, onTap: () => this.program()})
    }
    Action({label: '刷新目录', tag: 'bank-refresh', kind: 'soft', dark: this.dark, onTap: () => { this.refresh(); }})
    this.Help()
    Action({label: '退出题库账号', tag: 'bank-logout', dark: this.dark, kind: 'neutral', onTap: () => { this.signOut(); }})
  }

  @Builder
  Program() {
    SectionTitle({title: '选择学校和专业', dark: this.dark})
    DropChoice({title: '学校', tag: 'bank-school', dark: this.dark, selected: this.schoolAt,
      labels: this.schools.map((s: RemoteSchool) => s.name),
      choose: (i: number) => { this.schoolAt = i; this.majorAt = 0; }})
    DropChoice({title: '专业', tag: 'bank-major', dark: this.dark, selected: this.majorAt,
      labels: this.majors().map((m: RemoteLabel) => m.name), choose: (i: number) => { this.majorAt = i; }})
    Hint({text: '确认后将更新服务器账号的学校和专业，其他客户端也会看到变化。本机已下载的试卷不变。', dark: this.dark})
    Action({label: '确认选择并读取目录', tag: 'bank-select', dark: this.dark, disabled: !this.majors().length,
      onTap: () => { this.chooseProgram(); }})
  }

  @Builder
  GoalPreview(d: GoalImport) {
    SectionTitle({title: '用这些题开始学习', action: '调整选卷', dark: this.dark, onAction: () => { this.goBack(); }})
    Field({title: '目标名称', value: this.goalTitle, hint: '为这次学习起个名字', max: 80, tag: 'bank-goal-title',
      dark: this.dark, edit: (v: string) => { this.goalTitle = v; }})
    Row() {
      Metric({label: '可规划', value: String(d.count), dark: this.dark, colorful: true}).layoutWeight(1)
      Metric({label: '重复跳过', value: String(d.repeated), dark: this.dark}).layoutWeight(1)
      Metric({label: '答案冲突', value: String(d.conflicts), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(14).borderRadius(17).backgroundColor(panel(this.dark))
    if (d.conflicts || d.pending) {
      Hint({text: (d.conflicts ? '同题答案有冲突时，仅保留先选试卷中的版本。' : '') +
        (d.pending ? '另有 ' + d.pending + ' 道 AI 题待核验，暂不用于规划。' : ''), warning: true, dark: this.dark})
    }
    Column({space: 10}) {
      ForEach(d.previews.slice(this.goalPage, this.goalPage + 3), (it: RemotePreview) => {
        Column({space: 4}) {
          LineText({text: it.summary.title + ' · 保存 ' + it.scan.accepted.length + ' 题', tone: 'ink', scaleVp: 16, dark: this.dark})
          LineText({text: it.course.name + ' · ' + it.summary.code + ' · 版本 ' + it.summary.version +
            (it.scan.conflicts.length ? ' · 冲突题号 ' + it.scan.conflicts.slice(0, 12).join('、') : ''), dark: this.dark})
        }.width('100%').alignItems(HorizontalAlign.Start)
      }, (it: RemotePreview) => it.summary.code)
    }.width('100%').padding(16).borderRadius(18).backgroundColor(panel(this.dark))
    if (d.previews.length > 3) {
      Row({space: 10}) {
        Action({label: '上一页', kind: 'neutral', disabled: !this.goalPage, dark: this.dark,
          onTap: () => { this.goalPage -= 3; }}).layoutWeight(1)
        Text((this.goalPage / 3 + 1) + ' / ' + Math.ceil(d.previews.length / 3)).fontColor(dim(this.dark)).fontSize(14)
        Action({label: '下一页', kind: 'soft', disabled: this.goalPage + 3 >= d.previews.length, dark: this.dark,
          onTap: () => { this.goalPage += 3; }}).layoutWeight(1)
      }.width('100%')
    }
    LineText({text: '新建独立草稿，下载前会再次确认权限和版本。' +
      (d.images ? '含 ' + d.images + ' 张题图，共约 ' + Math.max(1, Math.ceil(d.imageBytes / 1024)) + ' KiB。' : '') +
      '请确认有权保存试卷。', dark: this.dark})
    if (d.imageBytes > MAX_ASSETS) {
      Hint({text: d.imageBytes + d.bytes >= ARCHIVE_LIMIT ?
        '资料量可能超出普通备份的 512 MiB 上限，建议分成多个目标。' :
        '题图超过 32 MiB，无法使用加密备份。需要加密时请减少选卷或分成多个目标。', warning: true, dark: this.dark})
    }
    if (d.count) {
      Action({label: '保存草稿，继续 AI 规划', tag: 'bank-goal-ai', dark: this.dark, disabled: !this.goalTitle.trim(),
        onTap: () => { this.saveGoal(d, true); }})
      LineText({text: '下一步可核对发给模型的题干摘要。确认发送前不会调用 AI。', dark: this.dark})
      Action({label: '按试卷在本机排期', kind: 'soft', tag: 'bank-goal-local', dark: this.dark, disabled: !this.goalTitle.trim(),
        onTap: () => { this.saveGoal(d, false); }})
    } else {
      Action({label: '保存草稿，先核验题目', tag: 'bank-goal-verify', dark: this.dark, disabled: !this.goalTitle.trim(),
        onTap: () => { this.saveGoal(d, false); }})
    }
  }

  @Builder
  Papers() {
    SectionTitle({title: this.planning ? '为目标选择试卷' : this.courses[this.courseAt]?.majorName || '选择课程', action: '管理连接', dark: this.dark,
      onAction: () => this.show('account')})
    DropChoice({tag: 'bank-courses', selected: this.courseAt, dark: this.dark,
      labels: this.courses.map((c: RemoteCourse) => c.termName + ' · ' + c.name),
      choose: (i: number) => this.selectCourse(i)})
    if ((this.courses[this.courseAt]?.banks.length || 0) > (this.planning ? 3 : 4)) {
      Field({value: this.query, hint: '搜索本课程的试卷名称或编码', tag: 'bank-search', dark: this.dark,
        edit: (v: string) => { this.query = v; this.start = 0; }})
    }
    LineText({text: this.papers().length ? (this.planning ?
      '可跨课程选择 · 已选 ' + this.marked.length + ' 套，' + this.selectedCount() + ' 题' :
      '共 ' + this.papers().length + ' 套 · 选择试卷查看导入预览') :
      '没有符合条件的试卷，请更换关键词。', dark: this.dark})
    ForEach(this.papers().slice(this.start, this.start + (this.planning ? 3 : 4)), (item: RemoteSummary) => {
      if (item.canPractice) {
        ItemRow({title: item.title, subtitle: item.count + ' 题 · ' + item.code, showIcon: false, arrow: !this.planning,
          value: this.planning ? (this.markedCode(item.code) ? '✓ 已选' : '选择') : '预览',
          tag: 'remote-paper-' + item.code, dark: this.dark, onTap: () => {
            if (this.planning) this.togglePapers([item]);
            else this.openPaper(item);
          }})
      } else {
        Column({space: 6}) {
          Text(item.title).fontSize(17).fontColor(ink(this.dark)).width('100%')
          LineText({text: '暂未开放练习 · 联系管理员申请权限', tone: 'warn', dark: this.dark})
        }.padding(16).width('100%').borderRadius(18).backgroundColor(panel(this.dark))
      }
    }, (b: RemoteSummary) => this.courseAt + '/' + b.code + '/' + b.version + '/' + b.canPractice + '/' + this.markedCode(b.code))
    if (this.papers().length > (this.planning ? 3 : 4)) {
      Row({space: 10}) {
        Action({label: '上一页', kind: 'neutral', disabled: !this.start, dark: this.dark,
          onTap: () => { this.start -= this.planning ? 3 : 4; this.ws.jump(); }}).layoutWeight(1)
        Text((this.start / (this.planning ? 3 : 4) + 1) + ' / ' + Math.ceil(this.papers().length / (this.planning ? 3 : 4))).fontColor(dim(this.dark)).fontSize(14)
        Action({label: '下一页', kind: 'soft', disabled: this.start + (this.planning ? 3 : 4) >= this.papers().length, dark: this.dark,
          onTap: () => { this.start += this.planning ? 3 : 4; this.ws.jump(); }}).layoutWeight(1)
      }.width('100%')
    }
    if (this.planning) {
      if (this.papers().some((b: RemoteSummary) => b.canPractice)) {
        Action({label: this.papers().every((b: RemoteSummary) => !b.canPractice || this.markedCode(b.code)) ?
          '取消选择' + (this.query ? '搜索结果' : '本课程') : '选中' + (this.query ? '所有搜索结果' : '本课程全部试卷'),
          kind: 'soft', tag: 'bank-goal-all', dark: this.dark, onTap: () => this.togglePapers(this.papers())})
      }
      Action({label: this.marked.length ? '核对选卷 · ' + this.marked.length + ' 套' : '选好试卷后继续',
        tag: 'bank-goal-preview', dark: this.dark, disabled: !this.marked.length,
        onTap: () => { this.previewGoal(this.marked); }})
      LineText({text: '一次最多 30 套、2000 题。这里只读取试卷，核对后再保存。', dark: this.dark})
    }
  }

  @Builder
  Preview(d: RemotePreview) {
    SectionTitle({title: d.summary.title, action: '换一套', dark: this.dark, onAction: () => { this.goBack(); }})
    LineText({text: d.course.schoolName + ' · ' + d.course.termName + ' · ' + d.course.name +
      '\n' + d.summary.code + ' · 版本 ' + d.summary.version, dark: this.dark})
    Row() {
      Metric({label: '可导入', value: String(d.scan.accepted.length), dark: this.dark, colorful: true}).layoutWeight(1)
      Metric({label: '重复跳过', value: String(d.scan.repeated.length), dark: this.dark}).layoutWeight(1)
      Metric({label: '答案冲突', value: String(d.scan.conflicts.length), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(14).borderRadius(17).backgroundColor(panel(this.dark))
    if (d.scan.conflicts.length) {
      Hint({text: '第 ' + d.scan.conflicts.slice(0, 15).join('、') + ' 题等存在答案冲突，已跳过。原题和历史成绩不会改写。',
        warning: true, dark: this.dark})
    }
    if (d.scan.similar.length) {
      LineText({text: d.scan.similar.length + ' 题的题干相同、选项不同，将作为独立题目保留。', tone: 'warn', dark: this.dark})
    }
    if (d.scan.accepted.length) {
      Column({space: 8}) {
        LineText({text: '首道新题', tone: 'accent', dark: this.dark})
        LineText({text: brief(d.scan.accepted[0]?.stem || '图片题', 165), tone: 'ink', scaleVp: 17, dark: this.dark})
      }.padding(16).width('100%').borderRadius(18).backgroundColor(panel(this.dark))
      if (this.ws.hasSpace() && current(this.ws.space).topics.some((t: Topic) => !t.skipped)) {
        ItemRow({title: '关联知识点', subtitle: this.topics.length ? current(this.ws.space).topics.filter((t: Topic) =>
          this.topics.includes(t.id)).map((t: Topic) => t.title).join('、') : '暂不关联',
          tag: 'bank-topics', value: '调整', showIcon: false, dark: this.dark, onTap: () => this.show('topics')})
      }
      LineText({text: '保存到「' + (this.ws.hasSpace() ? this.ws.space.title : '本地题库') + '」。' +
        (d.images.length ? '将校验 ' + d.images.length + ' 张题图并下载缺少的图片。' : '') +
        '保存时会向服务器确认权限和版本。请确认有权保留本机副本。后续不会自动同步。', dark: this.dark})
      Action({label: '保存到本机 · ' + d.scan.accepted.length + ' 题', dark: this.dark,
        tag: 'bank-download', onTap: () => { this.download(d); }})
      if (this.ws.hasSpace() && this.ws.space.state !== '已归档' &&
        d.scan.accepted.some((row: Question) => !row.aiOrigin)) {
        ItemRow({title: '导入并用 AI 调整当前计划', subtitle: '先保存新题，跳过整卷关联。预览后按考点逐题分配。',
          tag: 'bank-extend-plan', dark: this.dark, icon: $r('app.media.ic_plan'),
          onTap: () => { this.download(d, true); }})
      }
    } else {
      Hint({text: '本机已有相同题目或存在答案冲突。没有创建重复试卷。', dark: this.dark})
      Action({label: '查看本机题库', dark: this.dark, onTap: () => this.ws.go('题库')})
    }
    Action({label: '用本卷新建学习目标', kind: 'soft', tag: 'bank-new-goal', dark: this.dark,
      onTap: () => { this.previewGoal([placement(d.course, d.summary)]); }})
  }

  build() {
    Column({space: 14}) {
      if (this.warning) { Hint({text: this.warning, dark: this.dark, warning: true}) }
      if (this.status) { LineText({text: this.status, tone: 'accent', dark: this.dark}) }
      if (this.stage === 'guide') {
        ServerGuide({dark: this.dark, wide: this.wide, jump: () => this.ws.jump(), close: () => { this.goBack(); },
          loopback: () => { this.editAddress(TEST_ORIGIN); this.allowLocal = true; this.show('server'); }})
      } else if (this.stage === 'trust') { this.Trust() }
      else if (this.stage === 'server') { this.Server() }
      else if (this.stage === 'login') { this.Login() }
      else if (this.stage === 'program') { this.Program() }
      else if (this.stage === 'goal' && this.staging) { this.GoalPreview(this.staging) }
      else if (this.stage === 'papers') { this.Papers() }
      else if (this.stage === 'topics') {
        SectionTitle({title: '关联知识点', dark: this.dark})
        LineText({text: '选择整套试卷共用的知识点，轻点已选项可取消。', dark: this.dark})
        TopicPicker({options: current(this.ws.space).topics.filter((t: Topic) => !t.skipped), chosen: this.topics,
          dark: this.dark, inline: true, change: (ids: string[]) => { this.topics = ids; }})
        Action({label: '回到取卷预览', dark: this.dark, onTap: () => this.show('preview')})
      } else if (this.stage === 'preview' && this.preview) { this.Preview(this.preview) }
      else { this.Account() }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}
