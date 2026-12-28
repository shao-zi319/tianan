import { BankSummary, Question } from './Quiz';
import { Draft, parsePaper, paperIssue } from './PaperImport';
import { fillParts } from './Feedback';
import { ReviewError } from './Review';

export interface PersonalDocument {
  markdown: string;
  draft: Draft;
}

export function personalSummary(id: string, title: string, count: number): BankSummary {
  return {id: id, code: id, version: '1', title: title, count: count, canPractice: true,
    subjectId: 'personal-library', subjectName: '本地题库', desc: '本机个人试卷', access: 'local', sectionType: 'other'};
}

// The admin importer accepts drafts for later editing. Automatic imports must already be playable.
export function personalDocument(raw: string): PersonalDocument {
  const text = raw.replace(/\r\n?/g, '\n').trim()
    .replace(/^\x60{3}(?:markdown|md)?[ \t]*\n([\s\S]+)\n\x60{3}$/i, '$1').trim();
  const blocks = text.split(/^### /m);
  if (!/^# [^\n]+$/.test(blocks[0].trim()) || blocks.length < 2 ||
    /^#{1,2} /m.test(text.slice(text.indexOf('\n'))) || /<\/?think>|!\[[^\]]*\]\(/i.test(text)) {
    throw new ReviewError('请使用单套题岸 Markdown，首行写 # 试卷名称，逐题写 ### 1. [单选题] 等标题。');
  }
  for (let i = 1; i < blocks.length; i++) {
    const heading = blocks[i].split('\n')[0].trim();
    if (!heading.startsWith(i + '. ') || !/^\d+\. \[(单选题|多选题|判断题|填空题|简答题)\]$/.test(heading)) {
      throw new ReviewError('第 ' + i + ' 题的题号或题型错误，请按顺序编号。');
    }
  }
  const draft = parsePaper(text);
  const issue = paperIssue(draft);
  if (issue) throw new ReviewError(issue);
  draft.questions.forEach((q: Question, i: number) => {
    const prefix = '第 ' + (i + 1) + ' 题 · ';
    if (q.type === 'multiple' && q.answer.length < 2) throw new ReviewError(prefix + '多选题至少需要两个答案。');
    if (q.type === 'fill') {
      const keys = (q.reference || '').split('；');
      const parts = fillParts(q);
      if ((q.stem.match(/___/g) || []).length !== keys.length || parts.length !== keys.length * 2 + 1 ||
        keys.some((key: string, n: number) => !key.trim() || key.trim() !== parts[2 * n + 1])) {
        throw new ReviewError(prefix + '请用 ___ 标出每个空，答案按顺序用中文分号分隔。');
      }
    }
  });
  return {markdown: '# ' + draft.title + '\n\n' + text.slice(text.indexOf('\n')).trim() + '\n', draft: draft};
}
