"""Authenticated API for the HarmonyOS app. Only expose it through a trusted HTTPS proxy."""
import argparse
from contextlib import closing
from http.server import BaseHTTPRequestHandler
from ipaddress import ip_address
import json
from pathlib import Path
import sqlite3
import time

import admin
import bootstrap
import identity
import library
import study
import media
from identity import Problem, check, fields
from registry import BoundedHTTP, enc

MAX_BODY = 2 * 1024 * 1024
PAGE_SIZE = 30


def initialize(path):
    admin.initialize(path, seed=True)
    study.initialize(path)


def connection(path):
    db = sqlite3.connect(path, timeout=8)
    db.execute('PRAGMA foreign_keys=ON')
    db.row_factory = sqlite3.Row
    return db


def users(db, p, actor):
    identity.require_accounts(actor)
    fields(p, ['query', 'page'])
    check(type(p['page']) is int and 0 <= p['page'] < 1_000_000 and
          isinstance(p['query'], str) and len(p['query']) <= 64)
    where = ' FROM account WHERE instr(lower(username),lower(?))>0'
    params = (p['query'],)
    if actor['role'] != 'admin':
        where += " AND role<>'admin' AND substr(major,1,7)=?"
        params += (identity.school_of(actor),)
    total = db.execute('SELECT count(*)' + where, params).fetchone()[0]
    rows = db.execute('SELECT *' + where + ' ORDER BY username LIMIT ? OFFSET ?',
                      params + (PAGE_SIZE, PAGE_SIZE * p['page']))
    accounts = [identity.profile(r, True) for r in rows]
    return dict(users=accounts, recent=study.recent_for_page(db, actor, accounts), total=total, pageSize=PAGE_SIZE,
                approval=identity.needs_approval(db))


def dispatch(db, path, p, header, peer, images=False):
    if path==media.UPLOAD:
        # Decode outside the SQLite writer lock, then recheck permissions inside the transaction.
        with db:
            media.scope(db,identity.authorize(db,header),p)
        encoded = media.encode(p['file'])
    if path in ('/api/account/login', '/api/account/register'):
        return identity.authenticate(db, p, peer, register=path.endswith('/register'))
    if path == '/api/account/logout':
        fields(p, [])
        identity.logout(db, header)
        return {}
    if path == '/api/account/password':
        identity.change_password(db, header, p)
        return {}
    write = path in ('/api/admin/folder', '/api/account/select', '/api/admin/user', '/api/admin/save',
                     '/api/admin/registration', '/api/admin/user/delete', '/api/admin/paper/delete')
    write = write or path in (media.UPLOAD,media.DROP,'/api/banks/practice', '/api/banks/mark', '/api/banks/publish', '/api/banks/like',
                               '/api/banks/reply', '/api/banks/deletecomment')
    with db:
        # Role/scope checks and the operation see the same snapshot, also for concurrent edits.
        db.execute('BEGIN IMMEDIATE' if write else 'BEGIN')
        user = identity.authorize(db, header)
        if path == '/api/account/me':
            fields(p, [])
            schools = [] if user['role'] == 'guest' else library.schools(db)
            if user['role'] != 'admin' and user['major']:
                schools = [s for s in schools if s['code'] == identity.school_of(user)]
            return dict(user=identity.profile(user), schools=schools)
        check(user['role'] != 'guest', 3001, '访客暂无使用权限，请联系管理员', 403)
        if path == '/api/account/select':
            library.select(db, user, p)
            return dict(user=identity.profile(identity.find(db, user['id'])))
        if path == '/api/catalog':
            fields(p, [])
            return dict(user=identity.profile(user), courses=library.catalog(db, user))
        if path==media.UPLOAD:
            return media.upload(db,user,p,encoded)
        if path in (media.STUDENT,media.READ,media.DROP):
            return media.read(db,user,path,p)
        if path == '/api/banks/open':
            return library.open_bank(db, user, p, images)
        if path.startswith('/api/banks/'):
            return study.dispatch(db, user, path[11:], p)
        if path.startswith('/api/admin/'):
            identity.require_admin(user)
            if path == '/api/admin/users':
                return users(db, p, user)
            if path == '/api/admin/registration':
                identity.require_super(user)
                fields(p, ['approval'])
                check(type(p['approval']) is bool)
                db.execute('UPDATE registration SET approval=? WHERE id=1', (p['approval'],))
                return dict(approval=identity.needs_approval(db))
            if path == '/api/admin/user/delete':
                return identity.delete_user(db,user,p)
            if path == '/api/admin/user':
                return dict(user=identity.save_user(db, user, p))
            if path == '/api/admin/library':
                fields(p, [])
                return library.managed_library(db, user)
            if path == '/api/admin/folder':
                return library.edit_folder(db, user, p)
            if path == '/api/admin/paper':
                return library.read_for_edit(db, p, user, images)
            if path == '/api/admin/paper/delete':
                return library.delete_paper(db, p, user)
            if path == '/api/admin/parse':
                return library.parse_upload(p)
            if path == '/api/admin/save':
                return library.save(db, p, user, images)
        raise Problem(1004, '接口不存在', 404)


