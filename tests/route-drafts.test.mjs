import './ark-loader.mjs'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import assert from 'node:assert/strict'

const root = new URL('../entry/src/main/ets/', import.meta.url)
const { newSpace, newTopic } = await import(new URL('domain/Types.ets', root))
const { available, decodePaper, importPaper, info } = await import(new URL('domain/Bank.ets', root))
const { createSession } = await import(new URL('domain/Practice.ets', root))
const { PLAN_JOB, BANK_JOB } = await import(new URL('domain/PlanningAI.ets', root))
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')

// Exercise the actual controller methods before the first @Builder. Native widgets,
// lifecycle decorators and the device's database are outside this Node test.
async function controller(path) {
  const url = new URL(path + '.ets', root)
  let src = readFileSync(url, 'utf8')
  if (path.startsWith('ui/')) {
    const boundary = src.indexOf('@Builder')
    assert.ok(boundary > 0, path)
    src = src.slice(0, boundary).replace('export struct ', 'export class ') + '\n}'
  }
  src = src.replace(/^import [^;]+? from '([^']+)';/gm, (line, spec) => {
    if (spec === './StudyRepository') return 'class StudyRepository {}'
    if (!/^\.\.\/(domain|model)\//.test(spec)) return ''
    return line.replace(spec, new URL(spec + '.ets', url).href)
  }).replace(/@(Observed|Component|ObjectLink|State|Prop|Consume)\b/g, '')
    .replace(/@Watch\('[a-zA-Z0-9_]+'\)/g, '')
  if (path === 'ui/BankViews' || path === 'ui/BankDirectory') {
    src = 'class Scroller { y = 0; currentOffset(){return {yOffset:this.y}} scrollTo(offset){this.y=offset.yOffset} }\n' + src
  }
  const code = stripTypeScriptTypes(src) + '\n//# sourceURL=' + url.href
  return import('data:text/javascript;base64,' + Buffer.from(code).toString('base64'))
}

const { Workspace } = await controller('services/Workspace')
const { TutorViews } = await controller('ui/TutorViews')
const { ModelChoice } = await controller('ui/AIControls')
const { AIJobs } = await controller('ui/AIJobs')
const { BankViews } = await controller('ui/BankViews')
const { BankDirectory } = await controller('ui/BankDirectory')
const { CoverageGrid } = await controller('ui/CoverageGrid')

function fixture() {
  const ws = new Workspace()
  const first = newTopic('统计'), second = newTopic('代数')
  const s = newSpace(undefined, [first, second])
  importPaper(s, decodePaper(sample), info(first.id))
  ws.space = s
  ws.spaces = [s]
  const pending = []
  ws.confirmLeave = action => pending.push(action)
  function enter(Component, props = {}) {
    const view = Object.assign(new Component(), {ws}, props)
    view.getUIContext = () => ({ getFocusController: () => ({clearFocus() {}}) })
    view.aboutToAppear?.()
    return view
  }
  return { ws, s, first, second, enter, pending }
}

test('复盘 → 导师 → 设置 → 添加模型，逐层返回保留题号、评阅作答与引用选择', () => {
  const { ws, s, first, enter, pending } = fixture()
  const rows = available(s)
  const r = createSession(s, rows, '试卷', '刷题', true)
  const index = rows.length - 1
  r.items[index].checked = true
  r.items[index].ink = 'image-not-in-draft'
  ws.go('复盘', r.id, '1')
  ws.remember(String(index))
  ws.tutorSession = r.id
  ws.tutorAnswer = '原稿（含手写）'
  ws.tutor('评阅作答', first.id, 'previous-source', rows[index].key)
  const editor = enter(TutorViews)
  assert.equal(editor.written, '原稿')
  assert.equal(editor.fixedMode, true)
  editor.shareInk = true
  editor.prompt = '核对推导'
  editor.citation = ''
  editor.written = '补充手写'
  enter(ModelChoice).settings()
  assert.ok(!JSON.stringify(ws.stack).includes('image-not-in-draft'))
  ws.go('添加模型')
  ws.back()
  ws.switchTab('题库')
  assert.equal(ws.router.page, '模型设置')
  assert.equal(pending.length, 1)
  pending.pop() // 继续编辑
  ws.back()
  const resumed = enter(TutorViews)
  const input = resumed.contextInput()
  assert.equal(input.mode, '评阅作答')
  assert.equal(input.key, rows[index].key)
  assert.equal(input.session, r.id)
  assert.equal(input.withInk, true)
  assert.equal(input.citation, '')
  assert.equal(input.prompt, '核对推导')
  assert.equal(input.answer, '补充手写')
  assert.equal(resumed.prepared, undefined)
  ws.back()
  pending.pop()() // 放弃并返回
  assert.equal(ws.router.page, '复盘')
  assert.equal(ws.router.detail, String(index))
  ws.tutor('分步讲解')
  const fresh = enter(TutorViews)
  assert.equal(fresh.written, '')
  assert.equal(fresh.prompt, '')
  assert.equal(fresh.shareInk, false)
})

