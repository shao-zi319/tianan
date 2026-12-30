import { curves } from '@kit.ArkUI';
import { bundleManager } from '@kit.AbilityKit';
import { provider } from '../domain/Model';
import { CollectionHeading, Records } from './PracticeHome';
import { Edition, Paper, TopicEdge } from '../domain/Types';
import { candidates, selection } from '../domain/Practice';
import { subjectTitle } from '../domain/LocalCatalog';
import { Icon, layer, dim, pale, pressEffect } from './Controls';
import { SelectionAccessibility } from '../pages/SelectionAccessibility';
import { context, decode } from '../services/Files';
import { Workspace } from '../services/Workspace';
import { current, Space, SpaceHeader, Topic, newSpace } from '../domain/Types';
import { copy, stamp, uid } from '../domain/Common';
import { expectedFiles } from '../domain/Integrity';
import { BackupPreview, exportBackup, readBackup, readEncryptedBackup, restoreBackup } from '../services/Backup';
import { Action, Choice, Field, Hint, ItemRow, LineText, SectionTitle, SwitchRow, panel, ink, accent } from './Controls';

function releaseName(): string {
  try {
    return '题岸 Offline ' + bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
  } catch (_) { return '题岸 Offline'; }
}

function outline(s: Space): string {
  return current(s).topics.length + ' 个知识点 · ' + s.papers.length + ' 套题库 · ' + s.sources.length + ' 份资料\n' +
    s.sessions.length + ' 次练习 · ' + s.notes.length + ' 篇笔记 · ' + s.chats.length + ' 轮问答';
}

function diskUse(s: Space): string {
  let n = 0;
  expectedFiles(s).forEach((length: number) => { n += length; });
  return n < 1024 ? n + ' B' : n < 1048576 ? Math.ceil(n / 1024) + ' KiB' : (n / 1048576).toFixed(2) + ' MiB';
}

interface MarkGroup {
  name: string;
  rows: Edition[];
}

function marks(s: Space, kind: string): MarkGroup[] {
  const subjects = new Map<string, string>();
  s.papers.forEach((p: Paper) => subjects.set(p.id, subjectTitle(p.chapter, p.name)));
  const groups = new Map<string, MarkGroup>();
  for (const q of candidates(s, selection(kind))) {
    const name = subjects.get(q.paper) || '本地题库';
    let group = groups.get(name);
    if (!group) { group = { name: name, rows: [] }; groups.set(name, group); }
    group.rows.push(q);
  }
  return Array.from(groups.values());
}

@Component
struct SettingChoice {
  @Prop options: string[];
  @Prop group: string = 'dailySize';
  @Prop keys: string[] = [];
  @Prop selected: number;
  @Prop dark: boolean = false;
  @Prop motion: boolean = true;
  @Prop initialWidth: number = 0;
  @State lengthVp: number = 0;
  @State drag: number = -1;
  choose: (index: number) => void = () => {};

  private step(): number { return Math.max(0, (this.lengthVp || this.initialWidth) - 4) / this.options.length; }
  private thumbPosition(): number { return this.drag < 0 ? this.selected : this.drag; }

  build() {
    Stack({alignContent: Alignment.Start}) {
      Row().height(40).width(Math.max(0, this.step() - 4)).borderRadius(11)
        .backgroundColor(pale(this.dark)).hitTestBehavior(HitTestMode.None)
        .translate({x: 4 + this.step() * this.thumbPosition()})
        .animation({duration: this.drag >= 0 || !this.motion ? 0 : 180, curve: Curve.EaseOut})
      Row({space: 4}) {
        ForEach(this.options, (label: string, index: number) => {
          Button(label, {type: ButtonType.Normal}).layoutWeight(1).height(40).borderRadius(11)
            .padding(0).fontSize(15).labelStyle({maxFontSize: 15, minFontSize: 12, maxLines: 1})
            .fontWeight(Math.round(this.thumbPosition()) === index ? FontWeight.Medium : FontWeight.Regular)
            .backgroundColor(Color.Transparent).fontColor(Math.round(this.thumbPosition()) === index ? accent(this.dark) : dim(this.dark))
            .id((this.group === 'delayMs' ? 'delay' : this.group) + '-' + (this.keys[index] || index))
            .attributeModifier(new SelectionAccessibility(this.group === 'delayMs' ? label.replace('s', ' 秒') : label,
              this.selected === index))
            .onClick(() => this.choose(index))
        }, (label: string) => label)
      }.width('100%').padding(4)
    }.width('100%').height(48).id(this.group).borderRadius(14).backgroundColor(layer(this.dark))
      .onAreaChange((a: Area, b: Area) => { this.lengthVp = Number(b.width); })
      .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 5})
        .onActionUpdate((evt: GestureEvent) => {
          if (!evt.fingerList.length || !this.step()) return;
          this.drag = Math.max(0, Math.min(this.options.length - 1, (evt.fingerList[0].localX - 2) / this.step() - 0.5));
        })
        .onActionEnd(() => {
          if (this.drag >= 0) this.choose(Math.round(this.drag));
          this.drag = -1;
        }).onActionCancel(() => { this.drag = -1; }))
  }
}

