import { Question } from '../model/Quiz';
import { activate, version } from './Planner';
import { requestData, RequestData } from './Protocol';
import { activePlan, Paper, Space, Edition, Session, ResponseItem, Topic, current, newSpace, newGoal, newTopic } from './Types';
import { normalized, requireThat, copy, uid, bytesOf, UserError } from './Common';
import { currentQuestions, paperOf, newPaper, exportPaper } from './Bank';

export interface LocalSubject {
  title: string;
  count: number;
  papers: Paper[];
}

export interface LocalTerm {
  title: string;
  subjects: LocalSubject[];
}

export const SECTIONS: string[] = ['chapter', 'assessment', 'other'];
export const SECTION_NAMES: string[] = ['章节', '测验', '其他'];

export function subjectTitle(chapter: string, name: string): string {
  // Early local imports used a single “科目 · 章节” field, or put that prefix in the paper title.
  const label = chapter.trim();
  const text = label || name.trim();
  const split = text.indexOf(' · ');
  if (split > 0) return text.slice(0, split).trim();
  return label || '本地题库';
}

export function sectionOf(p: Paper): string {
  if (p.section && SECTIONS.includes(p.section)) return p.section;
  if (/测验|考试|测试|模拟|期[中末]|试卷/.test(p.name)) return 'assessment';
  if (/第.+[章节]|绪论/.test(p.name + ' ' + p.chapter)) return 'chapter';
  return 'other';
}

export function paperMatches(p: Paper, text: string): boolean {
  return !text || normalized([p.semester || '', p.major || '', subjectTitle(p.chapter, p.name),
    p.name, p.chapter, SECTION_NAMES[SECTIONS.indexOf(sectionOf(p))]].join(' ')).includes(normalized(text));
}

function groupBySubject(list: Paper[]): LocalSubject[] {
  const subjects = new Map<string, LocalSubject>();
  for (const paper of list) {
    const title = subjectTitle(paper.chapter, paper.name);
    let group = subjects.get(title);
    if (!group) {
      group = { title: title, count: 0, papers: [] };
      subjects.set(title, group);
    }
    group.count += paper.keys.length;
    group.papers.push(paper);
  }
  return Array.from(subjects.values());
}

export function localSubjects(s: Space, archived: boolean = false): LocalSubject[] {
  return groupBySubject(s.papers.filter((p: Paper) => p.archived === archived));
}

export function localTerms(list: Paper[]): LocalTerm[] {
  const terms = new Map<string, Paper[]>();
  for (const p of list) {
    const term = p.semester || '';
    const rows = terms.get(term) || [];
    rows.push(p);
    terms.set(term, rows);
  }
  const names = Array.from(terms.keys()).sort((a: string, b: string) => a === b ? 0 : a > b ? -1 : 1);
  return names.map((name: string): LocalTerm => {
    return { title: name, subjects: groupBySubject(terms.get(name) || []) };
  });
}

// Ordered edition keys identify an exact paper. Never offer to resume against a different revision.
export function matchingSession(s: Space, rows: Edition[], finished: boolean, mode: string = ''): Session | undefined {
  return s.sessions.find((r: Session) => !!r.finished === finished && (!r.task || (finished && !!r.planKeys?.length)) &&
    (mode ? r.mode === mode : r.mode !== '背题') && r.items.length === rows.length &&
    r.items.every((it: ResponseItem, i: number) => it.key === rows[i].key));
}

export interface CatalogFields {
  chapter: string;
  section: string;
  semester: string;
  major: string;
}

export function catalogFields(p?: Paper): CatalogFields {
  return { chapter: p?.chapter || '', section: p ? sectionOf(p) : 'other',
    semester: p?.semester || '', major: p?.major || '' };
}

export function classify(p: Paper, data: CatalogFields): void {
  requireThat(data.chapter.length <= 160 && data.semester.length <= 80 && data.major.length <= 80 &&
    SECTIONS.includes(data.section), '请检查科目、专业、学期和试卷类别。');
  p.chapter = data.chapter.trim();
  p.section = data.section;
  p.semester = data.semester.trim();
  p.major = data.major.trim();
}

// Retain immutable history and logical IDs. Exclusion follows administrative edits so an invalid
// question cannot silently re-enter new practice through moving, reclassification or level changes.
export function batchUpdate(s: Space, paperId: string, keys: string[], targetId: string,
  splitName: string, topics: string[], replaceTopics: boolean, level: number): number {
  const from = paperOf(s, paperId);
  requireThat(!from.archived, '请恢复题库后再编辑。');
  const selected = new Set<string>(keys);
  const edits = currentQuestions(s, paperId).filter((q: Edition) => !selected.size || selected.has(q.key));
  requireThat(edits.length > 0 && (!keys.length || selected.size === edits.length), '题目已变动，请刷新后重新选择。');
  requireThat([0, 1, 2, 3].includes(level), '请检查难度。');
  const active = new Set<string>(current(s).topics.map((t: Topic) => t.id));
  if (replaceTopics) requireThat(topics.every((id: string) => active.has(id)), '知识点已变更。');
  const dest = splitName.trim() ? newPaper(s, splitName, from.chapter) : targetId ? paperOf(s, targetId) : from;
  if (splitName.trim()) classify(dest, catalogFields(from));
  const move = dest.id !== from.id;
  requireThat(!dest.archived && (!move || dest.keys.length + edits.length <= 500), '目标题库已归档或合并后超过 500 题。');
  const removed = new Set<string>();
  const excluded = new Set<string>(s.excluded);
  let changed = 0;
  const now = Date.now();
  edits.forEach((q: Edition) => {
    const next = copy(q);
    if (replaceTopics) next.topics = Array.from(new Set<string>(topics));
    if (level) next.level = level;
    if (!move && q.level === next.level && next.topics.join() === q.topics.join()) return;
    next.revision++;
    next.key = uid('rev');
    next.paper = dest.id;
    next.created = now;
    if (move) {
      removed.add(q.key);
      dest.keys.push(next.key);
    } else {
      from.keys[from.keys.indexOf(q.key)] = next.key;
    }
    s.questions.push(next);
    if (excluded.has(q.key)) s.excluded.push(next.key);
    changed++;
  });
  if (changed) {
    if (move) from.keys = from.keys.filter((key: string) => !removed.has(key));
    from.updated = now;
    dest.updated = now;
  }
  return changed;
}

