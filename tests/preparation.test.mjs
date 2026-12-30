import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import {readFileSync} from 'node:fs'
const domain = name => import('../entry/src/main/ets/domain/' + name + '.ets')
const {newGoal, newTopic, newSpace, current} = await domain('Types')
const {addSource, analyzeSource} = await domain('Library')
const {createSession} = await domain('Practice')
const {newlyVerified, preparation, sourceDraft, verifyEdition, reviewQueue} = await domain('Preparation')
const {activate, draftPlan} = await domain('Planner')
const {info, importPaper, decodePaper, available} = await domain('Bank')
const {modelBook, profile, provider, registerProfile, forgetProfile} = await domain('Model')
const {lessonRequest, TEACHING_STYLES} = await domain('Lesson')
const {parsePayload} = await domain('Integrity')
const {dateKey} = await domain('Common')
const fixture = () => newSpace(newGoal('统计'), [{...newTopic('均值'), target:2, minutes:10}])
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')

test('关联原文只写入新草案，提升附加原文后保留旧主引用，归档不能继续引用', () => {
  const s=fixture(), t=current(s).topics[0]
  const a=analyzeSource('笔记.md','md','a'.repeat(64),3,['第一段\n\n第二段\n\n第三段'])
  addSource(s,a)
  const [x,y,z]=a.chunks.map(c=>c.id)
  t.source=x
  t.extraSources=[y]
  const prev=JSON.stringify(current(s))
  const next=sourceDraft(s,t.id,y,true)
  assert.equal(next.topics[0].source,y)
  assert.deepEqual(next.topics[0].extraSources,[x])
  assert.deepEqual(sourceDraft(s,t.id,z,false).topics[0].extraSources,[y,z])
  assert.throws(()=>sourceDraft(s,t.id,y,false))
  assert.throws(()=>sourceDraft(s,t.id,x,true))
  assert.throws(()=>sourceDraft(s,'missing',y,true))
  assert.equal(JSON.stringify(current(s)),prev)
  assert.equal(preparation(s).readable,1)
  a.source.archived=true
  assert.equal(preparation(s).readable,0)
  assert.throws(()=>sourceDraft(s,t.id,z,true))
})

test('只练本轮人工通过的有效修订，核验后立即作答不计独立掌握', () => {
  const s=fixture(), t=current(s).topics[0]
  const paper=importPaper(s,decodePaper(sample),{...info(t.id,'本地导入'),verified:false})
  const [a,b,c]=reviewQueue(s,paper.id)
  const k1=verifyEdition(s,a.key,true), k2=verifyEdition(s,b.key,true)
  assert.equal(verifyEdition(s,c.key,false),'')
  const qs=newlyVerified(s,[k2,k2,a.key,b.key,k1,c.key])
  assert.deepEqual(qs.map(q=>q.key),[k2,k1])
  assert.ok(createSession(s,qs,'核验后练习','刷题',true,'',0,Date.now(),true).items.every(q=>q.assisted))
  assert.ok(createSession(s,qs,'日后练习','刷题',true).items.every(q=>!q.assisted))
  paper.archived=true
  assert.deepEqual(newlyVerified(s,[k2,k1]),[])
})

test('今日任务的题目优先，排除和重复点击不能冲量，最后一题后回到补题或计划', () => {
  const s=fixture(), t=current(s).topics[0]
  assert.equal(preparation(s).next,'草稿')
  activate(s,current(s),draftPlan(s,current(s),dateKey()))
  assert.equal(preparation(s).next,'补题')
  const raw=decodePaper(sample)
  const paper=importPaper(s,raw,{...info(t.id,'本地导入'),verified:false})
  assert.equal(preparation(s).next,'核验')
  const head=reviewQueue(s,paper.id)[0]
  head.topics=[]
  assert.notEqual(reviewQueue(s)[0].key,head.key)
  assert.deepEqual(reviewQueue(s,'other'),[])
  verifyEdition(s,head.key,false)
  assert.throws(()=>verifyEdition(s,head.key,true))
  const rest=reviewQueue(s,paper.id)
  for(const [i,row] of rest.entries()) verifyEdition(s,row.key,i===0)
  assert.equal(preparation(s).next,'补题')
  assert.equal(preparation(s).gap,1)
  s.excluded=s.excluded.filter(key=>key!==rest[1].key)
  assert.equal(reviewQueue(s).length,1)
  verifyEdition(s,rest[1].key,true)
  assert.equal(preparation(s).next,'')
  assert.equal(available(s).length,2)
  assert.equal(reviewQueue(s).length,0)
})

test('旧备份不要求引导断点，恢复新草稿校验步骤范围', () => {
  const s=fixture()
  const restore=()=>current(parsePayload(JSON.stringify({space:s,files:[]})).space)
  assert.equal(restore().guideStep,undefined)
  for (const n of [0,1,2,3]) { current(s).guideStep=n; assert.equal(restore().guideStep,n) }
  for (const n of [4,-1,1.5,'1']) { current(s).guideStep=n; assert.throws(restore) }
})

test('课堂请求只含本次预览的课程、目标、选段和讲法，兼容原三字段调用', () => {
  const args=['极差','会计算极差','最大值减去最小值']
  const body=style=>JSON.parse(lessonRequest(...args,style).messages[1].content)
  assert.deepEqual(body(),args)
  for (const style of TEACHING_STYLES) assert.deepEqual(body(style),[...args,style])
  assert.throws(()=>body('自定义指令'))
})

test('复核连接独立于出题，旧设置及删除专用连接后回退到默认模型', () => {
  const base={...profile(),label:'默认'}, extra={...profile(),label:'复核'}
  const book=registerProfile(registerProfile(modelBook(),base),extra)
  delete book.reviewing
  assert.equal(provider(book,'题目复核').id,base.id)
  book.reviewing=extra.id
  assert.equal(provider(book,'题目复核').id,extra.id)
  assert.equal(provider(book,'AI 出题').id,base.id)
  assert.equal(provider(forgetProfile(book,extra.id),'题目复核').id,base.id)
})
