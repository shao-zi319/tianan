import { Job, Space, Edition, PeerMark, GoalVersion, Note, current } from './Types';
import { planningEvidence, PlanningEvidence, supplementText, authorizedText, openPlanDraft, safeText, readObject, PLAN_JOB, BANK_JOB } from './PlanningAI';
import { exampleStem } from './PaperStudy';
import { currentQuestions } from './Bank';
import { copy, brief, normalized, requireThat, UserError } from './Common';
import { Lesson, validateLesson, loadLesson } from './Lesson';
import { LessonForm } from './AIForms';
import { ModelProfile, canReserve, canSend, cost } from './Model';
import { requestData, requestBody, inputEstimate, RequestData } from './Protocol';
import { orderTopics } from './Planner';

export const PLAN_PEER: string = '规划复核';
export const LESSON_PEER: string = '课程复核';
export const BANK_PEER: string = '批量复核';

interface QuestionContent { type: string; stem: string; options: string[]; excerpt: string; supplement?: string; }
interface CourseContent {
  title: string; goal: string; prior: string; intro: string; formula: string; comparison: string;
  demo: string; example: string; hint: string; steps: string; test: string; answer: string; explanation: string;
  parameters: number[]; excerpt: string; stem: string; supplement?: string;
}
interface ReviewItem { no: number; plan?: PlanningEvidence; question?: QuestionContent; lesson?: CourseContent; }
interface ReviewInput { task: string; goal: string; items: ReviewItem[]; }
export interface ReviewSubject {
  key: string; title: string; original: string; model: string; revisedBy?: string; truth: string; input: ReviewItem;
}
export interface ReviewCase {
  kind: string; author: string; profile: string; goal: string; items: ReviewSubject[]; marks: PeerMark[];
}
export interface ReviewBatch { items: ReviewSubject[]; data: RequestData; }
export interface ReviewPreview { batches: ReviewBatch[]; input: number; output: number; count: number; remaining: number; start: string; }
interface Verdict { no: number; status: string; reason: string; revision?: string; answer?: string; }
interface CheckResponse { checks: Verdict[]; }

function excerpt(s: Space, id: string, offset: number = 0): string {
  return authorizedText(s, id, 800, offset);
}

// Previous results remain readable even when a changed goal or a replacement exercise rules out a new request.
export function archivedReviews(job: Job, eligible: string[]): PeerMark[] {
  const available = new Set<string>(eligible);
  return (job.peer || []).filter((m: PeerMark) => !available.has(m.target));
}

export function jobReview(s: Space, job: Job): ReviewCase {
  const plan = job.kind === PLAN_JOB;
  requireThat(plan || job.kind === BANK_JOB, '当前任务不支持协作复核。');
  const result: ReviewCase = {kind: plan ? PLAN_PEER : BANK_PEER, author: job.model, profile: job.profile,
    goal: plan ? current(s).goal.title : '', items: [], marks: job.peer?.slice() || []};
  if (plan) {
    requireThat(job.state === '已完成', '请先完成规划草稿。');
    planningEvidence(s, job).forEach((p: PlanningEvidence, i: number) => {
      result.items.push({key: 'p' + i, title: p.title, original: p.objective, model: job.model, truth: '',
        input: {no: i + 1, plan: p}});
    });
  } else {
    requireThat(!!job.paper, '请先生成练习。');
    const keys = new Set<string>();
    for (const batch of job.batches) {
      for (const key of batch.outputs || []) keys.add(key);
    }
    for (const q of currentQuestions(s, job.paper)) {
      if (!keys.has(q.key) || q.verified || s.excluded.includes(q.key) || !q.origin.startsWith('AI ')) continue;
      const question: QuestionContent = {type: q.type, stem: q.stem, options: q.options.slice(),
        excerpt: excerpt(s, q.citation, q.sourceOffset || 0)};
      if (q.support) question.supplement = supplementText(s, q.citation, q.support, 600);
      const objective = ['single', 'multiple', 'judge'].includes(q.type);
      result.items.push({key: q.key, title: brief(q.stem, 100), model: q.model, original: q.stem,
        truth: objective ? q.answer.slice().sort().join('') : '',
        input: {no: result.items.length + 1, question: question}});
    }
    requireThat(result.items.length > 0, '没有可批量复核的待核验新题，旧任务可在逐题核验中复核。');
  }
  return result;
}

