import { BankServer, noServer, readServerFile } from '../domain/BankServer';
import { VectorState, VectorBatch, VectorAnswer, VectorSearch, blankIndex, pieceKey, packVector, IndexHealth, VectorInspection } from '../domain/Embeddings';
import { ModelBook, modelBook, embeddingKey } from '../domain/Model';
import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Preferences, preferences, SCHEMA, Session, Space, SpaceHeader, Chunk, Source } from '../domain/Types';
import { RowData, toRows, fromRows, partsOf, metaRow } from '../domain/Rows';
import { UserError, requireThat, operationError } from '../domain/Common';

function keyOf(row: RowData): string { return row.bucket + '/' + row.id; }

export class StudyRepository {
  private connection: relationalStore.RdbStore | null = null;
  private trackedId: string = '';
  private before: Map<string, RowData> = new Map<string, RowData>();

  private db(): relationalStore.RdbStore {
    if (!this.connection) throw new UserError('本地数据库尚未就绪。');
    return this.connection;
  }

  async open(context: common.UIAbilityContext): Promise<void> {
    try {
      const db = await relationalStore.getRdbStore(context, {
        name: 'study.db', securityLevel: relationalStore.SecurityLevel.S2
      });
      this.connection = db;
      if (db.version > SCHEMA) throw new UserError('本机数据来自较新版本，请先更新应用。');
      if (db.version === 0) {
        this.transaction(() => {
          db.executeSync('CREATE TABLE IF NOT EXISTS space (id TEXT PRIMARY KEY, title TEXT NOT NULL, state TEXT NOT NULL, created INTEGER NOT NULL)');
          db.executeSync('CREATE TABLE IF NOT EXISTS entry (space_id TEXT NOT NULL, bucket TEXT NOT NULL, uid TEXT NOT NULL, pos INTEGER NOT NULL, part INTEGER NOT NULL, body TEXT NOT NULL, PRIMARY KEY(space_id,bucket,uid,part))');
          db.executeSync('CREATE INDEX IF NOT EXISTS entry_order ON entry(space_id,bucket,pos,part)');
          db.executeSync('CREATE TABLE IF NOT EXISTS settings (id TEXT PRIMARY KEY, body TEXT NOT NULL)');
        });
        db.version = SCHEMA;
      }
      // Disposable, local-only cache. Old schema-1 installations can create it in place without changing archives.
      db.executeSync('CREATE TABLE IF NOT EXISTS semantic (space_id TEXT NOT NULL, source_id TEXT NOT NULL, chunk_id TEXT NOT NULL, start_at INTEGER NOT NULL, binding TEXT NOT NULL, model TEXT NOT NULL, dimension INTEGER NOT NULL, encoded TEXT NOT NULL, PRIMARY KEY(space_id,source_id,chunk_id,start_at))');
      // SQLite appends rowid to ordinary indexes. Match both pagination scopes so each page
      // resumes at the last row instead of sorting the remaining vectors on every read.
      db.executeSync('CREATE INDEX IF NOT EXISTS semantic_pages ON semantic(space_id)');
      db.executeSync('CREATE INDEX IF NOT EXISTS semantic_file ON semantic(space_id,source_id)');
      db.executeSync('CREATE INDEX IF NOT EXISTS semantic_format ON semantic(space_id,binding,dimension,model)');
    } catch (e) { throw operationError(e as Error, '无法打开本机数据库，请确认设备已解锁且存储空间充足。'); }
  }

  private transaction(action: () => void): void {
    const db = this.db();
    let begun = false;
    try {
      db.beginTransaction();
      begun = true;
      action();
      db.commit();
    } catch (e) {
      if (begun) {
        try { db.rollBack(); } catch (_) {}
      }
      throw operationError(e as Error, '本机写入失败，请检查可用空间后重试。');
    }
  }

  list(): SpaceHeader[] {
    try {
      const result: SpaceHeader[] = [];
      const rows = this.db().querySqlSync('SELECT id,title,state,created FROM space ORDER BY created DESC');
      try {
        while (rows.goToNextRow()) {
          result.push({ id: rows.getString(0), title: rows.getString(1), state: rows.getString(2), created: rows.getLong(3) });
        }
      } finally { rows.close(); }
      return result;
    } catch (e) { throw operationError(e as Error, '无法读取学习空间列表，请重新打开应用。'); }
  }

