import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
const domain = part => import('../entry/src/main/ets/domain/'+part+'.ets')
const { newSpace, newTopic, newGoal, current, activePlan, newNote } = await domain('Types')
const { draftPlan, activate, capacity, daily, markLearned, restorePlan, assignRecaps } = await domain('Planner')
const { previewRoutine, applyRoutine, recapState } = await domain('RecapSchedule')
const { changesSince } = await domain('PlanDiff')
const { plusDays, weekDay } = await domain('Common')
const { available, decodePaper, importPaper, info } = await domain('Bank')
const { createSession, finish } = await domain('Practice')
const { reflection, summaryNote, recordSummary } = await domain('StudyFlow')
const { parsePayload } = await domain('Integrity')
const { reschedule } = await domain('Schedule')
const { shiftPreview, applyShift } = await domain('DailyCycle')
const day = '2030-04-08'
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')

function make(span=14, minutes=30, target=0) {
  const g = newGoal('描述统计')
  g.deadline=plusDays(day,span-1)
  g.weekdays=g.weekends=minutes
  g.reserve=0
  const t = {...newTopic('平均数'),minutes:10,target}
  const s = newSpace(g,[t])
  activate(s,current(s),draftPlan(s,current(s),day))
  return s
}

function restore(s) { return parsePayload(JSON.stringify({space:s,files:[]})).space }

test('按自然周选择有余量的末个学习日，跳过休息日，预览不写入，确认和历史恢复保留任务标识',()=>{
  const s=make()
  const base=activePlan(s)
  current(s).goal.days=[0,1,2,3,4]
  const before=JSON.stringify(s)
  const p=previewRoutine(s,'每周巩固',day)
  assert.equal(JSON.stringify(s),before)
  const rows=p.plan.checkins
  assert.deepEqual(rows.map(a=>[a.kind,weekDay(a.date)]),[['学习小结',0],['阶段测验',4],['阶段测验',4]])
  assert.equal(rows[0].topic,current(s).topics[0].id)
  applyRoutine(s,p,day)
  assert.equal(activePlan(s).routine,'每周巩固')
  assert.deepEqual(activePlan(s).tasks,base.tasks)
  assert.ok(changesSince(s,base,activePlan(s)).some(v=>v.includes('复习安排')))
  assert.deepEqual(activePlan(restore(s)).checkins,rows)
  assert.throws(()=>applyRoutine(s,p,day))
  restorePlan(s,base)
  assert.equal(activePlan(s).routine,undefined)
  assert.equal(activePlan(s).tasks[0].id,base.tasks[0].id)
})

test('当天先预留到期卡片和主要任务，不够模拟最低时间时不会挤占缓冲',()=>{
  const s=make(1,20)
  const n=newNote()
  n.card=true;n.due=day
  s.notes.push(n)
  const p=previewRoutine(s,'定期模拟',day)
  assert.deepEqual(p.plan.checkins.map(r=>r.kind),['学习小结'])
  const other=previewRoutine(s,'每周巩固',day)
  assert.equal(other.plan.checkins[0].minutes,8)
  assert.equal(other.plan.checkins[0].kind,'阶段测验')
  current(s).goal.reserve=50
  assert.deepEqual(previewRoutine(s,'每周巩固',day).plan.checkins,[])
  assert.throws(()=>applyRoutine(s,p,day))
  assert.throws(()=>applyRoutine(s,p,plusDays(day,1)))
})

test('阅读后启用当日小结，保存按日去重，新增内容不会在未安排的日子挤入测验',()=>{
  const s=make()
  importPaper(s,decodePaper(sample),info(current(s).topics[0].id,'本地导入'))
  applyRoutine(s,previewRoutine(s,'每周巩固',day),day)
  const event=activePlan(s).checkins[0]
  assert.equal(reflection(s,daily(s,day),day).minutes,0)
  markLearned(s,activePlan(s).tasks[0],day)
  const a=reflection(s,daily(s,day),day)
  assert.equal(a.minutes,5)
  assert.equal(a.test,'')
  assert.equal(recapState(s,event,day),'今天')
  const n=summaryNote(s,event.topic,day)
  n.body='理解平均数';s.notes.push(n)
  recordSummary(s,n,day)
  recordSummary(s,n,day)
  assert.equal(recapState(s,event,day),'已完成')
  assert.equal(s.activity.filter(a=>a.kind==='学习小结').length,1)
  const sunday=plusDays(day,6)
  assert.equal(reflection(s,daily(s,sunday),sunday).test,'阶段测验')
  const p=previewRoutine(s,'定期模拟',day)
  applyRoutine(s,p,day)
  const timed=reflection(s,daily(s,sunday),sunday)
  assert.equal(timed.test,'限时模拟')
  assert.equal(timed.count,5)
  s.activity.push({kind:'自习',date:sunday,minutes:23,detail:'',task:'',topic:''})
  assert.equal(reflection(s,daily(s,sunday),sunday).test,'')
  assert.deepEqual(draftPlan(s,current(s),day).routine,'定期模拟')
})

