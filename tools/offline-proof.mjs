// Create a disposable emulator project from the exact runtime sources, without INTERNET.
// Does not change the real application ID, permissions or signing settings.
import { cpSync, mkdirSync, readFileSync, writeFileSync, lstatSync, existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { resolve, join } from 'node:path'
import assert from 'node:assert/strict'

const root = fileURLToPath(new URL('../', import.meta.url))
const temp = resolve(root, '.local')
const profile = JSON.parse(readFileSync(join(root, 'build-profile.json5'), 'utf8'))
assert.deepEqual(profile.app.signingConfigs, [], 'Generate the proof project from unsigned sources')
let name = 'offline-proof'
if (existsSync(temp)) assert.ok(!lstatSync(temp).isSymbolicLink())
for (let run = 2; existsSync(join(temp, name)); run++) name = 'offline-proof-' + run
const out = join(temp, name)
mkdirSync(join(out,'entry'), { recursive: true })
const files = ['AppScope','build-profile.json5','hvigor','hvigorfile.ts','oh-package.json5',
  'entry/build-profile.json5','entry/hvigorfile.ts','entry/oh-package.json5','entry/src/main']
for (const name of files) {
  cpSync(join(root, name),join(out, name),{ recursive:true, filter: p=> !lstatSync(p).isSymbolicLink() })
}
const replace=(name,patch)=>{
  const path = join(out, name)
  const config = JSON.parse(readFileSync(path,'utf8'))
  patch(config)
  writeFileSync(path,JSON.stringify(config,null,2)+'\n')
}
replace('AppScope/app.json5', c=>{ c.app.bundleName='com.tianan.offline.proof' })
replace('entry/src/main/module.json5', c=>{
  assert.deepEqual(c.module.requestPermissions,[{name:'ohos.permission.INTERNET'}])
  delete c.module.requestPermissions
})
for(const f of ['AppScope/resources/base/element/string.json','entry/src/main/resources/base/element/string.json']){
  replace(f,c=>{ c.string[0].value='题岸 本地验证' })
}
console.log('Generated .local/' + name + ', bundle com.tianan.offline.proof, no requested permissions.')
