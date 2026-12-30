export interface StemImage {
  id: string;
  width: number;
  height: number;
  size: number;
  mime: string;
  sha256: string;
  alt?: string;
}
export interface WrittenRule {
  form: string;
  unit: string;
  tolerance: string;
  digits: number;
}
export interface Question {
  stemImages?: StemImage[];
  id: string;
  type: string;
  stem: string;
  options: string[];
  answer: string[];
  analysis: string;
  reference?: string;
  answerSource?: string;
  written?: WrittenRule;
  aiOrigin?: string;
}

export function correct(picked: number[], expected: string[]): boolean {
  return picked.length === expected.length && expected.every((v: string) => picked.includes(v.charCodeAt(0) - 65));
}
export function toggle(picked: number[], option: number, multiple: boolean): number[] {
  if (picked.includes(option)) return picked.filter((v: number) => v !== option);
  return multiple ? picked.concat([option]) : [option];
}
export function objective(q: Question): boolean {
  return ['single', 'multiple', 'judge'].includes(q.type);
}
export function validImages(q: Question): boolean {
  const images = q.stemImages || [];
  if (!Array.isArray(images) || images.length > 6 || !images.every((a: StemImage) =>
    !!a && /^img_[a-f0-9]{32}$/.test(a.id) && /^[a-f0-9]{64}$/.test(a.sha256) &&
    ['image/jpeg', 'image/png'].includes(a.mime) && Number.isInteger(a.size) && a.size > 0 && a.size <= 2097152 &&
    a.width > 0 && a.width <= 2048 && a.height > 0 && a.height <= 2048)) return false;
  let rest = q.stem;
  for (let i = 1; i <= images.length; i++) rest = rest.split('{{img:' + i + '}}').join('');
  return !rest.includes('{{img:') && q.stem.split('{{img:').length <= 7;
}

export function questionValid(q: Question): boolean {
  if (!q || typeof q.id !== 'string' || typeof q.stem !== 'string' || (!q.stem.trim() && !q.stemImages?.length) || !validImages(q)) return false;
  if (q.type === 'fill' || q.type === 'short') {
    return typeof q.reference === 'string' && Array.isArray(q.answer) && q.answer.length === 0;
  }
  return objective(q) && Array.isArray(q.options) && q.options.length >= 2 &&
    q.options.every((v: string) => typeof v === 'string') && Array.isArray(q.answer) && q.answer.length > 0 &&
    (q.type === 'multiple' || q.answer.length === 1) &&
    q.answer.every((v: string, i: number) => typeof v === 'string' && /^[A-Z]$/.test(v) && v.charCodeAt(0) - 65 < q.options.length && q.answer.indexOf(v) === i);
}
