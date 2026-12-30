import { Chunk, Goal, Space, Topic, Source, current } from './Types';
import { brief, unique, requireThat } from './Common';
import { cite, searchChunks, chunkOf } from './Library';
import { scopeAlerts, studyYears } from './GoalGuide';
import { studyQuery } from './PaperPlanning';
import { VectorSearch, SemanticHit, passageKey } from './Embeddings';
import { headingOnly, examplePattern } from './TextIndex';
import { planExcerptLimit } from './PlanningAI';

export const PLAN_FOCUS: string[] = ['跟随目标', '先学重点', '边做边学', '考前查漏'];
const FOCUS_INSTRUCTIONS: string[] = ['', '先安排至多 4 个核心知识点，按先修顺序由浅入深，列出达标条件。',
  '用小任务带动学习，每个知识点给出具体练习和验证成果的方法。',
  '优先复习已明确的考试范围，区分必会内容和拓展建议，不推测考纲。'];

export function planInstruction(index: number, extra: string): string {
  const value = [FOCUS_INSTRUCTIONS[index] || '', extra.trim()].filter((text: string) => !!text).join('\n');
  requireThat(value.length <= 1600, '规划要求合计最多 1600 字，请缩短补充说明。');
  return value;
}

// Shortcuts are suggestions only. No answer, evidence or raw file information
// enters a request until the user chooses it and reviews the request.
export function answerOptions(g: Goal, question: string): string[] {
  const rows: string[] = [];
  if (/哪年|哪一年|哪一届|年份|时间|年度/.test(question)) {
    for (const year of studyYears(g.title + ' ' + g.target)) rows.push(year + ' 年');
  } else if (/学校|院校|专业|报考|考试|级别|方向/.test(question) && g.target.trim()) {
    rows.push(g.target.trim());
  } else if (/基础|学过|起点|经验|熟悉/.test(question)) {
    if (g.basis.trim()) rows.push(g.basis.trim());
    rows.push('从零开始', '学过一些', '准备冲刺');
  } else if (/范围|科目|大纲|章节/.test(question) && g.scope.trim()) {
    rows.push(g.scope.trim());
  } else if (/希望|学习目标|能力/.test(question) && g.ability.trim()) {
    rows.push(g.ability.trim());
  } else if (/是否|能否|需要吗|要不要|吗[？?]?$/.test(question)) {
    rows.push('是', '否');
  }
  rows.push('暂不确定，请留作待核实项');
  return unique(rows.filter((row: string) => row.length <= 36 && !/[\r\n]/.test(row))).slice(0, 3);
}

export interface ReadingHint { id: string; reason: string; offset?: number; }

export function recommendedEvidence(s: Space, papers: string[] = []): ReadingHint[] {
  const v = current(s);
  const files = s.sources.filter((f: Source) => !f.archived);
  if (!files.length) return [];
  const live = new Set<string>(files.map((f: Source) => f.id));
  const used = new Set<string>();
  const sections = new Set<string>();
  const rows: ReadingHint[] = [];
  const add = (chunk: Chunk, reason: string, offset: number = 0): void => {
    if (rows.length >= 3 || !live.has(chunk.source)) return;
    const key = examplePattern(passageKey(chunk, offset));
    const section = chunk.source + '/' + chunk.section;
    if (!key || used.has(key) || sections.has(section)) return;
    const hint: ReadingHint = {id: chunk.id, reason: reason};
    if (offset) hint.offset = offset;
    rows.push(hint);
    used.add(key);
    sections.add(section);
  };
  if (papers.length) {
    // No API call is needed for these suggestions. Only the user's selected papers contribute stems.
    try {
      const query = studyQuery(s, papers);
      const matches = new VectorSearch(s, '', query).results(30);
      const bodies = matches.filter((hit: SemanticHit) => !headingOnly(hit.chunk));
      for (const hit of bodies) add(hit.chunk, '试卷与目标匹配', hit.offset);
      if (rows.length) return rows;
    } catch (_) { /* A changed paper will be checked again at planning time. */ }
  }
  const linked = new Set<string>(v.topics.filter((t: Topic) => !t.skipped && !!t.source).map((t: Topic) => t.source));
  if (linked.size) {
    for (const c of s.chunks) {
      if (linked.has(c.id)) add(c, '已关联知识点',
        v.topics.find((t: Topic) => !t.skipped && t.source === c.id)?.sourceOffset || 0);
      if (rows.length === 3) return rows;
    }
  }
  const titles = v.topics.filter((t: Topic) => !t.skipped).slice(0, 6).map((t: Topic) => t.title).join(' ');
  const terms = (v.goal.title + ' ' + v.goal.scope.slice(0, 110) + ' ' + titles.slice(0, 100))
    .replace(/[，。、；;：:｜|]/g, ' ');
  for (const c of searchChunks(s, terms, '', 20, true)) add(c, '内容匹配');
  if (!rows.length) {
    // For unrelated materials use a clearly labelled sample of the latest
    // sources. Do not describe a fallback as supporting evidence.
    const recent = new Set<string>(files.slice(-3).map((f: Source) => f.id));
    for (const c of s.chunks) {
      if (!recent.has(c.source) || !c.text.trim()) continue;
      add(c, '资料开篇');
      recent.delete(c.source);
      if (!recent.size) break;
    }
  }
  return rows;
}

export function referenceAlert(s: Space, chosen: string[], offsets: number[] = []): string {
  const g = current(s).goal;
  if (!chosen.length || !['升学', '资格考试'].includes(g.type)) return '';
  const cap = planExcerptLimit(chosen.length);
  const input = chosen.map((id: string, i: number) => cite(s, id) + ' ' +
    (chunkOf(s, id)?.text || '').slice(offsets[i] || 0, (offsets[i] || 0) + cap)).join('\n');
  return scopeAlerts(g, input).join('\n');
}

export function materialTitle(file: Source): string {
  return brief(file.name.replace(/\.[^.]+$/, '').replace(/[\r\n]/g, ' '), 79) || '本机教材';
}
