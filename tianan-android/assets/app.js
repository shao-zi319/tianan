'use strict'
const $=id=>document.getElementById(id), app=$('app'), pending=new Map()
let seq=0, actions=[], busy=false, toastTimer, timer, current, parentPage, token='', user, schools=[], dir, online=false
let previewObserver,lib,adminSearch=''
let activeMajor=''
const recentReviews=new Map()
let mode='practice', subject=null, search='', kind='', session, card=false
const pref=read('settings',{})
function appearance(){
  document.body.classList.toggle('dark',pref.theme==='深色'||(!pref.theme||pref.theme==='跟随系统')&&(typeof Native.systemDark==='function'?Native.systemDark():matchMedia('(prefers-color-scheme:dark)').matches))
  document.body.classList.toggle('quiet',!!pref.quiet)
  refreshTheme()
  Native.setAppearance?.(document.body.classList.contains('dark'))
}
appearance()
matchMedia('(prefers-color-scheme:dark)').addListener(appearance)
function toast(message){
  $('toast').textContent=message
  if(message)animateIn($('toast'),[{opacity:0,translate:'0 8px'},{opacity:1,translate:'0 0'}],170)
  clearTimeout(toastTimer)
  toastTimer=setTimeout(()=>$('toast').textContent='',3800)
}
function request(path,key,body,ai=false,gradingCount=0,explain=false,importing=false,task=null){
  return new Promise((resolve,reject)=>{
    const id=++seq
    pending.set(id,{resolve,reject,ai,gradingCount,explain,importing})
    if(ai){
      const cancel=()=>{
        if(!pending.delete(id))return
        reject(new ReviewError(importing?'已取消，未添加试卷。':'已取消审查'))
        Native.cancelAI?.(id)
      }
      if(task)task.cancel=cancel
      else stopReview=cancel
      if(!task)loadingStatus(importing?'正在生成试卷，取消将放弃入库…':gradingCount?'正在判分，取消后未判定的简答按半对交卷':'正在请求 AI 审查…')
    }
    try{
      if(importing&&Native.generate)Native.generate(id,path,key,body)
      else Native.request(id,path,key,body,ai)
    }catch(e){pending.delete(id);reject(e)}
  }).finally(()=>{
    if(ai&&!task){stopReview=null;loadingStatus()}
  })
}
function receive(id,status,text){
  const job=pending.get(id)
  if(!job)return
  pending.delete(id)
  try{
    if(status===-2)throw new ApiError(5002,'此安装包未配置题岸服务地址，请先配置 HTTPS 网关并重新构建')
    if(status<=0)throw new ApiError(5002,status<0?'无法验证服务证书，请检查设备时间':'连接失败，请检查网络后重试')
    if(job.ai){
      if(status!==200){
        if(job.importing&&[400,413,415,422].includes(status))throw new ReviewError('当前模型无法处理这些资料，请核对附件格式、大小和模型能力。')
        throw new ReviewError(httpProblem(status))
      }
      if(job.importing)return job.resolve(completionContent(text,2097152))
      if(job.explain)return job.resolve(parseExplanationCompletion(text))
      return job.resolve(job.gradingCount?parseGrading(text,job.gradingCount):parseCompletion(text))
    }
    const r=JSON.parse(text)
    if(!Number.isInteger(r.code)||typeof r.message!=='string')throw Error()
    if(r.code)throw new ApiError(r.code,r.message)
    if(status!==200||!r.data)throw Error()
    job.resolve(r.data)
  }catch(e){job.reject(e instanceof ApiError||e instanceof ReviewError?e:new ApiError(5003,'服务响应异常'))}
}
function post(path,key,body='{}'){return request(path,key,body)}
function storeToken(value){if(!Native.save('session',value))throw new ApiError(5004,'无法保存登录状态')}
function read(key,fallback){try{return JSON.parse(localStorage.getItem(key))??fallback}catch{return fallback}}
function write(key,value){
  try{localStorage.setItem(key,JSON.stringify(value))}
  catch{toast('本机存储空间不足，未保存本次数据')}
}
function personal(name){return user.id+'_'+user.major+'_'+name}
function reportPractice(item){
  if(personalId(item?.id)||!token)return
  const key=personal('pending-practice')
  syncPractice(token,user.major,()=>Native.loadStudy(key),value=>Native.saveStudy(key,value),item)
}
function get(name,fallback=[]){
  if(!user?.id)return fallback
  const raw=Native.loadStudy(personal(name))
  try{return raw?JSON.parse(raw):fallback}catch{return fallback}
}
function put(name,data){
  if(!user?.id)return false
  if(Native.saveStudy(personal(name),JSON.stringify(data)))return true
  toast('记录未保存，请检查存储空间')
  return false
}
function esc(s){return String(s??'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;')}
function markdown(text,cls=''){
  return '<div class="reviewMath '+cls+'">'+esc(text)+'</div>'
}
function optionText(letter,text){
  return '<strong>'+esc(letter)+'</strong>'+markdown(text,'optionText')
}
function referenceText(q){
  if(!objective(q))return markdown(q.reference||'暂无','reference')
  return q.answer.map(letter=>'<div class="reference">'+optionText(letter,q.options[letter.charCodeAt(0)-65])+'</div>').join('')
}
function bind(fn){return actions.push(fn)-1}
function btn(label,fn,cls='',disabled=false){
  return '<button class="'+cls+'" data-act="'+bind(fn)+'" '+(disabled?'disabled':'')+'>'+label+'</button>'
}
function tile(title,detail,fn,icon=''){
  return btn((icon?pic(icon):'')+'<span><strong>'+esc(title)+'</strong><small>'+esc(detail)+'</small></span>',fn,'tile')
}
function pic(name){return '<img alt="" src="ic_'+name+'.svg">'}
function field(id,label,value='',type='text'){
  const input='<input id="'+id+'" type="'+type+'" value="'+esc(value)+'">'
  if(type!=='password')return '<label>'+esc(label)+input+'</label>'
  return '<label for="'+id+'">'+esc(label)+'</label><div class="secret">'+input+btn(pic('reveal'),()=>{
    const el=$(id),show=el.type==='password'
    el.type=show?'text':'password'
    el.nextElementSibling.innerHTML=pic(show?'conceal':'reveal')
    el.nextElementSibling.setAttribute('aria-label',show?'隐藏内容':'显示内容')
  },'reveal')+'</div>'
}
function select(id,label,items,value){
  return '<label>'+label+'<select id="'+id+'">'+items.map(([v,n])=>'<option value="'+esc(v)+'" '+(value===v?'selected':'')+'>'+esc(n)+'</option>').join('')+'</select></label>'
}
function row(...items){return '<div class="row">'+items.join('')+'</div>'}
function head(title,backTo,tool=''){
  parentPage=backTo
  return '<header>'+(backTo?btn('‹ 返回',backTo):'')+'<h2>'+esc(title)+'</h2>'+tool+'</header>'
}
const tabs=()=>[home,banks,me]

