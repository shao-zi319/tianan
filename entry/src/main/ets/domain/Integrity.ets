import { Space, TextLink, SCHEMA, ROUTINES, GoalVersion, Plan, Task, Paper, Edition, Session, ResponseItem, Source, Chunk,
  PeerMark, Note, NoteSource, ChatTurn, Activity, Job, Batch, Usage, DayOverride, STATES, TYPES, DRILL_STYLES, MODES, GOAL_TYPES, ORIGINS } from './Types';
import { StemImage } from '../model/Quiz';
import { DOCUMENTS } from './DocumentText';
import { blankCount } from '../model/Feedback';
import { questionIssue } from '../model/Validation';
import { verdict, needsSelf, answered } from './Practice';
import { topicAliases } from './TopicMap';
import { validateGoal, orderTopics } from './Planner';
import { dayNumber, weekDay, requireThat, validDay, UserError, bytesOf } from './Common';

export interface FileRecord { digest: string; size: number; base64: string; }
export interface Payload { space: Space; files: FileRecord[]; }
export interface Envelope { format: string; schema: number; sha256: string; payload: string; }

export const PACKAGE_FORMAT: string = 'tianan.offline';
export const MAX_BACKUP: number = 64 * 1048576;
export const MAX_ASSETS: number = 32 * 1048576;

function check(condition: boolean): void {
  requireThat(condition, '备份存在异常字段、损坏数据或失效引用，未写入任何学习记录。');
}

function checkReview(marks: PeerMark[], max: number): void {
  check(marks.length <= max);
  const seen = new Set<string>();
  for (const m of marks) {
    shape(m, 'itarget slabel smodel ntime bsame sstatus sreason srevision sanswer');
    check(!seen.has(m.target) && m.label.length <= 160 && m.model.length <= 128 && m.reason.length <= 500 &&
      !!m.reason.trim() && m.revision.length <= 1200 && m.answer.length <= 320 &&
      ['通过', '建议修订', '待核对', '答案分歧', '答案一致'].includes(m.status));
    seen.add(m.target);
  }
}

function id(value: string): boolean {
  return typeof value === 'string' && /^[a-zA-Z0-9_-]{1,100}$/.test(value);
}

function digest(value: string): boolean {
  return typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
}

function shape(value: Object, spec: string): void {
  check(!!value && typeof value === 'object' && !Array.isArray(value));
  const record = value as Record<string, Object>;
  const keys = Object.keys(value);
  const fields = spec.split(' ');
  check(fields.length === keys.length);
  for (const field of fields) {
    const name = field.slice(1);
    check(keys.includes(name));
    const v = record[name];
    switch (field[0]) {
      case 's': check(typeof v === 'string' && (v as string).length <= 65536); break;
      case 'i': check(id(v as string)); break;
      case 'n': check(typeof v === 'number' && Number.isSafeInteger(v as number) && (v as number) >= 0); break;
      case 'b': check(typeof v === 'boolean'); break;
      case 'a': check(Array.isArray(v) && (v as Object[]).length <= 50000); break;
      case 't': check(typeof v === 'string'); break;
      case 'o': check(!!v && typeof v === 'object' && !Array.isArray(v)); break;
      default: check(false);
    }
  }
}

function distinct(ids: string[]): Set<string> {
  const out = new Set<string>(ids);
  check(out.size === ids.length && ids.every((v: string) => id(v)));
  return out;
}

function optional(key: string, ids: Set<string>): boolean { return key === '' || ids.has(key); }

function safeInk(text: string): boolean {
  // Only local, bounded PNG previews may be passed to the native image component.
  if (!text) return true;
  if (text.length > 4194304 || !/^data:image\/png;base64,iVBORw0KGgo[A-Za-z0-9+/]+={0,2}$/.test(text)) return false;
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const data = text.slice(text.indexOf(',') + 1);
  if (data.length < 60 || data.length % 4 !== 0 || !data.startsWith('iVBORw0KGgoAAAANSUhEUg')) return false;
  const header: number[] = [];
  for (let i = 0; i < 32; i += 4) {
    const n = (alphabet.indexOf(data[i]) << 18) + (alphabet.indexOf(data[i + 1]) << 12) +
      (alphabet.indexOf(data[i + 2]) << 6) + alphabet.indexOf(data[i + 3]);
    header.push((n >> 16) & 255, (n >> 8) & 255, n & 255);
  }
  const w = header[18] * 256 + header[19];
  const h = header[22] * 256 + header[23];
  return header[16] + header[17] + header[20] + header[21] === 0 && w > 0 && h > 0 && w <= 2048 && h <= 2048;
}

