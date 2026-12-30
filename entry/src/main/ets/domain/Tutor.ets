import { ChatTurn, Edition, ResponseItem, Session, Space, Topic, current, topicTitle } from './Types';
import { brief, requireThat, stamp, uid } from './Common';
import { RequestData, ChatMessage, requestData } from './Protocol';
import { selectedText } from './PlanningAI';
import { cite } from './Library';
import { editionOf } from './Bank';

export const TUTOR_MODES: string[] = ['分步讲解', '直接讲解', '引导提问', '概念对比', '检查步骤', '快速复习', '依据资料', '只给提示'];

export interface ContextInput {
  thread: string;
  topic: string;
  key: string;
  citation: string;
  session: string;
  mode: string;
  prompt: string;
  answer: string;
  history: boolean;
}

interface Exercise { type: string; stem: string; options: string[]; reference: string; analysis: string; }
interface ChatInput {
  task: string;
  mode: string;
  topic: string;
  excerpt: string;
  question: Exercise | null;
  student: string;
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
      '\n\n' + (c.citation ? '提供的资料片段 · ' + cite(s, c.citation) : '模型补充 · 未附资料');
  }).join('\n\n---\n\n') + '\n';
}

function instruction(mode: string): string {
  if (mode === '只给提示') return '只给一个切入点，再提一个小问题。不可直接给答案、选项、最终数值或完整推导。';
  if (mode === '评阅作答') return '对照参考答案分点讲清符合、遗漏和改进之处。没有解题过程时说明不确定性。只评阅实际可见的文字，不能评价未发送的笔迹。不要直接打分。';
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
  requireThat(!item || item.checked || hint, '作答前只能请求提示。');
  requireThat(input.mode !== '评阅作答' || !!input.answer.trim(), '请补充可供评阅的作答文字。');
  const data: ChatInput = { task: 'tutor', mode: input.mode, topic: input.topic ? topicTitle(s, input.topic) : '',
    excerpt: selectedText(s, input.citation), question: null, student: hint ? '' : input.answer.trim().slice(0, 6000),
    prompt: input.prompt.trim() };
  if (input.key) {
    const q = editionOf(s, input.key);
    const reference = !hint && !!item?.checked;
    data.question = { type: q.type, stem: q.stem, options: q.options,
      reference: reference ? q.reference || q.answer.join('、') : '', analysis: reference ? q.analysis : '' };
  }
  const rule = instruction(input.mode) + '用清晰的中文和必要的 Markdown、LaTeX。' +
    '若提供 excerpt，区分摘录依据和模型补充，引用仅可标记为“所给片段”。不输出网址、伪造页码、脚本或 HTML。';
  const req = requestData(rule, JSON.stringify(data), hint ? 400 : 2400, !hint);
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
