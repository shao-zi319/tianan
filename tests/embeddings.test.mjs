import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {registerHooks} from 'node:module'
import {TestStore} from './sqlite-driver.mjs'
registerHooks({resolve(spec,ctx,next){
  if(['@kit.ArkData','@kit.AbilityKit'].includes(spec))return {url:new URL('./sqlite-driver.mjs',import.meta.url).href,shortCircuit:true}
  return next(spec,ctx)
}})
const m=await import('../entry/src/main/ets/domain/Model.ets')
const v=await import('../entry/src/main/ets/domain/Embeddings.ets')
const lib=await import('../entry/src/main/ets/domain/Library.ets')
const {requestBody,requestData}=await import('../entry/src/main/ets/domain/Protocol.ets')
const {catalogAddress,templateLabel,listingProfile}=await import('../entry/src/main/ets/domain/ProviderCatalog.ets')
const {newSpace,preferences}=await import('../entry/src/main/ets/domain/Types.ets')
const {StudyRepository}=await import('../entry/src/main/ets/services/StudyRepository.ets')

function profile(id='E',embedding=true){
  return m.validatedProfile({...m.profile(),id,embedding,model:id,label:id,endpoint:'https://models.example.org/tenant/v1'})
}
function library(){
  const s=newSpace()
  lib.addSource(s,lib.analyzeSource('手册.md','md','1'.repeat(64),60,['求和后再除以个数。\n\n中位数不受极端值影响。']))
  lib.addSource(s,lib.analyzeSource('补充.md','md','2'.repeat(64),20,['平均数也称均值。']))
  return s
}
function response(rows,model='E-v2'){
  return JSON.stringify({data:rows.map((embedding,index)=>({index,embedding})).reverse(),model,usage:{prompt_tokens:12}})
}

test('向量和对话是不同的连接用途，保持同一前缀和模型目录',()=>{
  const p=profile()
  assert.equal(p.endpoint,'https://models.example.org/tenant/v1/embeddings')
  for(const suffix of ['','/chat/completions','/embeddings/']){
    const url='https://models.example.org/tenant/v1'+suffix
    assert.equal(m.endpoint(url,false,true),p.endpoint)
  }
  assert.equal(m.endpoint('https://example.org',false,true),'https://example.org/v1/embeddings')
  assert.equal(catalogAddress(p.endpoint,false),'https://models.example.org/tenant/v1/models')
  assert.equal(templateLabel('https://api.openai.com/v1/embeddings'),'OpenAI')
  assert.throws(()=>m.endpoint('http://public.example.org',true,true))
  assert.throws(()=>listingProfile(p,{...p,credential:'alias',endpoint:'https://other.example.org/v1/embeddings'},'',false))
  assert.equal(p.stream,false)
  assert.deepEqual(JSON.parse(v.vectorBody(p,['教材','第二段'])),{model:'E',input:['教材','第二段']})
  assert.throws(()=>requestBody(p,requestData('x','x',66)))
  assert.throws(()=>v.vectorBody(profile('Chat',false),['x']))
  for(const input of [[],Array(9).fill('x'),['   '],['x'.repeat(601)],['\u0000']]) assert.throws(()=>v.vectorBody(p,input))
  assert.throws(()=>v.vectorBody({...p,context:1024},Array(2).fill('字'.repeat(600))))
})

test('只配向量不自动启用对话，规划、课堂、复核和导师相互隔离',()=>{
  let b=m.registerProfile(m.modelBook(),profile())
  assert.equal(m.provider(b,'向量检索').id,'E')
  const paused=m.registerProfile({...b,embedding:''},{...profile(),daily:38})
  assert.equal(m.provider(paused,'向量检索'),undefined)
  assert.equal(m.embeddingKey(paused),'')
  assert.equal(m.provider(b,'AI 规划'),undefined)
  for(const id of ['T','P','C','R'])b=m.registerProfile(b,profile(id,false))
  Object.assign(b,{planning:'P',teaching:'T',reviewing:'R',course:'C'})
  for(const [kind,id] of [['AI 规划','P'],['AI 课程','C'],['AI 导师','T'],['AI 出题','T'],['规划复核','R'],['课程复核','R'],['题目复核','R']]){
    assert.equal(m.provider(b,kind).id,id)
    assert.equal(m.provider(b,kind,'E'),undefined)
  }
  assert.deepEqual(m.roleProfiles(b,'向量检索').map(p=>p.id),['E'])
  assert.equal(m.provider(b,'向量检索','T'),undefined)
  assert.equal(m.provider(m.forgetProfile(b,'C'),'AI 课程').id,'T')
  assert.equal(m.provider(m.forgetProfile(b,'E'),'向量检索'),undefined)
  assert.equal(m.embeddingKey({...b,embedding:''}),'')
  assert.notEqual(m.embeddingKey(m.registerProfile(b,{...profile(),model:'other'})),m.embeddingKey(b))
  b=m.registerProfile(b,{...profile('E',false)})
  assert.equal(m.provider(b,'向量检索'),undefined)
})

