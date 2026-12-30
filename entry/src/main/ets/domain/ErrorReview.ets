import { topicOffset } from './SourcePositions';
import { Edition, ResponseItem, Session, Space, Topic, current, REASONS, newNote, Note } from './Types';
import { brief, requireThat } from './Common';
import { available, identity } from './Bank';
import { chunkOf } from './Library';
import { belongsTo } from './TopicMap';
import { answered, answerText } from './Practice';
import { referenceText } from './QuizInteraction';
import { numericRule, numericVerdict } from './ExtendedQuestion';
import { fillParts, fillState } from '../model/Feedback';
import { objective } from '../model/Quiz';
import { requestData, RequestData } from './Protocol';
import { readObject, safeText } from './PlanningAI';

// Reasons describe one answer only. They never participate in scoring or mastery.
export const ERROR_REASONS: string[] = REASONS.concat(['粗心']);

function isUnit(value: string): boolean {
  return /^[a-zA-Zμ℃°%²³/·]*$/.test(value) || /^[\u4e00-\u9fff]{1,4}$/.test(value);
}

function quantityClues(q: Edition, a: ResponseItem): string[] {
  const w = q.written;
  if (!w || !['计算', '分步作答'].includes(w.form)) return [];
  const text = a.text.trim().replace(/^−/, '-');
  if (text.length > 128) return numericRule(q) ? ['文字答案未匹配数值格式'] : [];
  const match = /^([+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[Ee][+-]?[0-9]+)?)\s*(.*)$/.exec(text);
  if (!match) return numericRule(q) && text ? ['文字答案未匹配数值格式'] : [];
  const result: string[] = [];
  const unit = match[2];
  if (!numericRule(q)) {
    if (!a.ink && isUnit(unit)) result.push('只记录了数值结果，未见计算步骤');
    return result;
  }
  if (numericVerdict(q, text) !== 'wrong') return result;
  // Test one constraint at a time using the same numeric grader as practice.
  if (unit !== w.unit && /[=＋+*×÷]/.test(unit)) return ['请按数值与单位格式填写最终结果'];
  if (unit !== w.unit) {
    if (!unit) result.push('未写单位 ' + w.unit);
    else result.push(w.unit ? '单位与要求的 ' + w.unit + ' 不一致' : '本题只需填写数值');
  }
  if (numericVerdict(q, match[1] + ' ' + w.unit) === 'wrong') {
    result.push(w.digits ? '请复核数值与 ' + w.digits + ' 位有效数字' : '数值未通过容差校验');
  }
  return result;
}

export function errorClues(q: Edition, a: ResponseItem, r: Session): string {
  if (r.mode === '背题' || !['wrong', 'partial'].includes(a.verdict)) return '';
  if (!answered(a)) {
    const timed = r.mode === '模拟' && r.limit > 0 && r.finished >= r.started + r.limit * 60000;
    return (a.seen ? '本题未作答' : '本题未打开') + (timed ? ' · 交卷时已到 ' + r.limit + ' 分钟时限' : '');
  }
  const clues: string[] = [];
  if (objective(q)) {
    const chosen = a.picked.map((index: number) => String.fromCharCode(65 + index)).sort();
    const wrong = chosen.filter((letter: string) => !q.answer.includes(letter));
    const missed = q.answer.filter((letter: string) => !chosen.includes(letter));
    if (wrong.length) clues.push('错选 ' + wrong.join('、'));
    if (q.type === 'multiple' && missed.length) clues.push('漏选 ' + missed.join('、'));
  } else if (q.type === 'fill') {
    const keys = fillParts(q);
    const empty: number[] = [];
    const wrong: number[] = [];
    a.blanks.forEach((value: string, i: number) => {
      if (!value.trim()) empty.push(i + 1);
      else if (q.answerSource !== 'student_reference' && fillState(value, keys[2 * i + 1] || '', true) === 'wrong') wrong.push(i + 1);
    });
    if (empty.length) clues.push('第 ' + empty.join('、') + ' 空未填');
    if (wrong.length) clues.push('第 ' + wrong.join('、') + ' 空与参考答案不符');
  } else {
    quantityClues(q, a).forEach((v: string) => clues.push(v));
    if (a.ink) clues.push('含手写，请自行核对笔迹');
  }
  if (!clues.length && a.self) clues.push('本次自评为' + a.self);
  return clues.join(' · ') || '请对照参考答案检查步骤';
}

export interface ReviewSteps {
  topic: string;
  citation: string;
  offset?: number;
  variant?: boolean;
  foundation: Edition[];
  related: Edition[];
}

