import { syncImages } from '../services/StemMedia';
import { pasteboard } from '@kit.BasicServicesKit';
import { BankSummary, paperTitle } from '../model/Quiz';
import { ManagedUser, newUser, newDraft, library, userPage, readPaper, setApproval, Folder, saveFolder } from '../services/AdminApi';
import { Draft } from '../model/PaperImport';
import { Course } from '../services/BankApi';
import { ApiError, expired, problemText } from '../services/Gateway';
import { School, programName, roleName, managesBanks } from '../services/Account';
import { AdminColors, AdminHeader } from './AdminControls';
import { UserEditor } from './UserEditor';
import { practiceTime } from '../services/Practice';
import { PaperEditor } from './PaperEditor';

function semesterOptions(): SelectOption[] {
  const items: SelectOption[] = [];
  const grades = '一二三四五';
  for (let i = 0; i < grades.length; i++) {
    const grade = '大' + grades.charAt(i);
    items.push({value: grade + ' · 第一学期'});
    items.push({value: grade + ' · 第二学期'});
  }
  items.push({value: '不分学期'});
  return items;
}

@Component
export struct AdminPanel {
  @Prop dark: boolean = false;
  token: string = '';
  selfId: string = '';
  actorRole: string = '';
  @State folders: Folder[] = [];
  @State trash: Folder[] = [];
  @State removing: string = '';
  @State confirmPurge: boolean = false;
  @State purging: string = '';
  @State sourceCourse: string = '';
  @State addingSubject: boolean = false;
  @State newSubject: string = '';
  @State newTerm: string = '';
  @State termTitle: string = '';
  private termOptions: SelectOption[] = semesterOptions();
  @State parent: string = '';
  @State editing: string = '';
  @State label: string = '';
  onClose: () => void = () => {};
  onExpired: (message: string) => void = () => {};
  setBack: (callback: () => void) => void = () => {};
  @State colors: AdminColors = new AdminColors(false);
  @State busy: boolean = false;
  @State page: string = 'users';
  @State message: string = '';
  @State success: string = '';
  @State users: ManagedUser[] = [];
  @State approval: boolean = false;
  @State confirmPolicy: boolean = false;
  @State total: number = 0;
  @State pageIndex: number = 0;
  @State pageSize: number = 30;
  @State query: string = '';
  @State filter: string = '';
  @State courses: Course[] = [];
  @State schools: School[] = [];
  @State subject: string = '';
  @State ready: boolean = false;
  private selection: ManagedUser = newUser();
  private draft: Draft = newDraft();
  private paperCode: string = '';
  private childBack: () => void = () => {};
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    if (this.actorRole === 'bank_admin') this.page = 'courses';
    this.colors = new AdminColors(this.dark);
    this.setBack(() => { this.back(); });
    this.load();
  }

  private back(): void {
    if (this.busy) return;
    if (this.page === 'user' || this.page === 'paper') this.childBack();
    else if (this.page === 'papers' || this.page === 'pick') this.show('courses');
    else if (this.page === 'folders' && this.parent && (this.actorRole === 'admin' || this.parent.includes('-'))) {
      this.navigate(this.parent.split('-').slice(0, -1).join('-'));
    } else this.onClose();
  }

  private show(page: string): void {
    this.message = '';
    this.success = '';
    this.page = page;
    this.confirmPurge = false;
    this.purging = '';
    this.addingSubject = false;
    this.newSubject = '';
    this.newTerm = '';
    this.removing = '';
    this.confirmPolicy = false;
    this.filter = '';
    this.scroller.scrollEdge(Edge.Top);
  }

  private report(error: Error): void {
    if (expired(error) || (error instanceof ApiError && error.code === 3001)) this.onExpired(problemText(error));
    else this.message = problemText(error);
  }

  private async load(page: number = 0, refreshLibrary: boolean = true): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.message = '';
    try {
      if (refreshLibrary) {
        const result = await library(this.token);
        this.courses = result.courses;
        this.schools = result.schools;
        this.folders = result.folders || [];
        this.trash = result.trash || [];
        if (this.actorRole === 'school_admin' && !this.parent) this.parent = this.schools[0]?.code || '';
        this.ready = true;
        if (this.page === 'papers' && !this.current()) this.show('courses');
      }
      if (this.page === 'users') {
        const list = await userPage(this.token, this.query, page);
        this.users = list.users;
        this.total = list.total;
        this.pageSize = list.pageSize;
        this.approval = list.approval;
        this.confirmPolicy = false;
        this.pageIndex = page;
      }
    } catch (e) {
      this.report(e as Error);
    } finally {
      this.busy = false;
    }
  }

  private navigate(code: string): void {
    this.parent = code;
    this.sourceCourse = '';
    this.termTitle = '';
    this.label = '';
    this.editing = '';
    this.show('folders');
  }

  private level(): number { return this.parent ? this.parent.split('-').length : 0; }

  private async commitFolder(): Promise<void> {
    if (this.busy || !this.label.trim()) return;
    this.busy = true;
    try {
      await saveFolder(this.token, this.parent, this.editing, this.label, this.level() === 2 ? this.label : '', this.sourceCourse);
      this.navigate(this.parent);
      this.success = '目录已保存';
    } catch (e) {
      this.report(e as Error);
      return;
    } finally { this.busy = false; }
    await this.load();
  }

  private matches(): Course[] {
    const query = this.label.trim().toLowerCase();
    if (!query || this.editing || this.level() !== 3) return [];
    return this.courses.filter((c: Course) => !this.folders.some((f: Folder) => f.parent === this.parent && f.code === c.code) &&
      (c.name.toLowerCase().includes(query) || c.code.toLowerCase().includes(query) ||
        c.banks.some((b: BankSummary) => (b.title + ' ' + b.code).toLowerCase().includes(query))));
  }

  private locationLabel(c?: Course): string {
    return c?.locations?.join('\n') || '未关联专业';
  }

  private managesSubjects(): boolean {
    return this.actorRole === 'admin' || this.actorRole === 'school_admin';
  }

  private terms(): Folder[] {
    return this.folders.filter((f: Folder) => f.code.startsWith('S') && f.code.split('-').length === 3);
  }

  private termPath(term: Folder): string {
    const major = this.folders.find((f: Folder) => f.code === term.parent);
    const school = this.folders.find((f: Folder) => f.code === major?.parent);
    return [school?.name || '', major?.name || '', term.name].join(' / ');
  }

  private async createSubject(): Promise<void> {
    if (this.busy || !this.managesSubjects() || !this.newSubject.trim() || !this.newTerm) return;
    this.busy = true;
    try {
      this.subject = await saveFolder(this.token, this.newTerm, '', this.newSubject, '');
      this.show('papers');
    } catch (e) {
      this.report(e as Error);
      return;
    } finally { this.busy = false; }
    await this.load();
    const created = this.current();
    if (created && !created.readOnly) await this.editPaper(created);
    else if (!created) this.show('courses');
  }

  private async purge(): Promise<void> {
    if (!this.confirmPurge || this.busy || !this.managesSubjects() || this.current()?.readOnly) return;
    this.busy = true;
    try {
      await saveFolder(this.token, '', this.subject, this.current()?.name || '', '', '', 'trashCourse');
      this.show('courses');
      this.success = '课程已移入回收站';
    } catch (e) {
      this.report(e as Error);
      return;
    } finally { this.busy = false; }
    await this.load();
  }

  private async copyCourse(code: string = ''): Promise<void> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, code || this.subject);
      await pasteboard.getSystemPasteboard().setData(data);
      this.success = code ? '试卷编码已复制' : '课程编码已复制';
    } catch (_) { this.message = '复制失败，请长按编码手动复制'; }
  }

  private async moveFolder(f: Folder, restore: boolean): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const course = f.code.startsWith('C');
      await saveFolder(this.token, f.parent, f.code, f.name, '', '', restore ? (course ? 'restoreCourse' : 'restore') : course ? 'unlink' : 'delete');
      this.navigate(this.parent);
      this.success = restore ? '已恢复目录' : course ? '已解除当前学期的课程关联' : '已移入回收站';
    } catch (e) {
      this.report(e as Error);
      return;
    } finally { this.busy = false; }
    await this.load();
  }

  private async clearTrash(f: Folder): Promise<void> {
    if (this.busy || this.purging !== f.code) return;
    this.busy = true;
    try {
      await saveFolder(this.token, f.parent, f.code, f.name, '', '', 'purgeTrash');
      this.success = '已永久删除';
    } catch (e) {
      this.report(e as Error);
      return;
    } finally { this.busy = false; this.purging = ''; }
    await this.load();
  }

  @Builder
  TermPicker() {
    Select(this.termOptions).value(this.termTitle || '选择年级和学期').id('term-picker')
      .fontColor(this.colors.ink).backgroundColor(this.colors.card).width('100%').height(46)
      .onSelect((index: number) => {
        this.label = index === this.termOptions.length - 1 ? 'TALL' : 'TG' + (Math.floor(index / 2) + 1) + (index % 2 + 1);
        this.termTitle = this.termOptions[index].value.toString();
      })
  }

  @Builder
  Suggestions() {
    if (this.sourceCourse) {
      Text('将关联「' + this.sourceCourse + '」。已有套卷和后续新增试卷均共享，修改会同步到其他专业。')
        .fontSize(14).lineHeight(21).fontColor(this.colors.sub)
      Button('取消关联').fontColor(this.colors.accent).backgroundColor(this.colors.soft)
        .onClick(() => { this.sourceCourse = ''; })
    } else {
      Text(this.matches().length ? '匹配到的题库 · 选中后共享整门课程及后续新增试卷' : '未匹配到题库，可以创建空课程')
        .fontSize(14).lineHeight(21).fontColor(this.colors.sub)
      ForEach(this.matches(), (c: Course) => {
        Row({space: 10}) {
          Column({space: 5}) {
            Text(c.name + ' · ' + c.banks.length + ' 套').fontSize(16).fontColor(this.colors.ink)
            Text(this.locationLabel(c)).fontSize(13).fontColor(this.colors.sub)
            Text(c.code).fontSize(12).fontColor(this.colors.sub)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button('关联').id('link-' + c.code).fontSize(14).backgroundColor(this.colors.soft)
            .fontColor(this.colors.accent).onClick(() => { this.label = c.name; this.sourceCourse = c.code; })
        }.width('100%').padding(14).borderRadius(16).backgroundColor(this.colors.card)
      }, (c: Course) => c.code)
    }
  }

  @Builder
  FolderCard(f: Folder, removed: boolean) {
    Column({space: 8}) {
      Text(f.code.startsWith('C') ? f.name + ' · ' + f.code : f.name).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
      if (removed) {
        Text(f.deletedAt ? '剩余 ' + Math.max(0, Math.ceil((f.deletedAt + 604800 - Date.now() / 1000) / 86400)) + ' 天' :
          '移入回收站后保留 7 天').fontSize(13).fontColor(this.colors.sub)
        if (this.purging === f.code) {
          Text('永久删除「' + f.name + '」及其下级项目？此操作无法撤销。').fontColor(this.colors.red)
          Row({space: 8}) {
            Button('取消').onClick(() => { this.purging = ''; })
            Button('确认永久删除').id('confirm-purge-' + f.code).backgroundColor('#B3261E')
              .onClick(() => { this.clearTrash(f); })
          }
        } else {
          Row({space: 8}) {
            Button('恢复').id('restore-' + f.code).fontColor(this.colors.accent).backgroundColor(this.colors.soft)
              .onClick(() => { this.moveFolder(f, true); })
            Button('立即删除').id('purge-' + f.code).fontColor(this.colors.red).backgroundColor(this.colors.field)
              .onClick(() => { this.purging = f.code; })
          }
        }
      } else if (this.removing === f.code) {
        Text(this.level() === 3 ? '解除当前学期与「' + f.name + '」的关联？课程和试卷仍保留，其他专业不受影响。' :
          '确定将「' + f.name + '」和下级目录、套卷移入回收站？可在此处恢复。')
          .fontSize(14).lineHeight(21).fontColor(this.colors.red)
        Row({space: 8}) {
          Button('取消').fontColor(this.colors.ink).backgroundColor(this.colors.field)
            .onClick(() => { this.removing = ''; })
          Button(this.level() === 3 ? '确认解除' : '确认删除').id('confirm-delete').fontColor('#FFFFFF').backgroundColor('#B3261E')
            .onClick(() => { this.moveFolder(f, false); })
        }
      } else {
        Row({space: 8}) {
          if (this.level() !== 2) {
            Button('改名').fontSize(14).backgroundColor(this.colors.field).fontColor(this.colors.ink)
              .onClick(() => {
                this.removing = ''; this.sourceCourse = ''; this.editing = f.code; this.label = f.name;
                this.scroller.scrollEdge(Edge.Top);
              })
          }
          Button(this.level() === 3 ? '解除关联' : '删除').id('delete-' + f.code).fontSize(14).fontColor(this.colors.red)
            .backgroundColor(this.colors.field).onClick(() => { this.removing = f.code; })
          Blank()
          Button(['专业 ›', '学期 ›', '课程 ›', '题库 ›'][this.level()]).fontSize(14)
            .backgroundColor(this.colors.soft).fontColor(this.colors.accent).onClick(() => {
              if (this.level() === 3) { this.subject = f.code; this.show('papers'); }
              else this.navigate(f.code);
            })
        }.width('100%')
      }
    }.width('100%').padding(14).borderRadius(16).alignItems(HorizontalAlign.Start).backgroundColor(this.colors.card)
  }

  @Builder
  Folders() {
    if (this.level() > (this.actorRole === 'admin' ? 0 : 1)) {
      Button('‹ 返回上一级').fontColor(this.colors.accent).backgroundColor(this.colors.soft)
        .onClick(() => { this.back(); })
    }
    Text(this.folders.find((f: Folder) => f.code === this.parent)?.name || '全部学校')
      .fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
    Text((this.editing ? '重命名' : '新增') + ['学校', '专业', '学期', '课程'][this.level()])
      .fontSize(15).fontColor(this.colors.sub)
    Row({space: 8}) {
      if (this.level() === 2) {
        Column() { this.TermPicker() }.layoutWeight(1)
      } else {
        TextInput({text: this.label, placeholder: this.level() === 3 ? '名称、课程编码或试卷名' : '输入名称'})
          .id('folder-name').layoutWeight(1).fontColor(this.colors.ink).backgroundColor(this.colors.card)
          .placeholderColor(this.colors.sub).maxLength(160).onChange((s: string) => {
            if (s !== this.label) {
              this.label = s; this.sourceCourse = ''; this.removing = '';
            }
          })
      }
      if (this.editing) {
        Button('取消').fontSize(14).backgroundColor(this.colors.field).fontColor(this.colors.ink)
          .onClick(() => { this.navigate(this.parent); })
      }
      Button(this.editing ? '保存' : this.sourceCourse ? '新增并关联' : '新增').id('folder-save').enabled(!!this.label.trim())
        .fontSize(14).backgroundColor('#007666').onClick(() => { this.commitFolder(); })
    }.width('100%')
    if (this.level() === 3 && this.editing) {
      Text('修改课程名称会同步到所有关联专业。').fontSize(14).fontColor(this.colors.red)
    }
    if (this.level() === 3 && !this.editing && this.label.trim()) { this.Suggestions() }
    ForEach(this.folders.filter((f: Folder) => f.parent === this.parent), (f: Folder) => {
      this.FolderCard(f, false)
    }, (f: Folder) => f.code + '/' + f.name)
    if (this.trash.some((f: Folder) => f.parent === this.parent || f.code.startsWith('C') && this.level() <= 1)) {
      Text('回收站').fontSize(16).fontColor(this.colors.sub).margin({top: 12})
      ForEach(this.trash.filter((f: Folder) => f.parent === this.parent || f.code.startsWith('C') && this.level() <= 1), (f: Folder) => {
        this.FolderCard(f, true)
      }, (f: Folder) => 'trash-' + f.code)
    }
  }

  private editUser(user: ManagedUser): void {
    this.selection = user;
    this.show('user');
  }

  private async changePolicy(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.success = '';
    this.message = '';
    try {
      await setApproval(this.token, !this.approval);
      this.approval = !this.approval;
      this.success = '新用户权限已更新，已有账号的权限保持不变';
    } catch (e) {
      this.report(e as Error);
    } finally {
      this.confirmPolicy = false;
      this.busy = false;
    }
  }

  private async editPaper(course: Course, code: string = ''): Promise<void> {
    if (this.busy) return;
    this.subject = course.code;
    this.busy = true;
    this.message = '';
    try {
      this.draft = code ? await readPaper(this.token, code) : newDraft();
      if (code) await syncImages(this.token, this.draft.questions, code, course.code);
      this.paperCode = code;
      this.show('paper');
    } catch (e) {
      this.report(e as Error);
    } finally {
      this.busy = false;
    }
  }

  private leaveEditor(saved: boolean): void {
    const user = this.page === 'user';
    this.childBack = () => {};
    this.show(user ? 'users' : 'papers');
    if (saved) {
      this.success = user ? '用户信息已保存' : this.paperCode ? '题库已更新' : '题库已上传';
      if (user && !this.selection.id) this.query = '';
      this.load(user && this.selection.id ? this.pageIndex : 0);
    }
  }

  private current(): Course | undefined {
    return this.courses.find((course: Course) => course.code === this.subject);
  }

  private paperDeleted(): void {
    const course = this.current();
    if (course) course.banks = course.banks.filter((bank: BankSummary) => bank.code !== this.paperCode);
    this.leaveEditor(false);
    this.success = '试卷已永久删除';
    this.load();
  }

  private title(): string {
    if (this.page === 'papers') return this.current()?.name || '套卷';
    if (this.page === 'pick') return '选择上传课程';
    return '管理中心';
  }

  private visibleCourses(): Course[] {
    const q = this.filter.trim().toLowerCase();
    return this.courses.filter((c: Course) =>
      (this.locationLabel(c) + c.name + c.code).toLowerCase().includes(q) ||
      c.banks.some((b: BankSummary) => (b.code || '').toLowerCase().includes(q)));
  }

  @Builder
  Tab(key: string, label: string) {
    Button(label, {type: ButtonType.Normal}).height(44).layoutWeight(1).borderRadius(13).fontSize(16)
      .fontColor(this.page === key ? '#FFFFFF' : this.colors.sub).id('admin-' + key)
      .backgroundColor(this.page === key ? '#007666' : Color.Transparent)
      .onClick(() => { if (this.page !== key) { this.show(key); this.load(); } })
  }

  @Builder
  Users() {
    if (this.actorRole === 'admin') {
    Column({space: 8}) {
      Row({space: 8}) {
        Text('新用户注册').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors.ink).layoutWeight(1)
        Button(this.approval ? '等待授权' : '开放本专业', {type: ButtonType.Normal})
          .fontSize(14).height(40).borderRadius(12).backgroundColor(this.colors.soft).fontColor(this.colors.accent)
          .id('registration-policy').onClick(() => { this.confirmPolicy = !this.confirmPolicy; })
      }.width('100%')
      if (this.confirmPolicy) {
        Text(this.approval ? '允许以后自行注册的用户查看和练习所选专业的全部题库？' :
          '以后自行注册的用户需先由管理员分配可见范围和练习权限。已有账号不受影响。')
          .fontSize(14).lineHeight(21).fontColor(this.colors.sub)
        Row({space: 10}) {
          Button('取消').height(42).fontSize(14).backgroundColor(this.colors.field).fontColor(this.colors.ink)
            .onClick(() => { this.confirmPolicy = false; })
          Button(this.approval ? '开放本专业' : '改为等待授权').layoutWeight(1).height(42).fontSize(15)
            .backgroundColor('#007666').fontColor('#FFFFFF').id('confirm-policy')
            .onClick(() => { this.changePolicy(); })
        }.width('100%')
      }
    }.padding({left: 15, top: 9, right: 12, bottom: 9}).width('100%').backgroundColor(this.colors.card).borderRadius(16)
    }
    Row({space: 8}) {
      TextInput({placeholder: '搜索账号', text: this.query}).height(46).layoutWeight(1).borderRadius(14)
        .placeholderColor(this.colors.sub)
        .backgroundColor(this.colors.card).fontColor(this.colors.ink).id('user-query').maxLength(32)
        .enterKeyType(EnterKeyType.Search).onChange((v: string) => { this.query = v; })
        .onSubmit(() => { this.load(0, false); })
      Button('搜索', {type: ButtonType.Normal}).height(46).fontSize(15).borderRadius(14)
        .fontColor(this.colors.accent).backgroundColor(this.colors.soft).id('user-search')
        .onClick(() => { this.load(0, false); })
    }.width('100%')
    Row() {
      Text('共 ' + this.total + ' 个账号').fontSize(15).fontColor(this.colors.sub).layoutWeight(1)
      Button('刷新').fontSize(14).height(40).fontColor(this.colors.accent).backgroundColor(Color.Transparent)
        .onClick(() => { this.load(this.pageIndex); })
    }.width('100%')
    ForEach(this.users, (user: ManagedUser) => {
      Row({space: 12}) {
        Text(user.username.substring(0, 1).toUpperCase()).fontSize(19).fontWeight(FontWeight.Bold)
          .textAlign(TextAlign.Center).fontColor(this.colors.accent).backgroundColor(this.colors.soft)
          .width(44).height(44).borderRadius(14)
        Column({space: 6}) {
          Row({space: 6}) {
            Text(user.username).fontColor(this.colors.ink).fontSize(17).fontWeight(FontWeight.Medium)
              .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis}).flexShrink(1)
            Text(!user.active ? '已停用' : roleName(user.role)).fontSize(13)
              .maxLines(1).flexShrink(0)
              .fontColor(!user.active ? this.colors.red : managesBanks(user.role) ? this.colors.accent : this.colors.sub)
          }.width('100%')
          Text(programName(user, this.schools)).fontSize(13).lineHeight(20).fontColor(this.colors.sub)
            .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
        }.alignItems(HorizontalAlign.Start).layoutWeight(11)
        if (user.recent && user.recent.length) {
          Column({space: 6}) {
            Text(user.recent[0].title + ' · ' + user.recent[0].course)
              .fontSize(14).lineHeight(20).fontColor(this.colors.accent).maxLines(1)
              .textOverflow({overflow: TextOverflow.Ellipsis})
            Text('最近练习 ' + practiceTime(user.recent[0].at).slice(5))
              .minFontSize(10).maxFontSize(12).maxLines(1).lineHeight(18).fontColor(this.colors.sub)
              .textOverflow({overflow: TextOverflow.Ellipsis})
          }.alignItems(HorizontalAlign.End).layoutWeight(10)
        } else if (user.recent) {
          Text('暂无练习记录').fontSize(13).fontColor(this.colors.sub).maxLines(1)
        }
        Text('›').fontSize(24).fontColor(this.colors.sub)
      }.width('100%').backgroundColor(this.colors.card).padding(16).borderRadius(18)
        .id('user-' + user.username).onClick(() => { this.editUser(user); })
    }, (u: ManagedUser) => u.id + '-' + u.revision + '-' + JSON.stringify(u.recent || []))
    if (!this.users.length && !this.busy && !this.message) {
      Text('没有匹配的账号').width('100%').textAlign(TextAlign.Center).fontSize(15).fontColor(this.colors.sub)
    }
    if (this.total > this.pageSize || this.pageIndex > 0) {
      Row({space: 12}) {
        Button('上一页').enabled(this.pageIndex > 0).backgroundColor(this.colors.soft).fontColor(this.colors.accent)
          .onClick(() => { this.scroller.scrollEdge(Edge.Top); this.load(this.pageIndex - 1, false); })
        Text((this.pageIndex + 1) + ' / ' + Math.ceil(this.total / this.pageSize)).fontColor(this.colors.ink)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Button('下一页').enabled((this.pageIndex + 1) * this.pageSize < this.total)
          .backgroundColor(this.colors.soft).fontColor(this.colors.accent)
          .onClick(() => { this.scroller.scrollEdge(Edge.Top); this.load(this.pageIndex + 1, false); })
      }.width('100%')
    }
  }

  @Builder
  Courses() {
    if (this.page === 'pick' && this.managesSubjects()) {
      Button(this.addingSubject ? '取消添加' : '＋ 添加科目').id('add-subject').enabled(!this.busy)
        .backgroundColor(this.colors.soft).fontColor(this.colors.accent)
        .onClick(() => { this.addingSubject = !this.addingSubject; })
      if (this.addingSubject) {
        if (this.terms().length) {
          Select(this.terms().map((term: Folder): SelectOption => ({ value: this.termPath(term) })))
            .value(this.newTerm ? this.termPath(this.terms().find((f: Folder) => f.code === this.newTerm)!) : '选择学校、专业和学期')
            .width('100%').id('subject-term').fontColor(this.colors.ink).backgroundColor(this.colors.card)
            .onSelect((index: number) => { this.newTerm = this.terms()[index].code; })
          TextInput({placeholder: '科目名称（编码自动生成）', text: this.newSubject}).id('subject-name')
            .backgroundColor(this.colors.card).fontColor(this.colors.ink).maxLength(80)
            .onChange((value: string) => { this.newSubject = value; })
          Text('创建后即保存科目。如需共享已有科目，请到目录管理关联。').fontSize(13).fontColor(this.colors.sub)
          Button('创建并上传题库').id('create-subject').enabled(!this.busy && !!this.newSubject.trim() && !!this.newTerm)
            .onClick(() => { this.createSubject(); })
        } else {
          Text('请先在目录管理中添加专业和学期').fontColor(this.colors.sub)
        }
      }
    }
    TextInput({placeholder: '搜索课程、专业、课程或试卷编码', text: this.filter}).height(46).width('100%').borderRadius(14)
      .placeholderColor(this.colors.sub)
      .backgroundColor(this.colors.card).fontColor(this.colors.ink).id('course-query').maxLength(100)
      .onChange((s: string) => { this.filter = s; })
    if (!this.visibleCourses().length && !this.busy) {
      Text('没有匹配的课程').width('100%').textAlign(TextAlign.Center).fontSize(15).fontColor(this.colors.sub)
    }
    ForEach(this.visibleCourses(), (course: Course) => {
      Row({space: 10}) {
        Column({space: 5}) {
          Text(course.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
          Text(course.code).fontSize(13).fontColor(this.colors.sub)
          Text(this.locationLabel(course)).fontSize(13).fontColor(this.colors.sub)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text(course.banks.length + ' 套').fontSize(14).fontColor(this.colors.accent)
        Text('›').fontSize(24).fontColor(this.colors.sub)
      }.width('100%').padding(16).backgroundColor(this.colors.card).borderRadius(17)
        .id('course-' + course.code).onClick(() => {
          if (this.page === 'pick' && !course.readOnly) this.editPaper(course);
          else { this.subject = course.code; this.show('papers'); }
        })
    })
  }

  @Builder
  Papers() {
    if (this.current()) {
      Text(this.locationLabel(this.current())).fontSize(15)
        .fontColor(this.colors.sub).margin({top: 8})
      Row({space: 10}) {
        Column({space: 4}) {
          Text('课程编码').fontSize(13).fontColor(this.colors.sub)
          Text(this.subject).fontSize(14).fontColor(this.colors.ink).copyOption(CopyOptions.LocalDevice)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button('复制').id('copy-course').fontSize(14).backgroundColor(this.colors.soft).fontColor(this.colors.accent)
          .onClick(() => { this.copyCourse(); })
      }.width('100%').padding(14).borderRadius(16).backgroundColor(this.colors.card)
      if (this.managesSubjects() && !this.current()?.readOnly) {
        if (this.confirmPurge) {
          Text('将「' + this.current()?.name + '」和试卷移入回收站？所有关联专业暂时不可用，7 天内可恢复。')
            .fontColor(this.colors.red)
          Row({space: 8}) {
            Button('取消').onClick(() => { this.confirmPurge = false; })
            Button('移入回收站').backgroundColor('#B3261E').onClick(() => { this.purge(); })
          }
        } else {
          Button('删除科目').id('delete-subject').fontColor(this.colors.red).backgroundColor(this.colors.field)
            .onClick(() => { this.confirmPurge = true; })
        }
      }
      if (this.current()?.readOnly) {
        Text('跨校共享课程，仅超级管理员可以修改。').fontColor(this.colors.sub).fontSize(14)
      }
      ForEach(this.current()?.banks || [], (b: BankSummary) => {
        Row({space: 10}) {
          Column({space: 6}) {
            Text(paperTitle(b)).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
            Text(b.code || '').fontSize(14).fontColor(this.colors.accent).copyOption(CopyOptions.LocalDevice)
            Text(b.count + ' 题 · ' + (b.sectionType === 'chapter' ? '章节' : b.sectionType === 'assessment' ?
              '测验' : '其他')).fontSize(14).fontColor(this.colors.sub)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Button('复制').id('copy-' + b.code).fontSize(14).fontColor(this.colors.accent)
            .backgroundColor(this.colors.soft).onClick(() => { this.copyCourse(b.code || ''); })
          if (!this.current()?.readOnly) { Text('编辑').fontSize(15).fontColor(this.colors.accent) }
        }.width('100%').padding(16).backgroundColor(this.colors.card).borderRadius(17)
          .id('paper-' + b.id).onClick(() => {
            const c = this.current();
            if (c && !c.readOnly && b.code) this.editPaper(c, b.code);
          })
      }, (b: BankSummary) => b.id + '-' + b.version)
      if (!this.current()?.banks.length) {
        Text('此课程还没有试卷，可在右上角上传。').fontSize(15).fontColor(this.colors.sub)
      }
    }
  }

  build() {
    Column() {
      if (this.page === 'user') {
        UserEditor({dark: this.dark, token: this.token, selfId: this.selfId, actorRole: this.actorRole, source: this.selection,
          schools: this.schools, courses: this.courses, onExpired: this.onExpired,
          setBack: (fn: () => void) => { this.childBack = fn; },
          onClose: (saved: boolean) => { this.leaveEditor(saved); }})
      } else if (this.page === 'paper') {
        PaperEditor({dark: this.dark, token: this.token, parent: this.subject, courseName: this.current()?.name || '',
          code: this.paperCode, source: this.draft, onExpired: this.onExpired,
          onDeleted: () => { this.paperDeleted(); },
          setBack: (fn: () => void) => { this.childBack = fn; },
          onClose: (saved: boolean) => { this.leaveEditor(saved); }})
      } else {
        AdminHeader({title: this.title(), dark: this.dark,
          action: (this.page === 'papers' && this.current()?.readOnly) || this.page === 'folders' || this.page === 'pick' || !this.ready || this.busy ? '' : this.page === 'users' ? '新增用户' : '上传题库',
          onBack: () => { this.back(); }, onAction: () => {
            if (this.page === 'users') this.editUser(newUser());
            else if (this.page === 'courses') this.show('pick');
            else {
              const c = this.current();
              if (c) this.editPaper(c);
            }
          }})
        if (this.actorRole !== 'bank_admin' && (this.page === 'users' || this.page === 'courses' || this.page === 'folders')) {
          Row({space: 4}) {
            this.Tab('users', '用户管理')
            this.Tab('courses', '题库管理')
            if (this.folders.length || this.trash.length || !this.schools.length) { this.Tab('folders', '目录管理') }
          }.padding(4).backgroundColor(this.colors.field).borderRadius(17).width('100%')
            .margin({top: 8, bottom: 4}).enabled(!this.busy)
        }
        if (this.message) {
          Row({space: 12}) {
            Text(this.message).fontSize(14).fontColor(this.colors.red).layoutWeight(1)
            Button('重试').backgroundColor(this.colors.soft).fontColor(this.colors.accent)
              .onClick(() => { this.load(this.pageIndex); })
          }.padding({top: 10}).width('100%')
        } else if (this.success) {
          Text(this.success).fontSize(15).fontColor(this.colors.accent).margin({top: 10}).id('admin-success')
        }
        if (this.busy) { LoadingProgress().width(26).height(26).color(this.colors.accent).margin({top: 8}) }
        Scroll(this.scroller) {
          Column({space: 10}) {
            if (this.ready) {
              if (this.page === 'users') { this.Users() }
              else if (this.page === 'folders') { this.Folders() }
              else if (this.page === 'papers') { this.Papers() }
              else { this.Courses() }
            }
          }.width('100%').padding({top: 12, bottom: 20}).alignItems(HorizontalAlign.Start)
        }.layoutWeight(1).width('100%').align(Alignment.TopStart).enabled(!this.busy)
      }
    }.width('100%').height('100%').constraintSize({maxWidth: 760}).padding({left: 18, right: 18, top: 4, bottom: 8})
  }
}
