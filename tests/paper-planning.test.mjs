import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'

const domain='../entry/src/main/ets/domain/'
const {newGoal,newSpace,newTopic,current,activePlan}=await import(domain+'Types.ets')
const {placement,pickRemote,startGoalImport,stageRemote,finishGoalImport,nameGoalImport}=await import(domain+'RemoteGoal.ets')
const {previewBank}=await import(domain+'RemoteBank.ets')
const {available,info,importPaper}=await import(domain+'Bank.ets')
const {planningJob,openPlanDraft,planPrompt,planSuggestions,jobPaperIds,paperRange,planPaperMap}=await import(domain+'PlanningAI.ets')
const {pendingRequests,acceptBatch,summary,recoverJobs}=await import(domain+'Jobs.ets')
const {planCandidates,draftPaperIds,localPaperMap,editPaperLink,paperLinkRows,retarget,linkCounts,paperBasis}=await import(domain+'PaperPlanning.ets')
const {attachPapers}=await import(domain+'GoalGuide.ets')
const {draftPlan,activate,daily,markLearned}=await import(domain+'Planner.ets')
const {selection,practiceProgress,createSession,choose,finish,evidence}=await import(domain+'Practice.ets')
const {dailyPaper}=await import(domain+'StudyFlow.ets')
const {catalogTasks}=await import(domain+'CatalogPlan.ets')
const {preparation}=await import(domain+'Preparation.ets')
const {parsePayload}=await import(domain+'Integrity.ets')
const {dateKey,plusDays}=await import(domain+'Common.ets')
const now=Date.now(), day=dateKey(now)
const reload=s=>parsePayload(JSON.stringify({space:s,files:[]})).space
const question=i=>({id:'private_'+i,stem:'例题 '+i+' 的计算结果？',type:'single',
  options:['选项敏感值','其他'],answer:['A'],analysis:'不应发送的解析'})
const course=(num=1,n=2)=>({name:'运算'+num,code:'C00000'+num,termCode:'X-TG11',termName:'大一上',major:'X',
  majorName:'专业私有',schoolName:'未授权院校',banks:[{code:'C00000'+num+'-P000001',id:'server_'+num,version:'revHidden',
    count:n,canPractice:true,title:'练习'+num}]})
const pick=c=>placement(c,c.banks[0])
function add(result,c,questions) {
  const b=c.banks[0]
  stageRemote(result,previewBank(result.space,c,b,{id:b.id,title:b.title,version:b.version,questions}))
}
function remote(n=3,goal=newGoal()) {
  const c=course(1,n)
  const result=startGoalImport(goal,[],pickRemote([c],[pick(c)]))
  add(result,c,Array.from({length:n},(_,i)=>question(i)))
  return finishGoalImport(result).space
}
function plan(s,ids=draftPaperIds(s),room=12000) {
  return planningJob(s,'','',false,[],[],[],ids,room)
}
const point=(title,questionNos,requires=[])=>({title,objective:'会独立完成计算',module:'基础',requires,minutes:8,
  priority:2,target:5,evidence:0,questionNos})
const raw=(...topics)=>JSON.stringify({topics,clarify:[],stages:['自己写出运算过程。']})
function answer(s,j,text,page=0) {
  if(!s.jobs.includes(j)) s.jobs.push(j)
  j.model='test-model'
  j.state=j.batches[page].state='运行中'
  acceptBatch(s,j,j.batches[page],text,j.model)
}
const readBank=request=>JSON.parse(request.messages[1].content).bank
function submit(s,j) {
  const v=openPlanDraft(s,j), map=planPaperMap(s,j,v)
  const p=draftPlan(s,v,day,'题库规划',linkCounts(map.links))
  p.stages=planSuggestions(j).stages
  activate(s,v,p)
  attachPapers(s,map.links)
  return p
}