export function reviewSteps(s: Space, q: Edition): ReviewSteps {
  const topics = current(s).topics.filter((t: Topic) => !t.skipped);
  const attached = topics.filter((t: Topic) => q.topics.some((id: string) => belongsTo(t, id)));
  const topic = attached[0];
  const references = [q.citation].concat(attached.map((t: Topic) => t.source));
  attached.forEach((t: Topic) => t.extraSources?.forEach((id: string) => references.push(id)));
  const citation = references.find((id: string) => !!id && !!chunkOf(s, id)) || '';
  const steps: ReviewSteps = { topic: topic?.id || '', citation: citation, foundation: [], related: [] };
  const from = attached.find((t: Topic) => t.source === citation || t.extraSources?.includes(citation));
  if (citation) steps.offset = q.citation === citation ? q.sourceOffset || 0 : topicOffset(from, citation);
  if (!topic) return steps;
  const related = new Set<string>();
  const before = new Set<string>();
  attached.forEach((t: Topic) => {
    related.add(t.id);
    t.aliasIds?.forEach((id: string) => related.add(id));
    t.requires.forEach((id: string) => before.add(id));
  });
  topics.forEach((t: Topic) => {
    if (before.has(t.id)) t.aliasIds?.forEach((id: string) => before.add(id));
  });
  const seen = new Set<string>([identity(q)]);
  const live = available(s);
  steps.variant = live.some((x: Edition) => x.key === q.key);
  const rows = live.filter((x: Edition) => x.id !== q.id &&
    x.topics.some((id: string) => related.has(id) || before.has(id)));
  // Prefer verified variants. The same stem and options in another bank are not a new exercise.
  const ordered = rows.filter((x: Edition) => x.origin === 'AI 变式').concat(rows.filter((x: Edition) => x.origin !== 'AI 变式'));
  for (const x of ordered) {
    const key = identity(x);
    if (seen.has(key)) continue;
    if (x.topics.some((id: string) => related.has(id))) {
      if (steps.related.length < 2) steps.related.push(x);
    } else if (!steps.foundation.length) steps.foundation.push(x);
    seen.add(key);
    if ((!before.size || steps.foundation.length) && steps.related.length === 2) break;
  }
  return steps;
}

function solution(q: Edition): string {
  if (!objective(q)) return referenceText(q);
  return q.answer.map((key: string) => key + '　' + q.options[key.charCodeAt(0) - 65]).join('\n');
}

export function reviewCard(q: Edition, steps: ReviewSteps): Note {
  const n = newNote(steps.topic, steps.citation, q.key);
  if (steps.offset) n.sourceOffset = steps.offset;
  n.card = true;
  const options = q.options.map((v: string, i: number) => String.fromCharCode(65 + i) + '. ' + v).join('　');
  const front = q.stem + (options ? '\n' + options : '');
  n.title = front.length <= 160 && !q.stemImages?.length ? front : brief(q.stem, 140) || '复习图题';
  n.body = ('参考答案\n' + solution(q) + (q.analysis ? '\n\n解析\n' + q.analysis : '')).slice(0, 32000);
  return n;
}

interface ReviewInput {
  stem: string;
  options: string[];
  answer: string;
  reference: string;
  explanation: string;
  steps: string;
}

export interface ReasonCandidate { reason: string; quote: string; next: string; }

function needsProcess(steps: string): void {
  const compact = steps.replace(/\s/g, '').replace(/[。!！]+$/, '');
  const answer = compact.replace(/^(?:我|我的)?(?:最终)?(?:答案|结果|选项|选择|选)(?:是|为|了)?[：:]?/, '');
  const number = /^[+-]?[\d.]+(?:[Ee][+-]?\d+)?(.*)$/.exec(answer);
  requireThat(compact.length >= 5 && steps.length <= 1600 &&
    !/^(?:我)?(?:完全)?(?:无|不清楚|不知道|不会|没有|忘记了|不记得|忘了|想不起来)(?:解题)?(?:思路|过程|步骤)?$/.test(compact) &&
    !/^(?:[A-H、,，]+|正确|错误|对|错)$/i.test(answer) && !(number && isUnit(number[1])),
    '只有结果无法判断错因。请描述当时的思路、关键步骤或卡住的地方。');
}

export function diagnosisRequest(q: Edition, a: ResponseItem, steps: string): RequestData {
  needsProcess(steps);
  const input: ReviewInput = { stem: q.stem.slice(0, 2400), options: q.options.map((o: string) => o.slice(0, 400)),
    answer: (q.type === 'short' ? a.text : answerText(a)).slice(0, 1600), reference: solution(q).slice(0, 1800),
    explanation: (q.analysis || '').slice(0, 1200), steps: steps.trim() };
  const instruction = '对照参考答案和用户补充的解题过程 steps，仅提出本次作答的一条可能原因。' +
    '不评判能力或性格，不改分，不根据作答结果推测心理状态。无过程、过程不足、图像缺失影响判断或依据不足时' +
    '只返回 {"reason":"证据不足"}。否则只返回 {"reason":"原因","quote":"逐字摘自 steps 的 4 至 100 字连续原文",' +
    '"next":"针对该步骤的一条具体做法，120 字内"}。原因必须从以下选项中选择一个：' + ERROR_REASONS.join('、') + '。';
  return requestData(instruction, JSON.stringify(input), 500);
}

export function reasonCandidate(reply: string, steps: string): ReasonCandidate | undefined {
  needsProcess(steps);
  const input = readObject(reply) as ReasonCandidate;
  if (input.reason === '证据不足') return undefined;
  requireThat(ERROR_REASONS.includes(input.reason), '模型未给出有效的候选原因，请自行选择。');
  const quote = safeText(input.quote, 100);
  requireThat(quote.length >= 4 && steps.includes(quote), '候选没有引用你的实际步骤，已忽略。');
  return { reason: input.reason, quote: quote, next: safeText(input.next, 120) };
}
