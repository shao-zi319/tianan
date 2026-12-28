"""Five-level public bank catalog. Run with Python 3.11+."""
import argparse
import hashlib
import json
import re
import sqlite3
import uuid
from pathlib import Path
from urllib.parse import urlsplit, parse_qs
from http.server import BaseHTTPRequestHandler

from grouped_api import (ARCHIVE_NAME, BoundedHTTP, CODES_FILE, TYPES,
                         archive_rows, enc, read, validated)

HERE = Path(__file__).resolve().parent
PARTS = (r'S[0-9]{6}', r'M[0-9]{6}', r'TG[1-5][12]|TALL', r'C[0-9]{6}', r'P[0-9]{6}')
ID = re.compile(r'[A-Za-z0-9_-]{1,100}')
KINDS = ['school', 'major', 'term', 'subject', 'paper']


def connect(path):
    db = sqlite3.connect(path, timeout=10)
    db.row_factory = sqlite3.Row
    db.executescript("""
    PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS paper(
      id TEXT PRIMARY KEY, version TEXT NOT NULL, title TEXT NOT NULL, count INTEGER NOT NULL,
      FOREIGN KEY(id,version) REFERENCES revision(id,version) DEFERRABLE INITIALLY DEFERRED);
    CREATE TABLE IF NOT EXISTS revision(
      id TEXT REFERENCES paper(id), version TEXT, digest TEXT NOT NULL, body BLOB NOT NULL,
      created TEXT DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(id,version));
    CREATE TABLE IF NOT EXISTS node(
      code TEXT PRIMARY KEY, parent TEXT REFERENCES node(code), name TEXT NOT NULL,
      bank TEXT REFERENCES paper(id), active INTEGER NOT NULL DEFAULT 1);
    CREATE INDEX IF NOT EXISTS children ON node(parent,active,code);
    CREATE INDEX IF NOT EXISTS affiliations ON node(bank);
    CREATE TABLE IF NOT EXISTS placement(term TEXT NOT NULL REFERENCES node(code),
        course TEXT NOT NULL REFERENCES node(code), PRIMARY KEY(term,course));
    CREATE INDEX IF NOT EXISTS placement_course ON placement(course);
    CREATE TABLE IF NOT EXISTS numbering(prefix TEXT PRIMARY KEY,last INTEGER NOT NULL);
    CREATE TRIGGER IF NOT EXISTS number_nodes AFTER INSERT ON node WHEN NEW.code LIKE 'C%'
    BEGIN
        INSERT INTO numbering VALUES(substr(NEW.code,1,length(NEW.code)-6),cast(substr(NEW.code,-6) AS INTEGER))
        ON CONFLICT(prefix) DO UPDATE SET last=max(last,excluded.last);
    END;
    """)
    return db


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def parts(code, depth=None):
    require(isinstance(code, str), '编码应为字符串')
    items = code.split('-')
    offset = 3 if code.startswith('C') else 0
    require(1 <= len(items) <= (2 if offset else 3)
            and (depth is None or len(items)+offset == depth)
            and all(re.fullmatch(pattern, item) and item[1:] != '000000'
                    for pattern, item in zip(PARTS[offset:], items)), '无效编码 ' + code)
    return items


def level(code):
    return len(parts(code)) + (3 if code.startswith('C') else 0) if code else 0


def next_code(db, course=''):
    if course:
        parts(course, 4)
    prefix = course + '-P' if course else 'C'
    num = db.execute("SELECT coalesce((SELECT last FROM numbering WHERE prefix=?),0)+1",
                     (prefix,)).fetchone()[0]
    require(num <= 999999, '编码已满')
    return f'{prefix}{num:06}'


def place(db, term, course):
    parts(term, 3)
    parts(course, 4)
    require(not db.execute("SELECT 1 FROM placement WHERE term=? AND course=?", (term,course)).fetchone(),
            '该学期已关联此课程')
    db.execute('INSERT INTO placement(term,course) VALUES(?,?)', (term,course))


def add_course(db, term, name, source=''):
    parts(term, 3)
    if source:
        parts(source, 4)
        require(db.execute('SELECT 1 FROM node WHERE code=? AND active=1', (source,)).fetchone(),
                '来源课程不可用')
        code = source
    else:
        code = next_code(db)
        db.execute('INSERT INTO node(code,name) VALUES(?,?)', (code,label(name)))
    place(db, term, code)
    return code


