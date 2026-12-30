import './ark-loader.mjs'
import {registerHooks} from 'node:module'
import assert from 'node:assert/strict'
import test from 'node:test'
import {TestStore} from './sqlite-driver.mjs'
import {fixture} from './archive-fixture.mjs'

registerHooks({resolve(specifier,ctx,next){
  if(['@kit.ArkData','@kit.AbilityKit'].includes(specifier)){
    return {shortCircuit:true,url:new URL('./sqlite-driver.mjs',import.meta.url).href}
  }
  return next(specifier,ctx)
}})
const {StudyRepository}=await import('../entry/src/main/ets/services/StudyRepository.ets')
const {preferences,SCHEMA}=await import('../entry/src/main/ets/domain/Types.ets')
const {createSession,choose,toggleFavorite,finish}=await import('../entry/src/main/ets/domain/Practice.ets')
const {available}=await import('../entry/src/main/ets/domain/Bank.ets')

async function database(t) {
  const store=new TestStore()
  t.after(()=>store.close())
  const repo=new StudyRepository()
  await repo.open({store})
  assert.equal(store.version,SCHEMA)
  return {repo,store}
}

test('SQLite 实际建表、分段、续答和收藏仅写变化的行，重启后顺序一致',async t=>{
  const {repo,store}=await database(t)
  const {space:s}=fixture()
  const qs=available(s)
  const r=createSession(s,qs,'复习','刷题',true)
  const prefs={...preferences(),active:s.id}
  repo.save(s,prefs)
  assert.deepEqual(repo.readPrefs(),prefs)
  assert.deepEqual(repo.read(s.id),s)
  store.writes=[]
  choose(r,qs[0],r.items[0],1)
  r.items.at(-1).text='一'.repeat(63999)+'🌊'.repeat(40000)
  toggleFavorite(s,qs[0])
  repo.checkpoint(s,r)
  assert.deepEqual([...new Set(store.writes.map(w=>w.bucket))],['sessions','meta'])
  assert.ok(store.writes.filter(w=>w.bucket==='sessions').length>=4)
  const reopened=new StudyRepository()
  await reopened.open({store})
  assert.deepEqual(reopened.read(s.id),s)
  assert.equal(reopened.list().length,1)
  assert.equal(store.readers,0)
  store.db.exec("DELETE FROM entry WHERE bucket='sessions' AND part=1")
  assert.throws(()=>reopened.read(s.id),/不完整/)
})

test('SQLite 注入磁盘写失败后回滚原题、分数、偏好和空间，能再次提交',async t=>{
  const {repo,store}=await database(t)
  const {space:s}=fixture()
  const prefs={...preferences(),active:s.id}
  repo.save(s,prefs)
  const before=structuredClone(s)
  s.title=s.versions.at(-1).goal.title='变更测试'
  const qs=available(s)
  const exam=createSession(s,qs,'待回滚练习','刷题',false)
  choose(exam,qs[0],exam.items[0],1)
  finish(s,exam)
  s.questions[0].analysis='修改了解析'
  store.db.exec("CREATE TRIGGER no_write BEFORE INSERT ON settings BEGIN SELECT RAISE(ABORT,'test failed disk write'); END")
  assert.throws(()=>repo.save(s,{...prefs,theme:'深色'}),/未保存/)
  assert.deepEqual(repo.read(s.id,false),before)
  assert.equal(repo.list()[0].title,before.title)
  assert.deepEqual(repo.readPrefs(),prefs)
  assert.throws(()=>repo.remove(s.id,preferences()),/未保存/)
  assert.deepEqual(repo.read(s.id,false),before)
  store.db.exec('DROP TRIGGER no_write')
  repo.save(s,prefs)
  assert.deepEqual(repo.read(s.id),s)
  repo.remove(s.id,preferences())
  assert.equal(repo.list().length,0)
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM entry').get().n,0)
})

test('SQLite 同名空间按空间编号隔离，旧页面不能跨空间覆盖，拒绝降级打开',async t=>{
  const {repo,store}=await database(t)
  const {space:a}=fixture()
  const r=createSession(a,available(a),'试卷','刷题',false)
  const b=structuredClone(a)
  b.id='space_distinct'
  repo.save(a)
  repo.save(b)
  assert.throws(()=>repo.checkpoint(a,r),/已切换/)
  assert.throws(()=>repo.save(a),/写入失败/)
  assert.equal(repo.list().length,2)
  repo.remove(a.id,{...preferences(),active:b.id})
  assert.deepEqual(repo.read(b.id),b)
  store.version=SCHEMA+1
  await assert.rejects(new StudyRepository().open({store}),/较新版本/)
  assert.equal(store.version,SCHEMA+1)
})
