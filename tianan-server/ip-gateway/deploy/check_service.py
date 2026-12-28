"""Read-only live checks and a full login/scope/download test with a throwaway database."""
import argparse
from contextlib import closing
from http.client import HTTPConnection
import json
from pathlib import Path
import secrets
import socket
import ssl
import sys
import tempfile
import threading
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import identity
import mobile
import seed
from registry import require


def request(client, path, body=None, token='', expected=0, proxy=False):
    headers = {'Content-Type': 'application/json'}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if proxy:
        headers['X-Real-IP'] = '192.0.2.9'
    with closing(client) as http:
        http.request('GET' if body is None else 'POST', path, json.dumps(body).encode() if body is not None else None, headers)
        res = http.getresponse()
        obj = json.loads(res.read())
        require(obj['code'] == expected and (res.status == 200) == (expected == 0), 'unexpected code on ' + path)
        require('no-store' in res.getheader('Cache-Control', ''), 'caching permitted on ' + path)
        return obj['data']


def rehearsal(source):
    from PIL import Image, features
    import io
    import media
    require(features.check('webp'), 'Pillow requires WebP support')
    for fmt in ('PNG','JPEG','WEBP'):
        buf = io.BytesIO()
        Image.new('RGB',(32,16),'white').save(buf,fmt)
        require(media.encode(buf.getvalue())[2:]==(32,16),'Image codec unavailable: '+fmt)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / 'test.sqlite3'
        print('Seed verified', seed.seed(source, path))
        mobile.initialize(path)
        user = {'username': 'qa_' + secrets.token_hex(8), 'passwordHash': secrets.token_hex(32)}
        operator = dict(user, username='qa_' + secrets.token_hex(8), passwordHash=secrets.token_hex(32))
        with closing(mobile.connection(path)) as db, db:
            identity.create(db, operator['username'], operator['passwordHash'], 'admin')
        with mobile.make_server(path, 0, behind_proxy=True) as server:
            server.RequestHandlerClass.log_request = lambda *a: None
            thread = threading.Thread(target=server.serve_forever, args=(.03,), daemon=True)
            thread.start()

            def call(path, body=None, token='', expected=0):
                return request(HTTPConnection(*server.server_address, timeout=8), '/api/' + path,
                               body or {}, token, expected, proxy=True)

            try:
                call('account/login', user, expected=2001)
                student = call('account/register', user)['token']
                call('account/login', dict(user, passwordHash=secrets.token_hex(32)), expected=2002)
                me = call('account/me', token=student)
                school = me['schools'][0]
                call('account/select', dict(school=school['code'], major=school['majors'][0]['code']), student)
                courses = call('catalog', token=student)['courses']
                items = [b for c in courses for b in c['banks']]
                total = 0
                for item in items:
                    data = {k: item[k] for k in ('id', 'code', 'version')}
                    bank = call('banks/open', data, student)['bank']
                    total += len(bank['questions'])
                    cached = dict(data, cachedVersion=item['version'])
                    require(call('banks/open', cached, student)['unchanged'], 'cache miss')
                require((len(courses), len(items), total) == (9, 43, 843), 'download totals mismatch')
                qid = bank['questions'][0]['id']
                ref = dict(data, qid=qid)
                for kind in ('wrong', 'favorite'):
                    call('banks/mark', dict(data, questions=[qid], kind=kind, enabled=True), student)
                require(len(call('banks/list', token=student)['items']) == 2, 'collection sync failed')
                call('banks/publish', dict(ref, content='测试'), student)
                comment = call('banks/comments', dict(ref, page=0), student)['items'][0]
                call('banks/like', dict(ref, comment=comment['id'], enabled=True), student)
                require(call('banks/comments', dict(ref, page=0), student)['items'][0]['likes'] == 1,
                        'comment vote failed')
                for op in ('user', 'users', 'registration', 'save', 'parse', 'library', 'paper'):
                    call('admin/' + op, token=student, expected=3001)
                master = call('account/login', operator)['token']
                call('account/select', dict(school=school['code'], major=school['majors'][0]['code']), master)
                target = dict(ref, comment=comment['id'])
                call('banks/reply', dict(target, content='reply'), student)
                call('banks/deletecomment', target, student, expected=3001)
                replies = call('banks/comments', dict(ref, page=0), master)['items']
                require(len(replies) == 2 and replies[1]['replyAuthor'] == user['username'], 'reply failed')
                roots = call('banks/threads', dict(ref, page=0), master)['items']
                children = call('banks/replies', dict(target, before=0), student)['items']
                require(len(roots) == 1 and roots[0]['replyCount'] == 1 and len(children) == 1
                        and children[0]['parentId'] == comment['id'], 'thread grouping failed')
                call('banks/deletecomment', target, master)
                replies = call('banks/comments', dict(ref, page=0), student)['items']
                require(len(replies) == 1 and replies[0]['isReply'] and replies[0]['replyPreview'] is None,
                        'delete or reply retention failed')
                query = dict(query=user['username'], page=0)
                uid = me['user']['id']
                require(call('admin/users', query, master)['recent'][uid] == [], 'download counted as practice')
                started = int(time.time() * 1000) - 10000
                report = dict(major=school['majors'][0]['code'], items=[dict(data, at=started)])
                call('banks/practice', report, student)
                call('banks/practice', report, student)
                page = call('admin/users', query, master)
                require(page['recent'][uid] == [dict(bank=data['id'], course=courses[-1]['name'],
                        title=item['title'], at=started)], 'recent practice lookup or deduplication failed')
                edit = page['users'][0]
                edit.pop('created')
                edit['visible'] = [cached['code']]
                edit['practice'] = []
                call('admin/user', edit, master)
                call('banks/open', cached, student, expected=4002)
                call('banks/practice', dict(report, items=[dict(data, at=started+1)]), student)
                require(call('admin/users', query, master)['recent'] == page['recent'],
                        'revoked practice permission ignored')
                print('Recent practice verified: account scope, start, deduplication and revoked permission')
                filtered = call('catalog', token=student)['courses']
                require(len(filtered) == 1 and len(filtered[0]['banks']) == 1, 'scope filtering failed')
                # Only the disposable rehearsal database is used for deletion.
                remove = dict(parent=courses[-1]['code'], code=item['code'], version=item['version'], confirm=True)
                call('admin/paper/delete', remove, student, expected=3001)
                call('admin/paper/delete', dict(remove, version='stale'), master, expected=4003)
                call('admin/paper/delete', remove, master)
                call('admin/paper', dict(code=item['code']), master, expected=4001)
                require(not call('admin/library', token=master)['trash'], 'deleted paper entered trash')
                print('Paper deletion verified on disposable database: permissions, version and permanent removal')
                call('account/logout', token=student)
                call('account/me', token=student, expected=2006)
                call('account/logout', token=master)
                print('Isolated HTTPS upstream checks passed, 43 downloads and 43 cache validations')
            finally:
                server.shutdown()
                thread.join()


