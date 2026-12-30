import { Question, questionValid, validImages } from './Quiz';
import { fillParts } from './Feedback';
import { writtenIssue } from '../domain/ExtendedQuestion';

export function questionName(kind: string): string {
  if (kind === 'single') return '单选';
  if (kind === 'multiple') return '多选';
  if (kind === 'judge') return '判断';
  if (kind === 'fill') return '填空';
  return '简答';
}

export function blankQuestion(): Question {
  return {id: 'q_' + Date.now().toString(), type: 'single', stem: '', options: ['', ''], answer: [], analysis: ''};
}

export function questionIssue(q: Question): string {
  const ruleIssue = writtenIssue(q);
  if (ruleIssue) return ruleIssue;
  if (!q.stem.trim() && !q.stemImages?.length) return '请补充题干或选择图片';
  if (q.stem.length > 16000 || q.analysis.length > 24000 || (q.reference || '').length > 16000) return '题目或解析过长';
  if (q.type === 'fill' && q.answerSource !== 'student_reference') {
    const keys = fillParts(q).filter((value: string, index: number) => index % 2 === 1);
    if (!keys.length || keys.length > 32 || keys.some((s: string) => !s.trim()) ||
      (keys.length === 1 && (q.reference || '').includes('；'))) return '请用 ___ 标出空位，多个答案按顺序用中文分号分隔';
  }
  if (q.type === 'multiple' && q.answer.length < 2) return '多选题至少要有两个正确答案';
  if (q.type === 'judge' && q.options.length !== 2) return '判断题需要两个选项';
  if (q.options.some((s: string) => s.length > 6000)) return '选项过长';
  if (new Set<string>(q.options.map((s: string) => s.trim().toLowerCase().replace(/\s+/g, ' '))).size !== q.options.length) return '选项不能重复';
  if (!validImages(q)) return '请核对图片和题干中的图片编号';
  if (q.type === 'fill' || q.type === 'short') {
    if (!q.reference?.trim()) return '请填写参考答案';
  } else {
    if (q.options.length < 2 || q.options.length > 26 || q.options.some((v: string) => !v.trim())) {
      return '请填写 2–26 个非空选项';
    }
    if (!q.answer.length) return '请选择正确答案';
  }
  return questionValid(q) ? '' : '请核对题型、选项及答案';
}