@Component
export struct Profile {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State expandedSections: string[] = [];
  private release: string = releaseName();
  @State wrongGroups: MarkGroup[] = [];
  @State favoriteGroups: MarkGroup[] = [];
  private themes: string[] = ['跟随系统', '浅色', '深色'];
  @State delayWidth: number = 0;
  private delays: number[] = [100, 500, 1000, 2000, 3000];
  private sizes: number[] = [5, 10, 20, 30, 50];
  @State loaded: BackupPreview | undefined = undefined;
  @State legacyJson: boolean = false;
  @State encryptedExport: boolean = false;
  @State unlockUri: string = '';
  @State backupPassword: string = '';
  @State backupRepeat: string = '';
  @State notice: string = '';
  @State noticeName: string = '题岸 Offline';
  private notices: string[] = ['题岸 Offline', 'KaTeX', '数学字体', 'Marked', 'PDF.js'];

  aboutToAppear(): void {
    if (this.ws.router.page === '我的') {
      this.wrongGroups = marks(this.ws.space, '错题');
      this.favoriteGroups = marks(this.ws.space, '收藏');
    }
    if (this.ws.router.page === '许可声明') this.readNotice(this.noticeName);
    if (this.ws.router.page === '备份与恢复') {
      this.ws.backHandler = (): boolean => {
        if (!this.encryptedExport && !this.unlockUri && !this.loaded) return false;
        this.resetPasswordForm();
        this.loaded = undefined;
        this.ws.jump();
        return true;
      };
    }
  }

  private async readNotice(name: string): Promise<void> {
    this.noticeName = name;
    const names = ['project-license.txt', 'katex-license.txt', 'katex-fonts-license.txt', 'marked-license.txt', 'pdfjs-license.txt'];
    try {
      const bytes = await context().resourceManager.getRawFileContent(names[this.notices.indexOf(name)]);
      if (this.noticeName === name) this.notice = decode(bytes.buffer as ArrayBuffer);
    } catch (_) { this.ws.toast('无法读取随附许可文本。'); }
  }

  private duplicate(): void {
    const v = copy(current(this.ws.space));
    v.goal.title = v.goal.title.slice(0, 74) + ' · 副本';
    v.goal.overrides = [];
    v.goal.deadline = '';
    const ids = new Map<string, string>();
    v.topics.forEach((t: Topic) => { ids.set(t.id, uid('topic')); });
    v.topics.forEach((t: Topic) => {
      t.id = ids.get(t.id) || t.id;
      t.requires = t.requires.map((id: string) => ids.get(id) || id);
      t.source = '';
      if (t.sourceOffset) t.sourceOffset = 0;
      t.aliasIds = [];
      t.extraSources = [];
      if (t.extraOffsets) t.extraOffsets = [];
      t.links?.forEach((link: TopicEdge) => { link.target = ids.get(link.target) || link.target; });
      t.locked = '';
      t.confidence = '未自评';
    });
    if (this.ws.create(newSpace(v.goal, v.topics, '复制目标'))) this.ws.go('调整目标');
  }

  private remove(): void {
    const s = this.ws.space;
    this.getUIContext().showAlertDialog({title: '永久删除「' + s.title + '」？',
      message: '将删除此空间的资料、题库、作答、手写、笔记、AI 会话和计划。此操作无法撤销，建议先导出备份。',
      primaryButton: {value: '保留', action: () => {}},
      secondaryButton: {value: '确认删除', action: () => this.ws.removeSpace(s.id)}});
  }

  private resetPasswordForm(): void {
    this.backupPassword = '';
    this.backupRepeat = '';
    this.encryptedExport = false;
    this.unlockUri = '';
  }

  aboutToDisappear(): void {
    this.resetPasswordForm();
    this.loaded = undefined;
  }

