import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { codec, packed, unpack } from './archive-fixture.mjs'

const domain = name => import('../entry/src/main/ets/domain/' + name + '.ets')
const { newSpace, newGoal, current, activePlan } = await domain('Types')
const { dateKey, plusDays } = await domain('Common')
const { storeDraft } = await domain('GoalGuide')
const { analyzeSource, addSource, chunkOf, saveNote, recordCard } = await domain('Library')
const { planningJob, openPlanDraft } = await domain('PlanningAI')
const { version, draftPlan, activate, daily, markLearned } = await domain('Planner')
const { profile } = await domain('Model')
const { pendingRequests, acceptBatch } = await domain('Jobs')
const { bankQueue, buildEstimate } = await domain('BankQueue')
const { available, currentQuestions, saveQuestion, questionMeta, paperOf, coverage } = await domain('Bank')
const { selection, createSession, choose, finish, score, candidates, evidence, summarize } = await domain('Practice')
const { topicActions, dailyPaper } = await domain('StudyFlow')
const { groupedMatches, linkPractice, practiceGaps } = await domain('PlanCredit')
const { reviewCard, reviewSteps } = await domain('ErrorReview')

// Synthesize only the provider replies. The prompts, parsers, draft, reviews,
// scoring and binary backup all go through the same domain code as the app.
function reply(space, job, index, body) {
  if (!space.jobs.includes(job)) space.jobs.push(job)
  const batch = job.batches[index]
  job.state = batch.state = '运行中'
  acceptBatch(space, job, batch, JSON.stringify(body), '本地合成样本')
  assert.equal(batch.state, '已完成', batch.error)
}
const payload = request => JSON.parse(request.messages[1].content)
const topic = (title, evidence, requires=[]) => ({
  title, module:'描述统计', objective:'能独立计算' + title, minutes:10, target:1, priority:2, requires, evidence
})

