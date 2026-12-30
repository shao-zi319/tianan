import { Space, SCHEMA } from './Types';
import { requireThat, UserError } from './Common';
import { Directory, AssetEntry, expectedFiles, parseDirectory, PACKAGE_FORMAT, MAX_BACKUP } from './Integrity';

// ASCII header, UTF-8 JSON directory, then raw file bodies in directory order. No paths or decompression.
const MAGIC: string = 'Tianan-Offline/1\n';
const HEADER: number = MAGIC.length + 8 + 1 + 64 + 1;
export const ARCHIVE_LIMIT: number = 512 * 1048576;

export interface ArchiveCodec {
  encode: (text: string) => ArrayBuffer;
  decode: (bytes: ArrayBuffer) => string;
  digest: (bytes: ArrayBuffer) => Promise<string>;
}

export interface ArchiveIndex {
  header: ArrayBuffer;
  body: ArrayBuffer;
  files: AssetEntry[];
  size: number;
}

export interface ArchiveContents {
  directory: Directory;
  stamp: string;
}

function total(n: number, entries: AssetEntry[]): number {
  const size = HEADER + n + entries.reduce((count: number, item: AssetEntry) => count + item.size, 0);
  requireThat(size <= ARCHIVE_LIMIT, '备份超过 512 MiB，请分空间保存。');
  return size;
}

export async function archiveIndex(space: Space, codec: ArchiveCodec): Promise<ArchiveIndex> {
  const files: AssetEntry[] = [];
  expectedFiles(space).forEach((n: number, hash: string) => { files.push({digest: hash, size: n}); });
  const directory: Directory = {format: PACKAGE_FORMAT, schema: SCHEMA, space: space, files: files};
  const text = JSON.stringify(directory);
  requireThat(text.length <= MAX_BACKUP, '学习记录与清单超过 64 MiB，请分空间保存。');
  const body = codec.encode(text);
  requireThat(body.byteLength <= MAX_BACKUP, '学习记录与清单超过 64 MiB，请分空间保存。');
  const size = total(body.byteLength, files);
  parseDirectory(text);
  const stamp = await codec.digest(body);
  const header = codec.encode(MAGIC + String(body.byteLength).padStart(8, '0') + '\n' + stamp + '\n');
  requireThat(header.byteLength === HEADER, '本机无法生成备份清单。');
  return {header: header, body: body, files: files, size: size};
}

export async function writeArchive(index: ArchiveIndex, codec: ArchiveCodec,
  load: (item: AssetEntry) => Promise<ArrayBuffer>, write: (data: ArrayBuffer) => Promise<void>): Promise<void> {
  await write(index.header);
  await write(index.body);
  for (const item of index.files) {
    const bytes = await load(item);
    requireThat(bytes.byteLength === item.size && await codec.digest(bytes) === item.digest,
      '本机附件缺失或校验失败，请勿使用本次导出文件。');
    await write(bytes);
  }
}

export async function readArchive(size: number, codec: ArchiveCodec, read: (n: number) => Promise<ArrayBuffer>,
  visit: (s: Space, file: AssetEntry, data: ArrayBuffer) => Promise<void>, stamp: string = ''): Promise<ArchiveContents> {
  requireThat(size > HEADER && size <= ARCHIVE_LIMIT, '文件不完整或备份超过 512 MiB。');
  const header = codec.decode(await read(HEADER));
  const match = /^Tianan-Offline\/1\n([0-9]{8})\n([0-9a-f]{64})\n$/.exec(header);
  if (!match || header.length !== HEADER) throw new UserError('无法识别备份或版本过新，请检查文件。');
  const n = Number(match[1]);
  requireThat(n > 0 && n <= MAX_BACKUP && HEADER + n <= size, '备份清单大小异常。');
  requireThat(!stamp || match[2] === stamp, '预览后的备份内容已改变，请重新选择文件。');
  const body = await read(n);
  requireThat(body.byteLength === n && await codec.digest(body) === match[2], '备份清单校验不一致，请勿使用此文件。');
  const directory = parseDirectory(codec.decode(body));
  requireThat(total(n, directory.files) === size, '备份文件长度与清单不符。');
  for (const file of directory.files) {
    const bytes = await read(file.size);
    requireThat(bytes.byteLength === file.size && await codec.digest(bytes) === file.digest, '备份附件指纹错误。');
    await visit(directory.space, file, bytes);
  }
  return {directory: directory, stamp: match[2]};
}
