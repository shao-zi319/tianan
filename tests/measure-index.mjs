// Deterministic, local-only measurement. Uses the app's SQL and search logic on real in-memory SQLite.
// No model/API, disk latency, ArkUI rendering, text extraction, or study-space usage writes are included.
import './ark-loader.mjs'
import { registerHooks } from 'node:module'
import assert from 'node:assert/strict'
import { performance } from 'node:perf_hooks'
import { TestStore } from './sqlite-driver.mjs'

registerHooks({ resolve(spec, ctx, next) {
  if (['@kit.ArkData', '@kit.AbilityKit'].includes(spec)) {
    return { url: new URL('./sqlite-driver.mjs', import.meta.url).href, shortCircuit: true }
  }
  return next(spec, ctx)
} })
const { StudyRepository } = await import('../entry/src/main/ets/services/StudyRepository.ets')
const { modelBook, profile, embeddingKey, registerProfile, validatedProfile } = await import('../entry/src/main/ets/domain/Model.ets')
const { newSpace } = await import('../entry/src/main/ets/domain/Types.ets')
const { addSource, analyzeSource } = await import('../entry/src/main/ets/domain/Library.ets')
const { VectorSearch } = await import('../entry/src/main/ets/domain/Embeddings.ets')

const ms = n => +n.toFixed(2)
function measure(fn) {
  const start=performance.now()
  fn()
  return ms(performance.now()-start)
}
function median(fn) {
  fn()
  return Array.from({length:7},()=>measure(fn)).sort((a,b)=>a-b)[3]
}

async function run(count) {
  const store=new TestStore()
  try {
    const repo=new StudyRepository()
    await repo.open({store})
    const config=validatedProfile({...profile(),embedding:true, label:'synthetic',model:'test-1536',
      endpoint:'https://models.example.org/v1'})
    const models=registerProfile(modelBook(),config)
    repo.writeModels(models)
    const key=embeddingKey(models)
    const s=newSpace()
    // The only exact answer is at the end of the second file.
    for(let doc=0;doc<2;doc++){
      const text=Array.from({length:count/2},(_,i)=>'本地样例 '+doc+' 第 '+i+' 段。'+
        (doc&&i===count/2-1?'算术平均数等于总量除以个数。':'百分数描述部分占非零整体的比例。')).join('\n\n')
      addSource(s,analyzeSource('分册'+doc+'.md','md',String(doc+1).repeat(64),Buffer.byteLength(text),[text]))
    }
    repo.save(s)
    assert.equal(s.chunks.length,count)
    const exact=Array.from({length:1536},(_,i)=>Math.sin(0.2+i))
    const miss=exact.map(x=>-x)
    const pieces=s.chunks.map(c=>({id:c.id,source:c.source,offset:0,text:c.text}))
    const last=pieces.at(-1)
    const build=measure(()=>{
      for(let i=0;i<count;i+=8){
        const rows=pieces.slice(i,i+8)
        repo.saveVectors(s,key,{pieces:rows,tokens:1},
          {values:rows.map(r=>r===last?exact:miss),model:config.model,input:1})
      }
    })
    const read=()=>assert.equal(repo.vectorState(s.id,key).ready.size,count)
    const query=(source)=>{
      const search=new VectorSearch(s,source,'算术平均数',exact)
      let cursor=0, pages=0
      do {
        cursor=repo.vectorPage(s.id,source,key,search,cursor)
        pages++
        assert.ok(pages<=Math.floor(count/96)+1)
      }while(cursor)
      const hits=search.results()
      assert.equal(hits.length,1)
      assert.equal(hits[0].chunk.id,last.id)
      assert.equal(hits[0].lexical,true)
      assert.ok(hits[0].similarity>0.99)
    }
    const ready=median(read)
    const all=median(()=>query(''))
    const file=median(()=>query(last.source))
    assert.equal(store.readers,0)
    const bytes=store.db.prepare('PRAGMA page_count').get().page_count*store.db.prepare('PRAGMA page_size').get().page_size
    return {count,batches:Math.ceil(count/8),build,ready,all,file,bytes}
  } finally {store.close()}
}
console.log('Node',process.version,process.platform,process.arch,'in-memory SQLite, 1536 dimensions, milliseconds. Build once, other times median of 7.')
const rows=[]
for(const n of [500,2000,5000]) rows.push(await run(n))
console.table(rows)
