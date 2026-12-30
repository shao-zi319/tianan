import './ark-loader.mjs'
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
const { newSpace, newTopic, newGoal, current } = await import('../entry/src/main/ets/domain/Types.ets')
const { activate, draftPlan } = await import('../entry/src/main/ets/domain/Planner.ets')
const { analyzeSource, addSource } = await import('../entry/src/main/ets/domain/Library.ets')
const { importPaper, info, decodePaper } = await import('../entry/src/main/ets/domain/Bank.ets')
const { archiveIndex, writeArchive, readArchive } = await import('../entry/src/main/ets/domain/Archive.ets')

const digest = bytes => createHash('sha256').update(new Uint8Array(bytes)).digest('hex')
export const codec = {
  encode: s=>new TextEncoder().encode(s).buffer,
  decode: b=>new TextDecoder('utf8',{fatal:true}).decode(b),
  digest: async bytes=>digest(bytes)
}
export function fixture(size=1024) {
  const topic=newTopic('数据处理')
  const space=newSpace(newGoal('统计资料迁移测试'), [topic])
  const bodies=new Map()
  for (let i=1;i<=3;i++) {
    const name='散布程度-'+i+'.txt'
    const text='第 '+i+' 节。极差为最大值与最小值之差。'
    // Real UTF-8 fixture with trailing whitespace to exercise the original-file path.
    const content=new Uint8Array(size).fill(0x20)
    content.set(new Uint8Array(codec.encode(text)))
    const hash=digest(content.buffer)
    bodies.set(hash,content.buffer)
    addSource(space,analyzeSource(name,'txt',hash,content.byteLength,[text]))
  }
  topic.source=space.chunks[0].id
  const data=readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')
  importPaper(space,decodePaper(data),{...info(topic.id),citation:topic.source})
  activate(space,current(space),draftPlan(space,current(space)))
  return {space,bodies}
}
export async function packed(sample){
  const index=await archiveIndex(sample.space,codec)
  const output=[]
  await writeArchive(index,codec,async f=>sample.bodies.get(f.digest),async block=>{output.push(Buffer.from(block))})
  return {index,output,bytes:Buffer.concat(output)}
}
export async function unpack(bytes,stamp='',visit=async()=>{}){
  let pos=0
  return readArchive(bytes.length,codec,async n=>{
    const start=pos+bytes.byteOffset
    pos+=n
    return bytes.buffer.slice(start,start+n)
  },visit,stamp)
}
if(process.argv[1] && pathToFileURL(process.argv[1]).href===import.meta.url){
  const sample=fixture(12*1048576)
  const {bytes}=await packed(sample)
  mkdirSync('.local/samples',{recursive:true})
  writeFileSync('.local/samples/archive36.tianan',bytes)
  writeFileSync('.local/samples/truncated.tianan',bytes.subarray(0,600))
  console.log('Saved .local/samples/archive36.tianan ('+bytes.length+' bytes) and a truncated test file.')
}
