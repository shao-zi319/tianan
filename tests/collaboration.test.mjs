import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
const root='../entry/src/main/ets/domain/'
const {profile,validatedProfile}=await import(root+'Model.ets')
const {newGoal,SCHEMA,current}=await import(root+'Types.ets')
const {parseDirectory,PACKAGE_FORMAT}=await import(root+'Integrity.ets')
const {analyzeSource,addSource,archiveSource}=await import(root+'Library.ets')
const {pickRemote,startGoalImport,stageRemote,finishGoalImport,placement}=await import(root+'RemoteGoal.ets')
const {previewBank}=await import(root+'RemoteBank.ets')
const {activate,draftPlan}=await import(root+'Planner.ets')
const {studyQuery,linkCounts,draftPaperIds}=await import(root+'PaperPlanning.ets')
const {planPrompt,planningJob,openPlanDraft,planPaperMap,planningEvidence}=await import(root+'PlanningAI.ets')
const {exampleStem}=await import(root+'PaperStudy.ets')
const {attachPapers}=await import(root+'GoalGuide.ets')
const {pendingRequests,writingJob,connectWriting,acceptBatch}=await import(root+'Jobs.ets')
const {available,currentQuestions}=await import(root+'Bank.ets')
const {verifyEdition}=await import(root+'Preparation.ets')
const {lessonRequest,lessonForTopic,storeLesson,loadLesson,sampleLesson}=await import(root+'Lesson.ets')
const {dateKey}=await import(root+'Common.ets')
const a=await import(root+'Collaboration.ets')
const V=await import(root+'Embeddings.ets')
const request=data=>JSON.parse(data.messages.at(-1).content)
const checker=validatedProfile({...profile(),id:'checker',label:'review',endpoint:'https://example.org/v1',model:'second'})
const mark=(no,reason='需明确独立完成标准',revision='')=>({no,status:revision?'建议修订':'通过',reason,revision,answer:''})
const response=(...checks)=>JSON.stringify({checks})
const archive=s=>parseDirectory(JSON.stringify({format:PACKAGE_FORMAT,schema:SCHEMA,space:s,
  files:s.sources.map(src=>({digest:src.digest,size:src.size}))})).space
function remote(){
  const course={name:'统计基础',code:'C000001',termCode:'X-TG11',termName:'上学期',major:'EX',majorName:'数据科学',
    schoolName:'未授权学校',banks:[{code:'C000001-P000001',id:'server_UID',version:'hiddenRev',count:2,
      canPractice:true,title:'计数与占比'}]}
  const paper=course.banks[0]
  const imp=startGoalImport(newGoal(),[],pickRemote([course],[placement(course,paper)]))
  const questions=[1,2].map(i=>({id:'private'+i,stem:'把 '+(25*i)+'% 写成小数。',type:'single',
    answer:['A'],analysis:'私有解析',options:['秘密正确选项','干扰选项']}))
  stageRemote(imp,previewBank(imp.space,course,paper,{id:paper.id,title:paper.title,version:paper.version,questions}))
  const s=finishGoalImport(imp).space
  const text='未选中的句子'.repeat(100)+'把分数化为小数，分子除以分母。'
  addSource(s,analyzeSource('私密标题.md','md','1'.repeat(64),2048,[text]))
  const offset=text.indexOf('把分数')
  const job=planningJob(s,'',s.chunks[0].id,false,[],[],[],draftPaperIds(s),12000,[offset])
  job.model='planner'
  job.profile='p-user'
  s.jobs.push(job)
  return {s,job,offset}
}
function submit(s,job,body,model=job.model){
  const b=job.batches.find(v=>v.count>v.accepted)
  job.state=b.state='运行中'
  acceptBatch(s,job,b,JSON.stringify(body),model)
  if(job.batches.every(b=>b.accepted===b.count))job.state='已完成'
}
function planned(){
  const r=remote()
  const proposal={title:'分数与小数',module:'计数',objective:'理解换算',minutes:12,priority:2,
    target:3,requires:[],evidence:1,questionNos:[1,2]}
  submit(r.s,r.job,{topics:[proposal]})
  const scope=a.jobReview(r.s,r.job)
  const batch=a.reviewPreview(scope,checker,1).batches[0]
  return {...r,scope,batch}
}
function studying(){
  const r=planned(),{s,job}=r
  job.peer=a.gradeReview(r.scope,r.batch,response(mark(1,'缺少检验条件','独立完成两次换算')),checker)
  const version=a.revisedPlan(s,job,['p0'])
  const map=planPaperMap(s,job,version)
  const plan=draftPlan(s,version,dateKey(),'综合',linkCounts(map.links))
  activate(s,version,plan)
  attachPapers(s,map.links)
  const t=version.topics[0],q=available(s)[0]
  const unit={...sampleLesson(),origin:'模型草案 · teacher',title:t.title,goal:t.objective}
  const note=storeLesson(s,unit,t.id,t.source,q.key,t.sourceOffset)
  const draft={topic:t.id,citation:t.source,offset:t.sourceOffset,example:q.key,saved:note.id,unit:JSON.stringify(loadLesson(note))}
  return {...r,t,q,note,unit,draft}
}
function exercise(n=3){
  const r=studying(),{s,t,q,note}=r
  const job=writingJob('换算变式',[{topic:t.id,citation:t.source,count:n}],['single'],1,3)
  job.profile='writer'
  job.model='creator'
  connectWriting(s,job,q.key,note.id,t.sourceOffset)
  s.jobs.push(job)
  return {...r,writing:job}
}
const problems=(n,base=1)=>Array.from({length:n},(_,i)=>({type:'single',stem:'新题 '+(i+base)+'，哪项比例最大？',
  answer:['B'],options:['20%','30%','5%'],reference:'',analysis:'隐藏的出题解析'}))

