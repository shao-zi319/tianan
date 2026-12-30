import { Space, current, GoalVersion, Topic, newTopic, Job, Batch, TYPES, DIFFICULTY } from './Types';
import { requireThat, UserError, uid, copy, normalized, unique } from './Common';
import { version, orderTopics } from './Planner';
import { chunkOf, cite } from './Library';
import { RequestData, requestData } from './Protocol';

export const PLAN_JOB: string = 'AI 规划';
export const BANK_JOB: string = 'AI 出题';

interface PlanRecord { version: string; instruction: string; answer: string; }
interface PlanInfo { task: string; goal: string; aim: string; ability: string; basis: string; scope: string;
  existing: string[]; instruction: string; excerpt: string; }
interface Proposed { title: string; module: string; objective: string; minutes: number; target: number;
  priority: number; requires: string[]; }
interface Outline { topics: Proposed[]; }
interface QuestionInput { task: string; topic: string; module: string; objective: string; types: string[];
  difficulty: string; count: number; excerpt: string; batch: number; variant: string; }

export function newBatch(topic: string, count: number, types: string[], level: number, citation: string): Batch {
  return { id: uid('batch'), topic: topic, count: count, types: types, level: level, citation: citation, accepted: 0,
    state: '待执行', error: '' };
}

export function newJob(kind: string, title: string, batches: Batch[]): Job {
  return { id: uid('job'), title: title, kind: kind, profile: '', model: '', created: Date.now(),
    batches: batches, paper: '', state: '待确认', draft: '' };
}

export function planningJob(s: Space, instruction: string, citation: string): Job {
  const v = current(s);
  const job = newJob(PLAN_JOB, '规划 · ' + v.goal.title, [newBatch('', 1, [], 1, citation)]);
  const record: PlanRecord = { version: v.id, instruction: instruction.trim().slice(0, 1600), answer: '' };
  job.draft = JSON.stringify(record);
  return job;
}

function planRecord(s: Space, job: Job): PlanRecord {
  let record: PlanRecord;
  try { record = JSON.parse(job.draft) as PlanRecord; }
  catch (_) { throw new UserError('无法读取规划草稿，请重新规划。'); }
  requireThat(!!record && typeof record.instruction === 'string' && record.instruction.length <= 1600 &&
    typeof record.answer === 'string' && record.answer.length <= 60000, '草稿内容无法读取。');
  requireThat(record.version === current(s).id, '目标版本已变化，请基于最新目标发起规划，避免覆盖已确认的修改。');
  return record;
}

export function planPrompt(s: Space, job: Job): RequestData {
  const v = current(s);
  const record = planRecord(s, job);
  const content: PlanInfo = { task: 'plan', goal: v.goal.title, aim: v.goal.target, ability: v.goal.ability,
    basis: v.goal.basis, scope: v.goal.scope, existing: v.topics.map((t: Topic) => t.title), instruction: record.instruction,
    excerpt: selectedText(s, job.batches[0].citation) };
  const rules = '拟订学习目标的知识点初稿。只输出一个 JSON 对象，格式为 {"topics":[{"title":"知识点名称","module":"模块",' +
    '"objective":"可检验的能力","minutes":25,"priority":2,"target":5,"requires":["前置点名称"]}]}。' +
    '给出 1 到 40 个不重复的知识点。沿用已有名称，新增内容应与目标相关。' +
    'minutes 为学习分钟数（1–2400），priority 为 1–3 且 3 最高，target 为 0–100 的练习题数。' +
    'requires 只能含本次返回的名称，不可成环。没有前置时给空数组。没有证据时只提学习建议。不要安排具体日期。';
  return requestData(rules, JSON.stringify(content), 8192);
}

export function selectedText(s: Space, id: string, length: number = 6000): string {
  if (!id) return '';
  const c = chunkOf(s, id);
  if (!c) throw new UserError('所选资料已失效，请重新选择。');
  return c.text.slice(0, length);
}

export function readObject(raw: string): Object {
  const value = raw.trim().replace(/^\x60{3}(?:json)?\s*/i, '').replace(/\s*\x60{3}$/, '');
  try {
    const data: Object = JSON.parse(value);
    if (data && typeof data === 'object' && !Array.isArray(data)) return data;
  } catch (_) {}
  throw new UserError('未收到完整的 JSON 对象，请尝试支持结构化回复的模型。');
}

