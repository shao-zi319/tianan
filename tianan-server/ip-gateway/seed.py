"""Import and verify the exact public catalog previously deployed at this installation."""
from contextlib import closing
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
import admin
import bootstrap
import library
import mobile
from registry import read, require, CODES_FILE, download

ARCHIVE_SHA256 = 'e874b1e985894719f26123aeca5ba4af5c7789339dba1b35b4602eb014995aec'
CODES_SHA256 = '5030fccba1f8f5ed153191c87bfa97e61a076b7d85addde9625f173fb196ae15'


def verify(db, rows):
    require(db.execute('PRAGMA integrity_check').fetchone()[0] == 'ok', 'SQLite integrity error')
    require(not db.execute('PRAGMA foreign_key_check').fetchall(), 'Foreign key error')
    schools = library.schools(db)
    require(schools == [dict(name=bootstrap.SCHOOL_NAME, code=bootstrap.SCHOOL,
            majors=[dict(code='S000001-M000001', name=read(CODES_FILE)['majors'][0]['name'])])], 'Unexpected school/major')
    courses = library.catalog(db)
    actual = [p for c in courses for p in c['banks']]
    require((len(courses), len(actual), sum(p['count'] for p in actual)) == (9, 43, 843), 'Wrong totals')
    require({(p['id'], p['version']) for p in actual} == {(p['id'], p['version']) for p in rows}, 'ID/version mismatch')
    for p in rows:
        current = json.loads(download(db, p['id'], p['version']))['bank']
        require(current['questions'] == p['questions'] and current['title'] == p['title'], 'Question data mismatch')
    for table in ('account', 'session', 'throttle'):
        require(db.execute('SELECT count(*) FROM ' + table).fetchone()[0] == 0, 'Nonempty ' + table)
    return dict(courses=len(courses), banks=len(actual), questions=sum(p['count'] for p in actual))


def seed(source, path):
    require(not path.exists(), 'Refusing to overwrite an existing database')
    require(hashlib.sha256(source.read_bytes()).hexdigest() == ARCHIVE_SHA256, 'Unexpected source snapshot')
    # Git checkouts may use either line ending.
    codes = CODES_FILE.read_bytes().replace(b'\r\n', b'\n')
    require(hashlib.sha256(codes).hexdigest() == CODES_SHA256, 'Unexpected subject dictionary')
    admin.initialize(path, seed=True, source=source)
    with closing(mobile.connection(path)) as db:
        return verify(db, read(source))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True, type=Path)
    parser.add_argument('--db', required=True, type=Path)
    parser.add_argument('--if-missing', action='store_true', help='Allow a service restart with existing data')
    args = parser.parse_args()
    if args.if_missing and args.db.is_file():
        with closing(mobile.connection(args.db)) as db:
            require(db.execute("SELECT 1 FROM mobile_migration WHERE name='courses-v1'").fetchone(),
                    'Unrecognized account database')
        print('Existing database retained')
    else:
        # Publish only a fully verified database. A second writer cannot replace an existing one.
        with tempfile.TemporaryDirectory(dir=args.db.parent) as stage:
            temp_db = Path(stage) / 'seed.sqlite3'
            totals = seed(args.source, temp_db)
            os.link(temp_db, args.db)
        print(json.dumps(totals))
