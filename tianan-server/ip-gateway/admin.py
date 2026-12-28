"""Local operator console for the v2 catalog. Python 3.11+, standard library."""
import argparse
from contextlib import closing
import hashlib
import json
import re
import secrets
import sqlite3
import subprocess
import tempfile
import zipfile
from pathlib import Path
from http.server import BaseHTTPRequestHandler
from datetime import datetime
from registry import (HERE, BoundedHTTP, connect, clean, download, enc, ingest, label, parts, require, grade_term, term_label,
                      level, next_code, add_course)
from markdown_banks import parse_files, term_name
import identity
import media
import time
import course_upgrade
import bootstrap

ASSETS = {'/':'admin.html','/admin.css':'admin.css','/admin.js':'admin.js','/admin-media.js':'admin-media.js','/admin-media.css':'admin-media.css'}
CONFIG = HERE/'remote.local.json'


def initialize(path, *, seed=False, source=None):
    with closing(connect(path)) as db:
        db.executescript("""
            CREATE INDEX IF NOT EXISTS node_name ON node(parent,name);
            CREATE TABLE IF NOT EXISTS trash(code TEXT PRIMARY KEY, root TEXT NOT NULL);
            CREATE INDEX IF NOT EXISTS trash_root ON trash(root);
            CREATE TABLE IF NOT EXISTS trash_clock(root TEXT PRIMARY KEY, deleted_at INTEGER NOT NULL);
            CREATE TABLE IF NOT EXISTS paper_order(id TEXT PRIMARY KEY REFERENCES paper(id), rank INTEGER);
        """)
        media.initialize(db)
        identity.initialize(db)
        course_upgrade.upgrade(db)
        with db:
            db.execute("INSERT OR IGNORE INTO trash_clock SELECT DISTINCT root,? FROM trash", (int(time.time()),))
        if seed:
            bootstrap.prepare(db, source)


def nodes(db):
    items = [dict(r, name=term_label(r['code'], r['name'])) for r in db.execute("""
        SELECT n.code,n.parent,coalesce(p.title,n.name) name,n.active,n.bank id,
               p.count,p.version,t.root FROM node n LEFT JOIN paper p ON n.bank=p.id
               LEFT JOIN trash t USING(code) ORDER BY n.code""")]
    links = {}
    for term, course in db.execute('SELECT term,course FROM placement ORDER BY term'):
        links.setdefault(course,[]).append(term)
    for item in items:
        if level(item['code']) == 4:
            item['terms'] = links.get(item['code'],[])
    return items


def get(db,code):
    parts(code)
    r = db.execute('SELECT * FROM node WHERE code=?',(code,)).fetchone()
    require(r and r['active'],'目录不存在或已删除')
    return r


def ancestors(db,code):
    chain = []
    while code:
        r = get(db,code)
        chain.insert(0,r['name'])
        code = r['parent']
    return chain


def allocate(db,parent):
    prefix = parent+'-M' if parent else 'S'
    last = db.execute('SELECT max(code) FROM node WHERE parent IS ? AND code GLOB ?',
                      (parent or None,prefix+'??????')).fetchone()[0]
    n = int(last[-6:])+1 if last else 1
    require(n<=999999,'该级编码已满')
    return prefix+f'{n:06}'


def folder(db,parent,name,term='',reuse=False,source=''):
    depth = level(parent)
    require(depth<4 and (not source or depth==3),'请选择正确的上级目录')
    if parent:
        ancestors(db,parent)
    if depth==3:
        if reuse:
            matches = db.execute("""SELECT c.code FROM placement x JOIN node c ON c.code=x.course
                                     WHERE x.term=? AND c.name=?""",(parent,name)).fetchall()
            require(len(matches)<=1,'同名课程不唯一，请指定课程编码')
            if matches:
                return matches[0][0]
        return add_course(db,parent,name,source)
    if depth==2:
        term = grade_term(term)
        parts(parent+'-'+term,3)
        name = term_name(term)
        for existing in db.execute('SELECT code FROM node WHERE parent=?', (parent,)):
            if grade_term(existing[0].split('-')[-1]) == term:
                require(reuse, '该学期已存在，请检查回收站')
                get(db, existing[0])
                return existing[0]
        code = parent+'-'+term
        if reuse and db.execute('SELECT 1 FROM node WHERE code=?',(code,)).fetchone():
            get(db,code)
            return code
    else:
        label(name)
        code = allocate(db,parent)
    prior = db.execute('SELECT * FROM node WHERE parent IS ? AND code GLOB ? AND name=?',(parent or None,'S*',name)).fetchone()
    if prior:
        require(reuse and prior['active'],'同级名称已存在，请检查回收站')
        return prior['code']
    db.execute('INSERT INTO node(code,parent,name) VALUES(?,?,?)',(code,parent or None,name))
    return code


