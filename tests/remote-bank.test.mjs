import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {registerHooks} from 'node:module'
import {TestStore} from './sqlite-driver.mjs'

registerHooks({resolve(name,ctx,next) {
  if(['@kit.ArkData','@kit.AbilityKit'].includes(name)) {
    return {shortCircuit:true,url:new URL('./sqlite-driver.mjs',import.meta.url).href}
  }
  return next(name,ctx)
}})
const {StudyRepository}=await import('../entry/src/main/ets/services/StudyRepository.ets')
const {bankOrigin,bankServer,readServerFile,noServer,sameServer,bankUserName,bankURL,bankData,
  BankProblem,BANK_REPO,TEST_ORIGIN,HEALTH,LOGIN,REGISTER,SELECT,ME,CATALOG,OPEN,IMAGE,LOGOUT}=
  await import('../entry/src/main/ets/domain/BankServer.ets')
const {RemoteLibrary}=await import('../entry/src/main/ets/domain/RemoteLibrary.ets')
const {checkedInfo,checkedCatalog,previewBank,saveRemoteBank,paperImages,matchesBank}=
  await import('../entry/src/main/ets/domain/RemoteBank.ets')
const {newSpace,newGoal,newTopic,preferences}=await import('../entry/src/main/ets/domain/Types.ets')
const {available}=await import('../entry/src/main/ets/domain/Bank.ets')
const {expectedFiles}=await import('../entry/src/main/ets/domain/Integrity.ets')
const {createSession,choose,finish}=await import('../entry/src/main/ets/domain/Practice.ets')
const token='a'.repeat(64), digest='b'.repeat(64)
const issuer='-----BEGIN CERTIFICATE-----\n'+'A'.repeat(156)+'\n-----END CERTIFICATE-----\n'
const pin='A'.repeat(43)+'='
const config=bankServer('192.0.2.1',false,issuer,pin)

function example() {
  const user={username:'reader',role:'user',revision:2,id:'9'.repeat(32),active:true,school:'S000001',major:'S000001-M000001'}
  const info={user,schools:[{name:'学校',code:user.school,majors:[{name:'专业',code:user.major}]}]}
  const item={id:'paper_1',code:'C000001-P000001',title:'统计入门',count:1,version:'v123',
    sectionType:'chapter',desc:'练习',canPractice:true}
  const course={code:'C000001',schoolName:'学校',name:'统计',termName:'大一上',majorName:'专业',major:user.major,
    termCode:user.major+'-TG11',banks:[item]}
  const catalog={user,courses:[course]}
  const image={id:'img_'+'c'.repeat(32),size:30,mime:'image/png',width:16,height:14,sha256:'4'.repeat(64)}
  const q={id:'q001',type:'single',stem:'1+1 = ?',options:['2','3'],answer:['A'],analysis:'加法'}
  const bank={id:item.id,version:item.version,title:item.title,access:'public',count:1,questions:[q]}
  const topic=newTopic('统计')
  const s=newSpace(newGoal('学习统计'),[topic])
  return {user,info,item,course,catalog,image,q,bank,topic,s}
}

