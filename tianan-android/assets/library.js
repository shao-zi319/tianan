'use strict'
// The local index contains only metadata. Never merge it into the remote menu cache.
let remoteDirectory
function personalId(id){return typeof id==='string'&&id.startsWith('personal-')}
function setDirectory(remote=remoteDirectory){
  remoteDirectory=remote
  dir=withPersonalPapers(remote,user?.id?get('papers'):[])
}
function updatePapers(next){
  if(!put('papers',next))throw new ReviewError('目录未更新，请检查可用空间。')
  setDirectory()
  directoryPosition=null
  subject=null
  kind=search=activeMajor=''
}
function readPersonal(item){
  const bank=get('paper_'+item.id,null)
  requirePaper(validBank(bank,item)&&bank.markdown,'本地试卷不完整，请重新导入。')
  return bank
}
function storePaper(raw,existing){
  requirePaper(user?.id,'请先登录')
  let doc=personalDocument(raw)
  const items=get('papers')
  const same=items.find(b=>b.id!==existing?.id&&b.title===doc.draft.title)
  if(same){
    requirePaper(!existing,'本地已有同名试卷，请换一个名称。')
    requirePaper(readPersonal(same).markdown!==doc.markdown,'本地已有同名且内容相同的试卷。')
    const base=doc.draft.title.slice(0,148),names=new Set(items.map(b=>b.title))
    let n=2
    while(names.has(base+'（'+n+'）'))n++
    doc=personalDocument('# '+base+'（'+n+'）'+doc.markdown.slice(doc.markdown.indexOf('\n')))
  }
  const count=doc.draft.questions.length
  const id=existing?.id||'personal-'+Date.now()+'-'+crypto.randomUUID()+'-'+count
  const item=personalSummary(id,doc.draft.title,count)
  const key='paper_'+id
  const before=Native.loadStudy(personal(key))
  requirePaper(put(key,{id,version:item.version,title:item.title,markdown:doc.markdown,questions:doc.draft.questions}),'试卷未保存，请检查本机存储空间。')
  try{updatePapers([item,...items.filter(b=>b.id!==id)])}
  catch(e){Native.saveStudy(personal(key),before);throw e}
  if(existing){
    for(const key of ['marks','history']){
      put(key,get(key).map(x=>{
        if(x.origins)x.origins.forEach(o=>{if(o.bank===id)o.title=item.title})
        return x.bank===id||x.bankId===id?{...x,title:item.title}:x
      }))
    }
  }
  return item
}
function removePaper(item){
  const id=item.id
  requirePaper(personalId(id),'本地试卷编号无效。')
  const changes=['marks','history','lastScores'].map(key=>[key,get(key).filter(x=>
    x.bank!==id&&x.bankId!==id&&!x.origins?.some(o=>o.bank===id))])
  if(get('last','')===id)changes.push(['last',''])
  for(const [key,value] of changes)requirePaper(put(key,value),'删除遇到存储错误，请重试。')
  updatePapers(get('papers').filter(b=>b.id!==id))
  for(const [key,data] of recentReviews)if(data.bankId===id||data.origins?.some(o=>o.bank===id))recentReviews.delete(key)
  requirePaper(Native.saveStudy(personal('paper_'+id),''),'目录已移除，但未能清理本机缓存。')
}
function paperUpload(draft={files:[],notes:'',query:''}){
  if(!user?.id)return login()
  reset()
  const {files}=draft
  const config=JSON.parse(Native.read(aiKey())||'null')
  const items=get('papers')
  const resume=()=>paperUpload(draft)
  function added(item){
    paperUpload()
    toast('已添加「'+item.title+'」 · '+item.count+' 题，请核对答案')
  }
  async function offline(file){
    requirePaper(file?.name.toLowerCase().endsWith('.md')&&file.size<=MiB,'请选择不超过 1 MiB 的 Markdown 文件。')
    added(storePaper(decodeMaterial(await file.arrayBuffer())))
  }
  async function generate(){
    requirePaper(config,'请先配置 AI。')
    validate(config)
    requirePaper(reviewEndpoint(config.endpoint)===config.endpoint,'请核对接口地址。')
    let cancelled=false,parts
    stopReview=()=>{cancelled=true}
    loadingStatus('正在整理材料…')
    try{parts=await materials(files,draft.notes,()=>!cancelled)}
    catch(e){throw e instanceof ReviewError?e:new ReviewError('附件无法读取，建议改用 PDF、照片或 UTF-8 文本。')}
    finally{stopReview=null}
    const next=JSON.parse(Native.read(aiKey())||'null')
    requirePaper(!cancelled,'已取消，未添加试卷。')
    requirePaper(next?.model===config.model&&next.endpoint===config.endpoint,'请核对 AI 配置后再上传。')
    const raw=await request(config.endpoint,next.key,paperBody(config.model,parts),true,0,false,true)
    requirePaper(next.key.length<8||!raw.includes(next.key),'模型回复包含敏感内容，未保存。请更换密钥。')
    requirePaper(!raw.trim().startsWith('无法制卷'),'材料不完整或题目无法识别，请补充清晰的试卷和答案。')
    added(storePaper(raw))
  }
  function addFiles(input){
    const selection=Array.from(input.files)
    input.value=''
    if(files.length+selection.length>8)return toast('每次最多选择 8 份材料。')
    files.push(...selection)
    renderFiles()
  }
  function renderFiles(){
    const list=$('materialList')
    list.replaceChildren()
    files.forEach((file,i)=>{
      const row=document.createElement('div'),label=document.createElement('span'),remove=document.createElement('button')
      row.className='row'
      label.textContent=(i+1)+'　'+file.name
      remove.textContent='移除'
      remove.className='fixed wrong'
      remove.onclick=()=>{files.splice(i,1);renderFiles()}
      row.append(label,remove)
      list.append(row)
    })
    $('generate').disabled=!config||(!files.length&&!draft.notes.trim())
    for(const b of app.querySelectorAll('.pickFile'))b.disabled=files.length>=8
  }
  page(paperUpload,head('题库上传',settings,btn('导入标准 MD',()=>$('standardMD').click(),'chosen'))+
    '<input type="file" id="standardMD" accept=".md,text/markdown,text/plain" hidden>'+
    '<div class="uploadGrid"><section class="card"><h3>AI 整理试卷</h3>'+
    '<small>每次一套，按页序选择试卷和答案。最多 8 份，照片压缩后与文档合计不超过 8 MiB，文本合计不超过 128 KiB。</small>'+
    row(btn('选择照片',()=>$('photos').click(),'chosen pickFile'),btn('选择文档',()=>$('documents').click(),'chosen pickFile'))+
    '<input hidden id="photos" type="file" multiple accept="image/*"><input hidden id="documents" type="file" multiple accept=".txt,.md,.csv,.json,.pdf,.docx">'+
    '<small>TXT、MD、JSON、CSV 和纯文字 DOCX 发送正文。照片需图片模型，PDF 需接口支持文件输入。</small><div id="materialList"></div>'+
    '<textarea id="notes" maxlength="131072" placeholder="也可以直接粘贴试卷、答案或笔记">'+esc(draft.notes)+'</textarea>'+
    row('<div><strong>'+esc(config?.model||'请先配置 AI 接口')+'</strong><small>'+esc(config?.endpoint)+'</small></div>',btn('配置 AI',()=>aiConfig(resume),'chosen fixed'))+
    '<small>点击上传后，所选材料和文字会发送给上述服务，可能产生费用。请先遮盖姓名、学号等隐私。通过格式检查后自动加入本地题库。</small>'+
    btn('上传并生成题库',generate,'wide primary').replace('<button','<button id="generate"')+'</section>'+
    '<section><h3>本地题库 · '+items.length+' 套</h3><small>仅当前账号和专业可见，不同步到学校。已有标准 Markdown 可点右上角直接导入，无需联网。</small>'+
    '<input type="search" id="localSearch" placeholder="搜索本地试卷" value="'+esc(draft.query)+'"><div id="localList"></div></section></div>')
  $('notes').oninput=e=>{draft.notes=e.target.value;renderFiles()}
  $('photos').onchange=$('documents').onchange=e=>addFiles(e.target)
  $('standardMD').onchange=e=>{
    const file=e.target.files[0];e.target.value=''
    if(file)run(()=>offline(file))
  }
  renderFiles()
  const base=actions.length
  function list(selected='',action=''){
    actions.length=base
    const query=draft.query.trim().toLowerCase()
    $('localList').innerHTML=items.filter(item=>item.title.toLowerCase().includes(query)).map(item=>{
      const editing=item.id===selected
      const rename=action==='rename'
      const apply=()=>{
        if(rename){
          const title=$('paperRename').value.trim()
          requirePaper(title&&!/[\r\n]/.test(title),'请填写单行试卷名称。')
          const raw=readPersonal(item).markdown
          storePaper('# '+title+raw.slice(raw.indexOf('\n')),item)
          draft.query=''
        }else removePaper(item)
        resume()
        toast(rename?'已重命名':'已删除')
      }
      return '<div class="card">'+row('<div><strong>'+esc(item.title)+'</strong><small>'+item.count+' 题 · Markdown</small></div>',
        btn('练习',()=>start(item,'',null,resume),'chosen fixed'))+
        (editing?(rename?field('paperRename','试卷名称',item.title):'<p class="warningText">将同时移除这套试卷的错题、收藏和成绩。删除后无法恢复。</p>')+
          row(btn('取消',()=>list()),btn(rename?'保存名称':'确认删除',apply,rename?'chosen':'wrong')):
          row(btn('重命名',()=>list(item.id,'rename'),'chosen'),btn('导出',()=>Native.exportPaper(item.title,readPersonal(item).markdown),'chosen'),
            btn('删除',()=>list(item.id,'delete'),'wrong')))+'</div>'
    }).join('')||'<p class="muted">'+(query?'暂无匹配的试卷':'还没有本地试卷')+'</p>'
  }
  $('localSearch').oninput=e=>{draft.query=e.target.value;list()}
  list()
}
