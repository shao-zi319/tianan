"""Personal collections and question discussions. Called within mobile's authenticated transaction."""
from contextlib import closing
import hashlib
import json
import sqlite3
import time

from identity import Problem, check, fields, require_admin, school_of
import library

BASE = ['code', 'id', 'version']
PAGE = 20
RECENT_LIMIT = 5


def initialize(path):
    with closing(sqlite3.connect(path, timeout=8)) as db:
        db.executescript("""
        CREATE TABLE IF NOT EXISTS recent_practice(
            uid TEXT REFERENCES account(id) ON DELETE CASCADE,
            bank TEXT REFERENCES paper(id) ON DELETE CASCADE,
            school TEXT NOT NULL, course TEXT NOT NULL, title TEXT NOT NULL, started INTEGER NOT NULL,
            PRIMARY KEY(uid,bank));
        CREATE TABLE IF NOT EXISTS study_mark(
            uid TEXT REFERENCES account(id) ON DELETE CASCADE, bank TEXT, topic TEXT,
            kind TEXT, updated INTEGER, PRIMARY KEY(uid,bank,topic,kind));
        CREATE TABLE IF NOT EXISTS discussion(
            id INTEGER PRIMARY KEY AUTOINCREMENT, bank TEXT, topic TEXT,
            uid TEXT REFERENCES account(id) ON DELETE CASCADE, content TEXT, created INTEGER);
        CREATE INDEX IF NOT EXISTS discussion_topic ON discussion(bank,topic);
        CREATE INDEX IF NOT EXISTS discussion_rate ON discussion(uid,created);
        CREATE TABLE IF NOT EXISTS discussion_reply(
            child INTEGER PRIMARY KEY REFERENCES discussion(id) ON DELETE CASCADE,
            parent INTEGER REFERENCES discussion(id) ON DELETE SET NULL);
        CREATE INDEX IF NOT EXISTS reply_parent ON discussion_reply(parent);
        CREATE TABLE IF NOT EXISTS discussion_like(
            comment INTEGER REFERENCES discussion(id) ON DELETE CASCADE,
            uid TEXT REFERENCES account(id) ON DELETE CASCADE, PRIMARY KEY(comment,uid));
        """)


def record_practice(db, user, p):
    fields(p, ['major', 'items'])
    check(p['major'] == user['major'], 3003, '专业已变更，请刷新目录', 409)
    check(isinstance(p['items'], list) and 1 <= len(p['items']) <= RECENT_LIMIT)
    now = time.time_ns() // 1_000_000
    for item in p['items']:
        fields(item, BASE + ['at'])
        check(all(isinstance(item[k], str) and 0 < len(item[k]) <= 100 for k in BASE)
              and type(item['at']) is int and 0 < item['at'] < 2**53)
        try:
            bank = library.practice_bank(db, user, item)
        except Problem as exc:
            # A stale offline entry must not block the rest of the batch.
            if exc.code in (4001, 4002, 4003):
                continue
            raise
        db.execute("""INSERT INTO recent_practice(uid,bank,school,course,title,started)
            VALUES(?,?,?,?,?,?) ON CONFLICT(uid,bank) DO UPDATE SET
            school=excluded.school,course=excluded.course,title=excluded.title,started=excluded.started
            WHERE excluded.started>recent_practice.started""",
            (user['id'], bank['id'], school_of(user), bank['course'], bank['title'], min(item['at'], now)))
    db.execute("""DELETE FROM recent_practice WHERE rowid IN (
        SELECT rowid FROM recent_practice WHERE uid=? ORDER BY started DESC,rowid DESC LIMIT -1 OFFSET ?
    )""", (user['id'], RECENT_LIMIT))
    return {}


def recent_for_page(db, actor, accounts):
    # Only the accounts already selected by the scoped, paginated account query.
    recent = {account['id']: [] for account in accounts}
    if recent:
        school = None if actor['role'] == 'admin' else school_of(actor)
        slots = ','.join('?' for _ in recent)
        for row in db.execute(f"""SELECT uid,bank,course,title,started FROM recent_practice
            WHERE uid IN ({slots}) AND (? IS NULL OR school=?) ORDER BY started DESC,rowid DESC""",
            (*recent, school, school)):
            recent[row['uid']].append(dict(bank=row['bank'], course=row['course'],
                                           title=row['title'], at=row['started']))
    return recent