test('远端地址区分 IP、域名、标准端口、自定义端口和移动接口前缀',()=>{
  assert.throws(()=>bankOrigin(BANK_REPO),/服务端下载地址/)
  assert.equal(bankOrigin(' 192.0.2.1 '),'https://192.0.2.1:8766')
  assert.equal(bankOrigin('192.0.2.1:9443/'),'https://192.0.2.1:9443')
  assert.equal(bankOrigin('[2001:DB8::8]'),'https://[2001:db8::8]:8766')
  assert.equal(bankOrigin('https://[2001:db8::8]:9443/api'),'https://[2001:db8::8]:9443')
  assert.equal(bankOrigin(' Exam.TEST/api/ '),'https://exam.test')
  assert.equal(bankOrigin('HTTPS://192.0.2.1/api'),'https://192.0.2.1')
  for(const invalid of ['', '0.0.0.0','224.1.1.1','0x7f000001','127.1','127.00.0.1','192.0.2.333',
    'ftp://example.org','user@host','server:65536','server:00080','server:0','server:18770','-abc','a..b',
    'https://host/#x','host?token=abc','host/api/banks/open','host/../api','example.com\\@server',
    'server\r\na','https://user:pw@server','server.','[::]','[ff01::2]','[2001::a::b]','[1:2:3:4:5:6:7]','[1:2:3:4:5:6:7::8]','[::2]:0','host:22:443']) {
    assert.throws(()=>bankOrigin(invalid,true),undefined,invalid)
  }
})
test('明文地址限显式开启的本机和私网，导入文件不能代替授权',()=>{
  for(const host of ['127.0.0.1','[::1]','localhost','10.1.2.3','192.168.10.1','172.16.0.2','172.31.255.1']) {
    const raw='http://'+host+':18767'
    assert.throws(()=>bankOrigin(raw),/HTTP/)
    assert.equal(bankOrigin(raw,true),raw)
  }
  for(const host of ['8.8.8.8','172.15.0.1','172.32.0.1','localhost.example','169.254.1.3']) {
    assert.throws(()=>bankOrigin('http://'+host,true),/HTTP/)
  }
  const saved=bankServer(TEST_ORIGIN,true)
  assert.throws(()=>readServerFile(JSON.stringify(saved)),/HTTP/)
  assert.deepEqual(readServerFile(JSON.stringify(saved),true),saved)
  assert.throws(()=>bankServer(TEST_ORIGIN,true,issuer,pin),/HTTPS/)
})
test('连接文件只接收公开的三项配置，专用证书和指纹必须配对',()=>{
  assert.deepEqual(bankServer('192.0.2.1',false,issuer.replaceAll('\n','\r\n'),'sha256//'+pin),config)
  assert.deepEqual(readServerFile('\uFEFF'+JSON.stringify(config)),config)
  assert.ok(!sameServer(config,bankServer(config.origin)))
  for(const invalid of ['', 'true','null','[]','{}',JSON.stringify({...config,token}),
    JSON.stringify({...config,password:'test'}),JSON.stringify({...config,pin:''}),
    JSON.stringify({...config,ca:issuer+issuer}),JSON.stringify({...config,ca:''}),
    JSON.stringify({...config,pin:'1234'}),JSON.stringify({...config,origin:42})]) {
    assert.throws(()=>readServerFile(invalid))
  }
})
test('拒绝任意接口和脆弱的令牌组合，消息不回显服务器正文',()=>{
  for(const path of [HEALTH,LOGIN,REGISTER]) {
    assert.equal(bankURL(config,path,''),config.origin+path)
    assert.throws(()=>bankURL(config,path,token))
  }
  for(const path of [ME,SELECT,CATALOG,OPEN,IMAGE,LOGOUT]) {
    assert.throws(()=>bankURL(config,path,''))
    assert.throws(()=>bankURL(config,path,token+'\nextra'))
    assert.equal(bankURL(config,path,token),config.origin+path)
  }
  for(const path of ['/api/banks/practice','/api/admin','https://attacker.invalid','//other','/healthz?x']) {
    assert.throws(()=>bankURL(config,path,token))
  }
  assert.equal(bankUserName(' 张三_A-1.2 '),'张三_A-1.2')
  for(const name of ['x','te st','a@b','a'.repeat(33)]) assert.throws(()=>bankUserName(name))
  const secret='should-never-be-shown'
  assert.throws(()=>bankData(JSON.stringify({code:2002,message:secret,data:null}),401),
    e=>e instanceof BankProblem && e.code===2002 && !e.message.includes(secret))
  assert.throws(()=>bankData(secret,302),/跳转/)
  for(const text of ['<html>','{"code":0}','null','{"code":0,"message":"ok","data":[]}']) {
    assert.throws(()=>bankData(text,200))
  }
  assert.deepEqual(bankData('{"code":0,"message":"ok","data":{}}',200),{})
})

