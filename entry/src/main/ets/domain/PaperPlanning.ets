import { Space, Topic, GoalVersion, Paper, Edition, current } from './Types';
import { topicAliases, resolveIds } from './TopicMap';
import { practiceProgress } from './Practice';
import { available } from './Bank';
import { TopicBinding, openPapers, PaperOption, paperPoint } from './GoalGuide';
import { version } from './Planner';
import { copy, requireThat, bytesOf } from './Common';

// These local edition keys stay inside Job.draft. Model inputs use disposable, one-based
// numbers. No path, server identity, credentials, answers, option text or study history.
export interface PaperBasis { ids: string[]; keys: string[]; ends: number[]; limit: number; labels?: string[]; }
export interface PaperSlice { number: number; name: string; course: string; }
export interface StemSample { no: number; paper: number; type: string; stem: string; image: boolean; }
export interface PaperExcerpt { papers: PaperSlice[]; questions: StemSample[]; batch: number; total: number; }
export interface PaperCandidate { id: string; name: string; course: string; count: number; fresh: number; remote: boolean; }
export interface PaperMap { version: GoalVersion; links: TopicBinding[]; keys: string[]; }
export interface PaperLinkRow { key: string; paper: string; number: number; question: string; topic: string; }
export const MAX_PLAN_PAPERS: number = 30;
export const MAX_PLAN_QUESTIONS: number = 2000;

export function planCandidates(s: Space): PaperCandidate[] {
  const count = new Map<string, number>();
  const remote = new Set<string>();
  const fresh = new Map<string, number>();
  for (const q of available(s)) {
    count.set(q.paper, (count.get(q.paper) || 0) + 1);
    if (q.origin === '远端题库') remote.add(q.paper);
  }
  for (const o of openPapers(s)) fresh.set(o.paper, o.keys.length);
  const items: PaperCandidate[] = [];
  for (const p of s.papers) {
    if (count.has(p.id)) items.push({id: p.id, name: p.name, course: p.chapter, count: count.get(p.id) || 0,
      fresh: fresh.get(p.id) || 0, remote: !!p.remoteCode || remote.has(p.id)});
  }
  return items;
}

// Only the unplanned, newly downloaded draft is preselected. Existing spaces always
// require choosing the papers, including papers already used with a different plan.
export function draftPaperIds(s: Space): string[] {
  if (s.planId || s.state !== '草稿' || current(s).origin !== '远端选卷') return [];
  return planCandidates(s).filter((p: PaperCandidate) => p.remote && p.fresh > 0).map((p: PaperCandidate) => p.id);
}

function selected(s: Space, ids: string[]): Edition[] {
  requireThat(Array.isArray(ids) && ids.length > 0 && ids.length <= MAX_PLAN_PAPERS &&
    new Set<string>(ids).size === ids.length, '请重新选择要用于规划的试卷。');
  const groups = new Map<string, Edition[]>();
  for (const q of available(s)) {
    let list = groups.get(q.paper);
    if (!list) { list = []; groups.set(q.paper, list); }
    list.push(q);
  }
  const rows: Edition[] = [];
  for (const id of ids) {
    const group = groups.get(id);
    requireThat(!!group && !!group.length, '有试卷已归档或没有可用题目，请重新选择。');
    for (const q of group || []) rows.push(q);
  }
  requireThat(rows.length <= MAX_PLAN_QUESTIONS, '单次规划最多 2000 道题，请分组选卷。');
  return rows;
}

function sample(q: Edition, index: number, ids: string[], limit: number): StemSample {
  const clean = q.stem.replace(/\{\{img:[1-6]\}\}/g, '〔题图〕').replace(/\s+/g, ' ').trim();
  let text = clean.slice(0, limit);
  if (/[\ud800-\udbff]$/.test(text)) text = text.slice(0, -1);
  if (text.length < clean.length) text += '…';
  return { no: index + 1, paper: ids.indexOf(q.paper) + 1, type: q.type,
    stem: text || '〔仅含题图，内容不可见〕', image: !!q.stemImages?.length };
}

