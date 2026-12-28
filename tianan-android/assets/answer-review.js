'use strict'
// A task belongs to one answer, never to a page index that another paper can reuse.
const reviewTasks=new Map()
function reviewProfile(){
  if(user?.id)try{return JSON.parse(Native.read(aiKey())||'null')}catch{}
  return null
}
function cancelAnswerReview(a,keep=false){
  const task=reviewTasks.get(a)
  reviewTasks.delete(a)
  task?.cancel?.()
  delete a.reviewError
  if(!keep){delete a.review;delete a.explanation}
}
function cancelAnswerReviews(){
  for(const a of reviewTasks.keys())cancelAnswerReview(a,true)
}
function updateProfile(old,next){
  if(!session)return
  if(old?.model!==next?.model||old?.endpoint!==next?.endpoint)
    session.answers.forEach(a=>cancelAnswerReview(a))
  session.model=next?.model||''
}
function awaitingVerdict(){
  for(const task of reviewTasks.values())if(!task.explain)return true
  return false
}
function reviewLabel(q,a){
  const active=reviewTasks.has(a)
  const label=objective(q)?active?'取消讲解':a.explanation?'重新讲解':'AI 讲解':
    active?'取消审查':a.review?'重新审查':a.reviewError?'重试审查':'AI 审查'
  return (active?'<i class="waitingIcon"></i>':pic('review'))+label
}
function reviewOutcome(a){
  let out=''
  if(reviewTasks.has(a))out+='<small>'+(session.record?'正在处理本题…':'正在处理本题，可继续翻题…')+'</small>'
  else if(a.reviewError)out+='<small class="wrong">'+esc(a.reviewError)+'</small>'+
    (a.review||a.explanation?'<small>已保留上次结果</small>':'')
  if(a.explanation)out+='<div class="card"><b>讲解</b><small>AI 讲解仅供参考，不改判分</small>'+
    '<div id="aiExplanation" class="reviewMath">'+esc(a.explanation)+'</div></div>'
  const r=a.review
  if(r){
    const tone=r.verdict==='正确'?'right':r.verdict==='错误'?'wrong':'partial'
    out+='<div class="card verdict"><div class="heading"><b class="'+tone+'">'+esc(r.verdict)+'</b><small>'+
      (session.record?'复盘审查不修改交卷成绩':'交卷时按审查结果计分，部分正确计 0.5 题')+'</small></div>'+
      markdown(r.reason)+(r.suggestion?'<hr><b>建议</b>'+markdown(r.suggestion):'')+'</div>'
  }
  return out
}
function answerPanel(q,a,i){
  const configure='<button class="reviewSettings" aria-label="AI 审查设置" data-act="'+bind(()=>aiConfig(current))+'">'+
    '<span>'+esc(session.model||'配置接口')+'</span>'+pic('settings')+'</button>'
  return '<div class="answerAI" id="reviewPanel'+i+'">'+row(
    btn(reviewLabel(q,a),()=>review(q,a,i),'reviewNow chosen',!objective(q)&&!answered(a)),configure)+
    '<div class="aiOutcome" aria-live="polite">'+reviewOutcome(a)+'</div></div>'
}
function refreshReview(i){
  const s=session
  if(s?.awaiting)s.awaiting()
  if(!s||writing||current!==quiz&&current!==result)return
  const bank=s.bank,q=bank.questions[i],a=s.answers[i]
  const panel=$('reviewPanel'+i)
  if(panel){
    const button=panel.querySelector('.reviewNow')
    button.disabled=!objective(q)&&!answered(a)
    button.innerHTML=reviewLabel(q,a)
    const output=panel.querySelector('.aiOutcome')
    output.innerHTML=reviewOutcome(a)
    output.querySelectorAll('.reviewMath').forEach(renderReviewMath)
  }
  const number=app.querySelectorAll('.numbers button')[i]
  if(number)number.className=stateAt(i)+(s.index===i?' current':'')
  const part=app.querySelectorAll('#progress i:not(.filled)')[i]
  if(part)part.className=stateAt(i)
  if(current!==quiz||i!==s.index||!a.checked||s.record||s.study)return
  if($('checkAnswer'))$('checkAnswer').hidden=true
  if(pref.instant&&pref.comments!==false&&token&&!s.group&&!personalId(bank.id)&&!$('discussion')&&panel){
    panel.insertAdjacentHTML('afterend','<div id="discussion" class="card"></div>')
    mountDiscussion($('discussion'),{code:s.item?.code||'',id:bank.id,version:bank.version,qid:q.id})
  }
}
async function review(q,a,i=session.index){
  const s=session,explain=objective(q),from=current
  if(reviewTasks.has(a)){cancelAnswerReview(a,true);refreshReview(i);return}
  if(q.stemImages?.length||!explain&&!answered(a))return
  const c=reviewProfile()
  if(!c?.endpoint)return aiConfig(from,()=>review(q,a,i))
  const note=explain?'将本题、选项、你的选择与参考答案和可用解析发送至已配置的模型服务，可能产生费用。讲解不影响分数。':
    '将题干、作答与可用参考答案发送至已配置的模型服务，可能产生费用。'+
    (a.image?'手写答案将以图片发送，请使用支持图片输入的模型。':'')
  if(!await ask(explain?'获取 AI 讲解？':'发送给 AI 审查？',note,explain?'获取讲解':'确认审查'))return
  if(s!==session||s.answers[i]!==a||reviewTasks.has(a))return
  const body=explain?explanationBody(c.model,q,a.p.map(k=>String.fromCharCode(65+k)).join('、')):
    reviewBody(c.model,q,a.text,a.image||'')
  const task={explain}
  const valid=()=>session===s&&reviewTasks.get(a)===task
  reviewTasks.set(a,task)
  delete a.reviewError
  refreshReview(i)
  // Only the consent prompt is modal. A response must not replace a focused input or open canvas.
  request(c.endpoint,c.key,body,true,0,explain,false,task).then(r=>{
    if(!valid())return
    if(c.key?.length>=8&&JSON.stringify(r).includes(c.key))throw new ReviewError('已隐藏包含敏感信息的回复')
    if(explain)a.explanation=[r.reason,r.suggestion].filter(Boolean).join('\n')
    else{
      a.review=r;a.checked=true
      if(!s.record&&!s.study)updateMarks('wrong',[judgment(i,r.verdict==='错误'?'wrong':r.verdict==='正确'?'right':'')].filter(Boolean))
    }
  }).catch(e=>{
    if(valid())a.reviewError=e instanceof ApiError||e instanceof ReviewError?e.message:'请求失败，请重试'
  }).finally(()=>{
    if(!valid())return
    reviewTasks.delete(a)
    refreshReview(i)
  })
}
