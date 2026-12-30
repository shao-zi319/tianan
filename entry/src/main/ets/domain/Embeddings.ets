import { bytesOf, requireThat, UserError, normalized, unique } from './Common';
import { ModelProfile, vectorLimit } from './Model';
import { SearchReference, SourcePick, JobForm } from './AIForms';
import { Space, Chunk, Source } from './Types';
import { evidenceMatches, PassageHit, headingOnly, examplePattern } from './TextIndex';

// Keep the index outside learning data. It can always be regenerated from the authorised versions.
// Offsets are UTF-16 positions into immutable chunks. A long paragraph has multiple independent windows.
export interface VectorPiece { id: string; source: string; offset: number; text: string; }
export interface VectorBatch { pieces: VectorPiece[]; tokens: number; }
export interface VectorPlan { total: number; ready: number; count: number; tokens: number; batches: VectorBatch[]; }
export interface VectorState { dimension: number; model: string; ready: Set<string>; }
export interface VectorAnswer { values: number[][]; model: string; input: number; }
export interface SemanticHit { chunk: Chunk; offset: number; lexical: boolean; similarity: number; }
interface WireInput { model: string; input: string[] | string; }
interface WirePoint { index: number; embedding: number[]; }
interface UsageInfo { prompt_tokens?: number; total_tokens?: number; }
interface WireOutput { data?: WirePoint[]; usage?: UsageInfo; model?: string; error?: Object; }
interface Scored { hit: SemanticHit; score: number; }
const WIDTH: number = 600;
const MAX_INPUTS: number = 8;
const DIMENSIONS: number = 8192;
const HEX: string = '0123456789abcdef';

export function blankIndex(): VectorState {
  return { dimension: 0, model: '', ready: new Set<string>() };
}

export function pieceKey(id: string, offset: number): string {
  return id + ':' + offset;
}

export function vectorTokens(text: string): number {
  return 4 + Math.ceil(bytesOf(text) / 2);
}

export function vectorScope(s: Space, source: string): Set<string> {
  return new Set<string>(s.sources.filter((f: Source) => !f.archived && (!source || f.id === source))
    .map((f: Source) => f.id));
}

function nextOffset(text: string, offset: number): number {
  const end = Math.min(text.length, offset + WIDTH);
  return end < text.length && /[\uD800-\uDBFF]/.test(text[end - 1]) ? end - 1 : end;
}

export function vectorPlan(s: Space, source: string, state: VectorState, context: number, calls: number,
  batchSize: number = MAX_INPUTS): VectorPlan {
  requireThat(Number.isInteger(batchSize) && batchSize >= 1 && batchSize <= MAX_INPUTS, '每批只能处理 1 至 8 段。');
  const live = vectorScope(s, source);
  const plan: VectorPlan = { total: 0, ready: 0, count: 0, tokens: 0, batches: [] };
  const cap = Math.max(0, Math.min(10, Math.floor(calls)));
  let batch: VectorBatch = { pieces: [], tokens: 0 };
  for (const c of s.chunks) {
    if (!live.has(c.source)) continue;
    let start = 0;
    while (start < c.text.length) {
      const offset = start;
      start = nextOffset(c.text, offset);
      const text = c.text.slice(offset, start);
      if (!text.trim()) continue;
      plan.total++;
      if (state.ready.has(pieceKey(c.id, offset))) { plan.ready++; continue; }
      if (plan.batches.length >= cap) continue;
      const n = vectorTokens(text);
      requireThat(n <= context, '片段超过向量模型的输入上限。');
      if (batch.pieces.length && batch.tokens + n > context) {
        plan.batches.push(batch);
        if (plan.batches.length >= cap) continue;
        batch = { pieces: [], tokens: 0 };
      }
      batch.pieces.push({ id: c.id, source: c.source, offset: offset, text: text });
      batch.tokens += n;
      plan.tokens += n;
      plan.count++;
      if (batch.pieces.length >= batchSize) {
        plan.batches.push(batch);
        batch = { pieces: [], tokens: 0 };
      }
    }
  }
  if (batch.pieces.length && plan.batches.length < cap) plan.batches.push(batch);
  return plan;
}

