import { Space, Topic, Session, Activity, Edition, Task, Plan, activePlan, current } from './Types';
import { copy, dateKey, plusDays, dayNumber, requireThat, uid, UserError } from './Common';
import { evidence, answered, candidates, practiceProgress, remainingTask, selection } from './Practice';
import { assignRecaps, activate, reviewCalendar, ReviewDay } from './Planner';
import { available, identity } from './Bank';
import { resolveIds, topicAliases } from './TopicMap';

export const DELAY_REASONS: string[] = ['时间不够', '需要巩固', '缺少资料', '缺少题目', '临时有事', '身体不适'];

export interface DayOutlook {
  slot: ReviewDay;
  tasks: Task[];
  minutes: number;
  overflow: number;
}

export interface MistakeGroup {
  reason: string;
  rows: Edition[];
}

export interface Recap {
  day: string;
  spent: number;
  completed: number;
  pending: number;
  pendingMinutes: number;
  correct: number;
  independent: number;
  assisted: number;
  self: number;
  corrected: number;
  active: number;
  reviewed: number;
  remembered: number;
  again: number;
  causes: MistakeGroup[];
  outlook: DayOutlook[];
  reason: string;
}

export interface FollowPractice {
  due: Edition[];
  upcoming: string;
  upcomingCount: number;
  variants: Edition[];
  topic: string;
}

export function noFollowPractice(): FollowPractice {
  return {due: [], upcoming: '', upcomingCount: 0, variants: [], topic: ''};
}

// Show only the current, verified editions. A historical paper must never send an
// archived or revised version back into a new session. A variant must be unseen.
export function followPractice(s: Space, r: Session, day: string): FollowPractice {
  const out = noFollowPractice();
  if (!r.finished || r.mode === '背题') return out;
  const aliases = topicAliases(current(s).topics);
  const topics = new Set<string>(current(s).topics.filter((t: Topic) => !t.skipped).map((t: Topic) => t.id));
  const byKey = new Map<string, Edition>();
  const rows = available(s);
  for (const q of rows) byKey.set(q.key, q);
  const stats = evidence(s);
  const focus = new Set<string>();
  const keys = new Set<string>();
  for (const a of r.items) {
    const q = byKey.get(a.key);
    const ev = stats.get(a.key);
    if (!q || !ev) continue;
    keys.add(a.key);
    if (ev.due > day) {
      if (!out.upcoming || ev.due < out.upcoming) {
        out.upcoming = ev.due;
        out.upcomingCount = 0;
      }
      if (ev.due === out.upcoming) out.upcomingCount++;
    }
    if (ev.wrong || a.assisted || a.self) {
      for (const id of resolveIds(q.topics, aliases)) if (topics.has(id)) focus.add(id);
    }
  }
  if (keys.size) out.due = candidates(s, selection('到期'), day).filter((q: Edition) => keys.has(q.key));
  if (!focus.size) return out;
  const used = new Set<string>();
  for (const session of s.sessions) {
    for (const item of session.items) used.add(item.key);
  }
  const seen = new Set<string>();
  const usedIds = new Set<string>();
  for (const q of s.questions) {
    if (used.has(q.key)) {
      usedIds.add(q.id);
      seen.add(identity(q));
    }
  }
  out.topic = Array.from(focus)[0];
  const taken = new Set<string>();
  const extra: Edition[] = [];
  for (const q of rows) {
    if (usedIds.has(q.id)) continue;
    const ids = resolveIds(q.topics, aliases).filter((id: string) => focus.has(id));
    if (!ids.length) continue;
    const signature = identity(q);
    if (seen.has(signature)) continue;
    seen.add(signature);
    if (ids.some((id: string) => !taken.has(id))) {
      out.variants.push(q);
      ids.forEach((id: string) => taken.add(id));
    } else if (extra.length < 5) extra.push(q);
    if (out.variants.length === 5) break;
  }
  out.variants = out.variants.concat(extra).slice(0, 5);
  return out;
}

