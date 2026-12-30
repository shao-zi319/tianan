import { activePlan, current, Task, Plan, Space, Topic, Activity } from './Types';
import { assignRecaps, capacity, reviewCalendar, orderTopics } from './Planner';
import { plusDays, dayNumber, weekDay, validDay, dateKey, requireThat, uid, UserError, copy } from './Common';
import { practiceProgress, remainingTask } from './Practice';

export interface PlanWindow {
  rows: Task[];
  completed: number;
  left: number;
  count: number;
  start: string;
  end: string;
}

// PlanViews passes pending tasks with partial exercise progress already deducted.
// Count remaining minutes once per window, never once per rendered row.
export function planWindow(tasks: Task[], done: string[], scope: string, date: string): PlanWindow {
  const ids = new Set<string>(done);
  const start = plusDays(date, -weekDay(date));
  const end = plusDays(start, 6);
  const out: PlanWindow = {rows: [], completed: 0, left: 0, count: 0, start: start, end: end};
  for (const t of tasks) {
    if ((scope === '周历' && (t.date < start || t.date > end)) ||
      (scope === '月历' && !t.date.startsWith(date.slice(0, 7))) ||
      (scope === '未完成' && ids.has(t.id))) continue;
    out.rows.push(t);
    if (ids.has(t.id)) out.completed++;
    else {
      out.left += t.minutes;
      out.count += t.count;
    }
  }
  return out;
}

export interface MonthCell {
  date: string;
  label: string;
  count: number;
  left: number;
  done: number;
  budget: number;
}

export function calendarCells(s: Space, date: string): MonthCell[] {
  const month = date.slice(0, 7);
  const start = month + '-01';
  const grid = plusDays(start, -weekDay(start));
  const done = new Set<string>(s.activity.map((a: Activity) => a.task));
  const progress = practiceProgress(s);
  const cells: MonthCell[] = [];
  const byDate = new Map<string, MonthCell>();
  for (let i = 0; i < 42; i++) {
    const day = plusDays(grid, i);
    if (i >= 28 && i % 7 === 0 && !day.startsWith(month)) break;
    const c: MonthCell = {date: day, label: String(Number(day.slice(8))), count: 0, left: 0, done: 0,
      budget: capacity(current(s).goal, day)};
    cells.push(c);
    byDate.set(day, c);
  }
  for (const task of activePlan(s)?.tasks || []) {
    const cell = byDate.get(task.date);
    if (!cell) continue;
    cell.count++;
    if (done.has(task.id)) cell.done++;
    else cell.left += remainingTask(task, progress).minutes;
  }
  return cells;
}

