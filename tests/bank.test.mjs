import './ark-loader.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const root = '../entry/src/main/ets/'
const { newSpace, TYPES } = await import(root+'domain/Types.ets')
const { decodePaper, checkImport, importPaper, exportPaper, available, info, currentQuestions,
  saveQuestion, removeQuestion, questionMeta } = await import(root+'domain/Bank.ets')
const example = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')
const { submissionState, fillParts, credit } = await import(root+'model/Feedback.ets')
test('题岸原版公式/表格/五题示例能反复导入导出', () => {
  const s = newSpace()
  const d = decodePaper(example)
  assert.deepEqual(d.questions.map(q=>q.type), TYPES)
  const p = importPaper(s,d,info())
  assert.equal(p.keys.length,5)
  for (const md of [false,true]) {
    const again = decodePaper(exportPaper(s,p,md))
    const scan = checkImport(s,again)
    assert.deepEqual(scan.repeated,[1,2,3,4,5])
    assert.equal(scan.accepted.length,0)
    assert.equal(again.questions[4].reference,d.questions[4].reference)
  }
  assert.deepEqual(fillParts(d.questions[3]).filter((v,i)=>i%2),['7','12'])
  const responses = [[1],[0,2],[1],[],[]]
  for (let i=0;i<5;i++) {
    const state=submissionState(d.questions[i],responses[i],'作答','',['7','12'])
    assert.equal(state,i===4?'self':'right')
  }
  assert.equal(credit('self'),0)
})
test('编辑与移除保留旧版，冲突只提示，未复核题不出卷',()=>{
  const s = newSpace()
  const d = decodePaper(example)
  const paper = importPaper(s,d,info())
  const first=currentQuestions(s)[0]
  d.questions[0].answer=['C']
  assert.deepEqual(checkImport(s,d).conflicts,[1])
  const second=saveQuestion(s,paper,d.questions[0],{...questionMeta(first),verified:false},first.key)
  assert.equal(second.id,first.id)
  assert.equal(second.revision,2)
  assert.deepEqual(first.answer,['B'])
  assert.equal(available(s).length,4)
  assert.equal(s.questions.length,6)
  removeQuestion(s,second.key)
  assert.equal(currentQuestions(s).length,4)
  assert.equal(s.questions.length,6)
})
test('CSV 支持引号、逗号、多行、中文与英文题型',()=>{
  const s = newSpace()
  const d = decodePaper('题型,题干,A,B,C,答案,解析\n单选题,"1,2?",1,2,3,C,"说明\n文字"\n判断题,0是偶数,,,,正确,','本地.csv')
  importPaper(s,d,info())
  assert.equal(available(s)[0].stem,'1,2?')
  assert.equal(available(s)[0].analysis,'说明\n文字')
  assert.deepEqual(available(s)[1].answer,['A'])
})
test('拒绝畸形结构、题号、缺失答案和重复选项',()=>{
  const s = newSpace()
  for(const x of ['','{}','[]','[1]',example.replace('A、C','A'),example.replace('A、C','A、A'),example.replace('7；12','7'),example.replace('### 1.', '### 1?'),example.replace('A、C','Z'),example.replace('- B. $10.0','- B. $9.8'),'# 标题\n### 1. [单选题]\n**题干**：题干\n- A. 1\n- B. 1\n**答案**：A','x'.repeat(1048577)]){
    assert.throws(()=>importPaper(s,decodePaper(x),info()))
    assert.equal(s.papers.length,0)
  }
})

test('公开示例 CSV 和 JSON 能独立导入，混用时五类题目均可去重',()=>{
  const read = ext=>decodePaper(readFileSync(new URL('../docs/examples/questions.'+ext, import.meta.url),'utf8'),'questions.'+ext)
  const json=read('json'), csv=read('csv')
  assert.deepEqual(json.questions.map(q=>q.type),TYPES)
  assert.deepEqual(csv.questions,json.questions.map(q=>({reference:'',...q})))
  for(const [first,other] of [[json,csv],[csv,json]]){
    const space=newSpace()
    assert.equal(importPaper(space,first,info()).keys.length,5)
    assert.deepEqual(checkImport(space,other).repeated,[1,2,3,4,5])
  }
})
