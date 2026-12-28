'use strict'
// Shared by the local operator console and the packaged Android editor.
async function preparePicture(file){
  if(!['image/png','image/jpeg','image/webp'].includes(file.type)||file.size>32*1024*1024)
    throw Error('请选择 32 MiB 以内的 PNG、JPEG、WebP 图片')
  const limit=2048*1024
  if(file.size<=limit)return file
  const bitmap=await createImageBitmap(file)
  try{
    const canvas=document.createElement('canvas')
    const ctx=canvas.getContext('2d')
    for(const edge of [2048,1600,1280]){
      const scale=Math.min(1,edge/Math.max(bitmap.width,bitmap.height))
      canvas.width=Math.max(1,Math.round(bitmap.width*scale))
      canvas.height=Math.max(1,Math.round(bitmap.height*scale))
      ctx.fillStyle='white'
      ctx.fillRect(0,0,canvas.width,canvas.height)
      ctx.drawImage(bitmap,0,0,canvas.width,canvas.height)
      const result=await new Promise(resolve=>canvas.toBlob(resolve,'image/jpeg',.92))
      if(result&&result.size<=limit)return result
    }
    throw Error('压缩后仍超过 2 MiB，请先裁剪图片')
  }finally{bitmap.close()}
}

function enlargePicture(src){
  const viewer=document.createElement('dialog'),img=new Image(),close=document.createElement('button')
  viewer.className='pictureViewer'
  close.type='button'
  close.textContent='关闭'
  close.onclick=()=>viewer.close()
  viewer.onclose=()=>viewer.remove()
  img.src=src
  img.alt='题干图片，点击切换原图'
  img.onclick=()=>img.classList.toggle('zoomed')
  viewer.append(close,img)
  document.body.append(viewer)
  viewer.showModal()
}

function pictureEditor(root,stem,q,{upload,source,changed,report}){
  const list=(q.stemImages||[]).slice()
  let working=false
  function update(){
    if(list.length)q.stemImages=list.slice()
    else delete q.stemImages
    changed()
    draw()
  }
  function draw(){
    root.replaceChildren()
    const label=document.createElement('small')
    label.textContent='题图 '+list.length+' / 6 · 默认排在题干下方，点击插入可放在光标处'
    root.append(label)
    function pick(index){
      const input=document.createElement('input')
      input.type='file'
      input.accept='image/png,image/jpeg,image/webp'
      input.multiple=index===-1
      input.disabled=working
      input.onchange=async()=>{
        const files=Array.from(input.files)
        if(index===-1&&files.length+list.length>6){report('每题最多 6 张图');return}
        if(!files.length||working)return
        working=true
        draw()
        try{
          for(const file of files){
            const a=await upload(await preparePicture(file))
            if(!root.isConnected)return
            if(index===-1)list.push(a)
            else list[index]=a
            update()
          }
        }catch(e){report(e.message||'图片上传失败')}
        finally{working=false;draw()}
      }
      return input
    }
    if(working)label.textContent='正在处理图片，请稍候…'
    else if(list.length<6)androidPictureButtons(root,pick(-1))
    list.forEach((a,i)=>{
      const row=document.createElement('div'),img=new Image()
      img.alt='图 '+(i+1)
      row.className='pictureRow'
      row.append(img)
      source(a).then(url=>{
        if(!row.isConnected)return
        img.src=url
        img.onclick=()=>enlargePicture(url)
      }).catch(e=>{if(row.isConnected)report(e.message)})
      function action(label,fn){
        const b=document.createElement('button')
        b.textContent=label
        b.type='button'
        b.disabled=working
        b.onclick=fn
        row.append(b)
      }
      action('插入',()=>{
        stem.setRangeText('\n{{img:'+(i+1)+'}}\n',stem.selectionStart,stem.selectionEnd,'end')
        stem.focus()
        stem.dispatchEvent(new Event('input'))
      })
      if(i)action('前移',()=>{[list[i-1],list[i]]=[list[i],list[i-1]];update()})
      action('替换',()=>pick(i).click())
      action('删除',()=>{
        list.splice(i,1)
        stem.value=stem.value.replace(/\{\{img:([1-6])\}\}/g,(s,n)=>+n===i+1?'':+n>i+1?'{{img:'+(+n-1)+'}}':s)
        update()
      })
      root.append(row)
    })
  }
  draw()
  return ()=>working
}
