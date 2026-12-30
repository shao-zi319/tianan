import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {createContext,runInContext} from 'node:vm'
const {inlineBlock}=await import('../entry/src/main/ets/model/InlineText.ets')
const raw=name=>readFileSync(new URL('../entry/src/main/resources/rawfile/'+name,import.meta.url),'utf8')
test('原生文字与表格不吞掉复杂公式、列或格式',()=>{
  const text='**含量**为 $9.8\\,\\mathrm{mg}$\n| 序号 | 测量值 |\n| :--- | ---: |\n| $1$ | $12.3$ |'
  const result=inlineBlock(text)
  assert.equal(result.runs[0].bold,true)
  assert.match(result.runs[1].text,/9\.8\s+mg/)
  assert.deepEqual(result.alignment,['start','end'])
  assert.deepEqual(result.rows[1].cells,['1','12.3'])
  for(const s of ['$$\\frac{1}{2}$$',text+' extra',text.replace('$1$','$x^2$'),'[正文](file:///test)','<script>','**未闭合'])
    assert.equal(inlineBlock(s),undefined)
})
test('不信任题目或模型输出中的 HTML、远程图片、链接和 TeX 指令',()=>{
  const tags=[],nodes=[],formulas=[]
  function element(tag){
    tags.push(tag)
    return {style:{},classList:{add(){},remove(){}},append(v){nodes.push(v)},replaceChildren(){}}
  }
  const page=createContext({document:{createElement:element,createDocumentFragment:()=>element('fragment')},
    katex:{render(tex,n,options){formulas.push({tex,options})}}},{codeGeneration:{strings:false,wasm:false}})
  runInContext('window=globalThis',page)
  for(const name of ['marked.js','reviewMath.js'])runInContext(raw(name),page,{filename:name})
  const root=element('root')
  root.textContent='![image](https://example.invalid/a.png) [click](javascript:alert(1))\n\n'+
    '<script>alert(1)</script>\n\n<img src="x" onerror="alert(1)">\n\n**安全文本** $\\href{file:///bad}{danger}$'
  page.root=root
  runInContext('renderReviewMath(root)',page)
  assert.ok(tags.includes('strong'))
  assert.ok(!tags.some(x=>['img','a','script','iframe','video','object','style'].includes(x)))
  assert.equal(formulas.length,1)
  assert.equal(formulas[0].options.trust,false)
  assert.ok(formulas[0].options.maxExpand<=500)
  for(const name of ['review.html','pdf-text.html']) {
    assert.match(raw(name),/default-src 'none'/)
    assert.doesNotMatch(raw(name),/unsafe-eval|(?:href|src)="https?:/i)
  }
})
