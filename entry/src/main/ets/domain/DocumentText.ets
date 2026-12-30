import { requireThat, UserError } from './Common';

export const IMAGES: string[] = ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'];
export const DOCUMENTS: string[] = ['txt', 'md', 'pdf', 'docx', 'csv', 'json', 'pptx', 'epub', 'srt', 'vtt'].concat(IMAGES);
export const PAGE_FORMATS: string[] = ['pdf', 'pptx', 'epub', 'srt', 'vtt'].concat(IMAGES);

export function positionLabel(kind: string, page: number): string {
  if (IMAGES.includes(kind)) return '原图';
  if (kind === 'pptx') return '第 ' + page + ' 张幻灯片';
  if (kind === 'epub') return '第 ' + page + ' 节';
  if (kind === 'srt' || kind === 'vtt') return '第 ' + page + ' 条字幕';
  return '第 ' + page + (kind === 'pdf' ? ' 页' : ' 段');
}

const BAD_PACKAGE: string = '文件结构无效或超出限制。请重新导出未加密的文档。';
export interface PackedSection {
  path: string;
  method: number;
  offset: number;
  packed: number;
  size: number;
  crc: number;
}

type Decode = (data: ArrayBuffer) => string;
type ReadPart = (path: string) => Promise<string>;

function safePath(path: string): boolean {
  return path.length <= 1024 && !!path && !/[\\:\0-\x1f]/.test(path) &&
    path.split('/').every((s: string) => !!s && s !== '.' && s !== '..');
}

// Directory only. Neither a path from the archive nor a relationship target is
// ever opened as a file or URI. Selected parts are decompressed in memory.
export function packageParts(data: ArrayBuffer, decode: Decode): Map<string, PackedSection> {
  const view = new DataView(data);
  let end = data.byteLength - 22;
  const min = Math.max(0, end - 65535);
  while (end >= min && view.getUint32(end, true) !== 0x06054b50) end--;
  requireThat(end >= min && end + 22 + view.getUint16(end + 20, true) === data.byteLength, BAD_PACKAGE);
  const count = view.getUint16(end + 10, true);
  const directory = view.getUint32(end + 16, true);
  requireThat(count > 0 && count <= 10000 && view.getUint32(end + 4, true) === 0 &&
    count === view.getUint16(end + 8, true) && directory + view.getUint32(end + 12, true) === end, BAD_PACKAGE);
  let p = directory;
  const parts = new Map<string, PackedSection>();
  for (let i = 0; i < count; i++) {
    requireThat(p + 46 <= end && view.getUint32(p, true) === 0x02014b50, BAD_PACKAGE);
    const length = view.getUint16(p + 28, true);
    const next = p + 46 + length + view.getUint16(p + 30, true) + view.getUint16(p + 32, true);
    requireThat(length > 0 && length <= 4096 && next <= end, BAD_PACKAGE);
    const path = decode(data.slice(p + 46, p + 46 + length));
    const local = view.getUint32(p + 42, true);
    requireThat(local + 30 <= directory && view.getUint32(local, true) === 0x04034b50 &&
      view.getUint16(local + 26, true) === length, BAD_PACKAGE);
    const method = view.getUint16(p + 10, true);
    const packed = view.getUint32(p + 20, true);
    const size = view.getUint32(p + 24, true);
    const offset = local + 30 + length + view.getUint16(local + 28, true);
    requireThat(offset + packed <= directory && view.getUint16(local + 8, true) === method &&
      !(view.getUint16(p + 8, true) & 1) && !(view.getUint16(local + 6, true) & 1) &&
      decode(data.slice(local + 30, local + 30 + length)) === path, BAD_PACKAGE);
    requireThat(safePath(path.replace(/\/$/, '')) && !path.includes('\uFFFD') && !parts.has(path), BAD_PACKAGE);
    if (!path.endsWith('/')) {
      parts.set(path, {path: path, method: method, offset: offset, packed: packed, size: size,
        crc: view.getUint32(p + 16, true)});
    }
    p = next;
  }
  requireThat(p === end, BAD_PACKAGE);
  return parts;
}

function entities(text: string): string {
  return text.replace(/&#(?:x[0-9a-f]{1,6}|\d{1,7});/gi, (ref: string) => {
    const hex = ref[2].toLowerCase() === 'x';
    const n = parseInt(ref.slice(hex ? 3 : 2, -1), hex ? 16 : 10);
    return n > 0 && n <= 0x10ffff && !(n >= 0xd800 && n <= 0xdfff) ? String.fromCodePoint(n) : '';
  }).replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'").replace(/&amp;/g, '&');
}

function checkXml(text: string): string {
  requireThat(!!text && !/<!ENTITY|<!DOCTYPE(?!\s+html\s*>)|\uFFFD|\0/i.test(text), BAD_PACKAGE);
  return text.replace(/<!--[\s\S]*?-->/g, '');
}

