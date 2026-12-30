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