test('题库自动提取四条以内查询，长段落从命中位置进入规划和复核，不含私有题库信息',()=>{
  const {s,job,offset,scope,batch}=planned()
  const query=studyQuery(s,draftPaperIds(s))
  assert.match(query,/25%/)
  assert.match(query,/50%/)
  const first=request(planPrompt(s,job))
  assert.equal(first.excerpt,s.chunks[0].text.slice(offset))
  assert.equal(first.bank.questions.length,2)
  const second=request(batch.data).items[0].plan
  assert.equal(second.questionCount,2)
  assert.deepEqual(second.samples,first.bank.questions.map(q=>q.stem))
  assert.equal(second.excerpt,first.excerpt)
  assert.equal(scope.kind,a.PLAN_PEER)
  assert.equal(a.isSelfReview(scope,checker),false)
  assert.equal(a.isSelfReview(scope,{...checker,model:job.model}),true)
  assert.equal(a.isSelfReview(scope,{...checker,id:job.profile}),true)
  assert.doesNotMatch(JSON.stringify([query,first,second]),/秘密正确|干扰选项|私有解析|未授权|未选中|私密标题|private|server_UID|hiddenRev|C000001/)
  assert.equal(archive(s).jobs[0].batches[0].offsets[0],offset)
  archiveSource(s,s.sources[0].id,true)
  assert.throws(()=>planningEvidence(s,job),/归档/)
  assert.throws(()=>planPrompt(s,job),/归档/)
})

test('复核模型只提建议，采用后只改草稿的目标，激活前不写题目归属',()=>{
  const {s,job,scope,batch}=planned()
  job.peer=a.gradeReview(scope,batch,response(mark(1,'补充可检验条件','能用两种方法完成换算')),checker)
  const before=JSON.stringify(s)
  const version=a.revisedPlan(s,job,['p0'])
  assert.equal(version.topics[0].objective,'能用两种方法完成换算')
  assert.equal(openPlanDraft(s,job).topics[0].objective,'理解换算')
  assert.equal(JSON.stringify(s),before)
  assert.equal(planPaperMap(s,job,version).links[0].keys.length,2)
  assert.throws(()=>a.revisedPlan(s,job,['p1']))
  assert.throws(()=>a.revisedPlan(s,job,['p0','p0']))
  assert.equal(archive(s).jobs[0].peer[0].reason,'补充可检验条件')
})

test('拒绝复核漏号、越权、无效状态、重复编号、注入建议和意外答案',()=>{
  const {scope,batch}=planned()
  for(const checks of [[],[mark(2)],[mark(1),mark(1)],[{...mark(1),status:'立即启用'}],
    [mark(1,'疑点','<script>bad</script>')],[{...mark(1),revision:'改写'}],[{...mark(1),answer:'A'}]]){
    assert.throws(()=>a.gradeReview(scope,batch,response(...checks),checker))
  }
  assert.throws(()=>a.reviewPreview(scope,{...checker,daily:0},1))
  assert.throws(()=>a.reviewPreview(scope,{...checker,embedding:true},1))
  assert.throws(()=>a.reviewPreview(scope,{...checker,context:1024},1))
  assert.throws(()=>a.reviewPreview(scope,{...checker,inputPrice:'500',outputPrice:'500',dayBudget:'0.01'},1))
})

test('激活后课堂可同时使用命中原文和例题，复核及重放保留来源，对已改版课堂拒绝沿用旧意见',()=>{
  const {s,t,q,draft,note,offset}=studying()
  assert.equal(t.sourceOffset,offset)
  assert.equal(note.key,q.key)
  const local=lessonForTopic(s,t.id)
  assert.equal(local.intro,s.chunks[0].text.slice(offset))
  const data=lessonRequest(t.title,t.objective,local.intro,'例题带练',exampleStem(s,t.id,q.key))
  assert.equal(request(data)[4],q.stem)
  const scope=a.lessonReview(s,draft), batch=a.reviewPreview(scope,checker,1).batches[0]
  const sent=request(batch.data).items[0].lesson
  assert.equal(sent.stem,q.stem)
  assert.equal(sent.excerpt,local.intro)
  assert.doesNotMatch(JSON.stringify(sent),/私密标题|秘密正确|私有解析|未选中/)
  note.peer=a.gradeReview(scope,batch,response(mark(1,'需补条件','整体不能为零。')),checker,'teacher')
  assert.ok(note.peer[0].same)
  const restored=archive(s)
  assert.equal(restored.notes[0].peer[0].revision,'整体不能为零。')
  assert.equal(restored.notes[0].sourceOffset,offset)
  note.title+='更新'
  assert.throws(()=>a.lessonReview(s,draft),/课堂/)
})

