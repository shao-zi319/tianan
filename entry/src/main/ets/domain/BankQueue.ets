import { Space, TextLink, Job, Batch, TYPES, DIFFICULTY, current, activePlan } from './Types';
import { daily } from './Planner';
import { practiceGaps } from './PlanCredit';
import { candidates, selection } from './Practice';
import { topicAliases, resolveIds } from './TopicMap';
import { coverage, currentQuestions, Coverage } from './Bank';
import { requireThat, dateKey, messageOf, copy } from './Common';
import { BANK_JOB, newBatch, questionPrompt } from './PlanningAI';
import { Target, pendingRequests, mistakeLabels, writingReferences, lessonContext, connectWriting } from './Jobs';
import { targetedJob } from './PaperBuilder';
import { ModelProfile, cost, canReserve, canSend } from './Model';
import { inputEstimate, requestBody, RequestData } from './Protocol';

export interface BuildRow {
  projected: Coverage;
  missing: number;
  reviewing: number;
  reserved: number;
  next: string;
  citation: string;
}

export interface BuildPlan {
  rows: BuildRow[];
  gap: number;
  count: number;
  ready: number;
  reviewing: number;
  reserved: number;
  jobs: string[];
}

export function emptyBuild(): BuildPlan {
  return { rows: [], gap: 0, count: 0, ready: 0, reviewing: 0, reserved: 0, jobs: [] };
}

function reserve(row: BuildRow, type: string, level: number, reviewing: boolean): void {
  const pos = TYPES.indexOf(type) * DIFFICULTY.length + level - 1;
  if (!TYPES.includes(type) || level < 1 || level > DIFFICULTY.length) return;
  row.projected.cells[pos]++;
  if (reviewing) row.reviewing++;
  else row.reserved++;
}

// Pending items reserve their own cells without becoming usable. A missing specific
// type is still a gap when an abundance of other types fills the overall quota.
export function bankQueue(s: Space, excludingJob: string = ''): BuildPlan {
  const result = emptyBuild();
  const rows = new Map<string, BuildRow>();
  const aliases = topicAliases(current(s).topics);
  const hidden = new Set<string>(s.excluded);
  const liveSources = new Set<string>();
  for (const source of s.sources) if (!source.archived) liveSources.add(source.id);
  const citations = new Set<string>();
  for (const c of s.chunks) if (liveSources.has(c.source) && c.text.trim()) citations.add(c.id);
  for (const c of coverage(s)) {
    if (c.topic.skipped) continue;
    const source = [c.topic.source].concat(c.topic.extraSources || []).find((id: string) => citations.has(id));
    rows.set(c.topic.id, {projected: c, missing: c.gap, reviewing: 0, reserved: 0, next: '', citation: source || ''});
  }
  for (const q of currentQuestions(s)) {
    if (q.verified || hidden.has(q.key)) continue;
    for (const id of resolveIds(q.topics, aliases)) {
      const row = rows.get(id);
      if (row) reserve(row, q.type, q.level, true);
    }
  }
  const papers = new Set<string>();
  for (const p of s.papers) if (!p.archived) papers.add(p.id);
  for (const job of s.jobs) {
    if (job.id === excludingJob || job.kind !== BANK_JOB || job.state === '已取消' || job.state === '已完成' ||
      (job.paper && !papers.has(job.paper))) continue;
    let used = false;
    for (const b of job.batches) {
      const row = rows.get(b.topic);
      if (!row || b.count <= b.accepted || b.types.length !== b.count - b.accepted) continue;
      for (const type of b.types) reserve(row, type, b.level, false);
      used = true;
    }
    if (used) result.jobs.push(job.id);
  }
  const plan = activePlan(s);
  if (plan && s.state === '学习中') {
    const done = new Set<string>();
    for (const a of s.activity) if (a.task) done.add(a.task);
    for (const t of plan.tasks) {
      const row = rows.get(t.topic);
      if (row && !done.has(t.id) && (!row.next || t.date < row.next)) row.next = t.date;
    }
  }
  for (const row of Array.from(rows.values())) {
    const c = row.projected;
    const mandatory = (c.topic.minima || []).reduce((n: number, minimum: number, pos: number) =>
      n + Math.max(0, minimum - c.cells[pos]), 0);
    c.gap = Math.max(mandatory, c.topic.target - c.ready - row.reviewing - row.reserved);
    result.count += c.gap;
    result.gap += row.missing;
    result.ready += c.ready;
    result.reviewing += row.reviewing;
    result.reserved += row.reserved;
    if (row.missing) result.rows.push(row);
  }
  result.rows.sort((a: BuildRow, b: BuildRow) => {
    if (a.next !== b.next) return !a.next ? 1 : !b.next ? -1 : a.next < b.next ? -1 : 1;
    return b.projected.topic.priority - a.projected.topic.priority;
  });
  return result;
}

