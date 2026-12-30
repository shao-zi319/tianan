import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { Edition, ResponseItem, Session } from '../domain/Types';
import { errorClues, ERROR_REASONS, reviewSteps, ReviewSteps, reviewCard, diagnosisRequest,
  reasonCandidate, ReasonCandidate } from '../domain/ErrorReview';
import { sessionOf } from '../domain/Practice';
import { chunkOf } from '../domain/Library';
import { ModelProfile, provider, requireModelAccess } from '../domain/Model';
import { RequestData, requestBody } from '../domain/Protocol';
import { ask, runModel } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { PreviewData } from './AIControls';
import { requestSummary } from './ModelSettings';
import { Action, Choice, Field, Hint, LineText, accent, dim, edge } from './Controls';

@Component
export struct ErrorReviewPanel {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop q: Edition;
  @Prop item: ResponseItem;
  saveReason: (reason: string) => void = () => {};
  beforeLeave: () => boolean = () => true;
  private session: Session | undefined = undefined;
  @State private editing: boolean = false;
  @State private path: ReviewSteps | undefined = undefined;
  @State private stage: string = '';
  @State private steps: string = '';
  @State private prepared: RequestData | undefined = undefined;
  @State private selected: ModelProfile | undefined = undefined;
  @State private suggestion: ReasonCandidate | undefined = undefined;

  aboutToAppear(): void {
    this.session = sessionOf(this.ws.space, this.ws.router.id);
  }

  private backToEdit(): void {
    this.stage = '过程';
    this.selected = undefined;
    this.prepared = undefined;
    this.suggestion = undefined;
  }

  private dismiss(): void {
    this.backToEdit();
    this.stage = '';
    this.steps = '';
  }

  private confirmReason(value: string): void {
    this.saveReason(value);
    this.editing = false;
    this.dismiss();
  }

  private prepare(): void {
    try {
      const data = diagnosisRequest(this.q, this.item, this.steps);
      requireModelAccess(this.ws.models);
      const p = provider(this.ws.models, '错因诊断');
      if (!p) { this.ws.toast('请先在模型设置中选择错因诊断连接。'); return; }
      requestBody(p, data);
      this.getUIContext().getFocusController().clearFocus();
      this.selected = p;
      this.prepared = data;
      this.stage = '预览';
    } catch (e) { this.ws.fail(e as Error); }
  }

  private send(p: ModelProfile, data: RequestData): void {
    if (this.ws.working || !this.beforeLeave()) return;
    const steps = this.steps;
    runModel(this.ws, '正在对照解题过程', false, async (client: ModelProvider) => {
      const reply = await ask(this.ws, client, p.id, '错因诊断', data);
      client.ensureActive();
      this.suggestion = reasonCandidate(reply.text, steps);
      this.stage = '核对';
      this.prepared = undefined;
      this.selected = undefined;
    });
  }

  private compare(route: ReviewSteps): void {
    if (!this.beforeLeave()) return;
    this.ws.tutorSession = '';
    this.ws.tutorAnswer = '';
    this.ws.tutor('概念对比', route.topic, route.citation, this.q.key, '', route.offset || 0);
  }

  private exercise(rows: Edition[], name: string): void {
    if (this.beforeLeave()) this.ws.start(rows, name, '刷题');
  }

  private relatedTitle(rows: Edition[]): string {
    return (rows.every((x: Edition) => x.origin === 'AI 变式') ? '练变式' : '同知识点') + ' · ' + rows.length + ' 题';
  }