test('出题结合课堂、另选例题和教材，变式未核验不可练，复核隐藏答案，本机比较后由人通过',()=>{
  const {s,t,q,note,writing,offset}=exercise()
  const info=request(pendingRequests(s,writing)[0])
  assert.equal(info.example,q.stem)
  assert.match(info.lesson,/独立完成两次换算/)
  assert.equal(info.excerpt,s.chunks[0].text.slice(offset))
  assert.doesNotMatch(JSON.stringify(info),/秘密正确|私有解析|未选中/)
  submit(s,writing,{questions:problems(3)})
  assert.equal(available(s).length,2)
  assert.equal(writing.batches[0].outputs.length,3)
  const rows=currentQuestions(s,writing.paper)
  assert.ok(rows.every(v=>v.origin==='AI 变式'&&v.example===q.key&&v.sourceOffset===offset&&!v.verified))
  const scope=a.jobReview(s,writing)
  const batch=a.reviewPreview(scope,checker,1).batches[0]
  assert.doesNotMatch(batch.data.messages[1].content,/隐藏的出题解析|answer|reference|私密标题|未选中|private/)
  const checks=['B','A','B'].map((answer,i)=>({...mark(i+1),answer})).reverse()
  writing.peer=a.gradeReview(scope,batch,response(...checks),checker)
  assert.equal(a.questionReview(s,rows[1].key).status,'答案分歧')
  assert.equal(a.questionReview(s,rows[0].key).status,'答案一致')
  assert.equal(available(s).length,2)
  const old=rows[0].key
  verifyEdition(s,old,true)
  const accepted=available(s,writing.paper)[0]
  assert.equal(accepted.sourceOffset,offset)
  assert.equal(accepted.example,q.key)
  assert.equal(a.questionReview(s,accepted.key),undefined)
  assert.equal(accepted.topics[0],t.id)
  assert.equal(archive(s).jobs.at(-1).peer.length,3)
  assert.equal(a.jobReview(s,writing).items.length,2)
  assert.equal(note.key,q.key)
})

test('出题和复核可按授权额度分批继续，重复、越界或错配选项不污染已有记录',()=>{
  const {s,writing}=exercise(6)
  submit(s,writing,{questions:problems(3)})
  submit(s,writing,{questions:problems(3,4)})
  const scope=a.jobReview(s,writing)
  const preview=a.reviewPreview(scope,{...checker,daily:1},4)
  assert.equal(preview.count,5)
  assert.equal(preview.remaining,1)
  const b=preview.batches[0]
  const checks=b.items.map(row=>({...mark(row.input.no),answer:'B'}))
  for(const bad of [{...checks[0],answer:'AA'},{...checks[0],answer:'D'},{...checks[0],answer:''},checks[2]]){
    assert.throws(()=>a.gradeReview(scope,b,response(bad,...checks.slice(1)),checker))
  }
  writing.peer=a.gradeReview(scope,b,response(...checks),checker)
  const reloaded=archive(s)
  const next=a.jobReview(reloaded,reloaded.jobs.at(-1))
  const leftover=a.reviewPreview(next,checker,1)
  assert.equal(leftover.count,1)
  const last=leftover.batches[0]
  assert.equal(last.items[0].input.no,6)
  const row=a.gradeReview(next,last,response({...mark(6),answer:'C'}),checker)
  assert.equal(a.mergeReview(a.mergeReview(writing.peer,row),row).length,6)
  assert.equal(a.reviewPreview(next,checker,1,true).count,5)
})

test('旧例题、改动课堂和伪造的引用位置不能触发隐式重发或导入',()=>{
  const {s,q,note,writing}=exercise()
  note.changed++
  assert.throws(()=>pendingRequests(s,writing),/课堂/)
  note.changed--
  s.excluded.push(q.key)
  assert.throws(()=>pendingRequests(s,writing),/例题/)
  s.excluded=[]
  const copy=structuredClone(s)
  copy.jobs[0].batches[0].offsets=[32000]
  assert.throws(()=>archive(copy))
  copy.jobs[0].batches[0].offsets=[1]
  copy.jobs[0].peer[0].extra='unexpected'
  assert.throws(()=>archive(copy))
})

