import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'

const root = '../entry/src/main/ets/domain/'
const { current } = await import(root+'Types.ets')
const { decodePaper, importPaper, info, available } = await import(root+'Bank.ets')
const { practiceSpace }=await import(root+'LocalCatalog.ets')
const { createSession, finish, practiceProgress, score } = await import(root+'Practice.ets')
const { draftPlan, activate } = await import(root+'Planner.ets')
const { parsePayload } = await import(root+'Integrity.ets')
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')

function fixture() {
  const s = practiceSpace('描述统计', '定量分析')
  const topic = current(s).topics[0]
  const paper = importPaper(s, decodePaper(sample), info(topic.id, '本地导入'), '定量分析')
  return {s,topic,paper,rows:available(s)}
}
const roundtrip = space => parsePayload(JSON.stringify({space, files:[]})).space

const {taskMatches,linkPractice,canUnlink,practiceGaps}=await import(root+'PlanCredit.ets')
const {dateKey,plusDays}=await import(root+'Common.ets')
const noon=new Date(2026,11,28,12).getTime()
const day=dateKey(noon)
function make(count = 2){
  const {s,rows,topic}=fixture()
  topic.target=count
  topic.minutes=5
  const plan=draftPlan(s,current(s),day)
  plan.created=noon
  activate(s,current(s),plan)
  const task=plan.tasks.find(t=>t.kind==='练习')
  function submit(indices=[0],mode='刷题',ts=plan.created+5){
    const r=createSession(s,rows.slice(0,3),'单独练习',mode,false,'',0,ts)
    indices.forEach(i=>r.items[i].picked=[0])
    finish(s,r,ts+1)
    return r
  }
  return {s,rows,task,submit,plan}
}
test('自主练习由用户挑选计入，跳题与重复题不计，分钟和原成绩不变，可在当日撤销',()=>{
  const {s,task,submit}=make()
  const r=submit()
  const before=score(r), count=s.activity.length, minutes=s.activity[0].minutes
  assert.deepEqual(taskMatches(s,r,day)[0].keys,[r.items[0].key])
  assert.equal(r.task,'')
  linkPractice(s,r.id,task.id,day)
  assert.equal(s.activity.length,count)
  assert.equal(s.activity[0].minutes,minutes)
  assert.deepEqual(score(r),before)
  assert.equal(practiceProgress(roundtrip(s)).byTask.get(task.id).size,1)
  assert.throws(()=>linkPractice(s,r.id,task.id,day))
  assert.equal(canUnlink(s,r,day),true)
  linkPractice(s,r.id,'',day)
  assert.equal(practiceProgress(roundtrip(s)).byTask.size,0)
  linkPractice(s,r.id,task.id,day)
  const next=submit([0,1,2])
  assert.deepEqual(taskMatches(s,next,day)[0].keys,[next.items[1].key])
  linkPractice(s,next.id,task.id,day)
  assert.equal(canUnlink(s,r,day),false)
  assert.equal(s.activity.filter(a=>a.task===task.id).length,1)
  assert.equal(practiceProgress(roundtrip(s)).byTopic.get(task.topic).size,2)
  assert.equal(taskMatches(s,submit([2]),day).length,0)
  next.planKeys=['unknown']
  assert.throws(()=>roundtrip(s))
})
test('背题、交白卷、未绑定、已排除、过期、暂停、重排前及已有续答的题目不能占用当日计划',()=>{
  const {s,task,submit,plan}=make()
  const r=submit()
  assert.deepEqual(taskMatches(s,submit([]),day),[])
  assert.deepEqual(taskMatches(s,submit([],'背题'),day),[])
  assert.deepEqual(taskMatches(s,r,plusDays(day,1)),[])
  assert.deepEqual(taskMatches(s,submit([0],'刷题',plan.created-2),day),[])
  s.state='已暂停'
  assert.deepEqual(taskMatches(s,r,day),[])
  s.state='学习中'
  s.excluded=[r.items[0].key]
  assert.deepEqual(taskMatches(s,r,day),[])
  s.excluded=[]
  const existing=submit()
  existing.finished=0
  existing.task=task.id
  assert.deepEqual(taskMatches(s,r,day),[])
  s.questions.forEach(q=>q.topics=[])
  existing.task=''
  assert.deepEqual(taskMatches(s,r,day),[])
})
test('今日缺题以实际可用且未计入的题目计算，拆开的两项练习不能占用同一批题',()=>{
  const {s,task,submit}=make(6)
  assert.equal(practiceGaps(s,[task]).get(task.id),1)
  const r=submit()
  linkPractice(s,r.id,task.id,day)
  const first={...task,count:3},second={...task,count:2,id:'split'}
  assert.deepEqual([...practiceGaps(s,[first,second])],[['split',1]])
  s.excluded=s.questions.map(q=>q.key)
  assert.equal(practiceGaps(s,[second]).get(second.id),2)
})

