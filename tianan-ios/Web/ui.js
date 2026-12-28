'use strict'
// Confirmations live outside #app so the pending action can lock the page.
const promptBox=document.getElementById('prompt')
let closePrompt,stopReview
function ask(title,note,accept,{danger=false,cancel='取消',count='',first=-1,icon='review'}={}){
  if(closePrompt)return Promise.resolve(false)
  clearTimeout(timer)
  toast('')
  const previous=document.activeElement
  $('promptTitle').textContent=title
  $('promptNote').textContent=note
  $('promptCount').textContent=count
  $('firstEmpty').hidden=first<0
  $('decline').textContent=cancel
  $('accept').textContent=accept
  $('accept').className=danger?'danger':'primary'
  promptBox.querySelector('.emblem').innerHTML=danger?'!':pic(icon)
  promptBox.classList.toggle('warning',danger)
  return new Promise(resolve=>{
    closePrompt=(yes=false,skip=false)=>{
      closePrompt=null
      promptBox.close()
      document.body.classList.remove('asking')
      if(previous?.isConnected)previous.focus({preventScroll:true})
      if(skip)jump(first)
      resolve(yes)
    }
    $('decline').onclick=()=>closePrompt()
    $('accept').onclick=()=>closePrompt(true)
    $('firstEmpty').onclick=()=>closePrompt(false,true)
    promptBox.oncancel=e=>{e.preventDefault();closePrompt()}
    promptBox.onclick=e=>{if(e.target===promptBox)closePrompt()}
    document.body.classList.add('asking')
    promptBox.showModal()
    $('decline').focus()
  })
}
function submissionPrompt(exiting,note){
  const answers=session.answers
  const remaining=answers.filter(a=>!answered(a)).length
  return ask(exiting?'退出本次练习？':'准备好交卷了吗？',note,exiting?'放弃练习':'确认交卷',{
    danger:exiting,cancel:'继续答题',count:'已答 '+(answers.length-remaining)+' 题，还有 '+remaining+' 题未答。',
    first:answers.findIndex(a=>!answered(a)),icon:'book'
  })
}

