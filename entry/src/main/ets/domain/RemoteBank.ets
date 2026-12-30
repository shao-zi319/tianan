import { Question, StemImage, questionValid } from '../model/Quiz';
import { Draft } from '../model/PaperImport';
import { current, Paper, Space, Topic } from './Types';
import { requireThat, UserError } from './Common';
import { checkImport, ImportCheck, importPaper, info } from './Bank';
import { classify, SECTIONS, suggestTopics } from './LocalCatalog';

export interface RemoteLabel { code: string; name: string; }
export interface RemoteSchool extends RemoteLabel { majors: RemoteLabel[]; }
export interface RemoteUser {
  id: string;
  username: string;
  role: string;
  active: boolean;
  school: string;
  major: string;
  revision: number;
}
export interface RemoteInfo { user: RemoteUser; schools: RemoteSchool[]; }
export interface RemoteSummary {
  id: string;
  code: string;
  title: string;
  desc?: string;
  version: string;
  count: number;
  sectionType?: string;
  canPractice: boolean;
}
export interface RemoteCourse extends RemoteLabel {
  termCode: string;
  termName: string;
  schoolName: string;
  major: string;
  majorName: string;
  banks: RemoteSummary[];
}
export interface RemoteCatalog { user: RemoteUser; courses: RemoteCourse[]; }
export interface OpenedPaper extends Draft { id: string; version: string; count?: number; access?: string; }
export interface RemotePreview {
  course: RemoteCourse;
  summary: RemoteSummary;
  space: string;
  scan: ImportCheck;
  images: StemImage[];
  topics: string[];
}

function label(v: string): boolean {
  return typeof v === 'string' && !!v.trim() && v.length <= 160 && !/[\u0000-\u001f\u007f]/.test(v);
}

function key(v: string): boolean {
  return typeof v === 'string' && /^[A-Za-z0-9_-]{1,100}$/.test(v);
}

function schoolCode(code: string): boolean {
  return typeof code === 'string' && /^S(?!000000)\d{6}$/.test(code);
}

function majorCode(code: string, school: string): boolean {
  return typeof code === 'string' && schoolCode(school) && code.startsWith(school + '-') &&
    /^M(?!000000)\d{6}$/.test(code.slice(8));
}

export function checkedUser(u: RemoteUser): RemoteUser {
  requireThat(!!u && typeof u.id === 'string' && /^[a-f0-9]{32}$/.test(u.id) && label(u.username) &&
    ['admin', 'school_admin', 'bank_admin', 'user', 'guest'].includes(u.role) && u.active === true &&
    Number.isSafeInteger(u.revision) && u.revision >= 0 &&
    ((u.school === '' && u.major === '') || majorCode(u.major, u.school)), '远端账号信息无效，请联系管理员。');
  return u;
}

export function checkedInfo(value: RemoteInfo, owner: string): RemoteInfo {
  requireThat(!!value && checkedUser(value.user).id === owner && Array.isArray(value.schools), '账号已变化，请重新登录。');
  const used = new Set<string>();
  for (const s of value.schools) {
    requireThat(!!s && schoolCode(s.code) && !used.has(s.code) && label(s.name) &&
      Array.isArray(s.majors) && s.majors.length > 0, '学校目录无效。');
    used.add(s.code);
    for (const m of s.majors) {
      requireThat(!!m && majorCode(m.code, s.code) && !used.has(m.code) && label(m.name), '专业目录无效。');
      used.add(m.code);
    }
  }
  return value;
}

export function hasProgram(info: RemoteInfo): boolean {
  return info.schools.some((s: RemoteSchool) => s.code === info.user.school &&
    s.majors.some((m: RemoteLabel) => m.code === info.user.major));
}

