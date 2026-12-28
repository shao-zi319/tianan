import { rcp } from '@kit.RemoteCommunicationKit';
import { DEBUG } from 'BuildProfile';
import { BusinessError } from '@kit.BasicServicesKit';
import { HTTPS_ORIGIN, GATEWAY_CA, PUBLIC_KEY_PIN } from './GatewayTarget';

export class ApiError extends Error {
  code: number;
  constructor(code: number, message: string) {
    super(message);
    this.code = code;
  }
}

interface Envelope<T> {
  code: number;
  message: string;
  data: T;
}

export function expired(error: Error): boolean {
  return error instanceof ApiError && [2004, 2005, 2006].includes(error.code);
}

export function problemText(error: Error): string {
  return error instanceof ApiError ? error.message : '操作未完成，请重试。';
}

export function gatewayOrigin(): string {
  if ((GATEWAY_CA && !PUBLIC_KEY_PIN) || (!GATEWAY_CA && PUBLIC_KEY_PIN)) {
    throw new ApiError(5002, '题岸服务证书配置不完整。');
  }
  if (/^https:\/\/[a-z0-9.-]+(:[0-9]{1,5})?$/i.test(HTTPS_ORIGIN)) return HTTPS_ORIGIN;
  if (DEBUG && !HTTPS_ORIGIN) return 'http://127.0.0.1:18767';
  throw new ApiError(5002, '请先配置题岸服务的 HTTPS 地址。');
}

function securitySettings(): rcp.SecurityConfiguration {
  if (GATEWAY_CA && PUBLIC_KEY_PIN) {
    return {
      remoteValidation: {content: GATEWAY_CA},
      certificatePinning: {kind: 'public-key', hashAlgorithm: 'SHA-256', publicKeyHash: PUBLIC_KEY_PIN}
    };
  }
  return {remoteValidation: 'system'};
}

export async function post<T>(path: string, token: string, body: string | ArrayBuffer = '{}',
  mime: string = 'application/json', binary: boolean = false): Promise<T> {
  const url = gatewayOrigin() + '/api/' + path;
  let session: rcp.Session | null = null;
  try {
    session = rcp.createSession({
      headers: {
        'content-type': mime, 'accept': binary ? 'image/*, application/json' : 'application/json', 'X-Tianan-Images': '1',
        'authorization': token ? 'Bearer ' + token : '', 'cache-control': 'no-store'
      },
      requestConfiguration: {
        security: securitySettings(),
        transfer: { autoRedirect: false, timeout: { connectMs: 5000, transferMs: 15000 } }
      }
    });
    const response = await session.post(url, body);
    if (response.body && response.body.byteLength > 8388608) throw new ApiError(5003, '服务响应过大。');
    if (binary && response.statusCode === 200 && response.body) return response.body as T;
    let result: Envelope<T>;
    try { result = JSON.parse(response.toString() || '{}') as Envelope<T>; }
    catch (_) { throw new ApiError(5003, '服务返回格式不正确。'); }
    if (!result || !Number.isInteger(result.code) || typeof result.message !== 'string') {
      throw new ApiError(5003, '服务返回格式不正确。');
    }
    if (result.code !== 0) throw new ApiError(result.code, result.message);
    if (response.statusCode !== 200 || !result.data) throw new ApiError(5003, '服务响应异常。');
    return result.data;
  } catch (error) {
    if (error instanceof ApiError) throw error;
    if ([1007900035, 1007900060, 1007900090].includes((error as BusinessError).code)) {
      throw new ApiError(5002, '无法验证服务器的安全连接，请核对设备时间或更新应用。');
    }
    throw new ApiError(5002, DEBUG && !HTTPS_ORIGIN ?
      '无法连接题岸服务，请检查电脑端服务和模拟器端口转发。' : '无法连接题岸服务，请检查网络后重试。');
  } finally {
    if (session) session.close();
  }
}
