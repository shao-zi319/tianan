import { context, decode } from '../services/Files';
import { Workspace } from '../services/Workspace';
import { current, Space, SpaceHeader, Topic, Session, newSpace } from '../domain/Types';
import { copy, stamp, uid } from '../domain/Common';
import { expectedFiles } from '../domain/Integrity';
import { BackupPreview, exportBackup, readBackup, restoreBackup } from '../services/Backup';
import { Action, Choice, Hint, ItemRow, LineText, Metric, SectionTitle, SwitchRow, panel, ink, accent } from './Controls';

function outline(s: Space): string {
  return current(s).topics.length + ' 个知识点 · ' + s.papers.length + ' 套题库 · ' + s.sources.length + ' 份资料\n' +
    s.sessions.length + ' 次练习 · ' + s.notes.length + ' 篇笔记 · ' + s.chats.length + ' 轮问答';
}

function diskUse(s: Space): string {
  let n = 0;
  expectedFiles(s).forEach((length: number) => { n += length; });
  return n < 1024 ? n + ' B' : n < 1048576 ? Math.ceil(n / 1024) + ' KiB' : (n / 1048576).toFixed(2) + ' MiB';
}

@Component
export struct Profile {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State loaded: BackupPreview | undefined = undefined;
  @State legacyJson: boolean = false;
  @State notice: string = '';
  @State noticeName: string = '题岸 Offline';
  private notices: string[] = ['题岸 Offline', 'KaTeX', '数学字体', 'Marked', 'PDF.js'];

