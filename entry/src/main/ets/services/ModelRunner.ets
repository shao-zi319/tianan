import { vectorBody, vectorTokens, VectorAnswer } from '../domain/Embeddings';
import { listingProfile } from '../domain/ProviderCatalog';
import { checkRoom, MIB } from './Files';
import { Workspace } from './Workspace';
import { ModelProvider } from './ModelProvider';
import { readKey, addKey, dropKey } from './Vault';
import { ModelProfile, beginCall, finishCall, validatedProfile, provider, canSend, registerProfile,
  cost, canReserve, forgetProfile, checkToken, requireModelAccess } from '../domain/Model';
import { RequestData, ModelReply, inputEstimate, requestBody } from '../domain/Protocol';
import { requireThat, copy, UserError, messageOf } from '../domain/Common';
import { Space, Usage } from '../domain/Types';

export async function fetchCatalog(ws: Workspace, client: ModelProvider, form: ModelProfile, key: string,
  forget: boolean): Promise<string[]> {
  requireModelAccess(ws.models);
  const p = listingProfile(form, provider(ws.models, '', form.id), key, forget);
  const token = key || await readKey(p);
  client.ensureActive();
  requireModelAccess(ws.models);
  return client.listModels(p, token);
}

export async function saveConnection(ws: Workspace, form: ModelProfile, key: string, remove: boolean): Promise<void> {
  const p = validatedProfile(form);
  const previous = provider(ws.models, '', p.id);
  const original = previous?.credential || '';
  requireThat(!original || remove || !!key || previous?.endpoint === p.endpoint,
    '地址已更改。请重新填写密钥，或选择清除原密钥。');
  const next = registerProfile(ws.models, p);
  p.credential = remove ? '' : original;
  if (key) p.credential = await addKey(p, key);
  else if (p.credential) checkToken(await readKey(p), p);
  try { ws.writeModels(next); }
  catch (e) {
    if (p.credential && p.credential !== original) await dropKey(p.credential);
    throw e as Error;
  }
  if (original && p.credential !== original) await dropKey(original);
}

export async function deleteConnection(ws: Workspace, id: string): Promise<void> {
  const p = provider(ws.models, '', id);
  if (!p) return;
  await dropKey(p.credential);
  ws.writeModels(forgetProfile(ws.models, id));
}

export async function runModel(ws: Workspace, label: string, pause: boolean,
  action: (client: ModelProvider) => Promise<void>): Promise<void> {
  await ws.run(label, async () => {
    requireModelAccess(ws.models);
    const client = new ModelProvider();
    ws.canCancel = true;
    ws.canPause = pause;
    ws.interrupt = (suspend: boolean) => {
      client.stop(suspend);
      ws.working = '正在停止并保存进度';
      ws.canCancel = false;
    };
    try { await action(client); }
    finally {
      ws.canCancel = false;
      ws.canPause = false;
      ws.interrupt = () => {};
      ws.streamText = '';
    }
  });
}

function record(ws: Workspace, use: Usage): void {
  if (use.kind === '测试连接' || use.kind === '向量测试' || !ws.hasSpace()) return;
  const saved = ws.commit((s: Space) => {
    const i = s.usage.findIndex((u: Usage) => u.id === use.id);
    if (i >= 0) s.usage[i] = copy(use);
    else s.usage.push(copy(use));
  });
  if (!saved) throw new UserError('保存用量失败，已停止后续请求。');
}

// Reserve a request before sending. Uncertain outcomes count against the limit even after a force-stop.
async function reserveCall(ws: Workspace, client: ModelProvider, p: ModelProfile, kind: string, amount: number): Promise<Usage> {
  client.ensureActive();
  // Leave room for the response, SQLite journal and quota updates before incurring a paid call.
  await checkRoom(MIB, '发送模型请求');
  client.ensureActive();
  requireModelAccess(ws.models);
  const actual = provider(ws.models, '', p.id);
  requireThat(!!actual && actual.endpoint === p.endpoint && actual.model === p.model && actual.credential === p.credential,
    '连接已变化，请重新预览。');
  const before = copy(ws.models);
  const use = copy(beginCall(before, p.id, kind, Date.now(), amount));
  ws.writeModels(before);
  record(ws, use);
  ws.streamText = '';
  return use;
}

function settle(ws: Workspace, use: Usage): void {
  use.ms = Math.max(0, Date.now() - use.time);
  const done = copy(ws.models);
  finishCall(done, use);
  ws.writeModels(done);
  record(ws, use);
  ws.streamText = '';
}

export async function embed(ws: Workspace, client: ModelProvider, id: string, kind: string,
  input: string[]): Promise<VectorAnswer> {
  requireModelAccess(ws.models);
  const actual = provider(ws.models, '向量检索', id);
  if (!actual || actual.id !== id) throw new UserError('请先选择向量模型。');
  const p = validatedProfile(actual);
  canSend(p);
  const body = vectorBody(p, input);
  const amount = cost(p, input.reduce((n: number, text: string) => n + vectorTokens(text), 0), 0);
  canReserve(p, amount);
  const key = await readKey(p);
  const use = await reserveCall(ws, client, p, kind, amount);
  try {
    client.ensureActive();
    const reply = await client.embed(p, body, key, input.length);
    use.input = reply.input;
    use.model = reply.model || p.model;
    use.outcome = '已接收';
    return reply;
  } catch (e) {
    use.outcome = messageOf(e as Error);
    throw e as Error;
  } finally { settle(ws, use); }
}

// Reserve a request before sending. Uncertain outcomes count against the daily limit even after a force-stop.
export async function ask(ws: Workspace, client: ModelProvider, id: string, kind: string, data: RequestData): Promise<ModelReply> {
  requireModelAccess(ws.models);
  const actual = provider(ws.models, kind, id);
  if (!actual || actual.id !== id) throw new UserError('请先选择已保存的模型。');
  const p = validatedProfile(actual);
  canSend(p);
  const reserve = cost(p, inputEstimate(data), Math.min(p.limit, data.tokens));
  canReserve(p, reserve);
  const body = requestBody(p, data);
  const key = await readKey(p);
  const use = await reserveCall(ws, client, p, kind, reserve);
  try {
    client.ensureActive();
    const reply = await client.send(p, body, key, (text: string) => {
      if (data.stream && text) ws.streamText = text;
    });
    use.input = reply.input;
    use.output = reply.output;
    use.model = reply.model || p.model;
    use.outcome = '已接收';
    return reply;
  } catch (e) {
    use.outcome = messageOf(e as Error);
    throw e as Error;
  } finally { settle(ws, use); }
}