def unlink(db, term, course):
    parts(term,3)
    parts(course,4)
    require(db.execute('DELETE FROM placement WHERE term=? AND course=?',(term,course)).rowcount==1,
            '当前课程关联不存在')
    major = term.rpartition('-')[0]
    if not db.execute("SELECT 1 FROM placement WHERE term GLOB ? AND course=?",(major+'-*',course)).fetchone():
        clear_grants(db,course,major)


def clear_grants(db, code, major=None):
    db.execute("""DELETE FROM program_scope WHERE (code=? OR code GLOB ?) AND (? IS NULL OR major=?)""",
               (code,code+'-*',major,major))
    for user in db.execute("""SELECT id,visible,practice FROM account WHERE
             (instr(visible,?) OR instr(practice,?)) AND (? IS NULL OR major=?)""",
             (code,code,major,major)).fetchall():
        values = [json.dumps([x for x in json.loads(user[k]) if x!=code and not x.startswith(code+'-')])
                  for k in ('visible','practice')]
        db.execute('UPDATE account SET visible=?,practice=?,revision=revision+1 WHERE id=?',
                   (*values, user['id']))


def delete_course(db, code):
    parts(code,4)
    get(db,code)
    require(not db.execute('SELECT 1 FROM placement WHERE course=?',(code,)).fetchone(),
            '请先在各专业下解除全部关联，包括回收站中的学期')
    clear_grants(db,code)
    db.execute('DELETE FROM trash WHERE code GLOB ?', (code+'-*',))
    db.execute('DELETE FROM node WHERE parent=?', (code,))
    db.execute('DELETE FROM node WHERE code=?', (code,))


def trash_folder(db, code, restore):
    parts(code)
    if restore:
        root = db.execute('SELECT root FROM trash WHERE code=?',(code,)).fetchone()
        require(root and root[0] == code, '请先恢复上级目录')
        clock = db.execute('SELECT deleted_at FROM trash_clock WHERE root=?',(code,)).fetchone()
        require(not clock or clock[0] > int(time.time()) - RETENTION, '已满 7 天，不能恢复')
        parent = code.rpartition('-')[0]
        if parent:
            get(db, parent)
        db.execute('UPDATE node SET active=1 WHERE code IN (SELECT code FROM trash WHERE root=?)',(code,))
        db.execute('DELETE FROM trash WHERE root=?',(code,))
        db.execute('DELETE FROM trash_clock WHERE root=?',(code,))
    else:
        get(db, code)
        if level(code) <= 2:
            require(not db.execute("SELECT 1 FROM account WHERE major=? OR major GLOB ? LIMIT 1",
                                   (code, code+'-*')).fetchone(), '该目录仍有关联账号，请先调整账号所属专业')
        db.execute("INSERT INTO trash SELECT code,? FROM node WHERE active=1 AND (code=? OR code GLOB ?)",
                   (code,code,code+'-*'))
        db.execute('UPDATE node SET active=0 WHERE code IN (SELECT code FROM trash WHERE root=?)',(code,))
        db.execute('INSERT INTO trash_clock VALUES(?,?)', (code,int(time.time())))


RETENTION = 7 * 24 * 60 * 60


