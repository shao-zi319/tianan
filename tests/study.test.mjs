import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
const root = '../entry/src/main/ets/domain/'
const {newSpace,newGoal,newTopic,current}=await import(root+'Types.ets')
const {dateKey,plusDays,validDay,untilNextDay}=await import(root+'Common.ets')
const {draftPlan,activate,capacity,dayOverride,daily,markLearned,orderTopics,version,restorePlan}=await import(root+'Planner.ets')
const {available,decodePaper,importPaper,info,saveQuestion,questionMeta}=await import(root+'Bank.ets')
const {compose,selection,createSession,choose,finish,evidence,summarize,score,rateAnswer,toggleFavorite}=await import(root+'Practice.ets')
const example=readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')
function lesson(){
  const g=newGoal('定量分析')
  const a=newTopic('算术平均值')
  const b=newTopic('离散程度')
  b.requires=[a.id]
  b.priority=3
  const s=newSpace(g,[b,a])
  importPaper(s,decodePaper(example),info(a.id))
  return {s,g,a,b,qs:available(s)}
}
const start='2026-12-28'
const today = n=>new Date(2026,11,28+n,9).getTime()
test('本地日历、休息和容量、锁定与依赖',()=>{
  const {s,g,a,b}=lesson()
  assert.equal(dateKey(today(0)), start)
  assert.ok(!validDay('2026-02-29'))
  assert.equal(plusDays('2028-02-28',1),'2028-02-29')
  dayOverride(g,start,0)
  g.deadline='2027-01-10'
  g.days=[0,2,4]
  g.weekdays=30
  g.reserve=10
  const p=draftPlan(s,current(s),start)
  assert.equal(p.missing.length,0)
  assert.equal(p.tasks[0].date,'2026-12-30')
  assert.ok(p.tasks.findLastIndex(t=>t.topic===a.id)<p.tasks.findIndex(t=>t.topic===b.id))
  for(const d of new Set(p.tasks.map(t=>t.date))){
    const amount=p.tasks.filter(t=>t.date===d).reduce((n,t)=>n+t.minutes,0)
    assert.ok(amount<=capacity(g,d))
  }
  b.locked=start
  assert.deepEqual(draftPlan(s,current(s),start).missing,[b.id])
  a.requires=[b.id]
  assert.throws(()=>orderTopics([a,b]),/循环/)
  a.requires=['missing']
  assert.throws(()=>orderTopics([a,b]),/已移除/)
})
test('任务不超支、休假重排与回滚不删除已完成记录',()=>{
  const {s,g}=lesson()
  const p=draftPlan(s,current(s),start)
  activate(s,current(s),p)
  const first=daily(s,start).tasks[0]
  markLearned(s,first,start)
  markLearned(s,first,start)
  assert.equal(s.activity.length,1)
  const v=version(g,current(s).topics)
  dayOverride(v.goal,start,0)
  const next=draftPlan(s,v,start)
  activate(s,v,next)
  assert.equal(daily(s,start).tasks.length,0)
  assert.equal(next.required,p.required-first.minutes)
  restorePlan(s,p)
  assert.equal(s.activity.length,1)
  assert.equal(s.plans.length,3)
  assert.ok(!daily(s,start).tasks.some(t=>t.id===first.id))
  const limit=version(g,current(s).topics)
  limit.goal.deadline=start
  assert.ok(draftPlan(s,limit,start).missing.length)
})
test('强退后恢复顺序，交卷幂等，收藏独立，错题重做后仍保留历史',()=>{
  const {s,qs}=lesson()
  const record=createSession(s,qs,'五种题型','刷题',true,'',0,today(0))
  choose(record,qs[0],record.items[0],0,today(0))
  assert.deepEqual(compose(s,selection('错题'),start).map(q=>q.key),[qs[0].key])
  toggleFavorite(s,qs[0])
  assert.equal(compose(s,selection('收藏')).length,1)
  choose(record,qs[1],record.items[1],2,today(0))
  assert.equal(record.items[1].checked,false)
  choose(record,qs[1],record.items[1],0,today(0))
  choose(record,qs[2],record.items[2],1,today(0))
  record.items[3].blanks=['7','12']
  record.items[4].text='第一组更集中'
  const restored=JSON.parse(JSON.stringify(s))
  assert.deepEqual(restored.sessions[0].items.map(i=>i.key),qs.map(q=>q.key))
  finish(s,record,today(0))
  finish(s,record,today(1))
  assert.equal(score(record).rate,'75%')
  assert.equal(score(record).self,1)
  rateAnswer(qs[4],record.items[4],'部分正确')
  assert.equal(score(record).rate,'70%')
  assert.equal(evidence(s).get(qs[0].key).history,1)
  const retry=createSession(s,[qs[0]],'重做','刷题',true)
  choose(retry,qs[0],retry.items[0],1,today(1))
  finish(s,retry,today(1))
  assert.equal(evidence(s).get(qs[0].key).history,2)
  assert.equal(evidence(s).get(qs[0].key).wrong,false)
  assert.equal(compose(s,selection('错题'),start).length,1)
  assert.equal(score(record).rate,'70%')
  saveQuestion(s,s.papers[0],{...qs[0],answer:['D']},questionMeta(qs[0]),qs[0].key)
  assert.equal(score(record).rate,'70%')
  assert.equal(compose(s,selection('收藏'))[0].revision,2)
  assert.equal(available(s).length,5)
})
test('背题和查看提示不能获得独立掌握，重复旧题不代替变式和延迟复查',()=>{
  const {s,a,qs}=lesson()
  const state=day=>summarize(s,day).find(m=>m.topic===a.id)
  const r=createSession(s,qs,'回忆','背题',false)
  finish(s,r,today(0))
  assert.equal(evidence(s).size,0)
  assert.equal(state(start).label,'未诊断')
  function correct(row,k,assisted=false){
    const rec=createSession(s,[row],'复习','刷题',false,'',0,today(k))
    rec.items[0].assisted=assisted
    rec.items[0].picked=row.answer.map(x=>x.charCodeAt(0)-65)
    finish(s,rec,today(k))
  }
  correct(qs[1],0,true)
  assert.equal(state(start).samples,0)
  correct(qs[0],0)
  correct(qs[0],0)
  assert.equal(state(start).variants,1)
  assert.equal(evidence(s).get(qs[0].key).due,plusDays(start,1))
  correct(qs[0],1)
  assert.equal(state(plusDays(start,1)).variants,1)
  assert.equal(evidence(s).get(qs[0].key).due,plusDays(start,4))
  correct(qs[1],1)
  correct(qs[1],2)
  assert.equal(state(plusDays(start,2)).label,'稳定掌握')
  assert.equal(state(plusDays(start,4)).label,'待复习')
  assert.equal(compose(s,selection('综合',100)).length,5)
})
test('100 种预算下排期均满足时间上限和依赖顺序',()=>{
  for(let k=1;k<=100;k++){
    const {s,a,b,g}=lesson()
    g.weekdays=k
    g.weekends=101-k
    g.reserve=k%51
    g.deadline='2027-01-30'
    a.minutes=k+1
    b.minutes=3*k
    const p=draftPlan(s,current(s),start)
    const used=new Map()
    for(const t of p.tasks){
      assert.ok(t.minutes>0)
      used.set(t.date,(used.get(t.date)||0)+t.minutes)
      assert.ok(used.get(t.date)<=capacity(g,t.date))
      assert.ok(t.date>=start&&t.date<=g.deadline)
    }
    const firstB=p.tasks.findIndex(t=>t.topic===b.id)
    if(firstB!==-1)assert.ok(p.tasks.findLastIndex(t=>t.topic===a.id)<firstB)
  }
})