// Only work that fits the local day (after due reviews, breaks, completed
// attempts and time overrides). Keep full coverage intact for later previews.
export function todayBuild(s: Space, plan: BuildPlan, day: string = dateKey()): BuildPlan {
  const today = emptyBuild();
  if (!plan.count || s.state !== '学习中') return today;
  const tasks = daily(s, day).tasks;
  const needs = practiceGaps(s, tasks);
  const missing = new Map<string, number>();
  for (const task of tasks) {
    const n = needs.get(task.id) || 0;
    if (n) missing.set(task.topic, (missing.get(task.topic) || 0) + n);
  }
  for (const row of plan.rows) {
    const n = missing.get(row.projected.topic.id) || 0;
    const effective = Math.min(row.projected.gap, n - row.reviewing - row.reserved);
    if (effective < 1) continue;
    const item = copy(row);
    item.projected.gap = effective;
    item.missing = n;
    today.rows.push(item);
    today.count += effective;
    today.ready += row.projected.ready;
    today.gap += n;
    today.reviewing += row.reviewing;
    today.reserved += row.reserved;
  }
  return today;
}

export interface DrillFocus {
  kind: string;
  level: number;
  count: number;
}

// This summary never leaves the device. Choosing a suggestion changes only the
// requested level and type, not the explicit consent to send any reason labels.
export function weakTypes(s: Space): Map<string, DrillFocus[]> {
  const byTopic = new Map<string, DrillFocus[]>();
  const aliases = topicAliases(current(s).topics);
  for (const q of candidates(s, selection('错题'))) {
    for (const id of resolveIds(q.topics, aliases)) {
      const rows = byTopic.get(id) || [];
      const item = rows.find((r: DrillFocus) => r.kind === q.type && r.level === q.level);
      if (item) item.count++;
      else rows.push({kind: q.type, level: q.level, count: 1});
      byTopic.set(id, rows);
    }
  }
  return byTopic;
}

export function focusFor(map: Map<string, DrillFocus[]>, selected: string[]): DrillFocus | undefined {
  const rows: DrillFocus[] = [];
  for (const id of new Set<string>(selected)) {
    for (const item of map.get(id) || []) {
      const found = rows.find((r: DrillFocus) => r.kind === item.kind && r.level === item.level);
      if (found) found.count += item.count;
      else rows.push(copy(item));
    }
  }
  return rows.sort((a: DrillFocus, b: DrillFocus) => b.count - a.count)[0];
}

// Match the writer's cell order so the user sees what will actually be requested.
export function requiredDrills(plan: BuildPlan, selected: string[]): DrillFocus[] {
  const picked = new Set<string>(selected);
  const result: DrillFocus[] = [];
  let slots = 60;
  for (const row of plan.rows) {
    const c = row.projected;
    if (!picked.has(c.topic.id)) continue;
    let left = Math.min(slots, c.gap);
    slots -= left;
    (c.topic.minima || []).forEach((n: number, i: number) => {
      const amount = Math.min(left, n - c.cells[i]);
      if (amount <= 0) return;
      const kind = TYPES[Math.floor(i / DIFFICULTY.length)];
      const level = 1 + i % DIFFICULTY.length;
      const item = result.find((r: DrillFocus) => r.kind === kind && r.level === level);
      if (item) item.count += amount;
      else result.push({kind: kind, level: level, count: amount});
      left -= amount;
    });
    if (slots === 0) break;
  }
  return result;
}

export function queueLabel(row: BuildRow, day: string = dateKey()): string {
  const due = !row.next ? '未排期' : row.next === day ? '今天' : row.next < day ? '已到期' : row.next;
  return due + ' · 缺 ' + row.missing + ' 题' + (row.reviewing ? ' · 待核验 ' + row.reviewing : '') +
    (row.reserved ? ' · 任务中 ' + row.reserved : '');
}

export interface BuildEstimate {
  job: Job;
  count: number;
  calls: number;
  input: number;
  output: number;
  sources: number;
  size: number;
}

// Fit a complete batch to the configured output/context when possible. The exact
// request is checked again before sending. No excerpt is silently shortened or added.
export function fitBatch(s: Space, p: ModelProfile, topic: string, size: number, source: string, errors: string[],
  example: string = '', lesson: string = '', offset: number = -1, drill: string = '', support?: TextLink): number {
  const b = newBatch(topic, 1, ['multiple'], 1, source);
  writingReferences(s, b, example, lesson, offset, drill, support);
  const input = inputEstimate(questionPrompt(s, b, 99, errors, lessonContext(s, b)));
  const room = Math.min(p.context - input - 64, p.limit);
  return Math.min(size, Math.max(1, Math.floor((room - 600) / 950)));
}

