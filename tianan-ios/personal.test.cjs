const assert=require('node:assert/strict')
const fs=require('node:fs')
const path=require('node:path')
module.exports=async function checkPersonal(p,click,until){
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
  await click('个人题库')
  await click('题库上传')
  await p.fill('#pasted',sample)
  await click('导入标准 MD')
  await p.locator('#localSearch').waitFor()
  assert.equal(await p.evaluate(()=>localItems()[0].count),5)
  await p.evaluate(()=>{
    const major=user.major
    user.major='other'
    if(localItems().length)throw Error('scope')
    user.major=major
    window.beforeRequests=requests.length
    Native.exportPaper=md=>window.exported=md
  })
  await click('管理')
  await p.fill('#localTitle','我的五题')
  await click('保存名称')
  await click('管理')
  await click('导出 Markdown')
  assert.match(await p.evaluate(()=>exported),/^# 我的五题\n/)
  await click('‹ 返回')
  await click('背题')
  assert.equal(await p.getByText('题目评论区',{exact:true}).count(),0)
  await click('刷题')
  await p.locator('.option').first().click()
  await click('☆ 收藏')
  await p.locator('header').getByText('交卷',{exact:true}).click()
  await click('确认交卷')
  await p.getByText('练习结果').waitFor()
  assert.equal(await p.evaluate(()=>requests.length-beforeRequests),0)
  assert.equal(await p.evaluate(()=>logs()[0].bankId===localItems()[0].id),true)
  await click('‹ 返回')
  await click('管理')
  await click('删除试卷')
  await click('确认删除')
  await p.locator('#localSearch').waitFor()
  assert.deepEqual(await p.evaluate(()=>[localItems(),logs(),get('marks'),paperScores()]),[[],[],[],[]])
  await p.evaluate(md=>{
    window.oldRequest=Native.request
    window.responseMode='length'
    Native.save(aiKey(),JSON.stringify({model:'mock',endpoint:'https://example.test/v1/chat/completions',key:'dummy'}))
    Native.cancelAI=id=>window.cancelId=id
    Native.request=(id,url,key,body,ai)=>{
      if(!ai||JSON.parse(body).messages[1].content!=='试题材料')throw Error('unexpected request')
      window.lastId=id
      if(responseMode!=='wait')receive(id,200,JSON.stringify({choices:[{finish_reason:responseMode,message:{content:md}}]}))
    }
  },sample)
  await click('题库上传')
  await p.fill('#pasted','试题材料')
  for(const mode of ['length','wait','stop']){
    await p.evaluate(mode=>window.responseMode=mode,mode)
    await click('上传并生成题库')
    await click('确认发送')
    if(mode==='wait'){
      await p.locator('#loading button').click()
      assert.ok(await p.evaluate(()=>cancelId===lastId))
      await p.evaluate(()=>receive(lastId,200,'{}'))
    }
    await until(()=>!busy)
    assert.equal(await p.evaluate(()=>localItems().length),mode==='stop'?1:0)
  }
  await p.evaluate(()=>{
    Native.request=oldRequest
    Native.save(aiKey(),'')
    home()
  })
  console.log('PASS private papers, 5 types, attachment limits, DOCX, media, cancel, truncation, export, records, isolation')
}
