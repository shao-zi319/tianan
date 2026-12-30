import { Space, Note } from '../domain/Types';
import { AdviceMemory, AIForm } from '../domain/AIForms';
import { RevisionTopic, revisionTopics, revisionAdvice, applicable, revisionNote, revisionRequest,
  focusLabel } from '../domain/RevisionAdvice';
import { ModelProfile, provider, canReserve, canSend, cost, requireModelAccess } from '../domain/Model';
import { RequestData, requestBody, inputEstimate } from '../domain/Protocol';
import { copy, requireThat, UserError } from '../domain/Common';
import { saveNote } from '../domain/Library';
import { available } from '../domain/Bank';
import { Workspace } from '../services/Workspace';
import { runModel, ask } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { Action, LineText, SectionTitle, Hint, panel } from './Controls';
import { DropChoice } from './DropChoice';
import { requestSummary } from './ModelSettings';
import { PreviewData } from './AIControls';

const ROLE: string = '复习建议';

@Component
export struct RevisionAdvice {
  @ObjectLink @Watch('checkDay') ws: Workspace;
  @Prop dark: boolean = false;
  @State private topics: RevisionTopic[] = [];
  @State private at: number = 0;
  @State private suggestion: AdviceMemory | undefined = undefined;
  @State private next: string = '';
  @State private model: ModelProfile | undefined = undefined;
  @State private preview: RequestData | undefined = undefined;
  private day: string = '';

  aboutToAppear(): void {
    this.refresh(this.ws.router.form?.advice);
    this.ws.captureForm = (): AIForm => ({advice: this.suggestion});
    this.ws.backHandler = (): boolean => {
      if (!this.preview) return false;
      this.reset();
      return true;
    };
  }

  private checkDay(): void {
    if (this.ws.router.page === ROLE && this.day && this.ws.today !== this.day) this.refresh(this.suggestion);
  }

  private refresh(memory?: AdviceMemory): void {
    this.day = this.ws.today;
    this.topics = revisionTopics(this.ws.space, this.day);
    if (!this.topics.length) { this.suggestion = undefined; this.reset(); return; }
    const index = this.topics.findIndex((r: RevisionTopic) => r.topic.id === memory?.topic);
    this.select(Math.max(0, index), memory);
  }

  private reset(): void {
    this.model = undefined;
    this.preview = undefined;
    this.ws.jump();
  }

  private select(index: number, prior?: AdviceMemory): void {
    this.at = index;
    const row = this.topics[index];
    this.suggestion = prior && applicable(this.ws.space, this.day, row, prior) ?
      prior : revisionAdvice(this.ws.space, row, this.day);
    if (this.suggestion.saved && !this.ws.space.notes.some((n: Note) => n.id === this.suggestion?.saved)) {
      const restored = copy(this.suggestion);
      restored.saved = '';
      this.suggestion = restored;
    }
    this.next = this.suggestion.action;
    this.reset();
  }

