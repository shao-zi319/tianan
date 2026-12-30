import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
const root = '../entry/src/main/ets/domain/'
const { newSpace } = await import(root+'Types.ets')
const { available,decodePaper,importPaper,info,saveQuestion,questionMeta } = await import(root+'Bank.ets')
const { createSession,choose,finish,score,rateAnswer,evidence } = await import(root+'Practice.ets')
const { canChangeMode, visitQuestion, nextMistake, retryRows, unfinishedIndex } = await import(root+'QuizInteraction.ets')
const example = readFileSync(new URL('../标准题库示例.md',import.meta.url),'utf8')
function fixture(mode = '刷题'){
  const s = newSpace()
  const p = importPaper(s,decodePaper(example),info())
  const rows = available(s)
  const r = createSession(s,rows,p.name,mode,true,'',mode === '模拟' ? 10 : 0)
  return {s,p,rows,r}
}

test('题内切到背题只标记已看答案，已独立提交的判定保留',()=>{
  const {s,r,rows} = fixture()
  choose(r,rows[0],r.items[0],1)
  assert.equal(r.items[0].verdict,'right')
  assert.equal(visitQuestion(r,0,'背题',true),true)
  visitQuestion(r,1,'背题',true)
  visitQuestion(r,1,'刷题',true)
  choose(r,rows[1],r.items[1],0)
  choose(r,rows[1],r.items[1],2)
  assert.equal(r.items[1].verdict,'right')
  assert.deepEqual(r.items.map(a=>a.assisted),[false,true,false,false,false])
  assert.equal(score(r).independent,1)
  assert.equal(evidence(s).get(rows[1].key).samples,0)
  assert.equal(r.cursor,1)
  assert.equal(r.mode,'刷题')
})

test('从纯背题进入刷题后，未看过的题仍能独立计分',()=>{
  const {r}=fixture('背题')
  visitQuestion(r,4,'背题',false)
  visitQuestion(r,4,'刷题',true)
  assert.equal(r.instant,true)
  assert.equal(r.mode,'刷题')
  assert.deepEqual(r.items.map(a=>a.assisted),[true,false,false,false,true])
  assert.equal(visitQuestion(r,9,'背题',true),false)
  assert.equal(r.cursor,4)
})

test('模拟、诊断与已交卷记录禁止切换到背题',()=>{
  for(const mode of ['诊断','模拟','刷题']){
    const {s,r}=fixture(mode)
    if(mode==='刷题') finish(s,r)
    const copy=structuredClone(r)
    assert.equal(canChangeMode(r),false)
    assert.equal(visitQuestion(r,1,'背题',true),false)
    assert.deepEqual(r,copy)
  }
})

test('首道未答跳过已锁定题并检查空白填空项，错题导航能循环跳过答对项',()=>{
  const {s,r,rows}=fixture()
  assert.equal(unfinishedIndex(r.items),0)
  choose(r,rows[0],r.items[0],0)
  choose(r,rows[1],r.items[1],0)
  choose(r,rows[1],r.items[1],2)
  choose(r,rows[2],r.items[2],1)
  r.items[3].blanks=['7',' ']
  assert.equal(unfinishedIndex(r.items),3)
  r.items[3].blanks[1]='12'
  assert.equal(unfinishedIndex(r.items),4)
  r.items[4].text='部分作答'
  rateAnswer(rows[4],r.items[4],'部分正确')
  finish(s,r)
  assert.equal(unfinishedIndex(r.items),-1)
  assert.equal(nextMistake(r.items,0),4)
  assert.equal(nextMistake(r.items,4),0)
  assert.equal(nextMistake([r.items[0],r.items[1]],0),-1)
  assert.deepEqual(retryRows(s,r,true),[rows[0],rows[4]])
})

test('再练仅限原卷可用版本，不串其他试卷，不悄悄替换历史题',()=>{
  const {s,p,rows}=fixture()
  const r=createSession(s,[rows[2],rows[0],rows[1]],p.name,'刷题',true)
  finish(s,r)
  assert.deepEqual(retryRows(s,r,false),[rows[2],rows[0],rows[1]])
  saveQuestion(s,p,{...rows[0],analysis:'更新参考解析'},questionMeta(rows[0]),rows[0].key)
  s.excluded.push(rows[2].key)
  assert.deepEqual(retryRows(s,r,true),[rows[1]])
  p.archived=true
  assert.deepEqual(retryRows(s,r,false),[])
})
