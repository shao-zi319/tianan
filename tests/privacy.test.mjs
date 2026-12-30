import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {registerHooks} from 'node:module'

const {validPin,pinRecord,verifyPin}=await import('../entry/src/main/ets/domain/PinPolicy.ets')
const value='007921'
test('PIN 只接受六位数字，保留前导零并拒绝损坏的凭据',()=>{
  assert(validPin(value))
  for(const v of ['12345','1234567','x23456','12345 ','１２３４５６']) assert(!validPin(v))
  assert.throws(()=>verifyPin(new Uint8Array(6),value,10))
  assert(verifyPin(pinRecord(value),value,10).allowed)
})

test('五次失败后倒计时保留在安全资产记录内，成功验证后清零',()=>{
  const bytes=pinRecord(value)
  for(let i=1;i<=5;i++) assert.equal(verifyPin(bytes,'000000',100).remaining,5-i)
  const restarted=bytes.slice()
  assert.deepEqual(verifyPin(restarted,value,101),{allowed:false,wait:60,remaining:0})
  assert.equal(verifyPin(restarted,value,60099).wait,1)
  assert(verifyPin(restarted,value,60100).allowed)
  assert.equal(verifyPin(restarted,'000000',60200).remaining,4)
  assert.equal(verifyPin(restarted,value,60300).remaining,5)
})

// Replace only the native calls. The marker order, asset lifetime, persisted
// attempts, interrupted writes and failed activation exercise the real service.
let stored, reads=0, fail=false, removeFail=false
const flags=new Set()
const device={
  fs:{accessSync:path=>flags.has(path),OpenMode:{CREATE:1,WRITE_ONLY:2},
    openSync:path=>flags.add(path),closeSync:()=>{},unlinkSync:path=>flags.delete(path)},
  asset:{Tag:{ALIAS:0,SECRET:1,ACCESSIBILITY:2,SYNC_TYPE:3,CONFLICT_RESOLUTION:4,RETURN_TYPE:5},
    Accessibility:{DEVICE_UNLOCKED:2},SyncType:{NEVER:0},ConflictResolution:{OVERWRITE:0},ReturnType:{ALL:0},
    add:async item=>{assert.equal(item.get(2),2);assert.equal(item.get(3),0);stored=item.get(1).slice()},
    query:async()=>{reads++; if(fail) throw Error('secure asset unavailable');return [new Map([[1,stored.slice()]])]},
    remove:async()=>{stored=undefined},
    removeSync:()=>{if(removeFail) throw Error();stored=undefined},
    update:async(_,patch)=>{stored=patch.get(1).slice()}}
}
globalThis.pinTest=device
const modules=new Map([
  ['@ohos.security.asset','export default globalThis.pinTest.asset'],
  ['@kit.CoreFileKit','export const fileIo=globalThis.pinTest.fs'],
  ['./Files','export const context=()=>({filesDir:"sandbox"}),encode=v=>new TextEncoder().encode(v)']
])
registerHooks({resolve(specifier,context,next){
  if(context.parentURL?.endsWith('/PrivacyProtection.ets')&&modules.has(specifier))
    return {url:'data:text/javascript,'+encodeURIComponent(modules.get(specifier)),shortCircuit:true}
  return next(specifier,context)
}})
const service=await import('../entry/src/main/ets/services/PrivacyProtection.ets')
test('首次启动不查询安全资产，启用被打断或读回失败时不落锁，后台遮挡保持独立',async()=>{
  const active=()=>true
  assert(!service.lockEnabled())
  assert(!service.maskEnabled())
  assert.equal(reads,0)
  service.setMask(true)
  fail=true
  await assert.rejects(service.enablePin(value,active))
  assert(!stored)
  assert(!service.lockEnabled())
  fail=false
  assert.equal(await service.enablePin(value,()=>false),false)
  assert(!stored)
  assert(!service.lockEnabled())
  await service.enablePin(value,active)
  assert(service.lockEnabled())
  await assert.rejects(service.enablePin('555555',active))
  assert(!(await service.authenticate('222222',true,active)).allowed)
  assert(service.lockEnabled())
  assert.equal(stored[6],1)
  await service.authenticate(value,true,()=>false)
  assert(service.lockEnabled())
  fail=true
  await assert.rejects(service.authenticate(value,true,active))
  assert(service.lockEnabled())
  fail=false
  removeFail=true
  await assert.rejects(service.authenticate(value,true,active))
  assert(service.lockEnabled())
  removeFail=false
  await service.authenticate(value,true,active)
  assert(!service.lockEnabled())
  assert(!stored)
  assert(service.maskEnabled())
  service.setMask(false)
  assert.equal(flags.size,0)
})
