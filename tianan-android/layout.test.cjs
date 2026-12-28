const assert=require('node:assert/strict')
module.exports=async function checkLayout(p,click,until,shot){
  const view=async(width,height)=>{
    await p.setViewportSize({width,height})
    await p.evaluate(()=>new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(()=>done()))))
  }
  const edges=async reason=>{
    const errors=await p.evaluate(()=>{
      const visible=el=>el.clientWidth>0&&el.clientHeight>0
      const result=[]
      if(document.documentElement.scrollWidth>innerWidth)result.push('document overflow '+document.documentElement.scrollWidth)
      for(const el of app.querySelectorAll('header,.rail,.bottomNav,.paper,footer,#written,#inkPaper,.settingsGrid,.courses,.user-card,.inkDialog,.inkHeader')){
        if(!visible(el))continue
        const box=el.getBoundingClientRect()
        if(box.left< -1||box.right>innerWidth+1)result.push(el.className+' outside screen')
        if(el.scrollWidth>el.clientWidth+1)result.push(el.className+' overflowing '+el.scrollWidth+' / '+el.clientWidth)
      }
      const bounds=el=>el?.getBoundingClientRect()
      if(current===quiz&&!writing){
        const area=bounds(app.querySelector('.paper section')),actions=bounds(app.querySelector('footer'))
        if(actions.bottom>innerHeight+1||actions.top<0)result.push('actions below window')
        if(tablet()){
          if(scrollY!==0)result.push('nested document scroll '+scrollY)
          if(area.bottom>actions.top+1||area.height<120)result.push('overlap or insufficient room '+area.height)
          const card=bounds(app.querySelector('aside'))
          if(innerHeight>innerWidth){
            if(card.bottom>area.top+1)result.push('portrait card overlap')
          }else if(card.left<area.right-1)result.push('landscape card overlap')
        }
      }
      return result
    })
    assert.deepEqual(errors,[],reason+' '+p.viewportSize().width+'×'+p.viewportSize().height+' '+errors.join(', '))
  }
  await p.evaluate(()=>{pref.quiet=true;pref.instant=false;appearance();clearNavigation();home()})
  for(const [w,h] of [[320,640],[375,812],[600,900],[839,1120],[840,400],[1024,768],[900,1280],[1080,740],[1366,900]]){
    await view(w,h)
    for(const name of ['home','banks','me','settings','paperUpload']){
      await p.evaluate(name=>({home,banks,me,settings,paperUpload})[name](),name)
      await edges(name)
      if(name!=='paperUpload'){
        assert.equal(await p.locator('.rail').isVisible(),w>=840)
        assert.equal(await p.locator('.bottomNav').isVisible(),w<840&&name!=='settings')
      }
      if(w===1366&&['home','settings','me','paperUpload'].includes(name))await shot(name+'-wide')
    }
  }
  await view(320,640)
  await p.evaluate(()=>{
    const base=parsePaper(PAPER_SAMPLE)
    const bank={...base,title:'数学卷 · '+('非常长的卷名'.repeat(18)),id:'personal-viewport',version:'layout'}
    bank.questions=Array.from({length:100},(_,i)=>({...base.questions[i%5],id:'q'+i}))
    const item={...personalSummary(bank.id,bank.title,bank.questions.length),subjectName:'线性代数与解析几何 · 矩阵及其变换'}
    begin({bank,item,index:4,study:false,origin:home})
  })
  await edges('phone short')
  await p.fill('#written','旋转不应丢失作答')
  await p.locator('#cardToggle').click()
  await p.locator('#shade').click({position:{x:7,y:7}})
  assert.equal(await p.locator('aside').isVisible(),false)
  await p.evaluate(()=>window.scrollTo(0,1000))
  for(const [w,h] of [[840,400],[900,1280],[1024,768],[1080,740],[1366,900],[840,399],[390,844]]){
    await view(w,h)
    await edges('rotation')
    assert.equal(await p.inputValue('#written'),'旋转不应丢失作答')
    if(w===900){
      await p.click('#portraitToggle')
      await edges('expanded portrait')
      assert.equal(await p.locator('aside .numbers button').count(),100)
      await shot('portrait-tablet')
      await p.locator('aside .numbers button').nth(94).click()
      assert.equal(await p.evaluate(()=>session.index),94)
      assert.equal(await p.locator('.numbers').isVisible(),false)
      await p.click('#portraitToggle')
      await p.locator('aside .numbers button').nth(4).click()
    }
    if(w===1024||w===1366){
      await p.evaluate(()=>jump(0))
      await edges('tablet choice')
      await shot('questions-'+w)
      await p.evaluate(()=>jump(4))
    }
  }
  await p.fill('#written','')
  await click('手写作答')
  await until(()=>writing?.pad.width>100)
  await p.locator('.inkStrip [data-tool="20"]').click()
  await shot('ink-mobile')
  await edges('phone writing')
  await view(1024,768)
  await until(()=>writing.pad.width>500)
  await edges('landscape writing')
  await p.evaluate(()=>back())
  await p.evaluate(()=>jump(0))
  await view(375,812)
  const track=await p.locator('#progress').boundingBox()
  await p.mouse.move(track.x+4,track.y+10)
  await p.mouse.down()
  await p.waitForTimeout(400)
  await p.mouse.move(track.x+track.width*.55,track.y+10)
  assert.ok(await p.evaluate(()=>session.index>=54&&session.index<=55))
  await p.mouse.up()
  await p.locator('#progress').press('Home')
  await shot('quiz-small')
  assert.equal(await p.evaluate(()=>session.index),0)
  await p.locator('.modeTrigger').dblclick()
  await until(()=>session.study)
  await p.locator('.modeTrigger').dblclick()
  await until(()=>!session.study)
  const trigger=await p.locator('.modeTrigger').boundingBox()
  await p.mouse.move(trigger.x+22,trigger.y+22)
  await p.mouse.down()
  await p.locator('#modeMenu').waitFor()
  const choices=await p.locator('#modeMenu').boundingBox()
  await p.mouse.move(choices.x+choices.width-22,choices.y+22,{steps:5})
  await p.mouse.up()
  await until(()=>session.study&&$('modeMenu').hidden)
  // Discard late responses after changing questions.
  await p.evaluate(()=>{
    const send=Native.request
    window.loads=0
    Native.request=(id,path,key,body,ai)=>{
      if(path==='banks/threads'){window.loads++;window.threadRequest=id;return}
      send(id,path,key,body,ai)
    }
    session.bank.id='bank';session.item=all()[0];session.study=true;quiz()
  })
  await until(()=>!!window.threadRequest)
  await p.evaluate(()=>{
    const old=threadRequest
    jump(1)
    receive(old,200,JSON.stringify({code:0,message:'ok',data:{items:[{id:10,content:'迟到的原题评论',author:'甲'}]}}))
    receive(threadRequest,200,JSON.stringify({code:0,message:'ok',data:{items:[{id:11,content:'最新题目评论',likes:3,author:'乙'}]}}))
  })
  await p.getByText('最新题目评论').waitFor()
  assert.equal(await p.getByText('迟到的原题评论').count(),0)
  const progress=await p.locator('#progress').boundingBox()
  await p.mouse.move(progress.x+10,progress.y+10)
  await p.mouse.down()
  await p.waitForTimeout(400)
  await p.mouse.move(progress.x+progress.width*.9,progress.y+10,{steps:12})
  assert.equal(await p.evaluate(()=>loads),2)
  await p.mouse.up()
  await until(()=>loads===3)
  assert.ok(await p.evaluate(()=>session.index>=89))
  await p.evaluate(()=>{
    Native={...savedMock.bridge}
    session=null;clearNavigation();window.savedAuth={token,user,schools,remoteDirectory}
    token='';login()
  })
  await p.waitForSelector('#auth[data-ready=yes]')
  await p.fill('#name','demo')
  await click('立即注册')
  assert.equal(await p.inputValue('#name'),'demo')
  await p.fill('#pass','example-1')
  await p.fill('#repeat','example-2')
  await click('注册并登录')
  await p.getByText('两次密码不一致').waitFor()
  await view(1200,800)
  await p.waitForSelector('#auth.side')
  await edges('registration')
  await shot('login-wide')
  await click('返回登录')
  assert.equal(await p.innerText('#toast'),'')
  await click('先逛逛')
  await p.locator('.statusLine').waitFor()
  assert.equal(await p.evaluate(()=>all().length+logs().length),0)
  await p.evaluate(()=>{me()})
  assert.equal(await p.getByText('登录 / 注册').count(),1)
  await p.evaluate(()=>{
    token=savedAuth.token;user=savedAuth.user;schools=savedAuth.schools;setDirectory(savedAuth.remoteDirectory)
    online=true;home()
  })
  console.log('PASS nine viewport sizes, rotation, portrait card, live scrub, stale responses, registration and guest isolation')
}
