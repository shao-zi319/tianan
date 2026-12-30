import './ark-loader.mjs'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import test from 'node:test'

const root = '../entry/src/main/ets/domain/'
const {newSpace,newTopic,newNote,newGoal,current} = await import(root+'Types.ets')
const {activate,draftPlan,daily,markLearned,capacity,dayOverride} = await import(root+'Planner.ets')
const {available,decodePaper,importPaper,info} = await import(root+'Bank.ets')
const {finish,selection,createSession,summarize} = await import(root+'Practice.ets')
const {planWindow} = await import(root+'Schedule.ets')
const {parsePayload} = await import(root+'Integrity.ets')
const {finishLesson,lessonSteps,sampleLesson,storeLesson,lessonForTopic} = await import(root+'Lesson.ets')
const {saveNote,recordCard} = await import(root+'Library.ets')
const {studyReport} = await import(root+'Report.ets')
const {dailyPaper,topicActions,reflection,summaryNote,recordSummary} = await import(root+'StudyFlow.ets')

const sample = readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')
const day = '2027-01-08'
const tomorrow = '2027-01-09'
const now = new Date(2027,0,8,8).getTime()
const reload = s=>parsePayload(JSON.stringify({space:s,files:[]})).space
function arrange(minutes=60) {
  const g=newGoal('统计')
  g.weekdays=minutes
  const a=newTopic('平均数'), b=newTopic('总体和样本')
  a.target=2
  a.minutes=12
  b.minutes=6
  b.target=1
  const s=newSpace(g,[a,b])
  importPaper(s,decodePaper(sample),info(a.id))
  const rows=available(s)
  rows[3].topics=[b.id]
  rows[4].topics=[]
  const p=draftPlan(s,current(s),day)
  p.created=now-1
  activate(s,current(s),p)
  return {s,a,b,p,rows,g}
}

test('学习台确认课堂后按任务完成，日预算只扣课堂耗时，重排、报告和备份一致',()=>{
  const {s,p,a,b}=arrange()
  const unit=sampleLesson()
  const n=storeLesson(s,unit,a.id,'')
  assert.equal(topicActions(s,a.id,day,'',n.id).learning,undefined)
  finishLesson(s,n,'错误',lessonSteps(unit).length,83,day)
  const path=topicActions(s,a.id,day,'',n.id)
  assert.equal(path.learning.id,p.tasks[0].id)
  assert.equal(path.classroom.minutes,2)
  assert.equal(topicActions(s,b.id,day).classroom,undefined)
  assert.equal(topicActions(s,a.id,tomorrow,'',n.id).learning,undefined)
  assert.throws(()=>markLearned(s,p.tasks[2],day,path.classroom.id),/计入/)
  assert.throws(()=>markLearned(s,p.tasks[0],tomorrow,path.classroom.id),/日期/)
  markLearned(s,path.learning,day,path.classroom.id)
  markLearned(s,path.learning,day,path.classroom.id)
  const copy=reload(s)
  assert.equal(daily(copy,day).completed.length,1)
  assert.equal(daily(copy,day).spent,2)
  assert.equal(topicActions(copy,a.id,day).learning,undefined)
  assert.equal(topicActions(copy,a.id,day).practice.count,2)
  assert.equal(studyReport(copy,day).learned,1)
  assert.equal(summarize(copy,day)[0].samples,0)
  assert.equal(draftPlan(copy,current(copy),day).required,p.required-12)
})

test('多段学习不复用同一份课堂记录，旧版任务和暂停期间不可补领',()=>{
  const {s,a}=arrange(180)
  a.minutes=120
  const before=topicActions(s,a.id,day).learning
  const p=draftPlan(s,current(s),day)
  activate(s,current(s),p)
  const n=storeLesson(s,sampleLesson(),a.id,'')
  finishLesson(s,n,'错误',lessonSteps(sampleLesson()).length,3661,day)
  const path=topicActions(s,a.id,day)
  assert.throws(()=>markLearned(s,before,day),/计划/)
  s.state='已暂停'
  assert.equal(topicActions(s,a.id,day).learning,undefined)
  assert.throws(()=>markLearned(s,path.learning,day),/暂停/)
  s.state='学习中'
  markLearned(s,path.learning,day,path.classroom.id)
  assert.equal(topicActions(s,a.id,day).classroom,undefined)
  assert.throws(()=>markLearned(s,p.tasks[1],day,path.classroom.id),/计入/)
  assert.equal(draftPlan(s,current(s),day).required,p.required-60)
})

test('每日组卷按节点交替取题，排除无关题、未核验题、已计入的题和已有续答的任务',()=>{
  const {s,p,a,b,rows}=arrange()
  const sheet=()=>dailyPaper(s,daily(s,day),day,selection('今日'))
  assert.deepEqual(sheet().map(q=>q.topics[0]),[a.id,b.id,a.id])
  const practice=p.tasks.find(t=>t.kind==='练习' && t.topic===a.id)
  const r=createSession(s,[rows[0]],'配套练习','刷题',false,practice.id,0,now)
  assert.equal(topicActions(s,a.id,day).resume,r.id)
  assert.deepEqual(sheet().map(q=>q.key),[rows[3].key])
  r.items[0].picked=[1]
  finish(s,r,now+1)
  assert.equal(topicActions(s,a.id,day).practice.count,1)
  assert.ok(!sheet().some(q=>q.key===rows[0].key))
  s.excluded.push(rows[1].key)
  rows[2].verified=false
  assert.equal(topicActions(s,a.id,day).ready,0)
  assert.equal(topicActions(s,a.id,day).label,'为本节补题')
  assert.deepEqual(sheet().map(q=>q.key),[rows[3].key])
  s.state='已归档'
  assert.deepEqual(sheet(),[])
})

