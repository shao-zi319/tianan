"""Immutable, authenticated stem images. Binary payloads stay outside revision JSON."""
from hashlib import sha256
from io import BytesIO
import re
import secrets
import time
from threading import BoundedSemaphore

from identity import check, fields, require_admin, Problem

LIMIT = 2 * 1024 * 1024
BUDGET = 50 * 1024 * 1024
SLOTS = BoundedSemaphore(2)
UPLOAD = '/api/admin/image/upload'
READ = '/api/admin/image/read'
DROP = '/api/admin/image/discard'
STUDENT = '/api/banks/image'


def initialize(db):
    db.executescript("""
    CREATE TABLE IF NOT EXISTS media_asset(
      id TEXT PRIMARY KEY, sha256 TEXT NOT NULL UNIQUE, mime TEXT NOT NULL,
      width INTEGER NOT NULL, height INTEGER NOT NULL, size INTEGER NOT NULL,
      content BLOB NOT NULL, created_at INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS revision_media(
      bank_id TEXT, version TEXT, question_id TEXT, position TEXT, sort_order INTEGER,
      asset_id TEXT NOT NULL REFERENCES media_asset(id),
      PRIMARY KEY(bank_id,version,question_id,position,sort_order),
      FOREIGN KEY(bank_id,version) REFERENCES revision(id,version) ON DELETE CASCADE);
    CREATE INDEX IF NOT EXISTS media_refs ON revision_media(asset_id,bank_id,version);
    CREATE TABLE IF NOT EXISTS media_pending(
      uid TEXT, parent TEXT, target TEXT, asset_id TEXT REFERENCES media_asset(id), expires INTEGER,
      PRIMARY KEY(uid,parent,target,asset_id));
    CREATE INDEX IF NOT EXISTS media_expiry ON media_pending(asset_id,expires);
    """)


def purge(db):
    db.execute('DELETE FROM media_pending WHERE expires<=?', (int(time.time()),))
    db.execute("""DELETE FROM media_asset WHERE NOT EXISTS
        (SELECT 1 FROM revision_media WHERE asset_id=media_asset.id) AND NOT EXISTS
        (SELECT 1 FROM media_pending WHERE asset_id=media_asset.id)""")


def multipart(headers, raw):
    # Only the three fields emitted by the clients. Never interpret filenames or nested parts.
    boundary = headers.get_boundary() or ''
    check(re.fullmatch('[A-Za-z0-9_-]{8,100}', boundary))
    marker = b'--' + boundary.encode('ascii')
    check(raw.startswith(marker+b'\r\n') and raw.endswith((marker+b'--\r\n',marker+b'--')))
    check(raw.count(marker) in (3,4))
    result = {}
    for part in raw.split(marker)[1:-1]:
        head, sep, data = part.partition(b'\r\n\r\n')
        check(sep and len(head)<1024 and data.endswith(b'\r\n'))
        match = re.search(rb'(?im)^Content-Disposition: *form-data; *name="(parent|code|file)"', head)
        check(match)
        name = match[1].decode()
        check(name not in result and (name=='file' or len(data)<=64))
        result[name] = data[:-2] if name=='file' else data[:-2].decode('ascii')
    return result


def encode(raw):
    try:
        from PIL import Image, ImageOps
    except ImportError as exc:
        raise Problem(5001,'服务端未安装图片处理组件',503) from exc
    check(isinstance(raw,bytes) and 0<len(raw)<=LIMIT,1005,'图片必须在 2 MiB 以内',413)
    check(SLOTS.acquire(False),2007,'图片处理繁忙，请稍后重试',429)
    try:
        with Image.open(BytesIO(raw), formats=['JPEG','PNG','WEBP']) as src:
            check(src.width*src.height<=16000000 and not getattr(src,'is_animated',False),
                  4004,'仅支持 1600 万像素以内的静态图片',422)
            src.thumbnail((2048,2048),Image.Resampling.LANCZOS)
            pic = ImageOps.exif_transpose(src).convert('RGBA' if ('A' in src.getbands() or 'transparency' in src.info) else 'RGB')
            pic.info.clear()
            for step in range(4):
                out = BytesIO()
                png = pic.mode=='RGBA' or src.format=='PNG' and step==0
                if png:
                    pic.save(out,'PNG')
                else:
                    pic.save(out,'JPEG',quality=92,subsampling=0)
                if out.tell()<=LIMIT:
                    return out.getvalue(), 'image/png' if png else 'image/jpeg', pic.width, pic.height
                pic.thumbnail((1536-step*384,1536-step*384),Image.Resampling.LANCZOS)
            raise Problem(1005,'请缩小图片后重试',413)
    except (OSError,ValueError,SyntaxError,Image.DecompressionBombError) as exc:
        raise Problem(4004,'请选择有效的 PNG、JPEG 或 WebP 静态图',422) from exc
    finally:
        SLOTS.release()