test('向量只按输入计价，无计量或未完成请求保留预扣，停用后禁止新请求',()=>{
  const p=m.validatedProfile({...profile(),inputPrice:'2',dayBudget:'0.01',context:1024})
  const b=m.registerProfile(m.modelBook(),p)
  const now=Date.now()
  const use=m.beginCall(b,p.id,'向量建库',now,0.009)
  assert.throws(()=>m.canReserve(p,0.002,now))
  m.finishCall(b,{...use,input:1200,output:0,outcome:'已接收'})
  assert.ok(Math.abs(m.spent(p,now)-0.0024)<1e-10)
  const unknown=m.beginCall(b,p.id,'向量查询',now,0.004)
  m.finishCall(b,{...unknown,outcome:'429 · 限流'})
  assert.ok(Math.abs(m.spent(p,now)-0.0064)<1e-10)
  assert.throws(()=>m.canSend(p,1,now),/限流/)
  assert.throws(()=>m.beginCall({...b,paused:true},p.id,'向量检索'),/暂停/)
})

test('回复按编号对齐，缺失、混维、非数值、零向量、回显密钥都不落盘',()=>{
  const values=[[0.5,-0.1],[0.9,0.5]]
  const reply=v.decodeVectors(response(values),2)
  assert.deepEqual(reply,{values,model:'E-v2',input:12})
  for(const data of [[{index:1,embedding:[1]}],[{index:0,embedding:[1]},{index:0,embedding:[1]}],
    [null,null],[{index:1,embedding:[1]},{index:3,embedding:[1]}]]){
    assert.throws(()=>v.decodeVectors(JSON.stringify({data}),2))
  }
  for(const rows of [[[0],[1]],[[2],[3,4]],[['4'],[4]],[[1],[null]],[[],[]],[Array(8193).fill(1),[1]]]){
    assert.throws(()=>v.decodeVectors(response(rows),2))
  }
  for(const raw of ['{}','{','null','<html>',response(values,'dummy-secret'),response(values,'bad\nmodel')]){
    assert.throws(()=>v.decodeVectors(raw,2,'dummy-secret'))
  }
  assert.throws(()=>v.checkVectorSpace({dimension:1,model:'E-v2'},reply),/维度/)
  assert.throws(()=>v.checkVectorSpace({dimension:2,model:'E-v1'},reply),/模型/)
})

test('长段落无遗漏和乱码，分批服从输入、请求及恢复上限',()=>{
  const s=library()
  s.chunks[0].text='字'.repeat(599)+'🌊'+'测'.repeat(15000)
  const all=v.vectorPlan(s,'',v.blankIndex(),1024,10)
  assert.equal(all.batches.length,10)
  assert.equal(all.count,10)
  assert.ok(all.batches.every(b=>b.tokens<=1024))
  const a=v.vectorPlan(s,s.sources[0].id,v.blankIndex(),16384,2)
  assert.equal(a.count,16)
  assert.equal(a.batches[0].pieces[0].text.length,599)
  const saved=a.batches.flatMap(b=>b.pieces)
  const ready=new Set(saved.map(p=>v.pieceKey(p.id,p.offset)))
  const b=v.vectorPlan(s,s.sources[0].id,{ready},16384,2)
  assert.equal(b.ready,16)
  assert.equal(b.ready+b.count,b.total)
  const text=saved.concat(b.batches.flatMap(b=>b.pieces)).filter(p=>p.id===s.chunks[0].id).map(p=>p.text).join('')
  assert.equal(text,s.chunks[0].text)
  assert.equal(v.vectorPlan(s,'',{ready},16384,0).batches.length,0)
  assert.equal(v.vectorPlan(s,'invalid',{ready},16384,2).total,0)
  lib.archiveSource(s,s.sources[0].id,true)
  assert.equal(v.vectorPlan(s,'',{ready},16384,2).total,1)
})

