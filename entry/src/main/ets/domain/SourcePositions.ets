import { Topic, Chunk, Space, TextLink, Source, current } from './Types';

// Positions are UTF-16 offsets within immutable chunks. A topic can keep the original textbook and a later citation.
export function topicOffset(t: Topic | undefined, id: string): number {
  if (!t || !id) return 0;
  if (t.source === id) return t.sourceOffset || 0;
  const index = t.extraSources?.indexOf(id) ?? -1;
  return index < 0 ? 0 : t.extraOffsets?.[index] || 0;
}

export function setReferences(t: Topic, ids: string[], from?: Topic, chosen: string = '', offset: number = -1): void {
  const positions = ids.map((id: string) => {
    if (id === chosen && offset >= 0) return offset;
    if (t.source === id || t.extraSources?.includes(id)) return topicOffset(t, id);
    return topicOffset(from, id);
  });
  t.source = ids[0] || '';
  if (t.sourceOffset || positions[0]) t.sourceOffset = positions[0] || 0;
  t.extraSources = ids.slice(1);
  if (t.extraOffsets || positions.slice(1).some((n: number) => n > 0)) t.extraOffsets = positions.slice(1);
}

// Only offer live excerpts already attached to this topic. Other sources require an explicit search.
export function supportingChoices(s: Space, topic: string, primary: string, chosen?: TextLink): TextLink[] {
  const t = current(s).topics.find((item: Topic) => item.id === topic);
  const rows: TextLink[] = [];
  if (!primary) return rows;
  if (chosen && chosen.id !== primary) rows.push(chosen);
  if (!t) return rows;
  const ids = [t.source].concat(t.extraSources || []).filter((id: string) =>
    !!id && id !== primary && id !== chosen?.id);
  if (!ids.length) return rows;
  const enabled = new Set<string>(s.sources.filter((f: Source) => !f.archived).map((f: Source) => f.id));
  const wanted = new Set<string>(ids);
  const active = new Set<string>();
  for (const c of s.chunks) {
    if (wanted.has(c.id) && enabled.has(c.source) && c.text.trim()) active.add(c.id);
  }
  for (const id of ids) {
    if (active.has(id)) rows.push({id: id, offset: topicOffset(t, id)});
  }
  return rows;
}
