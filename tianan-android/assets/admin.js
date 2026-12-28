'use strict'
async function admin(){
  const info=await accountInfo(token)
  if(!managesBanks(info.user.role))return sync()
  user=info.user
  lib=await library(token)
  adminSearch=''
  if(user.role==='bank_admin')adminHome()
  else await users(0,'')
}
const managesSubjects=()=>user.role==='admin'||user.role==='school_admin'
function rootFolder(){return user.role==='admin'?'':user.school}
function adminTabs(selected){
  if(!managesSubjects())return ''
  return switcher([
    ['用户管理',()=>users(0,'')],['题库管理',adminHome],['目录管理',()=>folders(rootFolder())]
  ],selected,'adminTabs')
}
function adminHome(picking=false){
  reset()
  if(!managesBanks(user.role))return settings()
  const terms=(lib.folders||[]).filter(f=>/^S[^-]+-[^-]+-[^-]+$/.test(f.code)&&
    (user.role==='admin'||f.code.startsWith(user.school+'-')))
  const path=term=>{
    const major=lib.folders.find(f=>f.code===term.parent)
    const school=lib.folders.find(f=>f.code===major?.parent)
    return [school?.name,major?.name,term.name].filter(Boolean).join(' / ')
  }
  const add=picking&&managesSubjects()?'<div class="createCourse">'+btn('＋ 添加科目',()=>{
    $('newCourse').hidden=!$('newCourse').hidden
    $('addCourse').textContent=$('newCourse').hidden?'＋ 添加科目':'取消添加'
  },'chosen').replace('<button','<button id="addCourse"')+
    '<div class="card" id="newCourse" hidden>'+(terms.length?
    select('courseTerm','学校、专业和学期',[['','请选择'],...terms.map(t=>[t.code,path(t)])],'')+
    field('courseName','科目名称（编码自动生成）')+'<small>创建后即保存科目。如需共享已有科目，请到目录管理关联。</small>'+
    btn('创建并上传题库',async()=>{
      const parent=$('courseTerm').value,name=$('courseName').value.trim()
      if(!parent||!name||name.length>80)return toast('请选择学期并输入 1–80 字的科目名称')
      const code=await saveFolder(token,parent,'',name,'')
      lib=await library(token)
      const course=lib.courses.find(c=>c.code===code)
      if(course&&!course.readOnly)paper(course,'',newDraft())
      else {adminHome();toast('科目已保存，请刷新列表')}
    },'wide primary'):'<small>请先在目录管理中添加专业和学期</small>')+'</div></div>':''
  page(adminHome,(picking?head('选择上传课程',adminHome):head('管理中心',settings,btn('上传题库',()=>adminHome(true),'chosen'))+adminTabs(1))+
    add+'<div class="searchBox">'+pic('search')+'<input type="search" id="lookup" maxlength="100" placeholder="搜索课程、专业、课程或试卷编码" value="'+esc(adminSearch)+'"></div><div id="courses" class="adminGrid"></div>')
  const base=actions.length
  function draw(){
    actions.length=base
    adminSearch=$('lookup').value
    $('courses').innerHTML=lib.courses.filter(c=>courseMatch(c,adminSearch)).map(c=>
      tile(c.name,c.code+' · '+(c.locations?.join('、')||'未关联')+' · '+c.banks.length+' 套'+(c.readOnly?' · 只读':''),
        ()=>picking&&!c.readOnly?paper(c,'',newDraft()):papers(c))).join('')||'<small>没有匹配的课程</small>'
  }
  $('lookup').oninput=draw;draw()
}
function courseMatch(c,text){
  const q=text.trim().toLowerCase()
  return [c.code,c.name,...(c.locations||[]),...c.banks.map(b=>b.code+' '+b.title)].join(' ').toLowerCase().includes(q)
}
async function changeFolder(f,action,from){
  if(user.role==='bank_admin')return
  const purge=action==='purgeTrash',restore=action.startsWith('restore')
  const title=purge?'永久删除？':restore?'恢复此项目？':'移入回收站？'
  const note=purge?'及其下级项目将永久删除，无法恢复。':restore?'将恢复到原目录。':
    action==='trashCourse'?'及其全部试卷将对所有关联专业暂时不可用，7 天内可恢复。':'及其下级项目将暂时不可用，7 天内可恢复。'
  if(!await ask(title,'「'+f.name+'」'+note,purge?'永久删除':restore?'恢复':'移入回收站',{danger:!restore}))return
  await saveFolder(token,f.parent,f.code,f.name,'','',action)
  lib=await library(token)
  from()
  toast(purge?'已永久删除':restore?'已恢复':'已移入回收站')
}
function trash(){
  reset()
  page(trash,head('回收站',()=>folders(rootFolder()))+((lib.trash||[]).map(f=>{
    const days=f.deletedAt?Math.max(0,Math.ceil((f.deletedAt+604800-Date.now()/1000)/86400)):7
    return '<div class="card"><strong>'+esc(f.name)+'</strong><small>'+esc(f.code)+' · 剩余 '+days+' 天</small>'+
      row(btn('恢复',()=>changeFolder(f,f.code.startsWith('C')?'restoreCourse':'restore',trash),'chosen'),
        btn('立即删除',()=>changeFolder(f,'purgeTrash',trash),'wrong'))+'</div>'
  }).join('')||'<small>回收站为空</small>'))
}
function folders(parent,editing=null){
  if(!managesSubjects())return adminHome()
  reset()
  const depth=parent?parent.split('-').length:0
  const root=parent===rootFolder()
  const up=editing?()=>folders(parent):!root?()=>folders(parent.split('-').slice(0,-1).join('-')):settings
  const list=(lib.folders||[]).filter(f=>f.parent===parent)
  const terms=Array.from({length:10},(_,i)=>{
    const year=Math.floor(i/2)+1,half=i%2+1
    return ['TG'+year+half,'大'+'一二三四五'[year-1]+' · 第'+'一二'[half-1]+'学期']
  })
  terms.push(['TALL','不限学期'])
  async function commit(code,name,source='',action='save'){
    await saveFolder(token,parent,code,name,depth===2?name:'',source,action)
    lib=await library(token);folders(parent)
  }
  page(folders,head(root?'管理中心':lib.folders.find(f=>f.code===parent)?.name||'目录管理',up,
    root&&Array.isArray(lib.trash)?btn('回收站',trash,'chosen'):'')+(root?adminTabs(2):'')+
    (root?'<h3>'+(user.role==='admin'?'全部学校':esc(lib.schools.find(s=>s.code===parent)?.name||'本校专业'))+'</h3>':'')+
    (depth===2?select('label','新增学期',terms.filter(([v])=>!list.some(f=>f.code===parent+'-'+v)),''):
      field('label',(editing?'重命名':'新增')+['学校','专业','学期','课程'][depth],editing?.name))+
    btn('保存目录',async()=>{
      const name=$('label').value.trim()
      if(!name)return toast('请选择学期或填写名称')
      if(depth===3&&editing&&!await ask('重命名课程？','所有关联专业都会同步显示新名称「'+name+'」。','确认修改'))return
      await commit(editing?.code||'',name)
    },'primary wide')+
    (depth===3&&!editing?field('link','关联已有课程 · 搜索名称或编码')+'<div id="links"></div>':'')+
    list.map(f=>{
      const c=lib.courses.find(c=>c.code===f.code)
      return row(tile(f.name,f.code,()=>depth<3?folders(f.code):papers(c)),
        depth===2||c?.readOnly?'':btn('改名',()=>folders(parent,f),'fixed'),
        depth===3?btn('解除关联',async()=>{
          if(await ask('解除课程关联？','仅从当前学期移除「'+f.name+'」，其他专业不受影响。','解除关联',{danger:true}))return commit(f.code,f.name,'','unlink')
        },'fixed'):btn('删除',()=>changeFolder(f,'delete',()=>folders(parent)),'fixed wrong'))
    }).join(''))
  if($('link')){
    const base=actions.length
    $('link').oninput=()=>{
      actions.length=base
      const q=$('link').value.trim()
      $('links').innerHTML=q?lib.courses.filter(c=>courseMatch(c,q)&&!list.some(f=>f.code===c.code)).map(c=>
        tile(c.name,'关联 '+c.code,async()=>{
          if(await ask('关联已有课程？','「'+c.name+'」及其全部试卷将加入当前学期。','关联课程'))return commit('',c.name,c.code)
        })).join('')||'<small>没有可关联的课程</small>':''
    }
  }
}
async function users(num,query){
  if(!managesSubjects())return adminHome()
  const data=await userPage(token,query,num)
  reset()
  const from=()=>users(num,query)
  page(users,head('管理中心',settings,btn('新增用户',()=>editUser(newUser(),from),'chosen'))+adminTabs(0)+
    (user.role==='admin'?tile('注册审核',data.approval?'已开启':'已关闭',async()=>{
      if(await ask(data.approval?'关闭注册审核？':'开启注册审核？',data.approval?'新注册账号将不再需要管理员审核。':'新账号需要管理员审核通过后才能使用。','确认更改')){await setApproval(token,!data.approval);await from()}
    }):'')+row(field('query','搜索账号',query),btn('搜索',()=>users(0,$('query').value),'fixed'))+
    '<div class="heading"><strong>共 '+data.total+' 位用户</strong>'+btn('刷新',from,'chosen')+'</div>'+
    data.users.map(u=>{
      const last=u.recent?.[0]
      const summary=last?'<span class="recent"><b>'+esc(last.title)+' · '+esc(last.course)+'</b><small>最近练习 '+practiceTime(last.at).slice(5)+'</small></span>':
        u.recent?'<small>暂无练习记录</small>':''
      const account='<span><strong>'+esc(u.username)+'</strong><small>'+esc(roleName(u.role)+' · '+(u.active?'启用':'停用')+' · '+programName(u,lib.schools))+'</small></span>'
      return btn(account+summary,()=>editUser(u,from),'tile user-card')
    }).join('')+
    row(btn('上一页',()=>users(num-1,query),'',!num),btn('下一页',()=>users(num+1,query),'',(num+1)*data.pageSize>=data.total)))
}
function editUser(u,from){
  if(!managesSubjects()||user.role==='school_admin'&&u.id&&(u.school!==user.school||u.role==='admin'))return toast('当前账号不能管理该用户')
  const self=u.id===user.id
  const canDelete=u.id&&!self&&u.role!=='admin'&&(user.role==='admin'||u.role!=='school_admin')
  const data={...u,visible:u.visible.slice(),practice:u.practice.slice()}
  const available=lib.schools.filter(s=>user.role==='admin'||s.code===user.school)
  const roles=['school_admin','bank_admin','user','guest']
  const help={admin:'唯一超级管理员，管理全部学校和账号。',school_admin:'可管理本校专业、题库及账号，包括其他校级管理员。',
    bank_admin:'可在本校已有课程下管理题库，不能管理账号或目录。',guest:'访客没有题库、答题或管理权限。'}
  let password=''
  function account(){
    reset()
    const recent=u.id?'<section class="card"><strong>最近练习的题库</strong>'+
      (u.recent?.length?u.recent.slice(0,5).map(r=>'<p>'+esc(r.course)+' / '+esc(r.title)+'<small>'+esc(practiceTime(r.at))+' 开始练习</small></p>').join(''):
        '<small>'+(u.recent?'暂无已同步的练习记录':'当前服务端暂不支持查看练习记录')+'</small>')+'</section>':''
    const rolesUI=!self&&u.role!=='admin'?'<div id="role">'+roles.map(key=>btn(roleName(key),()=>{
      data.role=key;account()
    },key===data.role?'primary':'neutral')).join('')+'</div>':''
    const grants=data.role==='user'?tile('题库可见范围',scopeLabel(data.visible),()=>grant('visible'))+
      tile('题库练习权限',scopeLabel(data.practice),()=>grant('practice'))+
      '<small>按当前专业授权。更换专业后需重新选择指定的课程和试卷。</small>':'<small>'+esc(help[data.role])+'</small>'
    page(editUser,head(u.id?'编辑用户':'新增用户',from)+recent+'<div class="card">'+
      field('username','账号',data.username)+(self?'':field('pwd',u.id?'重置密码（留空不改）':'初始密码','','password'))+
      '<label class="heading"><strong>启用账号</strong><input type="checkbox" id="active" '+(data.active?'checked':'')+' '+(self?'disabled':'')+'></label>'+
      '<p>账号等级 · '+esc(roleName(data.role))+'</p>'+rolesUI+(u.created?'<small>注册于 '+esc(u.created)+' UTC</small>':'')+'</div>'+
      tile('学校与专业',programName(data,available),chooseSchool)+grants+
      (canDelete?btn('删除账号',async()=>{
        if(!await ask('永久删除账号？','「'+u.username+'」会退出登录，相关账号数据无法恢复。','确认删除账号',{danger:true}))return
        await deleteUser(token,u);password='';await from()
      },'wrong wide'):'')+btn('保存用户',submit,'wide primary'))
    $('username').disabled=self;$('username').maxLength=32
    $('username').oninput=e=>data.username=e.target.value
    $('active').onchange=e=>data.active=e.target.checked
    if(!self){
      $('pwd').maxLength=128;$('pwd').value=password;$('pwd').autocomplete='new-password'
      $('pwd').oninput=e=>password=e.target.value
    }
  }
  function chooseSchool(){
    let school=data.school,major=data.major
    function choose(){
      reset()
      const selected=available.find(s=>s.code===school)
      page(editUser,head('学校与专业',account)+programChoices(available,school,major,(s,m)=>{school=s;major=m;choose()})+
        (user.role==='admin'?btn('暂不指定学校与专业',()=>{school=major='';choose()},'wide'):'')+
        btn('完成选择',()=>{
          if(school&&!selected?.majors.some(m=>m.code===major))return toast('请选择专业')
          if(data.major!==major)for(const k of ['visible','practice'])if(!data[k].includes('*'))data[k]=[]
          data.school=school;data.major=major;account()
        },'primary wide'))
    }
    choose()
  }
  function grant(key){
    let value=data[key].slice(),expanded=''
    const courses=lib.courses.filter(c=>data.major&&(c.major===data.major||c.majors?.includes(data.major)))
    function pick(){
      reset()
      const set=v=>{value=v;pick()}
      const item=(code,label,fn,partial=false)=>{
        const full=covers(value,code)
        return btn('<span class="grantMark">'+(full?'✓':partial?'−':'')+'</span>'+label,fn,
          'grant'+(full||partial?' chosen':'')).replace('<button','<button role="checkbox" aria-checked="'+(full?'true':partial?'mixed':'false')+'"')
      }
      page(editUser,head(key==='visible'?'题库可见范围':'题库练习权限',account)+
        row('<strong>'+esc(scopeLabel(value))+'</strong>',btn('全部',()=>set(['*']),'chosen fixed'),btn('清空',()=>set([]),'fixed'))+
        '<small>勾选整门课程会包含以后新增的试卷。点课程名可逐套选择。</small>'+
        (courses.map(c=>{
          const n=c.banks.filter(b=>covers(value,b.code)).length
          return '<div class="card grantCourse">'+row(
            item(c.code,'<span class="srOnly">整门选择'+esc(c.name)+'</span>',()=>set(toggleGrant(value,courses,c)),n>0),
            btn(esc(c.name)+'<small>'+esc(c.code)+'</small>',()=>{expanded=expanded===c.code?'':c.code;pick()},'grantName'),
            '<small>'+(covers(value,c.code)?'整门课程':n+' / '+c.banks.length+' 套')+(expanded===c.code?' −':' ＋')+'</small>')+
            (expanded===c.code?c.banks.map(b=>item(b.code,'<span>'+esc(paperTitle(b))+'<small>'+esc(b.code)+' · '+b.count+' 题</small></span>',
              ()=>set(toggleGrant(value,courses,c,b.code)))).join(''):'')+'</div>'
        }).join('')||'<p>请先指定学校与专业，或检查课程目录。</p>')+
        btn('完成选择',()=>{data[key]=value;account()},'wide primary'))
    }
    pick()
  }
  async function submit(){
    validateUsername(data.username.trim())
    if((!u.id||password)&&(password.length<8||password.length>128||!password.trim()))return toast('请设置 8–128 位密码')
    if(!data.major&&(user.role==='school_admin'||['school_admin','bank_admin'].includes(data.role)))return toast('请指定学校和专业')
    if(data.role!==u.role||data.active!==u.active||u.id&&(password||data.username.trim()!==u.username)){
      if(!await ask('确认保存用户？',data.role!==u.role?'确认将账号设为'+roleName(data.role)+'？角色变更后需重新登录。':
        '修改登录信息、角色或状态会结束该用户的现有登录。','确认保存',{icon:'user'}))return
    }
    await saveUser(token,data,password)
    password=''
    if(self&&data.major!==user.major){localStorage.removeItem('menu');recentReviews.clear();clearNavigation();return sync()}
    await from()
  }
  account()
}
function copyIdentifier(code){
  if(!/^C\d{6}(-P\d{6})?$/.test(code))return toast('没有可复制的编码')
  if(Native.copyCode)Native.copyCode(code)
  else return navigator.clipboard.writeText(code).then(()=>toast('已复制编码'))
}
function papers(course){
  if(!course)return toast('请刷新课程列表')
  reset()
  const locked=course.readOnly
  const copy=code=>btn('复制',()=>copyIdentifier(code),'chosen fixed')
  page(papers,head(course.name,adminHome,locked?'':btn('上传题库',()=>paper(course,'',newDraft()),'chosen'))+
    '<small>'+esc(course.locations?.join('、')||'未关联')+'</small>'+
    '<div class="card">'+row('<div><small>课程编码</small><strong>'+esc(course.code)+'</strong></div>',copy(course.code))+'</div>'+
    (locked?'<small>跨校共享课程，仅超级管理员可以修改。</small>':managesSubjects()&&Array.isArray(lib.trash)?
      btn('删除科目',()=>changeFolder({...course,parent:''},'trashCourse',adminHome),'wrong wide'):'')+
    (course.banks.map(b=>'<div class="paperItem">'+row(tile(paperTitle(b),b.code+' · '+b.count+' 题 · '+
      (b.sectionType==='chapter'?'章节':b.sectionType==='assessment'?'测验':'其他'),async()=>{
        if(locked)return toast('跨校共享课程仅可查看')
        const draft=await readPaper(token,b.code)
        for(const q of draft.questions)for(const a of q.stemImages||[])await ensurePicture(a,{code:b.code,parent:course.code})
        paper(course,b.code,draft)
      }),copy(b.code))+'</div>').join('')||'<p>此课程还没有试卷，可在右上角上传。</p>'))
}
// The draft and its original version are local until the operator confirms a
// write. Reimporting a document never changes the target code or revision.
function paper(course,code,source){
  if(course.readOnly||!managesBanks(user.role))return toast('没有此课程的编辑权限')
  const state={original:source.title,version:source.version,text:'',format:'md',dirty:false}
  const draft=JSON.parse(JSON.stringify(source))
  if(code)return paperPreview(course,code,draft,state)
  draft.questions=[]
  importPaper(course,code,draft,state)
}
async function leavePaper(course,state){
  if((state.dirty||state.text.trim())&&!await ask('放弃修改？','离开后，本次未发布的草稿将丢失。','放弃修改',{danger:true}))return
  papers(course)
}
function importPaper(course,code,draft,state){
  reset()
  const backTo=()=>draft.questions.length?paperPreview(course,code,draft,state):leavePaper(course,state)
  const next=()=>draft.questions.length?backTo():editQuestion(course,code,draft,0,state)
  const md=state.format==='md'
  const sample=md?PAPER_SAMPLE:JSON.stringify(parsePaper(PAPER_SAMPLE),null,2)
  function parse(source){
    const next=parsePaper(source)
    Object.assign(draft,next,{version:state.version})
    state.dirty=true;state.text=''
    paperPreview(course,code,draft,state)
  }
  function changeFormat(format){state.format=format;importPaper(course,code,draft,state)}
  page(importPaper,head(draft.questions.length?'导入文件':'上传题库',backTo,
    btn(draft.questions.length?'返回预览':'手动录入',next,'chosen'))+
    '<h3>上传到「'+esc(course.name)+'」</h3><small>在本机预览和编辑，确认上传后才会发送试卷到服务器。单独添加的题图会先上传。</small>'+
    (draft.questions.length?'<p class="warningText">成功导入会替换当前草稿。</p>':'')+
    '<section class="card"><h3>题库文件格式</h3><small>UTF-8 编码，每份文件一套题，1–500 题。文件不超过 1 MiB，解析后的正文约 440 KiB 以内。</small>'+
    switcher([['Markdown',()=>changeFormat('md')],['JSON',()=>changeFormat('json')]],md?0:1)+
    '<p>'+(md?'首行写 # 套卷名称，每题用三级标题写明题号和题型。单选、多选各 2–26 个选项，多选答案用 A、C。判断题写正确或错误。填空题用 ___ 标空，答案用分号分隔。':
      '根对象包含 title 和 questions，可选 desc 和 sectionType。每题填写 type、stem 和答案。单选、多选、判断使用 options 和 answer 数组，填空和简答使用 reference。')+
    '</p><details><summary>查看五题示例</summary><pre>'+esc(sample)+'</pre></details>'+
    btn('填入示例',()=>{$('importSource').value=sample;update()},'chosen wide',!!state.text.trim()).replace('<button','<button id="useExample"')+'</section>'+
    '<input type="file" id="file" accept=".md,.json,text/markdown,application/json,text/plain" hidden>'+
    '<label>或粘贴题库内容<textarea id="importSource"></textarea></label>'+
    btn('选择文件并预览',()=>{if(state.text.trim())parse(state.text);else $('file').click()},'primary wide').replace('<button','<button id="parseFile"'))
  function update(){
    state.text=$('importSource').value
    $('useExample').disabled=!!state.text.trim()
    $('parseFile').textContent=state.text.trim()?'解析并预览':'选择文件并预览'
  }
  $('importSource').value=state.text;$('importSource').oninput=update;update()
  $('file').onchange=e=>run(async()=>{
    const file=e.target.files[0]
    if(!file)return
    e.target.value=''
    if(file.size>MiB)return toast('请选择 1 MiB 以内的文件')
    parse(decodeMaterial(await file.arrayBuffer()))
  })
}
function paperPreview(course,code,draft,state,focus=-1){
  reset()
  const problems=draft.questions.map(questionIssue)
  function selectQuestion(i){
    if(i>=500)return toast('每套题库最多 500 道题')
    editQuestion(course,code,draft,i,state)
  }
  async function done(message){
    localStorage.removeItem('menu')
    lib=await library(token)
    const updated=lib.courses.find(c=>c.code===course.code)
    if(updated)papers(updated)
    else adminHome()
    toast(message)
  }
  async function save(){
    const issue=paperIssue(draft)
    if(issue){
      const n=problems.findIndex(Boolean)
      if(n>=0)$('previewCard'+n).scrollIntoView({block:'center'})
      toast(issue);return
    }
    if(!await ask(code?'更新试卷？':'上传题库？','「'+course.name+'」 · '+draft.title.trim()+' · 共 '+draft.questions.length+' 题。'+
      (code?'共享此卷的课程会同步更新。':'确认上传并发布到服务器？'),code?'确认更新':'确认上传',{icon:'book'}))return
    await savePaper(token,course.code,code,draft)
    await done(code?'已更新试卷':'已上传题库')
  }
  async function remove(){
    if(!code||!state.version||course.readOnly||!managesBanks(user.role))return
    if(!await ask('永久删除试卷？','「'+course.name+'」中的《'+state.original+'》（'+code+'）将对所有关联专业失效。删除后无法恢复。','确认永久删除',{danger:true}))return
    await deletePaper(token,course.code,code,state.version)
    await done('已删除试卷')
  }
  const count=problems.filter(Boolean).length
  page(paperPreview,head('题库预览',()=>leavePaper(course,state),btn('重新导入',()=>importPaper(course,code,draft,state),'chosen'))+
    '<div class="heading"><strong>共 '+draft.questions.length+' 题 · '+(count?count+' 题待完善':'本机草稿')+'</strong>'+
    btn('＋ 新增题目',()=>selectQuestion(draft.questions.length),'chosen',draft.questions.length>=500)+'</div>'+
    '<section class="card">'+field('title','套卷名称',draft.title)+field('desc','描述',draft.desc)+
    select('type','分类',[['chapter','章节'],['assessment','测验'],['other','其他']],draft.sectionType)+'</section>'+
    '<div id="paperPreview">'+draft.questions.map((q,i)=>
      '<article class="card previewCard" id="previewCard'+i+'"><div class="heading"><strong>第 '+(i+1)+' 题 · '+questionName(q.type)+'</strong>'+
      btn('编辑',()=>selectQuestion(i),'chosen')+'</div>'+(problems[i]?'<p class="warningText">'+esc(problems[i])+'</p>':'')+
      '<div class="questionDetail" data-index="'+i+'"></div></article>').join('')+'</div>'+
    '<div class="editorActions">'+(code&&state.version?btn('删除试卷',remove,'wrong'):'')+btn(code?'保存修改':'上传题库',save,'primary')+'</div>')
  $('title').maxLength=160
  const update=()=>{
    draft.title=$('title').value;draft.desc=$('desc').value;draft.sectionType=$('type').value;state.dirty=true
  }
  $('title').oninput=$('desc').oninput=$('type').onchange=update
  // Keep a 500-question preview responsive when stems have rich math and images.
  const paint=node=>{
    const q=draft.questions[+node.dataset.index]
    node.innerHTML=illustrated(q)+q.options.map((v,j)=>{
      const key=String.fromCharCode(65+j)
      return '<div class="reference '+(q.answer.includes(key)?'right':'')+'">'+optionText(key,v)+'</div>'
    }).join('')+referenceBlock(q)
    node.querySelectorAll('.reviewMath').forEach(renderReviewMath)
  }
  previewObserver=new IntersectionObserver(entries=>{
    for(const e of entries)if(e.isIntersecting&&e.target.isConnected){paint(e.target);previewObserver?.unobserve(e.target)}
  },{rootMargin:'600px'})
  app.querySelectorAll('.questionDetail').forEach(node=>previewObserver.observe(node))
  if(focus>=0)$('previewCard'+focus)?.scrollIntoView({block:'start'})
}