test('五道专项只作答两道，提交、切换、重排都保留剩余三道，重复和背题不冒领',async()=>{
  const {practiceProgress,remainingTask}=await import(root+'Practice.ets')
  const {s,g,a,b,qs}=lesson()
  a.minutes=5
  a.target=5
  b.skipped=true
  const p=draftPlan(s,current(s),start)
  activate(s,current(s),p)
  const task=p.tasks.find(t=>t.kind==='练习')
  markLearned(s,p.tasks[0],start)
  const r=createSession(s,qs.slice(0,2),'前两题','刷题',true,task.id,0,today(0))
  choose(r,qs[0],r.items[0],1,today(0))
  choose(r,qs[1],r.items[1],0,today(0))
  choose(r,qs[1],r.items[1],2,today(0))
  finish(s,r,today(0));finish(s,r,today(0))
  assert.equal(daily(s,start).tasks[0].count,3)
  assert.equal(daily(s,start).tasks[0].minutes,6)
  assert.equal(s.activity.filter(a=>a.task===task.id).length,0)
  const repeat=createSession(s,qs.slice(0,1),'重复','刷题',true,task.id,0,today(0))
  choose(repeat,qs[0],repeat.items[0],1,today(0)); finish(s,repeat,today(0))
  finish(s,createSession(s,qs,'背题','背题',false,task.id),today(0))
  assert.equal(remainingTask(task,practiceProgress(s)).count,3)
  const updated=draftPlan(s,version(g,current(s).topics),start)
  assert.equal(updated.tasks.find(t=>t.kind==='练习').count,3)
  const rest=createSession(s,qs.slice(2),'后续','刷题',true,task.id,0,today(0))
  choose(rest,qs[2],rest.items[0],1,today(0))
  rest.items[1].blanks=['7','12']
  rest.items[2].text='作答'
  finish(s,rest,today(0))
  assert.equal(s.activity.filter(a=>a.task===task.id).length,1)
  assert.equal(remainingTask(task,practiceProgress(s)).count,0)
  assert.equal(daily(s,start).tasks.length,0)
})

