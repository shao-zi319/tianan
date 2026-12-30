import { Note, NoteSource, ChatTurn, Space } from '../domain/Types';
import { cite, chunkOf, saveNote } from '../domain/Library';
import { chatLog } from '../domain/Tutor';
import { summaryRange, summaryNote, SummaryRange, rangeSizes } from '../domain/ConversationSummary';
import { brief, requireThat } from '../domain/Common';
import { provider, ModelProfile, requireModelAccess, canReserve, canSend, cost } from '../domain/Model';
import { inputEstimate, requestBody } from '../domain/Protocol';
import { runModel, ask } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { Workspace } from '../services/Workspace';
import { Action, Field, Hint, ItemRow, LineText, SectionTitle } from './Controls';
import { requestSummary } from './ModelSettings';
import { PreviewData, ModelChoice } from './AIControls';
import { DropChoice } from './DropChoice';

const ROLE: string = '摘要与笔记';

@Component
export struct ConversationSummary {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private end: number = 0;
  @State private at: number = 0;
  @State private sizes: number[] = [];
  @State private sources: NoteSource[] = [];
  @State private current: number = 0;
  @State private selection: SummaryRange | undefined = undefined;
  @State private profile: ModelProfile | undefined = undefined;
  @State private draft: Note | undefined = undefined;
  @State private titleText: string = '';
  @State private body: string = '';

  aboutToAppear(): void {
    if (this.ws.router.page === '摘要依据') {
      const note = this.ws.space.notes.find((n: Note) => n.id === this.ws.router.id);
      this.sources = note?.trace || [];
      this.current = Math.max(0, this.sources.findIndex((r: NoteSource) => r.citation === this.ws.router.detail));
      return;
    }
    const rows = chatLog(this.ws.space, this.ws.router.id);
    this.end = 1 + rows.findIndex((c: ChatTurn) => c.id === this.ws.router.detail);
    this.sizes = rangeSizes(this.end);
    this.at = Math.max(0, this.sizes.indexOf(Math.min(this.end, 6)));
    this.ws.hasEdits = () => !!this.draft;
    this.ws.backHandler = (): boolean => {
      if (this.selection && !this.draft) { this.reset(); return true; }
      return false;
    };
  }

  private reset(): void {
    this.selection = undefined;
    this.profile = undefined;
    this.ws.jump();
  }

