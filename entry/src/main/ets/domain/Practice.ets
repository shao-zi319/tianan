import { numericVerdict } from './ExtendedQuestion';
import { Question, objective, toggle } from '../model/Quiz';
import { blankCount, credit, fillSummary, resolved, submissionState } from '../model/Feedback';
import { Edition, Session, ResponseItem, Space, MODES, Topic, Activity, Task, Plan, current } from './Types';
import { editionOf, available } from './Bank';
import { topicAliases, resolveIds } from './TopicMap';
import { dateKey, uid, plusDays, requireThat, UserError, proportion } from './Common';

export interface Evidence {
  key: string;
  history: number;
  samples: number;
  right: number;
  assisted: number;
  last: string;
  lastTime: number;
  due: string;
  interval: number;
  delayed: boolean;
  wrong: boolean;
  lastIndependent: string;
}

export interface Mastery {
  topic: string;
  label: string;
  samples: number;
  right: number;
  variants: number;
  assisted: number;
  due: number;
  wrong: number;
  delayed: number;
}

export interface Score {
  total: number;
  graded: number;
  points: number;
  wrong: number;
  partial: number;
  self: number;
  independent: number;
  seconds: number;
  rate: string;
}

export interface Selection {
  collection: string;
  paper: string;
  topic: string;
  types: string[];
  level: number;
  count: number;
  focus: string[];
  selected: string[];
}

export function selection(kind: string = '综合', count: number = 10): Selection {
  return { collection: kind, paper: '', topic: '', types: [], level: 0, count: count, focus: [], selected: [] };
}

export function sessionOf(s: Space, id: string): Session {
  const session = s.sessions.find((r: Session) => r.id === id);
  if (!session) throw new UserError('找不到这次练习。');
  return session;
}

export function createSession(s: Space, rows: Edition[], title: string, mode: string, instant: boolean,
  task: string = '', limit: number = 0, now: number = Date.now(), answersSeen: boolean = false): Session {
  requireThat(rows.length > 0 && rows.length <= 500 && MODES.includes(mode), '请选择 1 至 500 道可以练习的题目。');
  requireThat(mode !== '模拟' || (Number.isInteger(limit) && limit >= 1 && limit <= 480), '模拟时间应为 1 至 480 分钟。');
  const allowed = new Set<string>(available(s).map((q: Edition) => q.key));
  const used = new Set<string>();
  const items = rows.map((q: Edition): ResponseItem => {
    requireThat(allowed.has(q.key) && !used.has(q.id), '题目版本已失效、重复或尚未核验，请重新组卷。');
    used.add(q.id);
    const blanks: string[] = [];
    for (let i = 0; i < blankCount(q); i++) blanks.push('');
    return { key: q.key, picked: [], blanks: blanks, text: '', ink: '', seen: false,
      assisted: answersSeen || mode === '背题', checked: false, self: '', verdict: '', at: 0, date: '', seconds: 0,
      reason: '', advice: '' };
  });
  items[0].seen = true;
  const record: Session = { id: uid('practice'), title: title, mode: mode, task: task, items: items,
    cursor: 0, started: now, finished: 0, instant: instant && mode === '刷题', limit: mode === '模拟' ? limit : 0 };
  s.sessions.unshift(record);
  return record;
}

export function answered(item: ResponseItem): boolean {
  return item.picked.length > 0 || !!item.text.trim() || !!item.ink || item.blanks.some((v: string) => !!v.trim());
}

export function answerText(item: ResponseItem): string {
  if (item.picked.length) return item.picked.slice().sort((a: number, b: number) => a - b)
    .map((n: number) => String.fromCharCode(65 + n)).join('、');
  if (item.blanks.length) return fillSummary(item.blanks);
  return item.text + (item.ink ? '（含手写）' : '');
}

export function needsSelf(q: Question): boolean {
  return q.type === 'short' || (q.type === 'fill' && q.answerSource === 'student_reference');
}

export function verdict(q: Question, item: ResponseItem): string {
  if (needsSelf(q) && answered(item)) {
    if (item.self === '正确') return 'right';
    if (item.self === '部分正确') return 'partial';
    if (item.self === '错误') return 'wrong';
    if (item.text.trim()) {
      const grade = numericVerdict(q, item.text);
      if (grade) return grade;
    }
    return 'self';
  }
  return submissionState(q, item.picked, item.text, item.self, item.blanks, !!item.ink);
}

export function markChecked(q: Edition, item: ResponseItem, now: number = Date.now()): void {
  if (item.checked) return;
  item.checked = true;
  item.at = now;
  item.date = dateKey(now);
  item.verdict = verdict(q, item);
}

