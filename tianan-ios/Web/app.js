'use strict'
const $=id=>document.getElementById(id), app=$('app'), pending=new Map()
let seq=0, actions=[], busy=false, toastTimer, timer, current, parentPage, token='', user, schools=[], dir, online=false
let mode='practice', subject=null, search='', kind='', session, card=false
const deviceStore=Native.hashImage?{
  getItem:key=>Native.loadStudy('prefs_'+key)||null,
  setItem:(key,value)=>{if(!Native.saveStudy('prefs_'+key,value))throw Error()},
  removeItem:key=>Native.saveStudy('prefs_'+key,'')
}:window.localStorage
const pref=read('settings',{})
function appearance(){
  document.body.classList.toggle('dark',pref.theme==='深色'||(!pref.theme||pref.theme==='跟随系统')&&(typeof Native.systemDark==='function'?Native.systemDark():matchMedia('(prefers-color-scheme:dark)').matches))
  document.body.classList.toggle('quiet',!!pref.quiet)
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
function request(path,key,body,ai=false,gradingCount=0,explain=false,importing=false){
  return new Promise((resolve,reject)=>{
    const id=++seq
    pending.set(id,{resolve,reject,ai,gradingCount,explain,importing})
    if(ai){
      stopReview=()=>{
        if(!pending.delete(id))return
        reject(new ReviewError(importing?'已取消导入':'已取消审查'))
        Native.cancelAI?.(id)
      }
      loadingStatus(importing?'正在生成试卷，取消将放弃入库…':gradingCount?'正在判分，取消后未判定的简答按半对交卷':'正在请求 AI 审查…')
    }
    try{Native.request(id,path,key,body,ai)}catch(e){pending.delete(id);reject(e)}
  }).finally(()=>{
    if(ai){stopReview=null;loadingStatus()}
  })
}
function receive(id,status,text){
  const job=pending.get(id)
  if(!job)return
  pending.delete(id)
  try{
    if(status===-2)throw new ApiError(5002,'此应用未配置题岸服务地址，请先配置 HTTPS 网关并重新构建')
    if(status<=0)throw new ApiError(5002,status<0?'无法验证服务证书，请检查设备时间':'连接失败，请检查网络后重试')
    if(job.ai){
      if(status!==200)throw new ReviewError(httpProblem(status))
      if(job.importing)return job.resolve(completionContent(text))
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
function read(key,fallback){try{return JSON.parse(deviceStore.getItem(key))??fallback}catch{return fallback}}
function write(key,value){
  try{deviceStore.setItem(key,JSON.stringify(value))}
  catch{toast('本机存储空间不足，未保存本次数据')}
}
function personal(name){return user.id+'_'+user.major+'_'+name}
function reportPractice(item){
  if(isPrivatePaper(item?.id))return
  const key=personal('pending-practice')
  syncPractice(token,user.major,()=>Native.loadStudy(key),value=>Native.saveStudy(key,value),item)
}
function get(name,fallback=[]){
  const raw=Native.loadStudy(personal(name))
  try{return raw?JSON.parse(raw):fallback}catch{return fallback}
}
function put(name,data){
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
function openTab(fn){
  if(fn===current&&!subject){window.scrollTo(0,0);return}
  subject=null;search=kind=''
  fn()
}
function nav(){
  return '<nav aria-label="主导航">'+[[home,'首页','home'],[banks,'题库','book'],[me,'我的','user']].map(([fn,n,i])=>btn(pic(i)+n,()=>openTab(fn),fn===current?'chosen':'')).join('')+'</nav>'
}
function page(fn,html,tab=false){
  const old=current,oldY=scrollY
  const previous=Array.from(app.querySelectorAll('.switcher')).map(track=>
    Array.from(track.children).findIndex(el=>el.classList.contains('chosen')))
  current=fn
  app.dataset.page=fn.name
  app.innerHTML='<div class="view">'+html+'</div>'+(tab?nav():'')
  app.querySelectorAll('.reviewMath').forEach(renderReviewMath)
  if(tab)attachTrack(app.querySelector('nav'),tabs().includes(old)?tabs().indexOf(old):null)
  app.querySelectorAll('.switcher').forEach((track,i)=>attachTrack(track,fn===old?previous[i]:null))
  app.querySelectorAll('.reveal').forEach(el=>el.setAttribute('aria-label','显示内容'))
  const keep=old===fn&&[settings,quiz,collection].includes(fn)
  window.scrollTo(0,keep?oldY:0)
  if(old!==fn&&fn!==quiz){
    const view=app.querySelector('.view')
    view.classList.add('arrive')
    view.onanimationend=e=>{if(e.target===view)view.classList.remove('arrive')}
  }
}
function reset(){actions=[];clearTimeout(timer);parentPage=null}
function back(){
  const viewer=document.querySelector('.pictureViewer[open]')
  if(viewer){viewer.close();return true}
  if(closePrompt){closePrompt();return true}
  if(stopReview){stopReview();return true}
  if(busy)return true
  if(current===quiz&&inkBack())return true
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
  storeToken('');deviceStore.removeItem('menu')
  token='';user=dir=session=subject=null;schools=[];search=kind='';online=false
}
async function logout(){
  if(!await ask('退出登录？','下次登录需要联网，本机练习记录会保留。','退出登录',{danger:true}))return
  const old=token
  clearSession();login()
  try{await post('account/logout',old)}catch{toast('已在本机退出，服务端未确认')}
}
function login(register=false){
  reset()
  page(login,'<div class="login"><section class="hero"><small>题岸 · 学习空间</small><h1>'+(register?'创建账号':'欢迎回来')+'</h1><small>登录后同步学校、专业与可用题库</small></section><section class="card">'+
    field('name','账号')+field('pass','密码','','password')+(register?field('repeat','确认密码','','password'):'')+
    btn(register?'注册并登录':'登录',async()=>{
      if(register&&$('pass').value!==$('repeat').value)return toast('两次密码不一致')
      token=await signIn($('name').value.trim(),$('pass').value,register)
      await sync()
    },'wide primary')+btn(register?'已有账号，去登录':'注册新账号',()=>login(!register),'wide')+'</section></div>')
}
function gate(text){
  reset()
  page(gate,'<div class="login"><div class="hero"><h1>题岸</h1>'+esc(text)+'</div>'+btn('重新同步',sync,'wide primary')+btn('退出登录',logout,'wide')+'</div>')
}
function program(){
  reset()
  const canBack=hasProgram(user,schools)
  page(program,head('学校与专业',canBack?me:null)+select('school','学校',schools.map(s=>[s.code,s.name]),user.school)+'<div id="majors"></div>'+
    btn('确定',async()=>{
      if(!$('major').value)return toast('请选择专业')
      await selectProgram(token,$('school').value,$('major').value)
      deviceStore.removeItem('menu');subject=null;search=kind='';dir=null
      await sync()
    },'wide primary')+btn('退出登录',logout,'wide'))
  const majors=()=>{$('majors').innerHTML=select('major','专业',(schools.find(s=>s.code===$('school').value)?.majors||[]).map(m=>[m.code,m.name]),user.major)}
  $('school').onchange=majors;majors()
}
function openCachedMenu(){
  const m=read('menu',null)
  try{
    if(!token||m?.schema!==2||m.hash!==Native.hash(token)||!m.user.id||m.user.role==='guest'||
      !hasProgram(m.user,m.schools)||![m.dir.subjects,m.dir.placements,m.dir.snapshot.banks].every(Array.isArray)||
      !m.dir.snapshot.banks.every(b=>/^C\d{6}-P\d{6}$/.test(b.code)))return false
    user=m.user;schools=m.schools;dir=m.dir
    migrateHistory()
    home()
    return true
  }catch{return false}
}
async function sync(){
  online=false
  try{
    const info=await accountInfo(token)
    user=info.user;schools=info.schools
    if(user.role==='guest'){deviceStore.removeItem('menu');return gate('账号待审核，请联系管理员')}
    if(!hasProgram(user,schools)){
      deviceStore.removeItem('menu')
      if(user.role==='admin'&&!schools.length){dir=buildDirectory({banks:[]});online=true;return me()}
      return program()
    }
    const data=await catalog(token)
    dir=data.directory;user=data.user;online=true
    reportPractice()
    migrateHistory()
    write('menu',{schema:2,hash:Native.hash(token),user,schools,dir})
    subject=null;search=kind='';home()
  }catch(e){
    if(expired(e))throw e
    if(e.code!==5002)deviceStore.removeItem('menu')
    const menu=read('menu',null)
    if(e.code===5002&&menu?.schema===2&&menu.hash===Native.hash(token)&&(!user||user.id===menu.user.id&&user.major===menu.user.major)){
      user=menu.user;schools=menu.schools;dir=menu.dir;home()
    }else gate(menu&&menu.schema!==2?'题库编码已更新，请联网同步一次目录':'暂时无法同步账号或题库')
    throw e
  }
}
function all(){return dir.snapshot.banks.concat(localItems())}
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
  if(record.bankCode)return start(all().find(b=>b.code===record.bankCode&&b.id===record.bankId),'',record)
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
function paperCard(b,detail,scores,icon=''){
  const last=previousScore(scores,b)
  return btn((icon?pic(icon):'')+'<span><strong>'+esc(paperTitle(b))+'</strong><small>'+esc(detail)+'</small>'+
    (last?'<small class="last-score">'+esc(last)+'</small>':'')+'</span>',()=>start(b),'tile')
}
function historyList(limit=50){
  return logs().slice(0,limit).map(a=>tile(a.title,a.date+' · '+(a.graded==null?'客观题 ':'')+scoreLabel(a.correct,a.total,a.graded??a.total),()=>replay(a),'clock')).join('')||'<small>交卷后可在这里查看成绩</small>'
}
let directoryPosition
function openSubject(s){
  directoryPosition={from:current,search,y:scrollY}
  subject=s
  if(current!==banks||!matchingPapers(s,'',search).length)search=''
  kind=''
  banks()
}
function courseList(items){
  return '<div class="grid courses">'+items.map(s=>tile(s.title,s.banks.length+' 套题库 · '+s.banks.reduce((n,b)=>n+b.count,0)+' 道题',()=>openSubject(s),'layers')).join('')+'</div>'
}
function home(){
  reset()
  const last=get('last',''),recent=all().find(b=>b.id===last&&b.canPractice)
  const featured=dir.subjects.find(s=>s.banks.some(b=>b.id===recent?.id))||dir.subjects[0]
  const tools=btn(pic('search'),()=>{openTab(banks);$('search').focus()},'searchTool')+btn(pic('sync'),sync,'syncTool')
  const intro=featured?'<section class="hero"><b>'+(recent?'最近练习':'从这里开始')+'</b><h1>'+esc(featured.title)+'</h1><small>'+
    esc(previousScore(paperScores(),recent)||featured.banks.length+' 套题库 · '+featured.banks.reduce((n,v)=>n+v.count,0)+' 道题')+'</small>'+
    btn((recent?'再练一次':'查看试卷')+'　→',()=>recent?start(recent):openSubject(featured),'primary')+'</section>':
    '<section class="hero"><h2>暂无可见课程</h2><small>可同步目录或检查所选专业。</small>'+btn('同步题库',sync,'primary')+'</section>'
  page(home,head('题岸',null,tools)+intro+
    (!online?'<small class="local">本机目录 · 已下载的试卷可离线练习</small>':'')+
    (featured?'<div class="heading"><h3>按科目练习</h3>'+btn('全部题库',()=>openTab(banks),'chosen')+'</div>'+courseList(dir.subjects):'')+
    '<div class="shortcuts">'+btn(pic('mistake')+'错题本',()=>collection('wrong',home))+btn(pic('favorite')+'我的收藏',()=>collection('favorite',home))+'</div>'+
    (logs().length?'<h3>最近成绩</h3>'+historyList(3):''),true)
  app.querySelector('.searchTool').setAttribute('aria-label','搜索题库')
  app.querySelector('.syncTool').setAttribute('aria-label','同步题库')
}
function modePicker(value,selectMode){
  return switcher(['刷题','背题'].map((n,i)=>[n,()=>selectMode(i?'recite':'practice')]),value==='recite'?1:0,'mode')
}
function banks(){
  reset()
  function up(){
    subject=null;kind=''
    search=directoryPosition?.search||''
    const from=directoryPosition?.from||banks
    from()
    window.scrollTo(0,directoryPosition?.y||0)
  }
  page(banks,head(subject?subject.title:'题库',subject?up:home,btn('同步',sync))+
    modePicker(mode,m=>{mode=m;banks()})+
    (subject?'':tile('我的上传','本地题库 · '+localItems().length+' 套',()=>personalLibrary(banks),'book'))+
    '<input type="search" placeholder="搜索课程、套卷或编码" id="search" value="'+esc(search)+'">'+
    (subject?switcher([['','全部'],['chapter','章节'],['assessment','测试'],['other','其他']].map(([v,n])=>[n,()=>{kind=v;banks()}]),['','chapter','assessment','other'].indexOf(kind)):'')+
    '<div id="list"></div>',true)
  const base=actions.length
  const scores=paperScores()
  function list(){
    actions.length=base
    const html=subject?matchingPapers(subject,kind,search).map(b=>paperCard(b,b.code+" · "+b.count+' 题 · '+(b.canPractice?b.desc||'可练习':'未开放练习'),scores)).join(''):
      semesterGroups(dir,'',search).map(g=>'<h3>'+esc(g.name)+'</h3>'+courseList(g.subjects)).join('')
    $('list').innerHTML=html||'<p class="muted">暂无匹配的题库</p>'
  }
  $('search').oninput=e=>{search=e.target.value;list()};list()
}
function me(){
  reset()
  page(me,head('我的',home)+'<section class="hero"><small>'+esc(roleName(user.role))+'</small><h1>'+esc(user.username)+'</h1>'+esc(programName(user,schools))+'</section>'+
    tile('个人题库','导入、练习与管理',()=>personalLibrary(me),'book')+
    tile('练习记录',logs().length+' 次交卷',records,'clock')+tile('错题本','按课程复习',()=>collection('wrong'),'mistake')+
    tile('我的收藏','查看收藏的题目',()=>collection('favorite'),'favorite')+tile('练习与外观','即时判题、评论、主题',settings,'settings')+
    tile('AI 审查','简答审查、客观题讲解与密钥',()=>aiConfig(me),'review')+tile('学校与专业','更换学习目录',program,'book')+
    (managesBanks(user.role)?tile('后台管理','题库与权限',admin,'layers'):'')+
    tile('修改密码','',passwordPage)+btn('退出登录',logout,'wide'),true)
}
function records(expanded=false){
  reset()
  page(records,head('练习记录',me,logs().length>5?btn(expanded?'收起':'查看全部',()=>records(!expanded)):'')+historyList(expanded?50:5))
}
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
function settings(){
  reset()
  page(settings,head('练习与外观',me)+'<small>管理员可查看最近练习的 5 套题库和开始时间。作答和成绩仅保存在本机。</small>'+
    tile('题库上传','AI 整理或标准 MD 导入',()=>paperUpload(settings),'book')+
    [['instant','即时判题'],...(pref.instant?[['autoNext','判题后自动翻页']]:[]),['comments','题目评论区'],['quiet','减少动画']].map(([k,n])=>tile(n,(pref[k]??(k==='comments'))?'已开启':'已关闭',()=>{
    pref[k]=!(pref[k]??(k==='comments'));write('settings',pref);appearance();settings()
  }).replace('class="tile"','role="switch" aria-checked="'+!!(pref[k]??(k==='comments'))+'" class="tile setting"')+(k==='autoNext'?'<small>最后一题停留在当前页，由你手动交卷。</small>'+(pref.autoNext?
    '<div class="card"><label>翻页等待时间　<output id="wait">'+delayMs()/1000+' 秒</output>'+
    '<input type="range" id="delay" min="0" max="4" step="1" value="'+delayOptions.indexOf(delayMs())+'"></label>'+
    '<div class="delayTicks">'+delayOptions.map(ms=>btn(ms/1000+'s',()=>{pref.delayMs=ms;write('settings',pref);settings()})).join('')+'</div></div>':''):'')).join('')+'<h3>主题</h3>'+switcher(['跟随系统','浅色','深色'].map(n=>[n,()=>{pref.theme=n;write('settings',pref);appearance();settings()}]),['跟随系统','浅色','深色'].indexOf(pref.theme||'跟随系统')))
  if($('delay')){
    $('delay').oninput=e=>{$('wait').textContent=delayOptions[e.target.value]/1000+' 秒'}
    $('delay').onchange=e=>{pref.delayMs=delayOptions[e.target.value];write('settings',pref)}
  }
}
function collection(type,from=me,expanded=false){
  reset()
  const refresh=()=>collection(type,from,expanded)
  const allowed=new Map(all().filter(b=>b.canPractice).map(b=>[b.id,b.version]))
  const groups=groupMarks(get('marks').filter(m=>allowed.has(m.bank)&&allowed.get(m.bank)===m.version),all(),type)
  const more=groups.length>5?btn(expanded?'收起':'查看全部',()=>collection(type,from,!expanded)):''
  const cards=groups.slice(0,expanded?groups.length:5).map(g=>
    '<section class="group">'+tile(g.subject,'独立练习卷 · '+g.items.length+' 题 · '+g.sources+' 套来源',()=>startGroup(g,type,refresh),type==='wrong'?'mistake':'favorite')+
    '<details><summary>查看来源与管理</summary>'+g.items.map(m=>row(
      tile(m.stem,m.title,()=>start(all().find(b=>b.id===m.bank),m.qid,null,refresh)),
      btn('移除',async()=>{
        if(!await ask('移除这道题？',m.stem,'移除',{danger:true}))return
        put('marks',get('marks').filter(x=>!sameMark(x,m)));refresh()
      },'fixed wrong'))).join('')+'</details></section>').join('')
  page(collection,head(type==='wrong'?'错题本':'我的收藏',from,more)+
    (cards?(type==='wrong'?'<small>进入错题练习后，判定正确的题目会自动移出错题本。</small>':'')+cards:'<small>暂无题目</small>'))
}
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
  session={...data,answers:data.record?.answers||data.bank.questions.map(q=>({
    p:[],text:'',blanks:fillParts(q).filter((_,i)=>i%2).map(()=>''),seen:false
  }))}
  card=false
  if(data.record)result()
  else quiz()
}
async function start(item,qid='',record=null,origin=current,recite=false){
  if(!item?.canPractice)return toast('此试卷尚未开放练习权限')
  if(record&&(record.version!==item.version||record.answers?.length!==item.count))return toast('原作答不可用，无法复现本次练习')
  let bank=get('paper_'+item.id,null)
  const cached=validBank(bank,item)
  if(!cached&&isPrivatePaper(item.id))return toast('本地试卷不可用，请重新导入')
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
  const study=recite||!!qid||(!record&&mode==='recite'&&current===banks)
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
  session=null;card=false
  from()
}
function jump(i){
  if(i<0||i>=session.answers.length)return
  const step=Math.sign(i-session.index)
  session.index=i;card=false;quiz()
  window.scrollTo(0,0)
  if(step)animateIn(app.querySelector('.paper section'),[{opacity:.25,transform:'translateX('+step*32+'px)'},{opacity:1,transform:'none'}],210)
}
function answered(a){return a.p.length||a.ink?.length||a.text.trim()||fillSummary(a.blanks)}
function stateAt(i){
  const s=session,a=s.answers[i],q=s.bank.questions[i]
  if(s.study)return a.seen?'seen':''
  if(s.record?.states)return s.record.states[i]
  if(s.record&&objective(q))return correct(a.p,q.answer)?'right':'wrong'
  if(q.type==='short'&&a.review?.verdict==='部分正确')return 'partial'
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
  const verdicts=s.answers.map(a=>a.review?.verdict||'')
  const pending=pendingShorts(qs,s.answers.map(a=>a.text),verdicts)
  let config
  if(pending.length)try{config=JSON.parse(Native.read(aiKey())||'null')}catch{}
  const note=(qs.some((q,i)=>objective(q)&&!s.answers[i].p.length)?'未答的客观题计错。':'')+
    (qs.some(q=>q.type==='fill')?'填空题须逐空答对。':'')+
    (qs.some(q=>q.type==='short')?'简答题空白计错，部分正确计 0.5 题。':'')+
    (qs.some(q=>q.type==='short'&&q.stemImages?.length)?'含图简答题不发送给文字模型，已作答按未审查规则计半分。':'')+
    (pending.length?(config?'交卷将向配置的 AI 接口合并发送 '+pending.length+' 道待判简答题、作答和可用参考答案，可能产生费用。':'')+
      '无法审查时按半对计入错题本。':'')
  if(!await submissionPrompt(false,note||'交卷后可查看成绩和逐题解析。'))return
  if(pending.length&&config){
    try{
      const grades=await request(config.endpoint,config.key,gradingBody(config.model,pending),true,pending.length)
      grades.forEach((v,i)=>{verdicts[pending[i].page]=v})
    }catch{}
    if(session!==s)return
  }
  const changes=[]
  const states=qs.map((q,i)=>{
    const a=s.answers[i]
    const state=a.ink?.length&&!a.text.trim()?'fallback':submissionState(q,a.p,a.text,verdicts[i],a.blanks)
    if(q.type==='fill')a.checked=true
    if(!objective(q)||a.p.length)changes.push(judgment(i,state))
    return state
  })
  updateMarks('wrong',changes.filter(Boolean))
  s.record={bankId:s.bank.id,bankCode:s.item?.code,version:s.bank.version,title:s.bank.title,states,
    correct:states.reduce((n,v)=>n+credit(v),0),total:qs.length,graded:states.filter(v=>v!=='self').length,
    date:new Date().toLocaleDateString(),attemptId:String(Date.now()),answers:s.answers}
  if(s.group)Object.assign(s.record,{origins:s.origins,group:s.group,bankCode:''})
  else put('lastScores',latestScores([s.record],paperScores()))
  put('history',[s.record,...get('history')].slice(0,50))
  result()
}
function result(){
  reset();card=false
  const r=session.record
  page(result,head('练习结果',leave)+'<div class="hero"><small>'+esc(r.title)+'</small><h1>'+pointsLabel(r.correct,r.graded??r.total)+'</h1>'+
    (r.graded==null?'客观题':'')+'答对 '+r.correct+' / '+r.total+' 题'+(r.graded<r.total?' · '+(r.total-r.graded)+' 题待自评':'')+'</div>'+
    (session.group?'<p>本次是独立练习，成绩不计入原卷。</p>':'')+
    (r.states?.includes('fallback')?'<p>未能判定的简答题按半对计分，已加入错题本。</p>':'')+
    btn('查看解析',()=>jump(Math.max(0,session.answers.findIndex((_,i)=>stateAt(i)!=='right'))),'primary wide')+
    '<h3>答题卡</h3>'+numbers()+'<small>绿色 正确　黄色 半对　红色 错误</small>'+btn('返回',leave,'wide'))
}
function quiz(){
  reset()
  const s=session,{bank,index:i,record,study}=s,q=bank.questions[i],a=s.answers[i]
  const n=s.answers.length,readonly=!!record||study,done=resolved(q,a.p),show=readonly||pref.instant&&(done||a.checked)
  a.seen=true
  const marks=get('marks')
  const fav=marks.some(m=>sameMark(m,{...sourceAt(i),kind:'favorite'}))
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
    delete a.explanation
    a.p=toggle(a.p,k,q.type==='multiple')
    if(pref.instant&&resolved(q,a.p))updateMarks('wrong',[judgment(i,correct(a.p,q.answer)?'right':'wrong')].filter(Boolean))
    quiz()
    animateIn(app.querySelectorAll('.option')[k],[{transform:'scale(.975)'},{transform:'scale(1)'}],145)
    scheduleNext()
  }
  function check(){
    if(q.type==='fill'&&!a.blanks.every(v=>v.trim()))return toast('请先填完所有空格')
    if(q.type==='short'&&!a.text.trim()&&!a.ink?.length)return toast('请先写下你的答案')
    a.checked=true
    if(q.type==='fill')updateMarks('wrong',[judgment(i,stateAt(i))].filter(Boolean))
    quiz()
    if(q.type==='fill')scheduleNext()
  }
  let content=illustrated(q)
  if(q.type==='fill'&&!study){
    const rich=richFill(q)
    const fields=fillParts(q).map((part,j)=>{
      if(j%2===0)return rich?'':esc(part)
      const slot=(j-1)/2,label='第'+(slot+1)+'空'
      const input='<input aria-label="'+label+'" class="blank '+fillState(a.blanks[slot],part,show&&q.answerSource!=='student_reference')+'" value="'+esc(a.blanks[slot])+'" '+(show?'readonly':'')+'>'
      return rich?'<label>'+label+' '+input+'</label>':input
    }).join('')
    content=rich?content+fields:'<div class="stem">'+fields+'</div>'
  }
  if(s.group==='wrong'&&!marks.some(m=>sameMark(m,{...sourceAt(i),kind:'wrong'})))content+='<small>已移出错题本</small>'
  if(record?.states&&!objective(q)){
    const state=stateAt(i)
    content+='<p class="card '+state+'">'+({right:'回答正确',wrong:answered(a)?'回答错误':'未作答 · 计错',partial:'部分正确 · 计 0.5 题',fallback:'未能判定 · 计 0.5 题，已加入错题本',self:'无可用标准答案 · 待自评'})[state]+'</p>'
  }
  if(objective(q)){
    if(!readonly&&pref.instant&&q.type==='multiple'&&!done)
      content+='<small>'+(a.p.length?'已选项正确，请继续选择':'选全正确项或选错任一项时判题')+'</small>'
    content+=q.options.map((v,k)=>btn(optionText(String.fromCharCode(65+k),v),()=>pick(k),'option wide '+optionState(q,a.p,k,!!pref.instant||!!record,study||!!record&&!done))).join('')
    if(!readonly&&show)content+='<p class="feedback '+stateAt(i)+'">'+(correct(a.p,q.answer)?'回答正确':'回答错误 · 正确答案 '+esc(q.answer.join('、')))+'</p>'
    if(record)content+='<p>我的答案　'+(a.p.map(k=>String.fromCharCode(65+k)).join('、')||'未作答')+'</p>'
  }else if(!study){
    if(q.type==='short')content+='<textarea id="written" maxlength="2000" placeholder="写下你的答案…" '+(record?'readonly':'')+'>'+esc(a.text)+'</textarea>'+
      (!record&&!q.stemImages?.length?btn('AI 审查',()=>review(q,a),'wide chosen'):'')+
      (a.review?'<div id="verdict" class="card"><b>'+esc(a.review.verdict)+'</b><div class="reviewMath">'+esc(a.review.reason)+'</div><div class="reviewMath">'+esc(a.review.suggestion)+'</div></div>':'')
    if(pref.instant&&!record)content+='<div id="checkAnswer"'+(show?' hidden':'')+'>'+btn('对照参考答案',check,'wide')+'</div>'
  }
  if(show)content+='<div id="solution"><div class="card"><b>'+(q.answerSource==='student_reference'?'学生参考 · 仅供参考':'参考答案')+'</b>'+referenceText(q)+(q.analysis?'<small>解析</small>'+markdown(q.analysis,'analysis'):'')+'</div>'+
    (!isPrivatePaper(sourceAt(i).bank)&&pref.comments!==false?btn('题目评论区',()=>comments(0),'wide'):'')+'</div>'
  if(show&&objective(q)&&!q.stemImages?.length){
    content+=btn(a.explanation?'重新讲解':'AI 讲解',()=>explainQuestion(q,a),'wide chosen')
    if(a.explanation)content+='<div class="card"><b>AI 讲解</b><small>仅供参考，不参与判分</small><div id="aiExplanation" class="reviewMath">'+esc(a.explanation)+'</div></div>'
  }
  const end=record?result:study?leave:grade
  const title=record?'<h2>逐题解析</h2>':modePicker(study?'recite':'practice',changeMode)
  parentPage=record?result:leave
  page(quiz,'<header>'+btn('‹ 返回',parentPage)+title+
    (!readonly?btn('交卷',grade,'chosen'):'')+'</header>'+
    '<div class="status"><small>'+esc(bank.title)+'</small><div class="heading"><b>'+questionName(q.type)+'　'+(i+1)+' / '+n+'</b>'+
    btn(fav?'★ 已收藏':'☆ 收藏',()=>{updateMarks('favorite',[[i,!fav]]);quiz()},fav?'favorite chosen':'favorite')+'</div>'+quizProgress()+'</div>'+
    '<div class="paper"><section>'+content+'</section>'+
    '<div id="shade" hidden data-act="'+bind(()=>setCard(false))+'"></div>'+
    '<aside class="collapsed"><div class="heading"><h3>答题卡</h3>'+btn('收起',()=>setCard(false),'hideCard')+'</div>'+numbers()+
    btn(record?'成绩':study?'完成背题':'交卷',end,'wide primary')+'</aside></div>'+
    '<footer>'+btn('上一题',()=>jump(i-1),'',!i)+'<button id="cardToggle" aria-expanded="false" data-act="'+bind(()=>setCard(!card))+'">答题卡</button>'+
    btn(i===n-1?record?'成绩':study?'完成背题':'交卷':'下一题',()=>{
      if(pref.instant&&!readonly&&q.type==='fill'&&!a.checked&&a.blanks.every(v=>v.trim()))return check()
      if(i===n-1)return end()
      jump(i+1)
    },'primary')+'</footer>')
  attachProgress()
  card=false
  if(matchMedia('(min-width:760px) and (min-height:500px)').matches){
    const focused=app.querySelector('aside .current')
    if(focused)focused.parentElement.scrollTop=focused.offsetTop-70
  }
  function refreshNumber(){
    app.querySelector('.numbers .current').className=stateAt(i)+' current'
    const segment=$('progress').querySelectorAll('i')[i]
    if(segment&&pref.instant)segment.className=stateAt(i)
  }
  app.querySelectorAll('.blank').forEach((el,j)=>el.oninput=()=>{a.blanks[j]=el.value;refreshNumber()})
  if($('written'))mountInk($('written'),a,!!record,refreshNumber)
  if($('written'))$('written').oninput=e=>{
    a.text=e.target.value
    delete a.review
    a.checked=false
    $('verdict')?.remove()
    $('solution')?.remove()
    if($('checkAnswer'))$('checkAnswer').hidden=false
    refreshNumber()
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
  if(!section||busy||card||e.touches.length!==1||e.target.closest('input,textarea,.md-table,.katex-display,pre code,canvas,.inkBoard'))return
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
async function comments(num){
  clearTimeout(timer)
  const s=session,q=s.bank.questions[s.index],origin=sourceAt(s.index)
  const call=(path,data)=>post('banks/'+path,token,JSON.stringify({code:origin.code||s.item.code,id:origin.bank,version:origin.version,qid:origin.qid,...data}))
  const rows=await call('comments',{page:num})
  let target=null
  function replyTo(r){
    target=r
    $('target').textContent=r?'回复 @'+r.author:''
    const quote=$('replyQuote')
    quote.hidden=!r
    quote.textContent=r?.content||''
    if(r)renderReviewMath(quote)
    $('cancelReply').hidden=!r
    $('send').textContent=r?'发布回复':'发表评论'
    $('reply').focus()
  }
  reset()
  page(comments,head('题目评论',quiz)+illustrated(q)+'<small id="target"></small>'+
    '<div id="replyQuote" class="commentQuote reviewMath" hidden></div>'+
    '<div hidden id="cancelReply">'+btn('取消回复',()=>replyTo(null))+'</div>'+
    '<textarea id="reply" maxlength="500" placeholder="写下你的思路"></textarea>'+
    '<div class="heading"><small>Markdown · <span id="draftLength">0</span>/500</small>'+
    '<button id="previewToggle" aria-expanded="false" aria-controls="draftPreview" disabled>预览</button></div>'+
    '<div id="draftPreview" class="reviewMath card" hidden></div>'+
    btn('<span id="send">发表评论</span>',async()=>{
      const content=$('reply').value.trim()
      if(!content)return toast('请输入评论')
      if(target)await call('reply',{comment:target.id,content})
      else await call('publish',{content})
      await comments(0)
    },'primary wide')+rows.items.map(r=>'<div class="card"><b>'+esc(r.author)+'</b>'+
      (r.isReply?'<small>'+esc(r.replyAuthor?'回复 @'+r.replyAuthor:'原评论已删除')+'</small>'+
        (r.replyAuthor&&r.replyPreview?markdown(r.replyPreview,'commentQuote'):''):'')+
      markdown(r.content,'commentBody')+row(
        btn((r.liked?'已赞 ':'点赞 ')+Number(r.likes),async()=>{await call('like',{comment:r.id,enabled:!r.liked});await comments(num)},'chosen'),
        btn('回复',()=>replyTo(r)),
        managesBanks(user.role)?btn('删除',async()=>{
          if(!await ask('删除这条评论？','其他人的回复将保留。','删除',{danger:true}))return
          await call('deletecomment',{comment:r.id})
          await comments(num&&rows.items.length===1?num-1:num)
        }):'')+'</div>').join('')+
    row(btn('上一页',()=>comments(num-1),'',!num),btn('下一页',()=>comments(num+1),'',!rows.more)))
  const input=$('reply'),preview=$('draftPreview'),togglePreview=$('previewToggle')
  function updatePreview(){
    const content=input.value.trim()
    $('draftLength').textContent=input.value.length
    togglePreview.disabled=!content
    if(!content)preview.hidden=true
    togglePreview.textContent=preview.hidden?'预览':'收起预览'
    togglePreview.setAttribute('aria-expanded',String(!preview.hidden))
    if(!preview.hidden){
      preview.textContent=content
      renderReviewMath(preview)
    }
  }
  input.oninput=updatePreview
  togglePreview.onclick=()=>{preview.hidden=!preview.hidden;updatePreview()}
}
function aiKey(){return 'review-'+user.id}
function aiConfig(from){
  reset()
  const old=JSON.parse(Native.read(aiKey())||'null')
  function config(){
    const endpoint=reviewEndpoint($('endpoint').value)
    return validate({endpoint,model:$('model').value.trim(),key:$('key').value.trim()||(old?.endpoint===endpoint?old.key:'')})
  }
  page(aiConfig,head('AI 审查',from)+'<p class="muted">手动审查或讲解只发送当前题目及相关作答。测试连接仅发送示例题。确认交卷时会将已答且未判定的简答题、作答和可用参考答案合并发送一次，仅请求判定。服务商可能收费。</p>'+
    select('preset','模型服务',[['flash','DeepSeek Flash'],['pro','DeepSeek V4 Pro'],['custom','自定义接口']],useDeepSeekPreset(old||{})?(old?.model===DEEPSEEK_PRO?'pro':'flash'):'custom')+
    '<div id="custom">'+field('endpoint','HTTPS 接口',old?.endpoint||DEEPSEEK_ENDPOINT)+field('model','模型名称',old?.model||DEEPSEEK_FLASH)+'</div>'+
    field('key',old?'API 密钥（同一接口可留空沿用）':'API 密钥','','password')+
    btn('保存',()=>{if(!Native.save(aiKey(),JSON.stringify(config())))return toast('保存失败');from()},'wide primary')+
    btn('测试连接',async()=>{const c=config();await request(c.endpoint,c.key,reviewBody(c.model,{type:'short',stem:'1+1 等于多少？'},'2'),true);toast('连接成功')},'wide')+
    (old?btn('清除配置',async()=>{
      if(!await ask('清除 AI 配置？','将删除本机保存的接口、模型和 API 密钥。','清除配置',{danger:true}))return
      if(Native.save(aiKey(),''))from()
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
async function explainQuestion(q,a){
  const c=JSON.parse(Native.read(aiKey())||'null')
  if(!c)return aiConfig(quiz)
  if(!await ask('获取 AI 讲解？','将本题、选项、你的选择与参考答案和可用解析发送至已配置的模型服务，可能产生费用。讲解不影响分数。','获取讲解'))return
  const selected=a.p.map(k=>String.fromCharCode(65+k)).join('、')
  const r=await request(c.endpoint,c.key,explanationBody(c.model,q,selected),true,0,true)
  if(c.key.length>=8&&JSON.stringify(r).includes(c.key))throw new ReviewError('已隐藏包含敏感信息的回复')
  a.explanation=[r.reason,r.suggestion].filter(Boolean).join('\n')
  quiz()
  $('aiExplanation')?.scrollIntoView({block:'center'})
}
async function review(q,a){
  const c=JSON.parse(Native.read(aiKey())||'null')
  if(!c)return aiConfig(quiz)
  const answer=a.text
  if(!answer.trim())return toast('请先写下你的答案')
  const r=await request(c.endpoint,c.key,reviewBody(c.model,q,answer),true)
  if(answer!==a.text)return
  if(c.key.length>=8&&JSON.stringify(r).includes(c.key))throw new ReviewError('已隐藏包含敏感信息的回复')
  a.review=r;a.checked=true
  updateMarks('wrong',[judgment(session.index,r.verdict==='错误'?'wrong':r.verdict==='正确'?'right':'')].filter(Boolean))
  quiz()
}
token=Native.read('session')||''
if(token){if(!openCachedMenu())run(sync)}
else login()


