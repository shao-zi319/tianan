import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'

const root='../entry/src/main/ets/domain/'
const {newSpace,newTopic}=await import(root+'Types.ets')
const {checkLocal,localReport}=await import(root+'Diagnostics.ets')

const secret='不应出现在报告中的密钥 https://private.invalid/abcdef'
function fixture(raw=secret) {
  const t=newTopic(raw)
  t.source='valid'
  t.extraSources=['unlinked']
  const s=newSpace(undefined,[t])
  s.title=raw
  s.sources=[{id:raw,digest:'a'.repeat(64),size:7,name:raw,archived:false,warnings:[raw]},
    {id:'duplicate',digest:'a'.repeat(64),size:7,name:raw,archived:true,warnings:[]}]
  s.chunks=[{id:'valid',source:raw,text:raw,hash:'b'.repeat(64)},
    {id:'unlinked',source:'lost',text:raw,hash:'b'.repeat(64)},{id:'blank',source:raw,text:' '}]
  s.questions=[{key:raw,citation:'blank',stem:raw,stemImages:[{sha256:'c'.repeat(64),size:4}]}]
  s.papers=[{title:raw,keys:[raw,'missing']}]
  s.sessions=[{items:[{key:raw,verdict:'self'}]}]
  s.notes=[{citation:'valid',content:raw}]
  s.chats=[{citation:'',answer:raw}]
  s.jobs=[{kind:'AI 规划',title:raw,model:raw,batches:[{state:'中断',error:'401 '+raw},{state:'待执行',error:''}]},
    {kind:'AI 出题',batches:[{state:'部分完成',error:raw},{state:'中断',error:'429 '+raw},{state:'已完成',error:''}]}]
  return s
}

test('诊断只显示汇总，不输出任何用户内容、秘钥、内部标识和请求错误',()=>{
  const s=fixture()
  const before=JSON.stringify(s)
  const report=localReport(s)
  assert.equal(report,localReport(fixture('替换后的输入')))
  assert.equal(JSON.stringify(s),before)
  assert.doesNotMatch(report,/private|abcdef|valid|duplicate|401|429|[a-f]{64}/)
  assert.match(report,/资料版本 2，已归档 1，有导入提示 1/)
  assert.match(report,/无归属片段 1，空正文 1，未存指纹 1/)
  assert.match(report,/资料引用 4，无法定位 2/)
  assert.match(report,/失效题目引用 1/)
  assert.match(report,/待自评 1/)
  assert.match(report,/鉴权 1/)
  assert.match(report,/限流 1，输出校验 1/)
  assert.match(localReport(),/尚未创建/)
})

test('附件按指纹去重，分别统计不符、读失败、旧片段和正文偏差',async()=>{
  const s=fixture(),events=[]
  const check=await checkLocal(s,{
    file:async (digest,size)=>{if(size===7)throw Error(secret);return false},
    piece:async r=>r.id==='valid',proceed:()=>true,progress:(a,b)=>events.push([a,b])
  })
  assert.deepEqual(check,{planned:2,checked:2,inconsistent:1,unavailable:1,
    pieces:2,hashed:2,changed:1,unsupported:0,interrupted:false})
  assert.deepEqual(events,[[0,4],[1,4],[2,4],[4,4]])
  assert.doesNotMatch(localReport(s,check),/private|abcdef/)
  assert.match(localReport(s,check),/正文已查 2 \/ 2，指纹不符 1/)
})

test('停止后不再读取，冲突和非法指纹先于文件读取被拦截',async()=>{
  const s=fixture()
  let read=0
  const reader={file:async()=>{read++;return true},proceed:()=>read===0,progress:()=>{}}
  const partial=await checkLocal(s,reader)
  assert.equal(partial.interrupted,true)
  assert.equal(partial.checked,1)
  assert.match(localReport(s,partial),/仅列已查部分/)
  reader.proceed=()=>true
  s.sources[1].size=12
  await assert.rejects(checkLocal(s,reader))
  s.sources[1].digest='../'+secret
  await assert.rejects(checkLocal(s,reader))
  assert.equal(read,1)
  assert.match(localReport(s),/附件清单异常/)
})

test('本地诊断检查补充依据、摘要、任务和命中位置，向量报告仅含聚合数量',async()=>{
  const s=fixture()
  s.chunks[0].text='🌊样例'
  s.notes[0].support={id:'valid',offset:1}
  s.questions[0].support={id:'valid',offset:2}
  s.notes[0].trace=[{turn:1,citation:'valid',offset:3},{turn:2,citation:'valid',offset:4}]
  Object.assign(s.jobs[0].batches[0],{citation:'valid',offsets:[0,7],extraCitations:['valid'],support:{id:'lost',offset:0}})
  const check=await checkLocal(s,{file:async()=>true,piece:async()=>true,proceed:()=>true,progress:()=>{}})
  check.index={eligible:4,checked:2,invalid:1,mixed:true,interrupted:false,unavailable:false,model:secret}
  const report=localReport(s,check)
  assert.match(report,/资料引用 11，无法定位 6/)
  assert.match(report,/可索引 4 段，已查本机向量 2 条，位置或编码异常 1/)
  assert.match(report,/模型或维度不一致/)
  assert.doesNotMatch(report,/private|abcdef|valid|duplicate|401|429|[a-f]{64}/)
  check.index.interrupted=true
  assert.match(localReport(s,check),/索引 · 已停止/)
  check.index.unavailable=true
  assert.match(localReport(s,check),/索引 · 无法完整读取/)
})
