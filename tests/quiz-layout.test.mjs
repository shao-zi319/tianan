import './ark-loader.mjs'
import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const root = '../entry/src/main/ets/domain/'
const { current } = await import(root + 'Types.ets')
const { available, decodePaper, importPaper, info } = await import(root + 'Bank.ets')
const { practiceSpace } = await import(root + 'LocalCatalog.ets')
const { draftPlan, activate } = await import(root + 'Planner.ets')
const { dateKey } = await import(root + 'Common.ets')
const { taskMatches } = await import(root + 'PlanCredit.ets')
const { createSession, finish, markChecked, choose, score } = await import(root + 'Practice.ets')
const { reviewStart, taskResult, checkBeforeMoving, submissionNote } = await import(root + 'QuizInteraction.ets')
const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8')

function fixture() {
  const s = practiceSpace('均值与极差', '定量分析')
  const topic = current(s).topics[0]
  importPaper(s,decodePaper(sample),info(topic.id,'本地导入'),'定量分析')
  const rows = available(s)
  return {s,topic,rows}
}

test('手机和平板提交、下一题均只核对已填完、可机判的即时填空题', () => {
  const {s, rows} = fixture()
  const q = rows[3]
  const r = createSession(s,rows,'即时','刷题',true)
  const item = r.items[3]
  const check = () => checkBeforeMoving(r,'刷题',q,item)
  assert.equal(check(),false)
  item.blanks = ['7',' ']
  assert.equal(check(),false)
  item.blanks[1] = '12'
  assert.equal(check(),true)
  assert.equal(checkBeforeMoving(r,'背题',q,item),false)
  assert.equal(checkBeforeMoving({...r, instant:false},'刷题',q,item),false)
  assert.equal(checkBeforeMoving(r,'刷题',{...q,answerSource:'student_reference'},item),false)
  assert.equal(checkBeforeMoving(r,'刷题',rows[4],item),false)
  markChecked(q,item)
  assert.equal(check(),false)
  assert.equal(item.verdict,'right')
  assert.equal(checkBeforeMoving({...r,finished:1},'刷题',q,{...item,checked:false}),false)
})

test('平板交卷定位首道错题或待自评题，全部正确则从第一题开始，不改变记录', () => {
  const {s, rows} = fixture()
  const r = createSession(s,rows,'复盘','刷题',true)
  choose(r,rows[0],r.items[0],1)
  choose(r,rows[1],r.items[1],0)
  choose(r,rows[1],r.items[1],2)
  r.items[4].text='简答待自评'
  finish(s,r)
  const original = structuredClone(r)
  assert.equal(reviewStart(r.items),2)
  assert.equal(reviewStart([r.items[1],r.items[4],r.items[2]]),1)
  assert.equal(reviewStart([r.items[0],r.items[1]]),0)
  assert.equal(reviewStart([{verdict:'right'},{verdict:'partial'}]),1)
  assert.deepEqual(r,original)
})

test('交卷确认仅提示实际存在的题型，区分自评填空和逐空核对', () => {
  const {rows} = fixture()
  assert.match(submissionNote(rows),/客观题.*逐空.*自评.*本机/)
  assert.doesNotMatch(submissionNote([rows[4]]),/客观|填空/)
  assert.doesNotMatch(submissionNote([rows[0]]),/自评|逐空/)
  const note = submissionNote([{...rows[3],answerSource:'student_reference'}])
  assert.match(note,/自评/)
  assert.doesNotMatch(note,/逐空/)
})

test('同一计划分两次练习，汇总区分已记录、完成、空卷和待关联，旧计划不冒认本次完成', () => {
  const {s,topic,rows} = fixture()
  const now = new Date(2026,11,28,12).getTime()
  topic.target=2
  topic.minutes=5
  const plan=draftPlan(s,current(s),dateKey(now))
  plan.created=now
  activate(s,current(s),plan)
  const task=plan.tasks.find(t=>t.kind==='练习')
  const submit = (i, assigned=true, write=true) => {
    const r=createSession(s,[rows[i]],'计划练习','刷题',false,assigned?task.id:'',0,now+i+3)
    if (write) r.items[0].picked=[0]
    finish(s,r,now+i+5)
    return r
  }
  const own=submit(0,false)
  assert.equal(taskResult(s,own),'')
  assert.equal(taskMatches(s,own,dateKey(now)).length,1)
  const blank=submit(0,true,false)
  assert.equal(taskResult(s,blank),'本次未计入计划')
  const first=submit(0)
  const second=submit(1)
  const before = score(second)
  assert.equal(taskResult(s,first),'练习进度已记录')
  assert.equal(taskResult(s,second),'计划任务已完成')
  assert.equal(taskResult(s,own),'')
  assert.deepEqual(score(second),before)
  s.planId=''
  assert.equal(taskResult(s,second),'')
})