export function safeText(value: string, max: number): string {
  requireThat(typeof value === 'string' && value.trim().length > 0 && value.length <= max &&
    !/[\u0000-\u0008\u000B\u000C\u000E-\u001F]|<\s*\/?\s*(script|iframe|style|form|object|embed|img|svg|audio|video|link|meta)\b|javascript:|data:\s*text\/html|https?:\/\//i.test(value),
    '内容为空、过长，或含外链和活动标签。');
  return value.trim();
}

function outline(s: Space, raw: string, model: string, citation: string): GoalVersion {
  const v = current(s);
  const parsed = readObject(raw) as Outline;
  requireThat(Array.isArray(parsed.topics) && parsed.topics.length > 0 && parsed.topics.length <= 40,
    '规划需包含 1 至 40 个知识点。');
  const names = new Map<string, string>();
  const existing = new Map<string, Topic>();
  v.topics.forEach((t: Topic) => {
    names.set(normalized(t.title), t.id);
    existing.set(normalized(t.title), t);
  });
  const changes: Topic[] = [];
  const used = new Set<string>();
  for (const item of parsed.topics) {
    requireThat(!!item && typeof item === 'object', '规划中的知识点格式无效。');
    const title = safeText(item.title, 100);
    const token = normalized(title);
    requireThat(!used.has(token) && !/[\r\n]/.test(title), '知识点名称重复或格式有误。');
    used.add(token);
    const old = existing.get(token);
    const t = old ? copy(old) : newTopic(title);
    t.module = safeText(item.module, 100);
    t.objective = safeText(item.objective, 600);
    t.minutes = item.minutes;
    t.target = item.target;
    t.priority = item.priority;
    requireThat(t.target <= 100 && Array.isArray(item.requires) && item.requires.length <= 40 &&
      item.requires.every((n: string) => typeof n === 'string' && !!n.trim() && n.length <= 100), '练习目标或前置点格式有误。');
    if (!t.source && citation) t.source = citation;
    names.set(token, t.id);
    changes.push(t);
  }
  changes.forEach((t: Topic, index: number) => {
    t.requires = unique(parsed.topics[index].requires.map((name: string) => {
      const id = names.get(normalized(name));
      if (!id) throw new UserError('草稿含未定义的前置知识点，请补充范围后重试。');
      return id;
    }));
  });
  // Preserve user-owned IDs, locks and every omitted topic. The scheduler only sees a user-confirmed version.
  const topics = changes.concat(copy(v.topics.filter((t: Topic) => !used.has(normalized(t.title)))));
  return version(v.goal, topics, 'AI 初稿 · ' + model);
}

export function acceptPlanDraft(s: Space, job: Job, raw: string): void {
  const record = planRecord(s, job);
  outline(s, raw, job.model, job.batches[0].citation);
  record.answer = raw;
  job.draft = JSON.stringify(record);
  job.batches[0].accepted = 1;
}

export function openPlanDraft(s: Space, job: Job): GoalVersion {
  const record = planRecord(s, job);
  return outline(s, record.answer, job.model, job.batches[0].citation);
}

export function questionPrompt(s: Space, b: Batch, index: number): RequestData {
  const t = current(s).topics.find((item: Topic) => item.id === b.topic && !item.skipped);
  if (!t) throw new UserError('目标中已没有对应的可用知识点，请重新选择。');
  const count = b.count - b.accepted;
  requireThat(count >= 1 && count <= 5 && b.types.length === count && b.types.every((kind: string) => TYPES.includes(kind)) &&
    [1, 2, 3].includes(b.level), '生成批次不符合当前格式，请重新创建。');
  const content: QuestionInput = { task: 'questions', topic: t.title, module: t.module, objective: t.objective,
    types: b.types, difficulty: DIFFICULTY[b.level - 1], count: count, excerpt: selectedText(s, b.citation),
    batch: index + 1, variant: String(index + 1) + '-' + String(b.accepted) };
  const rules = '为指定知识点编写原创练习，仅输出 JSON，格式为 {"questions":[{"type":"single","stem":"题干",' +
    '"options":["选项一","选项二"],"answer":["A"],"reference":"","analysis":"详细解析"}]}。' +
    '按 types 数组顺序逐项出题，共 count 道。single 只有一个答案，multiple 至少两个正确答案，judge 选项固定为正确、错误。' +
    '客观题答案为大写字母数组，选项正文不要带编号。fill 每空用 ___ 标出，reference 逐空以中文分号隔开。' +
    'short 的 reference 给出完整答案和得分点。fill 和 short 的 options、answer 都是空数组。' +
    '题目应条件完备，解析说明理由，避免重复。禁止声称是真题，禁止网址、图片、HTML、来源编号。按批次变换情境和数值。';
  return requestData(rules, JSON.stringify(content), 600 + 950 * count);
}