export function checkedCatalog(data: RemoteCatalog, user: RemoteUser): RemoteCourse[] {
  requireThat(!!data && checkedUser(data.user).id === user.id && data.user.major === user.major &&
    !!user.major && data.user.role !== 'guest' && Array.isArray(data.courses), '专业或账号已变更，请刷新目录。');
  const placements = new Set<string>();
  const shared = new Map<string, RemoteCourse>();
  const invalid = '课程目录格式有误，请检查服务端版本。';
  for (const course of data.courses) {
    requireThat(!!course && course.major === user.major && typeof course.termCode === 'string' &&
      course.termCode.startsWith(user.major + '-') && /^T(?:G[1-5][12]|ALL)$/.test(course.termCode.slice(user.major.length + 1)) &&
      key(course.code) && /^C(?!000000)\d{6}$/.test(course.code) && label(course.name) && label(course.schoolName) &&
      label(course.termName) && label(course.majorName) && Array.isArray(course.banks) && course.banks.length > 0, invalid);
    const placement = course.termCode + '/' + course.code;
    requireThat(!placements.has(placement), '同一学期存在重复课程。');
    placements.add(placement);
    const seen = new Set<string>();
    for (const b of course.banks) {
      requireThat(!!b && key(b.code) && b.code.startsWith(course.code + '-') && /^P(?!000000)\d{6}$/.test(b.code.slice(8)) &&
        !seen.has(b.code) && key(b.id) && key(b.version) && label(b.title) &&
        Number.isInteger(b.count) && b.count >= 1 && b.count <= 500 && typeof b.canPractice === 'boolean' &&
        (b.desc === undefined || typeof b.desc === 'string') &&
        (b.sectionType === undefined || SECTIONS.includes(b.sectionType)), '试卷编码、版本或权限无效。');
      seen.add(b.code);
    }
    const prior = shared.get(course.code);
    if (prior) {
      requireThat(prior.name === course.name && prior.banks.length === course.banks.length &&
        course.banks.every((b: RemoteSummary, i: number) => b.id === prior.banks[i].id && b.code === prior.banks[i].code &&
          b.version === prior.banks[i].version && b.count === prior.banks[i].count && b.title === prior.banks[i].title &&
          b.sectionType === prior.banks[i].sectionType &&
          b.canPractice === prior.banks[i].canPractice), '共享课程信息不一致，请刷新目录。');
    } else shared.set(course.code, course);
  }
  return data.courses;
}

export function matchesBank(b: RemoteSummary, query: string): boolean {
  const match = query.trim().toLowerCase();
  return !match || (b.title + ' ' + b.code + ' ' + (b.desc || '')).toLowerCase().includes(match);
}

function checkedQuestion(q: Question, i: number): Question {
  const bad = '第 ' + (i + 1) + ' 题缺少有效的题干、选项、答案或图片信息。';
  requireThat(!!q && key(q.id) && Array.isArray(q.options) && q.options.every((s: string) => typeof s === 'string') &&
    Array.isArray(q.answer) && (q.analysis === undefined || typeof q.analysis === 'string') &&
    (q.answerSource === undefined || typeof q.answerSource === 'string' && q.answerSource.length <= 80) &&
    (q.reference === undefined || typeof q.reference === 'string') &&
    (q.stemImages === undefined || Array.isArray(q.stemImages)) &&
    (!(q.type === 'fill' || q.type === 'short') || !q.options.length) && questionValid(q), bad);
  const pictures: StemImage[] = (q.stemImages || []).map((img: StemImage): StemImage => {
    requireThat(typeof img.id === 'string' && typeof img.sha256 === 'string' && Number.isInteger(img.width) &&
      Number.isInteger(img.height) && (img.alt === undefined || typeof img.alt === 'string' && img.alt.length <= 120), bad);
    return { id: img.id, sha256: img.sha256, mime: img.mime, width: img.width, height: img.height,
      size: img.size, alt: img.alt || '' };
  });
  const result: Question = {id: q.id, type: q.type, stem: q.stem, options: q.options.slice(), answer: q.answer.slice(),
    analysis: q.analysis || '', answerSource: q.answerSource || 'source_reference', reference: q.reference || '', stemImages: pictures};
  if (q.aiOrigin === 'AI 原创' || q.aiOrigin === 'AI 变式') result.aiOrigin = q.aiOrigin;
  return result;
}

