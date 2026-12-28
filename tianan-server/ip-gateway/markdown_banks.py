"""Read the existing classroom, final and certification Markdown exports."""
import re
from pathlib import PurePosixPath
from import_finals import parse_final_question
from import_term2 import SECTION, layout
from registry import clean, require, label, term_label, grade_term

NUM = '一二三四五六七八九'
TERM = re.compile(r'([1-9]\d{3})\s*[-–—]\s*(\d{4})\s*第([一二三四五六七八九1-9])学期')
HEAD = re.compile(r'^###[ \t]+(\d+(?:-\d+)?)\.[ \t]+\[([^]]+)\][^\n]*$',re.M)


def term_name(code):
    if term_label(code):
        return term_label(code)
    require(re.fullmatch(r'T[1-9][0-9]{3}[1-9]',code),'缺少学期，请选择默认学期')
    year = int(code[1:5])
    return f'{year}-{year+1}第{NUM[int(code[-1])-1]}学期'


def parse_question(text, hit, num, filename, section):
    where = f'{filename}/{section}/{hit[1]}'
    block = re.sub(r'^\*\*依据\*\*(?=[:：])', '**来源**', text, flags=re.M)
    require(len(re.findall(r'^\*\*题干\*\*[:：]',block,re.M))==1, '题干数量异常')
    kind = hit[2]
    if '-' in hit[1]:
        # Preserve the shared context, numbered option groups and ordered reference.
        kind = '填空题'
    try:
        return parse_final_question(block,num,kind,where)
    except (AssertionError,KeyError,IndexError,ValueError) as e:
        raise ValueError(f'第 {hit[1]} 题缺少选项、答案或格式异常，请核对原文') from e


def parse_file(item, default_term='', subject=''):
    path = PurePosixPath(item['path'].replace('\\','/'))
    text = item['text'].lstrip('\ufeff').replace('\r\n','\n')
    require(path.suffix.lower()=='.md' and '\ufffd' not in text,'仅接受 UTF-8 Markdown')
    header = text.split('\n',1)[0].lstrip('# ').strip()
    cert = '软考' in path.parts or '软考' in header
    term = default_term
    m = TERM.search(str(path)) or TERM.search(text[:400].split('##')[0])
    if m:
        require(int(m[2])==int(m[1])+1,'学年不连续')
        term = 'T'+m[1]+(m[3] if m[3].isdigit() else str(NUM.index(m[3])+1))
    grade = re.search(r'大([一二三四五六七八九])\s*·\s*第([一二])学期', str(path) + ' ' + header)
    if grade:
        term = f'TG{NUM.index(grade[1])+1}{NUM.index(grade[2])+1}'
    term = grade_term(term)
    if cert:
        term = 'TALL'
    term_name(term)
    parent = re.match(r'^(?:\d+_)+(.+)', path.parent.name)
    course = subject or (parent[1] if parent else header.split(' · ')[0].removesuffix('测试题库').removesuffix('题库'))
    label(course)
    final = '期末试卷' in header or '_试题' in path.name
    title = header.removesuffix('题库') or path.stem
    # Headings inside the Markdown fields belong to the current question.
    sections = []
    last = 0
    in_content = False
    for sec in SECTION.finditer(text):
        for field in re.finditer(r'^\*\*(题干|答案|解析|来源|依据)\*\*[:：]', text[last:sec.start()], re.M):
            in_content = field[1] in ('题干', '答案', '解析')
        last = sec.end()
        if in_content and not re.match(r'\s*(?:###\s+\d+(?:-\d+)?\.\s*\[|\Z)', text[last:]):
            continue
        sections.append(sec)
        in_content = False
    groups = []
    total = 0
    for index, sec in enumerate([None,*sections]):
        body = text[sec.end() if sec else 0:sections[index].start() if index<len(sections) else None]
        hits = list(HEAD.finditer(body))
        require(len(hits)==len(re.findall(r'^###[ \t]+\d+(?:-\d+)?\.[ \t]*\[',body,re.M)), '无法识别三级题号')
        if not hits:
            continue
        name = sec[1].strip() if sec else title
        blocks = [(body[h.end():hits[i+1].start() if i+1<len(hits) else None],h,name)
                  for i,h in enumerate(hits)]
        groups.append((name,blocks))
        total += len(blocks)
    require(total and total==len(re.findall(r'^\*\*题干\*\*[:：]',text,re.M)), '题干与题号不匹配')
    if final:
        groups = [(title,[b for _,group in groups for b in group])]
    for name,blocks in groups:
        meta = dict(path=str(path),course=course,term=term,title=name,count=len(blocks),cert=cert)
        notes = []
        if any('![' in b for b,_,_ in blocks):
            notes.append('含外链图片，未下载')
        if any('-' in h[1] for _,h,_ in blocks):
            notes.append('多空题按填空保留')
        try:
            qs = [parse_question(b,h,i+1,path.name,sect) for i,(b,h,sect) in enumerate(blocks)]
            if any(q.get('answerSource')=='student_reference' for q in qs):
                notes.append('含学生参考答案')
            data = clean(dict(title=name,access='public',questions=qs,desc=term_name(term),
                              sectionType='assessment' if final else layout(name,0)[0]))
            yield dict(meta,data=data,note=' · '.join(notes))
        except (ValueError,AssertionError,KeyError) as e:
            yield dict(meta,error=str(e) or '题型异常')


def parse_files(files, term='', subject=''):
    require(isinstance(files,list) and 0<len(files)<=1000,'每批限 1–1000 个文件')
    for item in files:
        if PurePosixPath(item['path']).name=='索引.md':
            continue
        try:
            yield from parse_file(item,term,subject)
        except (ValueError,AssertionError,KeyError,IndexError) as e:
            yield dict(path=item['path'],title='文件解析失败',error=str(e))
