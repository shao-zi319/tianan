import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
const {newSpace,newTopic,newGoal,current}=await import('../entry/src/main/ets/domain/Types.ets')
const {openPlanDraft,planningJob}=await import('../entry/src/main/ets/domain/PlanningAI.ets')
const {acceptBatch,writingJob,recoverJobs,pendingRequests,summary}=await import('../entry/src/main/ets/domain/Jobs.ets')
const {available}=await import('../entry/src/main/ets/domain/Bank.ets')
const {parsePayload}=await import('../entry/src/main/ets/domain/Integrity.ets')

const topic=(title,requires=[])=>({title,module:'章节',objective:'能够说明',minutes:20,priority:2,target:3,requires})
const plan=(topics)=>JSON.stringify({topics})
const single=(stem)=>({stem,type:'single',options:['选项一','选项二'],answer:['A'],analysis:'完整理由'})
const judge=(stem)=>({stem,type:'judge',options:['正确','错误'],answer:['B'],analysis:'理由充分'})
const batch=(questions)=>JSON.stringify({questions})
function start(s,j,i=0){
  if(!s.jobs.includes(j)) s.jobs.push(j)
  j.model='mock'
  j.state='运行中'
  j.batches[i].state='运行中'
  return j.batches[i]
}
test('偏离范围的模型回复不能篡改目标，保留锁定、未提到的知识点和用户稳定编号',()=>{
  const a=newTopic('基础'), b=newTopic('未提到')
  a.locked='2027-02-03'
  const s=newSpace(newGoal('演示'),[a,b])
  const j=planningJob(s,'补充应用','')
  const entry=start(s,j)
  for(const bad of [plan([topic('重复'),topic('重复')]),plan([topic('基础',['应用']),topic('应用',['基础'])]),
    plan([topic('<script>alert(1)</script>')]),plan([topic('基础',['未定义'])]),plan([]),'invalid']) {
    assert.throws(()=>acceptBatch(s,j,entry,bad,'mock'))
    assert.equal(entry.accepted,0)
  }
  acceptBatch(s,j,entry,plan([topic('基础'),topic('应用',['基础'])]),'mock')
  const v=openPlanDraft(s,j)
  assert.equal(current(s).topics.length,2)
  assert.equal(v.topics.length,3)
  assert.equal(v.topics[0].id,a.id)
  assert.equal(v.topics[0].locked,a.locked)
  assert.deepEqual(v.topics[1].requires,[a.id])
  assert.equal(v.topics[2].id,b.id)
  s.versions.push(v)
  assert.throws(()=>openPlanDraft(s,j),/目标版本/)
})
test('分批中断、保留有效题、仅补缺失类型、重复回复幂等且未核验题不能练习',()=>{
  const t=newTopic('数据')
  const s=newSpace(newGoal('演示'),[t])
  const j=writingJob('题目',[{topic:t.id,count:5,citation:''}],['single','judge'],1,3)
  assert.equal(pendingRequests(s,j).length,2)
  const first=start(s,j)
  acceptBatch(s,j,first,batch([single('第一道'),judge('第二道'),single('第一道')]),'mock')
  assert.equal(first.state,'部分完成')
  assert.deepEqual(first.types,['single'])
  const second=start(s,j,1)
  acceptBatch(s,j,second,batch([judge('第三道'),single('第四道')]),'mock')
  assert.equal(second.state,'已完成')
  assert.equal(summary(j).remaining,1)
  start(s,j)
  const restored=parsePayload(JSON.stringify({space:s,files:[]})).space
  assert.equal(recoverJobs(restored),true)
  assert.equal(recoverJobs(restored),false)
  const r=restored.jobs[0]
  assert.equal(r.state,'已暂停')
  const requests=pendingRequests(restored,r)
  assert.equal(requests.length,1)
  const prompt=JSON.parse(requests[0].messages[1].content)
  assert.deepEqual(prompt.types,['single'])
  assert.equal(prompt.count,1)
  const b=start(restored,r)
  for(let i=0;i<2;i++) acceptBatch(restored,r,b,batch([single('第五道')]),'mock')
  assert.equal(restored.questions.length,5)
  assert.equal(summary(r).calls,0)
  assert.equal(r.state,'已完成')
  assert.equal(available(restored).length,0)
  assert.ok(restored.questions.every(q=>q.origin==='AI 原创' && !q.verified && q.model==='mock'))
  assert.doesNotThrow(()=>parsePayload(JSON.stringify({space:restored,files:[]})))
})
test('丢弃字段越权、带外链的题目、缺解析和题型不符的回复，检查请求范围',()=>{
  const t=newTopic('数据')
  const s=newSpace(newGoal('私有标题'),[t])
  const j=writingJob('例题',[{topic:t.id,count:2,citation:''}],['single'],1)
  const ask=JSON.stringify(pendingRequests(s,j))
  assert.equal(ask.includes('私有标题'),false)
  const b=start(s,j)
  acceptBatch(s,j,b,batch([{...single('伪造'),verified:true},single('https://x.invalid'),{...single('无解析'),analysis:''},
    judge('题型不符'),single('官方真题')]),'mock')
  assert.equal(b.state,'校验失败')
  assert.equal(s.questions.length,0)
  assert.equal(s.papers.length,0)
  assert.throws(()=>writingJob('超过上限',[{topic:t.id,count:61,citation:''}],['single'],1))
})
