import './ark-loader.mjs'
import assert from 'node:assert/strict'
import { test } from 'node:test'

const dir = '../entry/src/main/ets/domain/'
const { newGoal, newSpace, newTopic, current } = await import(dir+'Types.ets')
const { analyzeSource, addSource, deleteSource, references } = await import(dir+'Library.ets')
const { planningJob, planPrompt, acceptPlanDraft, openPlanDraft } = await import(dir+'PlanningAI.ets')
const { chapterOptions, appendChapters } = await import(dir+'GoalGuide.ets')
const { parsePayload } = await import(dir+'Integrity.ets')
const { draftPlan, activate } = await import(dir+'Planner.ets')

function fixture(){
  const s = newSpace(newGoal('数据分析'))
  const a = analyzeSource('第一册.md','md','a'.repeat(64),3,['# 数据集中\n均值\n\n中位数\n\n# 波动\n方差'])
  const b = analyzeSource('第二册.md','md','b'.repeat(64),3,['# 数据集中\n极差\n\n私有段落'])
  addSource(s,a)
  addSource(s,b)
  return {s,a,b}
}
function restore(s){
  const files = s.sources.map(f=>({digest:f.digest,size:f.size,base64:'YWJj'}))
  return parsePayload(JSON.stringify({space:s,files})).space
}
function topic(title,evidence){
  return {module:'统计',title,minutes:15,target:2,priority:2,objective:'会独立计算',requires:[],evidence}
}

test('离线提取章节按材料顺序编排，关联原文，保留同名标题与用户原知识点',()=>{
  const {s,a,b} = fixture()
  const rows = chapterOptions(s,a.source.id)
  assert.deepEqual(rows.map(r=>r.title),['数据集中','波动'])
  assert.deepEqual(rows[0].keys,a.chunks.slice(0,2).map(c=>c.id))
  const g=current(s).goal
  const selected=appendChapters(s,g,[],a.source.id,rows.map(r=>r.keys[0]).reverse())
  assert.deepEqual(selected.map(t=>t.title),['数据集中','波动'])
  assert.deepEqual(selected[0].extraSources,[a.chunks[1].id])
  const extended=appendChapters(s,g,selected,b.source.id,[b.chunks[0].id])
  assert.equal(extended[2].title,'数据集中（2）')
  assert.equal(selected.length,2)
  assert.equal(current(s).topics.length,0)
  assert.throws(()=>appendChapters(s,g,[],a.source.id,[b.chunks[0].id]))
  assert.throws(()=>appendChapters(s,g,[],a.source.id,[a.chunks[0].id,a.chunks[0].id]))
  a.source.archived=true
  assert.deepEqual(chapterOptions(s,a.source.id),[])
})

test('长章节按每个知识点 41 段拆开，带走所有引用，不会带上其他空间或归档的片段',()=>{
  const {s} = fixture()
  const long = analyzeSource('长文.md','md','c'.repeat(64),3,['# 同一章\n'+Array.from({length:86},(_,i)=>'段落'+i).join('\n\n')])
  addSource(s,long)
  const rows = chapterOptions(s,long.source.id)
  assert.deepEqual(rows.map(r=>r.keys.length),[41,41,4])
  const chosen=appendChapters(s,current(s).goal,[],long.source.id,rows.map(r=>r.keys[0]))
  assert.deepEqual(chosen.flatMap(t=>[t.source,...t.extraSources]),long.chunks.map(c=>c.id))
  current(s).topics=chosen
  assert.equal(restore(s).versions[0].topics.length,3)
  assert.equal(chapterOptions(newSpace(),long.source.id).length,0)
})

test('AI 规划仅携带勾选的原文和非空澄清答复，模型不能替换已有主引用及已确认的目标',()=>{
  const {s,a,b} = fixture()
  const old=newTopic('均值')
  old.source=a.chunks[0].id
  current(s).topics=[old]
  current(s).guideStep=3
  const j=planningJob(s,'只考虑描述统计',a.chunks[1].id,true,[b.chunks[0].id],['基础？','年份？'],['学过',' '])
  const data=JSON.parse(planPrompt(s,j).messages[1].content)
  assert.deepEqual(data.clarified,[{question:'基础？',reply:'学过'}])
  assert.deepEqual(data.excerpts,[a.chunks[1].text,b.chunks[0].text])
  assert.ok(!JSON.stringify(data).includes('私有段落'))
  assert.ok(!JSON.stringify(data).includes('第一册'))
  const answer={topics:[topic('均值',1),topic('极差',2),topic('拓展',0),topic('可选',undefined)]}
  acceptPlanDraft(s,j,JSON.stringify(answer))
  s.jobs.push(j)
  assert.equal(references(s,b.source.id),1)
  assert.throws(()=>deleteSource(s,b.source.id))
  const copy=restore(s)
  const v=openPlanDraft(copy,copy.jobs[0])
  assert.equal(v.topics[0].source,old.source)
  assert.deepEqual(v.topics[0].extraSources,[a.chunks[1].id])
  assert.equal(v.topics[1].source,b.chunks[0].id)
  assert.equal(v.topics[2].source,'')
  assert.equal(v.topics[3].source,'')
  assert.equal(current(copy).guideStep,3)
  activate(copy,v,draftPlan(copy,v))
  assert.equal(current(restore(copy)).guideStep,undefined)
  assert.equal(copy.state,'学习中')
  assert.equal(current(s).topics.length,1)
})

test('拒绝伪造原文号、过多或重复引用、损坏的草稿进度与失效的附加引用',()=>{
  const {s,a,b}=fixture()
  const key=a.chunks[0].id
  const j=planningJob(s,'',key)
  for(const invalid of [-1,1.5,2,'1',null]){
    assert.throws(()=>acceptPlanDraft(s,j,JSON.stringify({topics:[topic('均值',invalid)]})))
  }
  assert.equal(j.batches[0].accepted,0)
  assert.throws(()=>planningJob(s,'',key,false,[key]))
  assert.throws(()=>planningJob(s,'',key,false,['a','b','c','d','e','f']))
  assert.throws(()=>planningJob(s,'',key,false,[],['问题'],['字'.repeat(401)]))
  s.jobs.push(planningJob(s,'',key,false,[b.chunks[0].id]))
  current(s).guideStep=4
  assert.throws(()=>restore(s))
  current(s).guideStep=1
  assert.equal(restore(s).jobs.length,1)
  s.jobs[0].batches[0].extraCitations=['missing']
  assert.throws(()=>restore(s))
})

test('多段规划合计截取最多 6000 字，旧任务继续按当时的单段材料解析',()=>{
  const {s,a,b}=fixture()
  a.chunks[0].text='甲'.repeat(6001)
  b.chunks[0].text='乙'.repeat(6001)
  const j=planningJob(s,'',a.chunks[0].id,false,[b.chunks[0].id])
  const data=JSON.parse(planPrompt(s,j).messages[1].content)
  assert.deepEqual(data.excerpts.map(t=>t.length),[3000,3000])
  const old=planningJob(s,'',a.chunks[0].id)
  old.draft=JSON.stringify({version:current(s).id,answer:JSON.stringify({topics:[topic('旧题纲')]}),instruction:''})
  assert.equal(openPlanDraft(s,old).topics[0].source,a.chunks[0].id)
})