export function paperImages(rows: Question[]): StemImage[] {
  const seen = new Map<string, StemImage>();
  const keys = new Map<string, string>();
  let total = 0;
  for (const q of rows) {
    for (const img of q.stemImages || []) {
      const first = seen.get(img.sha256);
      requireThat((!keys.has(img.id) || keys.get(img.id) === img.sha256) &&
        (!first || (first.size === img.size && first.width === img.width && first.height === img.height &&
          first.mime === img.mime)), '题图信息冲突，请联系管理员。');
      keys.set(img.id, img.sha256);
      if (!first) { seen.set(img.sha256, img); total += img.size; }
    }
  }
  requireThat(total <= 50 * 1024 * 1024, '本卷题图合计超过 50 MiB。');
  return Array.from(seen.values());
}

// Only project documented fields into local editions. Server IDs never become local row IDs or paths.
export function previewBank(s: Space, course: RemoteCourse, item: RemoteSummary, bank: OpenedPaper): RemotePreview {
  requireThat(item.canPractice && course.banks.some((b: RemoteSummary) => b.code === item.code && b.canPractice &&
    b.version === item.version && b.id === item.id), '本卷没有练习权限。');
  requireThat(!!bank && bank.id === item.id && bank.version === item.version && bank.title === item.title &&
    Array.isArray(bank.questions) && bank.questions.length === item.count &&
    (bank.count === undefined || bank.count === item.count) && (bank.access === undefined || bank.access === 'public') &&
    (bank.desc === undefined || typeof bank.desc === 'string') &&
    (bank.sectionType === undefined || (SECTIONS.includes(bank.sectionType) &&
      (!item.sectionType || bank.sectionType === item.sectionType))), '试卷内容或版本与目录不符，请刷新目录。');
  const ids = new Set<string>();
  const rows = bank.questions.map((q: Question, i: number): Question => {
    const row = checkedQuestion(q, i);
    requireThat(!ids.has(row.id), '远端试卷含有重复题号。');
    ids.add(row.id);
    return row;
  });
  paperImages(rows);
  const draft: Draft = { title: item.title, desc: bank.desc || '', sectionType: bank.sectionType || item.sectionType || 'other',
    questions: rows };
  const scan = checkImport(s, draft);
  const available = current(s).topics.filter((t: Topic) => !t.skipped);
  const topics = s.planId && available.length === 1 ? [available[0].id] : suggestTopics(available, item.title + ' ' + course.name, '');
  return { course: course, summary: item, space: s.id, scan: scan, images: paperImages(scan.accepted), topics: topics };
}

export function saveRemoteBank(s: Space, preview: RemotePreview, topics: string[], creating: boolean = false): Paper {
  requireThat(creating || s.id === preview.space, '学习空间已切换，请重新预览。');
  const scan = checkImport(s, preview.scan.draft);
  requireThat(creating || (scan.accepted.length === preview.scan.accepted.length &&
    scan.accepted.every((q: Question, i: number) => q.id === preview.scan.accepted[i].id)), '本机题库已变化，请重新预览。');
  const metadata = info('', '远端题库');
  requireThat(topics.every((id: string) => current(s).topics.some((t: Topic) => t.id === id && !t.skipped)),
    '知识点已更改，请重新选择。');
  metadata.topics = topics.slice();
  const c = preview.course;
  const paper = importPaper(s, preview.scan.draft, metadata, c.name);
  paper.remoteCode = preview.summary.code;
  paper.remoteVersion = preview.summary.version;
  classify(paper, {chapter: c.name, section: preview.scan.draft.sectionType, semester: c.termName.slice(0, 80),
    major: c.majorName.slice(0, 80)});
  return paper;
}
