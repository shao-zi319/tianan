import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { Account, School, passwordHash, validateUsername } from './Account';
import { Course } from './BankApi';
import { BankSummary } from '../model/Quiz';
import { Draft, paperIssue } from '../model/PaperImport';
import { blankQuestion } from '../model/Management';
import { ApiError, post } from './Gateway';
import { RecentPractice } from './Practice';

export interface ManagedUser extends Account {
  visible: string[];
  practice: string[];
  created?: string;
  recent?: RecentPractice[];
}

interface UserEdit extends ManagedUser { passwordHash?: string; }
export interface UserPage {
  users: ManagedUser[];
  total: number;
  pageSize: number;
  approval: boolean;
  recent?: Record<string, RecentPractice[]>;
}
export interface Folder { code: string; parent: string; name: string; deletedAt?: number; }
export interface Library { schools: School[]; courses: Course[]; folders?: Folder[]; trash?: Folder[]; }

export async function saveFolder(token: string, parent: string, code: string, name: string, term: string,
  source: string = '', action: string = 'save'): Promise<string> {
  const result = await post<Folder>('admin/folder', token, JSON.stringify({parent: parent, code: code, name: name.trim(), term: term.trim(),
    source: source, action: action}));
  return result.code;
}

interface DraftResult { bank: Draft; }
interface PaperContent extends Draft { access: string; }

export function newUser(): ManagedUser {
  return {id: '', username: '', role: 'user', active: true, major: '', school: '',
    revision: 0, visible: ['*'], practice: ['*']};
}

export function newDraft(): Draft {
  return {title: '', desc: '', sectionType: 'assessment', questions: [blankQuestion()]};
}

export async function userPage(token: string, query: string, page: number): Promise<UserPage> {
  const result = await post<UserPage>('admin/users', token, JSON.stringify({query: query.trim(), page: page}));
  const recent = result.recent;
  if (recent) result.users.forEach((user: ManagedUser) => { user.recent = recent[user.id] || []; });
  return result;
}

export async function setApproval(token: string, approval: boolean): Promise<void> {
  await post<Object>('admin/registration', token, JSON.stringify({approval: approval}));
}

export async function saveUser(token: string, user: ManagedUser, password: string): Promise<void> {
  validateUsername(user.username.trim());
  const data: UserEdit = {id: user.id, username: user.username.trim(), revision: user.revision,
    role: user.role, active: user.active, major: user.major, school: user.school,
    visible: user.visible, practice: user.practice};
  if (!user.id || password) data.passwordHash = await passwordHash(password, true);
  await post<Object>('admin/user', token, JSON.stringify(data));
}

export async function deleteUser(token: string, user: ManagedUser): Promise<void> {
  await post<Object>('admin/user/delete', token, JSON.stringify({id: user.id, revision: user.revision, confirm: true}));
}

export async function library(token: string): Promise<Library> {
  return post<Library>('admin/library', token);
}

export async function readPaper(token: string, code: string): Promise<Draft> {
  const data = await post<DraftResult>('admin/paper', token, JSON.stringify({code: code}));
  return data.bank;
}

export async function deletePaper(token: string, parent: string, code: string, version: string): Promise<void> {
  await post<Object>('admin/paper/delete', token, JSON.stringify({
    parent: parent, code: code, version: version, confirm: true
  }));
}

export async function savePaper(token: string, parent: string, code: string, draft: Draft): Promise<BankSummary> {
  const issue = paperIssue(draft);
  if (issue) throw new ApiError(4004, issue);
  const content: PaperContent = {title: draft.title.trim(), desc: draft.desc, sectionType: draft.sectionType,
    access: 'public', questions: draft.questions};
  return post<BankSummary>('admin/save', token, JSON.stringify({
    parent: parent, code: code, version: draft.version || '', data: content
  }));
}

export async function pickPaper(): Promise<string> {
  const context = AppStorage.get<common.UIAbilityContext>('tiananContext');
  if (!context) throw new ApiError(5004, '无法打开文件选择器');
  try {
    const documents = new picker.DocumentViewPicker(context);
    const result = await documents.select({maxSelectNumber: 1, fileSuffixFilters: ['题库文档|.json,.md']});
    if (!result.length) return '';
    const file = await fs.open(result[0], fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      if (size < 1 || size > 1024 * 1024) throw new ApiError(1005, '请选择 1 MiB 以内的非空题库文件');
      const buffer = new ArrayBuffer(size);
      const n = await fs.read(file.fd, buffer);
      if (n !== size) throw new ApiError(5004, '文件读取不完整，请重新选择。');
      return util.TextDecoder.create().decodeToString(new Uint8Array(buffer));
    } finally {
      await fs.close(file);
    }
  } catch (e) {
    if (e instanceof ApiError) throw e;
    throw new ApiError(5004, '无法读取文件，请检查文件是否可用。');
  }
}
