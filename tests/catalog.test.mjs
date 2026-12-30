import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'

const root = '../entry/src/main/ets/domain/'
const { current, newTopic, activePlan } = await import(root+'Types.ets')
const { decodePaper, importPaper, newPaper, currentQuestions, info, coverage, available } = await import(root+'Bank.ets')
const { localSubjects, localTerms, sectionOf, paperMatches, classify, catalogFields, practiceSpace, exportLocal,
  importFields, batchUpdate, matchingSession, swapChoice, suggestTopics, saveMinima, reviewRequest } =
  await import(root+'LocalCatalog.ets')
const { createSession } = await import(root+'Practice.ets')
const { draftPlan, activate, markLearned, restorePlan } = await import(root+'Planner.ets')
const { changesSince } = await import(root+'PlanDiff.ets')
const { parsePayload } = await import(root+'Integrity.ets')
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')

function fixture() {
  const s = practiceSpace('描述统计', '定量分析')
  const topic = current(s).topics[0]
  const paper = importPaper(s, decodePaper(sample), info(topic.id, '本地导入'), '定量分析')
  return {s,topic,paper,rows:available(s)}
}
const roundtrip = space => parsePayload(JSON.stringify({space, files:[]})).space

test('首次导入无需计划，兼容旧分类，按学期分组，题库跨专业检索', () => {
  const {s,paper} = fixture()
  assert.equal(s.planId, '')
  assert.equal(s.title,'本地题库')
  assert.equal(current(s).origin,'题库导入')
  assert.deepEqual(roundtrip(s),s)
  classify(paper,{chapter:'定量分析',semester:'2026 春季',major:'制药',section:'chapter'})
  const other = newPaper(s,'第一章测验','定量分析 · 第 1 章')
  const hidden = newPaper(s,'考前试卷','大学数学')
  hidden.archived = true
  const list = localSubjects(s)
  assert.equal(list.length,1)
  assert.equal(list[0].count,5)
  assert.equal(list[0].papers.length,2)
  assert.equal(localSubjects(s,true)[0].title,'大学数学')
  assert.equal(sectionOf(other),'assessment')
  assert.equal(sectionOf(paper),'chapter')
  assert.equal(localTerms(list[0].papers).length,2)
  assert.equal(paperMatches(paper,'制药'),true)
  assert.equal(paperMatches(paper,'春季'),true)
  assert.equal(paperMatches(paper,'章节'),true)
  assert.deepEqual(roundtrip(s),s)
  paper.section='invented'
  assert.throws(() => roundtrip(s))
})

test('按选中题目导出可重新导入，JSON 保留分类，排除题不导出', () => {
  const {s,paper} = fixture()
  classify(paper,{chapter:'统计学',semester:'春季',major:'理学',section:'assessment'})
  s.excluded.push(paper.keys[0])
  const json = exportLocal(s,paper,false,paper.keys.slice(0,3))
  const parsed = decodePaper(json)
  assert.equal(parsed.questions.length,2)
  assert.deepEqual(importFields(json,parsed.sectionType),catalogFields(paper))
  assert.throws(() => exportLocal(s,paper,true,[paper.keys[0]]))
  assert.equal(decodePaper(exportLocal(s,paper,true,[])).questions.length,4)
  assert.equal(importFields('{"localCatalog":{"chapter":"X","major":true}}','other').chapter,'')
})

test('续练只匹配同一顺序和版本，批量拆分、合并保留旧作答与待核验和排除标记', () => {
  const {s,rows,paper} = fixture()
  const session = createSession(s,rows,paper.name,'刷题',true)
  const old = JSON.stringify(rows)
  assert.equal(matchingSession(s,rows,false,'刷题').id,session.id)
  assert.equal(matchingSession(s,rows,false,'背题'),undefined)
  assert.equal(matchingSession(s,rows.slice().reverse(),false),undefined)
  s.excluded.push(rows[0].key)
  assert.equal(batchUpdate(s,paper.id,paper.keys.slice(0,2),'','分册',[],false,0),2)
  assert.equal(s.papers.length,2)
  const dest = s.papers[0]
  assert.equal(dest.keys.length,2)
  assert.equal(available(s,dest.id).length,1)
  assert.equal(paper.keys.length,3)
  assert.equal(JSON.stringify(rows),old)
  assert.equal(batchUpdate(s,dest.id,[],paper.id,'',[],false,0),2)
  assert.equal(dest.keys.length,0)
  assert.equal(paper.keys.length,5)
  assert.equal(matchingSession(s,currentQuestions(s),false),undefined)
  assert.deepEqual(session.items.map(i=>i.key),rows.map(q=>q.key))
  assert.equal(s.excluded.length,3)
  assert.deepEqual(roundtrip(s),s)
})

