import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
const m=await import('../entry/src/main/ets/domain/Model.ets')
const {ReplyReader,requestBody,requestData,httpMessage}=await import('../entry/src/main/ets/domain/Protocol.ets')

test('endpoint only accepts approved TLS or explicit local HTTP and keeps API prefixes',()=>{
  assert.equal(m.endpoint('https://Example.org/',false),'https://example.org/v1/chat/completions')
  assert.equal(m.endpoint('https://example.org/openai/v1/chat/completions/',false),'https://example.org/openai/v1/chat/completions')
  for(const host of ['localhost','127.0.0.1','[::1]','10.20.30.40','192.168.1.1','172.16.8.1','172.31.255.254']){
    const url='http://'+host+':8080/api'
    assert.equal(m.endpoint(url,true),url+'/chat/completions')
    assert.throws(()=>m.endpoint(url,false))
  }
  for(const host of ['example.org','127.1','0177.0.0.1','127.0.0.1.example.org','0.0.0.0','169.254.169.254',
    '172.32.0.1','172.15.0.1','192.168.01.1','127.0.0.1:000','[::2]','010.0.0.1','127.0.0.1@else.invalid']){
    assert.throws(()=>m.endpoint('http://'+host,true),host)
  }
  for(const path of ['/?key=secret','///abc','/a/../b','/%2f','/a#part','/a\\b',':123456','/✓','/x@z','/x\nstale']){
    assert.throws(()=>m.endpoint('https://api.invalid'+path,true),path)
  }
})

test('profile selection, data minimization and daily reservations survive a restart',()=>{
  const p=m.validatedProfile({...m.profile(),label:'私有',endpoint:'https://example.org',model:'example',daily:2})
  const q={...p,id:'other',label:'导师'}
  let book=m.registerProfile(m.registerProfile(m.modelBook(),p),q)
  book.teaching=q.id
  assert.equal(m.provider(book,'AI 导师').id,q.id)
  assert.equal(m.provider(book,'AI 规划').id,p.id)
  const t=Date.now()
  const first=m.beginCall(book,p.id,'测试连接',t)
  assert.equal(first.outcome,'结果未知')
  book=JSON.parse(JSON.stringify(book))
  m.beginCall(book,p.id,'AI 导师',t)
  assert.throws(()=>m.beginCall(book,p.id,'AI 导师',t))
  assert.equal(m.remaining(m.provider(book),t+86400000),2)
  m.finishCall(book,{...first,outcome:httpMessage(429)})
  assert.throws(()=>m.canSend(m.provider(book),0,t),/限流/)
  assert.equal(m.forgetProfile(book,q.id).teaching,'')
  assert.throws(()=>m.checkToken('sample\nkey',p))
  const json=JSON.parse(requestBody(p,requestData('instruction','only provided content',8192,true)))
  assert.deepEqual(Object.keys(json).sort(),['max_tokens','messages','model','stream'])
  assert.equal(json.max_tokens,p.limit)
  assert.throws(()=>requestBody({...p,context:600},requestData('test','长'.repeat(3000),300)))
})

test('JSON and fragmented SSE enforce completion, reject credential echoes and ignore reasoning fields',()=>{
  const read=new ReplyReader()
  read.feed(JSON.stringify({model:'demo',choices:[{message:{content:'可用',reasoning_content:'omit'}}],usage:{prompt_tokens:4,completion_tokens:2}}))
  assert.deepEqual(read.finish(),{model:'demo',text:'可用',input:4,output:2})
  const send=(s)=>'data: '+JSON.stringify({choices:[{delta:{content:s}}]})+'\r\n\r\n'
  const packets=': OK\n'+send('分')+send('段')+'data: {"choices":[],"usage":{"completion_tokens":2}}\n\ndata: [DONE]'
  for(let n=1;n<packets.length;n++){
    const stream=new ReplyReader()
    stream.feed(packets.slice(0,n)); stream.feed(packets.slice(n))
    const answer=stream.finish()
    assert.equal(answer.text,'分段')
    assert.equal(answer.output,2)
  }
  const interrupted=new ReplyReader()
  interrupted.feed(send('部分内容'))
  assert.throws(()=>interrupted.finish(),/中断/)
  const secret=new ReplyReader()
  secret.feed(send('sample'))
  assert.equal(secret.preview('sample_token'),'')
  secret.feed(send('_token')+'data: [DONE]\n\n')
  assert.throws(()=>secret.finish('sample_token'),/敏感/)
  const truncated=new ReplyReader()
  truncated.feed('{"choices":[{"message":{"content":"x"},"finish_reason":"length"}]}')
  assert.throws(()=>truncated.finish(),/上限/)
  assert.match(httpMessage(307),/阻止/)
  assert.match(httpMessage(401),/鉴权/)
  assert.match(httpMessage(403),/鉴权/)
})

test('暂停模型后阻止所有用途的请求预留，重启保留开关和连接，恢复不自动计费',()=>{
  const p=m.validatedProfile({...m.profile(),label:'本地测试',model:'text',endpoint:'https://example.org'})
  const book=m.registerProfile(m.modelBook(),p)
  book.paused=true
  const restarted=JSON.parse(JSON.stringify(book))
  for(const kind of ['测试连接','AI 导师','AI 规划','AI 出题']) {
    assert.throws(()=>m.beginCall(restarted,p.id,kind),/已暂停/)
  }
  assert.deepEqual(restarted,book)
  assert.equal(m.provider(restarted).id,p.id)
  restarted.paused=false
  m.requireModelAccess(restarted)
  assert.equal(restarted.recent.length,0)
  m.beginCall(restarted,p.id,'测试连接')
  assert.equal(m.remaining(m.provider(restarted)),p.daily-1)
})

test('用户自填单价才显示估算，断线保留预留额，完整计量可结算并按日重置',()=>{
  const base={...m.profile(),label:'示例',model:'local',endpoint:'https://example.org'}
  assert.equal(m.estimateLabel(base,123,123),'')
  const rates={inputPrice:'2.5',outputPrice:'5',dayBudget:'0.01'}
  for(const invalid of [{dayBudget:'0'}, {inputPrice:'-2'}, {outputPrice:''}, {inputPrice:'10e10'}]) {
    assert.throws(()=>m.validatedProfile({...base,...rates,...invalid}))
  }
  const p=m.validatedProfile({...base,...rates})
  const book=m.registerProfile(m.modelBook(),p)
  const now=new Date(2026,11,28,12).getTime()
  const cost=m.cost(p,1000,1000)
  assert.equal(cost,0.0075)
  const call=structuredClone(m.beginCall(book,p.id,'AI 导师',now,cost))
  const old=JSON.parse(JSON.stringify(book))
  assert.throws(()=>m.beginCall(old,p.id,'AI 导师',now,cost),/金额预算/)
  call.input=200; call.output=300
  m.finishCall(book,call)
  assert.equal(m.spent(book.profiles[0],now),0.002)
  assert.equal(book.recent[0].estimate,'0.00200000')
  const next=m.beginCall(book,p.id,'AI 导师',now,cost)
  next.outcome='流式中断'
  m.finishCall(book,next)
  assert.ok(m.spent(book.profiles[0],now)>0.009)
  assert.equal(m.spent(book.profiles[0],now+86400000),0)
})
