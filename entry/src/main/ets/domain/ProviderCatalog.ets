import { endpoint, ModelProfile, checkToken } from './Model';
import { copy, requireThat, UserError } from './Common';

export interface ApiTemplate { label: string; base: string; }

// Only addresses are bundled. The provider and the account determine the available IDs.
export const API_TEMPLATES: ApiTemplate[] = [
  {label: 'OpenAI', base: 'https://api.openai.com/v1'},
  {label: 'Kimi', base: 'https://api.moonshot.cn/v1'},
  {label: '智谱', base: 'https://open.bigmodel.cn/api/paas/v4'},
  {label: 'DeepSeek', base: 'https://api.deepseek.com/v1'},
  {label: 'Kimi 国际', base: 'https://api.moonshot.ai/v1'},
  {label: '自定义', base: ''}
];

export function templateLabel(address: string = ''): string {
  const clean = address.replace(/\/(?:chat\/completions|embeddings)$/, '').replace(/\/$/, '');
  return API_TEMPLATES.find((t: ApiTemplate) => t.base === clean)?.label || '自定义';
}

export function catalogAddress(url: string, local: boolean): string {
  const full = endpoint(url, local);
  return full.slice(0, -'/chat/completions'.length) + '/models';
}

export function listingProfile(form: ModelProfile, previous: ModelProfile | undefined, typed: string,
  forget: boolean): ModelProfile {
  const p = copy(form);
  p.endpoint = endpoint(p.endpoint, p.local, !!p.embedding);
  requireThat(Number.isInteger(p.timeout) && p.timeout >= 5 && p.timeout <= 600, '超时应为 5 至 600 秒。');
  requireThat(!previous || previous.id === form.id, '连接已变化，请重新打开。');
  const saved = previous?.credential || '';
  requireThat(!saved || forget || !!typed || previous?.endpoint === p.endpoint,
    '地址已更改。请重新填写密钥，或选择清除原密钥。');
  p.credential = forget || typed ? '' : saved;
  checkToken(typed, p);
  requireThat(!!typed || !!p.credential || templateLabel(p.endpoint) === '自定义', '请先填写该平台的 API Key。');
  return p;
}

interface ModelEntry { id?: string; }
interface CatalogReply { data?: ModelEntry[]; error?: Object; has_more?: boolean; }

// Never expose response bodies, redirect links or reflected credentials in errors and picker labels.
export function decodeCatalog(source: string, token: string): string[] {
  let result: CatalogReply;
  try { result = JSON.parse(source) as CatalogReply; }
  catch (_) { throw new UserError('服务返回的模型列表格式有误。可检查地址或手动填写模型 ID。'); }
  if (!result || result.error || !Array.isArray(result.data)) {
    throw new UserError('接口未返回兼容的模型列表。可手动填写模型 ID。');
  }
  requireThat(!result.has_more, '接口只返回了部分模型，请向服务商核对后手动填写 ID。');
  requireThat(result.data.length <= 5000, '返回的模型列表过大，请手动填写模型 ID。');
  const collected = new Set<string>();
  for (const row of result.data) {
    if (!row || typeof row.id !== 'string') continue;
    const name = row.id;
    if (!name || name.length > 128 || /[\s\u0000-\u001F\u007F-\u009F\u200B-\u200F\u202A-\u202E\u2066-\u2069]/.test(name)) continue;
    if (token && (name === token || (token.length >= 6 && name.includes(token)))) continue;
    collected.add(name);
  }
  requireThat(collected.size > 0, '未获取到可选模型。请核对账号权限，或手动填写模型 ID。');
  return Array.from(collected).sort();
}

export function catalogStatus(code: number): string {
  if (code === 401 || code === 403) return String(code) + ' · 无权获取模型列表，请检查 API Key、服务地址和账号权限。';
  if (code === 404 || code === 405) return '服务未开放模型列表。请核对地址，或按服务商说明手动填写模型 ID。';
  if (code === 429) return '429 · 请求过于频繁，请稍后手动刷新。';
  if (code >= 300 && code < 400) return '已阻止模型列表重定向。请核对服务商提供的地址。';
  return '模型列表暂时不可用（HTTP ' + code + '）。可稍后刷新或手动填写。';
}
