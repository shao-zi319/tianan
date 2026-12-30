import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { UserError, operationError, requireThat } from '../domain/Common';
import { packageParts, documentPages } from '../domain/DocumentText';

const INVALID_WORD: string = '无法读取 Word 正文，请使用未加密的 DOCX，或导出为 PDF。';

const INVALID_PART: string = '文档条目损坏、加密或超过大小限制，请检查原件。';

function text(data: ArrayBuffer): string {
  return util.TextDecoder.create().decodeToString(new Uint8Array(data));
}

function reader(data: ArrayBuffer): (path: string) => Promise<string> {
  const parts = packageParts(data, text);
  let remaining = 24 * 1048576;
  let compressed = 24 * 1048576;
  return async (path: string): Promise<string> => {
    const part = parts.get(path);
    if (!part || !part.size || !part.packed || part.size > Math.min(remaining, 4194304) ||
      part.packed > Math.min(compressed, 5242880) || (part.method === 0 && part.packed !== part.size) ||
      (part.method !== 0 && part.method !== 8)) throw new UserError(INVALID_PART);
    remaining -= part.size;
    compressed -= part.packed;
    const input = data.slice(part.offset, part.offset + part.packed);
    const output = part.method === 0 ? input : await inflateXml(input, part.size);
    requireThat(output.byteLength === part.size &&
      (await zlib.createChecksumSync().crc32(0, output) >>> 0) === part.crc, INVALID_PART);
    return text(output);
  };
}

export async function packagedPages(kind: string, data: ArrayBuffer): Promise<string[]> {
  try {
    return await documentPages(kind, reader(data));
  } catch (e) { throw operationError(e as Error, INVALID_PART); }
}

async function inflateXml(input: ArrayBuffer, size: number): Promise<ArrayBuffer> {
  try {
    const zip = zlib.createZipSync();
    const output = new ArrayBuffer(size);
    const stream: zlib.ZStream = {nextIn: input, availableIn: input.byteLength, nextOut: output, availableOut: size};
    await zip.inflateInit2(stream, -15);
    try {
      const status = await zip.inflate(stream, zlib.CompressFlushMode.FINISH);
      if (status !== zlib.ReturnStatus.STREAM_END) throw new UserError(INVALID_PART);
      return output;
    } finally { await zip.inflateEnd(stream); }
  } catch (e) { throw operationError(e as Error, INVALID_PART); }
}

export async function wordText(data: ArrayBuffer, notes?: string[]): Promise<string> {
  try {
    const xml = await reader(data)('word/document.xml');
    if (!xml.includes('<w:body') || /<!DOCTYPE|\uFFFD/.test(xml)) throw new UserError(INVALID_WORD);
    const mixed = /<(?:w:(?:drawing|pict|object)|m:oMath)/.test(xml);
    const pieces: string[] = [];
    const tokens = /<w:t(?:\s[^<>]*)?>([^<]*)<\/w:t>|<\/w:(p|tc)>|<w:(br|tab|cr)\b[^<>]*>|<(w:drawing|w:pict|w:object|m:oMath)\b/g;
    let match = tokens.exec(xml);
    while (match) {
      pieces.push(match[4] ? '〔对象见原件〕' : match[1] !== undefined ? match[1] :
        match[2] === 'tc' || match[3] === 'tab' ? '\t' : '\n');
      match = tokens.exec(xml);
    }
    const text = pieces.join('').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
      .replace(/&apos;/g, "'").replace(/&amp;/g, '&').trim();
    if (!text.replace(/〔对象见原件〕/g, '').trim()) throw new UserError(INVALID_WORD);
    if (mixed) {
      if (!notes) throw new UserError('Word 含图片或公式对象，请导出 PDF 或选择照片，以免遗漏。');
      notes.push('Word 中的图片、嵌入对象和公式仅标明位置，请查看原件。');
    }
    return text;
  } catch (e) {
    if (e instanceof UserError) throw e;
    throw new UserError(INVALID_WORD);
  }
}
