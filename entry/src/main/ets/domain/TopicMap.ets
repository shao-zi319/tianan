import { Topic, TopicEdge, DIFFICULTY } from './Types';
import { normalized, requireThat, unique, UserError } from './Common';

export const CONCEPTS: string[] = ['记忆', '概念', '计算', '应用', '实验', '其他'];
export const RELATIONS: string[] = ['组成', '关联', '易混淆', '应用'];

export function listTerms(value: string): string[] {
  return unique(value.split(/[、,，;；\n]/).map((text: string) => text.trim()).filter((text: string) => !!text));
}

function shortList(values: string[] | undefined, limit: number, label: string): void {
  if (values === undefined) return;
  requireThat(Array.isArray(values) && values.length <= limit && values.every((text: string) =>
    typeof text === 'string' && !!text.trim() && text.length <= 160) && unique(values).length === values.length,
    label + '最多 ' + limit + ' 项，每项应为 1 至 160 字且不重复。');
}

export function validateMap(topics: Topic[]): void {
  const ids = new Set<string>(topics.map((t: Topic) => t.id));
  const aliases = new Set<string>();
  const parts = new Map<string, string[]>();
  for (const t of topics) {
    requireThat((t.area || '').length <= 100 && (t.assessment || '').length <= 300 &&
      (!t.concept || CONCEPTS.includes(t.concept)) && (t.level === undefined || [1,2,3].includes(t.level)),
      '请检查「' + t.title + '」的科目、考核方式、知识类型和难度。');
    shortList(t.chapters, 40, '所属章节');
    shortList(t.skills, 60, '小技能');
    shortList(t.outlines, 100, '大纲条目');
    shortList(t.aliasIds, 300, '归并编号');
    shortList(t.extraSources, 40, '附加资料');
    requireThat(!t.extraSources?.includes(t.source), '同一段原文不能重复关联。');
    for (const id of t.aliasIds || []) {
      requireThat(!ids.has(id) && !aliases.has(id), '同一编号不能分配给多个知识点。');
      aliases.add(id);
    }
    const seen = new Set<string>();
    const children: string[] = [];
    for (const link of t.links || []) {
      const key = link.kind + '/' + link.target;
      requireThat(RELATIONS.includes(link.kind) && ids.has(link.target) && link.target !== t.id && !seen.has(key),
        '「' + t.title + '」存在重复或失效的知识点关系。');
      seen.add(key);
      if (link.kind === '组成') children.push(link.target);
    }
    if (children.length) parts.set(t.id, children);
  }
  const visited = new Set<string>();
  const path = new Set<string>();
  const visit = (id: string): void => {
    if (visited.has(id)) return;
    if (path.has(id)) throw new UserError('组成关系形成了循环，请核对父项与子项。');
    path.add(id);
    for (const child of parts.get(id) || []) visit(child);
    path.delete(id);
    visited.add(id);
  };
  parts.forEach((children: string[], id: string) => { visit(id); });
}

// Keep aliases in each version, not in the question rows. Restoring an earlier
// plan thus restores the earlier mappings without changing any answer key.
export function topicAliases(topics: Topic[]): Map<string, string> {
  const aliases = new Map<string, string>();
  for (const t of topics) {
    for (const old of t.aliasIds || []) aliases.set(old, t.id);
  }
  return aliases;
}

export function resolveIds(ids: string[], aliases: Map<string, string>): string[] {
  if (!aliases.size) return ids;
  return unique(ids.map((id: string) => aliases.get(id) || id));
}

export function belongsTo(t: Topic, id: string): boolean {
  return t.id === id || !!t.aliasIds?.includes(id);
}

export function traitLabel(t: Topic): string {
  return [t.concept || '', t.level ? DIFFICULTY[t.level - 1] : '', t.assessment || '']
    .filter((v: string) => !!v).join(' · ');
}

export function relationLabel(t: Topic, topics: Topic[]): string {
  return (t.links || []).map((edge: TopicEdge) => edge.kind + ' · ' +
    (topics.find((row: Topic) => row.id === edge.target)?.title || '已移除')).join('、');
}

export function pathsOf(t: Topic): string[] {
  const group = (t.area ? t.area + ' / ' : '') + (t.module || '未分组');
  return t.chapters?.length ? t.chapters.map((c: string) => group + ' / ' + c) : [group];
}

export interface Branch { path: string; topics: Topic[]; }
export function branches(topics: Topic[]): Branch[] {
  const grouped = new Map<string, Branch>();
  for (const t of topics) {
    for (const path of pathsOf(t)) {
      let group = grouped.get(path);
      if (!group) {
        group = {path: path, topics: []};
        grouped.set(path, group);
      }
      group.topics.push(t);
    }
  }
  return Array.from(grouped.values());
}

export function outlineTopics(topics: Topic[], item: string): Topic[] {
  const key = normalized(item);
  return topics.filter((t: Topic) => normalized(t.title) === key ||
    (t.outlines || []).some((o: string) => normalized(o) === key));
}

export function similarNames(topics: Topic[]): string[] {
  const groups = new Map<string, string[]>();
  for (const t of topics) {
    const key = normalized(t.title).replace(/[\s·—“”'"\-_,，.:：、；;()（）]/g, '');
    if (!key) continue;
    const names = groups.get(key) || [];
    names.push(t.title);
    groups.set(key, names);
  }
  return Array.from(groups.values()).filter((arr: string[]) => arr.length > 1)
    .map((arr: string[]) => arr.join('、'));
}
