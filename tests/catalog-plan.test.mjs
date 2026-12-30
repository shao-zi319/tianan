import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import {readFileSync} from 'node:fs'

const root = '../entry/src/main/ets/domain/'
const {current, newTopic} = await import(root + 'Types.ets')
const {decodePaper, importPaper, info, available} = await import(root + 'Bank.ets')
const {practiceSpace, batchUpdate, matchingSession} = await import(root + 'LocalCatalog.ets')
const {createSession, finish, practiceProgress} = await import(root + 'Practice.ets')
const {draftPlan, activate, daily} = await import(root + 'Planner.ets')
const {catalogTasks, displayPaperTitle, lastScore, bindUnused, linkableKeys} = await import(root + 'CatalogPlan.ets')
const {linkPractice} = await import(root + 'PlanCredit.ets')
const {dateKey, plusDays} = await import(root + 'Common.ets')
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')
const noon = new Date(2026, 11, 28, 12).getTime()
const day = dateKey(noon)

function make(target = 2) {
  const s = practiceSpace('统计入门', '定量分析')
  const topic = current(s).topics[0]
  topic.target = target
  topic.minutes = 5
  const paper = importPaper(s, decodePaper(sample), info(topic.id, '本地导入'), '定量分析')
  const plan = draftPlan(s, current(s), day)
  plan.created = noon
  activate(s, current(s), plan)
  const task = plan.tasks.find(t => t.kind === '练习')
  return {s, topic, paper, plan, task, rows: available(s)}
}

test('目录仅展示今天已启用且排进预算的计划，不影响草稿、休息日、暂停或归档', () => {
  const {s, task, paper} = make()
  const snapshot = JSON.stringify(s)
  assert.deepEqual(catalogTasks(s, day), [{task, paper: paper.id, resume: '', count: 2}])
  assert.equal(JSON.stringify(s), snapshot)
  assert.deepEqual(catalogTasks(s, plusDays(day, -1)), [])
  current(s).goal.overrides = [{date: day, minutes: 0}]
  assert.deepEqual(catalogTasks(s, day), [])
  current(s).goal.overrides = []
  for (const state of ['已暂停', '已归档', '草稿']) {
    s.state = state
    assert.deepEqual(catalogTasks(s, day), [])
  }
  s.state = '学习中'
  s.planId = ''
  assert.deepEqual(catalogTasks(s, day), [])
})

test('从科目选专项后优先续答原卷，交卷回写原任务，未作答题可再次练习', () => {
  const {s, task, paper, rows} = make()
  const r = createSession(s, rows.slice(0, 2), '专项', '刷题', true, task.id, 0, noon + 1)
  assert.equal(catalogTasks(s, day)[0].resume, r.id)
  r.items[0].picked = [1]
  finish(s, r, noon + 2)
  assert.equal(catalogTasks(s, day)[0].count, 1)
  assert.equal(catalogTasks(s, day)[0].resume, '')
  const next = createSession(s, [rows[1]], paper.name, '刷题', false, task.id, 0, noon + 3)
  next.items[0].picked = [0, 2]
  finish(s, next, noon + 4)
  assert.equal(practiceProgress(s).byTask.get(task.id).size, 2)
  assert.deepEqual(catalogTasks(s, day), [])
  assert.equal(daily(s, day).completed.filter(t => t.id === task.id).length, 1)
})

test('多个题库可完成同一练习，拆分后按未排除的核验题计数，未完成卷不重复开练', () => {
  const {s, paper, task, rows} = make(6)
  batchUpdate(s, paper.id, rows.slice(0, 2).map(q => q.key), '', '另一套', [], false, 0)
  const second = s.papers.find(p => p.id !== paper.id)
  s.excluded = [paper.keys[0]]
  const before = catalogTasks(s, day)
  assert.equal(before.length, 2)
  assert.equal(before.find(t => t.paper === paper.id).count, 2)
  assert.equal(before.find(t => t.paper === second.id).count, 2)
  assert.equal(before.every(t => t.task.id === task.id), true)
  second.archived = true
  assert.deepEqual(catalogTasks(s, day).map(t => t.paper), [paper.id])
  second.archived = false
  const subset = available(s, second.id)
  const r = createSession(s, subset, second.name, '刷题', true, task.id, 0, noon + 5)
  assert.deepEqual(catalogTasks(s, day), [{task, paper: second.id, count: 2, resume: r.id}])
  // A new revision cannot change the content of a frozen unfinished paper.
  batchUpdate(s, second.id, [], '', '', [], false, 2)
  assert.equal(catalogTasks(s, day)[0].resume, r.id)
  assert.deepEqual(r.items.map(a => a.key), subset.map(q => q.key))
})

test('归并后的知识点保持旧资料关联，不会把一题或同日拆开的任务重复计入目录', () => {
  const {s, topic, rows, plan, task} = make(6)
  const old = newTopic('旧版统计')
  topic.aliasIds = [old.id]
  rows.forEach(q => { q.topics = [old.id, topic.id] })
  plan.tasks.push({...task, id: 'later'})
  assert.equal(catalogTasks(s, day).length, 1)
  assert.equal(catalogTasks(s, day)[0].count, 5)
  rows[0].verified = false
  assert.equal(catalogTasks(s, day)[0].count, 4)
})

test('整卷得分与原版格式一致，选择计入今日练习后仍显示整卷成绩', () => {
  const {s, rows, paper, task} = make()
  paper.name = '定量分析 · 单元一'
  assert.equal(displayPaperTitle(paper), '单元一')
  paper.name = '其他课程 · 第一讲'
  assert.equal(displayPaperTitle(paper), paper.name)
  const r = createSession(s, rows, paper.name, '刷题', false, '', 0, noon + 1)
  r.items[0].picked = [1]
  finish(s, r, noon + 2)
  assert.match(lastScore(r), /^上次 20 分 · 答对 1 \/ 5 题/)
  linkPractice(s, r.id, task.id, day)
  assert.equal(matchingSession(s, rows, true)?.id, r.id)
  assert.equal(catalogTasks(s, day)[0].count, 1)
  assert.equal(matchingSession(s, rows.slice(1), true), undefined)
})

test('启用计划后可补关联本卷的可用新题，跳过旧作答、未完成卷、已关联、排除和未审核题', () => {
  const {s, rows, topic, paper} = make()
  rows.forEach(q => { q.topics = [] })
  const r = createSession(s, [rows[0]], '已有记录', '刷题', false, '', 0, noon)
  r.items[0].picked = [1]
  finish(s, r, noon+1)
  createSession(s, [rows[1]], '待续答', '刷题', false, '', 0, noon+2)
  s.excluded = [rows[2].key]
  rows[3].verified = false
  assert.deepEqual(catalogTasks(s, day), [])
  const keys = linkableKeys(s, paper.id)
  assert.deepEqual(keys, [rows[4].key])
  const before = JSON.stringify(s.sessions)
  assert.throws(() => bindUnused(s, paper.id, topic.id, [...keys,rows[0].key]))
  assert.deepEqual(rows[4].topics, [])
  bindUnused(s, paper.id, topic.id, keys)
  assert.equal(catalogTasks(s, day)[0].count, 1)
  assert.equal(JSON.stringify(s.sessions), before)
  assert.deepEqual(linkableKeys(s, paper.id), [])
  assert.throws(() => bindUnused(s, paper.id, topic.id, keys))
})
