'use strict'
function mountInk(field,answer,review,refresh){
  if(review&&!answer.ink?.length)return
  const strokes=answer.ink??=[]
  const box=document.createElement('div')
  box.className='inkBoard'
  field.after(box)
  const tools=document.createElement('div')
  tools.className='inkTools'
  box.append(tools)
  function control(label,action){
    const button=document.createElement('button')
    button.type='button'
    button.textContent=label
    button.onclick=action
    tools.append(button)
    return button
  }
  const board=document.createElement('div')
  board.hidden=!strokes.length
  const canvas=document.createElement('canvas')
  canvas.width=1600
  canvas.height=1200
  canvas.setAttribute('aria-label','手写答题区')
  canvas.setAttribute('aria-readonly',String(review))
  const note=document.createElement('small')
  note.textContent='笔迹只保存在本机。AI 只批改文字，纯手写按未判定计 0.5 题。'
  board.append(canvas,note)
  box.append(board)
  const ctx=canvas.getContext('2d')
  ctx.scale(2,2)
  ctx.lineCap=ctx.lineJoin='round'
  ctx.lineWidth=3
  function draw(line){
    ctx.strokeStyle=getComputedStyle(box).color
    ctx.beginPath()
    ctx.moveTo(...line[0])
    if(line.length===1)ctx.lineTo(line[0][0]+.1,line[0][1])
    for(let i=1;i<line.length;i++)ctx.lineTo(...line[i])
    ctx.stroke()
  }
  function replay(){
    ctx.clearRect(0,0,800,600)
    strokes.forEach(draw)
  }
  replay()
  if(review)return
  let erase=false,active=null
  const toggle=control('手写作答',()=>{board.hidden=!board.hidden;sync()})
  const rubber=control('整笔擦除',()=>{erase=!erase;sync()})
  const undo=control('撤销',()=>{strokes.pop();replay();refresh()})
  const clear=control('清空',()=>{strokes.length=0;replay();refresh()})
  function sync(){
    toggle.setAttribute('aria-pressed',String(!board.hidden))
    rubber.setAttribute('aria-pressed',String(erase))
    for(const el of [rubber,undo,clear])el.hidden=board.hidden
  }
  sync()
  function add(event){
    if(event.pointerId!==active)return
    const rect=canvas.getBoundingClientRect()
    const x=Math.round((event.clientX-rect.left)*800/rect.width)
    const y=Math.round((event.clientY-rect.top)*600/rect.height)
    if(erase){
      const index=strokes.findIndex(line=>line.some(([u,v])=>Math.hypot(x-u,y-v)<18))
      if(index>=0){strokes.splice(index,1);replay()}
    }else{
      const line=strokes.at(-1)
      if(!line||line.length>=2048)return
      const last=line.at(-1)
      if(last&&Math.hypot(x-last[0],y-last[1])<2)return
      line.push([x,y])
      draw(line.slice(-2))
    }
    refresh()
  }
  canvas.onpointerdown=e=>{
    if(active!==null||e.button!==0)return
    if(!erase&&strokes.length>=300)return toast('笔迹过多，请先擦除部分笔迹')
    active=e.pointerId
    canvas.setPointerCapture(active)
    if(!erase)strokes.push([])
    add(e)
  }
  canvas.onpointermove=add
  canvas.onpointerup=canvas.onpointercancel=canvas.onlostpointercapture=e=>{
    if(active===e.pointerId)active=null
  }
}
