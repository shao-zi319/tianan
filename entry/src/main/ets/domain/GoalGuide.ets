import { Goal, Topic, Space, Paper, Edition, newTopic, GoalVersion, current, ResponseItem, Source } from './Types';
import { normalized, requireThat, copy, brief, unique } from './Common';
import { orderTopics, validateGoal } from './Planner';
import { available } from './Bank';

export const GOAL_STEPS: string[] = ['方向', '起点', '时间', '内容', '确认'];
export const BASES: string[] = ['从零开始', '学过一些', '准备冲刺'];
export const STYLES: string[] = ['理解优先', '应试优先', '先看示例'];
export const PRIORITIES: string[] = ['有空再学', '常规安排', '优先学习'];

export function examples(kind: string): string[] {
  switch (kind) {
    case '升学': return ['考研数学一', '专升本英语', '高考物理'];
    case '资格考试': return ['教师资格证', '初级会计', '计算机二级'];
    case '技能学习': return ['用表格分析数据', '学会剪辑短片', '练习英语口语'];
    case '知识探索': return ['读懂星图', '认识植物', '了解建筑史'];
    case '自定义': return ['读完一本书', '学会做笔记', '准备一次演讲'];
    default: return ['药物分析', '化工原理', '统计学入门'];
  }
}

// A date in the goal is an exam year only when the user supplied it. Never
// infer it from a deadline or a file's modified date.
export function studyYears(value: string): string[] {
  return unique((value.match(/(?:^|[^0-9])20[0-9]{2}(?![0-9])/g) || []).map((token: string) => token.slice(-4)));
}

export function scopeAlerts(g: Goal, selected: string = ''): string[] {
  if (g.type !== '升学' && g.type !== '资格考试') return [];
  const rows: string[] = [];
  const exam = g.title + ' ' + g.target + ' ' + g.scope;
  const evidence = g.source + ' ' + selected;
  const years = unique(studyYears(exam).concat(studyYears(evidence)));
  if (years.length > 1) rows.push('目标或资料提到不同年份（' + years.slice(0, 6).join('、') + '），请核对适用版本。');
  for (const tag of ['专业', '院校']) {
    const value = (exam + ' ' + evidence).replace(/学校代码/g, '院校代码');
    const matches = value.match(tag === '专业' ? /专业代码\s*[:：]?\s*[0-9]{4,8}(?!\d)/g :
      /院校代码\s*[:：]?\s*[0-9]{4,8}(?!\d)/g) || [];
    const codes = unique(matches.map((hit: string) => hit.replace(/[^0-9]/g, '')));
    if (codes.length > 1) rows.push(tag + '代码有多种写法（' + codes.slice(0, 5).join('、') + '），请确认是否为同一报考方向。');
  }
  return rows;
}

export function withStudyYear(g: Goal, year: string): string {
  requireThat(/^20[0-9]{2}$/.test(year), '请从列表中选择年份。');
  const old = g.target.trim().replace(/^20[0-9]{2}\s*[年届]\s*/, '');
  return year + ' 年' + (old ? ' ' + old : '');
}

export function goalChecks(g: Goal): string[] {
  if (g.type !== '升学' && g.type !== '资格考试') return [];
  const checks: string[] = [];
  const text = g.title + ' ' + g.target + ' ' + g.scope;
  if (!g.target.trim().replace(/^20[0-9]{2}\s*[年届]?\s*$/, '')) {
    checks.push(g.type === '升学' ? '想报考哪所学校、哪个专业？可以补充专业代码。' : '打算参加哪一场考试？可以补充考试名称和级别。');
  }
  if (!studyYears(text).length) checks.push('准备参加哪一年的考试？');
  for (const alert of scopeAlerts(g)) checks.push(alert);
  if (!g.scope.trim()) checks.push('需要准备哪些科目？');
  return checks;
}

export function weekMinutes(g: Goal): number {
  return g.days.reduce((sum: number, day: number) =>
    sum + Math.floor((day < 5 ? g.weekdays : g.weekends) * (100 - g.reserve) / 100), 0);
}

export function firstTopic(g: Goal, title: string = g.title, module: string = '核心知识'): Topic {
  const t = newTopic(title.trim(), module);
  t.priority = [1, 2, 3].includes(g.priority) ? g.priority : 2;
  if (g.preference.startsWith('应试优先')) t.target = 10;
  if (normalized(title) === normalized(g.title)) t.objective = g.ability;
  if (g.basis === BASES[0]) t.confidence = '完全不会';
  else if (g.basis === BASES[1]) t.confidence = '听过';
  return t;
}

// Validate the batch as a whole before committing any change to the editor.
export function addOutline(g: Goal, topics: Topic[], input: string): Topic[] {
  const result = topics.slice();
  for (const line of input.trim().split('\n')) {
    if (!line.trim()) continue;
    const pieces = line.split(/[|｜]/).map((s: string) => s.trim());
    requireThat(pieces.length <= 3, '每行可填模块、知识点和分钟数，请用竖线分开。');
    const t = firstTopic(g, pieces.length > 1 ? pieces[1] : pieces[0],
      pieces.length > 1 && pieces[0] ? pieces[0] : '核心知识');
    if (pieces.length === 3) t.minutes = Number(pieces[2]);
    result.push(t);
  }
  orderTopics(result);
  return result;
}

