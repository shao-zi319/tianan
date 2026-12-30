import { Space, Topic, Note, TopicEdge, Task, Activity, Source, activePlan, current } from './Types';
import { brief, copy, dateKey, plusDays, requireThat } from './Common';
import { chunkOf, searchChunks } from './Library';
import { daily } from './Planner';
import { summarize, Mastery } from './Practice';
import { mistakeLabels } from './Jobs';
import { belongsTo } from './TopicMap';
import { Lesson, lessonForTopic, validateLesson } from './Lesson';

export interface LessonGuide {
  topic: string;
  citation: string;
  candidate: string;
  reason: string;
  style: string;
  title: string;
  goal: string;
}

function linked(t: Topic, piece: string): boolean {
  return !!piece && (t.source === piece || !!t.extraSources?.includes(piece));
}

// Use the exact referenced version. Do not silently substitute revised text or
// attach a keyword match to a request. Only the reader can opt into that match.
export function teachingSource(s: Space, topic: string): string {
  const t = current(s).topics.find((v: Topic) => belongsTo(v, topic));
  if (!t) return '';
  const ids = [t.source].concat(t.extraSources || []).filter((v: string) => !!v);
  if (!ids.length) return '';
  const live = new Set<string>(s.sources.filter((f: Source) => !f.archived).map((f: Source) => f.id));
  const refs = new Set<string>(ids);
  const ready = new Set<string>();
  for (const c of s.chunks) if (refs.has(c.id) && live.has(c.source) && c.text.trim()) ready.add(c.id);
  return ids.find((id: string) => ready.has(id)) || '';
}

function weakScore(m: Mastery): number {
  return m.wrong ? 1000 + Math.min(99, m.wrong) : m.due ? 100 + Math.min(99, m.due) : 0;
}

export function lessonGuide(s: Space, day: string = dateKey(), requested = '', excerpt = ''): LessonGuide {
  const v = current(s);
  const topics = v.topics.filter((t: Topic) => !t.skipped);
  const piece = excerpt ? chunkOf(s, excerpt) : undefined;
  const goal = v.goal;
  const profile = summarize(s, day);
  const byId = new Map<string, Mastery>();
  for (const row of profile) byId.set(row.topic, row);
  let chosen = requested ? v.topics.find((t: Topic) => belongsTo(t, requested)) : undefined;
  let reason = chosen ? '当前知识点' : '';
  if (!chosen && piece) {
    chosen = topics.find((t: Topic) => linked(t, piece.id));
    reason = '当前阅读片段';
  }
  if (!chosen && !piece && !requested && topics.length) {
    const agenda = s.state === '学习中' ? daily(s, day) : undefined;
    const active = new Set<string>(topics.map((t: Topic) => t.id));
    const due = agenda?.tasks.find((t: Task) => t.kind === '学习' && active.has(t.topic));
    let weak: Topic | undefined = undefined;
    let score = 0;
    for (const t of topics) {
      const m = byId.get(t.id);
      if (m && weakScore(m) > score) { weak = t; score = weakScore(m); }
    }
    if (due) {
      chosen = topics.find((t: Topic) => t.id === due.topic);
      reason = due.date < day ? '待补学习任务' : '今日学习任务';
    } else if (weak) {
      chosen = weak;
      reason = score >= 1000 ? '错题待巩固' : '到期复习';
    } else if (agenda?.focus.length) {
      chosen = topics.find((t: Topic) => t.id === agenda.focus[0]);
      reason = '今日练习';
    }
    if (!chosen && agenda) {
      const done = new Set<string>(s.activity.filter((a: Activity) => !!a.task).map((a: Activity) => a.task));
      const next = activePlan(s)?.tasks.find((t: Task) => t.kind === '学习' && active.has(t.topic) && !done.has(t.id));
      if (next) {
        chosen = topics.find((t: Topic) => t.id === next.topic);
        reason = next.date <= day ? '待补学习任务' : '接下来的学习任务 · ' + next.date;
      }
    }
    if (!chosen) {
      chosen = topics.find((t: Topic) => t.confidence === '完全不会') || topics[0];
      reason = chosen.confidence === '完全不会' ? '自评薄弱' : '学习目录';
    }
  }
  const topic = chosen?.id || '';
  const citation = piece?.id || teachingSource(s, topic);
  const title = (chosen?.title || piece?.section || brief(piece?.text || '', 40) || goal.title || s.title).slice(0, 80);
  const m = byId.get(topic);
  const mistakes = m?.wrong ? mistakeLabels(s).get(topic) || [] : [];
  const comparison = mistakes.includes('概念不清') || mistakes.includes('记忆混淆');
  const compare = chosen?.links?.some((link: TopicEdge) => link.kind === '易混淆');
  const exam = goal.deadline && goal.deadline >= day && goal.deadline <= plusDays(day, 7);
  let style = '循序渐进';
  if (m?.wrong) {
    reason += ' · 还有 ' + m.wrong + ' 道错题';
    style = comparison ? '概念对比' : '例题带练';
  } else if (exam || m?.due) {
    reason += exam ? ' · 一周内截止' : ' · 有待复习题';
    style = '考前速览';
  } else if (compare) {
    reason += ' · 易混淆知识点';
    style = '概念对比';
  } else if (chosen?.concept === '计算' || chosen?.concept === '应用' || /应试|刷题|例题/.test(goal.preference)) {
    style = '例题带练';
  }
  const candidate = !citation && chosen && chosen.title.trim().length >= 2 ?
    searchChunks(s, chosen.title, '', 1)[0]?.id || '' : '';
  const action = style === '概念对比' ? '能区分相关概念并举例说明' :
    style === '例题带练' ? '能独立完成一道例题并解释每一步' :
    style === '考前速览' ? '能独立回忆关键结论和适用条件' : '能用自己的话解释';
  return {topic: topic, title: title, citation: citation, candidate: candidate, style: style,
    reason: reason || '学习目标', goal: chosen?.objective.trim() || (style === '循序渐进' ? action + title : title + ' · ' + action)};
}

