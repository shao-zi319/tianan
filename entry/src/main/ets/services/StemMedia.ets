import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { StemImage } from '../model/Quiz';
import { UserError, operationError } from '../domain/Common';

function context(): common.UIAbilityContext {
  const ctx = AppStorage.get<common.UIAbilityContext>('tiananContext');
  if (!ctx) throw new UserError('无法访问应用文件目录');
  return ctx;
}

function pathOf(a: StemImage): string {
  if (!/^[a-f0-9]{64}$/.test(a.sha256)) throw new UserError('题图校验信息无效');
  return context().filesDir + '/blob-' + a.sha256;
}

export function pictureUri(a: StemImage): string {
  return fileUri.getUriFromPath(pathOf(a));
}

export async function chooseImages(count: number, album: boolean): Promise<string[]> {
  try {
    if (album) {
      const photos = new photoAccessHelper.PhotoViewPicker();
      const selected = await photos.select({MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: count});
      return selected.photoUris;
    }
    const documents = new picker.DocumentViewPicker(context());
    return documents.select({maxSelectNumber: count, fileSuffixFilters: ['图片|.jpg,.jpeg,.png,.webp']});
  } catch (e) { throw operationError(e as Error, '未能选取图片，请检查相册或文件是否可用。'); }
}

export async function compress(uri: string): Promise<ArrayBuffer> {
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      if (size <= 0 || size > 32 * 1048576) throw new UserError('请选择不超过 32 MiB 的有效图片。');
      const source = image.createImageSource(file.fd);
      try {
        const info = await source.getImageInfo();
        const w = info.size.width;
        const h = info.size.height;
        if (w <= 0 || h <= 0 || w*h > 64000000 || await source.getFrameCount() !== 1 ||
          !['image/png', 'image/jpeg', 'image/webp', 'image/heic', 'image/heif'].includes(info.mimeType)) {
          throw new UserError('请选用 PNG、JPEG、WebP 静态图片');
        }
        // Re-encode the selected bitmap, excluding original metadata from study backups.
        const ratio = Math.min(1, 2048 / Math.max(w, h));
        const pixels = await source.createPixelMap({desiredSize: {width: Math.max(1, Math.round(w*ratio)),
          height: Math.max(1, Math.round(h*ratio))}});
        const packer = image.createImagePacker();
        try {
          const options: image.PackingOption = {format: 'image/jpeg', quality: 90};
          const packed = deviceInfo.sdkApiVersion >= 13 ? await packer.packToData(pixels, options) : await packer.packing(pixels, options);
          if (packed.byteLength > 2048 * 1024) throw new UserError('压缩后图片仍过大，请裁剪图片');
          return packed;
        } finally { await pixels.release(); await packer.release(); }
      } finally { await source.release(); }
    } finally { await fs.close(file); }
  } catch (e) { throw operationError(e as Error, '无法处理图片，请检查文件格式或先缩小图片。'); }
}

export async function readInkPhoto(uri: string): Promise<image.PixelMap> {
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      if (size <= 0 || size > 32 * 1048576) throw new UserError('请选择不超过 32 MiB 的有效图片。');
      const source = image.createImageSource(file.fd);
      try {
        const info = await source.getImageInfo();
        const w = info.size.width, h = info.size.height;
        if (!w || !h || w * h > 64000000 || await source.getFrameCount() !== 1) {
          throw new UserError('请选择不超过 6400 万像素的静态图片。');
        }
        const ratio = Math.min(1, 1280 / Math.max(w, h));
        return await source.createPixelMap({desiredSize: {
          width: Math.max(1, Math.round(w * ratio)), height: Math.max(1, Math.round(h * ratio))
        }});
      } finally { await source.release(); }
    } finally { await fs.close(file); }
  } catch (e) { throw operationError(e as Error, '无法读取底图，请更换图片或先裁剪。'); }
}
