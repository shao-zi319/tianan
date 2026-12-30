import { fileIo as fs, picker, fileUri, statfs } from '@kit.CoreFileKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { pdfService } from '@kit.PDFKit';
import { UserError, requireThat, operationError } from '../domain/Common';
import { SourceDraft, analyzeSource } from '../domain/Library';
import { Source } from '../domain/Types';
import { StemImage } from '../model/Quiz';
import { chooseImages, compress } from './StemMedia';
import { wordText } from './WordText';

export const MIB: number = 1048576;
export interface SelectionFile { name: string; uri: string; }
export interface PreparedSource { draft: SourceDraft; bytes: ArrayBuffer; }

export function context(): common.UIAbilityContext {
  const ctx = AppStorage.get<common.UIAbilityContext>('tiananContext');
  if (!ctx) throw new UserError('无法访问应用文件夹。');
  return ctx;
}

export function blobPath(sha: string): string {
  requireThat(/^[a-f0-9]{64}$/.test(sha), '无效文件指纹。');
  return context().filesDir + '/blob-' + sha;
}

export function encode(text: string): Uint8Array {
  return util.TextEncoder.create().encodeInto(text);
}

export function decode(data: ArrayBuffer): string {
  const text = util.TextDecoder.create().decodeToString(new Uint8Array(data));
  requireThat(!!text.trim() && !/[\u0000\uFFFD]/.test(text), '请使用有效的 UTF-8 文本文件。');
  return text;
}

export async function sha256(bytes: ArrayBuffer): Promise<string> {
  if (canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) {
    try {
      const md = cryptoFramework.createMd('SHA256');
      await md.update({data: new Uint8Array(bytes)});
      let hex = '';
      (await md.digest()).data.forEach((n: number) => { hex += n.toString(16).padStart(2, '0'); });
      return hex;
    } catch (_) { throw new UserError('本机无法完成文件指纹校验，请检查系统服务。'); }
  }
  throw new UserError('此设备不支持资料导入与备份所需的文件指纹校验。');
}

export async function selectFiles(filter: string, count: number = 1): Promise<SelectionFile[]> {
  const uris = await new picker.DocumentViewPicker(context()).select({maxSelectNumber: count, fileSuffixFilters: [filter]});
  return uris.map((uri: string): SelectionFile => { return { name: new fileUri.FileUri(uri).name, uri: uri }; });
}

export async function loadBytes(path: string, max: number): Promise<ArrayBuffer> {
  try {
    const file = await fs.open(path, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      requireThat(size > 0 && size <= max, '文件为空或超过 ' + Math.round(max / MIB) + ' MiB，请分批处理。');
      const bytes = new ArrayBuffer(size);
      requireThat(await fs.read(file.fd, bytes) === size, '文件读取不完整。');
      return bytes;
    } finally { await fs.close(file); }
  } catch (e) { throw operationError(e as Error, '文件不可读或已移走。请确认原文件可用，必要时重新选择。'); }
}

async function writeAll(path: string, bytes: ArrayBuffer, create: boolean): Promise<void> {
  try {
    const file = await fs.open(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC | (create ? fs.OpenMode.CREATE : 0));
    try {
      requireThat(await fs.write(file.fd, bytes) === bytes.byteLength, '没有写入完整文件，请检查设备空间。');
      await fs.fsync(file.fd);
    } finally { await fs.close(file); }
  } catch (e) { throw operationError(e as Error, '写入文件失败，请检查保存位置和可用空间。'); }
}

export async function saveDestination(name: string): Promise<string> {
  const filename = name.replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_').slice(0, 200);
  const uris = await new picker.DocumentViewPicker(context()).save({newFileNames: [filename]});
  return uris[0] || '';
}

export async function saveBytes(name: string, bytes: ArrayBuffer): Promise<boolean> {
  const uri = await saveDestination(name);
  if (!uri) return false;
  await writeAll(uri, bytes, false);
  return true;
}

export async function saveText(name: string, text: string): Promise<boolean> {
  return saveBytes(name, encode(text).buffer as ArrayBuffer);
}

export async function checkRoom(size: number): Promise<void> {
  try {
    const space = await statfs.getFreeSize(context().filesDir);
    requireThat(space > size + MIB * 4, '可用空间不足，请释放空间后再导入。');
  } catch (e) { throw operationError(e as Error, '无法确认设备剩余空间，请检查存储状态后再试。'); }
}

export async function storeBlob(digest: string, bytes: ArrayBuffer): Promise<void> {
  const path = blobPath(digest);
  requireThat((await sha256(bytes)) === digest, '文件校验失败，未写入。');
  await checkRoom(bytes.byteLength);
  const temp = path + '.part';
  try {
    await writeAll(temp, bytes, true);
    await fs.rename(temp, path);
  } catch (e) {
    try { await fs.unlink(temp); } catch (_) {}
    throw e as Error;
  }
}