test('已有历史的追问返回编辑态，嵌套打开其他对话不会覆盖本会话', () => {
  const { ws, s, first, enter } = fixture()
  ws.tutor('依据资料', first.id, 'ref1')
  const thread = ws.router.id
  s.chats.push({thread, id: 'chat1', prompt: '最初提问', answer: '已回复'})
  const tutor = enter(TutorViews)
  tutor.sent = false
  tutor.prompt = '继续追问'
  tutor.includeHistory = true
  enter(ModelChoice).settings()
  ws.back()
  const restored = enter(TutorViews)
  assert.equal(restored.sent, false)
  assert.equal(restored.prompt, '继续追问')
  assert.ok(restored.includeHistory)
  restored.sent = true
  ws.go('阅读资料')
  ws.tutor('分步讲解')
  enter(TutorViews)
  ws.back()
  ws.back()
  const input = enter(TutorViews).contextInput()
  assert.equal(input.thread, thread)
  assert.equal(input.citation, 'ref1')
  assert.equal(input.topic, first.id)
})

test('AI 规划与出题的嵌套草稿相互独立，切主栏丢弃，切空间清空', () => {
  const { ws, second, enter, pending } = fixture()
  ws.go(PLAN_JOB)
  const planning = enter(AIJobs)
  planning.instructions = '额外要求'
  planning.citation = 'source1'
  planning.personalized = true
  enter(ModelChoice).settings()
  ws.back()
  const restored = enter(AIJobs)
  assert.equal(restored.instructions, '额外要求')
  assert.equal(restored.citation, 'source1')
  assert.ok(restored.personalized && ws.hasEdits())
  ws.go('任务中心')
  enter(AIJobs)
  ws.go(BANK_JOB)
  const bank = enter(AIJobs)
  assert.ok(!ws.hasEdits())
  bank.kinds = ['judge']
  bank.batchSize = '5 题'
  bank.paperName = '自定义'
  bank.level = '挑战'
  bank.choose([second.id])
  bank.citation = 'ref2'
  enter(ModelChoice).settings()
  ws.back()
  const writing = enter(AIJobs)
  assert.equal(writing.paperName, '自定义')
  assert.equal(writing.citation, 'ref2')
  assert.equal(writing.batchSize, '5 题')
  assert.deepEqual(writing.kinds, ['judge'])
  assert.deepEqual(writing.selected, [second.id])
  assert.equal(writing.preview, undefined)
  ws.back()
  pending.pop()()
  enter(AIJobs)
  ws.back()
  assert.equal(enter(AIJobs).instructions, '额外要求')
  enter(ModelChoice).settings()
  ws.switchTab('首页')
  pending.pop()()
  ws.go(PLAN_JOB)
  const fresh = enter(AIJobs)
  assert.equal(fresh.instructions, '')
  assert.ok(!ws.hasEdits())
  fresh.instructions = '空间 A'
  enter(ModelChoice).settings()
  const other = newSpace()
  ws.repo.read = () => other
  ws.repo.writePrefs = () => {}
  ws.switchTo(other.id)
  assert.equal(ws.space.id, other.id)
  ws.go(PLAN_JOB)
  assert.equal(enter(AIJobs).instructions, '')
  ws.back()
  assert.equal(ws.router.page, '计划')
})

test('分项题量有改动时，收起、切知识点、切换筛选、跳页和返回都询问保留', () => {
  const { ws, first, second, enter, pending } = fixture()
  ws.go('题库建设')
  const bank = enter(BankViews)
  bank.toggleGrid(first.id)
  const grid = enter(CoverageGrid, { row: bank.matrix[0], dirty: value => { bank.gridChanged = value } })
  grid.selected = 0
  grid.set('2')
  assert.ok(ws.hasEdits())
  bank.toggleGrid(first.id)
  bank.toggleGrid(second.id)
  bank.gapsOnly(true)
  bank.fromGrid('AI 出题')
  ws.back()
  assert.equal(pending.length, 5)
  assert.equal(bank.expanded, first.id)
  assert.equal(bank.showGaps, false)
  assert.equal(ws.router.page, '题库建设')
  assert.equal(grid.values[0], 2)
  grid.reset()
  assert.ok(!ws.hasEdits())
  grid.selected = 0
  grid.set('3')
  bank.toggleGrid(second.id)
  pending.pop()()
  assert.equal(bank.expanded, second.id)
  assert.ok(!ws.hasEdits())
})