test('混合检索包含同义段和未索引精确命中，去重定位最佳片段，不越过授权范围',()=>{
  const s=library()
  const [a,b,c]=s.chunks
  const plain=new v.VectorSearch(s,'','平均数')
  assert.deepEqual(plain.results().map(h=>h.chunk.id),[c.id])
  const q=new v.VectorSearch(s,'','平均数',[5,0])
  q.add(a.id,a.source,0,v.packVector([1,1]))
  q.add(b.id,b.source,0,v.packVector([-1,0]))
  q.add(a.id,a.source,3,v.packVector([1,0]))
  q.add(a.id,a.source,1,v.packVector([1,1]))
  q.add(a.id,'other',2,v.packVector([1,0]))
  const result=q.results()
  assert.equal(result.length,2)
  assert.equal(result.find(h=>h.chunk===a).offset,3)
  assert.equal(result.find(h=>h.chunk===a).similarity,1)
  assert.equal(result.find(h=>h.chunk===c).lexical,true)
  const scoped=new v.VectorSearch(s,c.source,'近义词',[1,0])
  scoped.add(a.id,a.source,0,v.packVector([1,0]))
  assert.deepEqual(scoped.results(),[])
  assert.equal(v.vectorSimilarity([1,0],'ffff'),-1)
  assert.equal(v.vectorSimilarity([1,0],'zz00'),-1)
  const values=Array.from({length:1536},(_,i)=>Math.sin(i)+Math.cos(i*77))
  assert.ok(v.vectorSimilarity(v.unitVector(values),v.packVector(values))>0.9999)
})

async function indexDB(t){
  const store=new TestStore()
  t.after(()=>store.close())
  const repo=new StudyRepository()
  await repo.open({store})
  const s=library(),book=m.registerProfile(m.modelBook(),profile()),key=m.embeddingKey(book)
  repo.writeModels(book)
  repo.save(s)
  const batch=v.vectorPlan(s,'',v.blankIndex(),16384,1).batches[0]
  const answer=v.decodeVectors(response([[1,0],[0,1],[1,0]]),3)
  return {repo,store,s,book,key,batch,answer}
}

test('真实 SQLite 模拟旧库升级，索引与学习数据、其他空间和备份隔离，重启可复用',async t=>{
  const {repo,store,s,book,key,batch,answer}=await indexDB(t)
  store.db.exec('DROP TABLE semantic')
  const next=new StudyRepository()
  await next.open({store})
  assert.deepEqual(next.read(s.id),s)
  repo.saveVectors(s,key,batch,answer)
  const reopened=new StudyRepository()
  await reopened.open({store})
  const state=reopened.vectorState(s.id,key)
  assert.equal(state.dimension,2)
  assert.equal(state.model,'E-v2')
  assert.equal(state.ready.size,3)
  assert.equal(reopened.vectorState('other',key).ready.size,0)
  assert.equal(reopened.vectorState(s.id,key+'-other').ready.size,0)
  assert.equal(v.vectorPlan(s,'',state,1024,3).count,0)
  assert.deepEqual(reopened.read(s.id),s)
  const search=new v.VectorSearch(s,'','均值',[1,0])
  assert.equal(reopened.vectorPage(s.id,'',key,search,0),0)
  assert.deepEqual(search.results().map(h=>h.chunk.id),[s.chunks[2].id,s.chunks[0].id])
  reopened.writeModels({...book,paused:true})
  assert.equal(reopened.vectorState(s.id,key).ready.size,3)
  reopened.clearVectors(s.id)
  assert.equal(reopened.vectorState(s.id,key).ready.size,0)
  assert.deepEqual(reopened.read(s.id),s)
})

