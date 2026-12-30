import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { registerHooks, stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { createCipheriv, createDecipheriv, createHash, pbkdf2Sync, randomBytes } from 'node:crypto'

// Run the production file, KDF and envelope code. Only platform services are replaced.
// Node's standard crypto library supplies the SDK adapter. No files or passwords go to disk.
const root='../entry/src/main/ets/'
const {newSpace,newGoal}=await import(root+'domain/Types.ets')
const {addSource,analyzeSource}=await import(root+'domain/Library.ets')
const {MAX_BACKUP}=await import(root+'domain/Integrity.ets')
const hash=bytes=>createHash('sha256').update(new Uint8Array(bytes)).digest('hex')
const encode=s=>new TextEncoder().encode(s)
const decode=bytes=>new TextDecoder('utf8',{fatal:true}).decode(bytes)
const log={writes:[],stores:[],buffers:[],clears:0,decodes:0,keys:0}
const blobs=new Map()
let unsupported=''
let selected
globalThis.canIUse=cap=>!unsupported||!cap.endsWith(unsupported)
const cryptoFramework={
  CryptoMode:{ENCRYPT_MODE:1,DECRYPT_MODE:2},
  createRandom:()=>({generateRandom:n=>({data:new Uint8Array(randomBytes(n))})}),
  createKdf(name){
    assert.equal(name,'PBKDF2|SHA256')
    return {generateSecret({algName,password,salt,iterations,keySize}){
      assert.equal(algName,'PBKDF2')
      const data=pbkdf2Sync(password,salt,iterations,keySize,'sha256')
      log.buffers.push(password,data)
      log.keys++
      return {data}
    }}
  },
  createSymKeyGenerator(name){
    assert.equal(name,'AES256')
    return {convertKey:({data})=>({bytes:Buffer.from(data),clearMem(){this.bytes.fill(0);log.clears++}})}
  },
  createCipher(name){
    assert.equal(name,'AES256|GCM|NoPadding')
    let cipher,encrypt
    return {
      init(mode,key,params){
        assert.equal(params.algName,'GcmParamsSpec')
        encrypt=mode===1
        cipher=(encrypt?createCipheriv:createDecipheriv)('aes-256-gcm',key.bytes,params.iv.data)
        cipher.setAAD(params.aad.data)
        if(!encrypt)cipher.setAuthTag(params.authTag.data)
      },
      update({data}){
        const out=cipher.update(data)
        log.buffers.push(encrypt?data:out)
        return {data:out}
      },
      doFinal({data}){
        const out=Buffer.concat([cipher.update(data),cipher.final(),...(encrypt?[cipher.getAuthTag()]:[])])
        log.buffers.push(encrypt?data:out)
        return {data:out}
      }
    }
  }
}
const platform={
  '@kit.CryptoArchitectureKit':{cryptoFramework},
  '@kit.ArkTS':{util:{Base64Helper:class {
    encodeToString(data){return Buffer.from(data).toString('base64')}
    decode(text){return new Uint8Array(Buffer.from(text,'base64'))}
  }}},
  '@kit.CoreFileKit':{fileIo:{}},
  './ArchiveFiles':{
    saveArchive:s=>{log.writes.push({name:'archive.tianan',space:s});return true},
    openArchive:()=>({directory:{space:selected.space,files:[]},stamp:'valid'})
  },
  './Files':{
    encode,decode:bytes=>{log.decodes++;return decode(bytes)},
    saveBytes:(name,bytes)=>{log.writes.push({name,bytes});return true},
    saveText:(name,text)=>{log.writes.push({name,bytes:encode(text).buffer});return true},
    selectFiles:()=>[{name:selected.name,uri:'memory'}],
    loadBytes:(uri,n)=>{
      const b=uri==='memory'?selected.bytes:blobs.get(uri)
      assert.ok(b.byteLength<=n)
      return b
    },
    storeBlob:(digest,b)=>{log.stores.push({digest,b})},
    sha256:hash,blobPath:key=>key,checkRoom(){},MIB:1048576,imageInfo(){},context(){}
  }
}
globalThis.backupKit=platform
registerHooks({
  resolve(specifier,context,next){
    if(Object.hasOwn(platform,specifier)){
      const code='export const {'+Object.keys(platform[specifier]).join(',')+'}=globalThis.backupKit['+JSON.stringify(specifier)+']'
      return {shortCircuit:true,url:'data:text/javascript,'+encodeURIComponent(code)}
    }
    return next(specifier,context)
  }
})
const {sealBackup,unsealBackup,MAX_ENCRYPTED}=await import(root+'services/EncryptedBackup.ets')
const {backupText,exportBackup,readBackup,readEncryptedBackup,restoreBackup}=await import(root+'services/Backup.ets')
const password='资料还原测试专用-📚-007'
const title='仅合成空间中的私有标题'
const magic=Buffer.from('Tianan-Offline-Encrypted/1\n')
function checkCleared(){
  assert.equal(log.clears,log.keys)
  for(const bytes of log.buffers.splice(0))assert.ok(bytes.every(x=>x===0))
}

test('旧包仍默认逐份写入，可选 JSON，选择旧包不弹解锁提示',async()=>{
  const s=newSpace(newGoal(title))
  const unexpected=()=>assert.fail('旧包不应要求密码')
  await exportBackup(s)
  selected=log.writes.pop()
  assert.equal((await readBackup(unexpected)).space.title,title)
  await exportBackup(s,true)
  selected=log.writes.pop()
  assert.match(selected.name,/\.tianan\.json$/)
  assert.deepEqual((await readBackup(unexpected)).space,s)
})

test('加密备份跨多个块往返，先校验预览，确认恢复时才写入附件，原空间保留',async()=>{
  const s=newSpace(newGoal(title+'\uFFFD'))
  const text='# 模拟附件\n'+'样例文字\n'.repeat(35000)
  const bytes=encode(text).buffer
  const digest=hash(bytes)
  blobs.set(digest,bytes)
  addSource(s,analyzeSource('讲义.md','md',digest,bytes.byteLength,[text]))
  await exportBackup(s,false,password)
  selected=log.writes.pop()
  assert.match(selected.name,/\.tiananx$/)
  assert.ok(!selected.name.includes(title))
  assert.ok(!Buffer.from(selected.bytes).includes(title))
  assert.ok(!(await unsealBackup(selected.bytes,password)).includes('\uFFFD'))
  let uri=''
  assert.equal(await readBackup(value=>{uri=value}),undefined)
  assert.equal(uri,'memory')
  const preview=await readEncryptedBackup(uri,password)
  assert.deepEqual(preview.space,s)
  assert.equal(log.stores.length,0)
  const saved=await restoreBackup(preview)
  assert.notEqual(saved.id,s.id)
  assert.deepEqual(saved.sources,s.sources)
  assert.deepEqual(log.stores.pop(),{digest,b:bytes})
  checkCleared()
})

test('相同口令每次生成独立盐和 IV，可按公开格式用系统标准库读出原兼容 JSON',async()=>{
  const message=await backupText(newSpace(newGoal(title)))
  const first=Buffer.from(await sealBackup(message,password))
  const second=Buffer.from(await sealBackup(message,password))
  const i=magic.length,j=i+16,h=j+12
  assert.deepEqual(first.subarray(0,i),magic)
  assert.notDeepEqual(first.subarray(i,j),second.subarray(i,j))
  assert.notDeepEqual(first.subarray(j,h),second.subarray(j,h))
  const key=pbkdf2Sync(password,first.subarray(i,j),600000,32,'sha256')
  const decipher=createDecipheriv('aes-256-gcm',key,first.subarray(j,h))
  decipher.setAAD(first.subarray(0,h))
  decipher.setAuthTag(first.subarray(-16))
  assert.equal(Buffer.concat([decipher.update(first.subarray(h,-16)),decipher.final()]).toString(),message)
  key.fill(0)
  checkCleared()
})

test('口令错误、损坏、截断、版本不支持与超限文件均不能进入明文解析或写盘',async()=>{
  const file=await sealBackup('a'.repeat(256*1024+1),password)
  const start=log.decodes
  await assert.rejects(unsealBackup(file,password+'z'),/密码错误或备份已损坏/)
  for(const i of [0,magic.length,magic.length+16,magic.length+28,file.byteLength-1]){
    const copy=file.slice(0)
    new Uint8Array(copy)[i]^=1
    await assert.rejects(unsealBackup(copy,password),/密码错误或备份已损坏|格式或版本/)
  }
  await assert.rejects(unsealBackup(file.slice(0,-1),password),/密码错误或备份已损坏/)
  const keys=log.keys
  await assert.rejects(unsealBackup(file.slice(0,18),password),/不完整/)
  assert.equal(MAX_ENCRYPTED,MAX_BACKUP+magic.length+16+12+16)
  await assert.rejects(unsealBackup(new ArrayBuffer(MAX_ENCRYPTED+1),password),/超过/)
  assert.equal(log.keys,keys)
  assert.equal(log.decodes,start)
  assert.equal(log.stores.length,0)
  checkCleared()
})

test('无效口令、系统能力缺失、附件超限均不回退到明文导出',async()=>{
  const s=newSpace(newGoal(title))
  for(const bad of ['', '1234', '   短         ', 'p'.repeat(129), '😀'.repeat(5), 'bad-example-\uD801'])await assert.rejects(exportBackup(s,true,bad),/密码/)
  for(const cap of ['Rand','Kdf','Key.SymKey','Cipher']){
    unsupported=cap
    try{await assert.rejects(exportBackup(s,false,password),/不支持/)}
    finally{unsupported=''}
  }
  for(const digit of ['a','b','c'])s.sources.push({digest:digit.repeat(64),size:12*1048576})
  await assert.rejects(exportBackup(s,false,password),/32 MiB/)
  assert.equal(log.writes.length,0)
  checkCleared()
})

test('认证成功后仍拒绝内部摘要错误的备份',async()=>{
  const obj=JSON.parse(await backupText(newSpace(newGoal(title))))
  obj.sha256='a'.repeat(64)
  selected={name:'损坏.tiananx',bytes:await sealBackup(JSON.stringify(obj),password)}
  await assert.rejects(readEncryptedBackup('memory',password),/备份校验/)
  assert.equal(log.stores.length,0)
  checkCleared()
})

// Exercise the same page transitions as ArkUI without simulating the system file picker.
test('加密表单不一致时阻止导出，返回、重试与预览后不保留已提交口令',async()=>{
  const file=new URL(root+'ui/Profile.ets',import.meta.url)
  const raw=readFileSync(file,'utf8')
  const logic=raw.slice(raw.indexOf('  aboutToAppear()'),raw.indexOf('  private async readNotice('))+
    raw.slice(raw.indexOf('  private resetPasswordForm()'),raw.indexOf('  private clean()'))
  const service=new URL('../services/Backup.ets',file).href
  const source="import {exportBackup,readBackup,readEncryptedBackup,restoreBackup} from '"+service+"';export class Page{"+logic+"}"
  const {Page}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source)).toString('base64'))
  const ws={space:newSpace(newGoal(title)),router:{page:'备份与恢复'},jump(){},
    toast(msg){this.message=msg},async run(label,work){try{await work()}catch(e){this.toast(e.message)}}}
  const view=Object.assign(new Page(),{ws,legacyJson:false,encryptedExport:true,backupPassword:password,backupRepeat:'different'})
  view.aboutToAppear()
  await view.backup()
  assert.match(ws.message,/不一致/)
  assert.equal(log.writes.length,0)
  assert.equal(ws.backHandler(),true)
  assert.equal(view.backupPassword,'')
  assert.equal(view.backupRepeat,'')
  Object.assign(view,{encryptedExport:true,backupPassword:password,backupRepeat:password})
  await view.backup()
  selected=log.writes.pop()
  assert.match(selected.name,/\.tiananx$/)
  assert.equal(view.backupPassword,'')
  assert.equal(view.backupRepeat,'')
  assert.equal(view.encryptedExport,false)
  await view.inspect()
  assert.equal(view.unlockUri,'memory')
  view.backupPassword=password+'z'
  await view.unlock()
  assert.match(ws.message,/密码错误/)
  assert.equal(view.backupPassword,'')
  assert.equal(view.unlockUri,'memory')
  assert.equal(view.loaded,undefined)
  view.backupPassword=password
  await view.unlock()
  assert.equal(view.loaded.space.title,title)
  assert.equal(view.backupPassword,'')
  assert.equal(view.unlockUri,'')
  assert.equal(ws.backHandler(),true)
  assert.equal(view.loaded,undefined)
  assert.equal(ws.backHandler(),false)
  assert.equal(log.stores.length,0)
  checkCleared()
})
