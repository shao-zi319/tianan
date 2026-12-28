import asset from '@ohos.security.asset';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { DEBUG } from 'BuildProfile';
import { ReviewError } from '../model/Review';

export interface ReviewProfile { endpoint: string; model: string; }
export interface ReviewConfig extends ReviewProfile { key: string; }

export const DEEPSEEK_ENDPOINT: string = 'https://api.deepseek.com/chat/completions';
export const DEEPSEEK_FLASH: string = 'deepseek-flash';
export const DEEPSEEK_PRO: string = 'deepseek-v4-pro';

export function useDeepSeekPreset(profile: ReviewProfile): boolean {
  return (!profile.endpoint && !profile.model) || (profile.endpoint === DEEPSEEK_ENDPOINT &&
    (profile.model === DEEPSEEK_FLASH || profile.model === DEEPSEEK_PRO));
}

const STORAGE_ERROR: string = '无法访问本机安全存储，请解锁设备后重试。';

export function reviewEndpoint(value: string): string {
  const base = value.trim().replace(/\/+$/, '');
  // Reject credentials, queries, fragments and ambiguous paths. Only debug builds may use local HTTP.
  const parts = /^(https?):\/\/([a-z0-9.-]+)(?::([0-9]{1,5}))?((?:\/[a-z0-9_.~-]+)*)$/i.exec(base);
  if (!parts || (parts[1].toLowerCase() !== 'https' && !(DEBUG && parts[2] === '127.0.0.1' && parts[3])) ||
    parts[2].length > 253 || parts[2].split('.').some((s: string) => !s || s.length > 63 || /^-|-$/.test(s)) ||
    (parts[3] && (Number(parts[3]) < 1 || Number(parts[3]) > 65535)) ||
    parts[4].split('/').some((s: string) => s === '.' || s === '..')) {
    throw new ReviewError('请输入有效的 HTTPS 接口地址，不含账号、查询参数或片段。');
  }
  if (base.endsWith('/chat/completions')) return base;
  return base + (parts[4] ? '' : '/v1') + '/chat/completions';
}

function selector(accountId: string): asset.AssetMap {
  if (!/^[0-9a-f]{32}$/.test(accountId)) throw new ReviewError('请先登录。');
  const map: asset.AssetMap = new Map();
  // The owner of the pre-login device-wide key is unknown. Never claim it for a new account.
  map.set(asset.Tag.ALIAS, util.TextEncoder.create().encodeInto('tianan-review-v2-' + accountId));
  return map;
}

function validate(config: ReviewConfig): ReviewConfig {
  if (!config.model || config.model.length > 160 || /[\u0000-\u001f\u007f]/.test(config.model)) {
    throw new ReviewError('请输入有效的模型名称。');
  }
  if (!/^[\x21-\x7e]+$/.test(config.key)) throw new ReviewError('请输入 API 密钥，无需填写 Bearer 前缀。');
  return config;
}

export async function readReviewConfig(accountId: string): Promise<ReviewConfig | null> {
  const query = selector(accountId);
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  try {
    const rows = await asset.query(query);
    if (!rows.length) return null;
    const bytes = rows[0].get(asset.Tag.SECRET) as Uint8Array;
    const config = JSON.parse(util.TextDecoder.create().decodeToString(bytes)) as ReviewConfig;
    if (!config || typeof config.key !== 'string' || typeof config.model !== 'string' ||
      reviewEndpoint(config.endpoint) !== config.endpoint) throw new Error('Invalid asset');
    return validate(config);
  } catch (e) {
    if ((e as BusinessError).code === asset.ErrorCode.NOT_FOUND) return null;
    throw new ReviewError(STORAGE_ERROR);
  }
}

// The saved key is never put into a form or reused for a different endpoint.
export async function prepareReviewConfig(accountId: string, address: string, model: string, input: string): Promise<ReviewConfig> {
  const endpoint = reviewEndpoint(address);
  let key = input.trim();
  if (!key) {
    const saved = await readReviewConfig(accountId);
    if (saved && saved.endpoint !== endpoint) throw new ReviewError('接口地址已更改，请重新输入对应的 API 密钥。');
    if (saved) key = saved.key;
  }
  return validate({endpoint: endpoint, model: model.trim(), key: key});
}

export async function saveReviewConfig(accountId: string, config: ReviewConfig): Promise<void> {
  // Save the endpoint and key atomically, in an asset separate from the account session.
  const bytes = util.TextEncoder.create().encodeInto(JSON.stringify(config));
  if (bytes.length > 1024) throw new ReviewError('配置超过安全存储的长度限制，请检查接口地址、模型和密钥。');
  const map = selector(accountId);
  map.set(asset.Tag.SECRET, bytes);
  map.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
  map.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
  try {
    await asset.add(map);
  } catch (_) {
    throw new ReviewError('配置未保存，请检查本机安全存储后重试。');
  }
}

export async function clearReviewConfig(accountId: string): Promise<void> {
  try {
    await asset.remove(selector(accountId));
  } catch (e) {
    if ((e as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new ReviewError(STORAGE_ERROR);
  }
}