test('待保存的批次必须属于活动模型、原文和相同维度，失败整批回滚',async t=>{
  const {repo,store,s,book,key,batch,answer}=await indexDB(t)
  const invalid=structuredClone(answer)
  invalid.values[2]=[1,1,1]
  assert.throws(()=>repo.saveVectors(s,key,batch,invalid))
  assert.equal(repo.vectorState(s.id,key).ready.size,0)
  const stale=structuredClone(s)
  stale.chunks[2].text='已改'
  assert.throws(()=>repo.saveVectors(stale,key,batch,answer))
  assert.equal(repo.vectorState(s.id,key).ready.size,0)
  repo.saveVectors(s,key,batch,answer)
  assert.throws(()=>repo.saveVectors(s,key,batch,{...answer,model:'future'}))
  assert.equal(repo.vectorState(s.id,key).ready.size,3)
  const switched=m.registerProfile(book,{...profile(),model:'new'})
  repo.writeModels(switched)
  assert.throws(()=>repo.saveVectors(s,key,batch,answer))
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM semantic').get().n,0)
  repo.saveVectors(s,m.embeddingKey(switched),batch,answer)
  repo.writeModels(m.forgetProfile(switched,'E'))
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM semantic').get().n,0)
})

test('改名保留索引，归档、换版、删除空间与删除索引同一事务',async t=>{
  const {repo,store,s,key,batch,answer}=await indexDB(t)
  repo.saveVectors(s,key,batch,answer)
  s.sources[0].name='改名'
  repo.save(s)
  assert.equal(repo.vectorState(s.id,key).ready.size,3)
  lib.archiveSource(s,s.sources[1].id,true)
  repo.save(s)
  assert.equal(repo.vectorState(s.id,key).ready.size,2)
  lib.addSource(s,lib.analyzeSource('第二版','txt','7'.repeat(64),4,['新内容']),s.sources[0].id)
  repo.save(s)
  assert.equal(repo.vectorState(s.id,key).ready.size,0)
  const more=v.vectorPlan(s,'',v.blankIndex(),16384,1).batches[0]
  repo.saveVectors(s,key,more,v.decodeVectors(response([[1,1]]),1))
  assert.equal(repo.vectorState(s.id,key).ready.size,1)
  repo.remove(s.id,preferences())
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM semantic').get().n,0)
})

test('超过一页的向量游标可完整评分，不跨文档重复计算',async t=>{
  const {repo,s,key}=await indexDB(t)
  lib.addSource(s,lib.analyzeSource('习题','txt','5'.repeat(64),1024,[Array(192).fill('样本').join('\n\n')]))
  repo.save(s)
  const src=s.sources.at(-1).id
  for(let i=0;i<3;i++){
    const plan=v.vectorPlan(s,src,repo.vectorState(s.id,key),16384,10)
    for(const b of plan.batches){
      repo.saveVectors(s,key,b,v.decodeVectors(response(b.pieces.map(()=>[0,1])),b.pieces.length))
    }
  }
  const q=new v.VectorSearch(s,src,'同义',[0,1])
  const a=repo.vectorPage(s.id,src,key,q,0)
  assert.ok(a>0)
  const b=repo.vectorPage(s.id,src,key,q,a)
  assert.ok(b>a)
  assert.equal(repo.vectorPage(s.id,src,key,q,b),0)
  assert.equal(q.results(200).length,192)
})

test('精确命中靠后时，不把前一段无关窗口的向量分数叠加到末尾',()=>{
  const s=library()
  const c=s.chunks[0]
  c.text='甲'.repeat(1100)+'分布函数'
  const q=new v.VectorSearch(s,c.source,'分布函数',[1,0])
  q.add(c.id,c.source,0,v.packVector([1,0]))
  assert.equal(q.results()[0].lexical,true)
  assert.equal(q.results()[0].similarity,-1)
  assert.ok(c.text.slice(q.results()[0].offset,q.results()[0].offset+600).includes('分布函数'))
  q.add(c.id,c.source,600,v.packVector([1,0.1]))
  assert.ok(q.results()[0].similarity>0.98)
  assert.ok(c.text.slice(q.results()[0].offset,q.results()[0].offset+600).includes('分布函数'))
})

test('打开原件后只恢复当前空间仍有效的命中和位置，优先挑正文，保留单独的提纲',()=>{
  const s=library()
  const [a,b,c]=s.chunks
  a.text='# 补充'
  const rows=[a,b,c].map(x=>({id:x.id,offset:0,lexical:false,similarity:0.6}))
  const hits=v.restoredHits(s,'',rows)
  assert.equal(hits.length,3)
  assert.deepEqual(v.recommendedPicks(hits).map(r=>r.id),[b.id,c.id])
  assert.deepEqual(v.recommendedPicks(hits.slice(0,1)),[{id:a.id,offset:0}])
  assert.equal(v.restoredHits(s,c.source,rows).length,1)
  assert.deepEqual(v.restoredHits(newSpace(),'',rows),[])
  lib.archiveSource(s,c.source,true)
  rows[0].offset=50000
  assert.deepEqual(v.restoredHits(s,'',rows).map(h=>h.chunk.id),[b.id])
})

