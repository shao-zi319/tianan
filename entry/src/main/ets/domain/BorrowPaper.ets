import { current, Edition, Topic, Paper, Source, Chunk, Space } from './Types';
import { available, identity, currentQuestions, paperOf, newPaper, questionMeta, saveQuestion } from './Bank';
import { normalized, copy, requireThat, uid } from './Common';

export interface BorrowPreview {
  paper: Paper;
  rows: Edition[];
  originals: Source[];
  skipped: number;
  repeated: number;
  suggested: string[];
}

// Only the selected, usable paper and the exact references it needs may cross the space boundary.
export function borrowPreview(from: Space, into: Space, id: string): BorrowPreview {
  requireThat(from.id !== into.id, '请从另一空间选择题库。');
  const paper = paperOf(from, id);
  const known = new Set<string>(currentQuestions(into).map((q: Edition) => identity(q)));
  const all = available(from, id);
  const fresh = all.filter((q: Edition) => !known.has(identity(q)));
  const references = new Set<string>(fresh.map((q: Edition) => q.citation));
  for (const q of fresh) if (q.support) references.add(q.support.id);
  const sources = new Set<string>(from.chunks.filter((c: Chunk) => references.has(c.id)).map((c: Chunk) => c.source));
  const search = normalized(paper.name + paper.chapter);
  const suggested = current(into).topics.filter((t: Topic) => !t.skipped && t.title.length > 1 &&
    search.includes(normalized(t.title))).map((t: Topic) => t.id);
  return {paper: paper, rows: fresh, originals: from.sources.filter((f: Source) => sources.has(f.id)),
    skipped: paper.keys.length - all.length, repeated: all.length - fresh.length, suggested: suggested};
}

function transferReferences(from: Space, into: Space, sources: Source[]): Map<string, string> {
  const links = new Map<string, string>();
  for (const f of sources) {
    const list = from.chunks.filter((c: Chunk) => c.source === f.id);
    // A corrected page may have the original file's digest. Compare its text and location before reusing a reference.
    const exists = into.sources.find((v: Source) => v.digest === f.digest && v.version === f.version &&
      v.name === f.name && v.archived === f.archived);
    if (exists) {
      const rows = into.chunks.filter((v: Chunk) => v.source === exists.id);
      if (list.length === rows.length && list.every((c: Chunk, i: number) => rows[i].page === c.page &&
        rows[i].section === c.section && rows[i].text === c.text)) {
        list.forEach((c: Chunk, i: number) => links.set(c.id, rows[i].id));
        continue;
      }
    }
    requireThat(into.chunks.length + list.length <= 50000, '资料片段过多。请取消附带原件或拆分后再引入。');
    const saved = copy(f);
    saved.id = uid('source');
    if (into.sources.some((v: Source) => v.digest === f.digest && !v.archived)) saved.archived = true;
    into.sources.push(saved);
    for (const c of list) {
      const row = copy(c);
      row.id = uid('chunk');
      row.source = saved.id;
      links.set(c.id, row.id);
      into.chunks.push(row);
    }
  }
  return links;
}

export function borrowPaper(from: Space, into: Space, id: string, topics: string[], withSources: boolean): Paper {
  const preview = borrowPreview(from, into, id);
  requireThat(preview.rows.length > 0, '没有可以新增的题目。');
  requireThat(topics.every((key: string) => current(into).topics.some((t: Topic) => t.id === key)), '知识点已变化，请重新选择。');
  const source = preview.paper;
  const links = transferReferences(from, into, withSources ? preview.originals : []);
  const paper = newPaper(into, source.name, source.chapter);
  if (source.semester) paper.semester = source.semester;
  if (source.major) paper.major = source.major;
  if (source.section) paper.section = source.section;
  for (const q of preview.rows) {
    const metadata = questionMeta(q);
    metadata.topics = topics;
    metadata.citation = links.get(q.citation) || '';
    if (q.support) {
      const linked = links.get(q.support.id);
      metadata.support = linked && linked !== metadata.citation ? {id: linked, offset: q.support.offset} : undefined;
    }
    metadata.example = ''; // The source's local revision key has no meaning in the destination.
    if (q.origin.startsWith('AI')) metadata.verified = false;
    const saved = saveQuestion(into, paper, q, metadata);
    saved.externalId = q.externalId || q.id;
  }
  return paper;
}
