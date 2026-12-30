import { Space, Edition, Session, Task, Activity, current, activePlan } from './Types';
import { answered, practiceProgress, remainingTask, sessionOf } from './Practice';
import { resolveIds, topicAliases } from './TopicMap';
import { available } from './Bank';
import { dateKey, requireThat, UserError, uid } from './Common';

export interface TaskMatch {
  task: Task;
  keys: string[];
  left: number;
}

function sameDay(s: Space, r: Session, day: string): boolean {
  const p = activePlan(s);
  return s.state === '学习中' && !!p && p.created <= r.started && r.mode === '刷题' &&
    r.finished > 0 && dateKey(r.started) === day && dateKey(r.finished) === day;
}

// This only offers a match. Opening the report never changes a score, a task or a timer.
function matchPool(s: Space, r: Session, day: string, grouped: boolean): TaskMatch[] {
  const plan = activePlan(s);
  if (!plan || r.task || !sameDay(s, r, day) ||
    !s.activity.some((a: Activity) => a.detail === r.id && a.kind === '自主练习')) return [];
  const used = new Set<string>();
  for (const a of s.activity) if (a.task) used.add(a.task);
  for (const row of s.sessions) if (!row.finished && row.task) used.add(row.task);
  const progress = practiceProgress(s);
  const aliases = topicAliases(current(s).topics);
  const catalog = new Map<string, Edition>();
  for (const q of available(s)) catalog.set(q.key, q);
  const pool = new Map<string, string[]>();
  for (const item of r.items) {
    const q = catalog.get(item.key);
    if (!q || !answered(item)) continue;
    for (const id of resolveIds(q.topics, aliases)) {
      if (progress.byTopic.get(id)?.has(q.id)) continue;
      const keys = pool.get(id) || [];
      keys.push(q.key);
      pool.set(id, keys);
    }
  }
  const result: TaskMatch[] = [];
  for (const t of plan.tasks) {
    const keys = pool.get(t.topic);
    if (t.date > day || t.kind !== '练习' || !keys || used.has(t.id)) continue;
    const left = remainingTask(t, progress).count;
    if (left) {
      result.push({task: t, left: left, keys: grouped ? keys : keys.slice(0, left)});
      if (!grouped) pool.delete(t.topic);
    }
  }
  return result;
}

export function taskMatches(s: Space, r: Session, day: string = dateKey()): TaskMatch[] {
  return matchPool(s, r, day, false);
}

// When a slot is full, follow alternate topic choices until one assigned question
// can move. Only change the matches once we have found a free slot.
function assignQuestion(key: string, choices: Map<string, TaskMatch[]>): void {
  const queue: string[] = [key];
  const visited = new Set<string>();
  const parent = new Map<string, TaskMatch>();
  const incoming = new Map<string, string>();
  for (let cursor = 0; cursor < queue.length; cursor++) {
    const next = queue[cursor];
    for (const match of choices.get(next) || []) {
      if (visited.has(match.task.id)) continue;
      visited.add(match.task.id);
      if (match.keys.length < match.left) {
        match.keys.push(next);
        let moved = next;
        while (moved !== key) {
          const from = parent.get(moved);
          if (!from) break;
          const replacement = incoming.get(from.task.id) || key;
          from.keys[from.keys.indexOf(moved)] = replacement;
          moved = replacement;
        }
        return;
      }
      incoming.set(match.task.id, next);
      for (const occupied of match.keys) {
        parent.set(occupied, match);
        queue.push(occupied);
      }
    }
  }
}

// Match the least flexible questions first, then fill remaining slots in schedule order.
// A question with several tags can occupy only one slot on this paper.
export function groupedMatches(s: Space, r: Session, day: string = dateKey()): TaskMatch[] {
  const matches = matchPool(s, r, day, true);
  if (matches.length < 2) return [];
  const choices = new Map<string, TaskMatch[]>();
  for (const m of matches) {
    for (const key of m.keys) {
      const tasks = choices.get(key) || [];
      tasks.push(m);
      choices.set(key, tasks);
    }
    m.keys = [];
  }
  const keys = Array.from(choices.keys()).sort((a: string, b: string) =>
    (choices.get(a)?.length || 0) - (choices.get(b)?.length || 0));
  for (const key of keys) assignQuestion(key, choices);
  return matches.filter((m: TaskMatch) => m.keys.length);
}

