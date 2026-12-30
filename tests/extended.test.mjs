import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'

const root = '../entry/src/main/ets/domain/'
const { current, newTopic, newSpace } = await import(root+'Types.ets')
const { importPaper, decodePaper, checkImport, exportPaper, coverage, info, available } = await import(root+'Bank.ets')
const { WRITTEN_FORMS, numericVerdict, writtenIssue, writtenLabel, writtenGuidance } = await import(root+'ExtendedQuestion.ets')
const { createSession, finish, recordRating, score } = await import(root+'Practice.ets')
const { parsePayload } = await import(root+'Integrity.ets')
const { targetedJob, pickSheet } = await import(root+'PaperBuilder.ets')
const { summary } = await import(root+'Jobs.ets')

const sample = readFileSync(new URL('../docs/examples/extended.md', import.meta.url),'utf8')
const calc = decodePaper(sample).questions[0]
function setup() {
  const s = newSpace()
  const paper = importPaper(s,decodePaper(sample),info())
  return {s,paper,rows:available(s)}
}

test('六种扩展题导入、导出后仍保有题型与规则，整体不引入第六种答题协议', () => {
  const {s,paper,rows} = setup()
  assert.deepEqual(rows.map(writtenLabel),WRITTEN_FORMS)
  assert.ok(rows.every(q=>q.type==='short' && writtenGuidance(q)))
  for (const markdown of [true,false]) {
    const draft=decodePaper(exportPaper(s,paper,markdown))
    assert.deepEqual(draft.questions.map(q=>q.written),rows.map(q=>q.written))
    assert.deepEqual(draft.questions.map(q=>q.stem),rows.map(q=>q.stem))
    assert.deepEqual(checkImport(s,draft).repeated,[1,2,3,4,5,6])
    draft.questions[0].written.unit='L'
    draft.questions[0].reference='7.50 L'
    assert.deepEqual(checkImport(s,draft).conflicts,[1])
  }
  assert.deepEqual(parsePayload(JSON.stringify({space:s,files:[]})).space,s)
  rows[0].written.extra=true
  assert.throws(()=>parsePayload(JSON.stringify({space:s,files:[]})))
})

test('计算题精确区分单位、有效数字与绝对容差边界，科学计数法与小数等价', () => {
  for (const input of ['7.50 mL','7.49mL','7.51 mL','+7.50e0mL','750e-2 mL']) {
    assert.equal(numericVerdict(calc,input),'right',input)
  }
  for (const input of ['7.5 mL','7.500 mL','7.52 mL','7.50 ml','7.50','7.50+0 mL','NaN mL','1e9999 mL','7.50 mL\nignored']) {
    assert.equal(numericVerdict(calc,input),'wrong',input)
  }
  assert.equal(numericVerdict(calc,''),'')
  const exact={...calc,reference:'0.3',written:{form:'计算',unit:'',tolerance:'0',digits:0}}
  assert.equal(numericVerdict(exact,'0.30'),'right')
  assert.equal(numericVerdict(exact,'0.30000000000001'),'wrong')
  assert.equal(numericVerdict({...exact,written:undefined},'0.30'),'')
  assert.equal(numericVerdict({...exact,answerSource:'student_reference'},'0.30'),'')
  assert.equal(writtenIssue({...exact,reference:'12 + 7'}).length>0,true)
})

test('数值题文本可自动判，手写与其余主观题仍走自评，手动更正保留审计', () => {
  const {s,rows}=setup()
  const session=createSession(s,rows,'扩展测试','模拟',false,'',60)
  session.items[0].text='7.50 mL'
  for (const item of session.items.slice(1)) item.text='测试作答'
  finish(s,session)
  assert.deepEqual(session.items.map(x=>x.verdict),['right','self','self','self','self','self'])
  assert.equal(score(session).independent,1)
  recordRating(s,session,0,'部分正确')
  assert.equal(score(session).independent,0)
  assert.equal(s.activity.filter(a=>a.kind==='自评').length,1)
  const hand=createSession(s,[rows[0]],'仅手写','刷题',false)
  hand.items[0].ink='synthetic'
  finish(s,hand)
  assert.equal(hand.items[0].verdict,'self')
})