test('空白空间从资料规划到核验、当日练习、错题重做、卡片与备份恢复，保留同一份证据和任务进度', async () => {
  const s = newSpace()
  const now = new Date(2030, 3, 8, 9).getTime()
  const day = dateKey(now)
  const tomorrow = plusDays(day, 1)
  const goal = newGoal('统计学入门')
  goal.ability = '从一组数字计算平均数与极差'
  goal.deadline = plusDays(day, 6)
  const draft = version(goal, [])
  draft.guideStep = 3
  storeDraft(s, draft)
  assert.equal(s.state, '草稿')
  assert.equal(activePlan(s), undefined)
  assert.equal(current(s).guideStep, 3)

  const text = '# 平均数\n用所有数之和除以个数。\n\n# 极差\n用最大值减去最小值。'
  const file = codec.encode(text)
  const digest = await codec.digest(file)
  const material = analyzeSource('练习教材.md', 'md', digest, file.byteLength, [text])
  addSource(s, material)
  assert.equal(material.chunks.length, 2)
  const [mean, range] = material.chunks
  // Send in the opposite order to catch a mixup of excerpt numbers and chapter order.
  const planJob = planningJob(s, '', range.id, false, [mean.id])
  const input = payload(pendingRequests(s, planJob)[0])
  assert.deepEqual(input.excerpts, [range.text, mean.text])
  assert.equal(input.goal, goal.title)
  reply(s, planJob, 0, {topics:[topic('平均数', 2), topic('极差', 1, ['平均数'])]})
  const proposal = openPlanDraft(s, planJob)
  const [a, b] = proposal.topics
  assert.deepEqual([a.source, b.source], [mean.id, range.id])
  assert.deepEqual(b.requires, [a.id])
  const preview = draftPlan(s, proposal, day)
  preview.created = now - 1 // Freeze the plan clock as well as the quiz clock.
  assert.equal(current(s).topics.length, 0)
  assert.equal(activePlan(s), undefined)
  assert.deepEqual(preview.missing, [])
  assert.deepEqual(preview.tasks.map(t => [t.date, t.topic, t.kind]),
    [[day,a.id,'学习'], [day,a.id,'练习'], [day,b.id,'学习'], [day,b.id,'练习']])
  activate(s, proposal, preview)
  assert.equal(current(s).guideStep, undefined)
  assert.equal(activePlan(s).goalVersion, current(s).id)
  assert.equal(daily(s, day).tasks.length, 4)
  assert.equal(practiceGaps(s, daily(s, day).tasks).size, 2)

  const queue = bankQueue(s)
  assert.equal(queue.count, 2)
  const estimate = buildEstimate(s, profile(), queue, [a.id, b.id], '描述统计自测',
    ['single'], 1, 3, true, false)
  const job = estimate.job
  const prompts = pendingRequests(s, job).map(payload)
  assert.deepEqual(prompts.map(p => [p.topic, p.excerpt]), [['平均数', mean.text], ['极差', range.text]])
  reply(s, job, 0, {questions:[{type:'single', stem:'4 和 8 的平均数是多少？',
    options:['6','12'], answer:['A'], analysis:'两数相加等于 12，再除以 2 得 6。'}]})
  reply(s, job, 1, {questions:[{type:'single', stem:'3、7、9 的极差是多少？',
    options:['9','6'], answer:['B'], analysis:'最大值 9 减去最小值 3 等于 6。'}]})
  const rows = currentQuestions(s, job.paper)
  assert.equal(rows.length, 2)
  assert.equal(bankQueue(s).reviewing, 2)
  assert.deepEqual(available(s), [])
  assert.throws(() => createSession(s, rows, '提前练习', '刷题', false), /尚未核验/)
  const sheet = () => dailyPaper(s, daily(s, day), day, selection('今日'))
  assert.deepEqual(sheet(), [])
  for (const [i, q] of rows.entries()) {
    assert.equal(q.verified, false)
    assert.equal(q.citation, [mean,range][i].id)
    const verified = saveQuestion(s, paperOf(s, q.paper), q, {...questionMeta(q), verified:true}, q.key)
    assert.equal(verified.id, q.id)
    assert.notEqual(verified.key, q.key)
    assert.equal(verified.revision, 2)
    assert.equal(available(s).length, i + 1)
    assert.equal(bankQueue(s).reviewing, 1 - i)
    assert.equal(sheet().length, i + 1)
  }
  assert.deepEqual(coverage(s).map(c => c.gap), [0,0])
  assert.equal(practiceGaps(s, daily(s, day).tasks).size, 0)
  for (const t of current(s).topics) {
    const action = topicActions(s, t.id, day)
    assert.equal(action.ready, 1)
    markLearned(s, action.learning, day)
  }

  const questions = sheet()
  const session = createSession(s, questions, '今日练习', '刷题', false, '', 0, now)
  questions.forEach((q, i) => choose(session, q, session.items[i], 0, now + i))
  finish(s, session, now + 60000)
  assert.equal(score(session).wrong, 1)
  assert.equal(groupedMatches(s, session, day).length, 2)
  const spent = daily(s, day).spent
  linkPractice(s, session.id, '*', day)
  assert.equal(daily(s, day).spent, spent)
  assert.equal(daily(s, day).completed.length, 4)
  const wrong = candidates(s, selection('错题'), day)
  assert.equal(wrong.length, 1)
  assert.equal(wrong[0].citation, range.id)
  assert.deepEqual(sheet(), wrong)
  const card = reviewCard(wrong[0], reviewSteps(s, wrong[0]))
  card.due = day
  saveNote(s, card)
  assert.equal(card.key, wrong[0].key)
  assert.equal(topicActions(s, b.id, day).cards, 1)
  const retry = createSession(s, wrong, '错题重做', '刷题', true, '', 0, now + 120000)
  choose(retry, wrong[0], retry.items[0], 1, now + 125000)
  finish(s, retry, now + 130000)
  recordCard(s, card.id, true, day)
  assert.equal(score(retry).points, 1)
  assert.equal(score(retry).wrong, 0)
  assert.equal(topicActions(s, b.id, day).cards, 0)
  assert.equal(daily(s, tomorrow).cards, 1)
  assert.equal(score(session).wrong, 1)
  assert.deepEqual(candidates(s, selection('错题'), day), [])
  assert.equal(evidence(s).get(wrong[0].key).due, tomorrow)
  assert.deepEqual(sheet(), [])
  assert.equal(daily(s, day).completed.length, 4)
  assert.equal(daily(s, tomorrow).reviews, 2)

  const {bytes} = await packed({space:s, bodies:new Map([[digest,file]])})
  const check = await unpack(bytes)
  const restored = []
  const result = await unpack(bytes, check.stamp, async (space, source, bytes) => {
    restored.push([space.id, source.digest, codec.decode(bytes)])
  })
  assert.deepEqual(restored, [[s.id, digest, text]])
  const copy = result.directory.space
  assert.deepEqual(copy, s)
  assert.equal(chunkOf(copy, copy.notes[0].citation).text, range.text)
  assert.deepEqual(daily(copy, day), daily(s, day))
  assert.deepEqual(summarize(copy, tomorrow), summarize(s, tomorrow))
  assert.equal(evidence(copy).get(wrong[0].key).history, 2)
  assert.equal(candidates(copy, selection('到期'), tomorrow).length, 2)
  assert.equal(bankQueue(copy).count, 0)
  assert.equal(draftPlan(copy, current(copy), tomorrow).required, 0)
})
