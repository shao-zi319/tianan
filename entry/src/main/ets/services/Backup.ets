import { recoverJobs } from '../domain/Jobs';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Space, SCHEMA, Edition, Job } from '../domain/Types';
import { StemImage } from '../model/Quiz';
import { dateKey, bytesOf, requireThat, uid, copy } from '../domain/Common';
import { FileRecord, Payload, Envelope, parsePackage, parsePayload, expectedFiles, PACKAGE_FORMAT,
  MAX_BACKUP, MAX_ASSETS } from '../domain/Integrity';
import { checkRoom, context, blobPath, storeBlob, imageInfo, selectFiles, loadBytes,
  encode, decode, saveText, sha256, MIB } from './Files';

// The backup only accepts a learning space. No settings object, asset-store alias, or provider secret is serialized.
export async function backupText(s: Space): Promise<string> {
  const space = copy(s);
  const manifest = expectedFiles(space);
  let size = 0;
  manifest.forEach((n: number) => { size += n; });
  requireThat(size <= MAX_ASSETS, '附件合计超过 32 MiB，请先分别导出原件。');
  const files: FileRecord[] = [];
  const encoder = new util.Base64Helper();
  for (const digest of Array.from(manifest.keys())) {
    const data = await loadBytes(blobPath(digest), 16 * MIB);
    requireThat(data.byteLength === manifest.get(digest) && (await sha256(data)) === digest, '本地附件缺失或校验失败。');
    files.push({ digest: digest, size: data.byteLength, base64: await encoder.encodeToString(new Uint8Array(data)) });
  }
  const payload: Payload = { space: space, files: files };
  const text = JSON.stringify(payload);
  parsePayload(text);
  const envelope: Envelope = { format: PACKAGE_FORMAT, schema: SCHEMA, sha256: await sha256(encode(text).buffer as ArrayBuffer), payload: text };
  const result = JSON.stringify(envelope);
  requireThat(bytesOf(result) <= MAX_BACKUP, '空间备份超过 64 MiB，请单独导出大文件。');
  return result;
}

export async function exportBackup(s: Space): Promise<boolean> {
  return saveText(s.title + '-' + dateKey() + '.tianan.json', await backupText(s));
}

export async function readBackup(): Promise<Payload | undefined> {
  const paths = await selectFiles('题岸 Offline 备份|.json');
  if (!paths.length) return undefined;
  const envelope = parsePackage(decode(await loadBytes(paths[0].uri, MAX_BACKUP)));
  requireThat((await sha256(encode(envelope.payload).buffer as ArrayBuffer)) === envelope.sha256, '备份校验不一致，请勿使用此文件。');
  const payload = parsePayload(envelope.payload);
  const decoder = new util.Base64Helper();
  const pictures = new Map<string, StemImage>();
  payload.space.questions.forEach((q: Edition) => q.stemImages?.forEach((a: StemImage) => pictures.set(a.sha256, a)));
  for (const row of payload.files) {
    const data = await decoder.decode(row.base64);
    requireThat(data.byteLength === row.size && await sha256(data.buffer as ArrayBuffer) === row.digest, '备份附件指纹错误。');
    const asset = pictures.get(row.digest);
    if (asset) {
      const meta = await imageInfo(data.buffer as ArrayBuffer);
      requireThat(meta.size.width === asset.width && meta.size.height === asset.height &&
        meta.mimeType === asset.mime, '备份题图信息不一致。');
    }
  }
  for (const session of payload.space.sessions) {
    for (const item of session.items) {
      if (!item.ink) continue;
      const bytes = await decoder.decode(item.ink.slice(item.ink.indexOf(',') + 1));
      const info = await imageInfo(bytes.buffer as ArrayBuffer, true);
      requireThat(info.mimeType === 'image/png', '作答笔迹格式错误。');
    }
  }
  return payload;
}

export async function restoreBackup(payload: Payload): Promise<Space> {
  const size = payload.files.reduce((n: number, f: FileRecord) => n + f.size, 0);
  await checkRoom(size + bytesOf(JSON.stringify(payload.space)) * 2);
  const decoder = new util.Base64Helper();
  for (const item of payload.files) {
    await storeBlob(item.digest, (await decoder.decode(item.base64)).buffer as ArrayBuffer);
  }
  // A restored copy gets a new sandbox scope, while all internal edition, plan and source IDs stay stable.
  const s = copy(payload.space);
  s.id = uid('space');
  recoverJobs(s);
  s.jobs.forEach((job: Job) => {
    job.profile = '';
  });
  return s;
}

// A file may be shared by restored copies. Only delete an orphan after considering every saved scope.
export function collectOrphans(kept: Set<string>): number {
  let count = 0;
  for (const file of fs.listFileSync(context().filesDir)) {
    if (!/^blob-[a-f0-9]{64}$/.test(file) || kept.has(file.slice(5))) continue;
    try {
      fs.unlinkSync(blobPath(file.slice(5)));
      count++;
    } catch (_) {}
  }
  return count;
}
