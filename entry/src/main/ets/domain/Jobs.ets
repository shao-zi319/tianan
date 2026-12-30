import { current, Space, Batch, Job, Paper, Edition, TYPES, Topic } from './Types';
import { newBatch, newJob, acceptPlanDraft, planPrompt, questionPrompt, readObject, safeText, PLAN_JOB, BANK_JOB } from './PlanningAI';
import { normalized, requireThat, UserError, uid, unique } from './Common';
import { Question } from '../model/Quiz';
import { questionIssue } from '../model/Validation';
import { info, paperOf, newPaper, saveQuestion, decodePaper, currentQuestions } from './Bank';
import { RequestData } from './Protocol';

interface GeneratedList { questions: Object[]; }
interface SingleList { title: string; questions: Object[]; }

export interface Target { topic: string; count: number; citation: string; }
export interface JobSummary { total: number; received: number; remaining: number; calls: number; }

export function writingJob(name: string, targets: Target[], types: string[], level: number, size: number = 3): Job {
  requireThat(!!name.trim() && name.length <= 120 && !/[\r\n]/.test(name), '请输入题库名称，最多 120 字。');
  requireThat(targets.length > 0 && targets.length <= 60, '请选择知识点，单次最多 60 道。');
  requireThat(types.length > 0 && types.every((k: string) => TYPES.includes(k)) && [1, 2, 3].includes(level),
    '请选择希望生成的题型和难度。');
  requireThat(Number.isInteger(size) && size >= 1 && size <= 5, '单批题量应在 1 至 5 题。');
  const batches: Batch[] = [];
  let total = 0;
  for (const target of targets) {
    total += target.count;
    requireThat(Number.isInteger(target.count) && target.count > 0 && total <= 60, '生成数量应在 1 至 60 道，建议先从少量试题开始。');
    for (let i = 0; i < target.count; i += size) {
      const count = Math.min(size, target.count - i);
      const requested: string[] = [];
      for (let j = 0; j < count; j++) requested.push(types[(i + j) % types.length]);
      batches.push(newBatch(target.topic, count, requested, level, target.citation));
    }
  }
  return newJob(BANK_JOB, name.trim(), batches);
}

export function jobOf(s: Space, id: string): Job {
  const j = s.jobs.find((job: Job) => job.id === id);
  if (!j) throw new UserError('任务已移除。');
  return j;
}

export function summary(job: Job): JobSummary {
  const value: JobSummary = { total: 0, received: 0, remaining: 0, calls: 0 };
  job.batches.forEach((b: Batch) => {
    value.total += b.count;
    value.received += b.accepted;
    if (b.count > b.accepted) value.calls++;
  });
  value.remaining = value.total - value.received;
  return value;
}

export function pendingRequests(s: Space, job: Job): RequestData[] {
  const data = summary(job);
  requireThat(job.state !== '已取消' && data.remaining > 0 && data.total <= 60, '此任务已结束或超过请求上限。');
  if (job.kind === PLAN_JOB) {
    requireThat(job.batches.length === 1 && data.total === 1, '规划任务的结构异常。');
    return [planPrompt(s, job)];
  }
  requireThat(job.kind === BANK_JOB && job.title.trim().length > 0 && job.title.length <= 120, '无效的出题任务。');
  if (job.paper) {
    const paper = paperOf(s, job.paper);
    requireThat(!paper.archived && paper.keys.length + data.remaining <= 500, '目标题库已归档或空间不足，请先整理题库。');
  }
  const result: RequestData[] = [];
  job.batches.forEach((b: Batch, i: number) => {
    if (b.accepted < b.count) result.push(questionPrompt(s, b, i));
  });
  return result;
}

