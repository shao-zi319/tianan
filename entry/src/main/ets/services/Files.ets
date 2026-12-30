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
import { wordText, packagedPages } from './WordText';
import { IMAGES, DOCUMENTS, subtitlePages } from '../domain/DocumentText';
import { uniformDataStruct, unifiedDataChannel } from '@kit.ArkData';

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

function selected(uri: string): SelectionFile {
  requireThat(typeof uri === 'string' && /^file:\/\/(?:docs|media)\//.test(uri) && uri.length <= 4096,
    '仅支持本机文件和相册中的资料。');
  return {name: new fileUri.FileUri(uri).name, uri: uri};
}

export async function albumFiles(count: number): Promise<SelectionFile[]> {
  const uris = await chooseImages(count, true);
  return uris.map((uri: string) => selected(uri));
}

export function droppedFiles(event: DragEvent, count: number): SelectionFile[] {
  try {
    const records = event.getData().getRecords();
    requireThat(records.length > 0 && records.length <= count, '本次最多拖入 ' + count + ' 份文件。');
    return records.map((r: unifiedDataChannel.UnifiedRecord): SelectionFile => {
      if (deviceInfo.apiAvailable(15)) {
        if (r.getTypes().includes('general.file-uri')) {
          return selected((r.getEntry('general.file-uri') as uniformDataStruct.FileUri).oriUri);
        }
      }
      return selected((r as unifiedDataChannel.File).uri);
    });
  } catch (e) { throw operationError(e as Error, '无法接收文件，请通过文件选择器添加。'); }
}

export async function loadBytes(path: string, max: number): Promise<ArrayBuffer> {
  try {
    const file = await fs.open(path, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      requireThat(size > 0 && size <= max, '文件为空或超过 ' + (max < MIB ? Math.ceil(max / 1024) + ' KiB' : Math.round(max / MIB) + ' MiB') + '，请检查文件。');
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

export async function checkRoom(size: number, purpose: string = '导入'): Promise<void> {
  try {
    const space = await statfs.getFreeSize(context().filesDir);
    requireThat(space > size + MIB * 4, '可用空间不足，请释放空间后再' + purpose + '。');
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
  requireThat(DOCUMENTS.includes(kind), '请选择支持的文件。');
  requireThat(data.byteLength <= 16 * MIB, '单个资料文件最多 16 MiB。');
  await checkRoom(data.byteLength * 2);
  let pages: string[] = [];
  const notes: string[] = [];
  if (kind === 'pdf') pages = await pdfPages(data, fallback);
  else if (kind === 'pptx' || kind === 'epub') pages = await packagedPages(kind, data);
  else if (kind === 'docx') pages = [await wordText(data, notes)];
  else if (kind === 'srt' || kind === 'vtt') pages = subtitlePages(decode(data));
  else if (IMAGES.includes(kind)) {
    const pixels = await scaledImage(data);
    await pixels.release();
    pages = [''];
  } else pages = [decode(data)];
  const draft = analyzeSource(name, kind, await sha256(data), data.byteLength, pages);
  draft.source.warnings = draft.source.warnings.concat(notes);
  for (let start = 0; start < draft.chunks.length; start += 6) {
    const tasks: Promise<string>[] = [];
    for (let i = start; i < Math.min(start + 6, draft.chunks.length); i++) {
      tasks.push(sha256(encode(draft.chunks[i].text).buffer as ArrayBuffer));
    }
    const hashes = await Promise.all(tasks);
    hashes.forEach((hash: string, i: number) => { draft.chunks[start + i].hash = hash; });
  }
  return { draft: draft, bytes: data };
}

async function scaledImage(bytes: ArrayBuffer): Promise<image.PixelMap> {
  try {
    const source = image.createImageSource(bytes);
    try {
      const info = await source.getImageInfo();
      const w = info.size.width;
      const h = info.size.height;
      requireThat(w > 0 && h > 0 && w * h <= 64000000 && await source.getFrameCount() === 1 &&
        ['image/png', 'image/jpeg', 'image/webp', 'image/heic', 'image/heif'].includes(info.mimeType),
        '请选择不超过 6400 万像素的静态图片。');
      const ratio = Math.min(1, 2048 / Math.max(w, h));
      return await source.createPixelMap({desiredSize: {width: Math.max(1, Math.round(w * ratio)),
        height: Math.max(1, Math.round(h * ratio))}, desiredPixelFormat: image.PixelMapFormat.RGBA_8888});
    } finally { await source.release(); }
  } catch (e) { throw operationError(e as Error, '图片损坏或编码不受支持。'); }
}

// Decode only the requested page of a verified original, at a bounded
// resolution. Nothing here enables remote links, plugins or Web access.
export async function sourcePreview(src: Source, number: number): Promise<image.PixelMap> {
  const data = await original(src);
  if (IMAGES.includes(src.kind)) return scaledImage(data);
  const unavailable = '设备不支持本页预览，可导出原件对照并手动校订。';
  requireThat(src.kind === 'pdf' && canIUse('SystemCapability.OfficeService.PDFService.Core'), unavailable);
  const temp = context().cacheDir + '/compare-' + util.generateRandomUUID() + '.pdf';
  let doc: pdfService.PdfDocument | undefined = undefined;
  try {
    await writeAll(temp, data, true);
    doc = new pdfService.PdfDocument();
    requireThat(doc.loadDocument(temp) === pdfService.ParseResult.PARSE_SUCCESS &&
      Number.isInteger(number) && number >= 1 && number <= Math.min(doc.getPageCount(), 500), unavailable);
    const page = doc.getPage(number - 1);
    try {
      const w = page.getWidth();
      const h = page.getHeight();
      requireThat(w > 0 && h > 0 && w <= 30000 && h <= 30000, unavailable);
      const ratio = Math.min(3, 2048 / Math.max(w, h));
      const matrix = new pdfService.PdfMatrix();
      matrix.x = 0;
      matrix.y = 0;
      matrix.width = Math.max(1, Math.round(w * ratio));
      matrix.height = Math.max(1, Math.round(h * ratio));
      matrix.rotate = 0;
      return page.getAreaPixelMap(matrix, matrix.width, matrix.height, false, true);
    } finally { page.release(); }
  } catch (e) { throw operationError(e as Error, unavailable); }
  finally {
    try { doc?.releaseDocument(); } catch (_) {}
    try { await fs.unlink(temp); } catch (_) {}
  }
}
