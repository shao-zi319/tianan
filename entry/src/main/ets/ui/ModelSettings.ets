import { Workspace } from '../services/Workspace';
import { saveConnection, deleteConnection, ask, runModel } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { requestData, RequestData, inputEstimate } from '../domain/Protocol';
import { ModelProfile, profile, provider, remaining, endpoint } from '../domain/Model';
import { copy, stamp } from '../domain/Common';
import { Usage } from '../domain/Types';
import { Action, Field, SwitchRow, ItemRow, SectionTitle, Hint, LineText, Choice, panel, ink, accent } from './Controls';

export function requestSummary(p: ModelProfile, data: RequestData): string {
  return p.label + ' · ' + p.model + '\n' + p.endpoint + '\n预计输入约 ' + inputEstimate(data) + ' tokens，输出上限 ' +
    Math.min(data.tokens, p.limit) + '。今日剩余 ' + remaining(p) + ' 次。' +
    (p.endpoint.startsWith('http://') ? '\n注意，局域网 HTTP 不加密。' : '');
}

@Component
export struct ModelSettings {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State entry: ModelProfile = profile();
  @State advanced: boolean = false;
  @State removeKey: boolean = false;
  @State result: string = '';
  @State shown: number = 16;
  private secretText: string = '';

  aboutToAppear(): void {
    if (this.ws.router.page === '编辑模型') {
      const original = provider(this.ws.models, '', this.ws.router.id);
      if (original) this.entry = copy(original);
    }
    const originalText = JSON.stringify(this.entry);
    this.ws.hasEdits = () => !!this.secretText || this.removeKey || JSON.stringify(this.entry) !== originalText;
  }

  aboutToDisappear(): void { this.secretText = ''; }

  private url(): string {
    try { return endpoint(this.entry.endpoint, this.entry.local); }
    catch (_) { return ''; }
  }

  private async save(): Promise<void> {
    let ok = false;
    await this.ws.run('正在安全保存连接', async () => {
      await saveConnection(this.ws, this.entry, this.secretText.trim(), this.removeKey);
      ok = true;
    });
    if (ok) {
      this.secretText = '';
      this.ws.pop();
      this.ws.toast('连接已保存。点击测试连接时才会发送请求。');
    }
  }

  private remove(p: ModelProfile): void {
    this.getUIContext().showAlertDialog({title: '删除「' + p.label + '」？',
      message: '同时移除系统安全资产中的密钥和任务绑定，保留已经保存的学习成果和用量。',
      primaryButton: {value: '保留', action: () => {}}, secondaryButton: {value: '确认删除', action: () => {
        this.ws.run('正在移除连接', async () => { await deleteConnection(this.ws, p.id); this.result = ''; });
      }}});
  }

  private change(kind: string, id: string): void {
    const next = copy(this.ws.models);
    if (kind === '默认') next.selected = id;
    if (kind === 'AI 规划') next.planning = id;
    if (kind === 'AI 导师') next.teaching = id;
    if (kind === 'AI 出题') next.writing = id;
    try { this.ws.writeModels(next); }
    catch (e) { this.ws.fail(e as Error); }
  }

  private pauseRequests(value: boolean): void {
    const next = copy(this.ws.models);
    next.paused = value;
    try {
      this.ws.writeModels(next);
      this.result = '';
    } catch (e) { this.ws.fail(e as Error); }
  }

  private test(p: ModelProfile): void {
    const data = requestData('这是接口连通性测试。', '只回复 OK。', 64, p.stream);
    this.getUIContext().showAlertDialog({ title: '发送一次测试请求？',
      message: requestSummary(p, data) + '\n仅发送固定提示“只回复 OK”和系统说明，不含任何学习资料。可能产生费用。',
      primaryButton: {value: '取消', action: () => {}}, secondaryButton: {value: '确认测试', action: () => {
        this.result = '';
        runModel(this.ws, '正在测试 ' + p.label, false, async (client: ModelProvider) => {
          const start = Date.now();
          const reply = await ask(this.ws, client, p.id, '测试连接', data);
          this.result = '已收到有效回复 · ' + (reply.model || p.model) + ' · ' + (Date.now() - start) + ' ms';
          this.ws.jump();
        });
      }}});
  }

  private validText(n: number): string { return n > 0 ? String(n) : ''; }

