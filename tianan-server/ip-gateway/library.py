"""Authorized views of the five-level registry. A paper's path, not just its ID, grants access."""
import json
import re

import media
import admin
import identity
from identity import Problem, check, fields, validate_major
from markdown_banks import parse_file
from registry import clean, download, enc, term_label, grade_term


def schools(db):
    result = {}
    for row in db.execute("""
        SELECT s.code school,s.name schoolName,m.code major,m.name majorName
        FROM node s JOIN node m ON m.parent=s.code
        WHERE s.parent IS NULL AND s.code LIKE 'S%' AND s.active=1 AND m.active=1 ORDER BY s.code,m.code
    """):
        school = result.setdefault(row['school'], dict(code=row['school'], name=row['schoolName'], majors=[]))
        school['majors'].append(dict(code=row['major'], name=row['majorName']))
    return list(result.values())


def select(db, user, p):
    fields(p, ['school', 'major'])
    if user['major'] or user['role'] != 'user':
        identity.require_school(user, p['school'])
    major = validate_major(db, p['school'], p['major'])
    if major != user['major']:
        identity.switch_major(db,user,major)


def scope(user):
    if user['role'] == 'guest':
        return set(), set()
    if user['role'] in ('admin', 'school_admin', 'bank_admin'):
        return {'*'}, {'*'}
    return set(json.loads(user['visible'])), set(json.loads(user['practice']))


def allows(rules, code):
    return '*' in rules or code in rules or code.rpartition('-')[0] in rules


def selected(db, user):
    major = user['major']
    check(major, 3002, '请先选择学校和专业', 409)
    return validate_major(db, major.partition('-')[0], major)


COURSES = """
    FROM placement x JOIN node c ON c.code=x.course JOIN node t ON t.code=x.term
    JOIN node m ON m.code=t.parent JOIN node s ON s.code=m.parent AND s.parent IS NULL
"""
ACTIVE = "s.active=1 AND m.active=1 AND t.active=1 AND c.active=1"


def catalog(db, user=None, actor=None):
    major = selected(db, user) if user else None
    school = identity.school_of(actor) if actor and actor['role'] != 'admin' else None
    visible, practice = scope(user) if user else ({'*'}, {'*'})
    courses, placements = {}, []
    for row in db.execute("""
        SELECT c.code,c.name,t.code termCode,t.name termName,m.code major,m.name majorName,
               s.name schoolName
    """ + COURSES + " WHERE " + ACTIVE + """
        AND (? IS NULL OR m.code=?) AND (? IS NULL OR s.code=?) ORDER BY t.code DESC,c.code
    """, (major, major, school, school)):
        key = row['code']
        if key not in courses:
            courses[key] = dict(row, banks=[], majors=[], locations=[])
        course = courses[key]
        if row['major'] not in course['majors']:
            course['majors'].append(row['major'])
        course['locations'].append(' / '.join([row['schoolName'],row['majorName'],row['termName']]))
        if user:
            placements.append(dict(row,banks=course['banks']))
    if actor and not school:
        for row in db.execute("""SELECT code,name FROM node WHERE code GLOB 'C??????' AND active=1
                                AND NOT EXISTS(SELECT 1 FROM placement WHERE course=node.code)"""):
            courses[row['code']] = dict(row, banks=[], majors=[], locations=[], major='', majorName='未关联',
                                        schoolName='', termCode='', termName='')
    for row in db.execute("""
        SELECT n.code,n.parent,p.id,p.title,p.version,p.count,coalesce(o.rank,99999) AS sortOrder,
               json_extract(CAST(r.body AS TEXT),'$.bank.sectionType') sectionType,
               json_extract(CAST(r.body AS TEXT),'$.bank.desc') description
        FROM node n JOIN paper p ON p.id=n.bank
        JOIN revision r ON r.id=p.id AND r.version=p.version
        LEFT JOIN paper_order o ON o.id=p.id
        WHERE n.active=1 ORDER BY n.parent,sortOrder,n.code
    """):
        course = courses.get(row['parent'])
        if not course or not allows(visible, row['code']):
            continue
        course['banks'].append(dict(code=row['code'], id=row['id'], title=row['title'], access='assigned',
                                    subjectId=course['code'], subjectName=course['name'],
                                    count=row['count'], version=row['version'], order=row['sortOrder'],
                                    sectionType=row['sectionType'], desc=row['description'],
                                    canPractice=allows(practice, row['code'])))
    return [p for p in placements if p['banks']] if user else list(courses.values())


