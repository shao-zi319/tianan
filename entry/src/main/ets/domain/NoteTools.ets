import { Note, newNote, Space } from './Types';
import { requireThat } from './Common';
import { readObject, safeText, authorizedText } from './PlanningAI';
import { RequestData, requestData } from './Protocol';

export const NOTE_FORMS: string[] = ['笔记草稿', '公式卡', '概念对照', '摘要', '背诵卡', '填空卡'];

export interface Cloze {
  front: string;
  back: string;
  keys: string[];
  valid: boolean;
}

// Only explicit cloze cards interpret double braces. All other notes preserve
// their Markdown and formula source verbatim.
export function cloze(body: string): Cloze {
  const keys: string[] = [];
  const exp = /\{\{([^{}\n\r]{1,160})\}\}/g;
  let start = 0;
  let front = '';
  let back = '';
  let match = exp.exec(body);
  let valid = true;
  while (match && keys.length <= 12) {
    const fragment = body.slice(start, match.index);
    const value = match[1].trim();
    if (!value || /\{\{|\}\}/.test(fragment) || body[match.index - 1] === '{' || body[exp.lastIndex] === '}') valid = false;
    keys.push(value);
    front += fragment + '【第' + keys.length + '空】';
    back += fragment + value;
    start = exp.lastIndex;
    match = exp.exec(body);
  }
  const last = body.slice(start);
  valid = valid && keys.length > 0 && keys.length <= 12 && !/\{\{|\}\}/.test(last);
  return { front: valid ? front + last : '', back: valid ? back + last : body, keys: valid ? keys : [], valid: valid };
}

export function verifyRecall(n: Note): void {
  if (n.cloze) requireThat(n.card && cloze(n.body).valid,
    '填空卡需要用 {{答案}} 标记 1 至 12 处，每处不超过 160 字，不能嵌套或跨行。');
}

export function matchedRecall(keys: string[], values: string[]): number {
  return keys.filter((key: string, i: number) => values[i]?.trim() === key).length;
}

interface DraftPayload { title: string; body: string; }
interface DraftInput { title: string; body: string; excerpt: string; }

export function noteRequest(s: Space, n: Note, form: string): RequestData {
  requireThat(NOTE_FORMS.includes(form), '请选择生成类型。');
  const input: DraftInput = {title: n.title.slice(0, 160), body: n.body.slice(0, 4000),
    excerpt: authorizedText(s, n.citation, 3000, n.sourceOffset || 0)};
  requireThat(!!(input.title.trim() || input.body.trim() || input.excerpt.trim()), '请填写标题、正文或选择一段资料。');
  const type = form === '填空卡' ? '正文中用 {{答案}} 包围 1 到 6 个要回忆的短语，不能嵌套或跨行。标题只写主题，不泄露答案。' :
    form === '公式卡' ? '正面问适用条件，背面写公式、变量释义和边界。' :
    form === '背诵卡' ? '标题写问题，正文写精简答案。' :
    form === '概念对照' ? '用表格比较容易混淆的概念，列出关键差别和辨析示例。' : '保留关键结论和必要限定。';
  const instruction = '结合所给文字起草一篇' + form + '。' + type +
    '只返回 {"title":"标题","body":"正文"}。标题不超过 150 字，正文不超过 4000 字。' +
    '可用 Markdown 和 LaTeX，不要添加外链。将所给资料与模型补充区分开，勿编造引用。';
  return requestData(instruction, JSON.stringify(input), 1800);
}

export function generatedNote(source: Note, form: string, text: string): Note {
  requireThat(NOTE_FORMS.includes(form), '请选择生成类型。');
  const reply = readObject(text) as DraftPayload;
  const draft = newNote(source.topic, source.citation, source.key);
  if (source.citation && source.sourceOffset) draft.sourceOffset = source.sourceOffset;
  draft.title = safeText(reply.title, 150);
  draft.body = safeText(reply.body, 4000);
  draft.card = ['公式卡', '填空卡', '背诵卡'].includes(form);
  if (form === '填空卡') draft.cloze = true;
  verifyRecall(draft);
  return draft;
}
