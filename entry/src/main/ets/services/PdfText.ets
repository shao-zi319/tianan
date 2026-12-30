import { webview } from '@kit.ArkWeb';
import { util } from '@kit.ArkTS';
import { requireThat, UserError } from '../domain/Common';

// Surface only fixed operations in the isolated, network-blocked local document.
// No user file name, URL, extracted text or application object is injected into script source.
const NOT_READY: string = '本机 PDF 解析组件未能启动，请稍后重试，或导出为 TXT。';
const TIMEOUT: string = '提取 PDF 超时，请按章节拆分后重试。';

export class PdfText {
  controller: webview.WebviewController = new webview.WebviewController();
  ready: boolean = false;
  private active: number = 0;

  async extract(data: ArrayBuffer): Promise<string[]> {
    const request = ++this.active;
    const limit = Date.now() + 60000;
    let timer = 0;
    const timeout = new Promise<string[]>((_ok, reject) => {
      timer = setTimeout(() => { reject(new UserError(TIMEOUT)); }, 60000);
    });
    try {
      return await Promise.race([this.read(data, request, limit), timeout]);
    } catch (e) {
      if (e instanceof UserError) throw e;
      throw new UserError(NOT_READY);
    } finally {
      clearTimeout(timer);
      this.active++;
      if (this.ready) {
        try { this.controller.runJavaScript('clearPdf()').catch(() => {}); } catch (_) {}
      }
    }
  }

  // ArkWeb serializes the JavaScript return value as JSON, including string quotes.
  private async evaluate(code: string): Promise<string> {
    try {
      const raw = await this.controller.runJavaScript(code);
      const value = JSON.parse(raw) as string;
      requireThat(typeof value === 'string', NOT_READY);
      return value;
    } catch (_) { throw new UserError(NOT_READY); }
  }

  private async read(data: ArrayBuffer, request: number, limit: number): Promise<string[]> {
    for (let i = 0; i < 120 && !this.ready && request === this.active; i++) {
      await new Promise<void>((r: () => void) => { setTimeout(r, 50); });
    }
    requireThat(this.ready && request === this.active, NOT_READY);
    requireThat(await this.evaluate('beginPdf(' + data.byteLength + ')') === 'ok', NOT_READY);
    const encoder = new util.Base64Helper();
    const block = 192 * 1024;
    for (let i = 0; i < data.byteLength; i += block) {
      requireThat(request === this.active && Date.now() < limit, TIMEOUT);
      const text = await encoder.encodeToString(new Uint8Array(data, i, Math.min(data.byteLength - i, block)));
      requireThat(await this.evaluate('feedPdf(' + JSON.stringify(text) + ')') === 'ok', NOT_READY);
    }
    requireThat(await this.evaluate('submitPdf()') === 'ok', NOT_READY);
    let status = 'busy';
    while (status === 'busy') {
      requireThat(request === this.active && Date.now() < limit, TIMEOUT);
      await new Promise<void>((r: () => void) => { setTimeout(r, 65); });
      status = await this.evaluate('pdfStatus()');
    }
    if (status === 'pages') throw new UserError('PDF 应为 1 至 500 页，请按章节拆分。');
    if (status === 'long') throw new UserError('PDF 正文超过 150 万字，请按章节拆分。');
    if (status === 'locked') throw new UserError('PDF 需要密码，请先在本机解除加密。');
    const size = Number(status);
    requireThat(Number.isInteger(size) && size > 0 && size <= 9100000, '无法读取 PDF，请检查文件是否完整。');
    let text = '';
    while (text.length < size) {
      requireThat(request === this.active && Date.now() < limit, TIMEOUT);
      const part = await this.evaluate('pdfText(' + text.length + ')');
      requireThat(!!part && part.length <= 32768, '未读到完整 PDF 正文。');
      text += part;
    }
    const pages = JSON.parse(text) as string[];
    requireThat(Array.isArray(pages) && pages.length > 0 && pages.length <= 500 &&
      pages.every((page: string) => typeof page === 'string'), '无法识别 PDF 正文。');
    return pages;
  }
}