function page(fn,html,tab=false){
  const old=current,oldY=scrollY
  const previous=Array.from(app.querySelectorAll('.switcher')).map(track=>
    Array.from(track.children).findIndex(el=>el.classList.contains('chosen')))
  current=fn
  app.dataset.page=fn.name
  app.innerHTML='<div class="view">'+html+'</div>'+(tab?nav():'')+([home,banks,me,settings,quiz,result].includes(fn)?nav(true):'')
  Native.setPenAnswer?.(fn===quiz&&!!$('shortAnswer'))
  app.querySelectorAll('header>button').forEach(b=>{
    if(b.textContent==='‹ 返回'){b.classList.add('returnButton');b.setAttribute('aria-label','返回')}
  })
  app.querySelectorAll('.reviewMath').forEach(renderReviewMath)
  if(tab)attachTrack(app.querySelector('.bottomNav'),tabs().includes(old)?tabs().indexOf(old):null)
  app.querySelectorAll('.switcher').forEach((track,i)=>attachTrack(track,fn===old?previous[i]:null))
  app.querySelectorAll('.reveal').forEach(el=>el.setAttribute('aria-label','显示内容'))
  const keep=old===fn&&[settings,quiz,me,paperUpload].includes(fn)
  window.scrollTo(0,keep?oldY:0)
  if(old!==fn&&fn!==quiz){
    const view=app.querySelector('.view')
    view.classList.add('arrive')
    view.onanimationend=e=>{if(e.target===view)view.classList.remove('arrive')}
  }
}
function reset(){
  previewObserver?.disconnect();previewObserver=null
  disposeArtwork()
  closeWriting()
  actions=[];clearTimeout(timer);parentPage=null
}
function back(){
  const viewer=document.querySelector('.pictureViewer[open]')
  if(viewer){viewer.close();return true}
  if(closePrompt){closePrompt();return true}
  if(stopReview){stopReview();return true}
  if(busy)return true
  if(backWriting())return true
  if($('modeMenu')&&!$('modeMenu').hidden){closeModePicker();return true}
  if(current===quiz&&card){setCard(false);return true}
  if(!parentPage)return false
  run(parentPage)
  return true
}
async function run(fn){
  if(busy||!fn)return
  try{
    const p=fn()
    if(p&&typeof p.then==='function'){
      busy=true
      if(!stopReview)loadingStatus()
      document.body.classList.add('busy')
      app.setAttribute('aria-busy','true')
      app.inert=true
      await p
    }
  }catch(e){
    if(expired(e)){clearSession();login()}
    toast(e instanceof ApiError||e instanceof ReviewError?e.message:'操作未完成，请重试')
  }finally{busy=false;app.inert=false;app.removeAttribute('aria-busy');document.body.classList.remove('busy')}
}
app.addEventListener('click',e=>{
  const b=e.target.closest('[data-act]')
  if(b&&!b.disabled)run(actions[b.dataset.act])
})
function clearSession(){
  storeToken('');localStorage.removeItem('menu')
  cancelAnswerReviews();recentReviews.clear();clearNavigation();lib=null;adminSearch=''
  token='';user=dir=session=subject=remoteDirectory=null;schools=[];search=kind=activeMajor='';online=false
}
async function logout(){
  if(!await ask('退出登录？','下次登录需要联网，本机练习记录会保留。','退出登录',{danger:true}))return
  const old=token
  clearSession();login()
  try{await post('account/logout',old)}catch{toast('已在本机退出，服务端未确认')}
}

function gate(text,action='重新同步'){
  reset()
  page(gate,'<div class="login"><div class="hero"><h1>题岸</h1>'+esc(text)+'</div>'+btn(action,sync,'wide primary')+btn('退出登录',logout,'wide')+'</div>')
}