// Read only a small set of known XML elements. No document-specified scripts,
// relationships, entities, media, network loaders or stylesheets are executed.
function tags(text: string, pattern: RegExp): Map<string, string>[] {
  const out: Map<string, string>[] = [];
  const input = checkXml(text);
  let tag = pattern.exec(input);
  while (tag) {
    const fields = new Map<string, string>();
    const attributes = /([:\w-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
    let attr = attributes.exec(tag[0]);
    while (attr) {
      fields.set(attr[1], entities(attr[2] || attr[3] || ''));
      attr = attributes.exec(tag[0]);
    }
    out.push(fields);
    requireThat(out.length <= 10000, BAD_PACKAGE);
    tag = pattern.exec(input);
  }
  return out;
}

function localPath(dir: string, raw: string): string {
  const value = decodeURIComponent(raw.split('#')[0]).replace(/^\.\//, '');
  requireThat(safePath(value), BAD_PACKAGE);
  return dir + value;
}

function slideText(text: string): string {
  const xml = checkXml(text);
  requireThat(/<p:sld[\s>]/.test(xml), BAD_PACKAGE);
  const out: string[] = [];
  const pattern = /<a:t(?:\s[^>]*)?>([^<]*)<\/a:t>|<\/a:p>|<a:br\b[^>]*>/g;
  let token = pattern.exec(xml);
  while (token) {
    out.push(token[1] !== undefined ? entities(token[1]) : '\n');
    token = pattern.exec(xml);
  }
  return out.join('').trim();
}

function chapterText(text: string): string {
  const html = checkXml(text).replace(/<(script|style|head|svg|iframe|object)\b[^>]*>[\s\S]*?<\/\1\s*>/gi, ' ');
  const body = /<body\b[^>]*>([\s\S]*?)<\/body\s*>/i.exec(html);
  requireThat(!!body, BAD_PACKAGE);
  const value = body ? body[1] : '';
  return entities(value.replace(/\s+/g, ' ').replace(/<h[1-6]\b[^>]*>/gi, '\n\n# ')
    .replace(/<br\b[^>]*>|<\/(?:h[1-6]|p|li|tr|section|div|pre)>/gi, '\n\n')
    .replace(/<\/(?:td|th)>/gi, '\t').replace(/<[^>]*>/g, '')).trim();
}

async function slides(read: ReadPart): Promise<string[]> {
  const items = tags(await read('ppt/presentation.xml'), /<p:sldId\s[^>]*>/g);
  const rels = tags(await read('ppt/_rels/presentation.xml.rels'), /<Relationship\s[^>]*>/g);
  const paths = new Map<string, string>();
  for (const rel of rels) {
    const target = rel.get('Target') || '';
    const id = rel.get('Id') || '';
    if (!id || rel.get('TargetMode') === 'External') continue;
    if (/^(?:\/ppt\/)?slides\/slide[0-9]+\.xml$/.test(target)) {
      paths.set(id, target.startsWith('/') ? target.slice(1) : 'ppt/' + target);
    }
  }
  return items.map((item: Map<string, string>) => paths.get(item.get('r:id') || '') || '');
}

async function chapters(read: ReadPart): Promise<string[]> {
  const roots = tags(await read('META-INF/container.xml'), /<(?:\w+:)?rootfile\s[^>]*>/g);
  const file = localPath('', roots[0]?.get('full-path') || '');
  const pkg = await read(file);
  const items = tags(pkg, /<(?:\w+:)?item\s[^>]*>/g);
  const spine = tags(pkg, /<(?:\w+:)?itemref\s[^>]*>/g);
  const paths = new Map<string, string>();
  const dir = file.slice(0, file.lastIndexOf('/') + 1);
  for (const item of items) {
    const id = item.get('id') || '';
    const href = item.get('href') || '';
    if (id && /\.(?:x?html?|xht)(?:#.*)?$/i.test(href)) {
      try { paths.set(id, localPath(dir, href)); } catch (_) {}
    }
  }
  return spine.map((entry: Map<string, string>) => paths.get(entry.get('idref') || '') || '');
}

export async function documentPages(kind: string, read: ReadPart): Promise<string[]> {
  const deck = kind === 'pptx';
  const files = deck ? await slides(read) : await chapters(read);
  requireThat(files.length > 0 && files.length <= 500, '幻灯片或电子书目录须含 1 至 500 项。');
  const out: string[] = [];
  let total = 0;
  for (const item of files) {
    let page = '\uFFFD';
    if (item) {
      try {
        const data = await read(item);
        page = deck ? slideText(data) : chapterText(data);
      } catch (_) {}
    }
    total += page.length;
    requireThat(total <= 1500000, '正文超过 150 万字，请按章节拆分。');
    out.push(page);
  }
  if (!out.some((text: string) => text !== '\uFFFD')) throw new UserError(BAD_PACKAGE);
  return out;
}

export function subtitlePages(text: string): string[] {
  const out: string[] = [];
  const timing = /^((?:\d{1,3}:)?[0-5]\d:[0-5]\d[.,]\d{3})\s+-->\s+((?:\d{1,3}:)?[0-5]\d:[0-5]\d[.,]\d{3})(?:\s.*)?$/;
  for (const entry of text.replace(/\r\n?/g, '\n').split(/\n[ \t]*\n/)) {
    if (!entry.trim()) continue;
    const lines = entry.trim().split('\n');
    if (/^(?:WEBVTT|NOTE|STYLE|REGION)(?:\s|$)/.test(lines[0])) continue;
    const start = lines[0].includes('-->') ? 0 : 1;
    const time = timing.exec((lines[start] || '').trim());
    requireThat(!!time, '字幕时间轴无效，请使用标准 SRT 或 WebVTT。');
    const words = entities(lines.slice(start + 1).join('\n').replace(/<[^>\n]*>/g, '')).trim();
    if (time && words) out.push('# ' + time[1] + ' – ' + time[2] + '\n' + words);
    requireThat(out.length <= 5000, '字幕超过 5000 条，请分段导入。');
  }
  requireThat(out.length > 0, '没有找到带时间码的字幕。');
  return out;
}
