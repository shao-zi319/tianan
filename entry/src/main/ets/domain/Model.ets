import { dateKey, uid, copy, requireThat, UserError } from './Common';
import { Usage } from './Types';

// The registry contains no authentication material. The system asset alias is local to this installation.
export interface ModelProfile {
  id: string;
  label: string;
  endpoint: string;
  model: string;
  credential: string;
  embedding?: boolean;
  vectorBatch?: number; // 0 sends a single string. Positive values cap the text array.
  local: boolean;
  stream: boolean;
  timeout: number;
  context: number;
  limit: number;
  daily: number;
  date: string;
  used: number;
  retryAt: number;
  inputPrice?: string;
  outputPrice?: string;
  dayBudget?: string;
  spent?: number;
}

export interface ModelBook {
  paused: boolean;
  profiles: ModelProfile[];
  selected: string;
  planning: string;
  teaching: string;
  writing: string;
  reviewing?: string;
  summarizing?: string;
  diagnosing?: string;
  course?: string;
  embedding?: string;
  recent: Usage[];
}

export function modelBook(): ModelBook {
  return { paused: false, profiles: [], selected: '', planning: '', teaching: '', writing: '', recent: [] };
}

export function profile(): ModelProfile {
  return { id: uid('model'), label: '', endpoint: '', model: '', credential: '', local: false, stream: true,
    timeout: 90, context: 16384, limit: 4096, daily: 20, date: '', used: 0, retryAt: 0 };
}

export function requireModelAccess(book: ModelBook): void {
  requireThat(!book.paused, '已暂停所有模型请求。可在「计划 → 模型设置」恢复。');
}

export const VECTOR_ROLE: string = '向量检索';

export const VECTOR_INPUTS: number[] = [8, 4, 2, 1, 0];

export function vectorLimit(p?: ModelProfile): number {
  const n = p?.vectorBatch ?? 8;
  requireThat(VECTOR_INPUTS.includes(n), '请重新选择向量接口的输入格式。');
  return Math.max(1, n);
}

export function vectorFormat(p: ModelProfile): string {
  return p.vectorBatch === 0 ? '单条文本' : '文本数组 · 每批最多 ' + vectorLimit(p) + ' 段';
}

export function roleProfiles(book: ModelBook, kind: string): ModelProfile[] {
  return book.profiles.filter((p: ModelProfile) => !!p.embedding === (kind === VECTOR_ROLE));
}

export function provider(book: ModelBook, kind: string = '', specific: string = ''): ModelProfile | undefined {
  // An explicit settings lookup can inspect either type. Task routing must never send a chat to an embedding endpoint.
  if (!kind && specific) return book.profiles.find((p: ModelProfile) => p.id === specific);
  const route = kind === 'AI 规划' ? book.planning : kind === 'AI 出题' ? book.writing :
    kind === 'AI 课程' ? book.course || book.teaching : kind === 'AI 导师' ? book.teaching :
    kind === '摘要与笔记' ? book.summarizing || book.teaching : ['错因诊断', '复习建议'].includes(kind) ? book.diagnosing || book.teaching :
    ['题目复核', '规划复核', '课程复核', '批量复核'].includes(kind) ? book.reviewing || '' : '';
  const id = specific || (kind === VECTOR_ROLE ? book.embedding : route || book.selected);
  return roleProfiles(book, kind).find((p: ModelProfile) => p.id === id);
}

export function embeddingKey(book: ModelBook): string {
  const p = provider(book, VECTOR_ROLE);
  return p ? JSON.stringify(['v1', p.id, p.endpoint, p.model]) : '';
}

export function localHost(host: string): boolean {
  if (host === 'localhost' || host === '[::1]') return true;
  if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(host)) return false;
  const parts = host.split('.');
  if (parts.some((n: string) => Number(n) > 255 || String(Number(n)) !== n)) return false;
  return parts[0] === '127' || parts[0] === '10' || (parts[0] === '192' && parts[1] === '168') ||
    (parts[0] === '172' && Number(parts[1]) >= 16 && Number(parts[1]) <= 31);
}

