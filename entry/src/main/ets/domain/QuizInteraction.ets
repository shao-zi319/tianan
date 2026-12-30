import { ResponseItem, Session, Space, Edition, Activity, Task, activePlan } from './Types';
import { answered } from './Practice';
import { objective } from '../model/Quiz';
import { available } from './Bank';

export function canChangeMode(session: Session): boolean {
  return !session.finished && (session.mode === '刷题' || session.mode === '背题');
}

// Switching to recitation never converts a saved exercise into an ungraded session.
// On a recitation-only paper the initial placeholders all have assisted=true.
// Opening practice for the first time must keep that tag only on visited questions.
export function visitQuestion(session: Session, index: number, mode: string, instant: boolean): boolean {
  if (session.finished || !session.items[index]) return false;
  if (mode !== session.mode && (!canChangeMode(session) || !['刷题', '背题'].includes(mode))) return false;
  if (mode === '刷题' && session.mode === '背题') {
    session.items.forEach((item: ResponseItem) => { item.assisted = item.seen; });
    session.mode = mode;
    session.instant = instant;
  }
  const item = session.items[index];
  item.seen = true;
  if (mode === '背题' && !item.checked) item.assisted = true;
  session.cursor = index;
  return true;
}

export function unfinishedIndex(items: ResponseItem[]): number {
  return items.findIndex((a: ResponseItem) => !a.checked && (!answered(a) || a.blanks.some((v: string) => !v.trim())));
}

export function nextMistake(items: ResponseItem[], cursor: number): number {
  for (let step = 1; step < items.length; step++) {
    const index = (cursor + step) % items.length;
    const verdict = items[index].verdict;
    if (verdict === 'wrong' || verdict === 'partial') return index;
  }
  return -1;
}

// Retry only questions from this session. Do not silently substitute a later
// revision or include another paper's mistakes in a review of historical work.
export function retryRows(space: Space, session: Session, mistakes: boolean): Edition[] {
  const rows: Edition[] = [];
  const eligible = new Map<string, Edition>();
  available(space).forEach((q: Edition) => eligible.set(q.key, q));
  for (const a of session.items) {
    if (mistakes && a.verdict !== 'wrong' && a.verdict !== 'partial') continue;
    const q = eligible.get(a.key);
    if (q) rows.push(q);
  }
  return rows;
}

// A plan started later must not make an old session appear to have completed today's task.
export function taskResult(s: Space, r: Session): string {
  if (!r.finished || !r.task || r.mode === '背题') return '';
  const task = activePlan(s)?.tasks.find((t: Task) => t.id === r.task);
  if (!task || task.kind !== '练习') return '';
  if (r.planTasks?.length) {
    const ids = new Set<string>(r.planTasks);
    const done = s.activity.filter((a: Activity) => a.detail === r.id && ids.has(a.task)).length;
    if (ids.size > 1) return '关联 ' + ids.size + ' 项练习 · 完成 ' + done + ' 项';
  }
  const log = s.activity.find((a: Activity) => a.detail === r.id && (a.kind === '练习' || a.kind === '练习进度'));
  if (log && log.task === task.id) return '计划任务已完成';
  return log ? '练习进度已记录' : '本次未计入计划';
}

export function reviewStart(items: ResponseItem[]): number {
  return Math.max(0, items.findIndex((a: ResponseItem) => a.verdict !== 'right'));
}

// Only fully filled auto-gradable blanks can be locked by navigation. Checking
// a partially answered question is a separate explicit choice.
export function checkBeforeMoving(r: Session, mode: string, q: Edition, a: ResponseItem): boolean {
  return mode === '刷题' && r.mode === '刷题' && !r.finished && r.instant && !a.checked &&
    q.type === 'fill' && q.answerSource !== 'student_reference' &&
    a.blanks.length > 0 && a.blanks.every((v: string) => !!v.trim());
}

export function submissionNote(questions: Edition[]): string {
  const notes: string[] = [];
  if (questions.some((q: Edition) => objective(q))) notes.push('未答的客观题计错。');
  if (questions.some((q: Edition) => q.type === 'fill' && q.answerSource !== 'student_reference')) {
    notes.push('填空题须逐空答对。');
  }
  if (questions.some((q: Edition) => q.type === 'short' || (q.type === 'fill' && q.answerSource === 'student_reference'))) {
    notes.push('主观题空白计错，待自评题暂不计分，部分正确计 0.5 题。');
  }
  return notes.join('') + '交卷仅在本机判分。';
}

export function referenceText(q: Edition): string {
  const text = q.reference?.trim() || '未提供';
  const unit = q.written?.unit || '';
  if (q.reference && unit && !text.endsWith(unit)) return text + ' ' + unit;
  return text;
}
