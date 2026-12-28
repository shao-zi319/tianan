"""Account credentials, sessions and authorization shared by both local HTTP listeners."""
import hashlib
import hmac
import json
import re
import secrets
import sqlite3
import time
import uuid

ROUNDS = 600_000
LIFETIME = 24 * 60 * 60
ALL = ['*']
USERNAME = re.compile(r'[\u4e00-\u9fffA-Za-z0-9_.-]{2,32}')
SHA256 = re.compile(r'[0-9a-f]{64}')


class Problem(Exception):
    def __init__(self, code, message, status=400):
        super().__init__(message)
        self.code, self.status = code, status

    def body(self):
        return dict(code=self.code, message=str(self), data=None)


def check(ok, code=1001, message='请求参数有误', status=400):
    if not ok:
        raise Problem(code, message, status)


def fields(data, required, optional=()):
    check(isinstance(data, dict) and set(required) <= data.keys() <= set(required) | set(optional))


def initialize(db):
    schema = """CREATE TABLE IF NOT EXISTS account(
        id TEXT PRIMARY KEY, username TEXT UNIQUE COLLATE NOCASE NOT NULL,
        salt BLOB NOT NULL, rounds INTEGER NOT NULL, verifier BLOB NOT NULL,
        role TEXT NOT NULL DEFAULT 'user' CHECK(role IN ('user', 'admin', 'school_admin', 'bank_admin', 'guest')),
        active INTEGER NOT NULL DEFAULT 1 CHECK(active IN (0,1)),
        major TEXT REFERENCES node(code),
        visible TEXT NOT NULL DEFAULT '["*"]', practice TEXT NOT NULL DEFAULT '["*"]',
        revision INTEGER NOT NULL DEFAULT 1, created TEXT DEFAULT CURRENT_TIMESTAMP)"""
    # Preserve IDs and foreign keys from sessions, comments and likes during the CHECK migration.
    db.execute('PRAGMA foreign_keys=OFF')
    try:
        with db:
            db.execute('BEGIN IMMEDIATE')
            db.execute(schema)
            ddl = db.execute("SELECT sql FROM sqlite_master WHERE name='account'").fetchone()[0]
            if 'school_admin' not in ddl:
                db.execute(schema.replace('account(', 'account_next('))
                db.execute('INSERT INTO account_next SELECT * FROM account')
                db.execute('DROP TABLE account')
                db.execute('ALTER TABLE account_next RENAME TO account')
                check(not db.execute('PRAGMA foreign_key_check').fetchone(), 3004, '迁移时检测到无效引用')
            check(db.execute("SELECT count(*) FROM account WHERE role='admin'").fetchone()[0] <= 1,
                  3004, '存在多个旧管理员，请先指定唯一超级管理员')
            db.execute("CREATE UNIQUE INDEX IF NOT EXISTS one_admin ON account(role) WHERE role='admin'")
            db.execute("""CREATE TRIGGER IF NOT EXISTS protect_admin BEFORE UPDATE ON account
                WHEN OLD.role='admin' AND (NEW.role!='admin' OR NEW.active!=1)
                BEGIN SELECT RAISE(ABORT,'protected admin'); END""")
            db.execute("""CREATE TRIGGER IF NOT EXISTS keep_admin BEFORE DELETE ON account
                WHEN OLD.role='admin' BEGIN SELECT RAISE(ABORT,'protected admin'); END""")
    finally:
        db.execute('PRAGMA foreign_keys=ON')
    db.executescript("""
    CREATE TABLE IF NOT EXISTS session(
        digest BLOB PRIMARY KEY, uid TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE,
        expires INTEGER NOT NULL);
    CREATE INDEX IF NOT EXISTS sessions_by_uid ON session(uid);
    CREATE INDEX IF NOT EXISTS sessions_by_expiry ON session(expires);
    CREATE TABLE IF NOT EXISTS throttle(
        key TEXT PRIMARY KEY, until INTEGER NOT NULL, attempts INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS registration(
        id INTEGER PRIMARY KEY CHECK(id=1), approval INTEGER NOT NULL CHECK(approval IN (0,1)));
    INSERT OR IGNORE INTO registration VALUES(1,0);
    """)


