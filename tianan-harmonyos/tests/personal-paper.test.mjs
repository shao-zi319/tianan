import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { stripTypeScriptTypes } from 'node:module';
import { crc32, inflateRawSync } from 'node:zlib';

const sample = readFileSync(new URL('../标准题库示例.md', import.meta.url), 'utf8');
const modules = ['model/Quiz', 'model/Catalog', 'model/Management', 'model/Feedback', 'model/Review',
  'services/Gateway', 'model/PaperImport', 'model/PersonalPaper', 'services/PersonalLibrary',
  'services/ReviewApi', 'services/WordText', 'services/PaperMaterials'];
const code = modules.map(name => readFileSync(new URL('../entry/src/main/ets/' + name + '.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '').replaceAll('export ', '')).join('\n');
const load = new Function('fs', 'util', 'writeLocal', 'rcp', 'readReviewConfig', 'compress', 'zlib',
  stripTypeScriptTypes(code) + '\nreturn {PersonalLibrary, personalDocument, buildDirectory, withPersonalPapers, ' +
    'semesterGroups, visibleAttempts, ReviewRequest, paperBody, loadMaterials, wordText, validBank};');

const profile = {endpoint: 'https://example.invalid/v1/chat/completions', model: 'test'};
const reply = (content, finish_reason = 'stop') => ({
  statusCode: 200, toString: () => JSON.stringify({choices: [{finish_reason, message: {content}}]})
});

function setup(post = async () => reply(sample)) {
  const files = new Map();
  const fs = {
    listFileSync: dir => [...files.keys()].map(s => s.slice(dir.length + 1)),
    statSync: path => ({size: Buffer.byteLength(files.get(path))}),
    readTextSync: (path, options) => files.get(path).slice(0, options?.length),
    unlinkSync: path => files.delete(path),
    OpenMode: {READ_ONLY: 0}, open: async path => ({fd: path}), close: async () => {},
    stat: async path => fs.statSync(path),
    read: async (path, bytes) => Buffer.from(files.get(path)).copy(Buffer.from(bytes))
  };
  const util = {
    generateRandomUUID: randomUUID,
    TextEncoder: {create: () => ({encodeInto: s => new TextEncoder().encode(s)})},
    TextDecoder: {create: () => ({decodeToString: bytes => new TextDecoder().decode(bytes)})},
    Base64Helper: class { async encodeToString(bytes) { return Buffer.from(bytes).toString('base64'); } }
  };
  const zlib = {
    createZipSync: () => ({
      inflateInit2() {}, inflateEnd() {},
      inflate(stream) { new Uint8Array(stream.nextOut).set(inflateRawSync(stream.nextIn)); return 1; }
    }),
    CompressFlushMode: {FINISH: 4}, ReturnStatus: {STREAM_END: 1},
    createChecksumSync: () => ({crc32: (_, bytes) => crc32(new Uint8Array(bytes))})
  };
  return {files, ...load(fs, util, (dir, name, value) => files.set(dir + '/' + name, value),
    {createSession: () => ({post, cancel() {}, close() {}})}, async () => ({...profile, key: 'test-key-only'}),
    async () => new Uint8Array([255, 216, 255]).buffer, zlib)};
}

test('round trip the standard five types, isolate accounts and majors, rename and delete', () => {
  const {PersonalLibrary, validBank, files} = setup();
  const library = new PersonalLibrary('/app', 'person', '01');
  const paper = library.save('```markdown\n' + sample + '\n```');
  assert.equal(paper.count, 5);
  assert.equal(validBank(library.open(paper), paper), true);
  assert.equal(files.size, 1);
  assert.deepEqual(new PersonalLibrary('/app', 'person', '01').list(), [paper]);
  assert.deepEqual(new PersonalLibrary('/app', 'person', '02').list(), []);
  assert.deepEqual(new PersonalLibrary('/app', 'other', '01').list(), []);
  assert.throws(() => library.remove('../offline-menu.json'));
  assert.throws(() => library.save(sample), /同名|重复/);
  const updated = library.rename(paper, '新名称');
  assert.equal(updated.id, paper.id);
  assert.equal(library.open(updated).title, '新名称');
  assert.match(library.read(paper.id), /^# 新名称\n/);
  library.remove(paper.id);
  assert.deepEqual(library.list(), []);
});

test('reject partial or unplayable AI outputs before writing', () => {
  const {PersonalLibrary, files} = setup();
  const library = new PersonalLibrary('/app', 'p', '01');
  for (const raw of ['无法制卷', sample.replace('### 2.', '### 3.'), sample.replace('A、C', 'A'),
    sample.replace('**答案**：B', '**答案**：Z'), sample.replace('**答案**：B', ''),
    '# 填空\n### 1. [填空题]\n**题干**：___和___\n**答案**：1', sample + '\n# 另一卷']) {
    assert.throws(() => library.save(raw));
  }
  assert.equal(files.size, 0);
});

test('a new paper with the same title keeps both documents without overwriting the first', () => {
  const {PersonalLibrary} = setup();
  const library = new PersonalLibrary('/app', 'p', '01');
  const original = library.save(sample);
  const other = library.save(sample.replace('某样品', '另一份样品'));
  assert.equal(other.title, original.title + '（2）');
  assert.match(library.read(original.id), /某样品/);
  assert.match(library.read(other.id), /另一份样品/);
  assert.throws(() => library.rename(other, original.title), /同名/);
  assert.equal(library.list().length, 2);
});

test('merge into searchable and playable directory without modifying server snapshot', () => {
  const api = setup();
  const paper = new api.PersonalLibrary('/app', 'p', '01').save(sample);
  const remote = api.buildDirectory({banks: [{id: 'official', title: '云卷', subjectName: '课程'}]});
  const original = JSON.stringify(remote);
  const merged = api.withPersonalPapers(remote, [paper]);
  assert.equal(JSON.stringify(remote), original);
  assert.equal(api.semesterGroups(merged, '', '定量分析')[0].subjects[0].banks[0].id, paper.id);
  const attempts = [{bankCode: paper.code, bankId: paper.id}];
  assert.deepEqual(api.visibleAttempts(attempts, merged.snapshot.banks), attempts);
  assert.deepEqual(api.visibleAttempts(attempts, remote.snapshot.banks), []);
  assert.equal(api.withPersonalPapers(remote, []), remote);
});

test('send photos, PDF and pasted text as content parts without original filenames', async () => {
  const {loadMaterials, files, paperBody} = setup();
  files.set('private.pdf', '%PDF-1.7');
  const sources = [{kind: 'image', uri: 'private.jpg'}, {kind: 'pdf', uri: 'private.pdf'}];
  const parts = await loadMaterials(sources, '说明', () => true);
  const body = paperBody('model', parts);
  assert.ok(!body.includes('private'));
  const content = JSON.parse(body).messages[1].content;
  assert.deepEqual(content.map(p => p.type), ['text', 'image_url', 'file']);
  assert.match(content[1].image_url.url, /^data:image\/jpeg;base64,/);
  assert.match(content[2].file.file_data, /^data:application\/pdf;base64,/);
  await assert.rejects(loadMaterials(sources, '', () => false), /取消/);
  files.set('large.txt', 'x'.repeat(131073));
  await assert.rejects(loadMaterials([{kind: 'text', uri: 'large.txt'}], '', () => true), /大小限制/);
});

test('extract DOCX main text from a compressed fixture and reject damaged input', async () => {
  const {wordText} = setup();
  const bytes = Uint8Array.from(Buffer.from('UEsDBBQAAAAIAAwAnF1Px8GSPAAAAFkAAAARAAAAd29yZC9kb2N1bWVudC54bWyzKbdKyU8uzU3NK7GzKbdKyk+pBNEFIKIIRJTYPdva/XJVj4KhtqHt+z3zbfRBYiCyCEwWgEmIPn0kwwBQSwECFAAUAAAACAAMAJxdT8fBkjwAAABZAAAAEQAAAAAAAAAAAAAAgAEAAAAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAEAAQA/AAAAawAAAAAA', 'base64'));
  assert.equal(await wordText(bytes.buffer), '测验 1+1=？');
  await assert.rejects(wordText(bytes.slice(0, -30).buffer), /Word/);
});

test('accept a complete reply only from the displayed service and suppress sensitive or truncated text', async () => {
  const inputs = [{kind: 'text', data: '原卷'}];
  const {ReviewRequest} = setup(async (url, body) => {
    assert.equal(url, profile.endpoint);
    assert.equal(JSON.parse(body).messages[1].content, '原卷');
    return reply(sample);
  });
  assert.equal(await new ReviewRequest('p').generatePaper(inputs, profile), sample.trim());
  await assert.rejects(new ReviewRequest('p').generatePaper(inputs, {...profile, model: 'other'}), /配置/);
  for (const response of [reply(sample, 'length'), reply('test-key-only'), reply('无法制卷'), {statusCode: 415}]) {
    const api = setup(async () => response);
    await assert.rejects(new api.ReviewRequest('p').generatePaper(inputs, profile));
  }
});

test('cancel a pending request even if the model responds later', async () => {
  const {promise, resolve} = Promise.withResolvers();
  const {ReviewRequest} = setup(() => promise);
  const request = new ReviewRequest('p');
  const result = request.generatePaper([{kind: 'text', data: '材料'}], profile);
  await new Promise(done => setImmediate(done));
  request.cancel();
  resolve(reply(sample));
  await assert.rejects(result, /取消/);
});