test('模拟考试的截止时间跨重启保留，过期后不能作答，迟到的计时器只交一次卷',async()=>{
  const {examEnd,finishExpired}=await import(root+'Practice.ets')
  const {s,qs}=lesson()
  for (const bad of [0,-1,1.5,481]) assert.throws(()=>createSession(s,qs,'考试','模拟',true,'',bad))
  const r=createSession(s,qs,'考试','模拟',true,'',1,today(0))
  assert.equal(r.instant,false)
  const until=examEnd(r)
  choose(r,qs[0],r.items[0],1,until-1)
  assert.deepEqual(r.items[0].picked,[1])
  assert.equal(r.items[0].checked,false)
  assert.equal(finishExpired(s,until-100),0)
  const restored=structuredClone(s)
  const record=restored.sessions[0]
  choose(record,qs[2],record.items[2],1,until)
  assert.deepEqual(record.items[2].picked,[])
  assert.equal(finishExpired(restored,until+1000,record.id),0)
  assert.equal(finishExpired(restored,today(2)),1)
  assert.equal(record.finished,until)
  assert.equal(score(record).wrong,4)
  assert.equal(finishExpired(restored,today(3)),0)
  finish(restored,record,today(3))
  assert.equal(restored.activity.length,1)
  assert.equal(restored.activity[0].date,start)
})
test('组卷页切到诊断模式时优先覆盖未取样知识点，同时保留原筛选条件',async()=>{
  const {candidates}=await import(root+'Practice.ets')
  const {s,a,b,qs}=lesson()
  a.priority=3
  b.priority=1
  qs[4].topics=[b.id]
  assert.deepEqual(candidates(s,selection('新题'),start,true).slice(0,2).map(q=>q.topics[0]),[a.id,b.id])
  const filter=selection('新题')
  filter.topic=b.id
  assert.deepEqual(candidates(s,filter,start,true).map(q=>q.key),[qs[4].key])
})

test('自评更正有可追溯的提交记录，重复更正不增加记录或独立证据',async()=>{
  const {recordRating}=await import(root+'Practice.ets')
  const {s,qs}=lesson()
  const r=createSession(s,[qs[4]],'简答','刷题',true,'',0,today(0))
  r.items[0].text='作答'
  assert.throws(()=>recordRating(s,r,0,'正确'))
  finish(s,r,today(0))
  recordRating(s,r,0,'部分正确',today(0))
  assert.equal(score(r).points,.5)
  recordRating(s,r,0,'正确',today(1))
  recordRating(s,r,0,'正确',today(2))
  assert.equal(score(r).points,1)
  assert.equal(evidence(s).get(qs[4].key).samples,0)
  const audit=s.activity.filter(a=>a.kind==='自评')
  assert.equal(audit.length,2)
  assert.equal(audit[1].date,plusDays(start,1))
  assert.ok(audit[1].detail.includes(r.id)&&audit[1].detail.includes(qs[4].key))
  assert.match(audit[1].detail,/部分正确 → 正确/)
})
test('到期卡片占用预算，失败卡片次日重新复习，休息日不推送',async()=>{
  const {newNote}=await import(root+'Types.ets')
  const {recordCard}=await import(root+'Library.ets')
  const {s,g,a}=lesson()
  for(let i=0;i<8;i++)s.notes.push({...newNote(a.id),card:true,due:start})
  const v=current(s)
  dayOverride(v.goal,start,5)
  v.goal.reserve=0
  dayOverride(v.goal,plusDays(start,1),0)
  const plan=draftPlan(s,v,start)
  activate(s,v,plan)
  assert.equal(daily(s,start).cardLimit,5)
  assert.equal(daily(s,start).planned,5)
  assert.ok(plan.tasks.every(t=>t.date!==start))
  const card=s.notes[0]
  recordCard(s,card.id,false,start)
  recordCard(s,card.id,true,start)
  assert.equal(card.due,plusDays(start,1))
  assert.equal(card.interval,0)
  assert.equal(daily(s,start).spent,1)
  assert.equal(daily(s,start).cardLimit,4)
  assert.equal(daily(s,plusDays(start,1)).cardLimit,0)
})
test('计划对比使用稳定编号区分更名与新增，期限和请假均可追溯',async()=>{
  const {changesSince}=await import(root+'PlanDiff.ets')
  const {s,a}=lesson()
  const v=current(s)
  const original=draftPlan(s,v,start)
  activate(s,v,original)
  const b=version(v.goal,v.topics)
  b.goal.deadline=plusDays(start,5)
  b.topics.find(t=>t.id===a.id).title='平均值'
  b.topics.push(newTopic('方差'))
  dayOverride(b.goal,start,0)
  const p=draftPlan(s,b,start)
  const diff=changesSince(s,original,p,b).join('\n')
  assert.match(diff,/知识点更名.*算术平均值.*平均值/)
  assert.match(diff,/新增「方差」/)
  assert.match(diff,/例外日期.*休息/)
  assert.match(diff,/截止日期/)
  activate(s,b,p)
  assert.equal(changesSince(s,original,p).join('\n'),diff)
  assert.equal(v.topics[1].title,'算术平均值')
})

