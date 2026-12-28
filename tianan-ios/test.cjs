const {chromium,webkit}=require('playwright'),assert=require('node:assert/strict'),path=require('node:path')
async function checkMarkdown(browser){
 const raw=path.resolve(__dirname,'../tianan-harmonyos/entry/src/main/resources/rawfile')
 const read=require('node:fs').readFileSync
 for(const file of ['marked.js','reviewMath.js','review.css']){
   assert.deepEqual(read(path.join(raw,file)),read(path.join(__dirname,'Web',file)),file)
 }
 const view=await browser.newPage({viewport:{width:320,height:640}})
 await view.goto(require('node:url').pathToFileURL(path.join(raw,'review.html')).href)
 const md=[
   '## 解题思路','**计算** $x_1+x_2$，==注意==，<span style="color:#b90">代入</span>',
   '$$','\\frac{1}{2} = 50\\%','$$','',
   '|公式|类型|备注|答案|单位|来源|','|---|---|---|---:|---|---|',
   '|\\(a^2\\)|面积|正方形|4|cm²|题干|','',
   '- *斜体* 和 ~~删除~~','  - `$x$`','',
   '<img src=x onerror="alert(1)"> [说明](javascript:void(0)) ![图](remote.png)',
   '','<span style="color:red;display:none">保留内容</span>'
 ].join('\n')
 const height=await view.evaluate(text=>paint(text,true),md)
 assert.ok(height>100)
 assert.equal(await view.locator('.dark h2').innerText(),'解题思路')
 assert.equal(await view.locator('.katex').count(),3)
 assert.equal(await view.locator('.katex-display').count(),1)
 assert.equal(await view.locator('li li code').innerText(),'$x$')
 assert.equal(await view.locator('mark').innerText(),'注意')
 assert.equal(await view.locator('span[style*="color"]').first().evaluate(n=>n.style.color),'rgb(187, 153, 0)')
 assert.equal(await view.locator('#content img,#content a,#content script,[onerror],[style*="display: none"]').count(),0)
 assert.ok(await view.locator('.md-table').evaluate(n=>n.scrollWidth>n.clientWidth))
 assert.ok(await view.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
 await view.evaluate(()=>paint('价格 $5 和 $10，$\\unknowncommand{x}$',false))
 assert.equal(await view.locator('#content').innerText(),'价格 $5 和 $10，$\\unknowncommand{x}$')
 assert.equal(await view.locator('.dark,table,.katex').count(),0)
 await view.close()
}
;(async()=>{
 const browser=process.env.EDGE?await chromium.launch({channel:'msedge',headless:true}):await webkit.launch({headless:true})
 try{
 await checkMarkdown(browser)
 const local=await browser.newPage({viewport:{width:320,height:640}})
 const failures=[]
 local.on('pageerror',err=>failures.push(err.message))
 await local.addInitScript(()=>{
   const values=new Map()
   window.prompt=(label,json)=>{
     if(label!=='tianan.local')throw Error('Unexpected prompt')
     const [op,k,v]=JSON.parse(json)
     if(op==='saveStudy'){values.set(k,v);return '1'}
     return values.get(k)||''
   }
   window.webkit={messageHandlers:{tianan:{postMessage:m=>{
     if(m.op==='request')setTimeout(()=>receive(m.id,-2,''),0)
   }}}}
 })
 await local.goto(require('node:url').pathToFileURL(path.join(__dirname,'Web/index.html')).href)
 assert.match(await local.locator('body').innerText(),/登录/)
 assert.deepEqual(await local.evaluate(async()=>{
   write('test',{ok:true})
   const status=await post('catalog','').catch(e=>e.code)
   return [read('test',{}).ok,status,document.body.scrollWidth<=innerWidth]
 }),[true,5002,true])
 assert.deepEqual(failures,[])
 await local.close()
 const p=await browser.newPage({viewport:{width:375,height:790},isMobile:true,hasTouch:true})
 async function until(check){
   for(let i=0;i<100;i++){
     if(await p.evaluate(check))return
     await new Promise(done=>setTimeout(done,40))
   }
   assert.fail(String(check))
 }
 p.setDefaultTimeout(5000)
 const errors=[]
 p.on('pageerror',e=>{errors.push(e.message);console.error(e)})
 p.on('dialog',d=>{errors.push('Unexpected system dialog: '+d.message());d.dismiss()})
 await p.route('**/*',r=>r.request().url().startsWith('blob:')?r.continue():r.fulfill({path:path.join(__dirname,'Web',new URL(r.request().url()).pathname.slice(1))}))
 await p.addInitScript(()=>{
   const school='S000001',major=school+'-M000001',termCode=major+'-TG41',code='C000001'
   const user={username:'测试账号',role:'admin',id:'1'.repeat(32),active:true,school,major}
   const schools=[{code:school,name:'大学',majors:[{code:major,name:'专业'}]}]
   const item={id:'bank',title:'数学卷',version:'v1',count:5,canPractice:true,code:code+'-P000001'}
   const courses=[{name:'数学',code,major,majorName:'专业',termCode,termName:'大四 · 第一学期',banks:[item]}]
   const shared=[...courses,{...courses[0],termCode:major+'-TALL',termName:'不限学期'}]
   window.Native={loadStudy:k=>localStorage[k]||"",saveStudy:(k,v)=>{localStorage[k]=v;return true},
     read:k=>localStorage[k]||'',save:(k,v)=>{localStorage[k]=v;return true},hash:()=>'a'.repeat(64),
     request(id,url,key,body){
       window.requests=(window.requests||[]).concat(url)
       if(url==='banks/practice'){
         window.starts=(window.starts||[]).concat(JSON.parse(body).items)
       }else if(url.startsWith('banks/')&&JSON.parse(body).code!==item.code)throw Error('Wrong paper code')
       const data={'account/login':{token:'a'.repeat(64)},'account/me':{user,schools},catalog:{user,courses:shared},
         'banks/open':{bank:{...parsePaper(PAPER_SAMPLE),...item}},'banks/comments':{items:[
           {id:7,author:'测试',content:'**方法** $x^2$，==先平方==',likes:0},
           ...window['banks/reply']?[{id:8,author:'同学',content:window['banks/reply'].content,likes:0,isReply:true,replyAuthor:'测试',replyPreview:'**方法** $x^2$，==先平方=='}]:[],
           ...window['banks/publish']?[{id:9,author:'同学',content:window['banks/publish'].content,likes:0}]:[]
         ]},
         'banks/publish':{},'banks/reply':{},'banks/deletecomment':{},
         'banks/practice':{},'admin/library':{courses,schools,folders:[],trash:[{code:'C000002',name:'历史',parent:''}]},
         'admin/user/delete':{},'admin/folder':{code:'C000002'},
         'admin/users':{users:[{...user,visible:['*'],practice:['*']}],total:1,pageSize:20,
           recent:{[user.id]:[{course:'数学',title:item.title,bank:item.id,at:Date.now()}]}}}
       if(['banks/publish','banks/reply','banks/deletecomment','admin/folder','admin/user/delete'].includes(url))window[url]=JSON.parse(body)
       if(!data[url])throw Error(url)
       setTimeout(()=>receive(id,200,JSON.stringify({code:0,message:'ok',data:data[url]})),5)
     }
   }
 })
 await p.goto('https://tianan.example.invalid/index.html')
 const click=t=>p.getByText(t,{exact:true}).first().click()
 const shot=async name=>{if(process.env.SNAP){await p.waitForTimeout(380);await p.screenshot({path:'build/'+name+'.png'})}}
 try{
 await shot('login')
 await p.fill('#name','test');await p.fill('#pass','testpass');await click('登录')
 await p.getByText('按科目练习').waitFor()
 await shot('home')
 await require('./personal.test.cjs')(p,click,until)
 await click('题库')
 assert.equal(await p.evaluate(()=>dir.snapshot.banks.length),1)
 assert.equal(await p.evaluate(()=>all().length),2)
 assert.equal(await p.evaluate(()=>dir.placements.length),2)
 await p.fill('#search','C000001-P000001')
 assert.equal(await p.locator('#list .tile').count(),2)
 await click('数学');await click('数学卷')
 await p.locator('.paper section').waitFor()
 await shot('quiz')
 const swipe=async(x1,x2)=>{
   await p.evaluate(([x1,x2])=>{
     const root=app.querySelector('.paper section')
     for(const [name,x] of [['touchstart',x1],['touchmove',x2],['touchend',x2]]){
       const t={identifier:1,target:root,clientX:x,clientY:250}
       root.dispatchEvent(Object.assign(new Event(name,{bubbles:true}),{touches:name==='touchend'?[]:[t],changedTouches:[t]}))
     }
   },[x1,x2])
 }
 await swipe(260,190)
 assert.equal(await p.evaluate(()=>session.index),1)
 await swipe(120,230)
 assert.equal(await p.evaluate(()=>session.index),0)
 await click('☆ 收藏')
 await p.locator('header button').last().click()
 await shot('confirm')
 assert.match(await p.innerText('#promptCount'),/5 题未答/)
 await click('跳到首道未答题')
 assert.equal(await p.evaluate(()=>session.index),0)
 await p.locator('.option').first().click()
 await click('下一题')
 await p.locator('.option').first().click();await p.locator('.option').last().click()
 await click('下一题');await p.locator('.option').first().click()
 await click('下一题');await p.locator('.blank').first().fill('6');await p.locator('.blank').last().fill('9')
 await click('下一题');await p.setViewportSize({width:820,height:1080})
 await click('手写作答')
 const canvas=p.locator('.inkBoard canvas')
 await canvas.scrollIntoViewIfNeeded()
 const rect=await canvas.boundingBox()
 async function write(){
   await p.mouse.move(rect.x+20,rect.y+20)
   await p.mouse.down()
   await p.mouse.move(rect.x+130,rect.y+120,{steps:10})
   await p.mouse.up()
 }
 await write()
 const count=()=>p.evaluate(()=>session.answers[session.index].ink.length)
 assert.equal(await count(),1)
 await click('撤销')
 assert.equal(await count(),0)
 await click('重做')
 assert.equal(await count(),1)
 await p.evaluate(()=>pencilGesture('tap'))
 assert.equal(await p.locator('.inkTools button[aria-pressed=true]').allTextContents().then(a=>a.includes('橡皮')),true)
 await write()
 assert.equal(await count(),0)
 await p.evaluate(()=>{pencilGesture('tap');pencilGesture('squeeze')})
 await click('铅笔')
 await p.evaluate(()=>pencilGesture('squeeze'))
 assert.ok(await p.locator('.inkWheel').isHidden())
 await click('全屏手写')
 assert.equal(await p.locator('.inkFull').count(),1)
 await p.evaluate(()=>back())
 await canvas.scrollIntoViewIfNeeded()
 Object.assign(rect,await canvas.boundingBox())
 await write()
 assert.equal(await p.evaluate(()=>session.answers.at(-1).ink[0].tool),'铅笔')
 await p.evaluate(()=>pencilGesture('squeeze'))
 await click('压感擦除')
 await p.evaluate(()=>pencilGesture('squeeze'))
 await canvas.evaluate(async c=>{
   const r=c.getBoundingClientRect()
   function emit(type,pressure){
     c.dispatchEvent(new PointerEvent(type,{pointerId:38,pointerType:'pen',pressure,clientX:r.x+20,clientY:r.y+20,button:0}))
   }
   emit('pointerdown',.1);emit('pointermove',.9)
   await new Promise(resolve=>setTimeout(resolve,430))
   emit('pointerup',0)
 })
 assert.equal(await count(),0)
 await click('撤销')
 assert.equal(await count(),1)
 await p.setViewportSize({width:375,height:790})
 await p.evaluate(()=>quiz())
 assert.equal(await count(),1)
 assert.ok(await canvas.isVisible())
 await p.fill('#written','可以被2整除');await p.locator('footer button').last().click()
 await click('确认交卷')
 await p.getByText('练习结果').waitFor()
 assert.equal(await p.evaluate(()=>logs()[0].answers.at(-1).ink.length),1)
 assert.equal(await p.evaluate(()=>logs()[0].correct),3.5)
 assert.equal(await p.evaluate(()=>get('marks').length),3)
 assert.equal(await p.locator('.numbers .fallback').count(),1)
 assert.equal(await p.evaluate(()=>previousScore(paperScores(),all()[0])),'上次 70 分 · 答对 3.5 / 5 题')
 await click('查看解析')
 assert.equal(await p.locator('#solution .reference .optionText').textContent(),'2')
 assert.equal(await p.locator('#solution .analysis strong').innerText(),'加法')
 assert.equal(await p.locator('#solution mark').innerText(),'B')
 assert.equal(await p.locator('#solution .katex').count(),1)
 assert.equal(await p.locator('#solution tbody tr').count(),2)
 assert.equal(await p.locator('#solution td span').evaluate(n=>n.style.color),'rgb(22, 133, 99)')
 await click('题目评论区')
 assert.equal(await p.locator('.commentBody strong').innerText(),'方法')
 assert.equal(await p.locator('.commentBody .katex').count(),1)
 const message='**补充**\n\n|代入|结果|\n|---|---|\n|$x=2$|<font color="red">4</font>|'
 await click('回复')
 assert.equal(await p.locator('#replyQuote mark').innerText(),'先平方')
 await p.fill('#reply',message)
 await click('预览')
 assert.equal(await p.locator('#draftPreview table .katex').count(),1)
 assert.equal(await p.locator('#draftLength').innerText(),String(message.length))
 await click('发布回复')
 await p.locator('.commentBody table').waitFor()
 assert.equal(await p.evaluate(()=>window['banks/reply'].content),message)
 assert.equal(await p.locator('.commentBody td [style*="color"]').innerText(),'4')
 assert.equal(await p.locator('.card .commentQuote strong').innerText(),'方法')
 await shot('markdown-comments')
 const rootText='==验证== $2^2=4$\n\n<img src=x onerror="alert(1)">'
 await p.fill('#reply',rootText);await click('预览')
 assert.equal(await p.locator('#draftPreview img').count(),0)
 await click('收起预览')
 assert.equal(await p.inputValue('#reply'),rootText)
 await click('发表评论')
 await p.locator('.commentBody mark').filter({hasText:'验证'}).waitFor()
 assert.equal(await p.evaluate(()=>window['banks/publish'].content),rootText)
 assert.equal(await p.locator('.commentBody img').count(),0)
 assert.equal(await p.evaluate(()=>window['banks/reply'].comment),7)
 await click('删除');await p.locator('#accept').click();await until(()=>window['banks/deletecomment']?.comment===7)
 await click('‹ 返回');await click('‹ 返回')
 await click('‹ 返回');await click('我的');await click('错题本');await p.locator('.tile').first().click()
 assert.equal(await p.evaluate(()=>session.bank.questions.length),2)
 await p.locator('#cardToggle').click()
 await p.locator('aside .current').waitFor()
 await shot('card')
 await p.evaluate(()=>back())
 await p.locator('aside').waitFor({state:'hidden'})
 await click('‹ 返回')
 await p.evaluate(()=>back())
 await until(()=>!busy)
 assert.equal(await p.evaluate(()=>current===quiz),true)
 await click('‹ 返回');await click('放弃练习')
 await click('‹ 返回');await click('后台管理');await click('账号管理')
 assert.deepEqual(await p.evaluate(()=>window.starts.map(s=>s.code)),['C000001-P000001'])
 const card=p.locator('.user-card')
 const height=await card.evaluate(el=>{
   const before=el.cloneNode(true)
   before.className='tile'
   before.querySelector('.recent').remove()
   el.after(before)
   const h=before.offsetHeight
   before.remove()
   return h
 })
 assert.equal(await card.evaluate(el=>el.offsetHeight),height)
 assert.ok((await card.locator('.recent').boundingBox()).x>(await card.locator('strong').boundingBox()).x)
 await card.getByText('数学卷 · 数学').click()
 await p.getByText('最近练习的题库').waitFor()
 await p.getByText(/开始练习/).waitFor()
 assert.equal(await p.getByText('删除账号').count(),0)
 await p.evaluate(()=>editUser({...user,id:'2'.repeat(32),role:'user',revision:3,visible:[],practice:[]},adminHome))
 await click('删除账号');await click('取消')
 assert.equal(await p.evaluate(()=>window['admin/user/delete']),undefined)
 await click('删除账号');await click('确认删除账号')
 await click('回收站');await click('立即删除');await p.keyboard.press('Escape')
 assert.equal(await p.evaluate(()=>window['admin/folder']),undefined)
 await click('恢复');await p.locator('#accept').click()
 await until(()=>!busy&&window['admin/folder']?.action==='restoreCourse')
 assert.deepEqual(await p.evaluate(()=>window['admin/user/delete']),{id:'2'.repeat(32),revision:3,confirm:true})
 await click('‹ 返回');await click('账号管理');await click('新增')
 await p.waitForSelector('#role')
 await p.evaluate(()=>{
   const h=get('history')
   h[0].bankCode=user.major+'-T20261-C000002-P000003'
   put('history',h)
 })
 await p.reload();await click('我的')
 assert.equal(await p.evaluate(()=>window.requests?.length||0),0)
 assert.equal(await p.evaluate(()=>get('history')[0].bankCode),'C000001-P000001')
 assert.equal(await p.evaluate(()=>scopeLabel(['C000001','C000002-P000001'])),'1 门课程、1 套试卷')
 await click('我的');await click('练习记录');await click('数学卷')
 await p.getByText('练习结果').waitFor()
 await p.evaluate(()=>settings())
 assert.equal(await p.locator('#delay').count(),0)
 await click('即时判题');await click('判题后自动翻页')
 assert.equal(await p.inputValue('#delay'),'2')
 await p.locator('#delay').press('ArrowLeft')
 assert.equal(await p.evaluate(()=>JSON.parse(localStorage.settings).delayMs),500)
 await p.evaluate(()=>{
   session.record=null;session.study=false;session.index=0
   session.answers[0].p=[];quiz()
 })
 await p.locator('.option').first().click()
 await until(()=>session.index===1)
 await p.evaluate(text=>{
   session.answers[4].review={verdict:'正确',reason:text,suggestion:'$a^2$'}
   jump(4)
 },String.raw`行内 \(x_1\) 和 $$\frac{1}{2}$$ <img src=x>`)
 assert.equal(await p.locator('#verdict .katex').count(),3)
 assert.equal(await p.locator('#verdict img').count(),0)
 await p.evaluate(async()=>{
   const old=Native.request
   Native.save(aiKey(),JSON.stringify({endpoint:'https://example.test/v1/chat/completions',model:'mock',key:'dummy'}))
   window.gradingCalls=[]
   Native.request=(id,url,key,body,ai)=>{
     if(!ai)return old(id,url,key,body)
     window.gradingCalls.push(JSON.parse(JSON.parse(body).messages[1].content))
     setTimeout(()=>receive(id,200,JSON.stringify({choices:[{message:{content:'["部分正确"]'}}]})),0)
   }
   delete session.answers[4].review
   run(grade)
 })
 await click('确认交卷')
 await p.getByText('练习结果').waitFor()
 assert.equal(await p.locator('.numbers .partial').count(),1)
 assert.equal(await p.evaluate(()=>window.gradingCalls.length),1)
 assert.equal(await p.evaluate(()=>window.gradingCalls[0].length),1)
 await p.evaluate(()=>{subject=dir.subjects[0];search='';banks()})
 await p.locator('#list .last-score').waitFor()
 assert.match(await p.locator('#list .last-score').innerText(),/上次 .* 分 · 答对 .*\.5 \/ 5 题/)
 // Independent sets preserve source identities, scores and cached review.
 await p.evaluate(()=>{pref.autoNext=false;pref.instant=false;openTab(me)})
 await click('错题本');await p.locator('.group>.tile').first().click()
 const baseline=await p.evaluate(()=>JSON.stringify(paperScores()))
 await p.evaluate(()=>jump(session.bank.questions.findIndex(q=>q.type==='single')))
 await p.locator('.option').last().click()
 await click('背题');assert.equal(await p.evaluate(()=>session.study),true)
 await click('刷题')
 await p.locator('header').getByText('交卷').click()
 await click('继续答题')
 assert.deepEqual(await p.evaluate(()=>session.answers[session.index].p),[1])
 await p.locator('header').getByText('交卷').click()
 await click('确认交卷')
 await p.getByText('练习结果').waitFor()
 assert.equal(await p.evaluate(()=>JSON.stringify(paperScores())),baseline)
 assert.equal(await p.evaluate(()=>get('marks').some(m=>m.kind==='wrong'&&m.question.type==='single')),false)
 assert.equal(await p.evaluate(()=>logs()[0].group),'wrong')
 await p.evaluate(()=>replay(logs()[0]))
 assert.equal(await p.evaluate(()=>session.group),'wrong')
 await p.evaluate(()=>{all()[0].canPractice=false})
 assert.equal(await p.evaluate(()=>logs().length),0)
 await p.reload()
 await p.locator('nav').waitFor()
 const drag=async(sel,from,to,hold=0)=>{
   const box=await p.locator(sel).boundingBox()
   await p.mouse.move(box.x+box.width*from,box.y+box.height/2)
   await p.mouse.down()
   if(hold)await p.waitForTimeout(hold)
   await p.mouse.move(box.x+box.width*to,box.y+box.height/2,{steps:6})
   await p.mouse.up()
 }
 await drag('nav',.16,.5)
 assert.equal(await p.evaluate(()=>current===banks),true)
 await drag('.mode',.2,.8)
 assert.equal(await p.evaluate(()=>mode),'recite')
 await click('数学');await click('数学卷')
 assert.equal(await p.evaluate(()=>window.requests?.includes('banks/open')||false),false)
 await drag('#progress',.9,.9,410)
 assert.equal(await p.evaluate(()=>session.index),0)
 await drag('#progress',.11,.9,420)
 assert.equal(await p.evaluate(()=>session.index),4)
 await p.locator('#progress').press('Home')
 await p.evaluate(()=>{
   const base=Native.request
   Native.request=(id,path,key,body,ai)=>{
     if(!ai)return base(id,path,key,body)
     window.aiInput=JSON.parse(JSON.parse(body).messages[1].content)
     if(Array.isArray(window.aiInput)){window.late=id;return}
     setTimeout(()=>receive(id,200,JSON.stringify({choices:[{message:{content:'**提示** <img src=x> $a^2$'}}]})),10)
   }
   Native.cancelAI=id=>window.cancelled=id
 })
 await click('AI 讲解');await click('获取讲解')
 await p.locator('#aiExplanation .katex').waitFor()
 assert.equal(await p.locator('#aiExplanation strong').innerText(),'提示')
 assert.equal(await p.locator('.reviewMath img').count(),0)
 assert.equal(await p.evaluate(()=>window.aiInput.stem),'1 + 1 等于多少？')
 await p.setViewportSize({width:1024,height:768})
 await p.locator('aside').waitFor()
 await p.locator('#aiExplanation').scrollIntoViewIfNeeded()
 await shot('tablet')
 assert.ok(await p.evaluate(()=>app.querySelector('footer').getBoundingClientRect().top>=app.querySelector('.paper section').getBoundingClientRect().bottom))
 await p.emulateMedia({colorScheme:'dark'})
 await p.waitForSelector('body.dark')
 await p.setViewportSize({width:320,height:640})
 await click('刷题')
 await p.locator('#progress').press('End')
 await p.fill('#written','测试')
 await p.locator('header').getByText('交卷').click()
 await shot('dark')
 assert.ok(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
 await click('确认交卷');await click('取消审查')
 await p.getByText('练习结果').waitFor()
 await p.evaluate(()=>receive(window.late,200,JSON.stringify({choices:[{message:{content:'["正确"]'}}]})))
 assert.equal(await p.evaluate(()=>window.cancelled===window.late&&session.record.states[4]==='fallback'),true)
 await p.evaluate(()=>{pref.quiet=true;appearance();home()})
 assert.equal(await p.evaluate(()=>document.getAnimations().length),0)
 const sample=require('node:fs').readFileSync(path.join(__dirname,'../tianan-harmonyos/题目解析示例.md'),'utf8')
 await p.setViewportSize({width:390,height:850})
 await p.emulateMedia({colorScheme:'light'})
 await p.evaluate(source=>{
   pref.instant=true;pref.autoNext=false
   const bank={...parsePaper(source),id:'md',version:'1'}
   begin({bank,item:all()[0],index:0,study:false,origin:home})
 },sample)
 assert.equal(await p.locator('.stem table').count(),1)
 assert.equal(await p.locator('.option .katex').count(),4)
 assert.equal(await p.locator('#solution').count(),0)
 await p.locator('.option').nth(1).locator('.katex').click()
 assert.equal(await p.evaluate(()=>stateAt(0)),'right')
 assert.equal(await p.locator('#solution .reference .katex').count(),1)
 await shot('markdown-choice')
 await p.evaluate(()=>jump(2))
 assert.equal(await p.locator('.stem .katex').count(),3)
 assert.equal(await p.locator('.blank').count(),2)
 assert.doesNotMatch(await p.locator('.stem').innerText(),/10|25/)
 await p.locator('.blank').first().fill('10')
 await p.locator('.blank').last().fill('25')
 await click('对照参考答案')
 assert.equal(await p.evaluate(()=>stateAt(2)),'right')
 assert.equal(await p.locator('.reference strong').innerText(),'10')
 await p.evaluate(()=>{session.study=true;jump(3)})
 assert.equal(await p.locator('.reference table').count(),1)
 assert.equal(await p.locator('.reference mark').innerText(),'4 倍')
 assert.ok(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
 await shot('markdown-reference')
 await p.evaluate(()=>{
   const q=session.bank.questions[0]
   q.options[0]='**步骤**\n\n|x|y|\n|---|---|\n|1|2|'
   editQuestion({code:'C000001',banks:[]},'',session.bank,0)
 })
 assert.equal(await p.locator('#questionPreview .optionText table').count(),1)
 assert.ok(await p.evaluate(()=>JSON.stringify(parseOptionSource($('options').value))===JSON.stringify(session.bank.questions[0].options)))
 // Exercise the real editor, binary bridge contract, repair, offline rendering and lightbox.
 const png=await p.evaluate(()=>{
   const c=document.createElement('canvas')
   c.width=240;c.height=96
   const g=c.getContext('2d')
   g.fillStyle='white';g.fillRect(0,0,240,96);g.fillStyle='black';g.font='24px sans-serif'
   g.fillText('A + B → C',40,56)
   return c.toDataURL().split(',')[1]
 })
 const bytes=Buffer.from(png,'base64'),asset={id:'img_'+'a'.repeat(32),sha256:require('node:crypto').createHash('sha256').update(bytes).digest('hex'),width:240,height:96,size:bytes.length,mime:'image/png'}
 await p.evaluate(({png,asset})=>{
   const previous=Native.request
   window.imageReads=0
   Native.request=(id,path,key,body)=>{
     if(!['admin/image/upload','admin/image/read','banks/image'].includes(path))return previous(id,path,key,body)
     const data=JSON.parse(body)
     if(path.endsWith('upload')&&data.content!==png)throw Error('wrong bytes')
     if(path==='banks/image')imageReads++
     else if(data.parent!=='C000001')throw Error('Wrong upload scope')
     receive(id,200,JSON.stringify({code:0,message:'ok',data:path.endsWith('upload')?asset:{bytes:png}}))
   }
 },{png,asset})
 await p.locator('#pictures input').setInputFiles({name:'图.png',mimeType:'image/png',buffer:bytes})
 await until(()=>document.querySelector('#questionPreview img')?.naturalWidth===240)
 await p.locator('.pictureRow button').first().click()
 assert.match(await p.inputValue('#stem'),/\{\{img:1\}\}/)
 await p.locator('#questionPreview img').click()
 await p.locator('.pictureViewer button').click()
 await p.locator('.pictureRow button').last().click()
 assert.equal(await p.locator('#questionPreview img').count(),0)
 await p.evaluate(async a=>{
   const q=session.bank.questions[0]
   q.stem='';q.stemImages=[a]
   if(!questionValid(q))throw Error('image-only stem rejected')
   const key=pictureKey(a)
   Native.saveStudy(key,'bad cache')
   await syncPictures(session.bank,session.item)
   await syncPictures(session.bank,session.item)
   session.index=0
   quiz()
 },asset)
 assert.equal(await p.evaluate(()=>imageReads),1)
 await until(()=>document.querySelector('img.stemPicture')?.naturalWidth===240)
 assert.deepEqual(errors,[]);console.log('PASS image editing, preview, verified offline cache, login, offline menu, 5 types, scoring, groups, dialogs, commands, comments, AI, cancel, admin, gestures, tablet, dark, reduced motion')
 }catch(e){console.error(await p.locator('body').innerText());throw e}
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})


