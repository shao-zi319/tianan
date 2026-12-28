'use strict'
let lib
async function admin(){
  const info=await accountInfo(token)
  if(!managesBanks(info.user.role))return sync()
  user=info.user
  lib=await library(token)
  adminHome()
}
function adminHome(){
  reset()
  page(adminHome,head('后台管理',sync)+
    (user.role==='bank_admin'?'':tile('账号管理','审核、角色与授权',()=>users(0,''),'user')+
      tile('目录管理','学校、专业、学期和课程',()=>folders(user.role==='admin'?'':user.school),'layers'))+
    (user.role!=='bank_admin'&&Array.isArray(lib.trash)?tile('回收站',lib.trash.length+' 项 · 保留 7 天',trash,'clock'):'')+
    '<h3>课程与套卷</h3>'+field('lookup','搜索名称或编码')+'<div id="courses"></div>')
  const base=actions.length
  function draw(){
    actions.length=base
    $('courses').innerHTML=lib.courses.filter(c=>courseMatch(c,$('lookup').value)).map(c=>
      tile(c.name,c.code+' · '+(c.locations?.join('、')||'未关联')+' · '+c.banks.length+' 套'+(c.readOnly?' · 只读':''),()=>papers(c))).join('')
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
  page(trash,head('回收站',adminHome)+((lib.trash||[]).map(f=>{
    const days=f.deletedAt?Math.max(0,Math.ceil((f.deletedAt+604800-Date.now()/1000)/86400)):7
    return '<div class="card"><strong>'+esc(f.name)+'</strong><small>'+esc(f.code)+' · 剩余 '+days+' 天</small>'+
      row(btn('恢复',()=>changeFolder(f,f.code.startsWith('C')?'restoreCourse':'restore',trash),'chosen'),
        btn('立即删除',()=>changeFolder(f,'purgeTrash',trash),'wrong'))+'</div>'
  }).join('')||'<small>回收站为空</small>'))
}
function folders(parent,editing=null){
  reset()
  const depth=parent?parent.split('-').length:0
  const up=depth>(user.role==='admin'?0:1)?()=>folders(parent.split('-').slice(0,-1).join('-')):adminHome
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
  page(folders,head(lib.folders.find(f=>f.code===parent)?.name||'全部学校',up)+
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
  const data=await userPage(token,query,num)
  reset()
  const from=()=>users(num,query)
  page(users,head('账号管理',adminHome,btn('新增',()=>editUser(newUser(),from)))+
    (user.role==='admin'?tile('注册审核',data.approval?'已开启':'已关闭',async()=>{
      if(await ask(data.approval?'关闭注册审核？':'开启注册审核？',data.approval?'新注册账号将不再需要管理员审核。':'新账号需要管理员审核通过后才能使用。','确认更改')){await setApproval(token,!data.approval);await from()}
    }):'')+row(field('query','搜索账号',query),btn('查找',()=>users(0,$('query').value),'fixed'))+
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
  reset()
  const roles=u.role==='admin'?['admin']:user.role==='school_admin'&&u.role!=='school_admin'?['guest','user','bank_admin']:['guest','user','bank_admin','school_admin']
  const canDelete=u.id&&u.id!==user.id&&u.role!=='admin'&&
    (user.role==='admin'||user.role==='school_admin'&&u.role!=='school_admin')
  const scopes={visible:u.visible.slice(),practice:u.practice.slice()}
  const recent=u.id?'<section class="card"><strong>最近练习的题库</strong>'+
    (u.recent?.length?u.recent.map(r=>'<p>'+esc(r.course)+' / '+esc(r.title)+'<small>'+practiceTime(r.at)+' 开始练习</small></p>').join(''):
      '<small>'+(u.recent?'暂无已同步的练习记录':'当前服务端暂不支持查看练习记录')+'</small>')+'</section>':''
  page(editUser,head('编辑账号',from)+recent+field('username','账号',u.username)+field('pwd',u.id?'重置密码（留空不改）':'初始密码','','password')+
    select('role','角色',roles.map(r=>[r,roleName(r)]),u.role)+select('active','状态',[['1','启用'],['0','停用']],u.active?'1':'0')+
    select('school','学校',[['','未选择'],...lib.schools.map(s=>[s.code,s.name])],u.school||user.role==='school_admin'&&user.school)+
    '<div id="majors"></div><div id="scope"></div>'+btn('保存账号',async()=>{
      if(!await ask('保存账号与权限？','将更新「'+$('username').value+'」的账号信息、可见范围和练习权限。','保存账号',{icon:'user'}))return
      await saveUser(token,{...u,...scopes,username:$('username').value,role:$('role').value,active:$('active').value==='1',school:$('school').value,major:$('major').value},$('pwd').value)
      await from()
    },'wide primary')+(canDelete?btn('删除账号',async()=>{
      if(!await ask('永久删除账号？','「'+u.username+'」会退出登录，相关账号数据无法恢复。','确认删除账号',{danger:true}))return
      await deleteUser(token,u)
      await from()
    },'wrong wide'):''))
  const majors=()=>{$('majors').innerHTML=select('major','专业',[['','未选择'],...(lib.schools.find(s=>s.code===$('school').value)?.majors||[]).map(m=>[m.code,m.name])],u.major)}
  function changeMajor(){
    if($('major').value!==u.major){
      for(const k of ['visible','practice'])scopes[k]=scopes[k].includes('*')?['*']:[]
    }
    draw()
  }
  $('school').onchange=()=>{majors();$('major').onchange=changeMajor;changeMajor()}
  majors();$('major').onchange=changeMajor
  const base=actions.length
  function draw(){
    actions.length=base
    const major=$('major').value
    const courses=lib.courses.filter(c=>major&&(c.major===major||c.majors?.includes(major)))
    $('scope').innerHTML=['visible','practice'].map(k=>{
      const scope=scopes[k],set=v=>{scopes[k]=v;draw()}
      return '<details><summary>'+(k==='visible'?'可见范围':'练习权限')+' · '+esc(scopeLabel(scope))+'</summary>'+
        row(btn('全部',()=>set(['*'])),btn('清空',()=>set([])))+courses.map(c=>
        btn(esc(c.name)+' · '+esc(c.code),()=>set(toggleGrant(scope,courses,c)),'wide '+(covers(scope,c.code)?'chosen':''))+
        c.banks.map(b=>btn(esc(b.title)+' · '+esc(b.code),()=>set(toggleGrant(scope,courses,c,b.code)),covers(scope,b.code)?'chosen':'')).join('')).join('')+'</details>'
    }).join('')
  }
  draw()
}
function papers(course){
  if(!course)return toast('请刷新课程列表')
  reset()
  page(papers,head(course.name,adminHome,course.readOnly?'':btn('新增',()=>paper(course,'',newDraft())))+
    '<p>'+esc(course.code)+(course.readOnly?' · 只读':'')+'</p>'+
    (!course.readOnly&&user.role!=='bank_admin'&&Array.isArray(lib.trash)?btn('删除科目',()=>changeFolder({...course,parent:''},'trashCourse',adminHome),'wrong wide'):'')+
    course.banks.map(b=>tile(b.title,b.code+' · '+b.count+' 题',async()=>course.readOnly?toast('跨校共享课程仅可查看'):paper(course,b.code,await readPaper(token,b.code)))).join(''))
}
function paper(course,code,draft){
  reset()
  const from=()=>papers(course)
  const update=()=>{draft.title=$('title').value;draft.desc=$('desc').value;draft.sectionType=$('type').value}
  page(paper,head(code?'编辑套卷':'新增套卷',from)+field('title','标题',draft.title)+field('desc','描述',draft.desc)+
    select('type','分类',[['chapter','章节'],['assessment','测试'],['other','其他']],draft.sectionType)+
    '<label>导入 Markdown 或 JSON（不超过 1 MiB）<input type="file" id="file" accept=".md,.json"></label>'+
    btn('保存套卷',async()=>{
      update()
      if(!await ask(code?'更新套卷？':'发布套卷？','「'+draft.title+'」共 '+draft.questions.length+' 题。'+(code?'保存后用户需要重新下载新版试卷。':'发布后将按课程权限开放。'),code?'确认更新':'确认发布',{icon:'book'}))return
      await savePaper(token,course.code,code,draft)
      lib=await library(token);papers(lib.courses.find(c=>c.code===course.code));toast('套卷已保存')
    },'wide primary')+btn('添加题目',()=>{update();editQuestion(course,code,draft,draft.questions.length)},'wide')+
    draft.questions.map((q,i)=>tile((i+1)+'. '+(q.stem||(q.stemImages?.length?'图片题':'未填写题干')),questionName(q.type),()=>{update();editQuestion(course,code,draft,i)})).join(''))
  $('file').onchange=e=>run(async()=>{
    const file=e.target.files[0]
    if(!file||file.size>1048576)return toast('请选择 1 MiB 以内的文件')
    const next=parsePaper(await file.text())
    e.target.value=''
    if(await ask('替换当前草稿？','将导入「'+next.title+'」共 '+next.questions.length+' 题，当前未保存的编辑将丢失。','替换草稿',{danger:true}))paper(course,code,{...next,version:draft.version})
  })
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
function editQuestion(course,code,draft,i){
  reset()
  const q={...(draft.questions[i]||blankQuestion())},from=()=>paper(course,code,draft)
  const area=(id,label,value)=>'<label>'+label+'<textarea id="'+id+'">'+esc(value)+'</textarea></label>'
  page(editQuestion,head('第 '+(i+1)+' 题',from)+select('kind','题型',['single','multiple','judge','fill','short'].map(t=>[t,questionName(t)]),q.type)+
    area('stem','题干（Markdown）',q.stem)+'<div id="pictures" class="pictures"></div>'+area('options','选项（每行一项，多行内容用 - A. 和 - B. 等开头）',optionSource(q.options))+
    area('answer','答案（选择题填字母，填空与简答可用 Markdown）',objective(q)?q.answer.join('、'):q.reference)+area('analysis','解析（Markdown）',q.analysis)+
    '<small>支持 $x^2$、表格、**加粗**、==高亮==、&lt;font color="red"&gt;重点&lt;/font&gt;</small>'+
    '<div id="questionPreview" class="card" hidden></div>'+
    btn('保存到草稿',()=>{
      if(uploading())return toast('请等待图片上传完成')
      const v={...q,type:$('kind').value,stem:$('stem').value,analysis:$('analysis').value}
      const answer=$('answer').value.trim()
      v.options=objective(v)?parseOptionSource($('options').value):[]
      v.answer=objective(v)?answer.toUpperCase().match(/[A-Z]/g)||[]:[]
      v.reference=objective(v)?'':answer
      const issue=questionIssue(v)
      if(issue)return toast(issue)
      draft.questions[i]=v;from()
    },'wide primary')+(draft.questions[i]?btn('移除本题',async()=>{if(await ask('从草稿移除本题？',q.stem,'移除',{danger:true})){draft.questions.splice(i,1);from()}},'wide wrong'):''))
  const preview=$('questionPreview')
  function showPreview(){
    const type=$('kind').value,stem=$('stem').value,reference=$('answer').value,analysis=$('analysis').value
    const values=objective({type})?parseOptionSource($('options').value):[]
    preview.hidden=!q.stemImages?.length&&![stem,...values,reference,analysis].some(s=>s.trim())
    preview.innerHTML='<b>题目预览</b>'+illustrated({...q,type,stem,reference})+
      values.map((s,k)=>'<div class="reference">'+optionText(String.fromCharCode(65+k),s)+'</div>').join('')+
      (reference?'<small>参考答案</small>'+markdown(reference,'reference'):'')+
      (analysis?'<small>解析</small>'+markdown(analysis,'analysis'):'')
    preview.querySelectorAll('.reviewMath').forEach(renderReviewMath)
  }
  for(const id of ['kind','stem','options','answer','analysis'])$(id).oninput=showPreview
  const uploading=attachPictures(q,{parent:course.code,code:code||''},showPreview)
  showPreview()
}
