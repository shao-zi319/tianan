import { ManagedUser, newUser, saveUser, deleteUser } from '../services/AdminApi';
import { School, roleName, programName, validateUsername } from '../services/Account';
import { Course } from '../services/BankApi';
import { ApiError, expired, problemText } from '../services/Gateway';
import { scopeLabel } from '../model/Management';
import { AdminColors, AdminHeader, GrantPicker } from './AdminControls';
import { ProgramPicker } from './ProgramPicker';
import { RecentPractice, practiceTime } from '../services/Practice';

@Component
export struct UserEditor {
  @Prop dark: boolean = false;
  token: string = '';
  selfId: string = '';
  actorRole: string = '';
  source: ManagedUser = newUser();
  schools: School[] = [];
  courses: Course[] = [];
  onClose: (saved: boolean) => void = () => {};
  onExpired: (message: string) => void = () => {};
  setBack: (callback: () => void) => void = () => {};
  @State colors: AdminColors = new AdminColors(false);
  @State name: string = '';
  @State password: string = '';
  @State role: string = 'user';
  @State active: boolean = true;
  @State school: string = '';
  @State major: string = '';
  @State visible: string[] = [];
  @State practice: string[] = [];
  @State step: string = '';
  @State grants: string[] = [];
  @State pickedSchool: string = '';
  @State pickedMajor: string = '';
  @State busy: boolean = false;
  @State message: string = '';
  @State confirm: string = '';
  @State deleting: boolean = false;
  private scroll: Scroller = new Scroller();

  aboutToAppear(): void {
    this.colors = new AdminColors(this.dark);
    this.name = this.source.username;
    this.role = this.source.role;
    this.active = this.source.active;
    this.school = this.source.school;
    this.major = this.source.major;
    this.visible = this.source.visible.slice();
    this.practice = this.source.practice.slice();
    this.setBack(() => { this.back(); });
  }

  aboutToDisappear(): void { this.password = ''; }

  private self(): boolean { return this.source.id === this.selfId; }

  private canDelete(): boolean {
    return !!this.source.id && !this.self() && this.source.role !== 'admin' &&
      (this.actorRole === 'admin' || (this.actorRole === 'school_admin' && this.source.role !== 'school_admin'));
  }

  private async removeAccount(): Promise<void> {
    if (!this.deleting || !this.canDelete() || this.busy) return;
    this.busy = true;
    this.message = '';
    try {
      await deleteUser(this.token, this.source);
      this.onClose(true);
    } catch (e) {
      const error = e as Error;
      if (expired(error)) this.onExpired(problemText(error));
      else this.message = problemText(error);
    } finally { this.busy = false; this.deleting = false; }
  }

  private draft(): ManagedUser {
    return {id: this.source.id, username: this.name, school: this.school, major: this.major, role: this.role,
      active: this.active, visible: this.visible, practice: this.practice, revision: this.source.revision};
  }

  private title(): string {
    if (this.step === 'visible') return '题库可见范围';
    if (this.step === 'practice') return '题库练习权限';
    if (this.step === 'program') return '学校与专业';
    return this.source.id ? '编辑用户' : '新增用户';
  }

  private open(step: string): void {
    this.pickedSchool = this.school;
    this.pickedMajor = this.major;
    this.grants = (step === 'visible' ? this.visible : this.practice).slice();
    this.step = step;
    this.confirm = '';
    this.message = '';
    this.scroll.scrollEdge(Edge.Top);
  }

  private back(): void {
    if (this.busy) return;
    if (this.deleting) this.deleting = false;
    else if (this.confirm) this.confirm = '';
    else if (this.step) this.open('');
    else this.onClose(false);
  }

