'use strict'
async function validPicture(a,data){
  if(!data||data.length!==4*Math.ceil(a.size/3))return false
  try{
    const raw=atob(data)
    if(raw.length!==a.size)return false
    const bytes=Uint8Array.from(raw,c=>c.charCodeAt(0))
    const digest=await crypto.subtle.digest('SHA-256',bytes)
    return Array.from(new Uint8Array(digest),v=>v.toString(16).padStart(2,'0')).join('')===a.sha256
  }catch{return false}
}
function pictureKey(a){return 'image_'+a.sha256}
function pictureURL(a){
  const data=Native.loadStudy(pictureKey(a))
  return data?'data:'+a.mime+';base64,'+data:''
}
async function fetchPicture(path,body,retry=0){
  try{return await post(path,token,body)}
  catch(e){
    if(e.code!==2007||retry>=3)throw e
    await new Promise(resolve=>setTimeout(resolve,500*(retry+1)))
    return fetchPicture(path,body,retry+1)
  }
}
async function ensurePicture(a,scope){
  const key=pictureKey(a)
  if(!await validPicture(a,Native.loadStudy(key))){
    const out=await fetchPicture(scope.parent?'admin/image/read':'banks/image',JSON.stringify({...scope,imageId:a.id}))
    if(!await validPicture(a,out.bytes))throw new ApiError(5003,'图片校验失败，请重试')
    if(!Native.saveStudy(key,out.bytes))throw new ApiError(5004,'无法保存题图，请检查存储空间')
  }
}
async function syncPictures(bank,item){
  const images=new Map()
  for(const q of bank.questions)for(const a of q.stemImages||[])images.set(a.id,a)
  const list=Array.from(images.values())
  let done=0
  const worker=async()=>{
    while(list.length){
      const a=list.shift()
      loadingStatus('正在校验题图 '+done+' / '+images.size)
      await ensurePicture(a,{id:item.id,code:item.code,version:item.version})
      done++
    }
  }
  try{await Promise.all([worker(),worker()])}finally{list.length=0}
}
function illustrated(q){
  if(!q.stemImages?.length)return markdown(displayStem(q),'stem')
  return stemBlocks(q).map(({text,asset})=>{
    if(!asset)return markdown(text,'stem')
    const url=pictureURL(asset)
    return url?'<img class="stemPicture" tabindex="0" role="button" alt="'+esc(asset.alt||text)+'，点击放大" src="'+esc(url)+'">':
      '<small>缺少题图，请联网重新打开原卷</small>'
  }).join('')
}
function openPicture(target){
  enlargePicture(target.src)
  const preview=target.closest('.inkPreview')
  if(!preview)return
  const viewer=document.querySelector('.pictureViewer[open]')
  const image=viewer.querySelector('img')
  image.alt='手写答案，点击切换缩放'
  if(!target.classList.contains('darkInk'))return
  const light=preview.querySelector('.lightInk')
  if(!light||light.src===target.src)return
  // Keep authored colours intact. White paper makes dark custom ink legible in night mode.
  const toggle=document.createElement('button')
  toggle.type='button'
  toggle.className='sheetTone'
  toggle.textContent='查看白底原图'
  viewer.classList.add('darkSheet')
  toggle.onclick=()=>{
    const dark=viewer.classList.toggle('darkSheet')
    image.src=dark?target.src:light.src
    toggle.textContent=dark?'查看白底原图':'恢复深色预览'
  }
  viewer.insertBefore(toggle,image)
}
document.addEventListener('click',e=>{
  if(e.target.matches('img.stemPicture'))openPicture(e.target)
})
document.addEventListener('keydown',e=>{
  if((e.key==='Enter'||e.key===' ')&&e.target.matches('img.stemPicture')){
    e.preventDefault()
    openPicture(e.target)
  }
})
function attachPictures(q,scope,changed){
  return pictureEditor($('pictures'),$('stem'),q,{
    report:toast,changed,
    source:async a=>{
      await ensurePicture(a,scope)
      changed()
      return pictureURL(a)
    },
    upload:async file=>{
      const content=await new Promise((resolve,reject)=>{
        const reader=new FileReader()
        reader.onload=()=>resolve(reader.result.split(',')[1])
        reader.onerror=reject
        reader.readAsDataURL(file)
      })
      const info=await post('admin/image/upload',token,JSON.stringify({...scope,content}))
      await ensurePicture(info,scope)
      return info
    }
  })
}
// Route an album selection to the system Photo Picker and a file selection
// to the document provider. Both reuse the shared upload and validation code.
function androidPictureButtons(root,input){
  const row=document.createElement('div')
  row.className='row'
  input.hidden=true
  for(const [label,accept] of [['相册','image/png,image/jpeg,image/webp'],['文件','.png,.jpg,.jpeg,.webp']]){
    const button=document.createElement('button')
    button.type='button';button.textContent=label;button.className='chosen'
    button.onclick=()=>{input.accept=accept;input.click()}
    row.append(button)
  }
  root.append(input,row)
}