test('到期错题优先且整卷只出现一次，章节复习卡片随真实评分更新',()=>{
  const {s,a,b,rows}=arrange()
  const r=createSession(s,[rows[0]],'自由练习','刷题',false,'',0,now)
  r.items[0].picked=[0]
  finish(s,r,now+1)
  const sheet=dailyPaper(s,daily(s,day),day,selection('今日'))
  assert.equal(sheet[0].id,rows[0].id)
  assert.equal(new Set(sheet.map(q=>q.id)).size,sheet.length)
  const filter=selection('今日')
  filter.topic=b.id
  assert.deepEqual(dailyPaper(s,daily(s,day),day,filter).map(q=>q.id),[rows[3].id])
  const card=newNote(a.id)
  Object.assign(card,{card:true,title:'平均数',body:'总数除以个数',due:day})
  saveNote(s,card)
  assert.equal(topicActions(s,a.id,day).cards,1)
  assert.equal(topicActions(s,b.id,day).cards,0)
  recordCard(s,card.id,true,day)
  assert.equal(topicActions(s,a.id,day).cards,0)
})

test('按已学习章节和可用时间提议小结与阶段测验，临考变为限时模拟，不额外挤占缓冲',()=>{
  const {s,p,a,b,rows,g}=arrange()
  assert.equal(reflection(s,daily(s,day),day).test,'')
  markLearned(s,p.tasks[0],day)
  const agenda=daily(s,day)
  const plan=reflection(s,agenda,day)
  assert.equal(plan.topic,a.id)
  assert.equal(plan.minutes,5)
  assert.equal(plan.test,'阶段测验')
  assert.deepEqual(plan.keys,rows.slice(0,3).map(q=>q.key))
  assert.ok(agenda.spent+agenda.planned+plan.minutes+plan.limit<=capacity(g,day))
  g.type='升学'
  g.deadline=tomorrow
  assert.equal(reflection(s,agenda,day).test,'限时模拟')
  const n=summaryNote(s,a.id,day)
  assert.equal(n.topic,a.id)
  n.body='已理解计算过程。'
  saveNote(s,n)
  recordSummary(s,n,day)
  recordSummary(s,n,day)
  const copy=reload(s)
  assert.equal(daily(copy,day).spent,agenda.spent+5)
  assert.equal(reflection(copy,daily(copy,day),day).note,n.id)
  const r=createSession(s,rows.slice(0,2),'限时模拟','模拟',false,'',10,now)
  assert.equal(reflection(s,daily(s,day),day).test,'')
  r.items[0].picked=[1]
  finish(s,r,now+1)
  assert.equal(reflection(s,daily(s,day),day).test,'')
  assert.equal(topicActions(s,b.id,day).learning.topic,b.id)
  dayOverride(g,tomorrow,0)
  assert.equal(reflection(s,daily(s,tomorrow),tomorrow).test,'')
})

test('不足的预算优先保留主任务，使用过的课堂仍可确认，未完成的小结不扣时',()=>{
  const {s,p,a,g}=arrange(16)
  const n=storeLesson(s,sampleLesson(),a.id,'')
  finishLesson(s,n,'错误',lessonSteps(sampleLesson()).length,1200,day)
  assert.equal(daily(s,day).tasks.length,0)
  const path=topicActions(s,a.id,day)
  assert.equal(path.learning.id,p.tasks[0].id)
  markLearned(s,path.learning,day,path.classroom.id)
  assert.equal(reflection(s,daily(s,day),day).minutes,0)
  assert.equal(reflection(s,daily(s,day),day).test,'')
  assert.equal(daily(s,day).spent,20)
  const pending=summaryNote(s,a.id,day)
  recordSummary(s,pending,day)
  assert.equal(daily(s,day).spent,20)
  assert.ok(daily(s,day).spent>capacity(g,day))
})

test('从学习台当前段落新建课堂优先使用所读版本，从笔记创建保留笔记原文',()=>{
  const {s,a}=arrange()
  s.chunks=[{id:'base',text:'指定首段'},{id:'selected',text:'当前正在阅读的补充段落'}]
  a.source='base'
  const unit=lessonForTopic(s,a.id,undefined,'selected')
  assert.equal(unit.intro,'当前正在阅读的补充段落')
  assert.equal(lessonForTopic(s,a.id).intro,'指定首段')
  const n=newNote(a.id)
  n.body='从笔记摘录'
  assert.equal(lessonForTopic(s,a.id,n,'selected').intro,n.body)
  assert.throws(()=>lessonForTopic(s,a.id,undefined,'missing'),/失效/)
})

test('周历按周一跨年，月历只计当月，已完成项与剩余题量和分钟分别计算',()=>{
  const {p}=arrange()
  const [a,b,c,d]=p.tasks
  a.date='2026-12-31'
  b.date='2027-01-01'
  b.count=1
  b.minutes=2
  c.date='2027-01-03'
  d.date='2027-01-04'
  const week=planWindow(p.tasks,[a.id],'周历','2027-01-02')
  assert.deepEqual([week.start,week.end],['2026-12-28','2027-01-03'])
  assert.deepEqual([week.rows.length,week.completed,week.left,week.count],[3,1,8,1])
  const month=planWindow(p.tasks,[a.id],'月历','2027-01-02')
  assert.deepEqual([month.rows.length,month.completed,month.left,month.count],[3,0,10,2])
  assert.deepEqual(planWindow(p.tasks,[a.id],'未完成',day).rows,[b,c,d])
})
