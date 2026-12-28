import { BankSummary, Question, questionValid, validImages } from './Quiz';
import { Course } from '../services/BankApi';

export function covers(scope: string[], code: string): boolean {
  return scope.includes('*') || scope.includes(code) || scope.includes(code.substring(0, code.lastIndexOf('-')));
}

export function scopeLabel(scope: string[]): string {
  if (scope.includes('*')) return '全部题库';
  if (scope.length === 0) return '无';
  const courses = scope.filter((s: string) => !s.includes('-')).length;
  const papers = scope.length - courses;
  return (courses ? courses + ' 门课程' : '') + (courses && papers ? '、' : '') + (papers ? papers + ' 套试卷' : '');
}

// A course rule includes future papers. Unchecking one paper expands that course into explicit grants.
export function toggleGrant(scope: string[], courses: Course[], course: Course, paper: string = ''): string[] {
  const expanded = scope.includes('*') ? courses.map((c: Course) => c.code) : scope;
  const rest = expanded.filter((s: string) => s !== course.code && !s.startsWith(course.code + '-'));
  if (!paper) return expanded.includes(course.code) ? rest : rest.concat([course.code]);
  const codes = course.banks.map((b: BankSummary) => b.code || '').filter((s: string) => !!s);
  const choices = codes.filter((s: string) => s === paper ? !covers(expanded, s) : covers(expanded, s));
  return rest.concat(choices);
}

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
  if (!q.stem.trim() && !q.stemImages?.length) return '请补充题干或上传图片';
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