export function recap(s: Space, day: string): Recap {
  const plan = activePlan(s);
  const slots = reviewCalendar(s, current(s).goal, day, 8);
  const days = new Map<string, DayOutlook>();
  const out: Recap = {day: day, spent: slots[0].spent, completed: 0, pending: 0, pendingMinutes: 0,
    correct: 0, independent: 0, assisted: 0, self: 0, corrected: 0, active: 0, reviewed: slots[0].completedQuestions,
    remembered: 0, again: 0, causes: [], outlook: [], reason: ''};
  for (const slot of slots) {
    const entry: DayOutlook = {slot: slot, tasks: [], minutes: slot.minutes, overflow: 0};
    out.outlook.push(entry);
    days.set(slot.date, entry);
  }
  const completed = new Set<string>();
  for (const a of s.activity) {
    if (a.task) completed.add(a.task);
    if (a.date !== day) continue;
    if (a.task) out.completed++;
    if (a.kind === '卡片复习') {
      if (a.detail.endsWith(' · 记住了')) out.remembered++;
      else out.again++;
    }
    if (a.kind === '延误记录') out.reason = a.detail;
  }
  const progress = practiceProgress(s);
  for (const t of plan?.tasks || []) {
    if (completed.has(t.id)) continue;
    const left = remainingTask(t, progress);
    if (!left.minutes) continue;
    if (t.date <= day) {
      out.pending++;
      out.pendingMinutes += left.minutes;
    }
    const row = days.get(t.date < day ? day : t.date);
    if (row) {
      row.tasks.push(left);
      row.minutes += left.minutes;
      row.overflow = Math.max(0, row.minutes + row.slot.spent - row.slot.capacity);
    }
  }
  const stats = evidence(s);
  const byKey = new Map<string, Edition>();
  for (const q of available(s)) byKey.set(q.key, q);
  const groups = new Map<string, MistakeGroup>();
  const seen = new Set<string>();
  const earlier = new Set<string>();
  const corrected = new Set<string>();
  const acts = s.sessions.filter((r: Session) => r.mode !== '背题' && r.finished && dateKey(r.finished) === day);
  for (const r of acts) {
    for (const a of r.items) {
      if (a.assisted) out.assisted++;
      else if (a.self || a.verdict === 'self') out.self++;
      else if (a.verdict && answered(a)) {
        out.independent++;
        if (a.verdict === 'right') out.correct++;
      }
      if (a.verdict === 'right' && !a.assisted && !a.self) corrected.add(a.key);
      if (a.verdict !== 'wrong' && a.verdict !== 'partial') continue;
      const q = byKey.get(a.key);
      if (!q || seen.has(a.key) || !stats.get(a.key)?.wrong) continue;
      const reason = a.reason || (answered(a) ? '待核对错因' : '未作答');
      let group = groups.get(reason);
      if (!group) group = {reason: reason, rows: []};
      group.rows.push(q);
      groups.set(reason, group);
      seen.add(a.key);
      out.active++;
    }
  }
  if (corrected.size) {
    const firstTry = new Map<string, number>();
    for (const r of acts) for (const a of r.items) {
      if (corrected.has(a.key) && a.verdict === 'right' && !a.self && !a.assisted) {
        firstTry.set(a.key, Math.max(firstTry.get(a.key) || 0, a.at));
      }
    }
    for (const r of s.sessions) {
      if (r.mode === '背题' || !r.finished) continue;
      for (const a of r.items) {
        if ((a.verdict === 'wrong' || a.verdict === 'partial') && (firstTry.get(a.key) || 0) > a.at &&
          !stats.get(a.key)?.wrong && byKey.has(a.key)) earlier.add(a.key);
      }
    }
    out.corrected = earlier.size;
  }
  out.causes = Array.from(groups.values()).sort((a: MistakeGroup, b: MistakeGroup) => b.rows.length - a.rows.length);
  return out;
}

// A reason is a user annotation. Never put the task ID on this activity, which
// would falsely turn an unfinished task into a completed one.
export function recordDelay(s: Space, day: string, reason: string): void {
  requireThat(DELAY_REASONS.includes(reason), '请选择未完成的原因。');
  requireThat(s.state === '学习中' && !!activePlan(s), '请先恢复学习计划。');
  const old = s.activity.find((a: Activity) => a.date === day && a.kind === '延误记录');
  if (old) old.detail = reason;
  else s.activity.push({id: uid('activity'), date: day, minutes: 0, task: '', topic: '', kind: '延误记录', detail: reason});
}