export function choose(r: Session, q: Edition, item: ResponseItem, index: number, now: number = Date.now()): void {
  if (r.finished || r.mode === '背题' || (examEnd(r) > 0 && examEnd(r) <= now) || item.checked || !objective(q) || index < 0 || index >= q.options.length) return;
  item.picked = toggle(item.picked, index, q.type === 'multiple');
  if (r.instant && resolved(q, item.picked)) markChecked(q, item, now);
}

export function rateAnswer(q: Edition, item: ResponseItem, mark: string, now: number = Date.now()): void {
  requireThat(needsSelf(q) && answered(item) && ['正确', '部分正确', '错误'].includes(mark), '请先完成作答，再对照参考答案自评。');
  item.self = mark;
  if (!item.checked) markChecked(q, item, now);
  item.verdict = verdict(q, item);
}

// The session and its change history are written by one repository transaction.
export function recordRating(s: Space, r: Session, index: number, mark: string, now: number = Date.now()): void {
  const item = r.items[index];
  requireThat(!!item && item.checked && r.mode !== '背题', '核对参考答案后再自评。');
  const previous = item.self;
  if (previous === mark) return;
  const q = editionOf(s, item.key);
  rateAnswer(q, item, mark, now);
  s.activity.push({ id: uid('activity'), task: '', topic: q.topics[0] || '', kind: '自评',
    date: dateKey(now), minutes: 0, detail: r.id + ' · ' + q.key + ' · ' + (previous || '待自评') + ' → ' + mark });
}

export function score(r: Session): Score { return scoreItems(r.items); }

export function scoreItems(items: ResponseItem[]): Score {
  const result: Score = { total: items.length, graded: 0, points: 0, wrong: 0, partial: 0, self: 0,
    independent: 0, seconds: 0, rate: '—' };
  for (const item of items) {
    result.seconds += item.seconds;
    if (!item.verdict || item.verdict === 'self') {
      if (item.verdict === 'self') result.self++;
      continue;
    }
    result.graded++;
    result.points += credit(item.verdict);
    if (item.verdict === 'wrong') result.wrong++;
    if (item.verdict === 'partial') result.partial++;
    if (!item.assisted && !item.self && answered(item)) result.independent++;
  }
  result.rate = proportion(result.points, result.graded);
  return result;
}

export interface PracticeProgress {
  tasks: Map<string, Task>;
  byTask: Map<string, Set<string>>;
  byTopic: Map<string, Set<string>>;
}

function include(map: Map<string, Set<string>>, id: string, question: string): void {
  const set = map.get(id) || new Set<string>();
  set.add(question);
  map.set(id, set);
}

// Track attempted logical questions, not the number of submitted papers. Revisions and retries count once.
export function practiceProgress(s: Space, topics: Topic[] = current(s).topics): PracticeProgress {
  const aliases = topicAliases(topics);
  const historical = new Map<string, Map<string, string>>();
  const progress: PracticeProgress = { tasks: new Map<string, Task>(), byTask: new Map<string, Set<string>>(),
    byTopic: new Map<string, Set<string>>() };
  const questions = new Map<string, Edition>();
  s.questions.forEach((q: Edition) => questions.set(q.key, q));
  const maps = new Map<string, Map<string, string>>();
  for (const version of s.versions) {
    const links = topicAliases(version.topics);
    if (links.size) maps.set(version.id, links);
  }
  for (const p of s.plans) {
    const links = maps.get(p.goalVersion);
    for (const t of p.tasks) {
      progress.tasks.set(t.id, t);
      if (links && t.kind === '练习') historical.set(t.id, links);
    }
  }
  for (const r of s.sessions) {
    if (!r.finished || !r.task || r.mode === '背题') continue;
    const linked = new Map<string, string>();
    if (r.planKeys) {
      r.planKeys.forEach((key: string, i: number) => linked.set(key, r.planTasks?.[i] || r.task));
    }
    for (const a of r.items) {
      if (!answered(a)) continue;
      const task = progress.tasks.get(r.planKeys ? linked.get(a.key) || '' : r.task);
      if (!task || task.kind !== '练习') continue;
      const q = questions.get(a.key);
      if (!q) continue;
      const old = historical.get(task.id);
      const owner = q.topics.find((id: string) => (old?.get(id) || id) === task.topic);
      if (!owner) continue;
      include(progress.byTask, task.id, q.id);
      include(progress.byTopic, aliases.get(owner) || owner, q.id);
    }
  }
  return progress;
}

