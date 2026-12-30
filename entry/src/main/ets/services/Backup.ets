import { saveArchive, openArchive } from './ArchiveFiles';
import { checkPassword, MAX_ENCRYPTED, sealBackup, unsealBackup } from './EncryptedBackup';
import { recoverJobs } from '../domain/Jobs';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Space, SCHEMA, Edition, Job } from '../domain/Types';
import { StemImage } from '../model/Quiz';
import { dateKey, bytesOf, requireThat, uid, copy, operationError } from '../domain/Common';
import { AssetEntry, FileRecord, Payload, Envelope, parsePackage, parsePayload, expectedFiles, PACKAGE_FORMAT,
  MAX_BACKUP, MAX_ASSETS } from '../domain/Integrity';
import { checkRoom, context, blobPath, storeBlob, imageInfo, selectFiles, loadBytes,
  encode, decode, saveBytes, saveText, sha256, MIB } from './Files';

// The backup only accepts a learning space. No settings object, asset-store alias, or provider secret is serialized.
export async function backupText(s: Space): Promise<string> {
  const space = copy(s);
  const manifest = expectedFiles(space);
  let size = 0;
  manifest.forEach((n: number) => { size += n; });
  requireThat(size <= MAX_ASSETS, '附件合计超过 32 MiB，可改用普通 .tianan 格式，注意该格式未加密。');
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
  // A literal replacement character in a note must not be mistaken for a UTF-8 decoding failure.
  const result = JSON.stringify(envelope).replace(/\uFFFD/g, '\\uFFFD');
  requireThat(bytesOf(result) <= MAX_BACKUP, 'JSON 备份超过 64 MiB，可改用普通 .tianan 格式，注意该格式未加密。');
  return result;
}

export async function exportBackup(s: Space, legacy: boolean = false, password?: string): Promise<boolean> {
  if (password !== undefined) {
    checkPassword(password);
    const encrypted = await sealBackup(await backupText(s), password);
    return saveBytes('题岸-' + dateKey() + '.tiananx', encrypted);
  }
  if (!legacy) return saveArchive(s);
  return saveText(s.title + '-' + dateKey() + '.tianan.json', await backupText(s));
}

export interface BackupPreview {
  space: Space;
  count: number;
  uri: string;
  stamp: string;
  legacy?: Payload;
}

function images(s: Space): Map<string, StemImage> {
  const pictures = new Map<string, StemImage>();
  s.questions.forEach((q: Edition) => q.stemImages?.forEach((a: StemImage) => pictures.set(a.sha256, a)));
  return pictures;
}

async function checkPicture(asset: StemImage | undefined, bytes: ArrayBuffer): Promise<void> {
  if (!asset) return;
  const meta = await imageInfo(bytes);
  requireThat(meta.size.width === asset.width && meta.size.height === asset.height &&
    meta.mimeType === asset.mime, '备份题图信息不一致。');
}

async function checkInk(space: Space): Promise<void> {
  const decoder = new util.Base64Helper();
  for (const note of space.notes) {
    if (!note.ink) continue;
    const bytes = await decoder.decode(note.ink.slice(note.ink.indexOf(',') + 1));
    const info = await imageInfo(bytes.buffer as ArrayBuffer, true);
    requireThat(info.mimeType === 'image/png', '笔记手写图片格式错误。');
  }
  for (const session of space.sessions) {
    for (const item of session.items) {
      if (!item.ink) continue;
      const bytes = await decoder.decode(item.ink.slice(item.ink.indexOf(',') + 1));
      const info = await imageInfo(bytes.buffer as ArrayBuffer, true);
      requireThat(info.mimeType === 'image/png', '作答笔迹格式错误。');
    }
  }
}

export async function readBackup(onLocked: (uri: string) => void): Promise<BackupPreview | undefined> {
  const paths = await selectFiles('题岸 Offline 备份|.tianan,.json,.tiananx');
  if (!paths.length) return undefined;
  const uri = paths[0].uri;
  if (paths[0].name.toLowerCase().endsWith('.tiananx')) {
    onLocked(uri);
    return undefined;
  }
  if (paths[0].name.toLowerCase().endsWith('.tianan')) {
    let pictures: Map<string, StemImage> | undefined = undefined;
    const data = await openArchive(uri, '', async (s: Space, file: AssetEntry, bytes: ArrayBuffer): Promise<void> => {
      if (!pictures) pictures = images(s);
      await checkPicture(pictures.get(file.digest), bytes);
    });
    const directory = data.directory;
    await checkInk(directory.space);
    return {space: directory.space, count: directory.files.length, uri: uri, stamp: data.stamp};
  }
  return previewJson(decode(await loadBytes(uri, MAX_BACKUP)));
}

export async function readEncryptedBackup(uri: string, password: string): Promise<BackupPreview> {
  checkPassword(password);
  const bytes = await loadBytes(uri, MAX_ENCRYPTED);
  return previewJson(await unsealBackup(bytes, password));
}

async function previewJson(text: string): Promise<BackupPreview> {
  const envelope = parsePackage(text);
  requireThat((await sha256(encode(envelope.payload).buffer as ArrayBuffer)) === envelope.sha256, '备份校验不一致，请勿使用此文件。');
  const payload = parsePayload(envelope.payload);
  const decoder = new util.Base64Helper();
  const pictures = images(payload.space);
  for (const row of payload.files) {
    const data = await decoder.decode(row.base64);
    requireThat(data.byteLength === row.size && await sha256(data.buffer as ArrayBuffer) === row.digest, '备份附件指纹错误。');
    await checkPicture(pictures.get(row.digest), data.buffer as ArrayBuffer);
  }
  await checkInk(payload.space);
  return {space: payload.space, count: payload.files.length, uri: '', stamp: '', legacy: payload};
}

export async function restoreBackup(preview: BackupPreview): Promise<Space> {
  let size = 0;
  expectedFiles(preview.space).forEach((n: number) => { size += n; });
  await checkRoom(size + bytesOf(JSON.stringify(preview.space)) * 2);
  let s: Space;
  if (preview.legacy) {
    const decoder = new util.Base64Helper();
    for (const item of preview.legacy.files) {
      await storeBlob(item.digest, (await decoder.decode(item.base64)).buffer as ArrayBuffer);
    }
    s = copy(preview.legacy.space);
  } else {
    const archive = await openArchive(preview.uri, preview.stamp,
      (space: Space, item: AssetEntry, data: ArrayBuffer) => storeBlob(item.digest, data));
    s = archive.directory.space;
  }
  // A restored copy gets a new sandbox scope, while all internal edition, plan and source IDs stay stable.
  s.id = uid('space');
  recoverJobs(s);
  s.jobs.forEach((job: Job) => {
    job.profile = '';
  });
  return s;
}

// A file may be shared by restored copies. Only delete an orphan after considering every saved scope.
export function collectOrphans(kept: Set<string>, candidates?: Set<string>): number {
  try {
    let count = 0;
    for (const file of fs.listFileSync(context().filesDir)) {
      if (!/^blob-[a-f0-9]{64}$/.test(file) || kept.has(file.slice(5)) ||
        (candidates && !candidates.has(file.slice(5)))) continue;
      try {
        fs.unlinkSync(blobPath(file.slice(5)));
        count++;
      } catch (_) {}
    }
    return count;
  } catch (e) { throw operationError(e as Error, '未能确认本机附件列表，已停止清理。'); }
}
