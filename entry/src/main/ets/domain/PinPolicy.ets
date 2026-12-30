// Six digits, failure count and absolute end of cooldown are one system asset.
// No PIN strings or copies of this record go into workspace state.
export const PIN_LIMIT: number = 5;
const COOLDOWN: number = 60000;

export interface PinResult {
  allowed: boolean;
  wait: number;
  remaining: number;
}

export function validPin(value: string): boolean {
  return /^[0-9]{6}$/.test(value);
}

export function pinRecord(value: string): Uint8Array {
  if (!validPin(value)) throw new Error('需要六位数字');
  const bytes = new Uint8Array(15);
  for (let i = 0; i < 6; i++) bytes[i] = value.charCodeAt(i);
  return bytes;
}

export function verifyPin(record: Uint8Array, value: string, now: number): PinResult {
  if (!validPin(value) || record.length !== 15 || record[6] > PIN_LIMIT) throw new Error('凭据无效');
  const data = new DataView(record.buffer, record.byteOffset, record.byteLength);
  const until = data.getFloat64(7);
  if (!Number.isFinite(until) || until < 0 || (record[6] === PIN_LIMIT) !== (until > 0)) throw new Error('凭据无效');
  if (until > now) {
    // A change of the system clock must not strand the user for months.
    const ms = Math.min(COOLDOWN, until - now);
    data.setFloat64(7, now + ms);
    return { allowed: false, wait: Math.ceil(ms / 1000), remaining: 0 };
  }
  if (until > 0) record.fill(0, 6);
  let difference = 0;
  for (let i = 0; i < 6; i++) difference |= record[i] ^ value.charCodeAt(i);
  if (difference === 0) record.fill(0, 6);
  else record[6]++;
  if (record[6] === PIN_LIMIT) data.setFloat64(7, now + COOLDOWN);
  return { allowed: difference === 0, wait: record[6] === PIN_LIMIT ? COOLDOWN / 1000 : 0,
    remaining: PIN_LIMIT - record[6] };
}