test('长题干全文降级能匹配局部短语，检索优先正文并从段中定位',()=>{
  const {s}=remote()
  const c=s.chunks[0]
  s.chunks.push({...c,id:'head',text:'# 分数小数换算',section:'分数小数换算'})
  const q=new V.VectorSearch(s,'','统计基础 0.25 能否写成分数？把分数化为小数与百分数',[1,0])
  q.add('head',c.source,0,V.packVector([1,0]))
  q.add(c.id,c.source,0,V.packVector([1,0]))
  assert.equal(q.results()[0].chunk.id,c.id)
  const hits=new V.VectorSearch(s,'','统计基础 0.25 能否写成分数？把分数化为小数与百分数').results()
  assert.ok(hits.some(h=>h.chunk.id===c.id&&h.offset>0))
})

test('启用后旧规划复核只能回顾，已核验题意见不再用于其他版本',()=>{
  const {s,job}=studying()
  assert.throws(()=>a.jobReview(s,job),/版本/)
  assert.throws(()=>a.revisedPlan(s,job,['p0']),/版本/)
  assert.equal(a.archivedReviews(job,[])[0].revision,'独立完成两次换算')
  assert.equal(a.archivedReviews(job,['p0']).length,0)
  assert.deepEqual(a.archivedReviews({...job,peer:undefined},[]),[])
})

test('同一知识点的教材和讲义各有定位，调换、拆合、再出题与备份往返均不串段',async()=>{
  const {sourceDraft}=await import(root+'Preparation.ets')
  const {topicOffset}=await import(root+'SourcePositions.ets')
  const {dividePoint,combinePoints,editSource}=await import(root+'TopicEdit.ets')
  const {s,t,offset}=studying()
  const a=t.source
  const text='预备内容。'.repeat(137)+'七分之一是循环小数。'
  const src=analyzeSource('第二课.md','md','2'.repeat(64),2048,[text])
  addSource(s,src)
  const b=src.chunks[0].id, start=text.indexOf('七分')
  assert.throws(()=>sourceDraft(s,t.id,b,true,999999))
  const version=sourceDraft(s,t.id,b,false,start)
  const updated=version.topics[0]
  assert.equal(topicOffset(t,b),0)
  assert.equal(topicOffset(updated,a),offset)
  assert.equal(topicOffset(updated,b),start)
  editSource(updated,b)
  assert.equal(updated.sourceOffset,start)
  assert.deepEqual(updated.extraOffsets,[offset])
  const split=dividePoint([updated],updated.id,'化循环小数',4)
  assert.equal(topicOffset(split[1],a),offset)
  editSource(split[1],b,true)
  assert.equal(split[1].sourceOffset,offset)
  const merged=combinePoints(split,split[1].id,updated.id)
  assert.equal(topicOffset(merged[0],b),start)
  assert.equal(topicOffset(merged[0],a),offset)
  activate(s,version,draftPlan(s,version,dateKey()))
  const copy=archive(s)
  const resumed=current(copy).topics[0]
  assert.deepEqual(resumed.extraOffsets,[offset])
  assert.equal(topicOffset(resumed,b),start)
  assert.equal(lessonForTopic(copy,t.id,undefined,b).intro,'七分之一是循环小数。')
  const j=writingJob('主辅引用',[{topic:t.id,citation:a,count:1}],['single'],1,1)
  connectWriting(copy,j,'','')
  assert.equal(request(pendingRequests(copy,j)[0]).excerpt,s.chunks[0].text.slice(offset))
  connectWriting(copy,j,'','',0)
  assert.match(request(pendingRequests(copy,j)[0]).excerpt,/未选中/)
  resumed.extraOffsets=[Infinity]
  assert.throws(()=>archive(copy))
  resumed.extraOffsets=[]
  assert.throws(()=>archive(copy))
})

test('课堂自测卡、笔记助手、错题回顾与导师都保留原文位置，归档后禁止重发',async()=>{
  const {s,t,unit,offset,q,note}=studying()
  const {lessonCard}=await import(root+'Lesson.ets')
  const {noteRequest,generatedNote}=await import(root+'NoteTools.ets')
  const {reviewSteps,reviewCard}=await import(root+'ErrorReview.ets')
  const {tutorRequest,appendReply,exportChat}=await import(root+'Tutor.ets')
  const card=lessonCard(s,unit,t.id,t.source,offset)
  const path=reviewSteps(s,q)
  assert.ok(path.variant)
  assert.equal(path.offset,offset)
  const pending=reviewCard(q,path)
  assert.equal(pending.sourceOffset,offset)
  const copy=generatedNote(card,'摘要',JSON.stringify({title:'换算',body:'一次除法'}))
  assert.equal(copy.sourceOffset,offset)
  for(const n of [note,card,copy,pending]) {
    assert.equal(request(noteRequest(s,n,'摘要')).excerpt,s.chunks[0].text.slice(offset))
  }
  const ask = {thread:'sample', topic:t.id, citation:t.source, sourceOffset:offset,
    key:'',session:'',prompt:'怎么计算？',answer:'',mode:'依据资料',history:false}
  assert.equal(request(tutorRequest(s,ask)).excerpt,s.chunks[0].text.slice(offset))
  appendReply(s,ask,'用分子除以分母。','tutor')
  assert.equal(archive(s).chats[0].sourceOffset,offset)
  assert.match(exportChat(s,ask.thread),new RegExp('第 '+(offset+1)+' 字'))
  assert.equal(archive(s).notes.find(row=>row.id===card.id).sourceOffset,offset)
  archiveSource(s,s.chunks[0].source,true)
  assert.throws(()=>noteRequest(s,copy,'摘要'),/归档/)
  assert.throws(()=>tutorRequest(s,ask),/归档/)
})

