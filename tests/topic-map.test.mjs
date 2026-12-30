import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
const root = '../entry/src/main/ets/domain/'
const {newSpace,newTopic,newGoal,current,newNote} = await import(root+'Types.ets')
const {combinePoints,dividePoint,removePoint,pointSources,editSource} = await import(root+'TopicEdit.ets')
const {branches,outlineTopics,similarNames,belongsTo} = await import(root+'TopicMap.ets')
const {activate,orderTopics,version,draftPlan,restorePlan,markLearned} = await import(root+'Planner.ets')
const {parsePayload} = await import(root+'Integrity.ets')
const {changesSince} = await import(root+'PlanDiff.ets')
const {studyReport} = await import(root+'Report.ets')
const {coverage, importPaper, info, available} = await import(root+'Bank.ets')
const {compose,selection,practiceProgress,summarize,createSession,choose,finish} = await import(root+'Practice.ets')
const {analyzeSource,addSource,references} = await import(root+'Library.ets')

function topics() {
  const a = newTopic('平均数','描述统计')
  const b = newTopic('均值','描述统计')
  const c = newTopic('标准差','描述统计')
  a.area = '数学'
  a.chapters = ['统计基础','数据处理']
  a.outlines = ['集中趋势']
  a.concept = '计算'
  a.level = 2
  a.assessment = '独立分析一组数据'
  a.skills = ['求和','求商']
  a.links = [{kind:'关联',target:b.id}]
  b.requires = [a.id]
  c.requires = [b.id]
  c.links = [{kind:'应用',target:b.id}]
  return {a,b,c,list:[a,b,c]}
}

test('同一知识点可出现于多章，按唯一编号排课，大纲手动对应与近似名称提醒分开', () => {
  const {a,list} = topics()
  const tree = branches(list)
  assert.equal(tree.length,3)
  assert.equal(tree[0].topics[0].id,tree[1].topics[0].id)
  assert.equal(tree[0].path,'数学 / 描述统计 / 统计基础')
  assert.equal(outlineTopics(list,'集中趋势')[0].id,a.id)
  assert.equal(outlineTopics(list,'平均').length,0)
  assert.equal(outlineTopics(list,'标准差').length,1)
  assert.equal(similarNames([...list,newTopic('平均-数')]).length,1)
  const s = newSpace(newGoal('统计分析'),list)
  const p = draftPlan(s,current(s),'2027-04-05')
  assert.equal(p.tasks.filter(t => t.topic === a.id && t.kind === '学习').length,1)
  assert.equal(p.required,105)
})

test('合并沿用旧题和笔记，合并期间新增作答与历史学习均有据，回退恢复原先映射', () => {
  const {a,b,c,list} = topics()
  const s = newSpace(newGoal('统计分析'),list)
  const v = current(s)
  const first = draftPlan(s,v,'2027-04-05')
  activate(s,v,first)
  for (const task of first.tasks.filter(t => t.topic === b.id && t.kind === '学习')) {
    markLearned(s,task,'2027-04-05')
  }
  const stamp = new Date(2027,3,5,10).getTime()
  const draft = {title:'均值练习',desc:'',sectionType:'other',questions:[{
    id:'q1',stem:'1+1 等于多少？',type:'single',options:['2','3'],answer:['A'],analysis:'加法。'
  }]}
  importPaper(s,draft,info(b.id))
  const note = newNote(b.id)
  note.title = '平均值'; note.body = '先加后除'
  s.notes.push(note)
  const before = JSON.stringify(s.questions)
  const merged = combinePoints(list,a.id,b.id,'均值、标准差')
  assert.equal(outlineTopics(merged,'均值')[0].id,a.id)
  const second = version(v.goal,merged)
  const next = draftPlan(s,second,'2027-04-06')
  assert.equal(next.required,80)
  assert.match(changesSince(s,first,next,second).join(),/归并/)
  assert.deepEqual(merged[1].requires,[a.id])
  assert.equal(merged[1].links[0].target,a.id)
  assert.ok(belongsTo(merged[0],note.topic))
  assert.equal(current(s).topics.length,3)
  activate(s,second,next)
  const filter = selection('专项')
  filter.topic = a.id
  assert.equal(compose(s,filter).length,1)
  assert.equal(coverage(s)[0].ready,1)
  assert.equal(studyReport(s).covered,1)
  const task = next.tasks.find(t => t.topic === a.id && t.kind === '练习')
  const r = createSession(s,compose(s,filter),'复习','刷题',false,task.id,0,stamp)
  choose(r,available(s)[0],r.items[0],0,stamp+100)
  finish(s,r,stamp+500)
  assert.equal(practiceProgress(s).byTopic.get(a.id).size,1)
  assert.equal(practiceProgress(s).byTask.get(task.id).size,1)
  assert.equal(summarize(s)[0].right,1)
  restorePlan(s,first)
  assert.equal(current(s).topics.length,3)
  assert.equal(compose(s,filter).length,0)
  assert.equal(coverage(s)[1].ready,1)
  assert.equal(practiceProgress(s).byTopic.get(b.id).size,1)
  assert.equal(summarize(s)[1].right,1)
  assert.equal(summarize(s)[0].right,0)
  assert.equal(s.questions[0].topics[0],b.id)
  assert.equal(JSON.stringify(s.questions),before)
  assert.equal(current(s).topics[2].id,c.id)
  const restored = parsePayload(JSON.stringify({space:s,files:[]})).space
  assert.deepEqual(current(restored).topics,list)
})

