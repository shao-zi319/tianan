"""Isolated multipart and binary tests for the two authenticated listeners."""
import base64
import zipfile
import hashlib
from http.client import HTTPConnection
import io
import json
import threading
import unittest
from PIL import Image
import test_mobile
import admin
import identity
import media


class MediaTest(unittest.TestCase):
    setUp = test_mobile.MobileTest.setUp
    call = test_mobile.MobileTest.call
    choose = test_mobile.MobileTest.choose

    def request(self, path, data, token=None, status=200, local=False):
        addr = (self.local if local else self.server).server_address
        headers = {'Authorization':'Bearer '+(token or self.operator),'X-Tianan-Images':'1'}
        if local:
            headers['Origin'] = 'http://%s:%s'%addr
        if 'file' in data:
            headers['Content-Type'] = 'multipart/form-data; boundary=tianan-1234'
            body = b''.join(b'--tianan-1234\r\nContent-Disposition: form-data; name="'+k.encode()+b'"\r\n\r\n'+
                            (v if isinstance(v,bytes) else v.encode())+b'\r\n' for k,v in data.items())+b'--tianan-1234--\r\n'
        else:
            headers['Content-Type'] = 'application/json'
            body = json.dumps(data).encode()
        http = HTTPConnection(*addr,timeout=5)
        try:
            http.request('POST',('/' if local else '/api/')+path,body,headers)
            r = http.getresponse()
            result = r.read()
            self.assertEqual(r.status,status,result[:150])
            if r.getheader('Content-Type').startswith('image/'):
                return result
            parsed = json.loads(result)
            return parsed if local or status!=200 else parsed['data']
        finally:
            http.close()

    def upload(self,color='red',**options):
        out = io.BytesIO()
        Image.new('RGB',(2340,100),color).save(out,'PNG')
        return self.request('admin/image/upload',dict(parent=self.course,code='',file=out.getvalue()),**options)

    def test_publish(self):
        self.choose()
        self.upload(token=self.token,status=403)
        self.request('admin/image/upload',dict(parent=self.course,file=b'not an image'),status=422)
        a = self.upload()
        self.assertEqual(self.upload()['id'],a['id'])
        self.assertEqual(a['width'],2048)
        q = self.paper['questions'][0]
        q.update(stem='',stemImages=[dict(id=a['id'])])
        draft = dict(parent=self.course,data=self.paper)
        self.request('admin/save',dict(draft,parent=self.alt_course),status=404)
        q['stem']='{{img:2}}'
        self.request('admin/save',draft,status=422)
        q['stem']=''
        code = self.request('admin/save',draft)['code']
        self.call('admin/paper',dict(code=code),self.operator,4004,409)
        b = self.request('admin/paper',dict(code=code))['bank']
        base = dict(code=code,id=b['id'],version=b['version'])
        self.call('banks/open',base,self.token,4004,409)
        self.assertEqual(self.request('banks/open',base,self.token)['bank'],b)
        blob = self.request('banks/image',dict(base,imageId=a['id']),self.token)
        self.assertEqual(hashlib.sha256(blob).hexdigest(),a['sha256'])
        self.request('banks/image',dict(base,imageId=self.upload('blue')['id']),self.token,404)
        with self.db:
            self.db.execute("UPDATE account SET practice='[]' WHERE id=?",(self.uid,))
        self.request('banks/image',dict(base,imageId=a['id']),self.token,403)
        q.pop('stemImages')
        q['stem']='替换'
        update = dict(draft,code=code,version=b['version'])
        self.call('admin/save',update,self.operator,4004,409)
        updated = self.request('admin/save',update)
        self.request('admin/save',update,status=409)
        with self.db:
            self.db.execute('UPDATE media_pending SET expires=0')
            media.purge(self.db)
            self.assertEqual(self.db.execute('SELECT count(*) FROM media_asset').fetchone()[0],1)
        self.request('admin/paper/delete',dict(parent=self.course,code=code,version=updated['version'],confirm=True))
        self.assertFalse(self.db.execute('SELECT 1 FROM revision_media').fetchone())
        self.assertFalse(self.db.execute('SELECT 1 FROM media_asset').fetchone())

    def test_local(self):
        self.local = admin.make_server(self.path,0)
        threading.Thread(target=self.local.serve_forever,args=(0.02,),daemon=True).start()
        self.addCleanup(self.local.server_close)
        self.addCleanup(self.local.shutdown)
        a = self.upload(local=True)
        key = dict(parent=self.course,code='',imageId=a['id'])
        self.request('admin/image/read',key,local=True)
        self.paper['questions'][0]['stemImages'] = [a]
        saved = self.request('admin/save',dict(parent=self.course,imageSupport=1,data=self.paper),local=True)
        self.request('admin/image/read',dict(key,code=saved['code']),local=True)
        self.request('admin/image/read',key,local=True,status=404)

    def test_bundle(self):
        self.local = admin.make_server(self.path,0)
        threading.Thread(target=self.local.serve_forever,args=(0.02,),daemon=True).start()
        self.addCleanup(self.local.server_close)
        self.addCleanup(self.local.shutdown)
        buf = io.BytesIO()
        pic = io.BytesIO()
        Image.new('RGBA',(260,120),'green').save(pic,'PNG')
        with zipfile.ZipFile(buf,'w') as z:
            z.writestr('test/题库.md','# 测试课题库\n## 第一章\n### 1. [判断题]\n**题干**：观察\n![示例](images/1.png)\n**答案**：对')
            z.writestr('test/images/1.png',pic.getvalue())
        p = dict(major=self.major,term='T20261',bundle=base64.b64encode(buf.getvalue()).decode())
        rows = self.request('admin/preview',p,local=True)['rows']
        self.assertEqual(rows[0].get('status'),'新增',rows)
        self.assertFalse(self.db.execute('SELECT id FROM media_asset').fetchall())
        self.request('admin/import',dict(p,selected=[0],versions={}),local=True)
        row = self.request('admin/preview',p,local=True)['rows'][0]
        self.assertEqual(row.get('status'),'相同',row)
        q = self.request('admin/read',dict(code=row['code']),local=True)['bank']['questions'][0]
        self.assertIn('{{img:1}}',q['stem'])
        self.assertEqual(q['stemImages'][0]['alt'],'示例')
        self.assertFalse(self.db.execute('PRAGMA foreign_key_check').fetchall())

    def test_editor_scope_and_replacement(self):
        def editor(name,major):
            with self.db:
                uid = identity.create(self.db,name,test_mobile.PASSWORD,'bank_admin')['id']
                self.db.execute('UPDATE account SET major=? WHERE id=?',(major,uid))
                return identity.issue(self.db,uid)
        self.upload(token=editor('other_campus',self.alt_major),status=403)
        token = editor('editor1',self.major)
        other = editor('editor2',self.major)
        a = self.upload(token=token)
        q = self.paper['questions'][0]
        q['stemImages']=[a]
        payload = dict(parent=self.course,data=self.paper)
        self.request('admin/save',payload,other,404)
        row = self.request('admin/save',payload,token)
        code = row['code']
        self.choose()
        old = dict(id=row['id'],code=code,version=row['version'],imageId=a['id'])
        self.request('banks/image',old,self.token)
        buf = io.BytesIO()
        Image.new('RGB',(120,120),'yellow').save(buf,'WEBP')
        b = self.request('admin/image/upload',dict(parent=self.course,code=code,file=buf.getvalue()),other)
        update = dict(payload,code=code,version=row['version'])
        q['stemImages'] = [b]*7
        self.request('admin/save',update,other,422)
        q['stemImages'] = [b]
        new = self.request('admin/save',update,other)
        self.assertNotEqual(row['version'],new['version'])
        self.request('banks/image',old,self.token,409)
        self.request('banks/image',dict(old,version=new['version']),self.token,404)
        self.request('banks/image',dict(old,version=new['version'],imageId=b['id']),self.token)
        self.assertFalse(self.db.execute('PRAGMA foreign_key_check').fetchall())

    def test_discard(self):
        key = dict(parent=self.course,code='',imageId=self.upload()['id'])
        self.request('admin/image/discard',key)
        self.request('admin/image/read',key,status=404)