def topic(q):
    # Preserve marks across explanation edits, without reusing a replaced question's discussion.
    key = [q['id'], q['type'], q['stem']]
    if q.get('stemImages'):
        key.append([a['id'] for a in q['stemImages']])
    return hashlib.sha256(json.dumps(key).encode()).hexdigest()


def listing(db, user):
    allowed = {b['id']: b for c in library.catalog(db, user) for b in c['banks'] if b['canPractice']}
    papers = {}
    items = []
    for row in db.execute('SELECT * FROM study_mark WHERE uid=? ORDER BY updated DESC', (user['id'],)):
        bank = row['bank']
        if bank not in allowed:
            continue
        if bank not in papers:
            paper = allowed[bank]
            data = library.open_bank(db, user, {k: paper[k] for k in BASE})
            papers[bank] = {topic(q): q for q in data['bank']['questions']}
        q = papers[bank].get(row['topic'])
        if q:
            items.append(dict(bank=bank, version=allowed[bank]['version'], qid=q['id'],
                              stem=q['stem'][:100] or '图片题', title=allowed[bank]['title'], kind=row['kind']))
    return dict(items=items)


def threads(db, uid, bank, key, page):
    check(type(page) is int and 0 <= page < 1000000)
    # Count descendants once per thread. A detached reply becomes a root after moderation.
    rows = db.execute("""
        WITH RECURSIVE tree(root,id) AS (
            SELECT d.id,d.id FROM discussion d LEFT JOIN discussion_reply r ON r.child=d.id
            WHERE d.bank=? AND d.topic=? AND r.parent IS NULL
            UNION ALL
            SELECT t.root,r.child FROM tree t JOIN discussion_reply r ON r.parent=t.id
        ), totals AS (SELECT root,count(*)-1 n FROM tree GROUP BY root)
        SELECT d.id,a.username author,d.content,d.created,t.n replyCount,r.child IS NOT NULL isReply,
               count(l.uid) likes,coalesce(max(l.uid=?),0) liked
        FROM totals t JOIN discussion d ON d.id=t.root JOIN account a ON a.id=d.uid
        LEFT JOIN discussion_reply r ON r.child=d.id LEFT JOIN discussion_like l ON l.comment=d.id
        GROUP BY d.id ORDER BY likes DESC,d.id DESC LIMIT ? OFFSET ?
        """, (bank, key, uid, PAGE + 1, page * PAGE)).fetchall()
    return dict(items=[dict(r, liked=bool(r['liked']), isReply=bool(r['isReply'])) for r in rows[:PAGE]],
                more=len(rows) > PAGE)


def replies(db, uid, bank, key, root, before):
    check(type(root) is int and 0 < root < 2**53 and type(before) is int and 0 <= before < 2**53)
    check(db.execute("""SELECT 1 FROM discussion d LEFT JOIN discussion_reply r ON r.child=d.id
                      WHERE d.id=? AND d.bank=? AND d.topic=? AND r.parent IS NULL""",
                     (root, bank, key)).fetchone(), 1001, '原评论不存在，请刷新')
    rows = db.execute("""
        WITH RECURSIVE tree(id) AS (
            SELECT ? UNION ALL SELECT r.child FROM tree t JOIN discussion_reply r ON r.parent=t.id
        )
        SELECT d.id,a.username author,d.content,d.created,r.parent parentId,pa.username replyAuthor,
               count(l.uid) likes,coalesce(max(l.uid=?),0) liked
        FROM tree t JOIN discussion d ON d.id=t.id JOIN account a ON a.id=d.uid
        JOIN discussion_reply r ON r.child=d.id JOIN discussion parent ON parent.id=r.parent
        JOIN account pa ON pa.id=parent.uid LEFT JOIN discussion_like l ON l.comment=d.id
        WHERE d.bank=? AND d.topic=? AND d.id<? GROUP BY d.id ORDER BY d.id DESC LIMIT ?
        """, (root, uid, bank, key, before or 2**53, PAGE + 1)).fetchall()
    return dict(items=[dict(r, liked=bool(r['liked'])) for r in rows[:PAGE]], more=len(rows) > PAGE)


