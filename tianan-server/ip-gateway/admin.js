'use strict'
const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)]
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
const option=(value,text,selected)=>'<option value="'+esc(value)+'" '+(selected?'selected':'')+'>'+esc(text)+'</option>'
const levels=['学校','专业','学期','科目','套卷']
const icons=['M3 4h7v7H3z M14 4h7v7h-7z M3 15h7v6H3z M14 15h7v6h-7z','M4 15v5h16v-5 M12 16V3 M6 9l6-6 6 6','M4 6h16 M9 6V3h6v3 M6 6l1 15h10l1-15 M10 10v7 M14 10v7','M12 17V7 M8 11l4-4 4 4 M7 18H6a4 4 0 0 1-1-8 7 7 0 0 1 14 0 4 4 0 0 1-1 8h-1']
const depth=c=>c?c.split('-').length+(c.startsWith('C')?3:0):0
const belongs=(n,parent)=>n.parent===parent||n.terms?.includes(parent)
let all=[],live=[],target='',config={},byCode,view='list',level=5,prefix='',page=0,search='',timer
const main=$('#content'), dialog=$('dialog')
let session=''
function lock(){
  session=''
  all=[];live=[];byCode=new Map();config={};target='';prefix='';view='list';page=0;level=5;search=''
  if(dialog.open)dialog.close()
  main.replaceChildren();$('#fields').replaceChildren();$('#actions').replaceChildren()
  $('#editor').onsubmit=null
  clearTimeout(timer);$('#toast').hidden=true
  for(const el of $$('main h1, #subtitle, dialog h2, #formerror, #toast'))el.textContent=''
  document.body.classList.add('locked')
  $('#password').value=''
  $('#loginerror').textContent=''
  $('#operator').textContent=''
}
function notify(text){
  if(!session){$('#loginerror').textContent=text;return}
  if(dialog.open){$('#formerror').textContent=text;return}
  $('#toast').hidden=false;$('#toast').textContent=text
  clearTimeout(timer);timer=setTimeout(()=>$('#toast').hidden=true,5000)
}
async function api(op,p={}){
  const active=session
  const multi=p instanceof FormData
  const headers=multi?{}:{'Content-Type':'application/json'}
  if(active)headers.Authorization='Bearer '+active
  const res=await fetch('/admin/'+op,{method:'POST',headers,body:multi?p:JSON.stringify(p),redirect:'error',cache:'no-store'})
  const result=await (['export','image/read'].includes(op)&&res.ok?res.blob():res.json())
  if(active!==session)throw Error('登录状态已变更')
  if(!res.ok){
    if(active&&[401,403].includes(res.status))lock()
    throw Error(result.message||'操作失败')
  }
  return result
}
$('#login').onsubmit=async e=>{
  e.preventDefault()
  const button=$('#login button')
  button.disabled=true;$('#loginerror').textContent=''
  try{
    const bytes=new TextEncoder().encode($('#password').value)
    $('#password').value=''
    const hash=await crypto.subtle.digest('SHA-256',bytes)
    const passwordHash=Array.from(new Uint8Array(hash),b=>b.toString(16).padStart(2,'0')).join('')
    const {data}=await api('login',{username:$('#username').value.trim(),passwordHash})
    session=data.token
    await refresh()
    $('#operator').textContent=data.user.username
    document.body.classList.remove('locked')
  }catch(err){lock();$('#loginerror').textContent=err.message}
  finally{button.disabled=false}
}
$('#signout').onclick=async()=>{
  try{await api('logout')}finally{lock()}
}
window.onunhandledrejection=e=>notify(e.reason.message)
async function refresh(){
  const state=await api('state')
  all=state.nodes;live=all.filter(n=>n.active);config=state.remote;target=config.host?config.host+':'+config.directory:''
  byCode=new Map(all.map(n=>[n.code,n]))
  if(!live.length&&view==='list')level=1
  render()
}
function go(v,l=level,parent=''){
  view=v;level=l;prefix=parent;search='';page=0;render()
}
$$('nav button').forEach((b,i)=>{
  b.insertAdjacentHTML('afterbegin','<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"><path d="'+icons[i]+'"/></svg>')
  b.onclick=()=>go(b.dataset.page,live.length?5:1)
})
function trail(c){
  const chain=[]
  while(c&&byCode.has(c)){const item=byCode.get(c);chain.unshift(item);c=item.parent}
  return chain
}
const pathText=c=>trail(c).map(n=>n.name).join(' / ')
const choices=(d,sel)=>live.filter(n=>depth(n.code)===d).map(n=>option(n.code,pathText(n.code)+' · '+n.code,sel===n.code)).join('')
const btn=(id,text,cls='')=>'<button class="'+cls+'" id="'+id+'">'+text+'</button>'
function render(){
  $$('nav button').forEach(b=>b.classList.toggle('active',b.dataset.page===view))
  const totals=new Map(live.filter(n=>n.id).map(n=>[n.id,n.count]))
  const count=[...totals.values()].reduce((a,b)=>a+b,0)
  const titles={list:['题库管理','共 '+totals.size+' 套独立试卷，'+count.toLocaleString()+' 道题'],trash:['回收站','恢复目录时会同时恢复本次删除的下级内容。'],import:['批量导入','选择 Markdown 文件或整个题库文件夹，预览后写入本地。'],remote:['远端发布','导出当前有效题库，或通过 SSH 上传到服务器。']}
  $('main h1').textContent=titles[view][0];$('#subtitle').textContent=titles[view][1]
  $('#actions').innerHTML=''
  if(view==='import')return importer()
  if(view==='remote')return remote(totals.size,count)
  const trash=view==='trash'
  if(!trash){
    $('#actions').innerHTML=btn('bulk','批量导入')+btn('add','＋ 新增'+levels[level-1],'primary')
    $('#bulk').onclick=()=>{view='import';render()}
    $('#add').onclick=()=>edit()
  }
  main.innerHTML=(trash?'':'<div class="tabs">'+levels.map((l,i)=>'<button class="'+(level===i+1?'active':'')+'">'+l+'<b>'+live.filter(n=>depth(n.code)===i+1).length+'</b></button>').join('')+'</div>')+
    '<div class="card"><div class="bar"><div class="crumbs"></div><input id="search" type="search" placeholder="搜索名称、上级目录或编码"></div><div id="results"></div></div>'
  $$('.tabs button').forEach((b,i)=>b.onclick=()=>go('list',i+1))
  $('.crumbs').innerHTML=prefix?'<button class="link" data-prefix="">全部</button>'+trail(prefix).map(n=>' / <button class="link" data-prefix="'+n.code+'">'+esc(n.name)+'</button>').join(''):'<h2>'+(trash?'已删除':levels[level-1]+'列表')+'</h2>'
  $$('[data-prefix]').forEach(b=>b.onclick=()=>go('list',depth(b.dataset.prefix)+1,b.dataset.prefix))
  if(!trash&&depth(prefix)===4){
    const info=document.createElement('div'),copy=document.createElement('button')
    info.className='inline';info.textContent='课程编码 '+prefix+' '
    copy.className='link';copy.textContent='复制'
    copy.onclick=async()=>{try{await navigator.clipboard.writeText(prefix);notify('课程编码已复制')}catch{notify('请选中课程编码手动复制')}}
    info.append(copy);$('.crumbs').append(info)
  }
  $('#search').value=search
  $('#search').oninput=e=>{search=e.target.value;page=0;results()}
  results()
}
function results(){
  const trash=view==='trash'
  const filtered=(trash?all.filter(n=>n.root===n.code):live.filter(n=>depth(n.code)===level&&(!prefix||belongs(n,prefix))))
    .filter(n=>(pathText(n.code)+' '+n.code).toLowerCase().includes(search.trim().toLowerCase()))
  const pages=Math.max(1,Math.ceil(filtered.length/20))
  page=Math.min(page,pages-1)
  const slice=filtered.slice(page*20,page*20+20)
  $('#results').innerHTML=!slice.length?'<div class="empty">'+(search?'没有找到匹配项':trash?'回收站为空':'暂无'+levels[level-1]+'，点击右上角新增')+'</div>':
    '<div class="scroll"><table><thead><tr><th>名称 / 编码</th><th>所属目录</th><th>内容</th><th>操作</th></tr></thead><tbody>'+
    slice.map((n,i)=>'<tr data-index="'+i+'"><td><button class="link name" data-op="open">'+esc(n.name)+'</button><code>'+n.code+'</code></td><td><small>'+esc(n.terms?n.terms.map(pathText).join('、')||'未关联专业':pathText(n.parent)||'顶级目录')+'</small></td><td><span class="pill">'+(n.id?n.count+' 题':all.filter(x=>belongs(x,n.code)&&x.active===n.active).length+' '+levels[depth(n.code)])+'</span></td><td><div class="inline">'+
    (trash?'<button class="link" data-op="restore">恢复</button>':'<button class="link" data-op="edit">编辑</button><button class="danger" data-op="delete">删除</button>')+'</div></td></tr>').join('')+
    '</tbody></table></div><div class="bar"><small>共 '+filtered.length+' 项</small><div class="inline">'+btn('prev','上一页')+(page+1)+' / '+pages+btn('next','下一页')+'</div></div>'
  if(!slice.length)return
  $('#prev').disabled=!page;$('#next').disabled=page===pages-1
  $('#prev').onclick=()=>{page--;results()};$('#next').onclick=()=>{page++;results()}
  $$('[data-op]').forEach(b=>b.onclick=async()=>{
    const n=slice[b.closest('tr').dataset.index],op=b.dataset.op
    if(op==='restore'){await api(op,{code:n.code});await refresh();return notify('已恢复')}
    if(trash)return
    if(op==='open'&&!n.id)return go('list',depth(n.code)+1,n.code)
    if(op==='delete'){
      if(depth(n.code)===4&&prefix)return modal('解除关联','<p>从当前学期移除「'+esc(n.name)+'」？其他专业继续共享此课程及试卷。</p>',()=>api('unlink',{parent:prefix,code:n.code}),'解除关联')
      if(depth(n.code)===4&&n.terms.length)return notify('请先进入各学期，解除课程关联。')
      if(depth(n.code)===4)return modal('永久删除科目','<p>永久删除「'+esc(n.name)+'」及其套卷关联？删除后无法恢复，其他科目的共享试卷不受影响。</p>',()=>api('delete',{code:n.code,permanent:true}),'永久删除')
      const children=live.filter(x=>x.code.startsWith(n.code+'-')).length
      return modal('移入回收站','<p>确定删除「'+esc(n.name)+'」'+(children?'及下属 '+children+' 项':'')+'？可在回收站恢复。</p>',()=>api('delete',{code:n.code}),'确认删除')
    }
    edit(n)
  })
}
function modal(title,html,submit,button='保存',wide=false){
  $('dialog h2').textContent=title
  $('#fields').innerHTML=html;$('#formerror').textContent='';$('#submit').textContent=button
  dialog.classList.toggle('wide',wide)
  $('#editor').onsubmit=async e=>{
    e.preventDefault();$('#submit').disabled=true
    try{await submit();dialog.close();await refresh();notify('操作成功')}
    catch(err){notify(err.message)}finally{$('#submit').disabled=false}
  }
  dialog.showModal();dialog.scrollTop=0
}
$('#close').onclick=$('#cancel').onclick=()=>dialog.close()
const nameField=n=>'<label>名称<input required maxlength="160" id="name" value="'+esc(n?.name)+'"></label>'
function termFields(){
  const terms=Array.from('一二三四五',(grade,i)=>[1,2].map(s=>
    option('TG'+(i+1)+s,'大'+grade+' · 第'+(s===1?'一':'二')+'学期')).join(''))
  return '<label>年级与学期<select id="season">'+terms.join('')+option('TALL','不分学期')+'</select></label>'
}
const termValue=()=>$('#season').value
function courseMatches(){
  const q=$('#name').value.trim().toLowerCase()
  const matches=live.filter(c=>depth(c.code)===4&&q&&!c.terms.includes($('#parent').value)&&
    ((c.name+' '+c.code).toLowerCase().includes(q)||live.some(p=>p.parent===c.code&&
      (p.code+' '+p.name).toLowerCase().includes(q))))
  $('#source').innerHTML=option('','新建空课程')+matches.map(c=>option(c.code,c.code+' · '+pathText(c.code)+' · '+live.filter(p=>p.parent===c.code).length+' 套')).join('')
}
async function edit(n){
  const d=n?depth(n.code):level
  const parent=n?.parent||prefix
  if(!n&&d>1&&!choices(d-1))return notify('请先新增'+levels[d-2])
  const upper=n?'<p>'+esc(pathText(n.parent))+'</p><code>'+n.code+'</code>':d>1?'<label>上级目录<select required id="parent">'+choices(d-1,parent)+'</select></label>':''
  if(!n&&d===4){
    modal('新增科目',upper+nameField()+'<label>匹配题库<select id="source"></select></label><small>输入课程名、编码或试卷名可匹配已有课程。关联后共同使用这门课程，包含以后新增的试卷。</small>',
      ()=>api('create',{parent:$('#parent').value,name:$('#name').value.trim(),source:$('#source').value}))
    $('#parent').onchange=courseMatches
    $('#name').oninput=courseMatches
    $('#source').onchange=()=>{if($('#source').value)$('#name').value=byCode.get($('#source').value).name}
    courseMatches()
    return
  }
  if(d<5)return modal((n?'编辑':'新增')+levels[d-1],upper+(d===3&&!n?termFields():nameField(n))+'<small>'+(n?'修改显示名称，编码保持不变。':'保存后自动分配编码。')+'</small>',
    ()=>n?api('rename',{code:n.code,name:$('#name').value.trim()}):api('create',{parent:$('#parent')?.value||'',name:$('#name')?.value.trim()||'',term:d===3?termValue():''}))
  const bank=n?(await api('read',{code:n.code})).bank:{questions:[blank(1)],sectionType:'assessment'}
  const qs=bank.questions
  let pos=0,uploading=()=>false
  const imageScope=()=>({parent:n?n.parent:$('#parent').value,code:n?.code||''})
  modal(n?'编辑套卷':'新增套卷',upper+nameField(n)+'<div class="grid"><label>类型<select id="kind">'+Object.entries({assessment:'试卷',chapter:'章节',other:'其他'}).map(([v,t])=>option(v,t,bank.sectionType===v)).join('')+'</select></label><label>说明<input id="desc" value="'+esc(bank.desc)+'"></label></div><div class="question"></div>',
    async()=>{if(uploading())throw Error('请等待图片上传完成');collect();await api('save',{imageSupport:1,code:n?.code,parent:n?n.parent:$('#parent').value,version:bank.version,data:{title:$('#name').value.trim(),desc:$('#desc').value,access:'public',sectionType:$('#kind').value,questions:qs}})},'保存套卷',true)
  function collect(){
    const q=qs[pos],prior=q.type,free=['short','fill'].includes($('#type').value)
    q.stem=$('#stem').value.trim();q.analysis=$('#analysis').value;q.type=$('#type').value
    const text=$('#options').value.trim()
    if(free)q.options=[]
    else if(q.type==='judge'){if(prior!=='judge')q.options=['正确','错误']}
    else if(optionSource(q.options).trim()!==text)q.options=(/^- A\./.test(text)?
      text.split(/^- [A-Z]\.[ \t]*/m).slice(1):text.split('\n')).map(s=>s.trim())
    q.answer=free?[]:$('#answer').value.toUpperCase().replace(/[\s,，、]/g,'').split('')
    if(free)q.reference=$('#answer').value
    else delete q.reference
  }
  function optionSource(values){
    return values.some(v=>v.includes('\n')||/^- A\./.test(v))?
      values.map((v,i)=>'- '+String.fromCharCode(65+i)+'. '+v).join('\n'):values.join('\n')
  }
  function draw(){
    const q=qs[pos]
    $('.question').innerHTML='<div class="bar"><div class="inline"><select id="jump">'+qs.map((v,i)=>option(i,'第 '+(i+1)+' 题',i===pos)).join('')+'</select>共 '+qs.length+' 题</div><div class="inline"><button type="button" id="newQ">＋ 加题</button><button type="button" class="danger" id="delQ">移除本题</button></div></div>'+
    '<label>题型<select id="type">'+Object.entries({single:'单选题',multiple:'多选题',judge:'判断题',fill:'填空题',short:'简答题'}).map(([v,t])=>option(v,t,q.type===v)).join('')+'</select></label><label>题干<textarea rows="3" id="stem">'+esc(q.stem)+'</textarea></label>'+
    '<div class="pictures"></div><label id="opts">选项（每行一项，多行内容用 - A. 和 - B. 等开头）<textarea id="options" rows="5">'+esc(optionSource(q.options))+'</textarea></label><label><span id="hint"></span><textarea id="answer">'+esc(q.reference??q.answer.join(','))+'</textarea></label><label>解析（Markdown）<textarea id="analysis" rows="6" placeholder="支持 $x^2$、表格、**加粗**、==高亮==、&lt;font color=red&gt;重点&lt;/font&gt;">'+esc(q.analysis)+'</textarea></label><small>题干、选项、参考答案和解析均支持 Markdown。</small>'
    $('#type').onchange=()=>{
      const t=$('#type').value
      $('#opts').hidden=!['single','multiple'].includes(t)
      $('#hint').textContent=t==='judge'?'答案（A 正确，B 错误）':$('#opts').hidden?'参考答案':'答案字母（多选用逗号分隔）'
    }
    $('#type').onchange()
    uploading=pictureEditor($('.pictures'),$('#stem'),q,{
      report:notify,changed:()=>{},
      upload:file=>{
        const form=new FormData()
        for(const [k,v] of Object.entries(imageScope()))form.append(k,v)
        form.append('file',file,'image')
        return api('image/upload',form)
      },
      source:async a=>{
        const blob=await api('image/read',{...imageScope(),imageId:a.id})
        return new Promise((resolve,reject)=>{
          const reader=new FileReader()
          reader.onload=()=>resolve(reader.result)
          reader.onerror=reject
          reader.readAsDataURL(blob)
        })
      }
    })
    $('#jump').onchange=e=>{if(uploading()){e.target.value=pos;return}collect();pos=Number(e.target.value);draw()}
    $('#newQ').onclick=()=>{if(uploading())return;collect();qs.push(blank(Date.now()));pos=qs.length-1;draw()}
    $('#delQ').disabled=qs.length===1
    $('#delQ').onclick=()=>{if(uploading())return;qs.splice(pos,1);pos=Math.min(pos,qs.length-1);draw()}
  }
  draw()
}
function blank(id){return {id:'q'+id,type:'single',options:[],answer:[],analysis:'',stem:''}}
function importer(){
  if(!choices(2)){
    main.innerHTML='<div class="card empty">请先创建学校和专业。<div class="end">'+btn('setup','前往目录','primary')+'</div></div>'
    $('#setup').onclick=()=>go('list',choices(1)?2:1);return
  }
  const major=prefix.split('-').slice(0,2).join('-')
  main.innerHTML='<div class="card pad"><div class="grid"><label>学校 / 专业<select id="major">'+choices(2,major)+'</select></label>'+
    '<label>科目覆盖（可选）<input id="override" placeholder="默认按目录名或文档标题识别"></label></div>'+
    '<p>优先从路径与正文识别学期，无法识别时使用下方默认值。软考归入不分学期。</p>'+termFields()+
    '<label class="inline"><input id="cert" type="checkbox" checked>软考独立归入「公共考试 / 软考」，自动创建目录</label><div class="drop"><h2>拖入 Markdown 或含题图的 ZIP</h2><p>可多选 .md，或选择一个含 Markdown 和相对路径题图的 ZIP（最大 45 MiB）。</p>'+
    '<div class="inline">'+btn('files','选择文件','primary')+btn('dir','选择文件夹')+btn('scan','扫描本机 00_题库')+'</div><input hidden id="pick" type="file" multiple accept=".md,.zip"><input hidden id="folder" type="file" multiple webkitdirectory></div>'+
    '<div class="bar"><small id="fileInfo">每批最多 1,000 个文件，合计 64 MB</small>'+btn('preview','重新识别')+'</div></div><div id="report"></div>'
  let files=[],payload,report,seq=0
  const panel=$('#report')
  $('#files').onclick=()=>$('#pick').click()
  $('#dir').onclick=()=>$('#folder').click()
  for(const field of ['#pick','#folder'])$(field).onchange=e=>load([...e.target.files])
  $('#scan').onclick=async()=>{
    const token=++seq
    const result=await api('scan')
    if(token!==seq||!panel.isConnected)return
    files=result.files
    $('#fileInfo').textContent='本机扫描到 '+files.length+' 个题库文件'
    preview()
  }
  const box=$('.drop')
  box.ondragover=e=>{e.preventDefault();box.classList.add('drag')}
  box.ondragleave=()=>box.classList.remove('drag')
  box.ondrop=e=>{e.preventDefault();box.classList.remove('drag');load([...e.dataTransfer.files])}
  async function load(list){
    const token=++seq
    panel.innerHTML='';files=[]
    if(list.length===1&&/\.zip$/i.test(list[0].name)){
      if(list[0].size>45*1024*1024)return notify('ZIP 不能超过 45 MiB')
      const reader=new FileReader()
      reader.onload=()=>{
        if(token!==seq||!panel.isConnected)return
        files=[{bundle:reader.result.split(',')[1]}]
        $('#fileInfo').textContent=list[0].name+' · 含图题库'
        preview()
      }
      reader.onerror=()=>notify('无法读取 ZIP')
      reader.readAsDataURL(list[0])
      return
    }
    list=list.filter(f=>/\.md$/i.test(f.name)&&f.name!=='索引.md')
    if(!list.length||list.length>1000||list.reduce((a,b)=>a+b.size,0)>67108864)return notify('请选择 1–1000 个 Markdown 文件，总计不超过 64 MB')
    $('#fileInfo').textContent='已选 '+list.length+' 个 Markdown 文件'
    const loaded=await Promise.all(list.map(async f=>({path:f.webkitRelativePath||f.name,text:await f.text()})))
    if(token!==seq||!panel.isConnected)return
    files=loaded;preview()
  }
  for(const el of $$('#major,#override,#season,#cert'))el.oninput=()=>{seq++;panel.innerHTML='';if(files.length)panel.textContent='归属已更改，请点击重新识别。'}
  $('#preview').onclick=preview
  async function preview(){
    if(!files.length)return notify('请先选择文件')
    const token=++seq
    panel.textContent='正在识别题型与目录…'
    payload={separateCert:$('#cert').checked,major:$('#major').value,term:termValue(),subject:$('#override').value.trim(),files}
    if(files[0].bundle){payload.bundle=files[0].bundle;delete payload.files}
    let result
    try{result=await api('preview',payload)}catch(err){panel.textContent=err.message;return}
    if(token!==seq||!panel.isConnected)return
    report=result.rows
    const errors=report.filter(r=>r.error).length
    panel.innerHTML='<div class="card"><div class="bar"><div><h2>导入预览 · '+report.length+' 项</h2><p>'+errors+' 项待修正，重复卷自动跳过。同名更新需手动勾选。</p></div>'+
      '<div class="inline">'+btn('badOnly','仅看异常')+btn('apply','确认导入','primary')+'</div></div>'+
      '<div class="scroll"><table class="report"><thead><tr><th><input id="toggle" type="checkbox" checked aria-label="全选新增"></th><th>科目 / 套卷</th><th>预计编码 / 校验信息</th><th>题数</th><th>状态</th></tr></thead><tbody>'+
      report.map((r,i)=>'<tr><td><input type="checkbox" value="'+i+'" '+(r.error||r.status==='相同'?'disabled':r.status==='新增'?'checked':'')+'></td><td>'+esc(r.course)+' · '+esc(r.title)+'<small>'+esc(r.path)+'</small></td><td><code>'+esc(r.code)+'</code><small class="bad">'+esc(r.error||r.note)+'</small></td><td>'+esc(r.count)+'</td><td><span class="pill '+(r.error||r.status==='更新'?'warn':r.status==='相同'?'badge':'')+'">'+esc(r.error?'待修正':r.status)+'</span></td></tr>').join('')+'</tbody></table></div></div>'
    const selected=()=>$$('.report tbody input:checked').map(x=>+x.value)
    function update(){
      const ids=selected()
      $('#apply').disabled=!ids.length
      $('#apply').textContent='导入 '+ids.length+' 套 · '+ids.reduce((s,i)=>s+report[i].count,0)+' 题'
    }
    $('#toggle').onchange=e=>{$$('.report tbody input:not(:disabled)').forEach(x=>{if(report[x.value].status==='新增')x.checked=e.target.checked});update()}
    $('.report tbody').onchange=update;update()
    let only=false
    $('#badOnly').onclick=()=>{only=!only;$$('.report tbody tr').forEach((tr,i)=>tr.hidden=only&&!report[i].error);$('#badOnly').textContent=only?'查看全部':'仅看异常'}
    $('#apply').onclick=()=>{
      const ids=selected(),versions={}
      ids.forEach(i=>{if(report[i].status==='更新')versions[i]=report[i].version})
      modal('确认导入','<p>'+esc(pathText(payload.major))+'</p><p>'+(payload.separateCert&&ids.some(i=>report[i].cert)?'软考将单独归入公共考试。':'')+'共 '+ids.length+' 套，含 '+Object.keys(versions).length+' 套同名更新。按最终选择自动编号，已有共享卷同步更新。</p><p>请确认这些内容可公开使用。此步骤仅写入本地。</p>',async()=>{
        await api('import',{...payload,selected:ids,versions})
        view='list';level=5;prefix='';page=0;search=''
      },'确认导入')
    }
  }
}
function remote(count,questions){
  main.innerHTML='<section class="card pad"><h2>公开发布包</h2><p>'+count+' 套 · '+questions.toLocaleString()+' 道题</p><p>包含所有有效套卷、目录与旧版公开只读服务，不含账号、权限、历史版本和管理员配置。公开部署后，任何人都可以读取这些题目。请勿用于受权限控制的题库。</p><div class="end">'+btn('export','下载公开发布包')+'</div></section>'+
    '<section class="card pad"><h2>SSH 远端上传</h2><p>'+esc(target||'未配置服务器')+'</p><p>在服务器设置中填写 SSH 地址和已存在的上传目录。使用本机密钥或 SSH 代理，首次使用前核实主机指纹。</p><p>每次上传生成独立的 ZIP 文件，不会自动替换正在运行的服务。</p><div id="result"></div><div class="end">'+btn('config','服务器设置')+btn('send','上传至服务器','primary')+'</div></section>'
  $('#config').onclick=()=>modal('服务器设置',
    '<label>SSH 地址<input required id="host" placeholder="deploy@server.example" value="'+esc(config.host)+'"></label>'+
    '<label>端口<input type="number" required min="1" max="65535" id="port" value="'+esc(config.port||22)+'"></label>'+
    '<label>服务器目录<input required id="directory" placeholder="/srv/tianan/incoming" value="'+esc(config.directory)+'"></label>'+
    '<small>使用本机 SSH 密钥。自定义密钥路径可在 remote.local.json 中指定 identity。设置仅保存在本机。</small>',
    ()=>api('configure',{host:$('#host').value.trim(),port:$('#port').value,directory:$('#directory').value.trim()}))
  $('#export').disabled=!count
  $('#send').disabled=!target||!count
  $('#export').onclick=async()=>{
    const a=document.createElement('a')
    a.href=URL.createObjectURL(await api('export'));a.download='tianan-'+Date.now()+'.zip';a.click()
    setTimeout(()=>URL.revokeObjectURL(a.href),30000)
  }
  $('#send').onclick=async()=>{
    if(!confirm('公开包不校验账号或题库权限。确认上传全部 '+count+' 套有效试卷至 '+target+'？'))return
    const b=$('#send'),result=$('#result')
    b.disabled=true;result.textContent='上传中…'
    try{const r=await api('upload',config);result.innerHTML='<p>上传成功 · '+esc(r.destination)+'</p><code>SHA-256 '+r.sha256+'</code>'}
    catch(e){result.textContent=e.message}finally{b.disabled=false}
  }
}
lock()
