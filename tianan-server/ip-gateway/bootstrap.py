"""One-time, non-destructive upgrade of the local exam catalog and initial admin setup."""
from contextlib import closing
from getpass import getpass
import hashlib
import json
import zipfile

import identity
from registry import CODES_FILE, HERE, connect, ingest, migrate, read

SCHOOL = 'S000001'
CONFIG = HERE / 'migration.local.json'
SCHOOL_NAME = read(CONFIG)['school'] if CONFIG.is_file() else '示例大学'
OLD_NAME = '原题库（学校待确认）'
DEFAULT_DB = HERE / 'admin.sqlite3'


def prepare(db, source=None):
    db.executescript("""
        CREATE TABLE IF NOT EXISTS mobile_migration(name TEXT PRIMARY KEY);
        CREATE TABLE IF NOT EXISTS paper_order(id TEXT PRIMARY KEY REFERENCES paper(id), rank INTEGER);
    """)
    with db:
        db.execute('BEGIN IMMEDIATE')
        if db.execute("SELECT 1 FROM mobile_migration WHERE name='courses-v1'").fetchone():
            return
        school = db.execute('SELECT name FROM node WHERE code=?', (SCHOOL,)).fetchone()
        empty = not db.execute('SELECT 1 FROM node LIMIT 1').fetchone()
        # Never import into someone else's independently populated registry.
        if empty or (school and school[0] == OLD_NAME):
            db.execute('UPDATE node SET name=? WHERE code=? AND name=?', (SCHOOL_NAME, SCHOOL, OLD_NAME))
            if source is not None:
                # Remote upgrade uses the verified, complete live catalog, including its exam IDs.
                rows = read(source)
            elif (HERE / 'tianan-release-20261212.zip').is_file():
                with zipfile.ZipFile(HERE / 'tianan-release-20261212.zip') as z:
                    rows = json.loads(z.read('banks.json'))
                finals = HERE.parent / '00_题库'
                if finals.is_dir():
                    from import_finals import load_finals
                    rows.extend(load_finals(finals))
            else:
                # A standalone checkout has no private catalog. Start with an empty registry.
                rows = []
            current_ids = {row[0] for row in db.execute('SELECT id FROM paper')}
            missing = [row for row in rows if row['id'] not in current_ids]
            if missing:
                entries = migrate(missing, read(CODES_FILE), SCHOOL, SCHOOL_NAME)
                ingest(db, entries, legacy=True, in_transaction=True)
            db.executemany('INSERT OR IGNORE INTO paper_order VALUES (?,?)',
                           [(row['id'], row['order']) for row in rows])
        db.execute("INSERT INTO mobile_migration VALUES ('courses-v1')")


def setup_admin(path, username):
    """Local console only. Never put a password in command-line arguments or a file."""
    identity.checked_name(username)
    password = getpass('请设置管理员密码（8–128 位，输入时不回显）  ')
    identity.check(8 <= len(password) <= 128 and password.strip(), 1003, '密码长度或内容不符合要求')
    identity.check(password == getpass('再次输入密码  '), 1003, '两次输入不一致')
    digest = hashlib.sha256(password.encode('utf-8')).hexdigest()
    with closing(connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        row = db.execute('SELECT id,role FROM account WHERE username=?', (username,)).fetchone()
        if row:
            identity.check(row['role'] == 'admin', 2003, '此名称已被普通用户占用，请换一个账号')
            db.execute("""UPDATE account SET salt=?,rounds=?,verifier=?,active=1,revision=revision+1
                          WHERE id=?""", (*identity.credential(digest), row['id']))
            db.execute('DELETE FROM session WHERE uid=?', (row['id'],))
        else:
            identity.create(db, username, digest, 'admin')
    print(f'管理员 {username} 已设置，可在移动端或本机管理后台登录。')
