import './ark-loader.mjs'
import {test} from 'node:test'
import assert from 'node:assert/strict'
const {API_TEMPLATES, listingProfile, catalogAddress, decodeCatalog, catalogStatus, templateLabel} = await import('../entry/src/main/ets/domain/ProviderCatalog.ets')
const {profile,endpoint} = await import('../entry/src/main/ets/domain/Model.ets')
const {requestBody,requestData} = await import('../entry/src/main/ets/domain/Protocol.ets')

test('模板只含地址和名称，服务商更换目录不需要更新安装包',()=>{
  assert.deepEqual(API_TEMPLATES.map(t=>t.label),['OpenAI','Kimi','智谱','DeepSeek','Kimi 国际','自定义'])
  const expected=['https://api.openai.com/v1/models','https://api.moonshot.cn/v1/models',
    'https://open.bigmodel.cn/api/paas/v4/models','https://api.deepseek.com/v1/models','https://api.moonshot.ai/v1/models']
  for (const [i,t] of API_TEMPLATES.slice(0,-1).entries()){
    assert.deepEqual(Object.keys(t),['label','base'])
    assert.equal(catalogAddress(t.base,false),expected[i])
    const chat=endpoint(t.base+'/',false)
    assert.equal(templateLabel(chat),t.label)
    assert.equal(catalogAddress(chat,false),expected[i])
  }
  assert.equal(profile().model,'')
  assert.equal(catalogAddress('http://127.0.0.1:1234/api/v2/chat/completions/',true),'http://127.0.0.1:1234/api/v2/models')
  for(const bad of ['http://api.openai.com','http://localhost','https://api.invalid/v1?query=1','https://api.invalid///']){
    assert.throws(()=>catalogAddress(bad,false))
  }
})
test('实时列表按原始 ID 去重，忽略无效项、不可见控制符和反射密钥，不合并前一次的结果',()=>{
  const decode = data=>decodeCatalog(JSON.stringify({object:'list',data}),'example-credential')
  assert.deepEqual(decode([{id:'lab/new:3'},{id:'lab/new:3'},null,{id:'bad id'}, {id:'a\u202Eb'},
    {id:'has-example-credential'},{id:42},{id:'B'}]),['B','lab/new:3'])
  assert.deepEqual(decode([{id:'next-version'}]),['next-version'])
  for(const data of [[],[{id:'x'.repeat(129)}],new Array(5001).fill({id:'x'}),null]) assert.throws(()=>decode(data))
  for(const raw of ['{', 'null', '{"error":{"message":"secret"},"data":[]}', '{"has_more":true,"data":[{"id":"x"}]}']){
    assert.throws(()=>decodeCatalog(raw,'secret'),e=>!e.message.includes('secret'))
  }
})
test('查询不需要已有模型，地址变化、清除与新密钥都不会复用旧地址凭据',()=>{
  const original={...profile(),credential:'old',endpoint:endpoint(API_TEMPLATES[1].base,false)}
  assert.equal(listingProfile(original,original,'',false).credential,'old')
  const changed={...original,endpoint:API_TEMPLATES[2].base}
  assert.throws(()=>listingProfile(changed,original,'',false),/更改/)
  assert.throws(()=>listingProfile(changed,original,'',true),/API Key/)
  assert.equal(listingProfile(changed,original,'fresh',false).credential,'')
  assert.equal(listingProfile({...changed,endpoint:'http://localhost',local:true},original,'',true).credential,'')
  assert.equal(original.credential,'old')
  assert.throws(()=>listingProfile(original,undefined,'x\ny',false))
  assert.throws(()=>listingProfile({...original,timeout:0},original,'',false))
})
test('接口不支持、限流、鉴权、重定向和服务错误均返回本机提示',()=>{
  for (const code of [301,307,308]) assert.match(catalogStatus(code),/阻止/)
  for (const code of [401,403]) assert.match(catalogStatus(code),/权限/)
  for (const code of [404,405]) assert.match(catalogStatus(code),/手动/)
  assert.match(catalogStatus(429),/频繁/)
  assert.match(catalogStatus(503),/503/)
})
test('OpenAI 使用现行输出参数，其他兼容接口沿用其协议，模型 ID 由选择决定',()=>{
  for(const [i,t] of API_TEMPLATES.slice(0,-1).entries()){
    const p={...profile(),endpoint:endpoint(t.base,false),model:'future-edition'}
    const body=JSON.parse(requestBody(p,requestData('test','ok',200)))
    assert.equal(body.model,p.model)
    assert.equal(body.max_completion_tokens,i===0?200:undefined)
    assert.equal(body.max_tokens,i===0?undefined:200)
  }
})
