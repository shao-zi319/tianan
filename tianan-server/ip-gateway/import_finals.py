"""Merge the selected 2026–2027 first-semester exam Markdown into a grouped snapshot."""
from collections import defaultdict
from pathlib import Path
import argparse
import hashlib
import re

from grouped_api import ARCHIVE_NAME, CODES_FILE, LEGACY_COURSES, archive_rows, enc, make_routes, read, validated
from import_term2 import QUESTION, SECTION, TYPES, field_values, parse_q


TERM = '2026-2027第一学期'
# The local semester tree also holds study notes outside the fixed exam snapshot.
LOCAL_SUPPLEMENTS = {'药物分析': {'药物分析_计算专题.md', '药物分析_考前重点.md'}}
PAPERS = {
    '药物分析': ('pharm_analysis', ('试题A', '试题B', '试题A卷', '试题B卷',
                                   '试题_综合1', '试题_综合2', '试题_综合3', '试题_综合4'), 336),
    '习概': ('xi_gai', tuple(f'试题{i}' for i in range(1, 6)), 95),
}
FREE_RESPONSE = {'材料分析题', '方案设计题', '计算题', '鉴别题', '论述题', '设计题', '实验设计题'}
CONFIG = Path(__file__).with_name('migration.local.json')
ANSWER_OVERRIDE = read(CONFIG).get('answerOverrides', {}) if CONFIG.is_file() else {}


def parse_final_question(block, number, source_kind, where):
    kind = '简答题' if source_kind in FREE_RESPONSE else source_kind
    if kind not in TYPES:
        raise ValueError(f'Unknown question type in {where}')
    fields = field_values(block, where)
    answer = fields['答案']
    note = ''
    if kind in ('单选题', '多选题'):
        annotated = re.fullmatch(r'([A-Z、,，.．\s]+)[（(](.+)[）)]', answer)
        if annotated:
            answer = ANSWER_OVERRIDE.get(where, annotated[1].strip())
            note = annotated[2]
    elif kind == '判断题':
        answer = {'T': '正确', 'F': '错误'}.get(answer, answer)

    fields['答案'] = answer
    if note:
        fields['解析'] = '\n\n'.join(filter(None, (fields.get('解析', ''), note)))
    normalized = '\n\n'.join(f'**{key}**：{value}' for key, value in fields.items())
    q = parse_q(normalized, number, kind, where)
    if source_kind in FREE_RESPONSE:
        q['stem'] = f'【{source_kind}】{q["stem"]}'
    return validated(q)


def course_folder(root, subject, subject_id):
    """Accept the numbered server folders, the original export, or the local term tree."""
    primary = LEGACY_COURSES[subject_id].split('_', 1)[0]
    local = Path(TERM) / f'{primary[-2:]}_{subject}'
    candidates = [root / f'{TERM}-{subject}', root / local, root / local.name]
    for folder in root.iterdir():
        match = ARCHIVE_NAME.fullmatch(folder.name)
        if match and match[2] == subject and primary in match[1].split('_'):
            candidates.append(folder)
    found = [path for path in candidates if path.is_dir()]
    if len(found) != 1:
        raise ValueError(f'Expected one source folder for {subject}, found {found}')
    return found[0]


def load_finals(root):
    banks = []
    for subject, (subject_slug, papers, expected_count) in PAPERS.items():
        subject_name = f'{TERM}-{subject}'
        subject_id = f'{subject_slug}_2627s1'
        folder = course_folder(root, subject, subject_id)
        expected_files = {f'{subject}_{paper}.md' for paper in papers}
        files = {f.name for f in folder.glob('*.md')}
        if folder.parent == root / TERM:
            files.difference_update(LOCAL_SUPPLEMENTS.get(subject, ()))
        if files != expected_files:
            raise ValueError(f'Unexpected Markdown file list in {folder}')
        subject_count = 0
        for order, paper in enumerate(papers, 1):
            filename = f'{subject}_{paper}.md'
            source = (folder / filename).read_text(encoding='utf-8-sig')
            sections = list(SECTION.finditer(source))
            questions = []
            for section_index, section in enumerate(sections):
                end = sections[section_index + 1].start() if section_index + 1 < len(sections) else len(source)
                text = source[section.end():end]
                hits = list(QUESTION.finditer(text))
                for i, match in enumerate(hits):
                    end = hits[i + 1].start() if i + 1 < len(hits) else len(text)
                    where = f'{filename}/{section[1]}/{match[1]}'
                    questions.append(parse_final_question(text[match.end():end], len(questions) + 1, match[2], where))
            if not questions or len(questions) != len(QUESTION.findall(source)):
                raise ValueError(f'Incomplete import of {filename}')
            title_match = re.fullmatch(r'# (.+)题库', source.splitlines()[0])
            if title_match is None:
                raise ValueError(f'Unexpected title in {filename}')
            title = title_match[1]
            suffix = hashlib.sha256(filename.encode()).hexdigest()[:10]
            meta = dict(id=f'{subject_id}_{suffix}', title=title, desc=TERM, count=len(questions), access='public',
                        subjectId=subject_id, subjectName=subject_name, sectionType='assessment',
                        sectionTitle=title, order=12000 + order)
            meta['version'] = hashlib.sha256(enc([meta, questions])).hexdigest()[:24]
            # Course routing is independent of the version of the paper already on devices.
            meta['subjectName'] = folder.name if ARCHIVE_NAME.fullmatch(folder.name) else LEGACY_COURSES[subject_id]
            banks.append(dict(meta, questions=questions))
            subject_count += len(questions)
        if subject_count != expected_count:
            raise ValueError(f'{subject}: expected {expected_count} questions, found {subject_count}')
    return banks


def merge(existing, finals, codes=None):
    codes = read(CODES_FILE) if codes is None else codes
    existing = archive_rows(existing, codes)
    finals = archive_rows(finals, codes)
    expected = {b['id']: b for b in finals}
    if len(expected) != len(finals):
        raise ValueError('Duplicate final paper')
    seen = set()
    for bank in existing:
        bank_id = bank['id']
        if bank_id in seen:
            raise ValueError(f'Conflicting bank ID: {bank_id}')
        seen.add(bank_id)
        if bank_id in expected:
            incoming = expected[bank_id]
            # A re-import from the local term tree must not discard a second major.
            current = ARCHIVE_NAME.fullmatch(bank['subjectName'])
            updated = ARCHIVE_NAME.fullmatch(incoming['subjectName'])
            before, after = set(current[1].split('_')), set(updated[1].split('_'))
            if (dict(bank, subjectName=incoming['subjectName']) != incoming or current[2] != updated[2]
                    or not (before <= after or after <= before)):
                raise ValueError(f'Conflicting bank ID: {bank_id}')
            if before < after:
                bank['subjectName'] = incoming['subjectName']
    merged = existing + [b for b in finals if b['id'] not in seen]
    make_routes(merged, codes)
    return merged


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('folder', type=Path)
    cli.add_argument('input', type=Path)
    cli.add_argument('output', type=Path)
    cli.add_argument('--codes', type=Path, default=CODES_FILE)
    args = cli.parse_args()
    finals = load_finals(args.folder)
    if args.input.resolve() == args.output.resolve():
        cli.error('Output must be a separate snapshot')
    args.output.write_bytes(enc(merge(read(args.input), finals, read(args.codes))))
    totals = defaultdict(int)
    for bank in finals:
        totals[ARCHIVE_NAME.fullmatch(bank['subjectName'])[2]] += bank['count']
    for subject, count in totals.items():
        print(f'{subject}: {count} questions')


if __name__ == '__main__':
    main()