test('优先按所选试卷和目标推荐教材里的命中位置，不自动带入请求或已归档资料',async()=>{
  const {s}=remote()
  const {recommendedEvidence}=await import(root+'PlanningGuide.ets')
  const text='无关内容'.repeat(180)+'把 25% 写成小数。先把 25 除以一百。'
  const src=analyzeSource('教材.md','md','3'.repeat(64),2048,[text])
  addSource(s,src)
  const before=JSON.stringify(s)
  const rows=recommendedEvidence(s,draftPaperIds(s))
  assert.equal(rows[0].id,src.chunks[0].id)
  assert.equal(rows[0].reason,'试卷与目标匹配')
  assert.ok(rows[0].offset>0)
  assert.equal(JSON.stringify(s),before)
  archiveSource(s,src.source.id,true)
  assert.ok(!recommendedEvidence(s,draftPaperIds(s)).some(r=>r.id===rows[0].id))
})

test('会话摘要按阅读轮次截取，无关空间和资料不会附送，可追溯到原始段落且更改后须再次预览',async()=>{
  const {summaryRange,rangeSizes,summaryNote}=await import(root+'ConversationSummary.ets')
  const {appendReply}=await import(root+'Tutor.ets')
  const {saveNote}=await import(root+'Library.ets')
  const {s,t,offset}=studying()
  const input={thread:'t1',mode:'分步讲解',session:'',topic:t.id,key:'',citation:t.source,sourceOffset:offset,answer:'',prompt:'乘法'}
  appendReply(s,input,'未选中的回答。','m1')
  appendReply(s,{...input,thread:'t2'},'与其他人的对话。','m1')
  appendReply(s,{...input,prompt:'怎么简化？'},'先约分。','m1')
  const final=appendReply(s,{...input,citation:'',sourceOffset:0},'回忆'.repeat(902),'m2')
  appendReply(s,input,'另一段问答。','m2')
  assert.deepEqual(rangeSizes(1),[1])
  assert.deepEqual(rangeSizes(10),[1,3,6,10])
  assert.deepEqual(rangeSizes(999),[1,3,6,12,24])
  const range=summaryRange(s,'t1',final.id,2)
  assert.equal(range.clipped,1)
  assert.deepEqual(request(range.data).turns.map(r=>r.no),[2,3])
  assert.doesNotMatch(JSON.stringify(request(range.data)),/未选中|与其他人|另一段|隐私|私密|未授权|分数化为小数|t1|source_|citation/)
  const raw=JSON.stringify({title:'约分',points:[{text:'先化为最简分数。',turns:[2,3]}]})
  const size=s.notes.length
  const n=summaryNote(s,'t1',final.id,range,raw,'summary-model')
  assert.equal(s.notes.length,size)
  assert.equal(n.sourceOffset,offset)
  assert.deepEqual(n.trace,[{turn:2,citation:t.source,offset}])
  assert.match(n.body,/第 3 轮 · 未附资料/)
  assert.match(n.body,/summary-model/)
  n.body+='已人工调整'
  saveNote(s,n)
  s.chats=[]
  assert.deepEqual(archive(s).notes.find(row=>row.id===n.id).trace,n.trace)
  assert.throws(()=>summaryNote(s,'t1',final.id,range,raw,'summary-model'),/变化/)
  n.trace[0].citation='unknown'
  assert.throws(()=>archive(s))
})

test('摘要禁止遗漏来源、引用范围外轮次、重复编号、非法标签及过期正文',async()=>{
  const {summaryRange,summaryNote}=await import(root+'ConversationSummary.ets')
  const {appendReply}=await import(root+'Tutor.ets')
  const {s,t}=studying()
  const input={thread:'sample',mode:'分步讲解',session:'',topic:t.id,key:'',citation:'',answer:'',prompt:'分数'}
  const turn=appendReply(s,input,'分母不可为零。','teacher')
  const range=summaryRange(s,'sample',turn.id,1)
  const build=(turns,text='分母非零')=>summaryNote(s,'sample',turn.id,range,JSON.stringify({title:'分母',points:[{text,turns}]}),'assistant')
  for(const bad of [undefined,null,{},[],[0],[1,1],['1'],[1,2]])assert.throws(()=>build(bad))
  assert.throws(()=>build([1],'<script>bad</script>'))
  assert.throws(()=>summaryRange(s,'sample',turn.id,25))
  assert.ok(!build([1]).trace)
  s.chats[0].answer='已经调整。'
  assert.throws(()=>build([1]),/变化/)
})