function openCachedMenu(){
  const m=read('menu',null)
  try{
    if(!token||m?.schema!==2||m.hash!==Native.hash(token)||!m.user.id||m.user.role==='guest'||
      !hasProgram(m.user,m.schools)||![m.dir.subjects,m.dir.placements,m.dir.snapshot.banks].every(Array.isArray)||
      !m.dir.snapshot.banks.every(b=>/^C\d{6}-P\d{6}$/.test(b.code)))return false
    user=m.user;schools=m.schools;setDirectory(m.dir)
    migrateHistory()
    home()
    return true
  }catch{return false}
}
async function sync(){
  if(!token)return login()
  const destination=[banks,settings,me].includes(current)?current:home
  online=false
  try{
    const info=await accountInfo(token)
    user=info.user;schools=info.schools
    if(user.role==='guest'){localStorage.removeItem('menu');return gate('当前账号暂无使用权限，请联系管理员授权。','重新检查权限')}
    if(!hasProgram(user,schools)){
      localStorage.removeItem('menu')
      if(user.role==='admin'&&!schools.length){setDirectory(buildDirectory({banks:[]}));online=true;return me()}
      return program()
    }
    const data=await catalog(token)
    user=data.user;setDirectory(data.directory);online=true
    reportPractice()
    migrateHistory()
    write('menu',{schema:2,hash:Native.hash(token),user,schools,dir:remoteDirectory})
    if(!dir.majors.some(m=>m.code===activeMajor))activeMajor=''
    subject=subject?dir.subjects.find(s=>s.id===subject.id)||null:null
    destination()
  }catch(e){
    if(expired(e))throw e
    if(e.code!==5002)localStorage.removeItem('menu')
    const menu=read('menu',null)
    if(e.code===5002&&menu?.schema===2&&menu.hash===Native.hash(token)&&(!user||user.id===menu.user.id&&user.major===menu.user.major)){
      user=menu.user;schools=menu.schools;setDirectory(menu.dir);home()
    }else gate(menu&&menu.schema!==2?'题库编码已更新，请联网同步一次目录':'暂时无法同步账号或题库')
    throw e
  }
}
function all(){return dir.snapshot.banks}
function migrateHistory(){
  const history=get('history')
  let changed=false
  for(const a of history){
    if(!a.bankCode?.startsWith(user.major+'-'))continue
    const matches=all().filter(b=>b.id===a.bankId&&b.canPractice)
    if(matches.length===1){
      a.bankCode=matches[0].code
      changed=true
    }
  }
  if(changed)put('history',history)
}
function allowedSource(m){
  return all().find(b=>b.id===m.bank&&b.code===m.code&&b.version===m.version&&b.canPractice)
}
function logs(){
  return visibleAttempts(get('history'),all()).filter(a=>a.bankCode||a.origins?.length===a.total&&a.origins.every(allowedSource))
}
function replay(record){
  const detail=recentReviews.get(record.attemptId)
  if(detail)record={...detail,title:record.title}
  if(!record.answers)return toast('答题明细仅在本次运行中可用，成绩已保留。')
  if(record.bankCode)return start(all().find(b=>b.code===record.bankCode&&b.id===record.bankId),'',record)
  if(record.origins?.some(m=>!allowedSource(m)))return toast('这道题的版本或权限已变更')
  if(detail?.questions){
    return begin({bank:{id:record.bankId,version:record.version,title:record.title,questions:detail.questions},
      group:record.group,origins:record.origins,origin:current,index:0,study:false,record})
  }
  const papers=new Map(),questions=[]
  for(const m of record.origins){
    const item=allowedSource(m)
    if(!item)return toast('这道题的版本或权限已变更')
    if(!papers.has(m.bank)){
      const cached=get('paper_'+m.bank,null)
      if(!validBank(cached,item))return toast('请先打开原卷，恢复本机缓存')
      papers.set(m.bank,new Map(cached.questions.map(q=>[q.id,q])))
    }
    const q=papers.get(m.bank).get(m.qid)
    if(!q)return toast('找不到原题，请重新练习')
    questions.push(q)
  }
  begin({bank:{title:record.title,questions},group:record.group,origins:record.origins,origin:current,index:0,study:false,record})
}
function paperScores(){return get('lastScores',null)||latestScores(get('history'))}

function passwordPage(){
  reset()
  page(passwordPage,head('修改密码',me)+field('old','原密码','','password')+field('new','新密码','','password')+field('again','确认新密码','','password')+btn('保存',async()=>{
    if($('new').value!==$('again').value)return toast('两次密码不一致')
    await changePassword(token,$('old').value,$('new').value)
    clearSession();login();toast('密码已修改，请重新登录')
  },'wide primary'))
}
const delayOptions=[100,500,1000,2000,3000]
function delayMs(){return delayOptions.includes(pref.delayMs)?pref.delayMs:1000}

