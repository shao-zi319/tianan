'use strict'
// Native Android supplies stylus keys. Pointer samples use the same coordinates,
// pressure, per-sheet history and geometry engine as the ArkTS client.
const inkPads=new WeakMap()
let writing=null
function closeWriting(){writing?.dispose()}
function backWriting(leaving=false){
  if(!writing)return false
  if(leaving)return !!writing.panel||!writing.finish()
  writing.back()
  return true
}
function penCommand(command){if(writing&&!busy&&!closePrompt)writing.command(command)}
function inkPreview(answer){
  if(!answer.image)return ''
  const image=esc(answer.image),dark=esc(answer.darkImage||answer.image)
  return '<div class="inkPreview"><img class="stemPicture lightInk" role="button" tabindex="0" alt="手写答案，点击放大" src="'+image+'">'+
    '<img class="stemPicture darkInk" role="button" tabindex="0" alt="手写答案，点击放大" src="'+dark+'"></div>'
}
function beginWriting(question,answer){
  if(writing||busy||current!==quiz||session.record||session.study||question.type!=='short')return
  clearTimeout(timer)
  document.activeElement?.blur()
  setCard(false)
  writing=new InkEditor(question,answer)
  writing.mount()
}
function enablePenEntry(question,answer){
  const area=$('shortAnswer')
  if(!area)return
  area.onpointerdown=e=>{
    if(e.pointerType!=='pen')return
    e.preventDefault()
    e.stopPropagation()
    // The opening contact must not write a dot or trigger an underlying button.
    beginWriting(question,answer)
  }
  area.oncontextmenu=e=>e.preventDefault()
}
function inkButton(parent,label,action,selected=false,display=label){
  const el=document.createElement('button')
  el.type='button';el.title=label;el.setAttribute('aria-label',label)
  el.textContent=display
  if(selected)el.classList.add('chosen')
  el.onclick=action
  parent.append(el)
  return el
}
function inkElement(parent,tag,cls,text=''){
  const el=document.createElement(tag)
  el.className=cls;el.textContent=text
  parent.append(el)
  return el
}
function inkIcon(button,code,props={}){
  const canvas=inkElement(button,'canvas','inkGlyph')
  Object.assign(new Drawing.InkGlyph(),{ctx:surface(canvas,24,24),code,
    dark:document.body.classList.contains('dark'),...props}).redraw()
}
function pointerSample(e,bounds){
  return {id:e.pointerId,x:e.clientX-bounds.left,y:e.clientY-bounds.top,pressure:e.pressure}
}
function penEvents(canvas,handler){
  for(const type of ['pointerdown','pointermove','pointerup','pointercancel']){
    canvas.addEventListener(type,e=>{
      e.preventDefault()
      e.stopPropagation()
      if(type==='pointerdown'&&e.isTrusted)canvas.setPointerCapture(e.pointerId)
      handler(e,pointerSample(e,canvas.getBoundingClientRect()))
    })
  }
  canvas.oncontextmenu=e=>e.preventDefault()
}
class InkEditor{
  constructor(question,answer){
    this.question=question
    this.answer=answer
    this.pad=inkPads.get(answer)||new Drawing.InkPad()
    this.key='pen-'+user.id
    this.prefs=Drawing.InkPreferences.restore(Native.loadStudy(this.key))
    this.tool=this.prefs.brush
    this.contacts=new Map()
    this.last={x:-1,y:-1}
    this.dirty=false
  }
  showFavorite(){
    const fav=get('marks').some(mark=>sameMark(mark,{...sourceAt(session.index),kind:'favorite'}))
    this.favorite.textContent=fav?'★ 已收藏':'☆ 收藏'
    this.favorite.classList.toggle('chosen',fav)
    this.favorite.setAttribute('aria-pressed',String(fav))
  }
  get dark(){return document.body.classList.contains('dark')}
  mount(){
    const panel=this.root=inkElement(app,'div','inkEditor')
    panel.setAttribute('aria-label','手写作答')
    panel.innerHTML='<div class="inkHeader"><b>简答题</b></div><div class="inkStrip" role="toolbar" aria-label="书写工具"></div>'+
      '<div class="inkStem">'+illustrated(this.question)+'</div><div class="inkBoard">'+
      '<canvas id="inkPaper" aria-label="答题纸"></canvas><div class="inkThumb horizontal"></div><div class="inkThumb vertical"></div>'+
      '<div class="inkZoom" hidden></div><div class="inkCircle" hidden></div><div class="inkSelection" hidden></div></div><div class="inkSheets"></div>'
    panel.querySelectorAll('.reviewMath').forEach(renderReviewMath)
    this.strip=panel.querySelector('.inkStrip')
    this.board=panel.querySelector('.inkBoard')
    this.sheets=panel.querySelector('.inkSheets')
    this.selection=panel.querySelector('.inkSelection')
    const header=panel.firstElementChild
    this.favorite=inkButton(header,'收藏',()=>{
      const fav=this.favorite.classList.contains('chosen')
      updateMarks('favorite',[[session.index,!fav]])
      this.showFavorite()
    })
    this.favorite.classList.add('inkMark')
    this.showFavorite()
    this.expand=inkButton(header,'全屏手写',()=>this.fullscreen())
    inkButton(header,'完成手写',()=>this.finish()).className='inkDone'
    inkElement(header,'span','inkCounter','第 '+(session.index+1)+' / '+session.answers.length+' 题')
    const controls=this.controls=inkElement(panel,'div','inkControls')
    const move=delta=>{
      const dest=session.index+delta
      if(!this.finish())return
      if(dest===session.answers.length)return run(grade)
      jump(dest)
    }
    inkButton(controls,'上一题',()=>move(-1)).disabled=session.index===0
    if(!this.question.stemImages?.length){
      this.reviewButton=inkButton(controls,'AI 审查',()=>{
        if(this.finish())run(()=>review(this.question,this.answer))
      },true)
      inkElement(controls,'small','','以图片发送手写答案')
    }
    inkButton(controls,session.index===session.answers.length-1?'交卷':'下一题',()=>move(1))
    this.canvas=$('inkPaper')
    penEvents(this.canvas,(e,p)=>this.contact(e,p))
    document.body.classList.add('writing')
    app.querySelector('.view').inert=true
    this.pad.onViewMotion=active=>this.displayView(active)
    this.pad.onSelection=(count,tintable)=>{this.tintable=tintable;this.showSelection()}
    this.pad.onTextTap=text=>queueMicrotask(()=>{if(writing===this)this.textPanel(0,0,text)})
    this.observer=new ResizeObserver(()=>this.layout())
    this.observer.observe(this.board)
    this.layout()
    this.toolbar()
    this.status()
    Native.setWriting?.(true)
  }
  layout(){
    if(writing!==this)return
    const w=this.board.clientWidth,h=this.board.clientHeight
    if(w<=0||h<=0)return
    if(this.pad.width!==w||this.pad.height!==h){this.cancelContact();this.last={x:-1,y:-1}}
    this.pad.attach(surface(this.canvas,w,h),this.dark,this.prefs.guides)
    this.pad.layout(w,h)
    this.showSelection()
    this.placeWheel()
  }
  fullscreen(){
    this.hideWheel()
    this.cancelContact()
    const full=this.root.classList.toggle('inkFull')
    const label=full?'退出全屏':'全屏手写'
    this.expand.setAttribute('aria-label',label)
    this.expand.title=this.expand.textContent=label
  }
  back(){
    if(this.panel)this.dismiss()
    else if(this.sampling)this.cancelSampling()
    else if(this.wheel)this.hideWheel()
    else if(this.root.classList.contains('inkFull'))this.fullscreen()
    else this.finish()
  }
  finish(){
    if(this.panel||writing!==this)return false
    this.cancelContact()
    const a=this.answer
    if(this.dirty){
      try{
        const image=this.pad.png(1),darkImage=this.pad.png(1,true)
        if(image!==a.image){
          a.image=image;a.darkImage=darkImage
          cancelAnswerReview(a);a.checked=false
        }
      }catch{toast('未能生成手写图片，请重试。');return false}
    }
    inkPads.set(a,this.pad)
    this.dispose()
    quiz()
    return true
  }
  dispose(){
    this.observer.disconnect()
    this.hideWheel()
    this.cancelContact()
    this.pad.detach()
    clearTimeout(this.zoomTimer)
    this.root.remove()
    app.querySelector('.view').inert=false
    document.body.classList.remove('writing')
    Native.setWriting?.(false)
    writing=null
  }
  save(){
    if(!Native.saveStudy(this.key,JSON.stringify(this.prefs)))toast('无法保存书写偏好，本次仍可使用')
  }
  status(){
    const {pad,sheets,strip}=this
    if(this.reviewButton)this.reviewButton.disabled=!pad.count&&!this.answer.text.trim()
    strip.querySelector('[data-tool="1"]').disabled=!pad.canUndo
    strip.querySelector('[data-tool="15"]').disabled=!pad.canRedo
    const stamp=[pad.sheetNumber,pad.sheetCount,pad.canPaste].join('-')
    if(sheets.dataset.state!==stamp){
      sheets.dataset.state=stamp;sheets.replaceChildren()
      inkButton(sheets,'上一页',()=>this.sheet(-1),false,'‹').disabled=pad.sheetNumber===1
      inkElement(sheets,'span','',pad.sheetNumber+' / '+pad.sheetCount)
      inkButton(sheets,pad.sheetNumber===pad.sheetCount?'添加答题纸':'下一页',()=>this.sheet(1),false,pad.sheetNumber===pad.sheetCount?'＋':'›')
      if(pad.canPaste)inkButton(sheets,'粘贴',()=>{this.activate(Drawing.Tool.Select);pad.paste();this.changed()})
      inkButton(sheets,'清空本页',()=>this.clear(false))
    }
    this.showSelection()
    this.syncWheel()
  }
  sheet(delta){
    this.hideWheel()
    this.cancelContact()
    this.pad.switchSheet(this.pad.sheetNumber+delta)
    this.status()
  }
  changed(){
    if(!this.dirty&&reviewTasks.has(this.answer))cancelAnswerReview(this.answer)
    this.dirty=true;this.status()
  }
  async clear(lines){
    this.dismiss()
    this.hideWheel()
    if(!await ask(lines?'清空本页笔划？':'清空当前答题纸？',
      lines?'保留文字框、图片、附件和贴纸，可以撤销。':'本页笔迹和插入内容会一起清空，其他页与补充文字保留。',
      lines?'清空笔划':'清空',{danger:true})||writing!==this)return
    if(lines)this.pad.clearStrokes()
    else this.pad.clear()
    this.changed()
  }
  activate(tool){
    if(this.tool!==tool)this.pad.deselect()
    this.tool=tool
    if(Drawing.isBrush(tool))this.prefs.brush=tool
    this.save()
    this.toolbar()
  }
  command(command){
    if(this.panel)return
    this.cancelSampling()
    this.cancelContact()
    if(command==='wheel'){this.toggleWheel();return}
    if(command==='erase'){
      this.hideWheel()
      this.activate(this.tool===Drawing.Tool.Eraser?this.prefs.brush:Drawing.Tool.Eraser)
    }
  }
  choose(id,quick=false){
    const {Tool:T,Action:A,isBrush}=Drawing
    this.cancelSampling()
    this.cancelContact()
    if(id===A.Wheel){this.toggleWheel();return}
    if(!quick)this.hideWheel()
    const {tool,prefs:p}=this
    if(id===T.Undo||id===T.Redo){this.pad.undo(id===T.Redo);this.changed();return}
    if(id===A.Finger){
      p.fingers=!p.fingers
      this.save();this.toolbar()
      toast(p.fingers?'手指书写已开启':'手指书写已关闭，双指缩放，单指拖动')
      return
    }
    if(id===T.Photo){this.photoPanel();return}
    if(id===T.Sticker){this.stickers();return}
    if(id===T.Width||id===T.Color){
      const selection=id===T.Color&&this.pad.hasSelection&&this.tintable
      if(!selection&&!isBrush(tool)&&![T.Text,T.Shape,T.Laser].includes(tool)&&!(id===T.Width&&tool===T.Eraser))this.activate(p.brush)
      if(id===T.Color)this.palette(-1,selection)
      else this.options()
      return
    }
    this.activate(id)
    if(!quick&&(id===tool||id===T.Shape))this.options()
    else if(id===T.Text)toast('轻点画布插入文字')
  }
  toolbar(){
    const {Tool:T,Action:A,TOOL_NAMES,NIB_NAMES,ERASERS,isBrush}=Drawing
    const {strip:s,prefs:p,tool:t}=this,scroll=s.scrollLeft
    s.replaceChildren()
    const separator=()=>inkElement(s,'i','inkDivide')
    const icon=(label,id,code,action,chosen,opts)=>{
      const b=inkButton(s,label,action,chosen,'')
      b.dataset.tool=id
      inkIcon(b,code,opts)
      return b
    }
    for(const id of [T.Undo,T.Redo,0,T.Pen,T.Pencil,T.Highlight,T.Eraser,T.Select,T.Shape,0,T.Laser,A.Finger,A.Wheel]){
      if(!id){separator();continue}
      const code=id===T.Select&&!p.rectangle?A.Free:id===T.Eraser?[A.Point,A.Stroke,T.Eraser][p.eraserMode]:id
      const label=id===T.Pen?NIB_NAMES[p.nib]:id===T.Shape?(p.shape==='智能'?'一笔成形':p.shape):id===A.Wheel?'手写轮盘':
        id===A.Finger?(p.fingers?'手指书写已开启':'手指书写已关闭，双指缩放，单指拖动'):TOOL_NAMES[id]
      const active=id===A.Wheel?!!this.wheel:id===A.Finger?!p.fingers:id===t
      const button=icon(label,id,code,()=>this.choose(id),active,{nib:p.nib,diagram:p.shape})
      if(id===T.Undo)button.disabled=!this.pad.canUndo
      if(id===T.Redo)button.disabled=!this.pad.canRedo
      if(id===A.Finger)button.setAttribute('aria-pressed',String(p.fingers))
    }
    separator()
    const set=(name,value)=>{p[name]=value;this.save();this.toolbar()}
    const dot=(label,color,action,active,diameter=21)=>{
      const button=inkButton(s,label,action,active,'')
      const ball=inkElement(button,'i','inkSwatch')
      ball.style.setProperty('--dot',color||'var(--ink)')
      ball.style.width=ball.style.height=diameter+'px'
    }
    if(t===T.Eraser)ERASERS.forEach((label,i)=>icon(label,'e'+i,[A.Point,A.Stroke,T.Eraser][i],()=>set('eraserMode',i),p.eraserMode===i))
    if(t===T.Select)['自由套索','矩形套索'].forEach((label,i)=>icon(label,'s'+i,i?T.Select:A.Free,()=>set('rectangle',!!i),p.rectangle===!!i))
    if(t===T.Laser){
      icon('轨迹','trail',A.Trail,()=>set('laserPoint',false),!p.laserPoint)
      icon('光点','point',A.Point,()=>set('laserPoint',true),p.laserPoint)
      for(const color of Drawing.LASER_COLORS){
        dot(color,color,()=>{p.setColor(t,color);this.save();this.toolbar()},p.colors[t]===color)
      }
    }
    if(isBrush(t)||t===T.Shape){
      for(let i=0;i<3;i++){
        const width=p.quickWidths[p.slot(t,i)]
        const match=p.widths[t]===width
        dot('笔宽 '+width,'',()=>{if(match)this.options(i);else {p.setWidth(t,width);this.save();this.toolbar()}},match,Math.min(25,4+width*1.55))
      }
      for(let i=0;i<3;i++){
        const c=p.quickColors[p.slot(t,i)],match=c===p.colors[t]
        dot(c||'自动墨色',c,()=>{if(match)this.palette(i);else {p.setColor(t,c,i);this.save();this.toolbar()}},match)
      }
      if(p.showFavorites&&p.favorites.length){
        separator()
        p.favorites.forEach((f,i)=>{
          const label='收藏的'+(f.tool===T.Pen?NIB_NAMES[f.nib]:TOOL_NAMES[f.tool])
          icon(label,'f'+i,f.tool,()=>{
            if(f.tool===T.Pen)p.nib=f.nib
            p.setColor(f.tool,f.color);p.setOpacity(f.tool,f.opacity);p.setWidth(f.tool,f.width)
            this.activate(f.tool)
          },p.favoriteIndex(t)===i,{nib:f.nib,tint:f.color})
        })
      }
    }
    separator()
    for(const id of [T.Text,T.Photo,T.Sticker])icon(TOOL_NAMES[id],id,id,()=>this.choose(id),t===id)
    const guides=inkButton(s,'横线',()=>this.guides(),p.guides)
    guides.className+=' inkWords'
    s.scrollLeft=scroll
    if(t===T.Eraser||t===T.Select){
      this.dragModes([...s.querySelectorAll(t===T.Eraser?'[data-tool^=e]':'[data-tool^=s]')])
    }
    this.syncWheel()
  }
  dragModes(buttons){
    for(const button of buttons){
      button.style.touchAction='none'
      button.onpointerdown=e=>{
        if(!e.isPrimary||e.button!==0)return
        const id=e.pointerId
        let active=button,moved=false
        button.setPointerCapture(id)
        button.onpointermove=event=>{
          if(event.pointerId!==id)return
          const x=event.clientX
          if(!moved&&Math.abs(x-e.clientX)<4)return
          moved=true
          for(const option of buttons){
            const rect=option.getBoundingClientRect()
            if(x>=rect.left&&x<=rect.right)active=option
          }
          buttons.forEach(option=>option.classList.toggle('chosen',option===active))
        }
        button.onpointerup=event=>{
          if(event.pointerId!==id||!moved)return
          button.onlostpointercapture=null
          active.click()
        }
        button.onlostpointercapture=()=>{if(moved)this.toolbar()}
      }
    }
  }
  guides(){
    const p=this.prefs
    this.pad.guides=p.guides=!p.guides
    this.pad.redraw()
    this.save();this.toolbar()
  }
  dismiss(){
    if(!this.panel)return
    this.panel.remove()
    this.panel=null
    this.strip.inert=this.root.firstElementChild.inert=this.controls.inert=this.sheets.inert=false
  }
  dialog(title){
    this.dismiss()
    this.hideWheel()
    this.cancelContact()
    this.cancelSampling()
    this.strip.inert=this.root.firstElementChild.inert=this.controls.inert=this.sheets.inert=true
    const curtain=this.panel=inkElement(this.root,'div','inkShade')
    curtain.onclick=e=>{if(e.target===curtain)this.dismiss()}
    const box=inkElement(curtain,'div','inkDialog')
    box.role='dialog';box.setAttribute('aria-label',title)
    const heading=inkElement(box,'div','inkLine inkTitle')
    inkElement(heading,'b','',title)
    inkButton(heading,'关闭',()=>this.dismiss(),true)
    return box
  }
  range(box,label,min,max,step,value,apply,unit=''){
    const row=inkElement(box,'label','inkLine')
    inkElement(row,'span','',label)
    const input=inkElement(row,'input','')
    input.type='range';input.min=min;input.max=max;input.step=step;input.value=value
    input.setAttribute('aria-label',label)
    const number=inkElement(row,'span','',value+unit)
    input.oninput=()=>{number.textContent=input.value+unit;apply(+input.value)}
    input.onchange=()=>{this.save();this.toolbar()}
  }
  options(slot=-1,assistMenu=false){
    const {Tool:T,TOOL_NAMES,NIB_NAMES,ERASERS,TARGETS,SHAPES,SNAP_NAMES,isBrush,minInkWidth,maxInkWidth}=Drawing
    const {prefs:p,tool:t}=this
    const box=this.dialog(slot>=0?'粗细':t===T.Pen?NIB_NAMES[p.nib]:t===T.Shape?'作图':TOOL_NAMES[t])
    const toggle=(label,key,index=-1)=>{
      const row=inkElement(box,'label','inkLine')
      inkElement(row,'span','',label)
      const input=inkElement(row,'input','')
      input.type='checkbox'
      input.checked=index<0?p[key]:p[key][index]
      input.onchange=()=>{
        if(index<0)p[key]=input.checked
        else p[key][index]=input.checked
        this.save();this.toolbar()
        if(key==='assist')this.options(-1,true)
        if(key==='targets')this.pad.deselect()
      }
      input.setAttribute('aria-label',label)
      return input
    }
    const choices=(names,value,apply)=>{
      const group=inkElement(box,'div','inkChoices')
      names.forEach((name,i)=>{
        const b=inkButton(group,name,()=>{
          apply(i)
          for(const el of group.children)el.classList.toggle('chosen',el===b)
          this.save();this.toolbar()
        },i===value)
      })
    }
    if(slot<0){
      if(t===T.Pen)choices(NIB_NAMES,p.nib,i=>p.nib=i)
      if(t===T.Shape){
        if(assistMenu){
          inkButton(box,'返回作图菜单',()=>this.options(),true,'‹ 辅助作图')
          toggle('辅助线作图','assist')
          inkElement(box,'small','','绘制时提示线段锚点吸附与特殊关系')
          toggle('锚点锁定','anchorLock')
          inkElement(box,'small','','锁定关联图形位置，移动和缩放时保留关系')
          const icons=['折线','直角三角形','矩形','坐标轴','扇形']
          SNAP_NAMES.forEach((name,i)=>{
            const input=toggle(name,'snaps',i)
            const sample=inkElement(input.parentNode,'i','inkSample')
            inkIcon(sample,T.Shape,{diagram:icons[i]})
            input.parentNode.prepend(sample)
            input.disabled=!p.assist
          })
          return
        }
        choices(['自由作图','一笔成形'],+(p.shape==='智能'),i=>{
          p.shape=i?'智能':p.manualShape
          this.options()
        })
        if(p.shape!=='智能'){
          const grid=inkElement(box,'div','shapeGrid')
          for(const name of SHAPES.slice(1)){
            const b=inkButton(grid,name,()=>{
              p.shape=p.manualShape=name
              this.save();this.toolbar();this.dismiss()
            },p.shape===name,'')
            inkIcon(b,T.Shape,{diagram:name})
          }
          inkButton(box,'辅助作图',()=>this.options(-1,true),false,'辅助作图 ›')
          return
        }
      }
      if(t===T.Eraser)choices(ERASERS,p.eraserMode,i=>p.eraserMode=i)
      if(t===T.Select)choices(['自由套索','矩形套索'],+p.rectangle,i=>p.rectangle=!!i)
      if(t===T.Laser)choices(['轨迹','光点'],+p.laserPoint,i=>p.laserPoint=!!i)
    }
    if(t!==T.Select){
      this.range(box,'粗细',minInkWidth(t),maxInkWidth(t),maxInkWidth(t)>12?1:.1,p.widths[t],v=>{
        if(slot>=0)p.updatePreset(t,slot,v)
        else p.setWidth(t,v)
      })
    }
    if(slot>=0){
      inkButton(box,'完成',()=>this.dismiss(),true)
      return
    }
    if(t!==T.Select&&t!==T.Eraser){
      if(isBrush(t)||t===T.Shape)this.range(box,'不透明度',1,100,1,Math.round(100*p.opacity[t]),v=>p.setOpacity(t,v/100),'%')
      const group=inkElement(box,'div','inkChoices')
      inkButton(group,'颜色',()=>this.palette(),true)
      if(isBrush(t)){
        const star=inkButton(group,p.favoriteIndex(t)>=0?'取消收藏':'收藏画笔',()=>{
          p.toggleFavorite(t)
          star.textContent=p.favoriteIndex(t)>=0?'取消收藏':'收藏画笔'
          star.setAttribute('aria-label',star.textContent)
          this.save();this.toolbar()
        })
        toggle('显示收藏画笔','showFavorites')
      }
    }
    if(t===T.Shape)toggle('一笔停顿成形','pauseShape')
    if(t===T.Select)TARGETS.forEach((name,i)=>toggle(name,'targets',i))
    if(t===T.Eraser){
      toggle('仅擦除荧光笔','highlightsOnly')
      toggle('圈选整笔擦除','wholeLoop')
      toggle('自动取消选择','autoReturn')
      toggle('压感橡皮擦','pressureEraser')
      this.range(box,'压感灵敏度',0,100,1,p.sensitivity,v=>p.sensitivity=v,'%')
      inkButton(box,'清空本页笔划',()=>this.clear(true)).className='danger'
    }
    inkButton(box,'完成',()=>this.dismiss(),true)
  }
  palette(slot=-1,selection=false){
    const box=this.dialog('颜色')
    const {prefs:p,pad,tool:t}=this
    let color=selection?pad.selectionColor():p.colors[t]
    const group=inkElement(box,'div','inkChoices inkColors')
    const row=inkElement(box,'div','inkLine')
    const preview=inkElement(row,'i','inkSwatch')
    const hex=inkElement(row,'input','')
    hex.type='text';hex.maxLength=7;hex.placeholder='自动墨色'
    hex.setAttribute('aria-label','十六进制颜色')
    const hsv=new Drawing.InkColor()
    const components=inkElement(box,'div','inkSpectrum')
    const plane=inkElement(components,'div','inkPicker inkSV')
    const strip=inkElement(components,'div','inkPicker inkHue')
    const cursor=inkElement(plane,'i','inkHandle'),marker=inkElement(strip,'i','inkHandle')
    const change=(v,read=true)=>{
      if(read)hsv.readHex(v||(this.dark?'#F2F6F5':'#142523'))
      color=v;hex.value=v;preview.style.setProperty('--dot',v||'var(--ink)')
      plane.style.setProperty('--hue',Drawing.hsvHex(hsv.hue,1,1))
      cursor.style.left=hsv.saturation*100+'%'
      cursor.style.top=(1-hsv.inkValue)*100+'%'
      marker.style.top=(1-hsv.hue/360)*100+'%'
      for(const b of group.children)b.classList.toggle('chosen',b.dataset.color===v)
    }
    const swatches=t===Drawing.Tool.Shape?['','#EF402C','#FFCF08','#61B65D','#43ABE6']:['','#E7A3A5','#DC8889','#9A220C','#FFFFFF']
    for(const c of [...swatches,'#152120','#8E9695','#F6932A','#009980','#009DF6','#2459CA','#6B56BF','#DC60AD','#893027']){
      const b=inkButton(group,c||'自动墨色',()=>change(c),false,c?'':'A')
      b.dataset.color=c
      if(c)inkElement(b,'i','inkSwatch').style.setProperty('--dot',c)
    }
    for(const area of [plane,strip]){
      let pointer
      penEvents(area,(e,pt)=>{
        if(e.type==='pointerdown'&&e.isPrimary)pointer=e.pointerId
        if(e.pointerId!==pointer)return
        if(e.type==='pointerup'||e.type==='pointercancel')pointer=null
        if(e.type==='pointercancel')return
        const unit=v=>Math.max(0,Math.min(1,v))
        const y=1-unit(pt.y/area.clientHeight)
        if(area===strip)hsv.hue=360*y
        else{hsv.inkValue=y;hsv.saturation=unit(pt.x/area.clientWidth)}
        change(Drawing.hsvHex(hsv.hue,hsv.saturation,hsv.inkValue),false)
      })
    }
    change(color)
    hex.oninput=()=>{if(/^#?[a-f0-9]{6}$/i.test(hex.value))change('#'+hex.value.slice(-6).toUpperCase());else if(!hex.value)change('')}
    const apply=v=>{
      if(selection){pad.recolor(v);this.changed()}
      else {p.setColor(t,v,slot);this.save();this.toolbar()}
    }
    const buttons=inkElement(box,'div','inkChoices')
    inkButton(buttons,'吸管取色',()=>{
      this.dismiss()
      this.sampling=apply
      this.sampleHint=inkButton(this.board,'轻点画布取色 · 取消',()=>this.cancelSampling(),true)
      this.sampleHint.classList.add('sampleHint')
      this.showSelection()
    })
    inkButton(buttons,'应用颜色',()=>{
      if(hex.value!==color)return toast('请输入 # 和六位十六进制颜色')
      apply(color);this.dismiss()
    },true)
  }
  cancelSampling(){
    this.sampleHint?.remove()
    this.sampling=null
    this.showSelection()
  }
  textPanel(x,y,draft=''){
    const edit=!!draft,box=this.dialog(edit?'编辑文字':'插入文字')
    const field=inkElement(box,'textarea','')
    field.maxLength=1000;field.placeholder='请输入文字';field.value=draft
    const ok=inkButton(box,'确定',()=>{
      if(!field.value.trim())return
      const {Text,Select}=Drawing.Tool
      this.pad.insertText(field.value,x,y,this.prefs.widths[Text],this.prefs.colors[Text],false,edit)
      this.tool=Select
      this.dismiss();this.toolbar();this.changed()
    },true)
    field.oninput=()=>ok.disabled=!field.value.trim()
    field.oninput()
    field.focus()
  }
  stickers(){
    const box=this.dialog('插入贴纸')
    const group=inkElement(box,'div','inkChoices stickers')
    const colors=['#1AAD82','#EE4759','#F5AD16','#E44880','#2C8BD9','#FA7338']
    const {pad,last}=this
    ;['✓','✗','★','♥','⚑','!','?','①','②','③','重点','易错'].forEach((s,i)=>{
      const c=colors[i%colors.length]
      inkButton(group,s,()=>{
        this.activate(Drawing.Tool.Select)
        pad.insertText(s,last.x<0?pad.width/2:last.x,last.y<0?pad.height/2:last.y,42,c,true,false)
        this.dismiss();this.changed()
      }).style.color=c
    })
  }
  photoPanel(){
    const box=this.dialog('插入图片')
    inkElement(box,'p','','只读入你选择的图片，作为答题纸的一部分。')
    const group=inkElement(box,'div','inkChoices')
    for(const [name,types] of [['相册','image/*'],['文件','.jpg,.jpeg,.png,.webp,.heic,.heif']]){
      const input=inkElement(group,'input','')
      input.type='file';input.accept=types;input.hidden=true
      inkButton(group,name,()=>input.click(),true)
      input.onchange=async()=>{
        const file=input.files[0]
        if(!file||!box.isConnected)return
        const pending=this.dialog('读取图片')
        try{
          if(!file.size||file.size>24*MiB||/svg/i.test(file.type)||/\.svgz?$/i.test(file.name))throw Error()
          const image=new Image()
          image.src=await photoMaterial(file)
          await image.decode()
          if(writing!==this||!pending.isConnected)return
          this.activate(Drawing.Tool.Select)
          this.pad.insertPhoto(image,image.naturalWidth,image.naturalHeight,name==='文件')
          this.dismiss();this.changed()
        }catch{
          if(!pending.isConnected)return
          this.dismiss()
          toast('图片未插入，请选择 24 MiB 以内的照片')
        }
      }
    }
  }
  showSelection(){
    const {selection:menu,pad}=this
    const [l,top,r,b]=pad.selectionFrame()
    menu.hidden=!pad.hasSelection||!!this.sampling||r<0||l>pad.width||b<0||top>pad.height
    if(menu.hidden)return
    const state=[pad.selected.length,this.tintable].join('-')
    if(menu.dataset.state!==state){
      menu.replaceChildren();menu.dataset.state=state
      inkButton(menu,'剪切',()=>{pad.copy();pad.removeSelected();this.changed()})
      inkButton(menu,'复制',()=>{pad.copy();pad.deselect();this.status()})
      if(this.tintable)inkButton(menu,'颜色',()=>this.palette(-1,true))
      inkButton(menu,'调整大小',()=>{
        const box=this.dialog('调整大小')
        let factor=1
        this.range(box,'缩放',20,300,1,100,v=>factor=v/100,'%')
        inkButton(box,'应用',()=>{
          if(pad.resizeSelection(factor,this.prefs.assist&&this.prefs.anchorLock))this.changed()
          this.dismiss()
        },true)
      })
      inkButton(menu,'删除',()=>{pad.removeSelected();this.changed()})
      inkButton(menu,'置顶',()=>{pad.arrange(true);this.changed()})
      inkButton(menu,'置底',()=>{pad.arrange(false);this.changed()})
    }
    menu.style.left=Math.max(4,Math.min(pad.width-menu.offsetWidth-4,(l+r-menu.offsetWidth)/2))+'px'
    menu.style.top=Math.max(4,top>menu.offsetHeight+14?top-menu.offsetHeight-10:Math.min(pad.height-menu.offsetHeight-4,b+10))+'px'
  }
  toggleWheel(){
    if(this.wheel){this.hideWheel();return}
    const {InkWheel,Tool}=Drawing
    const wheel=this.wheel=Object.assign(new InkWheel(),{
      reducedMotion:quietMotion(),
      onTool:t=>this.choose(t),
      onQuick:t=>this.choose(t,true),
      onNib:i=>{this.prefs.nib=i;this.activate(Tool.Pen)},
      onPreset:(t,width)=>{this.prefs.setWidth(t,width);this.activate(t)},
      onGuides:()=>this.guides(),onClear:()=>this.clear(false),onDismiss:()=>this.hideWheel()
    })
    const cover=this.wheelLayer=inkElement(this.board,'div','inkWheelLayer')
    const canvas=this.wheelCanvas=inkElement(cover,'canvas','inkWheel')
    cover.onpointerdown=e=>{if(e.target===cover)wheel.chooseSlot(-1)}
    penEvents(canvas,(e,point)=>wheel.contact({type:e.type,changedTouches:[point],stopPropagation(){}}))
    this.syncWheel()
    wheel.aboutToAppear()
    wheel.ready=true
    this.placeWheel()
    this.toolbar()
  }
  placeWheel(){
    if(!this.wheel)return
    const {fit,WIDTH,HEIGHT,origin}=Drawing
    const {pad:{width:w,height:h},wheel,wheelCanvas:canvas,last}=this
    const scale=fit(w,h),cw=WIDTH*scale,ch=HEIGHT*scale
    Object.assign(canvas.style,{width:cw+'px',height:ch+'px',left:origin(last.x,w,WIDTH,scale)+'px',top:origin(last.y,h,HEIGHT,scale)+'px'})
    Object.assign(wheel,{boardWidth:w,boardHeight:h,ctx:surface(canvas,cw,ch)})
    this.syncWheel()
  }
  syncWheel(){
    if(!this.wheel)return
    const {tool:t,prefs:p,pad,wheel}=this
    Object.assign(wheel,{selected:t,color:p.colors[t]||(this.dark?'#F2F6F5':'#142523'),weight:p.widths[t],
      nib:p.nib,dark:this.dark,canUndo:pad.canUndo,canRedo:pad.canRedo,guides:p.guides})
    wheel.paint()
  }
  hideWheel(){
    if(!this.wheel)return
    this.wheel.aboutToDisappear()
    this.wheelLayer.remove()
    this.wheel=this.wheelCanvas=this.wheelLayer=null
    this.toolbar()
  }
  displayView(active){
    const {pad,board}=this
    const zoom=board.querySelector('.inkZoom')
    zoom.textContent=pad.zoomPercent+'%'
    if(pad.pinchingView)zoom.hidden=false
    for(const x of [false,true]){
      const el=board.querySelector(x?'.horizontal':'.vertical')
      const extent=x?pad.width:pad.height,total=x?pad.scrollWidth:pad.scrollHeight,offset=x?pad.scrollX:pad.scrollY
      if(total<=extent){el.style.opacity=0;continue}
      const size=Math.max(18,(extent-8)*extent/total)
      const pos=Math.min(1,Math.max(0,offset/(total-extent)))
      el.style[x?'left':'top']=4+pos*(extent-8-size)+'px'
      el.style[x?'width':'height']=size+'px'
      if(active)el.style.opacity=.66
    }
    clearTimeout(this.zoomTimer)
    if(!active)this.zoomTimer=setTimeout(()=>{
      zoom.hidden=true
      board.querySelectorAll('.inkThumb').forEach(el=>el.style.opacity=0)
    },480)
    this.showSelection()
  }
  circle(point){
    const circle=this.board.querySelector('.inkCircle')
    circle.hidden=!point
    if(!point)return
    const w=this.prefs.widths[Drawing.Tool.Eraser]
    Object.assign(circle.style,{left:point.x-w/2+'px',top:point.y-w/2+'px',width:w+'px',height:w+'px'})
  }
  releasePressure(){
    this.pressing=this.eraserTip=false
    this.force=0
    clearTimeout(this.hold)
    this.hold=0
    this.circle(null)
  }
  cancelContact(){
    this.contacts.clear()
    this.penId=null
    this.releasePressure()
    this.pad.endStroke()
  }
  contact(e,point){
    if(this.wheel||this.panel||closePrompt)return
    const {pad,prefs:p,tool:t,contacts}=this
    const {Tool:T,isBrush}=Drawing
    const down=e.type==='pointerdown',up=e.type==='pointerup',end=up||e.type==='pointercancel'
    const finger=e.pointerType==='touch',pen=e.pointerType==='pen'
    if(!down&&!contacts.has(point.id))return
    if(down){
      if(finger&&this.penId!=null)return
      if(!finger){
        this.cancelContact()
        this.penId=point.id
        this.eraserTip=pen&&(e.button===5||!!(e.buttons&32))
        this.started=performance.now()
      }else if(pad.slidingView)pad.stopViewMotion()
    }
    contacts.set(point.id,point)
    const event={type:e.type,touches:[...contacts.values()],changedTouches:[point],
      timestamp:e.timeStamp*1e6,sourceTool:finger?'touch':'pen'}
    if(end){
      contacts.delete(point.id)
      if(this.penId===point.id)this.penId=null
    }
    if(this.sampling){
      if(down){
        try{this.sampling(pad.sample(point.x,point.y))}catch{toast('无法读取该位置的颜色')}
        this.cancelSampling()
        this.cancelContact()
      }
      return
    }
    if(finger&&!p.fingers){
      if(down&&contacts.size===1&&!pad.slidingView)this.tapHint=point
      if(contacts.size>1||this.tapHint&&Math.hypot(this.tapHint.x-point.x,this.tapHint.y-point.y)>5)this.tapHint=null
      if(up&&this.tapHint&&!this.hinted&&!pad.count){
        this.hinted=true
        toast('手指可拖动画布，横滑工具栏并点手指图标可开启书写。')
      }
      pad.navigateView(event,frameClock,quietMotion())
      this.displayView(!end||pad.slidingView||pad.draggingView)
      return
    }
    if(finger&&t===T.Select&&pad.hasSelection&&pad.selected[0]?.photo){
      if(pad.pinchPhoto(event))this.changed()
      this.showSelection()
      return
    }
    if(finger&&contacts.size>1)return
    this.last=point
    if(t===T.Text&&!this.eraserTip){
      if(down)this.textPanel(point.x,point.y)
      return
    }
    const force=pen?Math.min(1,point.pressure):0
    if(force>0)this.force=force
    const tool=this.pressing||this.eraserTip?T.Eraser:t
    this.circle(!end&&tool===T.Eraser?point:null)
    if(pad.touch(event,tool,p.widths[tool],p.colors[tool],p,force))this.changed()
    const threshold=.85-.006*p.sensitivity
    if(!end&&pen&&pad.waitingForPressure&&!this.hold&&(down||this.force>=threshold)){
      this.hold=setTimeout(()=>{
        this.hold=0
        if(this.wheel||this.panel||!pad.waitingForPressure||!p.pressureEraser||this.force<threshold||!isBrush(this.tool))return
        this.pressing=true
        this.circle(this.last)
        if(pad.pressureHold(p))this.changed()
      },Math.max(0,360-performance.now()+this.started))
    }
    if(end||(!pad.waitingForPressure&&this.hold))this.releasePressure()
    if(up&&t===T.Eraser&&p.autoReturn)this.activate(p.brush)
    if(pad.hasSelection)this.showSelection()
  }
}
