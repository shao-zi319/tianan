// Development-only fixture, never packaged. Bind exclusively to loopback. Use dummy data and a dummy key.
import { createServer } from 'node:http'
import { readFileSync } from 'node:fs'
import { setTimeout as delay } from 'node:timers/promises'

const port = Number(process.argv[2] || 26881)
let serial = 0
const server = createServer(async (req, res) => {
  if (req.method !== 'POST' || req.url !== '/v1/chat/completions') {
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
  let mode = 'ok'
  try { mode = readFileSync('.local/mock-mode','utf8').trim() } catch {}
  const content = data.messages?.at(-1)?.content
  let params
  try { params = JSON.parse(content) } catch { params = {} }
  const kind = params.task || (content === '只回复 OK。' ? 'test' : 'other')
  const id = ++serial
  // No headers or prompt data are logged.
  console.log(JSON.stringify({id,kind,mode,authenticated:!!req.headers.authorization,stream:data.stream,
    contentLength:content?.length,fields:Object.keys(params),max:data.max_tokens}))
  if (mode === 'redirect') {
    res.writeHead(307, {location:'/never-visit'}).end()
    return
  }
  if (['401','403','429','500'].includes(mode)) return res.writeHead(+mode).end('omitted')
  if (mode === 'slow') await delay(25000)
  if (res.destroyed) return
  let text = 'OK'
  if (kind === 'plan') text = JSON.stringify({ topics: [
    {title:'数据处理',module:'统计基础',objective:'计算样本的算术平均值',minutes:18,priority:3,target:3,requires:[]},
    {title:'极差与分布',module:'统计基础',objective:'利用极差解释测量的离散程度',minutes:12,priority:2,target:4,requires:['数据处理']}
  ]})
  else if (kind === 'questions') {
    const questions = Array.from({length:params.count},(_,i)=>{
      const n = id * 10 + i + 1
      const type = params.types[i%params.types.length]
      const q = { type,stem:'数据 '+n+'、'+(n+2)+'、'+(n+4)+' 的极差是多少？',
        options:['2','4','6','8'],answer:['B'],analysis:'最大值减去最小值，差为 4。',reference:'' }
      if (type === 'multiple') Object.assign(q,{stem:'对数据 '+n+'、'+(n+2)+'、'+(n+4)+'，下列判断正确的有？',
        options:['极差为 4','平均值为 '+(n+2),'极差为 6','中位数为 0'],answer:['A','B'],analysis:'极差为 4，平均值等于中间数。'})
      if (type === 'judge') Object.assign(q,{stem:'数据 '+n+'、'+(n+2)+'、'+(n+4)+' 的极差是 4。',options:['正确','错误'],answer:['A']})
      if (type === 'fill') Object.assign(q,{stem:'数据 '+n+'、'+(n+2)+'、'+(n+4)+' 的极差是 ____ 。',options:[],answer:[],reference:'4'})
      if (type === 'short') Object.assign(q,{stem:q.stem+'请说明理由。',options:[],answer:[],reference:'4。用最大值减去最小值。'})
      if (mode === 'partial' && i === 0) q.analysis = ''
      return q
    })
    text = JSON.stringify({questions})
  } else if (kind !== 'test') text = '先找出最大值和最小值。两者的差称为**极差**。\n\n例如 $12-8=4$。当两端都平移相同的距离，差保持不变。'
  if (mode === 'malformed') text = '{broken'
  const usage = {prompt_tokens:38,completion_tokens:14}
  const model = 'fixture-chat-v1'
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
