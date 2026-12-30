import './ark-loader.mjs'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const root = new URL('../entry/src/main/ets/', import.meta.url)
const api = file => import(new URL('domain/' + file + '.ets', root))
const { newSpace, newTopic, newGoal, current, activePlan } = await api('Types')
const { bankQueue, todayBuild, weakTypes, focusFor, requiredDrills, buildEstimate, batchWindow } = await api('BankQueue')
const { available, decodePaper, info, importPaper } = await api('Bank')
const { createSession, finish } = await api('Practice')
const { activate, draftPlan, dayOverride } = await api('Planner')
const { profile, modelBook } = await api('Model')
const { acceptBatch, pendingRequests } = await api('Jobs')
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')
const day = '2029-05-18'
const time = new Date(2029,4,18,10).getTime()
const connection = () => ({...profile(),label:'测试',model:'合成',daily:20})
function fixture() {
  const g = {...newGoal('统计'),weekdays:40,weekends:40,reserve:0}
  const a = {...newTopic('平均数'),target:8,minutes:10}
  const b = {...newTopic('极差'),target:4,minutes:10}
  a.minima = Array(15).fill(0)
  a.minima[1] = 3
  a.minima[6] = 2
  const s = newSpace(g,[a,b])
  const p = draftPlan(s,current(s),day)
  p.created = time
  activate(s,current(s),p)
  // Deterministic split independent of planner scoring refinements.
  activePlan(s).tasks = [
    {id:'first',topic:a.id,title:a.title,kind:'练习',date:day,minutes:4,count:2,locked:false},
    {id:'later',topic:a.id,title:a.title,kind:'练习',date:'2029-05-19',minutes:12,count:6,locked:false},
    {id:'far',topic:b.id,title:b.title,kind:'练习',date:'2029-05-20',minutes:8,count:4,locked:false}
  ]
  return {s, a, b, p}
}
function make(s, plan, m=connection()) {
  return buildEstimate(s,m,plan,plan.rows.map(r=>r.projected.topic.id),'本机练习',['judge'],1,3,false)
}
test('今日推荐只补实际排入时间的练习，截断跨格最低量时估算批次与生成范围一致',()=>{
  const {s,a} = fixture()
  const plan = bankQueue(s)
  const before = JSON.stringify(plan)
  const today = todayBuild(s,plan,day)
  assert.equal(today.count,2)
  assert.equal(today.rows.length,1)
  assert.deepEqual(requiredDrills(today,[a.id]),[{kind:'single',level:2,count:2}])
  const est = make(s,today)
  assert.equal(est.calls,1)
  assert.equal(est.job.batches.length,1)
  assert.deepEqual(est.job.batches[0].types,['single','single'])
  assert.equal(est.job.batches[0].level,2)
  assert.equal(batchWindow(s,est.job,connection()).count,2)
  assert.equal(JSON.stringify(plan),before)
  assert.equal(plan.count,12)
  dayOverride(current(s).goal,day,0)
  assert.equal(todayBuild(s,plan,day).count,0)
  s.state='已暂停'
  assert.equal(todayBuild(s,plan,'2029-05-20').count,0)
})
test('今日任务先抵扣可练题、待审题和未完批次，取消后只恢复尚缺的题',()=>{
  const {s,a} = fixture()
  importPaper(s,decodePaper(sample),info(a.id))
  const imported = available(s)
  for (const q of imported.slice(1)) q.topics=[]
  let today = todayBuild(s,bankQueue(s),day)
  assert.equal(today.count,1)
  const job = make(s,today).job
  s.jobs.unshift(job)
  job.state='已暂停'
  assert.equal(todayBuild(s,bankQueue(s),day).count,0)
  job.state='已取消'
  assert.equal(todayBuild(s,bankQueue(s),day).count,1)
  job.state=job.batches[0].state='运行中'
  acceptBatch(s,job,job.batches[0],JSON.stringify({questions:[{type:'single',stem:'甲和乙的平均数怎么求？',
    options:['相加除以二','直接相乘'],answer:['A'],analysis:'两个数的和除以二。'}]}),'合成')
  assert.equal(job.batches[0].accepted,1)
  assert.equal(todayBuild(s,bankQueue(s),day).count,0)
  assert.equal(available(s).length,5)
})
test('活动错题建议以本机题型和难度为限，不自动外发错因、答案、手写或正文',()=>{
  const {s,a,b}=fixture()
  importPaper(s,decodePaper(sample),info(a.id))
  const q = available(s)[0]
  q.level=3
  const r=createSession(s,[q],'私有标题','刷题',false,'',0,time)
  r.items[0].picked=[q.answer[0]==='A'?'B':'A']
  finish(s,r,time+2000)
  r.items[0].reason='概念不清'
  const index=weakTypes(s)
  const tip=focusFor(index,[a.id,a.id])
  assert.deepEqual(tip,{kind:q.type,level:3,count:1})
  assert.equal(focusFor(index,[b.id]),undefined)
  const job=make(s,bankQueue(s)).job
  const text=JSON.stringify(pendingRequests(s,job))
  assert.ok(!text.includes('概念不清') && !text.includes('私有标题') && !text.includes(q.stem))
  s.excluded.push(q.key)
  assert.equal(weakTypes(s).size,0)
})
test('显式首批预览只授权第一批，预算不足时仍服从较小配额',()=>{
  const {s}=fixture(),m=connection()
  const job=make(s,bankQueue(s),m).job
  const full=batchWindow(s,job,m)
  const one=batchWindow(s,job,m,1)
  assert.ok(full.count>one.count)
  assert.equal(one.requests.length,1)
  assert.equal(one.count,job.batches[0].types.length)
  m.daily=1
  assert.equal(batchWindow(s,job,m,full.requests.length).requests.length,1)
})
async function controller(name) {
  const path=new URL('ui/'+name+'.ets',root)
  const raw=readFileSync(path,'utf8')
  const source=raw.slice(0,raw.indexOf('@Builder')).replace('export struct ','export class ')
    .replace(/^import [^;]+? from '([^']+)';/gm,(line,spec)=>{
      if(!/^\.\.\/(model|domain)\//.test(spec))return ''
      return line.replace(spec,new URL(spec+'.ets',path).href)
    }).replace(/@(ObjectLink|State|Component|Prop)\b/g,'')+'}'
  return import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source)).toString('base64'))
}
const {AIJobs}=await controller('AIJobs')
const {QuestionEditor}=await controller('QuestionEditor')
test('引导预选今日范围，调整到全部缺口和模型设置返回后保持；换范围撤销资料授权',()=>{
  const {s,a}=fixture()
  const p=connection()
  const ws={space:s,models:{...modelBook(),profiles:[p],selected:p.id},today:day,
    router:{page:'AI 出题',id:'',detail:'coverage'},jump(){}}
  function open() { const v=Object.assign(new AIJobs(),{ws});v.aboutToAppear();return v }
  const first=open()
  assert.equal(first.todayOnly,true)
  assert.deepEqual(first.selected,[a.id])
  assert.equal(first.expected(),2)
  assert.equal(first.prescribed(),2)
  assert.equal(first.hasFlexible(),false)
  first.linkedSources=true;first.useReasons=true
  first.range(false)
  assert.ok(!first.linkedSources && !first.useReasons)
  first.moveBank('偏好')
  ws.router.form=ws.captureForm()
  const again=open()
  assert.equal(again.writingStep,'偏好')
  assert.equal(again.todayOnly,false)
  assert.equal(again.expected(),12)
  assert.equal(again.hasFlexible(),true)
})
test('分段编辑选项后删除仍保持选项答案对应，手动补题自动带入课名',()=>{
  const {s,a}=fixture()
  const ws={space:s,hasPlan:()=>true,router:{page:'新建题目',id:'',detail:a.id},jump(){}}
  const v=Object.assign(new QuestionEditor(),{ws})
  v.aboutToAppear()
  assert.ok(v.name.includes(a.title))
  v.q.options=['一','二','三'];v.q.answer=['C'];v.optionIndex=2
  v.deleteOption(0)
  assert.deepEqual(v.q.answer,['B'])
  assert.equal(v.q.options[1],'三')
  v.showPreview()
  assert.equal(v.preview,true)
  assert.equal(ws.backHandler(),true)
  assert.equal(v.preview,false)
})
