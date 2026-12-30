import { Workspace } from '../services/Workspace';
import { reviewCase, runChecks } from '../services/PeerRunner';
import { ReviewCase, ReviewPreview, reviewPreview, ReviewBatch, revisedOrigin, revisedPlan, PLAN_PEER, BANK_PEER, LESSON_PEER,
  isSelfReview, reviewContext, ReviewSubject, archivedReviews, jobReview } from '../domain/Collaboration';
import { PeerMark } from '../domain/Types';
import { ModelProfile, provider, roleProfiles, remaining, estimateLabel } from '../domain/Model';
import { RequestData } from '../domain/Protocol';
import { safeText } from '../domain/PlanningAI';
import { Lesson, validateLesson } from '../domain/Lesson';
import { jobOf } from '../domain/Jobs';
import { messageOf, requireThat, brief, stamp } from '../domain/Common';
import { PreviewData } from './AIControls';
import { DropChoice } from './DropChoice';
import { Action, SectionTitle, LineText, Hint, panel } from './Controls';

@Component
export struct PeerReview {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private scope: ReviewCase | undefined = undefined;
  @State private model: ModelProfile | undefined = undefined;
  @State private preview: ReviewPreview | undefined = undefined;
  @State private marks: PeerMark[] = [];
  @State private picked: string[] = [];
  @State private basis: string = '';
  @State private showResults: boolean = false;
  @State private again: boolean = false;
  private priorSelection: Map<string, string> = new Map<string, string>();
  @State private cursor: number = 0;
  @State private calls: number = 0;
  @State private message: string = '';
  @State private problem: boolean = false;
  private options: number[] = [1, 3, 5, 10];

  aboutToAppear(): void {
    if (this.ws.router.detail === 'history') {
      const job = jobOf(this.ws.space, this.ws.router.id);
      let currentKeys: string[] = [];
      try { currentKeys = jobReview(this.ws.space, job).items.map((i: ReviewSubject) => i.key); }
      catch (_) { /* A retired goal or question makes all of this job's results historical. */ }
      this.marks = archivedReviews(job, currentKeys);
      this.message = this.marks.length ? '仅回顾原版本的意见。不会重新发送请求或修改现有内容。' : '暂无历史复核意见。';
      return;
    }
    this.reload();
    this.model = provider(this.ws.models, this.scope?.kind || PLAN_PEER) || this.connections()[0];
    this.ws.backHandler = (): boolean => {
      if (this.basis) { this.basis = ''; this.ws.jump(); return true; }
      if (this.preview) { this.preview = undefined; this.ws.jump(); return true; }
      return false;
    };
  }

  private connections(): ModelProfile[] { return roleProfiles(this.ws.models, '复核'); }

  private reload(focus: string = ''): void {
    try {
      const data = reviewCase(this.ws);
      this.scope = data;
      const byKey = new Map<string, PeerMark>();
      for (const m of data.marks) byKey.set(m.target, m);
      const ordered: PeerMark[] = [];
      for (const item of data.items) {
        const mark = byKey.get(item.key);
        if (mark) ordered.push(mark);
      }
      this.marks = ordered;
      this.cursor = Math.max(0, ordered.findIndex((m: PeerMark) => m.target === focus));
      this.picked = this.picked.filter((key: string) => {
        const current = byKey.get(key);
        return !!current && this.priorSelection.get(key) === current.revision && current.status === '建议修订';
      });
      this.showResults = !!this.marks.length;
      this.again = this.marks.length === data.items.length;
    } catch (e) { this.message = messageOf(e as Error); this.problem = true; }
  }

  private describe(kind: string): string {
    if (kind === PLAN_PEER) return '核对目标、估时与题量。每个考点最多附 3 道题干节选和已引用的教材片段，主要依据最多 800 字，其余各 400 字。不附选项、答案或作答。';
    if (kind === BANK_PEER) return '只发新题题干、选项和关联教材节选。复核模型独立作答，客观题答案在本机比对，主观题留给你判断。';
    return '对照课堂讲解、演示、自测与所选教材、例题题干。不会发送学习记录或你的自测结果。';
  }

