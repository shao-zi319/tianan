import sys
import tempfile
import unittest
import json
from pathlib import Path
from contextlib import closing

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'ip-gateway'))
import admin
import identity
import registry
import library


class UpgradeTest(unittest.TestCase):
    def test_shared_archived_program_and_scoped_rules(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)/'test.db'
            admin.initialize(path)
            with closing(registry.connect(path)) as db, db:
                school = admin.folder(db, '', '测试大学')
                a = admin.folder(db, school, '甲')
                b = admin.folder(db, school, '乙')
                entry = next(registry.manifest(registry.CODES_FILE.with_name('manifest.example.json')))
                course = admin.folder(db, admin.folder(db, a, '', 'TG32'), '样本')
                bid = admin.save(db, course, entry['data'])['id']
                for major in [a,b]:
                    term = major+'-T20261'
                    old = term+'-C000001'
                    db.executemany('INSERT INTO node(code,parent,name,bank) VALUES(?,?,?,?)',
                                   [(term,major,'2026-2027第一学期',None),(old,term,'测试课',None),
                                    (old+'-P000001',old,'',bid)])
                admin.trash_folder(db,b,False)
                db.execute("""INSERT INTO account(id,username,major,salt,rounds,verifier,visible,practice)
                    VALUES('test','test',?,X'00',1,X'00',?,?)""",
                    (a,json.dumps([a+'-T20261-C000001']),json.dumps([a+'-T20261-C000001-P000001'])))
            admin.initialize(path)
            admin.initialize(path)
            with closing(registry.connect(path)) as db, db:
                self.assertFalse(db.execute("SELECT 1 FROM node WHERE code LIKE 'S%-C%'").fetchone())
                user = identity.find(db,'test')
                course = library.catalog(db,user)[0]
                self.assertEqual(course['code'],'C000002')
                self.assertTrue(course['banks'][0]['canPractice'])
                self.assertEqual(course['banks'][0]['code'],'C000002-P000001')
                self.assertEqual(len(library.catalog(db)[0]['locations']),1)
                admin.trash_folder(db,b,True)
                self.assertEqual(len(library.catalog(db)[0]['locations']),2)
                self.assertFalse(db.execute('PRAGMA foreign_key_check').fetchall())