test('远端多选按课程自动命名，保留用户时间和学期，跨卷去重并隔离答案冲突',()=>{
  const a=course(), b=course(2,3), shared={...a,termCode:'X-TG12',termName:'大一下'}
  const courses=[a,b,shared]
  assert.throws(()=>pickRemote(courses,[pick(a),pick(shared)]),/共享/)
  assert.throws(()=>pickRemote(courses,[]),/30/)
  assert.throws(()=>pickRemote(courses,['unknown']),/未开放/)
  const locked=course(3)
  locked.banks[0].canPractice=false
  assert.throws(()=>pickRemote([locked],[pick(locked)]),/未开放/)
  const g=newGoal()
  g.weekdays=73
  const r=startGoalImport(g,[],pickRemote(courses,[pick(shared),pick(b)]))
  add(r,shared,[question(0),question(1)])
  add(r,b,[question(0),{...question(1),answer:['B']},question(2)])
  finishGoalImport(r)
  assert.deepEqual([r.count,r.pending,r.repeated,r.conflicts,r.papers.length],[3,0,1,1,2])
  assert.equal(r.space.title,'运算1、运算2')
  assert.equal(g.title,'')
  assert.equal(current(r.space).goal.weekdays,73)
  assert.equal(r.space.papers.find(p=>p.chapter==='运算1').semester,'大一下')
  assert.throws(()=>nameGoalImport(r,''),/名称/)
  nameGoalImport(r,'我的计算训练')
  const saved=reload(r.space)
  assert.equal(current(saved).goal.title,'我的计算训练')
  assert.deepEqual(draftPaperIds(saved),r.papers)
  assert.ok(saved.papers.every(p=>p.remoteVersion==='revHidden'&&p.remoteCode))
  assert.equal(saved.jobs.length,0)
  assert.equal(current(saved).topics.length,0)
})

test('选卷严格限量，未核验 AI 题、已排除题、已归档卷和未选择的卷不随请求发送',()=>{
  const many=Array.from({length:5},(_,i)=>course(i+1,500))
  assert.throws(()=>pickRemote(many,many.map(pick)),/2000/)
  const r=startGoalImport(newGoal('我自己的主题'),[],[])
  add(r,course(1,3),[question(1),{...question(2),aiOrigin:'AI 原创'},question(3)])
  const s=finishGoalImport(r).space
  assert.equal(r.pending,1)
  assert.equal(s.title,'我自己的主题')
  s.excluded=[s.questions.at(-1).key]
  const other=importPaper(s,{title:'不相关的资料',desc:'',questions:[question(8)]},info())
  assert.equal(planCandidates(s).length,2)
  assert.equal(draftPaperIds(s).length,1)
  const j=plan(s), req=planPrompt(s,j), bank=readBank(req)
  assert.equal(bank.questions.length,1)
  assert.deepEqual(bank.questions[0],{no:1,paper:1,stem:question(1).stem,type:'single',image:false})
  assert.deepEqual(bank.papers,[{number:1,name:'练习1',course:'运算1'}])
  const body=JSON.stringify(req)
  for(const hidden of [other.name,s.questions[0].key,s.questions[0].id,'revHidden','server_1','private_','C000001-P000001',
    '不应发送的解析','未授权院校','专业私有','选项敏感值','例题 2','例题 3','例题 8','weeklyMinutes']) assert.ok(!body.includes(hidden),hidden)
  assert.deepEqual(jobPaperIds(j),r.papers)
  other.archived=true
  assert.throws(()=>plan(s,[other.id]),/归档/)
  assert.throws(()=>plan(s,[r.papers[0],r.papers[0]]),/重新选择/)
})

test('题号只接受完整且唯一的当前批次，拒绝伪造编号、重复、漏题、循环和外链',()=>{
  const s=remote(), j=plan(s), initial=j.draft
  for (const nums of [[1,2],[1,1,3],[1,2,4],[0,1,2],['1',2,3],[1.5,2,3],undefined]) {
    assert.throws(()=>answer(s,j,raw(point('应用',nums))),/题号|归类/)
    assert.equal(j.draft,initial)
    assert.equal(j.batches[0].accepted,0)
  }
  assert.throws(()=>answer(s,j,raw(point('应用',[1]),point('进阶',[1,2,3]))),/重复归类/)
  assert.throws(()=>answer(s,j,raw(point('应用',[1],['基础']),point('基础',[2,3],['应用']))),/循环/)
  assert.throws(()=>answer(s,j,raw(point('https://invalid.test',[1,2,3]))),/外链/)
  answer(s,j,raw({...point('应用',[1,2,3]),privateValue:'drop-me',id:'ignore-me'}))
  assert.ok(!j.draft.includes('drop-me')&&!j.draft.includes('ignore-me'))
  assert.equal(openPlanDraft(s,j).topics[0].target,3)
  s.excluded.push(s.questions[0].key)
  assert.throws(()=>openPlanDraft(s,j),/变化/)
  assert.equal(available(s).length,2)
  assert.equal(current(s).topics.length,0)
})

