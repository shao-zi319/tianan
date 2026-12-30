import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { current, Space, Topic, Job, Batch, Edition, topicTitle, TYPES, DIFFICULTY } from '../domain/Types';
import { ModelProfile, provider, remaining } from '../domain/Model';
import { RequestData, inputEstimate } from '../domain/Protocol';
import { PLAN_JOB, BANK_JOB, planningJob, openPlanDraft } from '../domain/PlanningAI';
import { summary, jobOf, writingJob, Target, interruptJob } from '../domain/Jobs';
import { validateRun, runJob } from '../services/JobRunner';
import { brief, stamp, copy, requireThat } from '../domain/Common';
import { coverage, Coverage } from '../domain/Bank';
import { cite } from '../domain/Library';
import { questionName } from '../model/Validation';
import { TopicPicker } from './BankImport';
import { SourceChoice, ModelChoice, PreviewData } from './AIControls';
import { Action, Field, Hint, ItemRow, Choice, LineText, Chip, SectionTitle, panel, ink, accent } from './Controls';

function status(job: Job): string {
  if (job.kind === PLAN_JOB) return job.state;
  const m = summary(job);
  return job.state + ' · ' + m.received + '/' + m.total + ' 题';
}

@Component
export struct AIJobs {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State instructions: string = '';
  @State citation: string = '';
  @State selected: string[] = [];
  @State countText: string = '3';
  @State level: string = '基础';
  @State kinds: string[] = ['single', 'multiple', 'judge'];
  @State paperName: string = '';
  @State batchSize: string = '3 题';
  @State targetMode: string = '指定题量';
  @State gaps: Coverage[] = [];
  @State preview: Job | undefined = undefined;
  @State requests: RequestData[] = [];
  @State chosen: ModelProfile | undefined = undefined;
  @State existing: Job | undefined = undefined;
  @State shown: number = 16;
  private topics: Topic[] = [];

  aboutToAppear(): void {
    this.topics = current(this.ws.space).topics.filter((t: Topic) => !t.skipped);
    if (this.ws.router.page === '任务详情') {
      this.existing = this.ws.space.jobs.find((j: Job) => j.id === this.ws.router.id);
    } else if (this.ws.router.page === BANK_JOB) {
      this.gaps = coverage(this.ws.space).filter((c: Coverage) => c.gap > 0 && !c.topic.skipped);
      const topic = this.topics.find((t: Topic) => t.id === this.ws.router.id) || this.gaps[0]?.topic || this.topics[0];
      if (topic) this.choose([topic.id]);
    }
    this.ws.backHandler = (): boolean => {
      if (!this.preview) return false;
      this.closePreview();
      return true;
    };
  }

  private closePreview(): void {
    this.preview = undefined;
    this.requests = [];
    this.ws.jump();
  }

  private choose(ids: string[]): void {
    this.selected = ids;
    this.citation = '';
    this.paperName = (ids.length === 1 ? topicTitle(this.ws.space, ids[0]) : '知识点补题') + ' · 原创练习';
  }

  private toggle(kind: string): void {
    this.kinds = this.kinds.includes(kind) ? this.kinds.filter((k: string) => k !== kind) : this.kinds.concat([kind]);
  }

  private targets(): Target[] {
    if (this.targetMode === '指定题量') {
      requireThat(this.selected.length === 1, '请先选择知识点。');
      return [{topic: this.selected[0], count: Number(this.countText), citation: this.citation}];
    }
    const targets: Target[] = [];
    this.gaps.forEach((c: Coverage) => {
      if (this.selected.includes(c.topic.id)) targets.push({topic: c.topic.id, count: c.gap, citation: ''});
    });
    return targets;
  }

  private expected(): number {
    return this.gaps.reduce((sum: number, c: Coverage) => sum + (this.selected.includes(c.topic.id) ? c.gap : 0), 0);
  }