def dispatch(db, user, action, p):
    if action == 'practice':
        return record_practice(db, user, p)
    if action == 'list':
        fields(p, [])
        return listing(db, user)
    extra = {'mark': ['kind', 'enabled', 'questions'], 'comments': ['qid', 'page'],
             'threads': ['qid', 'page'], 'replies': ['qid', 'comment', 'before'],
             'reply': ['qid', 'content', 'comment'], 'deletecomment': ['qid', 'comment'],
             'publish': ['qid', 'content'], 'like': ['qid', 'comment', 'enabled']}
    check(action in extra, 1004, '接口不存在', 404)
    fields(p, BASE + extra[action])
    paper = library.open_bank(db, user, {k: p[k] for k in BASE})['bank']
    questions = {q['id']: q for q in paper['questions']}
    uid, bank = user['id'], p['id']
    if action == 'mark':
        ids, kind = p['questions'], p['kind']
        check(kind in ('wrong', 'favorite') and type(p['enabled']) is bool and isinstance(ids, list)
              and 0 < len(ids) <= len(questions) and all(isinstance(i, str) and i in questions for i in ids))
        for i in ids:
            key = (uid, bank, topic(questions[i]), kind)
            if p['enabled']:
                db.execute('INSERT OR REPLACE INTO study_mark VALUES(?,?,?,?,?)', (*key, time.time_ns()))
            else:
                db.execute('DELETE FROM study_mark WHERE uid=? AND bank=? AND topic=? AND kind=?', key)
        return {}
    check(isinstance(p['qid'], str) and p['qid'] in questions)
    key = topic(questions[p['qid']])
    if action == 'threads':
        return threads(db, uid, bank, key, p['page'])
    if action == 'replies':
        return replies(db, uid, bank, key, p['comment'], p['before'])
    if action == 'deletecomment':
        require_admin(user)
        library.require_bank_write(db, user, bank)
    if action in ('like', 'reply', 'deletecomment'):
        cid = p['comment']
        check(type(cid) is int and 0 < cid < 2**53)
        check(db.execute('SELECT 1 FROM discussion WHERE id=? AND bank=? AND topic=?',
                         (cid, bank, key)).fetchone(), 1001, '评论不存在')
    if action == 'deletecomment':
        db.execute('DELETE FROM discussion WHERE id=?', (cid,))
        return {}
    if action in ('publish', 'reply'):
        content = p['content']
        check(isinstance(content, str) and 0 < len(content.strip()) <= 500 and '\x00' not in content,
              1001, '评论需为 1 至 500 字')
        content.encode('utf8')
        now = int(time.time())
        count = db.execute('SELECT count(*) FROM discussion WHERE uid=? AND created>?',
                           (uid, now - 60)).fetchone()[0]
        check(count < 10, 2007, '评论过于频繁，请稍后重试', 429)
        created = db.execute('INSERT INTO discussion(bank,topic,uid,content,created) VALUES(?,?,?,?,?)',
                   (bank, key, uid, content.strip(), now))
        if action == 'reply':
            db.execute('INSERT INTO discussion_reply(child,parent) VALUES(?,?)', (created.lastrowid, cid))
        return {}
    if action == 'like':
        check(type(p['enabled']) is bool)
        db.execute('INSERT OR IGNORE INTO discussion_like VALUES(?,?)' if p['enabled'] else
                   'DELETE FROM discussion_like WHERE comment=? AND uid=?', (cid, uid))
        return {}
    page = p['page']
    check(type(page) is int and 0 <= page < 1000000)
    rows = db.execute("""
        SELECT d.id,a.username author,d.content,count(l.uid) likes,
               coalesce(max(l.uid=?),0) liked, r.child IS NOT NULL AS isReply,
               pa.username AS replyAuthor, substr(parent.content,1,80) AS replyPreview
        FROM discussion d JOIN account a ON a.id=d.uid LEFT JOIN discussion_like l ON l.comment=d.id
        LEFT JOIN discussion_reply r ON r.child=d.id
        LEFT JOIN discussion parent ON parent.id=r.parent
        LEFT JOIN account pa ON pa.id=parent.uid
        WHERE d.bank=? AND d.topic=? GROUP BY d.id ORDER BY likes DESC,d.id DESC LIMIT ? OFFSET ?
        """, (uid, bank, key, PAGE + 1, page * PAGE)).fetchall()
    return dict(items=[dict(r, liked=bool(r['liked'])) for r in rows[:PAGE]], more=len(rows) > PAGE)
