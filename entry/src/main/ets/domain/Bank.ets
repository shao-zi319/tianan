import { Question, StemImage } from '../model/Quiz';
import { Draft, parsePaper, paperIssue } from '../model/PaperImport';
import { questionIssue, questionName } from '../model/Validation';
import { current, Chunk, TextLink, Edition, Paper, Space, Topic, TYPES, ORIGINS } from './Types';
import { UserError, bytesOf, requireThat, uid, unique, copy, normalized } from './Common';
import { recognizedForm, writtenLabel, writtenRule } from './ExtendedQuestion';
import { resolveIds, topicAliases } from './TopicMap';

export interface ImportCheck {
  draft: Draft;
  accepted: Question[];
  repeated: number[];
  conflicts: number[];
  similar: number[];
}

export interface QuestionInfo {
  support?: TextLink;
  sourceOffset?: number;
  example?: string;
  topics: string[];
  level: number;
  origin: string;
  citation: string;
  verified: boolean;
  model: string;
}

export function info(topic: string = '', origin: string = '自主编写'): QuestionInfo {
  return { topics: topic ? [topic] : [], level: 1, origin: origin, citation: '', verified: true, model: '' };
}

export function paperOf(s: Space, id: string): Paper {
  const result = s.papers.find((p: Paper) => p.id === id);
  if (!result) throw new UserError('找不到这套题库。');
  return result;
}

export function editionOf(s: Space, key: string): Edition {
  const result = s.questions.find((q: Edition) => q.key === key);
  if (!result) throw new UserError('未找到题目版本，请检查数据。');
  return result;
}

export function currentQuestions(s: Space, paper: string = '', includeArchived: boolean = false): Edition[] {
  const catalog = new Map<string, Edition>();
  s.questions.forEach((q: Edition) => catalog.set(q.key, q));
  const items: Edition[] = [];
  for (const p of s.papers) {
    if ((!includeArchived && p.archived) || (paper && p.id !== paper)) continue;
    p.keys.forEach((key: string) => {
      const q = catalog.get(key);
      if (q) items.push(q);
    });
  }
  return items;
}

export function available(s: Space, paper: string = ''): Edition[] {
  const excluded = new Set<string>(s.excluded);
  return currentQuestions(s, paper).filter((q: Edition) => q.verified && !excluded.has(q.key));
}

export function identity(q: Question): string {
  const images = (q.stemImages || []).map((img: StemImage) => img.sha256);
  const parts = [q.type, normalized(q.stem)].concat(q.options.map((a: string) => normalized(a))).concat(images);
  return JSON.stringify(parts);
}

function answerId(q: Question): string {
  const w = q.written;
  return q.answer.slice().sort().join('') + '|' + normalized(q.reference || '') +
    (w ? JSON.stringify([w.form, w.unit, w.tolerance, w.digits]) : '');
}

export function questionMeta(q: Edition): QuestionInfo {
  const meta: QuestionInfo = { topics: q.topics.slice(), level: q.level, origin: q.origin, citation: q.citation,
    verified: q.verified, model: q.model };
  if (q.sourceOffset) meta.sourceOffset = q.sourceOffset;
  if (q.support) meta.support = copy(q.support);
  if (q.example) meta.example = q.example;
  return meta;
}

export function newPaper(s: Space, name: string, chapter: string = ''): Paper {
  const title = name.trim();
  requireThat(title.length > 0 && title.length <= 160 && !/[\r\n]/.test(title), '请输入 1 至 160 字的单行题库名称。');
  requireThat(chapter.length <= 160, '章节名过长。');
  const now = Date.now();
  const paper: Paper = { id: uid('paper'), name: title, chapter: chapter.trim(), keys: [], created: now,
    updated: now, archived: false };
  s.papers.unshift(paper);
  return paper;
}

