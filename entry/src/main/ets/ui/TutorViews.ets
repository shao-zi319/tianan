import { topicOffset } from '../domain/SourcePositions';
import { DropChoice } from './DropChoice';
import { Workspace } from '../services/Workspace';
import { AIForm } from '../domain/AIForms';
import { Space, ChatTurn, Edition, Topic, current, topicTitle, newNote } from '../domain/Types';
import { appendReply, attachAdvice, chatLog, ContextInput, TUTOR_MODES, tutorRequest, exportChat,
  sessionsMatching, acceptReview, reviewMark } from '../domain/Tutor';
import { ModelProfile, provider, requireModelAccess } from '../domain/Model';
import { RequestData, requestBody } from '../domain/Protocol';
import { needsSelf } from '../domain/Practice';
import { Session, ResponseItem } from '../domain/Types';
import { editionOf } from '../domain/Bank';
import { cite, chunkOf } from '../domain/Library';
import { requestSummary } from './ModelSettings';
import { runModel, ask } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { saveText } from '../services/Files';
import { dateKey, stamp, brief } from '../domain/Common';
import { ReviewText } from '../pages/ReviewText';
import { teachingSource, lessonGuide } from '../domain/LessonGuide';
import { TeachingSource } from './TeachingSource';
import { ModelChoice, PreviewData } from './AIControls';
import { TopicPicker } from './BankImport';
import { Action, Field, Hint, Choice, SectionTitle, SwitchRow, ItemRow, LineText, ink, panel, accent } from './Controls';

@Component
export struct TutorViews {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State query: string = '';
  @State mode: string = '';
  @State prompt: string = '';
  @State topic: string = '';
  @State citation: string = '';
  @State private sourceStart: number = 0;
  @State written: string = '';
  @State question: Edition | undefined = undefined;
  @State turns: ChatTurn[] = [];
  @State threads: ChatTurn[] = [];
  @State sent: boolean = false;
  @State sharePreferences: boolean = false;
  @State shareInk: boolean = false;
  @State answerInk: string = '';
  @State includeHistory: boolean = false;
  @State prepared: RequestData | undefined = undefined;
  @State selected: ModelProfile | undefined = undefined;
  @State limit: number = 16;
  @State expanded: boolean = false;
  @State private older: number = 0;
  @State private choosingSource: boolean = false;
  @State private manage: boolean = false;
  @State private focusId: string = '';
  @State private sendingOptions: boolean = false;
  private fixedMode: boolean = false;
  private input: ContextInput | undefined = undefined;
  private session: string = '';
  private originalAnswer: string = '';