// Suggestions use phrases in the local text only. The user can review the selected topics before saving.
export function suggestTopics(topics: Topic[], title: string, text: string): string[] {
  const head = normalized(title);
  const body = normalized(text);
  const hits = topics.filter((t: Topic) => {
    const term = normalized(t.title);
    if (t.skipped || term.length < 2) return false;
    return head.includes(term) || body.includes(term);
  });
  return hits.map((t: Topic) => t.id);
}

export function practiceSpace(title: string, chapter: string): Space {
  const t = newTopic(title.trim().slice(0, 100) || '基础练习', subjectTitle(chapter, title).slice(0, 80));
  return newSpace(newGoal('本地题库'), [t], '题库导入');
}

interface CatalogExport {
  sectionType: string;
  localCatalog?: CatalogFields;
}

export function importFields(raw: string, section: string): CatalogFields {
  const base = catalogFields();
  base.section = section;
  if (raw.trim().startsWith('{')) {
    const doc = JSON.parse(raw) as CatalogExport;
    const data = doc.localCatalog;
    if (data && typeof data.chapter === 'string' && typeof data.major === 'string' && typeof data.semester === 'string' &&
      data.chapter.length <= 160 && data.major.length <= 80 && data.semester.length <= 80 &&
      !/[\n\r]/.test(data.chapter + data.semester + data.major)) {
      base.chapter = data.chapter;
      base.semester = data.semester;
      base.major = data.major;
    }
  }
  return base;
}

export function exportLocal(s: Space, p: Paper, markdown: boolean, keys: string[]): string {
  let body = exportPaper(s, p, markdown, keys);
  if (!markdown) {
    const doc = JSON.parse(body) as CatalogExport;
    doc.sectionType = sectionOf(p);
    doc.localCatalog = catalogFields(p);
    body = JSON.stringify(doc, null, 2);
  }
  requireThat(bytesOf(body) <= 1048576, '将导出的文件超过 1 MiB，请在批量操作中选取部分题目分次导出。');
  return body;
}

// Reordering a choice keeps its answer with the same option, including multiple selections.
export function swapChoice(source: Question, index: number, to: number): Question {
  requireThat((source.type === 'single' || source.type === 'multiple') && index >= 0 && to >= 0 &&
    index < source.options.length && to < source.options.length, '选项位置不正确。');
  const next = copy(source);
  next.options[index] = source.options[to];
  next.options[to] = source.options[index];
  const a = String.fromCharCode(65 + index);
  const b = String.fromCharCode(65 + to);
  next.answer = source.answer.map((v: string) => v === a ? b : v === b ? a : v).sort();
  return next;
}

export function saveMinima(s: Space, topicId: string, minima: number[]): void {
  const active = activePlan(s);
  const source = current(s);
  if (!active || active.goalVersion !== source.id || s.state === '已归档') {
    throw new UserError('请先启用计划，再设置分项最低题量。');
  }
  const topics = copy(source.topics);
  const topic = topics.find((t: Topic) => t.id === topicId);
  if (!topic) throw new UserError('知识点已变更，请重新打开。');
  topic.minima = minima.slice();
  const next = version(source.goal, topics, '调整分项最低题量');
  // Copy the plan like restorePlan. Reusing task IDs keeps existing activity and sessions attached.
  const plan = copy(active);
  plan.goalVersion = next.id;
  plan.id = uid('plan');
  plan.reason = '更新「' + topic.title + '」题型与难度最低题量，日程不变';
  plan.created = Date.now();
  const state = s.state;
  activate(s, next, plan);
  s.state = state;
}

interface ReviewInput {
  task: string;
  type: string;
  stem: string;
  options: string[];
  answer?: string[];
  reference?: string;
  analysis?: string;
}

// Never serialize an Edition or Space into a prompt. In particular, omit image and source metadata,
// the generator's identity, the answer key in blind mode, logs and previous attempts.
export function reviewRequest(q: Question, includeSolution: boolean): RequestData {
  const input: ReviewInput = {task: 'independent-review', type: q.type, stem: q.stem, options: q.options.slice()};
  if (includeSolution) {
    input.answer = q.answer.slice();
    input.reference = q.reference || '';
    input.analysis = q.analysis;
  }
  return requestData('请先独立解题，再判断题干是否充分、选项是否互斥、题意是否含混。' +
    (includeSolution ? '对照附带答案和解析说明具体错误。' : '没有附标准答案。请给出独立答案与依据，供用户自行核对。') +
    '看不到题图，有信息缺失时说明无法核验的原因。仅返回简洁中文建议，不使用链接。', JSON.stringify(input), 1200);
}
