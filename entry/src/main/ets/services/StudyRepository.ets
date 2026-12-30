import { ModelBook, modelBook } from '../domain/Model';
import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Preferences, preferences, SCHEMA, Session, Space, SpaceHeader } from '../domain/Types';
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

  readModels(): ModelBook {
    const value = this.readSetting('models');
    if (!value) return modelBook();
    const book = JSON.parse(value) as ModelBook;
    requireThat(Array.isArray(book.profiles) && Array.isArray(book.recent), '本机模型设置不完整。');
    book.paused = book.paused === true;
    return book;
  }

  writeModels(book: ModelBook): void { this.writeSetting('models', JSON.stringify(book)); }

  readPrefs(): Preferences {
    const value = this.readSetting('prefs');
    return value ? JSON.parse(value) as Preferences : preferences();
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