function sameMark(a,b){return ['kind','bank','version','qid'].every(k=>a[k]===b[k])}
function sourceAt(i){
  const s=session
  return s.origins?.[i]||{bank:s.bank.id,version:s.bank.version,qid:s.bank.questions[i].id,title:s.bank.title}
}
function updateMarks(kind,changes){
  if(!changes.length)return
  const old=get('marks'),added=[],keys=new Set()
  const key=m=>JSON.stringify([m.bank,m.version,m.qid])
  for(const [i,enabled] of changes){
    const origin=sourceAt(i),q=session.bank.questions[i]
    keys.add(key(origin))
    if(enabled)added.push({...origin,kind,stem:q.stem.slice(0,100)||'图片题',question:{...q,id:origin.qid}})
  }
  const rest=old.filter(m=>m.kind!==kind||!keys.has(key(m)))
  if(added.length||rest.length!==old.length)put('marks',added.concat(rest))
}
function judgment(i,state){
  if(state==='wrong'||state==='fallback')return [i,true]
  if(state==='right'&&session.group==='wrong')return [i,false]
}
function startGroup(g,type,origin){
  const origins=[],questions=[],papers=new Map()
  for(const m of g.items){
    const item=all().find(b=>b.id===m.bank&&b.version===m.version&&b.canPractice)
    if(!item)continue
    let q=m.question
    if(q?.id!==m.qid||!questionValid(q)){
      if(!papers.has(item.id)){
        const cached=get('paper_'+item.id,null)
        papers.set(item.id,validBank(cached,item)?new Map(cached.questions.map(v=>[v.id,v])):new Map())
      }
      q=papers.get(item.id).get(m.qid)
    }
    if(!q)continue
    questions.push(q)
    origins.push({bank:m.bank,version:m.version,qid:m.qid,title:m.title,code:item.code})
  }
  if(!questions.length)return toast('旧题缺少正文，请先联网打开原卷一次')
  const bank={id:'local-collection:'+type+':'+g.subject,version:'local',title:g.subject+(type==='wrong'?' · 错题练习':' · 收藏练习'),questions}
  begin({bank,origin,index:0,study:false,group:type,origins})
  if(questions.length<g.items.length)toast('部分旧题缺少正文，本次未纳入练习')
}
function begin(data){
  cancelAnswerReviews()
  session={...data,model:reviewProfile()?.model||'',answers:data.record?.answers||data.bank.questions.map(q=>({
    p:[],text:'',blanks:fillParts(q).filter((_,i)=>i%2).map(()=>''),seen:false
  }))}
  card=false
  if(data.record)result()
  else quiz()
}
async function start(item,qid='',record=null,origin=current){
  if(!item?.canPractice)return toast('此试卷尚未开放练习权限')
  if(record&&(record.version!==item.version||record.answers?.length!==item.count))return toast('原作答不可用，无法复现本次练习')
  let bank=get('paper_'+item.id,null)
  const cached=validBank(bank,item)
  if(!cached&&personalId(item.id))return toast('本地试卷读取失败，请重新导入。')
  if(!cached)bank=await download(token,item)
  await syncPictures(bank,item)
  if(!cached){
    const name='paper_'+item.id
    if(!put(name,bank))throw new ApiError(5004,'无法保存题库，请检查本机空间')
    try{
      updateImageIndex(personal(name),bank.questions,Native.loadStudy('stem-index'),
        data=>Native.saveStudy('stem-index',data),digest=>Native.deleteImage?.(digest))
    }catch{/* Keep images if the cache index cannot be updated. */}
  }
  const index=qid?bank.questions.findIndex(q=>q.id===qid):0
  if(index<0)return toast('当前版本找不到这道题')
  const study=!!qid||(!record&&mode==='recite')
  begin({bank,item,origin,index,study,record})
  if(!record&&!qid){
    put('last',item.id)
    if(!study){session.reported=true;reportPractice(item)}
  }
}
async function leave(){
  const from=session.origin
  if(!session.record&&(!session.study||session.answers.some(answered))&&
    !await submissionPrompt(true,'退出后，本次未交卷的作答不会保存。'))return
  cancelAnswerReviews();session=null;card=false
  from()
}
function jump(i,scrub=false){
  if(i<0||i>=session.answers.length)return
  const step=Math.sign(i-session.index)
  session.index=i;card=false;quiz(scrub)
  window.scrollTo(0,0)
  if(step&&!scrub)animateIn(app.querySelector('.paper section'),[{opacity:.25,transform:'translateX('+step*32+'px)'},{opacity:1,transform:'none'}],210)
}
function answered(a){return !!(a.p.length||a.text.trim()||a.image||fillSummary(a.blanks))}
function stateAt(i){
  const s=session,a=s.answers[i],q=s.bank.questions[i]
  if(s.study)return a.seen?'seen':''
  if(s.record?.states)return s.record.states[i]
  if(s.record&&objective(q))return correct(a.p,q.answer)?'right':'wrong'
  if(q.type==='short'&&a.review?.verdict==='部分正确')return 'partial'
  if(q.type==='short'&&a.review?.verdict==='正确')return 'right'
  if(q.type==='short'&&a.review?.verdict==='错误')return 'wrong'
  if(!pref.instant&&!s.record)return answered(a)?'selected':''
  return progressState(q,a.seen,a.p,a.blanks,!!a.checked,a.review?.verdict||'')
}
function numbers(){
  return '<div class="numbers">'+session.answers.map((a,i)=>btn(i+1,()=>jump(i),stateAt(i)+(session.index===i?' current':''))).join('')+'</div>'
}
async function grade(){
  const s=session,qs=s.bank.questions
  clearTimeout(timer)
  if(s.study||s.record)return
  const config=reviewProfile()
  const verdictList=()=>s.answers.map(a=>a.review?.verdict||'')
  const outstanding=verdicts=>pendingShorts(qs,s.answers.map(a=>a.text),verdicts,s.answers.map(a=>a.image||''))
  function summary(){
    const pending=outstanding(verdictList())
    return (qs.some((q,i)=>objective(q)&&!s.answers[i].p.length)?'未答的客观题计错。':'')+
    (qs.some(q=>q.type==='fill')?'填空题须逐空答对。':'')+
    (qs.some(q=>q.type==='short')?'简答题空白计错，部分正确计 0.5 题。':'')+
    (qs.some(q=>q.type==='short'&&q.stemImages?.length)?'含图简答题不发送给文字模型，已作答按未审查规则计半分。':'')+
    (pending.length?(config?'交卷将向配置的 AI 接口合并发送 '+pending.length+' 道待判简答题、作答和可用参考答案，可能产生费用。'+
      (pending.some(item=>item.image)?'手写作答以图片分批发送，需模型支持图片输入。':''):'')+
      '无法审查时按半对计入错题集。':'')
  }
  const confirmation=submissionPrompt(false,'')
  s.awaiting=()=>{
    const waiting=awaitingVerdict()
    $('accept').disabled=waiting
    $('accept').textContent=waiting?'等待审查…':'确认交卷'
    $('promptNote').textContent=(summary()||'交卷后可查看成绩和逐题解析。')+(waiting?'可返回答题页取消审查。':'')
  }
  s.awaiting()
  const accepted=await confirmation
  delete s.awaiting
  if(session!==s||!accepted||awaitingVerdict())return
  cancelAnswerReviews()
  const verdicts=verdictList(),pending=outstanding(verdicts)
  if(pending.length&&config){
    const typed=pending.filter(item=>!item.image),ink=pending.filter(item=>item.image)
    const groups=typed.length?[typed]:[]
    for(let i=0;i<ink.length;i+=6)groups.push(ink.slice(i,i+6))
    for(const group of groups){
      try{
        const grades=await request(config.endpoint,config.key,gradingBody(config.model,group),true,group.length)
        grades.forEach((v,i)=>{verdicts[group[i].page]=v})
      }catch{break}
      if(session!==s)return
    }
  }
  const changes=[]
  const states=qs.map((q,i)=>{
    const a=s.answers[i]
    const state=submissionState(q,a.p,a.text,verdicts[i],a.blanks,!!a.image)
    if(q.type==='fill')a.checked=true
    if(!objective(q)||a.p.length)changes.push(judgment(i,state))
    return state
  })
  updateMarks('wrong',changes.filter(Boolean))
  s.record={bankId:s.bank.id,bankCode:s.item?.code,version:s.bank.version,title:s.bank.title,states,
    correct:states.reduce((n,v)=>n+credit(v),0),total:qs.length,graded:states.filter(v=>v!=='self').length,
    date:new Date().toISOString().slice(0,10),attemptId:String(Date.now()),answers:s.answers}
  if(s.group)Object.assign(s.record,{origins:s.origins,group:s.group,bankCode:''})
  else put('lastScores',latestScores([s.record],paperScores()))
  // Keep full answers (including photos) in memory only, as in Index.ets.
  for(const answer of s.answers)inkPads.delete(answer)
  recentReviews.set(s.record.attemptId,{...s.record,questions:qs})
  while(recentReviews.size>50)recentReviews.delete(recentReviews.keys().next().value)
  const history=[s.record,...get('history')].slice(0,50)
  put('history',history.map(({answers,states,questions,...summary})=>summary))
  result()
}
function tablet(){return matchMedia('(min-width:840px) and (min-height:400px)').matches}
function result(){
  reset();card=false
  const s=session,r=s.record,questions=s.bank.questions
  s.index=Math.max(0,s.answers.findIndex((_,i)=>stateAt(i)!=='right'))
  if(tablet())return quiz()
  const mistakes=questions.map((q,i)=>{
    if(stateAt(i)==='right')return ''
    const a=s.answers[i]
    return '<article class="card mistakeReview"><div class="heading"><b>第 '+(i+1)+' 题 · '+questionName(q.type)+'</b>'+
      favoriteButton(i,result)+'</div>'+(!objective(q)?submittedVerdict(i):'')+illustrated(q)+
      myAnswer(q,a,true)+'<hr>'+referenceBlock(q)+
      (q.type==='short'&&!q.stemImages?.length?answerPanel(q,a,i):'')+'</article>'
  }).join('')
  page(result,head('练习复盘',leave)+'<div class="resultScore"><small>'+esc(r.title)+'</small><h1>'+pointsLabel(r.correct,r.graded??r.total)+'</h1>'+
    scoreNotes()+'</div>'+(questions.some(q=>q.type==='short')?'<h3>答题卡</h3>'+numbers()+cardLegend():'')+
    '<h3>'+(mistakes?'错题与自评':'全部答对了！')+'</h3>'+mistakes+
    btn('查看解析',()=>jump(s.index),'wide chosen')+btn('返回题库',leave,'primary wide'))
}
function scoreNotes(){
  const r=session.record
  return '答对 '+r.correct+' / '+r.total+' 题'+
    (session.group?'<small>本次是独立练习，成绩不计入原卷。</small>':'')+
    (r.states?.includes('fallback')?'<small>未能判定的简答题按半对计分，已加入错题集。</small>':'')+
    (r.graded<r.total?'<small>按 '+r.graded+' 道已判定题计分，另有 '+(r.total-r.graded)+' 题待自评</small>':'')
}
function submittedVerdict(i){
  const state=stateAt(i)
  const label={right:'回答正确',wrong:answered(session.answers[i])?'回答错误':'未作答 · 计错',
    partial:'部分正确 · 计 0.5 题',fallback:'未能判定 · 计 0.5 题，已加入错题集',self:'无可用标准答案 · 待自评'}[state]
  return label?'<p class="card '+state+'">'+label+'</p>':''
}
function cardLegend(){
  return '<div class="legend"><span class="right">正确</span><span class="partial">半对</span><span class="wrong">错误</span><span class="self">待自评</span></div>'
}
function myAnswer(q,a,full=false){
  const text=objective(q)?a.p.map(k=>String.fromCharCode(65+k)).join('、'):q.type==='fill'?fillSummary(a.blanks):a.text.trim()
  return '<p>我的答案　'+esc(text||(a.image?'手写':'未作答'))+'</p>'+inkPreview(a)+
    (full&&objective(q)?a.p.map(k=>markdown(q.options[k])).join(''):'')
}