test('整批已审后可从第六项接着重审，先前意见与原题序不变，失效的起点不可发送',()=>{
  const {s,writing}=exercise(6)
  submit(s,writing,{questions:problems(3)})
  submit(s,writing,{questions:problems(3,4)})
  const scope=a.jobReview(s,writing)
  const results=a.reviewPreview(scope,checker,2).batches.flatMap(b=>a.gradeReview(scope,b,
    response(...b.items.map(row=>({...mark(row.input.no),answer:'B'}))),checker))
  writing.peer=results
  const loaded=a.jobReview(s,writing)
  const id=loaded.items[5].key
  const retry=a.reviewPreview(loaded,checker,1,true,id)
  assert.equal(retry.start,id)
  assert.equal(retry.remaining,0)
  assert.equal(retry.count,1)
  assert.deepEqual(request(retry.batches[0].data).items.map(i=>i.no),[6])
  assert.throws(()=>a.reviewPreview(loaded,checker,1,true,'deleted'),/起点/)
  assert.throws(()=>a.reviewPreview(loaded,checker,1,false,id),/起点/)
  const newMarks=a.gradeReview(loaded,retry.batches[0],response({...mark(6),answer:'A'}),checker)
  const merged=a.mergeReview(results,newMarks)
  assert.deepEqual(merged.slice(0,5),results.slice(0,5))
  assert.equal(merged[5].status,'答案分歧')
  assert.equal(results[5].status,'答案一致')
})

test('讲解修订保留原模型和当前修订人，两者再参与均标自查，保存重开后不误认新模型',()=>{
  const {s,t,unit,draft}=studying()
  unit.origin=a.revisedOrigin(a.revisedOrigin(unit.origin,'old-editor'),'new-editor')
  assert.equal(unit.origin,'模型草案 · teacher · 讲解修订 new-editor')
  unit.intro='讲解修订稿'
  const revised=storeLesson(s,unit,t.id,t.source,draft.example,draft.offset)
  const restored=archive(s)
  const revisedDraft={...draft,unit:JSON.stringify(loadLesson(revised)),saved:revised.id}
  const scope=a.lessonReview(restored,revisedDraft)
  for(const name of ['teacher','new-editor'])assert.equal(a.isSelfReview(scope,{...checker,model:name}),true)
  assert.equal(a.isSelfReview(scope,{...checker,model:'old-editor'}),false)
  assert.equal(a.gradeReview(scope,a.reviewPreview(scope,checker,1).batches[0],
    response(mark(1)),checker,'new-editor')[0].same,true)
})

test('估算单批上限与实际课堂、长文偏移、例题相同，小上下文主动减题且不截掉授权内容',async()=>{
  const {s,t,q,note,offset}=studying()
  const {fitBatch}=await import(root+'BankQueue.ets')
  const {inputEstimate,requestBody}=await import(root+'Protocol.ets')
  const job=writingJob('缩短批次',[{topic:t.id,count:1,citation:t.source}],['multiple'],1,1)
  connectWriting(s,job,q.key,note.id,offset)
  const probe=pendingRequests(s,job)[0]
  const tiny={...checker,context:inputEstimate(probe)+600+2*950+40,limit:5000}
  assert.equal(fitBatch(s,tiny,t.id,3,t.source,[],q.key,note.id,offset),1)
  assert.equal(fitBatch(s,tiny,t.id,3,t.source,[]),2)
  assert.equal(fitBatch(s,tiny,t.id,3,t.source,[],q.key,note.id,0),1)
  assert.match(request(probe).excerpt,/分母/)
  assert.doesNotMatch(request(probe).excerpt,/未选中/)
  assert.doesNotThrow(()=>requestBody(tiny,probe))
  assert.throws(()=>fitBatch(s,tiny,t.id,3,t.source,[],q.key,'gone',offset),/课堂/)
})

test('相似题只提示，不合并条件不同的变式，排除、无关题和同题旧版本不参与',async()=>{
  const {similarExercise}=await import(root+'SimilarStems.ets')
  const {q}=studying()
  const target={...q,id:'new',key:'fresh',stem:'图书馆共有 848 本图书，科普读物有 212 本，科普读物占四分之一。'}
  const changed={...q,id:'alt',key:'alt1',stem:'图书馆共有 804 本图书，科普读物有 201 本，科普读物占四分之一。'}
  const copy={...target,key:'old'}
  const pool=[q,copy,changed,target]
  assert.equal(similarExercise(target,pool,[]),changed)
  assert.equal(similarExercise(target,pool,[changed.key]),undefined)
  assert.equal(similarExercise(target,[{...changed,stem:target.stem.replace('图书馆','图书馆里')}],[]).id,'alt')
  assert.equal(similarExercise({...target,stem:'甲与乙'},[{...changed,stem:'甲与乙'}],[]),undefined)
  assert.equal(pool.length,4)
})