export function vectorBody(p: ModelProfile, input: string[]): string {
  requireThat(!!p.embedding && p.endpoint.endsWith('/embeddings'), '请选用单独的向量连接。');
  requireThat(input.length > 0 && input.length <= vectorLimit(p), '向量输入数量超过此连接的单批上限，请重新预览。');
  requireThat(input.every((text: string) =>
    !!text.trim() && text.length <= WIDTH && !/[\0\uFFFD]/.test(text)), '向量输入应为有效文字，每段最多 600 字。');
  requireThat(input.reduce((n: number, text: string) => n + vectorTokens(text), 0) <= p.context, '预计超过向量模型输入上限。');
  const body: WireInput = { model: p.model, input: p.vectorBatch === 0 ? input[0] : input };
  return JSON.stringify(body);
}

function maximum(values: number[]): number {
  requireThat(Array.isArray(values) && values.length > 0 && values.length <= DIMENSIONS, '向量维度无效，仅支持 1 至 8192 维。');
  let high = 0;
  for (const n of values) {
    requireThat(Number.isFinite(n), '向量中含有无效数值。');
    high = Math.max(high, Math.abs(n));
  }
  requireThat(high > 0, '模型返回了零向量，无法计算相似度。');
  return high;
}

// Some compatible servers return the points out of order. Never assign by array position.
export function decodeVectors(raw: string, length: number, token: string = ''): VectorAnswer {
  let data: WireOutput;
  try { data = JSON.parse(raw) as WireOutput; }
  catch (_) { throw new UserError('向量接口未返回兼容的 JSON。请核对连接用途和模型。'); }
  if (!data || data.error || !Array.isArray(data.data) || data.data.length !== length || length < 1 || length > MAX_INPUTS) {
    throw new UserError('返回的向量数量有误，未保存此批。请确认接口支持 Embeddings。');
  }
  const rows: number[][] = [];
  let dim = 0;
  for (const point of data.data) {
    requireThat(!!point && Number.isInteger(point.index) && point.index >= 0 && point.index < length && !rows[point.index],
      '向量编号有误或重复，未保存此批。');
    maximum(point.embedding);
    requireThat(!dim || point.embedding.length === dim, '同一批向量的维度不一致。');
    dim = point.embedding.length;
    rows[point.index] = point.embedding;
  }
  if (data.model !== undefined) {
    requireThat(typeof data.model === 'string' && !!data.model && data.model.length <= 128 &&
      !/[\s\u0000-\u001F\u007F-\u009F\u200B-\u200F\u202A-\u202E\u2066-\u2069]/.test(data.model) &&
      (!token || (data.model !== token && (token.length < 6 || !data.model.includes(token)))), '向量模型标识无效。');
  }
  const n = data.usage?.prompt_tokens || data.usage?.total_tokens || 0;
  return { values: rows, model: data.model || '', input: Number.isSafeInteger(n) && n > 0 ? n : 0 };
}

export function checkVectorSpace(state: VectorState, reply: VectorAnswer): void {
  requireThat(!state.dimension || (state.dimension === reply.values[0].length && state.model === reply.model),
    '返回的模型或维度与已存索引不符，本批未写入。可先重试，若服务已更换模型，请清空本空间索引后重建。');
}

// Per-vector symmetric int8 quantisation. The common scale cancels in cosine scoring.
// Store hexadecimal so SQLite cursor windows need at most 16 KiB per point, independent of float formatting.
export function packVector(values: number[]): string {
  const high = maximum(values);
  let result = '';
  for (const n of values) {
    const v = 127 + Math.round((n / high) * 127);
    result += HEX[v >>> 4] + HEX[v & 15];
  }
  return result;
}

export function unitVector(values: number[]): number[] {
  const high = maximum(values);
  const scaled = values.map((v: number) => v / high);
  const norm = Math.sqrt(scaled.reduce((s: number, n: number) => s + n * n, 0));
  return scaled.map((v: number) => v / norm);
}

function nibble(code: number): number {
  if (code >= 48 && code <= 57) return code - 48;
  if (code >= 97 && code <= 102) return code - 87;
  return -1;
}

// Inspection is explicit and read-only. An incomplete index is expected when the user selected
// one source or paused a batch. The exported report contains counts only, never the binding.
export interface IndexHealth {
  eligible: number; checked: number; invalid: number; mixed: boolean; interrupted: boolean; unavailable: boolean;
}

