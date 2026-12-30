import { dateKey, uid, copy, requireThat, UserError } from './Common';
import { Usage } from './Types';

// The registry contains no authentication material. The system asset alias is local to this installation.
export interface ModelProfile {
  id: string;
  label: string;
  endpoint: string;
  model: string;
  credential: string;
  local: boolean;
  stream: boolean;
  timeout: number;
  context: number;
  limit: number;
  daily: number;
  date: string;
  used: number;
  retryAt: number;
}

export interface ModelBook {
  paused: boolean;
  profiles: ModelProfile[];
  selected: string;
  planning: string;
  teaching: string;
  writing: string;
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
  requireThat(!book.paused, '已暂停所有模型请求。可在「我的 → 模型设置」恢复。');
}

export function provider(book: ModelBook, kind: string = '', specific: string = ''): ModelProfile | undefined {
  const route = kind === 'AI 规划' ? book.planning : kind === 'AI 出题' ? book.writing : kind === 'AI 导师' ? book.teaching : '';
  const id = specific || route || book.selected;
  return book.profiles.find((p: ModelProfile) => p.id === id);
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
export function endpoint(value: string, allowLocal: boolean): string {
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
  if (!path.endsWith('/chat/completions')) path += '/chat/completions';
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
  p.endpoint = endpoint(p.endpoint, p.local);
  p.model = p.model.trim();
  p.label = p.label.trim();
  requireThat(!!p.label && p.label.length <= 48, '请填写连接名称（最多 48 字）。');
  requireThat(!!p.model && p.model.length <= 128 && !/[\s\u0000-\u001F]/.test(p.model), '请填写模型 ID，不能含空格。');
  requireThat(within(p.timeout, 5, 600), '超时应为 5 至 600 秒。');
  requireThat(within(p.context, 1024, 1000000) && within(p.limit, 64, 32768) && p.context > p.limit,
    '上下文应为 1024 至 1000000，输出为 64 至 32768，且小于上下文。');
  requireThat(within(p.daily, 1, 500), '每天最多可设置 1 至 500 次请求。');
  return p;
}

export function checkToken(token: string, p: ModelProfile): void {
  requireThat(!token || /^[!-~]{1,1024}$/.test(token), '密钥应为单行可见字符，最多 1024 个字符。');
  requireThat(!token || token.length < 6 || ![p.endpoint, p.model, p.label].some((text: string) => text.includes(token)),
    '请勿在地址、模型或名称中填写密钥。');
}

export function registerProfile(book: ModelBook, p: ModelProfile): ModelBook {
  const next = copy(book);
  const pos = next.profiles.findIndex((item: ModelProfile) => item.id === p.id);
  requireThat(next.profiles.every((a: ModelProfile) => a.id === p.id || a.label !== p.label), '连接名称重复，请换一个名称。');
  if (pos < 0) {
    requireThat(next.profiles.length < 16, '最多保存 16 个连接。');
    next.profiles.push(p);
  } else next.profiles[pos] = p;
  if (!next.selected) next.selected = p.id;
  return next;
}

export function forgetProfile(book: ModelBook, id: string): ModelBook {
  const next = copy(book);
  next.profiles = next.profiles.filter((p: ModelProfile) => p.id !== id);
  if (next.selected === id) next.selected = '';
  if (next.planning === id) next.planning = '';
  if (next.teaching === id) next.teaching = '';
  if (next.writing === id) next.writing = '';
  return next;
}

export function remaining(p: ModelProfile, now: number = Date.now()): number {
  return Math.max(0, p.daily - (p.date === dateKey(now) ? p.used : 0));
}

export function canSend(p: ModelProfile, count: number = 1, now: number = Date.now()): void {
  requireThat(remaining(p, now) >= count, '今日剩余请求数不足，请减少批次或调整连接预算。');
  requireThat(now >= p.retryAt, '模型暂时限流，请在 ' + Math.ceil((p.retryAt - now) / 1000) + ' 秒后手动重试。');
}

export function beginCall(book: ModelBook, id: string, kind: string, now: number = Date.now()): Usage {
  requireModelAccess(book);
  const p = provider(book, '', id);
  if (!p || !id) throw new UserError('请先选择已保存的模型。');
  canSend(p, 1, now);
  p.used = p.daily - remaining(p, now) + 1;
  p.date = dateKey(now);
  const use: Usage = { id: uid('use'), profile: p.id, model: p.model, kind: kind, time: now, input: 0,
    output: 0, ms: 0, outcome: '结果未知' };
  book.recent.unshift(use);
  if (book.recent.length > 200) book.recent.length = 200;
  return use;
}

export function finishCall(book: ModelBook, done: Usage): void {
  const i = book.recent.findIndex((u: Usage) => u.id === done.id);
  if (i >= 0) book.recent[i] = done;
  const p = provider(book, '', done.profile);
  if (p && done.outcome.startsWith('429')) p.retryAt = Date.now() + 60000;
}