  private prepare(old?: Job): void {
    try {
      const job = old || (this.ws.router.page === PLAN_JOB ? planningJob(this.ws.space, this.instructions, this.citation) :
        writingJob(this.paperName, this.targets(), this.kinds, DIFFICULTY.indexOf(this.level) + 1, parseInt(this.batchSize)));
      const profile = provider(this.ws.models, job.kind);
      if (!profile) { this.ws.toast('请先在模型设置中添加或指定连接。'); return; }
      this.requests = validateRun(this.ws, job, profile);
      this.chosen = profile;
      this.preview = job;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private apply(job: Job): void {
    try {
      this.ws.pendingVersion = openPlanDraft(this.ws.space, job);
      this.ws.go('调整目标', 'map');
    } catch (e) { this.ws.fail(e as Error); }
  }

  private cancel(job: Job): void {
    this.getUIContext().showAlertDialog({title: '取消剩余批次？', message: '取消后不再继续此任务，已保存的题目和用量记录保留。',
      primaryButton: {value: '保留', action: () => {}}, secondaryButton: {value: '取消任务', action: () => {
        if (this.ws.commit((s: Space) => interruptJob(jobOf(s, job.id), '用户取消', true))) {
          this.existing = copy(jobOf(this.ws.space, job.id));
        }
      }}});
  }

  private discard(j: Job): void {
    this.getUIContext().showAlertDialog({title: '移除任务记录？', message: '将删除此任务的规划草稿和批次详情。已入库题目和用量记录保留。',
      primaryButton: {value: '保留', action: () => {}}, secondaryButton: {value: '移除', action: () => {
        if (this.ws.commit((s: Space) => { s.jobs = s.jobs.filter((item: Job) => item.id !== j.id); })) this.ws.pop();
      }}});
  }

  private estimate(): number { return this.requests.reduce((n: number, r: RequestData) => n + inputEstimate(r), 0); }
  private limit(p: ModelProfile): number {
    return this.requests.reduce((n: number, r: RequestData) => n + Math.min(r.tokens, p.limit), 0);
  }

  @Builder
  Confirm(j: Job, p: ModelProfile) {
    SectionTitle({title: '确认发送范围', action: '返回修改', dark: this.dark, onAction: () => this.closePreview()})
    Column({space: 9}) {
      LineText({text: j.title, tone: 'ink', dark: this.dark, scaleVp: 19})
      LineText({text: p.label + ' · ' + p.model + '\n' + p.endpoint, dark: this.dark, tone: 'accent'})
      LineText({text: this.requests.length + ' 次串行请求 · 今日可用 ' + remaining(p) + ' 次\n预计输入约 ' + this.estimate() +
        ' tokens · 总输出上限 ' + this.limit(p) + ' tokens', dark: this.dark})
      if (j.kind === BANK_JOB) {
        LineText({text: '只生成剩余 ' + summary(j).remaining + ' 题。正文包含所选知识点名称、模块、能力要求和题型难度。', dark: this.dark})
      } else {
        LineText({text: '正文包含目标名称、预期成绩与能力、基础、范围、现有知识点名称和你的补充要求。', dark: this.dark})
      }
      if (j.batches[0].citation) {
        LineText({text: '附带原文 · ' + cite(this.ws.space, j.batches[0].citation) + '（至多 6000 字）', dark: this.dark})
      } else { LineText({text: '不附带资料原文。', dark: this.dark}) }
    }.width('100%').padding(17).borderRadius(18).backgroundColor(panel(this.dark))
    Hint({text: (p.endpoint.startsWith('http://') ? 'HTTP 不加密。' : '') +
      '服务商可能留存内容并收费。中断后再次请求可能重复计费。请核对内容与目标地址。', warning: true, dark: this.dark})
    PreviewData({requests: this.requests, dark: this.dark})
    Action({label: '确认发送 · ' + this.requests.length + ' 次请求', dark: this.dark,
      tag: 'send-job', onTap: () => { runJob(this.ws, j, p); }})
    Action({label: '暂不发送', kind: 'text', dark: this.dark, onTap: () => this.closePreview()})
  }

  @Builder
  Planning() {
    SectionTitle({title: '为目标拟定知识点', dark: this.dark})
    LineText({text: this.ws.space.title, tone: 'ink', dark: this.dark, scaleVp: 19})
    LineText({text: '模型只拟知识点、前置关系和建议题量。排期由本机根据时间预算计算，确认前不会改变当前计划。', dark: this.dark})
    ModelChoice({ws: this.ws, dark: this.dark, kind: PLAN_JOB})
    if (!current(this.ws.space).goal.verified) {
      Hint({text: '尚未确认考试范围。模型无法查询最新政策，建议引用自己的考试大纲或补充能力目标。', warning: true, dark: this.dark})
    }
    Field({title: '补充要求 · 可选', hint: '例如 我能计算均值，希望学会比较离散程度，先用 4 个知识点入门。',
      value: this.instructions, max: 1600, lines: 4, dark: this.dark, edit: (v: string) => { this.instructions = v; }})
    SourceChoice({ws: this.ws, chosen: this.citation, dark: this.dark, change: (id: string) => { this.citation = id; }})
    Action({label: '预览规划请求', dark: this.dark, onTap: () => this.prepare()})
    Action({label: '手工规划', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('调整目标', 'map')})
    Action({label: '查看历史草稿', kind: 'text', dark: this.dark, onTap: () => this.ws.go('任务中心')})
  }

  @Builder
  Writing() {
    ModelChoice({ws: this.ws, dark: this.dark, kind: BANK_JOB})
    if (!this.topics.length) {
      Hint({text: '请先确认至少一个可学习的知识点，再在该范围内生成题目。', dark: this.dark})
      Action({label: '补充知识点', dark: this.dark, onTap: () => this.ws.go('调整目标', 'map')})
      Action({label: 'AI 辅助规划', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('AI 规划')})
    } else {
      SectionTitle({title: '选择出题范围', dark: this.dark})
      Choice({options: ['指定题量', '按缺口补题'], selected: this.targetMode, dark: this.dark, select: (v: string) => {
        this.targetMode = v;
        this.choose(v === '指定题量' ? [this.topics[0].id] : this.gaps.filter((c: Coverage) =>
          c.gap <= 60).slice(0, 1).map((c: Coverage) => c.topic.id));
      }})
      if (this.targetMode === '指定题量') {
        TopicPicker({options: this.topics, chosen: this.selected, dark: this.dark, multiple: false,
          change: (ids: string[]) => this.choose(ids)})
        Field({title: '目标数量 · 最多 60 题', value: this.countText, numeric: true, max: 2, dark: this.dark,
          edit: (v: string) => { this.countText = v; }})
        SourceChoice({ws: this.ws, dark: this.dark, chosen: this.citation, change: (id: string) => { this.citation = id; }})
      } else {
        if (!this.gaps.length) {
          Hint({text: '已核验题目已达到各知识点目标题量。', dark: this.dark})
        }
        ForEach(this.gaps.slice(0, this.shown), (c: Coverage) => {
          ItemRow({title: c.topic.title, subtitle: '还差 ' + c.gap + ' 题 · 待核验或排除 ' + c.pending,
            value: this.selected.includes(c.topic.id) ? '已选' : '选择', arrow: false, showIcon: false, dark: this.dark,
            onTap: () => this.choose(this.selected.includes(c.topic.id) ?
              this.selected.filter((id: string) => id !== c.topic.id) : this.selected.concat([c.topic.id]))})
        }, (c: Coverage) => c.topic.id)
        if (this.shown < this.gaps.length) {
          Action({label: '更多缺口', kind: 'text', dark: this.dark, onTap: () => { this.shown += 16; }})
        }
        LineText({text: '共 ' + this.expected() + ' 题，单次至多 60 题。按缺口出题不发送原文，请先核验已有题目。', dark: this.dark})
      }
      SectionTitle({title: '题型与难度', dark: this.dark})
      Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
        ForEach(TYPES, (type: string) => {
          Chip({label: questionName(type), active: this.kinds.includes(type), dark: this.dark, onTap: () => this.toggle(type)})
        }, (type: string) => type)
      }.width('100%')
      LineText({text: '按所选题型轮流分配。每道题都需人工核验后才能练习。', dark: this.dark})
      Choice({options: DIFFICULTY, selected: this.level, dark: this.dark, select: (v: string) => { this.level = v; }})
      LineText({text: '单批题量', dark: this.dark})
      Choice({options: ['1 题', '2 题', '3 题', '4 题', '5 题'], selected: this.batchSize, dark: this.dark,
        select: (v: string) => { this.batchSize = v; }})
      Field({title: '新题库名称', value: this.paperName, max: 120, dark: this.dark, edit: (v: string) => { this.paperName = v; }})
      Action({label: '预览出题请求', dark: this.dark, onTap: () => this.prepare()})
      Action({label: '手动出题', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('新建题目', '', this.selected[0] || '')})
    }
  }

  @Builder
  Detail(j: Job) {
    SectionTitle({title: j.title, dark: this.dark})
    LineText({text: status(j) + ' · ' + stamp(j.created) + '\n' + j.model, dark: this.dark, tone: 'accent'})
    if (j.kind === PLAN_JOB && j.state === '已完成') {
      Hint({text: '已验证知识点格式与前置关系。请逐项确认学习范围、估时、依据与题量，再生成并启用日程。', dark: this.dark})
      Action({label: '审阅知识点草稿', dark: this.dark, onTap: () => this.apply(j)})
    }
    if (j.paper) {
      Hint({text: '已接收题目均标记为 AI 原创。核对题干、答案与解析后再逐题启用。', dark: this.dark})
      Action({label: '打开题库核验', dark: this.dark, onTap: () => this.ws.go('题库详情', j.paper)})
    }
    if (summary(j).remaining && j.state !== '已取消') {
      ModelChoice({ws: this.ws, dark: this.dark, kind: j.kind})
      Action({label: '预览剩余 ' + summary(j).calls + ' 批', dark: this.dark, onTap: () => this.prepare(j)})
      Action({label: '取消剩余批次', dark: this.dark, kind: 'neutral', onTap: () => this.cancel(j)})
    }
    SectionTitle({title: '批次详情', action: '模型用量', dark: this.dark, onAction: () => this.ws.go('模型用量')})
    ForEach(j.batches, (b: Batch, i: number) => {
      Column({space: 7}) {
        LineText({text: '第 ' + (i + 1) + ' 批 · ' + (b.topic ? topicTitle(this.ws.space, b.topic) : '知识点规划') +
          ' · ' + b.state + ' ' + b.accepted + '/' + b.count, tone: 'ink', dark: this.dark, scaleVp: 16})
        if (b.citation) { LineText({text: cite(this.ws.space, b.citation), dark: this.dark}) }
        if (b.error) { LineText({text: b.error, dark: this.dark, tone: 'warn'}) }
      }.padding(14).borderRadius(16).backgroundColor(panel(this.dark)).width('100%')
    }, (b: Batch) => b.id + b.state)
    Action({label: '任务中心', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('任务中心', '', '', true)})
    Action({label: '移除任务记录', kind: 'text', dark: this.dark, onTap: () => this.discard(j)})
  }

  @Builder
  Queue() {
    Row({space: 10}) {
      Action({label: PLAN_JOB, dark: this.dark, onTap: () => this.ws.go(PLAN_JOB)}).layoutWeight(1)
      Action({label: BANK_JOB, kind: 'soft', dark: this.dark, onTap: () => this.ws.go(BANK_JOB)}).layoutWeight(1)
    }.width('100%')
    SectionTitle({title: '生成记录', action: '模型用量', dark: this.dark, onAction: () => this.ws.go('模型用量')})
    if (!this.ws.space.jobs.length) {
      Hint({text: '这里保留本空间的规划草稿和出题进度。中断的任务不会自行重发。', dark: this.dark})
    }
    ForEach(this.ws.space.jobs.slice(0, this.shown), (j: Job) => {
      ItemRow({title: j.title, subtitle: status(j) + ' · ' + stamp(j.created), dark: this.dark,
        icon: $r('app.media.ic_review'), tag: 'job-' + j.id, onTap: () => this.ws.go('任务详情', j.id)})
    }, (j: Job) => j.id)
    if (this.shown < this.ws.space.jobs.length) {
      Action({label: '加载更多记录', kind: 'soft', dark: this.dark, onTap: () => { this.shown += 16; }})
    }
  }

  build() {
    Column({space: 13}) {
      if (this.preview && this.chosen) { this.Confirm(this.preview, this.chosen) }
      else if (this.ws.router.page === PLAN_JOB) { this.Planning() }
      else if (this.ws.router.page === BANK_JOB) { this.Writing() }
      else if (this.existing) { this.Detail(this.existing) }
      else { this.Queue() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
