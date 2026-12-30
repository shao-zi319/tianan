import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { createHash } from 'node:crypto'
const root='../entry/src/main/ets/domain/'
const {newSpace,newGoal,newTopic,newNote,current}=await import(root+'Types.ets')
const {draftPlan,activate}=await import(root+'Planner.ets')
const {info,available,decodePaper,importPaper}=await import(root+'Bank.ets')
const {createSession,choose,finish}=await import(root+'Practice.ets')
const {toRows,fromRows,partsOf}=await import(root+'Rows.ets')
const {parsePackage,parsePayload,PACKAGE_FORMAT}=await import(root+'Integrity.ets')
const {analyzeSource,addSource,searchChunks,cite,saveNote}=await import(root+'Library.ets')
const hash=t=>createHash('sha256').update(t).digest('hex')
function packageOf(){
  const t=newTopic('平均值')
  const s=newSpace(newGoal('复习'),[t])
  const material='# 数据处理\n\n一次测量无法反映离散程度。\n\n$$\na\\over b\n\n$$'
  const draft=analyzeSource('读我.md','md',hash(material),Buffer.byteLength(material),[material])
  addSource(s,draft)
  const citation=draft.chunks[0].id
  t.source=citation
  const d=decodePaper(readFileSync(new URL('../标准题库示例.md', import.meta.url),'utf8'))
  importPaper(s,d,{...info(t.id),citation})
  const p=draftPlan(s,current(s))
  activate(s,current(s),p)
  const qs=available(s)
  const r=createSession(s,qs,'练习','刷题',true)
  choose(r,qs[0],r.items[0],1)
  finish(s,r)
  saveNote(s,{...newNote(t.id,citation),title:'标题',body:'原文与补充'})
  return {space:s,files:[{digest:draft.source.digest,size:draft.source.size,base64:Buffer.from(material).toString('base64')}]}
}
test('存储行往返，包含代理对、计划、勾选记录和来源的完整备份',()=>{
  const p=packageOf()
  const s=p.space
  assert.deepEqual(fromRows(toRows(s)),s)
  const raw=JSON.stringify(p)
  assert.deepEqual(parsePayload(raw),p)
  const pkg={format:PACKAGE_FORMAT,schema:1,sha256:hash(raw),payload:raw}
  assert.deepEqual(parsePackage(JSON.stringify(pkg)),pkg)
  const text='a'.repeat(63999)+'💡'.repeat(70000)
  const parts=partsOf(text)
  assert.equal(parts.map(v=>Buffer.from(v).toString()).join(''),text)
})
test('异常备份不会触发外部路径或联网，不接收未知字段与重复引用',()=>{
  for (const damage of [
    p=>p.space.id='../outside',
    p=>p.space.apiKey='DUMMY',
    p=>p.space.sessions[0].items[0].ink='https://invalid.example/demo',
    p=>p.space.questions.push(p.space.questions[0]),
    p=>p.space.versions[0].topics[0].requires.push('missing'),
    p=>p.space.sessions[0].items[0].picked=[900],
    p=>p.files[0].digest='../temp',
    p=>p.files.pop(),
    p=>p.files.push(p.files[0]),
    p=>p.space.sessions[0].items[0].key='missing',
    p=>p.space.questions[0].verified=false,
    p=>p.space.papers[0].keys.push('fake'),
    p=>p.space.chunks=[],
    p=>p.space.sessions[0].items[0].key=null
  ]) {
    const p=packageOf()
    damage(p)
    assert.throws(()=>parsePayload(JSON.stringify(p)))
  }
  assert.throws(()=>parsePackage('{"schema":99}'))
  assert.throws(()=>parsePackage('{"format":"tianan.offline","schema":99,"sha256":"'+'f'.repeat(64)+'","payload":"x"}'))
})
test('资料段落检索保留完整公式；替换资料不串页；扫描页不伪造正文',()=>{
  const {space:s}=packageOf()
  const old=s.chunks[0].id
  assert.equal(searchChunks(s,'测量 离散').length,1)
  assert.equal(searchChunks(s,'$$')[0].text,'$$\na\\over b\n\n$$')
  const next=analyzeSource('二版.pdf','pdf','a'.repeat(64),999,['','第二页有数据','\uFFFD'])
  addSource(s,next,s.sources[0].id)
  assert.match(cite(s,old),/历史版本/)
  assert.equal(searchChunks(s,'测量').length,0)
  assert.equal(next.source.warnings.length,2)
  assert.equal(searchChunks(s,'数据')[0].page,2)
  assert.throws(()=>addSource(s,next))
})

test('改名和归档保留精确引用并禁止恢复内容相同的副本',async()=>{
  const {changeSourceLabel,archiveSource,sourceName}=await import(root+'Library.ets')
  const {space:s}=packageOf(),file=s.sources[0],sentence=s.chunks[1]
  assert.equal(sourceName('资料.pdf.exe','pdf'),'资料.pdf.exe.pdf')
  changeSourceLabel(s,file.id,'题库/测量','课件')
  assert.equal(file.name,'题库_测量.md')
  assert.match(cite(s,sentence.id),/题库_测量.md · v1/)
  archiveSource(s,file.id,true)
  const draft=analyzeSource('另一份.md','md',file.digest,file.size,[sentence.text])
  addSource(s,draft)
  assert.throws(()=>archiveSource(s,file.id,false),/相同/)
  assert.match(cite(s,sentence.id),/历史版本/)
  assert.equal(searchChunks(s,'离散程度').length,1)
})
test('备份拒绝篡改的判分、伪造的笔迹文件头和无效限时',()=>{
  for(const damage of [
    p=>p.space.sessions[0].items[0].verdict='wrong',
    p=>p.space.sessions[0].items[4].ink='data:image/png;base64,iVBORw0KGgo'+'A'.repeat(73),
    p=>p.space.sessions[0].limit=50,
    p=>p.space.sessions[0].items[0].self='正确',
    p=>p.space.sources[0].name='../资料.md'
  ]){
    const p=packageOf()
    damage(p)
    assert.throws(()=>parsePayload(JSON.stringify(p)))
  }
})

test('全文检索与逐字查找一致，懒加载后仍能检索最后一段，切换空间、归档及替换不串页',async()=>{
  const {archiveSource}=await import(root+'Library.ets')
  const s=newSpace(newGoal('阅读'))
  for(let i=0;i<4;i++){
    const pages=Array.from({length:123},(_,j)=>'第 '+i+' 章\n\n'+(j%3?'平均值':'标准差')+' Abc '+j+' 🏝️ '+(i===3&&j===122?'末页':''))
    addSource(s,analyzeSource('文档'+i+'.pdf','pdf',hash(String(i)),200,pages))
  }
  for(const k of ['章','末页','2 章 平均','均值','第 3','abc','第 标准差 ABC','🏝️ 31','不存在','']){
    for(const n of [1,32,55,5000]){
      const words=k.toLowerCase().split(' ')
      const expected=s.chunks.filter(c=>words.every(w=>(c.section+' '+c.text).toLowerCase().includes(w))).slice(0,n)
      assert.deepEqual(searchChunks(s,k,'',n),expected)
    }
  }
  const last=s.sources.at(-1)
  archiveSource(s,last.id,true)
  assert.equal(searchChunks(s,'末页').length,0)
  assert.equal(searchChunks(s,'末页',last.id).length,1)
  addSource(s,analyzeSource('新版.md','md',hash('new'),123,['末页 · 新版']))
  assert.equal(searchChunks(s,'末页')[0].text,'末页 · 新版')
  assert.equal(searchChunks(newSpace(),'末页').length,0)
})
