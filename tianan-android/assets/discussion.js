'use strict'
// One discussion belongs to one mounted question. A stale response after a
// swipe, logout or mode change must never update another question's editor.
function mountDiscussion(node,scope){
  const auth=token,admin=managesBanks(user.role),drafts=new Map()
  let threads=[],pageNumber=0,more=false,working=false,error='',target=null,preview=false,deleting=0
  const active=()=>node.isConnected&&token===auth
  const call=(path,extra)=>post('banks/'+path,auth,JSON.stringify({...scope,...extra}))
  const field=()=>target?.id||0
  const age=created=>{
    if(!created)return ''
    const minutes=Math.floor((Date.now()/1000-created)/60)
    if(minutes<1)return '刚刚'
    if(minutes<60)return minutes+'分钟前'
    if(minutes<1440)return Math.floor(minutes/60)+'小时前'
    return new Date(created*1000).toLocaleDateString()
  }
  function element(parent,tag,cls,text=''){
    const child=document.createElement(tag)
    child.className=cls;child.textContent=text;parent.append(child)
    return child
  }
  function button(parent,label,fn,cls=''){
    const el=element(parent,'button',cls,label)
    el.disabled=working
    el.onclick=()=>{if(active()&&!working)fn()}
    return el
  }
  function toggleTarget(row){
    target=row;preview=false;deleting=0
    draw()
    if(row){
      const input=node.querySelector('#reply')
      input.focus({preventScroll:true})
      input.scrollIntoView({block:'nearest',behavior:quietMotion()?'instant':'smooth'})
    }
  }
  async function roots(number=0){
    const result=await call('threads',{page:number})
    if(!active())return
    if(number>0&&!result.items.length)return roots()
    threads=result.items.map(root=>({root,replies:[],expanded:false,more:false}))
    pageNumber=number;more=result.more
    target=null;deleting=0;preview=false
  }
  async function replies(thread,append=false){
    const before=append&&thread.replies.length?thread.replies[thread.replies.length-1].id:0
    const result=await call('replies',{comment:thread.root.id,before})
    if(!active())return
    thread.replies=before?thread.replies.concat(result.items):result.items
    thread.more=result.more
    thread.expanded=!!thread.replies.length
    if(!result.more)thread.root.replyCount=thread.replies.length
  }
  async function load(action){
    if(!active()||working)return
    working=true;error=''
    node.setAttribute('aria-busy','true')
    node.querySelectorAll('button,textarea').forEach(el=>el.disabled=true)
    try{await action()}catch(e){
      if(!active())return
      if(expired(e)){clearSession();login();toast('登录已过期，请重新登录');return}
      error=e instanceof ApiError?e.message:'未能加载评论，请稍后重试'
      if(target)toast(error)
    }finally{
      working=false
      if(active()){node.removeAttribute('aria-busy');draw()}
    }
  }
  function composer(parent,thread){
    const wrap=element(parent,'div','composer')
    const id=field()
    if(target){
      const quote=element(wrap,'div','commentQuote reviewMath',target.content)
      quote.id='replyQuote'
      renderReviewMath(quote)
    }
    const input=element(wrap,'textarea','')
    input.id='reply';input.maxLength=500;input.value=drafts.get(id)||''
    input.placeholder=target?'回复 @'+target.author:'分享解题思路或提问…'
    input.setAttribute('aria-label',input.placeholder)
    const info=element(wrap,'div','commentActions')
    const count=element(info,'small','')
    const toggle=button(info,'预览',()=>{preview=!preview;change()})
    toggle.id='previewToggle'
    const output=element(wrap,'div','reviewMath draftPreview')
    output.id='draftPreview';toggle.setAttribute('aria-controls',output.id)
    const actions=element(wrap,'div','commentActions')
    if(target)button(actions,'取消回复',()=>toggleTarget(null),'danger')
    else button(actions,error?'重试':'刷新',()=>load(()=>roots(pageNumber)))
    const send=button(actions,target?'发布回复':'发布评论',()=>load(async()=>{
      const content=input.value.trim()
      if(!content)return
      await call(target?'reply':'publish',target?{content,comment:id}:{content})
      if(!active())return
      drafts.delete(id);preview=false
      if(target){
        target=null
        thread.root.replyCount=(thread.root.replyCount||0)+1
        toast('回复已发布')
        await replies(thread)
      }else{
        toast('评论已发布')
        await roots()
      }
    }),'primary')
    send.id='send'
    function change(){
      if(input.value)drafts.set(id,input.value)
      else drafts.delete(id)
      count.replaceChildren('Markdown · ')
      element(count,'span','',String(input.value.length)).id='draftLength'
      count.append('/500')
      const content=input.value.trim()
      toggle.disabled=send.disabled=!content||working
      if(!content)preview=false
      output.hidden=!preview
      toggle.setAttribute('aria-expanded',String(preview))
      toggle.textContent=preview?'收起预览':'预览'
      if(preview){output.textContent=content;renderReviewMath(output)}
    }
    input.oninput=change
    change()
  }
  function comment(parent,thread,row){
    const body=element(parent,'div','comment')
    body.dataset.comment=row.id
    const author=element(body,'b','',row.author)
    if(row.parentId&&row.parentId!==thread.root.id)author.append(' 回复 @'+(row.replyAuthor||''))
    if(!row.parentId&&row.isReply)element(body,'small','','原评论已删除')
    renderReviewMath(element(body,'div','commentBody reviewMath',row.content))
    const actions=element(body,'div','commentActions')
    if(deleting===row.id&&admin){
      button(actions,'取消',()=>{deleting=0;draw()})
      button(actions,'确认删除',()=>load(async()=>{
        await call('deletecomment',{comment:row.id})
        if(!active())return
        drafts.delete(row.id);target=null;deleting=0
        await roots(pageNumber)
        const updated=threads.find(t=>t.root.id===thread.root.id)
        if(active()&&row.parentId&&updated?.root.replyCount)await replies(updated)
      }),'danger')
    }else{
      element(actions,'small','',age(row.created))
      button(actions,(row.liked?'已赞 ':'点赞 ')+Number(row.likes),()=>load(async()=>{
        await call('like',{comment:row.id,enabled:!row.liked})
        row.likes+=row.liked?-1:1;row.liked=!row.liked
      }),row.liked?'liked':'')
      button(actions,'回复',()=>toggleTarget(row))
      if(admin)button(actions,'删除',()=>{deleting=row.id;draw()},'danger')
    }
    if(target===row)composer(body,thread)
  }
  function draw(){
    node.replaceChildren()
    const title=element(node,'div','heading')
    element(title,'h3','','题目评论')
    element(title,'small','','高赞优先')
    if(!target)composer(node)
    if(error)element(node,'p','warningText',error)
    else if(!threads.length&&!working)element(node,'small','','暂无评论，来分享第一条思路吧')
    for(const thread of threads){
      const container=element(node,'div','thread')
      comment(container,thread,thread.root)
      if(!thread.expanded&&!thread.root.replyCount)continue
      const group=element(container,'div','replies')
      if(thread.expanded){
        for(const row of thread.replies)comment(group,thread,row)
        if(thread.more)button(group,'查看更多回复',()=>load(()=>replies(thread,true)))
      }
      button(group,thread.expanded?'收起回复':'共'+thread.root.replyCount+'条回复，点击查看',()=>{
        if(!thread.expanded)return load(()=>replies(thread))
        thread.expanded=false
        if(thread.replies.includes(target))toggleTarget(null)
        else draw()
      })
    }
    if(pageNumber||more){
      const pages=element(node,'div','row')
      button(pages,'上一页',()=>load(()=>roots(pageNumber-1))).disabled=!pageNumber
      element(pages,'span','',String(pageNumber+1))
      button(pages,'下一页',()=>load(()=>roots(pageNumber+1))).disabled=!more
    }
  }
  element(node,'small','','正在加载评论…')
  load(()=>roots())
}
