// Recreate the offline PDF.js assets from an unpacked, pinned npm distribution.
// See THIRD_PARTY_NOTICES.md. Never run this during a normal app build.
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { Script } from 'node:vm'
const version = '6.5.438'
const raw = new URL('../entry/src/main/resources/rawfile/', import.meta.url)
const dir = process.argv[2]
if (!dir) throw Error('Usage: node tools/vendor-pdf.mjs <unpacked pdfjs-dist package>')
function source(path, hash) {
  const bytes = readFileSync(resolve(dir, path))
  if (createHash('sha256').update(bytes).digest('hex') !== hash) throw Error('Unexpected PDF.js source: ' + path)
  return bytes.toString('utf8')
}
for (const [name, hash] of [
  ['pdf', '522ad2c83bc8a0010e7f0cc60d0892b77c8d2bf2c9702dc12288311d94270f42'],
  ['pdf.worker', 'b4c8353ded0d88d2e2009574a29eb4e0c3ff7e942ecdf51ef5f71566a9667f31']
]) {
  const input = source('legacy/build/' + name + '.min.mjs', hash)
  const body = input.replace(/export\{[^{}]+\};\s*$/, '').replaceAll('import.meta.url', 'location.href')
  if (body.includes('export{')) throw Error('Unexpected module format')
  const out = '// Mozilla PDF.js ' + version + ', Apache-2.0. Modified for local ArkWeb by tools/vendor-pdf.mjs:\n' +
    '// classic script wrapper, use location.href for module URL, omit ESM exports.\n' +
    '(function(){ "use strict";\n' + body + '\n})();\n'
  new Script(out, { filename: name + '.js' })
  writeFileSync(new URL(name + '.js', raw), out)
}
writeFileSync(new URL('pdfjs-license.txt', raw), source('LICENSE',
  '0d542e0c8804e39aa7f37eb00da5a762149dc682d7829451287e11b938e94594'))
