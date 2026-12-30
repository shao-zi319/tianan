import { ModelBook, modelBook } from '../domain/Model';
import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Preferences, preferences, SCHEMA, Session, Space, SpaceHeader } from '../domain/Types';
import { RowData, toRows, fromRows, partsOf, metaRow } from '../domain/Rows';
import { UserError, requireThat } from '../domain/Common';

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
  }

  private transaction(action: () => void): void {
    const db = this.db();
    db.beginTransaction();
    try {
      action();
      db.commit();
    } catch (e) {
      try { db.rollBack(); } catch (_) {}
      throw e as Error;
    }
  }

  list(): SpaceHeader[] {
    const result: SpaceHeader[] = [];
    const rows = this.db().querySqlSync('SELECT id,title,state,created FROM space ORDER BY created DESC');
    try {
      while (rows.goToNextRow()) {
        result.push({ id: rows.getString(0), title: rows.getString(1), state: rows.getString(2), created: rows.getLong(3) });
      }
    } finally { rows.close(); }
    return result;
  }

  readModels(): ModelBook {
    const rows = this.db().querySqlSync("SELECT body FROM settings WHERE id='models'");
    try {
      if (rows.goToFirstRow()) return JSON.parse(rows.getString(0)) as ModelBook;
      return modelBook();
    } finally { rows.close(); }
  }

  writeModels(book: ModelBook): void {
    this.db().executeSync("INSERT OR REPLACE INTO settings(id,body) VALUES('models',?)", [JSON.stringify(book)]);
  }

  readPrefs(): Preferences {
    const rows = this.db().querySqlSync("SELECT body FROM settings WHERE id='prefs'");
    try {
      if (rows.goToFirstRow()) return JSON.parse(rows.getString(0)) as Preferences;
      return preferences();
    } finally { rows.close(); }
  }

  writePrefs(p: Preferences): void {
    this.db().executeSync("INSERT OR REPLACE INTO settings(id,body) VALUES('prefs',?)", [JSON.stringify(p)]);
  }

  read(id: string, track: boolean = true): Space {
    const rows = this.db().querySqlSync('SELECT bucket,uid,pos,part,body FROM entry WHERE space_id=? ORDER BY bucket,uid,part', [id]);
    const records = new Map<string, RowData>();
    try {
      while (rows.goToNextRow()) {
        const value: RowData = { bucket: rows.getString(0), id: rows.getString(1), pos: rows.getLong(2), text: rows.getString(4) };
        const k = keyOf(value);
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
  }

  private drop(scope: string, row: RowData): void {
    this.db().executeSync('DELETE FROM entry WHERE space_id=? AND bucket=? AND uid=?', [scope, row.bucket, row.id]);
  }

  private insert(scope: string, row: RowData): void {
    const parts = partsOf(row.text);
    parts.forEach((text: string, i: number) => {
      this.db().executeSync('INSERT INTO entry(space_id,bucket,uid,pos,part,body) VALUES(?,?,?,?,?,?)',
        [scope, row.bucket, row.id, row.pos, i, text]);
    });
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
