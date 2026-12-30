import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
const root = '../entry/src/main/ets/domain/'
const { current, newTopic, newSpace } = await import(root + 'Types.ets')
const { available, decodePaper, importPaper, info } = await import(root + 'Bank.ets')
const { createSession, finish, score } = await import(root + 'Practice.ets')
const { errorClues, diagnosisRequest, reasonCandidate, reviewSteps, reviewCard } = await import(root + 'ErrorReview.ets')
const example = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')
function fixture() {
  const s = newSpace()
  const p = importPaper(s, decodePaper(example), info())
  const rows = available(s)
  const r = createSession(s, rows, p.name, '模拟', false, '', 10)
  r.items[0].picked = [0]
  r.items[1].picked = [1, 0]
  r.items[3].blanks = ['2', '']
  finish(s, r, r.started + r.limit * 60000)
  return {s, p, rows, r}
}

test('复盘仅陈述错选、漏项、未作答和时限，归因不改分', () => {
  const {r, rows} = fixture()
  const [one, multi, skip, fill] = r.items
  const points = score(r)
  assert.equal(errorClues(rows[0], one, r), '错选 A')
  assert.equal(errorClues(rows[1], multi, r), '错选 B · 漏选 C')
  assert.deepEqual(multi.picked, [1, 0])
  assert.equal(errorClues(rows[2], skip, r), '本题未打开 · 交卷时已到 10 分钟时限')
  assert.equal(errorClues(rows[3], fill, r), '第 2 空未填 · 第 1 空与参考答案不符')
  assert.equal(errorClues({...rows[3], answerSource: 'student_reference'}, fill, r), '第 2 空未填')
  assert.equal(errorClues(rows[2], {...skip, seen: true}, {...r,finished:r.finished-1}), '本题未作答')
  assert.equal(errorClues(rows[1], multi, {...r,mode:'背题'}), '')
  assert.equal(errorClues(rows[1], {...multi,verdict:'right'}, r), '')
  one.reason = '审题疏漏'
  assert.deepEqual(score(r), points)
  one.reason = ''
  assert.deepEqual(score(r), points)
})

test('数值规则复用判题器，区分缺失单位、单位不符、有效数字和未见计算步骤', () => {
  const {r, rows} = fixture()
  const q = {...rows[4], reference:'3.00', written:{form:'计算',unit:'mg',digits:3,tolerance:'0'}}
  const a = {...r.items[4], text:'3.00'}
  assert.equal(errorClues(q, a, r), '未写单位 mg')
  assert.equal(errorClues(q, {...a,text:'3.00 g'}, r), '单位与要求的 mg 不一致')
  assert.match(errorClues(q, {...a,text:'3mg'}, r), /3 位有效数字/)
  assert.match(errorClues(q, {...a,text:'三毫克'}, r), /数值格式/)
  const manual = {...q,written:{form:'计算',unit:'',digits:0,tolerance:''}}
  assert.match(errorClues(manual, a, r), /未见计算步骤/)
  assert.doesNotMatch(errorClues(manual, {...a,ink:'local ink'}, r), /未见计算步骤/)
  assert.doesNotMatch(errorClues(manual, {...a,text:'3×2÷2=3'}, r), /未见计算步骤/)
})

test('下一步只取可用的前置题和关联练习，兼容知识点合并，保留原题版本制作复习卡', () => {
  const {s, p, rows} = fixture()
  assert.deepEqual(reviewSteps(s, rows[0]).related, [])
  const [target, base] = [newTopic('均值'), newTopic('加法')]
  target.requires = [base.id]
  target.source = 'chunk_A'
  target.aliasIds = ['old_id']
  current(s).topics.push(target, base)
  s.chunks.push({id:target.source,source:'source_A'})
  rows[0].topics = ['old_id']
  rows[1].topics = [base.id]
  rows[2].topics = [target.id]
  rows[3].topics = [target.id]
  rows[4].topics = [target.id]
  rows[4].origin = 'AI 变式'
  let steps = reviewSteps(s, rows[0])
  assert.deepEqual(steps.foundation,[rows[1]])
  assert.deepEqual(steps.related,[rows[4],rows[2]])
  assert.equal(steps.topic,target.id)
  const n = reviewCard(rows[0], steps)
  assert.equal(n.key, rows[0].key)
  assert.equal(n.citation,target.source)
  assert.equal(n.card,true)
  assert.ok(n.body.includes(rows[0].options[1]))
  assert.ok(n.body.includes(rows[0].analysis))
  assert.equal(s.notes.length,0)
  s.excluded.push(rows[4].key)
  rows[2].verified = false
  assert.deepEqual(reviewSteps(s, rows[0]).related,[rows[3]])
  p.archived = true
  steps = reviewSteps(s, rows[0])
  assert.deepEqual(steps.foundation,[])
  assert.deepEqual(steps.related,[])
})

test('AI 候选需补充过程和真实引文，排除手写、图片、已存原因与历史建议', () => {
  const {r, rows} = fixture()
  const q = {...rows[0], stemImages:[{data:'secret-image'}]}
  const a = {...r.items[0],ink:'secret-writing',advice:'secret-advice',reason:'secret-label'}
  for (const missing of ['', '3.00 mg', 'AC', '没有解题过程', '不记得']) {
    assert.throws(() => diagnosisRequest(q,a,missing), /无法判断/)
  }
  const steps = '我以为是最小值，就选择了 9.8。'
  const input = diagnosisRequest(q,a,steps)
  assert.equal(input.stream,false)
  assert.equal(input.ink,undefined)
  assert.doesNotMatch(JSON.stringify(input),/secret-/)
  const body = JSON.parse(input.messages[1].content)
  assert.equal(body.answer,'A')
  assert.ok(body.reference.includes(q.options[1]))
  assert.equal(body.steps,steps)
  const reply = {reason:'审题疏漏', quote:'我以为是最小值', next:'先圈出要计算的统计量。'}
  assert.deepEqual(reasonCandidate(JSON.stringify(reply),steps),reply)
  assert.equal(reasonCandidate('{"reason":"证据不足"}', steps),undefined)
  assert.throws(() => reasonCandidate(JSON.stringify(reply),''), /无法判断/)
  assert.throws(() => reasonCandidate(JSON.stringify({...reply,quote:'我记错了公式'}),steps), /实际步骤/)
  assert.throws(() => reasonCandidate(JSON.stringify({...reply,reason:'能力不足'}),steps), /候选原因/)
  assert.throws(() => reasonCandidate(JSON.stringify({...reply,next:'https://example.com/'}),steps), /外链/)
  assert.equal(a.reason,'secret-label')
})
