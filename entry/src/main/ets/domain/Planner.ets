import { Goal, GoalVersion, Plan, Space, Task, Topic, current, activePlan, Activity, DayOverride, Note } from './Types';
import { Mastery, summarize, candidates, selection, practiceProgress, remainingTask, PracticeProgress } from './Practice';
import { dayNumber, plusDays, dateKey, weekDay, clamp, validDay, normalized,
  uid, copy, requireThat, UserError, unique } from './Common';

export function validateGoal(g: Goal): void {
  requireThat(!!g.title.trim() && g.title.length <= 80 && !/[\r\n]/.test(g.title), '请填写不超过 80 字的目标名称。');
  requireThat(!g.deadline || validDay(g.deadline), '目标日期请按 YYYY-MM-DD 填写，例如 2027-06-30。');
  requireThat(g.days.length > 0 && g.days.every((d: number) => Number.isInteger(d) && d >= 0 && d <= 6) &&
    new Set<number>(g.days).size === g.days.length, '请至少选择一个学习日。');
  requireThat([g.weekdays, g.weekends].every((n: number) => Number.isInteger(n) && n >= 0 && n <= 720) &&
    g.days.some((d: number) => d < 5 ? g.weekdays > 0 : g.weekends > 0), '请为学习日安排 1 至 720 分钟。');
  requireThat(Number.isInteger(g.reserve) && g.reserve >= 0 && g.reserve <= 50 &&
    Number.isInteger(g.minTask) && g.minTask >= 1 && g.minTask <= 60, '缓冲应为 0–50%，最小任务为 1–60 分钟。');
  requireThat(g.overrides.every((o: DayOverride) => validDay(o.date) && Number.isInteger(o.minutes) &&
    o.minutes >= 0 && o.minutes <= 720) && unique(g.overrides.map((o: DayOverride) => o.date)).length === g.overrides.length,
    '临时时间安排无效或日期重复。');
  requireThat(!g.verified || (!!g.source.trim() && validDay(g.verified)), '请写下信息来源，再确认考试范围。');
}

export function orderTopics(topics: Topic[]): Topic[] {
  requireThat(topics.length <= 300, '每个目标最多支持 300 个知识点。');
  const byId = new Map<string, Topic>();
  const names = new Set<string>();
  topics.forEach((t: Topic) => {
    requireThat(!!t.title.trim() && t.title.length <= 100 && t.module.length <= 100, '请填写 1 至 100 字的知识点名称。');
    requireThat(!byId.has(t.id) && !names.has(normalized(t.title)), '知识点重复，请合并或区分「' + t.title + '」。');
    requireThat(Number.isInteger(t.minutes) && t.minutes >= 1 && t.minutes <= 2400 &&
      Number.isInteger(t.target) && t.target >= 0 && t.target <= 500 &&
      [1, 2, 3].includes(t.priority), '请核对「' + t.title + '」的预计分钟、题量与优先级。');
    requireThat(!t.locked || validDay(t.locked), '请检查「' + t.title + '」指定的学习日期。');
    byId.set(t.id, t);
    names.add(normalized(t.title));
  });
  const ordered: Topic[] = [];
  const seen = new Set<string>();
  const visiting = new Set<string>();
  const visit = (t: Topic): void => {
    if (seen.has(t.id)) return;
    if (visiting.has(t.id)) throw new UserError('发现循环前置关系，请检查「' + t.title + '」。');
    visiting.add(t.id);
    for (const id of t.requires) {
      const pre = byId.get(id);
      if (!pre) throw new UserError('「' + t.title + '」存在已移除的前置知识点。');
      visit(pre);
    }
    visiting.delete(t.id);
    seen.add(t.id);
    ordered.push(t);
  };
  // Process pinned work and its prerequisites first, then high priority work.
  topics.slice().sort((a: Topic, b: Topic) => (a.locked || '9999').localeCompare(b.locked || '9999') ||
    b.priority - a.priority).forEach((t: Topic) => visit(t));
  return ordered;
}

export function version(goal: Goal, topics: Topic[], origin: string = '手动'): GoalVersion {
  validateGoal(goal);
  orderTopics(topics);
  return { id: uid('v'), goal: copy(goal), topics: copy(topics), time: Date.now(), origin: origin };
}

export function dailyBudget(g: Goal, day: string): number {
  const override = g.overrides.find((o: DayOverride) => o.date === day);
  if (override) return override.minutes;
  const d = weekDay(day);
  return g.days.includes(d) ? (d < 5 ? g.weekdays : g.weekends) : 0;
}

export function capacity(g: Goal, day: string): number {
  return Math.floor(dailyBudget(g, day) * (100 - g.reserve) / 100);
}