test('账号与目录只接受同一学校、专业和有效的目录层级',()=>{
  const {user,info,catalog,course,item}=example()
  assert.equal(checkedInfo(info,user.id),info)
  assert.equal(checkedCatalog(catalog,user)[0],course)
  assert.throws(()=>checkedInfo(info,'1'.repeat(32)))
  assert.throws(()=>checkedInfo({...info,schools:[...info.schools,...info.schools]},user.id))
  for(const wrong of [{school:'S000002'},{role:'unknown'},{active:false},{revision:-1}]) {
    assert.throws(()=>checkedInfo({...info,user:{...user,...wrong}},user.id))
  }
  for(const wrong of [{major:'S000001-M000099'},{code:'../'},{termCode:user.major+'-TG13'},{banks:[]}]) {
    assert.throws(()=>checkedCatalog({user,courses:[{...course,...wrong}]},user))
  }
  for(const wrong of [{count:0},{count:501},{canPractice:1},{id:'a/b'},{code:'C000002-P000001'},
    {title:'bad\nname'},{version:'?secret=1'},{sectionType:'???'}]) {
    assert.throws(()=>checkedCatalog({user,courses:[{...course,banks:[{...item,...wrong}]}]},user))
  }
  const shared={...course,termCode:user.major+'-TALL'}
  assert.equal(checkedCatalog({user,courses:[course,shared]},user).length,2)
  assert.throws(()=>checkedCatalog({user,courses:[course,course]},user),/重复/)
  assert.throws(()=>checkedCatalog({user,courses:[course,{...shared,banks:[{...item,canPractice:false}]}]},user),/共享/)
  assert.ok(matchesBank(item,'p000001'))
  assert.ok(matchesBank(item,'练习'))
  assert.ok(!matchesBank(item,'not-found'))
})

test('领取前校验试卷版本、权限、题量与题目字段，额外字段不落入空间',()=>{
  const {s,course,item,q,bank}=example()
  const check=patch=>previewBank(s,course,item,{...bank,...patch})
  assert.throws(()=>previewBank(s,course,{...item,canPractice:false},bank),/权限/)
  for(const wrong of [{access:'private'},{version:'v2'},{id:'other'},{count:2},{title:'other'},{questions:[]}]) {
    assert.throws(()=>check(wrong),/不符/)
  }
  for(const wrong of [{id:'../q'},{type:'abc'},{options:['1',null]},{answer:['C']},{stemImages:[null]},
    {reference:5},{answerSource:7},{analysis:[]},{answer:['A','A']},{stem:'{{img:1}}'}]) {
    assert.throws(()=>check({questions:[{...q,...wrong}]}))
  }
  const d=check({token,questions:[{...q,token,origin:'远程标记',written:{foo:'bad'}}]})
  assert.equal(s.papers.length,0)
  assert.equal(d.scan.accepted[0].written,undefined)
  saveRemoteBank(s,d,[])
  assert.equal(JSON.stringify(s).includes(token),false)
  assert.equal(s.questions[0].externalId,q.id)
  assert.notEqual(s.questions[0].id,q.id)
  assert.equal(s.questions[0].origin,'远端题库')
  assert.equal(s.papers[0].section,'chapter')
  assert.equal(s.papers[0].semester,course.termName)
})
test('题图按内容去重，拒绝 ID 对应不一致、元数据冲突和超过总量上限',()=>{
  const {s,course,item,q,bank,image}=example()
  q.stemImages=[image,{...image,id:'img_'+'d'.repeat(32)}]
  const preview=previewBank(s,course,item,bank)
  assert.equal(preview.images.length,1)
  saveRemoteBank(s,preview,[])
  assert.equal(expectedFiles(s).get(image.sha256),30)
  const images=other=>paperImages([{stemImages:[image,other]}])
  assert.throws(()=>images({...image,sha256:'2'.repeat(64)}),/冲突/)
  assert.throws(()=>images({...image,width:12}),/冲突/)
  assert.throws(()=>paperImages(Array.from({length:26},(_,n)=>({stemImages:[{...image,id:'i'+n,sha256:'h'+n,size:2097152}]}))),/50 MiB/)
  assert.throws(()=>previewBank(s,course,item,{...bank,questions:[{...q,stemImages:[{...image,width:1.2}]}]}))
})
test('确认时再次检查学习空间、知识点和已有题目，保留原答案与历史分数',()=>{
  const {s,course,item,q,bank,topic}=example()
  const d=previewBank(s,course,item,bank)
  assert.throws(()=>saveRemoteBank(newSpace(),d,[]),/切换/)
  assert.throws(()=>saveRemoteBank(s,d,['unknown']),/知识点/)
  const p=saveRemoteBank(s,d,[topic.id])
  const qs=available(s,p.id)
  assert.deepEqual(qs[0].topics,[topic.id])
  const session=createSession(s,qs,'练习','刷题',true)
  choose(session,qs[0],session.items[0],0)
  finish(s,session)
  const before=JSON.stringify(s)
  assert.throws(()=>saveRemoteBank(s,d,[]),/已变化/)
  const again=previewBank(s,course,item,bank)
  assert.deepEqual(again.scan.repeated,[1])
  assert.throws(()=>saveRemoteBank(s,again,[]),/没有新的题目/)
  q.answer=['B']
  const conflict=previewBank(s,course,item,bank)
  assert.deepEqual(conflict.scan.conflicts,[1])
  assert.throws(()=>saveRemoteBank(s,conflict,[]),/没有新的题目/)
  assert.equal(JSON.stringify(s),before)
})

