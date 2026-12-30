import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const root=new URL('../entry/src/main/ets/',import.meta.url)
const load=name=>import(new URL('domain/'+name+'.ets',root))
const { newGoal,newSpace,newTopic,current,ROUTINES }=await load('Types')
const { studyYears,withStudyYear,goalChecks,scopeAlerts }=await load('GoalGuide')
const { answerOptions,recommendedEvidence,referenceAlert,planInstruction,materialTitle }=await load('PlanningGuide')
const { addSource,analyzeSource }=await load('Library')
const { planPrompt,planningJob,acceptPlanDraft }=await load('PlanningAI')
const add=(s,name,body)=>{
  const a=analyzeSource(name,'md',String(s.sources.length).repeat(64),5,[body])
  addSource(s,a)
  return a
}

test('考试年份由用户选择，不从截止日期推断，校验年份及不同种类代码',()=>{
  const g=newGoal('专业课准备')
  g.type='升学';g.deadline='2030-10-01'
  assert.deepEqual(studyYears('2027版 2027 学校代码 120281'),['2027'])
  assert.match(goalChecks(g).join(' '),/哪一年的考试/)
  g.target=withStudyYear(g,'2028')
  assert.match(goalChecks(g).join(' '),/学校/)
  g.target+=' 学校代码 10001 专业代码 083500'
  assert.equal(withStudyYear(g,'2029'),'2029 年 学校代码 10001 专业代码 083500')
  assert.throws(()=>withStudyYear(g,'其他'))
  assert.deepEqual(scopeAlerts(g,'院校代码 10001 专业代码 083500'),[])
  assert.equal(scopeAlerts(g,'2027 年 院校代码 10002 专业代码 083501').length,3)
  assert.equal(g.verified,'')
  g.type='课程学习'
  assert.deepEqual(scopeAlerts(g,'2027 年'),[])
})

test('推荐片段只取当前空间有效内容，知识点引用优先，按章节与原文去重，不自动发送',()=>{
  const t=newTopic('极差')
  const s=newSpace(newGoal('如何计算极差'),[t])
  const a=add(s,'旧资料.md','# 极差\n归档文字')
  a.source.archived=true
  const b=add(s,'自用讲义.md','# 定义\n极差的定义\n\n极差的例子\n\n# 练习\n极差小测')
  const c=add(s,'其他.md','# 一道题\n温度变化')
  add(s,'重复资料.md','# 一道题\n温度变化')
  t.source=c.chunks[0].id
  const state=JSON.stringify(s)
  const suggestions=recommendedEvidence(s)
  assert.equal(JSON.stringify(s),state)
  assert.equal(suggestions[0].id,t.source)
  assert.equal(suggestions[0].reason,'已关联知识点')
  assert.ok(suggestions.length>1 && suggestions.length<=3)
  assert.equal(suggestions.some(h=>h.id===a.chunks[0].id),false)
  assert.equal(suggestions.filter(h=>b.chunks.slice(0,2).some(x=>x.id===h.id)).length,1)
  const job=planningJob(s,'','')
  const request=JSON.parse(planPrompt(s,job).messages[1].content)
  assert.equal(request.excerpt,'')
  assert.equal(request.excerpts,undefined)
  assert.doesNotMatch(JSON.stringify(request),/归档文字|自用讲义|温度变化|其他.md/)
})

test('无匹配材料时只标注开篇，资料选择后的版本冲突提示仅在本机显示',()=>{
  const s=newSpace(newGoal('统考'))
  current(s).goal.type='升学';current(s).goal.target='2028 年'
  const file=add(s,'2027大纲.md','# 范围\n基础知识')
  const duplicate=add(s,'副本.md','# 范围\n基础知识')
  assert.deepEqual(recommendedEvidence(s),[{id:file.chunks[0].id,reason:'资料开篇'}])
  assert.equal(referenceAlert(s,[]),'')
  assert.match(referenceAlert(s,[file.chunks[0].id]),/不同年份/)
  assert.equal(materialTitle(file.source),'2027大纲')
  const req=planPrompt(s,planningJob(s,'',file.chunks[0].id))
  assert.doesNotMatch(req.messages[1].content,/2027大纲/)
  file.source.archived=true;duplicate.source.archived=true
  assert.deepEqual(recommendedEvidence(s),[])
  assert.ok(materialTitle({...file.source,name:'测'.repeat(140)+'.md'}).length<=80)
})

test('快捷回答沿用已知信息，跳过不发送，规划侧重保留手写要求并限制长度',()=>{
  const s=newSpace(newGoal('了解数据'))
  const g=current(s).goal
  g.target='2029 年';g.basis='从零开始';g.source='私有地址'
  assert.equal(planInstruction(0,'  '),'')
  assert.throws(()=>planInstruction(2,'长'.repeat(1600)))
  const questions=['哪一年参加考试？','是什么基础？','是否学中位数？']
  const replies=[answerOptions(g,questions[0])[0],'',answerOptions(g,questions[2])[0]]
  assert.deepEqual(replies,['2029 年','','是'])
  const j=planningJob(s,planInstruction(1,'用实际例子'),'',false,[],questions,replies)
  const prompt=JSON.parse(planPrompt(s,j).messages[1].content)
  assert.deepEqual(prompt.clarified,[{question:questions[0],reply:'2029 年'},{question:questions[2],reply:'是'}])
  assert.match(prompt.instruction,/4 个核心.*\n用实际例子/)
  assert.doesNotMatch(JSON.stringify(prompt),/私有地址/)
})

