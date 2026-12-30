// Domain code has no HarmonyOS imports. The same rules run in the ArkUI app and host tests.
export class UserError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'UserError';
  }
}

export function requireThat(condition: boolean, message: string): void {
  if (!condition) throw new UserError(message);
}

// Keep actionable domain errors. Never surface SDK messages containing local paths or request bodies.
export function operationError(cause: Error, fallback: string): UserError {
  return cause instanceof UserError ? cause : new UserError(fallback);
}

export function messageOf(e: Error): string {
  return e instanceof UserError ? e.message : '操作未完成，请检查文件格式和设备存储空间。';
}

export function bytesOf(value: string): number {
  let length = 0;
  for (let i = 0; i < value.length; i++) {
    const c = value.charCodeAt(i);
    if (c < 128) length++;
    else if (c < 2048) length += 2;
    else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < value.length &&
      value.charCodeAt(i + 1) >= 0xDC00 && value.charCodeAt(i + 1) <= 0xDFFF) {
      length += 4;
      i++;
    } else length += 3;
  }
  return length;
}

let next: number = 0;
// Opaque local identifiers only. Never used as credentials or file names.
export function uid(kind: string): string {
  return kind + '_' + Date.now().toString(36) + '_' + (++next).toString(36) + '_' +
    Math.floor(Math.random() * 0xFFFFFFFF).toString(36);
}

export function copy<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T;
}

export function unique(values: string[]): string[] {
  return Array.from(new Set<string>(values));
}

export function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, Math.round(value)));
}

export function pad(value: number): string {
  return value.toString().padStart(2, '0');
}

export function dateKey(time: number = Date.now()): string {
  const d = new Date(time);
  return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
}

export function stamp(time: number): string {
  const d = new Date(time);
  return dateKey(time) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
}

// Use the next local midnight, since consecutive local days need not be exactly 24 hours apart.
export function untilNextDay(time: number = Date.now()): number {
  const next = new Date(time);
  next.setHours(24, 0, 0, 0);
  return Math.max(1, next.getTime() - time);
}

// Convert a local calendar date into an integer day. DST and timezone offsets never enter the difference.
export function dayNumber(s: string): number {
  return Date.UTC(Number(s.slice(0, 4)), Number(s.slice(5, 7)) - 1, Number(s.slice(8, 10))) / 86400000;
}

export function plusDays(day: string, n: number): string {
  return new Date((dayNumber(day) + n) * 86400000).toISOString().slice(0, 10);
}

export function validDay(day: string): boolean {
  return /^(19|20|21)\d\d-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/.test(day) && plusDays(day, 0) === day;
}

export function weekDay(day: string): number {
  return (new Date(dayNumber(day) * 86400000).getUTCDay() + 6) % 7;
}

export const WEEK: string[] = ['一', '二', '三', '四', '五', '六', '日'];
export function shortDay(day: string): string {
  return Number(day.slice(5, 7)) + '月' + Number(day.slice(8)) + '日 · 周' + WEEK[weekDay(day)];
}

export function proportion(n: number, total: number): string {
  return total > 0 ? Math.round(100 * n / total) + '%' : '—';
}

export function normalized(value: string): string {
  return value.trim().toLowerCase().replace(/[\s　]+/g, ' ');
}

export function brief(value: string, length: number = 68): string {
  const clean = value.replace(/\r/g, '').replace(/^\s*\|.*\|\s*$/gm, '')
    .replace(/^(?:#{1,6}\s+|>\s+)/gm, '').replace(/(\*\*|==|\x60)(.+?)\1/g, '$2')
    .replace(/\{\{img:[1-6]\}\}/g, '〔题图〕').replace(/<\/?(?:font|span|mark|sub|sup|u)\b[^>]*>/gi, '')
    .replace(/\$([^$\n]{1,320})\$/g, '$1').replace(/\\(?:text|mathrm)\{([^{}]*)\}/g, '$1')
    .replace(/\\frac\{([^{}]+)\}\{([^{}]+)\}/g, '($1)/($2)').replace(/\\,/g, ' ').replace(/\\times\b/g, '×')
    .replace(/\s+/g, ' ').trim() || '〔表格〕';
  if (!value.trim()) return '';
  if (clean.length <= length) return clean;
  const end = clean.charCodeAt(length - 1);
  return clean.slice(0, end >= 0xD800 && end <= 0xDBFF ? length - 1 : length) + '…';
}
