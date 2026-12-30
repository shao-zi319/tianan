import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const root='../entry/src/main/ets/domain/'
const {newSpace,newTopic,newGoal,newNote,current,activePlan}=await import(root+'Types.ets')
const {available,decodePaper,importPaper,info}=await import(root+'Bank.ets')
const {recordCard,saveNote}=await import(root+'Library.ets')
const {activate,draftPlan,reviewCalendar,markLearned,dayOverride,daily,restorePlan}=await import(root+'Planner.ets')
const {recap,shiftPreview,applyShift,recordDelay,followPractice}=await import(root+'DailyCycle.ets')
const {createSession,finish,evidence,candidates,selection,remainingTask,practiceProgress}=await import(root+'Practice.ets')
const {reschedule}=await import(root+'Schedule.ets')
const {parsePayload}=await import(root+'Integrity.ets')
const text=readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')
const day='2027-01-08', tomorrow='2027-01-09', later='2027-01-10'
const now=new Date(2027,0,8,12).getTime()
const reload=s=>parsePayload(JSON.stringify({space:s,files:[]})).space
function setup(capacity=40){
  const g=newGoal('统计')
  g.reserve=0
  g.weekdays=capacity
  g.weekends=capacity
  const a=newTopic('统计基础'), b=newTopic('方差')
  a.target=2
  a.minutes=10
  b.target=1
  b.minutes=5
  b.requires=[a.id]
  const s=newSpace(g,[a,b])
  importPaper(s,decodePaper(text),info(a.id))
  const rows=available(s)
  rows[4].topics=[b.id]
  const p=draftPlan(s,current(s),day)
  p.created=now-60
  activate(s,current(s),p)
  function answer(value,delta=0,assisted=false){
    const r=createSession(s,[rows[0]],'测试','刷题',false,'',0,now+delta)
    r.items[0].picked=[value]
    r.items[0].assisted=assisted
    finish(s,r,now+delta+10)
    return r
  }
  function card(i,due=day){
    const n=newNote(a.id)
    n.title='卡片'+i;n.body='回忆';n.card=true;n.due=due
    saveNote(s,n)
    return n
  }
  return {s,g,a,b,p,rows,answer,card}
}

test('同日再错安排到明天，主动练习始终可选，订正后错误证据保留且不再计入待纠正',()=>{
  const {s,rows,answer}=setup()
  const r=answer(0)
  r.items[0].reason='概念不清'
  assert.equal(daily(s,day).reviewLimit,1)
  assert.equal(recap(s,day).causes[0].reason,'概念不清')
  answer(0,100)
  assert.equal(daily(s,day).reviewLimit,0)
  assert.equal(daily(s,tomorrow).reviewLimit,1)
  assert.equal(recap(s,day).reviewed,1)
  assert.equal(candidates(s,selection('错题'),day).length,1)
  answer(1,200)
  const d=recap(reload(s),day)
  assert.equal(d.corrected,1)
  assert.equal(d.active,0)
  assert.equal(d.independent,3)
  assert.equal(d.correct,1)
  assert.equal(evidence(s).get(rows[0].key).history,3)
})

test('交卷后推荐同知识点未做过的变式，排除原题、续答、未核验和排除题，不重用修订前的题',()=>{
  const {s,rows,answer}=setup()
  const r=answer(0)
  s.excluded.push(rows[1].key)
  rows[2].verified=false
  const f=followPractice(s,r,day)
  assert.deepEqual(f.variants.map(q=>q.id),[rows[3].id])
  assert.equal(f.due.length,1)
  createSession(s,[rows[3]],'进行中','刷题',false)
  assert.deepEqual(followPractice(s,r,day).variants,[])
  s.excluded.push(rows[0].key)
  assert.equal(followPractice(s,r,day).topic,'')
  assert.equal(followPractice(s,r,day).due.length,0)
})