def scope(db, actor, p, write=True):
    import library
    require_admin(actor)
    parent, code = p['parent'], p.get('code','')
    library.access_course(db,actor,parent,write)
    check(db.execute("SELECT 1 FROM node WHERE code=? AND active=1",(parent,)).fetchone(),4001,'课程不存在',404)
    row = library.location(db,code) if code else None
    check(isinstance(code,str) and (not code or row and row['parent']==parent),4001,'试卷不存在',404)
    if row and write:
        library.require_bank_write(db,actor,row['id'])
    return row


def upload(db, actor, p, encoded):
    fields(p,['parent','file'],['code'])
    scope(db,actor,p)
    data,mime,w,h = encoded
    digest = sha256(data).hexdigest()
    now = int(time.time())
    key = (actor['id'],p['parent'],p.get('code',''))
    db.execute('INSERT OR IGNORE INTO media_asset VALUES(?,?,?,?,?,?,?,?)',
               ('img_'+secrets.token_hex(16),digest,mime,w,h,len(data),data,now))
    info = dict(db.execute('SELECT id,sha256,mime,width,height,size FROM media_asset WHERE sha256=?',(digest,)).fetchone())
    db.execute('INSERT OR REPLACE INTO media_pending VALUES(?,?,?,?,?)',(*key,info['id'],now+86400))
    used = db.execute("""SELECT SUM(size) FROM media_pending p JOIN media_asset a ON a.id=p.asset_id
                       WHERE uid=? AND expires>?""",(actor['id'],now)).fetchone()[0]
    check(used<=4*BUDGET,1005,'待发布图片超过 200 MiB，请先发布或清理',413)
    return info


def linked(db,row,aid):
    return row and db.execute('SELECT 1 FROM revision_media WHERE bank_id=? AND version=? AND asset_id=?',
                               (row['id'],row['version'],aid)).fetchone()


def permitted(db,uid,parent,code,row,aid):
    check(isinstance(aid,str) and (linked(db,row,aid) or db.execute(
        'SELECT 1 FROM media_pending WHERE uid=? AND parent=? AND target=? AND asset_id=? AND expires>?',
        (uid,parent,code,aid,int(time.time()))).fetchone()),4001,'图片不存在或已过期，请重新上传',404)


def read(db,actor,path,p):
    import library
    aid = p['imageId']
    check(isinstance(aid,str))
    if path==STUDENT:
        fields(p,['code','id','version','imageId'])
        row = library.practice_bank(db,actor,p)
        check(linked(db,row,aid),4001,'图片不属于此版本',404)
    else:
        fields(p,['parent','imageId'],['code'])
        row = scope(db,actor,p,False)
        key = (actor['id'],p['parent'],p.get('code',''))
        if path==DROP:
            db.execute('DELETE FROM media_pending WHERE uid=? AND parent=? AND target=? AND asset_id=?',(*key,aid))
            return {}
        permitted(db,*key,row,aid)
    return tuple(db.execute('SELECT mime,content FROM media_asset WHERE id=?',(aid,)).fetchone())


def require_support(db,row,supported):
    if row and not supported:
        check(not db.execute('SELECT 1 FROM revision_media WHERE bank_id=? AND version=?',
                             (row['id'],row['version'])).fetchone(),4004,'此套卷包含题干图片，请升级题岸后再打开',409)


def validate(q):
    images = q.get('stemImages',[])
    if not isinstance(images,list) or len(images)>6 or any(not isinstance(a,dict) or
            not isinstance(a.get('id'),str) or not re.fullmatch('img_[a-f0-9]{32}',a['id']) for a in images):
        raise ValueError('每道题最多 6 张有效图片')
    if not images:
        q.pop('stemImages',None)
    tokens = re.findall(r'\{\{img:([^}]*)\}\}',q['stem'])
    if len(tokens)>6 or len(tokens)!=q['stem'].count('{{img:') or any(t not in [str(i+1) for i in range(len(images))] for t in tokens):
        raise ValueError('图片标记最多 6 个，编号须对应已上传的题图')


def prepare(db,questions,uid,parent,code,row):
    assets = {}
    for q in questions:
        validate(q)
        for i,a in enumerate(q.get('stemImages',[])):
            aid = a['id']
            if aid not in assets:
                permitted(db,uid,parent,code,row,aid)
                assets[aid] = dict(db.execute('SELECT id,sha256,mime,width,height,size FROM media_asset WHERE id=?',
                                               (aid,)).fetchone())
            alt = a.get('alt','')
            check(isinstance(alt,str) and len(alt)<=120)
            q['stemImages'][i] = dict(assets[aid],alt=alt) if alt else assets[aid]
    check(sum(a['size'] for a in assets.values())<=BUDGET,1005,'套卷图片总量超过 50 MiB',413)
    db.executemany('DELETE FROM media_pending WHERE uid=? AND parent=? AND target=? AND asset_id=?',
                   ((uid,parent,code,k) for k in assets))


def bind(db,bid,version,questions):
    db.executemany("INSERT OR IGNORE INTO revision_media VALUES(?,?,?,'stem',?,?)",
        ((bid,version,q['id'],i,a['id']) for q in questions for i,a in enumerate(q.get('stemImages',[]))))