function loadingStatus(message='处理中…'){
  const box=$('loading')
  box.querySelector('span').textContent=message
  const cancel=box.querySelector('button')
  cancel.hidden=!stopReview
  cancel.onclick=()=>stopReview?.()
}
function animateIn(el,frames,duration){
  if(!pref.quiet&&!matchMedia('(prefers-reduced-motion:reduce)').matches&&el?.animate)
    el.animate(frames,{duration,easing:'cubic-bezier(.2,.7,.2,1)'})
}
function switcher(items,selected,cls=''){
  return '<div class="switcher '+cls+'" role="group">'+items.map(([label,fn],i)=>
    btn(label,fn,i===selected?'chosen':'')).join('')+'</div>'
}
// The thumb follows the pointer continuously. Only commit the nearest tab on release.
function attachTrack(track,previous){
  const buttons=Array.from(track.children),count=buttons.length
  const index=buttons.findIndex(b=>b.classList.contains('chosen'))
  const set=x=>{
    track.style.setProperty('--place',x*100+'%')
    buttons.forEach((b,i)=>b.classList.toggle('chosen',i===Math.round(x)))
  }
  buttons.forEach((b,i)=>b.setAttribute('aria-pressed',String(i===index)))
  track.style.setProperty('--count',count)
  set(previous??index)
  if(previous!=null&&previous!==index){void track.offsetWidth;set(index)}
  let start,place,dragging=false
  function follow(e){
    if(!start||e.pointerId!==start.id)return
    if(!dragging&&Math.abs(e.clientX-start.x)<4)return
    if(!dragging){
      track.setPointerCapture(e.pointerId)
      track.classList.add('dragging')
      dragging=true
    }
    const left=buttons[0].getBoundingClientRect().left
    const width=buttons[count-1].getBoundingClientRect().right-left
    place=Math.max(0,Math.min(count-1,(e.clientX-left)*count/width-.5))
    set(place)
  }
  track.onpointerdown=e=>{
    if(getComputedStyle(track).flexDirection==='column')return
    if(e.isPrimary&&e.button===0&&!busy)start={x:e.clientX,id:e.pointerId}
  }
  track.onpointermove=follow
  track.onpointercancel=track.onlostpointercapture=()=>{
    if(!start)return
    start=null;dragging=false;track.classList.remove('dragging');set(index)
  }
  track.onpointerup=e=>{
    if(!start||e.pointerId!==start.id)return
    start=null
    if(!dragging)return
    dragging=false;track.classList.remove('dragging')
    const chosen=Math.round(place)
    set(chosen)
    if(chosen!==index)run(actions[buttons[chosen].dataset.act])
  }
}
function quizProgress(){
  const s=session,n=s.answers.length
  const segmented=pref.instant&&!s.study||s.record
  const bar=segmented?s.answers.map((_,i)=>'<i class="'+stateAt(i)+'"></i>').join(''):
    '<i class="filled" style="flex:0 0 '+((s.index+1)*100/n)+'%"></i>'
  return '<div id="progress" tabindex="0" role="slider" aria-label="长按并拖动切换题目" aria-valuemin="1" aria-valuemax="'+n+'" aria-valuenow="'+(s.index+1)+'"><div>'+bar+'</div><output></output></div>'
}
function attachProgress(){
  const el=$('progress'),label=el.querySelector('output')
  let hold,start,target
  const move=e=>{
    const rect=el.getBoundingClientRect()
    const x=Math.max(0,Math.min(rect.width,e.clientX-rect.left))
    if(target==null)target=session.index
    else if(Math.abs(e.clientX-start.clientX)>=3||target!==session.index)
      target=progressIndex(x,rect.width,session.answers.length)
    label.textContent=(target+1)+' / '+session.answers.length
    label.style.left=Math.max(46,Math.min(rect.width-46,x))+'px'
  }
  const cancel=()=>{
    clearTimeout(hold);start=null;target=null;el.classList.remove('scrubbing')
  }
  el.onpointerdown=e=>{
    if(!e.isPrimary||e.button!==0||busy)return
    el.setPointerCapture(e.pointerId)
    start=e
    hold=setTimeout(()=>{move(e);el.classList.add('scrubbing')},350)
  }
  el.onpointermove=e=>{
    if(!start||start.pointerId!==e.pointerId)return
    if(target!=null)move(e)
    else if(Math.hypot(e.clientX-start.clientX,e.clientY-start.clientY)>10)cancel()
  }
  el.onpointerup=e=>{
    if(!start||start.pointerId!==e.pointerId)return
    if(target!=null)move(e)
    const dest=target
    cancel()
    if(dest!=null&&!busy)jump(dest)
  }
  el.onpointercancel=el.onlostpointercapture=cancel
  el.oncontextmenu=e=>e.preventDefault()
  el.onkeydown=e=>{
    if(busy||!['ArrowRight','ArrowLeft','Home','End'].includes(e.key))return
    e.preventDefault()
    jump(e.key==='Home'?0:e.key==='End'?session.answers.length-1:session.index+(e.key==='ArrowRight'?1:-1))
  }
}
function setCard(open){
  card=open
  const panel=app.querySelector('aside')
  panel.classList.toggle('collapsed',!open)
  $('shade').hidden=!open
  $('cardToggle').setAttribute('aria-expanded',String(open))
  if(open){
    panel.querySelector('.current')?.scrollIntoView({block:'nearest'})
    panel.querySelector('.current')?.focus({preventScroll:true})
  }else $('cardToggle').focus({preventScroll:true})
}
document.addEventListener('keydown',e=>{
  if(e.key==='Escape'&&!closePrompt&&card&&current===quiz){e.preventDefault();setCard(false)}
})
window.addEventListener('scroll',()=>{
  app.querySelector('header')?.classList.toggle('raised',scrollY>12)
},{passive:true})