const {newTopic}=await import(root+'Types.ets')
const {groupedMatches}=await import(root+'PlanCredit.ets')
const {taskResult}=await import(root+'QuizInteraction.ets')
function mixed(){
  const {s,rows,topic}=fixture()
  const second=newTopic('数据表示')
  topic.target=1;topic.minutes=5;second.target=2;second.minutes=5
  current(s).topics.push(second)
  rows[0].topics=[topic.id,second.id]
  rows[1].topics=[topic.id]
  rows[2].topics=[second.id]
  const p=draftPlan(s,current(s),day)
  p.created=noon
  activate(s,current(s),p)
  const r=createSession(s,rows.slice(0,3),'今日练习','刷题',false,'',0,noon+1)
  r.items.forEach(a=>a.picked=[0])
  finish(s,r,noon+20)
  return {r,s,rows,topic,second,p}
}

test('综合卷可同时计入多项任务，优先使用仅属于单一知识点的题，时长、同题、答案不重复',()=>{
  const {s,r,rows,topic,second}=mixed()
  const groups=groupedMatches(s,r,day)
  assert.equal(groups.length,2)
  assert.deepEqual(groups[0].keys,[rows[1].key])
  assert.equal(groups[1].keys.length,2)
  assert.equal(r.task,'')
  const before=score(r), total=s.activity.reduce((n,a)=>n+a.minutes,0)
  linkPractice(s,r.id,'*',day)
  assert.deepEqual(score(r),before)
  assert.equal(s.activity.reduce((n,a)=>n+a.minutes,0),total)
  assert.equal(s.activity.filter(a=>a.task).length,2)
  const copy=roundtrip(s)
  assert.equal(taskResult(copy,copy.sessions[0]),'关联 2 项练习 · 完成 2 项')
  const progress=practiceProgress(copy)
  assert.equal(progress.byTopic.get(topic.id).size,1)
  assert.equal(progress.byTopic.get(second.id).size,2)
  assert.throws(()=>linkPractice(s,r.id,'*',day))
  linkPractice(s,r.id,'',day)
  assert.equal(s.activity.length,1)
  assert.equal(s.activity[0].kind,'自主练习')
  assert.equal(practiceProgress(roundtrip(s)).byTask.size,0)
  linkPractice(s,r.id,groups[0].task.id,day)
  assert.equal(practiceProgress(roundtrip(s)).byTask.size,1)
})
test('多项计入只给实际达标任务记完成，后续任务卷会保护已生效关联，备份拒绝陌生任务',()=>{
  const {s,r}=mixed()
  s.excluded=[r.items[2].key]
  linkPractice(s,r.id,'*',day)
  assert.equal(taskResult(s,r),'关联 2 项练习 · 完成 1 项')
  assert.equal(canUnlink(s,r,day),true)
  const linked=roundtrip(s)
  linked.sessions[0].planTasks[1]='unknown'
  assert.throws(()=>roundtrip(linked))
  linked.sessions[0].planTasks.pop()
  assert.throws(()=>roundtrip(linked))
  createSession(s,available(s).slice(0,1),'继续任务','刷题',false,r.planTasks[1],0,noon+100)
  assert.equal(canUnlink(s,r,day),false)
  assert.throws(()=>linkPractice(s,r.id,'',day))
})

test('多标签题按需要腾出位置，不会因为试卷顺序而少记一项任务',()=>{
  const {s,rows,topic}=fixture()
  const b=newTopic('数据表示'), c=newTopic('分组比较')
  current(s).topics.push(b,c)
  for(const t of [topic,b,c]) {t.target=1;t.minutes=5}
  rows[0].topics=[topic.id,c.id]
  rows[1].topics=[topic.id,b.id]
  rows[2].topics=[topic.id,b.id]
  const p=draftPlan(s,current(s),day)
  p.created=noon
  activate(s,current(s),p)
  const r=createSession(s,rows.slice(0,3),'交叉练习','刷题',false,'',0,noon+1)
  r.items.forEach(a=>a.picked=[0])
  finish(s,r,noon+20)
  linkPractice(s,r.id,'*',day)
  assert.equal(practiceProgress(roundtrip(s)).byTask.size,3)
  assert.equal(new Set(r.planKeys).size,3)
  assert.equal(r.planTasks[r.planKeys.indexOf(rows[0].key)],p.tasks.find(t=>t.topic===c.id && t.kind==='练习').id)
})
test('恢复多任务备份时拒绝将练习指向学习任务或不匹配的知识点',()=>{
  const {s,r,p,rows}=mixed()
  linkPractice(s,r.id,'*',day)
  const forged=roundtrip(s)
  forged.sessions[0].planTasks[1]=p.tasks.find(t=>t.kind==='学习').id
  assert.throws(()=>roundtrip(forged))
  r.planTasks[r.planKeys.indexOf(rows[2].key)]=r.task
  assert.throws(()=>roundtrip(s))
})