def purge_folder(db, code):
    parts(code)
    require(db.execute('SELECT 1 FROM trash WHERE code=? AND root=?',(code,code)).fetchone(),
            '仅可永久删除回收站顶层项目')
    glob = code + '-*'
    require(not db.execute('SELECT 1 FROM account WHERE major=? OR major GLOB ?', (code,glob)).fetchone(),
            '该目录仍绑定账号，不能清除')
    rows = db.execute('SELECT code,active,bank FROM node WHERE code=? OR code GLOB ? ORDER BY length(code) DESC',
                      (code,glob)).fetchall()
    require(rows and not any(r['active'] for r in rows), '无法清除仍在使用的目录')
    db.execute('DELETE FROM placement WHERE term=? OR term GLOB ? OR course=? OR course GLOB ?',
               (code,glob,code,glob))
    clear_grants(db,code)
    if code.startswith('S'):
        db.execute('DELETE FROM program_scope WHERE major=? OR major GLOB ?',(code,glob))
    db.execute('DELETE FROM trash_clock WHERE root=? OR root GLOB ?',(code,glob))
    db.execute('DELETE FROM trash WHERE code=? OR code GLOB ?',(code,glob))
    for row in rows:
        db.execute('DELETE FROM node WHERE code=?',(row['code'],))
    for bank in {r['bank'] for r in rows if r['bank']}:
        purge_unreferenced_paper(db, bank)


def purge_unreferenced_paper(db, bank):
    # Inactive nodes can still be restored with their course.
    if db.execute('SELECT 1 FROM node WHERE bank=?',(bank,)).fetchone():
        return
    db.execute('DELETE FROM paper_order WHERE id=?',(bank,))
    for table in ('study_mark','discussion'):
        if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?",(table,)).fetchone():
            db.execute('DELETE FROM '+table+' WHERE bank=?',(bank,))
    db.execute('DELETE FROM revision WHERE id=?',(bank,))
    db.execute('DELETE FROM paper WHERE id=?',(bank,))


def purge_due(path, now=None):
    now = int(time.time()) if now is None else now
    db = connect(path)
    try:
        with db:
            db.execute('BEGIN IMMEDIATE')
            media.purge(db)
            due = db.execute('SELECT root FROM trash_clock WHERE deleted_at<=? ORDER BY length(root),root',
                             (now-RETENTION,)).fetchall()
            for row in due:
                root = row[0]
                if not db.execute('SELECT 1 FROM trash_clock WHERE root=?',(root,)).fetchone():
                    continue
                db.execute('SAVEPOINT trash_expiry')
                try:
                    purge_folder(db,root)
                except (ValueError, sqlite3.IntegrityError):
                    db.execute('ROLLBACK TO trash_expiry')
                finally:
                    db.execute('RELEASE trash_expiry')
    finally:
        db.close()


def find_paper(db,parent,title):
    return db.execute("""SELECT n.code,n.active,p.* FROM node n JOIN paper p ON p.id=n.bank
                      WHERE n.parent=? AND p.title=?""",(parent,title)).fetchone()


def save(db,parent,data,code=None,version=None,*,owner=None,support=False):
    data = dict(data)
    data.pop('count',None)
    parts(parent,4)
    get(db,parent)
    match = find_paper(db,parent,data['title'])
    require(not match or match['code']==code,'同名套卷已存在，请检查回收站')
    entry = dict(code=code or next_code(db,parent),data=data)
    if code:
        r = get(db,code)
        require(r['parent']==parent and r['bank'],'套卷路径错误')
        old = db.execute('SELECT id,version FROM paper WHERE id=?',(r['bank'],)).fetchone()
        media.require_support(db,old,support)
        entry['expectedVersion'] = version
    return ingest(db,[entry],in_transaction=True,media_owner=(owner,parent,code or '') if owner else None)[0]


