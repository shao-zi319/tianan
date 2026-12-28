'use strict'
const inkHistory=new WeakMap()
function pencilGesture(action){
  if(current===quiz&&!card&&!busy&&!closePrompt)app.querySelector('.inkBoard')?.gesture?.(action)
}
function inkBack(){return app.querySelector('.inkBoard')?.dismiss?.()||false}
function mountInk(field,answer,review,refresh){
  if(review&&!answer.ink?.length)return
  const strokes=answer.ink??=[]
  const history=inkHistory.get(answer)||{undo:[],redo:[]}
  inkHistory.set(answer,history)
  const settingsKey='pencil-'+user.id
  let prefs
  try{prefs=JSON.parse(Native.loadStudy(settingsKey)||'{}')}catch{prefs={}}
  const names=['画笔','铅笔','荧光笔','橡皮']
  let pen=prefs.pen||'画笔',tool=pen
  const widths={画笔:3,铅笔:2,荧光笔:20,橡皮:20,...prefs.widths}
  const colors={画笔:'auto',铅笔:'auto',荧光笔:'#edb400',...prefs.colors}
  function save(){Native.saveStudy(settingsKey,JSON.stringify({...prefs,pen,widths,colors}))}
  function el(parent,tag,cls=''){
    const node=document.createElement(tag)
    node.className=cls
    parent.append(node)
    return node
  }
  const box=el(field.parentNode,'div','inkBoard')
  field.after(box)
  const tools=el(box,'div','inkTools')
  const board=el(box,'div','inkSheet')
  board.hidden=!strokes.length
  const canvas=el(board,'canvas')
  canvas.width=1600;canvas.height=1200
  canvas.setAttribute('aria-label','手写答题区')
  canvas.setAttribute('aria-readonly',String(review))
  const note=el(board,'small')
  note.textContent='笔迹只保存在本机。AI 只批改文字，纯手写按未判定计 0.5 题。'
  const ctx=canvas.getContext('2d')
  ctx.scale(2,2)
  ctx.lineCap=ctx.lineJoin='round'
  const points=s=>s.points||s
  function draw(s,start=0){
    const line=points(s)
    if(!line.length)return
    ctx.strokeStyle=s.color&&s.color!=='auto'?s.color:getComputedStyle(box).color
    ctx.globalAlpha=s.tool==='荧光笔'?.36:s.tool==='铅笔'?.72:1
    for(let i=start;i<line.length;i++){
      const [x,y,f=1]=line[i],[u,v]=line[i-1]||line[i]
      ctx.lineWidth=(s.width||3)*f
      ctx.beginPath();ctx.moveTo(u,v);ctx.lineTo(x+.01,y);ctx.stroke()
    }
  }
  function replay(){
    ctx.clearRect(0,0,800,600)
    strokes.forEach(s=>draw(s))
  }
  replay()
  if(review)return
  const wheel=el(board,'div','inkWheel')
  wheel.hidden=true
  const dial=el(wheel,'div','inkDial')
  const options=el(wheel,'div','inkChoices')
  function button(parent,label,action){
    const b=el(parent,'button')
    b.type='button';b.textContent=label;b.onclick=action
    return b
  }
  const toggle=button(tools,'手写作答',()=>{board.hidden=!board.hidden;wheel.hidden=true;sync()})
  const palette=button(tools,'工具轮盘',()=>box.gesture('squeeze'))
  const rubber=button(tools,'橡皮',()=>box.gesture('tap'))
  const undo=button(tools,'撤销',()=>travel('undo','redo'))
  const redo=button(tools,'重做',()=>travel('redo','undo'))
  const finger=button(tools,'手指',()=>{prefs.finger=!prefs.finger;save();sync()})
  const full=button(tools,'全屏手写',()=>{box.classList.toggle('inkFull');sync()})
  const clear=button(tools,'清空',async()=>{
    if(strokes.length&&await ask('清空笔迹？','保留文字答案，可撤销。','清空',{danger:true})){
      remember(strokes.slice());strokes.length=0;replay();refresh();sync()
    }
  })
  function remember(before){
    history.undo.push(before)
    if(history.undo.length>80)history.undo.shift()
    history.redo.length=0
  }
  function travel(from,to){
    if(!history[from].length||active!==null)return
    history[to].push(strokes.slice())
    strokes.splice(0,strokes.length,...history[from].pop())
    replay();refresh();sync()
  }
  const penButtons=names.map(name=>button(dial,name,()=>{
    tool=name
    if(name!=='橡皮')pen=name
    save();sync()
  }))
  button(dial,'完成',()=>{wheel.hidden=true})
  const grid=button(options,'辅助线',()=>{prefs.plain=!prefs.plain;save();sync()})
  const pressure=button(options,'压感擦除',()=>{prefs.pressure=!prefs.pressure;save();sync()})
  const width=el(options,'input')
  width.type='range';width.min=1;width.max=40;width.setAttribute('aria-label','粗细')
  width.oninput=()=>{widths[tool]=Number(width.value);save()}
  const swatches=['auto','#128776','#3879df','#df5151','#edb400'].map((c,i)=>{
    const b=button(options,['自动','绿','蓝','红','黄'][i],()=>{colors[tool]=c;save();sync()})
    if(i)b.style.color=c
    return b
  })
  const pressed=(b,on)=>b.setAttribute('aria-pressed',String(!!on))
  function sync(){
    const expanded=box.classList.contains('inkFull')
    for(const b of tools.children)b.hidden=b===toggle?expanded:board.hidden
    full.textContent=expanded?'退出全屏':'全屏手写'
    palette.textContent='工具轮盘 · '+tool
    pressed(toggle,!board.hidden);pressed(rubber,tool==='橡皮');pressed(finger,prefs.finger)
    pressed(grid,!prefs.plain);pressed(pressure,prefs.pressure)
    canvas.classList.toggle('plain',!!prefs.plain)
    undo.disabled=!history.undo.length;redo.disabled=!history.redo.length
    width.value=widths[tool]
    penButtons.forEach((b,i)=>pressed(b,names[i]===tool))
    swatches.forEach(b=>b.hidden=tool==='橡皮')
  }
  box.dismiss=()=>{
    if(!wheel.hidden){wheel.hidden=true;return true}
    if(box.classList.contains('inkFull')){box.classList.remove('inkFull');sync();return true}
    return false
  }
  box.gesture=action=>{
    if(active!==null)return
    board.hidden=false
    if(action==='tap')tool=tool==='橡皮'?pen:'橡皮'
    if(action==='squeeze')wheel.hidden=!wheel.hidden
    sync()
    if(!box.classList.contains('inkFull'))box.scrollIntoView({block:'nearest'})
  }
  field.addEventListener('pointerdown',e=>{
    if(e.pointerType==='pen'&&board.hidden){
      e.preventDefault();field.blur();board.hidden=false;sync();box.scrollIntoView({block:'nearest'})
    }
  })
  let active=null,before,line,anchor,hold,erase=false
  function point(e){
    const rect=canvas.getBoundingClientRect()
    return [Math.round((e.clientX-rect.left)*800/rect.width),Math.round((e.clientY-rect.top)*600/rect.height),
      e.pointerType==='pen'?Math.round(100*(.45+1.1*e.pressure))/100:1]
  }
  function applyPoint(p){
    const [x,y]=p
    if(erase){
      for(let i=strokes.length-1;i>=0;i--){
        if(points(strokes[i]).some(([u,v])=>Math.hypot(x-u,y-v)<=widths['橡皮'])){
          strokes.splice(i,1);replay();break
        }
      }
    }else{
      const last=line.points.at(-1)
      if(line.points.length>=2048||last&&Math.hypot(x-last[0],y-last[1])<1)return
      line.points.push(p)
      draw(line,line.points.length-1)
    }
  }
  canvas.onpointerdown=e=>{
    if(active!==null||e.button!==0||e.pointerType==='touch'&&!prefs.finger)return
    if(!wheel.hidden){wheel.hidden=true;return}
    erase=tool==='橡皮'
    if(!erase&&strokes.length>=300)return toast('笔迹过多，请先擦除部分笔迹')
    active=e.pointerId
    if(e.isTrusted)canvas.setPointerCapture(active)
    before=strokes.slice()
    anchor=point(e)
    if(!erase){
      line={points:[],tool,color:colors[tool],width:widths[tool]}
      strokes.push(line)
    }
    applyPoint(anchor)
    trackPressure(e,anchor)
  }
  function trackPressure(e,p){
    if(erase||!prefs.pressure||e.pointerType!=='pen')return
    if(Math.hypot(anchor[0]-p[0],anchor[1]-p[1])>8||e.pressure<.65){
      clearTimeout(hold);hold=null
    }else if(!hold&&e.pressure>=.7){
      hold=setTimeout(()=>{
        strokes.pop();erase=true;replay();applyPoint(anchor)
      },360)
    }
  }
  canvas.onpointermove=e=>{
    if(active!==e.pointerId)return
    const p=point(e)
    trackPressure(e,p)
    applyPoint(p)
  }
  canvas.onpointerup=canvas.onpointercancel=canvas.onlostpointercapture=e=>{
    if(active!==e.pointerId)return
    clearTimeout(hold);hold=null
    active=null
    if(e.type==='pointercancel'){strokes.splice(0,strokes.length,...before);replay()}
    else if(strokes.length!==before.length)remember(before)
    refresh();sync()
  }
  sync()
}
