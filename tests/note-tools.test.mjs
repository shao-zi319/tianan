import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import {fixture, packed, unpack, codec} from './archive-fixture.mjs'
const root = '../entry/src/main/ets/domain/'
const { newNote }=await import(root+'Types.ets')
const { saveNote,recordCard }=await import(root+'Library.ets')
const { NOTE_FORMS, generatedNote, noteRequest, verifyRecall, cloze, matchedRecall }=await import(root+'NoteTools.ets')
const { parseDirectory }=await import(root+'Integrity.ets')
const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='

test('填空回忆仅隐藏指定片段，按顺序核对并保留单位大小写',()=>{
  const data=cloze('结果为 {{7}}，单位为 {{mg}}。')
  assert.equal(data.valid,true)
  assert.equal(data.front,'结果为 【第1空】，单位为 【第2空】。')
  assert.equal(data.back,'结果为 7，单位为 mg。')
  assert.deepEqual(data.keys,['7','mg'])
  assert.equal(matchedRecall(data.keys,[' 7 ','mg']),2)
  assert.equal(matchedRecall(data.keys,['7','Mg']),1)
  assert.equal(matchedRecall(data.keys,[]),0)
  const plain=newNote()
  plain.body='{{旧笔记}}'
  verifyRecall(plain)
  for(const input of ['', '{{ }}','{{x}',['{{','}}'].join('\n'),'{{a}}{{b}}}}','{{{x}}}','{{a}}'.repeat(13)]){
    assert.equal(cloze(input).valid,false,input)
    assert.throws(()=>verifyRecall({...plain,cloze:true,card:true,body:input}),/填空卡/)
  }
})

test('笔记 AI 草稿使用独立编号和选中的资料，不发送笔迹、其他题目，不允许脚本或伪造引用',()=>{
  const {space}=fixture()
  const source=newNote(space.versions[0].topics[0].id,space.chunks[0].id,space.questions[0].key)
  source.title='试验记录'
  source.body='a'.repeat(4100)+'保留在本机'
  source.ink=png
  const original=structuredClone(source)
  for(const form of NOTE_FORMS){
    const req=noteRequest(space,source,form)
    const input=JSON.parse(req.messages[1].content)
    assert.equal(input.excerpt,space.chunks[0].text)
    assert.equal(input.body.length,4000)
    assert.doesNotMatch(JSON.stringify(req),/保留在本机|image\/png|算术平均值/)
    const draft=generatedNote(source,form,JSON.stringify({title:'平均值',body:'读数为 {{5}}',id:source.id,citation:'spoof',ink:png}))
    assert.notEqual(draft.id,source.id)
    assert.equal(draft.citation,source.citation)
    assert.equal(draft.topic,source.topic)
    assert.equal(draft.ink,undefined)
    assert.equal(draft.card,['公式卡','背诵卡','填空卡'].includes(form))
    assert.deepEqual(source,original)
  }
  assert.throws(()=>generatedNote(source,'填空卡','{"title":"普通","body":"没有空"}'),/填空卡/)
  assert.throws(()=>generatedNote(source,'笔记草稿','{"title":"内容","body":"<script>bad</script>"}'),/活动标签/)
  assert.equal(space.notes.length,0)
})

test('手写笔记、填空卡与旧笔记在完整备份中共同往返，非法 PNG 和字段被拒绝',async()=>{
  const sample=fixture()
  const s=sample.space
  const old={...newNote(),title:'原笔记',body:'文字'}
  saveNote(s,old)
  const modern={...newNote(),title:'新卡片',body:'3+4={{7}}',card:true,cloze:true,ink:png}
  saveNote(s,modern)
  recordCard(s,modern.id,true)
  assert.equal(s.activity.at(-1).kind,'卡片复习')
  const {bytes,index}=await packed(sample)
  const decoded=await unpack(bytes)
  assert.deepEqual(decoded.directory.space.notes,s.notes)
  assert.equal('ink' in decoded.directory.space.notes.find(n=>n.id===old.id),false)
  for(const invalid of [{ink:'data:image/png;base64,iVBORw0KGgoAAAA'}, {ink:'https://invalid.example/demo'},
    {cloze:3}, {card:false}, {ink:[]}, {extra:123}]){
    const data=JSON.parse(codec.decode(index.body))
    Object.assign(data.space.notes.find(n=>n.id===modern.id),invalid)
    assert.throws(()=>parseDirectory(JSON.stringify(data)),/异常字段/)
  }
})
