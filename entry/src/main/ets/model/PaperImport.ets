import { bytesOf, UserError } from '../domain/Common';
import { recognizedForm, writtenRule, writtenIssue } from '../domain/ExtendedQuestion';
import { Question } from './Quiz';
import { questionIssue } from './Validation';

export interface Draft {
  title: string;
  desc: string;
  sectionType: string;
  questions: Question[];
  version?: string;
}

interface FilePaper extends Draft {
  bank?: FilePaper;
  access?: string;
  published?: boolean;
  price?: number;
}

interface WrittenImport extends Question {
  origin?: string;
  unit?: string;
  tolerance?: string | number;
  digits?: number;
}

export const PAPER_SAMPLE: string = `# 基础数学测试
### 1. [单选题]
**题干**：1 + 1 等于多少？
- A. 1
- B. 2
**答案**：B
**解析**：**加法**：$1 + 1 = 2$，所以选 ==B==。

| 选项 | 判断 |
| --- | --- |
| A | 少了 1 |
| B | <font color="#168563">正确</font> |

### 2. [多选题]
**题干**：哪些数是偶数？
- A. 2
- B. 3
- C. 4
**答案**：A、C

### 3. [判断题]
**题干**：0 是偶数。
**答案**：正确

### 4. [填空题]
**题干**：3 的两倍是___，三倍是___。
**答案**：6；9

### 5. [简答题]
**题干**：什么是偶数？
**答案**：能被 2 整除的整数。`;

function invalid(message: string): UserError {
  return new UserError(message);
}

function fieldText(value: string | undefined, name: string): string {
  if (value === undefined) return '';
  if (typeof value !== 'string') throw invalid(name + '应为文本');
  return value.trim();
}

function texts(values: string[] | undefined, name: string): string[] {
  if (values === undefined) return [];
  if (!Array.isArray(values)) throw invalid(name + '应为字符串数组');
  return values.map((value: string) => fieldText(value, name));
}

function jsonDraft(text: string): Draft {
  let root: FilePaper;
  try { root = JSON.parse(text) as FilePaper; }
  catch (_) { throw invalid('JSON 语法有误，请检查双引号、逗号和括号。'); }
  if (!root || typeof root !== 'object') throw invalid('请提供一套有效题库。');
  const data = root.bank || root;
  if (!Array.isArray(data.questions)) throw invalid('请使用含 questions 数组的单套 JSON 题库。');
  if ((data.access !== undefined && data.access !== 'public') ||
    (data.published !== undefined && data.published !== true) || (data.price !== undefined && data.price !== 0)) {
    throw invalid('不接受带受限分发标记的题库，请使用获准的本地导出文件。');
  }
  const questions = data.questions.map((item: WrittenImport, index: number): Question => {
    const prefix = '第 ' + (index + 1) + ' 题 · ';
    const form = item && typeof item.type === 'string' ? recognizedForm(item.type) : '';
    if (!item || typeof item !== 'object' || (!form && !['single', 'multiple', 'judge', 'fill', 'short'].includes(item.type))) {
      throw invalid(prefix + 'type 不是支持的题型');
    }
    if (item.stemImages?.length) throw invalid(prefix + '请在本地题目编辑页选取图片，不能直接导入其他套卷的图片 ID');
    const options = texts(item.options, prefix + 'options');
    const keys = texts(item.answer, prefix + 'answer').map((v: string) => v.toUpperCase());
    const q: Question = {id: item.id === undefined ? 'q' + (index + 1) : fieldText(item.id, prefix + 'id'),
      type: form ? 'short' : item.type, stem: fieldText(item.stem, prefix + 'stem'), analysis: fieldText(item.analysis, prefix + 'analysis'),
      options: options, answer: keys};
    if (item.written !== undefined) {
      if (form && item.written?.form !== form) throw invalid(prefix + '扩展题型与评分规则不一致');
      q.written = item.written;
    } else if (form) {
      const rule = writtenRule(form);
      rule.unit = fieldText(item.unit, prefix + 'unit');
      rule.tolerance = typeof item.tolerance === 'number' ? String(item.tolerance) : fieldText(item.tolerance, prefix + 'tolerance');
      rule.digits = item.digits === undefined ? 0 : item.digits;
      q.written = rule;
    }
    const origin = item.aiOrigin || item.origin || '';
    if (['AI 原创', 'AI 变式'].includes(origin)) q.aiOrigin = origin;
    if (item.answerSource !== undefined) q.answerSource = fieldText(item.answerSource, prefix + 'answerSource');
    if (q.type === 'fill' || q.type === 'short') {
      if (options.length || keys.length) throw invalid(prefix + '填空和简答用 reference 填写答案，options 和 answer 应为空数组');
      q.reference = fieldText(item.reference, prefix + 'reference');
    } else {
      if (item.type === 'judge' && !options.length) q.options = ['正确', '错误'];
      if (keys.some((k: string) => !/^[A-Z]$/.test(k) || k.charCodeAt(0) - 65 >= q.options.length) ||
        new Set<string>(keys).size !== keys.length) throw invalid(prefix + '答案字母重复或超出选项范围');
      if (item.reference !== undefined) q.reference = fieldText(item.reference, prefix + 'reference');
    }
    const issue = writtenIssue(q);
    if (issue) throw invalid(prefix + issue);
    return q;
  });
  return {title: fieldText(data.title, 'title'), desc: fieldText(data.desc, 'desc'),
    sectionType: fieldText(data.sectionType, 'sectionType') || 'assessment', questions: questions};
}