function verifyRecords(s: Space): void {
  shape(s, 'iid stitle sstate ncreated aversions splanId aplans aactivity apapers aquestions asessions afavorites aexcluded asources achunks anotes achats ajobs ausage');
  check(STATES.includes(s.state) && !!s.title.trim() && s.title.length <= 80 && s.versions.length > 0);
  const versions = distinct(s.versions.map((v: GoalVersion) => v.id));
  const topics = new Set<string>();
  const sources = distinct(s.sources.map((v: Source) => v.id));
  const citations = distinct(s.chunks.map((v: Chunk) => v.id));
  const byChunk = new Map<string, Chunk>();
  s.chunks.forEach((c: Chunk) => { byChunk.set(c.id, c); });
  const position = (id: string, offset: number): boolean => {
    if (offset === 0) return true;
    const c = byChunk.get(id);
    return !!c && Number.isInteger(offset) && offset > 0 && offset < c.text.length && !/[\uDC00-\uDFFF]/.test(c.text[offset]);
  };
  const support = (ref: TextLink, primary: string): void => {
    shape(ref, 'iid noffset');
    check(!!primary && citations.has(primary) && primary !== ref.id && citations.has(ref.id) &&
      position(ref.id, ref.offset) && !!byChunk.get(ref.id)?.text.slice(ref.offset).trim());
  };
  const tasks = new Set<string>();
  const practiceTasks = new Map<string, Task>();
  const practicePlan = new Map<string, string>();
  const taskAliases = new Map<string, Map<string, string>>();
  const historicalAliases = new Map<string, Map<string, string>>();
  const plans = distinct(s.plans.map((v: Plan) => v.id));
  const papers = distinct(s.papers.map((p: Paper) => p.id));
  const keys = distinct(s.questions.map((q: Edition) => q.key));
  const logical = new Set<string>(s.questions.map((q: Edition) => q.id));
  const lookup = new Map<string, Edition>();
  const qRevisions = new Set<string>();
  check(optional(s.planId, plans));
  for (const v of s.versions) {
    shape(v, 'iid ogoal atopics ntime sorigin' + (v.guideStep === undefined ? '' : ' nguideStep'));
    check(v.guideStep === undefined || v.guideStep <= 3);
    shape(v.goal, 'stitle stype starget sability sbasis sdeadline npriority nweekdays nweekends adays aoverrides nreserve nminTask spreference sscope ssource sverified');
    check(GOAL_TYPES.includes(v.goal.type));
    v.goal.overrides.forEach((o: DayOverride) => shape(o, 'sdate nminutes'));
    validateGoal(v.goal);
    for (const t of v.topics) {
      shape(t, 'iid stitle smodule sobjective arequires nminutes npriority sconfidence slocked bskipped ssource ntarget' +
        (t.minima === undefined ? '' : ' aminima') + (t.area === undefined ? '' : ' sarea') +
        (t.chapters === undefined ? '' : ' achapters') + (t.skills === undefined ? '' : ' askills') +
        (t.concept === undefined ? '' : ' sconcept') + (t.level === undefined ? '' : ' nlevel') +
        (t.assessment === undefined ? '' : ' sassessment') + (t.outlines === undefined ? '' : ' aoutlines') +
        (t.links === undefined ? '' : ' alinks') + (t.aliasIds === undefined ? '' : ' aaliasIds') +
        (t.extraSources === undefined ? '' : ' aextraSources') +
        (t.extraOffsets === undefined ? '' : ' aextraOffsets') +
        (t.sourceOffset === undefined ? '' : ' nsourceOffset'));
      if (t.sourceOffset !== undefined) check(position(t.source, t.sourceOffset));
      if (t.extraOffsets) {
        const linked = t.extraSources || [];
        check(t.extraOffsets.length === linked.length && t.extraOffsets.every((n: number, i: number) => position(linked[i], n)));
      }
      distinct(t.requires);
      if (t.aliasIds) distinct(t.aliasIds);
      if (t.links) for (const link of t.links) shape(link, 'skind itarget');
      if (t.extraSources) {
        distinct(t.extraSources);
        check(t.extraSources.every((key: string) => citations.has(key)));
      }
      check(optional(t.source, citations));
      topics.add(t.id);
    }
    orderTopics(v.topics);
  }
  check(s.title === s.versions[s.versions.length - 1].goal.title);
  for (const v of s.versions) historicalAliases.set(v.id, topicAliases(v.topics));
  for (const plan of s.plans) {
    shape(plan, 'iid igoalVersion ncreated sstart send atasks nrequired ncapacity amissing awarnings sreason' +
      (plan.stages === undefined ? '' : ' astages') +
      (plan.routine === undefined && plan.checkins === undefined ? '' : ' sroutine acheckins'));
    if (plan.stages) check(plan.stages.length <= 6 && plan.stages.every((line: string) =>
      typeof line === 'string' && !!line.trim() && line.length <= 240));
    if (plan.checkins) {
      check(ROUTINES.includes(plan.routine || '') && plan.checkins.length <= 1460 &&
        (plan.routine !== ROUTINES[0] || !plan.checkins.length));
      const occupied = new Set<string>();
      const weeks = new Set<number>();
      const local = new Set<string>();
      for (const v of s.versions) if (v.id === plan.goalVersion) for (const t of v.topics) if (!t.skipped) local.add(t.id);
      for (const row of plan.checkins) {
        shape(row, 'sdate skind nminutes stopic');
        check(validDay(row.date) && row.date >= plan.start && row.date <= plan.end && !occupied.has(row.date + row.kind));
        occupied.add(row.date + row.kind);
        if (row.kind === '学习小结') check(local.has(row.topic) && row.minutes === 5);
        else {
          const monday = dayNumber(row.date) - weekDay(row.date);
          check(!weeks.has(monday));
          weeks.add(monday);
          const timed = plan.routine === ROUTINES[2];
          check(row.kind === (timed ? '限时模拟' : '阶段测验') && !row.topic && row.minutes % 2 === 0 &&
            row.minutes >= (timed ? 10 : 4) && row.minutes <= (timed ? 30 : 10));
        }
      }
    }
    check(versions.has(plan.goalVersion) && validDay(plan.start) && validDay(plan.end));
    check(plan.missing.every((t: string) => topics.has(t)) && plan.warnings.every((t: string) => typeof t === 'string'));
    distinct(plan.tasks.map((task: Task) => task.id));
    for (const task of plan.tasks) {
      shape(task, 'iid itopic stitle skind sdate nminutes blocked ncount');
      check(validDay(task.date) && topics.has(task.topic) && ['学习', '练习'].includes(task.kind) &&
        task.minutes > 0 && task.minutes <= 720 && task.count <= 500);
      tasks.add(task.id);
      // Restoring a historical schedule retains its original task IDs.
      if (task.kind === '练习' && !practiceTasks.has(task.id)) {
        practiceTasks.set(task.id, task);
        practicePlan.set(task.id, plan.id);
        const aliases = historicalAliases.get(plan.goalVersion);
        if (aliases) taskAliases.set(task.id, aliases);
      }
    }
  }
  distinct(s.activity.map((a: Activity) => a.id));
  for (const a of s.activity) {
    shape(a, 'iid stask stopic skind sdate nminutes sdetail');
    check(validDay(a.date) && optional(a.topic, topics) && optional(a.task, tasks));
  }
  for (const src of s.sources) {
    shape(src, 'iid sname skind nversion sdigest nsize ncreated stag barchived awarnings' +
      (src.acquired === undefined ? '' : ' sacquired'));
    check(!src.acquired || ['粘贴文字', '本机文件', '相册', '拖入文件'].includes(src.acquired));
    check(src.name.length > 0 && src.name.length <= 160 && src.tag.length <= 60 &&
      !/[\\/\u0000-\u001f]/.test(src.name) && src.warnings.length <= 500);
    check(digest(src.digest) && src.size > 0 && src.size <= 16777216 && src.version > 0 &&
      DOCUMENTS.includes(src.kind) && src.warnings.every((v: string) => typeof v === 'string'));
  }
  for (const c of s.chunks) {
    shape(c, 'iid isource npage ssection stext' + (c.hash === undefined ? '' : ' shash') +
      (c.revised === undefined ? '' : ' brevised'));
    check(c.hash === undefined || digest(c.hash));
    check(sources.has(c.source) && c.page > 0 && c.text.length <= 32000);
  }
  for (const q of s.questions) {
    shape(q, 'iid ikey nrevision ipaper sexternalId stype sstem aoptions aanswer sreference sanalysis sanswerSource astemImages atopics nlevel sorigin smodel scitation bverified ncreated' +
      (q.written === undefined ? '' : ' owritten') + (q.example === undefined ? '' : ' sexample') +
      (q.support === undefined ? '' : ' osupport') +
      (q.sourceOffset === undefined ? '' : ' nsourceOffset'));
    if (q.example !== undefined) check(keys.has(q.example) && q.example !== q.key);
    if (q.support !== undefined) support(q.support, q.citation);
    if (q.sourceOffset !== undefined) check(position(q.citation, q.sourceOffset));
    if (q.written !== undefined) shape(q.written, 'sform sunit stolerance ndigits');
    const code = q.id + '/' + q.revision;
    check(papers.has(q.paper) && q.revision > 0 && !qRevisions.has(code) && TYPES.includes(q.type) &&
      ORIGINS.includes(q.origin) && [1, 2, 3].includes(q.level) && optional(q.citation, citations) &&
      q.topics.every((t: string) => topics.has(t)) && q.options.every((v: string) => typeof v === 'string') &&
      q.answer.every((v: string) => typeof v === 'string') && !questionIssue(q));
    distinct(q.topics);
    q.stemImages?.forEach((img: StemImage) => {
      shape(img, 'iid nwidth nheight nsize smime ssha256' + (img.alt === undefined ? '' : ' salt'));
    });
    qRevisions.add(code);
    lookup.set(q.key, q);
  }
  for (const p of s.papers) {
    shape(p, 'iid sname schapter akeys ncreated nupdated barchived' +
      (p.semester === undefined ? '' : ' ssemester') + (p.major === undefined ? '' : ' smajor') +
      (p.section === undefined ? '' : ' ssection') +
      (p.remoteCode === undefined && p.remoteVersion === undefined ? '' : ' sremoteCode sremoteVersion'));
    if (p.remoteCode !== undefined) check(/^C\d{6}-P\d{6}$/.test(p.remoteCode) &&
      /^[A-Za-z0-9_-]{1,100}$/.test(p.remoteVersion || ''));
    check((p.semester || '').length <= 80 && (p.major || '').length <= 80 &&
      (p.section === undefined || ['chapter', 'assessment', 'other'].includes(p.section)));
    distinct(p.keys);
    check(!!p.name && p.name.length <= 160 && p.keys.length <= 500 && p.keys.every((k: string) => lookup.get(k)?.paper === p.id));
    distinct(p.keys.map((k: string) => lookup.get(k)?.id || ''));
  }
  distinct(s.favorites);
  distinct(s.excluded);
  check(s.favorites.every((v: string) => logical.has(v)) && s.excluded.every((v: string) => keys.has(v)));
  distinct(s.sessions.map((r: Session) => r.id));
  for (const r of s.sessions) {
    shape(r, 'iid stitle smode stask aitems ncursor nstarted nfinished binstant nlimit' +
      (r.planKeys === undefined ? '' : ' aplanKeys') + (r.planTasks === undefined ? '' : ' aplanTasks'));
    if (r.planTasks !== undefined) {
      check(!!r.planKeys && r.planTasks.length === r.planKeys.length && (!r.task || r.planTasks[0] === r.task) &&
        r.planTasks.every((id: string) => practiceTasks.has(id) && practicePlan.get(id) === practicePlan.get(r.task)));
      const counted = new Set<string>();
      for (let i = 0; i < r.planTasks.length; i++) {
        const target = r.planTasks[i];
        const task = practiceTasks.get(target);
        const aliases = taskAliases.get(target);
        const q = lookup.get(r.planKeys?.[i] || '');
        if (!task || !q || counted.has(q.id)) throw new UserError('备份的练习关联缺失或重复。');
        check(q.verified && q.topics.some((topic: string) => (aliases?.get(topic) || topic) === task.topic));
        counted.add(q.id);
      }
    }
    if (r.planKeys !== undefined) {
      distinct(r.planKeys);
      check(r.mode === '刷题' && r.finished > 0 && (r.planKeys.length > 0) === !!r.task &&
        r.planKeys.length <= r.items.length && r.planKeys.every((k: string) =>
          r.items.some((a: ResponseItem) => a.key === k && answered(a))));
    }
    check(r.mode === '模拟' ? r.limit >= 1 && r.limit <= 480 && !r.instant : r.limit === 0);
    check(MODES.includes(r.mode) && optional(r.task, tasks) && r.cursor < r.items.length && r.items.length <= 500);
    distinct(r.items.map((a: ResponseItem) => a.key));
    for (const a of r.items) {
      shape(a, 'ikey apicked ablanks stext tink bseen bassisted bchecked sself sverdict nat sdate nseconds sreason sadvice');
      const q = lookup.get(a.key);
      if (!q) throw new UserError('历史题目版本缺失。');
      check(!a.self || (a.checked && needsSelf(q) && answered(a)));
      check(r.mode !== '背题' ? ((!r.finished || a.checked) && (!a.checked || a.verdict === verdict(q, a))) : !a.checked);
      check(q.verified && a.blanks.length === blankCount(q) && a.blanks.every((v: string) => typeof v === 'string') &&
        new Set<number>(a.picked).size === a.picked.length && a.picked.every((n: number) => Number.isInteger(n) && n >= 0 && n < q.options.length) &&
        ['', '正确', '错误', '部分正确'].includes(a.self) && ['', 'right', 'wrong', 'partial', 'self'].includes(a.verdict) &&
        (a.checked ? validDay(a.date) && a.at > 0 && !!a.verdict : !a.date && !a.at && !a.verdict) && safeInk(a.ink));
    }
  }
  distinct(s.notes.map((n: Note) => n.id));
  for (const n of s.notes) {
    shape(n, 'iid stopic skey scitation stitle sbody bcard sdue ninterval nchanged' +
      (n.trace === undefined ? '' : ' atrace') +
      (n.peer === undefined ? '' : ' apeer') +
      (n.support === undefined ? '' : ' osupport') +
      (n.sourceOffset === undefined ? '' : ' nsourceOffset') +
      (n.ink !== undefined ? ' tink' : '') + (n.cloze !== undefined ? ' bcloze' : ''));
    if (n.trace) {
      const numbers = new Set<number>();
      check(n.trace.length <= 24);
      for (const ref of n.trace) {
        shape(ref, 'nturn icitation noffset');
        check(Number.isSafeInteger(ref.turn) && ref.turn >= 1 && !numbers.has(ref.turn) &&
          citations.has(ref.citation) && position(ref.citation, ref.offset));
        numbers.add(ref.turn);
      }
    }
    if (n.peer) {
      checkReview(n.peer, 1);
      check(n.peer.every((m: PeerMark) => m.target === 'lesson'));
    }
    if (n.support !== undefined) support(n.support, n.citation);
    if (n.sourceOffset !== undefined) check(position(n.citation, n.sourceOffset));
    check((!n.ink || safeInk(n.ink)) && (!n.cloze || n.card));
    check(optional(n.topic, topics) && optional(n.key, keys) && optional(n.citation, citations) && validDay(n.due) && n.interval <= 60);
  }
  distinct(s.chats.map((c: ChatTurn) => c.id));
  for (const c of s.chats) {
    shape(c, 'iid ithread stopic skey scitation sprompt sanswer smodel ntime' +
      (c.sourceOffset === undefined ? '' : ' nsourceOffset'));
    if (c.sourceOffset !== undefined) check(position(c.citation, c.sourceOffset));
    check(optional(c.topic, topics) && optional(c.key, keys) && optional(c.citation, citations));
  }
  distinct(s.usage.map((u: Usage) => u.id));
  for (const u of s.usage) shape(u, 'iid sprofile smodel skind ntime ninput noutput nms soutcome' +
    (u.estimate === undefined ? '' : ' sestimate'));
  distinct(s.jobs.map((j: Job) => j.id));
  for (const j of s.jobs) {
    shape(j, 'iid stitle skind sprofile smodel ncreated abatches spaper sstate tdraft' +
      (j.peer === undefined ? '' : ' apeer'));
    if (j.peer) {
      checkReview(j.peer, j.kind === 'AI 规划' ? 300 : 60);
      check(j.peer.every((m: PeerMark) => j.kind === 'AI 规划' ? /^p[0-9]{1,3}$/.test(m.target) :
        j.kind === 'AI 出题' && keys.has(m.target)));
    }
    check(optional(j.paper, papers) && j.draft.length <= 262144 && j.batches.length <= 100);
    distinct(j.batches.map((b: Batch) => b.id));
    for (const b of j.batches) {
      shape(b, 'iid stopic scitation nlevel atypes ncount naccepted sstate serror' +
        (b.extraCitations === undefined ? '' : ' aextraCitations') +
        (b.outputs === undefined ? '' : ' aoutputs') +
        (b.support === undefined ? '' : ' osupport') +
        (b.drill === undefined ? '' : ' sdrill') +
        (b.lesson === undefined ? '' : ' ilesson nlessonChanged') +
        (b.example === undefined ? '' : ' sexample') + (b.offsets === undefined ? '' : ' aoffsets'));
      if (b.outputs) {
        distinct(b.outputs);
        check(j.kind === 'AI 出题' && b.outputs.length <= b.accepted && b.outputs.every((k: string) => keys.has(k)));
      }
      if (b.support !== undefined) {
        check(j.kind === 'AI 出题');
        support(b.support, b.citation);
      }
      if (b.drill !== undefined) check(j.kind === 'AI 出题' && DRILL_STYLES.includes(b.drill));
      if (b.lesson !== undefined) check(j.kind === 'AI 出题' && !!b.lessonChanged);
      if (b.example !== undefined) check(j.kind === 'AI 出题' && keys.has(b.example));
      if (b.offsets) {
        const refs = (b.citation ? [b.citation] : []).concat(b.extraCitations || []);
        check(refs.length === b.offsets.length && b.offsets.every((n: number, i: number) => position(refs[i], n)));
      }
      if (b.extraCitations) {
        distinct(b.extraCitations);
        check(b.extraCitations.length <= 5 && (!b.extraCitations.length || !!b.citation) &&
          b.extraCitations.every((id: string) => citations.has(id) && id !== b.citation));
      }
      check(optional(b.topic, topics) && optional(b.citation, citations) && b.types.every((v: string) => TYPES.includes(v)) &&
        b.count <= 10 && b.accepted <= b.count);
    }
  }
}

