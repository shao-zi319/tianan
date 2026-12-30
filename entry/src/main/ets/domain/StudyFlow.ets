import { CheckIn, ROUTINES, Activity, Edition, Note, ResponseItem, Session, Space, Task, Topic, activePlan, current, newNote } from './Types';
import { finishedCheckIn, isCheckInSession, DayPlan, capacity, daily, lessonReceipt } from './Planner';
import { available } from './Bank';
import { answered, candidates, practiceProgress, selection, Selection, remainingTask } from './Practice';
import { belongsTo, resolveIds, topicAliases } from './TopicMap';
import { dateKey, dayNumber, uid } from './Common';

export interface TopicActions {
  topic: string;
  learning?: Task;
  classroom?: Activity;
  practice?: Task;
  resume: string;
  ready: number;
  cards: number;
  next?: Task;
  label: string;
}

export function resumeFor(s: Space, task: string): string {
  if (!task || s.state !== '学习中') return '';
  return s.sessions.find((r: Session) => !r.finished && r.task === task)?.id || '';
}

// A linked lesson must come from this topic and this day. Opening a page never grants credit.
export function topicActions(s: Space, id: string, day: string = dateKey(), preferred: string = '',
  lessonNote: string = ''): TopicActions {
  const out: TopicActions = {topic: '', resume: '', ready: 0, cards: 0, label: ''};
  const t = current(s).topics.find((v: Topic) => belongsTo(v, id));
  if (!t) return out;
  out.topic = t.id;
  const rows = available(s).filter((q: Edition) => q.topics.some((key: string) => belongsTo(t, key)));
  out.ready = rows.length;
  out.label = rows.length ? '专项练习 · ' + rows.length + ' 题' : '为本节补题';
  out.cards = s.notes.filter((n: Note) => n.card && n.due <= day && belongsTo(t, n.topic)).length;
  const p = activePlan(s);
  if (!p || s.state !== '学习中' || t.skipped) return out;
  const agenda = daily(s, day);
  const done = new Set<string>(s.activity.map((a: Activity) => a.task));
  const pending = p.tasks.filter((a: Task) => a.topic === t.id && !done.has(a.id));
  const receipt = lessonReceipt(s, t, day, lessonNote);
  const learning = preferred ? pending.find((a: Task) => a.kind === '学习' && a.id === preferred) :
    agenda.tasks.find((a: Task) => a.kind === '学习' && a.topic === t.id);
  // A long lesson may have consumed the remaining budget. Do not lose the chance to link it.
  out.learning = learning || (receipt && !preferred ? pending.find((a: Task) => a.kind === '学习' && a.date <= day) : undefined);
  if (out.learning && out.learning.date <= day) out.classroom = receipt;
  if (lessonNote && !out.classroom) out.learning = undefined;
  const open = new Set<string>(s.sessions.filter((r: Session) => !r.finished && !!r.task).map((r: Session) => r.task));
  const unfinished = pending.find((a: Task) => a.kind === '练习' && open.has(a.id));
  const progress = practiceProgress(s);
  const practice = unfinished ? remainingTask(unfinished, progress) :
    agenda.tasks.find((a: Task) => a.kind === '练习' && a.topic === t.id);
  if (practice) {
    out.practice = practice;
    out.resume = resumeFor(s, practice.id);
    out.ready = rows.filter((q: Edition) => !progress.byTopic.get(t.id)?.has(q.id)).length;
    const count = Math.min(out.ready, practice.count);
    out.label = out.resume ? '继续本节练习' : count ? '计划练习 · ' + count + ' 题' : '为本节补题';
  }
  if (!out.learning && !practice) out.next = agenda.tasks.find((a: Task) => a.topic !== t.id);
  return out;
}

// Keep the focus of a short daily paper even if the rest of the question bank is much larger.
export function dailyPaper(s: Space, agenda: DayPlan, day: string, filter: Selection): Edition[] {
  if (agenda.paused) return [];
  const keys = new Set<string>();
  const rows: Edition[] = [];
  const due = selection('到期');
  due.types = filter.types;
  due.level = filter.level;
  due.topic = filter.topic;
  if (agenda.reviewLimit) {
    for (const q of candidates(s, due, day).slice(0, agenda.reviewLimit)) {
      keys.add(q.id);
      rows.push(q);
    }
  }
  const progress = practiceProgress(s);
  const aliases = topicAliases(current(s).topics);
  const pool = new Map<string, Edition[]>();
  const demand = new Map<string, number>();
  const taken = new Set<string>();
  for (const r of s.sessions) {
    if (!r.finished && r.task) taken.add(r.task);
  }
  for (const task of agenda.tasks) {
    if (task.kind === '练习' && !taken.has(task.id)) {
      demand.set(task.topic, (demand.get(task.topic) || 0) + task.count);
    }
  }
  if (!demand.size) return rows;
  for (const q of candidates(s, filter, day)) {
    for (const topic of resolveIds(q.topics, aliases)) {
      if (!demand.has(topic) || progress.byTopic.get(topic)?.has(q.id)) continue;
      const list = pool.get(topic) || [];
      list.push(q);
      pool.set(topic, list);
    }
  }
  // Round-robin preserves coverage when the user chooses a smaller sheet.
  const cursor = new Map<string, number>();
  while (demand.size) {
    for (const id of Array.from(demand.keys())) {
      const list = pool.get(id) || [];
      let i = cursor.get(id) || 0;
      while (i < list.length && keys.has(list[i].id)) i++;
      if (i === list.length) { demand.delete(id); continue; }
      keys.add(list[i].id);
      rows.push(list[i]);
      cursor.set(id, i + 1);
      const left = (demand.get(id) || 0) - 1;
      if (!left) demand.delete(id);
      else demand.set(id, left);
    }
  }
  return rows;
}