function scenario() {
  const d=example()
  const requests=[]
  const wire={async request(server,path,bearer,body){
    assert.deepEqual(server,config)
    const payload=JSON.parse(body)
    requests.push({path,bearer,payload})
    switch(path){
      case HEALTH:return {}
      case LOGIN:case REGISTER:return {token,user:d.user}
      case ME:return d.info
      case SELECT:return {user:d.user}
      case CATALOG:return d.catalog
      case OPEN:return payload.cachedVersion?{unchanged:true}:{bank:d.bank}
      case IMAGE:return new ArrayBuffer(d.image.size)
      case LOGOUT:return {}
      default:throw Error('Unexpected request')
    }
  }}
  return {...d,requests,wire,client:new RemoteLibrary(config,wire)}
}
test('模拟传输逐次校验请求体，只发送选中的题库编码、版本及题图编号',async()=>{
  const {client,user,s,q,image,course,item,requests}=scenario()
  await client.check()
  assert.equal(requests.length,1)
  await client.signIn('Reader',digest,true)
  await client.select(user.school,user.major)
  q.stemImages=[image]
  const preview=await client.open(s,course,item)
  await client.confirm(preview)
  await client.image(preview,image)
  await client.logout()
  assert.equal(client.info,undefined)
  assert.equal(client.signedIn(),false)
  assert.deepEqual(client.courses,[])
  const code={code:item.code,id:item.id,version:item.version}
  assert.deepEqual(requests.map(r=>r.path),[HEALTH,REGISTER,ME,CATALOG,SELECT,ME,CATALOG,OPEN,OPEN,IMAGE,LOGOUT])
  assert.deepEqual(requests.map(r=>r.payload),[{},{username:'Reader',passwordHash:digest},{},{},
    {school:user.school,major:user.major},{},{},{...code,cachedVersion:''},{...code,cachedVersion:item.version},{...code,imageId:image.id},{}])
  assert.ok(requests.every((r,i)=>r.bearer===(i<2?'':token)))
  await assert.rejects(client.open(s,course,item),/权限/)
})
test('访客、权限未开放、过期令牌、撤权和下架后不可继续读取旧目录',async()=>{
  const guest=scenario()
  guest.user.role='guest'
  await guest.client.signIn('reader',digest,false)
  assert.equal(guest.requests.length,2)
  await assert.rejects(guest.client.select(guest.user.school,guest.user.major),/专业/)
  const hidden=scenario()
  hidden.item.canPractice=false
  await hidden.client.signIn('reader',digest,false)
  await assert.rejects(hidden.client.open(hidden.s,hidden.course,hidden.item),/权限/)
  assert.equal(hidden.requests.length,3)
  for(const code of [2004,2005,2006,3001,3002,3003,4001,4002,4003]){
    const {client,wire,s,course,item}=scenario()
    await client.signIn('reader',digest,false)
    wire.request=async()=>{throw new BankProblem(code,'失效')}
    await assert.rejects(client.open(s,course,item),/失效/)
    assert.equal(client.signedIn(),code>=3000)
    assert.deepEqual(client.courses,[])
    await assert.rejects(client.open(s,course,item),/权限/)
  }
})
test('连接固定目的地，退出后丢弃迟到的响应，断网退出也清除会话',async()=>{
  const {client,wire,course,s,item,bank}=scenario()
  const original={...config}
  const scoped=new RemoteLibrary(original,wire)
  original.origin='https://example.invalid'
  await scoped.check()
  await client.signIn('reader',digest,false)
  let resume
  wire.request=()=>new Promise(resolve=>{resume=resolve})
  const loading=client.open(s,course,item)
  client.clear()
  resume({bank})
  await assert.rejects(loading,/状态已变更/)
  assert.equal(client.signedIn(),false)
  const next=scenario()
  await next.client.signIn('reader',digest,false)
  next.wire.request=async()=>{throw Error('offline')}
  await assert.rejects(next.client.logout(),/offline/)
  assert.equal(next.client.signedIn(),false)
  assert.deepEqual(next.client.courses,[])
})
test('题图不得越卷、越版本或截断，接口无重定向和备用数据源',async()=>{
  const {client,wire,s,q,item,image,course}=scenario()
  await client.signIn('reader',digest,false)
  q.stemImages=[image]
  const d=await client.open(s,course,item)
  await assert.rejects(client.image(d,{...image,id:'img_'+'a'.repeat(32)}),/题图/)
  wire.request=async()=>new ArrayBuffer(image.size-1)
  await assert.rejects(client.image(d,image),/完整/)
  wire.request=async()=>({unchanged:true})
  await assert.rejects(client.open(s,course,item),/没有收到/)
  await assert.rejects(client.open(s,course,{...item,version:'v2'}),/权限/)
})
test('SQLite 冷启动能刷题，远端配置与学习备份隔离，移除服务保留学习数据',async t=>{
  const {s,topic,course,item,bank}=example()
  const store=new TestStore()
  t.after(()=>store.close())
  const repo=new StudyRepository()
  await repo.open({store})
  assert.deepEqual(repo.readBankServer(),noServer())
  repo.writeBankServer(config)
  assert.throws(()=>repo.writeBankServer({...config,token}))
  assert.deepEqual(repo.readBankServer(),config)
  saveRemoteBank(s,previewBank(s,course,item,bank),[topic.id])
  repo.save(s,{...preferences(),active:s.id})
  const resumed=new StudyRepository()
  await resumed.open({store})
  assert.deepEqual(resumed.readBankServer(),config)
  const copy=resumed.read(s.id)
  assert.deepEqual(copy,s)
  assert.equal(available(copy).length,1)
  const {parsePayload}=await import('../entry/src/main/ets/domain/Integrity.ets')
  const payload=JSON.stringify({space:copy,files:[]})
  assert.deepEqual(parsePayload(payload).space,s)
  for(const secret of [config.origin,pin,token,digest]) assert.ok(!payload.includes(secret))
  resumed.writeBankServer(noServer())
  assert.deepEqual(resumed.readBankServer(),noServer())
  assert.deepEqual(resumed.read(s.id),s)
})