  private readSetting(id: string): string {
    try {
      const rows = this.db().querySqlSync('SELECT body FROM settings WHERE id=?', [id]);
      try { return rows.goToFirstRow() ? rows.getString(0) : ''; }
      finally { rows.close(); }
    } catch (_) { throw new UserError('读取本机设置失败，请检查本机存储。'); }
  }

  private writeSetting(id: string, value: string): void {
    try {
      this.db().executeSync('INSERT OR REPLACE INTO settings(id,body) VALUES(?,?)', [id, value]);
    } catch (_) { throw new UserError('本机设置未保存，请检查可用空间。'); }
  }

  readBankServer(): BankServer {
    const value = this.readSetting('remote-bank');
    return value ? readServerFile(value, true) : noServer();
  }

  writeBankServer(server: BankServer): void {
    const value = server.origin ? JSON.stringify(readServerFile(JSON.stringify(server), true)) : '';
    this.writeSetting('remote-bank', value);
  }

  readModels(): ModelBook {
    const value = this.readSetting('models');
    if (!value) return modelBook();
    const book = JSON.parse(value) as ModelBook;
    requireThat(Array.isArray(book.profiles) && Array.isArray(book.recent), '本机模型设置不完整。');
    book.paused = book.paused === true;
    return book;
  }

  writeModels(book: ModelBook): void {
    const key = embeddingKey(book);
    if (key === embeddingKey(this.readModels())) {
      this.writeSetting('models', JSON.stringify(book));
      return;
    }
    this.transaction(() => {
      this.db().executeSync('DELETE FROM semantic');
      this.writeSetting('models', JSON.stringify(book));
    });
  }

  vectorState(space: string, key: string): VectorState {
    const state = blankIndex();
    if (!key) return state;
    try {
      const rows = this.db().querySqlSync('SELECT chunk_id,start_at,dimension,model FROM semantic WHERE space_id=? AND binding=?', [space, key]);
      try {
        while (rows.goToNextRow()) {
          const dim = rows.getLong(2);
          const model = rows.getString(3);
          requireThat(dim > 0 && dim <= 8192 && (!state.dimension || (state.dimension === dim && state.model === model)),
            '本机索引不一致，请清空后重新建立。');
          state.dimension = dim;
          state.model = model;
          state.ready.add(pieceKey(rows.getString(0), rows.getLong(1)));
        }
      } finally { rows.close(); }
      return state;
    } catch (e) { throw operationError(e as Error, '读取向量索引失败，仍可在本机按文字搜索。'); }
  }

  clearVectors(space: string, source: string = ''): void {
    this.transaction(() => {
      if (source) this.db().executeSync('DELETE FROM semantic WHERE space_id=? AND source_id=?', [space, source]);
      else this.db().executeSync('DELETE FROM semantic WHERE space_id=?', [space]);
    });
  }

