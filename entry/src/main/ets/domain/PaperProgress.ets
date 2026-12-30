import { Space, Paper, Topic, Task, current, activePlan } from './Types';
import { answered, evidence } from './Practice';
import { available } from './Bank';
import { topicAliases, resolveIds } from './TopicMap';
import { dateKey } from './Common';

export interface PaperPoint {
  id: string;
  title: string;
  priority: number;
  linked: number;
  attempted: number;
  due: number;
  next?: Task;
}

export interface PaperProgress {
  paper: Paper;
  remote: boolean;
  total: number;
  linked: number;
  attempted: number;
  due: number;
  points: PaperPoint[];
}

// Count each usable edition once per paper, even when it covers several topics.
// An answer checked outside a task is still practice. It does not grant a task
// credit. Skipping a question may create a due mistake but never an attempt.
export function progressByPaper(s: Space, day: string = dateKey()): PaperProgress[] {
  const topics = current(s).topics;
  const aliases = topicAliases(topics);
  const active = new Map<string, Topic>();
  for (const t of topics) if (!t.skipped) active.set(t.id, t);
  const done = new Set<string>();
  for (const a of s.activity) if (a.task) done.add(a.task);
  const next = new Map<string, Task>();
  for (const t of activePlan(s)?.tasks || []) {
    if (done.has(t.id)) continue;
    const id = aliases.get(t.topic) || t.topic;
    const old = next.get(id);
    if (!old || old.date > t.date) next.set(id, t);
  }
  const index = evidence(s);
  const attempts = new Set<string>();
  for (const r of s.sessions) {
    if (r.mode === '背题') continue;
    for (const a of r.items) if (a.checked && answered(a)) attempts.add(a.key);
  }
  const papers = new Map<string, PaperProgress>();
  const groups = new Map<string, Map<string, PaperPoint>>();
  for (const paper of s.papers) {
    if (paper.archived) continue;
    papers.set(paper.id, {paper: paper, remote: !!paper.remoteCode, total: 0, linked: 0,
      attempted: 0, due: 0, points: []});
    groups.set(paper.id, new Map<string, PaperPoint>());
  }
  for (const q of available(s)) {
    const row = papers.get(q.paper);
    const group = groups.get(q.paper);
    if (!row || !group) continue;
    row.total++;
    if (q.origin === '远端题库') row.remote = true;
    const record = index.get(q.key);
    const due = !!record && record.due <= day;
    const attempted = attempts.has(q.key);
    if (due) row.due++;
    if (attempted) row.attempted++;
    let linked = false;
    for (const id of resolveIds(q.topics, aliases)) {
      const t = active.get(id);
      if (!t) continue;
      linked = true;
      let point = group.get(id);
      if (!point) {
        point = {id: id, title: t.title, priority: t.priority, linked: 0, due: 0, attempted: 0, next: next.get(id)};
        group.set(id, point);
        row.points.push(point);
      }
      point.linked++;
      if (due) point.due++;
      if (attempted) point.attempted++;
    }
    if (linked) row.linked++;
  }
  const rows = Array.from(papers.values()).filter((p: PaperProgress) => p.total > 0);
  for (const row of rows) {
    row.points.sort((a: PaperPoint, b: PaperPoint) => b.due - a.due || b.priority - a.priority ||
      (a.next?.date || '9999').localeCompare(b.next?.date || '9999'));
  }
  return rows;
}
