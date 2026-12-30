import { Chunk } from './Types';

// A disposable in-memory index over immutable chunks. Each posting list is a bitset of chunk positions.
// Hash collisions only add candidates. The original, case-folded strings are checked before any match is returned.
class Postings {
  private width: number;
  private buckets: number;
  private table: Uint32Array;
  private built: number = 0;

  constructor(count: number) {
    this.width = Math.ceil(count / 32);
    this.buckets = count <= 8192 ? 4096 : count <= 24576 ? 2048 : 1024;
    this.table = new Uint32Array(this.width * this.buckets);
  }

  private key(a: number, b: number): number {
    return (((a * 40503) ^ (b * 7919)) >>> 0) % this.buckets;
  }

  // Populate one block on demand, so a first search with a small limit can return early.
  private build(rows: Chunk[], word: number): void {
    const end = Math.min(rows.length, (word + 1) * 32);
    for (; this.built < end; this.built++) {
      const row = rows[this.built];
      const text = (row.section + ' ' + row.text).toLowerCase();
      const mask = 1 << (this.built & 31);
      const position = this.built >>> 5;
      for (let i = 0; i < text.length; i++) {
        const c = text.charCodeAt(i);
        this.table[this.key(c, 0) * this.width + position] |= mask;
        if (i) this.table[this.key(text.charCodeAt(i - 1), c) * this.width + position] |= mask;
      }
    }
  }

  search(rows: Chunk[], live: Set<string>, words: string[], limit: number): Chunk[] {
    const offsets: number[] = [];
    for (const word of words) {
      if (word.length === 1) offsets.push(this.key(word.charCodeAt(0), 0) * this.width);
      for (let j = 1; j < word.length && offsets.length < 24; j++) {
        offsets.push(this.key(word.charCodeAt(j - 1), word.charCodeAt(j)) * this.width);
      }
      if (offsets.length >= 24) break;
    }
    const result: Chunk[] = [];
    for (let i = 0; i < this.width; i++) {
      this.build(rows, i);
      let mask = -1;
      for (const offset of offsets) mask &= this.table[offset + i];
      while (mask) {
        const bit = 31 - Math.clz32(mask & -mask);
        mask &= mask - 1;
        const row = rows[32 * i + bit];
        if (!row || !live.has(row.source)) continue;
        const text = (row.section + ' ' + row.text).toLowerCase();
        if (words.every((word: string) => text.includes(word))) result.push(row);
        if (result.length >= limit) return result;
      }
    }
    return result;
  }
}

// Import, replacement and deletion create a fresh chunk array, so switching spaces cannot reuse stale positions.
const cache: WeakMap<Chunk[], Postings> = new WeakMap<Chunk[], Postings>();

export function textMatches(rows: Chunk[], live: Set<string>, words: string[], limit: number): Chunk[] {
  if (!rows.length || limit <= 0) return [];
  if (!words.length || rows.length < 32 || rows.length > 50000) {
    const result: Chunk[] = [];
    for (const c of rows) {
      if (!live.has(c.source)) continue;
      if (words.length) {
        const text = (c.section + ' ' + c.text).toLowerCase();
        if (!words.every((word: string) => text.includes(word))) continue;
      }
      result.push(c);
      if (result.length === limit) break;
    }
    return result;
  }
  let index = cache.get(rows);
  if (!index) {
    index = new Postings(rows.length);
    cache.set(rows, index);
  }
  return index.search(rows, live, words, limit);
}

interface Match {
  row: Chunk;
  score: number;
  position: number;
}

