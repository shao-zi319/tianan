import { Source, Chunk, Space, Note, Topic, current, Edition, ChatTurn, GoalVersion, Job, Batch } from './Types';
import { normalized, uid, requireThat, UserError, brief, unique, dateKey, plusDays } from './Common';
import { textMatches } from './TextIndex';
import { nextCard } from './Practice';

export interface SourceDraft {
  source: Source;
  chunks: Chunk[];
}

export function sourceOf(s: Space, id: string): Source {
  const result = s.sources.find((source: Source) => source.id === id);
  if (!result) throw new UserError('找不到资料，请检查本地备份。');
  return result;
}

export function chunkOf(s: Space, id: string): Chunk | undefined {
  return s.chunks.find((c: Chunk) => c.id === id);
}

export function cite(s: Space, id: string): string {
  if (!id) return '未关联资料';
  const c = chunkOf(s, id);
  if (!c) return '引用已失效';
  const src = s.sources.find((source: Source) => source.id === c.source);
  if (!src) return '原资料已移除';
  return src.name + ' · v' + src.version + ' · ' + (src.kind === 'pdf' ? '第 ' + c.page + ' 页' : '第 ' + c.page + ' 段') +
    (src.archived ? '（历史版本）' : '');
}

export function references(s: Space, source: string): number {
  const ids = new Set<string>(s.chunks.filter((c: Chunk) => c.source === source).map((c: Chunk) => c.id));
  return s.versions.reduce((n: number, v: GoalVersion) => n + v.topics.filter((t: Topic) => ids.has(t.source)).length, 0) +
    s.jobs.reduce((n: number, j: Job) => n + j.batches.filter((b: Batch) => ids.has(b.citation)).length, 0) +
    s.questions.filter((q: Edition) => ids.has(q.citation)).length +
    s.notes.filter((n: Note) => ids.has(n.citation)).length + s.chats.filter((c: ChatTurn) => ids.has(c.citation)).length;
}

export function deleteSource(s: Space, source: string): void {
  requireThat(references(s, source) === 0, '历史版本或学习记录仍需引用此资料，请改为归档。');
  s.chunks = s.chunks.filter((c: Chunk) => c.source !== source);
  s.sources = s.sources.filter((src: Source) => src.id !== source);
}