test('多批生成在中断恢复后仅发送剩余题目，同名归并，确认前不修改题库',()=>{
  let s=remote(113),j=plan(s)
  const requests=pendingRequests(s,j)
  assert.ok(requests.length>=3)
  const all=requests.flatMap(r=>readBank(r).questions.map(q=>q.no))
  assert.deepEqual(all,Array.from({length:113},(_,i)=>i+1))
  assert.match(paperRange(j,1),/第 1 至 48 题/)
  const first=readBank(requests[0]).questions.map(q=>q.no)
  answer(s,j,raw(point('基础',first)))
  assert.throws(()=>openPlanDraft(s,j),/剩余/)
  assert.equal(recoverJobs(s),true)
  assert.equal(preparation(s).resume,j.id)
  s=reload(s)
  j=s.jobs[0]
  const before=j.draft
  assert.deepEqual(pendingRequests(s,j),requests.slice(1))
  assert.throws(()=>answer(s,j,raw(point('下一组',[1])),1),/本批/)
  assert.equal(j.draft,before)
  for(let i=1;i<requests.length;i++) {
    const rows=readBank(requests[i]).questions.map(q=>q.no)
    answer(s,j,raw(point('基础',rows)),i)
  }
  assert.equal(summary(j).remaining,0)
  assert.deepEqual(planSuggestions(j).stages,['自己写出运算过程。'])
  assert.equal(openPlanDraft(s,j).topics[0].target,113)
  assert.ok(s.questions.every(q=>!q.topics.length))
  const p=submit(s,j)
  assert.ok(s.questions.every(q=>q.topics[0]===current(s).topics[0].id))
  assert.equal(p.tasks.reduce((n,t)=>n+t.count,0),113)
  assert.equal(p.tasks.every(t=>t.count<=10),true)
  assert.deepEqual(draftPaperIds(s),[])
  const stored=reload(s)
  assert.deepEqual(activePlan(stored).stages,['自己写出运算过程。'])
  assert.equal(preparation(stored).gap,0)
  assert.deepEqual(activePlan(stored).tasks,p.tasks)
})

test('重新关联或暂不分配一道题同步修正题量，保留人工调整过的目标',()=>{
  const s=remote(5),j=plan(s)
  answer(s,j,raw(point('基础',[1,3,5]),point('应用',[2,4],['基础'])))
  const v=openPlanDraft(s,j)
  const map=planPaperMap(s,j,v)
  const rows=paperLinkRows(s,map.keys,map.links)
  const [a,b]=v.topics
  assert.deepEqual(b.requires,[a.id])
  let next=editPaperLink(map.links,rows[0],b.id)
  assert.deepEqual(retarget(v.topics,map.links,next).map(t=>t.target),[2,3])
  next=editPaperLink(next,rows[4],'')
  b.target=10
  assert.deepEqual(retarget(v.topics,map.links,next).map(t=>t.target),[1,10])
  assert.equal(map.links[0].keys.length,3)
  assert.equal(paperLinkRows(s,map.keys,next).at(-1).topic,'')
  assert.equal(available(s)[0].topics.length,0)
  const p=draftPlan(s,v,day,'人工调整',linkCounts(next))
  activate(s,v,p)
  attachPapers(s,next)
  assert.equal(s.questions[0].topics[0],b.id)
  assert.equal(s.questions.at(-1).topics.length,0)
  assert.throws(()=>attachPapers(s,next),/更新/)
})

test('已有作答和已关联题仅作参考，原记录、归属和旧知识点不会被重写',()=>{
  const s=remote(4),old=newTopic('我的旧知识点')
  current(s).topics.push(old)
  const rows=available(s)
  rows[1].topics=[old.id]
  const r=createSession(s,[rows[0]],'历史答卷','刷题',false)
  choose(r,rows[0],r.items[0],0)
  finish(s,r)
  const history=structuredClone(s.sessions)
  const j=plan(s)
  answer(s,j,raw(point('新考点',[1,2,3,4])))
  assert.equal(planPaperMap(s,j,openPlanDraft(s,j)).keys.length,2)
  submit(s,j)
  assert.ok(current(s).topics.some(t=>t.id===old.id))
  assert.deepEqual(rows[0].topics,[])
  assert.deepEqual(rows[1].topics,[old.id])
  assert.deepEqual(s.sessions,history)
  assert.equal(reload(s).sessions[0].items[0].key,rows[0].key)
})

