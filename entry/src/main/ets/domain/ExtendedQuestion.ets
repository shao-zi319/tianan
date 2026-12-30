import { Question, WrittenRule } from '../model/Quiz';

export const WRITTEN_FORMS: string[] = ['计算', '材料分析', '图表分析', '分步作答', '编程阅读', '组合'];
const ALIASES: string[] = ['calculation', 'material', 'chart', 'steps', 'code', 'group'];

export function recognizedForm(name: string): string {
  const clean = name.trim().replace(/题$/, '');
  if (WRITTEN_FORMS.includes(clean)) return clean;
  if (clean === '步骤' || clean === '过程') return '分步作答';
  if (clean === '编程' || clean === '代码阅读') return '编程阅读';
  return WRITTEN_FORMS[ALIASES.indexOf(clean)] || '';
}

export function writtenRule(form: string): WrittenRule {
  return {form: form, unit: '', tolerance: '', digits: 0};
}

export function writtenLabel(q: Question): string {
  if (q.written) return q.written.form;
  if (q.type === 'single') return '单选';
  if (q.type === 'multiple') return '多选';
  if (q.type === 'judge') return '判断';
  if (q.type === 'fill') return '填空';
  return '简答';
}

interface Quantity {
  value: number;
  digits: number;
  unit: string;
}

// A strict decimal literal with optional scientific notation. Expressions and code are never evaluated.
// Trailing decimal zeroes are significant. Limit precision to keep distinct authored numbers distinct.
function quantity(text: string): Quantity | undefined {
  const value = text.trim().replace(/^−/, '-');
  if (!value || value.length > 128) return undefined;
  const match = /^([+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[Ee][+-]?[0-9]+)?)\s*(.*)$/.exec(value);
  if (!match) return undefined;
  const literal = match[1];
  const parts = literal.toLowerCase().split('e');
  const coefficient = parts[0].replace(/^[+-]/, '');
  const tail = coefficient.split('.')[1] || '';
  const significant = coefficient.replace('.', '').replace(/^0+/, '');
  const digits = significant.length || Math.max(1, tail.length);
  if (digits > 14 || Math.abs(Number(parts[1] || 0)) > 100) return undefined;
  const number = Number(literal);
  if (!Number.isFinite(number) || (number === 0 && significant)) return undefined;
  return { value: number, digits: digits, unit: match[2] };
}

export function numericRule(q: Question): boolean {
  return q.type === 'short' && q.written?.form === '计算' && q.written.tolerance !== '' &&
    q.answerSource !== 'student_reference';
}

export function writtenIssue(q: Question): string {
  const w = q.written;
  if (w === undefined) return '';
  if (!w || typeof w !== 'object' || Object.keys(w).length !== 4 ||
    q.type !== 'short' || !WRITTEN_FORMS.includes(w.form)) return '扩展题型信息不正确';
  if (typeof w.unit !== 'string' || typeof w.tolerance !== 'string' || !Number.isInteger(w.digits) ||
    w.digits < 0 || w.digits > 14 || w.unit.length > 32 || w.unit.trim() !== w.unit ||
    /[\n\r<>]|^[0-9.+-]/.test(w.unit)) return '请检查单位和有效数字（0 至 14 位）';
  if (w.form !== '计算' || !w.tolerance) return w.unit || w.tolerance || w.digits ? '请为数值判题填写绝对容差，精确匹配可填 0' : '';
  if (q.answerSource === 'student_reference') return '仅供自评的参考答案不能启用数值判题';
  const margin = quantity(w.tolerance);
  if (!margin || margin.unit || margin.value < 0) return '绝对容差应为非负数，不含单位';
  const target = quantity(q.reference || '');
  if (!target || (target.unit && target.unit !== w.unit)) return '参考答案只填写数值与指定单位，过程请写入解析';
  if (w.digits && w.digits !== target.digits) return '参考答案与指定的有效数字位数不一致';
  return '';
}

// Empty returns control to the original handwritten/self-assessment path.
export function numericVerdict(q: Question, response: string): string {
  const w = q.written;
  if (!w || !response.trim() || !numericRule(q) || writtenIssue(q)) return '';
  const target = quantity(q.reference || '');
  const margin = quantity(w.tolerance);
  const actual = quantity(response);
  if (!target || !margin) return '';
  if (!actual || actual.unit !== w.unit || (w.digits && w.digits !== actual.digits)) return 'wrong';
  if (margin.value === 0) return actual.value === target.value ? 'right' : 'wrong';
  const rounding = Number.EPSILON * Math.max(Math.abs(actual.value), Math.abs(target.value), margin.value) * 2;
  return Math.abs(actual.value - target.value) <= margin.value + rounding ? 'right' : 'wrong';
}

export function writtenGuidance(q: Question): string {
  const w = q.written;
  if (!w) return '';
  if (numericRule(q)) return '文字框只填数值' + (w.unit ? '和单位 ' + w.unit + '（区分大小写）' : '，无需单位') +
    '。绝对容差 ' + w.tolerance + (w.digits ? '，要求 ' + w.digits + ' 位有效数字' : '') +
    '。可用科学计数法，仅手写时请自评。';
  if (w.form === '计算') return '请写出计算过程、结果和单位，对照评分要点自评。';
  if (w.form === '材料分析') return '请引用材料中的依据，并说明如何得出结论。';
  if (w.form === '图表分析') return '请结合图表的数值、单位和变化趋势作答。';
  if (w.form === '编程阅读') return '请说明代码的运行过程和结果。本题只阅读代码，不执行程序。';
  if (w.form === '组合') return '请按小题编号逐项作答，对照各小题要点整体自评。';
  return '请分步作答，写清每一步的依据和结果。';
}