test('摘要和错因诊断可以分别分配，未设置时沿用导师，删除和改用途均解除旧分配',()=>{
  let b=m.registerProfile(m.modelBook(),profile('chat',false))
  for(const id of ['teacher','summary','diagnosis']) b=m.registerProfile(b,profile(id,false))
  b.teaching='teacher'
  assert.equal(m.provider(b,'摘要与笔记').id,'teacher')
  assert.equal(m.provider(b,'错因诊断').id,'teacher')
  b.summarizing='summary'
  b.diagnosing='diagnosis'
  assert.equal(m.provider(b,'摘要与笔记').id,'summary')
  assert.equal(m.provider(b,'错因诊断').id,'diagnosis')
  const next=m.forgetProfile(m.registerProfile(b,profile('summary',true)),'diagnosis')
  assert.equal(next.summarizing,'')
  assert.equal(next.diagnosing,'')
  assert.equal(m.provider(next,'摘要与笔记').id,'teacher')
  assert.equal(m.provider(next,'错因诊断').id,'teacher')
  assert.equal(m.provider(next,'向量检索').id,'summary')
  assert.equal(m.provider(next,'AI 出题').id,'chat')
})

test('混合检索优先展示不同正文，重复版本仍能打开，推荐不浪费名额且保留公式大小写和数量差异',()=>{
  const s=library()
  const [a,b,c]=s.chunks
  a.text='换算关系 P = 20%'
  b.text=' 换算关系  P  = 20% \n'
  c.text='换算关系 p = 20%'
  const hits=[a,b,c].map(chunk=>({chunk,offset:0,similarity:1,lexical:true}))
  assert.deepEqual(v.recommendedPicks(hits).map(r=>r.id),[a.id,c.id])
  const search=new v.VectorSearch(s,'','换算关系',[1,0])
  for(const piece of [a,b,c])search.add(piece.id,piece.source,0,v.packVector([1,0]))
  const results=search.results()
  assert.equal(results.length,3)
  assert.notEqual(v.passageKey(results[0].chunk,0),v.passageKey(results[1].chunk,0))
  assert.deepEqual(search.results(2),results.slice(0,2))
  c.text='换算关系 P = 21%'
  assert.equal(v.recommendedPicks(hits).length,2)
  assert.equal(v.recommendedPicks(hits.slice(0,2)).length,1)
  assert.equal(v.recommendedPicks(hits.slice(1))[0].id,b.id)
})

test('兼容仅收字符串和小批量数组的接口，调整封装不重建或重传已有索引',()=>{
  const s=library(), p=profile()
  const reg=m.registerProfile(m.modelBook(),p)
  assert.equal(m.vectorLimit(p),8)
  assert.equal(m.vectorLimit({...p,vectorBatch:undefined}),8)
  for (const n of [0,1,2,4,8]) {
    const chosen=m.validatedProfile({...p,vectorBatch:n})
    const cap=Math.max(n,1)
    assert.equal(m.vectorLimit(chosen),cap)
    assert.equal(m.embeddingKey(m.registerProfile(reg,chosen)),m.embeddingKey(reg))
    const a=v.vectorPlan(s,'',v.blankIndex(),16384,10,cap)
    assert.equal(a.count,3)
    assert.equal(a.batches.length,Math.ceil(3/cap))
    assert.ok(a.batches.every(b=>b.pieces.length<=cap))
    const initial=a.batches[0].pieces.map(x=>x.text)
    assert.deepEqual(JSON.parse(v.vectorBody(chosen,initial)),{model:'E',input:n>0?initial:initial[0]})
    assert.deepEqual(JSON.parse(v.vectorBody(chosen,['查询'])),{model:'E',input:n>0?['查询']:'查询'})
    assert.throws(()=>v.vectorBody(chosen,Array(cap+1).fill('越界')))
    const ready=new Set(a.batches[0].pieces.map(x=>v.pieceKey(x.id,x.offset)))
    assert.equal(v.vectorPlan(s,'',{ready},16384,1,8).count,3-initial.length)
  }
  for(const n of [-1,'0',false,3,1.5,9]){
    assert.throws(()=>m.validatedProfile({...p,vectorBatch:n}))
  }
  for(const n of [0,-1,1.5,9]) assert.throws(()=>v.vectorPlan(s,'',v.blankIndex(),16384,2,n))
})