  private async backup(): Promise<void> {
    const locked = this.encryptedExport;
    if (locked && this.backupPassword !== this.backupRepeat) {
      this.backupRepeat = '';
      this.ws.toast('两次密码输入不一致，请重新确认。');
      return;
    }
    const password = locked ? this.backupPassword : undefined;
    this.backupPassword = '';
    this.backupRepeat = '';
    await this.ws.run(locked ? '正在校验并加密备份' : '正在打包并校验附件', async () => {
      if (await exportBackup(this.ws.space, this.legacyJson, password)) {
        this.ws.toast(locked ? '已导出加密备份，请另行保管密码。' : '已导出完整空间，请妥善保管文件。');
        this.resetPasswordForm();
      }
    });
  }

  private async inspect(): Promise<void> {
    this.loaded = undefined;
    this.resetPasswordForm();
    await this.ws.run('正在校验备份与文件指纹', async () => {
      this.loaded = await readBackup((uri: string) => { this.unlockUri = uri; });
    });
    if (this.loaded || this.unlockUri) this.ws.jump();
  }

  private async unlock(): Promise<void> {
    const password = this.backupPassword;
    const uri = this.unlockUri;
    this.backupPassword = '';
    await this.ws.run('正在解密并校验备份', async () => {
      this.loaded = await readEncryptedBackup(uri, password);
      this.resetPasswordForm();
    });
    if (this.loaded) this.ws.jump();
  }

  private async restore(): Promise<void> {
    const data = this.loaded;
    if (!data) return;
    let saved: Space | undefined = undefined;
    await this.ws.run('正在还原独立副本', async () => { saved = await restoreBackup(data); });
    if (saved && this.ws.create(saved)) this.ws.toast('已恢复为独立空间，原有数据保持不变。');
  }

  private clean(): void {
    try { this.ws.toast('已清理 ' + this.ws.cleanup() + ' 个未引用文件。'); }
    catch (_) { this.ws.toast('无法确认文件引用，未继续清理。'); }
  }

  private setting(field: string, value: string = '', checked: boolean = false): void {
    const next = copy(this.ws.prefs);
    if (field === 'theme') next.theme = value;
    if (field === 'dailySize') next.dailySize = parseInt(value);
    if (field === 'motion') next.motion = checked;
    if (field === 'instant') next.instant = checked;
    if (field === 'delay') next.delayMs = parseInt(value);
    if (field === 'comments') next.comments = checked;
    if (field === 'advance') next.advance = checked;
    if (field === 'ink') next.ink = '';
    if (!this.ws.savePrefs(next)) return;
    if (field === 'motion') AppStorage.setOrCreate('shoreMotion', checked);
    if (field === 'theme') this.ws.updateBars();
    if (field === 'ink') this.ws.toast('手写工具已恢复默认，已有笔迹保留。');
  }

  private openCollection(group: MarkGroup, kind: string): void {
    if (group.rows.length > 500) {
      this.ws.criteria = selection(kind, this.ws.prefs.dailySize);
      this.ws.criteria.selected = group.rows.map((q: Edition) => q.key);
      this.ws.go('组卷');
    } else this.ws.start(group.rows, group.name + ' · ' + kind, '刷题');
  }

  private toggleSection(kind: string): void {
    if (this.expandedSections.includes(kind)) {
      this.expandedSections = this.expandedSections.filter((key: string) => key !== kind);
    } else {
      this.expandedSections = this.expandedSections.concat([kind]);
    }
  }

