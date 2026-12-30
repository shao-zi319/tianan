import { Space, Edition, Session, Activity, activePlan, Task, topicTitle, current } from './Types';
import { topicAliases } from './TopicMap';
import { answered, evidence, summarize } from './Practice';
import { available } from './Bank';
import { dateKey, plusDays, proportion } from './Common';
import { credit } from '../model/Feedback';
import { writtenLabel } from './ExtendedQuestion';

export interface ResultRow {
  name: string;
  total: number;
  points: number;
  wrong: number;
  assisted: number;
  self: number;
}

export interface WeekRow { date: string; tried: number; correct: number; }
export interface Report {
  minutes: number;
  learned: number;
  covered: number;
  diagnosed: number;
  mastered: number;
  total: number;
  rate: string;
  sample: number;
  completed: number;
  minutesPlanned: number;
  days: WeekRow[];
  queue: number[];
}

export function resultGroups(s: Space, r: Session, byType: boolean): ResultRow[] {
  const index = new Map<string, Edition>();
  s.questions.forEach((q: Edition) => index.set(q.key, q));
  const rows = new Map<string, ResultRow>();
  for (const item of r.items) {
    const q = index.get(item.key);
    if (!q) continue;
    const name = byType ? writtenLabel(q) : q.topics.length === 1 ? topicTitle(s, q.topics[0]) :
      q.topics.length ? '综合题（多知识点）' : '未关联';
    let old = rows.get(name);
    if (!old) {
      old = { name: name, total: 0, points: 0, wrong: 0, assisted: 0, self: 0 };
      rows.set(name, old);
    }
    old.total++;
    old.points += credit(item.verdict);
    if (item.verdict === 'wrong' || item.verdict === 'partial') old.wrong++;
    if (item.assisted) old.assisted++;
    if (item.verdict === 'self') old.self++;
  }
  return Array.from(rows.values());
}

export function studyReport(s: Space, day: string = dateKey()): Report {
  const rows = available(s);
  const index = evidence(s);
  const stats = summarize(s, day);
  const done = new Set<string>(s.activity.map((a: Activity) => a.task));
  const aliases = topicAliases(current(s).topics);
  const studied = new Set<string>(s.activity.filter((a: Activity) => a.kind === '学习')
    .map((a: Activity) => aliases.get(a.topic) || a.topic));
  const plan = activePlan(s);
  const out: Report = { minutes: 0, learned: 0, covered: 0, diagnosed: 0, mastered: 0, total: stats.length,
    rate: '—', sample: 0, completed: 0, minutesPlanned: 0, days: [], queue: [] };
  for (let i = 0; i < 7; i++) {
    out.days.push({date: plusDays(day, i - 6), tried: 0, correct: 0});
    out.queue.push(0);
  }
  const mapped = new Set<string>();
  for (const q of rows) {
    q.topics.forEach((id: string) => { mapped.add(aliases.get(id) || id); });
    const ev = index.get(q.key);
    if (ev) {
      for (let i = 0; i < 7; i++) {
        if (ev.due <= plusDays(day, i)) { out.queue[i]++; break; }
      }
    }
  }
  for (const note of s.notes) {
    if (!note.card) continue;
    for (let i = 0; i < 7; i++) {
      if (note.due <= plusDays(day, i)) { out.queue[i]++; break; }
    }
  }
  let correct = 0;
  let seconds = 0;
  for (const r of s.sessions) {
    for (const a of r.items) {
      seconds += a.seconds;
      if (r.mode === '背题' || !a.verdict || a.verdict === 'self' || a.self || a.assisted || !answered(a)) continue;
      out.sample++;
      if (a.verdict === 'right') correct++;
      const entry = out.days.find((d: WeekRow) => d.date === a.date);
      if (entry) {
        entry.tried++;
        if (a.verdict === 'right') entry.correct++;
      }
    }
  }
  out.minutes = Math.floor(seconds / 60);
  out.rate = proportion(correct, out.sample);
  for (const m of stats) {
    if (mapped.has(m.topic)) out.covered++;
    if (m.samples) out.diagnosed++;
    if (m.label === '稳定掌握') out.mastered++;
    if (studied.has(m.topic)) out.learned++;
  }
  plan?.tasks.forEach((t: Task) => {
    out.minutesPlanned += t.minutes;
    if (done.has(t.id)) out.completed += t.minutes;
  });
  return out;
}