// Restrict the accepted grammar instead of relying on a lenient URL parser and a second parser in the HTTP stack.
export function endpoint(value: string, allowLocal: boolean, embedding: boolean = false): string {
  const address = value.trim();
  requireThat(address.length <= 420, '接口地址过长。');
  const parts = /^(https?):\/\/([a-zA-Z0-9.-]+|\[::1\])(?::([0-9]{1,5}))?(\/[a-zA-Z0-9._~/-]*)?$/.exec(address);
  if (!parts) throw new UserError('请填写完整的 HTTPS 地址，不含账号、密钥、参数、空格或片段。');
  const host = parts[2].toLowerCase();
  const labels = host.split('.');
  requireThat(host === '[::1]' || (host.length <= 253 && labels.every((label: string) =>
    /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(label))), '请检查接口域名。');
  if (/^[\d.]+$/.test(host)) {
    requireThat(labels.length === 4 && labels.every((s: string) => String(Number(s)) === s && Number(s) < 256),
      '请使用标准 IPv4 地址。');
  }
  requireThat(!parts[3] || (Number(parts[3]) > 0 && Number(parts[3]) <= 65535 && parts[3][0] !== '0'), '端口应在 1–65535 之间。');
  if (parts[1] === 'http') {
    requireThat(localHost(host) && allowLocal, 'HTTP 仅允许明确启用的本机或私有网络 IP。公网接口必须使用 HTTPS。');
  }
  let path = (parts[4] || '').replace(/\/$/, '');
  requireThat(!path.includes('//') && path.split('/').every((s: string) => s !== '.' && s !== '..'), '接口路径无效。');
  if (!path) path = '/v1';
  path = path.replace(/\/(?:chat\/completions|embeddings)$/, '') + (embedding ? '/embeddings' : '/chat/completions');
  const target = parts[1] + '://' + host + (parts[3] ? ':' + parts[3] : '') + path;
  requireThat(target.length <= 420, '接口地址过长。');
  return target;
}

export function hostLabel(address: string): string {
  return address.split('/').slice(0, 3).join('/');
}

function within(value: number, low: number, high: number): boolean {
  return Number.isSafeInteger(value) && value >= low && value <= high;
}

export function validatedProfile(input: ModelProfile): ModelProfile {
  const p = copy(input);
  p.endpoint = endpoint(p.endpoint, p.local, !!p.embedding);
  if (p.embedding) {
    vectorLimit(p);
    p.stream = false;
    p.outputPrice = p.inputPrice ? '0' : '';
  }
  p.model = p.model.trim();
  p.label = p.label.trim();
  requireThat(!!p.label && p.label.length <= 48, '请填写连接名称（最多 48 字）。');
  requireThat(!!p.model && p.model.length <= 128 && !/[\s\u0000-\u001F]/.test(p.model), '请填写模型 ID，不能含空格。');
  requireThat(within(p.timeout, 5, 600), '超时应为 5 至 600 秒。');
  requireThat(within(p.context, 1024, 1000000) && (!!p.embedding || (within(p.limit, 64, 32768) && p.context > p.limit)),
    '上下文应为 1024 至 1000000，输出为 64 至 32768，且小于上下文。');
  requireThat(within(p.daily, 1, 500), '每天最多可设置 1 至 500 次请求。');
  const prices = [p.inputPrice || '', p.outputPrice || '', p.dayBudget || ''];
  requireThat(prices.every((n: string) => !n || /^[0-9]{1,7}(\.[0-9]{1,6})?$/.test(n)), '计价请填非负数，最多保留 6 位小数。');
  requireThat((!prices[0] && !prices[1] && !prices[2]) || (!!prices[0] && !!prices[1]), '请同时填写输入和输出单价，免费项目填 0。');
  requireThat(!prices[2] || Number(prices[2]) > 0, '每日金额应大于零，不限制请留空。');
  return p;
}

export function cost(p: ModelProfile, input: number, output: number): number {
  return ((Number(p.inputPrice) || 0) * input + (Number(p.outputPrice) || 0) * output) / 1000000;
}

export function spent(p: ModelProfile, now: number = Date.now()): number {
  return p.date === dateKey(now) ? p.spent || 0 : 0;
}

export function canReserve(p: ModelProfile, amount: number, now: number = Date.now()): void {
  requireThat(!p.dayBudget || spent(p, now) + amount <= Number(p.dayBudget) + 1e-10,
    '预计超过此连接的当日金额预算，已停止发送。请缩小请求或调整连接预算。');
}

export function estimateLabel(p: ModelProfile, input: number, output: number): string {
  if (!p.inputPrice || !p.outputPrice) return '';
  return (p.embedding ? '按自填输入单价估算约 ' : '按自填单价和最大输出估算约 ') + cost(p, input, output).toFixed(6) +
    (p.dayBudget ? '，今日已计 ' + spent(p).toFixed(6) + ' / ' + p.dayBudget : '') + '。以服务商账单为准。';
}

