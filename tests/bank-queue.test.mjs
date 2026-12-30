import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
const root = new URL('../entry/src/main/ets/', import.meta.url)
const domain = part => import(new URL('domain/' + part + '.ets', root))
const { newTopic, newSpace, current } = await domain('Types')
const { bankQueue, buildEstimate, batchWindow, queueLabel } = await domain('BankQueue')
const { pendingRequests, acceptBatch, recoverJobs, writingJob, summary, interruptJob } = await domain('Jobs')
const { profile, modelBook, cost } = await domain('Model')
const { inputEstimate } = await domain('Protocol')
const { parsePayload } = await domain('Integrity')
const { available, coverage } = await domain('Bank')

function topic(title, target) {
  return {...newTopic(title), target}
}
function model(daily = 20) {
  return {...profile(), label:'演示', model:'合成', daily}
}
function job(s, p = model(), attach = false, size = 3, reasons = false) {
  const plan = bankQueue(s)
  return buildEstimate(s, p, plan, current(s).topics.map(t=>t.id), '专题练习',
    ['single'], 1, size, attach, reasons)
}
const single = stem => ({stem,type:'single',options:['选项一','选项二'],answer:['A'],analysis:'完整说明'})
const reply = (...questions) => JSON.stringify({questions})
const content = data => JSON.parse(data.messages[1].content)
function accept(s, j, i, ...questions) {
  if (!s.jobs.includes(j)) s.jobs.push(j)
  j.state = j.batches[i].state = '运行中'
  acceptBatch(s, j, j.batches[i], reply(...questions), '模拟')
}
test('补题按未完成的最近日程与优先级排序，跳过暂不学习项，暂停时不沿用私人日程',()=>{
  const a=topic('后续',4), b=topic('今天',2), c=topic('暂缓',6), d=topic('专题',3)
  a.priority=3; c.skipped=true; d.priority=1
  const s=newSpace(undefined,[a,d,b,c])
  s.planId='p';s.state='学习中'
  s.plans=[{id:'p',tasks:[
    {id:'finished',topic:a.id,date:'2026-11-12'},
    {id:'recent',topic:b.id,date:'2026-11-13'},
    {id:'later',topic:a.id,date:'2026-12-01'}
  ]}]
  s.activity=[{task:'finished'}]
  const q=bankQueue(s)
  assert.equal(q.count,9)
  assert.deepEqual(q.rows.map(r=>r.projected.topic.id),[b.id,a.id,d.id])
  assert.match(queueLabel(q.rows[0],'2026-11-13'),/今天/)
  assert.equal(job(s).job.batches[0].topic,b.id)
  s.state='已暂停'
  assert.equal(job(s).job.batches[0].topic,a.id)
})
test('分项最低量分别扣除待审和未完批次，排除、取消、归档后释放，待审永远不算可练',()=>{
  const a=topic('种类',3)
  a.minima=Array(15).fill(0); a.minima[7]=2
  const s=newSpace(undefined,[a])
  const j=writingJob('草稿',[{topic:a.id,count:3,citation:''}],['single'],1)
  accept(s,j,0,single('第一项'),single('第二项'))
  assert.equal(available(s).length,0)
  assert.equal(coverage(s)[0].gap,3)
  assert.equal(bankQueue(s).count,2)
  const newWork=job(s)
  assert.deepEqual(newWork.job.batches[0].types,['judge','judge'])
  assert.equal(newWork.job.batches[0].level,2)
  s.jobs.push(newWork.job)
  const reserved=bankQueue(s)
  assert.equal(reserved.reviewing,2)
  assert.equal(reserved.reserved,3)
  assert.equal(reserved.count,0)
  assert.throws(()=>job(s),/未完成任务/)
  interruptJob(newWork.job,'取消',true)
  interruptJob(j,'取消',true)
  s.excluded=s.questions.map(q=>q.key)
  assert.equal(bankQueue(s).count,3)
  s.excluded=[];s.papers[0].archived=true
  assert.equal(bankQueue(s).count,3)
})
test('超过六十题保留完整估算，当前任务只接收六十题，预算与输出上限缩小可确认批次',()=>{
  const s=newSpace(undefined,[topic('第一单元',62),topic('第二单元',5)])
  const p={...model(2),limit:2550,inputPrice:'1',outputPrice:'4'}
  const totals=job(s,p,false,5)
  assert.deepEqual([totals.count,totals.calls,totals.size],[67,34,2])
  assert.equal(summary(totals.job).total,60)
  assert.ok(totals.input>0 && totals.output>0)
  const first=batchWindow(s,totals.job,p)
  assert.equal(first.count,4)
  assert.match(first.reason,/请求数/)
  p.daily=20
  assert.equal(batchWindow(s,totals.job,p,2).count,4)
  const singleCost=cost(p,inputEstimate(first.requests[0]),first.requests[0].tokens)
  p.dayBudget=String(singleCost*1.1)
  const byCost=batchWindow(s,totals.job,p)
  assert.equal(byCost.count,2)
  assert.match(byCost.reason,/金额/)
  p.dayBudget=String(singleCost/2)
  assert.throws(()=>batchWindow(s,totals.job,p),/金额/)
  s.jobs.push(totals.job)
  assert.equal(job(s,p).count,7)
})
test('资料按知识点显式附带，不附归档和其他章节，错因仅发内置标签',()=>{
  const a=topic('统计',3), b=topic('代数',2)
  a.source='gone';a.extraSources=['linked']
  const s=newSpace(undefined,[a,b])
  s.sources=[{id:'s1',archived:true},{id:'s2',archived:false}]
  s.chunks=[{id:'gone',source:'s1',text:'旧稿'},{id:'linked',source:'s2',text:'可见内容'},{id:'other',source:'s2',text:'私有内容'}]
  const old=writingJob('手工复核',[{topic:a.id,count:1,citation:''}],['single'],1)
  accept(s,old,0,single('旧题内容'))
  s.questions[0].verified=true
  const answered={key:s.questions[0].key,verdict:'wrong',reason:'计算有误',text:'私人回答'}
  s.sessions=[{finished:1,mode:'刷题',items:[answered,{...answered,reason:'私有备注'}]}]
  const plain=JSON.stringify(pendingRequests(s,job(s).job))
  assert.doesNotMatch(plain,/可见内容|计算有误|errors|旧题内容/)
  const attached=job(s,model(),true,3,true)
  assert.equal(attached.sources,1)
  const requests=pendingRequests(s,attached.job)
  assert.equal(content(requests[0]).excerpt,'可见内容')
  assert.deepEqual(content(requests[0]).errors,['计算有误'])
  assert.equal(content(requests[1]).excerpt,'')
  assert.equal(content(requests[1]).errors,undefined)
  assert.doesNotMatch(JSON.stringify(requests),/旧稿|私有内容|旧题内容|私人回答|私有备注/)
})
test('异常退出后已接收条目保留，只补坏题，其他来源补齐缺口后不可按旧数量重发',()=>{
  const s=newSpace(undefined,[topic('集合',3)])
  const j=job(s).job
  accept(s,j,0,single('第一项'),single('第一项'))
  j.batches[0].state='运行中'
  const restored=parsePayload(JSON.stringify({space:s,files:[]})).space
  assert.ok(recoverJobs(restored))
  const paused=restored.jobs[0]
  assert.equal(batchWindow(restored,paused,model()).count,2)
  assert.equal(bankQueue(restored).count,0)
  const added=writingJob('补充',[{topic:current(restored).topics[0].id,count:1,citation:''}],['single'],1)
  accept(restored,added,0,single('新来源'))
  assert.throws(()=>batchWindow(restored,paused,model()),/缺口补题/)
  interruptJob(paused,'取消',true)
  assert.equal(bankQueue(restored).count,1)
})

