import { DropChoice } from './DropChoice';
import { SelectionAccessibility } from '../pages/SelectionAccessibility';
import { ApiTemplate, API_TEMPLATES, catalogAddress, templateLabel, listingProfile } from '../domain/ProviderCatalog';
import { Workspace } from '../services/Workspace';
import { embed, fetchCatalog, saveConnection, deleteConnection, ask, runModel } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { requestData, RequestData, inputEstimate } from '../domain/Protocol';
import { ModelProfile, estimateLabel, profile, provider, roleProfiles, remaining, endpoint, VECTOR_ROLE, embeddingKey, VECTOR_INPUTS, usageEstimate } from '../domain/Model';
import { copy, stamp, messageOf } from '../domain/Common';
import { Usage } from '../domain/Types';
import { Action, Field, SwitchRow, ItemRow, SectionTitle, Hint, LineText, panel, ink, accent, edge, pale } from './Controls';

export function requestSummary(p: ModelProfile, data: RequestData): string {
  return p.label + ' · ' + p.model + '\n' + p.endpoint + '\n预计输入约 ' + inputEstimate(data) + ' tokens，输出上限 ' +
    Math.min(data.tokens, p.limit) + '。今日剩余 ' + remaining(p) + ' 次。' +
    (p.inputPrice ? '\n' + estimateLabel(p, inputEstimate(data), Math.min(data.tokens, p.limit)) : '') +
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
  @State private service: string = '自定义';
  @State private secretText: string = '';
  @State private showList: boolean = false;
  @State private readyModel: boolean = false;
  @State private manual: boolean = false;
  @State private models: string[] = [];
  @State private filter: string = '';
  @State private firstModel: number = 0;
  @State private info: string = '';
  @State private problem: string = '';
  @State private activeProfile: string = '';
  @State private routingOpen: boolean = false;
  @State private detailsOpen: boolean = false;

  aboutToAppear(): void {
    if (this.ws.router.page === '模型设置' && this.ws.router.detail &&
      this.ws.models.profiles.some((p: ModelProfile) => p.id === this.ws.router.detail)) {
      this.activeProfile = this.ws.router.detail;
    }
    if (this.ws.router.page === '添加模型' && this.ws.router.id === VECTOR_ROLE) this.entry.embedding = true;
    if (this.ws.router.page === '添加模型' && this.ws.router.id === 'same') {
      const base = provider(this.ws.models, '', this.ws.router.detail);
      if (base) {
        this.entry.endpoint = base.endpoint;
        this.entry.local = base.local;
        this.entry.embedding = base.embedding;
        this.entry.vectorBatch = base.vectorBatch;
        this.service = templateLabel(base.endpoint);
      }
    }
    if (this.ws.router.page === '编辑模型') {
      const original = provider(this.ws.models, '', this.ws.router.id);
      if (original) {
        this.entry = copy(original);
        this.service = templateLabel(this.entry.endpoint);
      }
    }
    this.ws.backHandler = (): boolean => {
      if (this.showList && !this.manual && this.models.length) {
        this.showList = false;
        this.ws.jump();
        return true;
      }
      if (this.detailsOpen) { this.detailsOpen = false; this.ws.jump(); return true; }
      if (this.readyModel) { this.readyModel = false; this.ws.jump(); return true; }
      if (this.routingOpen) { this.routingOpen = false; return true; }
      return false;
    };
    const originalText = JSON.stringify(this.entry);
    this.ws.hasEdits = () => !!this.secretText || this.removeKey || JSON.stringify(this.entry) !== originalText;
  }

  aboutToDisappear(): void { this.secretText = ''; }

  private url(): string {
    try { return endpoint(this.entry.endpoint, this.entry.local, !!this.entry.embedding); }
    catch (_) { return ''; }
  }

  private invalidate(): void {
    this.models = [];
    this.readyModel = false;
    this.showList = false;
    this.info = '';
    this.problem = '';
    this.firstModel = 0;
    this.filter = '';
  }

  private changeAddress(value: string): void {
    if (value === this.entry.endpoint) return;
    this.invalidate();
    this.secretText = '';
    this.entry.endpoint = value;
    this.entry.model = '';
    this.manual = false;
  }

  private selectTemplate(t: ApiTemplate): void {
    if (t.label === this.service) return;
    const old = this.service;
    this.service = t.label;
    this.changeAddress(t.base);
    if (t.base) this.entry.local = false;
    if (!this.entry.label.trim() || this.entry.label === old) this.entry.label = t.base ? t.label : '';
  }

  private addressChanged(): boolean {
    const old = provider(this.ws.models, '', this.entry.id);
    return !!old?.credential && this.url() !== old.endpoint;
  }

  private requestList(): void {
    try {
      const form = copy(this.entry);
      const typed = this.secretText.trim();
      const forget = this.removeKey;
      const p = listingProfile(form, provider(this.ws.models, '', form.id), typed, forget);
      const address = catalogAddress(p.endpoint, p.local);
      this.getUIContext().showAlertDialog({title: '获取可用模型？',
        message: address + '\n' + (typed || p.credential ? '将使用此连接的密钥进行验证。' : '此次请求不带密钥。') +
          '只请求模型目录，不发送学习资料或发起对话。' + (p.endpoint.startsWith('http://') ? '\n局域网 HTTP 传输未加密。' : ''),
        primaryButton: {value: '取消', action: () => {}},
        secondaryButton: {value: '确认获取', action: () => {
          this.getUIContext().getFocusController().clearFocus();
          this.invalidate();
          this.manual = false;
          runModel(this.ws, '正在获取模型列表', false, async (client: ModelProvider) => {
            try {
              const ids = await fetchCatalog(this.ws, client, form, typed, forget);
              this.models = ids;
              this.showList = true;
              this.ws.jump();
              this.info = '实时获取 ' + ids.length + ' 个模型 · ' + stamp(Date.now()) + (form.embedding ? '。请选支持向量检索的模型。' : '。请选支持对话的模型。');
            } catch (e) {
              this.problem = messageOf(e as Error);
            }
          });
        }}
      });
    } catch (e) { this.problem = messageOf(e as Error); }
  }

  private results(): string[] {
    const q = this.filter.trim().toLowerCase();
    return q ? this.models.filter((id: string) => id.toLowerCase().includes(q)) : this.models;
  }

  private saveAfterCheck(): void {
    const p = provider(this.ws.models, VECTOR_ROLE);
    if (p && p.id === this.entry.id && (this.url() !== p.endpoint || this.entry.model.trim() !== p.model)) {
      this.confirmSwitch(() => { this.save(); });
    } else this.save();
  }

  private confirmSwitch(accept: () => void): void {
    this.getUIContext().showAlertDialog({ title: '更换向量模型？',
      message: '为防止混用，所有空间的旧向量索引会清除。原资料和学习记录保留。需要时再手动确认重建，可能产生费用。',
      primaryButton: {value: '取消', action: () => {}}, secondaryButton: {value: '确认更换', action: accept} });
  }

  private async save(): Promise<void> {
    if (!this.entry.model.trim() || (this.models.length && !this.manual && !this.models.includes(this.entry.model))) {
      this.ws.toast('请从最新列表选择模型，或按提供商说明手动填写模型 ID。');
      return;
    }
    if (!this.entry.label.trim() || (this.entry.label === this.service &&
      this.ws.models.profiles.some((p: ModelProfile) => p.label === this.entry.label && p.id !== this.entry.id))) {
      this.entry.label = this.suggestedName();
    }
    let ok = false;
    await this.ws.run('正在安全保存连接', async () => {
      await saveConnection(this.ws, this.entry, this.secretText.trim(), this.removeKey);
      ok = true;
    });
    if (ok) {
      this.secretText = '';
      this.ws.connectionSaved(this.entry.id);
      this.ws.toast(this.entry.embedding ? '向量连接已保存。可在资料库建立索引。' : '连接已保存，可测试所选模型是否支持对话。');
    }
  }

  private remove(p: ModelProfile): void {
    this.getUIContext().showAlertDialog({title: '删除「' + p.label + '」？',
      message: '同时移除系统安全资产中的密钥和任务绑定，保留已经保存的学习成果和用量。' +
        (this.ws.models.embedding === p.id ? '本机所有空间的向量索引将清除。' : ''),
      primaryButton: {value: '保留', action: () => {}}, secondaryButton: {value: '确认删除', action: () => {
        this.ws.run('正在移除连接', async () => {
          await deleteConnection(this.ws, p.id);
          this.activeProfile = '';
          this.ws.remember('');
          this.result = '';
        });
      }}});
  }

  private change(kind: string, id: string): void {
    const next = copy(this.ws.models);
    if (kind === '默认') next.selected = id;
    if (kind === 'AI 规划') next.planning = id;
    if (kind === 'AI 导师') next.teaching = id;
    if (kind === 'AI 出题') next.writing = id;
    if (kind === '复核') next.reviewing = id;
    if (kind === '摘要与笔记') next.summarizing = id;
    if (kind === '错因诊断') next.diagnosing = id;
    if (kind === 'AI 课程') next.course = id;
    if (kind === VECTOR_ROLE) next.embedding = id;
    const apply = (): void => {
      try { this.ws.writeModels(next); this.result = ''; }
      catch (e) { this.ws.fail(e as Error); }
    };
    if (embeddingKey(this.ws.models) && embeddingKey(next) !== embeddingKey(this.ws.models)) this.confirmSwitch(apply);
    else apply();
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
      message: p.embedding ? p.model + '\n' + p.endpoint + '\n仅向此接口发送固定文字“向量测试”，检查维度。会使用一次请求额度，可能计费。' +
        (p.local ? 'HTTP 传输不加密。' : '') : requestSummary(p, data) + '\n仅发送固定提示“只回复 OK”和系统说明，不含任何学习资料。可能产生费用。',
      primaryButton: {value: '取消', action: () => {}}, secondaryButton: {value: '确认测试', action: () => {
        this.result = '';
        runModel(this.ws, '正在测试 ' + p.label, false, async (client: ModelProvider) => {
          const start = Date.now();
          if (p.embedding) {
            const vector = await embed(this.ws, client, p.id, '向量测试', ['向量测试']);
            this.result = '向量可用 · ' + (vector.model || p.model) + ' · ' + vector.values[0].length + ' 维 · ' +
              (Date.now() - start) + ' ms';
            this.ws.jump();
            return;
          }
          const reply = await ask(this.ws, client, p.id, '测试连接', data);
          this.result = '已收到有效回复 · ' + (reply.model || p.model) + ' · ' + (Date.now() - start) + ' ms';
          this.ws.jump();
        });
      }}});
  }

  private validText(n: number): string { return n > 0 ? String(n) : ''; }

  private templateOptions(): SelectOption[] {
    return API_TEMPLATES.map((t: ApiTemplate): SelectOption => ({value: t.label}));
  }

  @Builder
  ProviderMenu() {
    Row({space: 12}) {
      Text('模型提供商').fontSize(16).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
      Select(this.templateOptions()).id('provider-menu')
        .value(this.service).selected(API_TEMPLATES.findIndex((t: ApiTemplate) => t.label === this.service))
        .layoutWeight(1).height(46).optionWidth(OptionWidthMode.FIT_TRIGGER)
        .font({size: 16, weight: FontWeight.Medium}).fontColor(accent(this.dark))
        .backgroundColor(pale(this.dark)).menuBackgroundColor(panel(this.dark))
        .optionFontColor(ink(this.dark)).selectedOptionFontColor(accent(this.dark))
        .selectedOptionBgColor(pale(this.dark)).accessibilityText('模型提供商，' + this.service)
        .onSelect((index: number) => {
          this.getUIContext().getFocusController().clearFocus();
          if (API_TEMPLATES[index]) this.selectTemplate(API_TEMPLATES[index]);
        })
    }.padding({left: 16, right: 8, top: 8, bottom: 8}).width('100%').borderRadius(18).backgroundColor(panel(this.dark))
  }

  @Builder
  ModelChoice(value: string) {
    Row({space: 8}) {
      Text(value).fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
        .fontColor(this.entry.model === value ? accent(this.dark) : ink(this.dark))
      if (this.entry.model === value) { Text('✓').fontColor(accent(this.dark)).fontSize(16) }
    }.width('100%').constraintSize({minHeight: 46}).padding({left: 14, right: 14, top: 8, bottom: 8}).borderRadius(12)
      .border({width: 1, color: this.entry.model === value ? accent(this.dark) : edge(this.dark)})
      .accessibilityGroup(true).attributeModifier(new SelectionAccessibility(value, this.entry.model === value))
      .onClick(() => {
        this.getUIContext().getFocusController().clearFocus();
        this.entry.model = value;
        this.readyModel = true;
        this.ws.jump();
        this.showList = false;
        this.manual = false;
        this.filter = '';
        this.firstModel = 0;
      })
  }

  @Builder
  Picker() {
    Row({space: 8}) {
      Text('选择模型').fontSize(17).fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).layoutWeight(1)
      Action({label: this.models.length ? '刷新列表' : '获取模型列表', compact: true,
        tag: 'list-models', kind: 'soft', dark: this.dark, disabled: this.ws.models.paused,
        onTap: () => this.requestList()})
    }.width('100%')
    if (this.ws.models.paused) {
      Hint({text: '模型请求已暂停。可在模型设置中恢复。', dark: this.dark})
    }
    if (this.problem) { Hint({text: this.problem, dark: this.dark, warning: true}) }
    if (this.info) { LineText({text: this.info, dark: this.dark}) }
    if (this.entry.model && !this.manual) {
      ItemRow({title: this.entry.model, subtitle: this.models.length ? '已选择 · 点击可更换' : '当前选择 · 点击获取最新列表',
        showIcon: false, dark: this.dark, onTap: () => {
          if (this.models.length) { this.showList = true; this.ws.jump(); }
          else if (!this.ws.models.paused) this.requestList();
        }})
    }
    if (this.entry.model && !this.manual && this.models.length && !this.models.includes(this.entry.model)) {
      Hint({text: '本次列表未包含之前的模型。请选择可用模型，再保存连接。', warning: true, dark: this.dark})
    }
    if (this.manual) {
      Field({title: '模型 ID', hint: '按服务商给出的 ID 填写', value: this.entry.model, max: 128, dark: this.dark,
        tag: 'ai-model', edit: (v: string) => { this.entry.model = v; }})
    }
    Action({label: this.manual ? '返回模型列表' : '手动填写模型 ID', kind: 'text', compact: true, dark: this.dark,
      onTap: () => { this.manual = !this.manual; this.showList = !!this.models.length; }})
  }

  @Builder
  Candidates() {
    SectionTitle({title: '选择模型', action: '返回连接', dark: this.dark,
      onAction: () => { this.showList = false; this.ws.jump(); }})
    LineText({text: this.info, dark: this.dark})
    if (this.models.length > 4) {
      Field({hint: '搜索模型 ID', value: this.filter, dark: this.dark, tag: 'filter-models',
        edit: (v: string) => { this.filter = v; this.firstModel = 0; }})
    }
    ForEach(this.results().slice(this.firstModel, this.firstModel + 4), (value: string) => {
      this.ModelChoice(value)
    }, (value: string) => value + (this.entry.model === value ? ' selected' : ''))
    if (!this.results().length) { LineText({text: '没有匹配的模型，试试其他关键词。', dark: this.dark}) }
    if (this.results().length > 4) {
      Row({space: 10}) {
        Action({label: '上一页', kind: 'soft', disabled: !this.firstModel, dark: this.dark,
          onTap: () => { this.firstModel = Math.max(0, this.firstModel - 4); }}).layoutWeight(1)
        LineText({text: (this.firstModel / 4 + 1) + ' / ' + Math.ceil(this.results().length / 4), dark: this.dark}).width(76)
        Action({label: '下一页', kind: 'soft', disabled: this.firstModel + 4 >= this.results().length, dark: this.dark,
          onTap: () => { if (this.firstModel + 4 < this.results().length) this.firstModel += 4; }}).layoutWeight(1)
      }.width('100%')
    }
  }

  @Builder
  ConfirmChoice() {
    SectionTitle({title: '确认模型连接', action: '重选模型', dark: this.dark, onAction: () => {
      this.showList = true; this.ws.jump();
    }})
    Column({space: 10}) {
      LineText({text: this.entry.model, scaleVp: 20, tone: 'ink', dark: this.dark})
      LineText({text: this.service + ' · ' + (this.entry.embedding ? '向量检索' : '对话与生成') + '\n' + this.url(),
        tone: 'accent', dark: this.dark})
      LineText({text: (this.secretText || (this.entry.credential && !this.removeKey) ? '密钥由系统安全资产保管' : '未填写密钥') +
        ' · 每日最多 ' + this.entry.daily + ' 次', dark: this.dark})
    }.width('100%').padding(18).backgroundColor(panel(this.dark)).borderRadius(18)
    if (this.url().startsWith('http://')) {
      Hint({text: '局域网 HTTP 传输不加密，请确认网络可信。', dark: this.dark, warning: true})
    }
    Action({label: '保存连接', tag: 'ai-save', dark: this.dark, onTap: () => this.saveAfterCheck()})
    ItemRow({title: '名称、请求与预算', subtitle: this.entry.label || this.suggestedName(), tag: 'model-more',
      dark: this.dark, value: '调整', icon: $r('app.media.ic_settings'), onTap: () => { this.detailsOpen = true; this.ws.jump(); }})
    Action({label: '修改地址与密钥', kind: 'text', dark: this.dark, onTap: () => {
      this.readyModel = false; this.ws.jump();
    }})
  }

  @Builder
  Editor() {
    this.ProviderMenu()
    if (this.ws.router.page === '添加模型') {
      DropChoice({title: '连接用途', labels: ['对话与生成', '向量检索'], tag: 'model-purpose', dark: this.dark,
        selected: this.entry.embedding ? 1 : 0, choose: (i: number) => {
          if (!!this.entry.embedding === (i === 1)) return;
          this.entry.embedding = i === 1;
          this.entry.model = '';
          this.manual = false;
          this.invalidate();
        }})
    }
    if (this.entry.embedding) {
      LineText({text: '请选择支持 Embeddings 的模型。首次保存会选为向量连接，建立索引或查询前仍需确认。', dark: this.dark})
    }
    if (this.service === '自定义') {
      Field({title: 'Base URL 或完整接口地址', hint: '填写服务商提供的 HTTPS 地址', value: this.entry.endpoint, max: 420,
        dark: this.dark, tag: 'ai-endpoint', edit: (v: string) => this.changeAddress(v)})
      SwitchRow({title: '允许本机或局域网 HTTP', active: this.entry.local, dark: this.dark,
        note: '仅限回环地址和私有 IPv4 地址', change: (v: boolean) => {
          this.entry.local = v;
          this.invalidate();
        }})
      if (this.entry.local) {
        Hint({text: 'HTTP 无传输加密，密钥和正文在局域网内可能被读取。仅在可信环境使用。', dark: this.dark, warning: true})
      }
    }
    LineText({text: this.url() || (this.entry.embedding ? '兼容 /v1/embeddings，默认以文本数组发送，可在高级设置改为单条文本。' : '兼容 Chat Completions。只填域名时自动补全 /v1/chat/completions。'),
      dark: this.dark, tone: this.url() ? 'accent' : ''})
    if (this.entry.credential) {
      SwitchRow({title: '清除已保存的密钥', dark: this.dark, active: this.removeKey,
        change: (v: boolean) => { this.removeKey = v; this.secretText = ''; this.invalidate(); }})
    }
    if (!this.removeKey) {
      Field({title: 'API Key', hint: this.addressChanged() ? '地址已更改，请重新输入密钥' :
        this.entry.credential ? '留空保留原密钥' : this.service === '自定义' ? '无需鉴权的服务可留空' : '请输入此平台的密钥',
        secret: true, value: this.secretText, tag: 'ai-key', max: 1024, dark: this.dark,
        edit: (v: string) => { this.secretText = v; this.invalidate(); }})
    }
    LineText({text: '仅保存在系统安全资产中。更换地址后需重新输入。', dark: this.dark})
    this.Picker()
    Action({label: '保存连接', dark: this.dark, tag: 'ai-save', onTap: () => this.saveAfterCheck()})
    ItemRow({title: '连接名称与高级设置', subtitle: (this.entry.label.trim() || this.suggestedName()) +
      ' · 每日最多 ' + this.entry.daily + ' 次', value: '调整', dark: this.dark, tag: 'model-more',
      icon: $r('app.media.ic_settings'), onTap: () => { this.detailsOpen = true; this.ws.jump(); }})
  }

  private suggestedName(): string {
    const base = (this.entry.model.trim() || this.service).slice(0, 40);
    let name = base;
    let suffix = 2;
    while (this.ws.models.profiles.some((other: ModelProfile) => other.id !== this.entry.id && other.label === name)) {
      name = base + ' ' + suffix++;
    }
    return name;
  }

  @Builder
  AdvancedEditor() {
    SectionTitle({title: '连接偏好', action: '返回连接', dark: this.dark, onAction: () => {
      this.detailsOpen = false; this.ws.jump();
    }})
    DropChoice({title: '设置项', labels: ['名称与用量', '参数与预算'], selected: this.advanced ? 1 : 0,
      dark: this.dark, choose: (i: number) => { this.advanced = i === 1; }})
    if (!this.advanced) {
      Field({title: '连接名称', hint: '留空自动取名', value: this.entry.label, max: 48, dark: this.dark,
      tag: 'ai-label', edit: (v: string) => { this.entry.label = v; }})
      if (!this.entry.embedding) {
        SwitchRow({title: '流式对话', note: '使用 SSE 接收导师回复，结构化任务使用完整 JSON', active: this.entry.stream,
          dark: this.dark, change: (v: boolean) => { this.entry.stream = v; }})
      } else {
        DropChoice({title: '向量输入', tag: 'vector-format', dark: this.dark,
          labels: ['文本数组 · 最多 8 段', '文本数组 · 最多 4 段', '文本数组 · 最多 2 段', '文本数组 · 仅 1 段', '单条文本'],
          selected: VECTOR_INPUTS.indexOf(this.entry.vectorBatch ?? 8),
          choose: (i: number) => { this.entry.vectorBatch = VECTOR_INPUTS[i]; }})
        LineText({text: '接口只接受字符串时选「单条文本」。每批一次请求，减小批量可能增加请求次数。已建索引保留。', dark: this.dark})
      }
      Field({title: '每日请求次数 · 所有空间合计', hint: '1 至 500', value: this.validText(this.entry.daily), max: 3,
        numeric: true, dark: this.dark, edit: (v: string) => { this.entry.daily = Number(v); }})
    } else {
      Field({title: '超时秒数', hint: '5 至 600', value: this.validText(this.entry.timeout), numeric: true,
        max: 3, dark: this.dark, edit: (v: string) => { this.entry.timeout = Number(v); }})
      Field({title: '上下文窗口 · tokens', hint: '1024 至 1000000', value: this.validText(this.entry.context), max: 7,
        numeric: true, dark: this.dark, edit: (v: string) => { this.entry.context = Number(v); }})
      if (!this.entry.embedding) {
      Field({title: '每次最大输出 · tokens', hint: '64 至 32768', value: this.validText(this.entry.limit), max: 5,
        numeric: true, dark: this.dark, edit: (v: string) => { this.entry.limit = Number(v); }})
      }
      SectionTitle({title: '估算费用 · 可选', dark: this.dark})
      LineText({text: this.entry.embedding ? '按每百万输入 tokens 计价，留空不估算。' : '输入和输出均按每百万 tokens 计价，和每日预算使用同一货币。留空不估算。图片、缓存和分层价格可能不同。', dark: this.dark})
      Row({space: 12}) {
        Field({title: '输入单价', value: this.entry.inputPrice || '', hint: '例如 1.5', max: 14,
          dark: this.dark, edit: (v: string) => { this.entry.inputPrice = v.trim(); }}).layoutWeight(1)
        if (!this.entry.embedding) {
        Field({title: '输出单价', value: this.entry.outputPrice || '', hint: '例如 5', max: 14,
          dark: this.dark, edit: (v: string) => { this.entry.outputPrice = v.trim(); }}).layoutWeight(1)
        }
      }.width('100%')
      Field({title: '每日金额预算', value: this.entry.dayBudget || '', hint: '留空只限制请求次数', max: 14,
        dark: this.dark, edit: (v: string) => { this.entry.dayBudget = v.trim(); }})
      LineText({text: '按预计输入和最大输出预留，超过预算暂停。无完整用量时保留预估值。更改价格只影响后续请求，无法保证服务商账单不超额。', dark: this.dark})
      LineText({text: '固定串行发送，一次只有一个请求。遇到错误会停止或保留进度，不自动重试。', dark: this.dark})
    }
    Action({label: '完成调整，返回连接', dark: this.dark, onTap: () => {
      this.detailsOpen = false; this.ws.jump();
    }})
  }

  @Builder
  Connection(p: ModelProfile) {
    Column({space: 10}) {
      LineText({text: (p.embedding ? (this.ws.models.embedding === p.id ? '向量检索 · ' : '向量 · ') : this.ws.models.selected === p.id ? '默认 · ' : '') + p.label, scaleVp: 19, dark: this.dark, tone: 'ink'})
      LineText({text: p.model + '\n' + p.endpoint, dark: this.dark, tone: p.endpoint.startsWith('http://') ? 'warn' : ''})
      LineText({text: '今日可用 ' + remaining(p) + ' / ' + p.daily + ' 次 · ' + (p.credential ? '已存密钥' : '无密钥') +
        (p.stream ? ' · 流式对话' : ''), dark: this.dark, tone: 'accent'})
      Row({space: 8}) {
        Action({label: '测试连接', dark: this.dark, disabled: this.ws.models.paused, kind: 'soft', onTap: () => this.test(p)}).layoutWeight(1)
        Action({label: '编辑', kind: 'neutral', dark: this.dark, compact: true,
          onTap: () => this.ws.go('编辑模型', p.id)})
        Action({label: '删除', dark: this.dark, kind: 'danger', compact: true, onTap: () => this.remove(p)})
      }.width('100%')
      Action({label: '同平台再加一个模型', tag: 'model-same', dark: this.dark, kind: 'soft',
        onTap: () => this.ws.go('添加模型', 'same', p.id)})
      if (p.embedding && this.ws.models.embedding !== p.id) {
        Action({label: '用于向量检索', dark: this.dark, kind: 'text', onTap: () => this.change(VECTOR_ROLE, p.id)})
      } else if (!p.embedding && this.ws.models.selected !== p.id) {
        Action({label: '设为默认', dark: this.dark, kind: 'text', onTap: () => this.change('默认', p.id)})
      }
    }.width('100%').padding(16).borderRadius(18).backgroundColor(panel(this.dark))
  }

  private routingOptions(kind: string): string[] {
    return [kind === VECTOR_ROLE ? '仅本机文字搜索' : ['AI 课程', '摘要与笔记', '错因诊断'].includes(kind) ? '跟随导师' : '跟随默认']
      .concat(roleProfiles(this.ws.models, kind).map((p: ModelProfile) => p.label));
  }

  private roleId(kind: string): string {
    const book = this.ws.models;
    if (kind === 'AI 规划') return book.planning;
    if (kind === 'AI 出题') return book.writing;
    if (kind === 'AI 导师') return book.teaching;
    if (kind === 'AI 课程') return book.course || '';
    if (kind === '复核') return book.reviewing || '';
    if (kind === '摘要与笔记') return book.summarizing || '';
    if (kind === '错因诊断') return book.diagnosing || '';
    return book.embedding || '';
  }

  @Builder
  Routing(kind: string) {
    DropChoice({title: kind, tag: 'route-' + kind, labels: this.routingOptions(kind), dark: this.dark,
      selected: 1 + roleProfiles(this.ws.models, kind).findIndex((p: ModelProfile) => p.id === this.roleId(kind)),
      choose: (index: number) => this.change(kind, roleProfiles(this.ws.models, kind)[index - 1]?.id || '')})
  }

  private focused(): number {
    const id = this.activeProfile || this.ws.models.selected;
    return Math.max(0, this.ws.models.profiles.findIndex((p: ModelProfile) => p.id === id));
  }

  @Builder
  ListProfiles() {
    if (!this.routingOpen) {
    SwitchRow({title: '暂停所有模型请求', dark: this.dark, active: this.ws.models.paused,
      note: this.ws.models.paused ? '已暂停。不会发送请求或扣减次数，配置与历史记录保留。' :
        '所有空间生效。包括模型列表、测试、生成、复核和向量检索。', change: (v: boolean) => this.pauseRequests(v)})
    if (this.result) { Hint({text: this.result, dark: this.dark}) }
    if (!this.ws.models.profiles.length) {
      SectionTitle({title: '使用自己的模型 API', dark: this.dark})
      LineText({text: 'AI 规划、分批出题和导师问答可共用一个兼容接口。无需连接也能制定计划、导入题库和练习。', dark: this.dark, scaleVp: 16})
    }
    Row({space: 10}) {
      Action({label: '添加模型', dark: this.dark, onTap: () => this.ws.go('添加模型')}).layoutWeight(1)
      Action({label: '用量记录', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('模型用量')}).layoutWeight(1)
    }.width('100%')
    }
    if (this.ws.models.profiles.length && !this.routingOpen) {
      if (this.ws.models.profiles.length > 1) {
        DropChoice({title: '已保存连接', tag: 'model-profiles', dark: this.dark, selected: this.focused(),
          labels: this.ws.models.profiles.map((p: ModelProfile) => p.label),
          choose: (i: number) => {
            this.activeProfile = this.ws.models.profiles[i].id;
            this.ws.remember(this.activeProfile);
            this.result = '';
          }})
      }
      ForEach(this.ws.models.profiles.slice(this.focused(), this.focused() + 1), (p: ModelProfile) => {
        this.Connection(p)
      }, (p: ModelProfile) => JSON.stringify(p) + this.ws.models.paused + this.ws.models.selected + this.ws.models.embedding)
      ItemRow({title: '按任务选择连接', subtitle: '规划、课程、出题、导师、复核等 8 项', tag: 'model-roles', dark: this.dark,
        value: '调整', icon: $r('app.media.ic_settings'), onTap: () => { this.routingOpen = true; }})
    } else if (this.ws.models.profiles.length) {
      SectionTitle({title: '按任务选择连接', action: '返回连接', dark: this.dark,
        onAction: () => { this.routingOpen = false; }})
      ForEach(['AI 规划', 'AI 出题', 'AI 导师', 'AI 课程', '复核', VECTOR_ROLE, '摘要与笔记', '错因诊断'], (kind: string) => {
        this.Routing(kind)
      }, (kind: string) => kind + '/' + this.roleId(kind))
      LineText({text: '复核会另发一次经你确认的请求。共用同一模型属于自查。向量检索仅列出单独添加的向量连接。复习建议使用错因诊断连接。', dark: this.dark})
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
        if (u.estimate) {
          LineText({text: usageEstimate(u), dark: this.dark})
        }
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
      else if (this.showList && !this.manual && this.models.length) { this.Candidates() }
      else if (this.detailsOpen) { this.AdvancedEditor() }
      else if (this.readyModel) { this.ConfirmChoice() }
      else { this.Editor() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