  private prepare(): void {
    try {
      if (!this.model) return;
      this.preview = reviewPreview(reviewCase(this.ws), this.model, this.options[this.calls], this.again,
        this.again ? this.marks[this.cursor]?.target || '' : '');
      this.message = '';
      this.ws.jump();
    } catch (e) { this.problem = true; this.message = messageOf(e as Error); }
  }

  private async send(): Promise<void> {
    if (!this.preview || !this.model || this.ws.working) return;
    const focus = this.preview.batches[0].items[0].key;
    await runChecks(this.ws, this.model, this.preview, this.again, (text: string, err: boolean) => {
      this.message = text;
      this.problem = err;
    });
    this.preview = undefined;
    this.reload(focus);
    this.ws.jump();
  }

  private label(item: PeerMark): string {
    return item.status + ' · ' + brief(item.label || '复核意见', 28);
  }

  private toggle(key: string): void {
    this.priorSelection.set(key, this.marks.find((m: PeerMark) => m.target === key)?.revision || '');
    this.picked = this.picked.includes(key) ? this.picked.filter((v: string) => v !== key) : this.picked.concat([key]);
  }

  private openPlan(): void {
    try {
      const job = jobOf(this.ws.space, this.ws.router.id);
      this.ws.pendingVersion = revisedPlan(this.ws.space, job, this.picked);
      this.ws.go('调整目标', 'review', job.id);
    } catch (e) { this.ws.fail(e as Error); }
  }