export function checkToken(token: string, p: ModelProfile): void {
  requireThat(!token || /^[!-~]{1,1024}$/.test(token), '密钥应为单行可见字符，最多 1024 个字符。');
  requireThat(!token || token.length < 6 || ![p.endpoint, p.model, p.label].some((text: string) => text.includes(token)),
    '请勿在地址、模型或名称中填写密钥。');
}

export function registerProfile(book: ModelBook, p: ModelProfile): ModelBook {
  const next = copy(book);
  const pos = next.profiles.findIndex((item: ModelProfile) => item.id === p.id);
  const firstEmbedding = p.embedding && roleProfiles(book, VECTOR_ROLE).length === 0;
  requireThat(next.profiles.every((a: ModelProfile) => a.id === p.id || a.label !== p.label), '连接名称重复，请换一个名称。');
  if (pos < 0) {
    requireThat(next.profiles.length < 16, '最多保存 16 个连接。');
    next.profiles.push(p);
  } else {
    if (!!next.profiles[pos].embedding !== !!p.embedding) unbind(next, p.id);
    next.profiles[pos] = p;
  }
  if (!p.embedding && !next.selected) next.selected = p.id;
  if (firstEmbedding && !next.embedding) next.embedding = p.id;
  return next;
}

export function forgetProfile(book: ModelBook, id: string): ModelBook {
  const next = copy(book);
  next.profiles = next.profiles.filter((p: ModelProfile) => p.id !== id);
  unbind(next, id);
  return next;
}

function unbind(next: ModelBook, id: string): void {
  if (next.selected === id) next.selected = '';
  if (next.planning === id) next.planning = '';
  if (next.teaching === id) next.teaching = '';
  if (next.writing === id) next.writing = '';
  if (next.reviewing === id) next.reviewing = '';
  if (next.summarizing === id) next.summarizing = '';
  if (next.diagnosing === id) next.diagnosing = '';
  if (next.course === id) next.course = '';
  if (next.embedding === id) next.embedding = '';
}

export function remaining(p: ModelProfile, now: number = Date.now()): number {
  return Math.max(0, p.daily - (p.date === dateKey(now) ? p.used : 0));
}

export function canSend(p: ModelProfile, count: number = 1, now: number = Date.now()): void {
  requireThat(remaining(p, now) >= count, '今日剩余请求数不足，请减少批次或调整连接预算。');
  requireThat(now >= p.retryAt, '模型暂时限流，请在 ' + Math.ceil((p.retryAt - now) / 1000) + ' 秒后手动重试。');
}

export function beginCall(book: ModelBook, id: string, kind: string, now: number = Date.now(), reserve: number = 0): Usage {
  requireModelAccess(book);
  const p = provider(book, '', id);
  if (!p || !id) throw new UserError('请先选择已保存的模型。');
  canSend(p, 1, now);
  canReserve(p, reserve, now);
  p.spent = spent(p, now) + reserve;
  p.used = p.daily - remaining(p, now) + 1;
  p.date = dateKey(now);
  const use: Usage = { id: uid('use'), profile: p.id, model: p.model, kind: kind, time: now, input: 0,
    output: 0, ms: 0, outcome: '结果未知' };
  if (p.inputPrice && p.outputPrice) use.estimate = reserve.toFixed(8);
  book.recent.unshift(use);
  if (book.recent.length > 200) book.recent.length = 200;
  return use;
}

export function usageEstimate(use: Usage): string {
  if (!use.estimate) return '';
  const inputOnly = ['向量建库', '向量查询', '向量测试'].includes(use.kind);
  return (use.input > 0 && (inputOnly || use.output > 0) ? '按返回用量估算 ' : '按上限预留 ') + use.estimate;
}

export function finishCall(book: ModelBook, done: Usage): void {
  const i = book.recent.findIndex((u: Usage) => u.id === done.id);
  if (i >= 0) book.recent[i] = done;
  const p = provider(book, '', done.profile);
  if (p && done.estimate !== undefined && done.input > 0 && (p.embedding || done.output > 0)) {
    const actual = cost(p, done.input, done.output);
    if (p.date === dateKey(done.time)) p.spent = Math.max(0, (p.spent || 0) - Number(done.estimate) + actual);
    done.estimate = actual.toFixed(8);
  }
  if (p && done.outcome.startsWith('429')) p.retryAt = Date.now() + 60000;
}
