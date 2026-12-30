import './ark-loader.mjs'
import {registerHooks} from 'node:module'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
import test from 'node:test'
import {book, slides, captions, zip} from './document-fixtures.mjs'

registerHooks({resolve(specifier, ctx, next) {
  if (['@kit.ArkTS','@kit.BasicServicesKit'].includes(specifier)) {
    return {shortCircuit:true,url:new URL('./document-fixtures.mjs',import.meta.url).href}
  }
  return next(specifier,ctx)
}})
const {packagedPages, wordText} = await import('../entry/src/main/ets/services/WordText.ets')
const {subtitlePages} = await import('../entry/src/main/ets/domain/DocumentText.ets')
const {analyzeSource,addSource,missingPages,searchChunks,cite,reviseText,deleteSource} =
  await import('../entry/src/main/ets/domain/Library.ets')
const {newSpace,newNote} = await import('../entry/src/main/ets/domain/Types.ets')
const {parsePayload} = await import('../entry/src/main/ets/domain/Integrity.ets')
const sha = text => createHash('sha256').update(text).digest('hex')

test('PPTX 使用原件中的播放顺序和幻灯片号，保留空页待补录', async () => {
  const bytes = zip(slides)
  const pages = await packagedPages('pptx',bytes)
  assert.deepEqual(pages,['第一讲 平均值','方差 & 标准差',''])
  const draft = analyzeSource('测试.pptx','pptx',sha('deck'),bytes.byteLength,pages)
  assert.deepEqual(missingPages(draft.source),[3])
  const s = newSpace()
  addSource(s,draft)
  assert.match(cite(s,draft.chunks[1].id),/第 2 张幻灯片/)
  const alt = structuredClone(slides)
  alt[1][1] = alt[1][1].replace('slides/slide2.xml','../word/document.xml')
  assert.deepEqual(await packagedPages('pptx',zip(alt)),['\uFFFD','方差 & 标准差',''])
})

test('EPUB 只读书脊中的合法章节，排除脚本和外部目标', async () => {
  const pages = await packagedPages('epub',zip(book))
  assert.match(pages[0], /第一节.*样本均值/s)
  assert.match(pages[1], /第二节.*极差/s)
  assert.doesNotMatch(pages.join(), /目录|discard|script/)
  const unsafe = structuredClone(book)
  unsafe[2][1] = unsafe[2][1].replace('part1.xhtml','https://example.invalid/remote.xhtml')
  assert.equal((await packagedPages('epub',zip(unsafe)))[0],'\uFFFD')
  unsafe[1][1] = '<!DOCTYPE d [<!ENTITY e "invalid">]>' + unsafe[1][1]
  await assert.rejects(packagedPages('epub',zip(unsafe)))
})

test('包读取保持 DOCX 兼容，拒绝越界路径、重复条目、CRC 损坏、伪造长度和超限解压', async () => {
  const part = ['word/document.xml','<w:document><w:body><w:p><w:t>资料 &amp; 测试</w:t></w:p></w:body></w:document>']
  assert.equal(await wordText(zip([part])),'资料 & 测试')
  for (const name of ['../word/document.xml','x/../word/document.xml','/word/document.xml','C:\\fake']) {
    await assert.rejects(wordText(zip([part,[name,'附加数据']])))
  }
  await assert.rejects(wordText(zip([part,part])))
  const data = zip([part])
  const directory = new DataView(data).getUint32(data.byteLength - 6,true)
  for (const [at,value] of [[16,0],[24,4194305],[20,0xffffffff],[42,0xffffffff]]) {
    const broken = data.slice(0)
    new DataView(broken).setUint32(directory + at, value, true)
    await assert.rejects(wordText(broken))
  }
})

test('SRT 和 WebVTT 按条目保留时间码并移除样式', () => {
  const pages = subtitlePages(captions)
  assert.equal(pages.length,2)
  assert.equal(pages[1],'# 00:10.100 – 00:15.200\n求和，再除以样本量。')
  assert.match(subtitlePages('1\r\n00:00:00,000 --> 00:00:02,100\r\n第一句\r\n')[0], /第一句/)
  assert.throws(() => subtitlePages('1\nbad line'))
  const s = newSpace()
  addSource(s,analyzeSource('导论.vtt','vtt',sha(captions),captions.length,pages))
  assert.match(cite(s,s.chunks[1].id),/第 2 条字幕 · 00:10.100/)
})

test('手动补录与校订生成独立版本，保留同一份原件和所有历史引用', () => {
  const file = '本机原件', raw = Buffer.from(file), digest = sha(raw)
  const draft = analyzeSource('课本.pdf','pdf',digest,raw.length,['第一页','','第三页'])
  draft.source.acquired = '拖入文件'
  const s = newSpace()
  addSource(s,draft)
  const note = newNote('',draft.chunks[0].id)
  note.title = '收藏'; note.body = '旧版第 1 页'
  s.notes.push(note)
  const inserted = reviseText(s,draft.source.id,'',2,'手动补录',sha('手动补录'))
  assert.equal(inserted.revised,true)
  assert.deepEqual(missingPages(s.sources[1]),[])
  assert.deepEqual(searchChunks(s,'').map(c=>c.page),[1,2,3])
  assert.match(cite(s,note.citation),/v1.*第 1 页.*历史版本/)
  assert.match(cite(s,inserted.id),/v2.*第 2 页.*人工校订/)
  assert.throws(()=>deleteSource(s,draft.source.id),/引用/)
  assert.throws(()=>reviseText(s,draft.source.id,'',2,'测试',sha('测试')),/当前版本/)
  assert.throws(()=>reviseText(s,inserted.source,'',999,'测试',sha('测试')),/失效/)
  const corrected = reviseText(s,inserted.source,inserted.id,2,'人工校订',sha('人工校订'))
  const payload = {space:s, files:[{digest,size:raw.length,base64:raw.toString('base64')}]}
  const backup = parsePayload(JSON.stringify(payload))
  assert.equal(backup.files.length,1)
  assert.match(cite(backup.space,corrected.id),/v3.*人工校订/)
  assert.equal(searchChunks(backup.space,'手动补录').length,0)
  assert.equal(searchChunks(backup.space,'人工校订')[0].hash,sha('人工校订'))
  s.chunks.at(-1).hash = 'broken'
  assert.throws(()=>parsePayload(JSON.stringify(payload)),/异常字段/)
  const image = analyzeSource('图片.jpeg','jpeg',sha('picture'),7,[''])
  assert.deepEqual(missingPages(image.source),[1])
})

test('混合检索优先完整命中，补充近似词组并限制本空间当前资料', () => {
  const s = newSpace()
  const text = '标准差的计算公式\n\n标准差计算公式\n\n与本例无关'
  addSource(s,analyzeSource('讲义','md',sha(text),text.length,[text]))
  assert.deepEqual(searchChunks(s,'标准差计算公式').map(c=>c.text),['标准差计算公式'])
  assert.deepEqual(searchChunks(s,'标准差计算公式','',5,true).map(c=>c.text),
    ['标准差计算公式','标准差的计算公式'])
  assert.equal(searchChunks(s,'完全不相关','',5,true).length,0)
  s.sources[0].archived = true
  assert.equal(searchChunks(s,'标准差计算公式','',5,true).length,0)
})
