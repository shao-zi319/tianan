// The last paragraph is the only match for "mean" in the wide synthetic embedding fixture.
// Recreate the same input for the phone and tablet. Never overwrite an unrelated file.
import { mkdirSync, writeFileSync, readFileSync, existsSync } from 'node:fs'
import { createHash } from 'node:crypto'
import assert from 'node:assert/strict'

const rows=Array.from({length:499},(_,n)=>
  '训练记录第 '+(n+1)+' 段。全班有 '+(101+n)+' 人，喜欢阅读的同学有 '+(n+1)+' 人，如何用百分数说明部分与整体的比例？')
rows.push('检索校验第 500 段。求算术平均数时先算所有数值的总和，再除以数据的个数。两次记录为 16 与 20 时，结果是 18。')
const data=Buffer.from(rows.join('\n\n'),'utf8')
const hash=createHash('sha256').update(data).digest('hex')
assert.equal(hash,'1ab5c4209ae01dffb6e2a078afb1059e594219adc30a2dd72a16b0308c9dad21')
const file='.local/TA170-500-26916.md'
mkdirSync('.local',{recursive:true})
if(!existsSync(file)) writeFileSync(file,data,{flag:'wx'})
assert.ok(readFileSync(file).equals(data),'已有文件内容不同，请使用全新的测试目录。')
console.log(file,rows.length,'paragraphs,',data.length,'bytes, SHA256',hash)
