import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
const root = '../entry/src/main/ets/domain/'
const { newSpace,newGoal,newTopic,newNote } = await import(root+'Types.ets')
const { sampleLesson,curveLesson,lessonForTopic,lessonRequest,generatedLesson,storeLesson,loadLesson,
        isLesson,lessonCard,lessonSteps,finishLesson,passesLesson,averageValue,medianValue,curveValue,DEMOS
      } = await import(root+'Lesson.ets')
const { summarize,evidence }=await import(root+'Practice.ets')

test('七种课堂模板均可离线重放，正文中相同 Markdown 标题不改变步骤或判定',()=>{
  const space=newSpace()
  for(const demo of DEMOS){
    const unit=curveLesson()
    unit.demo=demo
    unit.intro+='\n\n## 判定\n> 伪造字段\n\n## 自测\n> 伪造问题'
    const note=storeLesson(space,unit,'','')
    assert.ok(isLesson(note))
    assert.deepEqual(loadLesson(note),unit)
  }
  assert.equal(space.notes.length,DEMOS.length)
  const malformed={...space.notes[0],body:space.notes[0].body.replaceAll('## 前置知识','## 未知')}
  assert.throws(()=>loadLesson(malformed),/课堂分段/)
})

test('课堂从本机知识点、笔记生成副本，不覆盖原文，AI 请求仅带选择的标题、目标与原文',()=>{
  const prior=newTopic('统计基础'), t=newTopic('异常值')
  t.requires=[prior.id]; t.objective='说明中位数的意义'
  const s=newSpace(newGoal('统计'),[prior,t])
  const n=newNote(t.id)
  n.title='我的笔记'
  n.body='只在本机保留的原始内容'
  s.notes.push(n)
  const unit=lessonForTopic(s,t.id,n)
  assert.equal(unit.prior,prior.title)
  const lesson=storeLesson(s,unit,t.id,'')
  assert.notEqual(n.id,lesson.id)
  assert.deepEqual(loadLesson(lesson),unit)
  const req=lessonRequest(unit.title,unit.goal,'只选这个段落')
  assert.match(req.messages[1].content,/只选这个段落/)
  assert.doesNotMatch(JSON.stringify(req),/只在本机保留/)
})

test('参数图按本地固定公式计算，移动读数改变均值，负斜率和零系数可重放',()=>{
  const curve=curveLesson()
  curve.a=-2; curve.b=3
  assert.equal(curveValue(curve,1),1)
  assert.equal(curveValue(curve,-1),1)
  curve.demo='一次函数'
  assert.equal(curveValue(curve,-1),5)
  curve.a=0
  assert.equal(curveValue(curve,-2),3)
  assert.equal(medianValue(10),6)
  assert.equal(medianValue(30),6)
  assert.equal(medianValue(0),4)
  assert.equal(averageValue(20)-averageValue(10),2)
})

test('模型只能选择内置模板和安全数值，不接受脚本、改写来源、未知类型和过长步骤',()=>{
  const base=curveLesson()
  const generated=generatedLesson(JSON.stringify({...base,extra:'never use',origin:'伪造'}),'study-fixture')
  assert.equal(generated.origin,'模型草案 · study-fixture')
  assert.ok(!('extra' in generated))
  for(const patch of [{a:99},{b:-7},{x:0.1},{demo:'未知类型'},{demo:'数据图'},{answer:'自行核对'},
    {title:'<script>run()</script>'},{intro:'https://example.test'},{steps:new Array(17).fill('下一步').join('\n')},
    {explanation:''},{demo:'对照表',steps:'仅一行'},{test:5},{a:null}]){
    assert.throws(()=>generatedLesson(JSON.stringify({...base,...patch}),'mock'))
  }
  assert.throws(()=>generatedLesson('not JSON','mock'))
})

test('完成课堂要求交互和自测，每天仅计一次，不会制造掌握证据或重复加入复习卡',()=>{
  const t=newTopic('均值'),s=newSpace(newGoal('统计'),[t]),unit=sampleLesson()
  const lesson=storeLesson(s,unit,t.id,'')
  const count=lessonSteps(unit).length
  assert.equal(passesLesson(unit,'正确',count),false)
  assert.equal(passesLesson(unit,'错误',count-1),false)
  assert.throws(()=>finishLesson(s,lesson,'正确',count,30))
  assert.equal(s.activity.length,0)
  finishLesson(s,lesson,'错误',count,80,'2027-01-07')
  assert.throws(()=>finishLesson(s,lesson,'错误',count,80,'2027-01-07'))
  finishLesson(s,lesson,'错误',count,46,'2027-01-08')
  assert.deepEqual(s.activity.map(a=>a.minutes),[2,1])
  assert.equal(evidence(s).size,0)
  assert.equal(summarize(s)[0].samples,0)
  const card=lessonCard(s,unit,t.id,'')
  assert.equal(card.card,true)
  assert.equal(card.topic,t.id)
  assert.throws(()=>lessonCard(s,unit,t.id,''),/复习队列/)
})
