import { Space, Topic, Note, current, newNote, DRILL_STYLES } from './Types';
import { AdviceMemory } from './AIForms';
import { Mastery, summarize, evidence, Evidence } from './Practice';
import { available } from './Bank';
import { topicAliases } from './TopicMap';
import { mistakeLabels } from './Jobs';
import { safeText, readObject } from './PlanningAI';
import { requestData, RequestData } from './Protocol';
import { requireThat, dateKey, brief } from './Common';

export interface RevisionTopic {
  topic: Topic;
  record: Mastery;
  example: string;
  reasons: string[];
  actions: string[];
}
interface Totals {
  independent: number;
  correct: number;
  assisted: number;
  due: number;
  wrong: number;
  delayed: number;
  variants: number;
}
interface AdviceInput { task: string; topic: string; totals: Totals; reasons: string[]; actions: string[]; }
interface AdviceResult { action: string; style: string; reason: string; verify: string; }

// Prefer a current mistake, then an assisted example, then one due for review. Never draw on a superseded edition.
function rank(e: Evidence): number { return e.wrong ? 3 : !e.lastIndependent ? 2 : 1; }

export function revisionTopics(s: Space, day: string = dateKey()): RevisionTopic[] {
  const topics = current(s).topics.filter((t: Topic) => !t.skipped);
  const aliases = topicAliases(topics);
  const history = evidence(s);
  const reasons = mistakeLabels(s);
  const examples = new Map<string, Evidence>();
  for (const q of available(s)) {
    if (q.topics.length !== 1) continue;
    const id = aliases.get(q.topics[0]) || q.topics[0];
    const ev = history.get(q.key);
    if (!ev) continue;
    const old = examples.get(id);
    if (!old || rank(old) < rank(ev) || (rank(old) === rank(ev) &&
      ((ev.due <= day && old.due > day) || ((ev.due <= day) === (old.due <= day) && ev.lastTime > old.lastTime)))) {
      examples.set(id, ev);
    }
  }
  const result: RevisionTopic[] = [];
  const rows = summarize(s, day, topics);
  rows.forEach((m: Mastery, i: number) => {
    const example = examples.get(m.topic);
    if (!example) return;
    const actions: string[] = [];
    if (m.due) actions.push('复习到期题');
    if (m.wrong) actions.push('巩固错题');
    if (!actions.length) actions.push('专项练习');
    actions.push('重读本节', '例题课堂', '同类变式');
    result.push({topic: topics[i], record: m, example: example.key, reasons: reasons.get(m.topic) || [], actions: actions});
  });
  return result.sort((a: RevisionTopic, b: RevisionTopic) => b.record.wrong - a.record.wrong ||
    b.record.due - a.record.due || Number(!!a.record.samples) - Number(!!b.record.samples) ||
    a.record.delayed - b.record.delayed || b.topic.priority - a.topic.priority);
}

function payload(focus: RevisionTopic): string {
  const m = focus.record;
  const counts: Totals = {independent: m.samples, correct: m.right, assisted: m.assisted,
    wrong: m.wrong, due: m.due, delayed: m.delayed, variants: m.variants};
  const data: AdviceInput = {task: '复习建议', topic: focus.topic.title, totals: counts,
    reasons: focus.reasons.slice(), actions: focus.actions.slice()};
  return JSON.stringify(data);
}

export function revisionRequest(focus: RevisionTopic): RequestData {
  return requestData('仅输出一个 JSON 对象 {"action":"可选动作","style":"训练方式","reason":"建议理由","verify":"怎样自查"}。' +
    '为这个知识点推荐一个可立即开始的小练习。action 必须取自 actions，style 只可选' + DRILL_STYLES.join('、') +
    '。reason 和 verify 分别为 1 到 300 字。依据汇总数据给出具体做法，不能编造题意、成绩、学生经历或教材出处。' +
    'independent 和 correct 仅指独立作答次数及答对次数，assisted 是辅助作答，wrong 是当前未订正题数，due 是到期题数，' +
    'variants 是独立答对的不同题数，delayed 是通过延迟复查的题数。没有独立证据时建议先无提示验证。' +
    'reasons 仅为历史错因标签。不要评价是否已掌握、不要代改计划或给出原题答案。', payload(focus), 960);
}

export function focusLabel(m: Mastery): string {
  return '独立答对 ' + m.right + ' / ' + m.samples + ' 次 · 辅助 ' + m.assisted + ' 次\n' +
    '未订正 ' + m.wrong + ' 题 · 到期 ' + m.due + ' 题 · 延迟复查 ' + m.delayed + ' 题';
}

export function revisionAdvice(s: Space, focus: RevisionTopic, day: string, raw: string = '', model: string = ''): AdviceMemory {
  const m = focus.record;
  const result: AdviceResult = raw ? readObject(raw) as AdviceResult : {
    action: focus.actions[0], style: m.wrong ? '辨析条件' : !m.samples ? '基础回忆' : m.variants < 2 ? '分步推理' : '迁移应用',
    reason: m.wrong ? '先回想上次漏掉的条件，再做一次对比。' : !m.samples ? '还没有独立作答记录。合上讲义，试一次不看提示的练习。' :
      m.due ? '到了复习时间，先回忆方法，再作答。' : '换一道不同条件的题，检验能否独立运用。',
    verify: '说出关键条件和解题理由。答完再对照解析，在下次到期时重新验证。'};
  requireThat(!model || !!raw.trim(), '没有收到复习建议。');
  requireThat(focus.actions.includes(result.action) && DRILL_STYLES.includes(result.style), '复习建议超出可选范围，请重新生成。');
  return {topic: m.topic, version: current(s).id, day: day, metrics: payload(focus), action: result.action,
    style: result.style, reason: safeText(result.reason, 300), verify: safeText(result.verify, 300),
    model: model ? safeText(model, 128) : '', saved: ''};
}

export function applicable(s: Space, day: string, focus: RevisionTopic, memory: AdviceMemory): boolean {
  return day === memory.day && current(s).id === memory.version && focus.topic.id === memory.topic &&
    payload(focus) === memory.metrics && focus.actions.includes(memory.action) && DRILL_STYLES.includes(memory.style);
}

export function revisionNote(s: Space, day: string, focus: RevisionTopic, memory: AdviceMemory): Note {
  requireThat(applicable(s, day, focus, memory) && !memory.saved, '学习记录已更新或已保存，请重新查看。');
  const note = newNote(focus.topic.id);
  note.title = brief('复习建议 · ' + focus.topic.title, 155);
  note.body = day + ' · ' + (memory.model ? '模型建议 · ' + memory.model : '本机建议') + '\n' +
    focusLabel(focus.record) + '\n\n' + memory.action + ' · ' + memory.style + '\n' + memory.reason +
    '\n\n自查方法\n' + memory.verify;
  return note;
}