test('JSON 与 CSV 识别扩展题，拒绝非法单位、有效位数、评分字段与不明类型', () => {
  const input={title:'计算题',questions:[{type:'calculation',stem:'0.2 加 0.1',reference:'0.3',digits:1,tolerance:'0'}]}
  assert.equal(numericVerdict(decodePaper(JSON.stringify(input)).questions[0],'0.3'),'right')
  const csv=decodePaper('题型,题干,参考答案,单位,容差,有效数字\n计算题,体积,7.50 mL,mL,0.01,3\n编程阅读题,输出,2,,,')
  assert.deepEqual(csv.questions.map(writtenLabel),['计算','编程阅读'])
  assert.equal(numericVerdict(csv.questions[0],'7.49 mL'),'right')
  for(const changes of [{digits:-1},{digits:1.5},{digits:2},{tolerance:'-1'},{unit:'\nkg\nbad'},{type:'unknown'},{written:null}]) {
    const copy=structuredClone(input)
    Object.assign(copy.questions[0],changes)
    assert.throws(()=>decodePaper(JSON.stringify(copy)))
  }
})

test('按缺口出题按每格少题优先，保留剩余所选类型和单批上限', () => {
  const s=newSpace()
  const topic=newTopic('四则运算')
  topic.minima=Array(15).fill(0)
  topic.minima[2]=3
  topic.minima[7]=1
  current(s).topics.push(topic)
  const targets=[{topic:topic.id,citation:'',count:5}]
  const job=targetedJob('数学',targets,['fill'],1,2,coverage(s))
  assert.equal(summary(job).remaining,5)
  assert.deepEqual(job.batches.map(b=>[b.level,...b.types]),[
    [3,'single','single'],[3,'single'],[2,'judge'],[1,'fill']
  ])
  assert.deepEqual(targetedJob('数学',targets,['fill'],1,2,[]).batches.flatMap(b=>b.types),Array(5).fill('fill'))
})

test('自选多种题型先覆盖题型再补足题量，优先级顺序保持不变', () => {
  const pool=['judge','judge','single','judge','multiple'].map((type,i)=>({type,key:String(i)}))
  assert.deepEqual(pickSheet(pool,4,['judge','single','multiple']).map(q=>q.key),['0','1','2','4'])
  assert.deepEqual(pickSheet(pool,2,['judge','single','multiple']).map(q=>q.key),['0','2'])
  assert.deepEqual(pickSheet(pool,3,[]),pool.slice(0,3))
  assert.deepEqual(pickSheet(pool,0,['single','judge']),[])
})

test('识别近似变式只提示，短题与精确重复由原有规则处理', async () => {
  const {similarStems} = await import(root+'SimilarStems.ets')
  const prior=[{stem:'统计分析时，现有 35 份独立记录，请计算样本均值与极差。'}]
  const input=[{stem:'统计分析时，现有 36 份独立记录，请计算样本均值与极差。'},
    {stem:'统计分析时，现有 35 份独立记录，请计算样本均值与极差。'},
    {stem:'一加一等于几？'},
    {stem:'请描述热平衡过程，并给出可验证理论的实验步骤。'}]
  assert.deepEqual(similarStems(prior,input,[2]),[1])
  assert.equal(input.length,4)
})

test('已核验的 AI 来源通过 Markdown、JSON 和 CSV 可识别，重新导入仍须核验', () => {
  const {s,paper,rows}=setup()
  rows[0].origin='AI 变式'
  rows[1].origin='AI 原创'
  for (const md of [true,false]) {
    const imported=newSpace()
    const draft=decodePaper(exportPaper(s,paper,md))
    importPaper(imported,draft,info('','本地导入'))
    assert.deepEqual(imported.questions.slice(0,2).map(q=>q.origin),['AI 变式','AI 原创'])
    assert.equal(available(imported).length,4)
    assert.deepEqual(parsePayload(JSON.stringify({space:imported,files:[]})).space,imported)
  }
  const draft=decodePaper('题型,题干,答案,来源\n判断题,1 是正数,对,AI 原创')
  assert.equal(draft.questions[0].aiOrigin,'AI 原创')
})