export function expectedFiles(s: Space): Map<string, number> {
  const out = new Map<string, number>();
  const add = (hash: string, size: number): void => {
    check(digest(hash) && (!out.has(hash) || out.get(hash) === size));
    out.set(hash, size);
  };
  s.sources.forEach((src: Source) => add(src.digest, src.size));
  s.questions.forEach((q: Edition) => q.stemImages?.forEach((img: StemImage) => add(img.sha256, img.size)));
  return out;
}

export function parsePackage(text: string): Envelope {
  try {
    requireThat(text.length <= MAX_BACKUP && bytesOf(text) <= MAX_BACKUP, '备份超过 64 MiB。');
    const envelope = JSON.parse(text) as Envelope;
    shape(envelope, 'sformat nschema ssha256 tpayload');
    requireThat(envelope.format === PACKAGE_FORMAT && envelope.schema === SCHEMA, '备份类型或数据版本不支持，请使用同版本题岸 Offline 导出的文件。');
    check(digest(envelope.sha256));
    return envelope;
  } catch (e) {
    if (e instanceof UserError) throw e;
    throw new UserError('无法识别备份，请检查文件是否完整。');
  }
}

export function parsePayload(text: string): Payload {
  try {
    const payload = JSON.parse(text) as Payload;
    shape(payload, 'ospace afiles');
    verifyRecords(payload.space);
    const expected = expectedFiles(payload.space);
    let size = 0;
    for (const f of payload.files) {
      shape(f, 'sdigest nsize tbase64');
      check(expected.get(f.digest) === f.size && f.base64.length === 4 * Math.ceil(f.size / 3));
      size += f.size;
      expected.delete(f.digest);
    }
    check(!expected.size && size <= MAX_ASSETS);
    return payload;
  } catch (e) {
    if (e instanceof UserError) throw e;
    throw new UserError('备份内容无效或不完整，原空间未更改。');
  }
}

export interface AssetEntry { digest: string; size: number; }
export interface Directory { format: string; schema: number; space: Space; files: AssetEntry[]; }

// Only content hashes enter the directory. Restore never passes a supplied path to the filesystem.
export function parseDirectory(text: string): Directory {
  try {
    const d = JSON.parse(text) as Directory;
    shape(d, 'sformat nschema ospace afiles');
    requireThat(d.format === PACKAGE_FORMAT && d.schema === SCHEMA, '备份类型或版本不支持，请使用兼容版本。');
    verifyRecords(d.space);
    const expected = expectedFiles(d.space);
    for (const f of d.files) {
      shape(f, 'sdigest nsize');
      check(f.size > 0 && f.size <= 16777216 && expected.get(f.digest) === f.size);
      expected.delete(f.digest);
    }
    check(!expected.size);
    return d;
  } catch (e) {
    if (e instanceof UserError) throw e;
    throw new UserError('备份清单无效或不完整，原空间未更改。');
  }
}