  @Builder
  Next(route: ReviewSteps) {
    Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
      if (route.citation) {
        Action({label: '重读原文', dark: this.dark, compact: true, kind: 'soft', onTap: () => {
          const c = chunkOf(this.ws.space, route.citation);
          if (c && this.beforeLeave()) this.ws.go('阅读资料', c.source, c.id, false, route.offset || 0);
        }})
      }
      if (route.foundation.length) {
        Action({label: '前置练习 · 1 题', dark: this.dark, compact: true, kind: 'soft',
          onTap: () => this.exercise(route.foundation, '前置练习')})
      }
      if (route.related.length) {
        Action({label: this.relatedTitle(route.related), dark: this.dark, compact: true, kind: 'soft',
          onTap: () => this.exercise(route.related, '同知识点练习')})
      }
      if (route.topic && route.variant) {
        Action({label: '用错题生成变式', tag: 'error-variant', dark: this.dark, compact: true, kind: 'soft',
          onTap: () => { if (this.beforeLeave()) this.ws.go('AI 出题', route.topic, 'bank/' + this.q.key); }})
      }
      Action({label: '制成复习卡', dark: this.dark, compact: true, kind: 'soft', onTap: () => {
        if (!this.beforeLeave()) return;
        this.ws.pendingNote = reviewCard(this.q, route);
        this.ws.go('编辑笔记');
      }})
      Action({label: 'AI 概念对比', dark: this.dark, compact: true, kind: 'neutral', onTap: () => this.compare(route)})
    }.width('100%')
    if (!route.foundation.length && !route.related.length) {
      LineText({text: '暂无关联练习。可先保存复习卡，稍后再回忆关键步骤。', dark: this.dark, scaleVp: 13})
    }
  }

  @Builder
  Confirm(p: ModelProfile, data: RequestData) {
    LineText({text: requestSummary(p, data), dark: this.dark, tone: 'ink'})
    Hint({text: '仅发送本题文字、选项、作答文字、参考答案、解析和补充过程。长内容会截短，不附题图、笔迹、笔记或历史。服务商可能留存内容并计费。', dark: this.dark, warning: true})
    PreviewData({requests: [data], dark: this.dark})
    Action({label: '确认发送', tag: 'reason-send', dark: this.dark, onTap: () => this.send(p, data)})
    Action({label: '返回修改', dark: this.dark, kind: 'neutral', onTap: () => this.backToEdit()})
  }

  @Builder
  Suggested(pick: ReasonCandidate) {
    LineText({text: '可能是' + pick.reason + ' · 需你确认', dark: this.dark, tone: 'warn'})
    LineText({text: '你写道「' + pick.quote + '」', dark: this.dark, tone: 'ink'})
    LineText({text: '建议尝试　' + pick.next, dark: this.dark})
    Action({label: '确认本次错因', tag: 'reason-accept', dark: this.dark, onTap: () => this.confirmReason(pick.reason)})
    Row({space: 10}) {
      Action({label: '改为其他', dark: this.dark, compact: true, kind: 'soft', onTap: () => {
        this.dismiss();
        this.editing = true;
      }})
      Action({label: '忽略', dark: this.dark, compact: true, kind: 'neutral', onTap: () => this.dismiss()})
    }
  }

  @Builder
  Assistant() {
    if (this.stage === '过程') {
      LineText({text: '仅凭结果无法确定错因。补充当时的想法或关键步骤，供 AI 提出候选。切题时清空这段文字。', dark: this.dark})
      Field({title: '当时是怎么想的？', hint: '例如，我把题中的半径当作直径，所以先除以 2。', max: 1600,
        value: this.steps, lines: 4, dark: this.dark, edit: (v: string) => { this.steps = v; }})
      if (this.item.text.trim() && !this.steps) {
        Action({label: '填入作答文字', dark: this.dark, kind: 'text', compact: true, onTap: () => {
          this.steps = this.item.text.slice(0, 1600);
        }})
      }
      Action({label: '预览发送内容', tag: 'reason-preview', dark: this.dark, disabled: !this.steps.trim(), onTap: () => this.prepare()})
    } else if (this.stage === '预览' && this.selected && this.prepared) {
      this.Confirm(this.selected, this.prepared)
    } else if (this.stage === '核对') {
      if (this.suggestion) {
        this.Suggested(this.suggestion)
      } else {
        LineText({text: '过程中的依据不足，未记录新错因。', dark: this.dark})
        Action({label: '再补充几步', dark: this.dark, kind: 'soft', onTap: () => this.backToEdit()})
      }
    }
  }

  build() {
    Column({space: 10}) {
      Divider().color(edge(this.dark))
      Text('作答线索 · 本机核对').fontSize(14).fontColor(accent(this.dark))
      LineText({text: this.session ? errorClues(this.q, this.item, this.session) : '', dark: this.dark, tone: 'ink'})
      if (this.item.reason) {
        Text('本次错因　' + this.item.reason).fontSize(14).fontColor(dim(this.dark))
      }
      Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7)}}) {
        if (!this.stage) {
          Action({label: this.editing ? '收起错因' : this.item.reason ? '修改错因' : '记录错因',
            tag: 'reason-edit', dark: this.dark, compact: true, kind: 'neutral', onTap: () => {
              this.path = undefined;
              this.editing = !this.editing;
            }})
          Action({label: this.path ? '收起行动' : '下一步', tag: 'reason-next', dark: this.dark,
            compact: true, kind: 'soft', onTap: () => {
              this.editing = false;
              this.path = this.path ? undefined : reviewSteps(this.ws.space, this.q);
            }})
        }
        Action({label: this.stage ? '关闭 AI 分析' : 'AI 分析', tag: 'reason-ai', dark: this.dark,
          compact: true, kind: 'text', onTap: () => {
            this.path = undefined;
            this.editing = false;
            if (this.stage) this.dismiss();
            else this.backToEdit();
          }})
      }.width('100%')
      if (this.editing) {
        LineText({text: '只记录到本次作答，不改变成绩。再次点选可清除。', dark: this.dark, scaleVp: 13})
        Choice({options: ERROR_REASONS, selected: this.item.reason, dark: this.dark,
          select: (v: string) => this.confirmReason(v === this.item.reason ? '' : v)})
        if (this.item.reason) {
          Action({label: '清除本次错因', dark: this.dark, compact: true, kind: 'text', onTap: () => this.confirmReason('')})
        }
      }
      if (this.path) { this.Next(this.path) }
      this.Assistant()
      Divider().color(edge(this.dark))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
