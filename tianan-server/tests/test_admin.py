import io
import json
import sqlite3
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'ip-gateway'))
import admin
from registry import connect,read,HERE


class ConsoleTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        path = self.root/'admin.sqlite3'
        admin.initialize(path)
        self.db=connect(path)
        self.addCleanup(self.db.close)
        self.school=self.create('','本校')
        self.major=self.create(self.school,'本专业')
        self.term=self.create(self.major,'','T20261')
        self.course=self.create(self.term,'测试课')
        self.data=read(HERE/'paper.example.json')

    def op(self,op,**p):
        return admin.action(self.db,op,p)

    def create(self,parent,name,term=''):
        return self.op('create',parent=parent,name=name,term=term)['code']

    def test_nested_trash_and_edits(self):
        self.op('rename',code=self.term,name='秋季')
        a=self.op('save',parent=self.course,data=self.data)
        b=self.op('save',parent=self.course,data=dict(self.data,title='B'))
        self.op('delete',code=a['code'])
        self.op('delete',code=self.school)
        self.op('restore',code=self.school)
        with self.assertRaises(ValueError):
            self.op('read',code=a['code'])
        self.assertEqual(self.op('read',code=b['code'])['bank']['title'],'B')
        self.op('restore',code=a['code'])
        self.assertTrue(a['code'].endswith('P000001'))
        self.assertTrue(b['code'].endswith('P000002'))

    def test_package_and_upload(self):
        a=self.op('save',parent=self.course,data=self.data)
        self.op('save',parent=self.course,data=dict(self.data,title='新卷'),code=a['code'],version=a['version'])
        b=self.op('save',parent=self.course,data=dict(self.data,title='B'))
        self.op('delete',code=b['code'])
        with zipfile.ZipFile(io.BytesIO(self.op('export'))) as z:
            self.assertEqual(set(z.namelist()),{'registry.py','grouped_api.py','catalog.html','catalog.sqlite3'})
            z.extract('catalog.sqlite3',self.root)
        db=sqlite3.connect(self.root/'catalog.sqlite3')
        self.addCleanup(db.close)
        self.assertEqual(db.execute('SELECT title FROM paper').fetchall(),[('新卷',)])
        self.assertEqual(db.execute('SELECT count(*) FROM revision').fetchone()[0],1)
        with patch.object(admin,'CONFIG',self.root/'test.json'),patch.object(admin.subprocess,'run') as scp:
            scp.return_value.returncode=0
            cfg=dict(host='deploy@host.example',port=22,directory='/srv/incoming')
            self.op('configure',**cfg)
            self.assertEqual(self.op('upload',**cfg)['count'],1)
            self.assertIn('StrictHostKeyChecking=yes',scp.call_args.args[0])
            self.assertTrue(scp.call_args.args[0][-1].startswith('deploy@host.example:/srv/incoming/'))
            with self.assertRaises(ValueError):
                self.op('configure',**dict(cfg,host='-invalid'))

    @unittest.skipUnless((HERE.parent/'00_题库').exists(),'无题库文件')
    def test_real_import(self):
        p=dict(major=self.major,separateCert=True,**self.op('scan'))
        rows=self.op('preview',**p)['rows']
        self.assertEqual(len(self.op('state')['nodes']),4)
        good=[i for i,r in enumerate(rows) if not r.get('error')]
        self.assertGreaterEqual(len(good),139)
        self.assertEqual(self.op('import',selected=good,versions={},**p)['count'],len(good))
        after=self.op('preview',**p)['rows']
        self.assertTrue(all(after[i]['status']=='相同' for i in good))
        self.assertTrue(any(r['name']=='软考' for r in self.op('state')['nodes']))


if __name__=='__main__':
    unittest.main()