export function remainingTask(task: Task, progress: PracticeProgress): Task {
  if (task.kind !== '练习') return task;
  const count = Math.max(0, task.count - (progress.byTask.get(task.id)?.size || 0));
  return { id: task.id, title: task.title, topic: task.topic, kind: task.kind, date: task.date, count: count,
    minutes: count * 2, locked: task.locked };
}

export function examEnd(r: Session): number {
  return r.mode === '模拟' && !r.finished && r.limit > 0 ? r.started + r.limit * 60000 : 0;
}

// A suspended app may miss its timer. Settle at the deadline, including on the next launch.
export function finishExpired(s: Space, now: number = Date.now(), activeId: string = ''): number {
  let count = 0;
  for (const r of s.sessions) {
    const end = examEnd(r);
    if (r.id !== activeId && end > 0 && end <= now) {
      finish(s, r, end);
      count++;
    }
  }
  return count;
}

// Idempotent: the UI may submit twice, or race a timer at the end of a mock exam.
export function finish(s: Space, r: Session, now: number = Date.now()): void {
  if (r.finished) return;
  const end = examEnd(r);
  if (end > 0 && now > end) now = end;
  const map = new Map<string, Edition>();
  s.questions.forEach((q: Edition) => map.set(q.key, q));
  if (r.mode !== '背题') {
    r.items.forEach((a: ResponseItem) => markChecked(map.get(a.key) || editionOf(s, a.key), a, now));
  }
  r.finished = now;
  if (r.mode === '背题' || !r.items.some((a: ResponseItem) => answered(a))) return;
  const progress = r.task ? practiceProgress(s) : undefined;
  const task = progress?.tasks.get(r.task);
  const completed = !!progress && !!task && task.kind === '练习' && remainingTask(task, progress).count === 0 &&
    !s.activity.some((a: Activity) => a.task === r.task);
  s.activity.push({ id: uid('activity'), task: completed ? r.task : '', topic: task?.topic || '',
    kind: completed ? '练习' : task ? '练习进度' : '自主练习', date: dateKey(now),
    minutes: Math.max(1, Math.ceil(score(r).seconds / 60)), detail: r.id });
}

function nextEvidence(a: ResponseItem, previous?: Evidence): Evidence {
  const e: Evidence = previous || { key: a.key, history: 0, samples: 0, right: 0, assisted: 0,
    last: '', lastTime: 0, due: '', interval: 0, delayed: false, wrong: false, lastIndependent: '' };
  const correct = a.verdict === 'right';
  const independent = !a.assisted && !a.self && answered(a);
  e.history++;
  if (independent) {
    e.samples++;
    if (correct) e.right++;
  } else if (a.assisted) e.assisted++;
  if (!correct) {
    e.interval = 0;
    e.delayed = false;
    e.lastIndependent = '';
    // One correction now, then rest the item until tomorrow if it is still wrong.
    // The active mistakes list remains available for additional voluntary retries.
    e.due = e.wrong && e.last === a.date ? plusDays(a.date, 1) : a.date;
    e.wrong = true;
  } else {
    e.wrong = false;
    if (!independent) {
      // Keep the historical score, but require a fresh unaided attempt before claiming mastery.
      e.delayed = false;
      e.lastIndependent = '';
      e.interval = 1;
    } else if (e.lastIndependent && a.date >= e.due && a.date > e.lastIndependent) {
      e.delayed = true;
      e.interval = Math.min(60, Math.max(3, e.interval * 2));
    } else if (!e.interval) e.interval = 1;
    if (independent) e.lastIndependent = a.date;
    if (!e.due || !independent || a.date >= e.due) e.due = plusDays(a.date, e.interval);
  }
  e.last = a.date;
  e.lastTime = a.at;
  return e;
}

// Derived exclusively from frozen attempts. Recitation, ungraded answers and edited editions cannot earn evidence.
export function evidence(s: Space, reviewed?: Map<string, number>): Map<string, Evidence> {
  const log: ResponseItem[] = [];
  // New sessions are unshifted. For ties in the same millisecond, replay oldest first.
  for (let i = s.sessions.length - 1; i >= 0; i--) {
    const r = s.sessions[i];
    if (r.mode === '背题') continue;
    for (const item of r.items) {
      if (item.at && item.verdict && item.verdict !== 'self') log.push(item);
    }
  }
  log.sort((a: ResponseItem, b: ResponseItem) => a.at - b.at);
  const index = new Map<string, Evidence>();
  for (const item of log) {
    const previous = index.get(item.key);
    if (reviewed && previous && previous.due <= item.date && answered(item)) {
      reviewed.set(item.date, (reviewed.get(item.date) || 0) + 1);
    }
    index.set(item.key, nextEvidence(item, previous));
  }
  return index;
}

