import { Workspace } from '../services/Workspace';
import { priorityTargets, PriorityTarget } from '../domain/Schedule';
import { changesSince } from '../domain/PlanDiff';
import { ROUTINES, activePlan, newGoal, newTopic, newSpace, Goal, Topic, Plan, GoalVersion, current, Space, GOAL_TYPES, Task, Chunk, Job, Source } from '../domain/Types';
import { activate, assignRecaps, describeChange, draftPlan, version, validateGoal, orderTopics } from '../domain/Planner';
import { dateKey, shortDay, copy, brief, requireThat, validDay } from '../domain/Common';
import { GOAL_STEPS, BASES, STYLES, PRIORITIES, examples, goalChecks, firstTopic, addOutline,
  storeDraft, openPapers, PaperOption, TopicBinding, paperPoint, attachPapers, ChapterOption, chapterOptions,
  appendChapters, studyYears, scopeAlerts, withStudyYear } from '../domain/GoalGuide';
import { searchChunks, cite, chunkOf } from '../domain/Library';
import { planSuggestions, Suggestions, planPaperMap } from '../domain/PlanningAI';
import { PracticeWaves } from '../pages/ShoreFlow';
import { GoalRhythm } from './GoalRhythm';
import { DropChoice } from './DropChoice';
import { materialTitle } from '../domain/PlanningGuide';
import { RemoteBanks } from './RemoteBanks';
import { PaperLinks } from './PaperLinks';
import { PaperMap, localPaperMap, linkCounts, retarget } from '../domain/PaperPlanning';
import { TopicStructure } from './TopicStructure';
import { combinePoints, dividePoint, removePoint, pointSources, editSource } from '../domain/TopicEdit';
import { Action, ItemRow, LineText, Field, Hint, Choice, SectionTitle, Metric, SwitchRow,
  ink, dim, panel, pale, accent, Icon, canvas, edge } from './Controls';

@Component
export struct GoalEditor {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State step: number = 0;
  @State reached: number = 0;
  @State goal: Goal = newGoal();
  @State topics: Topic[] = [];
  @State private timing: string = '';
  @State private pointMode: string = '';
  @State private adding: boolean = false;
  @State private pickPaper: boolean = false;
  @State private shownLinks: number = 0;
  @State more: boolean = false;
  @State scopeOpen: boolean = false;
  @State private scopeFile: number = -1;
  @State private fromPreview: boolean = false;
  private selectedRoutine: string = '';
  @State freeText: boolean = false;
  @State batch: boolean = false;
  @State input: string = '';
  @State day: string = dateKey();
  @State special: number = 0;
  @State focus: number = -1;
  @State point: Topic = newTopic();
  @State query: string = '';
  @State shownSources: number = 6;
  @State preview: Plan | undefined = undefined;
  @State proposed: GoalVersion | undefined = undefined;
  @State visible: number = 0;
  @State private showPriority: boolean = false;
  @State private priorityRows: PriorityTarget[] = [];
  @State visibleTopics: number = 0;
  @State shownPapers: number = 0;
  @State private selectingRemote: boolean = false;
  @State private checkingLinks: boolean = false;
  @State private linkKeys: string[] = [];
  private remoteBack: () => boolean = () => false;
  private remoteDirty: () => boolean = () => false;
  @State bindings: TopicBinding[] = [];
  @State changes: string[] = [];
  @State undoLabel: string = '';
  private undoTopics: Topic[] = [];
  private undoBindings: TopicBinding[] = [];
  @State shownChanges: number = 5;
  @State advice: Suggestions = {clarify: [], stages: []};
  @State private filesOpen: boolean = false;
  @State private fileId: string = '';
  @State private filesShown: number = 0;
  @State private chapters: ChapterOption[] = [];
  @State private chaptersShown: number = 0;
  @State private chosen: string[] = [];
  private review: boolean = false;
  private materials: Source[] = [];
  private isNew: boolean = false;
  private existing: boolean = false;
  private origin: string = '手动';
  private initial: string = '';
  private history: number[] = [];
  private options: PaperOption[] = [];
  private originalPoint: string = '';

  aboutToAppear(): void {
    this.existing = this.ws.router.id === 'existing' && this.ws.hasSpace();
    this.isNew = this.ws.router.page === '新建目标' && !this.existing;
    if (!this.isNew) {
      const v = this.ws.pendingVersion || current(this.ws.space);
      this.goal = copy(v.goal);
      if (this.existing && v.origin === '题库导入' && this.goal.title === '本地题库') this.goal.title = '';
      this.topics = copy(v.topics);
      this.review = !!this.ws.pendingVersion;
      this.origin = this.review || v.guideStep !== undefined ? v.origin : '手动修订';
      this.materials = this.ws.space.sources.filter((f: Source) => !f.archived).reverse();
      if (this.ws.router.id === 'resume') {
        this.step = v.guideStep ?? 3;
        this.history = [0, 1, 2].slice(0, this.step);
      }
      if (['review', 'review-ready'].includes(this.ws.router.id)) {
        const j = this.ws.space.jobs.find((job: Job) => job.id === this.ws.router.detail);
        if (j) {
          try {
            this.advice = planSuggestions(j);
            this.setMap(planPaperMap(this.ws.space, j, v));
          } catch (e) { this.ws.fail(e as Error); }
        }
        this.step = 3;
      }
      if (this.ws.router.id === 'paper-local') {
        this.step = 3;
        try {
          const local = localPaperMap(this.ws.space, JSON.parse(this.ws.router.detail) as string[]);
          this.origin = local.version.origin;
          this.topics = copy(local.version.topics);
          this.review = true;
          this.setMap(local);
        } catch (e) { this.ws.fail(e as Error); }
      }
      if (this.ws.router.id === 'chapters') {
        this.step = 3;
        this.filesOpen = true;
        if (this.ws.router.detail) this.startChapters(this.ws.router.detail);
      }
      this.ws.pendingVersion = undefined;
      this.options = openPapers(this.ws.space);
      this.freeText = !!this.goal.basis && !BASES.includes(this.goal.basis);
      if (!this.existing) this.reached = this.ws.router.id === 'resume' && !this.topics.length ?
        this.step : this.topics.length ? 4 : 3;
    }
    this.initial = this.draftKey();
    this.ws.hasEdits = () => this.focus >= 0 || this.changed() || (this.selectingRemote && this.remoteDirty());
    this.ws.backHandler = (): boolean => {
      if (this.selectingRemote) {
        if (!this.remoteBack()) {
          const leave = (): void => { this.selectingRemote = false; this.ws.jump(); };
          if (this.remoteDirty()) this.ws.confirmLeave(leave);
          else leave();
        }
        return true;
      }
      if (this.checkingLinks) { this.checkingLinks = false; this.ws.jump(); return true; }
      if (this.focus >= 0 && this.pointMode) { this.pointMode = ''; this.ws.jump(); return true; }
      if (this.focus >= 0) { this.leavePoint(); return true; }
      if (this.timing) { this.timing = ''; this.ws.jump(); return true; }
      if (this.scopeOpen) { this.leaveScope(); return true; }
      if (this.more) { this.more = false; this.ws.jump(); return true; }
      if (this.pickPaper) { this.pickPaper = false; this.ws.jump(); return true; }
      if (this.filesOpen) { this.endChapters(); return true; }
      if (this.batch) { this.batch = false; this.ws.jump(); return true; }
      if (this.adding) { this.adding = false; this.ws.jump(); return true; }
      const last = this.history.pop();
      if (last !== undefined) { this.navigate(last, false); return true; }
      if (!this.changed()) return false;
      const save = this.canSave() && !this.bindings.length && !!this.goal.title.trim();
      this.getUIContext().showAlertDialog({ title: save ? '保留这次编辑？' : '放弃这次编辑？',
        message: save ? '保存为草稿后，可以在计划页继续。' : '返回将放弃本次修改，已保存的内容不变。',
        primaryButton: { value: save ? '保存草稿' : '继续编辑', action: () => { if (save) this.saveDraft(); } },
        secondaryButton: { value: '放弃修改', action: () => { this.ws.pop(); } }
      });
      return true;
    };
    if (this.ws.router.id === 'map') {
      this.step = 3;
      const i = this.topics.findIndex((t: Topic) => t.id === this.ws.router.detail);
      if (i >= 0) this.editPoint(i);
    }
    if (this.ws.router.id === 'scope') {
      this.step = 1;
      this.scopeOpen = true;
    }
    if (this.ws.router.id === 'outline') {
      this.step = 3;
      this.editPoint(this.topics.length);
      const label = this.ws.router.detail;
      this.point.title = brief(label, 100);
      this.point.outlines = [label];
    }
    if (this.ws.router.id === 'today') { this.step = 2; this.timing = '微调'; }
    if (this.ws.router.id === 'paper-local' && this.linkKeys.length) this.navigate(4);
    if (this.ws.router.id === 'review-ready' && this.topics.length && !this.advice.clarify.length) this.navigate(4);
    if (this.ws.router.id === 'replan' && this.topics.length) this.navigate(4, false);
  }

