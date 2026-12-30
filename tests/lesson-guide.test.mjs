import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const dir = new URL('../entry/src/main/ets/', import.meta.url)
const domain = name => import(new URL('domain/'+name+'.ets',dir))
const {lessonGuide, guidedLesson, teachingSource, readingLesson, suggestedForm} = await domain('LessonGuide')
const {newGoal,newSpace,newNote,newTopic,current}=await domain('Types')
const {storeLesson, loadLesson, finishLesson, lessonSteps,lessonRequest,generatedLesson,curveLesson,TEACHING_STYLES}=await domain('Lesson')
const {analyzeSource, addSource}=await domain('Library')
const {draftPlan,activate}=await domain('Planner')
const {info,importPaper,decodePaper,available}=await domain('Bank')
const {createSession}=await domain('Practice')
const day='2027-01-05'
function fixture() {
  const a=newTopic('平均数'), b=newTopic('极差'), c=newTopic('众数')
  a.minutes=b.minutes=c.minutes=5
  a.target=b.target=c.target=0
  c.skipped=true
  const s=newSpace(newGoal('数据分析'),[a,b,c])
  const f=analyzeSource('讲义.md','md','a'.repeat(64),3,['# 均值\n平均数是总和除以个数。每一项权重相同。\n\n# 极差\n极差是最大值减去最小值。'])
  addSource(s,f)
  a.source=f.chunks[0].id
  return {s,a,b,c,f}
}

test('课程跟随今日任务、已学进度和指定阅读片段，暂停后不会使用旧日程',()=>{
  const {s,a,b,c,f}=fixture()
  a.aliasIds=['old']
  activate(s,current(s),draftPlan(s,current(s),day))
  const tasks=s.plans[0].tasks
  const first=tasks.find(t=>t.kind==='学习')
  const other=tasks.find(t=>t.kind==='学习' && t.topic!==first.topic)
  assert.equal(lessonGuide(s,day).topic,first.topic)
  s.activity.push({kind:'学习',task:first.id,date:day,minutes:first.minutes})
  assert.equal(lessonGuide(s,day).topic,other.topic)
  assert.equal(lessonGuide(s,day,'old').topic,a.id)
  assert.equal(lessonGuide(s,day,'',f.chunks[0].id).topic,a.id)
  const free=lessonGuide(s,day,'',f.chunks[1].id)
  assert.equal(free.topic,'')
  assert.equal(free.citation,f.chunks[1].id)
  assert.notEqual(free.topic,c.id)
  s.state='暂停'
  assert.doesNotMatch(lessonGuide(s,day).reason,/任务/)
})

test('不自动附上关键词匹配，关联额外原文可用于课堂，归档资料不再自动选中',()=>{
  const {s,b,f}=fixture()
  const guide=lessonGuide(s,day,b.id)
  const piece=f.chunks[1].id
  assert.equal(guide.candidate,piece)
  assert.equal(guide.citation,'')
  assert.equal(guidedLesson(s,guide).intro,'')
  b.extraSources=[piece]
  assert.equal(teachingSource(s,b.id),piece)
  assert.equal(guidedLesson(s,lessonGuide(s,day,b.id)).intro,f.chunks[1].text)
  f.source.archived=true
  b.source=piece
  const next=lessonGuide(s,day,b.id)
  assert.equal(next.citation,'')
  assert.equal(next.candidate,'')
  assert.equal(guidedLesson(s,next).intro,'')
})

test('错因只在本地参与选课和讲法，导师请求不附答卷、诊断记录与私人笔记',()=>{
  const {s,b}=fixture()
  const sample=readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')
  importPaper(s,decodePaper(sample),info(b.id))
  const r=createSession(s,available(s),'专项','刷题',false)
  r.finished=7
  Object.assign(r.items[0],{picked:[1],at:6,date:day,verdict:'wrong',reason:'概念不清',advice:'私有记录'})
  const rec=lessonGuide(s,day)
  assert.equal(rec.topic,b.id)
  assert.equal(rec.style,'概念对比')
  r.items[0].reason='计算有误'
  assert.equal(lessonGuide(s,day).style,'例题带练')
  const note={...newNote(b.id),title:'本节课',body:'私人笔记内容'}
  const unit=guidedLesson(s,rec,note)
  assert.doesNotMatch(JSON.stringify(lessonRequest(unit.title,unit.goal,'',rec.style)),/私人笔记内容|私有记录|概念不清/)
  s.excluded.push(r.items[0].key)
  assert.notEqual(lessonGuide(s,day).topic,b.id)
})