test('确认时只认可服务端确认的缓存版本，换卷和撤权都会终止保存',async()=>{
  for(const code of [4002,4003]){
    const {client,wire,s,item,course,bank}=scenario()
    await client.signIn('reader',digest,false)
    const preview=await client.open(s,course,item)
    wire.request=async()=>({bank})
    await assert.rejects(client.confirm(preview),/发生变化/)
    wire.request=async()=>{throw new BankProblem(code,'需刷新')}
    await assert.rejects(client.confirm(preview),/需刷新/)
    assert.equal(client.courses.length,0)
    assert.equal(s.papers.length,0)
  }
})
test('断开连接时仍在途的登录响应不能恢复已清空的会话',async()=>{
  const {client,wire,user}=scenario()
  let resume
  wire.request=()=>new Promise(resolve=>{resume=resolve})
  const loading=client.signIn('reader',digest,false)
  client.clear()
  resume({token,user})
  await assert.rejects(loading,/状态已变更/)
  assert.equal(client.signedIn(),false)
})

async function twoPapers() {
  const {placement}=await import('../entry/src/main/ets/domain/RemoteGoal.ets')
  const d=scenario()
  const second={...d.item,id:'paper_2',code:'C000001-P000002',title:'第二卷',version:'v456'}
  d.course.banks.push(second)
  const bank2={...d.bank,id:second.id,title:second.title,version:second.version,
    questions:[{...d.q,stem:'例题二：1+1 = ?',stemImages:[d.image]}]}
  d.q.stemImages=[d.image]
  const send=d.wire.request.bind(d.wire)
  d.wire.request=async(server,path,bearer,body)=>{
    const result=await send(server,path,bearer,body)
    if(path===OPEN&&JSON.parse(body).id===second.id&&result.bank) return {bank:bank2}
    return result
  }
  await d.client.signIn('Reader',digest,false)
  return {...d,ids:d.course.banks.map(b=>placement(d.course,b)),second,bank2}
}

