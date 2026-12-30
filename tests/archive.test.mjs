import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import {codec,fixture,packed,unpack} from './archive-fixture.mjs'
const { archiveIndex, writeArchive, readArchive, ARCHIVE_LIMIT } = await import('../entry/src/main/ets/domain/Archive.ets')
const { parseDirectory } = await import('../entry/src/main/ets/domain/Integrity.ets')

test('分块备份逐件读写 36 MiB 原件，清单、哈希、引用和题目往返一致',async()=>{
  const sample=fixture(12*1048576)
  const {index,output,bytes}=await packed(sample)
  assert.equal(bytes.length,index.size)
  assert.deepEqual(output.slice(2).map(b=>b.length),[12582912,12582912,12582912])
  const visited=[]
  const data=await unpack(bytes,'',async(s,f,b)=>{
    assert.equal(s.id,sample.space.id)
    visited.push(f.digest)
    assert.deepEqual(Buffer.from(b),Buffer.from(sample.bodies.get(f.digest)))
  })
  assert.deepEqual(data.directory.space,sample.space)
  assert.deepEqual(visited,Array.from(sample.bodies.keys()))
  assert.equal(data.stamp,await codec.digest(index.body))
})

test('分块备份拒绝预览后替换、篡改、截断、尾部数据及超限文件',async()=>{
  const {bytes,index}=await packed(fixture())
  const ref=await unpack(bytes)
  assert.equal((await unpack(bytes,ref.stamp)).stamp,ref.stamp)
  await assert.rejects(unpack(bytes,'0'.repeat(64)),/改变/)
  for(const offset of [0,18,index.header.byteLength+15,bytes.length-1]){
    const changed=Buffer.from(bytes)
    changed[offset]^=1
    await assert.rejects(unpack(changed))
  }
  for(const invalid of [bytes.subarray(0,8),bytes.subarray(0,-2),Buffer.concat([bytes,Buffer.from('x')])]){
    await assert.rejects(unpack(invalid))
  }
  await assert.rejects(readArchive(ARCHIVE_LIMIT+1,codec,async()=>assert.fail(),async()=>assert.fail()),/512/)
  await assert.rejects(writeArchive(index,codec,async()=>new ArrayBuffer(10),async()=>{}),/校验失败/)
})

test('分块清单没有可写路径字段，拒绝重复、缺失、超限和伪造附件',async()=>{
  const {space}=fixture()
  const {body}=await archiveIndex(space,codec)
  for(const mutate of [
    d=>{d.files[0].path='../unexpected'},
    d=>{d.files[0].size++},
    d=>{d.files[0].digest='bad'},
    d=>{d.files.push(d.files[0])},
    d=>{d.files.pop()},
    d=>{d.schema++},
    d=>{d.space.extraSettings={}},
    d=>{d.files[0].size=d.space.sources[0].size=16777217}
  ]){
    const d=JSON.parse(codec.decode(body))
    mutate(d)
    assert.throws(()=>parseDirectory(JSON.stringify(d)))
  }
})