test('新近的提示或错误不能激活旧的独立掌握证据，需重新独立完成和延迟复习',()=>{
  const {s,a,qs}=lesson()
  const mark=(row,d,assisted=false,wrong=false)=>{
    const r=createSession(s,[row],'检验','刷题',false,'',0,today(d))
    r.items[0].assisted=assisted
    r.items[0].picked=wrong?[0]:row.answer.map(x=>x.charCodeAt(0)-65)
    finish(s,r,today(d))
  }
  const state=d=>summarize(s,plusDays(start,d)).find(m=>m.topic===a.id)
  for (const q of qs.slice(0,2)){mark(q,0);mark(q,1)}
  assert.equal(state(1).label,'稳定掌握')
  mark(qs[0],2,true)
  assert.equal(state(2).right,4)
  assert.equal(state(2).variants,1)
  assert.equal(state(2).delayed,1)
  assert.equal(state(2).label,'待验证')
  mark(qs[0],3,false,true)
  assert.equal(state(3).label,'需巩固')
  mark(qs[0],4,true)
  assert.equal(state(4).variants,1)
  mark(qs[0],5)
  assert.equal(state(5).variants,2)
  assert.equal(state(5).delayed,1)
  mark(qs[0],6)
  mark(qs[1],6)
  assert.equal(state(6).label,'稳定掌握')
})

test('覆盖矩阵对多知识点计次，按来源去重，屏蔽题与未审核题均不能补缺口',async()=>{
  const {coverage}=await import(root+'Bank.ets')
  const {s,a,b,qs}=lesson()
  a.target=6
  b.target=3
  a.source='one'
  qs[0].topics.push(b.id)
  qs[1].topics.push(b.id)
  qs[1].level=2
  qs[2].level=3
  qs[0].citation='one'
  qs[1].citation='two'
  qs[3].verified=false
  s.excluded.push(qs[4].key)
  const [cb,ca]=coverage(s)
  assert.equal(cb.topic.id,b.id)
  assert.deepEqual([cb.ready,cb.gap,cb.pending,cb.sources],[2,1,0,2])
  assert.deepEqual([ca.ready,ca.gap,ca.pending,ca.sources],[3,3,2,2])
  assert.deepEqual(ca.byLevel,[1,1,1])
  assert.deepEqual(ca.byType,[1,1,1,0,0])
  s.papers[0].archived=true
  assert.deepEqual(coverage(s).map(row=>row.ready),[0,0])
})

test('日期刷新以本机下一次午夜为准，覆盖跨月、跨年、闰日和夏令时边界',()=>{
  for(const [yy,mm,dd] of [[2028,1,28],[2028,1,29],[2026,11,31],[2026,2,8],[2026,10,1]]){
    for(const h of [0,3,11,23]){
      const now=new Date(yy,mm,dd,h,59,59,997).getTime()
      const wait=untilNextDay(now)
      assert.ok(wait>0)
      assert.equal(now+wait,new Date(yy,mm,dd+1).getTime())
      assert.equal(dateKey(now),dateKey(now+wait-1))
      assert.equal(dateKey(now+wait),plusDays(dateKey(now),1))
    }
  }
})