def location(db, code, major=None):
    check(isinstance(code, str))
    return db.execute("""SELECT p.id,p.version,n.code,n.parent,p.title,a.name course FROM node n
        JOIN paper p ON p.id=n.bank JOIN node a ON a.code=n.parent AND a.active=1
        WHERE n.code=? AND n.active=1 AND (? IS NULL OR EXISTS(SELECT 1 """ + COURSES +
        " WHERE x.course=n.parent AND m.code=? AND " + ACTIVE + "))", (code,major,major)).fetchone()


def access_course(db, actor, course, write=False):
    check(isinstance(course,str) and re.fullmatch(r'C(?!000000)[0-9]{6}',course),4004,'课程编码无效')
    if actor['role'] == 'admin':
        return
    school = identity.school_of(actor)
    check(db.execute("SELECT 1 " + COURSES + " WHERE x.course=? AND s.code=? AND " + ACTIVE,
                     (course,school)).fetchone(),3004,'只能访问本校课程',403)
    if write:
        check(not db.execute('SELECT 1 FROM placement WHERE course=? AND substr(term,1,7)<>?',
                             (course,school)).fetchone(),3004,'跨校共享课程仅超级管理员可修改',403)


def practice_bank(db, user, p):
    row = location(db, p['code'], selected(db,user))
    visible, practice = scope(user)
    check(row and row['id'] == p['id'] and allows(visible, row['code']),
          4001, '试卷不可见或已下架，请刷新目录', 404)
    check(allows(practice, row['code']), 4002, '此试卷尚未开放练习权限', 403)
    check(row['version'] == p['version'], 4003, '试卷已更新，请刷新目录', 409)
    return row


def open_bank(db, user, p, images=True):
    fields(p, ['code', 'id', 'version'], ['cachedVersion'])
    row = practice_bank(db, user, p)
    media.require_support(db,row,images)
    if p.get('cachedVersion') == row['version']:
        return dict(unchanged=True)
    return json.loads(download(db, row['id'], row['version']))


def read_for_edit(db, p, actor, images=False):
    fields(p, ['code'])
    row = location(db, p['code'])
    check(row, 4001, '试卷不存在或已下架', 404)
    access_course(db,actor,row['parent'])
    media.require_support(db,row,images)
    return json.loads(download(db, row['id'], row['version']))


def require_bank_write(db, actor, bank):
    if actor['role'] != 'admin':
        check(not db.execute("""SELECT 1 FROM node n JOIN placement x ON x.course=n.parent
            WHERE n.bank=? AND substr(x.term,1,7)<>?""",(bank,identity.school_of(actor))).fetchone(),
            3004,'跨校共享试卷仅超级管理员可修改',403)


def writable_paper(db, p, actor):
    access_course(db, actor, p['parent'], True)
    row = location(db, p['code'])
    check(row and row['parent'] == p['parent'], 4001, '套卷不存在', 404)
    require_bank_write(db, actor, row['id'])
    check(p.get('version') == row['version'], 4003, '试卷已更新，请重新打开后操作', 409)
    return row


def delete_paper(db, p, actor):
    identity.require_admin(actor)
    fields(p, ['parent', 'code', 'version', 'confirm'])
    check(p['confirm'] is True and isinstance(p['version'], str) and p['version'])
    row = writable_paper(db, p, actor)
    admin.clear_grants(db, row['code'])
    db.execute('DELETE FROM media_pending WHERE parent=? AND target=?', (row['parent'], row['code']))
    db.execute('DELETE FROM node WHERE code=?', (row['code'],))
    admin.purge_unreferenced_paper(db, row['id'])
    media.purge(db)
    return dict(code=row['code'])


