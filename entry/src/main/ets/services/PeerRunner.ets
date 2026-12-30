import { PeerMark, Space, Note, Job } from '../domain/Types';
import { Workspace } from './Workspace';
import { ModelProvider } from './ModelProvider';
import { ask, runModel } from './ModelRunner';
import { UserError, requireThat, messageOf } from '../domain/Common';
import { jobReview, lessonReview, ReviewCase, ReviewPreview, reviewPreview, mergeReview, gradeReview } from '../domain/Collaboration';
import { provider, ModelProfile } from '../domain/Model';
import { jobOf } from '../domain/Jobs';

export function reviewCase(ws: Workspace): ReviewCase {
  const lesson = ws.reviewLesson();
  if (lesson) return lessonReview(ws.space, lesson);
  return jobReview(ws.space, jobOf(ws.space, ws.router.id));
}

function persist(ws: Workspace, marks: PeerMark[]): void {
  const lesson = ws.reviewLesson();
  if (lesson) {
    if (lesson.saved) {
      const saved = ws.commit((s: Space) => {
        const note = s.notes.find((n: Note) => n.id === lesson.saved);
        if (!note) throw new UserError('原课堂已移除，未保存意见。');
        note.peer = mergeReview(note.peer || [], marks);
      });
      requireThat(saved, '复核意见未保存，已停止。');
    }
    lesson.peer = mergeReview(lesson.peer || [], marks);
    return;
  }
  const saved = ws.commit((s: Space) => {
    const job: Job = jobOf(s, ws.router.id);
    job.peer = mergeReview(job.peer || [], marks);
  });
  requireThat(saved, '复核意见未保存，已停止。');
}

export async function runChecks(ws: Workspace, connection: ModelProfile, approved: ReviewPreview, repeats: boolean,
  done: (note: string, error: boolean) => void): Promise<void> {
  await runModel(ws, '正在复核', true, async (client: ModelProvider) => {
    let saved = 0;
    try {
      const scope = reviewCase(ws);
      const selected = provider(ws.models, scope.kind, connection.id);
      if (!selected || selected.endpoint !== connection.endpoint || selected.model !== connection.model) {
        throw new UserError('复核连接已变化，请重新预览。');
      }
      const actual = reviewPreview(scope, selected, approved.batches.length, repeats, approved.start);
      requireThat(JSON.stringify(approved) === JSON.stringify(actual), '复核依据或额度已变化，请重新预览。');
      for (let i = 0; i < actual.batches.length; i++) {
        const batch = actual.batches[i];
        client.ensureActive();
        ws.working = '正在复核 · 第 ' + (i + 1) + ' / ' + actual.batches.length + ' 批';
        const reply = await ask(ws, client, selected.id, scope.kind, batch.data);
        client.ensureActive();
        const results = gradeReview(scope, batch, reply.text, selected, reply.model);
        persist(ws, results);
        saved += results.length;
      }
      done('已复核 ' + saved + ' 项。意见仅供参考，尚未修改学习内容。', false);
    } catch (e) {
      done(messageOf(e as Error) + (saved ? ' 已保留前 ' + saved + ' 项。' : ''), true);
    }
  });
}
