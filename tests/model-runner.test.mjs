import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'

const root=new URL('../entry/src/main/ets/',import.meta.url)
const m=await import(new URL('domain/Model.ets',root))
const {requestData}=await import(new URL('domain/Protocol.ets',root))
const path=new URL('services/ModelRunner.ets',root)

// Exercise the real request and accounting sequence. Only substitute platform services and the transport.
async function runner(){
  const code=readFileSync(path,'utf8').replace(/^import [^;]+? from '([^']+)';/gm,(line,name)=>{
    if(name==='./Files')return 'const MIB=1048576; export const device={space:async()=>{}}; const checkRoom=(n)=>device.space(n);'
    if(name==='./Vault')return "const readKey=async()=>'';"
    if(name.startsWith('./'))return ''
    return line.replace(name,new URL(name+'.ets',path).href)
  })
  return import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(code)).toString('base64'))
}
const {ask,embed,device}=await runner()
function setup() {
  let models=m.modelBook()
  for (const id of ['chat','vector']){
    models=m.registerProfile(models,m.validatedProfile({...m.profile(),model:id,id,label:id,
      endpoint:'https://models.example.org/v1',embedding:id==='vector',inputPrice:'2',outputPrice:'4'}))
  }
  const ws={
    models,space:{usage:[]},hasSpace:()=>true,commit(work){work(this.space);return true},
    writeModels(next){this.models=next}
  }
  const calls=[]
  const client={
    stopped:false,ensureActive(){if (this.stopped)throw Error('取消')},
    async embed(p){calls.push(p.id);return {values:[[1.0,-0.5]],model:p.model,input:3}},
    async send(p){calls.push(p.id);return {text:'讲义',model:p.model,input:19,output:2}}
  }
  const chat=()=>ask(ws,client,'chat','AI 规划',requestData('拟稿','选定内容',120))
  const vector=()=>embed(ws,client,'vector','向量建库',['讲义'])
  return {ws,client,calls,chat,vector}
}

test('可用空间不足时两个端点都不发送，不占用次数或预扣金额',async()=>{
  const {ws,chat,vector,calls}=setup()
  device.space=async n=>{assert.ok(n>0);throw Error('空间不足')}
  const before=structuredClone(ws.models)
  await assert.rejects(chat(),/空间不足/)
  await assert.rejects(vector(),/空间不足/)
  assert.deepEqual(calls,[])
  assert.deepEqual(ws.space.usage,[])
  assert.deepEqual(ws.models,before)
})

test('存储检查期间暂停、取消或修改模型，原授权不再发送',async()=>{
  for (const kind of ['chat','vector']) {
    for (const cause of ['cancel','pause','change']){
      const f=setup()
      device.space=async()=>{
        if (cause==='cancel')f.client.stopped=true
        else if (cause==='pause')f.ws.models.paused=true
        else f.ws.models.profiles.find(p=>p.id===kind).model='replacement'
      }
      await assert.rejects(f[kind](),/暂停|取消|连接已变化/)
      assert.deepEqual(f.calls,[])
      assert.equal(f.ws.models.recent.length,0)
    }
  }
})

test('实际调用各占对应连接一次，按返回量结算，发送前预扣失败时停止',async()=>{
  const {ws,calls,chat,vector}=setup()
  let checks=0
  device.space=async()=>{checks++}
  await vector()
  await chat()
  assert.equal(checks,2)
  assert.deepEqual(calls,['vector','chat'])
  assert.deepEqual(ws.space.usage.map(u=>[u.kind,u.input,u.output,u.estimate]),
    [['向量建库',3,0,'0.00000600'],['AI 规划',19,2,'0.00004600']])
  assert.deepEqual(ws.models.profiles.map(p=>p.used),[1,1])
  ws.writeModels=()=>{throw Error('本机写入失败')}
  await assert.rejects(vector(),/本机写入失败/)
  await assert.rejects(chat(),/本机写入失败/)
  assert.deepEqual(calls,['vector','chat'])
  assert.equal(ws.models.recent.length,2)
})