  @Builder
  Editor() {
    LineText({text: '协议 · OpenAI 兼容 Chat Completions', tone: 'accent', dark: this.dark})
    Field({title: '连接名称', hint: '例如 个人模型', value: this.entry.label, max: 48, dark: this.dark,
      edit: (v: string) => { this.entry.label = v; }})
    Field({title: 'Base URL 或完整接口地址', hint: '填写服务商提供的 HTTPS 地址', value: this.entry.endpoint, max: 420,
      dark: this.dark, edit: (v: string) => { this.entry.endpoint = v; }})
    if (this.url()) {
      LineText({text: '请求将发送到\n' + this.url(), dark: this.dark, tone: 'accent'})
    } else {
      LineText({text: '只填域名时会补全 /v1/chat/completions。自定义前缀请包含版本路径。', dark: this.dark})
    }
    SwitchRow({title: '允许本机或局域网 HTTP', active: this.entry.local, dark: this.dark,
      note: '仅限回环地址和私有 IPv4 地址', change: (v: boolean) => { this.entry.local = v; }})
    if (this.entry.local) {
      Hint({text: 'HTTP 无传输加密，密钥和正文在局域网内可能被读取。仅在可信环境使用。', dark: this.dark, warning: true})
    }
    Field({title: '模型 ID', hint: '按提供方给出的名称填写', value: this.entry.model, max: 128, dark: this.dark,
      edit: (v: string) => { this.entry.model = v; }})
    if (this.entry.credential) {
      SwitchRow({title: '清除已保存的密钥', dark: this.dark, active: this.removeKey,
        change: (v: boolean) => { this.removeKey = v; this.secretText = ''; }})
    }
    if (!this.removeKey) {
      Field({title: 'API Key', hint: this.entry.credential ? '留空保留原密钥，变更地址需重填' : '无需鉴权的服务可留空',
        secret: true, max: 1024, dark: this.dark, edit: (v: string) => { this.secretText = v; }})
    }
    LineText({text: '密钥只存入这台设备的系统安全资产。备份不会包含连接或密钥。', dark: this.dark})
    SwitchRow({title: '流式对话', note: '使用 SSE 接收导师回复，结构化任务使用完整 JSON', active: this.entry.stream,
      dark: this.dark, change: (v: boolean) => { this.entry.stream = v; }})
    Field({title: '每日最多请求次数 · 所有空间合计', hint: '1 至 500', value: this.validText(this.entry.daily), max: 3,
      numeric: true, dark: this.dark, edit: (v: string) => { this.entry.daily = Number(v); }})
    ItemRow({title: '请求参数', subtitle: this.entry.timeout + ' 秒 · 输出上限 ' + this.entry.limit + ' tokens',
      dark: this.dark, value: this.advanced ? '收起' : '展开', icon: $r('app.media.ic_settings'),
      onTap: () => { this.advanced = !this.advanced; }})
    if (this.advanced) {
      Field({title: '超时秒数', hint: '5 至 600', value: this.validText(this.entry.timeout), numeric: true,
        max: 3, dark: this.dark, edit: (v: string) => { this.entry.timeout = Number(v); }})
      Field({title: '上下文窗口 · tokens', hint: '1024 至 1000000', value: this.validText(this.entry.context), max: 7,
        numeric: true, dark: this.dark, edit: (v: string) => { this.entry.context = Number(v); }})
      Field({title: '每次最大输出 · tokens', hint: '64 至 32768', value: this.validText(this.entry.limit), max: 5,
        numeric: true, dark: this.dark, edit: (v: string) => { this.entry.limit = Number(v); }})
      LineText({text: '固定串行发送，一次只有一个请求。遇到错误会停止或保留进度，不自动重试。', dark: this.dark})
    }
    Action({label: '保存连接', dark: this.dark, onTap: () => { this.save(); }})
  }

  @Builder
  Connection(p: ModelProfile) {
    Column({space: 10}) {
      LineText({text: (this.ws.models.selected === p.id ? '默认 · ' : '') + p.label, scaleVp: 19, dark: this.dark, tone: 'ink'})
      LineText({text: p.model + '\n' + p.endpoint, dark: this.dark, tone: p.endpoint.startsWith('http://') ? 'warn' : ''})
      LineText({text: '今日可用 ' + remaining(p) + ' / ' + p.daily + ' 次 · ' + (p.credential ? '已存密钥' : '无密钥') +
        (p.stream ? ' · 流式对话' : ''), dark: this.dark, tone: 'accent'})
      Row({space: 8}) {
        Action({label: '测试连接', dark: this.dark, disabled: this.ws.models.paused, kind: 'soft', onTap: () => this.test(p)}).layoutWeight(1)
        Action({label: '编辑', kind: 'neutral', dark: this.dark, compact: true,
          onTap: () => this.ws.go('编辑模型', p.id)})
        Action({label: '删除', dark: this.dark, kind: 'danger', compact: true, onTap: () => this.remove(p)})
      }.width('100%')
      if (this.ws.models.selected !== p.id) {
        Action({label: '设为默认', dark: this.dark, kind: 'text', onTap: () => this.change('默认', p.id)})
      }
    }.width('100%').padding(16).borderRadius(18).backgroundColor(panel(this.dark))
  }