test('向量请求按服务返回的输入计费，缺失用量或普通对话缺少输出时仍标为预留',()=>{
  const book=m.registerProfile(m.modelBook(),m.validatedProfile({...profile(),inputPrice:'10'}))
  for(const kind of ['向量建库','向量查询','向量测试']){
    const u=m.beginCall(book,'E',kind,Date.now(),0.1)
    assert.equal(m.usageEstimate(u),'按上限预留 0.10000000')
    u.input=100
    m.finishCall(book,u)
    assert.equal(m.usageEstimate(u),'按返回用量估算 0.00100000')
    assert.equal(m.usageEstimate({...u,kind:'AI 导师'}),'按上限预留 0.00100000')
  }
  assert.equal(m.usageEstimate({}), '')
})

test('已有规划可以继续找教材，保留主次和偏移，跨版本、归档或越界来源不能复用',()=>{
  const s=library()
  const [a,b,c]=s.chunks
  const chosen=v.plannedPicks({citation:a.id,planSources:[b.id,c.id],offsets:[3,2,1]})
  assert.deepEqual(v.plannedPicks(),[])
  assert.deepEqual(v.plannedPicks({citation:'',planSources:[a.id]}),[])
  assert.deepEqual(v.livePicks(s,chosen),chosen)
  assert.deepEqual(v.livePicks(newSpace(),chosen),[])
  assert.deepEqual(v.livePicks(s,[...chosen,chosen[0]]),chosen)
  const updated=v.togglePassage(chosen,{id:a.id,offset:1})
  assert.equal(chosen[0].offset,3)
  assert.deepEqual(updated,[{id:a.id,offset:1},chosen[1],chosen[2]])
  assert.deepEqual(v.togglePassage(updated,updated[1]),[updated[0],updated[2]])
  const six=Array.from({length:6},(_,i)=>({id:'q'+i,offset:5}))
  assert.throws(()=>v.togglePassage(six,{id:'more',offset:0}),/6 段/)
  assert.equal(v.togglePassage(six,{id:'q3',offset:0})[3].offset,0)
  s.sources[0].archived=true
  assert.deepEqual(v.livePicks(s,chosen),[chosen[2]])
  for(const offset of [-1,0.2,c.text.length,10000]) assert.deepEqual(v.livePicks(s,[{id:c.id,offset}]),[])
})
test('逐页选择原文也从搜索命中处开始，避免截断长段中的证据或拆开字符',async()=>{
  const {manualPosition}=await import('../entry/src/main/ets/domain/TextIndex.ets')
  const c={text:'前'.repeat(2300)+'🌱'+'例'.repeat(23)+'百分数应该如何换算？'}
  const offset=manualPosition(c,'百分数 换算')
  assert.equal(offset,2300)
  assert.match(c.text.slice(offset,offset+90),/百分数/)
  assert.equal(manualPosition(c,''),0)
  assert.equal(manualPosition(c,'目录名字'),0)
  assert.equal(manualPosition(c,'前'),0)
})

test('批次增量落库只读索引两端，任一旧行的模型、连接或维度不兼容都拒绝写入', async t=>{
  const {repo,store,s,book,key,batch,answer}=await indexDB(t)
  const first={pieces:batch.pieces.slice(0,2),tokens:2}
  const next={pieces:batch.pieces.slice(2),tokens:1}
  const tail={...answer,values:answer.values.slice(2)}
  repo.saveVectors(s,key,first,{...answer,values:answer.values.slice(0,2)})
  const change=store.db.prepare('UPDATE semantic SET binding=?,dimension=?,model=? WHERE chunk_id=?')
  for(const bad of [[key,1,'E-v2'],[key,3,'E-v2'],[key,2,'other'],[key,2,'0'],['wrong',2,'E-v2'],['!',2,'E-v2']]){
    change.run(...bad,first.pieces[1].id)
    assert.throws(()=>repo.saveVectors(s,key,next,tail),/模型或维度/)
    assert.equal(store.readers,0)
    assert.equal(store.db.prepare('SELECT count(*) AS n FROM semantic').get().n,2)
  }
  change.run(key,2,answer.model,first.pieces[1].id)
  repo.writeModels({...book,paused:true})
  assert.throws(()=>repo.saveVectors(s,key,next,tail),/暂停/)
  repo.writeModels(book)
  const prior=store.querySqlSync.bind(store)
  let metadata=0
  store.querySqlSync=(sql,params)=>{
    if(sql.includes('FROM semantic')){
      assert.match(sql,/ORDER BY .* LIMIT 1$/)
      metadata++
    }
    return prior(sql,params)
  }
  repo.saveVectors(s,key,next,tail)
  assert.equal(metadata,2)
  store.querySqlSync=prior
  assert.equal(repo.vectorState(s.id,key).ready.size,3)
})