  private reviseLesson(mark: PeerMark): void {
    const draft = this.ws.reviewLesson();
    if (!draft) return;
    try {
      const unit = JSON.parse(draft.unit) as Lesson;
      requireThat(mark.status === '建议修订' && mark.target === 'lesson', '请重新复核课堂。');
      unit.intro = safeText(mark.revision, 1200);
      unit.origin = revisedOrigin(unit.origin, mark.model);
      draft.revisedOrigin = unit.origin;
      validateLesson(unit);
      draft.revisedIntro = unit.intro;
      this.ws.pop();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private oldText(m: PeerMark): string {
    return this.scope?.items.find((item: ReviewSubject) => item.key === m.target)?.original || '';
  }

  private details(p: ModelProfile, v: ReviewPreview): string {
    return p.label + ' · ' + p.model + '\n' + p.endpoint + '\n' + v.count + ' 项 · 共 ' + v.batches.length +
      ' 批，预计输入 ' + v.input + ' tokens，最大输出合计 ' + v.output + '。今日剩余 ' + remaining(p) + ' 次请求。' +
      (v.remaining ? '其余 ' + v.remaining + ' 项本次不发送。' : '') +
      (p.inputPrice ? '\n' + estimateLabel(p, v.input, v.output) : '可能产生费用。') +
      (p.endpoint.startsWith('http://') ? '\n注意，局域网 HTTP 不加密。' : '');
  }

  @Builder
  Confirm(scope: ReviewCase, p: ModelProfile, v: ReviewPreview) {
    SectionTitle({title: scope.kind + ' · 确认发送', action: '返回修改', dark: this.dark,
      onAction: () => { this.preview = undefined; this.ws.jump(); }})
    Hint({text: this.details(p, v), dark: this.dark, warning: p.endpoint.startsWith('http://')})
    LineText({text: this.describe(scope.kind), tone: 'ink', dark: this.dark})
    PreviewData({requests: v.batches.map((b: ReviewBatch): RequestData => b.data), dark: this.dark})
    Action({label: '确认复核 ' + v.count + ' 项', dark: this.dark, tag: 'peer-send', onTap: () => { this.send(); }})
  }

  @Builder
  Choose(scope: ReviewCase) {
    SectionTitle({title: scope.kind + ' · ' + scope.items.length + ' 项', dark: this.dark})
    LineText({text: '生成模型 · ' + scope.author, tone: 'accent', dark: this.dark})
    LineText({text: this.describe(scope.kind), dark: this.dark, tone: 'ink', scaleVp: 16})
    if (this.model && !this.ws.models.paused) {
      DropChoice({title: '复核连接', tag: 'peer-model', dark: this.dark,
        labels: this.connections().map((p: ModelProfile) => p.label + ' · ' + p.model),
        selected: this.connections().findIndex((p: ModelProfile) => p.id === this.model?.id),
        choose: (i: number) => { this.model = this.connections()[i]; this.message = ''; }})
      Hint({text: isSelfReview(scope, this.model) ? '生成和复核使用同一连接或同名模型。本次属于自查。' :
        '这是另一次请求。使用不同模型仍需人工核实，意见不会自动写入计划或通过题目。', dark: this.dark})
      if (this.again && this.marks.length > 1) {
        DropChoice({title: '重新复核从哪一项开始', tag: 'peer-start', dark: this.dark, selected: this.cursor,
          labels: this.marks.map((m: PeerMark, i: number) => (i + 1) + ' · ' + brief(m.label, 46)),
          choose: (i: number) => { this.cursor = i; this.message = ''; }})
        LineText({text: '从所选项向后复核。只更新成功返回的意见，其他项保持原样。', dark: this.dark})
      }
      if (scope.items.length > 1) {
        DropChoice({title: '本次最多', tag: 'peer-calls', dark: this.dark, selected: this.calls,
          labels: this.options.map((n: number) => n + ' 批'), choose: (i: number) => { this.calls = i; }})
      }
      Action({label: this.again ? '预览重新复核' : '预览复核请求', tag: 'peer-preview', dark: this.dark,
        onTap: () => this.prepare()})
    }
    if (this.marks.length) {
      Action({label: '查看已有意见', kind: 'soft', dark: this.dark, onTap: () => { this.showResults = true; this.ws.jump(); }})
    }
    Action({label: '模型设置', kind: 'text', dark: this.dark, onTap: () => this.ws.go('模型设置')})
  }

  @Builder
  Opinion(scope: ReviewCase, mark: PeerMark) {
    Column({space: 10}) {
      LineText({text: mark.label, tone: 'ink', dark: this.dark, scaleVp: 18})
      LineText({text: mark.status + ' · ' + mark.model + (mark.same ? ' · 同模型自查' : ' · 复核意见'),
        tone: ['通过', '答案一致'].includes(mark.status) ? 'accent' : 'warn', dark: this.dark})
      if (mark.answer) {
        LineText({text: '独立作答 · ' + mark.answer, dark: this.dark, tone: 'ink'})
      }
      LineText({text: mark.reason, dark: this.dark, scaleVp: 16, tone: 'ink'})
      Action({label: '核对本项依据', kind: 'text', compact: true, tag: 'peer-basis', dark: this.dark,
        onTap: () => { this.basis = reviewContext(scope, mark.target); this.ws.jump(); }})
      if (mark.revision && mark.status === '建议修订' && scope.kind !== BANK_PEER) {
        LineText({text: '原文', dark: this.dark})
        LineText({text: this.oldText(mark), dark: this.dark, tone: 'ink'})
        LineText({text: scope.kind === PLAN_PEER ? '建议的学习目标' : '建议的讲解', dark: this.dark, tone: 'accent'})
        LineText({text: mark.revision, dark: this.dark, tone: 'ink'})
        if (scope.kind === PLAN_PEER) {
          Action({label: this.picked.includes(mark.target) ? '已选择 · 取消' : '选用这条建议', dark: this.dark,
            kind: 'soft', tag: 'peer-pick', onTap: () => this.toggle(mark.target)})
        } else {
          Action({label: '采用讲解并试播新草稿', dark: this.dark, tag: 'peer-revise', onTap: () => this.reviseLesson(mark)})
        }
      }
    }.width('100%').padding(17).borderRadius(18).backgroundColor(panel(this.dark))
  }

  @Builder
  Results(scope: ReviewCase) {
    SectionTitle({title: '复核意见 · ' + this.marks.length + ' / ' + scope.items.length, dark: this.dark})
    if (this.marks.length > 1) {
      DropChoice({title: '查看意见', dark: this.dark, tag: 'peer-item', selected: this.cursor,
        labels: this.marks.map((m: PeerMark) => this.label(m)), choose: (i: number) => { this.cursor = i; this.ws.jump(); }})
    }
    this.Opinion(scope, this.marks[this.cursor])
    if (scope.kind === PLAN_PEER) {
      Action({label: this.picked.length ? '带入 ' + this.picked.length + ' 条建议并审阅' : '审阅原提纲',
        tag: 'peer-plan', dark: this.dark, onTap: () => this.openPlan()})
    } else if (scope.kind === BANK_PEER) {
      LineText({text: '答案一致也需要你确认。修改题目会生成新版本，旧意见不再套用。', dark: this.dark})
      Action({label: '查看原答案并核验', tag: 'peer-verify', dark: this.dark, onTap: () =>
        this.ws.go('逐题核验', jobOf(this.ws.space, this.ws.router.id).paper, this.marks[this.cursor].target)})
    } else {
      Action({label: '保留原讲解并返回', kind: 'soft', tag: 'peer-back', dark: this.dark, onTap: () => { this.ws.pop(); }})
    }
    Action({label: this.again ? '重新复核' : '继续复核未完成项', kind: 'text', tag: 'peer-next', dark: this.dark,
      onTap: () => { this.message = ''; this.showResults = false; this.ws.jump(); }})
  }

  @Builder
  History(mark: PeerMark) {
    SectionTitle({title: '历史复核 · ' + this.marks.length + ' 项', dark: this.dark})
    if (this.marks.length > 1) {
      DropChoice({title: '查看意见', dark: this.dark, tag: 'peer-history', selected: this.cursor,
        labels: this.marks.map((m: PeerMark) => this.label(m)), choose: (i: number) => { this.cursor = i; this.ws.jump(); }})
    }
    Column({space: 12}) {
      LineText({text: mark.label, dark: this.dark, tone: 'ink', scaleVp: 18})
      LineText({text: mark.model + (mark.same ? ' · 自查' : ' · 复核') + ' · ' + stamp(mark.time), dark: this.dark})
      LineText({text: mark.status + (mark.answer ? ' · 独立作答 ' + mark.answer : ''), dark: this.dark, tone: 'accent'})
      LineText({text: mark.reason, dark: this.dark, tone: 'ink'})
      if (mark.revision) {
        LineText({text: '当时的建议', dark: this.dark})
        LineText({text: mark.revision, dark: this.dark, tone: 'ink'})
      }
    }.padding(17).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).borderRadius(18)
  }

  build() {
    Column({space: 14}) {
      if (this.message) { Hint({text: this.message, dark: this.dark, warning: this.problem}) }
      if (this.ws.router.detail === 'history' && this.marks.length) { this.History(this.marks[this.cursor]) }
      else if (this.basis) {
        SectionTitle({title: '本项依据', dark: this.dark, action: '返回意见',
          onAction: () => { this.basis = ''; this.ws.jump(); }})
        LineText({text: this.basis, dark: this.dark, tone: 'ink', scaleVp: 17})
      } else if (this.scope && this.preview && this.model) { this.Confirm(this.scope, this.model, this.preview) }
      else if (this.scope && this.showResults && this.marks.length) { this.Results(this.scope) }
      else if (this.scope) { this.Choose(this.scope) }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