  private chosenLabels(): string[] {
    return ['跟随默认'].concat(this.ws.models.profiles.map((p: ModelProfile) => '使用 ' + p.label));
  }

  @Builder
  Routing(kind: string, id: string) {
    LineText({text: kind, dark: this.dark, tone: 'ink', scaleVp: 16})
    Choice({options: this.chosenLabels(), selected: id ? '使用 ' + (provider(this.ws.models, '', id)?.label || '') : '跟随默认',
      dark: this.dark, select: (v: string) => this.change(kind, this.ws.models.profiles.find((p: ModelProfile) =>
        '使用 ' + p.label === v)?.id || '')})
  }

  @Builder
  ListProfiles() {
    SwitchRow({title: '暂停所有模型请求', dark: this.dark, active: this.ws.models.paused,
      note: this.ws.models.paused ? '已暂停。不会发送请求或扣减次数，配置与历史记录保留。' :
        '适用于本机所有空间，包括连接测试、规划、出题与导师。', change: (v: boolean) => this.pauseRequests(v)})
    if (this.result) { Hint({text: this.result, dark: this.dark}) }
    if (!this.ws.models.profiles.length) {
      SectionTitle({title: '使用自己的模型 API', dark: this.dark})
      LineText({text: 'AI 规划、分批出题和导师问答可共用一个兼容接口。无需连接也能制定计划、导入题库和练习。', dark: this.dark, scaleVp: 16})
    }
    Row({space: 10}) {
      Action({label: '添加模型', dark: this.dark, onTap: () => this.ws.go('添加模型')}).layoutWeight(1)
      Action({label: '用量记录', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('模型用量')}).layoutWeight(1)
    }.width('100%')
    ForEach(this.ws.models.profiles, (p: ModelProfile) => { this.Connection(p) }, (p: ModelProfile) => JSON.stringify(p) + this.ws.models.paused)
    if (this.ws.models.profiles.length) {
      SectionTitle({title: '按任务选择连接', dark: this.dark})
      this.Routing('AI 规划', this.ws.models.planning)
      this.Routing('AI 出题', this.ws.models.writing)
      this.Routing('AI 导师', this.ws.models.teaching)
    }
    Hint({text: '仅在确认后调用指定接口。无联网资料检索。模型回复可能不准确，供应商可能保留内容并计费。请确认地址、费用和资料授权。', dark: this.dark})
  }

  @Builder
  UsageList() {
    SectionTitle({title: '本机最近 ' + this.ws.models.recent.length + ' 次调用', dark: this.dark})
    LineText({text: '保留最近 200 条，不记录密钥和请求正文。失败和中断计入当天请求上限。用量由接口返回，实际费用以服务商为准。', dark: this.dark})
    ForEach(this.ws.models.recent.slice(0, this.shown), (u: Usage) => {
      Column({space: 6}) {
        LineText({text: u.kind + ' · ' + u.model, tone: 'ink', dark: this.dark, scaleVp: 16})
        LineText({text: stamp(u.time) + ' · ' + u.ms + ' ms · ' +
          (u.input + u.output ? '输入 ' + u.input + ' / 输出 ' + u.output + ' tokens' : '未返回用量'), dark: this.dark})
        LineText({text: u.outcome, dark: this.dark, tone: u.outcome === '已接收' ? 'accent' : 'warn'})
      }.padding(15).width('100%').borderRadius(17).backgroundColor(panel(this.dark))
    }, (u: Usage) => u.id)
    if (this.shown < this.ws.models.recent.length) {
      Action({label: '加载更多', dark: this.dark, kind: 'soft', onTap: () => { this.shown += 20; }})
    }
  }

  build() {
    Column({space: 13}) {
      if (this.ws.router.page === '模型设置') { this.ListProfiles() }
      else if (this.ws.router.page === '模型用量') { this.UsageList() }
      else { this.Editor() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
