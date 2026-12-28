export interface BankSummary {
  code?: string;
  canPractice?: boolean;
  id: string;
  title: string;
  desc: string;
  count: number;
  version: string;
  access: string;
  subjectId?: string;
  subjectName?: string;
  archiveName?: string;
  sectionType?: string;
  sectionTitle?: string;
  order?: number;
}
export interface StudyMark {
  bank: string;
  version: string;
  qid: string;
  stem: string;
  title: string;
  kind: string;
  question?: Question;
}

export interface MarkGroup {
  subject: string;
  sources: number;
  items: StudyMark[];
}

// A course may appear in more than one semester. Use its display name within
// the current major and retain the original paper and question IDs for opening.
export function groupMarks(marks: StudyMark[], banks: BankSummary[], kind: string): MarkGroup[] {
  const subjects = new Map<string, string>();
  banks.forEach((bank: BankSummary) => subjects.set(bank.id, subjectName(bank)));
  const groups = new Map<string, MarkGroup>();
  const counted = new Set<string>();
  marks.forEach((mark: StudyMark) => {
    if (mark.kind !== kind) return;
    const subject = subjects.get(mark.bank);
    if (!subject) return;
    let group = groups.get(subject);
    if (!group) {
      group = { subject: subject, sources: 0, items: [] };
      groups.set(subject, group);
    }
    if (!counted.has(mark.bank)) {
      counted.add(mark.bank);
      group.sources++;
    }
    group.items.push(mark);
  });
  return Array.from(groups.values());
}

export interface SubjectGroup {
  id: string;
  title: string;
  archiveName?: string;
  banks: BankSummary[];
}
export interface StemImage {
  id: string;
  width: number;
  height: number;
  size: number;
  mime: string;
  sha256: string;
  alt?: string;
}
export interface Question { stemImages?: StemImage[]; id: string; type: string; stem: string; options: string[]; answer: string[]; analysis: string; reference?: string; answerSource?: string; }
export interface Bank { id: string; title: string; version: string; questions: Question[]; }
export interface CatalogResponse {
  schemaVersion?: number;
  codesVersion?: string;
  banks?: BankSummary[];
  subjects?: SubjectGroup[];
}
export function subjectId(b: BankSummary): string {
  return b.subjectId || (b.id.startsWith('chemeng_') ? 'chemical_engineering' : 'other');
}
export function subjectName(b: BankSummary): string {
  const name = b.archiveName || b.subjectName || '';
  const title = name.replace(/^(?:[0-9]{6}_)+/, '')
    .replace(/^\d{4}[-–—]\d{4}\s*第[一二12]学期\s*[-–—_]\s*/, '').trim();
  return title || (subjectId(b) === 'chemical_engineering' ? '化工原理' : '其他科目');
}
export function paperTitle(b: BankSummary): string {
  const title = b.sectionTitle || b.title;
  const prefix = subjectName(b) + ' · ';
  return title.startsWith(prefix) ? title.slice(prefix.length) : title;
}
export function sectionKind(b: BankSummary): string {
  return b.sectionType || (b.id.includes('_ch') ? 'chapter' : b.title.includes('测试') ? 'assessment' : 'other');
}
export function subjectGroups(banks: BankSummary[]): SubjectGroup[] {
  const groups = new Map<string, SubjectGroup>();
  banks.forEach((b: BankSummary) => {
    const id = subjectId(b);
    let g = groups.get(id);
    if (!g) {
      g = { id: id, title: subjectName(b), archiveName: b.archiveName, banks: [] };
      groups.set(id, g);
    }
    g.banks.push(b);
  });
  const result = Array.from(groups.values());
  result.forEach((g: SubjectGroup) => {
    g.banks.sort((a: BankSummary, b: BankSummary) => (a.order ?? 10000) - (b.order ?? 10000));
  });
  return result;
}
export interface BankResponse { bank: Bank; }
export interface PaperScore {
  bankId: string;
  bankCode: string;
  version?: string;
  correct: number;
  total: number;
  graded?: number;
}
export interface Attempt extends PaperScore {
  title: string;
  date: string;
  attemptId: string;
}

// Keep the original score log intact when permissions hide some of its rows.
export function visibleAttempts(log: Attempt[], banks: BankSummary[]): Attempt[] {
  const allowed = new Map<string, string>();
  banks.forEach((b: BankSummary) => {
    if (b.code && b.canPractice) allowed.set(b.code, b.id);
  });
  return log.filter((a: Attempt) => !!a && !!a.bankId && (allowed.get(a.bankCode) === a.bankId ||
    !a.bankCode && a.bankId.startsWith("local-collection:")));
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

interface StoredImages { key: string; digests: string[]; }

// A local image may belong to several downloaded papers, accounts or majors.
export function updateImageIndex(key: string, questions: Question[], raw: string,
  save: (data: string) => boolean, remove: (digest: string) => void): void {
  const rows: StoredImages[] = raw ? JSON.parse(raw) as StoredImages[] : [];
  const previous = rows.find((row: StoredImages) => row.key === key);
  const keep = rows.filter((row: StoredImages) => row.key !== key);
  const digests = new Set<string>();
  questions.forEach((q: Question) => {
    q.stemImages?.forEach((a: StemImage) => { digests.add(a.sha256); });
  });
  if (!previous && !digests.size) return;
  if (digests.size) keep.push({key: key, digests: Array.from(digests)});
  if (!save(JSON.stringify(keep)) || !previous) return;
  const used = new Set<string>();
  keep.forEach((row: StoredImages) => row.digests.forEach((value: string) => { used.add(value); }));
  previous.digests.forEach((value: string) => {
    if (/^[a-f0-9]{64}$/.test(value) && !used.has(value)) remove(value);
  });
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
export function validBank(bank: Bank, item: BankSummary): boolean {
  return !!bank && bank.id === item.id && bank.version === item.version && Array.isArray(bank.questions) &&
    bank.questions.length === item.count && bank.questions.length > 0 && bank.questions.every((q: Question) => questionValid(q));
}
