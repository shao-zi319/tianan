import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

export function readLocal(dir: string, name: string): string {
  if (!dir) return '';
  try { return fs.readTextSync(dir + '/' + name); } catch (_) { return ''; }
}
export function writeLocal(dir: string, name: string, content: string): void {
  if (!dir) throw new Error('Missing app directory');
  const path = dir + '/' + name;
  const temp = path + '.tmp';
  let opened = false;
  try {
    const file = fs.openSync(temp, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    opened = true;
    try {
      // Truncating the temporary file is sufficient for an empty value (e.g. sign-out).
      if (content.length > 0) {
        const bytes = util.TextEncoder.create().encodeInto(content);
        if (!bytes || !bytes.byteLength || fs.writeSync(file.fd, bytes.buffer, {length: bytes.byteLength}) !== bytes.byteLength) {
          throw new Error('Incomplete local write');
        }
      }
    } finally {
      fs.closeSync(file);
    }
    fs.renameSync(temp, path);
  } catch (error) {
    if (opened) {
      try { fs.unlinkSync(temp); } catch (_) { /* Preserve the original write error. */ }
    }
    throw error as Error;
  }
}
export function bankName(id: string): string { return 'bank-' + encodeURIComponent(id) + '.json'; }
