import { Workspace } from '../services/Workspace';
import { Space, ChatTurn, Edition, current, topicTitle, newNote, Chunk } from '../domain/Types';
import { appendReply, attachAdvice, chatLog, ContextInput, TUTOR_MODES, tutorRequest, exportChat,
  sessionsMatching } from '../domain/Tutor';
import { ModelProfile, provider } from '../domain/Model';
import { RequestData, requestBody } from '../domain/Protocol';
import { editionOf } from '../domain/Bank';
import { cite, chunkOf } from '../domain/Library';
import { requestSummary } from './ModelSettings';
import { runModel, ask } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { saveText } from '../services/Files';
import { dateKey, stamp, brief, uid } from '../domain/Common';
import { ReviewText } from '../pages/ReviewText';
import { ModelChoice, SourceChoice, PreviewData } from './AIControls';
import { TopicPicker } from './BankImport';
import { Action, Field, Hint, Choice, SectionTitle, SwitchRow, ItemRow, LineText, ink, panel, accent, pale } from './Controls';

@Component
export struct TutorViews {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State query: string = '';
  @State mode: string = '';
  @State prompt: string = '';
  @State topic: string = '';
  @State citation: string = '';
  @State written: string = '';
  @State question: Edition | undefined = undefined;
  @State turns: ChatTurn[] = [];
  @State threads: ChatTurn[] = [];
  @State sent: boolean = false;
  @State includeHistory: boolean = false;
  @State prepared: RequestData | undefined = undefined;
  @State selected: ModelProfile | undefined = undefined;
  @State limit: number = 16;
  @State expanded: boolean = false;
  @State resultError: string = '';
  private fixedMode: boolean = false;
  private input: ContextInput | undefined = undefined;

  aboutToAppear(): void {
    if (this.ws.router.page === '导师会话') {
      this.threads = sessionsMatching(this.ws.space, '');
      return;
    }
    this.mode = this.ws.tutorMode || '分步讲解';
    this.topic = this.ws.tutorTopic;
    this.citation = this.ws.tutorCitation;
    this.written = this.ws.tutorAnswer.replace('（含手写）', '').slice(0, 6000);
    if (this.ws.tutorQuestion) this.question = editionOf(this.ws.space, this.ws.tutorQuestion);
    this.fixedMode = ['只给提示', '答后讲解', '评阅作答'].includes(this.mode) && !!this.ws.tutorSession;
    this.refresh();
    this.sent = !!this.turns.length;
    if (!this.sent) this.prompt = this.suggestion();
    const written = this.written;
    this.ws.hasEdits = () => !this.sent && ((!!this.prompt.trim() && this.prompt !== this.suggestion()) || this.written !== written);
    this.ws.backHandler = (): boolean => {
      if (this.prepared) { this.cancelPreview(); return true; }
      return false;
    };
  }

  private refresh(): void { this.turns = chatLog(this.ws.space, this.ws.router.id).reverse(); }

  private suggestion(): string {
    if (this.mode === '只给提示') return '先给我一个思考方向，不要告诉我答案。';
    if (this.mode === '答后讲解') return '请解释这道题的思路和容易出错的地方。';
    if (this.mode === '评阅作答') return '请对照参考答案，指出作答中的得分点和遗漏。';
    if (this.mode === '依据资料') return '请根据这段原文解释关键概念。';
    if (this.mode === '快速复习') return '请提炼要点，然后问我一个问题。';
    if (this.topic) return '请用一个例子解释' + topicTitle(this.ws.space, this.topic) + '。';
    return '';
  }

  private continueThread(c: ChatTurn): void {
    this.ws.tutorSession = '';
    this.ws.tutorAnswer = '';
    this.ws.tutor('分步讲解', c.topic, c.citation, c.key, c.thread);
  }