export function canUnlink(s: Space, r: Session, day: string = dateKey()): boolean {
  if (!r.task || !r.planKeys?.length || !sameDay(s, r, day)) return false;
  const p = activePlan(s);
  if (!p) return false;
  const planIds = new Set<string>(p.tasks.map((t: Task) => t.id));
  const links = new Set<string>(r.planTasks?.length ? r.planTasks : [r.task]);
  for (const id of links) if (!planIds.has(id)) return false;
  return !s.sessions.some((row: Session) => row.id !== r.id &&
    (links.has(row.task) || !!row.planTasks?.some((id: string) => links.has(id))) &&
    (!row.finished || row.finished >= r.finished));
}

// One timed activity per paper. Additional topic receipts only identify the tasks completed.
export function linkPractice(s: Space, sessionId: string, taskId: string, day: string = dateKey()): void {
  const r = sessionOf(s, sessionId);
  const a = s.activity.find((entry: Activity) => entry.detail === r.id &&
    ['自主练习', '练习进度', '练习'].includes(entry.kind));
  if (!a) throw new UserError('找不到本次练习记录。');
  if (!taskId) {
    requireThat(canUnlink(s, r, day), '任务或计划已有变化，无法撤销。');
    s.activity = s.activity.filter((v: Activity) => v.id === a.id || v.detail !== r.id ||
      (v.kind !== '练习' && v.kind !== '练习进度'));
    r.task = '';
    r.planKeys = [];
    if (r.planTasks) r.planTasks = [];
    a.task = '';
    a.topic = '';
    a.kind = '自主练习';
    return;
  }
  const all = taskId === '*';
  const matches = all ? groupedMatches(s, r, day) : taskMatches(s, r, day).filter((m: TaskMatch) => m.task.id === taskId);
  if (matches.length < (all ? 2 : 1)) throw new UserError('当天的任务已有变化，请重新查看计划。');
  r.task = matches[0].task.id;
  const keys: string[] = [];
  const targets: string[] = [];
  for (let i = 0; i < matches.length; i++) {
    const m = matches[i];
    for (const key of m.keys) {
      keys.push(key);
      targets.push(m.task.id);
    }
    const log: Activity = i ? {id: uid('activity'), detail: r.id, date: a.date, task: '', topic: '', minutes: 0, kind: ''} : a;
    log.topic = m.task.topic;
    log.task = m.left === m.keys.length ? m.task.id : '';
    log.kind = log.task ? '练习' : '练习进度';
    if (i) s.activity.push(log);
  }
  r.planKeys = keys;
  if (all || r.planTasks) r.planTasks = targets;
}

// Each practice slot consumes different logical questions, including across split days.
export function practiceGaps(s: Space, tasks: Task[]): Map<string, number> {
  const gaps = new Map<string, number>();
  if (!tasks.some((t: Task) => t.kind === '练习')) return gaps;
  const progress = practiceProgress(s);
  const aliases = topicAliases(current(s).topics);
  const pool = new Map<string, Set<string>>();
  for (const q of available(s)) {
    for (const id of resolveIds(q.topics, aliases)) {
      if (progress.byTopic.get(id)?.has(q.id)) continue;
      const ids = pool.get(id) || new Set<string>();
      ids.add(q.id);
      pool.set(id, ids);
    }
  }
  const assigned = new Map<string, number>();
  for (const t of tasks) {
    if (t.kind !== '练习') continue;
    const used = assigned.get(t.topic) || 0;
    const left = Math.max(0, (pool.get(t.topic)?.size || 0) - used);
    if (t.count > left) gaps.set(t.id, t.count - left);
    assigned.set(t.topic, used + t.count);
  }
  return gaps;
}
