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
  $('accept').disabled=false
  $('accept').textContent=accept
  $('accept').className=danger?'danger':'primary'
  promptBox.querySelector('.emblem').innerHTML=danger?'!':pic(icon)
  promptBox.classList.toggle('warning',danger)
  return new Promise(resolve=>{
    closePrompt=(yes=false,skip=false)=>{
      closePrompt=null
      $('accept').disabled=false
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
  const bar=$('progress')
  bar.onpointerdown=e=>{
    if(!e.isPrimary||e.button!==0||busy||writing)return
    e.preventDefault()
    const start=e.clientX,base=session,id=e.pointerId
    // The progress element is replaced when the pager changes question.
    // Keep the gesture on the stable app root until the pen or finger lifts.
    app.setPointerCapture(id)
    let dragging=false,moved=false
    const display=(clientX,commit)=>{
      if(current!==quiz||session!==base||busy||writing)return cancel()
      const bounds=$('progress').getBoundingClientRect()
      const x=Math.max(0,Math.min(bounds.width,clientX-bounds.left))
      if(commit&&(moved||Math.abs(clientX-start)>=3)){
        moved=true
        const dest=progressIndex(x,bounds.width,base.answers.length)
        if(dest>=0&&dest!==base.index)jump(dest,true)
      }
      const el=$('progress'),label=el.querySelector('output')
      label.textContent=(base.index+1)+' / '+base.answers.length
      label.style.left=Math.max(46,Math.min(bounds.width-46,x))+'px'
      el.classList.add('scrubbing')
    }
    const hold=setTimeout(()=>{dragging=true;display(start,false)},350)
    function move(ev){
      if(ev.pointerId!==id)return
      if(dragging)display(ev.clientX,true)
      else if(Math.hypot(ev.clientX-start,ev.clientY-e.clientY)>10)cancel()
    }
    function cancel(ev){
      if(ev&&ev.pointerId!==id)return
      clearTimeout(hold)
      app.removeEventListener('pointermove',move)
      for(const type of ['pointerup','pointercancel','lostpointercapture'])app.removeEventListener(type,cancel)
      if(app.hasPointerCapture(id))app.releasePointerCapture(id)
      if(ev?.type==='pointerup'&&dragging&&current===quiz&&session===base)display(ev.clientX,true)
      $('progress')?.classList.remove('scrubbing')
      if(current===quiz&&session===base)$('discussion')?.loadThread?.()
    }
    app.addEventListener('pointermove',move)
    for(const type of ['pointerup','pointercancel','lostpointercapture'])app.addEventListener(type,cancel)
  }
  bar.oncontextmenu=e=>e.preventDefault()
  bar.onkeydown=e=>{
    if(busy||writing||!['ArrowRight','ArrowLeft','Home','End'].includes(e.key))return
    e.preventDefault()
    jump(e.key==='Home'?0:e.key==='End'?session.answers.length-1:session.index+(e.key==='ArrowRight'?1:-1))
    $('progress').focus({preventScroll:true})
  }
}
function setCard(open){
  card=open
  const panel=app.querySelector('aside')
  panel.classList.toggle('collapsed',!open)
  $('shade').hidden=!open
  const toggle=tablet()?$('portraitToggle'):$('cardToggle')
  $('portraitToggle').textContent=open?'收起答题卡 ↑':'展开答题卡 ↓'
  toggle.setAttribute('aria-expanded',String(open))
  if(open){
    panel.querySelector('.current')?.scrollIntoView({block:'nearest'})
    panel.querySelector('.current')?.focus({preventScroll:true})
  }else toggle.focus({preventScroll:true})
}
document.addEventListener('keydown',e=>{
  if(e.key==='Escape'&&!closePrompt&&typeof current==='function'&&current===quiz&&!document.querySelector('.pictureViewer[open]')){
    if(writing||card||$('modeMenu')&&!$('modeMenu').hidden){e.preventDefault();back()}
  }
})
window.addEventListener('scroll',()=>{
  document.querySelector('#app header')?.classList.toggle('raised',scrollY>12)
},{passive:true})
// Switching to a wide layout moves scrolling from the document to the
// question column. Do not carry a phone's document scroll into this viewport.
matchMedia('(min-width:840px) and (min-height:400px)').addListener(event=>{
  if(typeof current!=='function')return
  if(current===result&&event.matches){result();return}
  if(current!==quiz)return
  if(!writing){
    if(card)setCard(false)
    parentPage=session.record&&!event.matches?result:leave
    if(!event.matches&&session.record){result();return}
    if(session.record&&!$('written'))quiz()
  }
  if(event.matches)window.scrollTo(0,0)
})