  private preview(): void {
    try {
      this.resultError = '';
      const p = provider(this.ws.models, 'AI 导师');
      if (!p) { this.ws.toast('请先在模型设置中选择连接。'); return; }
      const input: ContextInput = { thread: this.ws.router.id, topic: this.topic, citation: this.citation,
        session: this.ws.tutorSession, key: this.question?.key || '', prompt: this.prompt,
        answer: this.written, mode: this.mode, history: this.includeHistory };
      const data = tutorRequest(this.ws.space, input);
      requestBody(p, data);
      this.input = input;
      this.selected = p;
      this.prepared = data;
      this.getUIContext().getFocusController().clearFocus();
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private cancelPreview(): void {
    this.prepared = undefined;
    this.selected = undefined;
    this.input = undefined;
    this.ws.jump();
  }

  private async send(p: ModelProfile, data: RequestData): Promise<void> {
    const input = this.input;
    if (!input || this.ws.working) return;
    await runModel(this.ws, '正在等待导师回复', false, async (client: ModelProvider) => {
      const reply = await ask(this.ws, client, p.id, 'AI 导师', data);
      client.ensureActive();
      if (!this.ws.commit((s: Space) => { appendReply(s, input, reply.text, reply.model || p.model); })) return;
      this.ws.tutorCitation = input.citation;
      this.ws.tutorTopic = input.topic;
      this.ws.tutorMode = input.mode;
      this.prompt = '';
      this.includeHistory = false;
      this.refresh();
      this.sent = true;
      this.cancelPreview();
    });
  }

  private note(c: ChatTurn, card: boolean): void {
    const n = newNote(c.topic, c.citation, c.key);
    n.body = c.answer.slice(0, 32000);
    n.title = brief(c.prompt, 120);
    n.card = card;
    this.ws.pendingNote = n;
    this.ws.go('编辑笔记');
    if (c.answer.length > n.body.length) this.ws.toast('笔记已截取前 32000 字，完整回复留在原会话。');
  }

  private saveAdvice(c: ChatTurn): void {
    if (this.ws.commit((s: Space) => attachAdvice(s, this.ws.tutorSession, c), '已附在本次作答中。自评分保持不变。')) this.ws.pop();
  }

  private export(id: string): void {
    this.ws.run('正在导出会话', async () => {
      if (await saveText('导师会话-' + dateKey() + '.md', exportChat(this.ws.space, id))) this.ws.toast('已导出本地会话');
    });
  }

  private remove(id: string): void {
    this.getUIContext().showAlertDialog({title: '删除本机会话？', message: '已保存的笔记和已附在作答中的建议仍会保留。',
      primaryButton: {value: '保留', action: () => {}}, secondaryButton: {value: '删除会话', action: () => {
        if (this.ws.commit((s: Space) => { s.chats = s.chats.filter((c: ChatTurn) => c.thread !== id); })) this.ws.pop();
      }}});
  }

  private source(c: ChatTurn): void {
    const chunk = chunkOf(this.ws.space, c.citation);
    if (chunk) this.ws.go('阅读资料', chunk.source, chunk.id);
  }

  @Builder
  Sessions() {
    Action({label: '新建对话', dark: this.dark, onTap: () => this.ws.tutor('分步讲解')})
    ModelChoice({ws: this.ws, dark: this.dark, kind: 'AI 导师'})
    SectionTitle({title: '本空间的会话', dark: this.dark})
    Field({hint: '搜索提问、回答或知识点', value: this.query, dark: this.dark, edit: (v: string) => {
      this.query = v; this.limit = 16; this.threads = sessionsMatching(this.ws.space, this.query);
    }})
    if (!this.threads.length) {
      Hint({text: this.query ? '没有匹配的对话。' : '可从资料片段、学习任务和题目进入。已保存的回复可随时离线重读。', dark: this.dark})
    }
    ForEach(this.threads.slice(0, this.limit), (c: ChatTurn) => {
      ItemRow({title: brief(c.prompt, 60), subtitle: stamp(c.time) + ' · ' + brief(c.answer), dark: this.dark,
        icon: $r('app.media.ic_review'), onTap: () => this.continueThread(c)})
    }, (c: ChatTurn) => c.id)
    if (this.threads.length > this.limit) {
      Action({label: '加载更多', kind: 'soft', dark: this.dark, onTap: () => { this.limit += 16; }})
    }
  }

  @Builder
  Answer(c: ChatTurn) {
    Column({space: 13}) {
      LineText({text: c.prompt, dark: this.dark, tone: 'ink', scaleVp: 17})
      Divider()
      LineText({text: c.model + ' · ' + stamp(c.time), dark: this.dark, tone: 'accent'})
      ReviewText({content: c.answer, dark: this.dark, textSize: 16})
      if (c.citation) {
        ItemRow({title: '提供给模型的片段', subtitle: cite(this.ws.space, c.citation), dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => this.source(c)})
        LineText({text: '请对照原文核实。超出片段的内容属于模型补充。', dark: this.dark, tone: 'warn'})
      } else {
        LineText({text: '模型补充 · 未发送资料，未检索网络来源。', dark: this.dark, tone: 'warn'})
      }
      Row({space: 8}) {
        Action({label: '笔记草稿', kind: 'soft', dark: this.dark, onTap: () => this.note(c, false)}).layoutWeight(1)
        Action({label: '制成卡片', kind: 'neutral', dark: this.dark, onTap: () => this.note(c, true)}).layoutWeight(1)
      }.width('100%')
      if (c.key && this.ws.tutorSession && this.mode === '评阅作答') {
        Action({label: '将建议附到作答，不改分', dark: this.dark, onTap: () => this.saveAdvice(c)})
      }
    }.width('100%').padding(17).borderRadius(18).backgroundColor(panel(this.dark))
  }

  @Builder
  Reading() {
    SectionTitle({title: '导师回复', dark: this.dark, action: this.fixedMode ? '回到题目' : '继续追问',
      onAction: () => { if (this.fixedMode) this.ws.pop(); else { this.sent = false; this.ws.jump(); } }})
    if (this.mode === '只给提示' && this.fixedMode) {
      Hint({text: '本题已记为用过提示。完成练习后可再做一道变式，检验独立掌握程度。', dark: this.dark})
    }
    ForEach(this.turns.slice(0, this.expanded ? Math.min(this.limit, this.turns.length) : 1), (c: ChatTurn) => {
      this.Answer(c)
    }, (c: ChatTurn) => c.id)
    if (this.turns.length > 1) {
      Action({label: this.expanded ? '收起较早消息' : '查看前面的 ' + (this.turns.length - 1) + ' 轮对话',
        kind: 'text', dark: this.dark, onTap: () => { this.expanded = !this.expanded; }})
      if (this.expanded && this.limit < this.turns.length) {
        Action({label: '继续加载', kind: 'soft', dark: this.dark, onTap: () => { this.limit += 8; }})
      }
    }
    Action({label: this.fixedMode ? '再问一次' : '继续追问', dark: this.dark, onTap: () => {
      this.sent = false; this.ws.jump();
    }})
    if (this.topic && !this.ws.tutorSession) {
      Action({label: '练习这个知识点', dark: this.dark, kind: 'soft', onTap: () => this.ws.compose('综合', '', this.topic)})
    }
    Row({space: 10}) {
      Action({label: '导出会话', kind: 'neutral', dark: this.dark, onTap: () => this.export(this.ws.router.id)}).layoutWeight(1)
      Action({label: '删除会话', kind: 'danger', dark: this.dark, onTap: () => this.remove(this.ws.router.id)}).layoutWeight(1)
    }.width('100%')
  }

  @Builder
  Composer() {
    ModelChoice({ws: this.ws, kind: 'AI 导师', dark: this.dark})
    if (this.fixedMode) {
      SectionTitle({title: this.mode, dark: this.dark})
    } else {
      Choice({options: TUTOR_MODES, selected: this.mode, dark: this.dark, select: (v: string) => {
        const old = this.suggestion();
        this.mode = v;
        if (!this.prompt || this.prompt === old) this.prompt = this.suggestion();
      }})
    }
    if (this.question) {
      Column({space: 7}) {
        LineText({text: topicTitle(this.ws.space, this.topic) + ' · 题目 v' + this.question.revision, tone: 'accent', dark: this.dark})
        LineText({text: brief(this.question.stem, 160), dark: this.dark, tone: 'ink'})
        if (this.mode === '只给提示') {
          LineText({text: '只发送题干、选项和你选择的上下文。收到提示后不计入独立掌握证据。', dark: this.dark, tone: 'warn'})
        }
      }.width('100%').padding(14).borderRadius(16).backgroundColor(panel(this.dark))
      if (this.mode !== '只给提示' && this.fixedMode) {
        Field({title: '作答文字', hint: '如有手写，请补充关键过程', value: this.written, max: 6000, lines: 3, dark: this.dark,
          edit: (v: string) => { this.written = v; }})
        LineText({text: '不发送题图和手写图片。评阅只基于可见文字，成绩由你自评。', dark: this.dark})
      }
    } else if (current(this.ws.space).topics.length) {
      LineText({text: '知识点 · 可选', dark: this.dark})
      TopicPicker({options: current(this.ws.space).topics, chosen: [this.topic], dark: this.dark, multiple: false,
        change: (ids: string[]) => {
          const old = this.suggestion();
          this.topic = ids[0] || '';
          if (!this.prompt || this.prompt === old) this.prompt = this.suggestion();
        }})
    }
    Field({title: '想请教的问题', hint: '写下问题、遇到的困难或想核对的步骤', max: 3000, lines: 4,
      value: this.prompt, dark: this.dark, edit: (v: string) => { this.prompt = v; }})
    if (this.turns.length && this.mode !== '只给提示') {
      SwitchRow({title: '附上最近两轮问答', note: '仅取本会话的提问和回答，过长会截取。', dark: this.dark,
        active: this.includeHistory, change: (v: boolean) => { this.includeHistory = v; }})
    }
    SourceChoice({ws: this.ws, chosen: this.citation, dark: this.dark, change: (id: string) => { this.citation = id; }})
    Action({label: '预览提问', dark: this.dark, tag: 'preview-message', onTap: () => this.preview()})
    if (this.turns.length) {
      Action({label: '查看已保存的回复', kind: 'neutral', dark: this.dark, onTap: () => { this.sent = true; this.ws.jump(); }})
    }
  }

  @Builder
  Confirm(p: ModelProfile, data: RequestData) {
    SectionTitle({title: this.mode + ' · 确认提问', dark: this.dark})
    LineText({text: requestSummary(p, data), dark: this.dark, tone: 'ink', scaleVp: 16})
    Hint({text: (this.question ? '含题干和选项。' : '') + (this.fixedMode && this.mode !== '只给提示' ?
      '含作答文字、参考答案和解析。' : '') + (this.citation ? '含所选原文片段。' : '不附带资料。') +
      (this.includeHistory ? '包含部分会话历史。' : '') + '服务商可能保存内容并计费，请核对后发送。', dark: this.dark, warning: true})
    PreviewData({requests: [data], dark: this.dark})
    Action({label: '确认发送', dark: this.dark, tag: 'send-message', onTap: () => { this.send(p, data); }})
    Action({label: '返回修改', kind: 'neutral', dark: this.dark, onTap: () => this.cancelPreview()})
  }

  build() {
    Column({space: 13}) {
      if (this.ws.router.page === '导师会话') { this.Sessions() }
      else if (this.prepared && this.selected) { this.Confirm(this.selected, this.prepared) }
      else if (this.sent && this.turns.length) { this.Reading() }
      else { this.Composer() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