function referenceBlock(q){
  return '<div class="solutionText"><b>'+(q.answerSource==='student_reference'?'学生参考 · 仅供参考':'参考答案')+'</b>'+
    referenceText(q)+(q.analysis?'<small>解析</small>'+markdown(q.analysis,'analysis'):'')+'</div>'
}
function favoriteButton(i,refresh=quiz){
  const fav=get('marks').some(m=>sameMark(m,{...sourceAt(i),kind:'favorite'}))
  return btn(fav?'★ 已收藏':'☆ 收藏',()=>{updateMarks('favorite',[[i,!fav]]);refresh()},'favorite'+(fav?' chosen':''))
}
function nextMistake(){
  const s=session
  for(let n=1;n<=s.answers.length;n++){
    const i=(s.index+n)%s.answers.length
    if(['wrong','partial','fallback'].includes(stateAt(i)))return jump(i)
  }
}
function canCheckFill(q){
  return q.type==='fill'&&q.answerSource!=='student_reference'&&fillParts(q).every((part,i)=>i%2===0||!!part)
}
function answerStats(){
  const s=session,r=s.record
  const count=r?r.correct:s.study?s.index+1:s.answers.filter(answered).length
  const total=r?Math.max(1,r.graded??r.total):s.answers.length
  return '<div class="answerStats"><small>'+(r?'答对 '+count+' / '+r.total+' 题':(s.study?'第 '+count+' 题':'已答 '+count+' / '+total))+
    '</small><progress value="'+count+'" max="'+total+'"></progress></div>'
}
function quizAside(q,end){
  const {record:r,study}=session
  const summary=r?'<div class="paperSummary"><strong>本次得分</strong><h2>'+pointsLabel(r.correct,r.graded??r.total)+'</h2>'+scoreNotes()+'</div>':
    study&&objective(q)?'<div class="paperSummary reciteHelp">'+referenceBlock(q)+'</div>':
    '<div class="paperSummary modeSummary"><b>'+esc(quizSubject())+'</b><h3>'+(study?'背题模式':'刷题模式')+
      '</h3><small>'+(study?'对照参考答案学习':pref.instant?'即时判题已开启':'交卷前可修改答案')+'</small></div>'
  return '<aside class="collapsed"><div class="answerPanel"><div class="heading"><h3>'+(r?'答题结果':'答题卡')+'</h3>'+
    btn('收起',()=>setCard(false),'hideCard')+'</div>'+answerStats()+
    '<button id="portraitToggle" aria-expanded="false" data-act="'+bind(()=>setCard(!card))+'">展开答题卡 ↓</button>'+
    numbers()+(r?cardLegend():'')+btn(r?'返回题库':study?'完成背题':'交卷',end,'wide primary')+'</div>'+summary+'</aside>'
}
function quiz(scrubbing=false){
  reset()
  const s=session,{bank,index:i,record,study}=s,q=bank.questions[i],a=s.answers[i]
  const n=s.answers.length,readonly=!!record||study,done=resolved(q,a.p),canFill=canCheckFill(q)
  const show=readonly||!!(pref.instant&&done)||!!(a.checked&&canFill)
  const signed=!!token&&pref.comments!==false&&!record
  const eligible=signed&&(study||pref.instant&&(objective(q)?done:!!a.checked&&(canFill?a.blanks.every(v=>v.trim()):answered(a))))
  const discuss=eligible&&!s.group&&!personalId(bank.id)
  const wide=tablet()
  a.seen=true
  const marks=get('marks')
  function changeMode(value){
    s.study=value==='recite'
    if(!s.study&&!s.group&&!s.reported){s.reported=true;reportPractice(s.item)}
    quiz()
  }
  function scheduleNext(){
    if(!pref.instant||!pref.autoNext||readonly||i===n-1||!['right','wrong'].includes(stateAt(i)))return
    clearTimeout(timer)
    timer=setTimeout(()=>{if(current===quiz&&session===s&&s.index===i)jump(i+1)},delayMs())
  }
  function pick(k){
    if(readonly||pref.instant&&done)return
    cancelAnswerReview(a)
    a.p=toggle(a.p,k,q.type==='multiple')
    if(pref.instant&&resolved(q,a.p))updateMarks('wrong',[judgment(i,correct(a.p,q.answer)?'right':'wrong')].filter(Boolean))
    quiz()
    animateIn(app.querySelectorAll('.option')[k],[{transform:'scale(.975)'},{transform:'scale(1)'}],145)
    scheduleNext()
  }
  function check(){
    if(canFill&&!a.blanks.every(v=>v.trim()))return toast('请先填完所有空格')
    if(!answered(a))return toast('请先写下你的答案')
    a.checked=true
    if(canFill)updateMarks('wrong',[judgment(i,stateAt(i))].filter(Boolean))
    quiz()
    if(canFill)scheduleNext()
  }
  function forward(submit){
    if(readonly)return submit?leave():jump(i+1)
    if(canFill&&!a.checked){
      a.checked=true
      if(pref.instant)updateMarks('wrong',[judgment(i,stateAt(i))].filter(Boolean))
      quiz()
      if(pref.instant)return scheduleNext()
      timer=setTimeout(()=>{
        if(current===quiz&&session===s&&s.index===i&&a.checked)run(()=>submit?grade():jump(i+1))
      },1000)
      return
    }
    return submit?grade():jump(i+1)
  }
  let content=illustrated(q)
  if(q.type==='fill'&&!record&&(!study||canFill)){
    const rich=richFill(q)
    const fields=fillParts(q).map((part,j)=>{
      if(j%2===0)return rich?'':esc(part)
      const slot=(j-1)/2,label='第'+(slot+1)+'空'
      const state=fillState(a.blanks[slot],part,show&&canFill)
      const key=study||show&&canFill&&state==='idle'
      const input=key?'<span class="blankKey '+(study?'right':'partial')+'">'+esc(part||'未提供')+'</span>':
        '<input aria-label="'+label+'" class="blank '+state+'" data-slot="'+slot+'" maxlength="2000" value="'+esc(a.blanks[slot])+'" '+(show?'readonly':'')+'>'+
        (show&&state==='wrong'?'<span class="blankKey right">'+esc(part)+'</span>':'')
      return rich?'<label>'+label+' '+input+'</label>':input
    }).join('')
    content=rich?content+fields:'<div class="stem">'+fields+'</div>'
  }
  if(s.group==='wrong'&&!marks.some(m=>sameMark(m,{...sourceAt(i),kind:'wrong'})))content+='<small>已移出错题集</small>'
  if(record?.states&&!objective(q))content+=submittedVerdict(i)
  if(objective(q)){
    if(!readonly&&pref.instant&&q.type==='multiple'&&!done)
      content+='<small>'+(a.p.length?'已选项正确，请继续选择':'选全正确项或选错任一项时判题')+'</small>'
    content+=q.options.map((v,k)=>{
      const name=String.fromCharCode(65+k)
      const state=record?(q.answer.includes(name)?'right':a.p.includes(k)?'wrong':'idle'):optionState(q,a.p,k,!!pref.instant,study)
      return btn(optionText(name,v),()=>pick(k),'option wide '+state)
    }).join('')
    if(!readonly&&show)content+='<p class="feedback '+stateAt(i)+'">'+(correct(a.p,q.answer)?'回答正确':'回答错误 · 正确答案 '+esc(q.answer.join('、')))+'</p>'
  }else if(!readonly){
    if(q.type==='short')content+='<div id="shortAnswer">'+inkPreview(a)+
      '<textarea id="written" aria-label="简答题答案" maxlength="2000" placeholder="'+(a.image?'补充文字答案（可选）':wide?'写下你的答案，或用手写笔直接在此书写':'写下你的答案')+'">'+esc(a.text)+'</textarea>'+
      row(btn(a.image?'继续手写':'手写作答',()=>beginWriting(q,a),'inkEntry'))+'</div>'
    if(q.type==='fill'&&!canFill)content+='<small>参考答案无法逐空匹配，交卷后可自行对照。</small>'
    else if(canFill&&!pref.instant&&!a.checked)content+='<small>按标准答案逐空核对，全部填对才得分。</small>'
    if(pref.instant&&(canFill||signed))content+='<div id="checkAnswer"'+(a.checked?' hidden':'')+'>'+
      btn(canFill?signed?'核对答案，查看评论':'核对答案':'完成作答，查看评论',check,'wide chosen',canFill?!a.blanks.every(v=>v.trim()):!answered(a))+'</div>'
  }
  if(record||study&&!objective(q)&&answered(a))content+=myAnswer(q,a)
  if(show)content+='<div id="solution" class="card'+(study&&objective(q)?' reciteReference':'')+'">'+referenceBlock(q)+'</div>'
  if(q.type==='short'&&(!study||answered(a))&&!q.stemImages?.length)content+=answerPanel(q,a,i)
  if(eligible&&objective(q)&&!q.stemImages?.length)content+=answerPanel(q,a,i)
  if(discuss)content+='<div id="discussion" class="card"></div>'
  const end=record||study?leave:()=>forward(true)
  const wideTitle='<div class="tabletOnly quizTitle"><strong>'+esc(record?'练习复盘':quizSubject())+'</strong><small>'+esc(bank.title)+'</small></div>'
  const title=wideTitle+(record?'<h2 class="phoneTitle">练习复盘</h2>':modePicker(study?'recite':'practice',changeMode))
  const returnToBanks=()=>{cancelAnswerReviews();session=null;card=false;banks()}
  const replayPaper=()=>{
    const item=all().find(b=>b.id===bank.id&&b.canPractice)
    if(!item)return returnToBanks()
    mode='practice'
    return start(item,'',null,banks)
  }
  const headerAction=record?btn('再练一次',replayPaper,'chosen tabletOnly')+btn('返回题库',returnToBanks,'primary tabletOnly'):
    btn(study?'完成背题':'交卷',end,study?'chosen tabletOnly':'chosen')
  parentPage=record&&!wide?result:leave
  const nextWrong=record&&record.correct<(record.graded??record.total)?btn('下一道错题',nextMistake,'nextWrong'):''
  const count=(i+1)+' / '+n
  page(quiz,'<header>'+btn('‹ 返回',parentPage)+title+headerAction+'</header>'+
    '<div class="paper"><div class="status"><small>'+esc(bank.title)+(record?' · '+pointsLabel(record.correct,record.graded??record.total):'')+'</small>'+
    '<div class="heading"><b>'+questionName(q.type)+'</b>'+
    '<button id="cardToggle" aria-label="答题卡" aria-expanded="false" data-act="'+bind(()=>setCard(!card))+'">'+count+'</button>'+
    '<span class="tabletOnly">第 '+count+' 题</span></div>'+quizProgress()+'</div>'+
    '<section><div class="favoriteLine">'+favoriteButton(i)+'</div>'+content+'</section>'+
    '<div id="shade" hidden data-act="'+bind(()=>setCard(false))+'"></div>'+quizAside(q,end)+
    '<footer>'+btn('上一题',()=>jump(i-1),'',!i)+nextWrong+
    btn(i===n-1?record?'返回题库':study?'完成背题':'交卷':'下一题',()=>forward(i===n-1),'primary')+'</footer></div>')
  attachProgress()
  attachModePicker()
  if(discuss){
    const node=$('discussion')
    node.loadThread=()=>{
      delete node.loadThread
      mountDiscussion(node,{code:s.item?.code||'',id:bank.id,version:bank.version,qid:q.id})
    }
    if(!scrubbing)node.loadThread()
  }
  card=false
  if(matchMedia('(min-width:840px) and (min-height:400px)').matches){
    const focused=app.querySelector('aside .current')
    if(focused)focused.parentElement.scrollTop=focused.offsetTop-70
  }
  function refreshNumber(){
    app.querySelector('.numbers .current').className=stateAt(i)+' current'
    const segment=$('progress').querySelectorAll('i')[i]
    if(segment&&pref.instant)segment.className=stateAt(i)
  }
  function edit(){
    cancelAnswerReview(a)
    a.checked=false
    refreshReview(i)
    $('discussion')?.remove()
    if($('checkAnswer')){
      $('checkAnswer').hidden=false
      $('checkAnswer').querySelector('button').disabled=canFill?!a.blanks.every(v=>v.trim()):!answered(a)
    }
    refreshNumber()
    app.querySelector('.answerStats').outerHTML=answerStats()
  }
  app.querySelectorAll('.blank').forEach(el=>el.oninput=()=>{a.blanks[+el.dataset.slot]=el.value;edit()})
  if($('written')){
    $('written').oninput=e=>{a.text=e.target.value;edit()}
    enablePenEntry(q,a)
  }
}