  aboutToAppear(): void {
    const form = this.ws.router.form;
    if (this.ws.router.page === '导师会话') {
      this.query = form?.query || '';
      this.limit = form?.shown || 4;
      this.threads = sessionsMatching(this.ws.space, this.query);
      this.focusId = lessonGuide(this.ws.space, this.ws.today).topic;
      this.ws.captureForm = (): AIForm => ({query: this.query, shown: this.limit});
      return;
    }
    const draft = form?.tutor;
    const input = draft?.input;
    this.mode = input?.mode || this.ws.tutorMode || '分步讲解';
    this.topic = input?.topic ?? this.ws.tutorTopic;
    const pick = form?.picks?.[0];
    this.citation = pick?.id || (input?.citation ?? this.ws.tutorCitation);
    this.sourceStart = pick ? pick.offset : input?.sourceOffset ?? this.defaultStart();
    this.session = input?.session ?? this.ws.tutorSession;
    this.originalAnswer = draft?.originalAnswer ?? this.ws.tutorAnswer.replace('（含手写）', '').slice(0, 6000);
    this.written = input?.answer ?? this.originalAnswer;
    const key = input?.key ?? this.ws.tutorQuestion;
    if (key) this.question = editionOf(this.ws.space, key);
    this.fixedMode = ['只给提示', '答后讲解', '评阅作答'].includes(this.mode) && !!this.session;
    if (this.mode === '评阅作答' && this.fixedMode) {
      const r = this.ws.space.sessions.find((a: Session) => a.id === this.session);
      this.answerInk = r?.items.find((a: ResponseItem) => a.key === key && a.checked)?.ink || '';
    }
    this.refresh();
    this.sent = !!this.turns.length && (draft?.reading ?? true);
    this.prompt = input?.prompt ?? (this.sent ? '' : this.suggestion());
    this.sharePreferences = !!input?.preferences && this.ws.hasPlan();
    this.shareInk = !!input?.withInk && !!this.answerInk;
    this.includeHistory = !!input?.history && !!this.turns.length;
    this.expanded = !!draft?.expanded;
    this.limit = draft?.limit || 16;
    this.ws.captureForm = (): AIForm => ({tutor: {input: this.contextInput(), originalAnswer: this.originalAnswer,
      reading: this.sent, expanded: this.expanded, limit: this.limit}});
    this.ws.hasEdits = () => (!!this.prompt.trim() && this.prompt !== this.suggestion()) || this.written !== this.originalAnswer;
    this.ws.backHandler = (): boolean => {
      if (this.prepared) { this.cancelPreview(); return true; }
      if (this.choosingSource) { this.choosingSource = false; this.ws.jump(); return true; }
      if (this.sendingOptions) { this.sendingOptions = false; this.ws.jump(); return true; }
      if (this.manage) { this.manage = false; this.ws.jump(); return true; }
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
    if (!this.topic && !this.question && !this.citation) return '';
    const subject = this.topic ? topicTitle(this.ws.space, this.topic) : this.citation ? '所选片段' : '这个问题';
    if (this.mode === '概念对比') return '请用一组正反例解释' + subject + '和易混淆概念之间的差别。';
    if (this.mode === '引导提问') return '围绕' + subject + '，一次只问一个问题，让我先试着回答。';
    if (this.mode === '检查步骤') return '请列出检查' + subject + '推导过程的关键步骤。';
    if (this.mode === '直接讲解') return '请先说明' + subject + '的核心结论，再给出适用条件。';
    if (this.topic) return '请用一个例子解释' + topicTitle(this.ws.space, this.topic) + '。';
    return '';
  }

  private continueThread(c: ChatTurn): void {
    this.ws.tutorSession = '';
    this.ws.tutorAnswer = '';
    this.ws.tutor('分步讲解', c.topic, c.citation, c.key, c.thread);
  }

  private defaultStart(): number {
    const t = current(this.ws.space).topics.find((x: Topic) => x.id === this.topic);
    if (!this.citation) return 0;
    const last = this.ws.space.chats.slice().reverse().find((c: ChatTurn) => c.thread === this.ws.router.id &&
      c.citation === this.citation);
    if (last) return last.sourceOffset || 0;
    if (this.citation === this.ws.tutorCitation && (this.ws.router.anchor ?? -1) >= 0) return this.ws.router.anchor || 0;
    const key = this.ws.tutorQuestion;
    const item = key ? this.ws.space.questions.find((q: Edition) => q.key === key) : undefined;
    return item && item.citation === this.citation ? item.sourceOffset || 0 : topicOffset(t, this.citation);
  }

  private contextInput(): ContextInput {
    return {sourceOffset: this.sourceStart, thread: this.ws.router.id, topic: this.topic, citation: this.citation,
      session: this.session, key: this.question?.key || '', prompt: this.prompt,
      answer: this.written, mode: this.mode, history: this.includeHistory && this.mode !== '只给提示',
      withInk: this.shareInk && !!this.answerInk, preferences: this.sharePreferences && this.mode !== '只给提示' && this.ws.hasPlan()};
  }

  private preview(): void {
    try {
      requireModelAccess(this.ws.models);
      const p = provider(this.ws.models, 'AI 导师');
      if (!p) { this.ws.toast('请先在模型设置中选择连接。'); return; }
      const input = this.contextInput();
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
      this.originalAnswer = input.answer;
      this.prompt = '';
      this.includeHistory = false;
      this.refresh();
      this.older = 0; this.sent = true;
      this.cancelPreview();
    });
  }

  private note(c: ChatTurn, card: boolean): void {
    const n = newNote(c.topic, c.citation, c.key);
    if (c.sourceOffset) n.sourceOffset = c.sourceOffset;
    n.body = c.answer.slice(0, 32000);
    n.title = brief(c.prompt, 120);
    n.card = card;
    this.ws.pendingNote = n;
    this.ws.go('编辑笔记');
    if (c.answer.length > n.body.length) this.ws.toast('笔记已截取前 32000 字，完整回复留在原会话。');
  }

  private saveAdvice(c: ChatTurn): void {
    if (this.ws.commit((s: Space) => attachAdvice(s, this.session, c), '已附在本次作答中。自评分保持不变。')) this.ws.pop();
  }

  private adopt(c: ChatTurn): void {
    this.getUIContext().showAlertDialog({title: '采用「' + reviewMark(c.answer) + '」作为自评？',
      message: '只修改这份试卷中的本题评分，保留评阅意见和变更记录。可在复盘中重新自评。',
      primaryButton: {value: '再看看', action: () => {}},
      secondaryButton: {value: '确认采纳', action: () => {
        if (this.ws.commit((s: Space) => acceptReview(s, this.session, c), '已记录评阅意见和自评')) this.ws.pop();
      }}});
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
    if (chunk) this.ws.go('阅读资料', chunk.source, chunk.id, false, c.sourceOffset || 0);
  }