function markdownQuestion(block: string, n: number): Question {
  const prefix = '第 ' + n + ' 题 · ';
  const header = /^(\d+(?:-\d+)?)\.\s*\[([^\]]+)\][^\n]*/.exec(block);
  if (!header) throw invalid(prefix + '题号格式应为 ### 1. [单选题]');
  const name = header[1].includes('-') ? '填空题' : header[2].trim();
  const types = ['单选题', '多选题', '判断题', '填空题', '简答题'];
  const extra = ['材料分析题', '方案设计题', '计算题', '鉴别题', '论述题', '设计题', '实验设计题'].includes(name);
  const form = recognizedForm(name);
  const kind = extra || form ? 'short' : ['single', 'multiple', 'judge', 'fill', 'short'][types.indexOf(name)];
  if (!kind) throw invalid(prefix + '无法识别题型「' + name + '」');
  const fields = new Map<string, string>();
  let key = '';
  const lines = block.trimEnd().split('\n');
  for (let i = 1; i < lines.length; i++) {
    const line = lines[i].trim();
    const markdown = key === '题干' || key === '解析' || (key === '答案' && (kind === 'short' || kind === 'fill'));
    if (!markdown && (!line || line === '---')) continue;
    if (/^##\s/.test(line) && (!markdown || i === lines.length - 1)) {
      if (lines.slice(i + 1).some((s: string) => /^\s*\*\*(题干|答案)\*\*/.test(s))) {
        throw invalid(prefix + '二级标题后发现未标明题号的内容，请检查标题层级');
      }
      break;
    }
    const field = /^\*\*(题干|答案|解析|来源|依据|单位|绝对容差|容差|有效数字)\*\*[:：]\s*(.*)$/.exec(line);
    if (field) {
      key = field[1];
      if (fields.has(key)) throw invalid(prefix + key + '字段重复');
      fields.set(key, field[2]);
    } else if (key) {
      fields.set(key, (fields.get(key) || '') + '\n' + (markdown ? lines[i] : line));
    } else {
      throw invalid(prefix + '请使用 **题干**： 开始题目内容');
    }
  }
  const stem = (fields.get('题干') || '').replace(/\n\s*---\s*$/, '').trim();
  const answer = (fields.get('答案') || '').replace(/\n\s*---\s*$/, '').trim();
  const source = fields.get('来源') || fields.get('依据') || '';
  const q: Question = {id: 'q' + n, type: kind, stem: stem, options: [], answer: [],
    analysis: (fields.get('解析') || '').replace(/\n\s*---\s*$/, '').trim(), answerSource: source.includes('学生作答') ? 'student_reference' :
      source.includes('页面参考答案') ? 'platform' : 'source_reference'};
  if (source.includes('AI 原创')) q.aiOrigin = 'AI 原创';
  if (source.includes('AI 变式')) q.aiOrigin = 'AI 变式';
  if (kind === 'single' || kind === 'multiple') {
    const pieces = stem.split(/^-[ \t]+([A-Z])[.．、)][ \t]*/m);
    q.stem = pieces[0].trim();
    for (let j = 1; j < pieces.length; j += 2) {
      if (pieces[j] !== String.fromCharCode(65 + q.options.length)) throw invalid(prefix + '选项须从 A 开始连续编号');
      q.options.push(pieces[j + 1].trim());
    }
    const annotated = /^([A-Za-z、,，.．\s]+)[（(](.+)[）)]$/.exec(answer);
    if (annotated) q.analysis = (q.analysis + '\n' + annotated[2]).trim();
    const keys = (annotated ? annotated[1] : answer).replace(/[、,，.．\s]/g, '').toUpperCase();
    if (!/^[A-Z]*$/.test(keys)) throw invalid(prefix + '答案请写选项字母，多选用顿号分隔');
    q.answer = keys.split('');
    if (new Set<string>(q.answer).size !== q.answer.length ||
      q.answer.some((k: string) => k.charCodeAt(0) - 65 >= q.options.length)) throw invalid(prefix + '答案重复或超出选项范围');
  } else if (kind === 'judge') {
    q.options = ['正确', '错误'];
    if (['正确', '对', '√', 'T', 'A'].includes(answer)) q.answer = ['A'];
    else if (['错误', '错', '×', 'F', 'B'].includes(answer)) q.answer = ['B'];
    else if (answer) throw invalid(prefix + '判断题答案请写正确或错误');
  } else {
    q.reference = answer;
    if (form) {
      const rule = writtenRule(form);
      rule.unit = (fields.get('单位') || '').trim();
      rule.tolerance = (fields.get('绝对容差') || fields.get('容差') || '').trim();
      rule.digits = Number((fields.get('有效数字') || '0').trim());
      q.written = rule;
      const issue = writtenIssue(q);
      if (issue) throw invalid(prefix + issue);
    } else if (extra) q.stem = '【' + name + '】' + stem;
  }
  return q;
}

