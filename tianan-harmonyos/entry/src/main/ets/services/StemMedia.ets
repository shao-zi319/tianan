import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { ApiError, post } from './Gateway';
import { readLocal, writeLocal } from './Local';
import { Question, StemImage, validImages, updateImageIndex } from '../model/Quiz';

function context(): common.UIAbilityContext {
  const ctx = AppStorage.get<common.UIAbilityContext>('tiananContext');
  if (!ctx) throw new ApiError(5004, '无法访问应用文件目录');
  return ctx;
}

function pathOf(a: StemImage): string {
  if (!/^[a-f0-9]{64}$/.test(a.sha256)) throw new ApiError(4004, '题图校验信息无效');
  return context().filesDir + '/stem-' + a.sha256;
}

export function trackImages(key: string, questions: Question[]): void {
  const dir = context().filesDir;
  const name = 'stem-index.json';
  try {
    updateImageIndex(key, questions, readLocal(dir, name), (data: string): boolean => {
      writeLocal(dir, name, data);
      return true;
    }, (digest: string): void => {
      try { fs.unlinkSync(dir + '/stem-' + digest); } catch (_) {}
    });
  } catch (_) { /* Keep downloaded images if the cache index cannot be read or updated. */ }
}

export function pictureUri(a: StemImage): string {
  return fileUri.getUriFromPath(pathOf(a));
}

async function matches(a: StemImage, bytes: ArrayBuffer): Promise<boolean> {
  if (bytes.byteLength !== a.size) return false;
  const md = cryptoFramework.createMd('SHA256');
  await md.update({data: new Uint8Array(bytes)});
  let hex = '';
  (await md.digest()).data.forEach((n: number) => { hex += n.toString(16).padStart(2, '0'); });
  return hex === a.sha256;
}

async function cached(a: StemImage): Promise<boolean> {
  try {
    const file = await fs.open(pathOf(a), fs.OpenMode.READ_ONLY);
    try {
      if ((await fs.stat(file.fd)).size !== a.size) return false;
      const bytes = new ArrayBuffer(a.size);
      return (await fs.read(file.fd, bytes)) === a.size && await matches(a, bytes);
    } finally { await fs.close(file); }
  } catch (_) { return false; }
}

async function storeImage(a: StemImage, bytes: ArrayBuffer): Promise<void> {
  if (!await matches(a, bytes)) throw new ApiError(5003, '图片校验失败，请重试');
  const target = pathOf(a);
  const tmp = target + '.part';
  try {
    const file = await fs.open(tmp, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    try {
      if (await fs.write(file.fd, bytes) !== a.size) throw new Error('Incomplete image');
    } finally { await fs.close(file); }
    await fs.rename(tmp, target);
  } catch (_) {
    try { await fs.unlink(tmp); } catch (_) {}
    throw new ApiError(5004, '图片保存失败，请检查本机空间');
  }
}

async function readImage(token: string, path: string, payload: string, retry: number = 0): Promise<ArrayBuffer> {
  try {
    return await post<ArrayBuffer>(path, token, payload, 'application/json', true);
  } catch (e) {
    if (!(e instanceof ApiError) || e.code !== 2007 || retry >= 3) throw e as Error;
    await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 500 * (retry + 1)); });
    return readImage(token, path, payload, retry + 1);
  }
}

export async function syncImages(token: string, questions: Question[], code: string, parent: string,
  bank: string = '', version: string = '', progress: (s: string) => void = () => {}): Promise<void> {
  const unique = new Map<string, StemImage>();
  questions.forEach((q: Question) => {
    if (!validImages(q)) throw new ApiError(4004, '题干图片信息无效');
    q.stemImages?.forEach((a: StemImage) => { unique.set(a.id, a); });
  });
  const assets = Array.from(unique.values());
  let done = 0;
  let index = 0;
  const worker = async (): Promise<void> => {
    while (index < assets.length) {
      const a = assets[index++];
      if (!await cached(a)) {
        progress('正在下载题图 ' + done + ' / ' + assets.length);
        const payload = parent ? JSON.stringify({parent: parent, code: code, imageId: a.id}) :
          JSON.stringify({code: code, id: bank, version: version, imageId: a.id});
        const bytes = await readImage(token, parent ? 'admin/image/read' : 'banks/image', payload);
        await storeImage(a, bytes);
      }
      done++;
    }
  };
  try {
    await Promise.all([worker(), worker()]);
  } finally { index = assets.length; }
}

