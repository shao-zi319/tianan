import { ChatTurn, ResponseItem, Session, Space, topicTitle, current } from './Types';
import { requireThat, stamp, uid } from './Common';
import { RequestData, ChatMessage, requestData } from './Protocol';
import { authorizedText } from './PlanningAI';
import { cite } from './Library';
import { needsSelf, recordRating } from './Practice';
import { editionOf } from './Bank';

export const TUTOR_MODES: string[] = ['分步讲解', '直接讲解', '引导提问', '概念对比', '检查步骤', '快速复习', '依据资料', '只给提示'];

export interface ContextInput {
  sourceOffset?: number;
  thread: string;
  topic: string;
  key: string;
  citation: string;
  session: string;
  mode: string;
  prompt: string;
  answer: string;
  history: boolean;
  preferences?: boolean;
  withInk?: boolean;
}

interface Exercise { type: string; stem: string; options: string[]; reference: string; analysis: string; }
interface ChatInput {
  task: string;
  mode: string;
  topic: string;
  excerpt: string;
  question: Exercise | null;
  student: string;
  preference?: string;
  prompt: string;
}

export function chatLog(s: Space, thread: string): ChatTurn[] {
  return s.chats.filter((c: ChatTurn) => c.thread === thread);
}

export function sessionsMatching(s: Space, query: string): ChatTurn[] {
  const ids = new Set<string>();
  const rows: ChatTurn[] = [];
  const needle = query.trim().toLowerCase();
  for (let i = s.chats.length - 1; i >= 0; i--) {
    const c = s.chats[i];
    if (ids.has(c.thread)) continue;
    if (needle && !(c.prompt + ' ' + c.answer + ' ' + topicTitle(s, c.topic)).toLowerCase().includes(needle)) continue;
    ids.add(c.thread);
    rows.push(c);
  }
  return rows;
}

export function exportChat(s: Space, id: string): string {
  return '# 题岸 · 导师会话\n\n' + chatLog(s, id).map((c: ChatTurn) => {
    return '## ' + c.prompt + '\n\n' + stamp(c.time) + ' · ' + c.model + '\n\n' + c.answer +
      '\n\n' + (c.citation ? '提供的资料片段 · ' + cite(s, c.citation) + (c.sourceOffset ? ' · 从第 ' + (c.sourceOffset + 1) + ' 字起' : '') : '模型补充 · 未附资料');
  }).join('\n\n---\n\n') + '\n';
}

function instruction(mode: string): string {
  if (mode === '只给提示') return '只给一个切入点，再提一个小问题。不可直接给答案、选项、最终数值或完整推导。';
  if (mode === '评阅作答') return '对照参考答案分点讲清符合、遗漏和改进之处。没有解题过程时说明不确定性。只评阅可见文字和已提供的手写图片，不能推测未发送的内容。最后另起一行写“建议判定：正确”、“建议判定：部分正确”、“建议判定：错误”之一。缺少依据或无法辨认写“建议判定：待核对”。不直接打分。';
  if (mode === '引导提问') return '先问一个启发性问题，等用户尝试。不要立即给出解法。';
  if (mode === '快速复习') return '概括三个要点，补一道回忆问题。';
  if (mode === '概念对比') return '用表格或短例子准确对比易混概念，列出判断依据。';
  if (mode === '检查步骤') return '按用户给出的过程逐步检查，定位最早可确定的错误并提出验证方法。';
  if (mode === '直接讲解') return '直接回答问题，然后用一个例子验证结论。';
  if (mode === '答后讲解') return '结合题目与作答解释关键步骤、常见误区，给出再练习建议。';
  if (mode === '依据资料') return '以输入 excerpt 作为唯一依据。必要时明确说明资料不足。';
  return '先解释概念，再给一个由浅入深的例子，最后给出一个检验理解的问题。';
}

function answerItem(s: Space, input: ContextInput): ResponseItem | undefined {
  if (!input.session || !input.key) return undefined;
  const r = s.sessions.find((item: Session) => item.id === input.session);
  return r?.items.find((a: ResponseItem) => a.key === input.key);
}

