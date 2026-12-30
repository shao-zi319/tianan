import { VectorPlan, VectorBatch, VectorPiece, vectorPlan, VectorSearch, SemanticHit, checkVectorSpace, vectorTokens }
  from '../domain/Embeddings';
import { ModelProfile, canReserve, canSend, cost, estimateLabel, embeddingKey, provider, remaining, VECTOR_ROLE, vectorLimit, vectorFormat }
  from '../domain/Model';
import { messageOf, requireThat, UserError } from '../domain/Common';
import { ModelProvider } from './ModelProvider';
import { Workspace } from './Workspace';
import { embed, runModel } from './ModelRunner';

export interface VectorPreview {
  space: string; key: string; source: string; query: string; plan: VectorPlan; model: ModelProfile; details: string;
}

export function previewVectors(ws: Workspace, source: string, query: string, calls: number): VectorPreview {
  const p = provider(ws.models, VECTOR_ROLE);
  if (!p || ws.models.paused) throw new UserError('请先启用向量连接，或者仅在本机搜索。');
  const state = ws.vectorState();
  const plan = vectorPlan(ws.space, source, state, p.context, query ? 0 : calls, vectorLimit(p));
  if (query) requireThat(!!query.trim() && !!plan.ready && query.length <= 600, '请先建立索引，再输入 600 字以内的关键词。');
  else requireThat(!!plan.count, '当前范围没有待建立索引的文字。');
  const n = query ? 1 : plan.batches.length;
  const tokens = query ? vectorTokens(query) : plan.tokens;
  canSend(p, n);
  canReserve(p, cost(p, tokens, 0));
  const details = p.label + ' · ' + p.model + '\n' + p.endpoint + '\n' + vectorFormat(p) + '\n' +
    (query ? '仅发送以下查询文字。' : '仅发送所列正文，不含文件名或原件。') +
    '共 ' + n + ' 次，预计输入约 ' + tokens + ' tokens，今日剩余 ' + remaining(p) + ' 次。' +
    (p.inputPrice ? '\n' + estimateLabel(p, tokens, 0) : '可能产生费用。') +
    (p.endpoint.startsWith('http://') ? '\n局域网 HTTP 传输不加密。' : '');
  return { space: ws.space.id, key: embeddingKey(ws.models), source: source, query: query, plan: plan, model: p,
    details: details };
}

function confirm(ws: Workspace, task: VectorPreview): void {
  requireThat(task.space === ws.space.id && task.key === embeddingKey(ws.models) && !!task.key, '空间或模型已变化，请重新预览。');
}

// The request list is frozen at confirmation. Success commits one batch; failures never enqueue a hidden retry.
export async function executeVectors(ws: Workspace, preview: VectorPreview,
  onResults: (rows: SemanticHit[]) => void, outcome: (text: string, failed: boolean) => void): Promise<void> {
  const query = preview.query;
  const batches = preview.plan.batches;
  await runModel(ws, query ? '正在查找相关原文' : '正在建立向量索引', !query, async (client: ModelProvider) => {
    let saved = 0;
    try {
      confirm(ws, preview);
      const check = previewVectors(ws, preview.source, query, Math.max(1, batches.length));
      requireThat(check.details === preview.details && JSON.stringify(check.plan) === JSON.stringify(preview.plan),
        '内容或预算已变化，请重新确认。');
      if (query) {
        const answer = await embed(ws, client, preview.model.id, '向量查询', [query]);
        client.ensureActive();
        confirm(ws, preview);
        checkVectorSpace(ws.vectorState(), answer);
        const search = new VectorSearch(ws.space, preview.source, query, answer.values[0]);
        let page = 0;
        do {
          client.ensureActive();
          confirm(ws, preview);
          page = ws.vectorPage(preview.source, preview.key, search, page);
          if (page) await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 1); });
        } while (page);
        client.ensureActive();
        onResults(search.results());
        outcome('文字与向量混合排序 · 已建索引 ' + preview.plan.ready + ' / ' + preview.plan.total + ' 段', false);
        return;
      }
      for (let i = 0; i < batches.length; i++) {
        const b: VectorBatch = batches[i];
        client.ensureActive();
        confirm(ws, preview);
        ws.working = '建立索引 · 第 ' + (i + 1) + ' / ' + batches.length + ' 批';
        const answer = await embed(ws, client, preview.model.id, '向量建库', b.pieces.map((item: VectorPiece) => item.text));
        client.ensureActive();
        confirm(ws, preview);
        ws.saveVectors(preview.key, b, answer);
        saved += b.pieces.length;
      }
      outcome('已在本机保存 ' + saved + ' 段向量。' + (preview.plan.total > preview.plan.ready + saved ?
        '还有未索引内容，可以继续建立。' : '现在可以预览查询。'), false);
    } catch (e) {
      if (query && ws.space.id === preview.space) onResults(new VectorSearch(ws.space, preview.source, query).results());
      outcome(messageOf(e as Error) + (query ? ' 已退回本机文字搜索。' :
        (saved ? ' 本次已保存 ' + saved + ' 段。' : '') + ' 再次预览会跳过已完成的片段。'), true);
    }
  });
}