def checked_name(value):
    check(isinstance(value, str) and USERNAME.fullmatch(value), 1002,
          '账号需为 2–32 位中文、字母、数字、点、下划线或短横线')
    return value


def checked_hash(value):
    check(isinstance(value, str) and SHA256.fullmatch(value)
          and value != hashlib.sha256(b'').hexdigest(), 1003, '密码摘要格式错误')
    return bytes.fromhex(value)


def derive(digest, salt, rounds):
    return hashlib.pbkdf2_hmac('sha256', digest, salt, rounds, dklen=32)


def credential(password_hash):
    salt = secrets.token_bytes(16)
    return salt, ROUNDS, derive(checked_hash(password_hash), salt, ROUNDS)


def verify(user, password_hash):
    actual = derive(checked_hash(password_hash), user['salt'], user['rounds'])
    check(hmac.compare_digest(actual, user['verifier']), 2002, '账号或密码错误', 401)


def limit(db, key, maximum, seconds=60):
    # Persist the counter separately, including when the following login fails.
    now = int(time.time())
    with db:
        db.execute('DELETE FROM throttle WHERE until<=?', (now,))
        db.execute("""INSERT INTO throttle VALUES(?,?,1)
                      ON CONFLICT(key) DO UPDATE SET attempts=attempts+1""", (key, now + seconds))
        count = db.execute('SELECT attempts FROM throttle WHERE key=?', (key,)).fetchone()[0]
    check(count <= maximum, 2007, '尝试过于频繁，请稍后再试', 429)


def profile(row, managed=False):
    major = row['major'] or ''
    info = dict(id=row['id'], username=row['username'], role=row['role'], active=bool(row['active']),
                school=major.partition('-')[0], major=major, revision=row['revision'])
    if managed:
        info.update(visible=json.loads(row['visible']), practice=json.loads(row['practice']),
                    created=row['created'])
    return info


def find(db, uid):
    user = db.execute('SELECT * FROM account WHERE id=?', (uid,)).fetchone()
    check(user, 2001, '账号未注册', 404)
    return user


def create(db, username, password_hash, role='user'):
    if role == 'admin':
        check(not db.execute("SELECT 1 FROM account WHERE role='admin'").fetchone(), 3004,
              '超级管理员已存在，请使用原账号名重置密码', 403)
    uid = uuid.uuid4().hex
    try:
        db.execute("""INSERT INTO account(id,username,salt,rounds,verifier,role)
                      VALUES(?,?,?,?,?,?)""", (uid, checked_name(username), *credential(password_hash), role))
    except sqlite3.IntegrityError as exc:
        raise Problem(2003, '账号已注册，请直接登录', 409) from exc
    return find(db, uid)


def token_digest(token):
    return hashlib.sha256(token.encode('ascii')).digest()


def issue(db, uid):
    token = secrets.token_hex(32)
    now = int(time.time())
    db.execute('DELETE FROM session WHERE expires<=?', (now,))
    db.execute('INSERT INTO session VALUES(?,?,?)', (token_digest(token), uid, now + LIFETIME))
    return token


def needs_approval(db):
    return bool(db.execute('SELECT approval FROM registration WHERE id=1').fetchone()[0])


def authenticate(db, payload, peer, *, register=False, admin_only=False):
    fields(payload, ['username', 'passwordHash'])
    username = checked_name(payload['username'])
    digest = payload['passwordHash']
    checked_hash(digest)
    limit(db, 'peer:' + peer, 90)
    limit(db, 'login:' + username.lower(), 10)
    if register:
        limit(db, 'register:' + peer, 12)
        check(not admin_only)
        check(username.lower() != 'admin', 2003, '请使用其他账号名', 409)
        with db:
            user = create(db, username, digest)
            if needs_approval(db):
                db.execute("UPDATE account SET visible='[]', practice='[]' WHERE id=?", (user['id'],))
            return dict(user=profile(user), token=issue(db, user['id']))
    user = db.execute('SELECT * FROM account WHERE username=?', (username,)).fetchone()
    check(user, 2001, '账号未注册', 404)
    verify(user, digest)
    # Check again inside the issuing transaction in case of a concurrent reset.
    with db:
        db.execute('BEGIN IMMEDIATE')
        current = find(db, user['id'])
        check(current['revision'] == user['revision'], 2002, '账号信息已更新，请重新登录', 401)
        check(current['active'], 2004, '账号已停用，请联系管理员', 403)
        if admin_only:
            require_super(current)
        db.execute('DELETE FROM throttle WHERE key=?', ('login:' + username.lower(),))
        return dict(user=profile(current), token=issue(db, current['id']))


