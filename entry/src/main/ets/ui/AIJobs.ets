import { manualPosition } from '../domain/TextIndex';
import { SupportPicker } from './SupportPicker';
import { topicOffset } from '../domain/SourcePositions';
import { estimateLabel } from '../domain/Model';
import { LengthMetrics } from '@kit.ArkUI';
import { Workspace } from '../services/Workspace';
import { topicExamples, TopicExample, exampleStem } from '../domain/PaperStudy';
import { isLesson } from '../domain/Lesson';
import { studyQuery } from '../domain/PaperPlanning';
import { AIForm, JobForm, SourcePick } from '../domain/AIForms';
import { current, Space, Note, TextLink, Topic, Source, Job, Batch, PeerMark, Edition, Chunk, topicTitle, TYPES, DRILL_STYLES, DIFFICULTY } from '../domain/Types';
import { ModelProfile, provider, remaining } from '../domain/Model';
import { RequestData, inputEstimate } from '../domain/Protocol';
import { DropChoice } from './DropChoice';
import { TopicPicker } from './BankImport';
import { PlanEvidence } from './PlanEvidence';
import { jobPaperIds, paperRange, planCitations, planExcerptLimit, PLAN_JOB, BANK_JOB, planningJob, openPlanDraft, planSuggestions, Suggestions } from '../domain/PlanningAI';
import { draftPaperIds, planCandidates, PaperCandidate } from '../domain/PaperPlanning';
import { PlanPapers } from './PlanPapers';
import { weekMinutes, scopeAlerts } from '../domain/GoalGuide';
import { PLAN_FOCUS, planInstruction, answerOptions } from '../domain/PlanningGuide';
import { connectWriting, summary, jobOf, Target, interruptJob, withReasons, mistakeLabels } from '../domain/Jobs';
import { todayBuild, weakTypes, requiredDrills, DrillFocus, focusFor, fitBatch } from '../domain/BankQueue';
import { bankQueue, emptyBuild, BuildPlan, BuildRow, BuildEstimate, buildEstimate, queueLabel } from '../domain/BankQueue';
import { targetedJob } from '../domain/PaperBuilder';
import { validateRun, runJob } from '../services/JobRunner';
import { stamp, copy, requireThat, brief, messageOf } from '../domain/Common';
import { currentQuestions, Coverage } from '../domain/Bank';
import { cite, searchChunks } from '../domain/Library';
import { questionName } from '../model/Validation';
import { ModelChoice, PreviewData } from './AIControls';
import { Action, Field, Hint, ItemRow, Choice, LineText, Chip, SectionTitle, SwitchRow, panel, ink, accent } from './Controls';

function status(job: Job): string {
  if (job.kind === PLAN_JOB) return job.state + (jobPaperIds(job).length ? ' · ' + paperRange(job) : '');
  const m = summary(job);
  return job.state + ' · ' + m.received + '/' + m.total + ' 题';
}

