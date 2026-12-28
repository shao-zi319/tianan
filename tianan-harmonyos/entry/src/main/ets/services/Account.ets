import asset from '@ohos.security.asset';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { CategoryLabel } from '../model/Catalog';
import { ApiError, gatewayOrigin, post } from './Gateway';

export function managesBanks(role: string): boolean {
  return ['admin', 'school_admin', 'bank_admin'].includes(role);
}

export function roleName(role: string): string {
  if (role === 'admin') return '超级管理员';
  if (role === 'school_admin') return '校级管理员';
  if (role === 'bank_admin') return '题库管理员';
  if (role === 'user') return '学生';
  return '访客';
}

export interface Account {
  id: string;
  username: string;
  role: string;
  active: boolean;
  school: string;
  major: string;
  revision: number;
}

export interface School extends CategoryLabel {
  majors: CategoryLabel[];
}

export function blankAccount(): Account {
  return {id: '', username: '', role: '', active: false, school: '', major: '', revision: 0};
}

export interface SessionInfo {
  user: Account;
  schools: School[];
}

interface LoginResult {
  token: string;
  user: Account;
}

interface ProfileResult { user: Account; }

export function hasProgram(user: Account, schools: School[]): boolean {
  return schools.some((s: School) => s.code === user.school &&
    s.majors.some((m: CategoryLabel) => m.code === user.major));
}

export function programName(user: Account, schools: School[]): string {
  const school = schools.find((s: School) => s.code === user.school);
  const major = school?.majors.find((m: CategoryLabel) => m.code === user.major);
  return school && major ? school.name + ' · ' + major.name : '未选择学校与专业';
}

export function validateUsername(name: string): void {
  if (!/^[\u4e00-\u9fffA-Za-z0-9_.-]{2,32}$/.test(name)) {
    throw new ApiError(1002, '账号需为 2–32 位中文、字母、数字、点、下划线或短横线');
  }
}

export async function passwordHash(password: string, creating: boolean = false): Promise<string> {
  if (!password || (creating && (password.length < 8 || password.length > 128 || !password.trim()))) {
    throw new ApiError(1003, creating ? '请设置 8–128 位密码' : '请输入密码');
  }
  if (canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) {
    try {
      const md = cryptoFramework.createMd('SHA256');
      await md.update({data: util.TextEncoder.create().encodeInto(password)});
      const bytes = (await md.digest()).data;
      let hex = '';
      bytes.forEach((n: number) => { hex += n.toString(16).padStart(2, '0'); });
      return hex;
    } catch (_) {
      throw new ApiError(5004, '无法生成密码摘要，请稍后重试。');
    }
  }
  throw new ApiError(5004, '当前设备不支持 SHA-256。');
}

export async function signIn(username: string, password: string, register: boolean): Promise<string> {
  validateUsername(username);
  const digest = await passwordHash(password, register);
  const result = await post<LoginResult>(register ? 'account/register' : 'account/login', '',
    JSON.stringify({ username: username, passwordHash: digest }));
  if (!/^[a-f0-9]{64}$/.test(result.token)) throw new ApiError(5003, '登录凭据无效。');
  try {
    await storeToken(result.token);
  } catch (_) {
    try { await post<Object>('account/logout', result.token); } catch (_) {}
    throw new ApiError(5004, '无法保存登录凭据，请解锁设备后重试。');
  }
  return result.token;
}

export async function changePassword(token: string, current: string, password: string): Promise<void> {
  const before = await passwordHash(current);
  const after = await passwordHash(password, true);
  await post<Object>('account/password', token, JSON.stringify({currentHash: before, passwordHash: after}));
}

export async function accountInfo(token: string): Promise<SessionInfo> {
  const info = await post<SessionInfo>('account/me', token);
  if (!info.user || !/^[0-9a-f]{32}$/.test(info.user.id) || !info.user.active ||
    (!managesBanks(info.user.role) && !['guest', 'user'].includes(info.user.role)) || !Array.isArray(info.schools)) {
    throw new ApiError(5003, '账号信息格式错误。');
  }
  return info;
}

export async function selectProgram(token: string, school: string, major: string): Promise<Account> {
  const result = await post<ProfileResult>('account/select', token, JSON.stringify({school: school, major: major}));
  return result.user;
}

export async function signOut(token: string): Promise<void> {
  let cleared = false;
  try {
    await storeToken('');
    cleared = true;
  } finally {
    if (token) {
      try { await post<Object>('account/logout', token); }
      catch (e) { if (cleared) throw e as Error; }
    }
  }
}

function selector(): asset.AssetMap {
  const map: asset.AssetMap = new Map();
  map.set(asset.Tag.ALIAS, util.TextEncoder.create().encodeInto('tianan-session-v2'));
  return map;
}

export async function readToken(): Promise<string> {
  const map = selector();
  map.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  try {
    const rows = await asset.query(map);
    if (!rows.length) return '';
    const bytes = rows[0].get(asset.Tag.SECRET) as Uint8Array;
    const values = util.TextDecoder.create().decodeToString(bytes).split('\n');
    return values[0] === gatewayOrigin() && /^[a-f0-9]{64}$/.test(values[1]) ? values[1] : '';
  } catch (e) {
    if ((e as BusinessError).code === asset.ErrorCode.NOT_FOUND) return '';
    throw new ApiError(5004, '无法读取登录凭据，请解锁设备后重试。');
  }
}

export async function storeToken(token: string): Promise<void> {
  const map = selector();
  if (!token) {
    try { await asset.remove(map); } catch (e) {
      if ((e as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new ApiError(5004, '无法清除本机登录凭据。');
    }
    return;
  }
  if (!/^[a-f0-9]{64}$/.test(token)) throw new ApiError(5003, '登录凭据无效。');
  map.set(asset.Tag.SECRET, util.TextEncoder.create().encodeInto(gatewayOrigin() + '\n' + token));
  map.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
  map.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
  try { await asset.add(map); }
  catch (_) { throw new ApiError(5004, '无法保存登录凭据，请解锁设备后重试。'); }
}
