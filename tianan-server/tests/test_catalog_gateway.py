"""Run with python -B tests/test_catalog_gateway.py from the tianan-server directory."""
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ip-gateway'))
from grouped_api import CODES_FILE, archive_rows, make_routes, read
from import_finals import merge


def paper(name, subject='pharm_analysis_2627s1', bank_id='test_paper'):
    question = dict(id='q1', stem='题目', type='multiple', options=['甲', '乙', '丙'],
                    answer=['A', 'B'], analysis='')
    return dict(id=bank_id, subjectId=subject, subjectName=name, title='综合3',
                version='paper-v1', count=1, questions=[question], access='public', order=1)


class TestCourseGateway(unittest.TestCase):
    def setUp(self):
        self.codes = read(CODES_FILE)
        self.codes['majors'] = [dict(code='01', name='示例专业'), dict(code='02', name='测试专业')]
        self.single = paper('070101_药物分析')
        self.shared = paper('070101_070201_药物分析')

    def test_migration_and_reimport_keep_affiliations_and_paper_identity(self):
        legacy = paper('2026-2027第一学期-药物分析')
        self.assertEqual(archive_rows([legacy], self.codes), [self.single])
        self.assertEqual(merge([legacy], [self.shared], self.codes), [self.shared])
        self.assertEqual(merge([self.shared], [self.single], self.codes), [self.shared])
        with self.assertRaises(ValueError):
            merge([self.single], [dict(self.shared, version='changed')], self.codes)

    def test_shared_course_has_one_download_and_a_separate_versioned_dictionary(self):
        routes = make_routes([self.shared], self.codes)
        catalog = json.loads(routes['/api/v1/catalog'])
        labels = json.loads(routes['/api/v1/catalog-codes.json'])
        self.assertEqual(catalog['codesVersion'], labels['version'])
        self.assertEqual(len(catalog['subjects']), 1)
        subject = catalog['subjects'][0]
        self.assertEqual(subject['title'], '药物分析')
        self.assertEqual(subject['archiveName'], self.shared['subjectName'])
        self.assertEqual(subject['questionCount'], 1)
        self.assertNotIn('questions', subject['banks'][0])
        path = '/api/v1/banks/test_paper/download'
        self.assertEqual(json.loads(routes[path])['bank'], dict(self.single, subjectName='药物分析'))
        self.codes['majors'][1]['name'] = '另一个专业'
        updated = make_routes([self.shared], self.codes)
        self.assertNotEqual(json.loads(updated['/api/v1/catalog'])['codesVersion'], labels['version'])
        self.assertEqual(updated[path], routes[path])

    def test_inconsistent_or_ambiguous_names_fail_before_publication(self):
        for name in ['070101_070201_', '070101_070102_重复分类', '070000_未知专业',
                     '000101_未知学期', '070100_无序号', '070101_ 课程名']:
            with self.subTest(name=name), self.assertRaises(ValueError):
                make_routes([paper(name)], self.codes)
        for other in [paper('070101_同号', 'another', 'second'),
                      paper('070102_不一致', bank_id='second'),
                      dict(self.single, access='private'), dict(self.single, count=2)]:
            with self.subTest(name=other['subjectName']), self.assertRaises(ValueError):
                make_routes([self.single, other] if other['id'] == 'second' else [other], self.codes)


if __name__ == '__main__':
    unittest.main()
