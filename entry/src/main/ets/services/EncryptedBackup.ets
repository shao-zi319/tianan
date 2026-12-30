import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { operationError, requireThat, UserError } from '../domain/Common';
import { MAX_BACKUP } from '../domain/Integrity';
import { decode, encode } from './Files';

// A fixed version selects all parameters. A file cannot request a different KDF or iteration count.
const MAGIC = 'Tianan-Offline-Encrypted/1\n';
const SALT = 16;
const IV = 12;
const TAG = 16;
const HEADER = MAGIC.length + SALT + IV;
const CHUNK = 256 * 1024;
export const MAX_ENCRYPTED = MAX_BACKUP + HEADER + TAG;

export function checkPassword(password: string): void {
  const characters = password.trim().replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, '*');
  requireThat(password.length <= 128 && characters.length >= 10 && !/[\uD800-\uDFFF]/.test(characters) &&
    !/[\u0000-\u001f]/.test(password),
    '请输入 10 至 128 位密码，首尾空格不计入最低长度。');
}

async function backupKey(password: string, salt: Uint8Array): Promise<cryptoFramework.SymKey> {
  const secret = encode(password);
  try {
    if (canIUse('SystemCapability.Security.CryptoFramework.Kdf') &&
      canIUse('SystemCapability.Security.CryptoFramework.Key.SymKey')) {
      const spec: cryptoFramework.PBKDF2Spec = {
        algName: 'PBKDF2', password: secret, salt: salt, iterations: 600000, keySize: 32
      };
      const derived = await cryptoFramework.createKdf('PBKDF2|SHA256').generateSecret(spec);
      try {
        return await cryptoFramework.createSymKeyGenerator('AES256').convertKey(derived);
      } finally { derived.data.fill(0); }
    }
    throw new UserError('设备不支持备份密钥派生。');
  } catch (e) {
    throw operationError(e as Error, '系统未能生成备份密钥。');
  } finally { secret.fill(0); }
}

// One GCM operation for the whole file. Never parse or expose update() output until doFinal() succeeds.
async function transform(data: Uint8Array, password: string, header: Uint8Array, decrypt: boolean): Promise<Uint8Array> {
  const key = await backupKey(password, header.slice(MAGIC.length, MAGIC.length + SALT));
  let output = new Uint8Array(0);
  try {
    if (canIUse('SystemCapability.Security.CryptoFramework.Cipher')) {
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec', iv: {data: header.slice(HEADER - IV)}, aad: {data: header},
        authTag: {data: decrypt ? data.slice(data.length - TAG) : new Uint8Array(TAG)}
      };
      const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
      await cipher.init(decrypt ? cryptoFramework.CryptoMode.DECRYPT_MODE : cryptoFramework.CryptoMode.ENCRYPT_MODE,
        key, params);
      const end = data.length - (decrypt ? TAG : 0);
      output = new Uint8Array(decrypt ? end - HEADER : end + HEADER + TAG);
      if (!decrypt) output.set(header);
      let position = decrypt ? 0 : HEADER;
      for (let i = decrypt ? HEADER : 0; i < end; i += CHUNK) {
        const chunk = data.slice(i, Math.min(end, i + CHUNK));
        try {
          const result = i + CHUNK < end ? await cipher.update({data: chunk}) : await cipher.doFinal({data: chunk});
          if (result && result.data) {
            try {
              output.set(result.data, position);
              position += result.data.length;
            } finally { if (decrypt) result.data.fill(0); }
          }
        } finally { if (!decrypt) chunk.fill(0); }
      }
      requireThat(position === output.length, '备份数据不完整。');
      return output;
    }
    throw new UserError('设备不支持此备份的加密方式。');
  } catch (e) {
    output.fill(0);
    throw operationError(e as Error, decrypt ? '密码错误或备份已损坏，请检查后重试。' : '系统未能完成加密，未导出备份。');
  } finally { key.clearMem(); }
}

export async function sealBackup(text: string, password: string): Promise<ArrayBuffer> {
  checkPassword(password);
  if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
    const header = new Uint8Array(HEADER);
    header.set(encode(MAGIC));
    try {
      const random = await cryptoFramework.createRandom().generateRandom(SALT + IV);
      requireThat(random.data.length === SALT + IV, '无法生成备份随机数。');
      header.set(random.data, MAGIC.length);
    } catch (_) { throw new UserError('无法生成备份随机数，未导出备份。'); }
    const plain = encode(text);
    try {
      requireThat(plain.length > 0 && plain.length <= MAX_BACKUP, '加密内容不能为空或超过 64 MiB。');
      return (await transform(plain, password, header, false)).buffer as ArrayBuffer;
    } finally { plain.fill(0); }
  }
  throw new UserError('此设备不支持加密备份所需的随机数服务。');
}

export async function unsealBackup(file: ArrayBuffer, password: string): Promise<string> {
  checkPassword(password);
  requireThat(file.byteLength > HEADER + TAG && file.byteLength <= MAX_ENCRYPTED, '加密备份不完整或超过大小限制。');
  const bytes = new Uint8Array(file);
  requireThat(encode(MAGIC).every((n: number, index: number) => bytes[index] === n), '加密备份格式或版本不支持。');
  const plain = await transform(bytes, password, bytes.slice(0, HEADER), true);
  try {
    return decode(plain.buffer as ArrayBuffer);
  } finally { plain.fill(0); }
}