function validEncoding(text: string, dim: number): boolean {
  if (!Number.isInteger(dim) || dim < 1 || dim > DIMENSIONS || text.length !== 2 * dim) return false;
  let peak = false;
  for (let i = 0; i < text.length; i += 2) {
    const high = nibble(text.charCodeAt(i));
    const low = nibble(text.charCodeAt(i + 1));
    if (high < 0 || low < 0 || high * 16 + low === 255) return false;
    // Each packed non-zero vector has at least one maximal component, encoded as 00 or fe.
    if (high * 16 + low === 0 || high * 16 + low === 254) peak = true;
  }
  return peak;
}

export class VectorInspection {
  private expected: Map<string, string> = new Map<string, string>();
  private binding: string;
  private model: string = '';
  private dimension: number = 0;
  readonly summary: IndexHealth = {eligible: 0, checked: 0, invalid: 0, mixed: false, interrupted: false, unavailable: false};

  constructor(s: Space, binding: string) {
    this.binding = binding;
    const active = vectorScope(s, '');
    for (const c of s.chunks) {
      if (!active.has(c.source)) continue;
      for (let offset = 0; offset < c.text.length;) {
        const end = nextOffset(c.text, offset);
        if (c.text.slice(offset, end).trim()) this.expected.set(pieceKey(c.id, offset), c.source);
        offset = end;
      }
    }
    this.summary.eligible = this.expected.size;
  }

  inspect(id: string, source: string, offset: number, binding: string, model: string, dim: number, encoded: string): void {
    const k = pieceKey(id, offset);
    const stats = this.summary;
    if (stats.checked === 0) { this.model = model; this.dimension = dim; }
    stats.checked++;
    if (this.model !== model || this.dimension !== dim || !binding || binding !== this.binding) stats.mixed = true;
    if (this.expected.get(k) !== source || !validEncoding(encoded, dim)) stats.invalid++;
    else this.expected.delete(k);
  }
}

export function vectorSimilarity(unit: number[], packed: string): number {
  if (!unit.length || packed.length !== unit.length * 2) return -1;
  let sum = 0;
  let product = 0;
  for (let i = 0; i < unit.length; i++) {
    const a = nibble(packed.charCodeAt(i * 2));
    const b = nibble(packed.charCodeAt(i * 2 + 1));
    const value = a * 16 + b - 127;
    if (a < 0 || b < 0 || value > 127) return -1;
    sum += value * value;
    product += unit[i] * value;
  }
  return sum > 0 ? Math.min(1, product / Math.sqrt(sum)) : -1;
}

// A user can return to the search from an existing planning draft. Keep the original
// order and offsets, never hold the passages themselves or mix them with another task.
export function plannedPicks(form?: JobForm): SourcePick[] {
  if (!form?.citation) return [];
  return [form.citation].concat(form.planSources || []).slice(0, 6)
    .map((id: string, i: number): SourcePick => ({ id: id, offset: form.offsets?.[i] || 0 }));
}

export function livePicks(s: Space, picks: SourcePick[]): SourcePick[] {
  if (!picks.length) return [];
  const live = vectorScope(s, '');
  const chunks = new Map<string, number>();
  for (const c of s.chunks) if (live.has(c.source)) chunks.set(c.id, c.text.length);
  const keep: SourcePick[] = [];
  for (const pick of picks) {
    if (keep.length === 6) break;
    if (Number.isInteger(pick.offset) && pick.offset >= 0 && pick.offset < (chunks.get(pick.id) || 0) &&
      !keep.some((other: SourcePick) => other.id === pick.id)) keep.push({ id: pick.id, offset: pick.offset });
  }
  return keep;
}

export function togglePassage(picks: SourcePick[], next: SourcePick): SourcePick[] {
  const existing = picks.find((pick: SourcePick) => pick.id === next.id);
  if (!existing) {
    requireThat(picks.length < 6, '最多选 6 段，请先移除一段。');
    return picks.concat([next]);
  }
  if (existing.offset === next.offset) return picks.filter((pick: SourcePick) => pick.id !== next.id);
  return picks.map((pick: SourcePick) => pick.id === next.id ? next : pick);
}

// Drop removed and archived items on the way back from reading the source. Never repeat a paid query.
export function restoredHits(s: Space, source: string, references: SearchReference[]): SemanticHit[] {
  const live = vectorScope(s, source);
  const chunks = new Map<string, Chunk>();
  for (const c of s.chunks) if (live.has(c.source)) chunks.set(c.id, c);
  const hits: SemanticHit[] = [];
  for (const ref of references) {
    const c = chunks.get(ref.id);
    if (!c || ref.offset < 0 || ref.offset >= c.text.length) continue;
    hits.push({chunk: c, offset: ref.offset, lexical: ref.lexical, similarity: ref.similarity});
  }
  return hits;
}