def label(value):
    require(isinstance(value, str) and value.strip() == value and 0 < len(value) <= 160
            and value.isprintable(), '无效名称')
    return value


def grade_term(code):
    # Legacy archive slot 01 is 2023-24 semester 1.
    if re.fullmatch(r'T20(?:2[3-9]|3[01])[12]', code):
        return f'TG{int(code[1:5])-2022}{code[-1]}'
    return code


def term_label(code, fallback=''):
    if fallback and not re.fullmatch(r'\d{4}[-–]\d{4}第.学期', fallback):
        return fallback
    key = grade_term(code.rsplit('-', 1)[-1])
    if key == 'TALL':
        return '不分学期'
    if re.fullmatch(r'TG[1-9][12]', key):
        return '大' + '一二三四五六七八九'[int(key[2])-1] + ' · 第' + '一二'[int(key[3])-1] + '学期'
    return fallback


def attach(db, entry, bank):
    code = entry['code']
    course = parts(code, 5)[0]
    if 'term' in entry:
        term, names = entry['term'], entry['names']
        items = parts(term, 3)
        require(isinstance(names,list) and len(names)==4 and term_label(term)==names[2], '归属名称有误')
        for i,key in enumerate([items[0], '-'.join(items[:2]), term, course]):
            prior = db.execute('SELECT name,active FROM node WHERE code=?',(key,)).fetchone()
            if prior:
                require(prior['active'] and prior['name']==names[i], '编号与名称不符 '+key)
            else:
                if i==3:
                    require(key >= next_code(db), '课程编号已使用')
                parent = key.rpartition('-')[0] or None
                db.execute('INSERT INTO node(code,parent,name) VALUES(?,?,?)',(key,parent,label(names[i])))
        db.execute('INSERT OR IGNORE INTO placement(term,course) VALUES(?,?)',(term,course))
    require(db.execute('SELECT 1 FROM node WHERE code=? AND active=1',(course,)).fetchone(), '课程未创建')
    previous = db.execute('SELECT bank,active FROM node WHERE code=?',(code,)).fetchone()
    if previous:
        require(previous['active'] and previous['bank']==bank, '试卷编码冲突或已停用')
    else:
        require(code >= next_code(db,course), '试卷编号已使用')
        db.execute("INSERT INTO node(code,parent,name,bank) VALUES(?,?,'',?)",(code,course,bank))


def clean(data):
    allowed = {'title','desc','sectionType','questions','access','published','price'}
    require(set(data) <= allowed and data.get('access') == 'public'
            and data.get('published', True) is True and data.get('price', 0) == 0,
            '仅接收明确公开、免费、字段符合模板的套卷')
    qs = data['questions']
    require(isinstance(qs, list) and 1 <= len(qs) <= 500, '题量应为 1–500')
    seen = set()
    for q in qs:
        require(isinstance(q, dict) and set(q) <= {'id','stem','type','options','answer','analysis','reference','answerSource','stemImages'}
                and isinstance(q['stem'], str) and (q['stem'].strip() or q.get('stemImages'))
                and isinstance(q['options'], list) and isinstance(q['answer'], list)
                and all(isinstance(q.get(k,''), str) for k in ('analysis','reference','answerSource'))
                and q['id'] not in seen, '题目字段错误或 ID 重复')
        q.setdefault('analysis', '')
        if 'stemImages' in q or '{{img:' in q['stem']:
            import media
            media.validate(q)
        validated(q if q['stem'] else dict(q,stem='[图]'))
        seen.add(q['id'])
    kind = data.get('sectionType','assessment')
    require(kind in TYPES and isinstance(data.get('desc',''), str), '类型或说明错误')
    return dict(title=label(data['title']), desc=data.get('desc',''), sectionType=kind,
                count=len(qs), access='public', questions=qs)


