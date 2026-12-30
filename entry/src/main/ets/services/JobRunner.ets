import { Workspace } from './Workspace';
import { ModelProvider } from './ModelProvider';
import { runModel, ask } from './ModelRunner';
import { Job, Batch, Space } from '../domain/Types';
import { jobOf, acceptBatch, interruptJob, pendingRequests, summary } from '../domain/Jobs';
import { PLAN_JOB } from '../domain/PlanningAI';
import { copy, UserError, messageOf } from '../domain/Common';
import { ModelProfile, canSend, requireModelAccess } from '../domain/Model';
import { RequestData, requestBody } from '../domain/Protocol';

function change(ws: Workspace, id: string, work: (job: Job, s: Space) => void): void {
  if (!ws.commit((s: Space) => work(jobOf(s, id), s))) {
    throw new UserError('无法提交批次进度，已停止任务，请检查可用空间。');
  }
}

export function validateRun(ws: Workspace, job: Job, p: ModelProfile): RequestData[] {
  requireModelAccess(ws.models);
  const requests = pendingRequests(ws.space, job);
  canSend(p, requests.length);
  requests.forEach((request: RequestData) => { requestBody(p, request); });
  return requests;
}

// Each batch is committed before starting its successor. No timer, refresh or restore ever starts a job.
export async function runJob(ws: Workspace, proposal: Job, p: ModelProfile): Promise<void> {
  if (ws.working) return;
  const id = proposal.id;
  let started = false;
  await runModel(ws, '正在检查任务', proposal.kind !== PLAN_JOB, async (client: ModelProvider) => {
    const existing = ws.space.jobs.find((j: Job) => j.id === id);
    const base = existing || proposal;
    const requests = validateRun(ws, base, p);
    const pending = base.batches.map((b: Batch, i: number) => b.count > b.accepted ? i : -1).filter((n: number) => n >= 0);
    if (!ws.commit((s: Space) => {
      if (!existing) s.jobs.unshift(copy(base));
      const job = jobOf(s, id);
      job.profile = p.id;
      job.model = p.model;
      job.state = '运行中';
    })) return;
    started = true;
    try {
      for (let i = 0; i < pending.length; i++) {
        client.ensureActive();
        const index = pending[i];
        ws.working = base.kind === PLAN_JOB ? '正在生成知识点草稿' : '正在出题 · 第 ' + (i + 1) + ' / ' + pending.length + ' 批';
        change(ws, id, (j: Job) => {
          j.batches[index].state = '运行中';
          j.batches[index].error = '';
        });
        const reply = await ask(ws, client, p.id, base.kind, requests[i]);
        client.ensureActive();
        change(ws, id, (j: Job, s: Space) => {
          const b = j.batches[index];
          try {
            acceptBatch(s, j, b, reply.text, reply.model || p.model);
          } catch (e) {
            b.state = '校验失败';
            b.error = messageOf(e as Error).slice(0, 400);
          }
        });
        if (jobOf(ws.space, id).batches[index].state === '校验失败') break;
      }
      change(ws, id, (j: Job) => {
        const stats = summary(j);
        j.state = !stats.remaining ? '已完成' : stats.received ? '部分完成' : '校验失败';
      });
    } catch (e) {
      change(ws, id, (j: Job) => interruptJob(j, messageOf(e as Error), client.stopped === '已取消'));
      ws.toast(messageOf(e as Error));
    }
  });
  if (!started) return;
  if (ws.router.page === '任务详情') {
    ws.go('任务详情', id, String(Date.now()), true);
  } else ws.go('任务详情', id, '', true);
}
