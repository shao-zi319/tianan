import { ROUTINES, Session, ResponseItem, CheckIn, Goal, GoalVersion, Plan, Space, Task, Topic, current, activePlan, Activity, DayOverride } from './Types';
import { available } from './Bank';
import { TYPES, DIFFICULTY } from './Types';
import { answered, Mastery, summarize, evidence, practiceProgress, remainingTask, PracticeProgress } from './Practice';
import { validateMap, belongsTo, topicAliases, resolveIds } from './TopicMap';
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
  validateMap(topics);
  const byId = new Map<string, Topic>();
  const names = new Set<string>();
  topics.forEach((t: Topic) => {
    requireThat(!!t.title.trim() && t.title.length <= 100 && t.module.length <= 100, '请填写 1 至 100 字的知识点名称。');
    requireThat(!byId.has(t.id) && !names.has(normalized(t.title)), '知识点重复，请合并或区分「' + t.title + '」。');
    requireThat(Number.isInteger(t.minutes) && t.minutes >= 1 && t.minutes <= 2400 &&
      Number.isInteger(t.target) && t.target >= 0 && t.target <= 500 &&
      [1, 2, 3].includes(t.priority), '请核对「' + t.title + '」的预计分钟、题量与优先级。');
    if (t.minima !== undefined) {
      requireThat(Array.isArray(t.minima) && t.minima.length === TYPES.length * DIFFICULTY.length &&
        t.minima.every((n: number) => Number.isInteger(n) && n >= 0 && n <= 500) &&
        t.minima.reduce((sum: number, n: number) => sum + n, 0) <= t.target,
        '「' + t.title + '」的分项最低题量不能超过目标题量，请先在题库建设中调整。');
    }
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

// A lesson can satisfy a scheduled block after confirmation. Its own elapsed minutes
// were accounted for on completion, while re-planning uses the block's original workload.
function learned(s: Space, topic: Topic, progress: PracticeProgress): number {
  return s.activity.filter((a: Activity) => belongsTo(topic, a.topic) && a.kind === '学习')
    .reduce((sum: number, a: Activity) => sum + (progress.tasks.get(a.task)?.minutes || a.minutes), 0);
}

export interface ReviewDay {
  date: string;
  capacity: number;
  spent: number;
  questions: number;
  cards: number;
  waitingQuestions: number;
  waitingCards: number;
  completedQuestions: number;
  completedCards: number;
  minutes: number;
  free: number;
}

function addCount(rows: Map<string, number>, day: string, amount: number = 1): void {
  rows.set(day, (rows.get(day) || 0) + amount);
}

// Every known due item enters this forecast exactly once. Unfinished work carries
// across rest days. Do not invent future successes, intervals or repeated failures.
export function reviewCalendar(s: Space, g: Goal, start: string, days: number): ReviewDay[] {
  const reviewed = new Map<string, number>();
  const evidenceByKey = evidence(s, reviewed);
  const questions = new Map<string, number>();
  const cards = new Map<string, number>();
  const spent = new Map<string, number>();
  const cardsDone = new Map<string, number>();
  for (const q of available(s)) {
    const due = evidenceByKey.get(q.key)?.due;
    if (due) addCount(questions, due < start ? start : due);
  }
  for (const n of s.notes) {
    if (n.card) addCount(cards, n.due < start ? start : n.due);
  }
  for (const a of s.activity) {
    addCount(spent, a.date, a.minutes);
    if (a.kind === '卡片复习') addCount(cardsDone, a.date);
  }
  let waitingQuestions = 0;
  let waitingCards = 0;
  const result: ReviewDay[] = [];
  for (let i = 0; i < days; i++) {
    const date = plusDays(start, i);
    waitingQuestions += questions.get(date) || 0;
    waitingCards += cards.get(date) || 0;
    const total = capacity(g, date);
    const used = spent.get(date) || 0;
    const reviewedCount = reviewed.get(date) || 0;
    const cardCount = cardsDone.get(date) || 0;
    const free = Math.max(0, total - used);
    const take = Math.min(waitingQuestions, Math.max(0, 10 - reviewedCount), Math.floor(free / 2));
    const takeCards = Math.min(waitingCards, Math.max(0, 5 - cardCount), free - take * 2);
    waitingQuestions -= take;
    waitingCards -= takeCards;
    const minutes = take * 2 + takeCards;
    result.push({date: date, capacity: total, spent: used, questions: take, cards: takeCards,
      waitingQuestions: waitingQuestions, waitingCards: waitingCards,
      completedQuestions: reviewedCount, completedCards: cardCount, minutes: minutes, free: free - minutes});
  }
  return result;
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

function workload(s: Space, t: Topic, stats: Mastery[], progress: PracticeProgress, stocked: number): Work {
  const m = stats.find((r: Mastery) => r.topic === t.id);
  const stable = m?.label === '稳定掌握';
  const initial = m?.label === '初步掌握';
  const learn = Math.max(0, (stable || initial ? 0 : t.minutes) - learned(s, t, progress));
  // Keep a starter set for unbuilt banks. A confirmed bank can schedule all its
  // available questions up to the chosen target, subtracting distinct past attempts.
  const count = stable ? 0 : Math.max(0, Math.min(Math.max(10, stocked), t.target) -
    (progress.byTopic.get(t.id)?.size || 0));
  const practice = count * 2;
  return { topic: t, learn: learn, practice: practice, count: count };
}

export function draftPlan(s: Space, v: GoalVersion, start: string = dateKey(), reason: string = '初次规划',
  pending: Map<string, number> = new Map<string, number>()): Plan {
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
  const calendar = reviewCalendar(s, g, start, days);
  const free: number[] = [];
  let reserved = 0;
  for (const row of calendar) {
    p.capacity += row.free;
    free.push(row.free);
    reserved += row.minutes;
  }
  if (reserved) p.warnings.push('已为到期题和卡片预留 ' + reserved + ' 分钟，今天占 ' + calendar[0].minutes + ' 分钟。');
  const endDay = calendar[calendar.length - 1];
  if (endDay && (endDay.waitingQuestions || endDay.waitingCards)) {
    p.warnings.push('计划期内另有 ' + endDay.waitingQuestions + ' 道题、' + endDay.waitingCards + ' 张卡片未排入复习。');
  }
  const mastery = summarize(s, start, v.topics);
  const progress = practiceProgress(s, v.topics);
  const aliases = topicAliases(v.topics);
  const stocked = new Map<string, number>();
  for (const q of available(s)) {
    for (const id of resolveIds(q.topics, aliases)) stocked.set(id, (stocked.get(id) || 0) + 1);
  }
  const ready = new Map<string, number>();
  for (const topic of ordered) {
    if (topic.skipped) { ready.set(topic.id, 0); continue; }
    const work = workload(s, topic, mastery, progress, (stocked.get(topic.id) || 0) + (pending.get(topic.id) || 0));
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
      let duration = Math.min(free[i], left, studying ? 60 : Math.max(20, g.minTask + (g.minTask % 2)));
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
  assignRecaps(s, v, p, activePlan(s)?.routine || ROUTINES[0], start);
  return p;
}

export function isCheckInSession(r: Session, kind: string): boolean {
  return r.title === kind && r.mode === (kind === '限时模拟' ? '模拟' : '诊断');
}

export function finishedCheckIn(r: Session, kind: string): boolean {
  return isCheckInSession(r, kind) && !!r.finished && r.items.some((a: ResponseItem) => answered(a));
}

// Optional checkpoints never replace required work. The saved dates belong to
// this plan version. At run time reflection() rechecks actual spare minutes.
export function assignRecaps(s: Space, v: GoalVersion, plan: Plan, routine: string, day: string): void {
  requireThat(ROUTINES.includes(routine) && validDay(day) && v.id === plan.goalVersion, '请重新确认计划和复习安排。');
  if (routine === ROUTINES[0]) {
    if (plan.routine) {
      plan.routine = routine;
      plan.checkins = [];
    }
    return;
  }
  const from = day < plan.start ? plan.start : day;
  const days = Math.max(0, dayNumber(plan.end) - dayNumber(from) + 1);
  requireThat(days <= 730, '请先重新安排目标日期。');
  const slots = reviewCalendar(s, v.goal, from, days);
  const done = completeSet(s);
  const progress = practiceProgress(s, v.topics);
  const recent = new Map<string, string>();
  const written = new Set<string>();
  const tested = new Set<string>();
  const aliases = new Map<string, string>();
  for (const topic of v.topics) {
    if (topic.skipped) continue;
    aliases.set(topic.id, topic.id);
    for (const prior of topic.aliasIds || []) aliases.set(prior, topic.id);
  }
  let earliest = '';
  for (const a of s.activity) {
    if (a.kind === '学习小结') written.add(a.date);
    if (!['学习', '练习', '练习进度'].includes(a.kind) || a.date > day) continue;
    const id = aliases.get(a.topic);
    if (id) {
      recent.set(a.date, id);
      if (!earliest || a.date < earliest) earliest = a.date;
    }
  }
  for (const r of s.sessions) {
    if (finishedCheckIn(r, routine === ROUTINES[2] ? '限时模拟' : '阶段测验')) tested.add(dateKey(r.finished));
  }
  for (const task of plan.tasks) {
    if (done.has(task.id)) continue;
    const i = Math.max(0, dayNumber(task.date) - dayNumber(from));
    if (i >= days) continue;
    const left = remainingTask(task, progress).minutes;
    if (!left) continue;
    slots[i].free -= left;
    recent.set(slots[i].date, task.topic);
    if (!earliest || slots[i].date < earliest) earliest = slots[i].date;
  }
  const rows: CheckIn[] = [];
  const timed = routine === ROUTINES[2];
  // Work in calendar weeks. End-of-week quizzes get priority on short days.
  let startAt = 0;
  while (startAt < days && earliest) {
    const endAt = Math.min(days - 1, startAt + 6 - weekDay(slots[startAt].date));
    let hasTest = false;
    for (let i = 0; i <= 6; i++) {
      if (tested.has(plusDays(slots[endAt].date, i - weekDay(slots[endAt].date)))) hasTest = true;
    }
    for (let i = endAt; i >= startAt && !hasTest; i--) {
      const slot = slots[i];
      if (slot.date < earliest || slot.waitingCards || slot.waitingQuestions || slot.free < (timed ? 10 : 4)) continue;
      const minutes = 2 * Math.min(timed ? 15 : 5, Math.floor(slot.free / 2));
      rows.push({date: slot.date, kind: timed ? '限时模拟' : '阶段测验', minutes: minutes, topic: ''});
      slot.free -= minutes;
      hasTest = true;
    }
    for (let i = startAt; i <= endAt; i++) {
      const slot = slots[i];
      const id = recent.get(slot.date);
      if (id && !written.has(slot.date) && slot.free >= 5 && !slot.waitingCards && !slot.waitingQuestions) {
        rows.push({date: slot.date, kind: '学习小结', minutes: 5, topic: id});
      }
    }
    startAt = endAt + 1;
  }
  rows.sort((a: CheckIn, b: CheckIn) => a.date.localeCompare(b.date) || (a.topic ? -1 : 1));
  plan.routine = routine;
  plan.checkins = rows;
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

export function lessonReceipt(s: Space, topic: Topic, day: string, noteId: string = ''): Activity | undefined {
  const linked = new Set<string>();
  for (const a of s.activity) {
    if (a.kind === '学习' && a.minutes === 0) linked.add(a.detail);
  }
  for (let i = s.activity.length - 1; i >= 0; i--) {
    const a = s.activity[i];
    if (a.kind === '互动课堂' && !a.task && a.date === day && !linked.has(a.id) &&
      (!noteId || noteId === a.detail) && belongsTo(topic, a.topic)) return a;
  }
  return undefined;
}

export function markLearned(s: Space, task: Task, day: string = dateKey(), lesson: string = ''): void {
  requireThat(task.kind === '学习', '完成关联练习后将自动记录进度。');
  if (completeSet(s).has(task.id)) return;
  const canonical = activePlan(s)?.tasks.find((t: Task) => t.id === task.id && t.kind === '学习' && t.topic === task.topic);
  if (!canonical || s.state !== '学习中') throw new UserError('计划已调整或暂停，请返回计划查看。');
  if (lesson) {
    const topic = current(s).topics.find((t: Topic) => t.id === task.topic);
    const receipt = s.activity.find((a: Activity) => a.id === lesson);
    requireThat(!!topic && !!receipt && canonical.date <= day && lessonReceipt(s, topic, day, receipt.detail)?.id === lesson,
      '本节课堂已计入计划或日期已变化，请重新查看。');
  }
  s.activity.push({ id: uid('activity'), task: canonical.id, topic: canonical.topic, kind: canonical.kind,
    date: day, minutes: lesson ? 0 : canonical.minutes, detail: lesson || canonical.title });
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
  const slot = reviewCalendar(s, g, day, 1)[0];
  const result: DayPlan = { budget: dailyBudget(g, day), spent: slot.spent, tasks: [], completed: [], pending: 0,
    reviews: slot.questions + slot.waitingQuestions, reviewLimit: 0,
    cards: slot.cards + slot.waitingCards, cardLimit: 0, focus: [],
    planned: 0, paused: s.state !== '学习中' };
  if (result.paused) return result;
  const doneToday = new Set<string>(s.activity.filter((a: Activity) => a.date === day).map((a: Activity) => a.task));
  result.completed = tasks.filter((task: Task) => doneToday.has(task.id));
  let remaining = slot.free;
  result.reviewLimit = slot.questions;
  result.cardLimit = slot.cards;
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