// Binary character bigram vectors. One ordered pair of UTF-16 code units
// per dimension, stored sparsely, without collisions or a model download.
// Ignore punctuation and spacing so reordered phrases can still be found.
function compactText(value: string): string {
  return value.toLowerCase().replace(/[\s，。、！？：；“”‘’（）《》·…,.!?;:'"()\-]/g, '');
}

function vector(value: string): Set<number> {
  const result = new Set<number>();
  for (let i = 1; i < value.length; i++) result.add(value.charCodeAt(i - 1) * 65536 + value.charCodeAt(i));
  return result;
}

// Local lexical similarity is optional. It never changes the exact-match
// index or sends text to a service. Exact hits are ranked before partial ones.
export function hybridMatches(rows: Chunk[], live: Set<string>, words: string[], limit: number): Chunk[] {
  if (limit <= 0 || !rows.length) return [];
  const query = new Set<number>();
  for (const w of words) vector(compactText(w)).forEach((pair: number) => { query.add(pair); });
  if (!query.size) return textMatches(rows, live, words, limit);
  const hits: Match[] = [];
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    if (!live.has(row.source)) continue;
    const text = (row.section + ' ' + row.text).toLowerCase();
    const literal = words.filter((w: string) => text.includes(w)).length;
    const terms = vector(compactText(text));
    let overlap = 0;
    query.forEach((pair: number) => { if (terms.has(pair)) overlap++; });
    if (!literal && overlap < Math.max(2, Math.ceil(query.size * 0.25))) continue;
    const cosine = overlap / Math.sqrt(Math.max(1, query.size * terms.size));
    const score = (literal === words.length ? 3 : 0) + literal / words.length + cosine;
    hits.push({row: row, score: score, position: i});
  }
  hits.sort((a: Match, b: Match) => b.score - a.score || a.position - b.position);
  return hits.slice(0, limit).map((hit: Match) => hit.row);
}

export interface PassageHit { chunk: Chunk; offset: number; score: number; }

export function headingOnly(c: Chunk): boolean {
  return !c.text.includes('\n') && (/^#{1,6}\s+/.test(c.text) || c.text.trim() === c.section.trim());
}

// When manually browsing the chapter list, keep enough leading context to show
// the matched words in the result and in the subsequent planning request.
export function manualPosition(c: Chunk, query: string): number {
  const words = query.trim().toLowerCase().split(/\s+/, 16).filter((word: string) => !!word);
  if (!words.length) return 0;
  const content = c.text.toLowerCase();
  let first = -1;
  let best = 0;
  for (const word of words) {
    const at = content.indexOf(word);
    if (at < 0) continue;
    const area = content.slice(Math.max(0, at - 24), at + 66);
    const score = words.filter((w: string) => area.includes(w)).length;
    if (score > best) { first = at; best = score; }
  }
  if (first < 66) return 0;
  let offset = Math.max(0, Math.min(c.text.length - 1, first - 24));
  if (offset && /[\uDC00-\uDFFF]/.test(c.text[offset])) offset--;
  return offset;
}

// A worksheet may repeat one word problem hundreds of times with new numbers.
// Use this key for ranking only. Never rewrite an excerpt, a formula, or a user's selection.
export function examplePattern(text: string): string {
  const clean = text.trim().replace(/[\s　]+/g, ' ');
  if (!/[?？]/.test(clean)) return clean;
  const parts = clean.split(/[0-9０-９]+/);
  if (parts.length < 3 || parts.join('').replace(/[^a-zA-Z\u3400-\u9fff]/g, '').length < 16) return clean;
  return parts.join('\u0000');
}

// Exam-stem queries are longer than most keyword searches. Rank individual windows by
// overlap, not by requiring every stem to occur verbatim in a single paragraph.
export function evidenceMatches(rows: Chunk[], live: Set<string>, words: string[], limit: number): PassageHit[] {
  const result: PassageHit[] = [];
  if (!words.length) return result;
  const query = new Set<number>();
  for (const word of words) {
    const clean = compactText(word);
    vector(clean).forEach((v: number) => { query.add(v); });
  }
  const phrase = words.join(' ');
  const mask = Math.min(5, Math.max(2, Math.ceil(query.size * 0.18)));
  for (const c of rows) {
    if (!live.has(c.source)) continue;
    let best = 0;
    let at = 0;
    const text = c.text.toLowerCase();
    const heading = c.section.toLowerCase();
    for (let offset = 0; offset < c.text.length; offset += 540) {
      const part = text.slice(offset, offset + 600);
      const exact = words.every((w: string) => part.includes(w));
      const section = !offset && words.every((w: string) => heading.includes(w));
      // "第 424 段" is a stronger match than "第 324 段，全班 424 人".
      const contiguous = exact && words.length > 1 && part.replace(/[\s　]+/g, ' ').includes(phrase);
      let score = contiguous ? 1 : exact ? 0.8 : section ? 0.38 : 0;
      if (!exact && query.size > 1) {
        const pairs = vector(compactText(part));
        let count = 0;
        pairs.forEach((v: number) => { if (query.has(v)) count++; });
        if (count >= mask || (count >= 2 && count >= pairs.size / 3)) {
          score = Math.max(score, 0.20 + 0.44 * count / Math.sqrt(query.size * pairs.size));
        }
      }
      if (score > best) { best = score; at = offset; }
    }
    if (best > 0) {
      if (at > 0 && /[\uDC00-\uDFFF]/.test(c.text[at])) at--;
      result.push({chunk: c, offset: at, score: best});
    }
  }
  result.sort((a: PassageHit, b: PassageHit) => b.score - a.score);
  if (result.length <= limit || limit < 2) return result.slice(0, limit);
  // Before truncation, keep room for a related explanation even if more than a page
  // of near-identical exercises outrank it. A literal first match always stays first.
  const patterns = new Set<string>();
  const primary: PassageHit[] = [];
  const other: PassageHit[] = [];
  for (const hit of result) {
    const key = examplePattern(hit.chunk.text.slice(hit.offset, hit.offset + 600));
    if (!patterns.has(key)) {
      primary.push(hit);
      patterns.add(key);
      if (primary.length === limit) break;
    } else if (other.length < limit) other.push(hit);
  }
  return primary.concat(other).slice(0, limit);
}