function append(s: Space, paper: Paper, q: Question, metadata: QuestionInfo, old?: Edition): Edition {
  const issue = questionIssue(q);
  if (issue) throw new UserError(issue);
  requireThat(TYPES.includes(q.type) && metadata.level >= 1 && metadata.level <= 3 &&
    ORIGINS.includes(metadata.origin), '请检查题型、难度与题目来源。');
  if (old) requireThat(paper.keys.includes(old.key), '题目已被更新，请重新打开。');
  else requireThat(paper.keys.length < 500, '每套题库最多 500 道题，请新建另一套。');
  const edition: Edition = {
    id: old ? old.id : uid('q'), key: uid('rev'), revision: old ? old.revision + 1 : 1,
    paper: paper.id, externalId: old ? old.externalId : q.id, type: q.type, stem: q.stem.trim(),
    options: q.options.slice(), answer: q.answer.slice(), reference: q.reference || '',
    analysis: q.analysis, answerSource: q.answerSource || 'source_reference', stemImages: copy(q.stemImages || []),
    topics: unique(metadata.topics), level: metadata.level, origin: metadata.origin, citation: metadata.citation,
    model: metadata.model, verified: metadata.verified, created: Date.now()
  };
  if (q.written) edition.written = copy(q.written);
  if (metadata.citation && metadata.sourceOffset) edition.sourceOffset = metadata.sourceOffset;
  if (metadata.support && metadata.citation) {
    const ref = metadata.support;
    requireThat(ref.id !== metadata.citation && s.chunks.some((c: Chunk) => c.id === ref.id &&
      Number.isInteger(ref.offset) && ref.offset >= 0 && !!c.text.slice(ref.offset).trim()), '补充依据已失效，请核对引用。');
    edition.support = copy(ref);
  }
  if (metadata.example) edition.example = metadata.example;
  if (old) paper.keys[paper.keys.indexOf(old.key)] = edition.key;
  else paper.keys.push(edition.key);
  s.questions.push(edition);
  paper.updated = edition.created;
  return edition;
}

export function saveQuestion(s: Space, paper: Paper, q: Question, metadata: QuestionInfo, previous: string = ''): Edition {
  const match = identity(q);
  const duplicate = currentQuestions(s).find((item: Edition) => item.key !== previous && identity(item) === match);
  if (duplicate) throw new UserError('已有相同题目，位于「' + paperOf(s, duplicate.paper).name + '」，请在原题上编辑。');
  return append(s, paper, q, metadata, previous ? editionOf(s, previous) : undefined);
}

export function removeQuestion(s: Space, key: string): void {
  const q = editionOf(s, key);
  const p = paperOf(s, q.paper);
  p.keys = p.keys.filter((k: string) => k !== key);
  p.updated = Date.now();
}

export function assignTopics(s: Space, paper: string, ids: string[], chosen: string[] = []): void {
  const p = paperOf(s, paper);
  const targets = new Set<string>(chosen);
  currentQuestions(s, p.id).forEach((q: Edition) => {
    if (targets.size && !targets.has(q.key)) return;
    const meta = questionMeta(q);
    if (meta.topics.join() === ids.join()) return;
    meta.topics = ids;
    append(s, p, q, meta, q);
  });
}

// Parse quoted CSV, including escaped quotes, commas and line breaks inside fields.
function csvRows(input: string): string[][] {
  const rows: string[][] = [];
  let fields: string[] = [];
  let value = '';
  let quoted = false;
  let ended = false;
  const text = input.replace(/\r\n?/g, '\n') + '\n';
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) {
      if (c !== '"') value += c;
      else if (text[i + 1] === '"') { value += '"'; i++; }
      else { quoted = false; ended = true; }
    } else if (c === ',' || c === '\n') {
      fields.push(value.trim());
      requireThat(fields.length <= 40, 'CSV 列数过多。');
      value = '';
      ended = false;
      if (c === '\n') {
        if (fields.some((v: string) => !!v)) rows.push(fields);
        fields = [];
        requireThat(rows.length <= 501, '每套最多 500 题。');
      }
    } else if (c === '"' && !value && !ended) quoted = true;
    else {
      if (ended && c !== ' ') throw new UserError('CSV 引号后应为逗号或换行。');
      value += c;
    }
  }
  requireThat(!quoted && rows.length > 1, '请检查 CSV 引号、表头和数据行。');
  return rows;
}