export interface Shift {
  plan: Plan;
  previous: string;
  day: string;
  reason: string;
  moved: string[];
  labels: string[];
}

// Move whole blocks, keep IDs and every submitted or unfinished paper intact.
// Preserve the topic order of the source plan and never pull a future task earlier.
export function shiftPreview(s: Space, day: string, reason: string): Shift {
  const plan = activePlan(s);
  if (!plan || s.state !== '学习中') throw new UserError('请先恢复学习计划。');
  requireThat(DELAY_REASONS.includes(reason), '请先选择未完成的原因。');
  const tomorrow = plusDays(day, 1);
  const count = dayNumber(plan.end) - dayNumber(day);
  requireThat(count >= 1 && count <= 730, '没有可顺延的学习日，请先调整目标期限。');
  const next = copy(plan);
  next.id = uid('plan');
  next.reason = day + ' 顺延 · ' + reason;
  next.created = Date.now();
  const out: Shift = {plan: next, previous: plan.id, day: day, reason: reason, moved: [], labels: []};
  const slots = reviewCalendar(s, current(s).goal, tomorrow, count);
  const done = new Set<string>(s.activity.map((a: Activity) => a.task));
  const progress = practiceProgress(s);
  const topics = new Map<string, Topic>();
  for (const t of current(s).topics) topics.set(t.id, t);
  const order = new Map<string, number>();
  const remaining = new Map<string, number>();
  let carry = false;
  for (let i = 0; i < next.tasks.length; i++) {
    const task = next.tasks[i];
    order.set(task.id, i);
    if (done.has(task.id)) continue;
    const minutes = remainingTask(task, progress).minutes;
    if (!minutes) continue;
    remaining.set(task.id, minutes);
    if (task.date <= day) carry = true;
    if (!task.locked) continue;
    const index = dayNumber(task.date) - dayNumber(tomorrow);
    requireThat(index >= 0 && index < count && slots[index].free >= minutes,
      '「' + task.title + '」有锁定日期，先调整日期或完成锁定任务。');
    slots[index].free -= minutes;
  }
  requireThat(carry, '今天的排期已完成，无需顺延。');
  const last = new Map<string, number>();
  for (const task of next.tasks) {
    const minutes = remaining.get(task.id);
    if (!minutes) continue;
    const pin = dayNumber(task.date) - dayNumber(tomorrow);
    let from = Math.max(0, pin, last.get(task.topic) || 0);
    for (const id of topics.get(task.topic)?.requires || []) from = Math.max(from, last.get(id) || 0);
    if (task.locked) {
      requireThat(from === pin, '顺延会影响「' + task.title + '」的前置任务，请先调整其锁定日期。');
    } else {
      while (from < count && slots[from].free < minutes) from++;
      requireThat(from < count, '「' + task.title + '」在期限内没有足够的连续时间。可调整时间或重新拆分任务。');
      slots[from].free -= minutes;
      if (from !== pin) {
        const date = slots[from].date;
        out.moved.push(task.id + '/' + task.date + '/' + date + '/' + minutes);
        out.labels.push(task.title + ' · ' + task.kind + ' ' + minutes + ' 分钟\n' + task.date + ' → ' + date);
        task.date = date;
      }
    }
    last.set(task.topic, from);
  }
  next.tasks.sort((a: Task, b: Task) => a.date.localeCompare(b.date) || (order.get(a.id) || 0) - (order.get(b.id) || 0));
  if (next.routine) assignRecaps(s, current(s), next, next.routine, tomorrow);
  return out;
}

export function applyShift(s: Space, proposal: Shift, day: string = dateKey()): void {
  requireThat(proposal.day === day && proposal.previous === s.planId, '日期或计划已更新，请重新预览。');
  const fresh = shiftPreview(s, day, proposal.reason);
  requireThat(fresh.moved.join('|') === proposal.moved.join('|') &&
    JSON.stringify(fresh.plan.checkins) === JSON.stringify(proposal.plan.checkins), '进度或可用时间已变化，请重新预览。');
  recordDelay(s, day, proposal.reason);
  activate(s, current(s), fresh.plan);
}
