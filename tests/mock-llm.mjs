// Development-only fixture, never packaged. Bind exclusively to loopback. Use dummy data and a dummy key.
import { createServer } from 'node:http'
import { readFileSync } from 'node:fs'
import { setTimeout as delay } from 'node:timers/promises'

const port = Number(process.argv[2] || 26881)
const team = process.argv.includes('--team')
let serial = 0
const server = createServer(async (req, res) => {
  let mode = 'ok'
  try { mode = readFileSync(port===26881?'.local/mock-mode':'.local/mock-'+port+'-mode','utf8').trim() } catch {}
  if (req.method === 'GET' && req.url === '/v1/models') {
    let bytes=0
    for await (const chunk of req) bytes+=chunk.length
    console.log(JSON.stringify({kind:'models',mode,authenticated:!!req.headers.authorization,bytes}))
    if (bytes) return res.writeHead(400).end()
    if (mode === 'redirect') return res.writeHead(307, {location:'/never-visit'}).end()
    if (['401','403','404','405','429','500'].includes(mode)) return res.writeHead(+mode).end('omitted')
    if (mode === 'slow') await delay(25000)
    if (res.destroyed) return
    const data = mode==='replacement'?['new-course']:mode==='empty'?[]:
      team?['plan-mock','course-mock','write-mock','review-mock','vector-mock']:
      ['study-mock','lesson-old','study-mock','desk','science','review','algebra','ink','notes','chemistry','local-review']
    const packet=JSON.stringify({object:'list',data:data.map(id=>({id,object:'model'}))})
    res.writeHead(200,{'Content-Type':'application/json'})
    res.write(packet.slice(0,10))
    return res.end(mode==='malformed'?'...':packet.slice(10))
  }
  if (req.method !== 'POST' || !['/v1/chat/completions','/v1/embeddings'].includes(req.url)) {
    console.log('Rejected unexpected destination')
    res.writeHead(404).end()
    return
  }
  let body = ''
  for await (const chunk of req) {
    body += chunk
    if (body.length > 262144) return res.writeHead(413).end()
  }
  let data
  try { data = JSON.parse(body) } catch { return res.writeHead(400).end() }
  if (req.url === '/v1/embeddings') {
    const single = typeof data.input==='string'
    if (mode==='single-only' && !single) return res.writeHead(400).end()
    if (single) data.input=[data.input]
    if (!Array.isArray(data.input) || !data.input.length || data.input.length>8 || Object.keys(data).sort().join()!=='input,model' ||
      data.input.some(t=>typeof t!=='string'||t.length>600)) return res.writeHead(400).end()
    console.log(JSON.stringify({kind:'vectors',mode,single,count:data.input.length,model:data.model,
      characters:data.input.reduce((n,v)=>n+v.length,0)}))
    if (mode==='redirect') return res.writeHead(307,{location:'/never-visit'}).end()
    if (['401','403','429','500'].includes(mode)) return res.writeHead(+mode).end('omitted')
    if (mode==='slow') await delay(25000)
    if (res.destroyed) return
    const rows=data.input.map((t,index)=>{
      // Synthetic concept weights, never used by the app. Reverse the row order on purpose.
      const scores=[/百分|占比|比例|比率|整体|portion|percent|%/i,/分数|小数|化简|约分|换算|转换|fraction|decimal|0\.\d/i,
        /极差|离散|中位|平均|方差|均值|spread|mean/i,/速度|时间|位移|物理|speed/i].map(r=>r.test(t)?1:0)
      const embedding=scores.concat([scores.some(Boolean)?0:1,0.02])
      if(mode==='wide'){
        // Repeat the concept axes with varying weights to exercise real cursor and response sizes.
        for(let j=6;j<1536;j++) embedding.push(Number((embedding[j%6]*(1+(j%17)/19)).toFixed(5)))
      }
      if(mode==='changed-dim')embedding.push(0.1)
      return {index:mode==='duplicate-index'?0:index,embedding:mode==='zero'?embedding.map(()=>0):embedding}
    }).reverse()
    if(mode==='missing')rows.pop()
    return res.writeHead(200,{'content-type':'application/json'}).end(JSON.stringify({model:mode==='changed-model'?'v2':data.model,
      data:rows,usage:{prompt_tokens:17*data.input.length,total_tokens:17*data.input.length}}))
  }
  const content = data.messages?.at(-1)?.content
  let params
  try { params = JSON.parse(content) } catch { params = {} }
  const kind = Array.isArray(params) && String(data.messages?.[0]?.content).includes('短课') ? 'lesson' : params.task || (content === '只回复 OK。' ? 'test' : 'other')
  const id = ++serial
  // No headers or prompt data are logged.
  console.log(JSON.stringify({id,kind,mode,authenticated:!!req.headers.authorization,stream:data.stream,
    papers:params.bank?.papers?.length,stems:params.bank?.questions?.length,batch:params.bank?.batch,
    model:data.model,contentLength:content?.length,excerpts:params.excerpts?.length||Number(!!params.excerpt||Array.isArray(params)&&!!params[2]),
    example:!!params.example||Array.isArray(params)&&!!params[4],lesson:!!params.lesson,reviewItems:params.items?.length,max:data.max_tokens}))
  if (mode === 'redirect') {
    res.writeHead(307, {location:'/never-visit'}).end()
    return
  }
  if (['401','403','429','500'].includes(mode)) return res.writeHead(+mode).end('omitted')
  if (mode === 'slow') await delay(25000)
  if (res.destroyed) return
  let text = 'OK'
  if(kind==='复习建议'){
    if(Object.keys(params).sort().join()!=='actions,reasons,task,topic,totals'||
      !params.actions?.includes('同类变式') || !Number.isInteger(params.totals?.independent))return res.writeHead(400).end()
    text=JSON.stringify({action:mode==='bad-number'?'删除计划':'同类变式',style:'辨析条件',
      reason:'对照两个整体不同的情境，先说出分母代表什么，再独立列式。',
      verify:'不看提示，能解释为什么两个相同的部分可以得到不同的百分比。'})
  }
  else if(kind==='会话摘要'){
    if(!params.turns?.length || params.turns.some(r=>Object.keys(r).sort().join()!=='answer,no,question'))return res.writeHead(400).end()
    text=JSON.stringify({title:'百分数的含义',points:[{text:'复习部分与整体的比例，核实分母的选择。',
      turns:[mode==='bad-number'?9999:params.turns[0].no]}]})
  }
  else if(['规划复核','课程复核','批量复核'].includes(kind)){
    if(!params.items?.length||params.items.some(r=>r.question && !['excerpt,options,stem,type','excerpt,options,stem,supplement,type'].includes(Object.keys(r.question).sort().join())))return res.writeHead(400).end()
    const checks=params.items.map((r,i)=>{
      const c={no:r.no,status:'通过',reason:'题目与考点相符，仍需对照教材。',revision:'',answer:''}
      if(r.question){
        const t=r.question.type
        c.answer=({single:'B',multiple:'AB',judge:'A',fill:'25%',short:'先求部分和整体的比值，再写成百分数。'})[t]
        if(mode==='disagree'&&!i)c.answer=({single:'A',multiple:'AC',judge:'B'})[t]||'另一个答案'
        c.reason='先明确整体，再将部分除以整体，并按题意换算。'
      }else if(r.plan&&!i)Object.assign(c,{status:'建议修订',reason:'补充可以独立验证的完成条件。',
        revision:'能从两个实际情境中找出整体和部分，独立计算占比并说明分母的选择。'})
      else if(r.lesson)Object.assign(c,{status:'建议修订',reason:'把分母不能为零的条件放在计算前。',
        revision:'先确定非零的整体，把部分除以整体，再将比值换成百分数。比较两组数据时要核对整体是否相同。'})
      return c
    })
    if(mode==='missing')checks.pop()
    if(mode==='bad-number'&&checks.length)checks[0].no=999
    text=JSON.stringify({checks})
  }
  else if (kind === 'lesson' && params.length>=5) text=JSON.stringify({title:params[0],goal:params[1],prior:'理解分数的含义',
    intro:'百分数表示一个量占另一个量的百分之几。',formula:'',comparison:'分数与百分数都可以表示一个量占整体的比例。',demo:'步骤',
    example:'一盒 20 支笔，蓝笔有 6 支。蓝笔占百分之几？',hint:'先确定整体，再求部分占整体的比例。',
    steps:'蓝笔有 6 支，整体是 20 支。\n计算 6 ÷ 20，得到 0.3。\n写成百分数，得到 30%。',
    test:'20 支笔中的 10 支占 50%。',answer:'正确',explanation:'10 除以 20 等于 0.5，写成百分数是 50%。',a:1,b:0,x:2})
  else if (kind === 'lesson') text = JSON.stringify({title:'一组数据的平均值',goal:'能计算平均值并解释含义',prior:'加法与除法',
    intro:'三个读数分别为 2、4、6。把总量均分到三个位置，每个位置会分到多少？',formula:'',comparison:'平均值与极差描述数据的不同方面。',
    demo:'流程图',example:'算出这三个读数的平均值。',hint:'先算总和。',steps:'相加得到 12。\n将 12 除以 3 得到 4。',
    test:'这三个读数的平均值是 4。',answer:'正确',explanation:'读数总和为 12，除以读数个数 3。',a:1,b:0,x:2})
  else if (kind === 'plan' && params.bank) {
    const rows = params.bank.questions
    if (!rows.every(q => Object.keys(q).sort().join() === 'image,no,paper,stem,type')) return res.writeHead(400).end()
    const convert = rows.filter(q => /最简分数|小数|0[.]5/.test(q.stem))
    const rest = rows.filter(q => !convert.includes(q))
    const topics = []
    if (rest.length) topics.push({title:'认识百分数',module:'比例',objective:'由图形与数值解释百分数的意义',
      minutes:12,priority:3,target:rest.length,evidence:params.excerpt||params.excerpts?.length?1:0,extraEvidence:params.excerpts?.length>1?[2]:[],
      requires:[],questionNos:rest.map(q=>q.no)})
    if (convert.length) topics.push({title:'分数与小数互化',module:'比例',objective:'用最简分数和小数表示同一比例',
      minutes:10,priority:2,target:convert.length,evidence:params.excerpts?.length>1?2:params.excerpt||params.excerpts?.length?1:0,requires:rest.length?['认识百分数']:[],questionNos:convert.map(q=>q.no)})
    if (mode === 'missing') topics[0].questionNos.pop()
    if (mode === 'bad-number') topics[0].questionNos.push(99999)
    text = JSON.stringify({clarify:mode==='clarify'?['需要用图形解释百分数吗？']:[],
      stages:['认识百分数，能读懂图中的比例。','练习分数和小数互化，能独立说明转换步骤。'],topics})
  }
  else if (kind === 'plan') text = JSON.stringify({clarify:mode==='clarify'?['是否需要掌握加权平均值？']:[],
    stages:['先计算平均数，再比较不同样本的极差。'],topics:[
    {title:'数据处理',module:'统计基础',objective:'计算样本的算术平均值',minutes:18,priority:3,target:mode==='walk'?2:3,evidence:params.excerpt||params.excerpts?.length?1:0,requires:[]},
    {title:'极差与分布',module:'统计基础',objective:'利用极差解释测量的离散程度',minutes:12,priority:2,target:mode==='walk'?1:4,evidence:params.excerpts?.length>1?2:params.excerpt?1:0,requires:['数据处理']}
  ]})
  else if (kind === 'questions') {
    const questions = Array.from({length:params.count},(_,i)=>{
      const n = id * 10 + i + 1 + (params.batch||0)*100 + (params.topic==='数据处理'?1000:0)
      const type = params.types[i%params.types.length]
      const q = { type,stem:'数据 '+n+'、'+(n+2)+'、'+(n+4)+' 的极差是多少？',
        options:['2','4','6','8'],answer:['B'],analysis:'最大值减去最小值，差为 4。',reference:'' }
      if (type === 'multiple') Object.assign(q,{stem:'对数据 '+n+'、'+(n+2)+'、'+(n+4)+'，下列判断正确的有？',
        options:['极差为 4','平均值为 '+(n+2),'极差为 6','中位数为 0'],answer:['A','B'],analysis:'极差为 4，平均值等于中间数。'})
      if (type === 'judge') Object.assign(q,{stem:'数据 '+n+'、'+(n+2)+'、'+(n+4)+' 的极差是 4。',options:['正确','错误'],answer:['A']})
      if (type === 'fill') Object.assign(q,{stem:'数据 '+n+'、'+(n+2)+'、'+(n+4)+' 的极差是 ____ 。',options:[],answer:[],reference:'4'})
      if (type === 'short') Object.assign(q,{stem:q.stem+'请说明理由。',options:[],answer:[],reference:'4。用最大值减去最小值。'})
      if (params.topic==='数据处理') {
        const mean=n+2, sample=[n,mean,n+4].join('、')
        const base={type,stem:'求 '+sample+' 的算术平均值。',options:[String(n),String(mean),String(n+4),'0'],
          answer:['B'],analysis:'三个数相加除以 3 得到 '+mean+'。',reference:''}
        if(type==='multiple') Object.assign(base,{stem:'对 '+sample+'，下列判断正确的有？',
          options:['算术平均值为 '+mean,'中位数为 '+mean,'算术平均值为 '+n,'平均值为 0'],answer:['A','B']})
        if(type==='judge') Object.assign(base,{stem:sample+' 的平均数是 '+mean+'。',options:['正确','错误'],answer:['A']})
        if(type==='fill'||type==='short') Object.assign(base,{options:[],answer:[],reference:String(mean),
          stem:sample+' 的平均数是'+(type==='fill'?' ____ 。':'多少？写出计算过程。')})
        Object.assign(q,base)
      }
      if (params.example || params.lesson) {
        const base=n*4
        const part='共有 '+base+' 本图书，科普读物有 '+n+' 本。'
        Object.assign(q,{stem:part+'科普读物占比是多少？',options:['20%','25%','30%','40%'],answer:['B'],analysis:n+' ÷ '+base+' = 0.25，即 25%。'})
        if(type==='multiple')Object.assign(q,{stem:part+'以下哪些能表示科普读物占比？',options:['25%','1/4','4%','1/3'],answer:['A','B']})
        if(type==='judge')Object.assign(q,{stem:part+'科普读物占四分之一。',options:['正确','错误'],answer:['A']})
        if(type==='fill'||type==='short')Object.assign(q,{options:[],answer:[],reference:'25%',
          stem:part+(type==='fill'?'科普读物占比为 ____ 。':'请说明如何计算科普读物的占比。')})
      }
      if (mode === 'partial' && i === 0) q.analysis = ''
      return q
    })
    text = JSON.stringify({questions})
  } else if (team && kind==='tutor') {
    text='所给片段强调先确定整体。比如把一组 20 支笔看作整体，10 支蓝笔所占的比例是 10 ÷ 20，也就是 **50%**。'
  } else if (kind !== 'test') text = '先找出最大值和最小值。两者的差称为**极差**。\n\n例如 $12-8=4$。当两端都平移相同的距离，差保持不变。'
  if (mode === 'malformed') text = '{broken'
  const usage = {prompt_tokens:38,completion_tokens:14}
  const model = team?data.model:'fixture-chat-v1'
  if (!data.stream) {
    res.writeHead(200, {'content-type':'application/json'})
    res.end(JSON.stringify({model,choices:[{message:{content:text},finish_reason:'stop'}],usage}))
    return
  }
  res.writeHead(200, {'content-type':'text/event-stream; charset=utf-8','cache-control':'no-store'})
  for (const part of text.match(/[\s\S]{1,8}/gu) || []) {
    const evt = Buffer.from('data: '+ JSON.stringify({model,choices:[{delta:{content:part}}]})+'\r\n\r\n')
    const split = Math.max(1,evt.findIndex(v=>v>127)+1)
    res.write(evt.subarray(0,split))
    await delay(40)
    res.write(evt.subarray(split))
    if (mode === 'cut') return res.end()
    await delay(100)
    if (res.destroyed) return
  }
  res.write('data: '+JSON.stringify({choices:[{delta:{},finish_reason:'stop'}],usage})+'\n\n')
  res.end('data: [DONE]\n\n')
})
server.listen(port, '127.0.0.1', () => console.log('Local test fixture ready',port))
if (process.argv.includes('--stdin')) {
  process.stdin.once('data', () => {
    process.stdin.pause()
    server.closeAllConnections()
    server.close()
  })
}