export function summarize(s: Space, day: string = dateKey(), topics: Topic[] = current(s).topics): Mastery[] {
  const aliases = topicAliases(topics);
  const index = evidence(s);
  const rows = new Map<string, Mastery>();
  for (const topic of topics) {
    const m: Mastery = { topic: topic.id, label: '未诊断', samples: 0, right: 0, variants: 0,
      assisted: 0, due: 0, wrong: 0, delayed: 0 };
    rows.set(topic.id, m);
  }
  for (const q of available(s)) {
    if (q.topics.length !== 1) continue;
    const m = rows.get(aliases.get(q.topics[0]) || q.topics[0]);
    const ev = index.get(q.key);
    if (!ev || !m) continue;
    m.samples += ev.samples;
    m.assisted += ev.assisted;
    m.right += ev.right;
    if (ev.wrong) m.wrong++;
    if (ev.lastIndependent && !ev.wrong) m.variants++;
    if (ev.delayed && !ev.wrong) m.delayed++;
    if (ev.due <= day) m.due++;
  }
  rows.forEach((m: Mastery) => {
    if (m.wrong > 0) m.label = '需巩固';
    else if (m.due > 0) m.label = '待复习';
    else if (m.variants >= 2 && m.delayed >= 2 && m.right >= 4) m.label = '稳定掌握';
    else if (m.variants >= 2 && m.right >= 2) m.label = '初步掌握';
    else if (m.right || m.assisted) m.label = '待验证';
    else if (m.samples) m.label = '学习中';
  });
  return Array.from(rows.values());
}

export function candidates(s: Space, filter: Selection, day: string = dateKey(), diagnose: boolean = false): Edition[] {
  const aliases = topicAliases(current(s).topics);
  const selectedTopic = aliases.get(filter.topic) || filter.topic;
  const index = evidence(s);
  const favorites = new Set<string>(s.favorites);
  const chosen = new Set<string>(filter.selected);
  const rows = available(s, filter.paper).filter((q: Edition) => {
    if (selectedTopic && !q.topics.some((id: string) => (aliases.get(id) || id) === selectedTopic)) return false;
    if (filter.level && filter.level !== q.level) return false;
    if (filter.types.length && !filter.types.includes(q.type)) return false;
    if (chosen.size && !chosen.has(q.key)) return false;
    const e = index.get(q.key);
    if (filter.collection === '错题') return !!e?.wrong;
    if (filter.collection === '收藏') return favorites.has(q.id);
    if (filter.collection === '到期') return !!e && e.due <= day;
    if (filter.collection === '新题') return !e;
    return true;
  });
  if (!diagnose && (filter.collection === '原卷' || filter.collection === '手选')) return rows;
  const priority = new Map<string, number>();
  current(s).topics.forEach((t: Topic) => priority.set(t.id, t.priority));
  const rank = (q: Edition): number => {
    const e = index.get(q.key);
    let value = e && e.due <= day ? 1000 : !e ? 100 : 0;
    if (q.topics.some((id: string) => filter.focus.includes(aliases.get(id) || id))) value += 300;
    if (e?.wrong) value += 50;
    return value + (priority.get(aliases.get(q.topics[0]) || q.topics[0]) || 0) * 5;
  };
  rows.sort((a: Edition, b: Edition) => rank(b) - rank(a) ||
    (index.get(a.key)?.lastTime || 0) - (index.get(b.key)?.lastTime || 0));
  if (!diagnose && filter.collection !== '诊断') return rows;
  const sampled = new Set<string>();
  const initial: Edition[] = [];
  const later: Edition[] = [];
  rows.forEach((q: Edition) => {
    const ids = resolveIds(q.topics, aliases);
    if (ids.some((id: string) => !sampled.has(id))) {
      ids.forEach((id: string) => sampled.add(id));
      initial.push(q);
    }
    else later.push(q);
  });
  return initial.concat(later);
}

export function compose(s: Space, filter: Selection, day: string = dateKey()): Edition[] {
  return candidates(s, filter, day).slice(0, Math.max(0, Math.min(500, filter.count)));
}

export function toggleFavorite(s: Space, q: Edition): void {
  if (s.favorites.includes(q.id)) s.favorites = s.favorites.filter((id: string) => id !== q.id);
  else s.favorites.push(q.id);
}

export function nextCard(interval: number, remembered: boolean): number {
  return remembered ? Math.min(60, interval ? interval * 2 + 1 : 1) : 0;
}
