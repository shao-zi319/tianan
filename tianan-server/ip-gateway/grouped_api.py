"""Tianan read-only grouped gateway and release packager (stdlib only)."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from socketserver import ThreadingMixIn
import argparse, hashlib, json, os, re, threading, zipfile
from pathlib import Path
from urllib.parse import urlsplit

OLD_ID=re.compile(r'chemeng_2526s1_(ch01|ch02|ch03_04|ch06|ch07|midterm)')
NEW_ID=re.compile(r'(pharm_engineering|pharm_regulation|pharm_english|natural_medicinal_chem|natural_medicinal_lab|drug_delivery)_2526s2_[a-f0-9]{10}')
ROUTE=re.compile(r'/api/v1/banks/([A-Za-z0-9_-]{1,100})/download')
TYPES={'chapter','assessment','other'}
CODES_FILE = Path(__file__).with_name('catalog-codes.local.json')
if not CODES_FILE.is_file():
    CODES_FILE = Path(__file__).with_name('catalog-codes.json')
ARCHIVE_NAME = re.compile(r'((?:[0-9]{6}_)+)(?![0-9]{6}_)(.+)')
# Only needed to migrate pre-code snapshots. New courses carry their codes in the name.
LEGACY_COURSES = {
    'chemical_engineering': '050102_化工原理',
    'pharm_engineering': '060101_药物制剂工程',
    'pharm_regulation': '060102_药事管理学',
    'pharm_english': '060103_专业英语',
    'natural_medicinal_chem': '060104_天然药物化学',
    'natural_medicinal_lab': '060105_天然药物化学实验',
    'drug_delivery': '060106_现代给药系统专论',
    'pharm_analysis_2627s1': '070101_药物分析',
    'xi_gai_2627s1': '070102_习概',
}
def enc(x): return json.dumps(x,ensure_ascii=False,separators=(',',':')).encode('utf-8')
def read(p): return json.loads(Path(p).read_text(encoding='utf-8-sig'))

def code_labels(entries):
    labels = {}
    for entry in entries:
        code, name = entry['code'], entry['name']
        if not isinstance(code, str) or not re.fullmatch(r'[0-9]{2}', code) or code == '00' or code in labels:
            raise ValueError('Invalid or duplicate category code: ' + str(code))
        if not isinstance(name, str) or not name.strip() or name != name.strip():
            raise ValueError('Invalid category label: ' + code)
        labels[code] = name
    if not labels:
        raise ValueError('Empty category list')
    return labels


def archive_rows(rows, codes):
    """Assign each course one archive name. A shared course still has one copy of every paper."""
    if codes['schemaVersion'] != 1:
        raise ValueError('Unsupported catalog code schema')
    semesters = code_labels(codes['semesters'])
    majors = code_labels(codes['majors'])
    courses = {}
    owners = {}
    result = []
    for bank in rows:
        subject_id = bank['subjectId']
        name = bank['subjectName']
        if not isinstance(subject_id, str) or not subject_id.strip() or not isinstance(name, str):
            raise ValueError('Invalid course identity')
        if not ARCHIVE_NAME.fullmatch(name) and subject_id in LEGACY_COURSES:
            archived = LEGACY_COURSES[subject_id]
            plain = archived.split('_', 1)[1]
            if name not in (plain, '2026-2027第一学期-' + plain):
                raise ValueError('Unexpected legacy course: ' + name)
            name = archived
        match = ARCHIVE_NAME.fullmatch(name)
        if not match or not match[2].strip() or match[2] != match[2].strip() or re.match(
                r'[0-9]{4}[-–—][0-9]{4}\s*第[一二12]学期[-–—_]', match[2]):
            raise ValueError('Expected a six-digit course prefix: ' + name)
        if courses.setdefault(subject_id, name) != name:
            raise ValueError('Inconsistent name for ' + subject_id)
        memberships = set()
        for code in match[1][:-1].split('_'):
            if code[:2] not in semesters or code[2:4] not in majors or code[4:] == '00':
                raise ValueError('Unknown semester, major or course number: ' + code)
            if code[:4] in memberships or owners.setdefault(code, subject_id) != subject_id:
                raise ValueError('Duplicate course assignment: ' + code)
            memberships.add(code[:4])
        result.append(dict(bank, subjectName=name))
    return result

def validated(q):
    typ=q['type']
    if not q['stem'] or not re.fullmatch(r'[A-Za-z0-9_-]{1,100}',q['id']): raise ValueError('invalid question identity')
    if typ in ('fill','short'):
        if q['options'] or q['answer'] or not isinstance(q.get('reference'),str): raise ValueError('invalid free response')
    elif typ in ('judge','single','multiple'):
        opts=q['options']; a=q['answer']
        if not 2<=len(opts)<=26 or any(not isinstance(x,str) or not x.strip() for x in opts): raise ValueError('invalid options')
        if typ=='judge' and len(opts)!=2: raise ValueError('invalid judgment')
        if not a or len(set(a))!=len(a) or (typ!='multiple' and len(a)!=1): raise ValueError('invalid keys')
        if not all(isinstance(v,str) and len(v)==1 and 0<=ord(v)-65<len(opts) for v in a): raise ValueError('key outside options')
    else: raise ValueError('invalid type')
    return q

def prepare(first, second):
    old,new=read(first),read(second)
    subjects={s['id']:s['name'] for s in old['subjects']+new['subjects']}
    result=[]; ids=set()
    for b in old['banks']+new['banks']:
        bid=b['id']; legacy=bool(OLD_ID.fullmatch(bid)); next_term=NEW_ID.fullmatch(bid)
        if not legacy and not next_term: continue
        if bid in ids: raise ValueError('duplicate bank')
        if b.get('published') is not True or b.get('price')!=0 or b.get('access','public')!='public': continue
        if not legacy and b['subject']!=next_term[1]: raise ValueError('wrong subject')
        qs=[]
        for q in b['questions']:
            item={k:q[k] for k in ('id','type','stem','options','answer','analysis')}
            for key in ('reference','answerSource'):
                if not legacy and key in q: item[key]=q[key]
            qs.append(validated(item))
        if not 1<=len(qs)<=500 or len({q['id'] for q in qs})!=len(qs): raise ValueError('invalid bank size')
        meta={'id':bid,'title':b['title'],'desc':b.get('desc',''),'count':len(qs),'access':'public'}
        meta['version']=hashlib.sha256(enc([meta,qs])).hexdigest()[:24]
        kind=b.get('sectionType','chapter' if '_ch' in bid else 'assessment')
        if kind not in TYPES: raise ValueError('invalid section type')
        m=re.search(r'_ch(\d+)',bid)
        order=b.get('order',100*int(m[1]) if m else 12000)
        meta.update(subjectId=b['subject'],subjectName=subjects[b['subject']],sectionType=kind,sectionTitle=b['title'],order=order)
        result.append(dict(meta,questions=qs));ids.add(bid)
    assert len(result)==30 and sum(r['count'] for r in result)==412 and len({r['subjectId'] for r in result})==7
    return result

def make_routes(rows, codes=None):
    codes = read(CODES_FILE) if codes is None else codes
    codes = {key: codes[key] for key in ('schemaVersion', 'semesters', 'majors')}
    rows = archive_rows(rows, codes)
    groups = {}
    legacy = []
    routes = {}
    version = hashlib.sha256(enc(codes)).hexdigest()[:24]
    routes['/api/v1/catalog-codes.json'] = enc(dict(codes, version=version))
    for bank in rows:
        path = f"/api/v1/banks/{bank['id']}/download"
        if bank.get('access') != 'public' or not ROUTE.fullmatch(path) or path in routes:
            raise ValueError('Invalid or duplicate public bank: ' + bank['id'])
        if not bank['questions'] or bank['count'] != len(bank['questions']):
            raise ValueError('Invalid question count: ' + bank['id'])
        for question in bank['questions']:
            validated(question)
        archive_name = bank['subjectName']
        title = ARCHIVE_NAME.fullmatch(archive_name)[2]
        group = groups.setdefault(bank['subjectId'], dict(
            id=bank['subjectId'], title=title, archiveName=archive_name, banks=[]))
        # Old clients read title/subjectName directly. Keep identifiers and question versions stable.
        public = dict(bank, subjectName=title)
        meta = {k: v for k, v in public.items() if k != 'questions'}
        group['banks'].append(meta)
        if OLD_ID.fullmatch(bank['id']):
            legacy.append(meta)
        body = enc({'bank': public})
        if len(body) > 450_000:
            raise ValueError('bank exceeds size limit')
        routes[path] = body
    for group in groups.values():
        group['banks'].sort(key=lambda b: (b['order'], b['title'], b['id']))
        group['bankCount'] = len(group['banks'])
        group['questionCount'] = sum(b['count'] for b in group['banks'])
    routes['/api/v1/catalog'] = enc(dict(schemaVersion=3, codesVersion=version,
                                         subjects=list(groups.values()), banks=legacy))
    routes['/healthz'] = enc(dict(status='ok', banks=len(rows), subjects=len(groups),
                                   questions=sum(b['count'] for b in rows)))
    return routes

class BoundedHTTP(ThreadingMixIn, HTTPServer):
    daemon_threads=True
    request_queue_size=24
    slots=threading.BoundedSemaphore(12)
    def process_request(self,request,address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request);return
        try: super().process_request(request,address)
        except Exception:
            self.slots.release();raise
    def process_request_thread(self,request,address):
        try: super().process_request_thread(request,address)
        finally: self.slots.release()

def serve(input, bind, port, codes_file=CODES_FILE):
    routes=make_routes(read(input), read(codes_file))
    class Handler(BaseHTTPRequestHandler):
        def setup(self):
            self.request.settimeout(4)
            super().setup()
        def do_GET(self): self.reply(False)
        def do_HEAD(self): self.reply(True)
        def do_POST(self): self.send_error(405)
        def reply(self,head):
            try: path=urlsplit(self.path).path
            except ValueError: self.send_error(400);return
            body=routes.get(path)
            if body is None: self.send_error(404);return
            self.send_response(200)
            self.send_header('Content-Type','application/json; charset=utf-8')
            self.send_header('Content-Length',str(len(body)))
            self.send_header('Cache-Control','no-store')
            self.end_headers()
            if not head: self.wfile.write(body)
    with BoundedHTTP((bind,port),Handler) as server:
        server.serve_forever()

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--input',default=str(Path(__file__).with_name('banks.json')))
    p.add_argument('--bind',default=os.getenv('TIANAN_PUBLIC_BIND','127.0.0.1'))
    p.add_argument('--port',type=int,default=8766)
    p.add_argument('--codes', default=str(CODES_FILE))
    p.add_argument('--pack',nargs=3,metavar=('TERM1','TERM2','ZIP'))
    p.add_argument('--finals', type=Path, help='Include the selected 13 final papers when packing')
    a=p.parse_args()
    if a.finals and not a.pack:
        p.error('--finals requires --pack')
    if a.pack:
        old,new,out=a.pack
        codes = read(a.codes)
        rows = prepare(old, new)
        if a.finals:
            from import_finals import load_finals
            rows.extend(load_finals(a.finals))
        rows = archive_rows(rows, codes)
        routes = make_routes(rows, codes)
        assert len(routes) == len(rows) + 3
        with zipfile.ZipFile(out,'w',compression=zipfile.ZIP_DEFLATED) as z:
            code=Path(__file__).read_bytes()
            z.writestr('api.py',code)
            z.writestr('banks.json',enc(rows))
            z.writestr('catalog-codes.json', enc(codes))
        print(routes['/healthz'].decode(), 'release size', Path(out).stat().st_size)
    else:
        serve(a.input,a.bind,a.port,a.codes)
