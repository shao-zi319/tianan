// A minimal, test-only ArkData surface over real in-memory SQLite. The schema and SQL are from StudyRepository.
import { DatabaseSync } from 'node:sqlite'
import assert from 'node:assert/strict'

export class TestStore {
  db = new DatabaseSync(':memory:')
  readers = 0
  writes = []
  get version() { return this.db.prepare('PRAGMA user_version').get().user_version }
  set version(n) {
    assert.ok(Number.isSafeInteger(n))
    this.db.exec('PRAGMA user_version = '+n)
  }
  beginTransaction(){ this.db.exec('BEGIN IMMEDIATE') }
  rollBack(){ this.db.exec('ROLLBACK') }
  commit(){ this.db.exec('COMMIT') }
  executeSync(sql,params=[]){
    this.writes.push({sql,bucket:params[1]})
    this.db.prepare(sql).run(...params)
  }
  querySqlSync(sql,params=[]){
    const stmt=this.db.prepare(sql)
    stmt.setReturnArrays(true)
    const rows=stmt.all(...params)
    let pos=-1
    this.readers++
    return {
      goToFirstRow:()=>{pos=0;return rows.length>0},
      goToNextRow:()=>++pos<rows.length,
      getString:n=>{assert.equal(typeof rows[pos][n],'string');return rows[pos][n]},
      getLong:n=>{assert.equal(typeof rows[pos][n],'number');return rows[pos][n]},
      close:()=>{this.readers--}
    }
  }
  close(){ assert.equal(this.readers,0); this.db.close() }
}

export const relationalStore={
  SecurityLevel:{S2:2},
  getRdbStore: async(ctx,opts)=>{
    assert.equal(opts.securityLevel,2)
    assert.equal(opts.name,'study.db')
    return ctx.store
  }
}
export const common={}