test('本机排期不生成 AI 任务，已关联试卷进入当日组卷、练习、错题和次日复习，重排不重复计数',()=>{
  const s=remote(16),ids=draftPaperIds(s)
  const {version:v,links}=localPaperMap(s,ids)
  const p=draftPlan(s,v,day,'按试卷规划',linkCounts(links))
  activate(s,v,p)
  attachPapers(s,links)
  assert.equal(s.jobs.length,0)
  const agenda=daily(s,day)
  const learn=agenda.tasks.find(t=>t.kind==='学习')
  assert.ok(learn)
  markLearned(s,learn,day)
  const a=daily(s,day)
  const task=a.tasks.find(t=>t.kind==='练习')
  assert.ok(task)
  assert.ok(catalogTasks(s,day).some(row=>row.task.id===task.id&&row.paper===ids[0]))
  const items=dailyPaper(s,a,day,selection()).slice(0,task.count)
  assert.equal(items.length,task.count)
  const r=createSession(s,items,'考点练习','刷题',false,task.id,0,now)
  for(const [i,q] of items.entries()) choose(r,q,r.items[i],i?0:1,now+1000)
  finish(s,r,now+60000)
  const loaded=reload(s)
  assert.equal(practiceProgress(loaded).byTopic.get(task.topic).size,items.length)
  assert.equal(evidence(loaded).get(items[0].key).wrong,true)
  assert.ok(daily(loaded,plusDays(day,1)).reviewLimit>=1)
  assert.ok(!daily(loaded,day).tasks.some(t=>t.id===task.id))
  const revised=draftPlan(loaded,current(loaded),day)
  assert.equal(revised.tasks.reduce((n,t)=>n+t.count,0),16-items.length)
})

test('长题干分批保留每题编号和题图标识，旧版本与篡改的范围不能发给模型',()=>{
  const s=remote(90)
  for(const q of s.questions) q.stem='长题干'.repeat(120)+q.stem
  const ids=draftPaperIds(s),j=plan(s,ids,3200)
  const batches=pendingRequests(s,j)
  assert.ok(batches.length>3)
  const rows=batches.flatMap(r=>readBank(r).questions)
  assert.ok(rows.every(q=>q.stem.endsWith('…')&&q.stem.length<=201))
  assert.equal(rows.length,90)
  const record=JSON.parse(j.draft)
  record.bank.ends[0]=0
  assert.throws(()=>pendingRequests(s,{...j,draft:JSON.stringify(record)}),/不完整/)
  assert.throws(()=>pendingRequests(s,{...j,batches:j.batches.slice(1)}),/结构/)
  const before=paperBasis(s,ids)
  s.papers[0].keys.reverse()
  assert.notDeepEqual(before.keys,paperBasis(s,ids).keys)
  assert.throws(()=>pendingRequests(s,j),/变化/)
})

test('本节例题可以引导短课，预读不计分，独立确认只向模型附加这道题的题干',async()=>{
  const {topicExamples,exampleStem}=await import(domain+'PaperStudy.ets')
  const {lessonRequest}=await import(domain+'Lesson.ets')
  const s=remote(4),j=plan(s)
  answer(s,j,raw(point('基础',[1,2]),point('应用',[3,4],['基础'])))
  submit(s,j)
  const t=current(s).topics[0]
  const examples=topicExamples(s,t.id)
  assert.deepEqual(examples.map(it=>it.number),[1,2])
  assert.ok(examples.every(it=>it.remote))
  const key=examples[1].row.key
  const data=exampleStem(s,t.id,key)
  const req=lessonRequest(t.title,t.objective,'','循序渐进',data)
  const wire=req.messages[1].content
  assert.equal(JSON.parse(wire)[4],question(1).stem)
  assert.ok(!wire.includes('不应发送的解析')&&!wire.includes(key)&&!wire.includes('选项敏感值'))
  assert.ok(!wire.includes(question(0).stem))
  assert.equal(JSON.parse(lessonRequest(t.title,t.objective,'','循序渐进').messages[1].content).length,4)
  assert.equal(s.sessions.length,0)
  assert.equal(s.activity.length,0)
  assert.throws(()=>exampleStem(s,current(s).topics[1].id,key),/变化/)
  s.excluded.push(key)
  assert.throws(()=>exampleStem(s,t.id,key),/变化/)
  assert.equal(topicExamples(s,t.id).length,1)
})