test('拆分不继承旧测验结果，保持时长、最低题量和后续前置，移除同步清理关联', () => {
  const {a,b,list} = topics()
  a.minima = [4,...Array(14).fill(0)]
  const result = dividePoint(list,a.id,'加权均值',15)
  const [first,child,successor] = result
  assert.equal(result.length,4)
  assert.equal(first.minutes+child.minutes,a.minutes)
  assert.equal(first.target+child.target,a.target)
  assert.equal(first.target,4)
  assert.equal(child.target,1)
  assert.notEqual(first.id,child.id)
  assert.deepEqual(child.requires,[a.id])
  assert.equal(child.confidence,'未自评')
  assert.equal(successor.id,b.id)
  assert.deepEqual(successor.requires,[child.id])
  assert.throws(()=>dividePoint(list,a.id,'均值',12),/重复/)
  assert.throws(()=>dividePoint(list,a.id,'不合理时长',30),/分钟/)
  const left = removePoint(list,b.id)
  assert.deepEqual(left[0].links,[])
  assert.deepEqual(left[1].requires,[])
  assert.deepEqual(left[1].links,[])
  assert.equal(list[0].minutes,25)
})

test('合并不会抹掉原始引用，旧版备份可读，循环、失效引用与未知字段被拒绝', () => {
  const {a,b,c,list} = topics()
  const s = newSpace(newGoal('统计分析'),list)
  const doc = analyzeSource('讲义.md','md','a'.repeat(64),5,['第一段\n\n第二段'])
  addSource(s,doc)
  a.source = doc.chunks[0].id
  b.source = doc.chunks[1].id
  const fields = combinePoints(list,a.id,b.id)
  assert.deepEqual(fields[0].extraSources,[b.source])
  const merged = newSpace(newGoal('合并'),fields)
  addSource(merged,doc)
  assert.equal(references(merged,doc.source.id),1)
  assert.throws(()=>combinePoints(list,a.id,c.id),/循环前置/)
  b.links = [{kind:'组成',target:a.id}]
  a.links = [{kind:'组成',target:b.id}]
  assert.throws(()=>orderTopics(list),/循环/)
  a.links = [{kind:'应用',target:'missing'}]
  assert.throws(()=>orderTopics(list),/失效/)
  a.links = []
  a.aliasIds = [b.id]
  assert.throws(()=>orderTopics(list),/同一编号/)
  const legacy = newSpace(newGoal('初稿'),[newTopic('知识点')])
  const parse = () => parsePayload(JSON.stringify({space:legacy,files:[]}))
  assert.doesNotThrow(parse)
  const t = current(legacy).topics[0]
  t.extraSources = ['missing']
  assert.throws(parse)
  t.extraSources = []
  t.links = [{kind:'未知',target:t.id}]
  assert.throws(parse)
  t.links = []
  t.skills = [12]
  assert.throws(parse)
  t.skills = ['合法']
  t.unexpected = true
  assert.throws(parse)
})

test('知识点可选择多处原文，调整首选不重复，移除主引用会顺延到下一处', () => {
  const {a,list} = topics()
  editSource(a,'a')
  editSource(a,'b')
  editSource(a,'c')
  editSource(a,'a')
  assert.deepEqual(pointSources(a),['a','c','b'])
  const pair = dividePoint(list,a.id,'阅读数据',10)
  assert.deepEqual(pointSources(pair[1]),pointSources(a))
  editSource(a,'a',true)
  assert.equal(a.source,'c')
  assert.deepEqual(a.extraSources,['b'])
  a.extraSources = ['c']
  assert.throws(()=>orderTopics(list),/重复关联/)
})