test('只清理选中资料的索引，其他空间、同空间另一份资料和原文均可继续使用',async t=>{
  const {repo,s,key,batch,answer}=await indexDB(t)
  repo.saveVectors(s,key,batch,answer)
  const other={...s,id:'separate'}
  repo.save(other)
  repo.saveVectors(other,key,batch,answer)
  const inspect=()=>repo.inspectVectors(s,key,()=>true,()=>{})
  assert.deepEqual(await inspect(),{eligible:3,checked:3,invalid:0,mixed:false,interrupted:false,unavailable:false})
  const doc=s.sources[0].id
  repo.clearVectors(s.id,doc)
  const remaining=repo.vectorState(s.id,key)
  assert.equal(remaining.ready.size,1)
  assert.equal(v.vectorPlan(s,doc,remaining,16384,1).count,2)
  assert.equal(v.vectorPlan(s,s.sources[1].id,remaining,16384,1).count,0)
  assert.deepEqual(await inspect(),{eligible:3,checked:1,invalid:0,mixed:false,interrupted:false,unavailable:false})
  assert.deepEqual(repo.read(s.id),s)
  assert.equal(repo.vectorState(other.id,key).ready.size,3)
  repo.clearVectors(s.id,'no-match')
  assert.equal(repo.vectorState(s.id,key).ready.size,1)
  repo.clearVectors(s.id)
  assert.equal((await inspect()).checked,0)
  assert.equal(repo.vectorState(other.id,key).ready.size,3)
})

test('索引诊断逐页检查位置、编码和模型一致性，不暴露服务信息，不修复、不请求',async t=>{
  const {repo,s,key,store,answer,batch}=await indexDB(t)
  repo.saveVectors(s,key,batch,answer)
  const inspect=()=>repo.inspectVectors(s,key,()=>true,()=>{})
  store.db.exec("UPDATE semantic SET encoded='7f7f' WHERE rowid=1; UPDATE semantic SET start_at=1 WHERE rowid=2; UPDATE semantic SET model='other-private' WHERE rowid=3")
  const result=await inspect()
  assert.deepEqual(result,{eligible:3,checked:3,invalid:2,mixed:true,interrupted:false,unavailable:false})
  assert.doesNotMatch(JSON.stringify(result),/example|private|E-v2|7f7f/)
  assert.throws(()=>repo.vectorState(s.id,key),/索引不一致/)
  assert.deepEqual(await inspect(),result)
  assert.equal((await repo.inspectVectors(s,key,()=>false,()=>{})).interrupted,true)
  store.db.exec("UPDATE semantic SET model='E-v2',start_at=0,encoded='007f'")
  assert.equal((await inspect()).invalid,0)
  assert.equal((await inspect()).mixed,false)
  for (const encoded of ['ffff','fg00','7f','00ff','000000','zzfe','807f']) {
    store.db.prepare('UPDATE semantic SET encoded=? WHERE rowid=3').run(encoded)
    assert.equal((await inspect()).invalid,1,encoded)
  }
  store.db.exec("UPDATE semantic SET encoded='7ffe',binding='not-active' WHERE rowid=3")
  assert.equal((await inspect()).mixed,true)
  store.db.exec("DROP TABLE semantic")
  assert.equal((await inspect()).unavailable,true)
})

