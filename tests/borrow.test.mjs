import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const root='../entry/src/main/ets/domain/'
const {newSpace,newTopic,newGoal,newNote}=await import(root+'Types.ets')
const {available,importPaper,decodePaper,info}=await import(root+'Bank.ets')
const {analyzeSource,addSource}=await import(root+'Library.ets')
const {borrowPreview,borrowPaper}=await import(root+'BorrowPaper.ets')
const {createSession}=await import(root+'Practice.ets')
const {parseDirectory,PACKAGE_FORMAT}=await import(root+'Integrity.ets')
function sample() {
  const t=newTopic('数据处理')
  const src=newSpace(newGoal('个人空间'))
  const dst=newSpace(newGoal('课程练习'),[t])
  const file=analyzeSource('课堂.txt','txt','a'.repeat(64),100,['算术平均值是数据之和除以样本个数。'])
  addSource(src,file)
  const paper=importPaper(src,decodePaper(readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')),info())
  const rows=available(src)
  rows[0].citation=file.chunks[0].id
  rows[1].origin='AI 原创';rows[1].model='mock'
  rows[2].verified=false
  src.excluded.push(rows[3].key)
  src.favorites.push(rows[0].id)
  src.notes.push(newNote())
  createSession(src,[rows[0]],'自测','刷题',true)
  return {src,dst,id:paper.id,t,rows}
}
test('跨计划题库引入不读出原空间的练习、笔记或未核验题，AI 题回到待核验',()=>{
  const {src,dst,id,t}=sample(), before=JSON.stringify(src)
  const preview=borrowPreview(src,dst,id)
  assert.equal(preview.skipped,2)
  assert.equal(preview.originals.length,1)
  assert.deepEqual(preview.suggested,[t.id])
  const p=borrowPaper(src,dst,id,[t.id],false)
  assert.equal(p.keys.length,3)
  assert.equal(available(dst).length,2)
  assert.equal(dst.questions[1].model,'mock')
  assert.deepEqual(dst.questions[0].topics,[t.id])
  assert.equal(dst.questions[0].citation,'')
  for(const key of ['notes','favorites','sessions','sources','chunks']) assert.equal(dst[key].length,0)
  assert.equal(borrowPreview(src,dst,id).repeated,3)
  assert.throws(()=>borrowPaper(src,dst,id,[],false),/没有可以新增/)
  assert.equal(JSON.stringify(src),before)
})
test('引入资料显式授权，引用指向独立副本，原件哈希与备份校验一致',()=>{
  const {src,dst,id,t,rows}=sample()
  assert.throws(()=>borrowPaper(src,src,id,[],true))
  assert.throws(()=>borrowPaper(src,dst,id,['missing'],true))
  borrowPaper(src,dst,id,[t.id],true)
  assert.notEqual(src.sources[0].id,dst.sources[0].id)
  assert.equal(src.sources[0].digest,dst.sources[0].digest)
  assert.notEqual(rows[0].citation,dst.questions[0].citation)
  assert.equal(dst.chunks[0].id,dst.questions[0].citation)
  const d=parseDirectory(JSON.stringify({format:PACKAGE_FORMAT,schema:1,space:dst,files:[{digest:'a'.repeat(64),size:100}]}))
  assert.equal(d.space.sources.length,1)
})
