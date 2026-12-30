import { IndexHealth } from './Embeddings';
import { Space, Chunk, Batch, current } from './Types';
import { expectedFiles } from './Integrity';
import { PLAN_JOB, BANK_JOB } from './PlanningAI';

export interface LocalCheck {
  planned: number;
  checked: number;
  inconsistent: number;
  unavailable: number;
  pieces: number;
  hashed: number;
  changed: number;
  unsupported: number;
  interrupted: boolean;
  index?: IndexHealth;
}

export interface LocalReader {
  file: (digest: string, length: number) => Promise<boolean>;
  piece: (row: Chunk) => Promise<boolean>;
  proceed: () => boolean;
  progress: (done: number, total: number) => void;
}

// Raw bytes, document text and exceptions stay inside the local reader. Only
// counters leave this boundary. Read one attachment at a time, even on tablets.
export async function checkLocal(s: Space, reader: LocalReader): Promise<LocalCheck> {
  const files = expectedFiles(s);
  const rows = s.chunks.filter((row: Chunk) => !!row.hash);
  const result: LocalCheck = {planned: files.size, checked: 0, inconsistent: 0, unavailable: 0,
    pieces: rows.length, hashed: 0, changed: 0, unsupported: 0, interrupted: false};
  const total = files.size + rows.length;
  reader.progress(0, total);
  for (const digest of Array.from(files.keys())) {
    if (!reader.proceed()) { result.interrupted = true; return result; }
    try {
      const length = files.get(digest) || 0;
      if (length < 1 || length > 16777216 || !(await reader.file(digest, length))) result.inconsistent++;
    } catch (_) { result.unavailable++; }
    result.checked++;
    reader.progress(result.checked, total);
  }
  for (const row of rows) {
    if (!reader.proceed()) { result.interrupted = true; return result; }
    try {
      if (!(await reader.piece(row))) result.changed++;
    } catch (_) { result.unsupported++; }
    result.hashed++;
    if (result.hashed % 16 === 0 || result.hashed === rows.length) reader.progress(result.checked + result.hashed, total);
  }
  return result;
}

const CATEGORIES: string[] = ['鉴权', '限流', '额度', '网络或超时', '输出校验', '中止或中断', '其他'];

function errorGroup(b: Batch): number {
  if (b.state === '校验失败' || b.state === '部分完成') return 4;
  if (/\b(401|403)\b/.test(b.error)) return 0;
  if (/\b429\b|频繁|限流/.test(b.error)) return 1;
  if (/鉴权|无权|密钥/.test(b.error)) return 0;
  if (/预算|次数|额度/.test(b.error)) return 2;
  if (/超时|断网|网络|连接|证书/.test(b.error)) return 3;
  if (b.state === '中断' || /取消|暂停|中断/.test(b.error)) return 5;
  return 6;
}

function batches(s: Space, kind: string): string {
  let jobs = 0;
  let total = 0;
  let complete = 0;
  let waiting = 0;
  const categories: number[] = CATEGORIES.map(() => 0);
  for (const job of s.jobs) {
    if (job.kind !== kind) continue;
    jobs++;
    for (const b of job.batches) {
      total++;
      if (b.state === '已完成') complete++;
      else if (b.error || ['校验失败', '中断', '部分完成'].includes(b.state)) categories[errorGroup(b)]++;
      else waiting++;
    }
  }
  const issues: string[] = [];
  categories.forEach((count: number, i: number) => { if (count) issues.push(CATEGORIES[i] + ' ' + count); });
  return jobs + ' 项任务，共 ' + total + ' 批，完成 ' + complete + ' 批，待处理 ' + waiting + ' 批。' +
    (issues.length ? '\n异常批次 · ' + issues.join('，') : '');
}

function reportScan(check: LocalCheck): string[] {
  return ['文件与正文核验 · ' + (check.interrupted ? '已中止，仅列已查部分' : '已结束'),
    '附件已查 ' + check.checked + ' / ' + check.planned + '，大小或指纹不符 ' + check.inconsistent + '，无法核验 ' + check.unavailable,
    '正文已查 ' + check.hashed + ' / ' + check.pieces + '，指纹不符 ' + check.changed + '，无法核验 ' + check.unsupported];
}

