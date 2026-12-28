import { Bank, BankSummary, SubjectGroup, validBank } from '../model/Quiz';
import { CourseDirectory, CategoryLabel } from '../model/Catalog';
import { Account } from './Account';
import { ApiError, post } from './Gateway';

export interface Course {
  code: string;
  name: string;
  majors?: string[];
  locations?: string[];
  readOnly?: boolean;
  termCode: string;
  termName: string;
  schoolName: string;
  major: string;
  majorName: string;
  banks: BankSummary[];
}

interface CatalogResult { user: Account; courses: Course[]; }
export interface SyncedCatalog { user: Account; directory: CourseDirectory; }
interface OpenResult { unchanged?: boolean; bank?: Bank; }

export function programDirectory(courses: Course[], major: string): CourseDirectory {
  const directory: CourseDirectory = {snapshot: {banks: []}, subjects: [], majors: [], placements: []};
  const used = new Set<string>();
  const assignments = new Set<string>();
  if (!Array.isArray(courses) || !/^S(?!000000)\d{6}-M(?!000000)\d{6}$/.test(major)) {
    throw new ApiError(5003, '专业目录无效。');
  }
  courses.forEach((c: Course) => {
    if (!c || c.major !== major || typeof c.termCode !== 'string' || typeof c.code !== 'string' ||
      !c.termCode.startsWith(major + '-') || !/^T(?:G[1-5][12]|ALL)$/.test(c.termCode.slice(major.length + 1)) ||
      !/^C(?!000000)\d{6}$/.test(c.code) ||
      !c.name || !c.termName || !c.majorName || assignments.has(c.termCode + ':' + c.code) ||
      !Array.isArray(c.banks) || !c.banks.length) throw new ApiError(5003, '课程编码无效。');
    assignments.add(c.termCode + ':' + c.code);
    const option: CategoryLabel = { code: major, name: c.majorName };
    const shared = directory.subjects.find((s: SubjectGroup) => s.id === c.code);
    if (shared) {
      if (shared.title !== c.name || shared.banks.length !== c.banks.length ||
        !c.banks.every((b: BankSummary, i: number) => b && b.code === shared.banks[i].code &&
          b.id === shared.banks[i].id && b.version === shared.banks[i].version && b.canPractice === shared.banks[i].canPractice)) {
        throw new ApiError(5003, '共享课程内容不一致');
      }
      directory.placements.push({semester: {code: c.termCode, name: c.termName}, major: option,
        order: Number(c.code.slice(-6)), subject: shared});
      return;
    }
    const subject: SubjectGroup = {id: c.code, title: c.name, banks: []};
    c.banks.forEach((b: BankSummary) => {
      if (!b || typeof b.code !== 'string' || !b.code.startsWith(c.code + '-') || used.has(b.code) ||
        !/^P(?!000000$)\d{6}$/.test(b.code.slice(c.code.length + 1)) ||
        typeof b.id !== 'string' || !/^[A-Za-z0-9_-]{1,100}$/.test(b.id) || !b.title ||
        typeof b.version !== 'string' || !/^[A-Za-z0-9_-]{1,100}$/.test(b.version) ||
        typeof b.canPractice !== 'boolean' || !Number.isInteger(b.count) || b.count < 1 || b.count > 500) {
        throw new ApiError(5003, '套卷信息无效。');
      }
      used.add(b.code);
      const item: BankSummary = { id: b.id, code: b.code, title: b.title, desc: b.desc || '', count: b.count,
        version: b.version, access: 'assigned', canPractice: b.canPractice, subjectId: c.code,
        subjectName: c.name, sectionType: b.sectionType, order: b.order };
      subject.banks.push(item);
      directory.snapshot.banks.push(item);
    });
    if (!directory.majors.length) directory.majors.push(option);
    directory.subjects.push(subject);
    directory.placements.push({semester: {code: c.termCode, name: c.termName}, major: option,
      order: Number(c.code.slice(-6)), subject: subject});
  });
  return directory;
}

export async function catalog(token: string): Promise<SyncedCatalog> {
  const payload = await post<CatalogResult>('catalog', token);
  return {user: payload.user, directory: programDirectory(payload.courses, payload.user.major)};
}

export async function download(token: string, item: BankSummary, cached?: Bank): Promise<Bank> {
  if (!item.canPractice || !item.code) throw new ApiError(4002, '此试卷尚未开放练习权限。');
  const usable = cached && validBank(cached, item) ? cached : undefined;
  const response = await post<OpenResult>('banks/open', token, JSON.stringify({
    code: item.code, id: item.id, version: item.version, cachedVersion: usable ? usable.version : ''
  }));
  if (response.unchanged && usable) return usable;
  if (!response.bank || !validBank(response.bank, item)) {
    throw new ApiError(4003, '题库格式或版本不匹配，请刷新目录。');
  }
  return response.bank;
}
