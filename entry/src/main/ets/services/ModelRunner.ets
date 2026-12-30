import { Workspace } from './Workspace';
import { ModelProvider } from './ModelProvider';
import { readKey, addKey, dropKey } from './Vault';
import { ModelProfile, beginCall, finishCall, validatedProfile, provider, canSend, registerProfile,
  forgetProfile, checkToken, requireModelAccess } from '../domain/Model';
import { RequestData, ModelReply, requestBody } from '../domain/Protocol';
import { requireThat, copy, UserError, messageOf } from '../domain/Common';
import { Space, Usage } from '../domain/Types';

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
  if (use.kind === '测试连接' || !ws.hasSpace()) return;
  const saved = ws.commit((s: Space) => {
    const i = s.usage.findIndex((u: Usage) => u.id === use.id);
    if (i >= 0) s.usage[i] = copy(use);
    else s.usage.push(copy(use));
  });
  if (!saved) throw new UserError('保存用量失败，已停止后续请求。');
}

// Reserve a request before sending. Uncertain outcomes count against the daily limit even after a force-stop.
export async function ask(ws: Workspace, client: ModelProvider, id: string, kind: string, data: RequestData): Promise<ModelReply> {
  requireModelAccess(ws.models);
  const actual = provider(ws.models, kind, id);
  if (!actual || actual.id !== id) throw new UserError('请先选择已保存的模型。');
  const p = validatedProfile(actual);
  canSend(p);
  const body = requestBody(p, data);
  const key = await readKey(p);
  client.ensureActive();
  const before = copy(ws.models);
  const use = copy(beginCall(before, id, kind));
  ws.writeModels(before);
  record(ws, use);
  ws.streamText = '';
  try {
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
  } finally {
    use.ms = Math.max(0, Date.now() - use.time);
    const done = copy(ws.models);
    finishCall(done, use);
    ws.writeModels(done);
    record(ws, use);
    ws.streamText = '';
  }
}
