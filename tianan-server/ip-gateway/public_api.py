"""Read-only lab gateway. Starts on loopback unless an explicit bind is given."""
import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import re
from urllib.parse import urlsplit

PUBLIC_IDS = frozenset({
    'chemeng_2526s1_ch01', 'chemeng_2526s1_ch02', 'chemeng_2526s1_ch03_04',
    'chemeng_2526s1_ch06', 'chemeng_2526s1_ch07', 'chemeng_2526s1_midterm'
})
SAFE_ID = re.compile(r'[A-Za-z0-9_-]{1,100}')
ROUTE = re.compile(r'/api/v1/banks/([A-Za-z0-9_-]{1,100})/download')
LETTERS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'


def encode(obj):
    return json.dumps(obj, separators=(',', ':'), ensure_ascii=False).encode()


def load_routes(path):
    source = json.loads(Path(path).read_text(encoding='utf-8-sig'))
    summaries, routes, seen = [], {}, set()
    for source_bank in source['banks']:
        bank_id = source_bank.get('id')
        if bank_id not in PUBLIC_IDS or source_bank.get('published') is not True or source_bank.get('price') != 0:
            continue
        if source_bank.get('access', 'public') != 'public':
            continue
        if bank_id in seen:
            raise ValueError(f'duplicate bank: {bank_id}')
        seen.add(bank_id)
        questions, question_ids = [], set()
        for raw in source_bank['questions']:
            q = {k: raw[k] for k in ('id', 'type', 'stem', 'options', 'answer', 'analysis')}
            qid, kind, options, keys = q['id'], q['type'], q['options'], q['answer']
            if (not isinstance(qid, str) or not SAFE_ID.fullmatch(qid) or qid in question_ids
                    or kind not in ('single', 'multiple', 'judge')
                    or not isinstance(q['stem'], str) or not q['stem'].strip()
                    or not isinstance(options, list) or not 2 <= len(options) <= 26
                    or not all(isinstance(x, str) and x.strip() for x in options)
                    or (kind == 'judge' and len(options) != 2)
                    or not isinstance(keys, list) or not keys
                    or not all(isinstance(a, str) and len(a) == 1 and a in LETTERS[:len(options)] for a in keys)
                    or len(set(keys)) != len(keys)
                    or (kind != 'multiple' and len(keys) != 1)):
                raise ValueError(f'invalid question: {bank_id}/{qid}')
            question_ids.add(qid)
            questions.append(q)
        if not 1 <= len(questions) <= 500:
            raise ValueError(f'invalid count: {bank_id}')
        meta = {'id': bank_id, 'title': source_bank['title'], 'desc': source_bank.get('desc', ''),
                'count': len(questions), 'access': 'public'}
        meta['version'] = hashlib.sha256(encode([meta, questions])).hexdigest()[:24]
        result = encode({'bank': {**meta, 'questions': questions}})
        if len(result) > 450_000:
            raise ValueError(f'bank too large: {bank_id}')
        summaries.append(meta)
        routes[f'/api/v1/banks/{bank_id}/download'] = result
    if not summaries:
        raise ValueError('No allowlisted public banks')
    routes['/api/v1/catalog'] = encode({'banks': summaries})
    routes['/healthz'] = encode({'status': 'ok', 'banks': len(summaries)})
    return routes


def make_server(bind, port, routes):
    class Handler(BaseHTTPRequestHandler):
        def setup(self):
            self.request.settimeout(4)
            super().setup()

        def do_GET(self):
            self._send(False)

        def do_HEAD(self):
            self._send(True)

        def do_POST(self):
            self.send_error(405)

        def _send(self, head):
            try:
                path = urlsplit(self.path).path
            except ValueError:
                self.send_error(400)
                return
            value = routes.get(path) if path in ('/healthz', '/api/v1/catalog') or ROUTE.fullmatch(path) else None
            if value is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.send_header('Cache-Control', 'no-cache' if path == '/api/v1/catalog' else 'no-store')
            self.send_header('Content-Length', str(len(value)))
            self.end_headers()
            if not head:
                self.wfile.write(value)
    return HTTPServer((bind, port), Handler)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input', required=True)
    parser.add_argument('--bind', default='127.0.0.1')
    parser.add_argument('--port', type=int, default=8766)
    args = parser.parse_args()
    with make_server(args.bind, args.port, load_routes(args.input)) as server:
        print(f'Listening on {args.bind}:{server.server_port}', flush=True)
        server.serve_forever()


if __name__ == '__main__':
    main()