// Exercise the same controller callbacks as ArkUI without native components.
async function controller(name) {
  const url=new URL('ui/'+name+'.ets',root)
  const input=readFileSync(url,'utf8')
  const src=input.slice(0,input.indexOf('@Builder'))
    .replace('export struct ','export class ')
    .replace(/^import [^;]+? from '([^']+)';/gm,(line,spec)=>spec.startsWith('../domain/')?
      line.replace(spec,new URL(spec+'.ets',url).href):'')
    .replace(/@(Component|ObjectLink|State|Prop|Link)\b/g,'')+'\n}'
  return (await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(src)).toString('base64')))[name]
}
const GoalEditor=await controller('GoalEditor')
const AIJobs=await controller('AIJobs')

function fixture(clarify=[]) {
  const s=newSpace(newGoal('统计入门'))
  const job=planningJob(s,'','')
  acceptPlanDraft(s,job,JSON.stringify({clarify,topics:[{title:'平均值',module:'基础',
    objective:'会计算',minutes:15,priority:2,target:1,requires:[]}]}))
  job.state='已完成';s.jobs.push(job)
  const ws={space:s,router:{id:job.id,page:'任务详情',detail:''},hasSpace:()=>true,
    go(page,id='',detail=''){this.router={page,id,detail}},jump(){},toast(){},
    commit(fn){fn(s);return true},fail(e){throw e}}
  const enter=Component=>{
    const view=Object.assign(new Component(),{ws})
    view.getUIContext=()=>({showAlertDialog(d){view.dialog=d}})
    view.aboutToAppear()
    return view
  }
  return {s,ws,job,enter}
}

test('从 AI 提纲直接预览可选复习安排，切换与修改不提前写入，确认时保留所选安排',()=>{
  const {s,ws,job,enter}=fixture()
  enter(AIJobs).apply(job,true)
  assert.equal(ws.router.id,'review-ready')
  const editor=enter(GoalEditor)
  assert.equal(editor.step,4)
  assert.equal(s.planId,'')
  editor.chooseRoutine(1)
  assert.equal(editor.preview.routine,ROUTINES[1])
  editor.navigate(2);editor.navigate(4)
  assert.equal(editor.preview.routine,ROUTINES[1])
  assert.equal(s.plans.length,0)
  editor.confirmPlan()
  assert.equal(s.plans.length,1)
  assert.equal(s.plans[0].routine,ROUTINES[1])
})

test('未澄清的规划不直达日程，逐题跳过和系统返回保留答案，不清空已选资料',()=>{
  const {s,ws,job,enter}=fixture(['是否学过？','是否考研？'])
  enter(AIJobs).apply(job,true)
  assert.equal(ws.router.id,'review')
  const editor=enter(GoalEditor)
  assert.equal(editor.step,3)
  ws.go('AI 规划',job.id)
  const page=enter(AIJobs)
  page.movePlanning(1)
  page.replies[0]='是'
  page.nextReply()
  assert.equal(page.clarifyAt,1)
  page.nextReply()
  assert.equal(page.planStep,2)
  page.choosingExcerpt=true
  page.citation='选段'
  ws.backHandler()
  assert.equal(page.planStep,2)
  ws.backHandler()
  assert.equal(page.planStep,1)
  ws.backHandler()
  assert.equal(page.clarifyAt,0)
  assert.equal(page.replies[0],'是')
  assert.equal(page.citation,'选段')
  assert.equal(s.plans.length,0)
})

test('从本机资料带入出处与章节，已有范围不被覆盖，版本冲突启用前明确确认',()=>{
  const {s,ws,job,enter}=fixture()
  add(s,'2027 讲义.md','# 均值\n计算\n\n# 波动\n比较')
  enter(AIJobs).apply(job)
  const editor=enter(GoalEditor)
  editor.goal.type='升学'
  editor.goal.target='2029 年'
  editor.evidenceFile(0)
  assert.match(editor.goal.source,/2027 讲义.*v1/)
  editor.adoptHeadings()
  assert.equal(editor.goal.scope,'均值、波动')
  editor.goal.scope='用户指定'
  editor.adoptHeadings()
  assert.equal(editor.goal.scope,'用户指定')
  editor.navigate(4)
  editor.confirmPlan()
  assert.match(editor.dialog.title,/待核对/)
  assert.equal(s.plans.length,0)
  editor.dialog.primaryButton.action()
  assert.equal(editor.scopeOpen,true)
  editor.goal.verified='2029-01-01'
  editor.leaveScope()
  editor.confirmPlan()
  assert.equal(s.plans.length,1)
  assert.equal(current(s).goal.verified,'2029-01-01')
})