// Prefer complete paragraphs. Long prose is split at punctuation; code, tables and display math stay intact.
function passages(value: string): string[] {
  const lines = value.replace(/\r\n?/g, '\n').split('\n');
  const out: string[] = [];
  let paragraph: string[] = [];
  let code = false;
  let math = false;
  const flush = (): void => {
    const text = paragraph.join('\n').trim();
    paragraph = [];
    if (!text) return;
    if (text.length <= 2400 || /\$\$|\x60{3}|^\|/m.test(text)) {
      out.push(text);
      return;
    }
    const pieces = text.split(/([。！？；]|\.\s+|\n)/);
    let part = '';
    for (let i = 0; i < pieces.length; i += 2) {
      const sentence = pieces[i] + (pieces[i + 1] || '');
      if (part.length > 1400 && part.length + sentence.length > 2400) {
        out.push(part.trim());
        part = '';
      }
      part += sentence;
    }
    if (part.trim()) out.push(part.trim());
  };
  for (const line of lines) {
    if (!math && /^\s*\x60{3}/.test(line)) code = !code;
    if (!code && (line.match(/\$\$/g) || []).length % 2 === 1) math = !math;
    if (!code && !math && (!line.trim() || /^#{1,6}\s+/.test(line))) flush();
    if (line.trim() || code || math) paragraph.push(line);
  }
  flush();
  return out;
}

export const CATEGORIES: string[] = ['教材', '考试大纲', '课件', '个人笔记', '题库', 'AI 补充', '其他'];

export function sourceName(name: string, kind: string): string {
  const clean = name.trim().replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_');
  const ext = '.' + kind;
  const base = (clean.toLowerCase().endsWith(ext) ? clean.slice(0, -ext.length) : clean).trim();
  return (base || '学习资料').slice(0, 160 - ext.length) + ext;
}

export function changeSourceLabel(s: Space, id: string, name: string, tag: string): void {
  const file = sourceOf(s, id);
  requireThat(!!name.trim() && CATEGORIES.includes(tag), '请填写资料名称并选择分类。');
  file.name = sourceName(name, file.kind);
  file.tag = tag;
}

export function archiveSource(s: Space, id: string, archive: boolean): void {
  const file = sourceOf(s, id);
  if (!archive) requireThat(!s.sources.some((f: Source) => f.id !== id && f.digest === file.digest && !f.archived),
    '资料库中已有内容相同的文件，请先归档重复项。');
  file.archived = archive;
}

export function analyzeSource(name: string, kind: string, digest: string, size: number, pages: string[]): SourceDraft {
  const source: Source = { id: uid('source'), name: sourceName(name, kind), kind: kind, digest: digest,
    size: size, version: 1, created: Date.now(), tag: '教材', archived: false, warnings: [] };
  const chunks: Chunk[] = [];
  let section = '';
  let total = 0;
  pages.forEach((text: string, i: number) => {
    if (!text.trim() || /[\0\uFFFD]/.test(text)) {
      source.warnings.push('第 ' + (i + 1) + ' 页' + (text.trim() ? '有乱码' : '无可提取文字，可能是扫描页'));
      return;
    }
    total += text.length;
    requireThat(total <= 1500000, '提取结果超过 150 万字，请分章导入。');
    for (const part of passages(text)) {
      if (/^#{1,6}\s+|^第.{1,18}[章课节]/.test(part)) section = brief(part.split('\n')[0].replace(/^#+\s*/, ''), 100);
      if (part.length > 32000) throw new UserError('单段文本过长，请用空行分隔段落。');
      chunks.push({ id: uid('chunk'), source: source.id,
        page: kind === 'pdf' ? i + 1 : chunks.length + 1, section: section, text: part });
      requireThat(chunks.length <= 5000, '分段数量超过 5000，请分章导入。');
    }
  });
  if (!chunks.length && kind !== 'pdf') throw new UserError('没有可用文字，请检查编码和文件内容。');
  return { source: source, chunks: chunks };
}

export function addSource(s: Space, draft: SourceDraft, replace: string = ''): void {
  const source = draft.source;
  requireThat(!!source.name.trim() && source.name.length <= 160, '请填写资料名称。');
  requireThat(!s.sources.some((item: Source) => item.digest === source.digest && !item.archived),
    '当前空间已有相同文件，已按内容指纹跳过。');
  if (replace) {
    const previous = sourceOf(s, replace);
    previous.archived = true;
    source.version = previous.version + 1;
  }
  s.sources.push(source);
  s.chunks = s.chunks.concat(draft.chunks);
}

export function searchChunks(s: Space, query: string, source: string = '', limit: number = 50): Chunk[] {
  const live = new Set<string>(s.sources.filter((f: Source) => source ? f.id === source : !f.archived).map((f: Source) => f.id));
  const words = unique(normalized(query).split(' ').filter((w: string) => !!w));
  return textMatches(s.chunks, live, words, limit);
}

export function saveNote(s: Space, note: Note): void {
  requireThat(!!note.title.trim() && !!note.body.trim(), '请填写标题与内容。');
  requireThat(note.title.length <= 160 && note.body.length <= 32000, '标题最多 160 字，正文最多 32000 字。');
  note.changed = Date.now();
  const i = s.notes.findIndex((n: Note) => n.id === note.id);
  if (i >= 0) s.notes[i] = note;
  else s.notes.unshift(note);
}

export function recordCard(s: Space, id: string, remembered: boolean, date: string = dateKey()): void {
  const note = s.notes.find((n: Note) => n.id === id);
  if (!note || !note.card || note.due > date) return;
  reviewCard(note, remembered, date);
  s.activity.push({ id: uid('activity'), task: '', topic: note.topic, kind: '卡片复习', date: date,
    minutes: 1, detail: id + (remembered ? ' · 记住了' : ' · 再次复习') });
}

export function reviewCard(note: Note, remembered: boolean, date: string = dateKey()): void {
  note.interval = nextCard(note.interval, remembered);
  note.due = plusDays(date, Math.max(1, note.interval));
  note.changed = Date.now();
}