  aboutToAppear(): void {
    if (this.ws.router.page === '许可声明') this.readNotice(this.noticeName);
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

  private async backup(): Promise<void> {
    await this.ws.run('正在打包并校验附件', async () => {
      if (await exportBackup(this.ws.space, this.legacyJson)) this.ws.toast('已导出完整空间，请妥善保管文件。');
    });
  }

  private async inspect(): Promise<void> {
    this.loaded = undefined;
    await this.ws.run('正在校验备份与文件指纹', async () => { this.loaded = await readBackup(); });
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
    if (field === 'advance') next.advance = checked;
    if (field === 'ink') next.ink = '';
    if (!this.ws.savePrefs(next)) return;
    if (field === 'theme') this.ws.jump();
    if (field === 'ink') this.ws.toast('手写工具已恢复默认，已有笔迹保留。');
  }

  @Builder
  Home() {
    Column({space: 10}) {
      LineText({text: this.ws.hasSpace() ? '当前空间  /  ' + this.ws.space.state : '本机学习', tone: 'accent', dark: this.dark})
      Text(this.ws.hasSpace() ? this.ws.space.title : '开始一段新的学习').fontSize(23).fontWeight(FontWeight.Bold)
        .width('100%').fontColor(ink(this.dark))
      if (this.ws.hasSpace()) {
        Row({space: 6}) {
          Metric({label: '知识点', value: String(current(this.ws.space).topics.length), dark: this.dark}).layoutWeight(1)
          Metric({label: '完成练习', value: String(this.ws.space.sessions.filter((r: Session) => !!r.finished && r.mode !== '背题').length),
            dark: this.dark}).layoutWeight(1)
          Metric({label: '笔记', value: String(this.ws.space.notes.length), dark: this.dark}).layoutWeight(1)
        }.width('100%')
      } else {
        LineText({text: '无需注册。每个学习目标都有单独的计划、题库和学习记录。', dark: this.dark})
      }
      Action({label: this.ws.hasSpace() ? '查看目标与计划' : '新建学习目标', dark: this.dark,
        onTap: () => this.ws.go(this.ws.hasSpace() ? '目标详情' : '新建目标')})
    }.padding(19).borderRadius(22).width('100%').backgroundColor(panel(this.dark))
    ItemRow({title: '管理学习空间', value: this.ws.spaces.length + ' 个', dark: this.dark,
      onTap: () => this.ws.go('学习空间')})
    if (this.ws.hasSpace()) {
      SectionTitle({title: '学习记录', dark: this.dark, action: '查看报告', onAction: () => this.ws.go('学习报告')})
      ItemRow({title: '练习记录', subtitle: '续答、成绩和逐题复盘', dark: this.dark,
        icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('练习记录')})
      ItemRow({title: '复习队列', subtitle: '到期题目与记忆卡片', dark: this.dark,
        icon: $r('app.media.ic_book'), onTap: () => this.ws.go('复习队列')})
    }
    SectionTitle({title: '本地数据与偏好', dark: this.dark})
    ItemRow({title: '备份与恢复', subtitle: '导出完整空间，或从本地文件恢复', dark: this.dark,
      icon: $r('app.media.ic_layers'), onTap: () => this.ws.go('备份与恢复')})
    ItemRow({title: '偏好设置', value: this.ws.prefs.theme, icon: $r('app.media.ic_moon'), dark: this.dark,
      onTap: () => this.ws.go('偏好设置')})
    SectionTitle({title: '可选 AI 服务', dark: this.dark})
    ItemRow({title: '模型设置', subtitle: this.ws.models.paused ? '所有模型请求已暂停' : '自带 API · 连接、用量与预算', dark: this.dark,
      icon: $r('app.media.ic_settings'), onTap: () => this.ws.go('模型设置')})
    if (this.ws.hasSpace()) {
      ItemRow({title: '任务中心', subtitle: '生成、暂停和恢复', dark: this.dark, icon: $r('app.media.ic_clock'),
        onTap: () => this.ws.go('任务中心')})
      ItemRow({title: '导师会话', dark: this.dark, icon: $r('app.media.ic_review'), onTap: () => this.ws.go('导师会话')})
    }
    ItemRow({title: '关于与隐私', subtitle: '题岸 Offline 1.0.0', dark: this.dark, icon: $r('app.media.ic_user'),
      onTap: () => this.ws.go('关于与隐私')})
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
        onTap: () => { if (h.id === this.ws.space.id) this.ws.go('学习'); else this.ws.switchTo(h.id); }})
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
  Backups() {
    if (this.loaded) {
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
        Hint({text: '备份含资料原件、作答笔迹和导师对话，未加密。请保存到安全位置。模型连接、API 密钥和偏好设置不会导出。',
          warning: true, dark: this.dark})
        SwitchRow({title: '兼容 JSON 格式', note: this.legacyJson ? '导出 .tianan.json，单包 64 MiB，附件合计最多 32 MiB。' :
          '默认导出 .tianan，逐份写入原件，单包最多 512 MiB，记录与清单最多 64 MiB。', dark: this.dark,
          active: this.legacyJson, change: (v: boolean) => { this.legacyJson = v; }})
        Action({label: '导出空间备份', dark: this.dark, tag: 'backup-export', onTap: () => { this.backup(); }})
      }
      SectionTitle({title: '从文件恢复', dark: this.dark})
      LineText({text: '选择 .tianan 或 .tianan.json 文件，校验内容并预览后再确认。', dark: this.dark})
      Action({label: '选择本机备份', kind: this.ws.hasSpace() ? 'soft' : 'primary', dark: this.dark, tag: 'backup-open',
        onTap: () => { this.inspect(); }})
      SectionTitle({title: '存储整理', dark: this.dark})
      ItemRow({title: '清理未引用附件', subtitle: '仅移除所有空间都不再使用的文件', dark: this.dark,
        icon: $r('app.media.ic_settings'), onTap: () => this.clean()})
    }
  }

  @Builder
  Settings() {
    SectionTitle({title: '显示', dark: this.dark})
    Choice({options: ['跟随系统', '浅色', '深色'], selected: this.ws.prefs.theme, dark: this.dark,
      select: (v: string) => this.setting('theme', v)})
    SwitchRow({title: '界面动效', note: '波浪、翻题和手写工具动画', active: this.ws.prefs.motion, dark: this.dark,
      change: (v: boolean) => this.setting('motion', '', v)})
    SectionTitle({title: '练习偏好', dark: this.dark})
    LineText({text: '自由组卷默认题量', dark: this.dark})
    Choice({options: ['5 题', '10 题', '20 题', '30 题', '50 题'], selected: this.ws.prefs.dailySize + ' 题', dark: this.dark,
      select: (v: string) => this.setting('dailySize', v)})
    SwitchRow({title: '即时判题', note: '刷题时提交后立即显示结果，模拟和诊断统一交卷。', active: this.ws.prefs.instant,
      dark: this.dark, change: (v: boolean) => this.setting('instant', '', v)})
    SwitchRow({title: '判题后自动翻页', note: '即时判题后约 1 秒进入下一题', active: this.ws.prefs.advance,
      dark: this.dark, change: (v: boolean) => this.setting('advance', '', v)})
    LineText({text: '设置保存在这台设备，对新建练习生效。', dark: this.dark})
    if (this.ws.prefs.ink) {
      Action({label: '重置手写工具偏好', kind: 'neutral', dark: this.dark, onTap: () => this.setting('ink')})
    }
  }

  @Builder
  About() {
    SectionTitle({title: '题岸 Offline  1.0.0', dark: this.dark})
    LineText({text: '无需账号或题岸服务器。计划、资料检索、题库、作答、报告与备份都在本机完成。卸载前请先导出备份。', dark: this.dark, tone: 'ink', scaleVp: 16})
    SectionTitle({title: '何时会联网', dark: this.dark})
    LineText({text: '仅在你确认测试连接或使用 AI 时，向你指定的模型接口发送请求。批量任务会按确认的范围逐批发送。无自动同步、广告和使用行为上报。', dark: this.dark})
    LineText({text: '模型服务商可能保存你确认发送的内容并收费。请核对服务地址、隐私条款及资料授权。API 密钥由系统安全资产服务单独管理。', dark: this.dark})
    Action({label: '管理模型连接', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('模型设置')})
    SectionTitle({title: '资料与许可', dark: this.dark})
    LineText({text: '请仅使用有权处理的题目与学习材料。模型生成结果可能有误，考试政策和答案应由你核对。', dark: this.dark})
    LineText({text: '项目代码采用 MITNC-1.0 源码可见许可。KaTeX、数学字体、Marked 和 PDF.js 保留各自许可。', dark: this.dark})
    ItemRow({title: '许可声明', dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => this.ws.go('许可声明')})
  }

  build() {
    Column({space: 13}) {
      if (this.ws.router.page === '我的') { this.Home() }
      else if (this.ws.router.page === '学习空间') { this.Manage() }
      else if (this.ws.router.page === '偏好设置') { this.Settings() }
      else if (this.ws.router.page === '关于与隐私') { this.About() }
      else if (this.ws.router.page === '许可声明') {
        Choice({options: this.notices, selected: this.noticeName, dark: this.dark, select: (v: string) => { this.readNotice(v); }})
        Text(this.notice).width('100%').fontSize(14).lineHeight(21).fontColor(ink(this.dark)).copyOption(CopyOptions.LocalDevice)
      }
      else { this.Backups() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