  private prepare(row: RevisionTopic): void {
    try {
      requireModelAccess(this.ws.models);
      const p = provider(this.ws.models, ROLE);
      if (!p) { this.ws.go('模型设置'); return; }
      const draft = revisionRequest(row);
      requestBody(p, draft);
      canSend(p, 1);
      canReserve(p, cost(p, inputEstimate(draft), Math.min(p.limit, draft.tokens)));
      this.model = p;
      this.preview = draft;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private valid(space: string, memory: AdviceMemory): RevisionTopic {
    const s = this.ws.space;
    const row = revisionTopics(s, this.ws.today).find((r: RevisionTopic) => r.topic.id === memory.topic);
    if (this.ws.router.page !== ROLE || s.id !== space || !row || !applicable(s, this.ws.today, row, memory)) {
      throw new UserError('学习记录已更新，请重新预览。');
    }
    return row;
  }

  private send(p: ModelProfile, draft: RequestData, memory: AdviceMemory): void {
    if (this.ws.working) return;
    const space = this.ws.space.id;
    runModel(this.ws, '正在整理复习建议', false, async (client: ModelProvider) => {
      const row = this.valid(space, memory);
      const active = provider(this.ws.models, ROLE);
      requireThat(active?.id === p.id && active?.model === p.model && active?.endpoint === p.endpoint &&
        JSON.stringify(draft) === JSON.stringify(revisionRequest(row)), '连接或学习记录已变化，请重新预览。');
      const reply = await ask(this.ws, client, p.id, ROLE, draft);
      client.ensureActive();
      const current = this.valid(space, memory);
      const next = revisionAdvice(this.ws.space, current, this.ws.today, reply.text, reply.model || p.model);
      this.suggestion = next;
      this.next = next.action;
      this.reset();
    });
  }

  private save(memory: AdviceMemory): void {
    if (memory.saved) { this.ws.go('编辑笔记', memory.saved); return; }
    try {
      const row = this.valid(this.ws.space.id, memory);
      const note: Note = revisionNote(this.ws.space, this.ws.today, row, memory);
      if (this.ws.commit((s: Space) => saveNote(s, note), '建议已存入本节笔记')) {
        const saved: AdviceMemory = copy(memory);
        saved.saved = note.id;
        this.suggestion = saved;
      }
    } catch (e) { this.ws.fail(e as Error); }
  }

  private start(memory: AdviceMemory): void {
    try {
      const row = this.valid(this.ws.space.id, memory);
      const topic = row.topic.id;
      const action = this.next;
      requireThat(row.actions.includes(action), '当前操作已变化，请重新选择。');
      if (action === '同类变式') this.ws.go('AI 出题', topic, 'drill/' + memory.style + '/' + row.example);
      else if (action === '例题课堂') this.ws.go('互动课堂', topic, 'bank/' + row.example);
      else if (action === '重读本节') this.ws.go('学习台', topic, topic + '///');
      else {
        const kind = action === '巩固错题' ? '错题' : action === '复习到期题' ? '到期' : '综合';
        this.ws.compose(kind, '', topic, Math.min(5, kind === '错题' ? row.record.wrong : kind === '到期' ? row.record.due : 5));
      }
    } catch (e) { this.ws.fail(e as Error); }
  }

  @Builder
  Preview(p: ModelProfile, draft: RequestData, memory: AdviceMemory) {
    SectionTitle({title: '复习建议 · 确认发送', dark: this.dark, action: '返回', onAction: () => this.reset()})
    LineText({text: requestSummary(p, draft), dark: this.dark, tone: 'accent'})
    Hint({text: '仅发送所选知识点名称、汇总数字、历史错因标签和可选操作。不附题干、作答、笔记或教材。服务商可能留存内容并计费。',
      dark: this.dark, warning: true})
    PreviewData({requests: [draft], dark: this.dark})
    Action({label: '确认生成建议', dark: this.dark, tag: 'advice-send', onTap: () => this.send(p, draft, memory)})
  }

  @Builder
  Suggestion(row: RevisionTopic, memory: AdviceMemory) {
    if (this.topics.length > 1) {
      DropChoice({title: '知识点', dark: this.dark, tag: 'advice-topic', selected: this.at,
        labels: this.topics.map((r: RevisionTopic) => r.topic.title + ' · ' + r.record.label),
        choose: (i: number) => this.select(i)})
    } else {
      SectionTitle({title: row.topic.title, dark: this.dark})
    }
    Column({space: 10}) {
      LineText({text: row.record.label + ' · 当前版本', dark: this.dark, tone: 'accent'})
      LineText({text: focusLabel(row.record), dark: this.dark, scaleVp: 17, tone: 'ink'})
      if (row.reasons.length) {
        LineText({text: '曾记录的错因 · ' + row.reasons.join('、'), dark: this.dark})
      }
      LineText({text: '只统计已关联单个知识点的有效题目。辅助作答不能证明已独立掌握。', dark: this.dark})
    }.padding(17).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
    SectionTitle({title: (memory.model ? '模型建议' : '本机建议') + ' · ' + memory.style, dark: this.dark,
      action: memory.saved ? '查看笔记' : '存为笔记', onAction: () => this.save(memory)})
    LineText({text: memory.reason, dark: this.dark, scaleVp: 17, tone: 'ink'})
    LineText({text: '自查 · ' + memory.verify, dark: this.dark})
    if (memory.model) {
      LineText({text: memory.model + ' 建议先做「' + memory.action + '」。建议仅供参考，不会更改掌握度或日程。', tone: 'accent', dark: this.dark})
    }
    DropChoice({title: '接下来', tag: 'advice-action', dark: this.dark, selected: row.actions.indexOf(this.next),
      labels: row.actions, choose: (i: number) => { this.next = row.actions[i]; }})
    Action({label: this.next === '同类变式' ? '按「' + memory.style + '」准备变式' : this.next,
      dark: this.dark, tag: 'advice-start', onTap: () => this.start(memory)})
    if (!this.ws.models.paused && provider(this.ws.models, ROLE)) {
      Action({label: memory.model ? '重新预览 AI 请求' : '预览 AI 复习建议请求', tag: 'advice-preview',
        kind: 'soft', dark: this.dark, onTap: () => this.prepare(row)})
    } else {
      Action({label: '模型设置', kind: 'text', dark: this.dark, onTap: () => this.ws.go('模型设置')})
    }
  }

  build() {
    Column({space: 14}) {
      if (this.suggestion && this.preview && this.model) {
        this.Preview(this.model, this.preview, this.suggestion)
      } else if (this.suggestion && this.topics.length) {
        this.Suggestion(this.topics[this.at], this.suggestion)
      } else {
        Hint({text: '目前没有可分析的作答。请先练习已关联知识点的题，背题和待自评的回答不会算作独立作答。', dark: this.dark})
        if (available(this.ws.space).length) {
          Action({label: '基线诊断', dark: this.dark, onTap: () => this.ws.compose('诊断')})
        } else {
          Action({label: '题库建设', dark: this.dark, onTap: () => this.ws.go('题库建设')})
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