def ingest(db, entries, dry=False, legacy=False, *, in_transaction=False, media_owner=None):
    """A batch is all-or-nothing, including the dry run."""
    if not in_transaction:
        db.execute('BEGIN IMMEDIATE')
    else:
        require(db.in_transaction and not dry, '缺少外层事务')
    results = []
    paths, seen = set(), set()
    try:
        for entry in entries:
            if legacy and 'code' not in entry:
                entry = dict(entry, code=archive_code(db,entry))
            code = entry['code']
            parts(code, 5)
            path = (code, entry.get('term'))
            require(path not in paths, '批次内重复编码 ' + code)
            paths.add(path)
            old = db.execute('SELECT bank FROM node WHERE code=?', (code,)).fetchone()
            bid = entry.get('id', old['bank'] if old else 'b_' + uuid.uuid4().hex)
            require(ID.fullmatch(bid), '无效套卷 ID')
            last = db.execute('SELECT * FROM paper WHERE id=?', (bid,)).fetchone()
            if 'data' in entry:
                require(bid not in seen, '共享套卷只需提供一次内容')
                seen.add(bid)
                data = clean(entry['data'])
                if any(q.get('stemImages') for q in data['questions']):
                    require(media_owner is not None,'请通过新版图片编辑器上传图片')
                    import media
                    media.prepare(db,data['questions'],*media_owner,last)
                digest = hashlib.sha256(json.dumps(data, sort_keys=True, ensure_ascii=False,
                                                   separators=(',',':')).encode()).hexdigest()
                previous = last and db.execute('SELECT digest FROM revision WHERE id=? AND version=?',
                                               (bid,last['version'])).fetchone()[0]
                if previous != digest:
                    require(not last or (not legacy and entry.get('expectedVersion') == last['version']),
                            '更新须指定当前 expectedVersion ' + bid)
                    require(last or 'expectedVersion' not in entry, '更新目标不存在')
                    ver = entry['version'] if legacy else digest[:24]
                    require(ID.fullmatch(ver), '无效版本')
                    body = enc(dict(bank=dict(data, id=bid, version=ver)))
                    require(len(body) <= 450000, '套卷过大，请拆分')
                    db.execute("""INSERT INTO paper VALUES(?,?,?,?) ON CONFLICT(id) DO UPDATE SET
                                version=excluded.version,title=excluded.title,count=excluded.count""",
                               (bid,ver,data['title'],data['count']))
                    db.execute('INSERT OR IGNORE INTO revision(id,version,digest,body) VALUES(?,?,?,?)',
                               (bid,ver,digest,body))
                    require(db.execute('SELECT digest FROM revision WHERE id=? AND version=?',
                                       (bid,ver)).fetchone()[0] == digest, '版本冲突')
                    if any(q.get('stemImages') for q in data['questions']):
                        media.bind(db,bid,ver,data['questions'])
                elif legacy:
                    require(last['version'] == entry['version'], '旧版本不一致')
            else:
                require(last and 'id' in entry and 'expectedVersion' not in entry, '引用的套卷不存在')
            attach(db, entry, bid)
            row = db.execute('SELECT * FROM paper WHERE id=?', (bid,)).fetchone()
            results.append(dict(code=code, **dict(row)))
        require(results, '空批次')
        if not in_transaction:
            db.rollback() if dry else db.commit()
        return results
    except Exception:
        if not in_transaction:
            db.rollback()
        raise


def manifest(path):
    doc = read(path)
    require(doc['schemaVersion'] == 2, '请使用第二版课程清单')
    for group in doc['groups']:
        require(set(group) == {'course','term','names','papers'}, '目录字段错误')
        parts(group['course'], 4)
        parts(group['term'], 3)
        for item in group['papers']:
            require(set(item) <= {'paper','id','file','expectedVersion'}, '套卷字段错误')
            row = dict(item, code=group['course'] + '-' + item['paper'], term=group['term'], names=group['names'])
            if 'file' in item:
                source = (path.parent / item['file']).resolve()
                require(source.is_relative_to(path.resolve().parent) and source.suffix == '.json',
                        '文件必须在清单所在目录内')
                row['data'] = read(source)
            yield row


