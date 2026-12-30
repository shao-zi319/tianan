import { DropChoice } from './DropChoice';
import { suggestedForm } from '../domain/LessonGuide';
import { Workspace } from '../services/Workspace';
import { Note, Space } from '../domain/Types';
import { generatedNote, noteRequest, NOTE_FORMS, verifyRecall } from '../domain/NoteTools';
import { saveNote, cite } from '../domain/Library';
import { ModelProfile, provider, requireModelAccess } from '../domain/Model';
import { RequestData, requestBody } from '../domain/Protocol';
import { ask, runModel } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { PreviewData } from './AIControls';
import { requestSummary } from './ModelSettings';
import { Action, Field, Hint, LineText, SectionTitle } from './Controls';

@Component
export struct NoteAssistant {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop source: Note;
  close: () => void = () => {};
  @State private form: string = '笔记草稿';
  @State private prepared: RequestData | undefined = undefined;
  @State private selected: ModelProfile | undefined = undefined;
  @State private draft: Note | undefined = undefined;

  registerBack: (fn: () => boolean) => void = () => {};

  aboutToAppear(): void {
    this.form = suggestedForm(this.source);
    this.registerBack((): boolean => {
      if (this.draft) { this.ws.confirmLeave(this.close); return true; }
      if (!this.prepared) return false;
      this.prepared = undefined;
      this.selected = undefined;
      this.ws.jump();
      return true;
    });
  }

  private prepare(): void {
    try {
      requireModelAccess(this.ws.models);
      const p = provider(this.ws.models, '摘要与笔记');
      if (!p) { this.ws.toast('请先在模型设置中选择摘要与笔记连接。'); return; }
      const data = noteRequest(this.ws.space, this.source, this.form);
      requestBody(p, data);
      this.selected = p;
      this.prepared = data;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private send(p: ModelProfile, data: RequestData): void {
    if (this.ws.working) return;
    runModel(this.ws, '正在起草' + this.form, false, async (client: ModelProvider) => {
      const reply = await ask(this.ws, client, p.id, '摘要与笔记', data);
      client.ensureActive();
      this.draft = generatedNote(this.source, this.form, reply.text);
      this.prepared = undefined;
      this.selected = undefined;
      this.ws.jump();
    });
  }

  private saveCopy(n: Note): void {
    if (this.ws.commit((s: Space) => {
      verifyRecall(n);
      saveNote(s, n);
    }, n.card ? '已另存为复习卡片。' : '已另存为笔记。')) {
      this.draft = undefined;
      this.close();
    }
  }

  @Builder
  Confirm(p: ModelProfile, data: RequestData) {
    LineText({text: requestSummary(p, data), dark: this.dark, tone: 'ink'})
    Hint({text: '仅发送标题、正文前 4000 字与所选原文前 3000 字，不附笔迹。服务商可能保留文字并计费。', dark: this.dark, warning: true})
    PreviewData({requests: [data], dark: this.dark})
    Action({label: '确认发送', dark: this.dark, tag: 'note-send', onTap: () => this.send(p, data)})
    Action({label: '返回选择', dark: this.dark, kind: 'neutral', onTap: () => {
      this.prepared = undefined;
      this.selected = undefined;
      this.ws.jump();
    }})
  }

  @Builder
  Draft(n: Note) {
    Hint({text: '请核对模型草稿。保存后会生成独立副本，当前笔记保留。', dark: this.dark, warning: true})
    Field({title: '标题', dark: this.dark, max: 160, value: n.title, edit: (v: string) => { n.title = v; }})
    Field({title: n.cloze ? '填空内容 · 用 {{答案}} 标注' : '正文', dark: this.dark, lines: 8, max: 32000,
      value: n.body, edit: (v: string) => { n.body = v; }})
    LineText({text: n.citation ? cite(this.ws.space, n.citation) : '未提供资料，请核对来源。', dark: this.dark})
    Action({label: n.card ? '另存为复习卡片' : '另存为笔记', dark: this.dark, onTap: () => this.saveCopy(n)})
    Action({label: '放弃草稿', kind: 'neutral', dark: this.dark, onTap: () => this.ws.confirmLeave(this.close)})
  }

  build() {
    Column({space: 14}) {
      SectionTitle({title: this.draft ? '3 / 3　核对草稿' : this.prepared ? '2 / 3　确认整理请求' : '1 / 3　想整理成什么？', dark: this.dark})
      if (this.draft) {
        this.Draft(this.draft)
      } else if (this.selected && this.prepared) {
        this.Confirm(this.selected, this.prepared)
      } else {
        LineText({text: '从当前笔记或关联资料生成草稿。确认后才会发送给你选择的模型。', dark: this.dark})
        DropChoice({title: '生成类型', labels: NOTE_FORMS, selected: NOTE_FORMS.indexOf(this.form),
          dark: this.dark, choose: (i: number) => { this.form = NOTE_FORMS[i]; }})
        LineText({text: '根据本篇笔记推荐「' + suggestedForm(this.source) + '」。' +
          (this.form.endsWith('卡') ? '确认后另存为复习卡片。' : '确认后另存为独立笔记。'), dark: this.dark})
        Action({label: '预览请求', dark: this.dark, tag: 'note-preview', onTap: () => this.prepare()})
        Action({label: '返回编辑', kind: 'neutral', dark: this.dark, onTap: this.close})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