  @Builder
  Sessions() {
    if (this.focusId) {
      ItemRow({title: '讲讲「' + topicTitle(this.ws.space, this.focusId) + '」', subtitle: '按本节内容预填问题，发送前可修改',
        icon: $r('app.media.ic_book'), dark: this.dark, tag: 'tutor-focus',
        onTap: () => this.ws.tutor('分步讲解', this.focusId)})
    }
    Action({label: '新建对话', dark: this.dark, onTap: () => this.ws.tutor('分步讲解')})
    ModelChoice({ws: this.ws, dark: this.dark, kind: 'AI 导师'})
    SectionTitle({title: '本空间的会话', dark: this.dark})
    Field({hint: '搜索提问、回答或知识点', value: this.query, dark: this.dark, edit: (v: string) => {
      this.query = v; this.limit = 4; this.threads = sessionsMatching(this.ws.space, this.query);
    }})
    if (!this.threads.length) {
      Hint({text: this.query ? '没有匹配的对话。' : '可从资料片段、学习任务和题目进入。已保存的回复可随时离线重读。', dark: this.dark})
    }
    ForEach(this.threads.slice(this.limit - 4, this.limit), (c: ChatTurn) => {
      ItemRow({title: brief(c.prompt, 60), subtitle: stamp(c.time) + ' · ' + brief(c.answer), dark: this.dark,
        icon: $r('app.media.ic_review'), onTap: () => this.continueThread(c)})
    }, (c: ChatTurn) => c.id)
    if (this.threads.length > this.limit || this.limit > 4) {
      Action({label: this.threads.length > this.limit ? '下一页' : '回到第一页', kind: 'soft', dark: this.dark,
        onTap: () => { this.limit = this.threads.length > this.limit ? this.limit + 4 : 4; this.ws.jump(); }})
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
      if (c.key && this.session && this.mode === '评阅作答') {
        if (this.question && needsSelf(this.question) && reviewMark(c.answer)) {
          Action({label: '采纳建议 · ' + reviewMark(c.answer), dark: this.dark, kind: 'soft', onTap: () => this.adopt(c)})
        }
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
    ForEach(this.turns.slice(this.older, this.older + 1), (c: ChatTurn) => {
      this.Answer(c)
    }, (c: ChatTurn) => c.id)
    if (this.turns.length > 1) {
      Row({space: 8}) {
        Action({label: '上一轮', disabled: this.older + 1 >= this.turns.length, dark: this.dark, kind: 'soft',
          onTap: () => { this.older++; this.ws.jump(); }}).layoutWeight(1)
        LineText({text: (this.turns.length - this.older) + ' / ' + this.turns.length, dark: this.dark}).width(72)
        Action({label: '下一轮', disabled: !this.older, dark: this.dark, kind: 'soft',
          onTap: () => { this.older--; this.ws.jump(); }}).layoutWeight(1)
      }.width('100%')
    }
    if (this.fixedMode) {
      Action({label: '再问一次', dark: this.dark, onTap: () => { this.sent = false; this.ws.jump(); }})
    }
    if (this.topic && !this.session) {
      Action({label: '练习这个知识点', dark: this.dark, kind: 'soft', onTap: () => this.ws.compose('综合', '', this.topic)})
    }
    Action({label: '管理会话', kind: 'text', dark: this.dark,
      onTap: () => { this.manage = true; this.ws.jump(); }})
  }

  @Builder
  Manage() {
    SectionTitle({title: '管理会话', action: '返回', dark: this.dark, onAction: () => { this.manage = false; this.ws.jump(); }})
    if (!this.fixedMode) {
      ItemRow({title: '整理为会话摘要', subtitle: '从当前轮往前选择，整理后可编辑为笔记',
        tag: 'summary-open', icon: $r('app.media.ic_book'), dark: this.dark,
        onTap: () => this.ws.go('会话摘要', this.ws.router.id, this.turns[this.older].id)})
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
      DropChoice({title: '讲解方式', labels: TUTOR_MODES, selected: TUTOR_MODES.indexOf(this.mode),
        dark: this.dark, choose: (i: number) => {
          const old = this.suggestion();
          this.mode = TUTOR_MODES[i];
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
        if (this.answerInk) {
          SwitchRow({title: '附上本题手写图片', note: '仅限支持图片的模型。手写页中插入的图片也会发送，可能增加费用。', active: this.shareInk,
            dark: this.dark, change: (v: boolean) => { this.shareInk = v; }})
          if (this.shareInk) {
            Image(this.answerInk).objectFit(ImageFit.Contain).width('100%').height(210).backgroundColor(Color.White)
          }
        }
        LineText({text: '题干配图不会发送。模型建议需你核对后才能更新成绩。', dark: this.dark})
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
    ItemRow({title: '随问题发送', subtitle: this.citation ? cite(this.ws.space, this.citation) : '不附原文',
      value: this.mode !== '只给提示' && (this.sharePreferences || this.includeHistory) ? '已附上下文' : '选择', dark: this.dark,
      icon: $r('app.media.ic_book'), onTap: () => { this.sendingOptions = true; this.ws.jump(); }})
    Action({label: '预览提问', dark: this.dark, tag: 'preview-message', onTap: () => this.preview()})
    if (this.turns.length) {
      Action({label: '查看已保存的回复', kind: 'neutral', dark: this.dark, onTap: () => { this.older = 0; this.sent = true; this.ws.jump(); }})
    }
  }

  @Builder
  Attachments() {
    SectionTitle({title: '随问题发送', action: '返回', dark: this.dark,
      onAction: () => { this.sendingOptions = false; this.ws.jump(); }})
    if (this.citation) {
      LineText({text: cite(this.ws.space, this.citation), dark: this.dark, tone: 'accent'})
      LineText({text: brief(chunkOf(this.ws.space, this.citation)?.text.slice(this.sourceStart) || '', 160), dark: this.dark})
      Action({label: '不附原文', kind: 'text', dark: this.dark, onTap: () => { this.citation = ''; this.sourceStart = 0; }})
    } else if (this.topic && teachingSource(this.ws.space, this.topic)) {
      Action({label: '选用本节原文', kind: 'soft', dark: this.dark,
        onTap: () => { this.citation = teachingSource(this.ws.space, this.topic); this.sourceStart = this.defaultStart(); }})
    }
    Action({label: '查找相关原文', tag: 'tutor-retrieve', kind: 'soft', dark: this.dark,
      onTap: () => this.ws.go('查找依据', 'AI 导师', this.prompt || (this.topic ? topicTitle(this.ws.space, this.topic) : ''))})
    Action({label: this.citation ? '更换原文' : '从资料库选择', kind: 'neutral', dark: this.dark,
      onTap: () => { this.choosingSource = true; this.ws.jump(); }})
    if (this.ws.hasPlan() && this.mode !== '只给提示') {
      SwitchRow({title: '附上学习偏好', note: current(this.ws.space).goal.preference, dark: this.dark,
        active: this.sharePreferences, change: (v: boolean) => { this.sharePreferences = v; }})
    }
    if (this.turns.length && this.mode !== '只给提示') {
      SwitchRow({title: '附上最近两轮问答', note: '仅取本会话的提问和回答，过长会截取。', dark: this.dark,
        active: this.includeHistory, change: (v: boolean) => { this.includeHistory = v; }})
    }
    Action({label: '完成选择', dark: this.dark, onTap: () => { this.sendingOptions = false; this.ws.jump(); }})
  }

  @Builder
  Confirm(p: ModelProfile, data: RequestData) {
    SectionTitle({title: this.mode + ' · 确认提问', dark: this.dark})
    LineText({text: requestSummary(p, data), dark: this.dark, tone: 'ink', scaleVp: 16})
    Hint({text: (this.question ? '含题干和选项。' : '') + (this.fixedMode && this.mode !== '只给提示' ?
      '含作答文字、参考答案和解析。' : '') + (this.citation ? '含所选原文片段。' : '不附带资料。') +
      (this.input?.history ? '包含部分会话历史。' : '') + '服务商可能保存内容并计费，请核对后发送。', dark: this.dark, warning: true})
    if (data.ink) {
      LineText({text: '将发送这张完整的手写图片，请确认其中没有隐私信息。', tone: 'warn', dark: this.dark})
      Image(data.ink).objectFit(ImageFit.Contain).width('100%').height(320).backgroundColor(Color.White)
    }
    if (this.input?.preferences) { LineText({text: '包含学习偏好。', dark: this.dark}) }
    PreviewData({requests: [data], dark: this.dark})
    Action({label: '确认发送', dark: this.dark, tag: 'send-message', onTap: () => { this.send(p, data); }})
    Action({label: '返回修改', kind: 'neutral', dark: this.dark, onTap: () => this.cancelPreview()})
  }

  build() {
    Column({space: 13}) {
      if (this.ws.router.page === '导师会话') { this.Sessions() }
      else if (this.prepared && this.selected) { this.Confirm(this.selected, this.prepared) }
      else if (this.choosingSource) {
        TeachingSource({ws: this.ws, chosen: this.citation, dark: this.dark, suggestion: teachingSource(this.ws.space, this.topic),
          change: (id: string) => { this.citation = id; this.sourceStart = this.defaultStart(); this.choosingSource = false; this.ws.jump(); },
          close: () => { this.choosingSource = false; this.ws.jump(); }})
      } else if (this.manage) { this.Manage() }
      else if (this.sendingOptions) { this.Attachments() }
      else if (this.sent && this.turns.length) { this.Reading() }
      else { this.Composer() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