// Estimate the full selection without allocating a prompt for every possible
// question. Only the first checkpoint (at most 60 questions) has a send button.
export function buildEstimate(s: Space, p: ModelProfile, plan: BuildPlan, selected: string[], name: string, kinds: string[],
  level: number, size: number, attach: boolean, useReasons: boolean = false): BuildEstimate {
  const picked = new Set<string>(selected);
  const wanted = plan.rows.filter((r: BuildRow) => r.projected.gap > 0 && picked.has(r.projected.topic.id));
  requireThat(wanted.length > 0, '没有可追加的缺口。请先核验已有题目或处理未完成任务。');
  requireThat(kinds.length > 0 && kinds.every((k: string) => TYPES.includes(k)) &&
    size >= 1 && size <= 5 && Number.isInteger(size), '请检查题型和单批题量。');
  const targets: Target[] = [];
  const gaps: Coverage[] = [];
  const reasons = useReasons ? mistakeLabels(s) : new Map<string, string[]>();
  const selectedSize = wanted.reduce((n: number, r: BuildRow) =>
    Math.min(n, fitBatch(s, p, r.projected.topic.id, n, attach ? r.citation : '', reasons.get(r.projected.topic.id) || [])), size);
  let left = 60;
  let calls = 0;
  let input = 0;
  let output = 0;
  let sources = 0;
  let count = 0;
  for (const row of wanted) {
    const c = row.projected;
    const id = c.topic.id;
    const citation = attach ? row.citation : '';
    if (citation) sources++;
    const amount = Math.min(c.gap, left);
    if (amount > 0) {
      targets.push({topic: id, count: amount, citation: citation});
      gaps.push(c);
      left -= amount;
    }
    count += c.gap;
    let remainder = c.gap;
    const pieces: number[] = [];
    (c.topic.minima || []).forEach((n: number, i: number) => {
      const missing = Math.min(remainder, Math.max(0, n - c.cells[i]));
      if (missing) pieces.push(missing);
      remainder -= missing;
    });
    if (remainder) pieces.push(remainder);
    const probe = newBatch(id, selectedSize, new Array<string>(selectedSize).fill('multiple'), 1, citation);
    writingReferences(s, probe);
    const sample = inputEstimate(questionPrompt(s, probe, 59, reasons.get(id) || []));
    for (const n of pieces) {
      const full = Math.floor(n / selectedSize);
      const rest = n % selectedSize;
      const batches = full + (rest ? 1 : 0);
      calls += batches;
      input += sample * batches;
      output += full * Math.min(p.limit, 600 + 950 * selectedSize) + (rest ? Math.min(p.limit, 600 + 950 * rest) : 0);
    }
  }
  const job = targetedJob(name, targets, kinds, level, selectedSize, gaps);
  connectWriting(s, job, '', '');
  job.draft = useReasons ? 'coverage-v1:reasons' : 'coverage-v1';
  return {job: job, count: count, calls: calls, input: input, output: output, sources: sources, size: selectedSize};
}

function checkCoverage(s: Space, job: Job): void {
  if (job.kind !== BANK_JOB || !['coverage-v1', 'coverage-v1:reasons'].includes(job.draft)) return;
  const plan = bankQueue(s, job.id);
  const byTopic = new Map<string, Coverage>();
  for (const row of plan.rows) byTopic.set(row.projected.topic.id, row.projected);
  for (const b of job.batches) {
    if (b.accepted >= b.count) continue;
    const c = byTopic.get(b.topic);
    if (c && c.gap >= b.types.length) {
      const mandatory = (c.topic.minima || []).reduce((n: number, minimum: number, i: number) =>
        n + Math.max(0, minimum - c.cells[i]), 0);
      let optional = c.gap - mandatory;
      for (const type of b.types) {
        const i = TYPES.indexOf(type) * DIFFICULTY.length + b.level - 1;
        if ((c.topic.minima?.[i] || 0) <= c.cells[i]) optional--;
        c.cells[i]++;
      }
      if (optional >= 0) {
        c.gap -= b.types.length;
        continue;
      }
    }
    requireThat(false, '题量或分项要求已变化。请取消剩余批次，再按最新缺口补题。');
  }
}

export interface BatchWindow {
  requests: RequestData[];
  batches: Batch[];
  count: number;
  reason: string;
}

// The confirmation covers a fixed prefix only, even if the daily budget resets
// between preview and send. An unfinished batch remains available for a later preview.
export function batchWindow(s: Space, job: Job, p: ModelProfile, maximum: number = 60): BatchWindow {
  checkCoverage(s, job);
  const all = pendingRequests(s, job);
  const pending = job.batches.filter((b: Batch) => b.accepted < b.count);
  const result: BatchWindow = {requests: [], batches: [], count: 0, reason: ''};
  let budget = 0;
  for (let i = 0; i < Math.min(maximum, all.length); i++) {
    const r = all[i];
    try {
      canSend(p, i + 1);
      budget += cost(p, inputEstimate(r), Math.min(p.limit, r.tokens));
      canReserve(p, budget);
      requestBody(p, r);
    } catch (e) {
      if (!i) throw e as Error;
      result.reason = messageOf(e as Error);
      break;
    }
    result.requests.push(r);
    result.batches.push(pending[i]);
    result.count += pending[i].count - pending[i].accepted;
  }
  requireThat(result.requests.length > 0, '没有可执行的批次。');
  return result;
}