// Run the actual service using a synthetic provider and a copy-on-commit store.
async function controller(){
  const path=new URL('services/JobRunner.ets',root)
  const source=readFileSync(path,'utf8').replace(/^import [^;]+? from '([^']+)';/gm,(line,spec)=>{
    if(spec==='./ModelRunner') return 'const runModel=(ws,msg,pause,work)=>work(ws.client); const ask=(ws,client,id,kind,data)=>ws.ask(data);'
    if(spec.startsWith('./'))return ''
    return line.replace(spec,new URL(spec+'.ets',path).href)
  })
  return import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source)).toString('base64'))
}
const {runJob,validateRun}=await controller()
function workspace(s){
  return {space:s,models:modelBook(),working:'',router:{page:'AI 出题'},client:{ensureActive(){}},
    sent:[],go(page){this.router.page=page;this.working=''},toast(message){this.feedback=message},
    commit(work){const next=structuredClone(this.space);work(next);this.space=next;return true},
    ask(data){
      const body=content(data)
      this.sent.push(body)
      const rows=body.types.map((kind,i)=>single(body.topic+'-'+body.batch+'-'+i))
      return {text:reply(...rows),model:'本地测试'}
    }}
}
test('额度变化不能扩大用户同意的范围，第一批提交后暂停，恢复不会重发旧批次',async()=>{
  const s=newSpace(undefined,[topic('甲',2),topic('乙',3)])
  const ws=workspace(s),p=model(1),j=job(s,p).job
  const approved=validateRun(ws,j,p).requests
  assert.equal(approved.length,1)
  p.daily=5
  await runJob(ws,j,p,approved)
  const paused=ws.space.jobs[0]
  assert.equal(paused.state,'已暂停')
  assert.equal(ws.sent.length,1)
  assert.equal(summary(paused).received,2)
  const next=validateRun(ws,paused,p)
  assert.equal(next.count,3)
  await runJob(ws,paused,p,next.requests)
  assert.equal(ws.space.jobs[0].state,'已完成')
  assert.deepEqual(ws.sent.map(r=>r.topic),['甲','乙'])
  assert.equal(ws.space.questions.length,5)
  assert.equal(available(ws.space).length,0)
})
test('预览后资料变化、暂停开关及日限额均不能绕过用户确认发出请求',async()=>{
  const s=newSpace(undefined,[topic('统计',3)])
  const ws=workspace(s),p=model(),j=job(s,p).job
  const preview=validateRun(ws,j,p)
  current(s).topics[0].objective='不同的试题范围'
  await assert.rejects(()=>runJob(ws,j,p,preview.requests),/重新预览/)
  ws.models.paused=true
  assert.throws(()=>validateRun(ws,j,p),/暂停/)
  ws.models.paused=false
  p.daily=0
  assert.throws(()=>validateRun(ws,j,p),/请求数/)
  assert.equal(ws.sent.length,0)
  assert.equal(ws.space.jobs.length,0)
})

