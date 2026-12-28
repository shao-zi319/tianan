'use strict'
// Frame and density adapters for the shared Shore and Ink canvases.
const frameClock={
  createAnimator({duration,easing}){
    let id=0,start
    const step=now=>{
      start??=now
      const t=Math.min(1,(now-start)/duration)
      animation.onFrame(easing==='linear'?t:1-(1-t)**3)
      if(t===1)animation.onFinish()
      else id=requestAnimationFrame(step)
    }
    const animation={play(){id=requestAnimationFrame(step)},cancel(){cancelAnimationFrame(id)}}
    return animation
  }
}
function surface(canvas,width,height,density=Math.min(2,devicePixelRatio||1)){
  const c=canvas.getContext('2d')
  canvas.width=Math.ceil(width*density)
  canvas.height=Math.ceil(height*density)
  c.width=width;c.height=height;c.density=density
  c.setTransform(density,0,0,density,0,0)
  return c
}
function quietMotion(){return pref.quiet||matchMedia('(prefers-reduced-motion:reduce)').matches}
let disposeArtwork=()=>{},opening=true,themeDraw=()=>{}
function refreshTheme(){
  themeDraw()
  if(writing){writing.layout();writing.toolbar()}
  if($('systemMode'))$('systemMode').textContent=document.body.classList.contains('dark')?'当前为暗色':'当前为亮色'
}
function animationSurface(canvas,paint){
  let c,frame=0,last=0,visible=true
  const start=performance.now()
  const render=now=>{
    frame=0
    if(!visible||document.hidden||!canvas.isConnected)return
    if(now-last>=33||!last){
      last=now
      paint(c,now-start)
    }
    if(!quietMotion())frame=requestAnimationFrame(render)
  }
  function resume(){
    cancelAnimationFrame(frame)
    last=0
    frame=requestAnimationFrame(render)
  }
  const size=new ResizeObserver(()=>{
    c=surface(canvas,canvas.clientWidth,canvas.clientHeight)
    resume()
  })
  c=surface(canvas,canvas.clientWidth,canvas.clientHeight)
  const visibility=new IntersectionObserver(entries=>{visible=entries[0].isIntersecting;resume()})
  size.observe(canvas)
  visibility.observe(canvas)
  document.addEventListener('visibilitychange',resume)
  themeDraw=resume
  disposeArtwork=()=>{
    cancelAnimationFrame(frame)
    size.disconnect()
    visibility.disconnect()
    document.removeEventListener('visibilitychange',resume)
    themeDraw=disposeArtwork=()=>{}
  }
  resume()
}
function accountArt(register,turning){
  const launch=opening
  opening=false
  const art=new Shore.ShoreArt()
  const form=$('authForm'),copy=$('authCopy'),wrap=$('auth')
  const duration=Shore.LOGO_MS+1580
  animationSurface($('ocean'),(ctx,time)=>{
    const t=launch&&!quietMotion()?Shore.launchProgress(Math.min(1,time/duration),duration):1
    const change=turning&&!quietMotion()?Shore.glide(time,0,560):1
    const r=register?change:1-change
    const side=ctx.width>=740&&ctx.width>ctx.height
    const edge=side?ctx.width*.48:Math.max(130,Math.min(ctx.height*(.46-.043*r),ctx.height-322-65*r,470))
    art.ctx=ctx
    art.draw(side,edge,t,r,document.body.classList.contains('dark')?'#101516':'#F9FBFA',false,0,time*2*Math.PI/10500)
    if(t===1&&change===1&&wrap.dataset.ready==='yes'&&wrap.style.getPropertyValue('--edge')===edge+'px')return
    wrap.classList.toggle('side',side)
    wrap.style.setProperty('--edge',edge+'px')
    wrap.dataset.ready=t===1?'yes':'no'
    form.style.opacity=Shore.phase(t,.56,.93)
    form.style.transform='translate'+(side?'X':'Y')+'('+(1-Shore.sheetLift(t))*100+'%)'
    form.inert=t<.96
    copy.style.opacity=Shore.phase(t,.76,.97)*Shore.phase(change,.34,.84)
    copy.style.transform='translateY('+(1-Shore.glide(t,.675,.99))*22+'px)'
    $('browse').style.opacity=Shore.phase(t,.83,1)
    $('browse').disabled=t<.96
  })
}
function waveArt(){
  const canvas=$('waves')
  if(canvas)animationSurface(canvas,(ctx,time)=>Shore.waves(ctx,time*2*Math.PI/10500))
}
function revealMenu(){
  if(!opening)return
  opening=false
  if(quietMotion())return
  const canvas=document.createElement('canvas')
  canvas.id='splash'
  canvas.setAttribute('aria-hidden','true')
  document.body.append(canvas)
  const art=new Shore.ShoreArt()
  const c=surface(canvas,innerWidth,innerHeight),start=performance.now(),duration=Shore.LOGO_MS+1260
  art.ctx=c
  function show(now){
    if(!canvas.isConnected)return
    const t=Shore.launchProgress(Math.min(1,(now-start)/duration),duration)
    if(t>=1||quietMotion()){canvas.remove();return}
    art.draw(false,0,t,0,'#007B71',true,0,0)
    art.reveal(Shore.glide(t,Shore.LOGO_END,1))
    requestAnimationFrame(show)
  }
  canvas.onclick=()=>canvas.remove()
  show(start)
}