const REVISION = ' · 讲解修订 ';

export function revisedOrigin(origin: string, model: string): string {
  return origin.split(REVISION)[0].slice(0, 160) + REVISION + safeText(model, 128);
}

export function lessonReview(s: Space, draft: LessonForm): ReviewCase {
  const lesson = JSON.parse(draft.unit) as Lesson;
  validateLesson(lesson);
  if (draft.saved) {
    const saved = s.notes.find((n: Note) => n.id === draft.saved);
    requireThat(!!saved && JSON.stringify(loadLesson(saved)) === JSON.stringify(lesson) &&
      saved.citation === draft.citation && (saved.sourceOffset || 0) === (draft.offset || 0) &&
      saved.support?.id === draft.support?.id && saved.support?.offset === draft.support?.offset,
      '原课堂已更新，请重新打开。');
  }
  const authors = lesson.origin.split(REVISION);
  const model = authors[0].startsWith('模型草案 · ') ? authors[0].slice('模型草案 · '.length) : '';
  const content: CourseContent = {title: lesson.title, goal: lesson.goal, prior: lesson.prior, intro: lesson.intro,
    formula: lesson.formula, comparison: lesson.comparison, demo: lesson.demo, example: lesson.example, hint: lesson.hint,
    steps: lesson.steps, test: lesson.test, answer: lesson.answer, explanation: lesson.explanation,
    parameters: [lesson.a, lesson.b, lesson.x], excerpt: excerpt(s, draft.citation, draft.offset || 0),
    stem: exampleStem(s, draft.topic, draft.example || '')};
  if (draft.support) content.supplement = supplementText(s, draft.citation, draft.support, 600);
  const subject: ReviewSubject = {key: 'lesson', title: lesson.title, original: lesson.intro, model: model, revisedBy: authors[1] || '', truth: '',
    input: {no: 1, lesson: content}};
  return {kind: LESSON_PEER, author: authors.length > 1 ? lesson.origin : model || lesson.origin, profile: '', goal: '', items: [subject], marks: draft.peer || []};
}

function contributed(v: ReviewSubject, model: string): boolean {
  return !!model && (normalized(v.model) === normalized(model) ||
    (!!v.revisedBy && normalized(v.revisedBy) === normalized(model)));
}

export function isSelfReview(scope: ReviewCase, p: ModelProfile): boolean {
  return scope.profile === p.id || scope.items.some((v: ReviewSubject) => contributed(v, p.model));
}

// Show only the subject that was in the review request. No keys, unrelated chapters or original solution.
export function reviewContext(scope: ReviewCase, target: string): string {
  const item = scope.items.find((r: ReviewSubject) => r.key === target)?.input;
  if (!item) return '';
  const lines: string[] = [];
  if (item.plan) {
    const t = item.plan;
    lines.push(t.module + ' · 预计 ' + t.minutes + ' 分钟 · 练习 ' + t.exercises + ' 题', t.objective);
    if (t.requires.length) lines.push('前置 · ' + t.requires.join('、'));
    if (t.samples.length) {
      lines.push('关联 ' + t.questionCount + ' 题 · 抽取 ' + t.samples.length + ' 道题干');
      lines.push(t.samples.join('\n'));
    }
    if (t.excerpt) lines.push('主要依据\n' + t.excerpt);
    (t.additional || []).forEach((text: string, i: number) => lines.push('补充依据 ' + (i + 1) + '\n' + text));
    if (!t.excerpt && !t.samples.length) lines.push('未附教材或题干，请核对模型补充内容。');
  } else if (item.question) {
    const q = item.question;
    lines.push(q.stem);
    if (q.options.length) lines.push(q.options.map((v: string, i: number) =>
      String.fromCharCode(65 + i) + '　' + v).join('\n'));
    lines.push(q.excerpt ? '教材节选\n' + q.excerpt : '未附教材。');
    if (q.supplement) lines.push('补充依据\n' + q.supplement);
  } else if (item.lesson) {
    const lesson = item.lesson;
    lines.push(lesson.goal);
    if (lesson.stem) lines.push('例题题干\n' + lesson.stem);
    lines.push(lesson.excerpt ? '教材节选\n' + lesson.excerpt : '未附教材。');
    if (lesson.supplement) lines.push('补充依据\n' + lesson.supplement);
  }
  return lines.join('\n\n');
}