MESSAGES = {'/api/account/login': '登录成功', '/api/account/register': '注册成功',
            '/api/account/logout': '已退出登录', '/api/account/password': '密码已更新，请重新登录',
            '/api/account/select': '学校和专业已保存', '/api/admin/user': '账号已保存',
            '/api/admin/save': '套卷已保存'}


class Handler(BaseHTTPRequestHandler):
    timeout = 12
    server_version = 'Tianan'
    sys_version = ''

    def reply(self, status, body):
        mime,raw = body if isinstance(body,tuple) else ('application/json; charset=utf-8',enc(body))
        self.send_response(status)
        self.send_header('Content-Type', mime)
        self.send_header('Content-Length', str(len(raw)))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        if self.path == '/healthz':
            return self.reply(200, dict(code=0, message='ok', data={}))
        self.reply(405, Problem(1004, '请使用 POST 请求').body())

    def do_POST(self):
        try:
            upload = self.path == media.UPLOAD
            check(not self.headers.get('Origin') and not self.headers.get('Transfer-Encoding')
                  and self.headers.get_content_type() == ('multipart/form-data' if upload else 'application/json'), 1001, '请求格式错误')
            length = int(self.headers.get('Content-Length', '0'))
            check(0 < length <= (MAX_BODY+4096 if upload else MAX_BODY), 1005, '请求体为空或超过 2 MiB', 413)
            raw = self.rfile.read(length)
            check(len(raw) == length)
            body = media.multipart(self.headers,raw) if upload else json.loads(raw.decode('utf-8'))
            check(isinstance(body, dict))
            peer = self.client_address[0]
            if self.server.behind_proxy:
                # This listener is loopback-only. The dedicated proxy overwrites the client header.
                check(peer == '127.0.0.1' and 'X-Real-IP' in self.headers)
                peer = str(ip_address(self.headers['X-Real-IP']))
            with closing(connection(self.server.path)) as db:
                data = dispatch(db, self.path, body, self.headers.get('Authorization'), peer,
                                self.headers.get('X-Tianan-Images')=='1')
            if isinstance(data,tuple):
                return self.reply(200,data)
            self.reply(200, dict(code=0, message=MESSAGES.get(self.path, '成功'), data=data))
        except Problem as exc:
            self.reply(exc.status, exc.body())
        except (ValueError, TypeError, KeyError, AttributeError, IndexError, RecursionError, OverflowError):
            self.reply(400, Problem(1001, '参数或文件格式不正确').body())
        except sqlite3.Error:
            self.reply(503, Problem(5001, '数据服务暂时不可用，请稍后重试').body())

    def log_request(self, code='-', size='-'):
        # No credentials, request bodies, query strings or response data in access logs.
        self.log_message('%s %s %s', self.command, self.path.split('?')[0], code)


class MobileHTTP(BoundedHTTP):
    _next_purge = 0.0

    def service_actions(self):
        super().service_actions()
        now = time.monotonic()
        if now >= self._next_purge:
            self._next_purge = now + 3600
            try:
                admin.purge_due(self.path)
            except (sqlite3.Error, OSError):
                self._next_purge = now + 60


def make_server(path, port=18767, *, behind_proxy=False):
    server = MobileHTTP(('127.0.0.1', port), Handler)
    server.path = path
    server.behind_proxy = behind_proxy
    return server


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--db', type=Path, default=bootstrap.DEFAULT_DB)
    parser.add_argument('--port', type=int, default=18767)
    parser.add_argument('--behind-proxy', action='store_true',
                        help='Require X-Real-IP from an overwriting loopback proxy')
    parser.add_argument('--set-admin', metavar='USERNAME', help='Set or reset a local administrator password, then exit')
    args = parser.parse_args()
    initialize(args.db)
    if args.set_admin:
        return bootstrap.setup_admin(args.db, args.set_admin)
    with make_server(args.db, args.port, behind_proxy=args.behind_proxy) as server:
        print(f'题岸账号与题库服务 http://127.0.0.1:{server.server_port}  ·  Ctrl+C 停止', flush=True)
        server.serve_forever()


if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        pass
    except (Problem, ValueError, sqlite3.Error, OSError) as exc:
        raise SystemExit(f'启动失败  {exc}')
