import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
const base = '../entry/src/main/ets/domain/'
const { newSpace, newGoal, newTopic, current, GOAL_TYPES } = await import(base+'Types.ets')
const { activate, version, draftPlan } = await import(base+'Planner.ets')
const { addOutline, attachPapers, examples, firstTopic, goalChecks, openPapers, paperPoint,
  storeDraft, weekMinutes } = await import(base+'GoalGuide.ets')
const { planningJob, planPrompt, planSuggestions, acceptPlanDraft, openPlanDraft } = await import(base+'PlanningAI.ets')
const { available, importPaper, info } = await import(base+'Bank.ets')
const { createSession, selection, compose } = await import(base+'Practice.ets')
const { parsePayload } = await import(base+'Integrity.ets')

test('引导示例、目标偏好和每周预算不替用户核实考试信息', () => {
  for (const kind of GOAL_TYPES) assert.equal(examples(kind).length, 3)
  const g = newGoal('2028 年硕士入学考试')
  g.type = '升学'
  g.source = '2027年版招生专业目录'
  g.priority = 3
  g.preference = '应试优先 · 先做填空'
  g.basis = '学过一些'
  g.ability = '能在规定时间内完成'
  g.days = [0, 2, 6]
  const before = JSON.stringify(g)
  assert.equal(weekMinutes(g), 40 * 2 + 54)
  assert.match(goalChecks(g).join(' '), /学校.*不同年份.*科目/)
  const point = firstTopic(g)
  assert.equal(point.objective, g.ability)
  assert.equal(point.priority, 3)
  assert.equal(point.target, 10)
  assert.equal(point.confidence, '听过')
  assert.equal(JSON.stringify(g), before)
  assert.equal(g.verified, '')
})

test('批量录入校验失败时整批保留原稿，避免重复、空行和错误时长', () => {
  const g = newGoal('统计')
  const a = newTopic('抽样')
  const input = [a]
  const result = addOutline(g, input, '平均值\n \n离散程度｜标准差｜30')
  assert.equal(result[0].id, a.id)
  assert.equal(result[2].module, '离散程度')
  assert.equal(result[2].minutes, 30)
  for (const text of ['中位数\n抽样', '第一章 | 平均值 | 0', '第一章 | | 20', 'a|b|3|4']) {
    assert.throws(() => addOutline(g, input, text))
    assert.deepEqual(input, [a])
  }
})

function library() {
  const g = newGoal('本地题库')
  const one = newTopic('已有知识点')
  const s = newSpace(g,[one],'题库导入')
  const draft = {title: '练习题', desc: '', sectionType: 'other', questions:
    Array.from({length: 6}, (_,i) => ({id: 'case_'+i, type: 'single', stem: (i+1)+'+1 等于多少？',
      options: [String(i+2),'0'], answer: ['A'], analysis: '加一。'}))}
  importPaper(s, draft, info())
  const qs = available(s)
  qs[0].topics = [one.id]
  qs[1].verified = false
  s.excluded = [qs[2].key]
  createSession(s, [qs[3]], '继续练习', '刷题', false)
  return {s,qs,one}
}

test('已有空间保存草稿、预览及激活保持原卷、映射和未交卷记录，选定后仅关联可用新题', () => {
  const {s,qs,one} = library()
  const sessions = JSON.stringify(s.sessions)
  const papers = JSON.stringify(s.papers)
  const baseQuestion = JSON.stringify(s.questions)
  const g = newGoal('专项学习')
  const draft = version(g, [one])
  storeDraft(s,draft)
  assert.equal(current(s).id, draft.id)
  assert.equal(s.versions.length,2)
  assert.equal(s.title,g.title)
  const opt = openPapers(s)[0]
  assert.deepEqual(opt.keys, [qs[4].key,qs[5].key])
  const topic = paperPoint(g,[one],opt)
  const v = version(g, [one,topic])
  const plan = draftPlan(s, v, '2027-01-01')
  assert.equal(JSON.stringify(s.questions), baseQuestion)
  activate(s, v, plan)
  assert.throws(() => storeDraft(s, draft), /已经有计划/)
  const binding = {paper: opt.paper, topic: topic.id, keys: opt.keys}
  assert.throws(() => attachPapers(s, [binding,binding]), /已更新/)
  assert.throws(() => attachPapers(s, [{...binding, keys:[opt.keys[0],qs[3].key]}]), /已更新/)
  assert.equal(JSON.stringify(s.questions), baseQuestion)
  attachPapers(s,[binding])
  const restored = parsePayload(JSON.stringify({space:s, files:[]})).space
  assert.equal(JSON.stringify(restored.sessions), sessions)
  assert.equal(JSON.stringify(restored.papers), papers)
  assert.deepEqual(restored.questions.slice(0,4),JSON.parse(baseQuestion).slice(0,4))
  const f = selection('综合')
  f.topic = topic.id
  assert.equal(compose(restored, f).length,2)
  assert.deepEqual(openPapers(restored), [])
})

test('AI 规划仅在勾选后带上学习偏好和可用总时长，额外建议不得替用户修改目标', () => {
  const g = newGoal('数据分析')
  g.preference = '理解优先 · 先画图'
  g.source = '个人文件名'
  g.deadline = '2028-01-01'
  const s = newSpace(g)
  const job = planningJob(s,'','')
  const minimal = JSON.parse(planPrompt(s,job).messages[1].content)
  assert.equal(minimal.preference,undefined)
  assert.equal(minimal.weeklyMinutes,undefined)
  const selected = JSON.parse(planPrompt(s,planningJob(s,'','',true)).messages[1].content)
  assert.equal(selected.preference,g.preference)
  assert.equal(selected.weeklyMinutes,weekMinutes(g))
  assert.ok(!JSON.stringify(selected).includes(g.source))
  assert.ok(!JSON.stringify(selected).includes(g.deadline))
  const item = {title:'均值',module:'基础',objective:'能计算均值',minutes:20,priority:2,target:2,requires:[]}
  const answer = {topics:[item], clarify:['是否有编程基础？'], stages:['先能独立完成手算。']}
  for (const bad of [{clarify:['<script>alert(1)</script>']},{clarify:[] ,stages:'文本'},
    {clarify: Array(6).fill('问题')},{stages: ['https://sample.invalid']}]) {
    assert.throws(() => acceptPlanDraft(s,job,JSON.stringify({...answer,...bad})))
    assert.equal(job.batches[0].accepted,0)
  }
  acceptPlanDraft(s,job,JSON.stringify(answer))
  assert.deepEqual(planSuggestions(job), {clarify:answer.clarify,stages:answer.stages})
  const v = openPlanDraft(s,job)
  assert.deepEqual(v.goal,g)
  assert.equal(current(s).topics.length,0)
  assert.deepEqual(planSuggestions({...job,draft:'{'}),{clarify:[],stages:[]})
})