export interface Reflection {
  topic: string;
  note: string;
  minutes: number;
  test: string;
  count: number;
  limit: number;
  keys: string[];
}

export function noReflection(): Reflection {
  return {topic: '', note: '', minutes: 0, test: '', count: 0, limit: 0, keys: []};
}

// Optional follow-ups only consume capacity left after planned tasks, overdue work and buffer.
export function reflection(s: Space, agenda: DayPlan, day: string): Reflection {
  const out = noReflection();
  const plan = activePlan(s);
  if (agenda.paused || !plan || day < plan.start) return out;
  const g = current(s).goal;
  const done = s.activity.filter((a: Activity) => a.date === day);
  const existing = done.find((a: Activity) => a.kind === '学习小结');
  if (existing && s.notes.some((n: Note) => n.id === existing.detail)) out.note = existing.detail;
  let free = capacity(g, day) - agenda.spent - agenda.planned;
  if (free < 4 || agenda.pending || agenda.reviews > agenda.reviewLimit || agenda.cards > agenda.cardLimit) return out;
  const aliases = topicAliases(current(s).topics);
  const valid = new Set<string>(current(s).topics.filter((t: Topic) => !t.skipped).map((t: Topic) => t.id));
  const studied = new Set<string>();
  for (const a of s.activity) {
    const id = aliases.get(a.topic) || a.topic;
    if (a.date > day || !valid.has(id) || !['学习', '练习', '练习进度'].includes(a.kind)) continue;
    studied.add(id);
    if (a.date === day) out.topic = id;
  }
  if (!studied.size) return out;
  const fixed = !!plan.routine && plan.routine !== ROUTINES[0];
  const events = (plan.checkins || []).filter((row: CheckIn) => row.date === day);
  const quiz = events.find((row: CheckIn) => !row.topic);
  const summary = events.find((row: CheckIn) => !!row.topic);
  if (summary) out.topic = studied.has(summary.topic) ? summary.topic : '';
  if (out.topic && !existing && free >= 5 && (!fixed || !!summary)) {
    out.minutes = 5;
    free -= 5;
  }
  if (free < 4 || day > plan.end) return out;
  if (quiz && s.sessions.some((r: Session) => (!r.finished && isCheckInSession(r, quiz.kind)) ||
    (finishedCheckIn(r, quiz.kind) && dateKey(r.finished) === day))) return out;
  if (!fixed && s.sessions.some((r: Session) =>
    (r.mode === '模拟' || r.mode === '诊断') && (!r.finished || (dateKey(r.finished) === day &&
    r.items.some((a: ResponseItem) => answered(a)))))) return out;
  const near = !!g.deadline && dayNumber(g.deadline) - dayNumber(day) <= 14;
  if (fixed && !quiz) return out;
  if (quiz) free = Math.min(free, quiz.minutes);
  const timed = quiz ? quiz.kind === '限时模拟' : near && ['升学', '资格考试'].includes(g.type) && free >= 10;
  if (timed && free < 10) return out;
  const rows = available(s).filter((q: Edition) =>
    resolveIds(q.topics, aliases).some((id: string) => studied.has(id)));
  out.keys = rows.map((q: Edition) => q.key);
  out.count = Math.min(out.keys.length, Math.floor(free / 2), timed ? 30 : 10);
  if (out.count < 2) return out;
  out.limit = out.count * 2;
  out.test = timed ? '限时模拟' : '阶段测验';
  return out;
}

export function summaryNote(s: Space, id: string, day: string): Note {
  const t = current(s).topics.find((v: Topic) => v.id === id);
  const n = newNote(t?.id || '', t?.source || '');
  n.title = day + ' · ' + (t?.title || '学习') + '小结';
  return n;
}

// The note itself always saves. A stale draft or a deleted summary cannot debit the day twice.
export function recordSummary(s: Space, n: Note, day: string): void {
  if (s.state !== '学习中' || !activePlan(s) || !s.notes.some((item: Note) => item.id === n.id) ||
    s.activity.some((a: Activity) => a.kind === '学习小结' && (a.date === day || a.detail === n.id))) return;
  const agenda = daily(s, day);
  const room = capacity(current(s).goal, day) - agenda.spent - agenda.planned;
  s.activity.push({id: uid('activity'), task: '', topic: n.topic, kind: '学习小结', date: day,
    minutes: Math.min(5, Math.max(0, room)), detail: n.id});
}