test('一次规划 2000 题，同一考点分为连续练习，每题恰好一个归属，日历不超当天预算',()=>{
  const c=[1,2,3,4].map(n=>course(n,500))
  const g=newGoal('综合计算')
  g.weekdays=g.weekends=100
  const review=startGoalImport(g,[],pickRemote(c,c.map(pick)))
  for(const [i,item] of c.entries()) add(review,item,Array.from({length:500},(_,j)=>question(500*i+j)))
  const s=finishGoalImport(review).space
  assert.equal(s.questions.length,2000)
  const job=plan(s)
  const requests=pendingRequests(s,job)
  assert.ok(requests.length<=60)
  for (const [i,req] of requests.entries()) answer(s,job,raw(point('口算',readBank(req).questions.map(q=>q.no))),i)
  const p=submit(s,job)
  const v=current(s)
  assert.deepEqual(v.topics.map(t=>t.target),[500,500,500,500])
  for (let i=1;i<4;i++) assert.deepEqual(v.topics[i].requires,[v.topics[i-1].id])
  assert.ok(s.questions.every(q=>q.topics.length===1))
  assert.equal(p.tasks.reduce((n,t)=>n+t.count,0),2000)
  const counts=new Map()
  for(const t of p.tasks) counts.set(t.date,(counts.get(t.date)||0)+t.minutes)
  assert.ok([...counts.values()].every(n=>n<=90))
  assert.equal(p.missing.length,0)
  assert.equal(preparation(s).gap,0)
  assert.equal(reload(s).questions.length,2000)
})

test('重新规划时，旧题只供参考，新卷加在已安排的同名知识点上，不凭空产生待补题量',()=>{
  const s=remote(4), prior=plan(s)
  answer(s,prior,raw(point('原有考点',[1,2,3,4])))
  submit(s,prior)
  const old=current(s).topics[0].id
  const paper=importPaper(s,{title:'第二套',desc:'',questions:[question(10),question(11)]},info())
  const next=plan(s,[s.papers[1].id,paper.id])
  answer(s,next,raw(point('只看旧卷',[1,2,3,4]),point('原有考点',[5,6])))
  const v=openPlanDraft(s,next)
  assert.equal(v.topics.find(t=>t.id===old).target,6)
  assert.equal(v.topics.find(t=>t.title==='只看旧卷').target,0)
  assert.equal(planPaperMap(s,next,v).keys.length,2)
  submit(s,next)
  assert.equal(preparation(s).gap,0)
  assert.ok(available(s).every(q=>q.topics[0]===old))
  assert.equal(s.plans.length,2)
})

test('模型上下文按每批实际内容预检，标题改变后旧任务必须重新预览',async()=>{
  const {inputEstimate}=await import(domain+'Protocol.ets')
  const s=remote(42)
  for (const q of s.questions) q.stem+='请展示中间计算步骤'.repeat(10)
  const j=plan(s,draftPaperIds(s),3500)
  const requests=pendingRequests(s,j)
  assert.ok(requests.every(r=>inputEstimate(r)<=3500))
  assert.throws(()=>plan(s,draftPaperIds(s),350),/上下文|批次/)
  s.papers[0].name='修改后的试卷'
  assert.throws(()=>pendingRequests(s,j),/名称或课程/)
})