def bearer(header):
    check(isinstance(header, str) and re.fullmatch(r'Bearer [0-9a-f]{64}', header),
          2005, '请先登录', 401)
    return token_digest(header[7:])


def authorize(db, header):
    user = db.execute("""SELECT a.* FROM session s JOIN account a ON s.uid=a.id
                         WHERE s.digest=? AND s.expires>?""", (bearer(header), int(time.time()))).fetchone()
    check(user, 2006, '登录已失效，请重新登录', 401)
    check(user['active'], 2004, '账号已停用，请联系管理员', 403)
    return user


def logout(db, header):
    with db:
        db.execute('DELETE FROM session WHERE digest=?', (bearer(header),))


def school_of(user):
    return (user['major'] or '').partition('-')[0]


def require_admin(user):
    check(user['role'] in ('admin', 'school_admin', 'bank_admin'), 3001, '此操作需要管理员权限', 403)
    if user['role'] != 'admin':
        check(school_of(user), 3004, '管理员尚未绑定学校', 403)


def require_accounts(user):
    require_admin(user)
    check(user['role'] != 'bank_admin', 3004, '题库管理员不能管理账号', 403)


def require_school(user, code):
    check(isinstance(code, str))
    if user['role'] != 'admin':
        check(school_of(user) and school_of(user) == code.partition('-')[0], 3004, '只能管理本校内容', 403)


def require_super(user):
    check(user['role'] == 'admin', 3001, '此操作需要管理员权限', 403)


def change_password(db, header, payload):
    fields(payload, ['currentHash', 'passwordHash'])
    user = authorize(db, header)
    check(user['role'] != 'guest', 3001, '访客暂无使用权限', 403)
    limit(db, 'password:' + user['id'], 8)
    verify(user, payload['currentHash'])
    new = credential(payload['passwordHash'])
    with db:
        db.execute('BEGIN IMMEDIATE')
        check(authorize(db, header)['revision'] == user['revision'], 3006, '账号信息已变化，请重试', 409)
        db.execute('UPDATE account SET salt=?, rounds=?, verifier=?, revision=revision+1 WHERE id=?',
                   (*new, user['id']))
        db.execute('DELETE FROM session WHERE uid=?', (user['id'],))


def validate_major(db, school, major):
    check(isinstance(school, str) and isinstance(major, str) and db.execute("""
        SELECT 1 FROM node m JOIN node s ON s.code=m.parent
        WHERE m.code=? AND s.code=? AND s.parent IS NULL AND s.code LIKE 'S%' AND m.active=1 AND s.active=1
    """, (major, school)).fetchone(), 3003, '学校与专业不匹配或已停用')
    return major


def switch_major(db, user, major):
    # A scoped course grant is valid only for its assigned program.
    values = []
    for kind in ('visible','practice'):
        rules = json.loads(user[kind])
        if rules == ALL:
            values.append(user[kind])
            continue
        if user['major']:
            db.execute('DELETE FROM program_scope WHERE uid=? AND major=? AND kind=?',
                       (user['id'],user['major'],kind))
            db.executemany('INSERT INTO program_scope VALUES(?,?,?,?)',
                           [(user['id'],user['major'],kind,v) for v in rules])
        values.append(json.dumps([r[0] for r in db.execute(
            'SELECT code FROM program_scope WHERE uid=? AND major=? AND kind=?',(user['id'],major,kind))]))
    db.execute('UPDATE account SET major=?,visible=?,practice=?,revision=revision+1 WHERE id=?',
               (major,*values,user['id']))