async function editorController(){
  const path=new URL('ui/AIJobs.ets',root)
  const raw=readFileSync(path,'utf8')
  const source=raw.slice(0,raw.indexOf('@Builder')).replace('export struct ','export class ')
    .replace(/^import [^;]+? from '([^']+)';/gm,(line,spec)=>{
      if(!/^\.\.\/(model|domain)\//.test(spec))return ''
      return line.replace(spec,new URL(spec+'.ets',path).href)
    }).replace(/@(ObjectLink|State|Component|Prop)\b/g,'')+'}'
  return import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source)).toString('base64'))
}
const {AIJobs}=await editorController()

function editor(s,detail,form){
  const ws=workspace(s),p=model()
  ws.router={page:'AI 出题',id:'',detail,form}
  ws.jump=()=>{}
  ws.models.profiles=[p]; ws.models.selected=p.id
  const view=Object.assign(new AIJobs(),{ws})
  view.aboutToAppear()
  return view
}
test('按计划补题自动选点，自定义单选、题型与引用从设置返回后保留，返回只退一步',()=>{
  const a=topic('甲',3),b=topic('乙',2)
  const s=newSpace(undefined,[a,b])
  const view=editor(s,'coverage')
  assert.deepEqual(view.selected,[a.id,b.id])
  assert.equal(view.expected(),5)
  assert.equal(view.ws.hasEdits(),false)
  view.moveBank('选点')
  assert.equal(view.ws.backHandler(),true)
  assert.equal(view.writingStep,'范围')
  view.selectMode('指定题量')
  view.choose([b.id])
  view.countText='4';view.kinds=['judge'];view.level='进阶';view.batchSize='2 题'
  view.moveBank('偏好')
  view.citation='ref'
  const next=editor(s,'coverage',view.ws.captureForm())
  assert.equal(next.writingStep,'偏好')
  assert.equal(next.ws.hasEdits(),true)
  const j=next.prepareWriting()
  assert.equal(j.batches.length,2)
  assert.ok(j.batches.every(b=>b.topic===current(s).topics[1].id&&b.citation==='ref'&&b.level===2&&b.types.join()==='judge,judge'))
  next.moveBank('批次')
  assert.equal(next.ws.backHandler(),true)
  assert.equal(next.writingStep,'偏好')
  assert.equal(next.ws.backHandler(),true)
  assert.equal(next.writingStep,'范围')
})
test('分项缺口已由待审题预留时重新进入定向补题，不会默认重复申请三题',()=>{
  const a=topic('甲',1)
  a.minima=Array(15).fill(0);a.minima[0]=1
  const s=newSpace(undefined,[a])
  const first=editor(s,'cell-0')
  assert.equal(first.countText,'1')
  const j=first.prepareWriting()
  accept(s,j,0,single('待审一'))
  const next=editor(s,'cell-0')
  assert.equal(next.targetMode,'按缺口补题')
  assert.equal(next.expected(),0)
  assert.throws(()=>next.prepareWriting(),/核验/)
})