export function guidedLesson(s: Space, guide: LessonGuide, note?: Note): Lesson {
  const topic = note ? note.topic : guide.topic;
  const citation = note ? note.citation : guide.citation;
  const unit = lessonForTopic(s, topic, note, citation);
  unit.title = (note?.title.trim() || guide.title).slice(0, 80);
  unit.goal = (note && !note.topic ? '能用自己的话解释' + unit.title : guide.goal).slice(0, 350);
  unit.prior = unit.prior.slice(0, 500);
  // lessonForTopic falls back to the topic's source. Respect an explicit empty
  // selection, in particular for a note or an archived source.
  if (!citation && !note?.body) unit.intro = '';
  return unit;
}

// A local recall exercise, with unchanged excerpts and no inferred facts.
export function readingLesson(seed: Lesson): Lesson {
  const unit = copy(seed);
  requireThat(!!unit.intro.trim(), '选一段原文或一篇有正文的笔记，再生成自学课。');
  const lines = unit.intro.replace(/([。！？])/g, '$1\n').split(/\r?\n/)
    .map((line: string) => line.trim()).filter((line: string) => !!line && line.length < 600);
  unit.demo = '步骤';
  unit.example = '围绕「' + unit.title + '」说出要点，再逐步对照原文。';
  unit.hint = unit.prior ? '先回忆' + unit.prior : '先找出关键词，试着不用原句解释。';
  unit.steps = lines.length > 1 ? lines.slice(0, 5).join('\n') :
    '先用一句话概括这段材料。\n指出支撑你判断的原句。\n给出一个符合原意的例子。';
  unit.test = '合上材料，能独立完成这个目标吗？\n' + unit.goal;
  unit.answer = '自行核对';
  unit.explanation = '';
  unit.origin = unit.origin === '本机笔记' ? '本机笔记 · 自学' : '本机资料 · 自学';
  validateLesson(unit);
  return unit;
}

export function suggestedForm(note: Note): string {
  if (note.cloze) return '填空卡';
  if (note.card) return '背诵卡';
  if (/\$[^$]+\$|公式|方程/.test(note.body)) return '公式卡';
  if (/区别|对比|混淆/.test(note.title + note.body)) return '概念对照';
  return note.body.length > 500 ? '摘要' : '笔记草稿';
}
