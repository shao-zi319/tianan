// Run the actual pure ArkTS sources on Node 24. No generated JS or npm packages.
import { registerHooks, stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
registerHooks({
  resolve(specifier, context, next) {
    if (context.parentURL?.endsWith('.ets') && specifier.startsWith('.') && !specifier.endsWith('.ets')) {
      specifier += '.ets'
    }
    return next(specifier, context)
  },
  load(url, context, next) {
    if (!url.endsWith('.ets')) return next(url, context)
    const input = readFileSync(new URL(url), 'utf8')
    const js = stripTypeScriptTypes(input, { mode: 'strip' })
    // ArkTS allows a named type import in a value import list. Preserve its ESM link.
    const types = [...input.matchAll(/^export interface (\w+)/gm)].map(m => 'export const ' + m[1] + ' = undefined;')
    return { format: 'module', shortCircuit: true, source: js + '\n' + types.join('\n') }
  }
})
