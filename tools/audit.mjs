// Static release checks. These complement the HAP inspection and emulator tests.
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
import {readFileSync, readdirSync, lstatSync} from 'node:fs'
import {join, relative, sep} from 'node:path'
import {fileURLToPath} from 'node:url'
import {execFileSync} from 'node:child_process'
const root=fileURLToPath(new URL('../',import.meta.url))
const strict=process.argv.includes('--archive')
const tracked=process.argv.includes('--tracked')
const read=file=>readFileSync(join(root,file),'utf8').replaceAll('\r\n','\n')
const config=file=>JSON.parse(read(file))
const skip=new Set(['.git','.local','.hvigor','node_modules','oh_modules','.idea','build','.preview'])
function files(dir){
  return readdirSync(dir).flatMap(name=>{
    if(!strict && skip.has(name)) return []
    const path=join(dir,name)
    const stat=lstatSync(path)
    assert.ok(!stat.isSymbolicLink(),'Unexpected symlink '+name)
    return stat.isDirectory()?files(path):[relative(root,path).split(sep).join('/')]
  })
}
const list=tracked?execFileSync('git',['ls-files','-z'],{cwd:root,encoding:'utf8'}).split('\0').filter(Boolean):files(root)
assert.ok(list.includes('LICENSE') && list.includes('entry/src/main/module.json5'))
assert.deepEqual(config('build-profile.json5').app.signingConfigs,[],'Remove local signing configs before publishing')
assert.equal(config('AppScope/app.json5').app.bundleName,'com.tianan.offline')
const m=config('entry/src/main/module.json5').module
assert.deepEqual(m.requestPermissions,[{name:'ohos.permission.INTERNET'}])
assert.deepEqual(m.deviceTypes,['phone','tablet'])
assert.deepEqual(m.abilities.map(a=>a.name),['EntryAbility'])
assert.equal(m.extensionAbilities,undefined)
for(const name of ['oh-package.json5','entry/oh-package.json5','hvigor/hvigor-config.json5']){
  assert.deepEqual(config(name).dependencies,{})
}
const raw='entry/src/main/resources/rawfile/'
const ets='entry/src/main/ets/'
assert.equal(read('LICENSE'),read(raw+'project-license.txt'))
assert.ok(read('LICENSE').includes('LicenseRef-MITNC-1.0'))
assert.equal(read('标准题库示例.md'),read(raw+'sample.md'))
for(const name of ['pdfjs','marked','katex','katex-fonts']){
  assert.ok(read(raw+name+'-license.txt').length>900)
}
const vendors=new Map([
  ['katex.js','029e955a3979a0bab9025aeb764bac9eb108fba63989e18167d470fa697eaa96'],
  ['katex.css','3c2e3de9633307099caa009eeb8bf61c54108199fa32762b8408732d2df73644'],
  ['marked.js','0db7abc826b5ac76f6ed11951ae34074ba50438ce6ea8d52889203779e5cbbad'],
  ['pdf.js','fe9d44cba73f3b27e9a9f15f688080328e8f7766b98abbdfc97901c7ab924096'],
  ['pdf.worker.js','34ecdd0b6326fa33fa1627464d795b925af15819d5f1da10a8d588af5cd00801']
])
for(const [name,digest] of vendors){
  assert.equal(createHash('sha256').update(read(raw+name)).digest('hex'),digest,'Review vendor update '+name)
}
const allowedWeb=['pages/ReviewText.ets','ui/SourceImport.ets'].map(n=>ets+n)
let transports=0, views=0
for(const file of list){
  assert.ok(!/(^|\/)(?:\.git|\.local|\.idea|\.hvigor|build|oh_modules|node_modules|\.env[^/]*|(?:local\.)?properties|local\.properties|signing|secrets)(?:\/|$)|\.(?:hap|hsp|har|app|bundle|sqlite3?|db|log|cer|key|pem|jks|keystore|pfx|p12|p7b|csr|tianan\.json|backup\.json)(?:\.|$)/i.test(file),'Private or generated path '+file)
  assert.ok(!lstatSync(join(root,file)).isSymbolicLink(),'Symlink '+file)
  if(/\.(?:png|jpe?g|webp)$/i.test(file)) continue
  if(file.startsWith(raw) && vendors.has(file.slice(raw.length))) continue
  const source=read(file)
  const sensitive=/(?:[A-Z]:[\\/](?:Users|Documents|Program Files)[\\/]|\/Users\/[a-z0-9._-]+\/|-----BEGIN [A-Z ]*PRIVATE KEY-----|\bsk-[a-zA-Z0-9_-]{20,}|gh[pousr]_[a-zA-Z0-9]{24,}|github_pat_[\w]{20,}|Bearer [a-zA-Z0-9_~./-]{20,}|["'](?:storePassword|keyPassword|clientSecret|apiKey)["']\s*:\s*["'][^"']+)/i
  assert.ok(!sensitive.test(source),'Review possible secret or workstation path in '+file)
  if(file.startsWith(ets)){
    if(/@kit\.(?:RemoteCommunication|Network|Connectivity|CloudFoundation)Kit|@ohos\.(?:net|request)|\b(?:fetch|WebSocket|XMLHttpRequest)\s*\(/.test(source)){
      assert.equal(file,ets+'services/ModelProvider.ets','Review new networking code in '+file)
      transports++
      for(const rule of ['autoRedirect: false',"proxy: 'no-proxy'",'session.post(p.endpoint, body','endpoint(p.endpoint, p.local) === p.endpoint']){
        assert.ok(source.includes(rule),'Missing transport rule '+rule)
      }
    }
    assert.ok(!/\b(?:https?|wss?):\/\/[\w[]|\.loadUrl\(|\.javaScriptProxy\(|\bstartAbility\(|\bconsole\./i.test(source),'Review literal URL, JS proxy, logging or external invocation in '+file)
    if(/\bWeb\(\{/.test(source)){
      assert.ok(allowedWeb.includes(file),'Unexpected Web component: '+file)
      for(const option of ['.blockNetwork(true)','.fileAccess(false)','.domStorageAccess(false)','$rawfile(']){
        assert.ok(source.includes(option),'Review '+option+' in '+file)
      }
      views++
    }
  }
  if(file.startsWith(raw) && file.endsWith('.html')){
    for(const rule of ["default-src 'none'", "script-src 'self'", "connect-src 'none'"]) assert.ok(source.includes(rule))
    assert.ok(!/https?:|unsafe-eval|javascript:|<iframe/i.test(source))
  }
  if(file.startsWith(raw) && file.endsWith('.js')){
    assert.ok(!/\b(?:eval|fetch|WebSocket|XMLHttpRequest|Function)\s*\(|\.innerHTML\s*=|\.outerHTML\s*=/.test(source),'Unsafe renderer code in '+file)
  }
  if(file.endsWith('.svg')) assert.ok(!/<script|<foreignObject|\b(?:href|src)="(?!#)/i.test(source),'Review vector asset '+file)
}
assert.equal(transports,1)
assert.equal(views,2)
assert.ok(!read(ets+'services/Backup.ets').includes('readKey('))
assert.ok(read(ets+'services/Vault.ets').includes('asset.Accessibility.DEVICE_UNLOCKED'))
console.log('PASS  '+list.length+' source files, isolated bundle, no signing config, API-only transport, 2 offline Web views, verified bundled dependencies.')