// Reschedule exactly one not-yet-finished task, without changing its identity or prior versions.
// Check the order of every remaining segment, even across several days of the same topic.
export function reschedule(s: Space, id: string, date: string, today: string = dateKey()): Plan {
  const old = activePlan(s);
  if (!old || s.state !== '学习中') throw new UserError('恢复学习后才能改期。');
  const p = copy(old);
  const moving = p.tasks.find((t: Task) => t.id === id);
  if (!moving) throw new UserError('计划已有变化，请重新选择任务。');
  const done = new Set<string>(s.activity.map((a: Activity) => a.task));
  requireThat(!done.has(id) && !moving.locked, '已完成或锁定的任务不能改期。');
  requireThat(validDay(date) && date >= today && date >= old.start && date <= old.end,
    '请选择计划范围内的今天或未来日期。');
  requireThat(moving.date !== date, '任务已安排在这一天。');
  const v = current(s);
  const budget = capacity(v.goal, date);
  requireThat(budget > 0, '这一天是休息日，先调整可用时间再改期。');
  const before = moving.date;
  moving.date = date;
  const progress = practiceProgress(s);
  const ranks = new Map<string, number>();
  const first = new Map<string, string>();
  const last = new Map<string, string>();
  orderTopics(v.topics).forEach((t: Topic, n: number) => ranks.set(t.id, n));
  let minutes = 0;
  for (const task of p.tasks) {
    if (done.has(task.id)) continue;
    if (task.date === date) minutes += remainingTask(task, progress).minutes;
    if (!first.has(task.topic)) first.set(task.topic, task.date);
    const prior = last.get(task.topic);
    requireThat(!prior || prior <= task.date, '同一知识点要按顺序学习和练习，请先移动相邻任务。');
    last.set(task.topic, task.date);
  }
  for (const topic of v.topics) {
    const start = first.get(topic.id);
    if (!start) continue;
    for (const pre of topic.requires) {
      const end = last.get(pre);
      requireThat(!end || end <= start, '改期会打乱「' + topic.title + '」的前置顺序。');
    }
  }
  const offset = dayNumber(date) - dayNumber(today);
  const horizon = Math.min(offset, 729);
  const slot = reviewCalendar(s, v.goal, plusDays(date, -horizon), horizon + 1)[horizon];
  minutes += slot.minutes + slot.spent;
  requireThat(minutes <= budget, '当日可用 ' + budget + ' 分钟，改期后超出 ' + (minutes - budget) + ' 分钟。');
  p.tasks.sort((a: Task, b: Task) => a.date.localeCompare(b.date) ||
    (ranks.get(a.topic) || 0) - (ranks.get(b.topic) || 0));
  p.id = uid('plan');
  p.created = Date.now();
  p.reason = moving.kind + ' · ' + moving.title + '　' + before + ' → ' + date;
  if (p.routine) assignRecaps(s, v, p, p.routine, today);
  return p;
}

// The goal uses the original task sizes. The window itself may already have
// partial work deducted. Moving or finishing a task must not shrink its target.
export function periodGoal(plan: Plan, window: PlanWindow, topics: Topic[]): string {
  if (!window.rows.length) return '';
  const ids = new Set<string>(window.rows.map((r: Task) => r.id));
  const points = new Set<string>();
  let questions = 0;
  let reading = 0;
  for (const t of plan.tasks) {
    if (!ids.has(t.id)) continue;
    points.add(t.topic);
    if (t.kind === '练习') questions += t.count;
    else reading += t.minutes;
  }
  const focus = topics.filter((t: Topic) => points.has(t.id) && t.priority === 3);
  const titles = focus.slice(0, 2).map((t: Topic) => t.title).join('、');
  return points.size + ' 个知识点' + (reading ? ' · 学习 ' + reading + ' 分钟' : '') +
    (questions ? ' · 练习 ' + questions + ' 题' : '') +
    (titles ? '\n优先学习「' + titles + '」' + (focus.length > 2 ? '等 ' + focus.length + ' 项' : '') : '');
}

export interface PriorityTarget {
  topic: Topic;
  minutes: number;
  count: number;
  first: string;
  last: string;
  missing: boolean;
}

// Include high-priority topics that could not be scheduled. A task count
// describes the calendar only. It is not evidence that questions exist.
export function priorityTargets(plan: Plan, topics: Topic[]): PriorityTarget[] {
  const rows = new Map<string, PriorityTarget>();
  const missing = new Set<string>(plan.missing);
  for (const t of topics) {
    if (t.priority !== 3 || t.skipped) continue;
    rows.set(t.id, {topic: t, minutes: 0, count: 0, first: '', last: '', missing: missing.has(t.id)});
  }
  for (const task of plan.tasks) {
    const row = rows.get(task.topic);
    if (!row) continue;
    if (task.kind === '练习') row.count += task.count;
    else row.minutes += task.minutes;
    if (!row.first || task.date < row.first) row.first = task.date;
    if (task.date > row.last) row.last = task.date;
  }
  return Array.from(rows.values()).sort((a: PriorityTarget, b: PriorityTarget) =>
    Number(b.missing) - Number(a.missing) || a.first.localeCompare(b.first));
}