test('搜索科目后按原版规则精简搜索词，返回仍恢复目录原词、已展开数量和滚动位置', async () => {
  const { ws, s, enter } = fixture()
  s.papers[0].chapter = '定量分析'
  ws.go('题库')
  const listing = enter(BankDirectory)
  listing.catalogQuery = '定量'
  listing.queryChanged()
  assert.equal(listing.terms.length, 1)
  listing.visible = 45
  listing.scroller.y = 273
  listing.openSubject(listing.terms[0].subjects[0], listing.terms[0].title)
  assert.equal(ws.router.page, '科目题库')
  const detail = enter(BankDirectory)
  // Matching every paper by course title should open an unfiltered paper list.
  assert.equal(detail.catalogQuery, '')
  assert.equal(detail.papers.length, 1)
  // During a transition, changes to the new search bar cannot corrupt the departing page.
  listing.catalogQuery = '新词'
  listing.queryChanged()
  assert.equal(listing.filter.query, '定量')
  listing.aboutToDisappear()
  detail.aboutToDisappear()
  ws.back()
  const restored = enter(BankDirectory)
  assert.equal(restored.catalogQuery, '定量')
  assert.equal(restored.visible, 45)
  await new Promise(resolve => setTimeout(resolve, 190))
  assert.equal(restored.searching, false)
  restored.restorePosition()
  assert.equal(restored.scroller.y, 273)
  restored.aboutToDisappear()
})

test('设置常驻独立入口，退出不重开已放弃的计划编辑器，设置子页面仍选中设置',()=>{
  const { ws, pending }=fixture()
  ws.switchTab('计划')
  ws.go('新建目标')
  ws.hasEdits=()=>true
  ws.switchTab('设置')
  assert.equal(ws.router.page,'新建目标')
  assert.equal(ws.inSettings(),false)
  pending.pop()()
  assert.equal(ws.inSettings(),true)
  ws.go('模型设置')
  assert.equal(ws.inSettings(),true)
  ws.back()
  assert.equal(ws.router.page,'设置')
  ws.back()
  assert.equal(ws.router.page,'计划')
  assert.equal(ws.inSettings(),false)
  ws.switchTab('我的')
  ws.go('设置')
  ws.switchTab('设置')
  ws.back()
  assert.equal(ws.router.page,'我的')
  const labels=[]
  ws.quizNavigate=label=>labels.push(label)
  ws.switchTab('设置')
  ws.switchTab('计划')
  assert.deepEqual(labels,['设置','计划'])
  assert.equal(ws.router.page,'我的')
})

const { GoalEditor } = await controller('ui/GoalEditor')

test('新建目标 → 导入教材 → AI 草稿 → 审阅和修改 → 确认计划，始终留在同一学习空间', async () => {
  const { ws, enter } = fixture()
  const { current } = await import(new URL('domain/Types.ets',root))
  const { planningJob, acceptPlanDraft } = await import(new URL('domain/PlanningAI.ets',root))
  const { analyzeSource, addSource } = await import(new URL('domain/Library.ets',root))
  ws.repo.save = () => {}
  ws.repo.list = () => [ws.space]
  ws.toast = () => {}
  ws.fail = e => { throw e }
  ws.go('计划')
  ws.go('新建目标')
  const wizard=enter(GoalEditor)
  wizard.goal.title='了解统计'
  wizard.goal.basis='从零开始'
  wizard.navigate(3)
  wizard.saveDraft('添加资料')
  assert.equal(ws.router.page,'添加资料')
  assert.equal(ws.router.detail,'goal')
  const spaceId=ws.space.id
  const src=analyzeSource('自制讲义.md','md','0'.repeat(64),3,['# 平均值\n总和除以数量'])
  addSource(ws.space,src)
  ws.pop()
  const resumed=enter(GoalEditor)
  assert.equal(resumed.step,3)
  assert.equal(resumed.goal.title,'了解统计')
  assert.equal(resumed.materials[0].id,src.source.id)
  resumed.saveDraft('AI 规划')
  assert.equal(ws.router.page,PLAN_JOB)
  assert.equal(ws.space.id,spaceId)
  assert.equal(ws.space.versions.length,1)
  const job=planningJob(ws.space,'',src.chunks[0].id)
  acceptPlanDraft(ws.space,job,JSON.stringify({clarify:['是否学过？'],topics:[
    {title:'平均值',module:'基础',objective:'能计算',minutes:15,priority:2,target:2,requires:[],evidence:1}
  ]}))
  ws.space.jobs.push(job)
  ws.go('任务详情',job.id,'',true)
  enter(AIJobs).apply(job)
  const review=enter(GoalEditor)
  assert.equal(review.step,3)
  assert.deepEqual(review.advice.clarify,['是否学过？'])
  assert.equal(current(ws.space).topics.length,0)
  review.editPoint(0)
  review.point.minutes=10
  review.savePoint()
  review.navigate(4)
  assert.equal(ws.space.planId,'')
  review.confirmPlan()
  assert.equal(ws.router.page,'计划')
  assert.equal(ws.space.id,spaceId)
  assert.equal(ws.space.plans.length,1)
  assert.equal(current(ws.space).topics[0].minutes,10)
  assert.equal(current(ws.space).topics[0].source,src.chunks[0].id)
  assert.equal(ws.space.state,'学习中')
})