test('改期和顺延移走原日期小结，保留任务及历史，停用后恢复随日推荐',()=>{
  const s=make()
  applyRoutine(s,previewRoutine(s,'每周巩固',day),day)
  const prior=activePlan(s)
  const next=plusDays(day,1)
  const moved=reschedule(s,prior.tasks[0].id,next,day)
  assert.equal(moved.checkins[0].date,next)
  assert.equal(prior.checkins[0].date,day)
  const shift=shiftPreview(s,day,'临时有事')
  applyShift(s,shift,day)
  assert.equal(activePlan(s).checkins[0].date,next)
  applyRoutine(s,previewRoutine(s,'灵活推荐',day),day)
  assert.deepEqual(activePlan(s).checkins,[])
  assert.equal(activePlan(restore(s)).routine,'灵活推荐')
})

test('兼容无复习字段的旧计划，拦截伪造的日期、引用、时长与不完整字段',()=>{
  const s=make()
  assert.equal(activePlan(restore(s)).routine,undefined)
  applyRoutine(s,previewRoutine(s,'每周巩固',day),day)
  for(const bad of [{minutes:0},{date:plusDays(day,-1)},{topic:'missing'},{kind:'mock'}]){
    const copy=structuredClone(s)
    Object.assign(activePlan(copy).checkins[0],bad)
    assert.throws(()=>restore(copy))
  }
  const repeated=structuredClone(s)
  activePlan(repeated).checkins.push(activePlan(repeated).checkins[0])
  assert.throws(()=>restore(repeated))
  delete activePlan(s).routine
  assert.throws(()=>restore(s))
})

test('不同起始日、时间与缓冲下，所有可选日程均在本周且没有超过可用分钟数',()=>{
  for (let i=0;i<45;i++) {
    const s=make(i+1,12+i,2)
    const v=current(s)
    v.goal.reserve=i%35
    const start=plusDays(day,i%7)
    const plan=draftPlan(s,v,start)
    assignRecaps(s,v,plan,i%2?'定期模拟':'每周巩固',start)
    const exams=new Set()
    for (const event of plan.checkins) {
      const d=event.date
      const total=[...plan.tasks,...plan.checkins].filter(a=>a.date===d).reduce((n,a)=>n+a.minutes,0)
      assert.ok(d>=start && d<=plan.end && total<=capacity(v.goal,d))
      if(!event.topic) {
        const monday=plusDays(d,-weekDay(d))
        assert.ok(!exams.has(monday))
        exams.add(monday)
      }
    }
  }
})

test('基线诊断和空卷不能替代阶段测验，有真实作答才计入本日复习',()=>{
  const s=make()
  importPaper(s,decodePaper(sample),info(current(s).topics[0].id,'本地导入'))
  applyRoutine(s,previewRoutine(s,'每周巩固',day),day)
  markLearned(s,activePlan(s).tasks[0],day)
  const event=activePlan(s).checkins.find(a=>a.kind==='阶段测验')
  const d=event.date
  const now=new Date(d+'T12:00:00').getTime()
  const quiz=()=>reflection(s,daily(s,d),d).test
  const start=(title,i)=>createSession(s,available(s).slice(i,i+1),title,'诊断',false,'',0,now+i*1000)
  const initial=start('基线诊断',0)
  initial.items[0].picked=[0]
  finish(s,initial,now+500)
  assert.equal(quiz(),'阶段测验')
  assert.equal(recapState(s,event,d),'今天')
  const blank=start('阶段测验',1)
  assert.equal(quiz(),'')
  finish(s,blank,now+1500)
  assert.equal(quiz(),'阶段测验')
  const checkpoint=start('阶段测验',2)
  checkpoint.items[0].picked=[0]
  finish(s,checkpoint,now+2500)
  assert.equal(quiz(),'')
  assert.equal(recapState(s,event,d),'已完成')
})

test('备份中的同周多次测验会被拒绝，不能借不同日期绕过限制',()=>{
  const s=make()
  applyRoutine(s,previewRoutine(s,'每周巩固',day),day)
  const events=activePlan(s).checkins
  const first=events.find(a=>!a.topic)
  events.splice(events.indexOf(first),0,{...first,date:plusDays(first.date,-1)})
  assert.throws(()=>restore(s))
})
