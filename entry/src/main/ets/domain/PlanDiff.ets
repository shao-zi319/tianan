import { questionName } from '../model/Validation';
import { DIFFICULTY, TYPES, DayOverride, Goal, GoalVersion, Plan, Space, Topic } from './Types';
import { WEEK, brief } from './Common';
import { pathsOf, relationLabel, traitLabel } from './TopicMap';

// Compare the actual snapshots by stable topic ID. A title edit does not count as a new subject.
function compareField(rows: string[], label: string, before: string, after: string): void {
  if (before !== after) rows.push(label + '　' + (before ? brief(before, 52) : '未设置') + ' → ' + (after ? brief(after, 52) : '未设置'));
}

function calendar(g: Goal): string {
  return g.days.slice().sort((a: number, b: number) => a - b).map((v: number) => WEEK[v]).join('、');
}

function overrides(g: Goal): string {
  return g.overrides.slice().sort((a: DayOverride, b: DayOverride) => a.date.localeCompare(b.date))
    .map((o: DayOverride) => o.date + (o.minutes ? ' ' + o.minutes + ' 分钟' : ' 休息')).join('，');
}

function agenda(p: Plan): Map<string, string> {
  const values = new Map<string, string>();
  for (const t of p.tasks) {
    const row = t.date + ' ' + (t.kind === '学习' ? t.minutes + ' 分钟' : t.count + ' 题');
    values.set(t.topic, (values.has(t.topic) ? values.get(t.topic) + '、' : '') + row);
  }
  return values;
}

function topicLabel(t: Topic, v: GoalVersion): string {
  if (t.skipped) return '暂不安排';
  const pre = t.requires.map((id: string) => v.topics.find((a: Topic) => a.id === id)?.title || '').join('、');
  return t.minutes + ' 分钟、' + t.target + ' 题、优先级 ' + t.priority +
    (t.locked ? '，指定 ' + t.locked : '') + (pre ? '，前置 ' + pre : '');
}

export function comparePlans(a: Plan, b: Plan, left: GoalVersion, right: GoalVersion): string[] {
  const rows: string[] = [];
  const g = left.goal;
  const h = right.goal;
  compareField(rows, '目标', g.title, h.title);
  compareField(rows, '目标类型', g.type, h.type);
  compareField(rows, '当前基础', g.basis, h.basis);
  compareField(rows, '能力要求', g.ability, h.ability);
  compareField(rows, '优先级', String(g.priority), String(h.priority));
  compareField(rows, '学习偏好', g.preference, h.preference);
  compareField(rows, '截止日期', g.deadline || '滚动安排', h.deadline || '滚动安排');
  compareField(rows, '考试与方向', g.target, h.target);
  compareField(rows, '学习范围', g.scope, h.scope);
  compareField(rows, '范围来源', g.source, h.source);
  compareField(rows, '核对日期', g.verified, h.verified);
  compareField(rows, '学习日', calendar(g), calendar(h));
  compareField(rows, '工作日 / 周末分钟', g.weekdays + ' / ' + g.weekends, h.weekdays + ' / ' + h.weekends);
  compareField(rows, '例外日期', overrides(g), overrides(h));
  compareField(rows, '机动时间', g.reserve + '%', h.reserve + '%');
  compareField(rows, '最短任务', g.minTask + ' 分钟', h.minTask + ' 分钟');
  const before = agenda(a);
  const after = agenda(b);
  for (const t of right.topics) {
    const old = left.topics.find((item: Topic) => item.id === t.id);
    if (!old) {
      rows.push('新增「' + t.title + '」　' + (after.has(t.id) ? brief(after.get(t.id) || '', 72) : '未排期'));
      continue;
    }
    compareField(rows, '知识点更名', old.title, t.title);
    compareField(rows, t.title + ' · 所属目录', pathsOf(old).join('、'), pathsOf(t).join('、'));
    compareField(rows, t.title + ' · 知识类型与考核', traitLabel(old), traitLabel(t));
    compareField(rows, t.title + ' · 大纲', (old.outlines || []).join('、'), (t.outlines || []).join('、'));
    compareField(rows, t.title + ' · 技能', (old.skills || []).join('、'), (t.skills || []).join('、'));
    compareField(rows, t.title + ' · 关系', relationLabel(old, left.topics), relationLabel(t, right.topics));
    const merged = left.topics.filter((prior: Topic) => t.aliasIds?.includes(prior.id));
    if (merged.length) rows.push('归并到「' + t.title + '」　' + merged.map((prior: Topic) => prior.title).join('、'));
    compareField(rows, t.title + ' · 目标', old.objective, t.objective);
    compareField(rows, t.title + ' · 设置', topicLabel(old, left), topicLabel(t, right));
    if (t.minima || old.minima) {
      TYPES.forEach((type: string, i: number) => DIFFICULTY.forEach((level: string, j: number) => {
        const cell = i * DIFFICULTY.length + j;
        compareField(rows, t.title + ' · ' + level + questionName(type) + '最低题量',
          String(old.minima?.[cell] || 0), String(t.minima?.[cell] || 0));
      }));
    }
    compareField(rows, t.title + ' · 安排', before.get(t.id) || '无', after.get(t.id) || '无');
  }
  left.topics.forEach((t: Topic) => {
    if (!right.topics.some((item: Topic) => item.id === t.id || item.aliasIds?.includes(t.id))) rows.push('移出计划「' + t.title + '」');
  });
  compareField(rows, '复习安排', a.routine || '灵活推荐', b.routine || '灵活推荐');
  if (JSON.stringify(a.checkins || []) !== JSON.stringify(b.checkins || [])) {
    rows.push('小结和测验日程已调整　' + (a.checkins?.length || 0) + ' → ' + (b.checkins?.length || 0) + ' 项');
  }
  compareField(rows, '预计学习量', a.required + ' 分钟', b.required + ' 分钟');
  compareField(rows, '未完整覆盖', a.missing.length + ' 项', b.missing.length + ' 项');
  if (!rows.length) rows.push('学习范围、时间预算与任务安排一致。');
  return rows;
}

export function changesSince(s: Space, previous: Plan, next: Plan, proposed?: GoalVersion): string[] {
  const a = s.versions.find((v: GoalVersion) => v.id === previous.goalVersion);
  const b = proposed || s.versions.find((v: GoalVersion) => v.id === next.goalVersion);
  return a && b ? comparePlans(previous, next, a, b) : [];
}