  @Builder
  Collection(kind: string, label: string, symbol: Resource, groups: MarkGroup[]) {
    CollectionHeading({label: label, kind: kind === '错题' ? 'wrong' : 'favorite',
      itemCount: groups.length, expanded: this.expandedSections.includes(kind), motion: this.ws.prefs.motion,
      dark: this.dark, action: groups.length ? '全部练习' : '',
      open: () => this.ws.compose(kind), toggle: () => this.toggleSection(kind)})
    if (!groups.length) {
      Row({space: 12}) {
        Icon({src: symbol, color: dim(this.dark), scaleVp: 19})
        Text('暂无' + kind).fontSize(16).fontColor(dim(this.dark)).layoutWeight(1)
        Text('0 题').fontColor(dim(this.dark)).fontWeight(FontWeight.Medium)
      }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(20)
    } else {
      Column({space: 10}) {
        ForEach(groups.slice(0, this.expandedSections.includes(kind) ? groups.length : 5), (group: MarkGroup) => {
          Row({space: 12}) {
            Icon({src: symbol, color: dim(this.dark), scaleVp: 19})
            Column({space: 6}) {
              Text(group.name).fontColor(ink(this.dark)).fontSize(16).maxLines(2)
                .textOverflow({overflow: TextOverflow.Ellipsis})
              Text('独立练习卷').fontSize(13).fontColor(dim(this.dark))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Text(group.rows.length + ' 题').fontColor(accent(this.dark)).fontWeight(FontWeight.Medium)
            Icon({src: $r('app.media.ic_right'), color: dim(this.dark), scaleVp: 18})
          }.width('100%').padding(16).backgroundColor(panel(this.dark)).borderRadius(20)
            .id((kind === '错题' ? 'wrong:' : 'favorite:') + group.name).accessibilityGroup(true)
            .accessibilityText(label + '，' + group.name + '，' + group.rows.length + ' 题，开始练习')
            .clickEffect(pressEffect(this.ws.prefs.motion, 0.985)).onClick(() => this.openCollection(group, kind))
        }, (group: MarkGroup) => kind + ':' + group.name + ':' + group.rows.length)
      }.width('100%')
    }
  }

  @Builder
  UserTile() {
    Row() {
      Icon({src: $r('app.media.ic_user'), color: accent(this.dark), scaleVp: 22})
    }.width(44).height(44).justifyContent(FlexAlign.Center)
      .backgroundColor(pale(this.dark)).borderRadius(15)
  }

  @Builder
  Link(pic: Resource, title: string, note: string, key: string, page: string) {
    Row({space: 12}) {
      Icon({src: pic, color: accent(this.dark), scaleVp: 22})
      Column({space: 5}) {
        Text(title).fontSize(17).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
        if (note) {
          Text(note).fontSize(14).lineHeight(21).fontColor(dim(this.dark))
            .maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Icon({src: $r('app.media.ic_right'), color: dim(this.dark), scaleVp: 18})
    }.width('100%').padding(16).backgroundColor(panel(this.dark)).borderRadius(18)
      .clickEffect(pressEffect(this.ws.prefs.motion, 0.985)).id(key).accessibilityGroup(true)
      .onClick(() => this.ws.go(page))
  }

  @Builder
  Local() {
    if (this.wide) {
      Column({space: 12}) {
        this.UserTile()
        Text('本机练习').fontColor(ink(this.dark)).fontSize(24).fontWeight(FontWeight.Bold)
        Text('共 ' + this.ws.space.sessions.length + ' 次练习记录').fontColor(dim(this.dark)).fontSize(16)
      }.width('100%').padding(26).backgroundColor(pale(this.dark)).borderRadius(22).alignItems(HorizontalAlign.Start)
    } else {
      Row({space: 13}) {
        this.UserTile()
        Column({space: 5}) {
          Text('本机练习').fontSize(21).fontColor(ink(this.dark)).fontWeight(FontWeight.Bold)
          Text('共 ' + this.ws.space.sessions.length + ' 次练习记录').fontSize(14).fontColor(accent(this.dark))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%').padding(18).borderRadius(22).backgroundColor(panel(this.dark))
    }
    this.Link($r('app.media.ic_settings'), '设置', '刷题、外观与手写', 'settings-card', '设置')
    if (this.ws.spaces.length > 1) {
      this.Link($r('app.media.ic_layers'), '切换练习空间', this.ws.space.title, 'switch-space', '切换练习空间')
    }
    if (this.ws.hasPlan() && this.ws.space.state === '学习中') {
      this.Link($r('app.media.ic_plan'), '学习报告', this.ws.space.title, 'profile-report', '学习报告')
    }
  }

  @Builder
  LocalTools() {
    this.Link($r('app.media.ic_layers'), '备份与恢复', '导出本机记录或导入备份', 'backup-card', '备份与恢复')
    this.Link($r('app.media.ic_user'), '关于与隐私', this.release, 'about-card', '关于与隐私')
  }

  @Builder
  History() {
    this.Collection('错题', '错题集', $r('app.media.ic_mistake'), this.wrongGroups)
    this.Collection('收藏', '题目收藏', $r('app.media.ic_favorite'), this.favoriteGroups)
    Records({ws: this.ws, dark: this.dark, wide: this.wide})
  }

  @Builder
  Home() {
    if (this.wide) {
      Row({space: 24}) {
        Column({space: 16}) {
          this.Local()
          this.LocalTools()
        }.width('39%').alignItems(HorizontalAlign.Start)
        Column({space: 14}) { this.History() }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').alignItems(VerticalAlign.Top)
    } else {
      this.Local()
      this.History()
      this.LocalTools()
    }
  }

  @Builder
  SelectSpace() {
    ForEach(this.ws.spaces, (h: SpaceHeader) => {
      ItemRow({title: h.title, subtitle: stamp(h.created), dark: this.dark,
        value: h.id === this.ws.space.id ? '当前' : '切换', tag: 'scope-' + h.id,
        onTap: () => {
          if (h.id === this.ws.space.id) this.ws.pop();
          else this.ws.switchTo(h.id, this.ws.tab);
        }})
    }, (h: SpaceHeader) => h.id)
  }

  @Builder
  Manage() {
    SectionTitle({title: '所有学习空间', dark: this.dark})
    if (!this.ws.hasSpace()) {
      Hint({text: '每个空间单独保留计划、资料、练习与笔记。', dark: this.dark})
    }
    ForEach(this.ws.spaces, (h: SpaceHeader) => {
      ItemRow({title: h.title, subtitle: h.state + ' · 创建于 ' + stamp(h.created), dark: this.dark,
        value: h.id === this.ws.space.id ? '当前' : '切换', tag: 'space-' + h.id,
        onTap: () => { if (h.id === this.ws.space.id) this.ws.go('计划'); else this.ws.switchTo(h.id); }})
    }, (h: SpaceHeader) => h.id)
    Action({label: '新建学习目标', dark: this.dark, onTap: () => this.ws.go('新建目标')})
    Row({space: 10}) {
      Action({label: '试学示例', kind: 'soft', dark: this.dark, onTap: () => { this.ws.demo(); }}).layoutWeight(1)
      Action({label: '备份与恢复', kind: 'neutral', dark: this.dark, onTap: () => this.ws.go('备份与恢复')}).layoutWeight(1)
    }.width('100%')
    if (this.ws.hasSpace()) {
      SectionTitle({title: '管理当前空间', dark: this.dark})
      LineText({text: this.ws.space.title + '\n' + outline(this.ws.space), dark: this.dark, tone: 'ink', scaleVp: 16})
      ItemRow({title: '目标与计划', subtitle: '调整、暂停或归档', dark: this.dark, onTap: () => this.ws.go('目标详情')})
      ItemRow({title: '复制学习目标', subtitle: '仅复制目标、每周时间和知识结构，日期重新设置', dark: this.dark,
        onTap: () => this.duplicate()})
      Action({label: '删除当前空间', kind: 'danger', dark: this.dark, onTap: () => this.remove()})
    }
  }

  @Builder
  PasswordForm() {
    SectionTitle({title: this.encryptedExport ? '加密备份' : '解锁备份', dark: this.dark})
    if (this.encryptedExport) {
      LineText({text: this.ws.space.title + ' · 原件与题图 ' + diskUse(this.ws.space), dark: this.dark, tone: 'ink', scaleVp: 16})
      LineText({text: '加密保存整个空间，包含资料原件和导师对话。附件合计最多 32 MiB，备份内容最多 64 MiB。', dark: this.dark})
    }
    Hint({text: this.encryptedExport ? '请单独保管密码。题岸不会保存密码，遗忘后无法恢复备份。' :
      '输入导出时设置的密码。校验通过后可先预览，再决定是否恢复。', dark: this.dark, warning: this.encryptedExport})
    Field({title: '备份密码', hint: this.encryptedExport ? '请设置 10 至 128 位密码' : '请输入备份密码',
      dark: this.dark, secret: true, value: this.backupPassword, max: 128, tag: 'backup-password',
      edit: (v: string) => { this.backupPassword = v; }})
    if (this.encryptedExport) {
      Field({title: '确认密码', hint: '再次输入密码', dark: this.dark, secret: true, value: this.backupRepeat,
        max: 128, tag: 'backup-repeat', edit: (v: string) => { this.backupRepeat = v; }})
      Action({label: '导出加密备份', dark: this.dark, tag: 'backup-seal', onTap: () => { this.backup(); }})
    } else {
      Action({label: '解锁并预览', dark: this.dark, tag: 'backup-unlock', onTap: () => { this.unlock(); }})
    }
    Action({label: '取消', dark: this.dark, kind: 'neutral', onTap: () => this.resetPasswordForm()})
  }

  @Builder
  Backups() {
    if (this.encryptedExport || this.unlockUri) {
      Column({space: 13}) {
        this.PasswordForm()
      }.width('100%').alignItems(HorizontalAlign.Start)
        .transition(this.ws.prefs.motion ? TransitionEffect.asymmetric(TransitionEffect.opacity(0)
          .combine(TransitionEffect.translate({x: 0, y: 12})).animation({duration: 210, curve: Curve.EaseOut}),
          TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
    } else if (this.loaded) {
      SectionTitle({title: '校验通过', dark: this.dark})
      Column({space: 10}) {
        LineText({text: this.loaded.space.title, dark: this.dark, tone: 'ink', scaleVp: 20})
        LineText({text: outline(this.loaded.space), dark: this.dark})
        LineText({text: '共 ' + this.loaded.count + ' 个附件 · ' + diskUse(this.loaded.space), dark: this.dark})
      }.padding(18).borderRadius(18).backgroundColor(panel(this.dark)).width('100%')
      Hint({text: '仅导入可信来源的备份。恢复将创建独立空间，保留现有同名空间。不会自动继续模型请求。', dark: this.dark})
      Action({label: '确认恢复为新空间', dark: this.dark, onTap: () => { this.restore(); }})
      Action({label: '取消恢复', kind: 'neutral', dark: this.dark, onTap: () => { this.loaded = undefined; }})
    } else {
      if (this.ws.hasSpace()) {
        SectionTitle({title: '导出当前空间', dark: this.dark})
        Column({space: 10}) {
          LineText({text: this.ws.space.title, scaleVp: 20, tone: 'ink', dark: this.dark})
          LineText({text: outline(this.ws.space), dark: this.dark})
          LineText({text: '原件与题图 · ' + diskUse(this.ws.space), dark: this.dark, tone: 'accent'})
        }.padding(18).borderRadius(18).backgroundColor(panel(this.dark)).width('100%')
        Hint({text: '普通备份未加密，包含资料原件、作答笔迹和导师对话。所有格式均不导出模型连接、远端服务器配置、登录凭据和偏好设置。',
          warning: true, dark: this.dark})
        SwitchRow({title: '兼容 JSON 格式', note: this.legacyJson ? '导出 .tianan.json，单包 64 MiB，附件合计最多 32 MiB。' :
          '默认导出 .tianan，逐份写入原件，单包最多 512 MiB，记录与清单最多 64 MiB。', dark: this.dark,
          active: this.legacyJson, change: (v: boolean) => { this.legacyJson = v; }})
        Action({label: '导出空间备份', dark: this.dark, tag: 'backup-export', onTap: () => { this.backup(); }})
        Action({label: '加密备份', dark: this.dark, kind: 'soft', tag: 'backup-protect',
          onTap: () => { this.encryptedExport = true; this.ws.jump(); }})
      }
      SectionTitle({title: '从文件恢复', dark: this.dark})
      LineText({text: '支持 .tianan、.tianan.json 和加密的 .tiananx 文件，先校验预览，再确认恢复。', dark: this.dark})
      Action({label: '选择本机备份', kind: this.ws.hasSpace() ? 'soft' : 'primary', dark: this.dark, tag: 'backup-open',
        onTap: () => { this.inspect(); }})
      SectionTitle({title: '存储整理', dark: this.dark})
      ItemRow({title: '清理未引用附件', subtitle: '仅移除所有空间都不再使用的文件', dark: this.dark,
        icon: $r('app.media.ic_settings'), onTap: () => this.clean()})
    }
  }

  private toggle(field: string, value: boolean): void {
    this.getUIContext().animateTo({
      duration: this.ws.prefs.motion ? value ? 320 : 240 : 0,
      curve: curves.cubicBezierCurve(0.25, 0.1, 0.25, 1)
    }, () => this.setting(field, '', value));
  }

  @Builder
  Heading(label: string) {
    Text(label).fontSize(18).fontWeight(FontWeight.Medium).fontColor(ink(this.dark)).margin({top: 10})
  }

  @Builder
  PracticeSettings() {
    this.Heading('刷题')
    Column() {
      Row({space: 12}) {
        Column({space: 6}) {
          Text('即时判题').fontSize(17).fontColor(ink(this.dark)).fontWeight(FontWeight.Medium)
          Text(this.ws.prefs.instant ? '选择题判定后锁定答案。' : '刷题时可修改答案，交卷后查看结果。')
            .fontSize(14).lineHeight(21).fontColor(dim(this.dark))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({type: ToggleType.Switch, isOn: this.ws.prefs.instant}).selectedColor('#088374')
          .id('instant').accessibilityText('即时判题').onChange((v: boolean) => this.toggle('instant', v))
      }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
        .onAreaChange((before: Area, after: Area) => {
          // Measure before opening so the selection starts at the saved delay.
          this.delayWidth = Math.max(0, Number(after.width) - 32);
        })
      // Keep both clipping surfaces mounted, as in the original two-level reveal.
      Column() {
        if (this.ws.prefs.instant) {
          Column({space: 10}) {
            Row({space: 12}) {
              Column({space: 6}) {
                Text('判题后自动翻页').fontSize(17).fontColor(ink(this.dark))
                Text('最后一题停留在当前页，由你手动交卷。').fontSize(14).fontColor(dim(this.dark))
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({type: ToggleType.Switch, isOn: this.ws.prefs.advance}).selectedColor('#088374')
                .id('autoNext').accessibilityText('判题后自动翻页').onChange((v: boolean) => this.toggle('advance', v))
            }.width('100%')
            if (this.ws.prefs.advance) {
              Column({space: 10}) {
                Text('翻页等待时间').fontSize(15).fontColor(ink(this.dark))
                SettingChoice({group: 'delayMs', initialWidth: this.delayWidth, keys: this.delays.map((n: number) => String(n)),
                  options: this.delays.map((n: number) => n / 1000 + 's'), selected: this.delays.indexOf(this.ws.prefs.delayMs),
                  dark: this.dark, motion: this.ws.prefs.motion, choose: (i: number) => this.setting('delay', String(this.delays[i]))})
              }.width('100%').alignItems(HorizontalAlign.Start).transition(TransitionEffect.opacity(0.35))
            }
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).transition(TransitionEffect.opacity(0.35))
        }
      }.width('100%').backgroundColor(panel(this.dark)).borderRadius(18).clip(true)
        .margin({top: this.ws.prefs.instant ? (this.wide ? 14 : 12) : 0})
    }.width('100%')
    Row({space: 12}) {
      Column({space: 6}) {
        Text('本机题评').fontSize(17).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
        Text('背题时直接显示，即时判题时作答后显示。仅自己可见。').fontSize(14).lineHeight(21).fontColor(dim(this.dark))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({type: ToggleType.Switch, isOn: this.ws.prefs.comments}).selectedColor('#088374')
        .id('comments').accessibilityText('本机题评').onChange((v: boolean) => this.setting('comments', '', v))
    }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
    this.Link($r('app.media.ic_review'), 'AI 审查', provider(this.ws.models, 'AI 导师')?.model ||
      '配置模型 API 和用量预算', 'ai-settings', '模型设置')
  }

  @Builder
  AppearanceSettings() {
    this.Heading('外观')
    Column({space: 14}) {
      Row({space: 12}) {
        Icon({src: $r('app.media.ic_moon'), color: ink(this.dark), scaleVp: 21})
        Text('颜色模式').layoutWeight(1).fontSize(17).fontColor(ink(this.dark))
        if (this.ws.prefs.theme === '跟随系统') {
          Text(this.dark ? '当前为暗色' : '当前为亮色').fontSize(14).fontColor(dim(this.dark))
        }
      }.width('100%')
      SettingChoice({group: 'theme', keys: ['system', 'light', 'dark'], options: ['跟随系统', '亮色', '暗色'],
        selected: this.themes.indexOf(this.ws.prefs.theme), dark: this.dark, motion: this.ws.prefs.motion,
        choose: (i: number) => this.setting('theme', this.themes[i])})
    }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(20)
    Row({space: 12}) {
      Column({space: 5}) {
        Text('减少动态效果').fontSize(17).fontColor(ink(this.dark))
        Text('减少页面滑动、缩放和按压动效').fontSize(14).lineHeight(21).fontColor(dim(this.dark))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({type: ToggleType.Switch, isOn: !this.ws.prefs.motion}).id('motion').accessibilityText('减少动态效果')
        .selectedColor('#088374').onChange((v: boolean) => this.setting('motion', '', !v))
    }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(20)
    if (this.ws.prefs.ink) {
      Action({label: '重置手写工具偏好', kind: 'neutral', dark: this.dark, onTap: () => this.setting('ink')})
    }
  }

  @Builder
  BankSettings() {
    this.Heading('题库')
    this.Link($r('app.media.ic_remote'), '远端题库', this.ws.bankServer.origin ?
      '已配置 · 浏览课程与试卷' : '连接自己的题岸服务器 · 图文教程', 'remote-banks', '远端题库')
    this.Link($r('app.media.ic_book'), '导入题库', '选择文件或粘贴试卷', 'paper-upload', '导入题库')
    Column({space: 10}) {
      Text('自由组卷默认题量').fontSize(17).fontColor(ink(this.dark))
      SettingChoice({options: ['5 题', '10 题', '20 题', '30 题', '50 题'], selected: this.sizes.indexOf(this.ws.prefs.dailySize),
        dark: this.dark, motion: this.ws.prefs.motion, choose: (i: number) => this.setting('dailySize', String(this.sizes[i]))})
    }.padding(16).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(18)
  }

  @Builder
  Settings() {
    if (this.wide) {
      Row({space: 22}) {
        Column({space: 14}) {
          this.PracticeSettings()
          this.BankSettings()
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Column({space: 14}) {
          this.AppearanceSettings()
          this.Heading('本机数据')
          this.LocalTools()
          this.Link($r('app.media.ic_settings'), '隐私保护', '本机 PIN 和后台遮挡', 'privacy', '隐私保护')
          this.Link($r('app.media.ic_review'), '本地诊断', '检查索引、资料和任务', 'diagnostics', '本地诊断')
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').alignItems(VerticalAlign.Top)
    } else {
      this.PracticeSettings()
      this.AppearanceSettings()
      this.BankSettings()
      this.Heading('本机数据')
      this.LocalTools()
      this.Link($r('app.media.ic_settings'), '隐私保护', '本机 PIN 和后台遮挡', 'privacy', '隐私保护')
      this.Link($r('app.media.ic_review'), '本地诊断', '检查索引、资料和任务', 'diagnostics', '本地诊断')
    }
  }

  @Builder
  About() {
    SectionTitle({title: this.release, dark: this.dark})
    LineText({text: '无需账号或题岸服务器。计划、文字检索、做题和备份都能在本机完成。向量建库和查询会在确认后发送相应文字。卸载前请先导出备份。', dark: this.dark, tone: 'ink', scaleVp: 16})
    SectionTitle({title: '何时会联网', dark: this.dark})
    LineText({text: '当你获取模型列表、测试连接或确认使用 AI 时，向你指定的模型接口发送请求。批量任务会按确认的范围逐批发送。无自动同步、广告和使用行为上报。', dark: this.dark})
    LineText({text: '模型服务商可能保存你确认发送的内容并收费。请核对服务地址、隐私条款及资料授权。API 密钥由系统安全资产服务单独管理。', dark: this.dark})
    LineText({text: '远端题库默认关闭。测试、登录、选择专业、刷新和取卷等操作会访问你指定的题岸服务。账号密码不会保存，登录凭据只在本次运行中使用。题库服务不接收本机作答、笔记或模型密钥。教程的 GitHub 链接由外部应用打开。', dark: this.dark})
    Action({label: '管理远端题库', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('远端题库')})
    Action({label: '管理模型连接', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('模型设置')})
    SectionTitle({title: '资料与许可', dark: this.dark})
    LineText({text: '请仅使用有权处理的题目与学习材料。模型生成结果可能有误，考试政策和答案应由你核对。', dark: this.dark})
    LineText({text: '项目代码采用 MITNC-1.0 源码可见许可。KaTeX、数学字体、Marked 和 PDF.js 保留各自许可。', dark: this.dark})
    ItemRow({title: '许可声明', dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => this.ws.go('许可声明')})
  }

  build() {
    Column({space: 13}) {
      if (this.ws.router.page === '我的') { this.Home() }
      else if (this.ws.router.page === '切换练习空间') { this.SelectSpace() }
      else if (this.ws.router.page === '学习空间') { this.Manage() }
      else if (this.ws.router.page === '设置') { this.Settings() }
      else if (this.ws.router.page === '关于与隐私') { this.About() }
      else if (this.ws.router.page === '许可声明') {
        Choice({options: this.notices, selected: this.noticeName, dark: this.dark, select: (v: string) => { this.readNotice(v); }})
        Text(this.notice).width('100%').fontSize(14).lineHeight(21).fontColor(ink(this.dark)).copyOption(CopyOptions.LocalDevice)
      }
      else { this.Backups() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
