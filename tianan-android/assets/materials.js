'use strict'
const KiB=1024,MiB=1024*KiB
function requirePaper(ok,message){
  if(!ok)throw new ReviewError(message)
}
function decodeMaterial(bytes){
  try{return new TextDecoder('utf-8',{fatal:true}).decode(bytes)}
  catch{throw new ReviewError('请使用 UTF-8 文本。')}
}
// Only read the main Word XML part. Never resolve external relationships.
async function wordText(buffer){
  const view=new DataView(buffer)
  const u16=i=>view.getUint16(i,true), u32=i=>view.getUint32(i,true)
  const invalid='DOCX 文件损坏或不受支持，请转为 PDF。'
  let end=buffer.byteLength-22
  while(end>=0&&u32(end)!==0x06054b50)end--
  requirePaper(end>=0&&u16(end+10)<=4096,invalid)
  let ptr=u32(end+16)
  for(let n=0;n<u16(end+10);n++){
    requirePaper(u32(ptr)===0x02014b50,invalid)
    const start=u32(ptr+42),size=u32(ptr+20),expected=u32(ptr+24),method=u16(ptr+10)
    const name=decodeMaterial(buffer.slice(ptr+46,ptr+46+u16(ptr+28)))
    ptr+=46+u16(ptr+28)+u16(ptr+30)+u16(ptr+32)
    if(name!=='word/document.xml')continue
    requirePaper(u32(start)===0x04034b50&&!(u16(start+6)&1)&&[0,8].includes(method)&&expected<=4*MiB,invalid)
    const pos=start+30+u16(start+26)+u16(start+28)
    requirePaper(pos+size<=end,invalid)
    let stream=new Blob([buffer.slice(pos,pos+size)]).stream()
    if(method===8)stream=stream.pipeThrough(new DecompressionStream('deflate-raw'))
    const reader=stream.getReader(),data=new Uint8Array(expected)
    let length=0
    while(true){
      const {done,value}=await reader.read()
      if(done)break
      if(length+value.length>expected){await reader.cancel();throw new ReviewError(invalid)}
      data.set(value,length);length+=value.length
    }
    const source=decodeMaterial(data)
    requirePaper(length===expected&&!/<!DOCTYPE|<!ENTITY/i.test(source),invalid)
    const xml=new DOMParser().parseFromString(source,'application/xml')
    requirePaper(!xml.querySelector('parsererror'),invalid)
    const parts=[]
    for(const node of xml.getElementsByTagName('*')){
      requirePaper(!['drawing','pict','object','oMath','oMathPara','altChunk'].includes(node.localName),'DOCX 含图像、附件或公式，请改用 PDF 或照片。')
      if(node.localName==='t')parts.push(node.textContent)
      if(['p','br','tab'].includes(node.localName))parts.push('\n')
    }
    return parts.join('').trim()
  }
  throw new ReviewError(invalid)
}
async function photoMaterial(file){
  const img=await createImageBitmap(file)
  try{
    const canvas=document.createElement('canvas')
    const ratio=Math.min(1,2048/Math.max(img.width,img.height))
    canvas.width=Math.max(1,Math.round(img.width*ratio))
    canvas.height=Math.max(1,Math.round(img.height*ratio))
    const ctx=canvas.getContext('2d')
    ctx.fillStyle='white';ctx.fillRect(0,0,canvas.width,canvas.height)
    ctx.drawImage(img,0,0,canvas.width,canvas.height)
    return canvas.toDataURL('image/jpeg',.88)
  }finally{img.close()}
}
async function materials(files,pasted,active=()=>true){
  requirePaper(files.length<=8,'每次最多选择 8 个附件。')
  let bytes=0,textSize=0
  const result=[]
  function addText(data){
    textSize+=new TextEncoder().encode(data).length
    requirePaper(data.trim()&&textSize<=128*KiB,'请检查空文件，文字总量不可超过 128 KiB。')
    result.push({kind:'text',data})
  }
  if(pasted.trim())addText(pasted.trim())
  for(const file of files){
    requirePaper(active(),'已取消，未添加试卷。')
    requirePaper(file.size>0&&file.size<=32*MiB,'附件为空或大于 32 MiB。')
    const ext=file.name.toLowerCase().split('.').pop()
    if(/^image\/(png|jpeg|webp|heic|heif)$/i.test(file.type)){
      const data=await photoMaterial(file)
      bytes+=Math.ceil(data.split(',')[1].length*3/4)
      result.push({kind:'image',data})
    }else if(ext==='pdf'){
      bytes+=file.size
      requirePaper(bytes<=8*MiB&&await file.slice(0,5).text()==='%PDF-','请检查 PDF 格式和大小。')
      const data=await new Promise((resolve,reject)=>{
        const r=new FileReader()
        r.onload=()=>resolve('data:application/pdf;base64,'+r.result.split(',')[1])
        r.onerror=reject
        r.readAsDataURL(file)
      })
      result.push({kind:'pdf',data})
    }else if(ext==='docx'){
      bytes+=file.size
      requirePaper(bytes<=8*MiB,'照片与文档合计不能超过 8 MiB。')
      addText(await wordText(await file.arrayBuffer()))
    }else{
      requirePaper(['txt','md','csv','json'].includes(ext)&&file.size<=128*KiB,'请检查文本格式与大小。')
      addText(decodeMaterial(await file.arrayBuffer()))
    }
    requirePaper(bytes<=8*MiB,'压缩后的照片与文档合计不能超过 8 MiB。')
  }
  return result
}
