import { Question } from '../model/Quiz';
import { uid, dateKey } from './Common';

export const SCHEMA: number = 1;
export const GOAL_TYPES: string[] = ['课程学习', '升学', '资格考试', '技能学习', '知识探索', '自定义'];
export const MODES: string[] = ['刷题', '背题', '诊断', '模拟'];
export const TYPES: string[] = ['single', 'multiple', 'judge', 'fill', 'short'];
export const DIFFICULTY: string[] = ['基础', '进阶', '挑战'];
export const ORIGINS: string[] = ['本地导入', '自主编写', 'AI 原创', 'AI 变式', '示例', '资料提取', '远端题库'];
export const STATES: string[] = ['草稿', '学习中', '已暂停', '已归档'];
export const REASONS: string[] = ['概念不清', '计算有误', '记忆混淆', '审题疏漏', '方法不熟', '时间不足', '需要资料'];

export interface DayOverride { date: string; minutes: number; }
export interface Goal {
  title: string;
  type: string;
  target: string;
  ability: string;
  basis: string;
  deadline: string;
  priority: number;
  weekdays: number;
  weekends: number;
  days: number[];
  overrides: DayOverride[];
  reserve: number;
  minTask: number;
  preference: string;
  scope: string;
  source: string;
  verified: string;
}

export interface TopicEdge {
  kind: string;
  target: string;
}

export interface Topic {
  id: string;
  title: string;
  module: string;
  objective: string;
  requires: string[];
  minutes: number;
  priority: number;
  confidence: string;
  locked: string;
  skipped: boolean;
  source: string;
  target: number;
  minima?: number[];
  area?: string;
  chapters?: string[];
  skills?: string[];
  concept?: string;
  level?: number;
  assessment?: string;
  outlines?: string[];
  links?: TopicEdge[];
  aliasIds?: string[];
  extraSources?: string[];
  extraOffsets?: number[];
  sourceOffset?: number;
}

export interface GoalVersion {
  guideStep?: number;
  id: string;
  goal: Goal;
  topics: Topic[];
  time: number;
  origin: string;
}

export interface Task {
  id: string;
  topic: string;
  title: string;
  kind: string;
  date: string;
  minutes: number;
  locked: boolean;
  count: number;
}

export const ROUTINES: string[] = ['灵活推荐', '每周巩固', '定期模拟'];

export interface CheckIn {
  date: string;
  kind: string;
  minutes: number;
  topic: string;
}

export interface Plan {
  stages?: string[];
  routine?: string;
  checkins?: CheckIn[];
  id: string;
  goalVersion: string;
  created: number;
  start: string;
  end: string;
  tasks: Task[];
  required: number;
  capacity: number;
  missing: string[];
  warnings: string[];
  reason: string;
}

export interface Activity {
  id: string;
  task: string;
  topic: string;
  kind: string;
  date: string;
  minutes: number;
  detail: string;
}

export interface Paper {
  remoteCode?: string;
  remoteVersion?: string;
  id: string;
  name: string;
  chapter: string;
  semester?: string;
  major?: string;
  section?: string;
  keys: string[];
  created: number;
  updated: number;
  archived: boolean;
}

// An edition is immutable once used. A paper points to current keys, a session to frozen keys.
export interface TextLink { id: string; offset: number; }

export interface Edition extends Question {
  support?: TextLink;
  key: string;
  revision: number;
  paper: string;
  externalId: string;
  topics: string[];
  level: number;
  origin: string;
  model: string;
  citation: string;
  sourceOffset?: number;
  example?: string;
  verified: boolean;
  created: number;
}

export interface ResponseItem {
  key: string;
  picked: number[];
  blanks: string[];
  text: string;
  ink: string;
  seen: boolean;
  assisted: boolean;
  checked: boolean;
  self: string;
  verdict: string;
  at: number;
  date: string;
  seconds: number;
  reason: string;
  advice: string;
}

export interface Session {
  // Explicitly linked free practice. Only this subset can advance the chosen plan task.
  planKeys?: string[];
  // Same order as planKeys, only needed when the user links a mixed paper to several tasks.
  planTasks?: string[];
  id: string;
  title: string;
  mode: string;
  task: string;
  items: ResponseItem[];
  cursor: number;
  started: number;
  finished: number;
  instant: boolean;
  limit: number;
}

export interface Source {
  id: string;
  name: string;
  kind: string;
  version: number;
  digest: string;
  size: number;
  created: number;
  tag: string;
  archived: boolean;
  warnings: string[];
  acquired?: string;
}

export interface Chunk {
  id: string;
  source: string;
  page: number;
  section: string;
  text: string;
  hash?: string;
  revised?: boolean;
}

