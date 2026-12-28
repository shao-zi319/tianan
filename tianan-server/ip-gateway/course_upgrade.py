"""One-way, atomic conversion. No old course aliases are kept."""
import json
from registry import grade_term, term_label, require, parts, next_code, add_course, place


def upgrade(db):
    with db:
        db.execute('BEGIN IMMEDIATE')
        db.execute("""CREATE TABLE IF NOT EXISTS program_scope(
            uid TEXT REFERENCES account(id) ON DELETE CASCADE, major TEXT, kind TEXT,
            code TEXT, PRIMARY KEY(uid,major,kind,code))""")
        db.execute('DROP TABLE IF EXISTS course_sequence')
        old = db.execute("""SELECT * FROM node WHERE code LIKE 'S%-%-%-C______'
            ORDER BY active DESC,parent LIKE '%-TALL',substr(parent,1,15),parent DESC,code""").fetchall()
        terms = db.execute("""SELECT * FROM node WHERE code LIKE 'S%-%-T%'
                              AND length(code)-length(replace(code,'-',''))=2""").fetchall()
        mapping = {}
        for t in terms:
            key = t['parent'] + '-' + grade_term(t['code'].split('-')[-1])
            parts(key,3)
            if key != t['code']:
                db.execute('INSERT INTO node(code,parent,name,active) VALUES(?,?,?,?)',
                           (key,t['parent'],term_label(key),t['active']))
                mapping[t['code']] = key
        inherited = {r[0] for r in db.execute('SELECT code FROM trash WHERE code<>root')}
        shared = {}
        for c in old:
            term = mapping.get(c['parent'],c['parent'])
            papers = db.execute("""SELECT n.* FROM node n LEFT JOIN paper_order o ON n.bank=o.id
                WHERE n.parent=? ORDER BY coalesce(o.rank,99999),n.bank""",(c['code'],)).fetchall()
            # An inactive ancestor hides a placement, not the underlying course or its papers.
            signature = (c['name'],tuple(sorted((r['bank'],bool(r['active'] or r['code'] in inherited))
                                                 for r in papers)))
            target = shared.get(signature) if papers else None
            if target and db.execute('SELECT 1 FROM placement WHERE course=? AND term=?',(target,term)).fetchone():
                target = None
            if target:
                place(db,term,target)
            else:
                target = add_course(db,term,c['name'])
                shared[signature] = target
            mapping[c['code']] = target
            for p in papers:
                existing = db.execute('SELECT code FROM node WHERE parent=? AND bank=?',(target,p['bank'])).fetchone()
                if existing:
                    dest = existing[0]
                else:
                    dest = next_code(db,target)
                    active = p['active'] or p['code'] in inherited
                    db.execute("INSERT INTO node(code,parent,name,bank,active) VALUES(?,?,'',?,?)",
                               (dest,target,p['bank'],int(active)))
                mapping[p['code']] = dest
            db.execute('DELETE FROM node WHERE parent=?',(c['code'],))
            db.execute('DELETE FROM node WHERE code=?',(c['code'],))
        if not mapping:
            return
        for t in terms:
            if t['code'] in mapping:
                db.execute('DELETE FROM node WHERE code=?',(t['code'],))
        for row in db.execute('SELECT * FROM trash').fetchall():
            code, root = row['code'],row['root']
            if code not in mapping:
                continue
            db.execute('DELETE FROM trash WHERE code=?',(code,))
            if code.count('-')<3 or (code==root and code.count('-')==4):
                db.execute('INSERT INTO trash VALUES(?,?)',(mapping[code],mapping.get(root,root)))
        for user in db.execute('SELECT * FROM account').fetchall():
            for kind in ('visible','practice'):
                old_rules = json.loads(user[kind])
                if old_rules in ([],['*']):
                    continue
                current = set()
                for key in old_rules:
                    require(key in mapping, '授权编码无法映射，已取消迁移')
                    major = '-'.join(key.split('-')[:2])
                    if major == user['major']:
                        current.add(mapping[key])
                    else:
                        db.execute('INSERT OR IGNORE INTO program_scope VALUES(?,?,?,?)',
                                   (user['id'],major,kind,mapping[key]))
                db.execute(f'UPDATE account SET {kind}=?,revision=revision+1 WHERE id=?',
                           (json.dumps(sorted(current)),user['id']))
        require(not db.execute('PRAGMA foreign_key_check').fetchone(), '课程迁移后引用异常')