// Keep one-line editing compatible. Lettered blocks allow tables and paragraphs per option.
function optionSource(values){
  return values.some(v=>v.includes('\n')||/^- A\./.test(v))?
    values.map((v,i)=>'- '+String.fromCharCode(65+i)+'. '+v).join('\n'):values.join('\n')
}
function parseOptionSource(value){
  const text=value.trim()
  return /^- A\./.test(text)?text.split(/^- [A-Z]\.[ \t]*/m).slice(1).map(s=>s.trim()):text.split('\n')
}
function editQuestion(course,code,draft,i,state={original:draft.title,version:draft.version,text:'',format:'md',dirty:false}){
  if(course.readOnly||!managesBanks(user.role))return toast('没有此课程的编辑权限')
  reset()
  const q=JSON.parse(JSON.stringify(draft.questions[i]||blankQuestion()))
  const before=JSON.stringify(q)
  const backTo=()=>draft.questions.length?paperPreview(course,code,draft,state,i):importPaper(course,code,draft,state)
  async function cancel(){
    if(uploading())return toast('请等待图片上传完成')
    if(before!==JSON.stringify(q)&&!await ask('放弃本题的修改？','尚未应用的编辑将丢失。','放弃修改',{danger:true}))return
    backTo()
  }
  function save(){
    if(uploading())return toast('请等待图片上传完成')
    const issue=questionIssue(q)
    if(issue)return toast(issue)
    draft.questions[i]=q;state.dirty=true;backTo()
  }
  const area=(id,label,value)=>'<label>'+label+'<textarea id="'+id+'">'+esc(value)+'</textarea></label>'
  page(editQuestion,head('编辑第 '+(i+1)+' 题',cancel)+
    '<div class="questionGrid"><section class="card">'+
    select('kind','题型',['single','multiple','judge','fill','short'].map(t=>[t,questionName(t)]),q.type)+
    '<small>题干、选项、参考答案和解析均支持 Markdown。添加题图时会先上传图片。</small>'+
    area('stem','题干',q.stem)+'<div id="pictures" class="pictures"></div>'+
    '<div id="optionEditor"><p>选项与正确答案</p><div id="optionRows"></div>'+
    '<details id="bulk"><summary>批量编辑选项</summary>'+area('options','多行内容用 - A. 和 - B. 等开头',optionSource(q.options))+'</details></div>'+
    '<div id="referenceEditor">'+area('answer','参考答案',q.reference)+'</div>'+
    area('analysis','解析（可选） · Markdown',q.analysis)+
    '<small>公式用 $x^2$，彩色文字用 &lt;font color="red"&gt;重点&lt;/font&gt;。</small>'+
    (draft.questions[i]?btn('移除本题',async()=>{
      if(uploading())return toast('请等待图片上传完成')
      if(await ask('从草稿移除本题？','确定移除第 '+(i+1)+' 题？','确认移除',{danger:true})){
        draft.questions.splice(i,1);state.dirty=true;paperPreview(course,code,draft,state,i)
      }
    },'wide wrong'):'')+'</section><div id="questionPreview" class="card" hidden></div></div>'+
    '<div class="editorActions">'+btn('取消',cancel)+btn('应用并返回预览',save,'primary')+'</div>')
  const preview=$('questionPreview')
  function showPreview(){
    if(!preview.isConnected)return
    preview.hidden=!q.stemImages?.length&&![q.stem,...q.options,q.reference,q.analysis].some(s=>s?.trim())
    const reference=objective(q)?q.answer.join('、'):q.reference
    preview.innerHTML='<b>题目预览</b>'+illustrated(q)+
      q.options.map((s,k)=>'<div class="reference">'+optionText(String.fromCharCode(65+k),s)+'</div>').join('')+
      (reference?'<small>参考答案</small>'+markdown(reference,'reference'):'')+
      (q.analysis?'<small>解析</small>'+markdown(q.analysis,'analysis'):'')
    preview.querySelectorAll('.reviewMath').forEach(renderReviewMath)
  }
  const base=actions.length
  const letter=j=>String.fromCharCode(65+j)
  function renderOptions(raw=false){
    actions.length=base
    $('optionEditor').hidden=!objective(q)
    $('referenceEditor').hidden=objective(q)
    if(!objective(q)){showPreview();return}
    const judge=q.type==='judge'
    $('bulk').hidden=judge
    $('optionRows').innerHTML=q.options.map((v,j)=>{
      const name=letter(j),selected=q.answer.includes(name)
      const pick=()=>{
        q.answer=toggle(q.answer.map(s=>s.charCodeAt(0)-65),j,q.type==='multiple').sort((a,b)=>a-b).map(letter)
        renderOptions()
      }
      const remove=()=>{
        q.options.splice(j,1)
        q.answer=q.answer.filter(s=>s!==name).map(s=>s>name?letter(s.charCodeAt(0)-66):s)
        renderOptions()
      }
      return '<div class="row">'+btn(name,pick,'fixed '+(selected?'primary':'neutral'))
        .replace('<button','<button aria-label="选择答案 '+name+'" aria-pressed="'+selected+'"')+
        '<textarea rows="1" aria-label="选项 '+name+'" data-index="'+j+'" '+(judge?'readonly':'')+'>'+esc(v)+'</textarea>'+
        (judge?'':btn('−',remove,'fixed wrong',q.options.length<=2).replace('<button','<button aria-label="删除选项 '+name+'"'))+'</div>'
    }).join('')+(judge?'':btn('＋ 添加选项',()=>{q.options.push('');renderOptions()},'wide chosen',q.options.length>=26))
    $('optionRows').querySelectorAll('textarea').forEach(el=>el.oninput=()=>{
      q.options[+el.dataset.index]=el.value
      $('options').value=optionSource(q.options)
      showPreview()
    })
    if(!raw)$('options').value=optionSource(q.options)
    showPreview()
  }
  $('kind').onchange=e=>{
    q.type=e.target.value
    if(!objective(q))q.options=[]
    else{
      q.reference=undefined;q.answerSource=undefined;$('answer').value=''
      if(q.type==='judge')q.options=['正确','错误']
      else if(q.options.length<2)q.options=['','']
    }
    q.answer=[]
    renderOptions()
  }
  $('options').oninput=e=>{
    q.options=parseOptionSource(e.target.value)
    q.answer=q.answer.filter(s=>s.charCodeAt(0)-65<q.options.length)
    renderOptions(true)
  }
  $('stem').oninput=e=>{q.stem=e.target.value;showPreview()}
  $('answer').oninput=e=>{q.reference=e.target.value;showPreview()}
  $('analysis').oninput=e=>{q.analysis=e.target.value;showPreview()}
  const uploading=attachPictures(q,{parent:course.code,code:code||''},()=>{
    if(preview.isConnected){q.stem=$('stem').value;showPreview()}
  })
  renderOptions()
}