export function tutorRequest(s: Space, input: ContextInput): RequestData {
  requireThat(!!input.prompt.trim() && input.prompt.length <= 3000, '请填写问题或选择一个提问建议。');
  requireThat(input.mode !== '依据资料' || !!input.citation, '请为依据资料模式选择一段原文。');
  const item = answerItem(s, input);
  const hint = input.mode === '只给提示';
  const recite = input.mode === '答后讲解' && !!item?.assisted;
  requireThat(!item || item.checked || hint || recite, '作答前只能请求提示。');
  const image = input.withInk && input.mode === '评阅作答' && item?.checked ? item.ink : '';
  requireThat(input.mode !== '评阅作答' || !!input.answer.trim() || !!image, '请补充作答文字，或选择附上本题手写图片。');
  const data: ChatInput = { task: 'tutor', mode: input.mode, topic: input.topic ? topicTitle(s, input.topic) : '',
    excerpt: authorizedText(s, input.citation, 6000, input.sourceOffset || 0), question: null, student: hint ? '' : input.answer.trim().slice(0, 6000),
    prompt: input.prompt.trim() };
  if (input.preferences) data.preference = current(s).goal.preference.slice(0, 300);
  if (input.key) {
    const q = editionOf(s, input.key);
    const reference = !hint && (!!item?.checked || recite);
    data.question = { type: q.type, stem: q.stem, options: q.options,
      reference: reference ? q.reference || q.answer.join('、') : '', analysis: reference ? q.analysis : '' };
  }
  const rule = instruction(input.mode) + '用清晰的中文和必要的 Markdown、LaTeX。' +
    '若提供 excerpt，区分摘录依据和模型补充，引用仅可标记为“所给片段”。不输出网址、伪造页码、脚本或 HTML。';
  const req = requestData(rule, JSON.stringify(data), hint ? 400 : 2400, !hint);
  if (image) req.ink = image;
  if (input.history && !hint) {
    const history = chatLog(s, input.thread).slice(-2);
    const messages: ChatMessage[] = [req.messages[0]];
    for (const turn of history) {
      messages.push({role: 'user', content: turn.prompt.slice(0, 1200)});
      messages.push({role: 'assistant', content: turn.answer.slice(0, 2400)});
    }
    messages.push(req.messages[1]);
    req.messages = messages;
  }
  return req;
}

export function appendReply(s: Space, input: ContextInput, text: string, model: string): ChatTurn {
  requireThat(!!text.trim() && text.length <= 60000, '回复为空或过长。');
  const item = answerItem(s, input);
  if (item && !item.checked) item.assisted = true;
  const turn: ChatTurn = { id: uid('turn'), thread: input.thread, topic: input.topic, key: input.key, citation: input.citation,
    prompt: input.mode + ' · ' + input.prompt.trim(), answer: text, model: model, time: Date.now() };
  if (input.sourceOffset && input.citation) turn.sourceOffset = input.sourceOffset;
  s.chats.push(turn);
  return turn;
}

export function attachAdvice(s: Space, session: string, c: ChatTurn): void {
  const r = s.sessions.find((item: Session) => item.id === session);
  const answer = r?.items.find((a: ResponseItem) => a.key === c.key);
  if (answer?.checked) {
    answer.advice = c.answer;
    return;
  }
  requireThat(false, '无法关联到已提交的作答。');
}

// Use only the final explicit verdict. Ambiguous replies can be kept as advice but cannot change a grade.
export function reviewMark(text: string): string {
  const lines = text.trim().split(/\r?\n/).map((line: string) => line.trim().replace(/\*\*/g, ''));
  const decisions = lines.filter((line: string) => /^建议判定\s*[:：]/.test(line));
  if (decisions.length !== 1 || decisions[0] !== lines[lines.length - 1]) return '';
  const match = /^建议判定\s*[:：]\s*(正确|部分正确|错误)[。.]?$/.exec(decisions[0]);
  return match ? match[1] : '';
}

export function acceptReview(s: Space, session: string, c: ChatTurn): void {
  const r = s.sessions.find((item: Session) => item.id === session);
  const mark = reviewMark(c.answer);
  requireThat(!!mark && c.prompt.startsWith('评阅作答 · ') && needsSelf(editionOf(s, c.key)),
    '这条回复没有明确的主观题评阅建议。');
  if (!r) { requireThat(false, '练习记录已失效。'); return; }
  const i = r.items.findIndex((a: ResponseItem) => a.key === c.key);
  requireThat(i >= 0 && r.items[i].checked, '请先提交本题作答。');
  if (r.items[i].self !== mark) {
    recordRating(s, r, i, mark);
    const log = s.activity[s.activity.length - 1];
    log.kind = '采纳评阅';
    log.detail += ' · ' + c.id + ' · ' + c.model;
  }
  attachAdvice(s, session, c);
}
