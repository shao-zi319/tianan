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

test('手写页只在本题已提交且明确同意后发送，评阅可被更正', async()=>{
  const {acceptReview,reviewMark} = await import(root+'Tutor.ets')
  const {requestBody} = await import(root+'Protocol.ets')
  const {recordRating} = await import(root+'Practice.ets')
  const {s,q,r,input}=setup()
  const ink='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='
  r.items[0].ink=ink
  s.versions[0].goal.preference='先举例'
  Object.assign(input,{mode:'评阅作答',key:q.key,session:r.id,answer:'我的过程'})
  assert.throws(()=>tutorRequest(s,input))
  finish(s,r)
  const p={limit:1000,context:8192,model:'sample'}
  const raw=requestBody(p,tutorRequest(s,input))
  assert.ok(!raw.includes(ink) && !raw.includes('先举例'))
  Object.assign(input,{withInk:true, preferences:true})
  const visible=JSON.parse(requestBody(p,tutorRequest(s,input)))
  const parts=visible.messages.at(-1).content
  assert.equal(JSON.parse(parts[0].text).preference,'先举例')
  assert.equal(parts[1].image_url.url,ink)
  assert.throws(()=>requestBody(p,{...tutorRequest(s,input),ink:'https://invalid.invalid/image'}))
  const turn = appendReply(s,input,'有遗漏。\n建议判定：部分正确','mock')
  assert.equal(score(r).graded,0)
  assert.equal(reviewMark('建议判定：正确\n建议判定：错误'),'')
  assert.equal(reviewMark('建议判定：待核对'),'')
  assert.equal(reviewMark('建议判定：错误\n还有其他文字'),'')
  acceptReview(s,r.id,turn)
  assert.equal(score(r).points,0.5)
  assert.equal(s.activity.at(-1).kind,'采纳评阅')
  recordRating(s,r,0,'正确')
  assert.equal(score(r).points,1)
  assert.equal(s.activity.at(-1).kind,'自评')
  assert.ok(r.items[0].advice.includes('遗漏'))
})
test('背题讲解允许带答案，但提示永不带图片和答案',()=>{
  const {s,q,r,input}=setup()
  r.items[0].assisted=true
  Object.assign(input,{mode:'答后讲解',key:q.key,session:r.id})
  assert.ok(JSON.parse(tutorRequest(s,input).messages.at(-1).content).question.reference)
  input.mode='只给提示'
  input.withInk=true
  assert.equal(tutorRequest(s,input).ink,undefined)
  assert.equal(JSON.parse(tutorRequest(s,input).messages.at(-1).content).question.reference,'')
})