def save(db, p, actor, images=False):
    identity.require_admin(actor)
    fields(p, ['parent', 'data'], ['code', 'version'])
    check(isinstance(p['parent'], str) and isinstance(p['data'], dict), 4004, '套卷格式错误')
    if p.get('code'):
        writable_paper(db, p, actor)
    else:
        access_course(db, actor, p['parent'], True)
        check(not p.get('version'), 4003, '新增套卷不能指定旧版本', 409)
    try:
        return admin.save(db, p['parent'], p['data'], p.get('code'), p.get('version'), owner=actor['id'], support=images)
    except ValueError as exc:
        raise Problem(4004, str(exc), 422) from exc


def managed_library(db, actor):
    school = '' if actor['role'] == 'admin' else identity.school_of(actor)
    courses = catalog(db,actor=actor)
    if school:
        external = {r[0] for r in db.execute('SELECT course FROM placement WHERE substr(term,1,7)<>?',(school,))}
        for c in courses:
            c['readOnly'] = c['code'] in external
    folders = [dict(r) for r in db.execute("""
        SELECT code,coalesce(parent,'') parent,name FROM node
        WHERE code LIKE 'S%' AND active=1 AND (?='' OR substr(code,1,7)=?) ORDER BY code
    """, (school,school))]
    folders.extend(dict(r) for r in db.execute("SELECT c.code,t.code parent,c.name " + COURSES +
        " WHERE "+ACTIVE+" AND (?='' OR s.code=?) ORDER BY x.term,c.code",(school,school)))
    trash = [dict(r) for r in db.execute("""
        SELECT n.code,coalesce(n.parent,'') parent,n.name,tc.deleted_at deletedAt
        FROM node n JOIN trash t ON n.code=t.root AND n.code=t.code
        LEFT JOIN trash_clock tc ON tc.root=n.code
        WHERE (n.code LIKE 'S%' AND (?='' OR substr(n.code,1,7)=?))
        OR (n.code LIKE 'C%' AND (?='' OR (
          EXISTS(SELECT 1 FROM placement WHERE course=n.code AND substr(term,1,7)=?)
          AND NOT EXISTS(SELECT 1 FROM placement WHERE course=n.code AND substr(term,1,7)<>?))))
        ORDER BY n.code
    """, (school, school, school, school, school))] if actor['role'] != 'bank_admin' else []
    return dict(courses=courses, folders=folders, trash=trash,
                schools=[s for s in schools(db) if not school or s['code'] == school])