// Draft edits append a version in the same space, keeping prior topic IDs,
// sessions, attachments and model jobs. They must never replace an active plan.
export function storeDraft(s: Space, v: GoalVersion): void {
  requireThat(!s.planId && s.state === '草稿', '空间已经有计划，请通过预览确认修改。');
  validateGoal(v.goal);
  orderTopics(v.topics);
  if (current(s).id !== v.id) s.versions.push(copy(v));
  s.title = v.goal.title;
}

export interface PaperOption {
  paper: string;
  title: string;
  module: string;
  keys: string[];
}

export interface TopicBinding {
  paper: string;
  topic: string;
  keys: string[];
}

// Only offer unused editions. A historical answer must never gain, lose or
// change evidence just because its paper has been selected for a new plan.
export function openPapers(s: Space): PaperOption[] {
  const used = new Set<string>();
  for (const session of s.sessions) session.items.forEach((answer: ResponseItem) => { used.add(answer.key); });
  const items = new Map<string, PaperOption>();
  for (const q of available(s)) {
    if (q.topics.length || used.has(q.key)) continue;
    let option = items.get(q.paper);
    if (!option) {
      const p = s.papers.find((item: Paper) => item.id === q.paper);
      if (!p) continue;
      option = { paper: p.id, title: brief(p.name, 88), module: brief(p.chapter, 88) || '题库练习', keys: [] };
      items.set(p.id, option);
    }
    option.keys.push(q.key);
  }
  return Array.from(items.values());
}

export function paperPoint(g: Goal, topics: Topic[], option: PaperOption): Topic {
  const point = firstTopic(g, option.title, option.module);
  const names = new Set<string>(topics.map((t: Topic) => normalized(t.title)));
  let suffix = 1;
  while (names.has(normalized(point.title))) {
    point.title = option.title + '（' + (++suffix) + '）';
  }
  point.target = Math.min(point.target, option.keys.length);
  orderTopics(topics.concat([point]));
  return point;
}

// Called inside the plan activation transaction. Stale selections fail before
// modifying any edition. Existing IDs and historical answer keys stay intact.
export function attachPapers(s: Space, bindings: TopicBinding[]): void {
  if (!bindings.length) return;
  const options = openPapers(s);
  const byKey = new Map<string, string>();
  for (const b of bindings) {
    const option = options.find((p: PaperOption) => p.paper === b.paper);
    const keys = new Set<string>(option?.keys || []);
    requireThat(current(s).topics.some((t: Topic) => t.id === b.topic), '知识点已移除，请重新选择题库。');
    for (const key of b.keys) {
      requireThat(keys.has(key) && !byKey.has(key), '题库已更新，请重新核对关联。');
      byKey.set(key, b.topic);
    }
  }
  s.questions.forEach((q: Edition) => {
    const id = byKey.get(q.key);
    if (id) q.topics = [id];
  });
}

export interface ChapterOption {
  title: string;
  module: string;
  source: string;
  keys: string[];
}

// Group adjacent paragraphs by extracted chapter. Never merge distant headings
// with the same name. Keep every referenced paragraph within the topic's limit.
export function chapterOptions(s: Space, source: string): ChapterOption[] {
  const file = s.sources.find((f: Source) => f.id === source && !f.archived);
  if (!file) return [];
  const module = brief(file.name.replace(/\.[^.]+$/, ''), 100) || '学习资料';
  const rows: ChapterOption[] = [];
  let section = '';
  for (const c of s.chunks) {
    if (c.source !== source || !c.text.trim()) continue;
    const header = /^#{1,6}\s+|^第.{1,18}[章课节]/.test(c.text);
    const prev = rows[rows.length - 1];
    if (prev && section && c.section === section && !header && prev.keys.length < 41) {
      prev.keys.push(c.id);
      continue;
    }
    section = c.section;
    const label = section || c.text.split('\n')[0].trim() || '第 ' + c.page + ' 页';
    rows.push({title: brief(label, 88), module: module, source: source, keys: [c.id]});
  }
  return rows;
}

export function appendChapters(s: Space, g: Goal, topics: Topic[], source: string, chosen: string[]): Topic[] {
  requireThat(chosen.length > 0 && topics.length + chosen.length <= 300, '请选择章节，每个目标最多支持 300 个知识点。');
  const ids = new Set<string>(chosen);
  const rows = chapterOptions(s, source).filter((c: ChapterOption) => ids.has(c.keys[0]));
  requireThat(rows.length === chosen.length, '资料已更新，请重新选择章节。');
  const names = new Set<string>(topics.map((t: Topic) => normalized(t.title)));
  const result = topics.slice();
  for (const row of rows) {
    let label = row.title;
    let n = 1;
    while (names.has(normalized(label))) label = row.title + '（' + (++n) + '）';
    names.add(normalized(label));
    const point = firstTopic(g, label, row.module);
    point.source = row.keys[0];
    if (row.keys.length > 1) point.extraSources = row.keys.slice(1);
    result.push(point);
  }
  orderTopics(result);
  return result;
}
