import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
const base = '../entry/src/main/ets/domain/'
const {newGoal,newTopic,newSpace,current,activePlan}=await import(base+'Types.ets')
const {activate,restorePlan,markLearned,draftPlan}=await import(base+'Planner.ets')
const {calendarCells,reschedule}=await import(base+'Schedule.ets')
const {parseDirectory,PACKAGE_FORMAT}=await import(base+'Integrity.ets')
const day='2026-12-28'
function setup() {
  const g=newGoal('日历测试')
  g.weekdays=45;g.weekends=25;g.reserve=0
  g.days=[0,1,2,4,5]
  const t=newTopic('章节')
  const s=newSpace(g,[t]);activate(s,current(s),draftPlan(s,current(s),day))
  return s
}
test('周一开始的月历跨年、跨闰日且按剩余任务显示分钟',()=>{
  const s=setup()
  const december=calendarCells(s,day)
  assert.equal(december[0].date,'2026-11-30')
  assert.equal(december.at(-1).date,'2027-01-03')
  assert.equal(december.find(c=>c.date===day).left,35)
  assert.equal(december.find(c=>c.date==='2026-12-31').budget,0)
  markLearned(s,activePlan(s).tasks[0],day)
  const c=calendarCells(s,day).find(c=>c.date===day)
  assert.deepEqual([c.done,c.left],[1,10])
  assert.ok(calendarCells(s,'2028-02-17').some(c=>c.date==='2028-02-29'))
})
test('改期不改历史、可回退，拒绝过去或锁定、休息、已完成与超额任务',()=>{
  const s=setup(), old=activePlan(s)
  const [learn,practice]=old.tasks
  assert.throws(()=>reschedule(s,learn.id,'2026-12-29',day),/顺序/)
  assert.throws(()=>reschedule(s,practice.id,'2026-12-31',day),/休息/)
  assert.throws(()=>reschedule(s,practice.id,'2026-12-27',day))
  practice.locked=true
  assert.throws(()=>reschedule(s,practice.id,'2026-12-29',day),/锁定/)
  practice.locked=false
  current(s).goal.overrides=[{date:'2026-12-30',minutes:6}]
  assert.throws(()=>reschedule(s,practice.id,'2026-12-30',day),/超出/)
  markLearned(s,learn,day)
  assert.throws(()=>reschedule(s,learn.id,'2026-12-29',day),/完成/)
  const p=reschedule(s,practice.id,'2026-12-29',day)
  assert.equal(practice.date,day)
  assert.equal(p.tasks[1].id,practice.id)
  assert.equal(p.tasks[1].date,'2026-12-29')
  s.plans.push(p);s.planId=p.id
  restorePlan(s,old)
  assert.equal(activePlan(s).tasks[1].date,day)
  assert.equal(s.activity.length,1)
  assert.equal(parseDirectory(JSON.stringify({format:PACKAGE_FORMAT,schema:1,space:s,files:[]})).space.plans.length,3)
})
test('前置关系限制改期，变更后同日仍先学前置内容',()=>{
  const s=setup(), t=newTopic('进阶')
  t.requires=[current(s).topics[0].id]
  current(s).topics.push(t)
  current(s).goal.overrides=[{date:day,minutes:35}]
  const p=draftPlan(s,current(s),day)
  activate(s,current(s),p)
  assert.throws(()=>reschedule(s,p.tasks[1].id,'2026-12-30',day),/前置/)
  const revised=reschedule(s,p.tasks[1].id,'2026-12-29',day)
  assert.equal(revised.tasks[1].kind,'练习')
  assert.equal(revised.tasks[2].topic,t.id)
})