def edit_folder(db, actor, p):
    identity.require_accounts(actor)
    fields(p, ['parent', 'code', 'name', 'term'], ['source', 'action'])
    check(all(isinstance(v, str) for v in p.values()))
    parent, code = p['parent'], p['code']
    if p.get('action') in ('trashCourse', 'restoreCourse', 'purgeTrash'):
        op = p['action']
        row = db.execute('SELECT * FROM node WHERE code=?',(code,)).fetchone()
        check(row and (row['parent'] or '') == parent and term_label(code,row['name']) == p['name'],
              4003,'目录已变更，请刷新',409)
        if code.startswith('C'):
            check(not parent and '-' not in code,4004,'课程编码无效')
            if op == 'trashCourse':
                access_course(db, actor, code, write=True)
            elif actor['role'] != 'admin':
                school = identity.school_of(actor)
                terms = db.execute('SELECT term FROM placement WHERE course=?',(code,)).fetchall()
                check(terms and all(t[0].partition('-')[0] == school for t in terms),
                      3004,'只能管理本校独立课程',403)
        else:
            identity.require_school(actor,code)
            check(op == 'purgeTrash',4004,'目录操作不匹配')
        if op == 'purgeTrash':
            check(not row['active'],4003,'目录不在回收站',409)
        try:
            if op == 'purgeTrash':
                admin.purge_folder(db,code)
            else:
                admin.trash_folder(db,code,op == 'restoreCourse')
        except ValueError as exc:
            raise Problem(4004,str(exc),422) from exc
        return dict(code=code)
    if p.get('action') in ('purge', 'deleteCourse'):
        access_course(db, actor, code, write=True)
        row = db.execute('SELECT name FROM node WHERE code=? AND active=1', (code,)).fetchone()
        check(not parent and row and row['name'] == p['name'], 4003, '请刷新课程', 409)
        try:
            # Only the explicit whole-course confirmation includes linked semesters.
            if p['action'] == 'deleteCourse':
                db.execute('DELETE FROM placement WHERE course=?', (code,))
            admin.delete_course(db,code)
        except ValueError as exc:
            raise Problem(4004,str(exc),422) from exc
        return dict(code=code)
    identity.require_school(actor, parent)
    try:
        if parent:
            admin.ancestors(db, parent)
        action = p.get('action', 'save')
        if code.startswith('C'):
            access_course(db,actor,code,action!='unlink')
            check(db.execute('SELECT 1 FROM placement WHERE term=? AND course=?',(parent,code)).fetchone(),
                  3004,'课程未关联到该学期',403)
            if action=='unlink':
                check(admin.get(db,code)['name']==p['name'],4003,'课程名称已更改，请刷新',409)
                admin.unlink(db,parent,code)
            else:
                check(action=='save')
                db.execute('UPDATE node SET name=? WHERE code=?',(admin.label(p['name']),code))
            return dict(code=code)
        if action in ('delete', 'restore'):
            identity.require_school(actor, code)
            row = db.execute('SELECT * FROM node WHERE code=?', (code,)).fetchone()
            check(row and (row['parent'] or '') == parent and not row['bank'], 3004, '目录路径不匹配', 403)
            check(term_label(code, row['name']) == p['name'], 4003, '目录名称已变更，请刷新', 409)
            admin.trash_folder(db, code, action == 'restore')
            return dict(code=code)
        check(action == 'save')
        if not code:
            source = p.get('source', '')
            if source:
                access_course(db,actor,source)
                check(parent.count('-') == 2, 4004, '只有课程可以关联题库')
            created = admin.folder(db, parent, p['name'], p['term'], source=source)
            return dict(code=created)
        check(code.startswith('S'))
        identity.require_school(actor, code)
        row = admin.get(db, code)
        check((row['parent'] or '') == parent and not row['bank'] and code.count('-') != 2,
              3004, '不能移动目录或更改标准学期', 403)
        name = admin.label(p['name'])
        check(not db.execute('SELECT 1 FROM node WHERE parent IS ? AND name=? AND code<>?',
                             (row['parent'], name, code)).fetchone(), 4004, '同级名称已存在')
        db.execute('UPDATE node SET name=? WHERE code=?', (name, code))
        return dict(code=code)
    except ValueError as exc:
        raise Problem(4004, str(exc), 422) from exc


def parse_upload(p):
    """Import from text only. The mobile client cannot scan or read files on the host."""
    fields(p, ['format', 'text'])
    check(isinstance(p['text'], str) and p['format'] in ('md', 'json'), 4004, '请选择 Markdown 或 JSON 文件')
    try:
        if p['format'] == 'md':
            rows = list(parse_file(dict(path='upload.md', text=p['text']), 'TALL', '导入预览'))
            check(len(rows) == 1, 4004, '请选择单套题库文件，多套 Markdown 请用网页批量导入')
            check('data' in rows[0], 4004, rows[0].get('error', '文件格式有误'))
            draft = rows[0]['data']
            if draft['desc'] == '不分学期':
                draft['desc'] = ''
        else:
            draft = json.loads(p['text'].lstrip('\ufeff'))
            check(isinstance(draft, dict), 4004, '请使用单套 JSON 题库')
            draft = draft.get('bank', draft)
        check(isinstance(draft, dict), 4004, '套卷格式有误')
        draft = {k: draft[k] for k in ('title', 'desc', 'sectionType', 'questions', 'access',
                                         'published', 'price') if k in draft}
        draft.setdefault('access', 'public')
        data = clean(draft)
        check(len(enc(data)) <= 449800, 4004, '单卷过大，请拆分后上传', 413)
        return dict(bank=data)
    except (ValueError, KeyError, TypeError, AssertionError, IndexError, AttributeError) as exc:
        raise Problem(4004, '无法解析文件，请检查题型、选项、答案和题目编号', 422) from exc
