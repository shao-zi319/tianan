import { Activity, ChatTurn, Chunk, Edition, GoalVersion, Job, Note, Paper, Plan, Session, Source, Space,
  SpaceHeader, Usage } from './Types';
import { UserError, requireThat } from './Common';

export interface RowData {
  bucket: string;
  id: string;
  pos: number;
  text: string;
}

interface SpaceMeta extends SpaceHeader {
  planId: string;
  favorites: string[];
  excluded: string[];
}

export function metaRow(s: Space): RowData {
  const meta: SpaceMeta = { id: s.id, title: s.title, state: s.state, created: s.created, planId: s.planId,
    favorites: s.favorites, excluded: s.excluded };
  return { bucket: 'meta', id: s.id, pos: 0, text: JSON.stringify(meta) };
}

// Each question, response session and document chunk is an independent row.
// Unchanged history never needs rewriting when a new item is added to the beginning of a list.
export function toRows(s: Space): RowData[] {
  const list: RowData[] = [metaRow(s)];
  const add = (bucket: string, id: string, pos: number, record: Object): void => {
    list.push({ bucket: bucket, id: id, pos: pos, text: JSON.stringify(record) });
  };
  s.versions.forEach((v: GoalVersion, i: number) => add('versions', v.id, i, v));
  s.plans.forEach((v: Plan, i: number) => add('plans', v.id, i, v));
  s.activity.forEach((v: Activity, i: number) => add('activity', v.id, i, v));
  s.papers.forEach((v: Paper, i: number) => add('papers', v.id, s.papers.length - i, v));
  s.questions.forEach((v: Edition, i: number) => add('questions', v.key, i, v));
  s.sessions.forEach((v: Session, i: number) => add('sessions', v.id, s.sessions.length - i, v));
  s.sources.forEach((v: Source, i: number) => add('sources', v.id, i, v));
  s.chunks.forEach((v: Chunk, i: number) => add('chunks', v.id, i, v));
  s.notes.forEach((v: Note, i: number) => add('notes', v.id, s.notes.length - i, v));
  s.chats.forEach((v: ChatTurn, i: number) => add('chats', v.id, i, v));
  s.jobs.forEach((v: Job, i: number) => add('jobs', v.id, s.jobs.length - i, v));
  s.usage.forEach((v: Usage, i: number) => add('usage', v.id, i, v));
  return list;
}

export function fromRows(list: RowData[]): Space {
  const row = list.find((r: RowData) => r.bucket === 'meta');
  if (!row) throw new UserError('学习空间资料不完整，请恢复备份。');
  const m = JSON.parse(row.text) as SpaceMeta;
  const s: Space = { id: m.id, title: m.title, state: m.state, created: m.created, planId: m.planId,
    favorites: m.favorites, excluded: m.excluded, activity: [], versions: [], plans: [], sessions: [],
    papers: [], questions: [], chunks: [], sources: [], notes: [], jobs: [], usage: [], chats: [] };
  list.sort((a: RowData, b: RowData) => a.pos - b.pos);
  for (const r of list) {
    switch (r.bucket) {
      case 'versions': s.versions.push(JSON.parse(r.text) as GoalVersion); break;
      case 'plans': s.plans.push(JSON.parse(r.text) as Plan); break;
      case 'activity': s.activity.push(JSON.parse(r.text) as Activity); break;
      case 'papers': s.papers.push(JSON.parse(r.text) as Paper); break;
      case 'questions': s.questions.push(JSON.parse(r.text) as Edition); break;
      case 'sessions': s.sessions.push(JSON.parse(r.text) as Session); break;
      case 'sources': s.sources.push(JSON.parse(r.text) as Source); break;
      case 'chunks': s.chunks.push(JSON.parse(r.text) as Chunk); break;
      case 'notes': s.notes.push(JSON.parse(r.text) as Note); break;
      case 'chats': s.chats.push(JSON.parse(r.text) as ChatTurn); break;
      case 'jobs': s.jobs.push(JSON.parse(r.text) as Job); break;
      case 'usage': s.usage.push(JSON.parse(r.text) as Usage); break;
      case 'meta': break;
      default: throw new UserError('本地数据版本未知，请更新应用。');
    }
  }
  s.papers.reverse();
  s.sessions.reverse();
  s.notes.reverse();
  s.jobs.reverse();
  requireThat(s.versions.length > 0, '目标档案缺失。');
  return s;
}

export function partsOf(text: string): string[] {
  const result: string[] = [];
  let i = 0;
  while (i < text.length) {
    let end = Math.min(i + 64000, text.length);
    const last = text.charCodeAt(end - 1);
    if (end < text.length && last >= 0xD800 && last <= 0xDBFF) end--;
    result.push(text.slice(i, end));
    i = end;
  }
  return result;
}
