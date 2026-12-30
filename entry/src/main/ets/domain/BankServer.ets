import { requireThat, UserError } from './Common';
import { localHost } from './Model';

// No account, password or bearer token is part of the persisted gateway settings.
export interface BankServer { origin: string; ca: string; pin: string; }
export function noServer(): BankServer { return { origin: '', ca: '', pin: '' }; }

export const BANK_REPO: string = 'https://github.com/shao-zi319/tianan/tree/main/tianan-server';
export const TEST_ORIGIN: string = 'http://127.0.0.1:18767';

// Brackets keep the service port unambiguous. Zone identifiers and embedded IPv4 are not accepted.
function ipv6Literal(host: string): boolean {
  const raw = host.slice(1, -1);
  const parts = raw.split('::');
  if (parts.length > 2 || !/[1-9a-f]/.test(raw) || /^ff[0-9a-f]{2}:/.test(raw)) return false;
  let fields = 0;
  for (const part of parts) {
    if (!part) continue;
    const groups = part.split(':');
    if (!groups.every((g: string) => /^[0-9a-f]{1,4}$/.test(g))) return false;
    fields += groups.length;
  }
  return parts.length === 2 ? fields < 8 : fields === 8;
}

// A bare IP address uses the port in the server's deploy/nginx.conf. Explicit
// URLs retain their standard scheme port. API paths are always chosen by the app.
export function bankOrigin(raw: string, local: boolean = false): string {
  const value = raw.trim();
  if (value.toLowerCase().startsWith(BANK_REPO.toLowerCase())) {
    throw new UserError('这是服务端下载地址。请填写部署后手机或平板能访问的服务器 IP 或域名。');
  }
  const match = /^(?:(https?):\/\/)?([a-z0-9.-]+|\[[0-9a-f:]{2,39}\])(?::([1-9]\d{0,4}))?(?:\/api)?\/?$/i.exec(value);
  if (!match || value.length > 300) throw new UserError('请填写 IP 或域名，可带端口。IPv6 地址请用方括号括起。不要附加账号、参数或路径。');
  const protocol = (match[1] || 'https').toLowerCase();
  const host = match[2].toLowerCase();
  const labels = host.split('.');
  const ipv4 = /^[\d.]+$/.test(host);
  const ipv6 = host.startsWith('[');
  if (ipv6) {
    requireThat(ipv6Literal(host), '请检查方括号中的 IPv6 地址。');
  } else if (ipv4) {
    requireThat(labels.length === 4 && labels.every((s: string) => String(Number(s)) === s && Number(s) < 256) &&
      labels[0] !== '0' && Number(labels[0]) < 224, '请检查 IPv4 地址，使用四段十进制数字。');
  } else {
    requireThat(host.length <= 253 && labels.every((s: string) =>
      /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(s)) &&
      !/^(?:\d+|0x[0-9a-f]+)$/.test(labels[labels.length - 1]), '请检查域名或改用 IP 地址。');
  }
  const port = match[3] || (!match[1] && (ipv4 || ipv6) ? '8766' : '');
  requireThat(!port || Number(port) <= 65535, '端口应在 1 至 65535 之间。');
  requireThat(port !== '18770', '18770 是本机管理网页端口，请填写移动接口地址。');
  if (protocol === 'http') {
    requireThat(localHost(host) && local, '只允许主动开启的本机或私有网络 HTTP 测试。公网请使用 HTTPS。');
  }
  return protocol + '://' + host + (port ? ':' + port : '');
}

