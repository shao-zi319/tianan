import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { ModelProfile, endpoint } from '../domain/Model';
import { ModelReply, ReplyReader, httpMessage } from '../domain/Protocol';
import { UserError, requireThat } from '../domain/Common';

// Single transport boundary. No background checks, automatic redirects, response logging or alternate destinations.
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

  async send(p: ModelProfile, body: string, token: string, progress: (text: string) => void): Promise<ModelReply> {
    this.ensureActive();
    requireThat(endpoint(p.endpoint, p.local) === p.endpoint, '请重新保存正确的模型地址。');
    const decoder = util.TextDecoder.create();
    const reader = new ReplyReader();
    let size = 0;
    let last = 0;
    let failure = '';
    try {
      const headers: rcp.RequestHeaders = {
        'content-type': 'application/json', 'accept': 'application/json, text/event-stream', 'cache-control': 'no-store'
      };
      if (token) headers.authorization = 'Bearer ' + token;
      const session = rcp.createSession({ headers: headers, requestConfiguration: {
        proxy: 'no-proxy',
        transfer: { autoRedirect: false, timeout: { connectMs: Math.min(10000, p.timeout * 1000), transferMs: p.timeout * 1000 } }
      }});
      this.active = session;
      const response = await session.post(p.endpoint, body, (data: ArrayBuffer) => {
        if (failure || this.stopped) return;
        size += data.byteLength;
        if (size > 2097152) {
          failure = '响应超过 2 MiB，已停止接收。';
          try { session.cancel(); } catch (_) {}
          return;
        }
        try {
          reader.feed(decoder.decodeToString(new Uint8Array(data), { stream: true }));
          const now = Date.now();
          if (now - last >= 120) { progress(reader.preview(token)); last = now; }
        } catch (e) {
          failure = e instanceof UserError ? e.message : '流式回复解码失败。';
        }
      });
      this.ensureActive();
      if (response.statusCode !== 200) throw new UserError(httpMessage(response.statusCode));
      if (failure) throw new UserError(failure);
      reader.feed(decoder.decodeToString(new Uint8Array(0)));
      return reader.finish(token);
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