test('长段切分与诊断使用相同字符边界，跨页中止无过读，缺段仅计入待建',async t=>{
  const {repo,s,key}=await indexDB(t)
  const paragraphs=Array(142).fill('讲义')
  paragraphs[0]='段'.repeat(599)+'🌊'+'补充'.repeat(230)
  lib.addSource(s,lib.analyzeSource('补充讲义','md','9'.repeat(64),4000,[paragraphs.join('\n\n')]))
  repo.save(s)
  const doc=s.sources.at(-1).id
  const build=()=>v.vectorPlan(s,doc,repo.vectorState(s.id,key),16384,10)
  let pending
  while ((pending=build()).count){
    for(const b of pending.batches)repo.saveVectors(s,key,b,v.decodeVectors(response(b.pieces.map(()=>[-0.4,0.2])),b.pieces.length))
  }
  const progress=[]
  const partial=await repo.inspectVectors(s,key,()=>!progress.length,n=>progress.push(n))
  assert.equal(partial.interrupted,true)
  assert.equal(partial.checked,64)
  assert.deepEqual(progress,[64])
  const full=await repo.inspectVectors(s,key,()=>true,()=>{})
  assert.equal(full.checked,143)
  assert.equal(full.eligible,146)
  assert.equal(full.invalid,0)
  assert.equal(full.interrupted,false)
})

test('数百道仅换数字的文字题不会挤掉教材讲解，保留首个精确命中和可手选变式',()=>{
  const s=newSpace()
  const intro='百分数用来描述部分占整体的比例。写成百分数前，先找出非零的整体，再用部分除以整体。分数和小数之间可以相互换算。'
  const rows=Array.from({length:499},(_,n)=>
    '训练记录第 '+(n+1)+' 段。全班有 '+(101+n)+' 人，喜欢阅读的同学有 '+(n+1)+' 人，如何用百分数说明部分与整体的比例？')
  lib.addSource(s,lib.analyzeSource('讲义','md','d'.repeat(64),165,[intro]))
  lib.addSource(s,lib.analyzeSource('习题册','md','e'.repeat(64),66000,[rows.join('\n\n')]))
  const query='统计基础 图中深色区域占整体的百分之几？〔题图〕 所有百分数都小于 100%。 25% 化为最简分数是 ___。 0.25 等于下列哪个百分数？'
  for (const vector of [[],[1,0]]){
    const search=new v.VectorSearch(s,'',query,vector)
    if(vector.length)for(const c of s.chunks.slice(1))search.add(c.id,c.source,0,v.packVector(vector))
    const hits=search.results()
    assert.equal(hits.length,30)
    assert.ok(hits.slice(0,2).some(h=>h.chunk.text===intro))
    assert.equal(new Set(hits.map(h=>h.chunk.id)).size,hits.length)
    const selected=v.recommendedPicks(hits)
    assert.equal(selected.length,2)
    assert.ok(selected.some(p=>p.id===s.chunks[0].id))
    assert.ok(hits.slice(2).every(h=>h.chunk.text.includes('喜欢阅读')))
  }
  const precise=new v.VectorSearch(s,'','训练记录第 424 段')
  assert.equal(precise.results()[0].chunk.text,rows[423])
  const single=new v.VectorSearch(s,s.sources[1].id,query)
  assert.equal(v.recommendedPicks(single.results()).length,1)
  assert.ok(single.results().length>1)
})

test('仅调整长文字题排序，保留不同条件、公式、年份和大小写',()=>{
  const texts=['当全班有 120 人，其中视力正常的人数为 50 人，如何求占比？',
    '当全班有 100 人，其中视力正常的人数为 18 人，如何求占比？',
    '当全班有 100 人，其中视力正常的人数为 18 人，如何求剩余人数？',
    'X=5+4？','X=5-4？','x=5-4？',
    '备考范围在 2025 年 1 月发生变更。请使用学校正式大纲。',
    '备考范围在 2026 年 1 月发生变更。请使用学校正式大纲。']
  const s=newSpace()
  lib.addSource(s,lib.analyzeSource('手册','md','f'.repeat(64),360,[texts.join('\n\n')]))
  const hits=s.chunks.map(chunk=>({chunk,offset:0,similarity:1,lexical:true}))
  const indices=(items)=>v.recommendedPicks(items).map(p=>s.chunks.findIndex(c=>c.id===p.id))
  assert.deepEqual(indices(hits.slice(0,3)),[0,2])
  assert.deepEqual(indices(hits.slice(3,6)),[3,4,5])
  assert.deepEqual(indices(hits.slice(6)),[6,7])
})