def live(addr, port, issuer, localhost):
    ctx = ssl.create_default_context(cafile=str(issuer))
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2

    def connection():
        conn = HTTPConnection(addr, port=port, timeout=8)
        sock = socket.create_connection(('127.0.0.1' if localhost else addr, port), timeout=8)
        conn.sock = ctx.wrap_socket(sock, server_hostname=addr)
        return conn

    require(request(connection(), '/healthz') == {}, 'health check failed')
    for route in ['account/me', 'catalog', 'admin/users', 'admin/save', 'admin/paper/delete', 'banks/open',
                  'banks/list', 'banks/mark', 'banks/comments', 'banks/publish', 'banks/like',
                  'banks/reply', 'banks/deletecomment', 'banks/threads', 'banks/replies', 'banks/practice']:
        request(connection(), '/api/' + route, {}, expected=2005)
    request(connection(), '/api/account/login', dict(username='probe_' + secrets.token_hex(8),
                                                      passwordHash=secrets.token_hex(32)), expected=2001)
    for route in ('/api/v1/catalog', '/api/v2/catalog', '/admin/state'):
        request(connection(), route, expected=1004)
    print('HTTPS verified: authentication required, unknown account distinguished, no public catalog or console')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rehearse', type=Path, help='Validated banks.json, writes only to a temporary directory')
    parser.add_argument('--issuer', type=Path)
    parser.add_argument('--address', default='api.example.invalid')
    parser.add_argument('--port', type=int, default=8766)
    parser.add_argument('--loopback', action='store_true')
    args = parser.parse_args()
    if args.rehearse:
        rehearsal(args.rehearse)
    elif args.issuer:
        for i in range(3):
            try:
                live(args.address, args.port, args.issuer, args.loopback)
                break
            except OSError:
                if i == 2:
                    raise
                time.sleep(1)
    else:
        parser.error('specify --rehearse or --issuer')