function buildCheck(scope: ReviewCase, items: ReviewSubject[]): RequestData {
  const question = scope.kind === BANK_PEER;
  const plan = scope.kind === PLAN_PEER;
  const instruction = '你负责独立复核学习内容。仅输出 JSON：{"checks":[{"no":1,"status":"通过","reason":"简短可核查的理由","revision":"","answer":""}]}。' +
    '逐项原样使用 items 的 no，每个编号恰好一次。status 只能是通过、建议修订、待核对。reason 为 1–500 字，指出具体依据或疑点。' +
    '只能依据输入，未给原文不声称查过资料，缺图缺条件时标待核对。不要返回网址或工具。' +
    (question ? '独立解答每道题，检查题目是否可解、选项是否有效。不得猜测出题者答案。' +
      'answer 客观题填正确选项的大写字母，例如 A 或 AC，判断题正确为 A、错误为 B。主观题给不超过 320 字的参考答案。无解时填空串并标待核对。revision 留空。' :
      plan ? '检查计划是否符合目标、原题样例和所列教材，目标是否可验收、前置是否合理、估时和训练量是否匹配。' +
        '样例只是节选，未展示的其他知识点和题目不可臆测。若需调整目标，用 revision 给出 600 字内可直接替换的 objective，其他情况留空。answer 留空。' :
        '对照教材和可选原题检查概念、例题、步骤和自测答案的一致性，有歧义指出原因。若讲解有误，revision 给出 1200 字内修订版 intro，其余留空。answer 留空。');
  const body: ReviewInput = {task: scope.kind, goal: scope.goal, items: items.map((item: ReviewSubject) => item.input)};
  return requestData(instruction, JSON.stringify(body), 400 + (question ? 700 : 1100) * items.length + (scope.kind === LESSON_PEER ? 1400 : 0));
}

// A bounded prefix is approved. Short contexts reduce batch size instead of dropping input text.
export function reviewPreview(scope: ReviewCase, p: ModelProfile, maxCalls: number, again: boolean = false,
  start: string = ''): ReviewPreview {
  requireThat(!p.embedding && Number.isInteger(maxCalls) && maxCalls >= 1 && maxCalls <= 10, '请选择复核连接和批次数。');
  const done = new Set<string>(scope.marks.map((m: PeerMark) => m.target));
  const first = start ? scope.items.findIndex((item: ReviewSubject) => item.key === start) : 0;
  requireThat(first >= 0 && (again || !start), '复核起点已变化，请重新选择。');
  const pending = again ? scope.items.slice(first) : scope.items.filter((item: ReviewSubject) => !done.has(item.key));
  const preview: ReviewPreview = {batches: [], input: 0, output: 0, count: 0, remaining: pending.length, start: start};
  while (preview.count < pending.length && preview.batches.length < maxCalls) {
    let n = Math.min(scope.kind === BANK_PEER ? 5 : 3, pending.length - preview.count);
    let items = pending.slice(preview.count, preview.count + n);
    let req = buildCheck(scope, items);
    while (n > 1 && (inputEstimate(req) + Math.min(req.tokens, p.limit) > p.context || req.tokens > p.limit)) {
      items = pending.slice(preview.count, preview.count + (--n));
      req = buildCheck(scope, items);
    }
    const input = inputEstimate(req);
    const output = Math.min(req.tokens, p.limit);
    const amount = cost(p, preview.input + input, preview.output + output);
    try {
      requestBody(p, req);
      canSend(p, preview.batches.length + 1);
      canReserve(p, amount);
    } catch (e) {
      if (preview.count) break;
      throw e as Error;
    }
    preview.batches.push({items: items, data: req});
    preview.input += input;
    preview.output += output;
    preview.count += n;
    preview.remaining -= n;
  }
  requireThat(preview.count > 0, '当前内容已复核。');
  return preview;
}