// A text export and its original can share the same passage. Prefer distinct passages
// in the first page and automatic recommendations. Keep the other sources selectable.
// Case, operators and numbers remain significant in technical content.
export function passageKey(chunk: Chunk, offset: number): string {
  return chunk.text.slice(offset, offset + WIDTH).trim().replace(/[\s　]+/g, ' ');
}

function varied(rows: SemanticHit[], limit: number, retainCopies: boolean): SemanticHit[] {
  const used = new Set<string>();
  const shapes = new Set<string>();
  const variants: SemanticHit[] = [];
  const first: SemanticHit[] = [];
  const repeats: SemanticHit[] = [];
  for (const hit of rows) {
    if (first.length >= limit) break;
    const key = passageKey(hit.chunk, hit.offset);
    if (used.has(key)) {
      if (retainCopies && repeats.length < limit) repeats.push(hit);
    } else {
      const shape = examplePattern(key);
      if (shapes.has(shape)) {
        if (retainCopies && variants.length < limit) { variants.push(hit); used.add(key); }
      } else {
        first.push(hit);
        shapes.add(shape);
        used.add(key);
      }
    }
  }
  return first.concat(variants, repeats).slice(0, limit);
}

export function recommendedPicks(hits: SemanticHit[]): SourcePick[] {
  const content = hits.filter((h: SemanticHit) => !headingOnly(h.chunk));
  return varied(content.length ? content : hits, 3, false)
    .map((h: SemanticHit): SourcePick => ({id: h.chunk.id, offset: h.offset}));
}

// Keyword hits remain eligible without an index, when offline, or when only one document was indexed.
// Rank by lexical position plus cosine. Collapse multiple windows to the best location in the original paragraph.
export class VectorSearch {
  private chunks: Map<string, Chunk> = new Map<string, Chunk>();
  private words: Map<string, PassageHit> = new Map<string, PassageHit>();
  private hits: Map<string, Scored> = new Map<string, Scored>();
  private unit: number[] = [];

  constructor(s: Space, source: string, query: string, vector: number[] = []) {
    const live = vectorScope(s, source);
    const words = unique(normalized(query).split(' ').filter((w: string) => !!w));
    if (!words.length) return;
    const matched = evidenceMatches(s.chunks, live, words, 80);
    matched.forEach((item: PassageHit) => {
      const hit: SemanticHit = { chunk: item.chunk, offset: item.offset, lexical: true, similarity: -1 };
      this.words.set(item.chunk.id, item);
      this.hits.set(item.chunk.id, { hit: hit, score: item.score });
    });
    if (vector.length) {
      this.unit = unitVector(vector);
      for (const c of s.chunks) {
        if (live.has(c.source)) this.chunks.set(c.id, c);
      }
    }
  }

  add(id: string, source: string, offset: number, packed: string): void {
    const c = this.chunks.get(id);
    if (!c || source !== c.source || offset < 0 || offset >= c.text.length) return;
    const sim = vectorSimilarity(this.unit, packed);
    const previous = this.hits.get(id);
    if (sim < 0.28) return;
    // Do not credit an unrelated window near the beginning for a literal match at the end.
    // Adjacent windows from the two different strides may cover the same text. Preserve the lexical anchor.
    const exact = this.words.get(id);
    const match = exact && Math.abs(exact.offset - offset) <= WIDTH / 2 ? exact : undefined;
    const score = (match?.score || 0) + 0.8 * sim;
    if (previous && score <= previous.score) return;
    const hit: SemanticHit = { chunk: c, offset: match ? match.offset : offset, lexical: !!match, similarity: sim };
    this.hits.set(id, { hit: hit, score: score });
  }

  results(limit: number = 30): SemanticHit[] {
    const ranked = Array.from(this.hits.values()).sort((a: Scored, b: Scored) =>
      b.score * (headingOnly(b.hit.chunk) ? 0.45 : 1) - a.score * (headingOnly(a.hit.chunk) ? 0.45 : 1))
      .map((item: Scored) => item.hit);
    return varied(ranked, limit, true);
  }
}
