// Optional integration test against the actual ip-gateway HTTP handlers and a throwaway SQLite database.
import './ark-loader.mjs'
import {spawn} from 'node:child_process'
import {createHash,randomBytes} from 'node:crypto'
import {once} from 'node:events'
import {fileURLToPath} from 'node:url'
import {createInterface} from 'node:readline'
import assert from 'node:assert/strict'
const {bankServer,bankData,bankURL,HEALTH,IMAGE}=await import('../entry/src/main/ets/domain/BankServer.ets')
const {RemoteLibrary}=await import('../entry/src/main/ets/domain/RemoteLibrary.ets')
const {saveRemoteBank}=await import('../entry/src/main/ets/domain/RemoteBank.ets')
const {newGoal,newSpace,current}=await import('../entry/src/main/ets/domain/Types.ets')
const {available}=await import('../entry/src/main/ets/domain/Bank.ets')
const {placement}=await import('../entry/src/main/ets/domain/RemoteGoal.ets')
const {draftPaperIds,linkCounts}=await import('../entry/src/main/ets/domain/PaperPlanning.ets')
const {planPrompt,planningJob,acceptPlanDraft,openPlanDraft,planPaperMap}=await import('../entry/src/main/ets/domain/PlanningAI.ets')
const {activate,draftPlan,daily}=await import('../entry/src/main/ets/domain/Planner.ets')
const {attachPapers}=await import('../entry/src/main/ets/domain/GoalGuide.ets')
const {catalogTasks}=await import('../entry/src/main/ets/domain/CatalogPlan.ets')
const {selection}=await import('../entry/src/main/ets/domain/Practice.ets')
const {dailyPaper}=await import('../entry/src/main/ets/domain/StudyFlow.ets')
const {dateKey}=await import('../entry/src/main/ets/domain/Common.ets')
if(!process.argv[2]) throw Error('Usage: node tests/check-server.mjs path/to/tianan-server')
const child=spawn(process.env.PYTHON || (process.platform==='win32'?'python':'python3'),
  ['-B','-X','utf8',fileURLToPath(new URL('serve-bank.py',import.meta.url)),process.argv[2]],{stdio:['pipe','pipe','inherit']})
const lines=createInterface({input:child.stdout})
const done=once(child,'exit')
const trace=[]
const sha=bytes=>createHash('sha256').update(bytes).digest('hex')
try {
  const started=await Promise.race([once(lines,'line'),done.then(()=>{throw Error('Fixture did not start')})])
  const {port}=JSON.parse(started[0])
  assert.ok(Number.isInteger(port)&&port>0&&port<=65535)
  const config=bankServer('http://127.0.0.1:'+port,true)
  const client=new RemoteLibrary(config,{async request(server,path,token,body){
    assert.deepEqual(server,config)
    trace.push(path)
    const headers={'Content-Type':'application/json','X-Tianan-Images':'1'}
    if(token) headers.authorization='Bearer '+token
    const response=await fetch(bankURL(config,path,token),{method:path===HEALTH?'GET':'POST',
      headers,body:path===HEALTH?undefined:body,redirect:'error',signal:AbortSignal.timeout(10000)})
    if(path===IMAGE&&response.status===200) return response.arrayBuffer()
    return bankData(await response.text(),response.status)
  }})
  await client.check()
  const digest=sha(randomBytes(32))
  await client.signIn('learner',digest,true)
  const school=client.info.schools[0]
  assert.equal(school.name,'示例大学')
  await client.select(school.code,school.majors[0].code)
  const s=newSpace()
  assert.equal(client.courses.length,1)
  const course=client.courses[0]
  assert.equal(course.banks.length,2)
  const item=course.banks.find(b=>b.title==='百分数与比例')
  const preview=await client.open(s,course,item)
  assert.equal(preview.scan.accepted.length,5)
  assert.equal(preview.images.length,1)
  await client.confirm(preview)
  const pic=preview.images[0]
  assert.equal(sha(new Uint8Array(await client.image(preview,pic))),pic.sha256)
  const paper=saveRemoteBank(s,preview,[])
  assert.equal(paper.major,'数据科学')
  assert.equal(available(s).length,5)
  assert.deepEqual(available(s).map(q=>q.type),['single','multiple','judge','fill','short'])
  await client.logout()
  assert.equal(client.signedIn(),false)
  await client.signIn('learner',digest,false)
  const again=await client.open(s,client.courses[0],item)
  assert.equal(again.scan.repeated.length,5)
  assert.equal(again.images.length,0)
  assert.throws(()=>saveRemoteBank(s,again,[]),/没有新的题目/)
  const simple=await client.open(s,client.courses[0],client.courses[0].banks.find(b=>b.count===1))
  assert.equal(simple.images.length,0)
  await client.confirm(simple)
  saveRemoteBank(s,simple,[])
  const selected=client.courses[0]
  const progress=[]
  const goal=await client.previewGoal(newGoal(),[],selected.banks.map(b=>placement(selected,b)),n=>progress.push(n))
  assert.deepEqual(progress,[1,2])
  assert.equal(goal.count,6)
  assert.equal(goal.images,1)
  assert.equal(goal.space.title,'统计基础')
  assert.notEqual(goal.space.id,s.id)
  const verified=[]
  await client.confirmGoal(goal,n=>verified.push(n))
  assert.deepEqual(verified,[1,2])
  await client.logout()
  const prior=trace.length
  const local=goal.space,ids=draftPaperIds(local)
  const job=planningJob(local,'','',false,[],[],[],ids)
  const req=planPrompt(local,job)
  const text=req.messages[1].content
  assert.ok(!text.includes(pic.sha256)&&!text.includes(digest)&&!text.includes(item.code)&&!text.includes('learner'))
  assert.ok(!text.includes('示例大学')&&!text.includes('数据科学')&&!text.includes('answer')&&!text.includes('options'))
  const {bank}=JSON.parse(text)
  assert.equal(bank.questions.filter(q=>q.image).length,1)
  const grouped=[bank.questions.filter(q=>q.stem.includes('百分')),bank.questions.filter(q=>!q.stem.includes('百分'))]
  const topics=grouped.map((group,i)=>({title:['百分数','分数'][i],module:'比例',objective:'独立换算',minutes:8,
    priority:2,target:group.length,questionNos:group.map(q=>q.no),requires:i?['百分数']:[]}))
  acceptPlanDraft(local,job,JSON.stringify({topics}))
  const v=openPlanDraft(local,job),map=planPaperMap(local,job,v)
  assert.equal(current(local).topics.length,0)
  const plan=draftPlan(local,v,dateKey(),'远端选卷',linkCounts(map.links))
  activate(local,v,plan)
  attachPapers(local,map.links)
  assert.equal(dailyPaper(local,daily(local),dateKey(),selection()).length,6)
  assert.equal(new Set(catalogTasks(local).map(t=>t.paper)).size,2)
  assert.equal(trace.length,prior)

  assert.equal(available(s).length,6)
  assert.equal(new Set(trace).size,9)
  console.log('PASS  real Tianan server, 9 routes, 5 question types, verified image, re-login, offline deduplication, 2 papers -> proposal -> daily practice')
} finally {
  child.stdin.end('\n')
  lines.close()
  const [code]=await done
  assert.equal(code,0)
}