// Small, editable search query. Use only approved, available stems and never option text or attachments.
export function studyQuery(s: Space, ids: string[]): string {
  const title = current(s).goal.title.slice(0, 100);
  if (!ids.length) return title;
  const rows = selected(s, ids);
  const stems: string[] = [];
  for (let i = 0; i < Math.min(rows.length, 4); i++) {
    const q = rows[Math.round((rows.length - 1) * i / Math.max(1, Math.min(rows.length, 4) - 1))];
    const stem = sample(q, i, ids, 96).stem;
    if (!stems.includes(stem)) stems.push(stem);
  }
  return [title].concat(stems).join(' ').trim();
}

function pickedLabels(s: Space, ids: string[]): string[] {
  return ids.map((id: string) => {
    const p = s.papers.find((item: Paper) => item.id === id);
    return JSON.stringify([p?.name || '', p?.chapter || '']);
  });
}

export function paperBasis(s: Space, ids: string[], room: number = 12000): PaperBasis {
  const rows = selected(s, ids);
  const budget = Math.min(14000, Math.max(960, Math.floor(room * 1.4)));
  const limit = Math.max(48, Math.min(200, Math.floor((budget / Math.max(8, Math.ceil(rows.length / 50)) - 72) / 3)));
  const ends: number[] = [];
  let size = 0;
  let start = 0;
  for (let i = 0; i < rows.length; i++) {
    const cost = bytesOf(JSON.stringify(sample(rows[i], i, ids, limit))) + 1;
    if (i - start >= 48 || (i > start && cost + size > budget)) {
      ends.push(i);
      start = i;
      size = 0;
    }
    size += cost;
  }
  ends.push(rows.length);
  requireThat(ends.length <= 60, '题干较长，所需批次超过 60 次，请减少试卷或选择更大的模型上下文。');
  return { ids: ids.slice(), keys: rows.map((q: Edition) => q.key), ends: ends, limit: limit, labels: pickedLabels(s, ids) };
}

export function checkBasis(s: Space, basis: PaperBasis): Edition[] {
  const rows = selected(s, basis.ids);
  requireThat(!basis.labels || JSON.stringify(basis.labels) === JSON.stringify(pickedLabels(s, basis.ids)),
    '试卷名称或课程已变化，请重新选择并预览。');
  requireThat(Array.isArray(basis.keys) && rows.length === basis.keys.length &&
    rows.every((q: Edition, i: number) => basis.keys[i] === q.key), '题库版本、题序或可用范围已变化，请重新选择并预览。');
  requireThat(Array.isArray(basis.ends) && basis.ends.length > 0 && basis.ends.length <= 60 &&
    basis.ends[basis.ends.length - 1] === rows.length && Number.isInteger(basis.limit) &&
    basis.limit >= 48 && basis.limit <= 200, '无法读取题库规划范围，请重新选择。');
  let start = 0;
  for (const end of basis.ends) {
    requireThat(Number.isInteger(end) && end > start && end <= start + 48, '题库规划批次不完整。');
    start = end;
  }
  return rows;
}

export function paperExcerpt(s: Space, basis: PaperBasis, page: number, rows: Edition[]): PaperExcerpt {
  requireThat(Number.isInteger(page) && page >= 0 && page < basis.ends.length, '没有这个规划批次。');
  const start = page ? basis.ends[page - 1] : 0;
  const questions: StemSample[] = [];
  const papers: PaperSlice[] = [];
  const seen = new Set<string>();
  for (let i = start; i < basis.ends[page]; i++) {
    const row = rows[i];
    const question = sample(row, i, basis.ids, basis.limit);
    if (!seen.has(row.paper)) {
      const p = s.papers.find((item: Paper) => item.id === row.paper);
      if (p) papers.push({number: question.paper, name: p.name, course: p.chapter});
      seen.add(row.paper);
    }
    questions.push(question);
  }
  return {papers: papers, questions: questions, batch: page + 1, total: basis.ends.length};
}

// Unused questions can be linked when the user confirms the new goal. Older evidence
// may inform a proposal, but is never reclassified or counted a second time.
export function attachable(s: Space, keys: string[]): string[] {
  const unused = new Set<string>();
  for (const item of openPapers(s)) for (const key of item.keys) unused.add(key);
  return keys.filter((key: string) => unused.has(key));
}

