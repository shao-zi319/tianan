import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BankServer, bankURL, bankData, HEALTH, IMAGE } from '../domain/BankServer';
import { RemoteLibrary, BankTransport } from '../domain/RemoteLibrary';
import { RemotePreview } from '../domain/RemoteBank';
import { requireThat, UserError } from '../domain/Common';
import { StemImage } from '../model/Quiz';
import { sha256, encode, checkRoom, storeBlob, blobPath, loadBytes, imageInfo, MIB } from './Files';

function validation(server: BankServer): rcp.SecurityConfiguration {
  if (!server.ca) return { remoteValidation: 'system' };
  return { remoteValidation: {content: server.ca},
    certificatePinning: {kind: 'public-key', hashAlgorithm: 'SHA-256', publicKeyHash: server.pin} };
}

// The mobile.py gateway uses GET for health and JSON POST elsewhere. There are no
// discovery requests, redirects, cookies shared between servers or automatic retries.
class Gateway implements BankTransport {
  private active: rcp.Session | null = null;
  private stopped: boolean = false;
  begin(): void { this.stopped = false; }

  cancel(): void {
    this.stopped = true;
    try { this.active?.cancel(); } catch (_) {}
  }

  check(): void { requireThat(!this.stopped, '已取消题库请求。'); }

  async request(server: BankServer, path: string, token: string, body: string): Promise<Object> {
    this.check();
    const url = bankURL(server, path, token);
    const binary = path === IMAGE;
    const maximum = path === HEALTH ? 16384 : binary ? 2 * MIB : 8 * MIB;
    const chunks: Uint8Array[] = [];
    let size = 0;
    const headers: rcp.RequestHeaders = {
      'content-type': 'application/json', 'accept': binary ? 'image/*, application/json' : 'application/json',
      'X-Tianan-Images': '1', 'cache-control': 'no-store'
    };
    if (token) headers.authorization = 'Bearer ' + token;
    try {
      const session = rcp.createSession({headers: headers, requestConfiguration: {
        proxy: 'no-proxy', security: validation(server),
        transfer: {autoRedirect: false, timeout: { connectMs: 5000, transferMs: 15000 }}
      }});
      this.active = session;
      const receive = (part: ArrayBuffer): void => {
        if (this.stopped || size > maximum) return;
        size += part.byteLength;
        if (size > maximum) {
          try { session.cancel(); } catch (_) {}
        } else chunks.push(new Uint8Array(part.slice(0)));
      };
      const response = path === HEALTH ? await session.get(url, receive) : await session.post(url, body, receive);
      this.check();
      requireThat(size <= maximum, '题库响应过大，已停止接收。');
      const data = new Uint8Array(size);
      let offset = 0;
      for (const part of chunks) { data.set(part, offset); offset += part.length; }
      if (binary && response.statusCode === 200) return data.buffer as ArrayBuffer;
      return bankData(util.TextDecoder.create().decodeToString(data), response.statusCode);
    } catch (e) {
      this.check();
      if (e instanceof UserError) throw e;
      if (size > maximum) throw new UserError('题库响应过大，已停止接收。');
      const code = (e as BusinessError).code;
      if ([1007900035, 1007900060, 1007900077, 1007900090].includes(code)) {
        throw new UserError('无法验证 HTTPS 证书。请核对设备时间、证书域名或 IP，专用证书需同时提供签发证书与公钥指纹。');
      }
      if (code === 1007900028) throw new UserError('题库连接超时，请核对移动接口和端口。');
      throw new UserError('无法连接题库。请核对地址、证书和移动接口，勿填写管理后台地址。');
    } finally {
      try { this.active?.close(); } catch (_) {}
      this.active = null;
    }
  }
}

export class RemoteConnection extends RemoteLibrary {
  private gateway: Gateway;
  constructor(server: BankServer) {
    const gateway = new Gateway();
    super(server, gateway);
    this.gateway = gateway;
  }

  begin(): void { this.gateway.begin(); }
  cancel(): void { this.gateway.cancel(); }

  async login(name: string, password: string, register: boolean): Promise<void> {
    requireThat(!!password && (!register || password.length >= 8 && password.length <= 128 && !!password.trim()),
      register ? '请设置 8 至 128 位密码。' : '请输入密码。');
    const bytes = encode(password);
    try { await this.signIn(name, await sha256(bytes.buffer as ArrayBuffer), register); }
    finally { bytes.fill(0); }
  }

  private async cached(img: StemImage): Promise<boolean> {
    try {
      const path = blobPath(img.sha256);
      if (!await fs.access(path)) return false;
      const bytes = await loadBytes(path, img.size);
      if (bytes.byteLength !== img.size || await sha256(bytes) !== img.sha256) return false;
      await this.inspect(bytes, img);
      return true;
    } catch (_) { return false; }
  }

  private async inspect(bytes: ArrayBuffer, img: StemImage): Promise<void> {
    const meta = await imageInfo(bytes);
    requireThat(meta.mimeType === img.mime && meta.size.width === img.width && meta.size.height === img.height,
      '题图尺寸或格式与目录不符，未导入本卷。');
  }

  async receiveImages(preview: RemotePreview, created: Set<string>, progress: (index: number) => void): Promise<void> {
    const required: StemImage[] = [];
    for (const img of preview.images) {
      this.gateway.check();
      if (!(await this.cached(img))) required.push(img);
    }
    if (required.length) await checkRoom(required.reduce((sum: number, img: StemImage) => sum + img.size, 0));
    let index = preview.images.length - required.length;
    for (const img of required) {
      progress(++index);
      const data = await this.image(preview, img);
      requireThat(await sha256(data) === img.sha256, '题图校验失败，请刷新目录后重试。');
      await this.inspect(data, img);
      this.gateway.check();
      // Content-addressed blobs are checked before the local paper transaction.
      let exists = false;
      try { exists = await fs.access(blobPath(img.sha256)); } catch (_) {}
      await storeBlob(img.sha256, data);
      if (!exists) created.add(img.sha256);
    }
    this.gateway.check();
  }
}