export async function chooseImages(count: number, album: boolean): Promise<string[]> {
  if (album) {
    const photos = new photoAccessHelper.PhotoViewPicker();
    const selected = await photos.select({MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
      maxSelectNumber: count});
    return selected.photoUris;
  }
  const documents = new picker.DocumentViewPicker(context());
  return documents.select({maxSelectNumber: count, fileSuffixFilters: ['图片|.jpg,.jpeg,.png,.webp']});
}

export async function compress(uri: string, forceJpeg: boolean = false): Promise<ArrayBuffer> {
  const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
  try {
    const source = image.createImageSource(file.fd);
    try {
      const info = await source.getImageInfo();
      const w = info.size.width;
      const h = info.size.height;
      if (w*h > 64000000 || await source.getFrameCount() !== 1 ||
        (!forceJpeg && !['image/png', 'image/jpeg', 'image/webp'].includes(info.mimeType))) {
        throw new ApiError(4004, '请选用 PNG、JPEG、WebP 静态图片');
      }
      const n = (await fs.stat(file.fd)).size;
      if (!forceJpeg && Math.max(w, h) <= 2048 && n > 0 && n <= 2048 * 1024) {
        const data = new ArrayBuffer(n);
        if (await fs.read(file.fd, data, {offset: 0}) === n) return data;
      }
      const ratio = Math.min(1, 2048 / Math.max(w, h));
      const pixels = await source.createPixelMap({desiredSize: {width: Math.max(1, Math.round(w*ratio)),
        height: Math.max(1, Math.round(h*ratio))}});
      const packer = image.createImagePacker();
      try {
        const packed = await packer.packing(pixels, {format: 'image/jpeg', quality: 90});
        if (packed.byteLength > 2048 * 1024) throw new ApiError(1005, '压缩后图片仍过大，请裁剪图片');
        return packed;
      } finally { await pixels.release(); await packer.release(); }
    } finally { await source.release(); }
  } finally { await fs.close(file); }
}

export async function uploadImage(token: string, parent: string, code: string, uri: string): Promise<StemImage> {
  const bytes = await compress(uri);
  const marker = 'TiananBoundary' + Date.now();
  const field = '--' + marker + '\r\nContent-Disposition: form-data; name="';
  const encoder = util.TextEncoder.create();
  const before = encoder.encodeInto(field + 'parent"\r\n\r\n' + parent + '\r\n' + field + 'code"\r\n\r\n' +
    code + '\r\n' + field + 'file"; filename="image"\r\nContent-Type: application/octet-stream\r\n\r\n');
  const after = encoder.encodeInto('\r\n--' + marker + '--\r\n');
  const body = new Uint8Array(before.length + bytes.byteLength + after.length);
  body.set(before);
  body.set(new Uint8Array(bytes), before.length);
  body.set(after, before.length + bytes.byteLength);
  const asset = await post<StemImage>('admin/image/upload', token, body.buffer, 'multipart/form-data; boundary=' + marker);
  const normalized = await readImage(token, 'admin/image/read',
    JSON.stringify({parent: parent, code: code, imageId: asset.id}));
  await storeImage(asset, normalized);
  return asset;
}

// The answer keeps a downsampled local bitmap. No stem upload or asset cache is involved.
export async function readInkPhoto(uri: string): Promise<image.PixelMap> {
  const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
  try {
    const source = image.createImageSource(file.fd);
    try {
      const info = await source.getImageInfo();
      const w = info.size.width, h = info.size.height;
      if (!w || !h || w * h > 64000000) throw new Error('Invalid image size');
      const ratio = Math.min(1, 1280 / Math.max(w, h));
      return await source.createPixelMap({desiredSize: {
        width: Math.max(1, Math.round(w * ratio)), height: Math.max(1, Math.round(h * ratio))
      }});
    } finally { await source.release(); }
  } finally { await fs.close(file); }
}
