"""Import the user-selected term-two Markdown folder; preserve source answers."""
import argparse, collections, hashlib, json, re
from pathlib import Path

TYPES={'单选题':'single','多选题':'multiple','判断题':'judge','填空题':'fill','简答题':'short'}
IDS=('pharm_engineering','pharm_regulation','pharm_english','natural_medicinal_chem','natural_medicinal_lab','drug_delivery')
CN={**{str(i):i for i in range(1,10)},**dict(zip('一二三四五六七八九十',range(1,11)))}
SECTION=re.compile(r'^##[ \t]+(.+?)\s*$',re.M)
QUESTION=re.compile(r'^###[ \t]+(\d+)\.[ \t]+\[([^]]+)\][^\n]*$',re.M)
OPTION=re.compile(r'^-[ \t]+([A-Z])[.．、)][ \t]*(.*)$',re.M)
FIELDS=re.compile(r'^\*\*(题干|答案|来源|解析)\*\*[:：][ \t]*',re.M)
PII=(re.compile(r'[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}'),re.compile(r'(?<!\d)1[3-9]\d{9}(?!\d)'),re.compile(r'(学号|身份证号|手机号码)\s*[:：]\s*\d{6,}'))

def layout(title,index):
    m=re.match(r'^第([一二三四五六七八九十\d]+)(?:[、和][一二三四五六七八九十\d]+)?章',title)
    if m: return 'chapter', 100 * CN.get(m[1],int(m[1]) if m[1].isdigit() else 99)+index
    if title=='绪论': return 'chapter', index
    if any(v in title for v in ('测试','试卷','考试','期末','期中')): return 'assessment',12000 + (200 if '期末' in title else 100 if '期中' in title else 0)+index
    return 'other', 16000+index

def field_values(block, where):
    hits=list(FIELDS.finditer(block)); out={}
    for i,m in enumerate(hits):
        value=block[m.end():hits[i+1].start() if i+1<len(hits) else len(block)]
        value=re.sub(r'\n\s*---\s*$', '', value).strip()
        assert m[1] not in out, where
        out[m[1]]=value
    assert out.get('题干') and '答案' in out,where
    return out

def parse_q(block, num, typ, where):
    assert typ in TYPES, where
    field=field_values(block,where)
    kind=TYPES[typ]
    s=field['题干']
    refs=field['答案'].strip()
    options=[]
    if kind=='judge':
        options=['正确','错误']
        answer=[{'对':'A','错':'B','正确':'A','错误':'B','√':'A','×':'B'}[refs]]
    elif kind in ('single','multiple'):
        hits=list(OPTION.finditer(s)); assert len(hits)>=2,where
        for i,m in enumerate(hits):
            assert m[1]==chr(65+i),where
            options.append((m[2]+s[m.end():hits[i+1].start() if i+1<len(hits) else len(s)]).strip())
        s=s[:hits[0].start()].strip()
        assert re.fullmatch(r'[A-Z、,，.．\s]+',refs), where
        answer=re.findall('[A-Z]',refs)
        assert answer and len(answer)==len(set(answer)) and all(0<=ord(a)-65<len(options) for a in answer),where
        assert kind=='multiple' or len(answer)==1,where
    else:
        answer=[]
    origin=field.get('来源','')
    prov='platform' if '页面参考答案' in origin else 'student_reference' if '学生作答' in origin else 'source_reference'
    result=dict(id=f'q{num}',type=kind,stem=s,options=options,answer=answer,analysis=field.get('解析',''),answerSource=prov)
    if kind in ('fill','short'): result['reference']=refs
    assert s and all(options),where
    if any(rx.search(v) for rx in PII for v in [s,refs,*options,result['analysis']]):
        raise ValueError(f'Possible personal identifier; review before publishing: {where}')
    return result

def main():
    cli=argparse.ArgumentParser()
    cli.add_argument('folder');cli.add_argument('output')
    args=cli.parse_args()
    base=Path(args.folder)
    subjects=[]; banks=[]
    for f in sorted(base.glob('*/*.md')):
        i=int(f.parent.name.split('_',1)[0])-1
        sid=IDS[i]; title=f.parent.name.split('_',1)[1]
        assert all(g['id']!=sid for g in subjects), f
        subjects.append(dict(id=sid,name=title,desc='2025–2026 第二学期'))
        source=f.read_text(encoding='utf-8-sig')
        declared=int(re.search(r'共\s*(\d+)\s*道题',source)[1])
        sections=list(SECTION.finditer(source))
        before=len(banks)
        for j,m in enumerate(sections):
            text=source[m.end():sections[j+1].start() if j+1<len(sections) else len(source)]
            qhits=list(QUESTION.finditer(text))
            if not qhits: continue
            sect=m[1].strip()
            stype,order=layout(sect,j)
            suffix=hashlib.sha256(sect.encode()).hexdigest()[:10]
            questions=[]
            for n,q in enumerate(qhits):
                assert int(q[1])==n+1,(title,sect,q[1])
                questions.append(parse_q(text[q.end():qhits[n+1].start() if n+1<len(qhits) else len(text)],q[1],q[2],f'{title}/{sect}/{q[1]}'))
            banks.append(dict(id=f'{sid}_2526s2_{suffix}',subject=sid,title=sect,desc='2025–2026 第二学期',
                sectionType=stype,order=order,published=True,price=0,access='public',questions=questions))
        new=banks[before:]
        assert sum(len(b['questions']) for b in new)==declared,(title,declared)
        print(f'{title}: {len(new)} sets / {declared} items')
    assert len(subjects)==6 and len(banks)==24 and sum(len(b['questions']) for b in banks)==352
    Path(args.output).write_text(json.dumps(dict(subjects=subjects,banks=banks),ensure_ascii=False,separators=(',',':')),encoding='utf-8')
    print(collections.Counter(q['type'] for b in banks for q in b['questions']))

if __name__=='__main__': main()