export function bankServer(raw: string, local: boolean = false, issuer: string = '', hash: string = ''): BankServer {
  const origin = bankOrigin(raw, local);
  const ca = issuer.trim().replace(/\r\n/g, '\n');
  const pin = hash.trim().replace(/^sha256\/\//i, '');
  if (ca || pin) {
    requireThat(origin.startsWith('https://'), '专用证书只能用于 HTTPS 服务。');
    requireThat(ca.length <= 16384 && /^-----BEGIN CERTIFICATE-----\n[A-Za-z0-9+/\n=]{128,}\n-----END CERTIFICATE-----$/.test(ca),
      '请提供单个 PEM 格式的公开签发证书 issuer.pem，不要导入私钥。');
    requireThat(/^[a-zA-Z0-9+/]{43}=$/.test(pin), '请提供 Base64 格式的 SHA-256 公钥指纹。');
  }
  return { origin: origin, ca: ca ? ca + '\n' : '', pin: pin };
}

export function readServerFile(text: string, saved: boolean = false): BankServer {
  let data: BankServer;
  try { data = JSON.parse(text.replace(/^\uFEFF/, '')) as BankServer; }
  catch (_) { throw new UserError('连接文件不是有效的 JSON。'); }
  requireThat(!!data && typeof data.origin === 'string' && typeof data.ca === 'string' &&
    typeof data.pin === 'string' && Object.keys(data).length === 3, '连接文件仅接受 origin、ca 和 pin，请勿添加登录信息。');
  return bankServer(data.origin, saved, data.ca, data.pin);
}

export function sameServer(a: BankServer, b: BankServer): boolean {
  return a.origin === b.origin && a.ca === b.ca && a.pin === b.pin;
}

export function bankUserName(value: string): string {
  const name = value.trim();
  requireThat(/^[\u4e00-\u9fffA-Za-z0-9_.-]{2,32}$/.test(name), '账号需为 2 至 32 位中文、字母、数字、点、下划线或短横线。');
  return name;
}

// Paths, methods and token requirements are intentionally closed. Never accept a URL from a response.
export const HEALTH: string = '/healthz';
export const LOGIN: string = '/api/account/login';
export const REGISTER: string = '/api/account/register';
export const ME: string = '/api/account/me';
export const SELECT: string = '/api/account/select';
export const LOGOUT: string = '/api/account/logout';
export const CATALOG: string = '/api/catalog';
export const OPEN: string = '/api/banks/open';
export const IMAGE: string = '/api/banks/image';

export function bankURL(server: BankServer, path: string, token: string): string {
  requireThat(sameServer(server, bankServer(server.origin, true, server.ca, server.pin)), '请重新保存题库地址。');
  requireThat([HEALTH, LOGIN, REGISTER, ME, SELECT, LOGOUT, CATALOG, OPEN, IMAGE].includes(path), '不支持的题库请求。');
  requireThat([HEALTH, LOGIN, REGISTER].includes(path) ? token === '' : /^[a-f0-9]{64}$/.test(token), '请重新登录题库。');
  return server.origin + path;
}

export class BankProblem extends UserError {
  code: number;
  constructor(code: number, message: string) {
    super(message);
    this.code = code;
  }
}

function failure(code: number, status: number): string {
  if (code === 2007 || status === 429) return '操作过于频繁，请稍后重试。';
  if (code === 2004) return '账号已停用，请联系题库管理员。';
  if (code === 2005 || code === 2006) return '登录已失效，请重新登录远端题库。';
  if (code === 2001 || code === 2002) return '账号或密码不正确，请核对题库地址和登录信息。';
  if (code === 2003) return '该账号已被使用，请直接登录或更换账号。';
  if (code === 3001) return '暂无题库使用权限，请联系管理员。';
  if (code === 3002 || code === 3003) return '请重新选择有效的学校和专业。';
  if (code === 3004 || code === 3005) return '账号无法操作此学校或专业，请联系管理员。';
  if (code === 3006) return '账号权限已变更，请刷新目录。';
  if (code === 4001 || code === 4003) return '试卷已变更或下架，请刷新目录后重试。';
  if (code === 4002 || status === 403) return '暂无本卷练习权限，请联系题库管理员。';
  if (code === 4004) return '试卷格式不兼容，请核对题图和服务端版本。';
  if (status === 404 || status === 405) return '未找到题岸移动接口，请检查地址和端口。';
  if (status >= 500) return '服务暂不可用，请检查移动接口和反向代理。';
  return '题库请求未成功，请检查服务版本与请求信息。';
}

interface Envelope { code: number; message: string; data: Object; }

// Do not display server text in errors. A reverse proxy could echo submitted credentials.
export function bankData(body: string, status: number): Object {
  if (status >= 300 && status < 400) throw new UserError('已阻止跳转，请直接填写最终的题库服务地址。');
  let result: Envelope;
  try { result = JSON.parse(body) as Envelope; }
  catch (_) { throw new UserError(status === 200 ? '未收到题岸格式的数据，请检查端口。' : failure(0, status)); }
  if (!result || !Number.isInteger(result.code) || typeof result.message !== 'string') {
    throw new UserError('返回格式不符合题岸移动接口。');
  }
  if (result.code !== 0 || status !== 200) throw new BankProblem(result.code, failure(result.code, status));
  requireThat(!!result.data && typeof result.data === 'object' && !Array.isArray(result.data), '题库响应缺少数据。');
  return result.data;
}
