import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'ip-gateway'))
from registry import connect, query, download, manifest, ingest, migrate, read, CODES_FILE
from import_finals import load_finals, PAPERS, TERM


class RegistryTest(unittest.TestCase):
    def setUp(self):
        self.db = connect(':memory:')
        self.addCleanup(self.db.close)
        self.entry = next(manifest(CODES_FILE.with_name('manifest.example.json')))
        self.code = self.entry['code']

    def test_atomic_batch(self):
        ingest(self.db, [self.entry], dry=True)
        for bad in (dict(self.entry, code='S000001-M000001-T20261-'+self.code),
                    dict(self.entry, code=self.code[:-1]+'2', data=dict(self.entry['data'],access='private')),
                    dict(self.entry, code=self.code.replace('P000001','P000000')),
                    self.entry):
            with self.assertRaises(ValueError):
                ingest(self.db,[self.entry,bad])
            self.assertEqual(query(self.db)['items'], [])

    def test_revisions_and_sharing(self):
        first = ingest(self.db,[self.entry])[0]
        self.assertEqual(ingest(self.db,[self.entry])[0],first)
        alias = dict(code=self.code, term=self.entry['term'].replace('M000001','M000002'),
                     names=list(self.entry['names']),id=first['id'])
        alias['names'][1] = '第二专业'
        ingest(self.db,[alias])
        edited = dict(self.entry,data=dict(self.entry['data'],title='修订版'))
        with self.assertRaises(ValueError):
            ingest(self.db,[edited])
        current = ingest(self.db,[dict(edited,expectedVersion=first['version'])])[0]
        self.assertNotEqual(first['version'],current['version'])
        self.assertEqual(query(self.db,code=alias['code'])['version'],current['version'])
        self.assertEqual(json.loads(download(self.db,first['id'],first['version']))['bank']['title'],first['title'])
        self.db.execute('UPDATE node SET active=0 WHERE code=?',(self.code,))
        with self.assertRaises(LookupError):
            query(self.db,code=self.code)
        self.assertEqual(self.db.execute('SELECT count(*) FROM placement').fetchone()[0],2)
        with self.assertRaises(LookupError):
            download(self.db,first['id'])
        self.db.execute('UPDATE node SET active=0')
        with self.assertRaises(LookupError):
            download(self.db,first['id'])

    def test_pages(self):
        prefix = self.code.rpartition('-')[0]
        ingest(self.db,[dict(self.entry,code=f'{prefix}-P{i:06}') for i in range(1,103)])
        page = query(self.db,prefix)
        self.assertEqual(len(page['items']),100)
        self.assertNotIn('questions',page['items'][0])
        self.assertEqual(len(query(self.db,prefix,page['next'])['items']),2)

    def test_finals_reject_missing_or_unknown_paper(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / TERM / '01_药物分析'
            folder.mkdir(parents=True)
            for paper in PAPERS['药物分析'][1]:
                (folder / f'药物分析_{paper}.md').touch()
            extra = folder / '药物分析_新试卷.md'
            extra.touch()
            with self.assertRaisesRegex(ValueError, 'Unexpected Markdown file list'):
                load_finals(root)
            extra.rename(folder / '药物分析_计算专题.md')
            (folder / '药物分析_试题A.md').rename(folder / '药物分析_考前重点.md')
            with self.assertRaisesRegex(ValueError, 'Unexpected Markdown file list'):
                load_finals(root)

    @unittest.skipUnless((ROOT/'00_题库').exists(),'本机期末卷目录不可用')
    def test_finals(self):
        rows = load_finals(ROOT/'00_题库')
        for _ in range(2):
            results = ingest(self.db,migrate(rows,read(CODES_FILE),'S000001','待确认'),legacy=True)
        self.assertEqual(sum(b['count'] for b in results),431)
        self.assertEqual(self.db.execute('SELECT count(*) FROM revision').fetchone()[0],13)
        for row in rows:
            body = json.loads(download(self.db,row['id']))['bank']
            self.assertEqual(body['questions'],row['questions'])
            self.assertEqual(body['version'],row['version'])


if __name__ == '__main__':
    unittest.main()
