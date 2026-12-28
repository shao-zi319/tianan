import { BankSummary, SubjectGroup, sectionKind, subjectGroups } from './Quiz';

export interface CategoryLabel {
  code: string;
  name: string;
}

export interface CatalogCodes {
  schemaVersion: number;
  version: string;
  semesters: CategoryLabel[];
  majors: CategoryLabel[];
}

export interface CatalogSnapshot {
  banks: BankSummary[];
  codes?: CatalogCodes;
}

interface CoursePlacement {
  semester: CategoryLabel;
  major: CategoryLabel;
  order: number;
  subject: SubjectGroup;
}

export interface SemesterGroup {
  name: string;
  subjects: SubjectGroup[];
}

export interface CourseDirectory {
  snapshot: CatalogSnapshot;
  subjects: SubjectGroup[];
  majors: CategoryLabel[];
  placements: CoursePlacement[];
}

// Personal papers never enter the server codebook or the offline server snapshot.
export function withPersonalPapers(remote: CourseDirectory, papers: BankSummary[]): CourseDirectory {
  if (!papers.length) return remote;
  const subject: SubjectGroup = {id: 'personal-library', title: '本地题库', banks: papers};
  const placement: CoursePlacement = {semester: {code: 'local', name: '我的上传'},
    major: {code: '', name: ''}, order: 0, subject: subject};
  return {
    snapshot: {banks: remote.snapshot.banks.concat(papers), codes: remote.snapshot.codes},
    subjects: remote.subjects.concat([subject]), majors: remote.majors,
    placements: [placement].concat(remote.placements)
  };
}

function labels(items: CategoryLabel[]): Map<string, CategoryLabel> {
  const result = new Map<string, CategoryLabel>();
  if (!Array.isArray(items) || items.length === 0) throw new Error('分类字典为空');
  items.forEach((item: CategoryLabel) => {
    if (!item || typeof item.code !== 'string' || !/^[0-9]{2}$/.test(item.code) ||
      item.code === '00' || result.has(item.code) || typeof item.name !== 'string' ||
      !item.name.trim() || item.name !== item.name.trim()) {
      throw new Error('分类字典格式错误');
    }
    result.set(item.code, item);
  });
  return result;
}

// Before the codebook was introduced, the semester was part of the name or description.
function legacyPlacement(subject: SubjectGroup, index: number): CoursePlacement {
  const first = subject.banks[0];
  const text = (first.subjectName || '') + ' ' + (first.desc || '');
  const match = /(\d{4})[-–—](\d{4})\s*第([一二12])学期/.exec(text);
  let semester: CategoryLabel = { code: '', name: '其他学期' };
  if (match) {
    const second = match[3] === '二' || match[3] === '2';
    semester = { code: match[1] + (second ? '2' : '1'),
      name: match[1] + '-' + match[2] + (second ? '第二学期' : '第一学期') };
  }
  return { semester: semester, major: { code: '', name: '' }, order: index, subject: subject };
}

export function buildDirectory(snapshot: CatalogSnapshot): CourseDirectory {
  const placements: CoursePlacement[] = [];
  const codes = snapshot.codes;
  if (codes && (codes.schemaVersion !== 1 || typeof codes.version !== 'string' || !codes.version)) {
    throw new Error('分类字典版本错误');
  }
  const paperIds = new Set<string>();
  snapshot.banks.forEach((b: BankSummary) => {
    if (paperIds.has(b.id)) throw new Error('试卷编号重复');
    paperIds.add(b.id);
  });
  const semesters = codes ? labels(codes.semesters) : new Map<string, CategoryLabel>();
  const majors = codes ? labels(codes.majors) : new Map<string, CategoryLabel>();
  const usedMajors = new Set<string>();
  const assigned = new Set<string>();
  subjectGroups(snapshot.banks).forEach((subject: SubjectGroup, index: number) => {
    if (!codes) {
      placements.push(legacyPlacement(subject, index));
      return;
    }
    const name = subject.archiveName || '';
    const prefix = /^(?:[0-9]{6}_)+/.exec(name);
    if (!prefix || prefix[0] + subject.title !== name ||
      subject.banks.some((b: BankSummary) => b.archiveName !== name)) throw new Error('课程编号或名称不一致');
    const categories = new Set<string>();
    prefix[0].slice(0, -1).split('_').forEach((code: string) => {
      const semester = semesters.get(code.slice(0, 2));
      const major = majors.get(code.slice(2, 4));
      const category = code.slice(0, 4);
      if (!semester || !major || code.slice(4) === '00' || assigned.has(code) || categories.has(category)) {
        throw new Error('课程编号与分类字典不匹配');
      }
      assigned.add(code);
      categories.add(category);
      usedMajors.add(major.code);
      placements.push({ semester: semester, major: major, order: Number(code.slice(4)), subject: subject });
    });
  });
  placements.sort((a: CoursePlacement, b: CoursePlacement) =>
    Number(b.semester.code) - Number(a.semester.code) || Number(a.major.code) - Number(b.major.code) ||
    a.order - b.order);
  const subjects = new Map<string, SubjectGroup>();
  placements.forEach((p: CoursePlacement) => { subjects.set(p.subject.id, p.subject); });
  const options = Array.from(majors.values()).filter((m: CategoryLabel) => usedMajors.has(m.code));
  options.sort((a: CategoryLabel, b: CategoryLabel) => Number(a.code) - Number(b.code));
  return { snapshot: snapshot, subjects: Array.from(subjects.values()), majors: options, placements: placements };
}

export function matchingPapers(subject: SubjectGroup, kind: string, search: string): BankSummary[] {
  const query = search.trim().toLowerCase();
  return subject.banks.filter((bank: BankSummary) =>
    (!kind || sectionKind(bank) === kind) && (!query ||
    (subject.title + ' ' + bank.title + ' ' + (bank.sectionTitle || '') + ' ' + (bank.desc || ''))
      .toLowerCase().includes(query)));
}

export function semesterGroups(directory: CourseDirectory, major: string, search: string): SemesterGroup[] {
  const query = search.trim().toLowerCase();
  const groups = new Map<string, SemesterGroup>();
  directory.placements.forEach((placement: CoursePlacement) => {
    if (major && placement.major.code !== major) return;
    const semester = placement.semester;
    const subject = placement.subject;
    if (query && !semester.name.toLowerCase().includes(query) && !placement.major.name.toLowerCase().includes(query) &&
      !matchingPapers(subject, '', query).length) return;
    let group = groups.get(semester.code);
    if (!group) {
      group = { name: semester.name, subjects: [] };
      groups.set(semester.code, group);
    }
    // The all-majors view lists a shared course only once per semester.
    if (!group.subjects.some((s: SubjectGroup) => s.id === subject.id)) group.subjects.push(subject);
  });
  return Array.from(groups.values());
}