  private canSave(): boolean {
    return this.isNew || (!this.ws.space.planId && this.ws.space.state === '草稿');
  }

  private setMap(map: PaperMap): void {
    this.bindings = map.links;
    this.linkKeys = map.keys;
  }

  private bindingSummary(): string {
    const papers = new Set<string>();
    let count = 0;
    for (const b of this.bindings) {
      papers.add(b.paper);
      count += b.keys.length;
    }
    const waiting = this.reviewKeys().length - count;
    return papers.size + ' 套试卷 · 关联 ' + count + ' 题' + (waiting ? ' · ' + waiting + ' 题暂不关联' : '');
  }

  private reviewKeys(): string[] {
    const keys = new Set<string>(this.linkKeys);
    for (const b of this.bindings) for (const key of b.keys) keys.add(key);
    return Array.from(keys);
  }

  private updateLinks(next: TopicBinding[]): void {
    if (JSON.stringify(this.bindings) !== JSON.stringify(next)) {
      this.rememberTopics('关联调整');
      this.linkKeys = this.reviewKeys();
      this.topics = retarget(this.topics, this.bindings, next, this.isNew ? undefined : this.ws.space);
      this.bindings = next;
    }
    this.checkingLinks = false;
    this.navigate(4, false);
  }

  private draftKey(): string {
    return JSON.stringify(this.goal) + JSON.stringify(this.topics);
  }

  private changed(): boolean {
    return this.review || !!this.input.trim() || this.initial !== this.draftKey();
  }

  private newVersion(): GoalVersion {
    this.goal.title = this.goal.title.trim();
    if (this.goal.verified && !this.goal.source.trim()) this.goal.verified = '';
    return version(this.goal, this.topics, this.origin);
  }

  private convertInput(): void {
    if (!this.input.trim()) return;
    const next = addOutline(this.goal, this.topics, this.input);
    this.rememberTopics('批量添加');
    this.topics = next;
    this.input = '';
    this.batch = false;
    this.adding = false;
  }

