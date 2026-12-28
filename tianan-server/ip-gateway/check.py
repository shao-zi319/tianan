"""Local HTTP integration check; no firewall changes."""
import json
import sys
import threading
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from public_api import load_routes, make_server

with make_server('127.0.0.1', 0, load_routes(sys.argv[1])) as server:
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()
    origin = f'http://127.0.0.1:{server.server_port}'
    def get(path):
        with urlopen(origin + path, timeout=5) as response:
            assert response.status == 200
            return json.load(response)
    try:
        assert get('/healthz')['banks'] == 6
        catalog = get('/api/v1/catalog')['banks']
        assert len(catalog) == 6 and sum(b['count'] for b in catalog) == 60
        for b in catalog:
            assert 'questions' not in b and b['access'] == 'public'
            downloaded = get(f"/api/v1/banks/{b['id']}/download")['bank']
            assert downloaded['version'] == b['version'] and len(downloaded['questions']) == b['count']
        for path, method, expected in [('/api/v1/auth/wechat','POST',405),('/api/v1/admin/banks','POST',405),
                                      ('/api/v1/banks/no_such_bank/download','GET',404),('/api/v1/users','GET',404)]:
            try:
                urlopen(Request(origin + path, method=method),timeout=5).close()
                raise AssertionError(path)
            except HTTPError as err:
                assert err.code == expected, err
        print('HTTP OK: 6 public banks / 60 questions; non-public routes blocked')
    finally:
        server.shutdown()
        t.join()
