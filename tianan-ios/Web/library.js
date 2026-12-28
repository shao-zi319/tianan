'use strict'
function localItems(){return get('personal-index')}
function isPrivatePaper(id){return id?.startsWith('personal-')}
function savePersonal(raw){
  const {markdown,draft}=personalDocument(raw)
  const id='personal-'+crypto.getRandomValues(new Uint32Array(4)).join('-')
  const item=personalSummary(id,draft.title,draft.questions.length)
  if(!put('paper_'+id,{...item,markdown,questions:draft.questions}))return
  if(!put('personal-index',[item,...localItems()])){
    Native.saveStudy(personal('paper_'+id),'')
    return
  }
  personalLibrary()
  toast('已保存 '+item.count+' 题，请核对题目和答案')
}
function personalLibrary(from=banks){
  reset()
  const items=localItems()
  page(personalLibrary,head('本地题库',from,btn('题库上传',()=>paperUpload(()=>personalLibrary(from)),'chosen'))+
    '<section class="hero"><small>我的上传 · 仅保存在此设备</small><h1>'+items.length+' 套试卷</h1>不发布到学校，不同步练习动态。</section>'+
    '<input type="search" id="localSearch" placeholder="搜索本地试卷"><div id="localList"></div>')
  const base=actions.length
  const reopen=()=>personalLibrary(from)
  function list(){
    actions.length=base
    const scores=paperScores()
    $('localList').innerHTML=items.filter(item=>item.title.includes($('localSearch').value.trim())).map(item=>
      '<section class="card"><h3>'+esc(item.title)+'</h3><small>'+item.count+' 题　'+esc(previousScore(scores,item)||'')+'</small>'+
      row(btn('刷题',()=>start(item,'',null,reopen,false),'primary'),btn('背题',()=>start(item,'',null,reopen,true)),btn('管理',()=>managePaper(item,reopen)))+'</section>'
    ).join('')||'<p class="muted">暂无匹配试卷，可从“题库上传”导入。</p>'
  }
  $('localSearch').oninput=list
  list()
}
function managePaper(item,from){
  reset()
  const bank=get('paper_'+item.id,null)
  function rename(){
    const title=$('localTitle').value.trim()
    requirePaper(title&&!/[\r\n]/.test(title)&&title.length<=160,'请填写 1–160 字的单行名称。')
    const markdown=bank.markdown.replace(/^#[^\n]*/,()=>'# '+title)
    personalDocument(markdown)
    if(!put('paper_'+item.id,{...bank,title,markdown}))return
    if(!put('personal-index',localItems().map(b=>b.id===item.id?{...b,title}:b))){
      put('paper_'+item.id,bank);return
    }
    for(const key of ['marks','history']){
      put(key,get(key).map(x=>x.bank===item.id||x.bankId===item.id?{...x,title}:x))
    }
    from()
  }
  async function remove(){
    if(!await ask('删除这套试卷？','将移除本机试卷及关联的成绩、错题和收藏。请先导出重要内容。','确认删除',{danger:true}))return
    for(const key of ['marks','history','lastScores']){
      if(!put(key,get(key).filter(x=>x.bank!==item.id&&x.bankId!==item.id&&!x.origins?.some(o=>o.bank===item.id))))return
    }
    if(get('last','')===item.id&&!put('last',''))return
    if(!Native.saveStudy(personal('paper_'+item.id),''))return toast('删除失败，请重试')
    if(put('personal-index',localItems().filter(b=>b.id!==item.id)))from()
  }
  page(managePaper,head('管理试卷',from)+field('localTitle','试卷名称',item.title)+
    row(btn('保存名称',rename,'primary',!bank),btn('导出 Markdown',()=>Native.exportPaper(bank.markdown),'',!bank))+
    '<h3>标准 Markdown</h3><textarea readonly rows="12">'+esc(bank?.markdown)+'</textarea>'+btn('删除试卷',remove,'wide wrong'))
}
function paperUpload(from){
  reset()
  const config=JSON.parse(Native.read(aiKey())||'null')
  const files=[]
  function refreshFiles(){
    $('materialList').replaceChildren()
    files.forEach((file,i)=>{
      const button=document.createElement('button')
      button.textContent=(i+1)+' · '+file.name+'　×'
      button.onclick=()=>{files.splice(i,1);refreshFiles()}
      $('materialList').append(button)
    })
  }
  async function offline(){
    const f=$('standard').files[0]
    requirePaper(!f||f.size<=MiB,'标准 MD 不能超过 1 MiB。')
    savePersonal(f?decodeMaterial(await f.arrayBuffer()):$('pasted').value)
  }
  async function generate(){
    requirePaper(config,'请先配置 AI。')
    validate(config)
    requirePaper(reviewEndpoint(config.endpoint)===config.endpoint,'请核对接口地址。')
    const pasted=$('pasted').value
    requirePaper(files.length||pasted.trim(),'请先添加资料。')
    if(!await ask('发送给所选模型？',config.endpoint+' · '+config.model+'。将发送粘贴文字与 '+files.length+' 个附件的内容，可能收费。请先遮盖个人信息。','确认发送'))return
    let parts
    try{parts=await materials(files,pasted)}
    catch(e){throw e instanceof ReviewError?e:new ReviewError('无法读取附件，请改用照片、纯文本或 PDF。')}
    const raw=await request(config.endpoint,config.key,paperBody(config.model,parts),true,0,false,true)
    requirePaper(config.key.length<8||!raw.includes(config.key),'回复含敏感内容，已放弃入库。')
    savePersonal(raw)
  }
  page(paperUpload,head('题库上传',from,btn('配置 AI',()=>aiConfig(()=>paperUpload(from))))+
    '<section class="card"><h3>整理一套试卷</h3><small>先粘贴文字，再按顺序添加照片、PDF、DOCX 或 UTF-8 文本。点文件名移除。最多 8 个附件，照片与 PDF 共 8 MiB，文字共 128 KiB。</small>'+
    '<textarea id="pasted" rows="6" placeholder="粘贴试题、答案或标准 Markdown"></textarea>'+
    '<input id="materials" type="file" multiple accept="image/*,.pdf,.docx,.txt,.md,.json,.csv"><div id="materialList"></div>'+
    '<small>'+(config?esc(config.endpoint)+' · '+esc(config.model):'请先配置 AI。图片和 PDF 需要模型支持相应输入。')+'</small>'+
    btn('上传并生成题库',generate,'wide primary')+'</section>'+
    '<section class="card"><h3>离线导入</h3><small>选择一份标准 MD，未选文件时使用上方粘贴的文字。不会调用 AI。</small>'+
    '<input type="file" id="standard" accept=".md,text/markdown">'+btn('导入标准 MD',offline,'wide chosen')+'</section>')
  $('materials').onchange=e=>{
    const added=Array.from(e.target.files)
    if(files.length+added.length>8)toast('每次最多 8 个附件')
    else files.push(...added)
    e.target.value=''
    refreshFiles()
  }
}