test('批量修改按键选择且拒绝过期版本，关联知识点和难度更新不隐式核验', () => {
  const {s,paper,rows,topic} = fixture()
  const second = newTopic('中位数')
  current(s).topics.push(second)
  const key=rows[1].key
  rows[1].verified=false
  assert.equal(batchUpdate(s,paper.id,[key],'','',[second.id],true,2),1)
  assert.equal(currentQuestions(s)[1].verified,false)
  assert.equal(available(s).length,4)
  assert.equal(currentQuestions(s)[1].level,2)
  assert.equal(currentQuestions(s)[1].id,rows[1].id)
  assert.deepEqual(rows[1].topics,[topic.id])
  assert.deepEqual(currentQuestions(s)[1].topics,[second.id])
  assert.throws(()=>batchUpdate(s,paper.id,[key],'','',[],true,0))
  assert.throws(()=>batchUpdate(s,paper.id,[],'','',['not-in-map'],true,0))
  assert.deepEqual(roundtrip(s),s)
})

test('分项最低量以题型与难度计算，调整与回退保留活动，备份兼容旧版本', () => {
  const {s,topic,rows} = fixture()
  activate(s,current(s),draftPlan(s,current(s)))
  const first=activePlan(s)
  markLearned(s,first.tasks.find(t=>t.kind==='学习'))
  const task=first.tasks.find(t=>t.kind==='练习')
  createSession(s,rows,'任务练习','刷题',true,task.id)
  const minima = Array(15).fill(0)
  minima[0]=1
  minima[1]=2
  const before = JSON.stringify(first)
  saveMinima(s,topic.id,minima)
  assert.equal(coverage(s)[0].gap,2)
  assert.equal(coverage(s)[0].cells[0],1)
  assert.equal(coverage(s)[0].cells[1],0)
  assert.equal(current(s).topics[0].minima[1],2)
  assert.deepEqual(activePlan(s).tasks,first.tasks)
  assert.equal(JSON.stringify(first),before)
  assert.equal(topic.minima,undefined)
  assert.match(changesSince(s,first,activePlan(s)).join(' '),/最低题量/)
  assert.equal(s.activity.length,1)
  assert.deepEqual(roundtrip(s),s)
  restorePlan(s,first)
  assert.equal(coverage(s)[0].gap,0)
  assert.equal(s.activity.length,1)
  assert.deepEqual(roundtrip(s),s)
  assert.throws(()=>saveMinima(s,topic.id,Array(15).fill(1)))
  assert.throws(()=>saveMinima(s,topic.id,[-1]))
  assert.equal(s.plans.length,3)
})

test('选项移位保留多选答案归属，知识点仅对名称出现的项目给建议', () => {
  const {rows} = fixture()
  const q = rows[1]
  const next = swapChoice(q,2,1)
  assert.deepEqual(next.answer,['A','B'])
  assert.deepEqual(q.answer,['A','C'])
  assert.equal(next.options[1],q.options[2])
  assert.throws(()=>swapChoice(rows[2],0,1))
  const t=newTopic('极差')
  const skip=newTopic('中位数')
  skip.skipped=true
  assert.deepEqual(suggestTopics([t,skip],'第二章','对比极差和中位数'),[t.id])
})

test('独立复核按白名单传送题目，默认不带答案，始终不带题图、路径与出处', () => {
  const {rows}=fixture()
  const q={...rows[0],citation:'private-source',model:'private-model',
    stemImages:[{id:'private-image'}],analysis:'private-analysis'}
  const request=reviewRequest(q,false)
  assert.equal(request.stream,false)
  assert.doesNotMatch(JSON.stringify(request),/private-/)
  assert.deepEqual(Object.keys(JSON.parse(request.messages[1].content)),['task','type','stem','options'])
  const withAnswer=reviewRequest(q,true)
  const body=JSON.parse(withAnswer.messages[1].content)
  assert.deepEqual(body.answer,q.answer)
  assert.equal(body.analysis,'private-analysis')
  assert.doesNotMatch(JSON.stringify(withAnswer),/private-(source|model|image)/)
})
