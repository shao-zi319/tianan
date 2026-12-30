import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const root = '../entry/src/main/ets/domain/'
const {newSpace,newGoal,newTopic}=await import(root+'Types.ets')
const {available,decodePaper,importPaper,info}=await import(root+'Bank.ets')
const {createSession,finish,rateAnswer,score}=await import(root+'Practice.ets')
const {appendReply,tutorRequest,attachAdvice,exportChat,sessionsMatching}=await import(root+'Tutor.ets')
const {analyzeSource,addSource}=await import(root+'Library.ets')
const example=readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')
function setup(){
  const topic = newTopic('定量分析')
  const s = newSpace(newGoal('本地目标'),[topic])
  importPaper(s,decodePaper(example),info(topic.id))
  const q = available(s)[4]
  const r = createSession(s,[q],'一题','刷题',true)
  const input = {thread:'thread1',mode:'分步讲解',key:'',citation:'',session:'',answer:'',prompt:'如何理解？',topic:topic.id,history:false}
  return {s,q,r,input}
}
test('导师在交卷前只接受提示，不发送答案、作答及历史，实际收到提示才记录辅助',()=>{
  const {s,q,r,input}=setup()
  appendReply(s,input,'其他会话记录','mock')
  Object.assign(input,{key:q.key,session:r.id,history:true,answer:'隐藏的文字'})
  assert.throws(()=>tutorRequest(s,input),/提示/)
  input.mode='只给提示'
  const req=tutorRequest(s,input)
  const data=JSON.parse(req.messages.at(-1).content)
  assert.equal(data.question.stem,q.stem)
  assert.equal(data.question.reference,'')
  assert.equal(data.question.analysis,'')
  assert.equal(data.student,'')
  assert.equal(req.messages.length,2)
  assert.ok(!r.items[0].assisted)
  assert.throws(()=>appendReply(s,input,'','mock'))
  appendReply(s,input,'想一想极差的定义','mock')
  assert.equal(r.items[0].assisted,true)
})
test('评阅仅附在原题和原作答上，改变自评仍由人完成并保留记录',()=>{
  const {s,q,r,input}=setup()
  Object.assign(input,{mode:'评阅作答',key:q.key,session:r.id})
  r.items[0].text='作答'
  finish(s,r)
  assert.throws(()=>tutorRequest(s,input),/文字/)
  input.answer='仅传这些'
  const data=JSON.parse(tutorRequest(s,input).messages.at(-1).content)
  assert.equal(data.student,input.answer)
  assert.ok(data.question.reference.length)
  const before=score(r)
  const c=appendReply(s,input,'建议核对数据','mock')
  assert.throws(()=>attachAdvice(s,'other',c))
  attachAdvice(s,r.id,c)
  assert.equal(r.items[0].advice,c.answer)
  assert.deepEqual(score(r),before)
  rateAnswer(q,r.items[0],'正确')
  rateAnswer(q,r.items[0],'部分正确')
  assert.notDeepEqual(score(r),before)
  assert.equal(r.items[0].advice,c.answer)
})
test('仅选定的原文和主动勾选的最近两轮进入请求，换空间不会取到旧资料',()=>{
  const {s,input}=setup()
  addSource(s,analyzeSource('仅本机.md','md','c'.repeat(64),100,['公开段落\n\n未选择的段落']))
  input.mode='依据资料'
  assert.throws(()=>tutorRequest(s,input),/原文/)
  input.citation=s.chunks[0].id
  for (const n of [1,2,3]) appendReply(s,input,'第'+n+'轮','mock')
  appendReply(s,{...input,thread:'thread2'},'无关会话','mock')
  assert.equal(sessionsMatching(s,'第1轮').length,1)
  assert.match(exportChat(s,input.thread),/仅本机\.md · v1/)
  assert.equal(tutorRequest(s,input).messages.length,2)
  input.history=true
  const req=tutorRequest(s,input)
  assert.equal(req.messages.length,6)
  assert.equal(JSON.parse(req.messages.at(-1).content).excerpt,'公开段落')
  assert.doesNotMatch(JSON.stringify(req),/未选择|仅本机|第1轮|无关会话/)
  const other=setup().s
  assert.throws(()=>tutorRequest(other,input),/失效/)
  assert.equal(sessionsMatching(other,'').length,0)
})