  // Scan all bindings in this space so an orphaned index cannot disappear from diagnostics.
  async inspectVectors(s: Space, key: string, proceed: () => boolean,
    progress: (done: number, total: number) => void): Promise<IndexHealth> {
    const audit = new VectorInspection(s, key);
    const status = audit.summary;
    const sql = 'SELECT rowid,chunk_id,source_id,start_at,binding,model,dimension,encoded ' +
      'FROM semantic WHERE space_id=? AND rowid>? ORDER BY rowid LIMIT 64';
    let last = 0;
    try {
      while (proceed()) {
        const rows = this.db().querySqlSync(sql, [s.id, last]);
        let seen = 0;
        try {
          while (rows.goToNextRow()) {
            last = rows.getLong(0);
            audit.inspect(rows.getString(1), rows.getString(2), rows.getLong(3), rows.getString(4), rows.getString(5),
              rows.getLong(6), rows.getString(7));
            seen++;
          }
        } finally { rows.close(); }
        progress(status.checked, status.eligible);
        if (seen < 64) return status;
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 1); });
      }
      status.interrupted = true;
    } catch (_) { status.unavailable = true; }
    return status;
  }

  // Equal lower and upper bounds of the ordered signature imply every row has that signature.
  // Check in the same transaction as the batch, without copying all prior piece IDs to ArkTS.
  private verifyVectorFormat(space: string, key: string, reply: VectorAnswer): void {
    const query = 'SELECT binding,dimension,model FROM semantic WHERE space_id=? ORDER BY ';
    try {
      for (const order of ['binding,dimension,model', 'binding DESC,dimension DESC,model DESC']) {
        const rows = this.db().querySqlSync(query + order + ' LIMIT 1', [space]);
        try {
          if (!rows.goToNextRow()) return;
          requireThat(rows.getString(0) === key && rows.getLong(1) === reply.values[0].length &&
            rows.getString(2) === reply.model, '返回的模型或维度与已存索引不符，本批未写入。请核对服务，必要时清空本空间索引后重建。');
        } finally { rows.close(); }
      }
    } catch (e) { throw operationError(e as Error, '无法核对本机索引，本批未保存。请检查本地诊断。'); }
  }

  saveVectors(s: Space, key: string, batch: VectorBatch, reply: VectorAnswer): void {
    const book = this.readModels();
    requireThat(!book.paused && !!key && key === embeddingKey(book), '向量连接已变化或暂停，未保存旧结果。');
    requireThat(batch.pieces.length > 0 && batch.pieces.length <= 8 && batch.pieces.length === reply.values.length,
      '向量与资料片段数量不符。');
    this.transaction(() => {
      this.verifyVectorFormat(s.id, key, reply);
      for (let i = 0; i < batch.pieces.length; i++) {
        const piece = batch.pieces[i];
        const c = s.chunks.find((item: Chunk) => item.id === piece.id);
        requireThat(!!c && c.source === piece.source && Number.isInteger(piece.offset) && piece.offset >= 0 &&
          !!piece.text.trim() && piece.text.length <= 600 && c.text.slice(piece.offset, piece.offset + piece.text.length) === piece.text &&
          s.sources.some((src: Source) => src.id === piece.source && !src.archived), '原资料已变化，未保存旧结果。');
        const row = reply.values[i];
        requireThat(row.length === reply.values[0].length, '向量维度不一致，未保存此批。');
        this.db().executeSync('INSERT INTO semantic(space_id,source_id,chunk_id,start_at,binding,model,dimension,encoded) VALUES(?,?,?,?,?,?,?,?)',
          [s.id, piece.source, piece.id, piece.offset, key, reply.model, row.length, packVector(row)]);
      }
    });
  }

  // Release the cursor between pages so scoring never retains a whole document's vectors in memory.
  vectorPage(space: string, source: string, key: string, search: VectorSearch, after: number): number {
    try {
      const db = this.db();
      const query = 'SELECT rowid,chunk_id,source_id,start_at,encoded FROM semantic WHERE space_id=? AND binding=? AND rowid>?';
      const rows = source ? db.querySqlSync(query + ' AND source_id=? ORDER BY rowid LIMIT 96', [space, key, after, source]) :
        db.querySqlSync(query + ' ORDER BY rowid LIMIT 96', [space, key, after]);
      let last = 0;
      let count = 0;
      try {
        while (rows.goToNextRow()) {
          search.add(rows.getString(1), rows.getString(2), rows.getLong(3), rows.getString(4));
          last = rows.getLong(0);
          count++;
        }
      } finally { rows.close(); }
      return count === 96 ? last : 0;
    } catch (_) { throw new UserError('本机向量读取失败，请尝试重建索引。'); }
  }

  readPrefs(): Preferences {
    const value = this.readSetting('prefs');
    const prefs = value ? JSON.parse(value) as Preferences : preferences();
    if (![100, 500, 1000, 2000, 3000].includes(prefs.delayMs)) prefs.delayMs = value ? 1000 : 500;
    if (typeof prefs.comments !== 'boolean') prefs.comments = true;
    return prefs;
  }

  writePrefs(p: Preferences): void { this.writeSetting('prefs', JSON.stringify(p)); }

  read(id: string, track: boolean = true): Space {
    try {
      const rows = this.db().querySqlSync('SELECT bucket,uid,pos,part,body FROM entry WHERE space_id=? ORDER BY bucket,uid,part', [id]);
      const records = new Map<string, RowData>();
      let previousKey = '';
      let nextPart = 0;
      try {
        while (rows.goToNextRow()) {
          const value: RowData = { bucket: rows.getString(0), id: rows.getString(1), pos: rows.getLong(2), text: rows.getString(4) };
          const k = keyOf(value);
          if (k !== previousKey) { nextPart = 0; previousKey = k; }
          requireThat(rows.getLong(3) === nextPart, '本机学习记录不完整，请从备份恢复。');
          nextPart++;
          const previous = records.get(k);
          if (previous) previous.text += value.text;
          else records.set(k, value);
        }
      } finally { rows.close(); }
      const space = fromRows(Array.from(records.values()));
      requireThat(space.id === id, '学习空间编号不一致。');
      if (track) {
        this.trackedId = id;
        this.before = records;
      }
      return space;
    } catch (e) { throw operationError(e as Error, '无法读取这个学习空间，请检查本机存储和备份。'); }
  }

  private drop(scope: string, row: RowData): void {
    try {
      this.db().executeSync('DELETE FROM entry WHERE space_id=? AND bucket=? AND uid=?', [scope, row.bucket, row.id]);
    } catch (e) { throw operationError(e as Error, '无法更新本地记录，原有记录保留。'); }
  }

  private insert(scope: string, row: RowData): void {
    try {
      const parts = partsOf(row.text);
      parts.forEach((text: string, i: number) => {
        this.db().executeSync('INSERT INTO entry(space_id,bucket,uid,pos,part,body) VALUES(?,?,?,?,?,?)',
          [scope, row.bucket, row.id, row.pos, i, text]);
      });
    } catch (e) { throw operationError(e as Error, '写入学习数据失败，请检查可用空间。'); }
  }

  // Transaction boundary for a complete import, plan change, submission or backup restore.
  save(s: Space, prefs?: Preferences): void {
    const old = this.trackedId === s.id ? this.before : new Map<string, RowData>();
    const rows = toRows(s);
    const map = new Map<string, RowData>();
    rows.forEach((r: RowData) => map.set(keyOf(r), r));
    requireThat(rows.length === map.size, '存在重复记录编号，无法保存。');
    this.transaction(() => {
      const command = this.trackedId === s.id ? 'INSERT OR REPLACE' : 'INSERT';
      this.db().executeSync(command + ' INTO space(id,title,state,created) VALUES(?,?,?,?)', [s.id, s.title, s.state, s.created]);
      old.forEach((r: RowData, k: string) => {
        if (!map.has(k)) this.drop(s.id, r);
        const current = map.get(k);
        if (current?.text === r.text) return;
        if (r.bucket === 'sources') {
          const source = current ? JSON.parse(current.text) as Source : undefined;
          const previous = JSON.parse(r.text) as Source;
          if (!source || source.archived || source.version !== previous.version || source.digest !== previous.digest) {
            this.db().executeSync('DELETE FROM semantic WHERE space_id=? AND source_id=?', [s.id, r.id]);
          }
        }
        if (r.bucket === 'chunks' && current) {
          this.db().executeSync('DELETE FROM semantic WHERE space_id=? AND chunk_id=?', [s.id, r.id]);
        }
      });
      map.forEach((r: RowData, k: string) => {
        const prev = old.get(k);
        if (prev && prev.pos === r.pos && prev.text === r.text) return;
        if (prev) this.drop(s.id, r);
        this.insert(s.id, r);
      });
      if (prefs) this.writePrefs(prefs);
    });
    this.trackedId = s.id;
    this.before = map;
  }

  // Between questions update only the active session and its favorite marks.
  checkpoint(s: Space, r: Session): void {
    const previous = this.before.get('sessions/' + r.id);
    requireThat(this.trackedId === s.id && !!previous, '当前空间已切换，请重新打开练习。');
    const row: RowData = { bucket: 'sessions', id: r.id, pos: previous?.pos || 0, text: JSON.stringify(r) };
    const meta = metaRow(s);
    this.transaction(() => {
      this.drop(s.id, row);
      this.insert(s.id, row);
      if (this.before.get(keyOf(meta))?.text !== meta.text) {
        this.drop(s.id, meta);
        this.insert(s.id, meta);
      }
    });
    this.before.set(keyOf(row), row);
    this.before.set(keyOf(meta), meta);
  }

  remove(id: string, prefs: Preferences): void {
    this.transaction(() => {
      this.db().executeSync('DELETE FROM semantic WHERE space_id=?', [id]);
      this.db().executeSync('DELETE FROM entry WHERE space_id=?', [id]);
      this.db().executeSync('DELETE FROM space WHERE id=?', [id]);
      this.writePrefs(prefs);
    });
    if (id === this.trackedId) {
      this.trackedId = '';
      this.before.clear();
    }
  }
}