export interface PeerMark {
  target: string;
  label: string;
  model: string;
  time: number;
  same: boolean;
  status: string;
  reason: string;
  revision: string;
  answer: string;
}

export interface NoteSource {
  turn: number;
  citation: string;
  offset: number;
}

export interface Note {
  support?: TextLink;
  trace?: NoteSource[];
  peer?: PeerMark[];
  sourceOffset?: number;
  id: string;
  topic: string;
  key: string;
  citation: string;
  title: string;
  body: string;
  card: boolean;
  ink?: string;
  cloze?: boolean;
  due: string;
  interval: number;
  changed: number;
}

export interface ChatTurn {
  sourceOffset?: number;
  id: string;
  thread: string;
  topic: string;
  key: string;
  citation: string;
  prompt: string;
  answer: string;
  model: string;
  time: number;
}

export const DRILL_STYLES: string[] = ['基础回忆', '辨析条件', '分步推理', '迁移应用'];

export interface Batch {
  support?: TextLink;
  drill?: string;
  outputs?: string[];
  lesson?: string;
  lessonChanged?: number;
  extraCitations?: string[];
  offsets?: number[];
  example?: string;
  id: string;
  topic: string;
  citation: string;
  level: number;
  types: string[];
  count: number;
  accepted: number;
  state: string;
  error: string;
}

export interface Job {
  peer?: PeerMark[];
  id: string;
  title: string;
  kind: string;
  profile: string;
  model: string;
  created: number;
  batches: Batch[];
  paper: string;
  state: string;
  draft: string;
}

export interface Usage {
  id: string;
  profile: string;
  model: string;
  kind: string;
  time: number;
  input: number;
  output: number;
  ms: number;
  outcome: string;
  estimate?: string;
}

export interface SpaceHeader {
  id: string;
  title: string;
  state: string;
  created: number;
}

export interface Space extends SpaceHeader {
  versions: GoalVersion[];
  planId: string;
  plans: Plan[];
  activity: Activity[];
  papers: Paper[];
  questions: Edition[];
  sessions: Session[];
  favorites: string[];
  excluded: string[];
  sources: Source[];
  chunks: Chunk[];
  notes: Note[];
  chats: ChatTurn[];
  jobs: Job[];
  usage: Usage[];
}

export interface Preferences {
  active: string;
  theme: string;
  motion: boolean;
  instant: boolean;
  advance: boolean;
  delayMs: number;
  comments: boolean;
  dailySize: number;
  ink: string;
  profile: string;
}

export function preferences(): Preferences {
  return { active: '', theme: '跟随系统', motion: true, instant: true, advance: false, delayMs: 500, comments: true, dailySize: 10, ink: '', profile: '' };
}

export function newGoal(title: string = ''): Goal {
  return { title: title, type: '课程学习', target: '', ability: '', basis: '', deadline: '', priority: 2,
    weekdays: 45, weekends: 60, days: [0, 1, 2, 3, 4, 5, 6], overrides: [], reserve: 10, minTask: 5,
    preference: '理解优先', scope: '', source: '', verified: '' };
}

export function newTopic(title: string = '', module: string = '核心知识'): Topic {
  return { id: uid('topic'), title: title, module: module, objective: '', requires: [], minutes: 25, priority: 2,
    confidence: '未自评', locked: '', skipped: false, source: '', target: 5 };
}

export function newSpace(goal: Goal = newGoal('我的学习空间'), topics: Topic[] = [], origin: string = '手动'): Space {
  const now = Date.now();
  const v: GoalVersion = { id: uid('v'), goal: goal, topics: topics, time: now, origin: origin };
  return { id: uid('space'), title: goal.title, state: '草稿', created: now,
    versions: [v], planId: '', plans: [], activity: [], papers: [], questions: [], sessions: [], favorites: [],
    excluded: [], sources: [], chunks: [], notes: [], chats: [], jobs: [], usage: [] };
}

export function current(s: Space): GoalVersion {
  return s.versions[s.versions.length - 1];
}

export function activePlan(s: Space): Plan | undefined {
  return s.plans.find((p: Plan) => p.id === s.planId);
}

export function topicTitle(s: Space, id: string): string {
  if (!id) return '未关联';
  const merged = current(s).topics.find((t: Topic) => t.aliasIds?.includes(id));
  if (merged) return merged.title;
  for (let i = s.versions.length - 1; i >= 0; i--) {
    const topic = s.versions[i].topics.find((t: Topic) => t.id === id);
    if (topic) return topic.title;
  }
  return '历史知识点';
}

export function newNote(topic: string = '', citation: string = '', key: string = ''): Note {
  return { id: uid('note'), topic: topic, key: key, citation: citation, title: '', body: '', card: false,
    due: dateKey(), interval: 0, changed: Date.now() };
}