test('按卷进度只统计可练的当前版本，跨考点只算一题，预读、背题与复练不虚增进度',async()=>{
  const {progressByPaper}=await import(domain+'PaperProgress.ets')
  const {candidates}=await import(domain+'Practice.ets')
  const s=remote(4), j=plan(s)
  answer(s,j,raw(point('阅读',[1,2]),point('理解',[3,4],['阅读'])))
  const p=submit(s,j)
  const [a,b,c]=available(s)
  a.topics.push(current(s).topics[1].id)
  const recite=createSession(s,[b],'背题','背题',false,'',0,now)
  finish(s,recite,now+20)
  let row=progressByPaper(s,day)[0]
  assert.deepEqual([row.total,row.linked,row.attempted,row.due,row.remote],[4,4,0,0,true])
  assert.equal(row.points[0].next.id,p.tasks[0].id)
  markLearned(s,p.tasks[0],day)
  const practise=(q,index,time)=>{
    const r=createSession(s,[q],'自测','刷题',false,'',0,time)
    choose(r,q,r.items[0],index,time+2)
    finish(s,r,time+4)
  }
  practise(a,1,now+100)
  row=progressByPaper(reload(s),day)[0]
  assert.deepEqual([row.linked,row.attempted,row.due],[4,1,1])
  assert.equal(row.points.reduce((n,x)=>n+x.attempted,0),2)
  assert.equal(row.points.find(x=>x.id===a.topics[0]).next.kind,'练习')
  const f=selection('到期',row.due)
  f.paper=row.paper.id
  assert.deepEqual(candidates(s,f,day).map(q=>q.key),[a.key])
  practise(a,0,now+200)
  row=progressByPaper(s,day)[0]
  assert.deepEqual([row.attempted,row.due],[1,0])
  assert.equal(progressByPaper(s,plusDays(day,1))[0].due,1)
  s.excluded.push(a.key)
  c.verified=false
  assert.deepEqual(progressByPaper(s,day).map(x=>[x.total,x.attempted,x.due]),[[2,0,0]])
  s.papers[0].archived=true
  assert.deepEqual(progressByPaper(s,day),[])
})

test('按卷区分跳题和实际作答，复习只取本卷当前到期题，不改变专项任务',async()=>{
  const {progressByPaper}=await import(domain+'PaperProgress.ets')
  const {candidates}=await import(domain+'Practice.ets')
  const a=course(), b=course(2)
  const r=startGoalImport(newGoal(),[],pickRemote([a,b],[pick(a),pick(b)]))
  add(r,a,[question(0),question(1)])
  add(r,b,[question(2),question(3)])
  const s=finishGoalImport(r).space, j=plan(s)
  answer(s,j,raw(point('考点',[1,2,3,4])))
  submit(s,j)
  const items=available(s)
  const run=createSession(s,items,'摸底','刷题',false,'',0,now)
  choose(run,items[0],run.items[0],0,now+2)
  finish(s,run,now+4)
  const rows=progressByPaper(reload(s),day)
  assert.deepEqual(rows.map(x=>[x.total,x.attempted,x.due]),[[2,1,1],[2,0,2]])
  for(const row of rows) {
    const f=selection('到期',row.due)
    f.paper=row.paper.id
    const qs=candidates(s,f,day)
    assert.equal(qs.length,row.due)
    assert.ok(qs.every(q=>q.paper===row.paper.id))
  }
  assert.equal(practiceProgress(s).byTask.size,0)
})

test('周月目标保留原定量，优先知识点显示部分排入和未排入，跳过项不冒充覆盖',async()=>{
  const {planWindow,periodGoal,priorityTargets}=await import(domain+'Schedule.ets')
  const s=remote(12), j=plan(s)
  answer(s,j,raw({...point('基础',[1,2,3,4,5,6,7,8,9,10]),priority:3},
    {...point('综合',[11,12],['基础']),priority:3}))
  const p=submit(s,j), topics=current(s).topics
  const [a,b]=topics
  const rows=priorityTargets(p,topics)
  assert.deepEqual(rows.map(r=>[r.topic.title,r.minutes,r.count]),[['基础',8,10],['综合',8,2]])
  const done=p.tasks[0].id
  const remaining=p.tasks.map(t=>t.kind==='练习'?{...t,count:t.count-1,minutes:t.minutes-2}:t)
  const w=planWindow(remaining,[done],'月历',day)
  assert.ok(w.count<planWindow(p.tasks,[],'月历',day).count)
  assert.equal(periodGoal(p,w,topics),periodGoal(p,planWindow(p.tasks,[],'月历',day),topics))
  assert.match(periodGoal(p,w,topics),/优先学习「基础/)
  const clipped={...p,tasks:p.tasks.slice(0,1),missing:[a.id,b.id]}
  const limited=priorityTargets(clipped,topics)
  assert.ok(limited.every(x=>x.missing))
  assert.equal(limited.find(t=>t.topic.id===b.id).first,'')
  assert.equal(limited.find(t=>t.topic.id===a.id).minutes,8)
  b.skipped=true
  assert.equal(priorityTargets(clipped,topics).length,1)
})