@Component
export struct AIJobs {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State instructions: string = '';
  @State personalized: boolean = false;
  @State private planPapers: string[] = [];
  @State private choosingPapers: boolean = false;
  @State private planOptions: boolean = false;
  private paperChoices: PaperCandidate[] = [];
  @State planSources: string[] = [];
  @State private offsets: number[] = [];
  @State private lessonKey: string = '';
  @State private drill: string = '';
  @State private support: TextLink | undefined = undefined;
  private addingSupport: boolean = false;
  @State private exampleKey: string = '';
  @State private examples: TopicExample[] = [];
  @State private planStep: number = 0;
  @State private focusIndex: number = 0;
  @State private clarifyAt: number = 0;
  @State private choosingExcerpt: boolean = false;
  @State private customReply: boolean = false;
  @State private customPlan: boolean = false;
  @State replies: string[] = [];
  @State advice: Suggestions = {clarify: [], stages: []};
  @State citation: string = '';
  @State selected: string[] = [];
  @State countText: string = '3';
  @State level: string = '基础';
  @State kinds: string[] = ['single', 'multiple', 'judge'];
  @State paperName: string = '';
  @State batchSize: string = '3 题';
  @State targetMode: string = '指定题量';
  @State gaps: Coverage[] = [];
  @State private buildPlan: BuildPlan = emptyBuild();
  @State private reservedCell: boolean = false;
  @State private todayOnly: boolean = false;
  @State private dailyPlan: BuildPlan = emptyBuild();
  @State private suggestedDrill: DrillFocus | undefined = undefined;
  @State private forced: DrillFocus[] = [];
  @State private callChoices: string[] = [];
  @State private writingStep: string = '范围';
  @State private startAt: number = 0;
  @State private search: string = '';
  @State private linkedSources: boolean = false;
  @State private useReasons: boolean = false;
  @State private selectedBatches: Batch[] = [];
  @State private approvedCount: number = 0;
  @State private batchReason: string = '';
  @State private batchShown: number = 3;
  @State private afterReview: number = 0;
  @State private eligibleReview: number = 0;
  @State private previousReviews: number = 0;
  @State private planWarning: string = '';
  @State private projection: BuildEstimate | undefined = undefined;
  private errorsByTopic: Map<string, DrillFocus[]> = new Map<string, DrillFocus[]>();
  private reasonTopics: Map<string, string[]> = new Map<string, string[]>();
  @State private hasReasons: boolean = false;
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
      if (this.existing && this.existing.kind === BANK_JOB) {
        this.buildPlan = bankQueue(this.ws.space);
        if (this.existing.paper) {
          const pending = currentQuestions(this.ws.space, this.existing.paper).filter((q: Edition) =>
            !q.verified && !this.ws.space.excluded.includes(q.key));
          this.afterReview = pending.length;
          const keys = new Set<string>();
          for (const b of this.existing.batches) {
            for (const key of b.outputs || []) keys.add(key);
          }
          const eligible = new Set<string>(pending.filter((q: Edition) =>
            q.origin.startsWith('AI ') && keys.has(q.key)).map((q: Edition) => q.key));
          this.eligibleReview = eligible.size;
          this.previousReviews = (this.existing.peer || []).filter((m: PeerMark) => !eligible.has(m.target)).length;
        }
      }
      if (this.existing && this.existing.kind === PLAN_JOB) {
        this.advice = planSuggestions(this.existing);
        if (this.existing.state === '已完成') {
          try { openPlanDraft(this.ws.space, this.existing); }
          catch (e) {
            this.planWarning = messageOf(e as Error);
            this.previousReviews = this.existing.peer?.length || 0;
          }
        }
      }
    } else if (this.ws.router.page === PLAN_JOB) {
      this.citation = this.ws.router.detail || '';
      if (this.citation && this.ws.router.id !== 'paper') this.offsets = [this.ws.router.anchor || 0];
      const prior = this.ws.space.jobs.find((j: Job) => j.id === this.ws.router.id && j.kind === PLAN_JOB);
      this.paperChoices = planCandidates(this.ws.space);
      this.planPapers = prior ? jobPaperIds(prior) : draftPaperIds(this.ws.space);
      if (this.ws.router.id === 'paper') {
        this.citation = '';
        this.planPapers = this.paperChoices.some((p: PaperCandidate) => p.id === this.ws.router.detail) ? [this.ws.router.detail] : [];
      }
      if (prior) {
        if (!this.citation && prior.batches.length) {
          try {
            const cites = planCitations(prior.batches[0]);
            this.citation = cites[0] || '';
            this.planSources = cites.slice(1);
            this.offsets = prior.batches[0].offsets?.slice() || [];
          } catch (_) {}
        }
        this.advice = planSuggestions(prior);
        this.replies = this.advice.clarify.map(() => '');
      }
    } else if (this.ws.router.page === BANK_JOB) {
      this.buildPlan = bankQueue(this.ws.space);
      this.reasonTopics = mistakeLabels(this.ws.space);
      this.errorsByTopic = weakTypes(this.ws.space);
      this.dailyPlan = todayBuild(this.ws.space, this.buildPlan, this.ws.today);
      this.gaps = this.buildPlan.rows.map((r: BuildRow) => r.projected).filter((c: Coverage) => c.gap > 0);
      const topic = this.topics.find((t: Topic) => t.id === this.ws.router.id) || this.gaps[0]?.topic || this.topics[0];
      if (topic) this.choose([topic.id]);
      const detail = this.ws.router.detail;
      if (topic && topic.id === this.ws.router.id && (detail.startsWith('bank/') || detail.startsWith('lesson/'))) {
        this.startVariant(topic, detail);
      }
      if (topic && topic.id === this.ws.router.id && detail.startsWith('drill/')) {
        const parts = detail.split('/');
        if (parts.length === 3 && DRILL_STYLES.includes(parts[1])) {
          this.startVariant(topic, 'bank/' + parts[2]);
          if (this.exampleKey) this.drill = parts[1];
        }
      }
      if (detail === 'coverage') {
        this.targetMode = '按缺口补题';
        this.range(this.dailyPlan.count > 0 && this.dailyPlan.count < this.buildPlan.count);
      }
      if (topic && /^cell-\d{1,2}$/.test(detail)) {
        const pos = Number(detail.slice(5));
        this.reservedCell = true;
        const gap = this.gaps.find((c: Coverage) => c.topic.id === topic.id);
        if (gap && pos < gap.cells.length) {
          const missing = (topic.minima?.[pos] || 0) - gap.cells[pos];
          if (missing > 0) {
            this.reservedCell = false;
            this.kinds = [TYPES[Math.floor(pos / DIFFICULTY.length)]];
            this.level = DIFFICULTY[pos % DIFFICULTY.length];
            this.countText = String(Math.min(60, missing));
          }
        }
        if (this.reservedCell) {
          this.targetMode = '按缺口补题';
          this.choose(this.gaps.filter((c: Coverage) => c.topic.id === topic.id).map((c: Coverage) => c.topic.id));
        }
      }
    }
    const form = this.ws.router.form;
    this.shown = form?.shown || 16;
    if (this.ws.router.page === PLAN_JOB || this.ws.router.page === BANK_JOB) {
      const initial = JSON.stringify(this.fields());
      if (form?.job) this.restore(form.job);
      if (form?.picks?.length && form.addingSupport && this.ws.router.page === BANK_JOB) {
        const second = form.picks[0];
        if (second.id === this.citation) this.ws.toast('该段已作为主要原文，请选择其他段落。');
        else this.support = {id: second.id, offset: second.offset};
        this.writingStep = '偏好';
      } else if (form?.picks?.length) {
        this.support = undefined;
        this.citation = form.picks[0].id;
        this.offsets = form.picks.map((pick: SourcePick) => pick.offset);
        if (this.ws.router.page === PLAN_JOB) {
          this.planStep = 2;
          this.planSources = form.picks.slice(1).map((pick: SourcePick) => pick.id);
        } else this.writingStep = '偏好';
      }
      this.ws.hasEdits = () => JSON.stringify(this.fields()) !== initial;
      this.ws.captureForm = (): AIForm => {
        const form = this.fields();
        if (this.ws.router.page === BANK_JOB) form.writingStep = this.writingStep;
        return {job: form, shown: this.shown, addingSupport: this.addingSupport};
      };
    } else if (this.ws.router.page === '任务中心') {
      this.startAt = Math.min(form?.shown || 0, Math.max(0, Math.floor((this.ws.space.jobs.length - 1) / 4) * 4));
      this.ws.captureForm = (): AIForm => ({shown: this.startAt});
    }
    this.ws.backHandler = (): boolean => {
      if (this.choosingPapers) { this.choosingPapers = false; this.ws.jump(); return true; }
      if (this.ws.router.page === BANK_JOB && !this.preview && this.writingStep !== '范围') {
        this.moveBank(this.writingStep === '偏好' || this.writingStep === '选点' ? '范围' : '偏好');
        return true;
      }
      if (this.ws.router.page === PLAN_JOB && this.planStep && !this.preview) {
        if (this.choosingExcerpt) { this.choosingExcerpt = false; this.ws.jump(); }
        else if (this.planStep === 1) this.previousReply();
        else this.movePlanning(this.advice.clarify.length ? 1 : 0);
        return true;
      }
      if (!this.preview) return false;
      this.closePreview();
      return true;
    };
  }

  private fields(): JobForm {
    return {support: this.support, drill: this.drill, lesson: this.lessonKey, example: this.exampleKey, offsets: this.offsets.slice(), planPapers: this.planPapers.slice(), planSources: this.planSources.slice(), planStep: this.planStep, focusIndex: this.focusIndex,
      clarifyAt: this.clarifyAt, replies: this.replies.slice(),
      instructions: this.instructions, personalized: this.personalized, citation: this.citation,
      selected: this.selected.slice(), countText: this.countText, level: this.level, kinds: this.kinds.slice(),
      linkedSources: this.linkedSources, useReasons: this.useReasons, todayOnly: this.todayOnly,
      paperName: this.paperName, batchSize: this.batchSize, targetMode: this.targetMode};
  }

  private restore(form: JobForm): void {
    this.planPapers = form.planPapers?.slice() || this.planPapers;
    this.planSources = form.planSources?.slice() || [];
    this.offsets = form.offsets?.slice() || [];
    this.exampleKey = form.example || '';
    this.lessonKey = form.lesson || '';
    this.drill = form.drill || '';
    this.planStep = form.planStep || 0;
    this.focusIndex = form.focusIndex || 0;
    this.clarifyAt = Math.max(0, Math.min(form.clarifyAt || 0, this.advice.clarify.length - 1));
    this.customPlan = !!form.instructions;
    this.replies = form.replies?.slice() || [];
    this.instructions = form.instructions;
    this.personalized = form.personalized;
    this.selected = form.selected.filter((id: string) => this.topics.some((t: Topic) => t.id === id));
    this.citation = this.selected.length === form.selected.length ? form.citation : '';
    this.support = this.citation ? form.support : undefined;
    this.countText = form.countText;
    this.level = form.level;
    this.kinds = form.kinds.slice();
    this.paperName = form.paperName;
    this.batchSize = form.batchSize;
    this.targetMode = form.targetMode;
    this.linkedSources = !!form.linkedSources;
    this.writingStep = form.writingStep || '范围';
    this.useReasons = !!form.useReasons;
    if (this.ws.router.page === BANK_JOB) {
      this.examples = this.selected.length === 1 ? topicExamples(this.ws.space, this.selected[0]) : [];
      this.todayOnly = !!form.todayOnly && this.dailyPlan.count > 0;
      if (this.todayOnly) this.gaps = this.dailyPlan.rows.map((r: BuildRow) => r.projected);
      else this.gaps = this.buildPlan.rows.map((r: BuildRow) => r.projected).filter((c: Coverage) => c.gap > 0);
      this.recommend();
    }
  }

  private suggestedReply(q: string): string[] {
    return answerOptions(current(this.ws.space).goal, q);
  }

  private previousReply(): void {
    if (!this.clarifyAt) { this.movePlanning(0); return; }
    this.clarifyAt--;
    this.movePlanning(1);
  }

  private nextReply(): void {
    if (this.clarifyAt + 1 >= this.advice.clarify.length) { this.movePlanning(2); return; }
    this.clarifyAt++;
    this.movePlanning(1);
  }

  private movePlanning(step: number): void {
    this.customReply = false;
    this.planStep = step;
    this.ws.jump();
  }

  private closePreview(): void {
    this.preview = undefined;
    this.requests = [];
    this.selectedBatches = [];
    this.batchShown = 3;
    this.projection = undefined;
    this.ws.jump();
  }

  private defaultTitle(ids: string[]): string {
    return (ids.length === 1 ? topicTitle(this.ws.space, ids[0]) : '知识点补题') + ' · 原创练习';
  }

  private startVariant(topic: Topic, detail: string): void {
    const key = detail.slice(detail.indexOf('/') + 1);
    const note = detail.startsWith('lesson/') ?
      this.ws.space.notes.find((n: Note) => n.id === key && n.topic === topic.id && isLesson(n)) : undefined;
    this.lessonKey = note?.id || '';
    const selected = this.examples.find((ex: TopicExample) => ex.row.key === (note ? note.key : key));
    if (!note && !selected) { this.ws.toast('例题或课堂已变化，请重新选择出题依据。'); return; }
    this.citation = this.reference();
    const selectedCitation = note ? note.citation : selected?.row.citation || '';
    if (selectedCitation) {
      const c = this.ws.space.chunks.find((item: Chunk) => item.id === selectedCitation);
      if (c && this.ws.space.sources.some((src: Source) => src.id === c.source && !src.archived)) this.citation = c.id;
    }
    // An extra source is inherited only from the selected class. It remains visible and removable.
    this.support = note && this.citation && this.citation === selectedCitation ? note.support : undefined;
    const start = note ? note.sourceOffset : selected?.row.sourceOffset;
    this.offsets = this.citation ? [this.citation === selectedCitation ? start || 0 : topicOffset(topic, this.citation)] : [];
    this.exampleKey = selected?.row.key || '';
    if (selected) {
      this.kinds = [selected.row.type];
      this.level = DIFFICULTY[selected.row.level - 1] || '基础';
    }
    this.paperName = (topic.title + (selected ? ' · 同类变式' : ' · 课堂练习')).slice(0, 120);
    this.writingStep = '偏好';
  }

  private chosenStem(): string {
    if (!this.exampleKey || !this.selected[0]) return '';
    try { return exampleStem(this.ws.space, this.selected[0], this.exampleKey); }
    catch (_) { return '例题已更新，请重新选择'; }
  }

  private choose(ids: string[]): void {
    if (!this.paperName || this.paperName === this.defaultTitle(this.selected)) this.paperName = this.defaultTitle(ids);
    this.selected = ids;
    this.examples = ids.length === 1 ? topicExamples(this.ws.space, ids[0]) : [];
    this.exampleKey = '';
    this.lessonKey = '';
    this.drill = '';
    this.support = undefined;
    this.citation = '';
    this.offsets = [];
    this.linkedSources = false;
    this.useReasons = false;
    this.recommend();
  }

  private range(today: boolean): void {
    this.todayOnly = today;
    this.gaps = (today ? this.dailyPlan : this.buildPlan).rows.map((r: BuildRow) => r.projected)
      .filter((c: Coverage) => c.gap > 0);
    this.choose(this.gaps.map((c: Coverage) => c.topic.id));
  }

  private recommend(): void {
    this.hasReasons = this.selected.some((id: string) => this.reasonTopics.has(id));
    if (!this.hasReasons) this.useReasons = false;
    this.suggestedDrill = focusFor(this.errorsByTopic, this.selected);
    this.forced = this.targetMode === '按缺口补题' ?
      requiredDrills(this.todayOnly ? this.dailyPlan : this.buildPlan, this.selected) : [];
  }

  private prescribed(): number {
    return this.forced.reduce((n: number, item: DrillFocus) => n + item.count, 0);
  }

  private hasFlexible(): boolean {
    return this.targetMode === '指定题量' || this.prescribed() < Math.min(60, this.expected());
  }

  private describes(item: DrillFocus): string {
    return DIFFICULTY[item.level - 1] + questionName(item.kind);
  }

  private requirements(): string {
    return this.forced.slice(0, 3).map((r: DrillFocus) => this.describes(r) + ' ' + r.count + ' 题').join('、') +
      (this.forced.length > 3 ? ' 等' : '');
  }

  private useFocus(item: DrillFocus): void {
    this.level = DIFFICULTY[item.level - 1];
    this.kinds = [item.kind];
  }

  private rangeTitle(): string {
    return (this.todayOnly ? '今日优先' : '全部缺口') + ' · ' + this.expected() + ' 题';
  }

  private reference(): string {
    const t = this.topics.find((topic: Topic) => topic.id === this.selected[0]);
    if (!t) return '';
    const live = new Set<string>();
    for (const f of this.ws.space.sources) if (!f.archived) live.add(f.id);
    for (const id of [t.source].concat(t.extraSources || [])) {
      if (id && this.ws.space.chunks.some((c: Chunk) => c.id === id && live.has(c.source) && c.text.trim().length > 0)) return id;
    }
    return '';
  }

  private setEvidence(ids: string[], offsets?: number[]): void {
    const prior = [this.citation].concat(this.planSources);
    this.offsets = offsets?.slice() || ids.map((id: string) => this.offsets[prior.indexOf(id)] || 0);
    this.citation = ids[0] || '';
    this.planSources = ids.slice(1);
  }

  private findEvidence(): void {
    try {
      if (this.ws.router.page === PLAN_JOB) {
        this.ws.go('查找依据', PLAN_JOB, studyQuery(this.ws.space, this.planPapers));
      } else {
        const t = this.topics.find((item: Topic) => item.id === this.selected[0]);
        this.ws.go('查找依据', BANK_JOB, t ? t.title + ' ' + (this.chosenStem() || t.objective) : '');
      }
    } catch (e) { this.ws.fail(e as Error); }
  }

  private toggle(kind: string): void {
    this.kinds = this.kinds.includes(kind) ? this.kinds.filter((k: string) => k !== kind) : this.kinds.concat([kind]);
  }

  private prepareWriting(): Job {
    const profile = provider(this.ws.models, BANK_JOB);
    requireThat(!!profile, '请先在模型设置中添加或指定连接。');
    const level = DIFFICULTY.indexOf(this.level) + 1;
    const size = parseInt(this.batchSize);
    if (this.targetMode === '按缺口补题' && profile) {
      this.projection = buildEstimate(this.ws.space, profile, this.todayOnly ? this.dailyPlan : this.buildPlan, this.selected, this.paperName,
        this.kinds, level, size, this.linkedSources, this.useReasons);
      return this.projection.job;
    }
    requireThat(this.selected.length === 1, '请先选择知识点。');
    const target: Target = {topic: this.selected[0], count: Number(this.countText), citation: this.citation};
    const fit = profile && (!this.citation || this.ws.space.chunks.some((c: Chunk) => c.id === this.citation)) ?
      fitBatch(this.ws.space, profile, target.topic, size, target.citation,
        this.useReasons ? this.reasonTopics.get(target.topic) || [] : [],
        this.exampleKey, this.lessonKey, this.offsets[0] ?? -1, this.drill, this.support) : size;
    const job = targetedJob(this.paperName, [target], this.kinds, level, fit, []);
    if (this.useReasons) job.draft = 'manual-v1:reasons';
    connectWriting(this.ws.space, job, this.exampleKey, this.lessonKey, this.offsets[0] ?? -1, this.drill, this.support);
    return job;
  }

  private batchLabel(b: Batch): string {
    return DIFFICULTY[b.level - 1] + ' · ' + b.types.map((t: string) => questionName(t)).join('、') +
      '\n' + (b.citation ? cite(this.ws.space, b.citation) : '不附原文');
  }

  private moveBank(step: string): void {
    this.writingStep = step;
    this.startAt = 0;
    this.search = '';
    this.ws.jump();
  }

  private bankArrival(): TransitionEffect {
    if (!this.ws.prefs.motion) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(TransitionEffect.opacity(0).combine(TransitionEffect.translate({x: 0, y: 12}))
      .animation({duration: 210, curve: Curve.EaseOut}), TransitionEffect.IDENTITY);
  }

  private gapTopics(): Topic[] {
    return this.gaps.map((c: Coverage) => {
      const t = copy(c.topic);
      t.title = t.title + ' · 补 ' + c.gap + ' 题';
      return t;
    });
  }

  private preference(): string {
    return this.level + ' · ' + this.kinds.map((k: string) => questionName(k)).join('、');
  }

  private overview(): string {
    const names = this.gaps.filter((c: Coverage) => this.selected.includes(c.topic.id))
      .slice(0, 3).map((c: Coverage) => c.topic.title);
    return names.join('、') + (this.selected.length > 3 ? ' 等' : '');
  }

  private firstGap(): string {
    const row = this.buildPlan.rows.find((r: BuildRow) => this.selected.includes(r.projected.topic.id));
    return row ? '优先补题 · ' + row.projected.topic.title + '\n' + queueLabel(row, this.ws.today) : '';
  }

  private writingPosition(c: Chunk): number {
    if (this.search.trim()) return manualPosition(c, this.search);
    if (this.citation === c.id && this.offsets.length) return this.offsets[0];
    return topicOffset(this.topics.find((p: Topic) => p.id === this.selected[0]), c.id);
  }

  private materials(): Chunk[] {
    const matches = searchChunks(this.ws.space, this.search, '', this.startAt + 5);
    const first = this.reference();
    if (!first || this.search.trim()) return matches;
    const c = this.ws.space.chunks.find((item: Chunk) => item.id === first);
    return c ? [c].concat(matches.filter((item: Chunk) => item.id !== first)) : matches;
  }

  private selectMode(mode: string): void {
    if (this.targetMode === mode) return;
    this.targetMode = mode;
    if (mode === '指定题量') this.choose([this.selected[0] || this.topics[0].id]);
    else this.range(this.dailyPlan.count > 0 && this.dailyPlan.count < this.buildPlan.count);
  }

  private expected(): number {
    return this.gaps.reduce((sum: number, c: Coverage) => sum + (this.selected.includes(c.topic.id) ? c.gap : 0), 0);
  }

  private paperLabel(): string {
    const chosen = this.paperChoices.filter((p: PaperCandidate) => this.planPapers.includes(p.id));
    if (!chosen.length) return '用已下载的试卷或手动导入的题库拟稿';
    const count = chosen.reduce((n: number, p: PaperCandidate) => n + p.count, 0);
    const fresh = chosen.reduce((n: number, p: PaperCandidate) => n + p.fresh, 0);
    return chosen.length + ' 套 · ' + count + ' 题' + (fresh < count ? ' · ' + (count - fresh) + ' 题仅供参考' : '') +
      '\n' + brief(chosen.map((p: PaperCandidate) => p.name).join('、'), 90);
  }

  private fallback(ids: string[]): void {
    if (ids.length && planCandidates(this.ws.space).some((p: PaperCandidate) => ids.includes(p.id) && p.fresh > 0)) {
      this.ws.go('调整目标', 'paper-local', JSON.stringify(ids));
    } else this.ws.go('调整目标', 'map');
  }

  private prepare(old?: Job): void {
    try {
      this.projection = undefined;
      const profile = provider(this.ws.models, old?.kind || this.ws.router.page);
      if (!profile) { this.ws.toast('请先在模型设置中添加或指定连接。'); return; }
      const job = old || (this.ws.router.page === PLAN_JOB ? planningJob(this.ws.space,
        planInstruction(this.focusIndex, this.instructions), this.citation,
        this.personalized, this.planSources, this.advice.clarify, this.replies, this.planPapers,
        profile.context - Math.min(profile.limit, 8192), this.offsets) :
        this.prepareWriting());
      const preview = validateRun(this.ws, job, profile);
      this.requests = preview.requests;
      this.selectedBatches = preview.batches;
      this.approvedCount = preview.count;
      this.batchReason = preview.reason;
      this.callChoices = preview.requests.map((r: RequestData, i: number) =>
        (i === preview.requests.length - 1 ? '全部可用批次' : '先发 ' + (i + 1) + ' 批') +
        (job.kind === PLAN_JOB ? ' · ' + (i + 1) + ' 次请求' :
          ' · ' + preview.batches.slice(0, i + 1).reduce((n: number, b: Batch) => n + b.types.length, 0) + ' 题'));
      this.chosen = profile;
      this.preview = job;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private resizeBatch(job: Job, p: ModelProfile, n: number): void {
    try {
      const window = validateRun(this.ws, job, p, n);
      this.requests = window.requests;
      this.selectedBatches = window.batches;
      this.approvedCount = window.count;
      this.batchShown = 3;
      this.batchReason = window.reason || (this.approvedCount < summary(job).remaining ?
        n < this.callChoices.length ? '已按选择缩小本次范围。' : '所选连接的可用额度有限。' : '');
    } catch (e) { this.ws.fail(e as Error); }
  }

  private apply(job: Job, direct: boolean = false): void {
    try {
      this.ws.pendingVersion = openPlanDraft(this.ws.space, job);
      this.ws.go('调整目标', direct && !planSuggestions(job).clarify.length ? 'review-ready' : 'review', job.id);
    } catch (e) { this.ws.fail(e as Error); }
  }

  private cancel(job: Job): void {
    this.getUIContext().showAlertDialog({title: '取消剩余批次？', message: '取消后不再继续此任务，已保存的题目和用量记录保留。',
      primaryButton: {value: '保留', action: () => {}}, secondaryButton: {value: '取消任务', action: () => {
        if (this.ws.commit((s: Space) => interruptJob(jobOf(s, job.id), '用户取消', true))) {
          this.existing = copy(jobOf(this.ws.space, job.id));
          if (job.kind === BANK_JOB) this.buildPlan = bankQueue(this.ws.space);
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
    if (j.kind === BANK_JOB && !this.existing) {
      LineText({text: '3 / 3　核对并发送', dark: this.dark, tone: 'accent'})
    }
    if (j.kind === BANK_JOB && this.projection) {
      SectionTitle({title: '所选知识点的建设计划', dark: this.dark})
      LineText({text: this.projection.count + ' 题 · 约 ' + this.projection.calls + ' 批 · 每批至多 ' +
        this.projection.size + ' 题 · ' + this.projection.sources + ' 个知识点附原文', tone: 'ink', dark: this.dark})
      if (this.projection.count > 60) {
        LineText({text: '本任务先安排 60 题，核验后再按剩余缺口继续。后续批次需要另行确认。', dark: this.dark})
      }
      if (p.inputPrice) {
        LineText({text: '整套费用 · ' + estimateLabel(p, this.projection.input, this.projection.output), dark: this.dark})
      } else {
        LineText({text: '未设置单价。整套预计输入约 ' + this.projection.input + ' tokens，输出约 ' +
          this.projection.output + ' tokens。', dark: this.dark})
      }
    }
    if (this.callChoices.length > 1) {
      DropChoice({title: '本次发送', labels: this.callChoices, selected: this.requests.length - 1, tag: 'bank-call-cap',
        dark: this.dark, choose: (i: number) => this.resizeBatch(j, p, i + 1)})
    }
    SectionTitle({title: '确认发送范围', action: '返回修改', dark: this.dark, onAction: () => this.closePreview()})
    Column({space: 9}) {
      LineText({text: j.title, tone: 'ink', dark: this.dark, scaleVp: 19})
      LineText({text: p.label + ' · ' + p.model + '\n' + p.endpoint, dark: this.dark, tone: 'accent'})
      LineText({text: this.requests.length + ' 次串行请求 · 今日可用 ' + remaining(p) + ' 次\n预计输入约 ' + this.estimate() +
        ' tokens · 总输出上限 ' + this.limit(p) + ' tokens', dark: this.dark})
      if (p.inputPrice) {
        LineText({text: estimateLabel(p, this.estimate(), this.limit(p)), dark: this.dark})
      }
      if (j.kind === BANK_JOB) {
        LineText({text: '本次请求 ' + this.approvedCount + ' 题。正文包含所选知识点名称、模块、能力要求和题型难度。', dark: this.dark})
      } else {
        LineText({text: '正文包含目标名称、报考方向与能力、基础、范围、现有知识点名称和你的补充要求。', dark: this.dark})
        if (jobPaperIds(j).length) {
          LineText({text: paperRange(j, this.requests.length) + '含课程名、卷名、临时题号、题型及有无题图。' +
            '不附题库账号、选项、答案、解析、图片或学习记录。请先确认有权将题干发送给此模型。',
            dark: this.dark, tone: 'accent'})
          if (this.batchReason) {
            LineText({text: '其余 ' + (summary(j).remaining - this.approvedCount) + ' 批将留在任务中心。' + this.batchReason,
              tone: 'warn', dark: this.dark})
          }
        }
        if (this.requests[0]?.messages[1]?.content.includes('"clarified":')) {
          LineText({text: '将包含你回答的澄清问题及对应回复。未回答的问题不会发送。', dark: this.dark, tone: 'accent'})
        }
        if (this.requests[0]?.messages[1]?.content.includes('"weeklyMinutes":')) {
          LineText({text: '本次还会发送学习偏好和每周可用总分钟数。', dark: this.dark, tone: 'accent'})
        }
      }
      if (j.kind === BANK_JOB) {
        if (this.selectedBatches[0]?.support) {
          LineText({text: '补充依据 · ' + cite(this.ws.space, this.selectedBatches[0].support.id) +
            ' · 从第 ' + (this.selectedBatches[0].support.offset + 1) + ' 字起，最多 1600 字', dark: this.dark, tone: 'accent'})
        }
        if (this.selectedBatches[0]?.drill) {
          LineText({text: '训练方式 · ' + this.selectedBatches[0].drill + '。不附作答记录和复习建议原文。', dark: this.dark, tone: 'accent'})
        }
        if (this.selectedBatches.some((b: Batch) => !!b.lesson)) {
          LineText({text: '包含所选课堂的标题、目标和讲解前 660 字，不含学习记录或自测作答。', dark: this.dark, tone: 'accent'})
        }
        if (this.selectedBatches.some((b: Batch) => !!b.example)) {
          LineText({text: '每批附所选例题的题干前 400 字，隐藏题图、选项、原答案和解析。生成的变式需要核验。', dark: this.dark, tone: 'accent'})
        }
        if (withReasons(j)) {
          LineText({text: '按知识点附上已记录的错因标签，不含作答、手写或错题原文。', dark: this.dark, tone: 'accent'})
        }
        if (this.batchReason) {
          LineText({text: '本次仅执行下列批次，另有 ' + (summary(j).remaining - this.approvedCount) +
            ' 题留待任务中心继续。' + this.batchReason, tone: 'warn', dark: this.dark})
        }
        LineText({text: this.selectedBatches.some((b: Batch) => !!b.citation) ?
          '每批附所列的教材片段，至多 6000 字。可在下方逐批查看正文。' : '本次不附资料原文。', dark: this.dark})
      } else if (j.batches[0].citation) {
        if (j.kind === PLAN_JOB) {
          ForEach(planCitations(j.batches[0]), (key: string, i: number) => {
            LineText({text: '原文 ' + (i + 1) + ' · ' + cite(this.ws.space, key) +
              (j.batches[0].offsets?.[i] ? ' · 从第 ' + ((j.batches[0].offsets?.[i] || 0) + 1) + ' 字起' : ''), dark: this.dark})
          }, (key: string) => key)
          LineText({text: '从选中位置起，每段最多发送 ' + planExcerptLimit(planCitations(j.batches[0]).length) + ' 字。', dark: this.dark})
        } else {
          LineText({text: '附带原文 · ' + cite(this.ws.space, j.batches[0].citation) + '（至多 6000 字）', dark: this.dark})
        }
      } else { LineText({text: '不附带资料原文。', dark: this.dark}) }
    }.width('100%').padding(17).borderRadius(18).backgroundColor(panel(this.dark))
    Hint({text: (p.endpoint.startsWith('http://') ? 'HTTP 不加密。' : '') +
      '服务商可能留存内容并收费。中断后再次请求可能重复计费。请核对内容与目标地址。', warning: true, dark: this.dark})
    if (j.kind === BANK_JOB) {
      SectionTitle({title: '本次批次 · ' + this.selectedBatches.length, dark: this.dark})
      ForEach(this.selectedBatches.slice(0, this.batchShown), (b: Batch, i: number) => {
        Column({space: 5}) {
          LineText({text: (i + 1) + '  ' + topicTitle(this.ws.space, b.topic) + ' · ' + b.types.length + ' 题',
            tone: 'ink', dark: this.dark})
          LineText({text: this.batchLabel(b), dark: this.dark, scaleVp: 14})
        }.width('100%').padding(14).backgroundColor(panel(this.dark)).borderRadius(16)
      }, (b: Batch) => b.id)
      if (this.selectedBatches.length > 3) {
        Action({label: this.batchShown === 3 ? '展开全部批次' : '收起批次', dark: this.dark, kind: 'text',
          onTap: () => { this.batchShown = this.batchShown === 3 ? 60 : 3; }})
      }
    }
    PreviewData({requests: this.requests, dark: this.dark})
    Action({label: '确认发送 · ' + this.requests.length + ' 次请求', dark: this.dark,
      tag: 'send-job', onTap: () => { runJob(this.ws, j, p, this.requests); }})
    Action({label: '暂不发送', kind: 'text', dark: this.dark, onTap: () => this.closePreview()})
  }

  @Builder
  Clarification(q: string, index: number) {
    Column({space: 12}) {
      SectionTitle({title: '先确认一下 · ' + (index + 1) + ' / ' + this.advice.clarify.length, dark: this.dark})
      LineText({text: q, scaleVp: 20, tone: 'ink', dark: this.dark})
      LineText({text: '选择合适的回答，再点一次可取消。留空就能跳过。', dark: this.dark})
      Choice({options: this.suggestedReply(q), selected: this.replies[index] || '', dark: this.dark,
        select: (v: string) => {
          this.replies[index] = this.replies[index] === v ? '' : v;
          this.customReply = false;
        }})
      if (this.customReply || (this.replies[index] && !this.suggestedReply(q).includes(this.replies[index]))) {
        Field({hint: '也可以自己回答', tag: 'plan-reply-' + index, value: this.replies[index] || '',
          lines: 2, max: 400, dark: this.dark, edit: (x: string) => { this.replies[index] = x; }})
      } else {
        Action({label: '自己回答', kind: 'text', compact: true, dark: this.dark, onTap: () => { this.customReply = true; }})
      }
      LineText({text: '只附上已回答的问题。上次的草稿和原文不会自动发送。', dark: this.dark})
      Action({label: index + 1 < this.advice.clarify.length ?
        (this.replies[index]?.trim() ? '下一题' : '跳过这题') : '下一步，选择资料',
        tag: 'plan-to-sources', dark: this.dark, onTap: () => this.nextReply()})
      if (index + 1 < this.advice.clarify.length) {
        Action({label: '用已答内容继续', kind: 'soft', dark: this.dark, onTap: () => this.movePlanning(2)})
      }
      Action({label: '上一步', kind: 'text', dark: this.dark, onTap: () => this.previousReply()})
    }.width('100%').alignItems(HorizontalAlign.Start).transition(this.ws.prefs.motion ?
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 8}))
        .animation({duration: 170, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
  }

  @Builder
  Planning() {
    if (this.choosingPapers) {
      PlanPapers({ws: this.ws, dark: this.dark, choices: this.paperChoices, initial: this.planPapers,
        close: () => { this.choosingPapers = false; this.ws.jump(); },
        apply: (ids: string[]) => { this.planPapers = ids; this.choosingPapers = false; this.ws.jump(); }})
    } else if (this.planStep === 0) {
      SectionTitle({title: this.planPapers.length ? '根据试卷拟定计划' : '先确认学习方向', dark: this.dark})
      Column({space: 7}) {
        LineText({text: this.ws.space.title, tone: 'ink', dark: this.dark, scaleVp: 21})
        LineText({text: current(this.ws.space).goal.type + ' · ' + (current(this.ws.space).goal.basis || '暂未自评') +
          ' · 每周 ' + weekMinutes(current(this.ws.space).goal) + ' 分钟', dark: this.dark})
        if (current(this.ws.space).goal.scope) {
          LineText({text: current(this.ws.space).goal.scope, dark: this.dark})
        }
      }.alignItems(HorizontalAlign.Start).padding(16).borderRadius(18).width('100%').backgroundColor(panel(this.dark))
      if (this.paperChoices.length) {
        ItemRow({title: this.planPapers.length ? '已选规划用卷' : '参考本机题库', subtitle: this.paperLabel(),
          icon: $r('app.media.ic_book'), dark: this.dark, value: this.planPapers.length ? '调整' : '选卷',
          tag: 'plan-papers', onTap: () => { this.choosingPapers = true; this.ws.jump(); }})
      }
      LineText({text: this.planPapers.length ? 'AI 根据题干归纳考点、先后顺序和阶段目标。确认关联后，按可用时间安排每日学习与练习。' :
        'AI 根据目标拟定学习阶段、知识点和练习量。核对后，题岸会按你的空闲时间安排每一天。', dark: this.dark})
      if (['升学', '资格考试'].includes(current(this.ws.space).goal.type) && !current(this.ws.space).goal.verified) {
        Hint({text: '考试范围待核实。下一步可选自己的考试大纲。', warning: true, dark: this.dark})
      }
      if (provider(this.ws.models, PLAN_JOB) || this.ws.models.paused) {
        ModelChoice({ws: this.ws, dark: this.dark, kind: PLAN_JOB})
      }
      if (scopeAlerts(current(this.ws.space).goal).length) {
        Hint({text: scopeAlerts(current(this.ws.space).goal).join('\n'), warning: true, dark: this.dark})
      }
      if (this.planPapers.length) {
        ItemRow({title: '规划偏好', subtitle: PLAN_FOCUS[this.focusIndex] + (this.personalized ? ' · 附带时间与偏好' : '') +
          (this.instructions.trim() ? ' · 有补充要求' : ''), dark: this.dark, showIcon: false, arrow: false,
          tag: 'plan-preferences', value: this.planOptions ? '收起' : '调整', onTap: () => { this.planOptions = !this.planOptions; }})
      }
      if (!this.planPapers.length || this.planOptions) {
        DropChoice({title: '规划侧重', tag: 'plan-focus', labels: PLAN_FOCUS, selected: this.focusIndex,
          dark: this.dark, choose: (i: number) => { this.focusIndex = i; }})
        if (this.focusIndex) {
          LineText({text: planInstruction(this.focusIndex, ''), dark: this.dark})
        }
        SwitchRow({title: '附带学习偏好和每周总时长', active: this.personalized, dark: this.dark,
          note: current(this.ws.space).goal.preference + ' · 每周 ' + weekMinutes(current(this.ws.space).goal) + ' 分钟',
          change: (v: boolean) => { this.personalized = v; }})
        ItemRow({title: '有额外要求吗？', subtitle: this.instructions || '可跳过，沿用目标里的信息', dark: this.dark,
          showIcon: false, value: this.customPlan ? '收起' : '补充', onTap: () => { this.customPlan = !this.customPlan; }})
        if (this.customPlan) {
          Field({hint: '例如，先用 4 个知识点入门，优先练习数据分析。', value: this.instructions,
            max: 1600, lines: 3, dark: this.dark, edit: (v: string) => { this.instructions = v; }})
        }
      }
      if (provider(this.ws.models, PLAN_JOB) && !this.ws.models.paused) {
        if (this.planPapers.length && !this.advice.clarify.length) {
          Action({label: '预览发送内容', tag: 'plan-next', dark: this.dark, onTap: () => this.prepare()})
          Action({label: this.citation ? '调整教材片段' : this.ws.space.chunks.length ? '同时参考教材' : '导入配套资料',
            kind: 'soft', tag: 'plan-material', dark: this.dark, onTap: () => {
              this.movePlanning(2);
              if (!this.ws.space.chunks.length && !this.citation) this.ws.go('添加资料', '', 'goal');
            }})
        } else {
          Action({label: this.advice.clarify.length ? '回答待确认问题' : '下一步，选择资料', tag: 'plan-next',
            dark: this.dark, onTap: () => this.movePlanning(this.advice.clarify.length ? 1 : 2)})
        }
      } else {
        Action({label: this.ws.models.paused ? '前往模型设置' : '添加模型，继续规划', tag: 'plan-connect',
          dark: this.dark, onTap: () => this.ws.go(this.ws.models.paused ? '模型设置' : '添加模型')})
      }
      Action({label: this.paperChoices.some((p: PaperCandidate) => p.fresh > 0 && this.planPapers.includes(p.id)) ?
        '按试卷在本机排期' : '手工规划', tag: 'plan-local', kind: 'soft', dark: this.dark, onTap: () => this.fallback(this.planPapers)})
      if (this.ws.space.jobs.length && !this.planPapers.length) {
        Action({label: '查看历史草稿', kind: 'text', dark: this.dark, onTap: () => this.ws.go('任务中心')})
      }
    } else if (this.planStep === 1 && this.advice.clarify.length) {
      ForEach(this.advice.clarify.slice(this.clarifyAt, this.clarifyAt + 1), (question: string) => {
        this.Clarification(question, this.advice.clarify.indexOf(question))
      }, (q: string) => q)
    } else {
      PlanEvidence({ws: this.ws, expanded: $choosingExcerpt,
        chosen: this.citation ? [this.citation].concat(this.planSources) : [], dark: this.dark,
        offsets: this.offsets, papers: this.planPapers, retrieve: () => this.findEvidence(),
        change: (ids: string[], offsets?: number[]) => this.setEvidence(ids, offsets),
        next: () => this.prepare(), previous: () => this.movePlanning(this.advice.clarify.length ? 1 : 0)})
    }
  }

  @Builder
  PageButtons(more: boolean) {
    if (this.startAt || more) {
      Row({space: 10}) {
        Action({label: '上一页', compact: true, kind: 'soft', dark: this.dark, disabled: !this.startAt,
          onTap: () => { this.startAt = Math.max(0, this.startAt - 4); }})
        Text(String(1 + this.startAt / 4)).fontSize(15).fontColor(ink(this.dark))
        Action({label: '下一页', compact: true, kind: 'soft', dark: this.dark, disabled: !more,
          onTap: () => { this.startAt += 4; }})
      }.width('100%').justifyContent(FlexAlign.Center)
    }
  }

  @Builder
  BankTopics() {
    SectionTitle({title: '已选 ' + this.selected.length + ' 项 · ' + this.expected() + ' 题',
      action: this.selected.length === this.gaps.length ? '取消全选' : '全选',
      dark: this.dark, onAction: () => this.choose(this.selected.length === this.gaps.length ? [] :
        this.gaps.map((c: Coverage) => c.topic.id))})
    TopicPicker({options: this.gapTopics(), chosen: this.selected, dark: this.dark, multiple: true, inline: true,
      change: (ids: string[]) => this.choose(ids)})
    if (this.selected.length) { LineText({text: this.firstGap(), dark: this.dark}) }
    Action({label: '完成选择', dark: this.dark, disabled: !this.selected.length, onTap: () => this.moveBank('范围')})
  }

  @Builder
  BankScope() {
    SectionTitle({title: '这次练什么？', dark: this.dark})
    Choice({options: ['按缺口补题', '指定题量'], selected: this.targetMode, dark: this.dark,
      select: (v: string) => this.selectMode(v)})
    if (this.targetMode === '指定题量') {
      DropChoice({title: '知识点', labels: this.topics.map((t: Topic) => t.title), tag: 'bank-topic', dark: this.dark,
        selected: this.topics.findIndex((t: Topic) => t.id === this.selected[0]),
        choose: (i: number) => { if (this.topics[i].id !== this.selected[0]) this.choose([this.topics[i].id]); }})
      Row({space: 9}) {
        Field({title: '目标数量 · 最多 60 题', value: this.countText, numeric: true, max: 2, dark: this.dark,
          edit: (v: string) => { this.countText = v; }}).layoutWeight(1)
        Chip({label: '3 题', dark: this.dark, active: this.countText === '3', onTap: () => { this.countText = '3'; }})
        Chip({label: '5 题', dark: this.dark, active: this.countText === '5', onTap: () => { this.countText = '5'; }})
      }.width('100%').alignItems(VerticalAlign.Bottom)
    } else {
      if (this.reservedCell) {
        Hint({text: '该分项已补齐或已有待核验题、未完成批次。可以处理这些题目或重新选择缺口。', dark: this.dark})
      }
      if (this.dailyPlan.count && this.dailyPlan.count < this.buildPlan.count) {
        SwitchRow({title: '只补今日任务', dark: this.dark, active: this.todayOnly,
          note: '按今天剩余时间和未做题量推荐 ' + this.dailyPlan.count + ' 题，完整计划还可补 ' + this.buildPlan.count + ' 题。',
          change: (v: boolean) => this.range(v)})
      }
      if (this.gaps.length) {
        ItemRow({title: this.rangeTitle(),
          subtitle: this.overview() || '选择要补题的知识点', value: '调整', dark: this.dark,
          icon: $r('app.media.ic_book'), onTap: () => this.moveBank('选点')})
        LineText({text: '优先安排近期任务。已预留待核验题和未完成批次，核验通过后才计入可练题量。', dark: this.dark})
      } else {
        Hint({text: this.buildPlan.gap ? '剩余缺口已有待核验题或未完成任务。' : '已达到各知识点的题量要求。', dark: this.dark})
      }
      if (this.buildPlan.jobs.length) {
        ItemRow({title: '继续上次出题', subtitle: '预览剩余批次', dark: this.dark,
          icon: $r('app.media.ic_clock'), onTap: () => this.ws.go('任务详情', this.buildPlan.jobs[0])})
      }
      if (this.buildPlan.reviewing && !this.gaps.length) {
        Action({label: '先核验已有题目', dark: this.dark, kind: 'soft', onTap: () => this.ws.go('逐题核验')})
      }
    }
    if (this.targetMode === '指定题量' || this.gaps.length) {
      Action({label: '下一步 · 出题偏好', tag: 'bank-next', dark: this.dark, disabled: !this.selected.length, onTap: () => {
        if (this.targetMode === '指定题量' && !(Number(this.countText) >= 1 && Number(this.countText) <= 60)) {
          this.ws.toast('请填写 1 到 60 之间的整数。');
          return;
        }
        this.moveBank('偏好');
      }})
    }
    Action({label: '手动出题', kind: 'text', dark: this.dark, onTap: () => this.ws.go('新建题目', '', this.selected[0] || '')})
  }

  @Builder
  BankChoices() {
    SectionTitle({title: '希望怎么练？', dark: this.dark})
    ModelChoice({ws: this.ws, dark: this.dark, kind: BANK_JOB})
    if (this.targetMode === '指定题量') {
      if (this.drill) {
        DropChoice({title: '复习建议', tag: 'variant-strategy', dark: this.dark,
          labels: ['不采用建议'].concat(DRILL_STYLES), selected: 1 + DRILL_STYLES.indexOf(this.drill),
          choose: (i: number) => { this.drill = DRILL_STYLES[i - 1] || ''; }})
        LineText({text: '仅带入训练方式，不附成绩或诊断对话。', dark: this.dark})
      }
      if (this.lessonKey) {
        ItemRow({title: '课堂目标与讲解节选', subtitle: this.ws.space.notes.find((n: Note) => n.id === this.lessonKey)?.title || '',
          value: '移除', showIcon: false, arrow: false, tag: 'variant-lesson', dark: this.dark, onTap: () => { this.lessonKey = ''; this.support = undefined; }})
      }
      if (this.examples.length) {
        DropChoice({title: '参考例题', tag: 'variant-example', dark: this.dark,
          labels: ['不附例题'].concat(this.examples.map((ex: TopicExample) => ex.paper + ' · 第 ' + ex.number + ' 题')),
          selected: 1 + this.examples.findIndex((ex: TopicExample) => ex.row.key === this.exampleKey),
          choose: (i: number) => { this.exampleKey = this.examples[i - 1]?.row.key || ''; }})
        if (this.exampleKey) {
          LineText({text: '同类变式 · 只附题干\n' + this.chosenStem(), tone: 'accent', dark: this.dark})
        }
      }
      ItemRow({title: '引用原文', subtitle: this.citation ? cite(this.ws.space, this.citation) :
        this.reference() ? '已将本节关联原文置顶，选择后才会附上' : '可选一段本机资料',
        value: this.citation ? '更换' : '选择', dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => this.moveBank('原文')})
      if (this.citation) {
        SupportPicker({ws: this.ws, topic: this.selected[0], primary: this.citation, link: this.support, dark: this.dark,
          choose: (item?: TextLink) => { this.support = item; }, search: () => {
            this.addingSupport = true;
            this.findEvidence();
          }})
      }
    } else if (this.buildPlan.rows.some((r: BuildRow) => !!r.citation && this.selected.includes(r.projected.topic.id))) {
      SwitchRow({title: '附上知识点关联的原文', dark: this.dark, active: this.linkedSources,
        note: '每项只用首个可用片段，跳过归档资料。发送前可逐批核对。',
        change: (value: boolean) => { this.linkedSources = value; }})
    } else {
      LineText({text: '所选知识点未关联可用资料。本次仅按学习目标生成原创题。', dark: this.dark})
    }
    if (this.hasReasons) {
      SwitchRow({title: '针对错因设计变式', dark: this.dark, active: this.useReasons,
        note: '只附上这些知识点的错因标签，不发送作答或错题原文。',
        change: (value: boolean) => { this.useReasons = value; }})
    }
    if (this.forced.length) {
      LineText({text: '按分项要求优先补齐 · ' + this.requirements(), tone: 'accent', dark: this.dark})
    }
    if (this.hasFlexible()) {
      if (this.suggestedDrill && (this.kinds.length !== 1 || this.kinds[0] !== this.suggestedDrill.kind ||
        this.level !== DIFFICULTY[this.suggestedDrill.level - 1])) {
        Action({label: '针对薄弱题型 · ' + this.describes(this.suggestedDrill), kind: 'soft', tag: 'bank-focus',
          dark: this.dark, onTap: () => { if (this.suggestedDrill) this.useFocus(this.suggestedDrill); }})
      }
      ItemRow({title: this.forced.length ? '其余题型与难度' : '题型与难度', subtitle: this.preference(), value: '调整', dark: this.dark,
        icon: $r('app.media.ic_review'), onTap: () => this.moveBank('题型')})
    }
    ItemRow({title: this.paperName, subtitle: '每批最多 ' + this.batchSize, value: '调整', dark: this.dark,
      icon: $r('app.media.ic_settings'), onTap: () => this.moveBank('批次')})
    Row({space: 10}) {
      Action({label: '上一步', dark: this.dark, kind: 'neutral', onTap: () => this.moveBank('范围')}).layoutWeight(1)
      Action({label: '预览出题请求', tag: 'preview-bank', dark: this.dark, onTap: () => this.prepare()}).layoutWeight(2)
    }.width('100%')
  }

  @Builder
  BankMaterial() {
    SectionTitle({title: '引用哪一段？', action: '不附原文', dark: this.dark,
      onAction: () => { this.citation = ''; this.offsets = []; this.support = undefined; this.moveBank('偏好'); }})
    Action({label: '按知识点查找依据', kind: 'soft', tag: 'writing-retrieve', dark: this.dark, onTap: () => this.findEvidence()})
    Field({hint: '在本机资料中搜索', dark: this.dark, value: this.search,
      edit: (v: string) => { this.startAt = 0; this.search = v; }})
    ForEach(this.materials().slice(this.startAt, this.startAt + 4), (c: Chunk) => {
      ItemRow({title: brief(c.text.slice(this.writingPosition(c)), 72), subtitle: cite(this.ws.space, c.id),
        showIcon: false, dark: this.dark,
        value: c.id === this.citation ? '已选' : '', onTap: () => {
          const offset = this.writingPosition(c);
          if (this.citation !== c.id) this.support = undefined;
          this.citation = c.id;
          this.offsets = [offset];
          this.moveBank('偏好'); }})
    }, (c: Chunk) => c.id + '/' + this.writingPosition(c))
    if (!this.materials().length) {
      Hint({text: '没有找到可用片段，请先导入资料或更换关键词。', dark: this.dark})
    }
    this.PageButtons(this.materials().length > this.startAt + 4)
    Action({label: '返回出题偏好', dark: this.dark, kind: 'soft', onTap: () => this.moveBank('偏好')})
  }

  @Builder
  BankOptions() {
    if (this.writingStep === '题型') {
      SectionTitle({title: '题型与难度', dark: this.dark})
      LineText({text: (this.targetMode === '按缺口补题' ? '优先按分项最低题量补齐，再' : '') +
        '按所选题型轮流分配。', dark: this.dark})
      Flex({wrap: FlexWrap.Wrap, space: {main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8)}}) {
        ForEach(TYPES, (type: string) => {
          Chip({label: questionName(type), active: this.kinds.includes(type), dark: this.dark, onTap: () => this.toggle(type)})
        }, (type: string) => type)
      }.width('100%')
      DropChoice({title: '难度', tag: 'bank-level', labels: DIFFICULTY, selected: DIFFICULTY.indexOf(this.level),
        dark: this.dark, choose: (i: number) => { this.level = DIFFICULTY[i]; }})
    } else {
      Field({title: '题库名称', value: this.paperName, max: 120, dark: this.dark, edit: (v: string) => { this.paperName = v; }})
      DropChoice({title: '单批上限', tag: 'bank-batch-size', labels: ['1 题', '2 题', '3 题', '4 题', '5 题'],
        selected: parseInt(this.batchSize) - 1, dark: this.dark,
        choose: (i: number) => { this.batchSize = (i + 1) + ' 题'; }})
    }
    Action({label: '完成调整', dark: this.dark,
      disabled: this.writingStep === '题型' ? !this.kinds.length : !this.paperName.trim(), onTap: () => this.moveBank('偏好')})
  }

  @Builder
  Writing() {
    if (!this.topics.length) {
      Hint({text: '请先确认至少一个可学习的知识点。', dark: this.dark})
      Action({label: '补充知识点', dark: this.dark, onTap: () => this.ws.go('调整目标', 'map')})
      Action({label: 'AI 辅助规划', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('AI 规划')})
    } else {
      LineText({text: this.writingStep === '范围' || this.writingStep === '选点' ? '1 / 3　出题范围' : '2 / 3　出题偏好',
        dark: this.dark, tone: 'accent'})
      ForEach([this.writingStep], (step: string) => {
        Column({space: 13}) {
          if (step === '范围') { this.BankScope() }
          else if (step === '选点') { this.BankTopics() }
          else if (step === '偏好') { this.BankChoices() }
          else if (step === '原文') { this.BankMaterial() }
          else { this.BankOptions() }
        }.width('100%').alignItems(HorizontalAlign.Start).transition(this.bankArrival())
      }, (step: string) => step)
    }
  }

  @Builder
  Detail(j: Job) {
    SectionTitle({title: j.title, dark: this.dark})
    LineText({text: status(j) + ' · ' + stamp(j.created) + '\n' + j.model, dark: this.dark, tone: 'accent'})
    if (this.planWarning) {
      Hint({text: '这份规划已归入历史。' + this.planWarning, dark: this.dark})
      Action({label: '查看当前计划', tag: 'job-current', dark: this.dark, onTap: () => this.ws.go('计划')})
    }
    if (this.previousReviews > 0) {
      ItemRow({title: '查看历史复核意见', subtitle: this.previousReviews + ' 项 · 仅供回顾，不能再应用到当前版本',
        tag: 'job-peer-history', dark: this.dark, icon: $r('app.media.ic_clock'),
        onTap: () => this.ws.go('协作复核', j.id, 'history')})
    }
    if ((j.kind === PLAN_JOB && j.state === '已完成' && !this.planWarning) ||
      (j.kind === BANK_JOB && this.eligibleReview > 0)) {
      ItemRow({title: j.kind === PLAN_JOB ? '协作复核 · 计划' : '协作复核 · 独立解题',
        subtitle: j.peer && j.peer.length > this.previousReviews ?
          '已复核 ' + (j.peer.length - this.previousReviews) + ' 项 · 点击查看意见' :
          j.kind === PLAN_JOB ? '用原题与原文检查目标，采纳前可比较' : '隐去答案后交给复核模型，逐题比对',
        tag: 'job-peer', dark: this.dark, icon: $r('app.media.ic_review'), onTap: () => this.ws.go('协作复核', j.id)})
    }
    if (j.kind === PLAN_JOB && j.state !== '已完成') {
      Action({label: '修改要求重新规划', kind: 'soft', dark: this.dark, onTap: () => this.ws.go(PLAN_JOB, j.id)})
      Action({label: jobPaperIds(j).length ? '改在本机安排' : '先手工安排学习', kind: 'text', dark: this.dark,
        onTap: () => this.fallback(jobPaperIds(j))})
    }
    if (j.kind === PLAN_JOB && j.state === '已完成' && !this.planWarning) {
      if (this.advice.clarify.length) {
        SectionTitle({title: 'AI 提出的待确认问题', dark: this.dark})
        Hint({text: this.advice.clarify.join('\n'), dark: this.dark, warning: true})
        Action({label: '补充信息，重新拟稿', dark: this.dark, kind: 'soft', onTap: () => this.ws.go(PLAN_JOB, j.id)})
      }
      if (this.advice.stages.length) {
        SectionTitle({title: 'AI 建议的学习阶段', dark: this.dark})
        ForEach(this.advice.stages, (row: string, i: number) => {
          LineText({text: (i + 1) + '. ' + row, dark: this.dark, tone: 'ink'})
        }, (row: string) => row)
      }
      Hint({text: jobPaperIds(j).length ? '题号完整且前置关系通过校验。请核对 AI 的考点判断，尤其是带图或题干较长的题。启用后才会写入关联。' :
        '已验证知识点格式与前置关系。请逐项确认学习范围、估时、依据与题量，再生成并启用日程。', dark: this.dark})
      if (!this.advice.clarify.length) {
        Action({label: '预览每日安排', tag: 'plan-fast-preview', dark: this.dark, onTap: () => this.apply(j, true)})
      }
      Action({label: '逐项审阅提纲', tag: 'plan-review', kind: this.advice.clarify.length ? 'primary' : 'soft',
        dark: this.dark, onTap: () => this.apply(j)})
    }
    if (j.paper) {
      if (this.afterReview > 0) {
        Hint({text: 'AI 新题需核对题干、答案与解析，确认后才能练习。', dark: this.dark})
        Action({label: '逐题核验 · ' + this.afterReview + ' 题', tag: 'verify-generated', dark: this.dark,
          onTap: () => this.ws.go('逐题核验', j.paper)})
      }
      Action({label: '查看题库与练习', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('题库详情', j.paper)})
    }
    if (j.kind === BANK_JOB && this.buildPlan.count && (!summary(j).remaining || j.state === '已取消')) {
      ItemRow({title: '继续补齐其他缺口', value: this.buildPlan.count + ' 题', dark: this.dark,
        icon: $r('app.media.ic_review'), onTap: () => this.ws.go(BANK_JOB, '', 'coverage')})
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
    ForEach(this.ws.space.jobs.slice(this.startAt, this.startAt + 4), (j: Job) => {
      ItemRow({title: j.title, subtitle: status(j) + ' · ' + stamp(j.created), dark: this.dark,
        icon: $r('app.media.ic_review'), tag: 'job-' + j.id, onTap: () => this.ws.go('任务详情', j.id)})
    }, (j: Job) => j.id)
    this.PageButtons(this.startAt + 4 < this.ws.space.jobs.length)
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