def batch(db,payload,rows,commit,actor=None):
    major = payload['major']
    parts(major,2)
    get(db,major)
    report = []
    seen = set()
    selected = set(payload.get('selected',[]))
    for i,row in enumerate(rows):
        info = {k:v for k,v in row.items() if k not in ('data','_pictures')}
        report.append(info)
        if 'error' in row or (commit and i not in selected):
            continue
        db.execute('SAVEPOINT one_paper')
        try:
            destination = major
            if row.get('cert') and payload.get('separateCert'):
                public = folder(db,'','公共考试',reuse=True)
                destination = folder(db,public,'软考',reuse=True)
            term = folder(db,destination,'',row['term'],True)
            parent = folder(db,term,row['course'],reuse=True)
            key = (parent,row['title'])
            require(key not in seen,'同批次有同名卷，请核对来源')
            old = find_paper(db,parent,row['title'])
            bundle = '_pictures' in row
            if bundle:
                import media_zip
                media_zip.attach(db,actor,parent,old['code'] if old else '',row)
            if old:
                require(old['active'],'同名卷在回收站，请先恢复')
                body = json.loads(download(db,old['id']))['bank']
                info.update(code=old['code'],version=old['version'])
                if body['questions']==row['data']['questions']:
                    info['status']='相同'
                    db.execute('ROLLBACK TO one_paper')
                    continue
                info['status']='更新'
                require(not commit or payload['versions'].get(str(i))==old['version'],'原卷已变化，请重新预览')
                save(db,parent,row['data'],old['code'],old['version'],
                     owner=actor['id'] if bundle else None,support=bundle)
            else:
                require(not commit or str(i) not in payload['versions'],'原卷已移动，请重新预览')
                info.update(status='新增',code=save(db,parent,row['data'],owner=actor['id'] if bundle else None)['code'])
            seen.add(key)
        except (ValueError,sqlite3.IntegrityError,identity.Problem) as err:
            db.execute('ROLLBACK TO one_paper')
            if commit:
                raise
            info['error']=str(err)
        finally:
            db.execute('RELEASE one_paper')
    return report


def validate_remote(cfg):
    require(re.fullmatch(r'(?:[A-Za-z0-9_][\w.-]*@)?[A-Za-z0-9][a-zA-Z0-9.-]*',cfg['host'])
            and re.fullmatch(r'/[a-zA-Z0-9_./-]+',cfg['directory']) and '..' not in cfg['directory']
            and 1<=int(cfg.get('port',22))<=65535,'远端配置无效')
    return cfg


def remote():
    return validate_remote(json.loads(CONFIG.read_text(encoding='utf-8-sig')))


def package(db,folder_path):
    # Copy only current, visible papers. Never ship the writable admin database.
    target = folder_path/'catalog.sqlite3'
    out = connect(target)
    try:
        with out:
            published = {r[0] for r in db.execute("""SELECT x.course FROM placement x
                JOIN node t ON t.code=x.term JOIN node m ON t.parent=m.code
                JOIN node s ON m.parent=s.code WHERE t.active AND m.active AND s.active""")}
            for row in db.execute('SELECT * FROM node WHERE active=1 ORDER BY code'):
                if row['code'].startswith('C') and row['code'].partition('-')[0] not in published:
                    continue
                if row['bank']:
                    paper = db.execute('SELECT * FROM paper WHERE id=?',(row['bank'],)).fetchone()
                    require(not db.execute('SELECT 1 FROM revision_media WHERE bank_id=? AND version=?',
                                            (paper['id'],paper['version'])).fetchone(),'含图试卷请使用整库备份，旧版静态站点不支持图片')
                    out.execute('INSERT OR IGNORE INTO paper VALUES(?,?,?,?)',tuple(paper))
                    rev = db.execute('SELECT * FROM revision WHERE id=? AND version=?',
                                     (row['bank'],paper['version'])).fetchone()
                    out.execute('INSERT OR IGNORE INTO revision VALUES(?,?,?,?,?)',tuple(rev))
                out.execute('INSERT INTO node VALUES(?,?,?,?,?)',tuple(row))
            for term,course in db.execute('SELECT term,course FROM placement'):
                if course in published and out.execute('SELECT 1 FROM node WHERE code=?',(term,)).fetchone():
                    out.execute('INSERT INTO placement VALUES(?,?)',(term,course))
        count = out.execute('SELECT count(*) FROM paper').fetchone()[0]
        require(count,'没有可发布的套卷')
    finally:
        out.close()
    path = folder_path/('tianan-'+datetime.now().strftime('%Y%m%d-%H%M%S')+'-'+secrets.token_hex(4)+'.zip')
    with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED) as z:
        z.write(target,target.name)
        for name in ('registry.py','grouped_api.py','catalog.html'):
            z.write(HERE/name,name)
    return path,count


