import {readFileSync} from 'node:fs'
import {createContext, runInContext} from 'node:vm'
import {setTimeout as delay} from 'node:timers/promises'
import test from 'node:test'
import assert from 'node:assert/strict'
import {pdf} from './fixtures.mjs'

test('随包的 PDF 解析器保留文字页与空白页，拒绝损坏文件，不发出请求',async()=>{
  const requests=[]
  const page=createContext({setTimeout,clearTimeout,queueMicrotask,ReadableStream,AbortController,AbortSignal,
    TransformStream,WritableStream,TextEncoder,TextDecoder,URL,DOMException,Blob,atob,btoa,Response,Request,Headers,
    crypto,structuredClone,performance,location:{href:'resource://rawfile/pdf-text.html'},
    DOMMatrix:class {},Path2D:class {},ImageData:class {},navigator:{platform:'Linux',userAgent:'Test'},
    document:{currentScript:null},fetch(uri){requests.push(uri);throw Error('Network disabled')}},
    {codeGeneration:{strings:false,wasm:false}})
  runInContext('window=globalThis;self=globalThis',page)
  for(const name of ['pdf.worker.js','pdf.js','pdf-text.js']){
    const source=readFileSync(new URL('../entry/src/main/resources/rawfile/'+name,import.meta.url),'utf8')
    runInContext(source,page,{filename:name})
  }
  async function parse(content){
    assert.equal(page.beginPdf(content.length),'ok')
    assert.equal(page.feedPdf(Buffer.from(content).toString('base64')),'ok')
    assert.equal(page.submitPdf(),'ok')
    for(let i=0;i<200 && page.pdfStatus()==='busy';i++) await delay(10)
    return page.pdfStatus()
  }
  assert.equal(page.beginPdf(16777217),'invalid')
  assert.ok(Number(await parse(pdf()))>0)
  assert.deepEqual(JSON.parse(page.pdfText(0)).map(s=>s.trim()),['The range equals the maximum minus the minimum.',''])
  page.clearPdf()
  assert.equal(page.pdfText(0),'')
  assert.equal(await parse('%PDF-1.0\nbroken\n'),'invalid')
  assert.deepEqual(requests,[])
})
