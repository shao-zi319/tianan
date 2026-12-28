"""Exercise the real HTTP handlers and an isolated registry, including cache and session revocation."""
import contextlib
import hashlib
from http.client import HTTPConnection
import io
import json
from pathlib import Path
import sys
import tempfile
import threading
import unittest
import zipfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'ip-gateway'))
import admin
import bootstrap
import identity
import library
import mobile
import registry


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


PASSWORD = digest('a 测试密钥 1234')
AUTH = dict(username='student', passwordHash=PASSWORD)


class MobileTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / 'test.sqlite3'
        admin.initialize(self.path)
        self.db = mobile.connection(self.path)
        self.addCleanup(self.db.close)
        # Make fixtures fast. Storage parameters and real catalog are verified separately.
        work = patch.object(identity, 'ROUNDS', 2000)
        work.start()
        self.addCleanup(work.stop)
        self.paper = registry.read(registry.HERE / 'paper.example.json')
        with self.db:
            self.school = admin.folder(self.db, '', '示例大学')
            self.major = admin.folder(self.db, self.school, '示例专业')
            term = admin.folder(self.db, self.major, '', 'T20261')
            self.course = admin.folder(self.db, term, '药物分析')
            other = admin.folder(self.db, term, '习概')
            self.alt_school = admin.folder(self.db, '', '第二大学')
            self.alt_major = admin.folder(self.db, self.alt_school, '其他专业')
            alt_term = admin.folder(self.db, self.alt_major, '', 'T20261')
            self.alt_course = admin.folder(self.db, alt_term, '其他院校课程')
        mobile.initialize(self.path)
        self.banks = [admin.action(self.db, 'save', dict(parent=c, data=dict(self.paper, title='试卷' + str(i))))
                      for i, c in enumerate([self.course, self.course, other, self.alt_course])]
        with self.db:
            operator = identity.create(self.db, 'operator', PASSWORD, 'admin')
            self.operator = identity.issue(self.db, operator['id'])
        self.enterContext(patch.object(mobile.Handler, 'log_request', lambda *a: None))
        self.server = mobile.make_server(self.path, 0)
        thread = threading.Thread(target=self.server.serve_forever, args=(0.02,), daemon=True)
        thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        registration = self.call('account/register', AUTH)
        self.token = registration['token']
        self.uid = registration['user']['id']

    def call(self, path, data=None, token=None, code=0, status=None):
        headers = {'Content-Type': 'application/json'}
        if token:
            headers['Authorization'] = 'Bearer ' + token
        body = data if isinstance(data, bytes) else json.dumps(data if data is not None else {}).encode()
        with contextlib.closing(HTTPConnection(*self.server.server_address, timeout=4)) as http:
            http.request('POST', '/api/' + path, body, headers)
            response = http.getresponse()
            self.assertEqual(response.getheader('Cache-Control'), 'no-store')
            obj = json.loads(response.read())
            self.assertEqual(obj['code'], code, (path, obj))
            self.assertEqual(response.status, status or (200 if not code else 400), path)
            self.assertEqual(set(obj), {'code', 'message', 'data'})
            self.assertTrue(obj['message'])
            if code:
                self.assertIsNone(obj['data'])
            return obj['data']

    def choose(self):
        return self.call('account/select', dict(school=self.school, major=self.major), self.token)

    def edit(self, **changes):
        user = self.call('admin/users', dict(page=0, query='student'), self.operator)['users'][0]
        user.pop('created')
        return dict(user, **changes)

    def open(self, i, **changes):
        return dict({k: self.banks[i][k] for k in ['code', 'id', 'version']}, **changes)

    def test_recent_practice_order_limit_and_cleanup(self):
        self.choose()
        def recent():
            return self.call('admin/users', dict(query='student', page=0), self.operator)['recent'][self.uid]
        self.call('banks/open', self.open(0), self.token)
        self.assertEqual(recent(), [])
        for i in range(3):
            self.banks.append(admin.action(self.db, 'save', dict(parent=self.course,
                data=dict(self.paper, title='模拟卷' + str(i)))))
        def record(*items):
            self.call('banks/practice', dict(major=self.major, items=items), self.token)
        record(self.open(0, at=10), self.open(1, at=20), self.open(2, at=30))
        record(self.open(4, at=40), self.open(5, at=50), self.open(6, at=60))
        record(self.open(1, at=70))
        record(self.open(1, at=15), self.open(0, at=10))
        self.assertEqual([r['at'] for r in recent()], [70,60,50,40,30])
        self.assertEqual(recent()[0], dict(bank=self.banks[1]['id'], title='试卷1', course='药物分析', at=70))
        self.assertNotIn('recent', self.call('account/me', token=self.token)['user'])
        self.assertEqual(self.call('admin/users', dict(query='operator', page=0), self.operator)['recent'].get(self.uid), None)
        self.assertEqual(self.call('admin/users', dict(query='', page=1), self.operator)['recent'], {})
        self.call('admin/user/delete', dict(id=self.uid, revision=self.edit()['revision'], confirm=True), self.operator)
        self.assertFalse(self.db.execute('SELECT 1 FROM recent_practice').fetchall())

    def test_recent_practice_scope_and_validation(self):
        self.choose()
        payload = dict(major=self.major, items=[self.open(0, at=100)])
        query = dict(page=0, query='student')
        self.call('banks/practice', payload, code=2005, status=401)
        self.call('banks/practice', dict(payload, uid=self.uid), self.token, 1001)
        self.call('banks/practice', dict(payload, major=self.alt_major), self.token, 3003, 409)
        for invalid in [[], [self.open(0, at=True)], [self.open(0, at=1, score=100)], payload['items']*6]:
            self.call('banks/practice', dict(payload, items=invalid), self.token, 1001)
        self.call('admin/user', self.edit(practice=[self.banks[0]['code']]), self.operator)
        self.call('banks/practice', dict(payload, items=[
            self.open(0, at=100), self.open(0, at=200, version='old'),
            self.open(1, at=300), self.open(3, at=400)]), self.token)
        self.call('admin/users', query, self.token, 3001, 403)
        def manager(name, role, major):
            with self.db:
                uid = identity.create(self.db, name, PASSWORD, role)['id']
                self.db.execute('UPDATE account SET major=? WHERE id=?', (major, uid))
                return identity.issue(self.db, uid)
        local = manager('campus', 'school_admin', self.major)
        remote = manager('remote', 'school_admin', self.alt_major)
        self.call('admin/users', query, manager('editor', 'bank_admin', self.major), 3004, 403)
        self.assertEqual([r['at'] for r in self.call('admin/users', query, local)['recent'][self.uid]], [100])
        self.assertEqual(self.call('admin/users', query, remote)['recent'], {})
        self.call('admin/user', self.edit(school=self.alt_school, major=self.alt_major, practice=[]), self.operator)
        self.assertEqual(self.call('admin/users', query, remote)['recent'], {self.uid: []})
        self.assertEqual(self.call('admin/users', query, local)['recent'], {})
        self.assertEqual(len(self.call('admin/users', query, self.operator)['recent'][self.uid]), 1)

    def test_authentication_and_strict_request_schema(self):
        self.call('account/login', dict(AUTH, username='unknown'), code=2001, status=404)
        self.call('account/login', dict(AUTH, passwordHash=digest('incorrect')), code=2002, status=401)
        self.call('account/register', dict(AUTH, username='Student'), code=2003, status=409)
        self.call('account/login', dict(AUTH, passwordHash='plaintext'), code=1003)
        self.call('account/register', dict(AUTH, username='root', role='admin'), code=1001)
        self.call('account/register', dict(AUTH, username='admin'), code=2003, status=409)
        self.call('account/register', dict(AUTH, password='plaintext'), code=1001)
        self.call('account/login', dict(phone='00000000000', code='000000'), code=1001)
        self.call('account/login', b'{}x', code=1001)
        for path in ['account/me', 'catalog', 'banks/open', 'admin/users', 'admin/save']:
            self.call(path, code=2005, status=401)
        self.call('account/send', {}, self.token, 1004, 404)
        me = self.call('account/me', token=self.token)
        self.assertEqual(me['user']['role'], 'user')
        self.assertEqual(me['schools'][0]['majors'], [dict(code=self.major, name='示例专业')])
        self.assertEqual(len(me['schools']), 2)
        rows = self.db.execute('SELECT * FROM account').fetchall()
        self.assertNotEqual(rows[0]['salt'], rows[1]['salt'])
        self.assertNotEqual(rows[0]['verifier'], rows[1]['verifier'])
        self.assertNotIn(PASSWORD.encode(), self.path.read_bytes())
        self.assertNotIn(bytes.fromhex(PASSWORD), self.path.read_bytes())
        self.assertNotIn(self.token.encode(), self.path.read_bytes())
        self.call('account/logout', token=self.token)
        self.call('account/me', token=self.token, code=2006, status=401)
        new = self.call('account/login', dict(AUTH, username='Student'))
        self.assertEqual(new['user']['id'], self.uid)
        with self.db:
            self.db.execute('UPDATE session SET expires=0 WHERE uid=?', (self.uid,))
        self.call('account/me', token=new['token'], code=2006, status=401)

    def test_delete_account_confirm_scope_and_revoke(self):
        self.choose()
        target = self.edit()
        with self.db:
            local = identity.create(self.db, 'campusadmin', PASSWORD, 'school_admin')
            self.db.execute('UPDATE account SET major=? WHERE id=?', (self.major, local['id']))
            scoped = identity.issue(self.db, local['id'])
            other = identity.create(self.db, 'otherstudent', PASSWORD, 'user')
            self.db.execute('UPDATE account SET major=? WHERE id=?', (self.alt_major, other['id']))
        payload = dict(id=self.uid, revision=target['revision'], confirm=True)
        self.call('admin/user/delete', payload, self.token, 3001, 403)
        self.call('admin/user/delete', dict(payload, confirm=False), scoped, 1001)
        self.call('admin/user/delete', dict(payload, revision=0), scoped, 3006, 409)
        self.call('admin/user/delete', dict(payload, id=other['id']), scoped, 3004, 403)
        operator = self.call('account/me', token=self.operator)['user']
        self.call('admin/user/delete', dict(payload, id=operator['id']), scoped, 3004, 403)
        self.call('admin/user/delete', dict(payload, id=local['id']), scoped, 3004, 403)
        self.call('admin/user/delete', payload, scoped)
        self.call('account/me', token=self.token, code=2006, status=401)
        self.assertIsNone(self.db.execute('SELECT id FROM account WHERE id=?',(self.uid,)).fetchone())
        self.assertFalse(self.db.execute('PRAGMA foreign_key_check').fetchall())

    def test_delete_paper_permanent_and_versioned(self):
        self.choose()
        bank = self.banks[0]
        code = bank['code']
        keep = self.banks[1]['code']
        self.call('admin/user', self.edit(visible=[code, keep], practice=[code, keep]), self.operator)
        self.call('banks/practice', dict(major=self.major, items=[self.open(0, at=100)]), self.token)
        self.call('banks/mark', self.open(0, questions=['q001'], kind='favorite', enabled=True), self.token)
        self.call('banks/publish', self.open(0, qid='q001', content='讨论'), self.token)
        path = 'admin/paper/delete'
        item = dict(parent=self.course, code=code, version=bank['version'])
        self.call(path, item, self.operator, 1001)
        self.call(path, dict(item, confirm=1), self.operator, 1001)
        request = dict(item, confirm=True)
        self.call(path, request, None, 2005, 401)
        self.call(path, request, self.token, 3001, 403)
        self.call(path, dict(request, parent=self.alt_course), self.operator, 4001, 404)
        updated = self.call('admin/save', dict(item, data=dict(self.paper, title='新版')), self.operator)
        self.call(path, request, self.operator, 4003, 409)
        request['version'] = updated['version']
        self.assertEqual(self.call(path, request, self.operator), dict(code=code))
        self.call(path, request, self.operator, 4001, 404)
        self.call('admin/paper', dict(code=code), self.operator, 4001, 404)
        self.call('banks/open', self.open(0), self.token, 4001, 404)
        self.call('banks/open', self.open(1), self.token)
        self.assertEqual(self.edit()['visible'], [keep])
        self.assertEqual(self.edit()['practice'], [keep])
        lib = self.call('admin/library', token=self.operator)
        course = next(c for c in lib['courses'] if c['code'] == self.course)
        self.assertEqual([b['code'] for b in course['banks']], [keep])
        self.assertEqual(lib['trash'], [])
        for table in ('trash', 'trash_clock'):
            self.assertFalse(self.db.execute('SELECT 1 FROM ' + table).fetchone())
        for table, key in [('paper','id'), ('revision','id'), ('study_mark','bank'),
                           ('discussion','bank'), ('recent_practice','bank')]:
            self.assertFalse(self.db.execute(f'SELECT 1 FROM {table} WHERE {key}=?', (bank['id'],)).fetchone())
        self.assertFalse(self.db.execute('PRAGMA foreign_key_check').fetchall())

    def test_delete_paper_respects_school_and_preserves_other_courses(self):
        self.choose()
        self.call('admin/user', self.edit(role='bank_admin'), self.operator)
        editor = self.call('account/login', AUTH)['token']
        path = 'admin/paper/delete'
        def request(i, parent):
            return dict(parent=parent, code=self.banks[i]['code'], version=self.banks[i]['version'], confirm=True)
        self.call(path, request(3, self.alt_course), editor, 3004, 403)
        self.call(path, request(1, self.course), editor)
        shared = self.alt_course + '-P000002'
        with self.db:
            self.db.execute('INSERT INTO node(code,parent,name,bank) VALUES(?,?,?,?)',
                            (shared, self.alt_course, '', self.banks[0]['id']))
        self.call(path, request(0, self.course), editor, 3004, 403)
        self.call(path, request(0, self.course), self.operator)
        bank = self.call('admin/paper', dict(code=shared), self.operator)['bank']
        self.assertEqual(bank['id'], self.banks[0]['id'])
        courses = self.call('admin/library', token=editor)['courses']
        self.assertEqual(next(c for c in courses if c['code'] == self.course)['banks'], [])

    def test_course_trash_restore_purge_and_shared_permission(self):
        course = dict(parent='', code=self.course, name='药物分析', term='')
        self.choose()
        with self.db:
            local = identity.create(self.db, 'campusadmin', PASSWORD, 'school_admin')
            self.db.execute('UPDATE account SET major=? WHERE id=?', (self.major, local['id']))
            scoped = identity.issue(self.db, local['id'])
            t = self.db.execute('SELECT code FROM node WHERE parent=?',(self.alt_major,)).fetchone()[0]
            self.db.execute('INSERT INTO placement VALUES(?,?)',(t,self.course))
        self.call('admin/folder', dict(course, action='trashCourse'), scoped, 3004, 403)
        self.call('admin/folder', dict(course, action='purgeTrash'), self.operator, 4003, 409)
        self.call('admin/folder', dict(course, action='trashCourse'), self.operator)
        self.call('banks/open', self.open(0), self.token, 4001, 404)
        entries = self.call('admin/library', token=self.operator)['trash']
        self.assertTrue(any(x['code']==self.course and x['deletedAt']>0 for x in entries))
        self.call('admin/folder', dict(course, action='purgeTrash'), scoped, 3004, 403)
        self.call('admin/folder', dict(course, action='restoreCourse'), self.operator)
        self.call('banks/open', self.open(0), self.token)
        self.call('admin/folder', dict(course, action='trashCourse'), self.operator)
        self.call('admin/folder', dict(course, action='purgeTrash'), self.operator)
        self.assertFalse(self.db.execute('SELECT 1 FROM node WHERE code=?',(self.course,)).fetchall())
        self.assertFalse(self.db.execute('SELECT 1 FROM paper WHERE id=?',(self.banks[0]['id'],)).fetchall())
        self.assertFalse(self.db.execute('PRAGMA foreign_key_check').fetchall())

    def test_recycle_expires_at_seven_days(self):
        with self.db:
            school = admin.folder(self.db, '', '回收测试学校')
            major = admin.folder(self.db, school, '回收测试专业')
        meta = dict(parent='', code=school, name='回收测试学校', term='')
        self.call('admin/folder', dict(meta, action='delete'), self.operator)
        stamp = self.db.execute('SELECT deleted_at FROM trash_clock WHERE root=?',(school,)).fetchone()[0]
        admin.purge_due(self.path, stamp + admin.RETENTION - 1)
        self.assertIsNotNone(self.db.execute('SELECT 1 FROM node WHERE code=?',(major,)).fetchone())
        admin.purge_due(self.path, stamp + admin.RETENTION)
        self.assertFalse(self.db.execute('SELECT 1 FROM node WHERE code IN (?,?)',(school,major)).fetchall())
        self.assertFalse(self.db.execute('PRAGMA foreign_key_check').fetchall())

    def test_account_throttling(self):
        for i in range(10):
            self.call('account/login', dict(AUTH, username='unknown'), code=2001, status=404)
        self.call('account/login', dict(AUTH, username='UNKNOWN'), code=2007, status=429)

    def test_registration_policy_is_enforced_by_server(self):
        self.choose()
        self.call('admin/registration', dict(approval=True), self.token, 3001, 403)
        self.call('admin/registration', dict(approval='no'), self.operator, 1001)
        self.call('admin/registration', dict(approval=True), self.operator)
        self.assertTrue(self.call('admin/users', dict(query='', page=0), self.operator)['approval'])
        token = self.call('account/register', dict(AUTH, username='newStudent'))['token']
        self.call('account/select', dict(school=self.school, major=self.major), token)
        self.assertEqual(self.call('catalog', token=token)['courses'], [])
        self.call('banks/open', self.open(0), token, 4001, 404)
        self.call('banks/open', self.open(0), self.token)
        self.call('admin/registration', dict(approval=False), self.operator)
        self.assertEqual(self.call('catalog', token=token)['courses'], [])
        with self.assertRaisesRegex(ValueError, '公开只读接口'):
            registry.serve(self.path, 0)

    def test_loopback_proxy_uses_supplied_peer_only_when_enabled(self):
        payload = json.dumps(dict(AUTH, username='notfound'))
        for enabled, addr, code in [(True, '', 1001), (True, 'not-an-ip', 1001),
                                    (True, '192.0.2.3', 2001), (False, '192.0.2.4', 2001)]:
            self.server.behind_proxy = enabled
            headers = {'Content-Type': 'application/json'}
            if addr:
                headers['X-Real-IP'] = addr
            with contextlib.closing(HTTPConnection(*self.server.server_address, timeout=4)) as http:
                http.request('POST', '/api/account/login', payload, headers)
                self.assertEqual(json.loads(http.getresponse().read())['code'], code)
        keys = [r[0] for r in self.db.execute("SELECT key FROM throttle WHERE key LIKE 'peer:%'")]
        self.assertCountEqual(keys, ['peer:127.0.0.1', 'peer:192.0.2.3'])

    def test_desktop_console_requires_a_current_admin_and_sanitizes_exports(self):
        web = admin.make_server(self.path, 0)
        self.enterContext(patch.object(web.RequestHandlerClass, 'log_request', lambda *a: None))
        threading.Thread(target=web.serve_forever, args=(0.02,), daemon=True).start()
        self.addCleanup(web.server_close)
        self.addCleanup(web.shutdown)

        def visit(op, body=None, token='', status=200, origin=None):
            headers = {'Content-Type': 'application/json',
                       'Origin': origin or f'http://127.0.0.1:{web.server_port}'}
            if token:
                headers['Authorization'] = 'Bearer ' + token
            with contextlib.closing(HTTPConnection(*web.server_address, timeout=4)) as http:
                http.request('POST', '/admin/' + op, json.dumps(body or {}).encode(), headers)
                response = http.getresponse()
                self.assertEqual(response.status, status)
                self.assertEqual(response.getheader('Cache-Control'), 'no-store')
                raw = response.read()
                return raw if op == 'export' and status == 200 else json.loads(raw)

        self.assertEqual(visit('state', status=401)['code'], 2005)
        self.assertEqual(visit('login', AUTH, status=403)['code'], 3001)
        for op in ['state', 'read', 'save', 'upload', 'export', 'configure', 'scan', 'delete']:
            self.assertEqual(visit(op, token=self.token, status=403)['code'], 3001)
        login = visit('login', dict(AUTH, username='operator'))
        token = login['data']['token']
        self.assertEqual(login['code'], 0)
        visit('state', token=token, status=403, origin='https://invalid.example')
        self.assertEqual(sum(bool(n['id']) for n in visit('state', token=token)['nodes']), 4)
        with zipfile.ZipFile(io.BytesIO(visit('export', token=token))) as export:
            self.assertEqual(set(export.namelist()), {'catalog.sqlite3', 'catalog.html', 'registry.py', 'grouped_api.py'})
            replica = self.path.parent / 'clean.sqlite3'
            replica.write_bytes(export.read('catalog.sqlite3'))
            with contextlib.closing(mobile.connection(replica)) as db:
                tables = {r[0] for r in db.execute("SELECT name FROM sqlite_schema WHERE type='table'")}
                self.assertEqual(tables, {'paper', 'node', 'revision','placement','numbering'})
        visit('logout', token=token)
        self.assertEqual(visit('state', token=token, status=401)['code'], 2006)

    def test_local_admin_setup_reset_and_account_name_protection(self):
        def setup(username, password, repeat=None):
            with patch.object(bootstrap, 'getpass', side_effect=[password, repeat or password]), \
                    contextlib.redirect_stdout(io.StringIO()):
                bootstrap.setup_admin(self.path, username)
        first, second = '本机初始化密码123', '新的管理员密码123'
        with self.assertRaises(identity.Problem):
            setup('admin', first, second)
        with self.assertRaises(identity.Problem):
            setup('student', first)
        with self.assertRaises(identity.Problem):
            setup('admin', first)
        setup('operator', first)
        auth = dict(username='operator', passwordHash=digest(first))
        token = self.call('account/login', auth)['token']
        self.call('admin/library', token=token)
        setup('operator', second)
        self.call('account/me', token=token, code=2006, status=401)
        self.call('account/login', auth, code=2002, status=401)
        login = self.call('account/login', dict(auth, passwordHash=digest(second)))
        self.assertEqual(login['user']['role'], 'admin')
        for secret in [first, second, digest(first), digest(second), token]:
            self.assertNotIn(secret.encode(), self.path.read_bytes())

    def test_study_and_discussion(self):
        self.choose()
        ref = self.open(0, qid='q001')
        for route in ('list', 'mark', 'comments', 'publish', 'like'):
            self.call('banks/' + route, code=2005, status=401)
        mark = self.open(0, questions=['q001'], kind='wrong', enabled=True)
        for kind in ('wrong', 'favorite', 'wrong'):
            self.call('banks/mark', dict(mark, kind=kind), self.token)
        mobile.initialize(self.path)
        self.assertEqual(len(self.call('banks/list', token=self.token)['items']), 2)
        self.call('banks/mark', dict(mark, enabled=False), self.token)
        self.assertEqual(self.call('banks/list', token=self.token)['items'][0]['kind'], 'favorite')
        self.call('banks/mark', dict(mark, questions=['missing']), self.token, 1001)
        self.call('banks/publish', dict(ref, content='  '), self.token, 1001)
        for content in ('first', 'second'):
            self.call('banks/publish', dict(ref, content=content), self.token)
        def comments(token):
            return self.call('banks/comments', dict(ref, page=0), token)['items']
        other = self.call('account/register', dict(AUTH, username='second'))['token']
        self.call('account/select', dict(school=self.school, major=self.major), other)
        self.assertFalse(self.call('banks/list', token=other)['items'])
        latest, first = comments(other)
        self.assertEqual(latest['content'], 'second')
        like = dict(ref, comment=first['id'], enabled=True)
        for _ in range(2):
            self.call('banks/like', like, other)
        top = comments(self.token)[0]
        self.assertEqual((top['content'], top['likes'], top['liked']), ('first', 1, False))
        self.assertTrue(comments(other)[0]['liked'])
        self.call('banks/like', dict(like, **self.open(1)), other, 1001)
        self.call('banks/like', dict(like, enabled=False), other)
        self.assertEqual(comments(other)[0]['content'], 'second')
        target = dict(ref, comment=first['id'])
        self.call('banks/reply', dict(target, content='answer', **self.open(1)), other, 1001)
        self.call('banks/reply', dict(target, content='answer'), other)
        reply = comments(self.token)[0]
        self.assertEqual((reply['replyAuthor'], reply['replyPreview']), (first['author'], 'first'))
        self.call('banks/deletecomment', target, self.token, 3001, 403)
        self.call('account/select', dict(school=self.school, major=self.major), self.operator)
        self.call('banks/deletecomment', dict(target, **self.open(1)), self.operator, 1001)
        self.call('banks/deletecomment', target, self.operator)
        remaining = comments(other)
        self.assertEqual(len(remaining), 2)
        self.assertTrue(remaining[0]['isReply'])
        self.assertIsNone(remaining[0]['replyPreview'])
        self.call('banks/reply', dict(target, content='late'), other, 1001)
        self.call('banks/deletecomment', dict(ref, comment=reply['id']), self.operator)
        self.assertEqual(len(comments(other)), 1)
        self.call('admin/user', self.edit(visible=[self.course], practice=[]), self.operator)
        self.assertFalse(self.call('banks/list', token=self.token)['items'])
        self.call('banks/comments', dict(ref, page=0), self.token, 4002, 403)

    def test_markdown_discussion_roundtrip(self):
        self.choose()
        ref = self.open(0, qid='q001')
        content = '**步骤** $x^2$\n\n|甲|乙|\n|---|---|\n|2|4|'
        reply = '==注意==\n\n$$\\frac{1}{2}$$\n\n<span style="color:#168563">结论</span>'
        self.call('banks/publish', dict(ref, content=content), self.token)
        root = self.call('banks/threads', dict(ref, page=0), self.token)['items'][0]
        self.assertEqual(root['content'], content)
        self.call('banks/reply', dict(ref, comment=root['id'], content=reply), self.token)
        child = self.call('banks/replies', dict(ref, comment=root['id'], before=0), self.token)['items'][0]
        self.assertEqual(child['content'], reply)
        flat = self.call('banks/comments', dict(ref, page=0), self.token)['items']
        self.assertEqual((flat[0]['content'], flat[0]['replyPreview']), (reply, content))
        self.call('banks/reply', dict(ref, comment=root['id'], content='字' * 501), self.token, 1001)

    def test_thread_paging_and_nested_replies(self):
        self.choose()
        ref = self.open(0, qid='q001')
        def roots():
            return self.call('banks/threads', dict(ref, page=0), self.token)['items']
        self.call('banks/publish', dict(ref, content='root'), self.token)
        root = roots()[0]['id']
        def children(before=0):
            return self.call('banks/replies', dict(ref, comment=root, before=before), self.token)
        self.call('banks/reply', dict(ref, comment=root, content='one'), self.token)
        child = children()['items'][0]['id']
        self.call('banks/reply', dict(ref, comment=child, content='two'), self.token)
        self.call('banks/like', dict(ref, comment=child, enabled=True), self.token)
        self.assertEqual([(r['id'], r['replyCount']) for r in roots()], [(root, 2)])
        with patch('study.PAGE', 1):
            first = children()
            self.assertTrue(first['more'])
            self.assertEqual(first['items'][0]['parentId'], child)
            rest = children(first['items'][0]['id'])
            self.assertFalse(rest['more'])
            self.assertTrue(rest['items'][0]['liked'])
        self.call('banks/replies', dict(ref, comment=root, before=0, **self.open(1)), self.token, 1001)
        self.call('banks/replies', dict(ref, comment=child, before=0), self.token, 1001)
        self.call('account/select', dict(school=self.school, major=self.major), self.operator)
        self.call('banks/deletecomment', dict(ref, comment=root), self.operator)
        self.assertEqual([(r['id'], r['replyCount'], r['isReply']) for r in roots()], [(child, 1, True)])

    def test_selection_visibility_practice_and_revocation(self):
        self.call('catalog', token=self.token, code=3002, status=409)
        self.call('account/select', dict(school=self.school, major=self.alt_major), self.token, 3003)
        self.choose()
        view = self.call('catalog', token=self.token)
        self.assertEqual([c['name'] for c in view['courses']], ['药物分析', '习概'])
        self.assertNotIn('questions', json.dumps(view))
        self.call('catalog', dict(major=self.alt_major), self.token, 1001)
        self.call('banks/open', self.open(3), self.token, 4001, 404)
        self.call('banks/open', self.open(0, id=self.banks[3]['id']), self.token, 4001, 404)
        self.assertEqual(self.call('banks/open', self.open(0), self.token)['bank']['title'], '试卷0')
        cached = self.open(0, cachedVersion=self.banks[0]['version'])
        self.assertEqual(self.call('banks/open', cached, self.token), dict(unchanged=True))
        self.call('admin/user', self.edit(visible=[self.course], practice=[self.banks[1]['code']]), self.operator)
        courses = self.call('catalog', token=self.token)['courses']
        self.assertEqual(len(courses), 1)
        self.assertEqual([b['canPractice'] for b in courses[0]['banks']], [False, True])
        self.call('banks/open', cached, self.token, 4002, 403)
        self.call('banks/open', self.open(2), self.token, 4001, 404)
        self.call('banks/open', self.open(1), self.token)
        self.call('admin/user', self.edit(visible=[], practice=['*']), self.operator)
        self.assertEqual(self.call('catalog', token=self.token)['courses'], [])
        self.call('banks/open', cached, self.token, 4001, 404)
        self.call('account/select', dict(school=self.alt_school, major=self.alt_major), self.token, 3004, 403)
        self.assertEqual(self.call('catalog', token=self.token)['courses'], [])
        self.call('account/select', dict(school=self.school, major=self.major, visible=['*']), self.token, 1001)

    def test_no_user_or_anonymous_admin_paths(self):
        for op in ['users', 'user', 'library', 'paper', 'save', 'parse', 'delete', 'upload', 'scan']:
            self.call('admin/' + op, self.open(0), self.token, 3001, 403)
        self.call('account/me', dict(role='admin'), self.token, 1001)
        self.assertEqual(self.db.execute('SELECT count(*) FROM paper').fetchone()[0], 4)
        data = self.call('admin/users', dict(query='', page=0), self.operator)
        self.assertEqual(data['total'], 2)
        for field in ['password', 'salt', 'verifier', 'token', 'rounds']:
            self.assertNotIn(field, json.dumps(data))
        admin_row = next(row for row in data['users'] if row['role'] == 'admin')
        admin_row.pop('created')
        for change in [dict(role='user'), dict(active=False), dict(passwordHash=PASSWORD)]:
            self.call('admin/user', dict(admin_row, **change), self.operator, 3004, 403)

    def test_school_boundaries_peers_and_bank_edits(self):
        self.choose()
        self.call('admin/user', self.edit(role='school_admin'), self.operator)
        school = self.call('account/login', AUTH)['token']
        base = self.edit(username='peer', id='', revision=0, passwordHash=PASSWORD)
        peer = self.call('admin/user', base, school)['user']
        peer.pop('created')
        peer_token = self.call('account/login', dict(AUTH, username='peer'))['token']
        foreign = self.call('admin/user', dict(base, username='foreign', school=self.alt_school,
                                               major=self.alt_major), self.operator)['user']
        foreign.pop('created')
        page = self.call('admin/users', dict(query='', page=0), school)
        self.assertEqual(page['total'], 2)
        self.assertEqual({r['username'].lower() for r in page['users']}, {'peer', 'student'})
        for data in [dict(peer, role='admin'), dict(peer, visible=[self.alt_course]),
                     dict(peer, practice=[self.alt_course]), dict(peer, major=self.alt_major, school=self.alt_school),
                     dict(foreign, school=self.school, major=self.major)]:
            self.call('admin/user', data, school, 3004, 403)
        root = self.call('admin/users', dict(query='operator', page=0), self.operator)['users'][0]
        root.pop('created')
        self.call('admin/user', dict(root, school=self.school, major=self.major, role='user'), school, 3004, 403)
        self.call('admin/registration', dict(approval=True), school, 3001, 403)
        self.call('account/select', dict(school=self.alt_school, major=self.alt_major), school, 3004, 403)
        course = dict(parent=self.school, name='新专业', code='', term='')
        major = self.call('admin/folder', course, school)['code']
        self.call('admin/folder', dict(course, code=major, name='更名专业'), school)
        self.call('admin/folder', dict(course, parent=''), school, 3004, 403)
        self.call('admin/folder', dict(course, parent=self.alt_school), school, 3004, 403)
        self.call('admin/folder', dict(course, parent=''), self.operator)
        self.call('admin/user', dict(peer, role='bank_admin'), school)
        self.call('admin/library', token=peer_token, code=2006, status=401)
        bank = self.call('account/login', dict(AUTH, username='peer'))['token']
        for token in [school, bank]:
            lib = self.call('admin/library', token=token)
            self.assertTrue(all(x['major'].startswith(self.school+'-') for x in lib['courses']))
            self.assertNotIn(self.alt_course,[f['code'] for f in lib['folders']])
            self.call('admin/paper', dict(code=self.banks[3]['code']), token, 3004, 403)
            self.call('admin/save', dict(parent=self.alt_course, data=self.paper), token, 3004, 403)
        for endpoint in ['user','users','folder']:
            self.call('admin/'+endpoint, {}, bank, 3004, 403)
        term = self.db.execute('SELECT term FROM placement WHERE course=?',(self.course,)).fetchone()[0]
        subject = dict(parent=term, name='上传新科目', code='', term='')
        self.call('admin/folder', subject, bank, 3004, 403)
        new = self.call('admin/folder', subject, school)['code']
        self.assertRegex(new, r'^C[0-9]{6}$')
        self.call('admin/save', dict(parent=new, data=self.paper), bank)
        remove = dict(subject, parent='', code=new, action='deleteCourse')
        for payload in [remove, dict(subject, code=new, name='改名'), dict(subject, source=new),
                        dict(subject, code=new, action='unlink')]:
            self.call('admin/folder', payload, bank, 3004, 403)
        self.call('admin/folder', dict(remove, code=self.alt_course), school, 3004, 403)
        self.call('admin/folder', remove, school)
        self.assertFalse(self.db.execute('SELECT 1 FROM node WHERE code=? OR parent=?',(new,new)).fetchone())
        self.assertFalse(self.db.execute('SELECT 1 FROM placement WHERE course=?',(new,)).fetchone())
        self.assertNotEqual(new, self.call('admin/folder', subject, self.operator)['code'])
        create = dict(parent=self.course, data=dict(self.paper, title='本校试卷'))
        added = self.call('admin/save', dict(create, data=dict(self.paper, title='题库管理员新增')), bank)
        self.assertTrue(added['code'].startswith(self.course + '-'))
        self.assertEqual(self.call('admin/paper', dict(code=added['code']), school)['bank']['title'], '题库管理员新增')
        saved = self.call('admin/save', create, school)
        edit = dict(parent=self.course, data=dict(self.paper, title='本校修订'),
                    code=saved['code'], version=saved['version'])
        updated = self.call('admin/save', edit, bank)
        with self.db:
            self.db.execute('INSERT INTO node(code,parent,name,bank) VALUES(?,?,?,?)',
                            (self.alt_course+'-P000002', self.alt_course, '', saved['id']))
        self.call('admin/save', dict(edit, version=updated['version']), school, 3004, 403)

    def test_grade_link_trash_and_restore(self):
        self.choose()
        self.call('admin/user', self.edit(role='school_admin'), self.operator)
        actor = self.call('account/login', AUTH)['token']
        def folder(parent, name='', code='', term='', source='', action='save', error=0, status=None):
            return self.call('admin/folder', dict(parent=parent, name=name, code=code, term=term,
                             source=source, action=action), actor, error, status)
        term = folder(self.major, term='TG11')['code']
        self.assertTrue(term.endswith('-TG11'))
        folder(self.major, term='T20231', error=4004, status=422)
        folder(term, '跨校', source=self.alt_course, error=3004, status=403)
        folder(term, '回滚', source=term+'-C099999', error=4004)
        code = folder(term, '药物分析', source=self.course)['code']
        lib = self.call('admin/library', token=actor)
        self.assertFalse(any(x['name']=='回滚' for x in lib['folders']))
        dest = next(c for c in lib['courses'] if c['code']==code)
        self.assertEqual(code,self.course)
        self.assertTrue(any('大一 · 第一学期' in place for place in dest['locations']))
        self.assertEqual([b['id'] for b in dest['banks']], [b['id'] for b in self.banks[:2]])
        self.assertTrue(all(b['code'].startswith(code+'-') for b in dest['banks']))
        folder(self.school, '示例专业', self.major, action='delete', error=4004, status=422)
        folder(term,'其他院校课程', self.alt_course,action='unlink',error=3004,status=403)
        self.call('admin/user', self.edit(visible=[code],practice=[dest['banks'][0]['code']]),self.operator)
        folder(term,'药物分析',code,action='unlink')
        lib = self.call('admin/library',token=actor)
        self.assertEqual(lib['trash'],[])
        self.assertEqual(self.edit()['visible'],[code])
        self.assertFalse(any(f['code']==code and f['parent']==term for f in lib['folders']))
        self.assertEqual(folder(term,'药物分析',source=self.course)['code'],code)
        folder(self.major, '大一 · 第一学期', term, action='delete')
        folder(self.major, '大一 · 第一学期', term, action='restore')
        self.assertIn(dest,self.call('admin/library',token=actor)['courses'])

    def test_global_code_live_sharing_and_grants(self):
        self.choose()
        self.assertRegex(self.course,r'^C[0-9]{6}$')
        self.assertEqual(self.banks[0]['code'],self.course+'-P000001')
        def create(parent,name='',term='',source=''):
            return self.call('admin/folder',dict(parent=parent,name=name,term=term,source=source,code=''),self.operator)['code']
        major = create(self.school,'药学')
        term = create(major,term='TG32')
        self.assertEqual(create(term,source=self.course),self.course)
        same_name = create(term,'药物分析')
        self.assertNotEqual(same_name,self.course)
        new = self.call('admin/save',dict(parent=self.course,data=dict(self.paper,title='第三套')),self.operator)
        before = self.call('catalog',token=self.token)['courses']
        self.call('account/select',dict(major=major,school=self.school),self.token)
        after = self.call('catalog',token=self.token)['courses']
        self.assertEqual(after[0]['banks'],next(c['banks'] for c in before if c['code']==self.course))
        self.assertIn(new['code'],[b['code'] for b in after[0]['banks']])
        self.call('admin/user',self.edit(visible=[self.course],practice=[new['code']]),self.operator)
        self.call('banks/open',{key:new[key] for key in ['id','code','version']},self.token)
        self.choose()
        self.assertEqual(self.call('catalog',token=self.token)['courses'],[])
        self.call('account/select',dict(major=major,school=self.school),self.token)
        self.assertEqual(len(self.call('catalog',token=self.token)['courses']),1)
        self.call('banks/open',self.open(0,code=term+'-'+self.banks[0]['code']),self.token,4001,404)
        purge=dict(code=self.course,parent='',name='药物分析',term='',action='purge')
        self.call('admin/folder',purge,self.operator,4004,422)

    def test_guest_no_content_and_revocation(self):
        self.choose()
        self.call('admin/user', self.edit(role='guest'), self.operator)
        self.call('catalog', token=self.token, code=2006, status=401)
        guest = self.call('account/login', AUTH)['token']
        self.assertEqual(self.call('account/me', token=guest)['schools'], [])
        self.call('account/password', dict(currentHash=PASSWORD, passwordHash=PASSWORD), guest, 3001, 403)
        self.assertEqual(self.edit()['practice'], [])
        for path in ['account/select','catalog','banks/open','banks/list','banks/publish','banks/like','admin/users']:
            self.call(path, {}, guest, 3001, 403)

    def test_account_management_lifecycle(self):
        self.choose()
        self.call('admin/user', self.edit(visible=['*', self.course]), self.operator, 3005)
        self.call('admin/user', self.edit(visible=[self.major]), self.operator, 3005)
        prior = self.edit()
        self.call('admin/user', dict(prior, active=False), self.operator)
        self.call('admin/user', prior, self.operator, 3006, 409)
        self.call('account/me', token=self.token, code=2006, status=401)
        self.call('account/login', AUTH, code=2004, status=403)
        self.call('admin/user', self.edit(active=True, role='admin'), self.operator, 3004, 403)
        self.call('admin/user', self.edit(active=True, role='school_admin'), self.operator)
        promoted = self.call('account/login', AUTH)['token']
        self.call('admin/library', token=promoted)
        self.call('admin/user', self.edit(role='user'), self.operator)
        self.call('admin/library', token=promoted, code=2006, status=401)
        login = self.call('account/login', AUTH)['token']
        new_password = digest('a brand new password')
        self.call('account/password', dict(currentHash=digest('bad'), passwordHash=new_password), login, 2002, 401)
        self.call('account/password', dict(currentHash=PASSWORD, passwordHash=new_password), login)
        self.call('account/me', token=login, code=2006, status=401)
        self.call('account/login', AUTH, code=2002, status=401)
        login = self.call('account/login', dict(AUTH, passwordHash=new_password))['token']
        self.call('admin/user', self.edit(username='renamed', passwordHash=PASSWORD), self.operator)
        self.call('account/me', token=login, code=2006, status=401)
        self.call('account/login', dict(AUTH, username='renamed'))
        self.call('admin/user', dict(prior, username='created', id='', revision=0,
                                     passwordHash=PASSWORD), self.operator)
        self.call('account/login', dict(AUTH, username='created'))

    def test_upload_preview_create_edit_conflict_and_takedown(self):
        self.choose()
        analysis = '## 加法\n**计算** $1+1=2$\n\n## 对照\n### 1. **依据**\n|值|判断|\n|---|---|\n|2|==正确==|'
        text = '# 测试题库\n### 1. [单选题]\n**题干**：1+1？\n- A. 2\n- B. 3\n**答案**：A\n**解析**：\n' + analysis
        md = self.call('admin/parse', dict(format='md', text=text), self.operator)
        self.assertEqual(md['bank']['questions'][0]['answer'], ['A'])
        self.assertEqual(md['bank']['questions'][0]['analysis'], analysis)
        rich = ('# 试卷\n### 1. [单选题]\n**题干**：\n' + analysis + '\n- A. **一**\n- B. ' +
                analysis + '\n**答案**：B\n### 2. [简答题]\n**题干**：求值\n**答案**：\n' + analysis)
        qs = self.call('admin/parse', dict(format='md', text=rich), self.operator)['bank']['questions']
        self.assertEqual(qs[0]['stem'], analysis)
        self.assertEqual(qs[0]['options'], ['**一**', analysis])
        self.assertEqual(qs[1]['reference'], analysis)
        self.call('admin/parse', dict(format='md', text='bad'), self.operator, 4004, 422)
        preview = self.call('admin/parse', dict(format='json', text=json.dumps(self.paper)), self.operator)
        item = dict(parent=self.course, data=preview['bank'])
        created = self.call('admin/save', item, self.operator)
        self.banks.append(created)
        self.assertEqual(self.call('banks/open', self.open(4), self.token)['bank']['title'], self.paper['title'])
        draft = self.call('admin/paper', dict(code=created['code']), self.operator)['bank']
        self.assertEqual(draft['version'], created['version'])
        edit = dict(item, code=created['code'], version=created['version'], data=dict(self.paper, title='新卷名'))
        updated = self.call('admin/save', edit, self.operator)
        self.assertEqual(updated['id'], created['id'])
        self.assertNotEqual(updated['version'], created['version'])
        self.call('admin/save', edit, self.operator, 4003, 409)
        self.call('banks/open', self.open(4, cachedVersion=created['version']), self.token, 4003, 409)
        self.call('admin/save', dict(item, data=dict(self.paper, questions=[])), self.operator, 4004, 422)
        self.call('admin/save', dict(item, data=dict(self.paper, access='private', title='不应写入')), self.operator, 4004, 422)
        self.assertEqual(self.db.execute('SELECT count(*) FROM paper').fetchone()[0], 5)
        admin.action(self.db,'unlink',dict(parent=self.major+'-TG41',code=self.course))
        admin.action(self.db,'delete',dict(code=self.course))
        self.call('banks/open', self.open(0), self.token, 4001, 404)
        self.call('admin/paper', dict(code=updated['code']), self.operator, 4001, 404)


