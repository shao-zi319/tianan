import { setReferences } from './SourcePositions';
import { Topic, TopicEdge, newTopic } from './Types';
import { copy, requireThat, unique, normalized, UserError } from './Common';
import { listTerms } from './TopicMap';
import { orderTopics } from './Planner';

function select(topics: Topic[], id: string): Topic {
  const t = topics.find((row: Topic) => row.id === id);
  if (!t) throw new UserError('未找到知识点，请重新选择。');
  return t;
}

function join(a: string[] | undefined, b: string[] | undefined): string[] {
  return unique((a || []).concat(b || []));
}

function remap(t: Topic, old: string, next: string): void {
  t.requires = unique(t.requires.map((id: string) => id === old ? next : id)
    .filter((id: string) => !!id && id !== t.id));
  if (!t.links) return;
  const links: TopicEdge[] = [];
  for (const item of t.links) {
    const id = item.target === old ? next : item.target;
    if (!id || id === t.id || links.some((link: TopicEdge) => link.kind === item.kind && link.target === id)) continue;
    links.push({kind: item.kind, target: id});
  }
  t.links = links;
}

export function removePoint(items: Topic[], id: string): Topic[] {
  const next = copy(items).filter((t: Topic) => t.id !== id);
  next.forEach((t: Topic) => remap(t, id, ''));
  orderTopics(next);
  return next;
}

// Edits operate on an isolated draft. Validation runs before returning it,
// including when merging two nodes would produce a new indirect cycle.
export function combinePoints(items: Topic[], keep: string, merge: string, scope: string = ''): Topic[] {
  requireThat(keep !== merge, '请选择另一个知识点。');
  const list = copy(items);
  const a = select(list, keep);
  const b = select(list, merge);
  requireThat(!a.locked || !b.locked || a.locked === b.locked, '两个知识点锁定了不同日期，请先调整固定日。');
  requireThat(a.minutes + b.minutes <= 2400 && a.target + b.target <= 500, '合并后超出学习时长或练习题量上限，请先调低目标。');
  a.locked = a.locked || b.locked;
  a.aliasIds = join(a.aliasIds, [b.id].concat(b.aliasIds || []));
  a.minutes += b.minutes;
  a.target += b.target;
  if (b.minima) {
    const prior = a.minima || [];
    a.minima = b.minima.map((amount: number, i: number) => amount + (prior[i] || 0));
  }
  a.priority = Math.max(a.priority, b.priority);
  a.skipped = a.skipped && b.skipped;
  if (b.level) a.level = Math.max(a.level || 1, b.level);
  a.chapters = join(a.chapters, b.chapters);
  if (b.module && a.module !== b.module) a.chapters = join(a.chapters, [b.module]);
  a.skills = join(a.skills, b.skills);
  a.outlines = join(a.outlines, b.outlines);
  a.objective = unique([a.objective, b.objective].filter((s: string) => !!s)).join('\n');
  requireThat(a.objective.length <= 4000, '合并后的学习目标超过 4000 字，请先精简。');
  const outlines = listTerms(scope).filter((item: string) => normalized(item) === normalized(b.title));
  a.outlines = join(a.outlines, outlines);
  const sources = join([a.source, b.source], join(a.extraSources, b.extraSources)).filter((id: string) => !!id);
  setReferences(a, sources, b);
  a.requires = join(a.requires, b.requires);
  a.links = (a.links || []).concat(b.links || []);
  const result = list.filter((t: Topic) => t.id !== merge);
  result.forEach((t: Topic) => remap(t, merge, keep));
  orderTopics(result);
  return result;
}

export function dividePoint(items: Topic[], id: string, title: string, minutes: number): Topic[] {
  const next = copy(items);
  const t = select(next, id);
  requireThat(Number.isInteger(minutes) && minutes >= 1 && minutes < t.minutes, '拆出的学习时长需至少 1 分钟，并为原知识点保留至少 1 分钟。');
  const child = newTopic(title.trim(), t.module);
  child.area = t.area || '';
  child.chapters = (t.chapters || []).slice();
  child.concept = t.concept || '';
  if (t.level) child.level = t.level;
  child.priority = t.priority;
  child.source = t.source;
  if (t.sourceOffset) child.sourceOffset = t.sourceOffset;
  if (t.extraSources?.length) child.extraSources = t.extraSources.slice();
  if (t.extraOffsets?.length) child.extraOffsets = t.extraOffsets.slice();
  child.skipped = t.skipped;
  child.requires = [id];
  child.minutes = minutes;
  const minimum = (t.minima || []).reduce((sum: number, n: number) => sum + n, 0);
  child.target = Math.max(0, Math.min(t.target - minimum, Math.round(t.target * minutes / t.minutes)));
  t.target -= child.target;
  t.minutes -= minutes;
  // Successors wait for both parts; the first keeps all bound questions and
  // all evidence. The second starts unassessed, with no inherited answers.
  for (const row of next) row.requires = row.requires.map((pre: string) => pre === id ? child.id : pre);
  next.splice(next.indexOf(t) + 1, 0, child);
  orderTopics(next);
  return next;
}

export function pointSources(point: Topic): string[] {
  return (point.source ? [point.source] : []).concat(point.extraSources || []);
}

// First item is used for reading and tutoring. Only the editor's draft changes.
export function editSource(point: Topic, key: string, remove: boolean = false): void {
  const next = pointSources(point).filter((id: string) => id !== key);
  if (!remove) next.unshift(key);
  requireThat(next.length <= 41, '每个知识点最多可关联 41 处原文。');
  setReferences(point, next);
}
