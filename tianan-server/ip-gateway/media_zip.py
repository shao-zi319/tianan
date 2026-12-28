"""Read local Markdown bundles in memory. Nothing is extracted or fetched."""
import base64
from io import BytesIO
from pathlib import PurePosixPath
import re
from urllib.parse import unquote
import zipfile

import media
from markdown_banks import parse_files
from registry import require

PICTURE = re.compile(r'!\[([^\]]*)\]\(([^)]+)\)')


def safe_path(name):
    path = PurePosixPath(name)
    require(path.parts and not path.is_absolute() and '..' not in path.parts and
            '\\' not in name and ':' not in name and '\0' not in name,'请使用包内相对路径')
    return path


def read_bundle(payload):
    try:
        raw = base64.b64decode(payload['bundle'],validate=True)
        require(len(raw)<=45*1024*1024,'ZIP 不能超过 45 MiB')
        with zipfile.ZipFile(BytesIO(raw)) as z:
            entries = z.infolist()
            require(0<len(entries)<=1000 and sum(e.file_size for e in entries)<=64*1024*1024,
                    'ZIP 最多 1000 个条目，解压后总计不超过 64 MiB')
            names = {}
            files = []
            for e in entries:
                require(not e.flag_bits & 1 and e.compress_type in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED),
                        '请使用未加密的普通 ZIP')
                path = safe_path(e.filename)
                if e.is_dir():
                    continue
                require(path not in names,'压缩包内路径重复')
                names[path] = e
                if path.suffix.lower()=='.md':
                    require(e.file_size<=1024*1024,'单个 Markdown 文件不得超过 1 MiB')
                    files.append(dict(path=str(path),text=z.read(e).decode('utf-8-sig')))
            rows = list(parse_files(files,payload.get('term',''),payload.get('subject','')))
            encoded = {}
            total = 0
            for row in rows:
                if 'error' in row:
                    continue
                pictures = {}
                row['_pictures'] = pictures
                folder = PurePosixPath(row['path']).parent
                for q in row['data']['questions']:
                    require(not any('![' in s for s in [*q['options'],q['analysis'],q.get('reference','')]),
                            '当前 ZIP 仅支持题干图片，请检查选项或解析')
                    refs = []
                    for hit in PICTURE.finditer(q['stem']):
                        path = folder / safe_path(unquote(hit[2].strip()))
                        require(path in names and path.suffix.lower() in ('.jpg','.jpeg','.webp','.png'),
                                '缺少题图或格式不支持：'+str(path))
                        require(len(refs)<6 and names[path].file_size<=media.LIMIT,'每题最多 6 张，单张不超过 2 MiB')
                        if path not in encoded:
                            encoded[path] = media.encode(z.read(names[path]))
                            total += len(encoded[path][0])
                            require(total<=media.BUDGET,'压缩包内处理后的图片总量超过 50 MiB')
                        refs.append((hit[0],hit[1][:120],encoded[path]))
                    require(len(refs)==q['stem'].count('!['),'题图链接格式有误')
                    if refs:
                        pictures[q['id']] = refs
                if pictures:
                    row['note'] = '随卷导入题图 %d 张'%sum(map(len,pictures.values()))
            return rows
    except (zipfile.BadZipFile, RuntimeError, UnicodeError) as exc:
        raise ValueError('请检查 ZIP 文件和 Markdown 编码') from exc


def attach(db,actor,parent,code,row):
    for q in row['data']['questions']:
        for i,(source,alt,encoded) in enumerate(row['_pictures'].get(q['id'],[])):
            asset = media.upload(db,actor,dict(parent=parent,code=code,file=None),encoded)
            if alt:
                asset['alt'] = alt
            q.setdefault('stemImages',[]).append(asset)
            q['stem'] = q['stem'].replace(source,'{{img:%d}}'%(i+1),1)