  private prepare(): void {
    try {
      requireModelAccess(this.ws.models);
      const p = provider(this.ws.models, ROLE);
      if (!p) { this.ws.toast('请先在模型设置中选择摘要与笔记连接。'); return; }
      const scope = summaryRange(this.ws.space, this.ws.router.id, this.ws.router.detail, this.sizes[this.at]);
      requestBody(p, scope.data);
      canSend(p, 1);
      canReserve(p, cost(p, inputEstimate(scope.data), Math.min(p.limit, scope.data.tokens)));
      this.profile = p;
      this.selection = scope;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private send(range: SummaryRange, p: ModelProfile): void {
    if (this.ws.working) return;
    const space = this.ws.space.id;
    const thread = this.ws.router.id;
    const last = this.ws.router.detail;
    runModel(this.ws, '正在整理会话', false, async (client: ModelProvider) => {
      const active = provider(this.ws.models, ROLE);
      requireThat(active?.id === p.id && active?.endpoint === p.endpoint && active?.model === p.model &&
        JSON.stringify(summaryRange(this.ws.space, thread, last, this.sizes[this.at])) === JSON.stringify(range),
        '模型或会话已变化，请重新预览。');
      const reply = await ask(this.ws, client, p.id, ROLE, range.data);
      client.ensureActive();
      requireThat(this.ws.space.id === space && this.ws.router.id === thread, '会话已变化，未采用本次结果。');
      const note = summaryNote(this.ws.space, thread, last, range, reply.text, reply.model || p.model);
      this.titleText = note.title;
      this.body = note.body;
      this.draft = note;
      this.reset();
    });
  }

  private save(note: Note): void {
    note.title = this.titleText.trim();
    note.body = this.body.trim();
    if (this.ws.commit((s: Space) => saveNote(s, note), '已保存为独立笔记。')) {
      this.draft = undefined;
      this.ws.go('编辑笔记', note.id, '', true);
    }
  }

  @Builder
  References() {
    SectionTitle({title: '当时提供给导师的原文', dark: this.dark})
    if (this.sources.length) {
      DropChoice({title: '问答轮次', tag: 'summary-turn', dark: this.dark,
        labels: this.sources.map((r: NoteSource) => '第 ' + r.turn + ' 轮'), selected: this.current,
        choose: (i: number) => { this.current = i; }})
      ForEach(this.sources.slice(this.current, this.current + 1), (ref: NoteSource) => {
        ItemRow({title: cite(this.ws.space, ref.citation), subtitle: '从第 ' + (ref.offset + 1) + ' 字起',
          dark: this.dark, value: '定位', icon: $r('app.media.ic_book'), tag: 'summary-source', onTap: () => {
            const c = chunkOf(this.ws.space, ref.citation);
            if (c) {
              this.ws.remember(c.id);
              this.ws.go('阅读资料', c.source, c.id, false, ref.offset);
            }
          }})
        LineText({text: brief(chunkOf(this.ws.space, ref.citation)?.text.slice(ref.offset) || '', 600),
          tone: 'ink', scaleVp: 17, dark: this.dark})
      }, (ref: NoteSource) => String(ref.turn))
      Hint({text: '这些是问答时附上的片段。模型补充的内容仍需自行核对。', dark: this.dark})
    } else {
      Hint({text: '没有可定位的原文。', dark: this.dark})
    }
  }

  @Builder
  Choose() {
    SectionTitle({title: '整理到第 ' + this.end + ' 轮为止', dark: this.dark})
    ModelChoice({ws: this.ws, kind: ROLE, dark: this.dark})
    if (this.sizes.length > 1) {
      DropChoice({title: '问答范围', dark: this.dark, tag: 'summary-count', selected: this.at,
        labels: this.sizes.map((n: number) => n === 1 ? '只整理这一轮' :
          '第 ' + (this.end - n + 1) + ' 至 ' + this.end + ' 轮'),
        choose: (i: number) => { this.at = i; }})
    }
    LineText({text: '默认最多取最近 6 轮。可先在会话中翻到早期问答，再整理那一段。摘要可修改，保存为新笔记。', dark: this.dark})
    Action({label: '预览摘要请求', tag: 'summary-preview', dark: this.dark, onTap: () => this.prepare()})
  }

  @Builder
  Preview(range: SummaryRange, profile: ModelProfile) {
    SectionTitle({title: '确认整理 · ' + (range.end - range.start + 1) + ' 轮', action: '重选范围',
      dark: this.dark, onAction: () => this.reset()})
    LineText({text: requestSummary(profile, range.data), dark: this.dark, tone: 'accent'})
    Hint({text: '只发送所选问答文字，其中可能包含个人信息和原文摘录。不另附文件、图片或成绩。服务商可能留存内容并计费。' +
      (range.clipped ? '已截短 ' + range.clipped + ' 轮，每轮问题最多 480 字、回答最多 1500 字。' : ''),
      dark: this.dark, warning: true})
    PreviewData({requests: [range.data], dark: this.dark})
    Action({label: '确认生成摘要', tag: 'summary-send', dark: this.dark, onTap: () => this.send(range, profile)})
  }

  @Builder
  Edit(note: Note) {
    SectionTitle({title: '核对摘要', dark: this.dark})
    LineText({text: '请修正遗漏或误解。保存后可以在「引用与更多操作」回看当时提供的原文。', dark: this.dark})
    Field({title: '标题', value: this.titleText, max: 160, dark: this.dark, edit: (v: string) => { this.titleText = v; }})
    Field({title: '正文', value: this.body, max: 32000, lines: 10, dark: this.dark, edit: (v: string) => { this.body = v; }})
    Action({label: '保存为新笔记', tag: 'summary-save', dark: this.dark, onTap: () => this.save(note)})
  }

  build() {
    Column({space: 14}) {
      if (this.ws.router.page === '摘要依据') { this.References() }
      else if (this.draft) { this.Edit(this.draft) }
      else if (this.profile && this.selection) { this.Preview(this.selection, this.profile) }
      else if (this.end) { this.Choose() }
      else { Hint({text: '这轮问答已移除。', dark: this.dark}) }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}