const R=await import(root+'RevisionAdvice.ets')
const practice=await import(root+'Practice.ets')
function answerOnce(s,q,i,assisted=false,mode='刷题'){
  const r=practice.createSession(s,[q],'个人练习标题',mode,true,'',0,Date.now(),assisted)
  practice.choose(r,q,r.items[0],i)
  practice.finish(s,r)
  return r
}
test('背题不产生诊断，辅助正确只催独立验证，诊断请求不含题目、答案、资料、日期或内部标识',()=>{
  const {s,t,q}=studying()
  assert.equal(R.revisionTopics(s).length,0)
  answerOnce(s,q,0,true,'背题')
  assert.equal(R.revisionTopics(s).length,0)
  answerOnce(s,q,0,true)
  const focus=R.revisionTopics(s)[0]
  const advice=R.revisionAdvice(s,focus,dateKey())
  assert.match(advice.reason,/还没有独立/)
  assert.equal(advice.style,'基础回忆')
  const data=request(R.revisionRequest(focus))
  assert.equal(data.totals.independent,0)
  assert.equal(data.totals.assisted,1)
  assert.equal(data.topic,t.title)
  assert.deepEqual(Object.keys(data).sort(),['actions','reasons','task','topic','totals'])
  for(const key of [s.id,q.key,q.stem,t.id,dateKey(),'个人练习标题','私有解析','未选中的句子']) assert.equal(JSON.stringify(data).includes(key),false)
})

test('复习建议从仍错的现行题出发，只带入四种训练方式，题库和作答变化后旧建议不可生效',async()=>{
  const {s,t,q,writing}=exercise()
  answerOnce(s,q,1)
  const focus=R.revisionTopics(s)[0]
  assert.equal(focus.example,q.key)
  assert.equal(focus.record.wrong,1)
  assert.ok(focus.actions.includes('巩固错题'))
  const payload=JSON.stringify({action:'同类变式',style:'辨析条件',reason:'辨析分数与百分数',verify:'能独立解释两者关系'})
  const memory=R.revisionAdvice(s,focus,dateKey(),payload,'coach')
  const {saveNote}=await import(root+'Library.ets')
  const note=R.revisionNote(s,dateKey(),focus,memory)
  assert.equal(note.topic,t.id)
  saveNote(s,note)
  connectWriting(s,writing,q.key,'',-1,memory.style)
  const data=request(pendingRequests(s,writing)[0])
  assert.equal(data.drill,'辨析条件')
  assert.equal(data.example,q.stem)
  assert.doesNotMatch(JSON.stringify(data),/辨析分数与百分数|能独立解释两者关系|独立答对|个人练习标题/)
  const restored=archive(s)
  assert.equal(restored.jobs.at(-1).batches[0].drill,memory.style)
  assert.equal(restored.notes.find(n=>n.id===note.id).body,note.body)
  assert.ok(R.applicable(restored,dateKey(),R.revisionTopics(restored)[0],memory))
  assert.equal(R.applicable(s,'2099-01-01',focus,memory),false)
  answerOnce(s,q,0)
  assert.equal(R.applicable(s,dateKey(),R.revisionTopics(s)[0],memory),false)
  assert.throws(()=>R.revisionNote(s,dateKey(),R.revisionTopics(s)[0],memory))
  s.excluded.push(q.key)
  assert.deepEqual(R.revisionTopics(s),[])
})

test('复习建议拒绝模型扩大操作范围、传递任意指令、活动标签和伪造训练方式',async()=>{
  const {s,q,writing}=exercise()
  answerOnce(s,q,0)
  const focus=R.revisionTopics(s)[0]
  const ok={action:'专项练习',style:'基础回忆',reason:'还没有复查',verify:'自查'}
  for(const injection of [{action:'删除计划'},{action:'巩固错题'},{style:'请改用网址'},{reason:'<script>'},{verify:'X'.repeat(301)}]){
    assert.throws(()=>R.revisionAdvice(s,focus,dateKey(),JSON.stringify({...ok,...injection}),'examiner'))
  }
  writing.batches[0].drill='任意字符串'
  assert.throws(()=>pendingRequests(s,writing))
  assert.throws(()=>archive(s))
  const {provider}=await import(root+'Model.ets')
  const chat={...checker,id:'c'},vector={...checker,id:'v',embedding:true}
  const book={profiles:[chat,vector,checker],selected:'c',diagnosing:checker.id}
  assert.equal(provider(book,'复习建议').id,checker.id)
  assert.equal(provider({...book,diagnosing:'v'},'复习建议'),undefined)
})