test('规划页进入资料导入或模型设置再返回，保留步骤、全部选段、澄清回复和补充要求',()=>{
  const {ws, enter}=fixture()
  ws.go(PLAN_JOB)
  const planning=enter(AIJobs)
  planning.instructions='请简化介绍'
  planning.citation='referenceA'
  planning.planSources=['referenceB','referenceC']
  planning.replies=['暂无基础']
  planning.planStep=2
  ws.go('添加资料','','goal')
  ws.pop()
  const resumed=enter(AIJobs)
  assert.equal(resumed.planStep,2)
  assert.equal(resumed.citation,'referenceA')
  assert.deepEqual(resumed.planSources,['referenceB','referenceC'])
  assert.deepEqual(resumed.replies,['暂无基础'])
  assert.equal(resumed.instructions,'请简化介绍')
  ws.back()
  assert.equal(resumed.planStep,0)
  assert.equal(ws.router.page,PLAN_JOB)
})

const {SemanticSearch}=await controller('ui/SemanticSearch')
test('规划、出题、互动课堂和导师先查本空间多份教材，资料库从最新版本开始',()=>{
  const {s,ws,enter}=fixture()
  s.sources=[{id:'book'},{id:'new'},{id:'old',archived:true}]
  s.chunks=s.sources.map(f=>({id:'chunk-'+f.id,source:f.id,text:'课程'+f.id,section:''}))
  ws.go('查找依据','','课程')
  const library=enter(SemanticSearch)
  assert.equal(library.source,'new')
  assert.equal(library.total,1)
  for(const origin of ['AI 规划','AI 出题','互动课堂','AI 导师']){
    ws.go('查找依据',origin,'课程')
    const view=enter(SemanticSearch)
    assert.equal(view.source,'')
    assert.equal(view.total,2)
    assert.equal(view.query,'课程')
    assert.equal(view.preview,undefined)
    assert.deepEqual(view.results,[])
    assert.deepEqual(view.docs.map(f=>f.id),['new','book'])
  }
  assert.equal(ws.models.recent.length,0)
})
test('返回保留自行选择的检索范围，旧资料不可用时不恢复过期结果或发送请求',()=>{
  const {s,ws,enter}=fixture()
  s.sources=[{id:'book'},{id:'new'}]
  s.chunks=s.sources.map(f=>({id:'chunk-'+f.id,source:f.id,text:'课程'+f.id,section:''}))
  ws.go('查找依据','AI 规划','课程')
  const first=enter(SemanticSearch)
  first.source='book'
  first.page='结果'
  first.results=[{chunk:s.chunks[0],offset:1,lexical:true,similarity:-1}]
  ws.go('阅读资料')
  ws.back()
  const restored=enter(SemanticSearch)
  assert.equal(restored.page,'结果')
  assert.equal(restored.source,'book')
  assert.equal(restored.results[0].offset,1)
  ws.go('阅读资料')
  s.sources[0].archived=true
  ws.back()
  const after=enter(SemanticSearch)
  assert.equal(after.source,'new')
  assert.equal(after.page,'查找')
  assert.equal(after.failed,true)
  assert.deepEqual(after.results,[])
  assert.equal(after.preview,undefined)
  assert.equal(ws.models.recent.length,0)
})
