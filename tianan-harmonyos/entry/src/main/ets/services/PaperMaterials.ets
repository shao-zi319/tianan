import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { PaperMaterial, ReviewError } from '../model/Review';
import { chooseImages, compress } from './StemMedia';
import { wordText } from './WordText';

export interface SelectedMaterial {
  uri: string;
  name: string;
  kind: string;
}

function documents(): picker.DocumentViewPicker {
  const context = AppStorage.get<common.UIAbilityContext>('tiananContext');
  if (!context) throw new ReviewError('无法打开文件选择器。');
  return new picker.DocumentViewPicker(context);
}

export async function chooseMaterials(album: boolean, count: number): Promise<SelectedMaterial[]> {
  const uris = album ? await chooseImages(count, true) : await documents().select({
    maxSelectNumber: count, fileSuffixFilters: ['试卷材料|.pdf,.docx,.txt,.md,.json,.csv,.jpg,.jpeg,.png,.webp']
  });
  return uris.map((uri: string): SelectedMaterial => {
    const name = new fileUri.FileUri(uri).name;
    const suffix = name.slice(name.lastIndexOf('.') + 1).toLowerCase();
    let kind = 'text';
    if (album || ['jpg', 'jpeg', 'png', 'webp'].includes(suffix)) kind = 'image';
    else if (suffix === 'pdf' || suffix === 'docx') kind = suffix;
    else if (!['md', 'txt', 'json', 'csv'].includes(suffix)) throw new ReviewError('请选择支持的文档格式。');
    return {uri: uri, name: name, kind: kind};
  });
}

async function readBytes(uri: string, max: number): Promise<ArrayBuffer> {
  const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
  try {
    const size = (await fs.stat(file.fd)).size;
    if (size < 1 || size > max) throw new ReviewError('文件为空或超过大小限制，请检查后分批导入。');
    const bytes = new ArrayBuffer(size);
    if (await fs.read(file.fd, bytes) !== size) throw new ReviewError('文件读取不完整，请重新选择。');
    return bytes;
  } finally { await fs.close(file); }
}

function decodeText(bytes: ArrayBuffer): string {
  const value = util.TextDecoder.create().decodeToString(new Uint8Array(bytes)).trim();
  if (!value || /[\u0000\uFFFD]/.test(value)) throw new ReviewError('请提供非空的 UTF-8 文本。');
  return value;
}

export async function loadMaterials(files: SelectedMaterial[], notes: string,
  active: () => boolean): Promise<PaperMaterial[]> {
  const result: PaperMaterial[] = [];
  const encoder = new util.Base64Helper();
  let textLeft = 131072;
  let binaryLeft = 8 * 1024 * 1024;
  if (notes.trim()) {
    textLeft -= util.TextEncoder.create().encodeInto(notes).length;
    result.push({kind: 'text', data: notes.trim()});
  }
  for (const file of files) {
    if (!active()) throw new ReviewError('已取消制卷。');
    if (file.kind === 'text') {
      const content = await readBytes(file.uri, textLeft);
      textLeft -= content.byteLength;
      result.push({kind: 'text', data: decodeText(content)});
      continue;
    }
    const bytes = file.kind === 'image' ? await compress(file.uri, true) : await readBytes(file.uri, binaryLeft);
    binaryLeft -= bytes.byteLength;
    if (binaryLeft < 0) throw new ReviewError('照片压缩后与文档合计超过 8 MiB，请减少材料。');
    if (file.kind === 'docx') {
      const text = await wordText(bytes);
      textLeft -= util.TextEncoder.create().encodeInto(text).length;
      if (textLeft < 0) throw new ReviewError('正文合计超过 128 KiB，请拆分材料。');
      result.push({kind: 'text', data: text});
      continue;
    }
    if (file.kind === 'pdf' && !decodeText(bytes.slice(0, 5)).startsWith('%PDF-')) {
      throw new ReviewError('PDF 文件格式无效。');
    }
    const mime = file.kind === 'image' ? 'image/jpeg' : 'application/pdf';
    const data = 'data:' + mime + ';base64,' + await encoder.encodeToString(new Uint8Array(bytes));
    result.push({kind: file.kind, data: data});
  }
  return result;
}

export async function chooseMarkdown(): Promise<string> {
  const files = await documents().select({maxSelectNumber: 1, fileSuffixFilters: ['题岸 Markdown|.md']});
  return files.length ? decodeText(await readBytes(files[0], 1048576)) : '';
}

export async function exportMarkdown(title: string, text: string): Promise<boolean> {
  const filename = title.replace(/[\\/:*?"<>|]/g, '_').slice(0, 64) + '.md';
  const files = await documents().save({newFileNames: [filename]});
  if (!files.length) return false;
  const file = await fs.open(files[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    const bytes = util.TextEncoder.create().encodeInto(text);
    if (await fs.write(file.fd, bytes.buffer, {length: bytes.byteLength}) !== bytes.byteLength) {
      throw new ReviewError('导出不完整，请检查目标位置的空间。');
    }
    return true;
  } finally { await fs.close(file); }
}
