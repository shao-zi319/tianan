import { setReferences } from './SourcePositions';
import { Space, Topic, Edition, Job, Chunk, Source, GoalVersion, current, activePlan } from './Types';
import { coverage, Coverage, available, currentQuestions, saveQuestion, questionMeta, paperOf } from './Bank';
import { requireThat, dateKey, UserError } from './Common';
import { version } from './Planner';
import { resolveIds, topicAliases } from './TopicMap';
import { chunkOf } from './Library';

export interface Preparation {
  files: number;
  readable: number;
  topics: number;
  gap: number;
  waiting: number;
  resume: string;
  ready: number;
  next: string;
}

export function reviewQueue(s: Space, paper: string = '', day: string = dateKey()): Edition[] {
  const ignored = new Set<string>(s.excluded);
  const agenda = activePlan(s);
  const due = new Set<string>();
  if (agenda) {
    for (const t of agenda.tasks) if (t.date <= day && t.kind === '练习') due.add(t.topic);
  }
  const links = topicAliases(current(s).topics);
  const first: Edition[] = [];
  const later: Edition[] = [];
  for (const q of currentQuestions(s, paper)) {
    if (q.verified || ignored.has(q.key)) continue;
    if (resolveIds(q.topics, links).some((id: string) => due.has(id))) first.push(q);
    else later.push(q);
  }
  return first.concat(later);
}

export function preparation(s: Space): Preparation {
  const active = new Set<string>(s.sources.filter((f: Source) => !f.archived).map((f: Source) => f.id));
  const readable = new Set<string>();
  for (const c of s.chunks) if (active.has(c.source) && c.text.trim()) readable.add(c.source);
  const rows = coverage(s).filter((row: Coverage) => !row.topic.skipped);
  const gap = rows.reduce((n: number, row: Coverage) => n + row.gap, 0);
  const plan = s.state === '草稿';
  const pending = s.jobs.find((j: Job) => {
    if (j.kind !== (plan ? 'AI 规划' : 'AI 出题')) return false;
    if (!plan) return j.state === '已暂停';
    if (!['已完成', '已暂停', '部分完成', '校验失败'].includes(j.state)) return false;
    try { return (JSON.parse(j.draft) as PlanReference).version === current(s).id; } catch (_) { return false; }
  });
  const waiting = reviewQueue(s).length;
  let next = '';
  if (plan) next = pending ? '规划草稿' : '草稿';
  else if (s.state === '学习中' && s.planId) {
    if (waiting) next = '核验';
    else if (pending) next = '续建';
    else if (gap) next = '补题';
  }
  return {files: active.size, readable: readable.size, topics: rows.length, gap: gap, waiting: waiting,
    resume: pending?.id || '', ready: rows.filter((row: Coverage) => !row.gap).length, next: next};
}

interface PlanReference { version?: string; }

export function verifyEdition(s: Space, key: string, approve: boolean): string {
  const q = reviewQueue(s).find((row: Edition) => row.key === key);
  if (!q) throw new UserError('此题已经处理，请重新打开核验列表。');
  if (!approve) {
    s.excluded.push(key);
    return '';
  }
  const meta = questionMeta(q);
  meta.verified = true;
  return saveQuestion(s, paperOf(s, q.paper), q, meta, key).key;
}

// Practice only the exact revisions approved in this pass. Stay within a short, deliberate session.
export function newlyVerified(s: Space, keys: string[]): Edition[] {
  if (!keys.length) return [];
  const allowed = new Map<string, Edition>();
  for (const q of available(s)) allowed.set(q.key, q);
  const rows: Edition[] = [];
  for (const key of keys) {
    const q = allowed.get(key);
    if (!q) continue;
    allowed.delete(key);
    rows.push(q);
    if (rows.length === 10) break;
  }
  return rows;
}

export function sourceDraft(s: Space, topic: string, piece: string, primary: boolean, offset: number = -1): GoalVersion {
  const v = current(s);
  const draft = version(v.goal, v.topics, '关联资料');
  const t = draft.topics.find((row: Topic) => row.id === topic);
  const c = chunkOf(s, piece);
  if (!t || !c || !s.sources.some((f: Source) => f.id === c.source && !f.archived)) {
    throw new UserError('原文或知识点已变更，请重新选择。');
  }
  const more = (t.extraSources || []).filter((id: string) => id !== piece);
  requireThat(t.source !== piece && (primary || !t.extraSources?.includes(piece)), '本段已经关联该知识点。');
  requireThat(offset === -1 || (Number.isSafeInteger(offset) && offset >= 0 && offset < c.text.length &&
    !/[\uDC00-\uDFFF]/.test(c.text[offset])), '请重新定位资料。');
  const ids = (t.source ? [t.source] : []).concat(more);
  if (primary || !t.source) ids.unshift(piece);
  else ids.push(piece);
  requireThat(ids.length <= 41, '附加资料已满，请先在学习内容里整理引用。');
  setReferences(t, ids, undefined, piece, offset);
  return draft;
}
