import { StemImage } from '../model/Quiz';
import { RemoteCourse, RemoteSummary, RemotePreview, saveRemoteBank } from './RemoteBank';
import { Edition, Goal, Paper, Space, Topic, current, newSpace } from './Types';
import { validateGoal, orderTopics } from './Planner';
import { copy, requireThat, unique, bytesOf } from './Common';
import { MAX_PLAN_PAPERS, MAX_PLAN_QUESTIONS, PaperCandidate, planCandidates } from './PaperPlanning';

export interface RemotePick { course: RemoteCourse; paper: RemoteSummary; }
export interface GoalImport {
  space: Space;
  previews: RemotePreview[];
  papers: string[];
  count: number;
  pending: number;
  repeated: number;
  conflicts: number;
  images: number;
  imageBytes: number;
  bytes: number;
}

// Keep the chosen term for shared courses. The server identifies a shared
// paper by its code, so two placements must never count as two downloads.
export function placement(course: RemoteCourse, item: RemoteSummary): string {
  return course.termCode + '/' + item.code;
}

export function pickRemote(courses: RemoteCourse[], ids: string[]): RemotePick[] {
  requireThat(ids.length > 0 && ids.length <= MAX_PLAN_PAPERS, '一次可选 1 至 30 套试卷。');
  const seen = new Set<string>();
  const found = new Map<string, RemotePick>();
  for (const c of courses) {
    for (const b of c.banks) {
      if (b.canPractice) found.set(placement(c, b), {course: c, paper: b});
    }
  }
  const result: RemotePick[] = [];
  let count = 0;
  for (const id of ids) {
    const pick = found.get(id);
    requireThat(!!pick, '选中的试卷不在当前目录或未开放练习，请刷新。');
    if (!pick) continue;
    requireThat(!seen.has(pick.paper.code), '共享课程中的同一套试卷只能选择一次。');
    seen.add(pick.paper.code);
    count += pick.paper.count;
    result.push(pick);
  }
  requireThat(count <= MAX_PLAN_QUESTIONS, '本次选卷超过 2000 道题，请分组规划。');
  return result;
}

export function startGoalImport(goal: Goal, topics: Topic[], picks: RemotePick[]): GoalImport {
  const g = copy(goal);
  const names = unique(picks.map((p: RemotePick) => p.course.name));
  if (!g.title.trim()) {
    const name = names.length > 2 ? names[0] + '等 ' + names.length + ' 门课程' : names.join('、');
    g.title = name.slice(0, 80).replace(/[\ud800-\udbff]$/, '').trim();
  }
  validateGoal(g);
  orderTopics(topics);
  const space = newSpace(g, copy(topics), '远端选卷');
  current(space).guideStep = 3;
  return {space: space, previews: [], papers: [], count: 0, pending: 0, repeated: 0, conflicts: 0,
    images: 0, imageBytes: 0, bytes: 0};
}

// Resolve duplicate answers across the whole selection, in selection order.
// No writes to the workspace or blob store until the user confirms this preview.
export function stageRemote(result: GoalImport, preview: RemotePreview): void {
  const scan = preview.scan;
  result.bytes += bytesOf(JSON.stringify(scan.draft));
  requireThat(result.bytes <= 24 * 1048576, '题库文字合计超过 24 MiB，请分组选卷。');
  result.repeated += scan.repeated.length;
  result.conflicts += scan.conflicts.length;
  result.previews.push(preview);
  if (scan.accepted.length) saveRemoteBank(result.space, preview, []);
}

export function finishGoalImport(result: GoalImport): GoalImport {
  // Count shared images once across papers. IDs are scoped to each server
  // edition. The same content hash cannot describe two different images.
  const pictures = new Map<string, StemImage>();
  for (const preview of result.previews) {
    for (const img of preview.images) {
      const old = pictures.get(img.sha256);
      requireThat(!old || old.size === img.size && old.mime === img.mime && old.width === img.width &&
        old.height === img.height, '所选试卷的题图信息冲突，请联系管理员核对。');
      pictures.set(img.sha256, img);
    }
  }
  result.images = pictures.size;
  result.imageBytes = 0;
  pictures.forEach((image: StemImage) => { result.imageBytes += image.size; });
  // Bank import prepends a paper. Restore the order in which the user picked them.
  result.space.papers.reverse();
  const papers = new Set<string>(planCandidates(result.space).map((item: PaperCandidate) => item.id));
  result.papers = result.space.papers.filter((p: Paper) => papers.has(p.id)).map((p: Paper) => p.id);
  result.count = result.space.questions.filter((q: Edition) => q.verified).length;
  result.pending = result.space.questions.length - result.count;
  requireThat(result.space.questions.length > 0, '没有可保存的题目，请重新选卷。');
  return result;
}

export function nameGoalImport(result: GoalImport, title: string): void {
  const goal = copy(current(result.space).goal);
  goal.title = title.trim();
  validateGoal(goal);
  result.space.title = goal.title;
  current(result.space).goal = goal;
}