class SnapshotTest(unittest.TestCase):
    def test_standalone_start_and_restart(self):
        with tempfile.TemporaryDirectory() as temp, patch.object(bootstrap, 'HERE', Path(temp)):
            path = Path(temp) / 'new.sqlite3'
            mobile.initialize(path)
            with contextlib.closing(mobile.connection(path)) as db, db:
                self.assertEqual(library.schools(db), [])
                self.assertEqual(db.execute('SELECT count(*) FROM account').fetchone()[0], 0)
                admin.folder(db, '', '测试学校')
            mobile.initialize(path)
            with contextlib.closing(mobile.connection(path)) as db:
                self.assertEqual(db.execute('SELECT name FROM node').fetchall()[0][0], '测试学校')
                self.assertFalse(db.execute('PRAGMA foreign_key_check').fetchall())

    @unittest.skipUnless((ROOT / '00_题库').is_dir() and
                         (registry.HERE / 'tianan-release-20261212.zip').is_file(), '未提供期末试卷源文件')
    def test_account_parameters_and_course_migration(self):
        self.assertGreaterEqual(identity.ROUNDS, 600_000)
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'snapshot.sqlite3'
            mobile.initialize(path)
            mobile.initialize(path)
            with contextlib.closing(mobile.connection(path)) as db:
                self.assertEqual(library.schools(db)[0]['name'], bootstrap.SCHOOL_NAME)
                cs = library.catalog(db)
                self.assertEqual(len(cs), 9)
                self.assertEqual(sum(len(c['banks']) for c in cs), 43)
                self.assertEqual(sum(b['count'] for c in cs for b in c['banks']), 843)
                self.assertEqual(db.execute('PRAGMA integrity_check').fetchone()[0], 'ok')
                self.assertEqual(len(db.execute('PRAGMA foreign_key_check').fetchall()), 0)
                self.assertEqual(db.execute('SELECT count(*) FROM account').fetchone()[0], 0)


if __name__ == '__main__':
    unittest.main()
