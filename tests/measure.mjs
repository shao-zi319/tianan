// Host-only synthetic measurements. Numbers exclude ArkUI, SQLite and filesystem I/O.
import './ark-loader.mjs'
import {performance} from 'node:perf_hooks'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
const core='../entry/src/main/ets/domain/'
const {newSpace,newGoal,newTopic,current}=await import(core+'Types.ets')
const {available,coverage,info,importPaper,decodePaper}=await import(core+'Bank.ets')
const {compose,selection,summarize}=await import(core+'Practice.ets')
const {draftPlan,activate,daily}=await import(core+'Planner.ets')
const {addSource,analyzeSource,searchChunks}=await import(core+'Library.ets')
const {studyReport}=await import(core+'Report.ets')

function median(action) {
  const times=[]
  for(let i=0;i<7;i++){
    const start=performance.now()
    action()
    times.push(performance.now()-start)
  }
  return Number(times.sort((a,b)=>a-b)[3].toFixed(2))
}
function bank(count){
  const topics=Array.from({length:100},(_,i)=>newTopic('单元 '+(i+1)))
  const s=newSpace(newGoal('模拟题量 '+count),topics)
  const start=performance.now()
  for(let i=0;i<count;i+=500){
    const questions=Array.from({length:500},(_,k)=>({id:'question_'+(k+i),type:'single',
      stem:'样本 '+(k+i)+'、'+(k+i+1)+'、'+(k+i+3)+' 的极差为？',options:['1','2','3'],answer:['C'],analysis:'最大值减去最小值。'}))
    const d=decodePaper(JSON.stringify({title:'题集 '+i,questions}))
    importPaper(s,d,info())
  }
  const imported=performance.now()-start
  available(s).forEach((q,i)=>{q.topics=[topics[i%topics.length].id]})
  activate(s,current(s),draftPlan(s,current(s)))
  assert.equal(coverage(s).reduce((n,row)=>n+row.ready,0),count)
  assert.equal(compose(s,selection('综合',20)).length,20)
  assert.equal(studyReport(s).sample,0)
  return {count,importMs:+imported.toFixed(2),coverageMs:median(()=>coverage(s)),
    masteryMs:median(()=>summarize(s)),agendaMs:median(()=>daily(s)),
    reportMs:median(()=>studyReport(s)),examMs:median(()=>compose(s,selection('综合',20)))}
}
function search(count){
  const s=newSpace()
  const paras=Array.from({length:count},(_,i)=>('第 '+i+' 段涉及离散程度。'+'极差、中位数、平均值。'.repeat(10)))
  paras[count-1]+='最后一段的独特标识'
  const text=paras.join('\n\n')
  const hash=createHash('sha256').update(text).digest('hex')
  addSource(s,analyzeSource('合成资料.txt','txt',hash,Buffer.byteLength(text),[text]))
  const query='独特标识'
  const start=performance.now()
  const found=searchChunks(s,query)
  const cold=performance.now()-start
  assert.equal(found.length,1)
  assert.equal(found[0].id,s.chunks.at(-1).id)
  return {paragraphs:count,chunks:s.chunks.length,coldMs:+cold.toFixed(2),warmMs:median(()=>searchChunks(s,query))}
}
console.log('Node',process.version,process.platform,process.arch,'milliseconds, median of 7 except imports and cold queries')
console.table([500,2000,5000].map(bank))
console.table([500,2000,5000].map(search))

const {VectorSearch,packVector,vectorPlan,blankIndex}=await import(core+'Embeddings.ets')
function mixed(count){
  const s=newSpace()
  const paragraphs=Array.from({length:count},(_,i)=>'本机资料第 '+i+' 段。'+
    (i===count-1?'平均数是总和除以数据的个数。':'比例计算需要先确定非零的整体，再用部分除以整体。'))
  const text=paragraphs.join('\n\n')
  addSource(s,analyzeSource('检索基准.md','md','b'.repeat(64),Buffer.byteLength(text),[text]))
  assert.equal(s.chunks.length,count)
  const vector=Array.from({length:1536},(_,i)=>Math.sin(i+0.2))
  const other=vector.map(n=>-n)
  const packed=packVector(vector),miss=packVector(other)
  const run=()=>{
    const query=new VectorSearch(s,'','平均数',vector)
    for(const [i,c] of s.chunks.entries()) query.add(c.id,c.source,0,i===count-1?packed:miss)
    const hits=query.results()
    assert.equal(hits[0].chunk.id,s.chunks.at(-1).id)
    assert.equal(hits[0].lexical,true)
    assert.ok(hits[0].similarity>0.99)
  }
  run()
  return {paragraphs:count,dimensions:vector.length,encodedBytes:count*packed.length,
    previewMs:median(()=>vectorPlan(s,'',blankIndex(),16384,10)),mixedMs:median(run)}
}
console.log('Synthetic embeddings, CPU-only scoring from packed values in memory. Excludes API, SQLite and UI.')
console.table([500,2000,5000].map(mixed))
