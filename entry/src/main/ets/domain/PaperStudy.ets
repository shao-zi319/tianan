import { Edition, Paper, Space, Topic, current } from './Types';
import { available } from './Bank';
import { belongsTo } from './TopicMap';
import { requireThat } from './Common';

export interface TopicExample {
  row: Edition;
  paper: string;
  number: number;
  remote: boolean;
}

// Reading a stem is not an attempt. Use the current verified edition and
// the same alias rules as practice. No answer or image data goes to a lesson.
export function topicExamples(s: Space, topic: string): TopicExample[] {
  const t = current(s).topics.find((x: Topic) => belongsTo(x, topic));
  if (!t) return [];
  const papers = new Map<string, Paper>();
  for (const p of s.papers) papers.set(p.id, p);
  const result: TopicExample[] = [];
  for (const q of available(s)) {
    if (!q.topics.some((id: string) => belongsTo(t, id))) continue;
    const p = papers.get(q.paper);
    if (p) result.push({row: q, paper: p.name, number: p.keys.indexOf(q.key) + 1, remote: !!p.remoteCode || q.origin === '远端题库'});
  }
  return result;
}

export function exampleStem(s: Space, topic: string, key: string): string {
  if (!key) return '';
  const example = topicExamples(s, topic).find((r: TopicExample) => r.row.key === key);
  requireThat(!!example, '所选例题已变化，请从学习任务重新选题。');
  const stem = (example?.row.stem || '').replace(/\{\{img:[1-6]\}\}/g, '〔题图未附〕').replace(/\s+/g, ' ').trim();
  const text = stem.slice(0, 400).replace(/[\ud800-\udbff]$/, '');
  return text.length < stem.length ? text + '…' : text;
}
