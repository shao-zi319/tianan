import { operationError } from '../domain/Common';
import { newGoal, newSpace, newTopic, Space, Topic, Chunk } from '../domain/Types';
import { current } from '../domain/Types';
import { addSource, saveNote } from '../domain/Library';
import { newNote } from '../domain/Types';
import { info, newPaper, saveQuestion, decodePaper } from '../domain/Bank';
import { activate, draftPlan } from '../domain/Planner';
import { context, decode, encode, prepareSource, storeBlob } from './Files';

const CONTENT: string = '# 数据的中心\n\n把一组数相加再除以个数，得到算术平均值。先排序，奇数个数据取正中间的一个，偶数个取中间两数的平均值，这就是中位数。遇到极端值，比较这两种指标有助于发现偏差。\n\n' +
  '# 离散与极差\n\n极差等于最大值减去最小值。一组数同时加上同一个常数，两个端点同步移动，极差不变。极差只看两端，不能描述所有数据的分布。\n\n' +
  '# 代入与比较\n\n先写出公式，再代入数值，最后检查单位。比较多组结果时，先看中心是否接近，再比较极差。只看均值可能忽略组内差异。';

export async function exampleSpace(): Promise<Space> {
  try {
    const goal = newGoal('定量分析 · 数据处理');
    goal.ability = '独立计算平均值、中位数和极差，解释测量结果的差异。';
    goal.source = '题岸内置示例 · 数据处理';
    goal.weekdays = 45;
    goal.weekends = 45;
    const topics: Topic[] = [newTopic('平均值与中位数', '统计基础'), newTopic('极差与分布', '统计基础'),
      newTopic('计算与比较', '综合应用')];
    const doc = await prepareSource('数据处理速读.md', encode(CONTENT).buffer as ArrayBuffer);
    doc.draft.source.tag = '示例讲义';
    const citations = doc.draft.chunks.filter((c: Chunk) => !c.text.startsWith('#'));
    topics.forEach((t: Topic, i: number) => {
      t.minutes = [15, 12, 20][i];
      t.target = [2, 1, 2][i];
      t.objective = ['分清平均值和中位数的计算方法。', '解释平移数据对极差的影响。', '用均值和极差比较两组数据。'][i];
      t.source = citations[i].id;
      if (i) t.requires = [topics[i - 1].id];
    });
    const s = newSpace(goal, topics, '内置示例');
    await storeBlob(doc.draft.source.digest, doc.bytes);
    addSource(s, doc.draft);
    const raw = await context().resourceManager.getRawFileContent('sample.md');
    const draft = decodePaper(decode(raw.buffer as ArrayBuffer));
    const paper = newPaper(s, draft.title, '定量分析');
    for (let i = 0; i < draft.questions.length; i++) {
      const t = topics[[0, 0, 1, 2, 2][i]];
      const meta = info(t.id, '示例');
      meta.citation = t.source;
      meta.level = i === 4 ? 2 : 1;
      saveQuestion(s, paper, draft.questions[i], meta);
    }
    const note = newNote(topics[1].id, topics[1].source);
    note.title = '所有数据都加 3，极差如何变化？';
    note.body = '不变。最大值与最小值同时加 3，相减后常数抵消。';
    note.card = true;
    saveNote(s, note);
    activate(s, current(s), draftPlan(s, current(s)));
    return s;
  } catch (e) { throw operationError(e as Error, '无法载入随包示例，请检查设备存储空间。'); }
}