function csvDraft(input: string, filename: string): Draft {
  const rows = csvRows(input);
  const header = rows[0].map((s: string) => s.toLowerCase());
  requireThat(new Set<string>(header).size === header.length, 'CSV 表头不能有重复列。');
  const result: Question[] = [];
  for (let i = 1; i < rows.length; i++) {
    const row = rows[i];
    const get = (name: string, cn: string = ''): string => {
      const index = header.indexOf(name);
      return row[index < 0 && cn ? header.indexOf(cn) : index] || '';
    };
    const label = get('type', '题型').replace(/题$/, '');
    const form = recognizedForm(label);
    const type = form ? 'short' : TYPES.find((v: string) => v === label || questionName(v) === label) || '';
    requireThat(!!type, 'CSV 第 ' + (i + 1) + ' 行题型不正确。');
    const options: string[] = [];
    for (let j = 0; j < 26; j++) {
      const opt = get(String.fromCharCode(97 + j), '选项' + String.fromCharCode(97 + j));
      if (!opt) continue;
      requireThat(options.length === j, 'CSV 第 ' + (i + 1) + ' 行选择项必须从 A 开始连续填写。');
      options.push(opt);
    }
    let answer = get('answer', '答案');
    if (type === 'judge' && !options.length) {
      options.push('正确', '错误');
      if (['对', '正确', 'T', '√'].includes(answer)) answer = 'A';
      if (['错', '错误', 'F', '×'].includes(answer)) answer = 'B';
    }
    const written = type === 'fill' || type === 'short';
    const question: Question = { id: get('id') || 'q' + i, stem: get('stem', '题干'), type: type, options: options,
      answer: written ? [] : answer.replace(/[,，、;；\s]/g, '').toUpperCase().split(''),
      reference: written ? get('reference', '参考答案') || answer : '', analysis: get('analysis', '解析') };
    if (form) {
      const rule = writtenRule(form);
      rule.unit = get('unit', '单位');
      rule.tolerance = get('tolerance', '绝对容差') || get('容差');
      rule.digits = Number(get('digits', '有效数字') || 0);
      question.written = rule;
    }
    const origin = get('origin', '来源');
    if (['AI 原创', 'AI 变式'].includes(origin)) question.aiOrigin = origin;
    result.push(question);
  }
  const draft: Draft = { title: filename.replace(/\.csv$/i, '') || '导入的练习', desc: '', sectionType: 'other', questions: result };
  return parsePaper(JSON.stringify(draft));
}

export function decodePaper(raw: string, filename: string = ''): Draft {
  requireThat(bytesOf(raw) <= 1048576, '题库文件超过 1 MiB，请拆分后导入。');
  const data = raw.trim().replace(/^\x60{3}(?:json|markdown|md|csv)?[ \t]*\r?\n([\s\S]*)\n\x60{3}$/i, '$1').trim();
  if (/^(?:type|id|题型|题干|stem),/i.test(data) || /\.csv$/i.test(filename)) return csvDraft(data, filename);
  return parsePaper(data);
}

export function checkImport(s: Space, draft: Draft): ImportCheck {
  const problem = paperIssue(draft);
  if (problem) throw new UserError(problem);
  const scan: ImportCheck = { draft: draft, accepted: [], repeated: [], conflicts: [], similar: [] };
  const known = new Map<string, string>();
  const stems = new Set<string>();
  currentQuestions(s).forEach((q: Edition) => {
    known.set(identity(q), answerId(q));
    stems.add(normalized(q.stem));
  });
  draft.questions.forEach((q: Question, i: number) => {
    const id = identity(q);
    const match = known.get(id);
    if (match !== undefined) {
      if (match === answerId(q)) scan.repeated.push(i + 1);
      else scan.conflicts.push(i + 1);
      return;
    }
    if (stems.has(normalized(q.stem))) scan.similar.push(i + 1);
    stems.add(normalized(q.stem));
    known.set(id, answerId(q));
    scan.accepted.push(q);
  });
  return scan;
}

export function importPaper(s: Space, draft: Draft, metadata: QuestionInfo, chapter: string = ''): Paper {
  const scan = checkImport(s, draft);
  requireThat(scan.accepted.length > 0, '没有新的题目，原题和历史分数均未改动。');
  const p = newPaper(s, draft.title, chapter);
  scan.accepted.forEach((q: Question) => {
    if (q.aiOrigin === 'AI 原创' || q.aiOrigin === 'AI 变式') {
      const generated = copy(metadata);
      generated.origin = q.aiOrigin;
      generated.verified = false;
      append(s, p, q, generated);
    } else append(s, p, q, metadata);
  });
  return p;
}

