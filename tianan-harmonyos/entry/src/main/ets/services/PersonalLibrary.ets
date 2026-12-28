import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { Bank, BankSummary } from '../model/Quiz';
import { personalDocument, personalSummary } from '../model/PersonalPaper';
import { ReviewError } from '../model/Review';
import { writeLocal } from './Local';

const PAPER_ID: RegExp = /^personal-\d+-[a-f0-9-]{36}-(\d{1,3})$/;

export function isPersonal(id: string): boolean {
  return PAPER_ID.test(id);
}

// Each atomic .md file is the source of truth. Stable IDs include the immutable
// question count, so listing the library needs only the first line of each file.
export class PersonalLibrary {
  private dir: string;
  private prefix: string;

  constructor(dir: string, account: string, major: string) {
    if (!dir || !account) throw new ReviewError('请先登录再使用本地题库。');
    this.dir = dir;
    this.prefix = 'papers-' + encodeURIComponent(account) + '-' + encodeURIComponent(major) + '-';
  }

  private name(id: string): string {
    if (!isPersonal(id)) throw new ReviewError('本地试卷编号无效。');
    return this.prefix + id + '.md';
  }

  list(): BankSummary[] {
    const papers: BankSummary[] = [];
    const names = fs.listFileSync(this.dir).filter((s: string) => s.startsWith(this.prefix) && s.endsWith('.md'));
    names.sort().reverse().forEach((name: string) => {
      const id = name.slice(this.prefix.length, -3);
      const match = PAPER_ID.exec(id);
      if (!match) return;
      try {
        const path = this.dir + '/' + name;
        const header = fs.readTextSync(path, {length: Math.min(512, fs.statSync(path).size)}).split('\n')[0];
        if (!header.startsWith('# ')) throw new Error('Missing paper header');
        papers.push(personalSummary(id, header.slice(2), Number(match[1])));
      } catch (_) {
        // An unreadable paper should not block the rest of the directory.
        papers.push(personalSummary(id, '无法读取的本地试卷', Number(match[1])));
      }
    });
    return papers;
  }

  read(id: string): string {
    try { return fs.readTextSync(this.dir + '/' + this.name(id)); }
    catch (_) { throw new ReviewError('本地试卷读取失败，请检查存储或重新导入。'); }
  }

  open(item: BankSummary): Bank {
    const draft = personalDocument(this.read(item.id)).draft;
    if (draft.questions.length !== item.count) throw new ReviewError('本地试卷不完整，请重新导入。');
    return {id: item.id, title: draft.title, questions: draft.questions, version: item.version};
  }

  save(raw: string, existing?: BankSummary): BankSummary {
    let doc = personalDocument(raw);
    const count = doc.draft.questions.length;
    const id = existing ? existing.id : 'personal-' + Date.now() + '-' + util.generateRandomUUID() + '-' + count;
    const papers = this.list();
    const same = papers.find((b: BankSummary) => b.id !== id && b.title === doc.draft.title);
    if (same) {
      if (existing) throw new ReviewError('本地已有同名试卷，请换一个名称。');
      if (this.read(same.id) === doc.markdown) throw new ReviewError('本地已有同名且内容相同的试卷。');
      // Preserve a different generated paper without requiring a second paid request.
      let n = 2;
      const base = doc.draft.title.slice(0, 148);
      const names = new Set<string>(papers.map((b: BankSummary) => b.title));
      while (names.has(base + '（' + n + '）')) n++;
      doc = personalDocument('# ' + base + '（' + n + '）' + doc.markdown.slice(doc.markdown.indexOf('\n')));
    }
    try { writeLocal(this.dir, this.name(id), doc.markdown); }
    catch (_) { throw new ReviewError('试卷未保存，请检查本机存储空间。'); }
    return personalSummary(id, doc.draft.title, count);
  }

  rename(item: BankSummary, title: string): BankSummary {
    if (!title.trim() || /[\r\n]/.test(title)) throw new ReviewError('请填写单行试卷名称。');
    const source = this.read(item.id);
    return this.save('# ' + title.trim() + source.slice(source.indexOf('\n')), item);
  }

  remove(id: string): void {
    try { fs.unlinkSync(this.dir + '/' + this.name(id)); }
    catch (_) { throw new ReviewError('删除失败，请检查本地试卷。'); }
  }
}