  private async submit(): Promise<void> {
    if (this.busy) return;
    this.message = '';
    if (this.step) {
      if (this.step === 'visible') this.visible = this.grants.slice();
      if (this.step === 'practice') this.practice = this.grants.slice();
      if (this.step === 'program') {
        if (this.pickedSchool && !this.pickedMajor) { this.message = '请选择专业'; return; }
        if (this.major !== this.pickedMajor) {
          if (!this.visible.includes('*')) this.visible = [];
          if (!this.practice.includes('*')) this.practice = [];
        }
        this.school = this.pickedSchool;
        this.major = this.pickedMajor;
      }
      this.open('');
      return;
    }
    try {
      if (!this.major && (this.actorRole === 'school_admin' || this.role === 'bank_admin' || this.role === 'school_admin')) {
        this.message = '请指定学校和专业';
        return;
      }
      validateUsername(this.name.trim());
      if ((!this.source.id || this.password) && (this.password.length < 8 || !this.password.trim())) {
        this.message = '请设置至少 8 位的密码';
        return;
      }
      if (!this.confirm && (this.role !== this.source.role || this.active !== this.source.active ||
        (this.source.id && (this.password || this.name.trim() !== this.source.username)))) {
        this.confirm = this.role !== this.source.role ?
          '确认将账号设为' + roleName(this.role) + '？角色变更后需重新登录。' :
          '修改登录信息、角色或状态会结束该用户的现有登录，确认保存？';
        return;
      }
      this.confirm = '';
      this.busy = true;
      await saveUser(this.token, this.draft(), this.password);
      this.password = '';
      this.onClose(true);
    } catch (e) {
      const error = e as Error;
      if (expired(error) || (error instanceof ApiError && error.code === 3001)) this.onExpired(problemText(error));
      else this.message = problemText(error);
    } finally {
      this.busy = false;
    }
  }

  @Builder
  LinkRow(label: string, value: string, step: string) {
    Row({space: 10}) {
      Column({space: 6}) {
        Text(label).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
        Text(value).fontSize(14).lineHeight(20).fontColor(this.colors.sub)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text('›').fontSize(25).fontColor(this.colors.sub)
    }.width('100%').padding(16).backgroundColor(this.colors.card).borderRadius(17)
      .id('edit-' + step).onClick(() => { this.open(step); })
  }

  @Builder
  Form() {
    if (this.source.id) {
      Column({space: 10}) {
        Text('最近练习的题库').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
        if (this.source.recent && this.source.recent.length) {
          ForEach(this.source.recent, (entry: RecentPractice) => {
            Column({space: 4}) {
              Text(entry.course + ' / ' + entry.title).fontSize(15).lineHeight(22).fontColor(this.colors.ink)
              Text(practiceTime(entry.at) + ' 开始练习').fontSize(13).fontColor(this.colors.sub)
            }.alignItems(HorizontalAlign.Start).width('100%')
          }, (entry: RecentPractice) => entry.bank)
        } else {
          Text(this.source.recent ? '暂无已同步的练习记录' : '当前服务端暂不支持查看练习记录')
            .fontSize(14).fontColor(this.colors.sub)
        }
      }.padding(16).backgroundColor(this.colors.card).borderRadius(19).width('100%').alignItems(HorizontalAlign.Start)
    }
    Column({space: 13}) {
      Text('账号').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors.ink)
      TextInput({text: this.name, placeholder: '请输入账号'}).fontColor(this.colors.ink).height(48).borderRadius(14)
        .placeholderColor(this.colors.sub)
        .backgroundColor(this.colors.field).id('edit-username').maxLength(32).enabled(!this.self())
        .onChange((v: string) => { this.name = v; })
      if (!this.self()) {
        Text(this.source.id ? '重置密码' : '初始密码').fontSize(15).fontColor(this.colors.ink)
        TextInput({text: this.password, placeholder: this.source.id ? '留空表示不修改' : '请设置 8–128 位密码'})
          .placeholderColor(this.colors.sub)
          .type(InputType.Password).enableAutoFill(false).fontColor(this.colors.ink).maxLength(128).height(48).borderRadius(14)
          .passwordIcon({onIconSrc: $r('app.media.ic_reveal'), offIconSrc: $r('app.media.ic_conceal')})
          .backgroundColor(this.colors.field).id('edit-password').onChange((v: string) => { this.password = v; })
      }
      Row({space: 12}) {
        Text('启用账号').fontSize(16).fontColor(this.colors.ink).layoutWeight(1)
        Toggle({type: ToggleType.Switch, isOn: this.active}).selectedColor('#087A69').id('edit-active')
          .enabled(!this.self()).onChange((v: boolean) => { this.active = v; })
      }.width('100%').height(44)
      Text('账号等级 · ' + roleName(this.role)).fontSize(16).fontColor(this.colors.ink)
      if (!this.self()) {
        ForEach(['school_admin', 'bank_admin', 'user', 'guest'], (key: string) => {
          Button(roleName(key), {type: ButtonType.Normal}).height(40).width('100%').borderRadius(12)
            .id('role-' + key).fontSize(15)
            .backgroundColor(this.role === key ? '#007666' : this.colors.field)
            .fontColor(this.role === key ? '#FFFFFF' : this.colors.ink)
            .onClick(() => { this.role = key; })
        })
      }
      if (this.source.created) {
        Text('注册于 ' + this.source.created + ' UTC').fontSize(12).fontColor(this.colors.sub)
      }
    }.padding(16).backgroundColor(this.colors.card).borderRadius(19).width('100%').alignItems(HorizontalAlign.Start)
    this.LinkRow('学校与专业', programName(this.draft(), this.schools), 'program')
    if (this.role === 'user') {
      this.LinkRow('题库可见范围', scopeLabel(this.visible), 'visible')
      this.LinkRow('题库练习权限', scopeLabel(this.practice), 'practice')
      Text('按当前专业授权。更换专业后需重新选择指定的课程和试卷。')
        .fontSize(14).lineHeight(22).fontColor(this.colors.sub)
    } else {
      Text(this.role === 'admin' ? '唯一超级管理员，管理全部学校和账号。' :
        this.role === 'school_admin' ? '可管理本校专业、题库及账号，包括其他校级管理员。' :
          this.role === 'bank_admin' ? '可在本校已有课程下新增和编辑题库，不能管理账号或目录。' : '访客没有题库、答题或管理权限。')
        .fontSize(14).lineHeight(22).fontColor(this.colors.sub)
    }
  }