// The report is an allowlist of literal labels and derived counts. Never append
// an identifier, request summary, error, path, hash, date or other stored string.
export function localReport(s?: Space, check?: LocalCheck): string {
  const lines = ['题岸 · 本地诊断', '范围仅限当前学习空间'];
  if (!s) return lines.concat(['尚未创建学习空间。']).join('\n');
  const ids = new Set<string>();
  const fragments = new Map<string, string>();
  const indexed = new Set<string>();
  let warnings = 0;
  let unlinked = 0;
  let blank = 0;
  let unchecked = 0;
  let archived = 0;
  for (const source of s.sources) {
    ids.add(source.id);
    if (source.warnings.length) warnings++;
    if (source.archived) archived++;
  }
  for (const row of s.chunks) {
    if (!row.hash) unchecked++;
    if (!ids.has(row.source)) { unlinked++; continue; }
    if (!row.text.trim()) { blank++; continue; }
    fragments.set(row.id, row.text);
    indexed.add(row.source);
  }
  let references = 0;
  let invalid = 0;
  const checkRef = (ref: string, offset: number = 0): void => {
    if (!ref) return;
    references++;
    const text = fragments.get(ref);
    if (!text || !Number.isInteger(offset) || offset < 0 || offset >= text.length ||
      /[\uDC00-\uDFFF]/.test(text[offset])) invalid++;
  };
  for (const topic of current(s).topics) {
    checkRef(topic.source, topic.sourceOffset);
    topic.extraSources?.forEach((id: string, i: number) => checkRef(id, topic.extraOffsets?.[i]));
  }
  for (const n of s.notes) {
    checkRef(n.citation, n.sourceOffset);
    if (n.support) checkRef(n.support.id, n.support.offset);
    for (const ref of n.trace || []) checkRef(ref.citation, ref.offset);
  }
  for (const q of s.questions) {
    checkRef(q.citation, q.sourceOffset);
    if (q.support) checkRef(q.support.id, q.support.offset);
  }
  for (const turn of s.chats) checkRef(turn.citation, turn.sourceOffset);
  for (const job of s.jobs) {
    for (const b of job.batches) {
      checkRef(b.citation, b.offsets?.[0]);
      b.extraCitations?.forEach((id: string, i: number) => checkRef(id, b.offsets?.[i + 1]));
      if (b.support) checkRef(b.support.id, b.support.offset);
    }
  }
  const keys = new Set<string>();
  for (const q of s.questions) keys.add(q.key);
  let lost = 0;
  let ungraded = 0;
  for (const p of s.papers) for (const key of p.keys) if (!keys.has(key)) lost++;
  for (const r of s.sessions) for (const a of r.items) {
    if (!keys.has(a.key)) lost++;
    if (a.verdict === 'self') ungraded++;
  }
  lines.push('', '资料与索引',
    '资料版本 ' + s.sources.length + '，已归档 ' + archived + '，有导入提示 ' + warnings,
    '无可用正文的版本 ' + (ids.size - indexed.size) + '，有效片段 ' + fragments.size,
    '无归属片段 ' + unlinked + '，空正文 ' + blank + '，未存指纹 ' + unchecked,
    '资料引用 ' + references + '，无法定位 ' + invalid, '',
    '题库与练习', '试卷 ' + s.papers.length + '，题目版本 ' + s.questions.length + '，失效题目引用 ' + lost,
    '作答记录 ' + s.sessions.length + '，待自评 ' + ungraded, '',
    '规划 · ' + batches(s, PLAN_JOB), '出题 · ' + batches(s, BANK_JOB), '');
  try {
    const manifest = expectedFiles(s);
    if (check) lines.push(...reportScan(check));
    else lines.push('附件清单 · 去重后 ' + manifest.size + ' 份，尚未校验文件与正文');
  } catch (_) {
    lines.push('附件清单异常，暂未核验。');
  }
  const index = check?.index;
  if (index) {
    lines.push('', '向量索引 · ' + (index.unavailable ? '无法完整读取' : index.interrupted ? '已停止' : '核验结束'),
      '可索引 ' + index.eligible + ' 段，已查本机向量 ' + index.checked + ' 条，位置或编码异常 ' + index.invalid,
      index.mixed ? '存在连接、模型或维度不一致的记录。' : '尚未建完的片段不计入异常。');
  }
  return lines.join('\n');
}
