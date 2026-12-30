import asset from '@ohos.security.asset';
import { fileIo as fs } from '@kit.CoreFileKit';
import { context, encode } from './Files';
import { pinRecord, verifyPin, PinResult } from '../domain/PinPolicy';

// Only empty switch files live in the app sandbox. These switches are not
// included in portable study backups. Disabled installs never query the vault.
const PIN_MARKER: string = '/local-lock-enabled';
const MASK_MARKER: string = '/local-mask-enabled';
let saving: boolean = false;

function isOn(marker: string): boolean {
  try { return fs.accessSync(context().filesDir + marker); }
  catch (_) { return false; }
}

function setMarker(marker: string, value: boolean): void {
  const path = context().filesDir + marker;
  if (value) {
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
    fs.closeSync(file);
  } else {
    fs.unlinkSync(path);
  }
}

export function lockEnabled(): boolean { return isOn(PIN_MARKER); }
export function maskEnabled(): boolean { return isOn(MASK_MARKER); }
export function setMask(value: boolean): void { setMarker(MASK_MARKER, value); }

function selector(): asset.AssetMap {
  const item: asset.AssetMap = new Map();
  item.set(asset.Tag.ALIAS, encode('tianan-offline-local-pin-v1'));
  return item;
}

async function readRecord(): Promise<Uint8Array> {
  const query = selector();
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  const rows = await asset.query(query);
  if (rows.length !== 1) throw new Error('凭据不可用');
  return rows[0].get(asset.Tag.SECRET) as Uint8Array;
}

export async function enablePin(value: string, active: () => boolean): Promise<boolean> {
  if (saving || lockEnabled()) throw new Error('请重试');
  const bytes = pinRecord(value);
  saving = true;
  try {
    const item = selector();
    item.set(asset.Tag.SECRET, bytes);
    item.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
    item.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    item.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    await asset.add(item);
    // Activate only after a successful readback, leaving existing installations
    // unaffected if the device cannot provide the secure asset service.
    try {
      const saved = await readRecord();
      try {
        if (!verifyPin(saved, value, Date.now()).allowed) throw new Error('无法核验');
      } finally { saved.fill(0); }
      if (active()) {
        setMarker(PIN_MARKER, true);
        return true;
      }
    } finally {
      if (!lockEnabled()) {
        try { await asset.remove(selector()); } catch (_) {}
      }
    }
    return false;
  } finally { bytes.fill(0); saving = false; }
}

export async function authenticate(value: string, disable: boolean, active: () => boolean): Promise<PinResult> {
  if (saving || !lockEnabled()) throw new Error('请重试');
  saving = true;
  try {
    const bytes = await readRecord();
    try {
      const result = verifyPin(bytes, value, Date.now());
      const patch: asset.AssetMap = new Map();
      patch.set(asset.Tag.SECRET, bytes);
      await asset.update(selector(), patch);
      if (result.allowed && disable && active()) {
        // Finish this pair without yielding to a page hide, so a stale lock
        // screen cannot be recreated after the credential has been removed.
        setMarker(PIN_MARKER, false);
        try { asset.removeSync(selector()); }
        catch (_) {
          setMarker(PIN_MARKER, true);
          throw new Error('无法关闭保护');
        }
      }
      return result;
    } finally { bytes.fill(0); }
  } finally { saving = false; }
}