document.addEventListener('visibilitychange',()=>{if(document.hidden)clearTimeout(timer)})
app.addEventListener('pointerdown',()=>clearTimeout(timer),true)
let swipe
function endSwipe(commit){
  if(!swipe)return
  const {section,x}=swipe
  swipe=null
  section.style.transform=''
  if(!section.isConnected||busy||!x)return
  const next=session.index-Math.sign(x)
  if(commit&&Math.abs(x)>60&&next>=0&&next<session.answers.length)jump(next)
  else animateIn(section,[{transform:'translateX('+x*.45+'px)'},{transform:'none'}],150)
}
app.addEventListener('touchstart',e=>{
  endSwipe(false)
  const section=e.target.closest('.paper section')
  if(!section||busy||card||e.touches.length!==1||e.target.closest('input,textarea,.md-table,.katex-display,pre code'))return
  const rich=e.target.closest('.reviewMath')
  if(rich&&rich.scrollWidth>rich.clientWidth)return
  swipe={section,start:e.touches[0],x:0}
},{passive:true})
app.addEventListener('touchmove',e=>{
  if(!swipe)return
  const x=e.touches[0].clientX-swipe.start.clientX,y=e.touches[0].clientY-swipe.start.clientY
  if(Math.abs(y)>10&&Math.abs(x)<2*Math.abs(y))return endSwipe(false)
  if(Math.abs(x)<10&&!swipe.x)return
  swipe.x=x
  if(!pref.quiet&&!matchMedia('(prefers-reduced-motion:reduce)').matches)
    swipe.section.style.transform='translateX('+x*.45+'px)'
},{passive:true})
app.addEventListener('touchcancel',()=>endSwipe(false),{passive:true})
app.addEventListener('touchend',()=>endSwipe(true),{passive:true})