// Use the QuizView controller itself. Only ArkUI's native controls and persistence
// are stubbed, so the route, timers and answer transitions are the production code.
async function loadController() {
  const file = new URL('../entry/src/main/ets/ui/QuizView.ets', import.meta.url)
  const source = readFileSync(file, 'utf8')
  const controller = source.slice(0,source.indexOf('@Builder'))
    .replace('export struct QuizView','export class QuizView')
    .replace(/^import [^;]+? from '([^']+)';/gm,(line,path)=>{
      if (path === '../model/InkPad') return 'class InkPad {}'
      if (!/^\.\.\/(domain|model)\//.test(path)) return ''
      return line.replace(path,new URL(path+'.ets',file).href)
    }).replace(/@(Component|ObjectLink|Prop|State)\b/g,'').replace(/@Watch\('[a-zA-Z]+'\)/g,'')
  const native = 'class SwiperController {}\nconst curves={cubicBezierCurve(){}}\n'
  const code = stripTypeScriptTypes(native + controller + '\n}')+'\n//# sourceURL='+file.href
  return (await import('data:text/javascript;base64,'+Buffer.from(code).toString('base64'))).QuizView
}

const Controller = await loadController()
function paper(wide) {
  const {s,rows} = fixture()
  const r = createSession(s,rows,'模拟界面','刷题',true)
  const ws = {
    space:s, router:{page:'答题',id:r.id,detail:''}, hasPlan:()=>false, prefs:{motion:false,instant:true},
    checkpoint:()=>true, commit:change=>{change(s);return true}, remember:d=>{ws.detail=d},
    go:(page,id,detail,replace)=>{ws.router={page,id,detail,replace}},
    pop:()=>{ws.didPop=true}
  }
  const enter = () => {
    const view=Object.assign(new Controller(),{ws,wide})
    view.getUIContext=()=>({getFocusController:()=>({clearFocus(){}})})
    view.aboutToAppear()
    return view
  }
  return {r,ws,enter}
}

test('手机交卷直达汇总，平板直达首道非全对题，从笔记返回保留题号与汇总出口', () => {
  for (const wide of [false,true]) {
    const {r,ws,enter}=paper(wide)
    const quiz=enter()
    quiz.select(0,1)
    quiz.submit()
    assert.equal(ws.router.page,wide?'复盘':'学习复盘')
    assert.equal(ws.router.replace,true)
    if (!wide) continue
    const review=enter()
    assert.equal(review.cursor,1)
    review.onPage(3)
    ws.router.detail=ws.detail
    const restored=enter()
    assert.equal(restored.cursor,3)
    restored.exit('')
    assert.deepEqual(ws.router,{page:'学习复盘',id:r.id,detail:'',replace:true})
    // When the summary itself opened the question, pop instead of stacking another summary.
    ws.router={page:'复盘',id:r.id,detail:'0'}
    const fromReport=enter()
    fromReport.exit('')
    assert.equal(ws.didPop,true)
  }
})

test('平板侧栏转设置前保存进度，保存失败不离开，手写编辑未完成不翻题', () => {
  const {ws,enter}=paper(true)
  const view=enter()
  view.writing=true
  view.move=()=>assert.fail('还在手写时不能翻题')
  view.turnFromInk(true)
  view.writing=false
  ws.checkpoint=()=>false
  ws.quizNavigate('设置')
  assert.equal(view.showConfirm,false)
  assert.equal(ws.router.page,'答题')
  ws.checkpoint=()=>true
  ws.quizNavigate('设置')
  assert.equal(view.showConfirm,true)
  view.leave()
  assert.equal(ws.router.page,'设置')
  assert.equal(ws.router.replace,true)
})

test('窗口切换只收起悬浮控件，不移动题号、丢笔迹或关闭交卷确认', () => {
  const {r,enter}=paper(false)
  const view=enter()
  view.onPage(4)
  r.items[4].ink='saved ink'
  view.showCard=view.modeOpen=view.scrubOpen=view.showConfirm=true
  view.closeFloatingControls()
  assert.equal(view.showCard || view.modeOpen || view.scrubOpen,false)
  assert.equal(view.showConfirm,true)
  assert.equal(view.cursor,4)
  assert.equal(view.answers[4].ink,'saved ink')
})