function learned(s: Space, topic: Topic, kind: string): number {
  return s.activity.filter((a: Activity) => a.topic === topic.id && a.kind === kind)
    .reduce((sum: number, a: Activity) => sum + a.minutes, 0);
}

function doneMinutes(s: Space, day: string): number {
  return s.activity.filter((a: Activity) => a.date === day)
    .reduce((sum: number, a: Activity) => sum + a.minutes, 0);
}

function completeSet(s: Space): Set<string> {
  return new Set<string>(s.activity.filter((a: Activity) => !!a.task).map((a: Activity) => a.task));
}

interface Work {
  topic: Topic;
  learn: number;
  practice: number;
  count: number;
}

function workload(s: Space, t: Topic, stats: Mastery[], progress: PracticeProgress): Work {
  const m = stats.find((r: Mastery) => r.topic === t.id);
  const stable = m?.label === '稳定掌握';
  const initial = m?.label === '初步掌握';
  const learn = Math.max(0, (stable || initial ? 0 : t.minutes) - learned(s, t, '学习'));
  const count = stable ? 0 : Math.max(0, Math.min(10, t.target) - (progress.byTopic.get(t.id)?.size || 0));
  const practice = count * 2;
  return { topic: t, learn: learn, practice: practice, count: count };
}

export function draftPlan(s: Space, v: GoalVersion, start: string = dateKey(), reason: string = '初次规划'): Plan {
  const g = v.goal;
  validateGoal(g);
  const ordered = orderTopics(v.topics);
  requireThat(ordered.some((t: Topic) => !t.skipped), '请先添加至少一个参与规划的知识点。');
  const end = g.deadline || plusDays(start, 89);
  const days = clamp(dayNumber(end) - dayNumber(start) + 1, 0, 730);
  const p: Plan = { id: uid('plan'), goalVersion: v.id, created: Date.now(), start: start,
    end: days ? plusDays(start, days - 1) : end, tasks: [], required: 0, capacity: 0, missing: [], warnings: [], reason: reason };
  if (!g.deadline) p.warnings.push('未设截止日，按未来 90 天滚动规划。');
  if (end > p.end) p.warnings.push('已先排未来 730 天，后续可继续重排。');
  if (!days) p.warnings.push('截止日已过，请修改日期。');
  const reviews = Math.min(20, candidates(s, selection('到期'), start).length * 2);
  const cards = Math.min(5, s.notes.filter((n: Note) => n.card && n.due <= start).length);
  const reserve = Math.min(reviews + cards, Math.max(0, capacity(g, start) - doneMinutes(s, start)));
  const free: number[] = [];
  for (let i = 0; i < days; i++) {
    const date = plusDays(start, i);
    const amount = Math.max(0, capacity(g, date) - doneMinutes(s, date) - (i === 0 ? reserve : 0));
    p.capacity += amount;
    free.push(amount);
  }
  if (reserve) p.warnings.push('今天先为到期题和卡片预留最多 ' + reserve + ' 分钟。');
  const mastery = summarize(s, start);
  const progress = practiceProgress(s);
  const ready = new Map<string, number>();
  for (const topic of ordered) {
    if (topic.skipped) { ready.set(topic.id, 0); continue; }
    const work = workload(s, topic, mastery, progress);
    p.required += work.learn + work.practice;
    let earliest = 0;
    for (const id of topic.requires) {
      earliest = Math.max(earliest, ready.get(id) ?? days);
    }
    if (!work.learn && !work.practice) {
      ready.set(topic.id, earliest);
      continue;
    }
    const pin = topic.locked ? dayNumber(topic.locked) - dayNumber(start) : -1;
    if (topic.locked && (pin < earliest || pin >= days || free[pin] < Math.min(work.learn || work.practice, g.minTask))) {
      p.missing.push(topic.id);
      p.warnings.push('「' + topic.title + '」指定日期与前置、期限或可用时间冲突。');
      continue;
    }
    let i = topic.locked ? pin : earliest;
    let first = true;
    const last = days - 1;
    while (i <= last && (work.learn > 0 || work.practice > 0)) {
      const studying = work.learn > 0;
      const left = studying ? work.learn : work.practice;
      let duration = Math.min(free[i], left, 60);
      if (!studying) duration -= duration % 2;
      if (duration < Math.min(left, g.minTask) || duration <= 0) {
        if (first && topic.locked) break;
        i++;
        continue;
      }
      const task: Task = { id: uid('task'), topic: topic.id, title: topic.title, kind: studying ? '学习' : '练习',
        date: plusDays(start, i), minutes: duration, locked: !!topic.locked && first, count: studying ? 0 : duration / 2 };
      p.tasks.push(task);
      free[i] -= duration;
      if (studying) work.learn -= duration;
      else work.practice -= duration;
      first = false;
    }
    if (work.learn > 0 || work.practice > 0) p.missing.push(topic.id);
    else ready.set(topic.id, i);
  }
  p.tasks.sort((a: Task, b: Task) => a.date.localeCompare(b.date));
  return p;
}