def validate_scope(db, value, major, actor):
    check(isinstance(value, list) and len(value) <= 5000 and
          all(isinstance(code, str) for code in value), 3005, '题库范围格式无效')
    if value != ALL:
        codes = set(value)
        check(len(value)==len(codes) and all(re.fullmatch(r'C[0-9]{6}(-P[0-9]{6})?',c) for c in codes),
              3005,'请使用统一课程或试卷编码')
        if codes:
            valid = {r[0] for r in db.execute("""SELECT n.code FROM placement x
                JOIN node t ON t.code=x.term JOIN node c ON c.code=x.course
                JOIN node n ON n.code=c.code OR n.parent=c.code
                WHERE t.parent=? AND t.active=1 AND c.active=1 AND n.active=1""",(major,))}
            if actor['role']!='admin':
                check(codes <= valid,3004,'只能授权本校所选专业的课程',403)
            check(codes <= valid,3005,'课程或试卷不属于当前专业，请刷新题库范围')
    return json.dumps(value, separators=(',', ':'))


def save_user(db, actor, p):
    """Caller holds the write transaction. Only admin requests may carry access rules."""
    require_accounts(actor)
    fields(p, ['id', 'revision', 'username', 'role', 'active', 'school', 'major', 'visible', 'practice'],
           ['passwordHash'])
    name = checked_name(p['username'])
    check(isinstance(p['id'], str) and type(p['revision']) is int and type(p['active']) is bool
          and p['role'] in ('user', 'admin', 'school_admin', 'bank_admin', 'guest'))
    check(p['role'] != 'admin' or (actor['role'] == 'admin' and p['id'] == actor['id']),
          3004, '不能新增超级管理员', 403)
    require_school(actor, p['school'])
    if p['role'] == 'guest':
        p = dict(p, visible=[], practice=[])
    if p['role'] in ('school_admin', 'bank_admin'):
        check(p['major'], 3003, '请先为管理员指定学校和专业')
    major = None if p['school'] == p['major'] == '' else validate_major(db, p['school'], p['major'])
    visible = validate_scope(db, p['visible'], major, actor)
    practice = validate_scope(db, p['practice'], major, actor)
    if not p['id']:
        check(p['revision'] == 0 and 'passwordHash' in p, 1003, '创建账号需要设置密码')
        previous = create(db, name, p['passwordHash'])
    else:
        previous = find(db, p['id'])
        if actor['role'] != 'admin':
            check(previous['role'] != 'admin', 3004, '无权操作超级管理员', 403)
            require_school(actor, school_of(previous))
        check(previous['revision'] == p['revision'], 3006, '账号资料已更新，请刷新后再编辑', 409)
        if actor['id'] == p['id']:
            check(p['active'] and p['role'] == actor['role'] and 'passwordHash' not in p
                  and name == actor['username'], 3004, '不能停用自己或修改自己的角色和登录凭据', 403)
    uid = previous['id']
    if major != previous['major'] or p['role']=='guest':
        db.execute('DELETE FROM program_scope WHERE uid=?',(uid,))
    reset = p['id'] and 'passwordHash' in p
    if reset:
        db.execute('UPDATE account SET salt=?,rounds=?,verifier=? WHERE id=?',
                   (*credential(p['passwordHash']), uid))
    try:
        db.execute("""UPDATE account SET username=?, role=?, active=?, major=?, visible=?, practice=?,
                      revision=revision+1 WHERE id=?""", (name, p['role'], p['active'], major,
                                                         visible, practice, uid))
    except sqlite3.IntegrityError as exc:
        raise Problem(2003, '该账号名已被使用', 409) from exc
    if reset or (previous['major'] != major and actor['id'] != uid) or not p['active'] or name != previous['username'] or previous['role'] != p['role']:
        db.execute('DELETE FROM session WHERE uid=?', (uid,))
    return profile(find(db, uid), True)



def delete_user(db, actor, payload):
    require_accounts(actor)
    fields(payload, ['id', 'revision', 'confirm'])
    check(isinstance(payload['id'], str) and type(payload['revision']) is int and payload['confirm'] is True)
    target = find(db, payload['id'])
    check(target['id'] != actor['id'] and target['role'] != 'admin',
          3004, '不能删除自己或超级管理员', 403)
    if actor['role'] == 'school_admin':
        require_school(actor, school_of(target))
        check(target['role'] in ('bank_admin', 'user', 'guest'),
              3004, '只能由超级管理员删除校级管理员', 403)
    check(target['revision'] == payload['revision'], 3006, '账号资料已更新，请刷新后重试', 409)
    # Foreign keys cascade to tokens, grants, study marks, authored comments and likes.
    db.execute('DELETE FROM account WHERE id=?', (target['id'],))
    return {}
