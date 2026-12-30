import asset from '@ohos.security.asset';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { ModelProfile, checkToken } from '../domain/Model';
import { uid, UserError, requireThat } from '../domain/Common';

interface Credential { address: string; token: string; }
const LOCKED: string = '无法访问系统安全资产，请解锁设备后重试。不会以明文方式保存密钥。';

function selector(id: string): asset.AssetMap {
  requireThat(/^cred_[a-z0-9_]{4,72}$/.test(id), '安全凭据索引无效，请重新填写密钥。');
  const map: asset.AssetMap = new Map();
  map.set(asset.Tag.ALIAS, util.TextEncoder.create().encodeInto('tianan-offline-' + id));
  return map;
}

export async function addKey(p: ModelProfile, token: string): Promise<string> {
  if (!token) return '';
  checkToken(token, p);
  const id = uid('cred');
  const data: Credential = { address: p.endpoint, token: token };
  const bytes = util.TextEncoder.create().encodeInto(JSON.stringify(data));
  const item = selector(id);
  item.set(asset.Tag.SECRET, bytes);
  item.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
  try {
    await asset.add(item);
    return id;
  } catch (_) { throw new UserError(LOCKED); }
  finally { bytes.fill(0); }
}

export async function readKey(p: ModelProfile): Promise<string> {
  if (!p.credential) return '';
  const query = selector(p.credential);
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  try {
    const rows = await asset.query(query);
    requireThat(rows.length === 1, '未找到该连接的安全凭据，请重新填写密钥。');
    const bytes = rows[0].get(asset.Tag.SECRET) as Uint8Array;
    try {
      const c = JSON.parse(util.TextDecoder.create().decodeToString(bytes)) as Credential;
      requireThat(c.address === p.endpoint && !!c.token, '连接地址已变更，请重新输入密钥。');
      checkToken(c.token, p);
      return c.token;
    } finally { bytes.fill(0); }
  } catch (e) {
    if (e instanceof UserError) throw e;
    if ((e as BusinessError).code === asset.ErrorCode.NOT_FOUND) throw new UserError('安全凭据已失效，请重新填写密钥。');
    throw new UserError(LOCKED);
  }
}

export async function dropKey(id: string): Promise<void> {
  if (!id) return;
  try { await asset.remove(selector(id)); }
  catch (e) {
    if ((e as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new UserError(LOCKED);
  }
}
