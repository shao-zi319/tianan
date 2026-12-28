const assert=require('node:assert/strict')
const fs=require('node:fs')
const path=require('node:path')
module.exports=async function checkPersonal(p,click,until,shot){
  const sample=fs.readFileSync(path.join(__dirname,'../tianan-harmonyos/标准题库示例.md'),'utf8')
  const checks=await p.evaluate(async md=>{
    const checks=[]
    for(const bad of [md.replace('### 1.','### 3.'),md.replace('A、C','A'),md.replace('7；12','7'),md+'![](external)']){
      try{personalDocument(bad);checks.push(false)}catch{checks.push(true)}
    }
    const pdf=new File(['%PDF-1.5'], 'a.pdf')
    const txt=new File(['试题'],'a.txt')
    const image=await new Promise(resolve=>document.createElement('canvas').toBlob(resolve))
    const parts=await materials([txt,pdf,new File([image],'p.png',{type:'image/png'})],'说明')
    const content=JSON.parse(paperBody('mock',parts)).messages[1].content
    checks.push(content.map(x=>x.type).join(',')==='text,text,file,image_url')
    for(const args of [[Array(9).fill(txt),''],[[],'字'.repeat(50000)],[[new File(['bad'],'a.pdf')],'']]){
      try{await materials(...args);checks.push(false)}catch{checks.push(true)}
    }
    return checks
  },sample)
  assert.deepEqual(checks,Array(8).fill(true))
  const xml=Buffer.from('<w:document xmlns:w="urn:word"><w:p><w:t>试题正文</w:t></w:p></w:document>')
  const name=Buffer.from('word/document.xml')
  const data=require('node:zlib').deflateRawSync(xml)
  const local=Buffer.alloc(30),central=Buffer.alloc(46),end=Buffer.alloc(22)
  local.writeUInt32LE(0x04034b50);local.writeUInt16LE(8,8);local.writeUInt16LE(name.length,26)
  central.writeUInt32LE(0x02014b50);central.writeUInt16LE(8,10);central.writeUInt32LE(data.length,20)
  central.writeUInt32LE(xml.length,24);central.writeUInt16LE(name.length,28)
  end.writeUInt32LE(0x06054b50);end.writeUInt16LE(1,10);end.writeUInt32LE(30+name.length+data.length,16)
  const doc=Buffer.concat([local,name,data,central,name,end])
  assert.equal(await p.evaluate(bytes=>wordText(Uint8Array.from(bytes).buffer),[...doc]),'试题正文')
  await click('我的')
  await p.locator('header [aria-label="设置"]').click()
  await click('题库上传')
  const mockFile=(source=sample)=>({name:'试卷.md',mimeType:'text/markdown',buffer:Buffer.from(source)})
  const load=async source=>{
    await p.locator('#standardMD').setInputFiles(mockFile(source))
    await until(()=>!busy)
  }
  const before=await p.evaluate(()=>requests.length)
  assert.ok(await p.isDisabled('#generate'))
  await load()
  assert.equal(await p.evaluate(()=>get('papers')[0]?.count),5)
  assert.equal(await p.evaluate(()=>all().length),2)
  assert.equal(await p.evaluate(()=>remoteDirectory.snapshot.banks.length),1)
  await load()
  await p.getByText(/同名且内容相同/).waitFor()
  assert.equal(await p.evaluate(()=>get('papers').length),1)
  await load(sample.replace('### 1.','### 9.'))
  assert.equal(await p.evaluate(()=>get('papers').length),1)
  await p.evaluate(()=>{
    const {id,major}=user
    user.major='another';setDirectory()
    if(get('papers').length||all().some(b=>personalId(b.id)))throw Error('major isolation')
    user.major=major;user.id='another';setDirectory()
    if(get('papers').length||all().some(b=>personalId(b.id)))throw Error('account isolation')
    user.id=id;setDirectory()
    Native.exportPaper=(title,text)=>{window.exported={title,text}}
  })
  await click('重命名')
  await p.fill('#paperRename','我的五题')
  await click('保存名称');await click('导出')
  assert.deepEqual(await p.evaluate(()=>[exported.title,exported.text.startsWith('# 我的五题\n')]),['我的五题',true])
  await p.fill('#localSearch','无匹配')
  assert.equal(await p.locator('#localList .card').count(),0)
  await p.fill('#localSearch','五题')
  await click('练习')
  await click('☆ 收藏')
  await p.locator('.modeTrigger').click();await click('背题')
  assert.equal(await p.locator('#discussion').count(),0)
  await p.locator('.modeTrigger').click();await click('刷题')
  await p.locator('.option').first().click()
  await p.locator('header').getByText('交卷').click()
  await click('确认交卷')
  await p.getByText('练习复盘').waitFor()
  assert.equal(await p.evaluate(()=>logs().length),1)
  await click('返回题库')
  await click('删除');await click('取消')
  assert.equal(await p.evaluate(()=>get('papers').length),1)
  await click('删除');await click('确认删除')
  assert.deepEqual(await p.evaluate(()=>[get('papers'),logs(),get('history'),get('marks'),paperScores(),get('last'),recentReviews.size]),[[],[],[],[],[],'',0])
  assert.equal(await p.evaluate(()=>requests.length),before)
  await p.fill('#notes','模拟材料')
  await click('配置 AI')
  await p.selectOption('#preset','custom')
  await p.fill('#endpoint','https://example.test/v1')
  await p.fill('#model','mock')
  await p.fill('#key','testing-only')
  await click('保存')
  assert.equal(await p.inputValue('#notes'),'模拟材料')
  await p.evaluate(source=>{
    window.paperReply=source
    window.importLog=[]
    Native.cancelAI=id=>window.importStopped=id
    Native.generate=(id,url,key,body)=>{
      importLog.push(JSON.parse(body).messages[1].content)
      if(window.pauseImport){window.importId=id;return}
      setTimeout(()=>receive(id,window.modelStatus||200,JSON.stringify({choices:[{
        message:{content:paperReply},finish_reason:window.truncated?'length':'stop'
      }]})),10)
    }
  },sample)
  const pdf={name:'模拟.pdf',mimeType:'application/pdf',buffer:Buffer.from('%PDF-1.5')}
  const txt={name:'模拟.txt',mimeType:'text/plain',buffer:Buffer.from('测试题')}
  await p.locator('#documents').setInputFiles([pdf,txt,{name:'试题.docx',mimeType:'application/vnd.openxmlformats-officedocument.wordprocessingml.document',buffer:doc}])
  await p.locator('#materialList button').nth(1).click()
  const png=await p.evaluate(()=>document.createElement('canvas').toDataURL().split(',')[1])
  await p.locator('#photos').setInputFiles({name:'模拟.png',mimeType:'image/png',buffer:Buffer.from(png,'base64')})
  assert.equal(await p.locator('#materialList button').count(),3)
  await p.locator('#documents').setInputFiles(Array(6).fill(txt))
  assert.equal(await p.locator('#materialList button').count(),3)
  await shot('upload')
  await p.evaluate(()=>window.pauseImport=true)
  await click('上传并生成题库')
  await until(()=>!!window.importId)
  await p.locator('#loading button').click()
  await until(()=>!busy)
  assert.equal(await p.evaluate(()=>window.importStopped===window.importId),true)
  await p.evaluate(()=>{
    receive(importId,200,JSON.stringify({choices:[{message:{content:paperReply}}]}))
    window.pauseImport=false;window.truncated=true
  })
  const generate=async()=>{
    await p.click('#generate')
    await until(()=>!busy)
  }
  await generate()
  assert.equal(await p.evaluate(()=>get('papers').length),0)
  await p.evaluate(()=>{window.truncated=false;window.modelStatus=415})
  await generate()
  await p.getByText(/当前模型无法处理/).waitFor()
  await p.evaluate(()=>{window.modelStatus=200;window.paperReply=paperReply+'\ntesting-only'})
  await generate()
  await p.getByText(/包含敏感内容/).waitFor()
  assert.equal(await p.evaluate(()=>get('papers').length),0)
  await p.evaluate(source=>window.paperReply=source,sample)
  await generate()
  assert.equal(await p.evaluate(()=>get('papers').length),1)
  assert.deepEqual(await p.evaluate(()=>importLog[0].map(x=>x.type)),['text','file','text','image_url'])
  assert.equal(await p.evaluate(()=>JSON.stringify(importLog).includes('模拟.pdf')),false)
  assert.equal(await p.evaluate(()=>requests.length),before)
  await p.evaluate(()=>{
    const original=get('papers')[0]
    const duplicate=storePaper(paperReply.replace('某样品','某一份样品'))
    if(!duplicate.title.endsWith('（2）'))throw Error('duplicate naming')
    removePaper(duplicate)
    const save=Native.saveStudy
    let failed=false
    try{
      Native.saveStudy=(name,text)=>name===personal('papers')?false:save(name,text)
      storePaper(paperReply.replace('定量分析','另一标题'),original)
    }catch{failed=true}
    finally{Native.saveStudy=save}
    if(!failed||readPersonal(original).title!==original.title)throw Error('index rollback')
    removePaper(original)
    Native.save(aiKey(),'')
    delete Native.generate;delete Native.exportPaper
    session=null;clearNavigation();home()
  })
  console.log('PASS offline Markdown, isolation, export, rollback, AI import, DOCX, images, PDF, limits, cancellation, local deletion')
}
