"""Build the account API release from a small explicit list. Never package a database or any private keys."""
import argparse
import hashlib
import json
from ipaddress import IPv4Address
from pathlib import Path
import tempfile
import zipfile
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
ALLOW = (
    'mobile.py', 'media.py', 'media_zip.py', 'course_upgrade.py', 'identity.py', 'study.py', 'library.py', 'bootstrap.py', 'seed.py',
    'admin.py', 'registry.py', 'grouped_api.py', 'catalog-codes.json',
    'markdown_banks.py', 'import_finals.py', 'import_term2.py',
    'deploy/check_service.py', 'deploy/prepare.sh', 'deploy/activate.sh', 'deploy/rollback.sh',
    'deploy/nginx.conf', 'deploy/tianan-edge.service', 'deploy/tianan-mobile.service', 'deploy/upgrade.sh',
)


def package(target, snapshot, address):
    data = {}
    manifest = ''
    config = json.loads((ROOT / 'migration.local.json').read_text(encoding='utf-8-sig'))
    school = config['school']
    if not isinstance(school, str) or not school.strip():
        raise ValueError('Missing migration school')
    for name in (*ALLOW, 'migration.local.json'):
        source = ROOT / ('catalog-codes.local.json' if name == 'catalog-codes.json' else name)
        if name == 'migration.local.json':
            raw = json.dumps({'school': school}).encode('utf-8')
        else:
            raw = source.read_bytes().replace(b'\r\n', b'\n')
        if name in ('deploy/nginx.conf', 'deploy/check_service.py'):
            if raw.count(b'api.example.invalid') != 1:
                raise ValueError(f'Expected exactly one address placeholder: {name}')
            raw = raw.replace(b'api.example.invalid', str(address).encode('ascii'))
        if b'PRIVATE KEY-----' in raw or b'\x00' in raw:
            raise ValueError(f'Unexpected file contents: {name}')
        if name.endswith('.py'):
            compile(raw, name, 'exec')
        data[name] = raw
        manifest += hashlib.sha256(raw).hexdigest() + '  ' + name + '\n'
    data['SHA256SUMS'] = manifest.encode('ascii')
    with tempfile.TemporaryDirectory() as work:
        path = Path(work) / 'release.zip'
        with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED) as z:
            for name, raw in data.items():
                z.writestr(name, raw)
        dest = Path(work) / 'unpacked'
        with zipfile.ZipFile(path) as z:
            if z.testzip() is not None or set(z.namelist()) != set(data):
                raise ValueError('Bad package')
            z.extractall(dest)
        subprocess.run([sys.executable, '-I', '-B', '-X', 'utf8', 'deploy/check_service.py',
                        '--rehearse', str(snapshot.resolve())], cwd=dest, check=True)
        target.write_bytes(path.read_bytes())
    print(len(data), 'files. SHA256', hashlib.sha256(target.read_bytes()).hexdigest())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('snapshot', type=Path)
    parser.add_argument('target', type=Path)
    parser.add_argument('--address', required=True, type=IPv4Address,
                        help='Deployment IPv4 address matching the TLS certificate')
    opts = parser.parse_args()
    package(opts.target, opts.snapshot, opts.address)
