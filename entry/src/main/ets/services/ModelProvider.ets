import { VectorAnswer, decodeVectors } from '../domain/Embeddings';
import { catalogAddress, catalogStatus, decodeCatalog } from '../domain/ProviderCatalog';
import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { ModelProfile, endpoint } from '../domain/Model';
import { ModelReply, ReplyReader, httpMessage } from '../domain/Protocol';
import { UserError, requireThat } from '../domain/Common';

// Model transport boundary. No background checks, automatic redirects, response logging or alternate destinations.
export class ModelProvider {
  private active: rcp.Session | null = null;
  stopped: string = '';

  stop(pause: boolean = false): void {
    this.stopped = pause ? '已暂停' : '已取消';
    try { this.active?.cancel(); } catch (_) {}
  }

  ensureActive(): void {
    if (this.stopped) throw new UserError(this.stopped + '。已发出的请求仍可能计费。');
  }

  private connect(p: ModelProfile, token: string, accept: string): rcp.Session {
    this.ensureActive();
    requireThat(endpoint(p.endpoint, p.local, !!p.embedding) === p.endpoint, '请重新保存正确的模型地址。');
    const headers: rcp.RequestHeaders = {
      'content-type': 'application/json', 'accept': accept, 'cache-control': 'no-store, no-cache'
    };
    if (token) headers.authorization = 'Bearer ' + token;
    try {
      const session = rcp.createSession({ headers: headers, requestConfiguration: {
        proxy: 'no-proxy',
        transfer: { autoRedirect: false, timeout: { connectMs: Math.min(10000, p.timeout * 1000), transferMs: p.timeout * 1000 } }
      }});
      this.active = session;
      return session;
    } catch (_) {
      throw new UserError('无法建立模型连接，请检查网络设置后重试。');
    }
  }

  async listModels(p: ModelProfile, token: string): Promise<string[]> {
    const address = catalogAddress(p.endpoint, p.local);
    const decoder = util.TextDecoder.create();
    let source = '';
    let size = 0;
    const limit = 2097152;
    try {
      const session = this.connect(p, token, 'application/json');
      const response = await session.get(address, (data: ArrayBuffer) => {
        if (this.stopped || size > limit) return;
        size += data.byteLength;
        if (size > limit) {
          try { session.cancel(); } catch (_) {}
          return;
        }
        source += decoder.decodeToString(new Uint8Array(data), { stream: true });
      });
      this.ensureActive();
      if (response.statusCode !== 200) throw new UserError(catalogStatus(response.statusCode));
      requireThat(size <= limit, '模型列表超过 2 MiB，已停止接收。');
      return decodeCatalog(source + decoder.decodeToString(new Uint8Array(0)), token);
    } catch (e) {
      if (this.stopped) throw new UserError('已取消获取模型列表。');
      if (e instanceof UserError) throw e;
      if (size > limit) throw new UserError('模型列表超过 2 MiB，已停止接收。');
      const code = (e as BusinessError).code;
      if (code === 1007900028) throw new UserError('获取模型列表超时，请检查服务地址。');
      if (code === 1007900035 || code === 1007900060) throw new UserError('未能验证安全连接，请检查域名和证书。');
      throw new UserError('无法获取模型列表，请检查网络和接口地址。也可以手动填写模型 ID。');
    } finally {
      try { this.active?.close(); } catch (_) {}
      this.active = null;
    }
  }

  async send(p: ModelProfile, body: string, token: string, progress: (text: string) => void): Promise<ModelReply> {
    requireThat(!p.embedding, '不能通过向量接口发送对话。');
    const reader = new ReplyReader();
    let last = 0;
    await this.post(p, body, token, 'application/json, text/event-stream', (part: string) => {
      reader.feed(part);
      const now = Date.now();
      if (now - last >= 120) { progress(reader.preview(token)); last = now; }
    });
    return reader.finish(token);
  }

  async embed(p: ModelProfile, body: string, token: string, count: number): Promise<VectorAnswer> {
    requireThat(!!p.embedding, '请先选择向量连接。');
    let raw = '';
    await this.post(p, body, token, 'application/json', (part: string) => { raw += part; });
    return decodeVectors(raw, count, token);
  }

  private async post(p: ModelProfile, body: string, token: string, accept: string,
    receive: (part: string) => void): Promise<void> {
    this.ensureActive();
    const decoder = util.TextDecoder.create();
    let size = 0;
    let failure = '';
    try {
      const session = this.connect(p, token, accept);
      const response = await session.post(p.endpoint, body, (data: ArrayBuffer) => {
        if (failure || this.stopped) return;
        size += data.byteLength;
        if (size > 2097152) {
          failure = '响应超过 2 MiB，已停止接收。';
          try { session.cancel(); } catch (_) {}
          return;
        }
        try {
          receive(decoder.decodeToString(new Uint8Array(data), { stream: true }));
        } catch (e) {
          failure = e instanceof UserError ? e.message : '流式回复解码失败。';
        }
      });
      this.ensureActive();
      if (response.statusCode !== 200) throw new UserError(httpMessage(response.statusCode));
      if (failure) throw new UserError(failure);
      receive(decoder.decodeToString(new Uint8Array(0)));
    } catch (e) {
      this.ensureActive();
      if (e instanceof UserError) throw e;
      if (failure) throw new UserError(failure);
      const code = (e as BusinessError).code;
      if (code === 1007900028) throw new UserError('请求超时，服务端可能已经计费。');
      if (code === 1007900035 || code === 1007900060) throw new UserError('未能验证安全连接，请检查域名和证书。');
      if (size > 0) throw new UserError('传输中断，未保存不完整内容。重试可能重复计费。');
      throw new UserError('无法连接模型，请检查网络、地址与服务状态。请求不会自动重发。');
    } finally {
      try { this.active?.close(); } catch (_) {}
      this.active = null;
    }
  }
}