def publish(db,send,expected):
    with tempfile.TemporaryDirectory() as tmp:
        db.execute('BEGIN')
        path,count = package(db,Path(tmp))
        db.rollback()
        data = path.read_bytes()
        if not send:
            return data
        cfg = remote()
        require(all(cfg.get(k)==expected.get(k) for k in ('host','port','directory')),
                '服务器设置已更改，请刷新页面')
        dest = cfg['host']+':'+cfg['directory'].rstrip('/')+'/'+path.name
        args = ['scp','-B','-o','StrictHostKeyChecking=yes','-o','ConnectTimeout=12',
                '-P',str(cfg.get('port',22))]
        if cfg.get('identity'):
            args.extend(['-i',str(Path(cfg['identity']).expanduser())])
        result = subprocess.run([*args,str(path),dest],capture_output=True,timeout=180)
        require(result.returncode==0,'上传失败，请检查 SSH 密钥、主机指纹、目录及权限。'+
                result.stderr.decode(errors='replace')[-240:])
        return dict(destination=dest,count=count,sha256=hashlib.sha256(data).hexdigest())


def action(db,op,p,actor=None):
    if op=='scan':
        root = HERE.parent/'00_题库'
        files = []
        total = 0
        for f in sorted(root.rglob('*.md')):
            if f.name=='索引.md' or not f.resolve().is_relative_to(root.resolve()):
                continue
            total += f.stat().st_size
            require(total<=60*1024*1024 and len(files)<1000,'目录过大，请分批选择文件')
            files.append(dict(path=f.relative_to(root).as_posix(),text=f.read_text(encoding='utf-8-sig')))
        require(files,'未找到同项目 00_题库 目录，请使用选择文件夹')
        return dict(files=files)
    if op=='configure':
        cfg = validate_remote(dict(host=p['host'],port=int(p['port']),directory=p['directory']))
        if CONFIG.exists():
            try:
                old = remote()
            except (KeyError,TypeError,ValueError):
                old = {}
            if old.get('identity'):
                cfg['identity'] = old['identity']
        CONFIG.write_text(json.dumps(cfg,indent=2),encoding='utf-8')
        return {}
    if op=='state':
        try:
            cfg = remote() if CONFIG.exists() else None
        except (KeyError,TypeError,ValueError):
            cfg = None
        return dict(nodes=nodes(db),remote={k:cfg.get(k) for k in ('host','port','directory')} if cfg else {})
    if op=='read':
        bank = get(db,p['code'])['bank']
        require(bank,'请选择套卷')
        return json.loads(download(db,bank))
    if op in ('export','upload'):
        return publish(db,op=='upload',p)
    if op in ('preview','import'):
        if 'bundle' in p:
            import media_zip
            identity.require_super(actor)
            rows = media_zip.read_bundle(p)
        else:
            rows = list(parse_files(p['files'],p.get('term',''),p.get('subject','')))
        require(rows,'未找到题库文件')
        db.execute('BEGIN IMMEDIATE')
        try:
            if op=='preview':
                return dict(rows=batch(db,p,rows,False,actor))
            require(p['selected'],'请至少选择一套')
            report = batch(db,p,rows,True,actor)
            count = sum(r.get('status') in ('新增','更新') for r in report)
            require(count==len(p['selected']),'预览已变化，请重新检查')
            db.commit()
            return dict(count=count)
        finally:
            db.rollback()
    with db:
        db.execute('BEGIN IMMEDIATE')
        code = p.get('code','')
        if op=='create':
            return dict(code=folder(db,p['parent'],p['name'],p.get('term',''),source=p.get('source','')))
        if op=='unlink':
            unlink(db,p['parent'],code)
            return {}
        if op=='save':
            return save(db,p['parent'],p['data'],code,p.get('version'),owner=actor['id'] if actor else None,support=p.get('imageSupport')==1)
        parts(code)
        if op in ('delete', 'restore'):
            trash_folder(db, code, op == 'restore')
            return {}
        r = get(db,code)
        if op=='rename':
            require(not r['bank'],'请使用套卷编辑')
            name = label(p['name'])
            require(level(code)==4 or not db.execute("SELECT 1 FROM node WHERE code GLOB 'S*' AND parent IS ? AND name=? AND code<>?",
                                   (r['parent'],name,code)).fetchone(),'同级名称已存在')
            db.execute('UPDATE node SET name=? WHERE code=?',(name,code))
        else:
            raise ValueError('未知操作')
        return {}