export function exportPaper(s: Space, paper: Paper, markdown: boolean, filter: string[] = []): string {
  const selected = new Set<string>(filter);
  const questions = currentQuestions(s, paper.id, true).filter((q: Edition) =>
    (!selected.size || selected.has(q.key)) && q.verified && !s.excluded.includes(q.key));
  requireThat(questions.length > 0, '没有可导出的已核验题目。');
  if (questions.some((q: Edition) => !!q.stemImages?.length)) throw new UserError('包含题图，请导出完整的空间备份，以保留图片。');
  if (!markdown) {
    const result: Draft = { title: paper.name, desc: paper.chapter, sectionType: 'other',
      questions: questions.map((q: Edition): Question => {
        return { id: q.id, stem: q.stem, options: q.options, answer: q.answer, type: q.type,
          analysis: q.analysis, reference: q.reference, answerSource: q.answerSource, written: q.written,
          aiOrigin: q.origin.startsWith('AI ') ? q.origin : undefined };
      }) };
    return JSON.stringify(result, null, 2);
  }
  let text = '# ' + paper.name + '\n';
  questions.forEach((q: Edition, i: number) => {
    text += '\n### ' + (i + 1) + '. [' + writtenLabel(q) + '题]\n**题干**：' + q.stem + '\n';
    if (q.type === 'judge') {
      requireThat(q.options.join('|') === '正确|错误', '自定义判断选项请用 JSON 格式导出。');
      text += '**答案**：' + (q.answer[0] === 'A' ? '正确' : '错误') + '\n';
    } else {
      q.options.forEach((value: string, j: number) => { text += '- ' + String.fromCharCode(65 + j) + '. ' + value + '\n'; });
      text += '**答案**：' + (q.reference && !q.answer.length ? q.reference : q.answer.join('、')) + '\n';
    }
    if (q.analysis) text += '**解析**：' + q.analysis + '\n';
    if (q.written?.unit) text += '**单位**：' + q.written.unit + '\n';
    if (q.written?.tolerance) text += '**绝对容差**：' + q.written.tolerance + '\n';
    if (q.written?.digits) text += '**有效数字**：' + q.written.digits + '\n';
    const source = [q.origin.startsWith('AI ') ? q.origin : '', q.answerSource === 'student_reference' ? '学生作答' : '']
      .filter((v: string) => !!v).join(' · ');
    if (source) text += '**来源**：' + source + '\n';
  });
  return text;
}

export interface Coverage {
  topic: Topic;
  ready: number;
  pending: number;
  gap: number;
  byLevel: number[];
  byType: number[];
  cells: number[];
  sources: number;
}

export function coverage(s: Space): Coverage[] {
  const aliases = topicAliases(current(s).topics);
  const excluded = new Set<string>(s.excluded);
  const rows = new Map<string, Coverage>();
  const sources = new Map<string, Set<string>>();
  for (const t of current(s).topics) {
    const row: Coverage = { topic: t, ready: 0, pending: 0, gap: t.target, byLevel: [0, 0, 0],
      byType: TYPES.map(() => 0), cells: new Array<number>(TYPES.length * 3).fill(0), sources: 0 };
    rows.set(t.id, row);
    sources.set(t.id, new Set<string>((t.source ? [t.source] : []).concat(t.extraSources || [])));
  }
  for (const q of currentQuestions(s)) {
    const ready = q.verified && !excluded.has(q.key);
    const type = TYPES.indexOf(q.type);
    for (const id of resolveIds(q.topics, aliases)) {
      const row = rows.get(id);
      if (!row) continue;
      if (q.citation) sources.get(id)?.add(q.citation);
      if (q.support) sources.get(id)?.add(q.support.id);
      if (ready) {
        row.ready++;
        row.byLevel[q.level - 1]++;
        row.byType[type]++;
        row.cells[type * 3 + q.level - 1]++;
      } else row.pending++;
    }
  }
  rows.forEach((row: Coverage, id: string) => {
    const minimumGap = (row.topic.minima || []).reduce((n: number, minimum: number, i: number) =>
      n + Math.max(0, minimum - row.cells[i]), 0);
    row.gap = Math.max(minimumGap, row.topic.target - row.ready);
    row.sources = sources.get(id)?.size || 0;
  });
  return Array.from(rows.values());
}