function fromItem(item: Object, wanted: string[]): Question {
  requireThat(!!item && typeof item === 'object' && !Array.isArray(item) &&
    Object.keys(item).every((k: string) => ['type', 'stem', 'options', 'answer', 'reference', 'analysis'].includes(k)), '题目字段不符合约定。');
  const list: SingleList = { title: '待核验', questions: [item] };
  const q = decodePaper(JSON.stringify(list)).questions[0];
  requireThat(wanted.includes(q.type), '题型与批次不符。');
  const issue = questionIssue(q);
  if (issue) throw new UserError(issue);
  safeText(q.stem, 16000);
  safeText(q.analysis, 24000);
  if (q.reference) safeText(q.reference, 16000);
  q.options.forEach((v: string) => { safeText(v, 6000); });
  requireThat(!/(?:历年|官方|考试|原版|本题为|全国|高考|考研|[0-9]{4}年?)真题|真题原题|真题[:：]|【真题】/.test(q.stem + q.analysis),
    '不能声称为真题。');
  if (q.type === 'judge') requireThat(q.options.join('|') === '正确|错误', '判断选项必须按正确、错误排列。');
  if (q.type === 'fill') {
    const count = (q.stem.match(/_{3,}/g) || []).length;
    requireThat(count > 0 && count === (q.reference || '').split('；').length, '空位与答案不匹配。');
  }
  q.id = uid('generated');
  return q;
}

// Retain valid items independently. The remaining type list is the exact unsatisfied part of this batch.
function acceptQuestions(s: Space, job: Job, b: Batch, raw: string, model: string): void {
  const parsed = readObject(raw) as GeneratedList;
  requireThat(Array.isArray(parsed.questions) && parsed.questions.length > 0 && parsed.questions.length <= 10,
    '回复缺少有效的 questions 数组或数量异常。');
  const seen = new Set<string>(currentQuestions(s, '', true).map((q: Edition) => normalized(q.stem)));
  const meta = info(b.topic, 'AI 原创');
  meta.level = b.level;
  meta.citation = b.citation;
  meta.verified = false;
  meta.model = model;
  let invalid = 0;
  let repeated = 0;
  for (const item of parsed.questions) {
    if (b.accepted >= b.count) break;
    let question: Question;
    try { question = fromItem(item, b.types); }
    catch (_) { invalid++; continue; }
    if (seen.has(normalized(question.stem))) { repeated++; continue; }
    if (!job.paper) job.paper = newPaper(s, job.title, 'AI 原创').id;
    saveQuestion(s, paperOf(s, job.paper), question, meta);
    seen.add(normalized(question.stem));
    b.types.splice(b.types.indexOf(question.type), 1);
    b.accepted++;
  }
  if (b.count > b.accepted) {
    b.error = '待补 ' + (b.count - b.accepted) + ' 题 · 不合规范 ' + invalid + ' · 与已有题干重复 ' + repeated;
  }
}

export function acceptBatch(s: Space, job: Job, b: Batch, raw: string, model: string): void {
  if (b.accepted >= b.count) return;
  requireThat(b.state === '运行中' && job.state === '运行中', '任务已停止。');
  b.error = '';
  if (job.kind === PLAN_JOB) acceptPlanDraft(s, job, raw);
  else acceptQuestions(s, job, b, raw, model);
  b.state = b.accepted === b.count ? '已完成' : b.accepted ? '部分完成' : '校验失败';
  job.state = summary(job).remaining ? '运行中' : '已完成';
}

export function interruptJob(job: Job, reason: string, cancelled: boolean = false): void {
  job.batches.forEach((b: Batch) => {
    if (b.state !== '运行中') return;
    b.state = '中断';
    b.error = reason;
  });
  job.state = cancelled ? '已取消' : '已暂停';
}

export function recoverJobs(s: Space): boolean {
  let changed = false;
  for (const job of s.jobs) {
    if (job.state === '运行中' || job.batches.some((b: Batch) => b.state === '运行中')) {
      interruptJob(job, '上次请求结果未知，重新发送可能再次计费。');
      changed = true;
    }
  }
  return changed;
}