test('同一目标先核验全部试卷再收图，第二卷换版或撤权不保存部分结果，重新登录后旧预览失效',async()=>{
  for (const failure of ['replace','reject','refresh','relogin','offline']) {
    const {client,wire,s,ids,second,bank2,requests}=await twoPapers()
    const course=client.courses[0]
    const seen=[]
    const g=await client.previewGoal(newGoal(),[],ids,n=>seen.push(n))
    assert.deepEqual(seen,[1,2])
    assert.equal(g.count,2)
    assert.equal(g.images,1)
    assert.equal(g.imageBytes,30)
    const before=JSON.stringify(s)
    const current=wire.request
    if(failure==='refresh') await client.refresh()
    if(failure==='relogin'){
      await client.logout()
      await client.signIn('Reader',digest,false)
    }
    wire.request=async(server,path,bearer,body)=>{
      const data=JSON.parse(body)
      if(path===OPEN&&data.id===second.id&&data.cachedVersion){
        if(failure==='reject') throw new BankProblem(4003,'试卷权限被撤销')
        if(failure==='replace') return {bank:bank2}
        if(failure==='offline') throw Error('offline')
      }
      return current(server,path,bearer,body)
    }
    const checked=[]
    await assert.rejects(client.confirmGoal(g,n=>checked.push(n)),/发生变化|撤销|重新预览|offline/)
    assert.deepEqual(checked,['refresh','relogin'].includes(failure)?[]:[1,2])
    assert.equal(JSON.stringify(s),before)
    assert.equal(requests.some(r=>r.path===IMAGE),false)
    assert.equal(requests.every(r=>!JSON.stringify(r.payload).includes('例题二')),true)
    if (failure==='offline') {
      wire.request=current
      await client.confirmGoal(g,()=>{})
      assert.equal(g.space.papers.length,2)
      assert.equal(g.space.questions.length,2)
      assert.deepEqual(g.space.papers.map(p=>p.remoteVersion),course.banks.map(b=>b.version))
    }
  }
})

test('多卷预览中途退出或同一题图跨卷元数据冲突，不能留下半份目标',async()=>{
  const {client,wire,ids,bank2,second,s}=await twoPapers()
  const original=wire.request
  const image=bank2.questions[0].stemImages[0]
  bank2.questions[0].stemImages=[{...image,width:image.width+1}]
  await assert.rejects(client.previewGoal(newGoal(),[],ids,()=>{}),/题图信息冲突/)
  bank2.questions[0].stemImages=[image]
  let entered
  const called=new Promise(resolve=>{entered=resolve})
  let resume
  wire.request=async(server,path,bearer,body)=>{
    if(path===OPEN&&JSON.parse(body).id===second.id) {
      entered()
      return new Promise(resolve=>{resume=resolve})
    }
    return original(server,path,bearer,body)
  }
  const loading=client.previewGoal(newGoal(),[],ids,()=>{})
  await called
  client.clear()
  resume({bank:bank2})
  await assert.rejects(loading,/状态已变更/)
  assert.equal(s.questions.length,0)
  assert.equal(s.papers.length,0)
})