  private navigate(next: number, remember: boolean = true): void {
    try {
      if (next > this.step) {
        requireThat(!!this.goal.title.trim(), '先给目标起个名字，也可以选择一个示例。');
        if (next >= 3) validateGoal(this.goal);
      }
      if (next === 4) {
        this.convertInput();
        requireThat(this.topics.length > 0, '先选一章资料、请 AI 拟稿，或自己写下要学的内容。');
        const v = this.newVersion();
        this.proposed = v;
        const source = this.isNew ? newSpace(v.goal, v.topics) : this.ws.space;
        const plan = draftPlan(source, v, dateKey(), this.canSave() && !this.review ? '初次规划' : this.origin,
          linkCounts(this.bindings));
        if (this.advice.stages.length) plan.stages = this.advice.stages.slice();
        else if (!this.review && !this.isNew && activePlan(source)?.stages?.length) {
          plan.stages = activePlan(source)?.stages?.slice();
        }
        if (this.selectedRoutine && this.selectedRoutine !== (plan.routine || ROUTINES[0])) {
          assignRecaps(source, v, plan, this.selectedRoutine, plan.start);
        }
        this.preview = plan;
        this.priorityRows = priorityTargets(plan, v.topics);
        this.showPriority = false;
        const previous = activePlan(this.ws.space);
        this.changes = !this.isNew && previous && this.preview ? changesSince(this.ws.space, previous, this.preview, v) : [];
        this.shownChanges = 5;
        this.visible = 0;
      }
      if (remember && next !== this.step) {
        const visited = this.history.indexOf(next);
        if (visited >= 0) this.history = this.history.slice(0, visited);
        else this.history.push(this.step);
      }
      if (this.filesOpen) this.endChapters();
      this.step = next;
      this.adding = false;
      this.pickPaper = false;
      this.batch = false;
      this.more = false;
      this.scopeOpen = false;
      this.timing = '';
      this.reached = Math.max(next, this.reached);
      this.focus = -1;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private saveDraft(destination: string = ''): void {
    try {
      requireThat(!this.bindings.length, '先确认计划以便关联题库，或移除待关联知识点。');
      this.convertInput();
      const v = this.newVersion();
      v.guideStep = Math.min(3, this.step);
      if (this.isNew) {
        const draft = newSpace(v.goal, v.topics, v.origin);
        draft.versions = [v];
        if (!this.ws.create(draft, '计划')) return;
      } else {
        const changed = this.changed();
        if (!this.ws.commit((s: Space) => {
          if (changed) storeDraft(s, v);
          else current(s).guideStep = v.guideStep;
        })) return;
        this.ws.go('计划');
      }
      if (destination) {
        this.ws.go('调整目标', 'resume');
        this.ws.go(destination, '', destination === '添加资料' ? 'goal' : '');
      }
      this.ws.toast(destination === 'AI 规划' ? '草稿已保存。确认发送范围后才会请求模型。' : '草稿已保存在计划中。');
    } catch (e) { this.ws.fail(e as Error); }
  }

  private startChapters(id: string): void {
    this.fileId = id;
    this.chapters = chapterOptions(this.ws.space, id);
    this.chosen = [];
    this.chaptersShown = 0;
  }

  private endChapters(): void {
    this.filesOpen = false;
    this.fileId = '';
    this.chapters = [];
    this.chosen = [];
  }

  private toggleChapter(key: string): void {
    if (this.chosen.includes(key)) this.chosen = this.chosen.filter((id: string) => id !== key);
    else if (this.topics.length + this.chosen.length < 300) this.chosen = this.chosen.concat([key]);
    else this.ws.toast('当前目标最多支持 300 个知识点。');
  }

  private useChapters(): void {
    try {
      const next = appendChapters(this.ws.space, this.goal, this.topics, this.fileId, this.chosen);
      this.rememberTopics('按章节添加');
      this.topics = next;
      this.endChapters();
      this.adding = false;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private chooseRoutine(i: number): void {
    const proposed = this.proposed;
    if (!this.preview || !proposed || !ROUTINES[i]) return;
    try {
      const plan = copy(this.preview);
      const source = this.isNew ? newSpace(proposed.goal, proposed.topics) : this.ws.space;
      assignRecaps(source, proposed, plan, ROUTINES[i], plan.start);
      this.selectedRoutine = ROUTINES[i];
      this.preview = plan;
    } catch (e) { this.ws.fail(e as Error); }
  }

  private leaveScope(): void {
    this.scopeOpen = false;
    if (this.fromPreview) {
      this.fromPreview = false;
      this.navigate(4, false);
    }
    this.ws.jump();
  }

  private evidenceFile(i: number): void {
    this.scopeFile = i;
    const file = this.materials[i];
    if (!file) return;
    const c = this.ws.space.chunks.find((part: Chunk) => part.source === file.id && !!part.text.trim());
    this.goal.source = c ? cite(this.ws.space, c.id) : file.name + ' · v' + file.version;
    this.goal.verified = '';
  }

  private adoptHeadings(): void {
    const file = this.materials[this.scopeFile];
    if (!file || this.goal.scope.trim()) return;
    const names = chapterOptions(this.ws.space, file.id).slice(0, 20).map((row: ChapterOption) => row.title);
    if (!names.length) { this.ws.toast('资料没有可读章节，可以先在资料库校订文字。'); return; }
    this.goal.scope = names.join('、');
    this.goal.verified = '';
  }

  private yearChoices(): string[] {
    const year = new Date().getFullYear();
    return ['暂不指定', String(year), String(year + 1), String(year + 2)];
  }

  private checkEvidence(): void {
    this.fromPreview = true;
    this.step = 1;
    this.scopeOpen = true;
    this.ws.jump();
  }

  private pickStudyDay(): void {
    const d = this.point.locked;
    const start = new Date();
    this.getUIContext().showDatePickerDialog({
      selected: validDay(d) && d >= dateKey() ?
        new Date(Number(d.slice(0, 4)), Number(d.slice(5, 7)) - 1, Number(d.slice(8, 10))) : start,
      start: start, end: new Date(2199, 11, 31),
      onDateAccept: (day: Date) => { this.point.locked = dateKey(day.getTime()); }
    });
  }

  private confirmPlan(reviewed: boolean = false): void {
    const plan = this.preview;
    const v = this.proposed;
    if (!plan || !v) return;
    if (plan.start !== dateKey()) {
      this.navigate(4);
      this.ws.toast('日期已变化，请核对更新后的计划。');
      return;
    }
    if (!reviewed && !v.goal.verified && scopeAlerts(v.goal).length) {
      this.getUIContext().showAlertDialog({title: '考试范围仍待核对',
        message: scopeAlerts(v.goal).join('\n') + '\n可以先照此学习，未核实的依据会保留待确认标记。',
        primaryButton: {value: '核对依据', action: () => this.checkEvidence()},
        secondaryButton: {value: '先按此安排', action: () => this.confirmPlan(true)}});
      return;
    }
    if (this.isNew) {
      const s = newSpace(v.goal, v.topics, v.origin);
      s.versions = [v];
      activate(s, v, plan);
      if (!this.ws.create(s, '计划')) return;
    } else {
      if (!this.ws.commit((s: Space) => {
        activate(s, v, plan);
        attachPapers(s, this.bindings);
      })) return;
      this.ws.go('计划');
    }
    this.ws.toast(plan.missing.length ? '已启用部分计划，可随时调整未覆盖的知识点。' : '已启用新计划');
  }

  private linkPaper(option: PaperOption): void {
    try {
      const t = paperPoint(this.goal, this.topics, option);
      const b: TopicBinding = {paper: option.paper, topic: t.id, keys: option.keys};
      this.rememberTopics('关联题库');
      this.bindings = this.bindings.concat([b]);
      this.adding = false;
      this.pickPaper = false;
      this.topics = this.topics.concat([t]);
      this.visibleTopics = Math.floor((this.topics.length - 1) / 3) * 3;
      this.ws.toast('确认计划后将关联「' + t.title + '」。移除该知识点可取消。');
    } catch (e) { this.ws.fail(e as Error); }
  }

  private remainingPapers(): PaperOption[] {
    const reserved = new Set<string>(this.linkKeys);
    return this.options.filter((opt: PaperOption) => !this.bindings.some((b: TopicBinding) => b.paper === opt.paper) &&
      !opt.keys.some((key: string) => reserved.has(key)));
  }

  private leavePoint(): void {
    const discard = (): void => { this.focus = -1; this.ws.jump(); };
    if (JSON.stringify(this.point) === this.originalPoint) { discard(); return; }
    this.getUIContext().showAlertDialog({ title: '要保存这个知识点吗？', message: '保存后可以继续调整其他内容。',
      primaryButton: {value: '保存', action: () => this.savePoint()},
      secondaryButton: {value: '放弃修改', action: discard} });
  }

  private editPoint(index: number): void {
    this.focus = index;
    this.pointMode = '';
    this.shownLinks = 0;
    this.point = index < this.topics.length ? copy(this.topics[index]) : firstTopic(this.goal, '');
    this.originalPoint = JSON.stringify(this.point);
    this.query = '';
    this.shownSources = 6;
    this.ws.jump();
  }

  private rememberTopics(label: string): void {
    this.visibleTopics = 0;
    this.undoTopics = this.topics.slice();
    this.undoBindings = copy(this.bindings);
    this.undoLabel = label;
  }

  private undoTopicsChange(): void {
    this.visibleTopics = 0;
    this.topics = this.undoTopics;
    this.bindings = this.undoBindings;
    this.undoLabel = '';
    this.ws.jump();
  }

  private reorganize(other: string, name: string = '', minutes: number = 0): void {
    try {
      const rows = this.topics.slice();
      rows[this.focus] = copy(this.point);
      const id = this.point.id;
      const next = other ? combinePoints(rows, id, other, this.goal.scope) : dividePoint(rows, id, name, minutes);
      this.rememberTopics(other ? '合并' : '拆分');
      if (other) {
        const links = copy(this.bindings);
        links.forEach((b: TopicBinding) => { if (b.topic === other) b.topic = id; });
        this.bindings = links;
      }
      this.topics = next;
      this.focus = -1;
      this.ws.jump();
      this.ws.toast('已在草稿中' + this.undoLabel + '，确认计划后生效。');
    } catch (e) { this.ws.fail(e as Error); }
  }

  private savePoint(): void {
    try {
      const next = this.topics.slice();
      this.point.title = this.point.title.trim();
      next[this.focus] = copy(this.point);
      orderTopics(next);
      if (this.focus >= this.topics.length || JSON.stringify(this.point) !== this.originalPoint) {
        this.rememberTopics(this.focus < this.topics.length ? '编辑' : '添加');
      }
      this.topics = next;
      this.focus = -1;
      this.adding = false;
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private movePoint(step: number): void {
    const idx = this.focus;
    const to = idx + step;
    if (to < 0 || to >= this.topics.length) return;
    const next = this.topics.slice();
    const moved = next.splice(idx, 1)[0];
    next.splice(to, 0, moved);
    this.rememberTopics('排序');
    this.topics = next;
    this.focus = to;
  }

  private dropPoint(): void {
    const title = this.point.title;
    const id = this.point.id;
    this.getUIContext().showAlertDialog({ title: '移除「' + title + '」？',
      message: '从新计划和其他节点的前置条件中移除。历史计划、题目与笔记保留。',
      primaryButton: {value: '取消', action: () => {}},
      secondaryButton: {value: '移除', action: () => {
        this.rememberTopics('移除');
        this.topics = removePoint(this.topics, id);
        this.bindings = this.bindings.filter((b: TopicBinding) => b.topic !== id);
        this.focus = -1;
        this.ws.jump();
      }}
    });
  }

  private press(scale: number = 0.97): ClickEffect | null {
    if (!this.ws.prefs.motion) return null;
    return {level: ClickEffectLevel.LIGHT, scale: scale};
  }

  private availableSources(): Chunk[] {
    const selected = pointSources(this.point);
    return searchChunks(this.ws.space, this.query, '', this.shownSources + selected.length + 3)
      .filter((c: Chunk) => !selected.includes(c.id));
  }

  private chooseSource(key: string, remove: boolean = false): void {
    try {
      editSource(this.point, key, remove);
      this.shownLinks = 0;
      this.shownSources = 0;
    } catch (e) { this.ws.fail(e as Error); }
  }

  private arrival(): TransitionEffect {
    if (!this.ws.prefs.motion) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({x: 0, y: 12}))
        .animation({duration: 210, curve: Curve.EaseOut}), TransitionEffect.IDENTITY);
  }

  private exam(): boolean {
    return this.goal.type === '升学' || this.goal.type === '资格考试';
  }

  private stylePart(index: number): string {
    return this.goal.preference.split(' · ')[index] || '';
  }

  private setStyle(index: number, value: string): void {
    const parts = this.goal.preference.split(' · ');
    parts[index] = value;
    this.goal.preference = parts.join(' · ');
  }

  private summary(i: number): string {
    if (!i) return this.goal.title.trim() || this.goal.type;
    if (i === 1) return this.goal.basis || this.stylePart(0);
    if (i === 2) return '每周 ' + this.goal.days.length + ' 天';
    if (i === 3) return this.topics.length ? this.topics.length + ' 个知识点' : '选择学习范围';
    return '预览每日安排';
  }

  private stepLabel(i: number): string {
    return '第 ' + (i + 1) + ' 步，' + GOAL_STEPS[i] + (i === this.step ? '，当前步骤' : i > this.reached ? '，尚未开始' : '');
  }

  @Builder
  Steps() {
    if (this.wide) {
      Column({space: 4}) {
        Stack({alignContent: Alignment.BottomEnd}) {
          PracticeWaves({running: this.ws.prefs.motion}).width('100%').height(95).opacity(this.dark ? 0.46 : 0.65)
          Column({space: 7}) {
            Text(this.isNew ? '新建计划' : this.review ? '确认计划' : this.existing || this.ws.router.id === 'resume' ? '接着学' : '调整计划')
              .fontColor(accent(this.dark)).fontWeight(FontWeight.Medium).fontSize(14)
            Text(this.goal.title.trim() || '设定学习目标').fontSize(22).fontWeight(FontWeight.Bold)
              .fontColor(ink(this.dark)).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
          }.width('100%').alignItems(HorizontalAlign.Start).padding({left: 19, right: 14, top: 21, bottom: 34})
        }.width('100%').linearGradient({angle: 125, colors: [[panel(this.dark), 0], [pale(this.dark), 0.7],
          [this.dark ? '#16524C' : '#BEEDE4', 1]]}).borderRadius(22).clip(true).margin({bottom: 10})
        ForEach(GOAL_STEPS, (label: string, i: number) => {
          Row({space: 12}) {
            Text((i + 1).toString()).fontSize(14).fontWeight(FontWeight.Bold).width(29).height(29)
              .textAlign(TextAlign.Center).borderRadius(15)
              .fontColor(this.step === i ? canvas(this.dark) : accent(this.dark))
              .backgroundColor(this.step === i ? ink(this.dark) : pale(this.dark))
            Column({space: 4}) {
              Text(label).fontSize(16).fontWeight(this.step === i ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(ink(this.dark))
              if (i <= this.reached) {
                Text(this.summary(i)).fontSize(13).fontColor(dim(this.dark)).maxLines(1)
                  .textOverflow({overflow: TextOverflow.Ellipsis})
              }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.padding(12).constraintSize({minHeight: 58}).width('100%').borderRadius(16)
            .backgroundColor(this.step === i ? panel(this.dark) : Color.Transparent).opacity(i > this.reached ? 0.63 : 1)
            .animation({duration: this.ws.prefs.motion ? 180 : 0, curve: Curve.EaseOut})
            .id('goal-step-' + i).accessibilityGroup(true).accessibilityText(this.stepLabel(i))
        })
      }.width('29%')
    } else {
      Row({space: 5}) {
        ForEach(GOAL_STEPS, (label: string, i: number) => {
          Column({space: 9}) {
            Text(label).fontSize(14).fontWeight(this.step === i ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.step === i ? accent(this.dark) : dim(this.dark))
            Column().height(4).width('100%').borderRadius(3)
              .backgroundColor(this.step >= i ? accent(this.dark) : edge(this.dark))
              .animation({duration: this.ws.prefs.motion ? 180 : 0, curve: Curve.EaseOut})
          }.layoutWeight(1).constraintSize({minHeight: 44}).justifyContent(FlexAlign.Center)
            .accessibilityGroup(true).accessibilityText(this.stepLabel(i)).id('goal-step-' + i)
        })
      }.width('100%').margin({bottom: 6})
    }
  }

  @Builder
  Ask(title: string, note: string) {
    Column({space: 8}) {
      Text(title).fontColor(ink(this.dark)).fontWeight(FontWeight.Bold).fontSize(this.wide ? 28 : 24)
      LineText({text: note, dark: this.dark, scaleVp: 15})
    }.width('100%').alignItems(HorizontalAlign.Start).margin({top: this.wide ? 8 : 0, bottom: 3})
  }

  @Builder
  Forward(label: string, tag: string, next: number) {
    Row({space: 12}) {
      if (this.step > 0) {
        Button('上一步', {type: ButtonType.Normal}).backgroundColor(panel(this.dark)).fontColor(ink(this.dark))
          .borderRadius(15).constraintSize({minHeight: 49}).fontSize(16).padding({left: 17, right: 17})
          .clickEffect(this.press()).id('goal-previous').onClick(() => this.navigate(this.step - 1))
      }
      Row({space: 8}) {
        Text(label).fontColor(canvas(this.dark)).fontSize(16).fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Center).constraintSize({maxWidth: '83%'})
        Icon({src: $r('app.media.ic_arrow'), color: canvas(this.dark), scaleVp: 17})
      }.layoutWeight(1).justifyContent(FlexAlign.Center).constraintSize({minHeight: 49})
        .padding({top: 9, bottom: 9}).backgroundColor(ink(this.dark)).borderRadius(15)
        .clickEffect(this.press()).id(tag).accessibilityGroup(true).accessibilityText(label)
        .onClick(() => this.navigate(next))
    }.width('100%').margin({top: 6})
  }

  @Builder
  Pick(label: string, options: string[], selected: string, tag: string, change: (value: string) => void) {
    Row({space: 12}) {
      Text(label).fontSize(16).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
      Select(options.map((value: string): SelectOption => ({value: value}))).id(tag)
        .value(selected).selected(options.indexOf(selected)).layoutWeight(1).height(46)
        .optionWidth(OptionWidthMode.FIT_TRIGGER).font({size: 16, weight: FontWeight.Medium}).fontColor(accent(this.dark))
        .backgroundColor(pale(this.dark)).menuBackgroundColor(panel(this.dark)).optionFontColor(ink(this.dark))
        .selectedOptionFontColor(accent(this.dark)).selectedOptionBgColor(pale(this.dark))
        .accessibilityText(label + '，' + selected).onSelect((index: number) => { if (options[index]) change(options[index]); })
    }.padding({left: 16, right: 8, top: 8, bottom: 8}).width('100%').borderRadius(18).backgroundColor(panel(this.dark))
  }

  @Builder
  RemoteEntry(tag: string) {
    ItemRow({title: '从远端题库制定计划', icon: $r('app.media.ic_remote'), tag: tag, dark: this.dark,
      subtitle: '选卷自动命名，AI 按题目拆解考点，也可在本机排期', onTap: () => {
        this.getUIContext().getFocusController().clearFocus();
        this.selectingRemote = true;
        this.ws.jump();
      }})
  }

  @Builder
  Direction() {
    this.Ask('这次想学什么？', this.existing ? '用当前题库安排学习，已有知识点和练习记录会保留。' :
      this.isNew ? '选一套试卷，或写下想学的课程或想做成的事。' : '可以先选个例子，再改成自己的目标。')
    if (this.isNew) { this.RemoteEntry('goal-remote') }
    TextInput({text: this.goal.title, placeholder: '例如，' + examples(this.goal.type)[0]})
      .fontColor(ink(this.dark)).fontSize(19).fontWeight(FontWeight.Medium).placeholderColor(dim(this.dark))
      .padding({left: 17, right: 15}).backgroundColor(panel(this.dark)).height(59)
      .border({width: 1, radius: 17, color: edge(this.dark)}).caretColor(accent(this.dark)).maxLength(80)
      .id('goal-title').accessibilityText('学习目标').enterKeyType(EnterKeyType.Next)
      .onChange((value: string) => { this.goal.title = value; this.goal.verified = ''; })
      .onSubmit(() => this.navigate(1))
    if (!this.goal.title.trim() || examples(this.goal.type).includes(this.goal.title)) {
      Choice({options: examples(this.goal.type), selected: this.goal.title, dark: this.dark,
        select: (v: string) => { this.goal.title = v; this.goal.verified = ''; }})
    }
    this.Pick('学习方向', GOAL_TYPES, this.goal.type, 'goal-type', (kind: string) => {
      if (kind !== this.goal.type) { this.goal.type = kind; this.goal.verified = ''; }
    })
    if (this.exam()) {
      Field({hint: this.goal.type === '升学' ? '报考年份、学校和专业（选填）' : '考试年份、名称和级别（选填）',
        value: this.goal.target, dark: this.dark, edit: (s: string) => { this.goal.target = s; this.goal.verified = ''; }})
    }
    if (this.materials.length && !this.topics.length && this.canSave()) {
      DropChoice({title: '用教材命名', dark: this.dark, tag: 'goal-material-title',
        labels: this.materials.map((file: Source) => materialTitle(file)),
        selected: this.materials.findIndex((file: Source) => materialTitle(file) === this.goal.title),
        choose: (i: number) => { this.goal.title = materialTitle(this.materials[i]); this.goal.verified = ''; }})
    }
    this.Forward('下一步', 'goal-next', 1)
    if (this.isNew && this.goal.title.trim() && !this.exam()) {
      Action({label: '直接选内容 · 每周 ' + this.goal.days.length + ' 天', tag: 'goal-quick', dark: this.dark, kind: 'soft',
        onTap: () => this.navigate(3)})
    }
  }

  @Builder
  StartingPoint() {
    if (this.more) {
      this.Ask('还有什么想法？', '只填写希望特别关注的内容。')
      Field({title: '学完后想独立完成什么？', hint: '比如，能独立分析一组实验数据', value: this.goal.ability,
        lines: 2, max: 2000, dark: this.dark, edit: (v: string) => { this.goal.ability = v; }})
      Choice({options: PRIORITIES, selected: PRIORITIES[this.goal.priority - 1], dark: this.dark,
        select: (v: string) => { this.goal.priority = PRIORITIES.indexOf(v) + 1; }})
      Field({title: '希望怎样讲解和练习？', hint: '比如，用中文画图讲解，先做选择题再看答案',
        value: this.goal.preference.split(' · ').slice(1).join(' · '), lines: 2, max: 400, dark: this.dark,
        edit: (v: string) => { this.goal.preference = this.stylePart(0) + (v ? ' · ' + v : ''); }})
      Action({label: '返回起点', dark: this.dark, onTap: () => { this.more = false; this.ws.jump(); }})
    } else if (this.scopeOpen) {
      this.Ask('核对学习范围', '可以直接添加教材，或写下你想学的章节。')
      this.Scope()
      if (this.canSave() && !this.bindings.length && !this.fromPreview) {
        ItemRow({title: '添加本机教材', icon: $r('app.media.ic_book'), dark: this.dark, tag: 'goal-add-source',
          subtitle: '保存当前进度，导入后可从章节安排学习', onTap: () => this.saveDraft('添加资料')})
      }
      Action({label: this.fromPreview ? '返回预览' : '返回起点', dark: this.dark, onTap: () => this.leaveScope()})
    } else {
      this.Ask('你现在学到哪了？', '先凭感觉选，之后可以用几道诊断题看看哪些内容值得多练。')
      if (this.freeText) {
        Field({hint: '比如，已经学完前三章', value: this.goal.basis, dark: this.dark,
          max: 500, edit: (s: string) => { this.goal.basis = s; }})
        Action({label: '改用快捷选项', kind: 'text', dark: this.dark, onTap: () => { this.freeText = false; }})
      } else {
        Choice({options: BASES.concat(['自己描述']), selected: this.goal.basis, dark: this.dark,
          select: (v: string) => {
            this.freeText = v === '自己描述';
            if (!this.freeText) this.goal.basis = this.goal.basis === v ? '' : v;
            else if (BASES.includes(this.goal.basis)) this.goal.basis = '';
          }})
        if (this.goal.basis && !BASES.includes(this.goal.basis)) {
          LineText({text: '当前基础 · ' + this.goal.basis, dark: this.dark})
        }
      }
      this.Pick('学习偏好', STYLES, this.stylePart(0) || STYLES[0], 'goal-style', (v: string) => this.setStyle(0, v))
      ItemRow({title: '还有什么想法？', icon: $r('app.media.ic_review'), dark: this.dark,
        subtitle: this.goal.ability || '想达成的能力、优先级、讲解方式', onTap: () => { this.more = true; this.ws.jump(); }})
      ItemRow({title: this.exam() ? '核对考试范围' : '有课本或大纲吗？', icon: $r('app.media.ic_book'),
        subtitle: this.materials.length ? '已有 ' + this.materials.length + ' 份资料，稍后可挑选章节' :
          this.goal.scope || '可以先跳过，稍后再添加资料', dark: this.dark,
        onTap: () => { this.scopeOpen = true; this.ws.jump(); }})
      if (this.exam() && !this.goal.verified && goalChecks(this.goal).length) {
        Hint({text: goalChecks(this.goal).join('\n'), dark: this.dark})
      }
      this.Forward('安排时间', 'goal-rhythm', 2)
    }
  }

  @Builder
  Scope() {
    if (this.exam() && (!studyYears(this.goal.target).length || /^20[0-9]{2}\s*[年届]/.test(this.goal.target))) {
      DropChoice({title: '报考年份', labels: this.yearChoices(), tag: 'goal-year', dark: this.dark,
        selected: this.yearChoices().indexOf(studyYears(this.goal.target)[0] || '暂不指定'),
        choose: (i: number) => {
          this.goal.target = i ? withStudyYear(this.goal, this.yearChoices()[i]) :
            this.goal.target.trim().replace(/^20[0-9]{2}\s*[年届]\s*/, '');
          this.goal.verified = '';
        }})
    }
    Field({title: this.exam() ? '考试年份和方向' : '课程、专业或考试', value: this.goal.target,
      dark: this.dark, hint: this.exam() ? '可补充学校和专业代码' : '例如课程名称与教材版本',
      edit: (x: string) => { this.goal.target = x; this.goal.verified = ''; }})
    if (this.materials.length) {
      DropChoice({title: '引用本机资料', selected: this.scopeFile, tag: 'goal-evidence', dark: this.dark,
        labels: this.materials.map((f: Source) => f.name + ' · v' + f.version),
        choose: (i: number) => this.evidenceFile(i)})
      if (this.scopeFile >= 0 && !this.goal.scope.trim()) {
        Action({label: '用开头章节填入范围 · 至多 20 项', tag: 'goal-adopt', kind: 'soft',
          dark: this.dark, onTap: () => this.adoptHeadings()})
      }
    }
    Field({title: '哪些内容需要学？', hint: '例如，平均值、方差、标准差', value: this.goal.scope,
      lines: 2, max: 4000, dark: this.dark, edit: (x: string) => { this.goal.scope = x; this.goal.verified = ''; }})
    Field({title: '从哪里了解到的？', value: this.goal.source, hint: '年份、资料页码或来源链接',
      max: 1000, dark: this.dark, edit: (x: string) => { this.goal.source = x; this.goal.verified = ''; this.scopeFile = -1; }})
    if (this.exam() && goalChecks(this.goal).length) {
      Hint({text: goalChecks(this.goal).join('\n'), warning: !!scopeAlerts(this.goal).length, dark: this.dark})
    }
    if (this.goal.source.trim()) {
      SwitchRow({title: '我已核对来源和版本', note: this.goal.verified || '核对适用年份、专业与科目后再确认。',
        active: !!this.goal.verified, dark: this.dark, change: (v: boolean) => { this.goal.verified = v ? dateKey() : ''; }})
    }
  }

  @Builder
  Pages(offset: number, size: number, total: number, move: (start: number) => void) {
    if (total > size) {
      Row({space: 8}) {
        Action({label: '上一页', kind: 'text', dark: this.dark, compact: true, disabled: !offset,
          onTap: () => move(Math.max(0, offset - size))}).layoutWeight(1)
        Text((1 + Math.floor(offset / size)) + ' / ' + Math.ceil(total / size)).fontColor(dim(this.dark)).fontSize(14)
        Action({label: '下一页', kind: 'text', dark: this.dark, compact: true, disabled: offset + size >= total,
          onTap: () => move(offset + size)}).layoutWeight(1)
      }.width('100%')
    }
  }

  @Builder
  PaperOptions() {
    if (this.remainingPapers().length) {
      SectionTitle({title: '从现有题库开始', dark: this.dark, action: '返回', onAction: () => { this.pickPaper = false; }})
      LineText({text: '每套题库可作为一个知识点。只关联还没做过、已经核验且尚无知识点的题目。', dark: this.dark})
      ForEach(this.remainingPapers().slice(this.shownPapers, this.shownPapers + 5), (opt: PaperOption) => {
        ItemRow({title: opt.title, value: '加入', subtitle: opt.keys.length + ' 题可用',
          icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.linkPaper(opt)})
      }, (opt: PaperOption) => opt.paper)
      this.Pages(this.shownPapers, 5, this.remainingPapers().length, (n: number) => { this.shownPapers = n; })
    }
  }

  @Builder
  ReadyTopics() {
    SectionTitle({title: '知识点 · ' + this.topics.length, dark: this.dark, action: '添加内容',
      onAction: () => { this.adding = true; this.ws.jump(); }})
    LineText({text: '点开可修改前置条件、预计时间、题量或指定学习日。', dark: this.dark})
    ForEach(this.topics.slice(this.visibleTopics, this.visibleTopics + (this.undoLabel ? 3 : 4)), (t: Topic, i: number) => {
      ItemRow({title: (this.visibleTopics + i + 1) + '. ' + t.title, subtitle: t.module + ' · ' + t.minutes + ' 分钟 · ' + t.target + ' 题' +
        (t.locked ? ' · ' + t.locked : ''), dark: this.dark, value: t.skipped ? '已跳过' :
        this.bindings.some((b: TopicBinding) => b.topic === t.id) ? (linkCounts(this.bindings).get(t.id) || 0) + ' 题待关联' : t.source ? '有原文' :
        t.requires.length ? t.requires.length + ' 项前置' : '',
        showIcon: false, onTap: () => this.editPoint(this.visibleTopics + i)})
    }, (t: Topic, i: number) => i + JSON.stringify(t))
    this.Pages(this.visibleTopics, this.undoLabel ? 3 : 4, this.topics.length, (n: number) => { this.visibleTopics = n; })
    if (this.bindings.length) {
      LineText({text: '启用计划后才会关联题库。可从列表点开待关联的知识点，选择移除来取消关联。', dark: this.dark})
    }
  }

  @Builder
  Chapters() {
    SectionTitle({title: '按资料章节添加', action: '收起', dark: this.dark, onAction: () => this.endChapters()})
    if (this.fileId) {
      LineText({text: this.chapters.length ? '按原文顺序加入知识点，保留段落和版本。可以再修改名称、题量和时间。' :
        '没有可读取的正文，请先在资料库校订文字，或换一份资料。', dark: this.dark})
      if (this.chapters.length) {
        Row({space: 9}) {
          Action({label: this.chosen.length ? '清空选择' : '选前 ' + Math.min(300 - this.topics.length, this.chapters.length, 20) + ' 项',
            dark: this.dark, kind: 'soft', compact: true, onTap: () => {
              this.chosen = this.chosen.length ? [] :
                this.chapters.slice(0, Math.min(300 - this.topics.length, 20)).map((c: ChapterOption) => c.keys[0]);
            }}).layoutWeight(1)
          Action({label: '加入 ' + this.chosen.length + ' 项', tag: 'goal-add-chapters', disabled: !this.chosen.length,
            dark: this.dark, compact: true, onTap: () => this.useChapters()}).layoutWeight(1)
        }.width('100%')
        ForEach(this.chapters.slice(this.chaptersShown, this.chaptersShown + 4), (row: ChapterOption, i: number) => {
          ItemRow({title: row.title, subtitle: cite(this.ws.space, row.keys[0]) + ' · ' + row.keys.length + ' 段',
            tag: 'goal-chapter-' + i, showIcon: false, arrow: false, dark: this.dark,
            value: this.chosen.includes(row.keys[0]) ? '✓ 已选' : '选择', onTap: () => this.toggleChapter(row.keys[0])})
        }, (row: ChapterOption) => row.keys[0])
        this.Pages(this.chaptersShown, 4, this.chapters.length, (n: number) => { this.chaptersShown = n; })
      }
      Action({label: '更换资料', kind: 'text', dark: this.dark, onTap: () => this.startChapters('')})
    } else {
      ForEach(this.materials.slice(this.filesShown, this.filesShown + 5), (f: Source, i: number) => {
        ItemRow({title: f.name, subtitle: f.tag + ' · v' + f.version, dark: this.dark, tag: 'goal-source-' + i,
          icon: $r('app.media.ic_book'), onTap: () => this.startChapters(f.id)})
      }, (f: Source) => f.id)
      this.Pages(this.filesShown, 5, this.materials.length, (n: number) => { this.filesShown = n; })
    }
  }

  @Builder
  Outline() {
    this.Ask(this.topics.length ? '这些内容合适吗？' : '先从哪里开始？', this.origin.startsWith('AI') ?
      '这是 AI 初稿。请核实范围和前置要求，确认后才会进入计划。' : this.topics.length ?
      '根据你的安排，题岸会把学习和练习分到每天。' : '可以先学一个知识点，也可以给自己列份清单。')
    if (this.advice.clarify.length) {
      Hint({text: 'AI 提出的待核对事项\n' + this.advice.clarify.join('\n') +
        '\n可在「起点」修订范围，或返回任务详情逐项补充后重新拟稿。', warning: true, dark: this.dark})
    }
    if (this.undoLabel) {
      Action({label: '撤销刚才的' + this.undoLabel, kind: 'soft', compact: true, dark: this.dark,
        onTap: () => this.undoTopicsChange()})
    }
    if (this.topics.length && !this.adding) {
      this.ReadyTopics()
      this.Forward('预览学习计划', 'plan-preview', 4)
    } else if (!this.batch) {
      if (this.isNew && !this.input.trim()) { this.RemoteEntry('goal-remote-outline') }
      if (this.canSave() && !this.bindings.length && !this.review) {
        ItemRow({title: '请 AI 拟定学习计划', subtitle: '保存进度，选择要发送的资料，核对提纲后再排期',
          tag: 'goal-ai', icon: $r('app.media.ic_review'), dark: this.dark, onTap: () => this.saveDraft('AI 规划')})
        ItemRow({title: this.materials.length ? '再添加教材或大纲' : '先添加教材或大纲', subtitle: '保存在本机，导入后回到这一步',
          tag: 'goal-source', icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => this.saveDraft('添加资料')})
      }
      if (!this.isNew && this.materials.length && this.topics.length < 300) {
        ItemRow({title: '按资料章节添加', subtitle: '从已有的 ' + this.materials.length + ' 份资料里挑选，保留原文位置',
          icon: $r('app.media.ic_layers'), tag: 'goal-chapters', dark: this.dark, onTap: () => {
            this.filesOpen = true;
            if (this.materials.length === 1) this.startChapters(this.materials[0].id);
            this.ws.jump();
          }})
      }
      if (!this.topics.length) {
        ItemRow({title: '先学「' + this.goal.title.trim() + '」', subtitle: '以目标为起点，之后再细分',
          tag: 'goal-single', icon: $r('app.media.ic_book'), dark: this.dark, onTap: () => {
            this.rememberTopics('添加');
            this.topics = [firstTopic(this.goal)];
          }})
      }
      ItemRow({title: '自己列知识点', icon: $r('app.media.ic_layers'), dark: this.dark,
        subtitle: this.input.trim() ? '继续编辑未加入的内容' : '可以直接粘贴章节目录', onTap: () => { this.batch = true; }})
      if (this.remainingPapers().length) {
        ItemRow({title: '从已有题库添加', value: this.remainingPapers().length + ' 套', dark: this.dark,
          onTap: () => { this.pickPaper = true; this.shownPapers = 0; this.ws.jump(); }})
      }
      if (this.adding) {
        Action({label: '返回提纲', kind: 'soft', dark: this.dark, onTap: () => { this.adding = false; this.ws.jump(); }})
      } else {
        Action({label: '上一步', kind: 'text', dark: this.dark, onTap: () => this.navigate(2)})
      }
    } else {
      Field({title: '每行一个知识点', hint: '平均值\n标准差\n也可以写成 模块 | 知识点 | 分钟',
        value: this.input, lines: 4, max: 12000, dark: this.dark, tag: 'outline', edit: (x: string) => { this.input = x; }})
      if (this.goal.scope.trim() && !this.input.trim()) {
        Action({label: '从学习范围填入', kind: 'soft', dark: this.dark, onTap: () => {
          this.input = this.goal.scope.split(/[、，,；;\n]/).map((s: string) => s.trim()).filter((s: string) => !!s).join('\n');
        }})
      }
      Row({space: 9}) {
        Action({label: '逐个添加', kind: 'neutral', dark: this.dark,
          onTap: () => this.editPoint(this.topics.length)}).layoutWeight(1)
        Action({label: '加入列表', kind: 'soft', dark: this.dark, disabled: !this.input.trim(), onTap: () => {
          try { this.convertInput(); } catch (e) { this.ws.fail(e as Error); }
        }}).layoutWeight(1)
      }.width('100%')
      Action({label: '返回选择', kind: 'text', dark: this.dark, onTap: () => { this.batch = false; this.ws.jump(); }})
    }
  }

  @Builder
  PointForm() {
    SectionTitle({title: this.focus < this.topics.length ? '编辑知识点' : '添加知识点', dark: this.dark})
    if (!this.pointMode) {
      Field({title: '名称', value: this.point.title, hint: '例如，极差', max: 100, dark: this.dark, edit: (x: string) => { this.point.title = x; }})
      Field({title: '所属模块', value: this.point.module, max: 100, dark: this.dark, edit: (x: string) => { this.point.module = x; }})
      Field({title: '学习内容与达成标准', hint: '例如，能解释极差与数据分布的关系', value: this.point.objective, dark: this.dark,
        lines: 3, max: 4000, edit: (x: string) => { this.point.objective = x; }})
      Row({space: 12}) {
        Field({title: '预计学习分钟', value: String(this.point.minutes), numeric: true, max: 4,
          dark: this.dark, edit: (x: string) => { this.point.minutes = Number(x); }}).layoutWeight(1)
        Field({title: '目标题量', value: String(this.point.target), numeric: true, max: 3,
          dark: this.dark, edit: (x: string) => { this.point.target = Number(x); }}).layoutWeight(1)
      }
      ItemRow({title: '学习安排', subtitle: this.point.confidence + (this.point.skipped ? ' · 暂不排入计划' :
        this.point.locked ? ' · ' + this.point.locked : ' · 优先级与日期'), dark: this.dark,
        onTap: () => { this.pointMode = '时间'; this.ws.jump(); }})
      ItemRow({title: '章节与关联', subtitle: '前置知识、技能、合并与拆分', dark: this.dark,
        onTap: () => { this.pointMode = '结构'; this.ws.jump(); }})
      if (!this.isNew && this.ws.space.chunks.length) {
        ItemRow({title: '资料引用', subtitle: cite(this.ws.space, this.point.source), dark: this.dark,
          value: this.point.source ? pointSources(this.point).length + ' 处' : '添加', onTap: () => {
            this.pointMode = '原文'; this.shownLinks = 0; this.shownSources = 0; this.ws.jump();
          }})
      }
    } else if (this.pointMode === '时间') {
      this.Pick('优先级', PRIORITIES, PRIORITIES[this.point.priority - 1], 'point-priority',
        (v: string) => { this.point.priority = PRIORITIES.indexOf(v) + 1; })
      this.Pick('自评', ['未自评', '完全不会', '听过', '能独立解题'], this.point.confidence, 'point-basis',
        (v: string) => { this.point.confidence = v; })
      ItemRow({title: '固定开始日', subtitle: this.point.locked || '自动排期', value: '选择日期', dark: this.dark,
        icon: $r('app.media.ic_clock'), onTap: () => this.pickStudyDay()})
      if (this.point.locked) {
        Action({label: '恢复自动排期', kind: 'text', compact: true, dark: this.dark,
          onTap: () => { this.point.locked = ''; }})
      }
      SwitchRow({title: '暂不排入计划', active: this.point.skipped, dark: this.dark, change: (x: boolean) => { this.point.skipped = x; }})
      if (this.focus < this.topics.length) {
        Row({space: 8}) {
          Action({label: '前移', dark: this.dark, kind: 'neutral', disabled: this.focus < 1,
            onTap: () => this.movePoint(-1)}).layoutWeight(1)
          Action({label: '后移', dark: this.dark, kind: 'neutral', disabled: this.focus + 1 >= this.topics.length,
            onTap: () => this.movePoint(1)}).layoutWeight(1)
          Action({label: '移除', dark: this.dark, kind: 'danger', onTap: () => this.dropPoint()}).layoutWeight(1)
        }
      }
    } else if (this.pointMode === '结构') {
      TopicStructure({point: $point, topics: $topics, dark: this.dark, scope: this.goal.scope,
        onMerge: (id: string) => this.reorganize(id), onSplit: (name: string, minutes: number) =>
          this.reorganize('', name, minutes)})
    } else {
      this.CitationPicker(this.availableSources())
    }
    if (this.pointMode) {
      Action({label: '返回知识点', kind: 'soft', dark: this.dark, onTap: () => { this.pointMode = ''; this.ws.jump(); }})
    }
    Action({label: '保存知识点', dark: this.dark, onTap: () => this.savePoint()})
  }

  @Builder
  CitationPicker(rows: Chunk[]) {
    LineText({text: '可以引用多处原文，最近加入的作为主引用。点选其他已选段落可将它设为主引用。', dark: this.dark})
    ForEach(pointSources(this.point).slice(this.shownLinks, this.shownLinks + 1), (key: string) => {
      Row({space: 8}) {
        ItemRow({title: brief(chunkOf(this.ws.space, key)?.text || ''), subtitle: cite(this.ws.space, key),
          value: key === this.point.source ? '主引用' : '设为主引用', showIcon: false, arrow: false, dark: this.dark,
          onTap: () => this.chooseSource(key)}).layoutWeight(1)
        Action({label: '解除', kind: 'text', dark: this.dark, onTap: () => this.chooseSource(key, true)}).width(60)
      }.width('100%')
    }, (key: string) => key)
    this.Pages(this.shownLinks, 1, pointSources(this.point).length, (n: number) => { this.shownLinks = n; })
    Field({value: this.query, hint: '搜索本空间资料', dark: this.dark, edit: (x: string) => {
      this.query = x; this.shownSources = 0;
    }})
    ForEach(rows.slice(this.shownSources, this.shownSources + 2), (c: Chunk) => {
      ItemRow({title: brief(c.text), subtitle: cite(this.ws.space, c.id), value: '加入', arrow: false,
        dark: this.dark, showIcon: false, onTap: () => this.chooseSource(c.id)})
    }, (c: Chunk) => c.id)
    if (this.shownSources || rows.length > 2) {
      Action({label: rows.length > this.shownSources + 2 ? '下一页原文' : '回到开头', dark: this.dark, kind: 'text',
        onTap: () => { this.shownSources = rows.length > this.shownSources + 2 ? this.shownSources + 2 : 0; }})
    } else if (!rows.length) {
      LineText({text: '没有其他匹配段落。', dark: this.dark})
    }
  }

  @Builder
  RecapOptions() {
    DropChoice({title: '复习安排', labels: ROUTINES,
      selected: ROUTINES.indexOf(this.preview?.routine || ROUTINES[0]), tag: 'goal-routine',
      dark: this.dark, choose: (i: number) => this.chooseRoutine(i)})
    LineText({text: !this.preview?.routine || this.preview?.routine === ROUTINES[0] ?
      '按每天剩余时间推荐小结和测验。' : this.preview?.checkins?.length ?
      '已排 ' + (this.preview?.checkins?.length || 0) + ' 次可选复习，优先保留必学任务。' :
      '日程中暂无足够空闲，可调整时间后重试。', dark: this.dark})
  }

  private coverageLabel(row: PriorityTarget): string {
    if (!row.first) return row.missing ? '未能排入，请调整时间或前置要求。' : '本轮无需新增任务，保留已有记录。';
    const span = row.first === row.last ? shortDay(row.first) : row.first + ' 至 ' + row.last;
    return span + (row.minutes ? ' · 学习 ' + row.minutes + ' 分钟' : '') +
      (row.count ? ' · 练习 ' + row.count + ' 题' : '') + (row.missing ? ' · 仅排入部分任务' : '');
  }

  @Builder
  Preview(p: Plan) {
    this.Ask('最后，看一眼安排', '「' + this.goal.title + '」' + p.start + ' 至 ' + p.end)
    if (this.existing) {
      LineText({text: '确认后在当前空间启用，原题库、知识点关联和答题记录会保留。', dark: this.dark, tone: 'accent'})
    }
    if (this.linkKeys.length || this.bindings.length) {
      ItemRow({title: '核对题目关联', subtitle: this.bindingSummary(), dark: this.dark, tag: 'plan-check-links',
        icon: $r('app.media.ic_book'), onTap: () => { this.checkingLinks = true; this.ws.jump(); }})
    }
    if (this.advice.stages.length) {
      LineText({text: 'AI 建议的学习阶段\n' + this.advice.stages.join('\n'), dark: this.dark})
    }
    if (this.exam()) {
      if (scopeAlerts(this.goal).length) {
        Hint({text: scopeAlerts(this.goal).join('\n'), dark: this.dark, warning: true})
      }
      ItemRow({title: this.goal.verified ? '来源已核对 · ' + this.goal.verified : '考试信息待核实',
        subtitle: this.goal.source || '核对大纲、专业与适用年份', value: '核对依据', dark: this.dark, tag: 'goal-verify',
        onTap: () => this.checkEvidence()})
    }
    if (this.origin.startsWith('AI')) {
      LineText({text: 'AI 提纲 · ' + this.topics.length + ' 个知识点' + (this.linkKeys.length ?
        ' · 本次为 ' + linkCounts(this.bindings).size + ' 个知识点分配新题。' : '，其中 ' +
        this.topics.filter((t: Topic) => !!t.source).length + ' 个有关联原文。') + '可从「修改内容」核实后再启用。',
        tone: 'accent', dark: this.dark})
    }
    Row() {
      Metric({label: '可用分钟', value: String(p.capacity), dark: this.dark}).layoutWeight(1)
      Metric({label: '预计需要', value: String(p.required), dark: this.dark}).layoutWeight(1)
      Metric({label: '未覆盖', value: String(p.missing.length), dark: this.dark}).layoutWeight(1)
    }.width('100%').padding(14).backgroundColor(panel(this.dark)).borderRadius(17)
    LineText({text: '已扣除休息日和机动时间，' + (p.required > p.capacity ? '还缺 ' +
      (p.required - p.capacity) + ' 分钟。' : '还剩 ' + (p.capacity - p.required) + ' 分钟。'),
      dark: this.dark, tone: p.required > p.capacity ? 'warn' : 'accent'})
    Hint({text: this.isNew ? '预计安排 ' + p.tasks.length + ' 项任务。确认后才会开始执行。' :
      describeChange(this.ws.space, p), dark: this.dark})
    if (this.changes.length) {
      Column({space: 8}) {
        SectionTitle({title: '与当前计划相比', dark: this.dark})
        ForEach(this.changes.slice(0, this.shownChanges), (text: string) => {
          LineText({text: text, dark: this.dark, tone: 'ink'})
        }, (text: string, i: number) => i + '/' + text)
        if (this.shownChanges < this.changes.length) {
          Action({label: '更多变化', kind: 'text', compact: true, dark: this.dark, onTap: () => { this.shownChanges += 15; }})
        }
      }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(panel(this.dark)).padding(16).borderRadius(16)
    }
    if (p.missing.length) {
      LineText({text: '未完整安排：' + this.topics.filter((t: Topic) => p.missing.includes(t.id))
        .map((t: Topic) => t.title).join('、') + '。可延长期限或调整时间。', dark: this.dark, tone: 'warn'})
    }
    ForEach(p.warnings, (w: string) => { LineText({text: w, dark: this.dark, tone: 'warn'}) })
    LineText({text: '按可用题量和练习目标分批安排，每题约 2 分钟。题量不足时先排至多 10 题，可从题库补充。', dark: this.dark})
    this.RecapOptions()
    Action({label: p.missing.length ? '确认可执行部分' : '确认并启用计划', tag: 'plan-activate', dark: this.dark,
      disabled: !p.tasks.length && !!p.missing.length, onTap: () => this.confirmPlan()})
    Row({space: 10}) {
      Action({label: '调整时间', kind: 'neutral', dark: this.dark, onTap: () => this.navigate(2)}).layoutWeight(1)
      Action({label: '修改内容', kind: 'neutral', dark: this.dark, onTap: () => this.navigate(3)}).layoutWeight(1)
    }.width('100%')
    SectionTitle({title: this.showPriority ? '优先知识点' : '每日安排', dark: this.dark,
      action: this.priorityRows.length ? this.showPriority ? '每日安排' : '优先知识点' : '',
      onAction: () => { this.showPriority = !this.showPriority; this.visible = 0; }})
    if (this.showPriority) {
      ForEach(this.priorityRows.slice(this.visible, this.visible + 4), (row: PriorityTarget) => {
        Column({space: 6}) {
          LineText({text: row.topic.title, tone: 'ink', dark: this.dark, scaleVp: 16})
          if (row.topic.objective) {
            LineText({text: row.topic.objective, dark: this.dark})
          }
          LineText({text: this.coverageLabel(row), tone: row.missing ? 'warn' : 'accent', dark: this.dark})
        }.width('100%').alignItems(HorizontalAlign.Start).padding(15).backgroundColor(panel(this.dark)).borderRadius(16)
      }, (row: PriorityTarget) => p.id + row.topic.id)
      this.Pages(this.visible, 4, this.priorityRows.length, (n: number) => { this.visible = n; })
    } else {
      ForEach(p.tasks.slice(this.visible, this.visible + 4), (t: Task) => {
        Row({space: 10}) {
          Column({space: 4}) {
            LineText({text: t.kind + ' · ' + t.title, tone: 'ink', dark: this.dark, scaleVp: 16})
            LineText({text: shortDay(t.date) + (t.locked ? ' · 已固定' : '') + (t.count ? ' · ' + t.count + ' 题' : ''), dark: this.dark})
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text(t.minutes + ' 分钟').fontSize(15).fontColor(accent(this.dark))
        }.width('100%').padding(15).backgroundColor(panel(this.dark)).borderRadius(16)
      }, (t: Task) => t.id)
      this.Pages(this.visible, 4, p.tasks.length, (n: number) => { this.visible = n; })
    }
  }

  @Builder
  Stage() {
    if (this.step === 0) {
      Column({space: 16}) {
        this.Direction()
      }.width('100%').alignItems(HorizontalAlign.Start).transition(this.arrival())
    } else if (this.step === 1) {
      Column({space: 15}) {
        this.StartingPoint()
      }.width('100%').alignItems(HorizontalAlign.Start).transition(this.arrival())
    } else if (this.step === 2) {
      Column({space: 14}) {
        this.Ask('想在什么时候学完？', '给自己留一点余地，忙的时候可以临时请假。')
        GoalRhythm({goal: $goal, day: $day, special: $special, mode: $timing, motion: this.ws.prefs.motion,
          dark: this.dark, notice: (text: string) => this.ws.toast(text)})
        if (!this.timing) {
          this.Forward(this.ws.router.id === 'today' && this.topics.length ? '预览学习计划' : '选择学习内容',
            'goal-content', this.ws.router.id === 'today' && this.topics.length ? 4 : 3)
        }
      }.width('100%').alignItems(HorizontalAlign.Start).transition(this.arrival())
    } else if (this.step === 3) {
      Column({space: 13}) {
        if (this.filesOpen) { this.Chapters() }
        else if (this.pickPaper) { this.PaperOptions() }
        else { this.Outline() }
      }.width('100%').alignItems(HorizontalAlign.Start).transition(this.arrival())
    } else if (this.preview) {
      Column({space: 14}) {
        this.Preview(this.preview)
      }.width('100%').alignItems(HorizontalAlign.Start).transition(this.arrival())
    }
    if (this.canSave() && !this.bindings.length && !this.filesOpen && !this.pickPaper && !this.timing && !this.more && !this.scopeOpen && this.step !== 4 && this.goal.title.trim()) {
      Action({label: '保存草稿，稍后继续', kind: 'text', dark: this.dark, onTap: () => this.saveDraft()})
    }
  }

  build() {
    Column({space: 13}) {
      if (this.selectingRemote) {
        RemoteBanks({ws: this.ws, planning: true, dark: this.dark, wide: this.wide, seedGoal: () => copy(this.goal),
          seedTopics: () => copy(this.topics), bindPicker: (back: () => boolean, dirty: () => boolean) => {
            this.remoteBack = back;
            this.remoteDirty = dirty;
          }})
      } else if (this.checkingLinks) {
        PaperLinks({ws: this.ws, dark: this.dark, getKeys: () => this.reviewKeys(), getTopics: () => this.topics,
          getLinks: () => this.bindings, apply: (links: TopicBinding[]) => this.updateLinks(links),
          close: () => { this.checkingLinks = false; this.ws.jump(); }})
      } else if (this.focus >= 0) {
        this.PointForm()
      } else if (this.wide) {
        Row({space: 30}) {
          this.Steps()
          Column({space: 12}) {
            this.Stage()
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.alignItems(VerticalAlign.Top).width('100%')
      } else {
        this.Steps()
        this.Stage()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