export function paperLinkRows(s: Space, keys: string[], links: TopicBinding[]): PaperLinkRow[] {
  const topics = new Map<string, string>();
  for (const link of links) for (const key of link.keys) topics.set(key, link.topic);
  const rows = new Map<string, Edition>();
  for (const q of available(s)) rows.set(q.key, q);
  const order = new Map<string, number>();
  for (const p of s.papers) p.keys.forEach((key: string, i: number) => order.set(key, i + 1));
  const result: PaperLinkRow[] = [];
  for (const key of keys) {
    const q = rows.get(key);
    if (q) result.push({key: key, paper: q.paper, number: order.get(key) || 0,
      question: (q.stem || '图片题').replace(/\{\{img:[1-6]\}\}/g, '〔题图〕'), topic: topics.get(key) || ''});
  }
  return result;
}

export function editPaperLink(links: TopicBinding[], row: PaperLinkRow, topic: string): TopicBinding[] {
  const next = copy(links);
  for (const b of next) b.keys = b.keys.filter((k: string) => k !== row.key);
  if (topic) {
    const found = next.find((b: TopicBinding) => b.paper === row.paper && b.topic === topic);
    if (found) found.keys.push(row.key);
    else next.push({paper: row.paper, topic: topic, keys: [row.key]});
  }
  return next.filter((b: TopicBinding) => !!b.keys.length);
}

export function linkCounts(links: TopicBinding[]): Map<string, number> {
  const counts = new Map<string, number>();
  for (const b of links) counts.set(b.topic, (counts.get(b.topic) || 0) + b.keys.length);
  return counts;
}

export function localPaperMap(s: Space, ids: string[]): PaperMap {
  const v = current(s);
  const options = openPapers(s);
  const topics = copy(v.topics);
  const links: TopicBinding[] = [];
  const keys: string[] = [];
  for (const id of ids) {
    const opt = options.find((x: PaperOption) => x.paper === id);
    if (!opt) continue;
    const topic = paperPoint(v.goal, topics, opt);
    topic.target = Math.min(500, opt.keys.length);
    topic.objective = '完成「' + opt.title + '」的练习，能解释解题思路并复盘错题。';
    topic.minutes = Math.max(10, Math.min(45, opt.keys.length * 2));
    topics.push(topic);
    links.push({paper: id, topic: topic.id, keys: opt.keys.slice()});
    for (const key of opt.keys) keys.push(key);
  }
  requireThat(links.length > 0, '所选题目已关联或已有作答，可保留原知识点继续手工规划。');
  return {version: version(v.goal, topics, '按试卷规划'), links: links, keys: keys};
}

// One baseline for the initial draft and for manual reassignment. A historical
// logical question contributes once even when its current edition has changed.
export function practiceBaseline(s: Space): Map<string, number> {
  const aliases = topicAliases(current(s).topics);
  const all = practiceProgress(s).byTopic;
  for (const q of available(s)) {
    for (const id of resolveIds(q.topics, aliases)) {
      let set = all.get(id);
      if (!set) { set = new Set<string>(); all.set(id, set); }
      set.add(q.id);
    }
  }
  const sizes = new Map<string, number>();
  all.forEach((set: Set<string>, id: string) => sizes.set(id, set.size));
  return sizes;
}

function linkedTarget(floor: number, baseline: number, n: number): number {
  return n ? Math.max(floor, Math.min(500, baseline + n)) : floor;
}

// Respect manual targets and minimum quotas. When a freshly imported question
// moves between two existing topics, subtract/add it on top of their old stock.
export function retarget(topics: Topic[], before: TopicBinding[], after: TopicBinding[], s?: Space): Topic[] {
  const old = linkCounts(before);
  const next = linkCounts(after);
  const result = copy(topics);
  const prior = new Map<string, Topic>();
  if (s) for (const t of current(s).topics) prior.set(t.id, t);
  const stock = s && prior.size ? practiceBaseline(s) : new Map<string, number>();
  for (const t of result) {
    const n = old.get(t.id) || 0;
    const count = next.get(t.id) || 0;
    if (n === count) continue;
    const minimum = (t.minima || []).reduce((sum: number, item: number) => sum + item, 0);
    const floor = Math.max(minimum, prior.get(t.id)?.target || 0);
    const base = stock.get(t.id) || 0;
    if (t.target !== linkedTarget(floor, base, n)) continue;
    t.target = linkedTarget(floor, base, count);
  }
  return result;
}