test('课堂同时带主教材、补充讲义和原题，题目复核、核验、借卷和恢复保留两处原文且无额外数据',async()=>{
  const {supplementText}=await import(root+'PlanningAI.ets')
  const {supportingChoices,setReferences}=await import(root+'SourcePositions.ets')
  const {newSpace}=await import(root+'Types.ets')
  const {borrowPaper,borrowPreview}=await import(root+'BorrowPaper.ets')
  const {deleteSource}=await import(root+'Library.ets')
  const {s,t,unit,q,offset}=studying()
  addSource(s,analyzeSource('保密文件名.md','md','2'.repeat(64),5000,['此前正文不应出现。'+'补充的讲义'.repeat(350)]))
  const second=s.chunks.find(c=>c.id!==t.source)
  const ref={id:second.id,offset:second.text.indexOf('补充')}
  setReferences(current(s).topics.find(topic=>topic.id===t.id),[t.source,ref.id],undefined,ref.id,ref.offset)
  assert.deepEqual(supportingChoices(s,t.id,t.source),[ref])
  const text=supplementText(s,t.source,ref)
  assert.equal(text.length,1600)
  const lesson=request(lessonRequest(t.title,t.objective,'主教材','例题带练',q.stem,text))
  assert.deepEqual(lesson.slice(4),[q.stem,text])
  assert.deepEqual(request(lessonRequest(t.title,t.objective,'主教材','','',text)).slice(4),['',text])
  const note=storeLesson(s,unit,t.id,t.source,q.key,offset,ref)
  const draft={unit:JSON.stringify(loadLesson(note)),topic:t.id,example:q.key,saved:note.id,citation:t.source,offset,support:ref}
  const course=a.lessonReview(s,draft)
  const peerData=request(a.reviewPreview(course,checker,1).batches[0].data)
  assert.equal(peerData.items[0].lesson.supplement,text.slice(0,600))
  assert.match(a.reviewContext(course,'lesson'),/补充的讲义/)
  assert.throws(()=>a.lessonReview(s,{...draft,support:undefined}),/更新/)
  const job=writingJob('双资料变式',[{topic:t.id,count:1,citation:t.source}],['single'],1,1)
  job.profile='writer';job.model='creator';s.jobs.push(job)
  connectWriting(s,job,q.key,note.id,offset,'',ref)
  const data=request(pendingRequests(s,job)[0])
  assert.equal(data.supplement,text)
  assert.equal(data.excerpt,s.chunks.find(c=>c.id===t.source).text.slice(offset))
  assert.doesNotMatch(JSON.stringify(data),/此前正文|保密文件名|未选中|私有解析/)
  submit(s,job,{questions:problems(1)})
  const pending=currentQuestions(s,job.paper)[0]
  const review=a.jobReview(s,job)
  const blind=request(a.reviewPreview(review,checker,1).batches[0].data).items[0].question
  assert.equal(blind.supplement,text.slice(0,600))
  assert.equal(blind.answer,undefined)
  assert.match(a.reviewContext(review,pending.key),/补充依据/)
  assert.doesNotMatch(a.reviewContext(review,pending.key),/隐藏的出题解析/)
  verifyEdition(s,pending.key,true)
  const restored=archive(s)
  const item=available(restored,job.paper)[0]
  assert.deepEqual(item.support,ref)
  assert.equal(item.sourceOffset,offset)
  assert.deepEqual(restored.notes.find(n=>n.id===note.id).support,ref)
  assert.throws(()=>deleteSource(restored,second.source))
  for(const withSources of [false,true]){
    const into=newSpace()
    assert.equal(borrowPreview(restored,into,job.paper).originals.length,2)
    const borrowed=borrowPaper(restored,into,job.paper,[],withSources)
    const copied=currentQuestions(into,borrowed.id)[0]
    assert.equal(!!copied.support,withSources)
    assert.equal(!!copied.citation,withSources)
    assert.equal(copied.example,undefined)
    if(withSources){
      assert.notEqual(copied.support.id,ref.id)
      assert.equal(supplementText(into,copied.citation,copied.support),text)
      assert.equal(copied.verified,false)
    }
    archive(into)
  }
  archiveSource(s,second.source,true)
  assert.deepEqual(supportingChoices(s,t.id,t.source),[])
  assert.throws(()=>a.lessonReview(s,draft),/归档/)
  assert.throws(()=>supplementText(s,t.source,ref),/归档/)
})

test('不允许同段冒充补充依据、伪造位置、无主引用或跨空间补充依据',async()=>{
  const {s,t,unit}=studying()
  const {supplementText}=await import(root+'PlanningAI.ets')
  assert.equal(supplementText(s,t.source,undefined),'')
  assert.throws(()=>supplementText(s,t.source,{id:t.source,offset:0}),/不同/)
  assert.throws(()=>supplementText(s,'',{id:t.source,offset:0}))
  assert.throws(()=>storeLesson(s,unit,t.id,t.source,'',0,{id:'unknown',offset:1}))
  for(const ref of [{id:'unknown',offset:0},{id:t.source,offset:0},{id:'wrong',offset:-1},{id:'anything'},null]){
    s.notes[0].support=ref
    assert.throws(()=>archive(s))
  }
})
