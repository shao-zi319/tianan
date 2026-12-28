'use strict'
const tabY=new Map(),expandedSections=new Set()
let directoryPosition
function clearNavigation(){
  tabY.clear();expandedSections.clear()
  activeMajor=search=kind='';subject=directoryPosition=null
  mode='practice'
}
function iconButton(icon,label,fn,cls=''){
  return btn(pic(icon),fn,'iconButton '+cls).replace('<button','<button aria-label="'+label+'" title="'+label+'"')
}
function nav(rail=false){
  const items=[[home,'首页','home'],[banks,'题库','book'],[me,'我的','user']]
  if(rail)items.push([settings,'设置','settings'])
  return '<nav class="'+(rail?'rail':'bottomNav')+'" aria-label="主导航">'+
    (rail?'<div class="brand"><img src="entry_icon.svg" alt=""><b>题岸</b></div>':'')+
    items.map(([fn,n,icon])=>btn(pic(icon)+'<span>'+n+'</span>',()=>openTab(fn),fn===current?'chosen':'')
      .replace('<button','<button aria-label="'+n+'"'+(fn===current?' aria-current="page"':''))).join('')+'</nav>'
}
async function openTab(fn){
  if(current===quiz||current===result){
    if(backWriting(true))return
    if(!session.record&&(!session.study||session.answers.some(answered))&&!await submissionPrompt(true,'退出后，本次未交卷的作答不会保存。'))return
    cancelAnswerReviews();session=null;card=false
  }
  if(fn===current&&!subject){window.scrollTo({top:0,behavior:quietMotion()?'instant':'smooth'});return}
  if(tabs().includes(current))tabY.set(current,scrollY)
  if(fn===banks&&current===banks){subject=null;search=kind=activeMajor='';directoryPosition=null}
  fn()
  window.scrollTo(0,tabY.get(fn)||0)
}
function browse(){
  toast('')
  clearNavigation()
  user=blankAccount();schools=[];online=false
  setDirectory(buildDirectory({banks:[]}))
  home()
}
function login(register=false,turning=false){
  if(turning)toast('')
  const savedName=turning?$('name')?.value||'':''
  reset()
  const entry=(id,placeholder,type='text')=>'<div class="authLine">'+pic(id==='name'?'user':'account_lock')+
    '<input id="'+id+'" type="'+type+'" placeholder="'+placeholder+'" aria-label="'+placeholder+'" autocapitalize="none" autocomplete="'+
    (id==='name'?'username':register?'new-password':'current-password')+'">'+
    (type==='password'?btn(pic('reveal'),()=>{
      const el=$(id),show=el.type==='password'
      el.type=show?'text':'password'
      el.nextElementSibling.innerHTML=pic(show?'conceal':'reveal')
      el.nextElementSibling.setAttribute('aria-label',show?'隐藏密码':'显示密码')
    },'reveal'):'')+'</div>'
  async function submit(){
    if(register&&$('pass').value!==$('repeat').value)return toast('两次密码不一致')
    toast('')
    token=await signIn($('name').value.trim(),$('pass').value,register)
    clearNavigation()
    await sync()
  }
  parentPage=register?()=>login(false,true):null
  page(login,'<div id="auth"><canvas id="ocean" aria-hidden="true"></canvas>'+
    btn(register?'‹ 返回':'先逛逛',register?parentPage:browse,register?'authReturn':'').replace('<button','<button id="browse"')+
    '<div id="authCopy"><h1>'+(register?'创建账号':'欢迎回来')+'</h1><p>'+(register?'注册题岸，开启练习':'登录题岸，继续上次的练习')+'</p></div>'+
    '<div id="authForm"><div>'+entry('name',register?'账号（2–32 位）':'账号')+entry('pass',register?'密码（8–128 位）':'密码','password')+
    (register?entry('repeat','确认密码','password'):'')+
    btn(register?'注册并登录':'登录',submit,'wide primary')+
    btn('<span>'+(register?'已有账号？':'还没有账号？')+'</span><b>'+(register?'返回登录':'立即注册')+'</b>',()=>login(!register,true),'wide registerLink')+
    '</div></div></div>')
  $('name').value=savedName
  $('authForm').onkeydown=e=>{
    if(e.key==='Enter'&&!e.isComposing&&e.target.tagName==='INPUT'){
      if(e.target.id==='name')$('pass').focus()
      else if(register&&e.target.id==='pass')$('repeat').focus()
      else run(submit)
    }
  }
  accountArt(register,turning)
}
async function chooseProgram(){
  const info=await accountInfo(token)
  if(!hasProgram(info.user,info.schools)||info.user.id!==user.id)return sync()
  schools=info.schools
  program()
}
function programChoices(items,school,major,pick){
  const selected=items.find(s=>s.code===school)
  const choice=(item,isSelected,fn)=>btn(esc(item.name),fn,'programChoice'+(isSelected?' chosen':''))
    .replace('<button','<button aria-pressed="'+isSelected+'"')
  return '<div class="schools"><section><h3>学校</h3>'+items.map(s=>choice(s,s.code===school,
    ()=>pick(s.code,s.majors.length===1?s.majors[0].code:''))).join('')+'</section>'+
    '<section><h3>专业</h3>'+(selected?selected.majors.map(m=>choice(m,m.code===major,()=>pick(school,m.code))).join(''):'<small>请先选择学校</small>')+'</section></div>'
}
function program(school=user.school,major=user.major){
  reset()
  const cancel=hasProgram(user,schools)?me:logout
  const selected=schools.find(s=>s.code===school)
  parentPage=cancel
  page(program,'<div class="program"><h1>选择学校与专业</h1><small>'+(schools.length?'确认后，将同步该专业的课程和题库。':'暂无可选专业，请联系管理员或重新获取。')+'</small>'+
    programChoices(schools,school,major,program)+
    (schools.length?btn('确认并同步题库',async()=>{
      await selectProgram(token,school,major)
      localStorage.removeItem('menu');clearNavigation();dir=null;recentReviews.clear()
      await sync()
    },'wide primary',!selected?.majors.some(m=>m.code===major)):btn('重新获取列表',sync,'wide primary'))+
    btn(cancel===me?'取消':'退出登录',cancel,'wide')+'</div>')
}
function statusLine(){
  if(online&&dir.subjects.length)return ''
  const msg=!token?'登录后查看学校与专业题库':online?'暂无可见课程':'本机目录 · 已下载的试卷可离线练习'
  return '<div class="row statusLine"><small>'+msg+'</small>'+btn(token?'刷新':'登录',sync,'fixed chosen')+'</div>'+
    (online&&!dir.subjects.length?'<small>请在「我的」核对学校和专业，或联系管理员分配题库权限。</small>':'')
}
function courseStats(s){return s.banks.length+' 套题库 · '+s.banks.reduce((n,b)=>n+b.count,0)+' 道题'}
function courseList(items){
  return '<div class="grid courses">'+items.map(s=>tile(s.title,courseStats(s),()=>openSubject(s),'layers')).join('')+'</div>'
}
function historyList(limit=50){
  return logs().slice(0,limit).map(a=>btn(pic('clock')+'<span><strong>'+esc(a.title)+'</strong><small>'+esc(a.date)+'</small></span>'+
    '<span class="score"><b>'+esc(pointsLabel(a.correct,a.graded??a.total))+'</b><small>'+(a.graded==null?'客观题 ':'')+Number(a.correct)+' / '+Number(a.total)+' 题</small></span>',()=>replay(a),'tile historyRow')).join('')||'<small>交卷后，练习记录会保存在这里。</small>'
}
function home(){
  reset()
  const last=get('last',''),recent=all().find(b=>b.id===last&&b.canPractice)
  const featured=dir.subjects.find(s=>s.banks.some(b=>b.id===recent?.id))||dir.subjects[0]
  const find=()=>{subject=null;search=kind=activeMajor='';banks();$('search').focus()}
  const hero=featured?'<section class="hero"><canvas id="waves"></canvas><b>'+(recent?'最近练习':'从这里开始')+'</b><h1>'+esc(featured.title)+
    '</h1><small>'+esc(previousScore(paperScores(),recent)||courseStats(featured))+'</small>'+
    btn((recent?'再练一次':'查看试卷')+'　'+pic('arrow'),()=>recent?start(recent):openSubject(featured),'primary')+
    iconButton('search','搜索题库',find,'tabletOnly')+'</section>'+
    '<div class="heading"><h3>按科目练习</h3>'+btn('全部题库',()=>{activeMajor=search=kind='';subject=null;banks()},'chosen')+'</div>'+courseList(dir.subjects):''
  page(home,head('题岸',null,iconButton('search','搜索题库',find,'searchTool'))+statusLine()+hero+
    (logs().length?'<h3>最近记录</h3><div class="recentRecords">'+historyList(3)+'</div>':''),true)
  waveArt();revealMenu()
}
function openSubject(s){
  directoryPosition={from:current,search,y:scrollY,major:activeMajor}
  subject=s
  if(current!==banks||!matchingPapers(s,'',search).length)search=''
  kind=''
  banks()
}
function banks(){
  reset()
  function up(){
    subject=null;kind=''
    search=directoryPosition?.search||''
    activeMajor=directoryPosition?.major||''
    const from=directoryPosition?.from||banks
    from()
    window.scrollTo(0,directoryPosition?.y||0)
  }
  const majorChips=!subject&&dir.majors.length>1?'<div class="chips">'+[{code:'',name:'全部专业'},...dir.majors].map(m=>
    btn(esc(m.name),()=>{activeMajor=m.code;banks()},activeMajor===m.code?'chosen':'')).join('')+'</div>':''
  const kinds=[['','全部'],['chapter','章节'],['assessment','测验'],['other','其他']].filter(([k])=>!k||subject?.banks.some(b=>sectionKind(b)===k))
  const filters=kinds.length>2?switcher(kinds.map(([v,label])=>[label,()=>{kind=v;banks()}]),Math.max(0,kinds.findIndex(([v])=>v===kind))):''
  const searchBox='<div class="searchBox">'+pic('search')+'<input type="search" placeholder="搜索课程、套卷或编码" id="search" value="'+esc(search)+'"></div>'
  page(banks,head('题库',subject?up:home,searchBox+iconButton('sync','刷新题库',sync,'syncTool')).replace('<header>',subject?'<header>':'<header class="bankRoot">')+statusLine()+
    majorChips+(subject?'<div class="heading subjectTitle"><h3>'+esc(subject.title)+'</h3><small id="matchCount"></small></div>':'')+filters+
    '<div id="list"></div>',true)
  const base=actions.length,scores=paperScores()
  function list(){
    actions.length=base
    let html=''
    if(subject){
      const papers=matchingPapers(subject,kind,search)
      $('matchCount').textContent=papers.length+' 套 · '+papers.reduce((sum,b)=>sum+b.count,0)+' 道题'
      html=papers.map(b=>{
        const last=previousScore(scores,b)
        const detail=({chapter:'章节',assessment:'测验',other:'其他'}[sectionKind(b)]||'其他')+' · '+b.count+' 题'+(b.canPractice?'':' · 仅可见')
        return btn(pic('book')+'<span><strong>'+esc(paperTitle(b))+'</strong><small>'+esc(detail)+'</small>'+
          (last?'<small class="last-score">'+esc(last)+'</small>':'')+'</span>',()=>start(b),'tile',!b.canPractice)
      }).join('')
      if(html)html='<div class="grid papers">'+html+'</div>'
    }else html=semesterGroups(dir,activeMajor,search).map(g=>'<div class="heading"><h3>'+esc(g.name)+'</h3><small>'+g.subjects.length+' 门</small></div>'+courseList(g.subjects)).join('')
    $('list').innerHTML=html||'<p class="muted">暂无匹配的题库</p>'+((search||kind||activeMajor)?btn('清除筛选',()=>{search=kind=activeMajor='';banks()},'chosen'):'')
  }
  $('search').oninput=e=>{search=e.target.value;list()}
  list()
}
function sectionTitle(key,title,count){
  return '<div class="heading"><h3>'+title+'</h3>'+(count>5?btn(expandedSections.has(key)?'收起':'查看全部',()=>{
    if(expandedSections.has(key))expandedSections.delete(key)
    else expandedSections.add(key)
    me()
  },'chosen'):'')+'</div>'
}
function markSection(type){
  const allowed=new Map(all().filter(b=>b.canPractice).map(b=>[b.id,b.version]))
  const groups=groupMarks(get('marks').filter(m=>allowed.has(m.bank)&&allowed.get(m.bank)===m.version),all(),type)
  const wrong=type==='wrong',icon=wrong?'mistake':'favorite'
  const cards=groups.slice(0,expandedSections.has(type)?groups.length:5).map(g=>
    '<section class="group">'+btn(pic(icon)+'<span><strong>'+esc(g.subject)+'</strong><small>独立练习卷</small></span><b>'+g.items.length+' 题</b>',()=>startGroup(g,type,me),'tile')+
    '<details><summary>查看来源与管理</summary>'+g.items.map(m=>row(
      tile(m.stem,m.title,()=>start(all().find(b=>b.id===m.bank),m.qid,null,me)),
      btn('移除',async()=>{
        if(!await ask('移除这道题？',m.stem,'移除',{danger:true}))return
        put('marks',get('marks').filter(x=>!sameMark(x,m)));me()
      },'fixed wrong'))).join('')+'</details></section>').join('')
  return '<section id="'+type+'Group">'+sectionTitle(type,wrong?'错题集':'题目收藏',groups.length)+
    (cards||'<div class="card emptyMark">'+pic(icon)+(wrong?'暂无错题':'暂无收藏')+'<small>0 题</small></div>')+'</section>'
}
function me(){
  reset()
  const count=logs().length
  const member=user?.id?'<section class="member card"><div class="identity">'+pic('user')+
    '<div><strong>'+esc(user.username)+'</strong><small>'+esc(roleName(user.role))+'</small></div></div>'+
    btn(esc(programName(user,schools)||'选择学校与专业')+'　›',chooseProgram,'wide neutral')+
    row(btn('修改密码',passwordPage,'chosen'),btn('退出登录',logout,'neutral'))+'</section>':
    btn('登录 / 注册',()=>login(),'wide primary')
  page(me,head('我的',null,iconButton('settings','设置',settings))+
    '<div class="profileGrid"><div><div class="card tabletOnly summary">'+pic('user')+'<h2>本机练习</h2><small>共 '+count+' 次练习记录</small></div>'+member+
    '</div><div>'+markSection('wrong')+markSection('favorite')+sectionTitle('history','练习记录',count)+historyList(expandedSections.has('history')?50:5)+'</div></div>',true)
  parentPage=home
}
function settings(){
  reset()
  const option=(key,label,description)=>{
    const on=pref[key]??(key==='comments')
    return tile(label,description,()=>{
      pref[key]=!on
      write('settings',pref)
      appearance();settings()
    }).replace('class="tile"','role="switch" aria-label="'+label+'" aria-checked="'+!!on+'" class="tile setting"')
  }
  const adminPanel=managesBanks(user.role)?'<section class="manageSettings"><h3>管理</h3>'+
    tile('管理中心',user.role==='bank_admin'?'新增和编辑本校题库':'账号权限、目录和题库管理',admin,'layers')+'</section>':''
  const delay=pref.instant&&pref.autoNext?'<div class="card delayCard"><label>翻页等待时间　<output id="wait">'+delayMs()/1000+' 秒</output>'+
    '<input type="range" id="delay" min="0" max="4" step="1" value="'+delayOptions.indexOf(delayMs())+'"></label>'+
    '<div class="delayTicks">'+delayOptions.map(ms=>btn(ms/1000+'s',()=>{pref.delayMs=ms;write('settings',pref);settings()})).join('')+'</div></div>':''
  const ai=user.id?JSON.parse(Native.read(aiKey())||'null'):null
  const practice='<section class="practiceSettings"><h3>刷题</h3>'+
    option('instant','即时判题',pref.instant?'选择题判定后锁定答案。':'刷题时可修改答案，交卷后查看结果。')+
    (pref.instant?option('autoNext','判题后自动翻页','最后一题停留在当前页，由你手动交卷。')+delay:'')+
    option('comments','题目评论区','背题时直接显示，即时判题时作答后显示。')+
    tile('AI 审查',ai?.model||'使用 DeepSeek 或自定义接口',()=>aiConfig(settings),'review')+'</section>'
  const theme=['跟随系统','浅色','深色']
  const display='<section class="appearanceSettings"><h3>外观</h3><div class="card"><div class="heading"><strong>颜色模式</strong>'+
    (!pref.theme||pref.theme===theme[0]?'<small id="systemMode">当前为'+(document.body.classList.contains('dark')?'暗色':'亮色')+'</small>':'')+'</div>'+
    switcher(['跟随系统','亮色','暗色'].map((label,i)=>[label,()=>{pref.theme=theme[i];write('settings',pref);appearance();settings()}]),Math.max(0,theme.indexOf(pref.theme)))+'</div>'+
    option('quiet','减少动态效果','减少页面滑动、缩放和按压动效')+'</section>'
  const librarySettings='<section class="syncSettings"><h3>题库</h3>'+
    tile('题库上传',user.id?'照片、文档转试卷 · 本地 '+get('papers').length+' 套':'登录后上传和管理本地题库',()=>paperUpload(),'book')+
    '<div class="card">'+row('<div><strong>题库同步</strong><small>'+(online?'目录已同步':token?'本机目录':'请先登录')+'</small>'+
      '<small>管理员可查看最近练习的 5 套云端题库和开始时间。本地题库、作答和成绩不参与同步。</small></div>',btn('刷新',sync,'chosen fixed'))+'</div></section>'
  page(settings,head('设置',me)+'<div class="settingsGrid"><div>'+practice+librarySettings+'</div><div>'+adminPanel+display+'</div></div>')
  if($('delay')){
    $('delay').oninput=e=>{$('wait').textContent=delayOptions[e.target.value]/1000+' 秒'}
    $('delay').onchange=e=>{pref.delayMs=delayOptions[e.target.value];write('settings',pref)}
  }
}
function quizSubject(){return session.group||!session.item?.id?session.bank.title:subjectName(session.item)}
function modePicker(value,selectMode){
  const choose=()=>switcher(['刷题','背题'].map((n,i)=>[n,()=>{mode=i?'recite':'practice';selectMode(mode)}]),value==='recite'?1:0,'mode')
  const label=value==='recite'?'背题':'刷题'
  return '<div class="modeHost"><strong>'+esc(quizSubject())+'</strong><span>·</span>'+
    '<button type="button" class="modeTrigger" aria-label="切换模式，当前'+label+'" aria-controls="modeMenu" aria-expanded="false">'+label+'</button>'+
    '<div id="modeMenu" hidden>'+choose()+'</div></div><div class="wideMode">'+choose()+'</div>'
}
function closeModePicker(){
  const trigger=app.querySelector('.modeTrigger')
  if(!trigger)return
  trigger.cancelOpen?.()
  trigger.setAttribute('aria-expanded','false')
  $('modeMenu').hidden=true
}
function attachModePicker(){
  const trigger=app.querySelector('.modeTrigger')
  if(!trigger)return
  const menu=$('modeMenu'),track=menu.firstElementChild
  const index=session.study?1:0
  let tap,hold,contact,drag=false
  const commit=i=>run(actions[track.children[i].dataset.act])
  const open=()=>{
    if(!trigger.isConnected||busy||writing||tablet())return
    menu.hidden=false
    trigger.setAttribute('aria-expanded','true')
  }
  const follow=x=>{
    const bounds=track.getBoundingClientRect()
    const fraction=Math.max(0,Math.min(1,(x-bounds.left-4)/(bounds.width-8)*2-.5))
    track.style.setProperty('--place',100*fraction+'%')
    Array.from(track.children).forEach((el,i)=>el.classList.toggle('chosen',i===Math.round(fraction)))
    return Math.round(fraction)
  }
  trigger.cancelOpen=()=>{
    clearTimeout(hold);clearTimeout(tap);tap=null;contact=null;drag=false
    track.classList.remove('dragging')
    track.style.setProperty('--place',100*index+'%')
    Array.from(track.children).forEach((el,i)=>el.classList.toggle('chosen',i===index))
  }
  trigger.onclick=e=>{
    if(busy||writing||drag||!menu.hidden)return
    if(tap){clearTimeout(tap);tap=null;return commit(1-index)}
    if(!e.detail){open();track.children[index].focus();return}
    tap=setTimeout(()=>{tap=null;open()},240)
  }
  trigger.onpointerdown=e=>{
    if(!e.isPrimary||busy||writing||e.button!==0)return
    clearTimeout(timer)
    trigger.setPointerCapture(e.pointerId)
    contact=e.pointerId
    hold=setTimeout(()=>{
      if(!trigger.isConnected||busy||writing||contact!==e.pointerId)return
      clearTimeout(tap)
      drag=true;open()
      // Keep pointer capture on the trigger while the two segments expand in place.
      track.classList.add('dragging')
      follow(e.clientX)
    },350)
  }
  trigger.onpointermove=e=>{if(drag&&contact===e.pointerId)follow(e.clientX)}
  trigger.onpointerup=e=>{
    if(contact!==e.pointerId)return
    clearTimeout(hold);contact=null
    if(drag)commit(follow(e.clientX))
  }
  trigger.onpointercancel=trigger.onlostpointercapture=e=>{
    if(contact===e.pointerId)closeModePicker()
  }
}
document.addEventListener('pointerdown',e=>{
  if(document.getElementById('modeMenu')&&!e.target.closest('.modeHost'))closeModePicker()
})