def migrate(rows, codes, school, name):
    parts(school, 1)
    majors = {m['code']:m['name'] for m in codes['majors']}
    def ordering(bank):
        groups, title = ARCHIVE_NAME.fullmatch(bank['subjectName']).groups()
        return (-int(groups[:2]),groups[2:6],bank.get('order',99999),bank['id'])
    for bank in sorted(archive_rows(rows,codes),key=ordering):
        groups, title = ARCHIVE_NAME.fullmatch(bank['subjectName']).groups()
        require(bank['count'] == len(bank['questions']), '旧套卷题量不符')
        for i, old in enumerate(groups.rstrip('_').split('_')):
            slot = int(old[:2])
            term = f"{school}-M0000{old[2:4]}-TG{(slot+1)//2}{1+(slot-1)%2}"
            entry = dict(term=term, names=[name, majors[old[2:4]],term_label(term),title], id=bank['id'])
            if i == 0:
                entry.update(version=bank['version'], data={k:bank[k] for k in
                             ('title','desc','questions','access','sectionType','published','price') if k in bank})
            yield entry


def archive_code(db, entry):
    matches = db.execute("""SELECT DISTINCT c.code FROM node c LEFT JOIN placement x ON x.course=c.code
        LEFT JOIN node p ON p.parent=c.code WHERE c.code GLOB 'C??????' AND c.name=?
        AND (x.term=? OR p.bank=?)""",(entry['names'][3],entry['term'],entry['id'])).fetchall()
    require(len(matches)<=1, '同名课程不唯一，请使用明确课程编码导入')
    course = matches[0][0] if matches else next_code(db)
    paper = db.execute('SELECT code FROM node WHERE parent=? AND bank=?',(course,entry['id'])).fetchone()
    return paper[0] if paper else next_code(db,course)


def query(db, parent='', after='', code=''):
    if code:
        parts(code, 5)
        row = db.execute("""SELECT n.code,p.* FROM node n JOIN paper p ON p.id=n.bank
                            WHERE code=? AND active=1""", (code,)).fetchone()
        if not row:
            raise LookupError
        return dict(row)
    depth = level(parent)
    require(depth < 5 and (not after or level(after)==depth+1), '分页参数错误')
    if depth == 3:
        rows = db.execute("""SELECT n.code,n.name FROM placement x JOIN node n ON x.course=n.code
            WHERE x.term=? AND n.active=1 AND n.code>? ORDER BY n.code LIMIT 101""",(parent,after)).fetchall()
    else:
        rows = db.execute("""SELECT n.code,coalesce(p.title,n.name) AS name,p.id,p.version,p.count
            FROM node n LEFT JOIN paper p ON p.id=n.bank
            WHERE n.parent IS ? AND n.active=1 AND n.code>? AND (?<>0 OR n.code LIKE 'S%')
            ORDER BY n.code LIMIT 101""", (parent or None,after,depth)).fetchall()
    if depth == 2:
        rows = [dict(r, name=term_label(r['code'], r['name'])) for r in rows]
    return dict(kind=KINDS[depth], items=[{k:v for k,v in dict(r).items() if v is not None}
                                         for r in rows[:100]], next=rows[99]['code'] if len(rows)>100 else None)


def download(db, bid, version=None):
    row = db.execute("""SELECT body FROM revision r JOIN paper p USING(id)
                        WHERE id=? AND r.version=coalesce(?,p.version)
                        AND EXISTS(SELECT 1 FROM node WHERE bank=p.id AND active=1)""",
                     (bid,version)).fetchone()
    if not row:
        raise LookupError
    return row[0]


