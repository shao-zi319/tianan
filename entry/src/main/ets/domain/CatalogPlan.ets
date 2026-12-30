import { activePlan, current, Edition, Paper, Space, Task, Session, ResponseItem, Topic } from './Types';
import { available } from './Bank';
import { daily, DayPlan } from './Planner';
import { attachPapers, openPapers, PaperOption } from './GoalGuide';
import { practiceProgress, score } from './Practice';
import { topicAliases, resolveIds } from './TopicMap';
import { dateKey, requireThat } from './Common';
import { scoreLabel } from '../model/Feedback';
import { subjectTitle } from './LocalCatalog';

export interface PaperTask {
  task: Task;
  paper: string;
  count: number;
  resume: string;
}

// Offer eligible papers for the *same* daily task. Starting one does not create extra work in the plan.
export function catalogTasks(s: Space, day: string = dateKey(), agenda?: DayPlan): PaperTask[] {
  if (s.state !== '学习中' || !activePlan(s)) return [];
  const tasks = (agenda || daily(s, day)).tasks.filter((t: Task) => t.kind === '练习' && t.count > 0);
  if (!tasks.length) return [];
  const progress = practiceProgress(s);
  const aliases = topicAliases(current(s).topics);
  const topics = new Set<string>(tasks.map((t: Task) => t.topic));
  const pool = new Map<string, Map<string, number>>();
  for (const q of available(s)) {
    for (const topic of resolveIds(q.topics, aliases)) {
      if (!topics.has(topic) || progress.byTopic.get(topic)?.has(q.id)) continue;
      const papers = pool.get(topic) || new Map<string, number>();
      papers.set(q.paper, (papers.get(q.paper) || 0) + 1);
      pool.set(topic, papers);
    }
  }
  const resumable = new Map<string, Session>();
  for (const r of s.sessions) {
    if (!r.finished && r.task && r.mode !== '背题' && !resumable.has(r.task)) resumable.set(r.task, r);
  }
  const original = new Map<string, string>();
  if (resumable.size) {
    for (const q of s.questions) original.set(q.key, q.paper);
  }
  const result: PaperTask[] = [];
  const seen = new Set<string>();
  for (const task of tasks) {
    // A long task can be split over several days. Complete the first due segment before the next.
    if (seen.has(task.topic)) continue;
    seen.add(task.topic);
    const pending = resumable.get(task.id);
    if (pending) {
      const originals = new Set<string>(pending.items.map((a: ResponseItem) => original.get(a.key) || ''));
      for (const p of s.papers) {
        if (!p.archived && originals.has(p.id)) {
          result.push({ task: task, paper: p.id, count: pending.items.length, resume: pending.id });
        }
      }
    } else {
      pool.get(task.topic)?.forEach((n: number, paper: string) => {
        result.push({ task: task, paper: paper, count: Math.min(n, task.count), resume: '' });
      });
    }
  }
  return result;
}

// The one-click shortcut is intentionally narrower than bulk editing. Never reassign past answers.
export function linkableKeys(s: Space, paper: string): string[] {
  if (s.state !== '学习中' || !activePlan(s)) return [];
  return openPapers(s).find((p: PaperOption) => p.paper === paper)?.keys || [];
}

export function bindUnused(s: Space, paper: string, topic: string, keys: string[]): void {
  requireThat(s.state === '学习中' && !!activePlan(s) && keys.length > 0 &&
    current(s).topics.some((t: Topic) => t.id === topic && !t.skipped), '计划或知识点已变化，请重新选择。');
  attachPapers(s, [{paper: paper, topic: topic, keys: keys.slice()}]);
}

// Mirrors the original paperTitle and previousScore functions for locally versioned papers.
export function displayPaperTitle(p: Paper): string {
  const prefix = subjectTitle(p.chapter, p.name) + ' · ';
  return p.name.startsWith(prefix) && p.name.length > prefix.length ? p.name.slice(prefix.length) : p.name;
}

export function lastScore(record: Session): string {
  const result = score(record);
  return '上次 ' + scoreLabel(result.points, result.total, result.graded);
}
