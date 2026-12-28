// Run with Node, Playwright, Edge, Python 3.11 and Pillow. Only uses a temporary local database.
const {chromium}=require('playwright')
const {spawn}=require('node:child_process')
const {createInterface}=require('node:readline')
const {once}=require('node:events')
const assert=require('node:assert/strict')
const fixture=String.raw`
import tempfile, pathlib, sys, threading, hashlib, contextlib
import admin, identity, mobile, registry
with tempfile.TemporaryDirectory() as tmp:
    path = pathlib.Path(tmp)/"test.sqlite3"
    admin.initialize(path)
    with contextlib.closing(mobile.connection(path)) as db,db:
        s=admin.folder(db,"","测试大学")
        m=admin.folder(db,s,"测试专业")
        t=admin.folder(db,m,"","T20261")
        course=admin.folder(db,t,"题图测试")
        identity.create(db,"picturetester",hashlib.sha256(b"local-test-only").hexdigest(),"admin")
        row=admin.save(db,course,registry.read("paper.example.json"))
    with admin.make_server(path,0) as http:
        threading.Thread(target=http.serve_forever,daemon=True).start()
        print(http.server_port,row["code"],flush=True)
        sys.stdin.readline()
        http.shutdown()
`
;(async()=>{
  const child=spawn('python',['-B','-X','utf8','-c',fixture],{cwd:require('node:path').join(__dirname,'../ip-gateway'),stdio:['pipe','pipe','inherit']})
  const lines=createInterface({input:child.stdout})
  let browser
  try{
    const [line]=await Promise.race([once(lines,'line'),once(child,'exit').then(()=>{throw Error('fixture failed')})])
    const [port,code]=line.split(' ')
    browser=await chromium.launch({channel:'msedge',headless:true})
    const page=await browser.newPage()
    page.setDefaultTimeout(5000)
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    await page.goto('http://127.0.0.1:'+port)
    await page.fill('#username','picturetester')
    await page.fill('#password','local-test-only')
    await page.click('#login button')
    await page.waitForSelector('body:not(.locked)')
    const open=()=>page.evaluate(code=>edit(byCode.get(code)),code)
    await open()
    const data=await page.evaluate(()=>{
      const c=document.createElement('canvas')
      c.width=300;c.height=110
      const g=c.getContext('2d')
      g.fillStyle='#126555';g.fillRect(10,10,150,80)
      return c.toDataURL().split(',')[1]
    })
    await page.setInputFiles('.pictures input',{name:'chart.png',mimeType:'image/png',buffer:Buffer.from(data,'base64')})
    await page.waitForFunction(()=>document.querySelector('.pictureRow img')?.naturalWidth===300)
    await page.click('.pictureRow button')
    assert.match(await page.inputValue('#stem'),/\{\{img:1\}\}/)
    await page.click('#submit')
    await page.waitForSelector('#editor',{state:'hidden'})
    await open()
    await page.waitForFunction(()=>document.querySelector('.pictureRow img')?.naturalWidth===300)
    await page.click('.pictureRow img')
    await page.click('.pictureViewer button')
    assert.deepEqual(errors,[])
    console.log('PASS real local console upload, published revision, reopen and zoom')
  }finally{
    child.stdin.end('\n')
    if(browser)await browser.close()
  }
})().catch(e=>{console.error(e);process.exitCode=1})