test('八张到期卡只占一次计划份额，每日五张，跨休息日顺延，翻面再进不重复分配',()=>{
  const {s,card,g}=setup(30)
  const cards=Array.from({length:8},(_,i)=>card(i))
  dayOverride(g,tomorrow,0)
  const before=reviewCalendar(s,g,day,3)
  assert.deepEqual(before.map(d=>d.cards),[5,0,3])
  cards.slice(0,5).forEach((n,i)=>recordCard(s,n.id,i!==2,day))
  const after=reviewCalendar(s,g,day,3)
  assert.equal(after[0].completedCards,5)
  assert.equal(daily(s,day).cardLimit,0)
  assert.deepEqual(after.map(d=>d.cards),[0,0,5])
  const d=recap(reload(s),day)
  assert.equal(d.remembered,4)
  assert.equal(d.again,1)
  assert.equal(d.spent,5)
  assert.equal(d.outlook[2].slot.waitingCards,3)
})

test('题目次日有到期预留，改期或重新排期均按扣减后容量检查',()=>{
  const {s,g,p,answer}=setup(15)
  answer(1)
  dayOverride(g,tomorrow,6)
  assert.equal(reviewCalendar(s,g,day,2)[1].minutes,2)
  const proposal=draftPlan(s,current(s),day)
  assert.match(proposal.warnings.join(' '),/预留 2 分钟/)
  assert.ok(proposal.tasks.filter(t=>t.date===tomorrow).reduce((n,t)=>n+t.minutes,0)<=4)
  const task=p.tasks.find(t=>t.date===day && t.kind==='练习')
  assert.throws(()=>reschedule(s,task.id,tomorrow,day))
})

test('顺延预览不改原计划，保留已完成学习、部分题量、原卷和任务顺序，恢复历史不撤销作答',()=>{
  const {s,p,rows,g}=setup(25)
  markLearned(s,p.tasks[0],day)
  dayOverride(g,tomorrow,0)
  const task=p.tasks[1]
  const r=createSession(s,[rows[0]],'配套','刷题',false,task.id,0,now)
  r.items[0].picked=[1]
  finish(s,r,now+50)
  const open=createSession(s,[rows[1]],'继续','刷题',false,task.id,0,now+100)
  const before=JSON.stringify(s)
  const proposal=shiftPreview(s,day,'时间不够')
  assert.equal(JSON.stringify(s),before)
  assert.equal(proposal.moved.length,p.tasks.length-1)
  assert.equal(proposal.plan.tasks[0].date,day)
  assert.equal(proposal.plan.tasks[1].date,later)
  assert.equal(proposal.plan.tasks[1].id,open.task)
  assert.equal(remainingTask(proposal.plan.tasks[1],practiceProgress(s)).count,1)
  applyShift(s,proposal,day)
  const x=reload(s)
  assert.equal(x.plans.length,2)
  assert.equal(recap(x,day).reason,'时间不够')
  assert.equal(recap(x,day).completed,1)
  assert.equal(recap(x,day).pending,0)
  assert.throws(()=>applyShift(x,proposal,day))
  restorePlan(x,p)
  assert.equal(activePlan(x).tasks[1].date,day)
  assert.equal(daily(x,day).tasks[0].count,1)
  assert.equal(x.sessions.length,2)
})

test('顺延拒绝锁定和过期预览，重复记录原因不增加完成量或耗时',()=>{
  const {s}=setup()
  const before=recap(s,day)
  const proposal=shiftPreview(s,day,'时间不够')
  assert.throws(()=>applyShift(s,proposal,tomorrow))
  activePlan(s).tasks[0].locked=true
  assert.throws(()=>shiftPreview(s,day,'时间不够'),/锁定/)
  assert.throws(()=>recordDelay(s,day,'无效'))
  recordDelay(s,day,'临时有事')
  recordDelay(s,day,'缺少题目')
  const d=recap(reload(s),day)
  assert.equal(d.reason,'缺少题目')
  assert.equal(d.spent,before.spent)
  assert.equal(d.completed,before.completed)
  assert.equal(d.pending,before.pending)
  assert.equal(s.activity.length,1)
})