  build() {
    Column({space: 10}) {
      AdminHeader({title: this.title(), dark: this.dark, onBack: () => { this.back(); }})
      Scroll(this.scroll) {
        Column({space: 12}) {
          if (this.step === 'program') {
            ProgramPicker({dark: this.dark, schools: this.schools, school: $pickedSchool, major: $pickedMajor})
            if (this.actorRole === 'admin' && (this.role === 'user' || this.role === 'guest')) {
              Button('暂不指定学校与专业').width('100%').height(44).fontSize(15)
              .backgroundColor(this.colors.soft).fontColor(this.colors.accent)
              .onClick(() => { this.pickedSchool = ''; this.pickedMajor = ''; })
            }
          } else if (this.step) {
            GrantPicker({dark: this.dark, courses: this.courses.filter((c: Course) =>
              c.majors?.includes(this.major) || c.major === this.major && !!this.major), grants: $grants})
          } else {
            this.Form()
          }
        }.width('100%').padding({bottom: 14}).alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).width('100%').align(Alignment.TopStart).enabled(!this.confirm && !this.busy && !this.deleting)
      if (this.message || this.confirm) {
        Text(this.message || this.confirm).fontSize(14).lineHeight(22).fontColor(this.colors.red).width('100%')
      }
      if (this.deleting) {
        Text('永久删除「' + this.source.username + '」？该账号会退出登录，相关账号数据无法恢复。')
          .fontSize(14).fontColor(this.colors.red)
        Row({space: 8}) {
          Button('取消').enabled(!this.busy).onClick(() => { this.deleting = false; })
          Button('确认删除账号').id('confirm-delete-user').backgroundColor('#B3261E').enabled(!this.busy)
            .onClick(() => { this.removeAccount(); })
        }.width('100%')
      } else {
      Row({space: 10}) {
        if (!this.step && !this.confirm && this.canDelete()) {
          Button('删除账号').id('delete-user').fontColor(this.colors.red).backgroundColor(this.colors.field)
            .enabled(!this.busy).onClick(() => { this.message = ''; this.deleting = true; })
        }
        if (this.confirm) {
          Button('取消').height(48).fontSize(16).backgroundColor(this.colors.field).fontColor(this.colors.ink)
            .onClick(() => { this.confirm = ''; })
        }
        Button(this.busy ? '保存中…' : this.step ? '完成选择' : this.confirm ? '确认保存' : '保存用户',
          {type: ButtonType.Normal}).height(48).borderRadius(15).layoutWeight(1).backgroundColor('#007666')
          .fontColor('#FFFFFF').id('save-user').enabled(!this.busy).onClick(() => { this.submit(); })
      }.width('100%')
      }
    }.height('100%').width('100%')
  }
}