function aiKey(){return 'review-'+user.id}
function aiConfig(from,afterSave=null){
  if(!user?.id)return login()
  reset()
  const old=reviewProfile()
  function config(){
    const endpoint=reviewEndpoint($('endpoint').value)
    return validate({endpoint,model:$('model').value.trim(),key:$('key').value.trim()||(old?.endpoint===endpoint?old.key:'')})
  }
  page(aiConfig,head('AI 审查',from)+'<p class="muted">手动审查或讲解只发送当前题目及相关作答。手写将发送裁边后的笔迹、文字、贴纸及附图，需支持图片的模型。测试连接仅发送示例题。确认交卷时会将已答且未判定的简答题、作答和可用参考答案分组发送，文字合并请求，手写每批最多 6 题，仅请求判定。服务商可能收费。</p>'+
    select('preset','模型服务',[['flash','DeepSeek Flash'],['pro','DeepSeek V4 Pro'],['custom','自定义接口']],useDeepSeekPreset(old||{})?(old?.model===DEEPSEEK_PRO?'pro':'flash'):'custom')+
    '<div id="custom">'+field('endpoint','HTTPS 接口',old?.endpoint||DEEPSEEK_ENDPOINT)+field('model','模型名称',old?.model||DEEPSEEK_FLASH)+'</div>'+
    field('key',old?'API 密钥（同一接口可留空沿用）':'API 密钥','','password')+
    btn('保存',()=>{
      const next=config()
      if(!Native.save(aiKey(),JSON.stringify(next)))return toast('保存失败')
      updateProfile(old,next)
      from()
      if(afterSave)return afterSave()
    },'wide primary')+
    btn('测试连接',async()=>{const c=config();await request(c.endpoint,c.key,reviewBody(c.model,{type:'short',stem:'1+1 等于多少？'},'2'),true);toast('连接成功')},'wide')+
    (old?btn('清除配置',async()=>{
      if(!await ask('清除 AI 配置？','将删除本机保存的接口、模型和 API 密钥。','清除配置',{danger:true}))return
      if(Native.save(aiKey(),'')){updateProfile(old,null);from()}
      else toast('清除失败，请重试')
    },'wide wrong'):''))
  const preset=$('preset')
  let custom=[preset.value==='custom'?old.endpoint:'',preset.value==='custom'?old.model:'']
  $('custom').hidden=preset.value!=='custom'
  preset.onchange=()=>{
    const isCustom=preset.value==='custom'
    if(!$('custom').hidden&&!isCustom)
      custom=[$('endpoint').value,$('model').value]
    $('custom').hidden=!isCustom
    $('endpoint').value=isCustom?custom[0]:DEEPSEEK_ENDPOINT
    $('model').value=isCustom?custom[1]:preset.value==='pro'?DEEPSEEK_PRO:DEEPSEEK_FLASH
    $('key').value=''
  }
  preset.onchange()
}

token=Native.read('session')||''
if(token){if(!openCachedMenu())run(sync)}
else login()


