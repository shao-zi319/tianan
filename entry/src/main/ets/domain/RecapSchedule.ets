import { Space, Plan, CheckIn, ROUTINES, activePlan, current, Activity, Session } from './Types';
import { copy, dateKey, uid, requireThat, UserError } from './Common';
import { activate, assignRecaps, finishedCheckIn } from './Planner';

export interface RecapPreview {
  previous: string;
  day: string;
  plan: Plan;
}

export function previewRoutine(s: Space, routine: string, day: string): RecapPreview {
  const old = activePlan(s);
  if (!old || s.state !== '学习中') throw new UserError('请先启用或恢复学习计划。');
  requireThat(day <= old.end || routine === ROUTINES[0], '计划已经结束，先调整期限或重新规划。');
  const plan = copy(old);
  plan.id = uid('plan');
  plan.created = Date.now();
  plan.reason = '复习安排 · ' + routine;
  assignRecaps(s, current(s), plan, routine, day);
  return {previous: old.id, day: day, plan: plan};
}

export function applyRoutine(s: Space, preview: RecapPreview, day: string = dateKey()): void {
  requireThat(preview.previous === s.planId && preview.day === day, '日期或计划已变更，请重新预览。');
  const fresh = previewRoutine(s, preview.plan.routine || ROUTINES[0], day);
  requireThat(JSON.stringify(fresh.plan.checkins || []) === JSON.stringify(preview.plan.checkins || []),
    '学习进度已更新，请重新预览复习日程。');
  activate(s, current(s), fresh.plan);
}

export function recapState(s: Space, row: CheckIn, day: string): string {
  const complete = row.topic ?
    s.activity.some((a: Activity) => a.date === row.date && a.kind === '学习小结') :
    s.sessions.some((r: Session) => finishedCheckIn(r, row.kind) && dateKey(r.finished) === row.date);
  if (complete) return '已完成';
  return row.date === day ? '今天' : row.date < day ? '已过期' : '已安排';
}
