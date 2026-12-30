import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { UserError, operationError } from '../domain/Common';

const INVALID_WORD: string = '无法读取 Word 正文，请使用未加密的 DOCX，或导出为 PDF。';

// Read only word/document.xml. Never expand a user-supplied ZIP into the app directory.
async function documentXml(data: ArrayBuffer): Promise<ArrayBuffer> {
  const view = new DataView(data);
  let end = data.byteLength - 22;
  const min = Math.max(0, end - 65535);
  while (end >= min && view.getUint32(end, true) !== 0x06054b50) end--;
  if (end < min) throw new UserError(INVALID_WORD);
  const count = view.getUint16(end + 10, true);
  let p = view.getUint32(end + 16, true);
  const decoder = util.TextDecoder.create();
  for (let i = 0; i < count && p + 46 <= end; i++) {
    if (view.getUint32(p, true) !== 0x02014b50) break;
    const n = view.getUint16(p + 28, true);
    const next = p + 46 + n + view.getUint16(p + 30, true) + view.getUint16(p + 32, true);
    if (next > end) break;
    if (n === 17 && decoder.decodeToString(new Uint8Array(data, p + 46, n)) === 'word/document.xml') {
      const local = view.getUint32(p + 42, true);
      const method = view.getUint16(p + 10, true);
      const packed = view.getUint32(p + 20, true);
      const size = view.getUint32(p + 24, true);
      if (size > 4194304) throw new UserError('Word 正文过大，请拆分后重试。');
      if (!size || !packed || (view.getUint16(p + 8, true) & 1) !== 0 ||
        local + 30 > p || view.getUint32(local, true) !== 0x04034b50) break;
      const offset = local + 30 + view.getUint16(local + 26, true) + view.getUint16(local + 28, true);
      if (offset + packed > p || (method !== 8 && method !== 0)) break;
      const input = data.slice(offset, offset + packed);
      const output = method === 0 ? input : await inflateXml(input, size);
      if (output.byteLength !== size ||
        (await zlib.createChecksumSync().crc32(0, output) >>> 0) !== view.getUint32(p + 16, true)) break;
      return output;
    }
    p = next;
  }
  throw new UserError(INVALID_WORD);
}

async function inflateXml(input: ArrayBuffer, size: number): Promise<ArrayBuffer> {
  try {
    const zip = zlib.createZipSync();
    const output = new ArrayBuffer(size);
    const stream: zlib.ZStream = {nextIn: input, availableIn: input.byteLength, nextOut: output, availableOut: size};
    await zip.inflateInit2(stream, -15);
    try {
      const status = await zip.inflate(stream, zlib.CompressFlushMode.FINISH);
      if (status !== zlib.ReturnStatus.STREAM_END) throw new UserError(INVALID_WORD);
      return output;
    } finally { await zip.inflateEnd(stream); }
  } catch (e) { throw operationError(e as Error, 'Word 正文解压失败，请检查原件或重新导出 DOCX。'); }
}

export async function wordText(data: ArrayBuffer): Promise<string> {
  try {
    const xml = util.TextDecoder.create().decodeToString(new Uint8Array(await documentXml(data)));
    if (!xml.includes('<w:body') || /<!DOCTYPE|\uFFFD/.test(xml)) throw new UserError(INVALID_WORD);
    if (/<(?:w:(?:drawing|pict|object)|m:oMath)/.test(xml)) {
      throw new UserError('Word 含图片或公式对象，请导出 PDF 或选择照片，以免遗漏。');
    }
    const pieces: string[] = [];
    const tokens = /<w:t(?:\s[^>]*)?>([^<]*)<\/w:t>|<\/w:(p|tc)>|<w:(br|tab|cr)\b[^>]*>/g;
    let match = tokens.exec(xml);
    while (match) {
      pieces.push(match[1] !== undefined ? match[1] : match[2] === 'tc' || match[3] === 'tab' ? '\t' : '\n');
      match = tokens.exec(xml);
    }
    const text = pieces.join('').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
      .replace(/&apos;/g, "'").replace(/&amp;/g, '&').trim();
    if (!text) throw new UserError(INVALID_WORD);
    return text;
  } catch (e) {
    if (e instanceof UserError) throw e;
    throw new UserError(INVALID_WORD);
  }
}