def make_server(path,port):
    require(__debug__, '请不要使用 Python -O')
    initialize(path, seed=Path(path).resolve() == bootstrap.DEFAULT_DB.resolve())

    class Handler(BaseHTTPRequestHandler):
        timeout = 30

        def reply(self,data,mime='application/json',status=200):
            body = data if isinstance(data,bytes) else enc(data)
            self.send_response(status)
            self.send_header('Content-Type',mime)
            self.send_header('Content-Length',str(len(body)))
            self.send_header('Cache-Control','no-store')
            self.send_header('X-Content-Type-Options','nosniff')
            self.send_header('Content-Security-Policy',"default-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path not in ASSETS:
                return self.send_error(404)
            file = HERE/ASSETS[self.path]
            self.reply(file.read_bytes(),{'.html':'text/html; charset=utf-8','.js':'text/javascript',
                                           '.css':'text/css'}[file.suffix])

        def do_POST(self):
            upload = self.path=='/admin/image/upload'
            host = self.headers.get('Host')
            if (host!=f'127.0.0.1:{self.server.server_port}' or self.headers.get('Origin')!='http://'+host
                    or self.headers.get_content_type()!=('multipart/form-data' if upload else 'application/json') or not self.path.startswith('/admin/')):
                return self.reply(identity.Problem(1001, '请从本机管理页面操作').body(), status=403)
            db = sqlite3.connect(path,timeout=15)
            db.row_factory = sqlite3.Row
            db.execute('PRAGMA foreign_keys=ON')
            try:
                op = self.path[7:]
                token = self.headers.get('Authorization')
                if op not in ('login', 'logout'):
                    identity.require_super(identity.authorize(db, token))
                length = int(self.headers.get('Content-Length','0'))
                limit = media.LIMIT+4096 if upload else 4096 if op in ('login', 'logout') else 64*1024*1024
                identity.check(0 < length <= limit, 1005, '请求体为空或超过大小限制', 413)
                raw = self.rfile.read(length)
                payload = media.multipart(self.headers,raw) if upload else json.loads(raw)
                identity.check(isinstance(payload, dict))
                if op == 'login':
                    data = identity.authenticate(db, payload, self.client_address[0], admin_only=True)
                    return self.reply(dict(code=0, message='登录成功', data=data))
                if op == 'logout':
                    identity.logout(db, token)
                    return self.reply(dict(code=0, message='已退出登录', data={}))
                # Import requests can take time to arrive. Recheck after reading the body.
                identity.require_super(identity.authorize(db, token))
                if op == 'delete' and level(payload['code']) == 4:
                    require(payload.get('permanent') is True, '请刷新管理页面后确认永久删除科目')
                if op in ('image/upload','image/read','image/discard'):
                    if upload:
                        encoded = media.encode(payload['file'])
                    with db:
                        db.execute('BEGIN IMMEDIATE' if op!='image/read' else 'BEGIN')
                        actor = identity.authorize(db,token)
                        identity.require_super(actor)
                        if upload:
                            media.purge(db)
                            result = media.upload(db,actor,payload,encoded)
                        else:
                            result = media.read(db,actor,'/api/admin/'+op,payload)
                    if isinstance(result,tuple):
                        return self.reply(result[1],result[0])
                    return self.reply(result)
                response = action(db,op,payload,identity.authorize(db,token))
                self.reply(response,'application/zip' if isinstance(response,bytes) else 'application/json')
            except identity.Problem as e:
                self.reply(e.body(), status=e.status)
            except (LookupError,ValueError,AttributeError,TypeError,sqlite3.Error,OSError,subprocess.TimeoutExpired) as e:
                self.reply(dict(code=1001,message=str(e) or '请检查数据',data=None),status=400)
            finally:
                db.close()

    return BoundedHTTP(('127.0.0.1',port),Handler)


def run(path,port,open_browser=False):
    with make_server(path,port) as server:
        print(f'http://127.0.0.1:{server.server_port}/',flush=True)
        if open_browser:
            import webbrowser
            webbrowser.open(f'http://127.0.0.1:{server.server_port}/')
        server.serve_forever()


if __name__=='__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--db',type=Path,default=HERE/'admin.sqlite3')
    parser.add_argument('--port',type=int,default=18770)
    parser.add_argument('--open',action='store_true')
    opt = parser.parse_args()
    run(opt.db,opt.port,opt.open)