function fragment(text: string | undefined, max: number): string {
  return text === undefined || text === '' ? '' : safeText(text, max);
}

export function gradeReview(scope: ReviewCase, batch: ReviewBatch, raw: string, p: ModelProfile,
  actual: string = ''): PeerMark[] {
  const parsed = readObject(raw) as CheckResponse;
  requireThat(Array.isArray(parsed.checks) && parsed.checks.length === batch.items.length, '复核结果数量不符，未采用此批。');
  const output: PeerMark[] = [];
  const seen = new Set<number>();
  for (const row of parsed.checks) {
    if (!row || !Number.isInteger(row.no) || seen.has(row.no)) throw new UserError('复核编号错误或重复。');
    seen.add(row.no);
    const target = batch.items.find((item: ReviewSubject) => item.input.no === row.no);
    if (!target) throw new UserError('复核包含未授权的编号。');
    requireThat(['通过', '建议修订', '待核对'].includes(row.status), '未知复核结论，请重新核对。');
    const reason = safeText(row.reason, 500);
    const answer = fragment(row.answer, 320);
    const revision = fragment(row.revision, scope.kind === LESSON_PEER ? 1200 : 600);
    let status = row.status;
    if (scope.kind === BANK_PEER) {
      requireThat(!revision && (!!answer || status !== '通过'), '复核缺少独立答案或试图改写题目。');
      if (target.truth && answer) {
        const letters = answer.toUpperCase().replace(/[\s,，、]/g, '').split('');
        const q = target.input.question;
        requireThat(!!q && letters.length > 0 && (q.type === 'multiple' ? letters.length > 1 : letters.length === 1) &&
          letters.every((x: string) => /^[A-Z]$/.test(x) && x.charCodeAt(0) - 65 < (q?.options.length || 0)) &&
          new Set<string>(letters).size === letters.length, '复核返回了无效选项。');
        if (letters.sort().join('') !== target.truth) status = '答案分歧';
        else if (status === '通过') status = '答案一致';
      } else if (status === '通过') status = '待核对';
    } else {
      requireThat(!answer && (!revision || status === '建议修订'), '复核建议与结论不符，未采用此批。');
    }
    const model = actual || p.model;
    const same = p.id === scope.profile || contributed(target, p.model) || contributed(target, model);
    output.push({target: target.key, label: target.title.slice(0, 160), model: model, time: Date.now(), same: same,
      status: status, reason: reason, answer: answer, revision: revision});
  }
  return output;
}

export function mergeReview(prior: PeerMark[], results: PeerMark[]): PeerMark[] {
  const ids = new Set<string>(results.map((r: PeerMark) => r.target));
  return prior.filter((r: PeerMark) => !ids.has(r.target)).concat(copy(results));
}

export function revisedPlan(s: Space, job: Job, keys: string[]): GoalVersion {
  const version = openPlanDraft(s, job);
  const chosen = new Set<string>(keys);
  requireThat(chosen.size === keys.length, '请重新选择要采用的建议。');
  const marks = job.peer || [];
  for (const key of keys) {
    const mark = marks.find((r: PeerMark) => r.target === key);
    const i = /^p[0-9]{1,3}$/.test(key) ? Number(key.slice(1)) : -1;
    const topic = version.topics[i];
    if (!mark || !topic || normalized(topic.title) !== normalized(mark.label) || mark.status !== '建议修订') {
      throw new UserError('复核目标已变化，请重新确认。');
    }
    topic.objective = safeText(mark.revision, 600);
  }
  orderTopics(version.topics);
  if (keys.length) version.origin = 'AI 初稿 · 已采纳 ' + keys.length + ' 条复核建议';
  return version;
}

export function questionReview(s: Space, key: string): PeerMark | undefined {
  for (const j of s.jobs) {
    if (j.kind !== BANK_JOB || !j.peer) continue;
    const found = j.peer.find((m: PeerMark) => m.target === key);
    if (found) return found;
  }
  return undefined;
}
