import { fileIo as fs } from '@kit.CoreFileKit';
import { Space } from '../domain/Types';
import { AssetEntry } from '../domain/Integrity';
import { ArchiveCodec, ArchiveContents, archiveIndex, readArchive, writeArchive } from '../domain/Archive';
import { dateKey, requireThat, operationError } from '../domain/Common';
import { blobPath, decode, encode, loadBytes, saveDestination, sha256 } from './Files';

const codec: ArchiveCodec = {
  encode: (text: string): ArrayBuffer => encode(text).buffer as ArrayBuffer, decode: decode, digest: sha256
};

export async function saveArchive(space: Space): Promise<boolean> {
  try {
    const index = await archiveIndex(space, codec);
    const dest = await saveDestination(space.title + '-' + dateKey() + '.tianan');
    if (!dest) return false;
    const file = await fs.open(dest, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      await writeArchive(index, codec, (item: AssetEntry) => loadBytes(blobPath(item.digest), item.size),
        async (data: ArrayBuffer): Promise<void> => {
          requireThat(await fs.write(file.fd, data) === data.byteLength, '备份未写完，请检查存储空间并重新导出。');
        });
      await fs.fsync(file.fd);
      requireThat((await fs.stat(file.fd)).size === index.size, '备份文件写入不完整，请检查存储空间。');
      return true;
    } finally { await fs.close(file); }
  } catch (e) { throw operationError(e as Error, '备份写入失败，请检查保存位置和可用空间。请勿使用没有写完的文件。'); }
}

// Reopen on confirmation. Check the exact previewed directory again, including all referenced file bodies.
export async function openArchive(uri: string, stamp: string,
  visit: (s: Space, item: AssetEntry, data: ArrayBuffer) => Promise<void>): Promise<ArchiveContents> {
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      return await readArchive(size, codec, async (n: number): Promise<ArrayBuffer> => {
        const buffer = new ArrayBuffer(n);
        requireThat(await fs.read(file.fd, buffer) === n, '备份文件读取不完整。');
        return buffer;
      }, visit, stamp);
    } finally { await fs.close(file); }
  } catch (e) { throw operationError(e as Error, '无法完整读取备份，请检查文件是否仍在原位置并重新选择。'); }
}