function markdownDraft(text: string): Draft {
  const blocks = text.split(/^###[ \t]+(?=\d+(?:-\d+)?\.[ \t]*\[)/m);
  const header = blocks[0].split('\n')[0].replace(/^#\s*/, '').trim();
  if (blocks.length < 2) throw invalid('未找到题目，请按示例用 ### 1. [单选题] 标记每道题。');
  if (blocks.length > 501) throw invalid('每套最多 500 道题，请拆分文件。');
  if (/^\s*\*\*(题干|答案)\*\*/m.test(blocks[0])) throw invalid('第一道题缺少三级标题，请检查题号和题型。');
  const finalExam = header.includes('期末试卷');
  const sections = blocks[0].match(/^##[ \t]+.+$/gm);
  const section = sections ? sections[sections.length - 1].replace(/^##\s+/, '').trim() : '';
  const title = (!finalExam && section && section !== '目录') ? section : header;
  const questions: Question[] = [];
  for (let i = 1; i < blocks.length; i++) {
    if (!finalExam && i < blocks.length - 1 && /\n##[ \t]+[^\n]+\s*$/.test(blocks[i])) {
      throw invalid('每次只导入一套题库，请拆分多个二级标题。');
    }
    questions.push(markdownQuestion(blocks[i], i));
  }
  return {title: title, desc: '', sectionType: /^第.+章|^绪论/.test(title) ? 'chapter' : 'assessment', questions: questions};
}

export function parsePaper(text: string): Draft {
  const clean = text.replace(/\r\n?/g, '\n').trim();
  if (!clean || clean.includes('\uFFFD')) throw invalid('请提供非空的 UTF-8 文件。');
  if (bytesOf(clean) > 1048576) throw invalid('文件超过 1 MiB，请拆分。');
  const draft = clean.startsWith('{') || clean.startsWith('[') ? jsonDraft(clean) : markdownDraft(clean);
  if (!draft.questions.length || draft.questions.length > 500) throw invalid('每套题库应包含 1–500 道题。');
  if (!['assessment', 'chapter', 'other'].includes(draft.sectionType)) throw invalid('sectionType 须为 assessment、chapter 或 other。');
  const seen = new Set<string>();
  draft.questions.forEach((q: Question, i: number) => {
    const prefix = '第 ' + (i + 1) + ' 题 · ';
    if (!/^[A-Za-z0-9_-]{1,100}$/.test(q.id) || seen.has(q.id)) throw invalid(prefix + '题目 ID 重复或格式有误');
    seen.add(q.id);
    if (q.options.length > 26 || (q.type === 'judge' && q.options.length !== 2)) throw invalid(prefix + '选项数量不正确');
  });
  return draft;
}

export function paperIssue(draft: Draft): string {
  if (!draft.title.trim() || draft.title.trim().length > 160 || /[\u0000-\u001f\u007f]/.test(draft.title.trim())) {
    return '请填写 1–160 字的单行套卷名称';
  }
  if (!draft.questions.length || draft.questions.length > 500) return '每套题库应包含 1–500 道题';
  for (let i = 0; i < draft.questions.length; i++) {
    const issue = questionIssue(draft.questions[i]);
    if (issue) return '第 ' + (i + 1) + ' 题 · ' + issue;
  }
  if (bytesOf(JSON.stringify(draft)) > 1572864) return '套卷正文过大，请拆分后导入。';
  return '';
}