export async function original(src: Source): Promise<ArrayBuffer> {
  const bytes = await loadBytes(blobPath(src.digest), 16 * MIB);
  requireThat((await sha256(bytes)) === src.digest, '本地原件校验失败，请从备份恢复。');
  return bytes;
}

export async function imageInfo(bytes: ArrayBuffer, ink: boolean = false): Promise<image.ImageInfo> {
  try {
    requireThat(bytes.byteLength <= (ink ? 3 : 2) * MIB, ink ? '笔迹图片过大。' : '题图超过 2 MiB。');
    const source = image.createImageSource(bytes);
    try {
      const info = await source.getImageInfo();
      requireThat(['image/jpeg', 'image/png'].includes(info.mimeType) && (await source.getFrameCount()) === 1 &&
        info.size.width > 0 && info.size.height > 0 && info.size.width <= 2048 && info.size.height <= 2048, ink ? '笔迹图片格式或尺寸无效。' : '题图格式或尺寸无效。');
      return info;
    } finally { await source.release(); }
  } catch (e) { throw operationError(e as Error, '图片内容无效或编码不受支持。'); }
}

export async function selectImage(album: boolean): Promise<StemImage | undefined> {
  const uris = await chooseImages(1, album);
  if (!uris.length) return undefined;
  const bytes = await compress(uris[0]);
  const meta = await imageInfo(bytes);
  const digest = await sha256(bytes);
  await storeBlob(digest, bytes);
  return { id: 'img_' + digest.slice(0, 32), width: meta.size.width, height: meta.size.height,
    mime: meta.mimeType, size: bytes.byteLength, sha256: digest };
}

type LocalPdf = (data: ArrayBuffer) => Promise<string[]>;

async function pdfPages(data: ArrayBuffer, fallback?: LocalPdf): Promise<string[]> {
  requireThat(decode(data.slice(0, 5)) === '%PDF-', '无效 PDF 文件。');
  if (deviceInfo.sdkApiVersion < 23 || !canIUse('SystemCapability.OfficeService.PDFService.Core')) {
    if (fallback) return fallback(data);
    throw new UserError('本机系统暂不支持 PDF 文字提取，可改用 TXT 或 Markdown。');
  }
  const temp = context().cacheDir + '/reading-' + util.generateRandomUUID() + '.pdf';
  const pages: string[] = [];
  let stage = '生成临时副本';
  let doc: pdfService.PdfDocument | undefined = undefined;
  try {
    await writeAll(temp, data, true);
    stage = '启动系统 PDF 服务';
    doc = new pdfService.PdfDocument();
    stage = '打开文档';
    const result = doc.loadDocument(temp);
    requireThat(result === pdfService.ParseResult.PARSE_SUCCESS, '请使用未加密且完整的 PDF。');
    stage = '读取页数';
    const count = doc.getPageCount();
    requireThat(count > 0 && count <= 500, 'PDF 应为 1 至 500 页，请按章节拆分。');
    let n = 0;
    for (let i = 0; i < count; i++) {
      stage = '提取第 ' + (i + 1) + ' 页';
      let text = '';
      try {
        const page = doc.getPage(i);
        try {
          if (deviceInfo.sdkApiVersion >= 23) text = page.getTextContent() || '';
        } finally { page.release(); }
      } catch (_) { text = '\uFFFD'; }
      n += text.length;
      requireThat(n <= 1500000, 'PDF 正文超过 150 万字，请按章节拆分。');
      pages.push(text);
      if (i % 8 === 7) await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 1); });
    }
    if (fallback && !pages.some((p: string) => p.trim().length > 0 && !p.includes('\uFFFD'))) {
      return fallback(data);
    }
    return pages;
  } catch (e) {
    if (e instanceof UserError) throw e;
    if (fallback) return fallback(data);
    throw new UserError('PDF ' + stage + '失败，请检查文件或改用 Markdown。');
  } finally {
    try { doc?.releaseDocument(); } catch (_) {}
    try { await fs.unlink(temp); } catch (_) {}
  }
}

export async function prepareSource(name: string, data: ArrayBuffer, fallback?: LocalPdf): Promise<PreparedSource> {
  const kind = name.slice(name.lastIndexOf('.') + 1).toLowerCase();
  requireThat(['pdf', 'docx', 'md', 'txt', 'csv', 'json'].includes(kind), '请选择支持的文件。');
  requireThat(data.byteLength <= 16 * MIB, '单个资料文件最多 16 MiB。');
  await checkRoom(data.byteLength * 2);
  const pages = kind === 'pdf' ? await pdfPages(data, fallback) : [kind === 'docx' ? await wordText(data) : decode(data)];
  const draft = analyzeSource(name, kind, await sha256(data), data.byteLength, pages);
  return { draft: draft, bytes: data };
}