export function activate(s: Space, v: GoalVersion, plan: Plan): void {
  requireThat(plan.goalVersion === v.id, '计划与目标版本不一致，请重新生成。');
  validateGoal(v.goal);
  orderTopics(v.topics);
  if (current(s).id !== v.id) s.versions.push(copy(v));
  s.title = v.goal.title;
  s.planId = plan.id;
  s.plans.push(copy(plan));
  s.state = '学习中';
}

export function restorePlan(s: Space, old: Plan): void {
  const target = s.versions.find((v: GoalVersion) => v.id === old.goalVersion);
  if (!target) throw new UserError('找不到当时的目标档案。');
  const v = version(target.goal, target.topics, '从历史版本恢复');
  const plan = copy(old);
  plan.id = uid('plan');
  plan.goalVersion = v.id;
  plan.created = Date.now();
  plan.reason = '恢复历史计划';
  activate(s, v, plan);
}

export function markLearned(s: Space, task: Task, day: string = dateKey()): void {
  requireThat(task.kind === '学习', '完成关联练习后将自动记录进度。');
  if (completeSet(s).has(task.id)) return;
  s.activity.push({ id: uid('activity'), task: task.id, topic: task.topic, kind: task.kind,
    date: day, minutes: task.minutes, detail: task.title });
}

export interface DayPlan {
  budget: number;
  spent: number;
  tasks: Task[];
  completed: Task[];
  pending: number;
  reviews: number;
  reviewLimit: number;
  cards: number;
  cardLimit: number;
  focus: string[];
  planned: number;
  paused: boolean;
}

export function daily(s: Space, day: string = dateKey()): DayPlan {
  const p = activePlan(s);
  const g = current(s).goal;
  const done = completeSet(s);
  const tasks = p?.tasks || [];
  const spent = doneMinutes(s, day);
  const result: DayPlan = { budget: dailyBudget(g, day), spent: spent, tasks: [], completed: [], pending: 0,
    reviews: candidates(s, selection('到期'), day).length, reviewLimit: 0,
    cards: s.notes.filter((n: Note) => n.card && n.due <= day).length, cardLimit: 0, focus: [],
    planned: 0, paused: s.state !== '学习中' };
  if (result.paused) return result;
  const doneToday = new Set<string>(s.activity.filter((a: Activity) => a.date === day).map((a: Activity) => a.task));
  result.completed = tasks.filter((task: Task) => doneToday.has(task.id));
  let remaining = Math.max(0, capacity(g, day) - spent);
  result.reviewLimit = Math.min(result.reviews, Math.floor(remaining / 2), 10);
  remaining -= result.reviewLimit * 2;
  result.cardLimit = Math.min(result.cards, remaining, 5);
  remaining -= result.cardLimit;
  const blocked = new Set<string>();
  const progress = practiceProgress(s);
  const topics = current(s).topics;
  for (const original of tasks) {
    if (original.date > day || done.has(original.id)) continue;
    const task = remainingTask(original, progress);
    if (!task.minutes) continue;
    const topic = topics.find((t: Topic) => t.id === task.topic);
    if (task.minutes > remaining || blocked.has(task.topic) || topic?.requires.some((id: string) => blocked.has(id))) {
      result.pending++;
      blocked.add(task.topic);
      continue;
    }
    remaining -= task.minutes;
    result.tasks.push(task);
    if (!result.focus.includes(task.topic)) result.focus.push(task.topic);
    result.planned += task.minutes;
  }
  result.planned += result.reviewLimit * 2 + result.cardLimit;
  return result;
}

export function dayOverride(g: Goal, date: string, minutes: number): void {
  g.overrides = g.overrides.filter((o: DayOverride) => o.date !== date);
  if (minutes >= 0) g.overrides.push({ date: date, minutes: minutes });
}

export function describeChange(s: Space, draft: Plan): string {
  const previous = activePlan(s);
  const n = draft.tasks.length;
  if (!previous) return '共 ' + n + ' 项任务，确认后开始安排。';
  const done = completeSet(s);
  const old = previous.tasks.filter((t: Task) => !done.has(t.id)).length;
  return '未来任务 ' + old + ' → ' + n + ' 项，未覆盖知识点 ' + previous.missing.length + ' → ' +
    draft.missing.length + ' 个。保留已有学习记录。';
}