def serve(path, port):
    # This legacy endpoint is deliberately public. Never let it bypass account permissions.
    guard = sqlite3.connect(path)
    try:
        require(not guard.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='account'").fetchone(),
                '账号库不能启动公开只读接口，请使用 mobile.py')
    finally:
        guard.close()
    class Handler(BaseHTTPRequestHandler):
        timeout = 8

        def do_GET(self):
            url = urlsplit(self.path)
            if url.path == '/':
                self.reply((HERE/'catalog.html').read_bytes(), 'text/html')
                return
            db = sqlite3.connect(path)
            db.row_factory = sqlite3.Row
            db.execute('PRAGMA query_only=ON')
            try:
                params = parse_qs(url.query, max_num_fields=4)
                require(all(len(v)==1 for v in params.values()), '重复参数')
                args = {k:v[0] for k,v in params.items()}
                match = re.fullmatch(r'/api/v2/banks/([A-Za-z0-9_-]{1,100})/download',url.path)
                if url.path == '/api/v2/catalog' and set(args) <= {'parent','after'}:
                    self.reply(enc(query(db, **args)))
                elif url.path == '/api/v2/resolve' and set(args) == {'code'}:
                    self.reply(enc(query(db, code=args['code'])))
                elif match and set(args) <= {'version'}:
                    self.reply(download(db, match[1], **args))
                else:
                    self.send_error(404)
            except ValueError:
                self.send_error(400)
            except LookupError:
                self.send_error(404)
            finally:
                db.close()

        def reply(self, body, mime='application/json'):
            tag = '"' + hashlib.sha256(body).hexdigest() + '"'
            unchanged = self.headers.get('If-None-Match') == tag
            self.send_response(304 if unchanged else 200)
            self.send_header('ETag', tag)
            self.send_header('Cache-Control','no-cache')
            self.send_header('Content-Type',mime+'; charset=utf-8')
            if not unchanged:
                self.send_header('Content-Length',str(len(body)))
            self.end_headers()
            if not unchanged:
                self.wfile.write(body)

    with BoundedHTTP(('127.0.0.1', port), Handler) as server:
        print(f'http://127.0.0.1:{server.server_port}/', flush=True)
        server.serve_forever()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--db',type=Path,default=HERE/'catalog.sqlite3')
    sub = parser.add_subparsers(dest='action', required=True)
    for action in ['import','migrate','finals']:
        p = sub.add_parser(action)
        p.add_argument('source', type=Path)
        p.add_argument('--dry-run', action='store_true')
        if action != 'import':
            p.add_argument('--school',required=True)
            p.add_argument('--name',required=True)
            p.add_argument('--codes',type=Path,default=CODES_FILE)
    p = sub.add_parser('backup')
    p.add_argument('target', type=Path)
    p = sub.add_parser('serve')
    p.add_argument('--port', type=int, default=18768)
    p = sub.add_parser('list')
    p.add_argument('parent', nargs='?', default='')
    p.add_argument('--after',default='')
    for action in ['disable','enable','rename','resolve']:
        p = sub.add_parser(action)
        p.add_argument('code')
        if action == 'rename':
            p.add_argument('name')
    a = parser.parse_args()
    db = sqlite3.connect(a.db.resolve().as_uri()+'?mode=ro', uri=True) if a.action=='backup' else connect(a.db)
    if a.action == 'serve':
        db.close()
        return serve(a.db,a.port)
    if a.action == 'backup':
        a.target.touch(exist_ok=False)
        target = sqlite3.connect(a.target)
        try:
            db.backup(target)
        finally:
            target.close()
        result = dict(backup=str(a.target))
    elif a.action == 'list':
        result = query(db,a.parent,a.after)
    elif a.action == 'resolve':
        result = query(db,code=a.code)
    elif a.action in ('rename','disable','enable'):
        with db:
            if a.action == 'rename':
                fields = parts(a.code)
                require(level(a.code)<5,'卷名请按版本更新')
                require(len(fields)!=3 or fields[-1]=='TALL','标准学期名与年级绑定')
                cur = db.execute('UPDATE node SET name=? WHERE code=?',(label(a.name),a.code))
            else:
                parts(a.code,5)
                cur = db.execute('UPDATE node SET active=? WHERE code=?',(a.action=='enable',a.code))
            require(cur.rowcount == 1,'编码不存在')
        result = dict(action=a.action,code=a.code)
    else:
        if a.action == 'import':
            entries = manifest(a.source)
        else:
            if a.action == 'finals':
                from import_finals import load_finals
                rows = load_finals(a.source)
            else:
                rows = read(a.source)
            entries = migrate(rows,read(a.codes),a.school,a.name)
        result = dict(dryRun=a.dry_run,items=ingest(db,entries,a.dry_run,a.action!='import'))
    print(json.dumps(result,ensure_ascii=False,indent=2))


if __name__ == '__main__':
    try:
        main()
    except (ValueError,KeyError,TypeError,OSError,sqlite3.Error,LookupError) as err:
        raise SystemExit(f'操作失败 {err or "请检查编码"}')