test('追加试卷后更正 AI 分类，新题从旧考点调到另一旧考点，两个配额随之调整',()=>{
  const s=remote(5), prior=plan(s)
  answer(s,prior,raw(point('第一课',[1,2]),point('第二课',[3,4,5])))
  submit(s,prior)
  const [a,b]=current(s).topics
  const paper=importPaper(s,{title:'补充',desc:'',questions:[question(9)]},info())
  const next=plan(s,[paper.id])
  answer(s,next,raw(point('第一课',[1])))
  const v=openPlanDraft(s,next)
  const map=planPaperMap(s,next,v)
  const [row]=paperLinkRows(s,map.keys,map.links)
  assert.equal(row.number,1)
  assert.equal(row.topic,a.id)
  const moved=editPaperLink(map.links,row,b.id)
  assert.deepEqual(v.topics.map(t=>t.target),[3,3])
  const corrected=retarget(v.topics,map.links,moved,s)
  assert.deepEqual(corrected.map(t=>t.target),[2,4])
  assert.deepEqual(retarget(corrected,moved,[],s).map(t=>t.target),[2,3])
  corrected[1].target=27
  assert.deepEqual(retarget(corrected,moved,[],s).map(t=>t.target),[2,27])
  assert.deepEqual(current(s).topics.map(t=>t.target),[2,3])
  assert.deepEqual(available(s,paper.id)[0].topics,[])
})

test('跨三批同一考点合并不丢教材和讲义的命中位置，复核只展示当初引用的片段',async()=>{
  const {analyzeSource,addSource}=await import(domain+'Library.ets')
  const {planningEvidence}=await import(domain+'PlanningAI.ets')
  const {jobReview,reviewContext}=await import(domain+'Collaboration.ets')
  const s=remote(112)
  for(let i=1;i<=4;i++){
    addSource(s,analyzeSource('不传标题'+i+'.md','md',String(i).repeat(64),300,['前缀'.repeat(10*i)+'选中 '+i]))
  }
  const [x,y,z,unused]=s.chunks
  const j=planningJob(s,'',x.id,false,[y.id,z.id,unused.id],[],[],draftPaperIds(s),12000,[20,40,60,80])
  const parts=pendingRequests(s,j)
  assert.equal(parts.length,3)
  assert.match(parts[0].messages[0].content,/extraEvidence/)
  const first=readBank(parts[0]).questions.map(q=>q.no)
  const before=j.draft
  for(const invalid of [[1,[1]],[0,[2]],[1,[2,2]],[1,[9]],[1,[0]],[1,['2']],[1,'2'],[1,null]]){
    assert.throws(()=>answer(s,j,raw({...point('基础',first),evidence:invalid[0],extraEvidence:invalid[1]})),/依据|引用/)
    assert.equal(j.draft,before)
  }
  for(let i=0;i<3;i++){
    const ids=readBank(parts[i]).questions.map(q=>q.no)
    answer(s,j,raw({...point('基础',ids),evidence:i===1?3:1,extraEvidence:i===0?[2]:[]}),i)
  }
  j.state='已完成'
  const version=openPlanDraft(s,j)
  const t=version.topics[0]
  assert.equal(t.source,x.id)
  assert.equal(t.sourceOffset,20)
  assert.deepEqual(t.extraSources,[y.id,z.id])
  assert.deepEqual(t.extraOffsets,[40,60])
  const currentBasis=planningEvidence(s,j)[0]
  assert.equal(currentBasis.excerpt,'选中 1')
  assert.deepEqual(currentBasis.additional,['选中 2','选中 3'])
  assert.equal(currentBasis.questionCount,112)
  assert.equal(currentBasis.samples.length,3)
  const context=reviewContext(jobReview(s,j),'p0')
  assert.match(context,/补充依据 2\n选中 3/)
  assert.doesNotMatch(context,/前缀|不传标题|选中 4|选项敏感值|不应发送的解析/)
  assert.equal(planPaperMap(s,j,version).links.reduce((n,link)=>n+link.keys.length,0),112)
})