test('没有练习记录时，临近截止日、易混淆关系和计算知识点均可推荐适合的讲法',()=>{
  const {s,a,b}=fixture()
  a.concept='计算'
  assert.equal(lessonGuide(s,day).style,'例题带练')
  a.links=[{kind:'易混淆',target:b.id}]
  assert.equal(lessonGuide(s,day).style,'概念对比')
  current(s).goal.deadline='2027-01-12'
  assert.equal(lessonGuide(s,day).style,'考前速览')
  current(s).goal.deadline='2026-12-01'
  assert.equal(lessonGuide(s,day).style,'概念对比')
})

test('原文自学课无需输入，能预览、保存、重放和自评，不会自动计入正式练习',()=>{
  const {s,a}=fixture()
  const seed=guidedLesson(s,lessonGuide(s,day))
  const before=JSON.stringify(seed)
  const unit=readingLesson(seed)
  assert.equal(JSON.stringify(seed),before)
  assert.equal(unit.intro,seed.intro)
  assert.equal(unit.answer,'自行核对')
  assert.ok(lessonSteps(unit).length>=2)
  assert.equal(s.notes.length,0)
  const n=storeLesson(s,unit,a.id,a.source)
  assert.deepEqual(loadLesson(n),unit)
  assert.throws(()=>finishLesson(s,n,unit.answer,0,60,day))
  finishLesson(s,n,unit.answer,lessonSteps(unit).length,60,day)
  assert.equal(s.activity[0].kind,'互动课堂')
  assert.equal(s.sessions.length,0)
  assert.throws(()=>readingLesson({...seed,intro:''}))
  assert.throws(()=>readingLesson({...seed,intro:'<script>test</script>'}))
})

test('仅在本地推荐笔记生成类型，保留原稿，不泄漏无关课题',()=>{
  const n={...newNote(),title:'公式整理',body:'$$y=x$$'}
  assert.equal(suggestedForm(n),'公式卡')
  assert.equal(suggestedForm({...n,card:true}),'背诵卡')
  assert.equal(suggestedForm({...n,card:true,cloze:true}),'填空卡')
  assert.equal(suggestedForm({...n,title:'区分',body:'对比试验'}),'概念对照')
  assert.equal(suggestedForm({...n,body:'字'.repeat(510)}),'摘要')
  assert.equal(n.body,'$$y=x$$')
})

// Exercise the same methods used when navigating into the model settings.
async function loadStudio() {
  const url=new URL('ui/LessonStudio.ets',dir)
  let src=readFileSync(url,'utf8').split('@Builder')[0].replace('export struct ','export class ')+'\n}'
  src=src.replace(/^import [^;]+? from '([^']+)';/gm,(line,spec)=>spec.startsWith('../domain/') ?
    line.replace(spec,new URL(spec+'.ets',url).href):'').replace(/@(Component|ObjectLink|State|Prop)\b/g,'')
  return (await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(src)).toString('base64'))).LessonStudio
}
test('课堂试播可撤销，选课输入跨模型设置返回保留，切换知识点前确认覆盖',async()=>{
  const Studio=await loadStudio(), {s,a}=fixture()
  const pending=[]
  const ws={space:s,router:{id:a.id,detail:''},today:day,prefs:{motion:false},jump(){},
    confirmLeave:fn=>pending.push(fn),fail:err=>{throw err}}
  const enter=()=>{
    const v=Object.assign(new Studio(),{ws})
    v.getUIContext=()=>({getFocusController:()=>({clearFocus(){}})})
    v.aboutToAppear()
    return v
  }
  const v=enter()
  v.draft()
  v.unit.title='我的课堂'
  v.selectTopic(1)
  assert.equal(v.unit.title,'我的课堂')
  assert.equal(pending.length,1)
  pending.pop()
  v.rehearse()
  assert.equal(v.view,'播放')
  v.restoreInput()
  pending.pop()()
  assert.equal(v.unit.title,'我的课堂')
  assert.equal(v.view,'选课')
  v.guide('讲法')
  ws.router.form=ws.captureForm()
  const next=enter()
  assert.equal(next.unit.title,'我的课堂')
  assert.equal(next.view,'讲法')
  assert.equal(next.citation,a.source)
  assert.equal(next.prepared,undefined)
})

test('课程预览采用不同讲法，未满足结构约定的 AI 回复不能生成可保存的课堂',()=>{
  const prompts=TEACHING_STYLES.map(style=>lessonRequest('主题','目标','',style).messages[0].content)
  assert.equal(new Set(prompts).size,4)
  for(const n of [0,1,7,10]) {
    const data={...curveLesson(),steps:Array(n).fill('演示').join('\n')}
    assert.throws(()=>generatedLesson(JSON.stringify(data),'测试服务'),/2 到 6 步/)
  }
  for(const n of [2,6]) {
    const data={...curveLesson(),steps:Array(n).fill('演示').join('\n')}
    assert.equal(lessonSteps(generatedLesson(JSON.stringify(data),'测试服务')).length,n)
  }
})
