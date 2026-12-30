import { questionName } from '../model/Validation';
import { SupportPicker } from './SupportPicker';
import { topicOffset } from '../domain/SourcePositions';
import { AIForm } from '../domain/AIForms';
import { DropChoice } from './DropChoice';
import { PlanActions } from './PlanActions';
import { belongsTo } from '../domain/TopicMap';
import { Workspace } from '../services/Workspace';
import { Activity, TextLink, PeerMark, Space, Note, Topic, current, topicTitle, newNote } from '../domain/Types';
import { brief, stamp, copy, requireThat } from '../domain/Common';
import { chunkOf, cite } from '../domain/Library';
import { exampleStem, topicExamples, TopicExample } from '../domain/PaperStudy';
import { selectedText, authorizedText, supplementText } from '../domain/PlanningAI';
import { ModelProfile, provider, requireModelAccess } from '../domain/Model';
import { RequestData, requestBody } from '../domain/Protocol';
import { ask, runModel } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { TEACHING_STYLES, Lesson, sampleLesson, curveLesson, isLesson, storeLesson, loadLesson, validateLesson,
  lessonSteps, graphDemo, lessonCard, finishLesson, passesLesson, lessonRequest, generatedLesson } from '../domain/Lesson';
import { ReviewText } from '../pages/ReviewText';
import { LessonGuide, lessonGuide, guidedLesson, readingLesson } from '../domain/LessonGuide';
import { TeachingSource } from './TeachingSource';
import { ModelChoice, PreviewData } from './AIControls';
import { requestSummary } from './ModelSettings';
import { LessonGraph } from './LessonGraph';
import { LessonSteps } from './LessonSteps';
import { LessonEditor } from './LessonEditor';
import { Action, Choice, Field, ItemRow, LineText, SectionTitle, Hint, ink, dim, panel, pale, accent, warn } from './Controls';

interface BeforeGeneration {
  support?: TextLink;
  offset: number;
  key: string;
  topic: string;
  citation: string;
  unit: Lesson;
  saved: string;
  trial: boolean;
}

@Component
export struct LessonStudio {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private view: string = '目录';
  @State private unit: Lesson = sampleLesson();
  @State private citation: string = '';
  @State private topic: string = '';
  @State private saved: string = '';
  @State private cardAdded: boolean = false;
  @State private part: string = '讲解';
  @State private shown: number = 3;
  @State private guideOption: LessonGuide | undefined = undefined;
  @State private choosingSource: boolean = false;
  @State private explanation: string = '';
  @State private returnDraft: string = '';
  @State private fromEditor: boolean = false;
  @State private selectingMaterial: boolean = false;
  @State private teaching: string = '循序渐进';
  @State private customize: boolean = false;
  @State private step: number = 0;
  @State private result: string = '';
  @State private expanded: boolean = false;
  @State private query: string = '';
  @State private selected: ModelProfile | undefined = undefined;
  @State private prepared: RequestData | undefined = undefined;
  @State private exampleKey: string = '';
  @State private sourceStart: number = 0;
  @State private feedbackRows: PeerMark[] = [];
  @State private examples: TopicExample[] = [];
  @State private stemText: string = '';
  @State private support: TextLink | undefined = undefined;
  private addingSupport: boolean = false;
  private excerpt: string = '';
  private baseline: string = '';
  private trial: boolean = false;
  private started: number = 0;
  private original: Lesson | undefined = undefined;

  aboutToAppear(): void {
    this.ws.hasEdits = () => this.edited();
    this.ws.captureForm = (): AIForm | undefined => this.view === '讲法' || this.view === '播放' ? {
      addingSupport: this.addingSupport, lesson: {support: this.support,
      peer: this.feedbackRows, reviewing: this.view === '播放',
      example: this.exampleKey, offset: this.sourceStart, previous: this.returnDraft, reason: this.explanation, saved: this.saved, trial: this.trial,
      resume: this.fromEditor ? '编辑' : '选课',
      unit: JSON.stringify(this.unit), topic: this.topic, citation: this.citation, baseline: this.baseline, style: this.teaching
    }} : undefined;
    this.ws.backHandler = (): boolean => {
      if (this.selectingMaterial) { this.selectingMaterial = false; this.ws.jump(); return true; }
      if (this.choosingSource) { this.closeSource(); return true; }
      if (this.prepared) {
        this.cancelPreview();
        return true;
      }
      if (this.view === '讲法') { this.previousStep(); return true; }
      if (this.view === '目录') return false;
      if (this.view === '播放' && this.trial) { this.edit(); return true; }
      this.leave();
      return true;
    };
    if (this.ws.router.detail.startsWith('excerpt/')) {
      const id = this.ws.router.detail.slice('excerpt/'.length);
      if (chunkOf(this.ws.space, id)) this.excerpt = id;
    }
    this.guideOption = lessonGuide(this.ws.space, this.ws.today, this.topicId(), this.excerpt);
    const draft = this.ws.router.form?.lesson;
    if (draft) {
      this.unit = JSON.parse(draft.unit) as Lesson;
      this.fromEditor = draft.resume === '编辑';
      this.returnDraft = draft.previous || '';
      this.explanation = draft.reason || '';
      this.trial = !!draft.trial;
      this.saved = draft.saved || '';
      this.guideOption = lessonGuide(this.ws.space, this.ws.today, draft.topic, draft.citation);
      this.topic = draft.topic;
      this.examples = topicExamples(this.ws.space, this.topic);
      this.setExample(draft.example || '');
      const target = this.ws.router.form?.picks?.[0];
      const extra = this.ws.router.form?.addingSupport;
      const pick = extra ? undefined : target;
      this.citation = pick?.id || draft.citation;
      this.support = pick ? undefined : draft.support;
      if (extra && target) {
        if (target.id === this.citation) this.ws.toast('该段已作为主要原文，请选择其他段落。');
        else this.support = {id: target.id, offset: target.offset};
      }
      this.sourceStart = pick ? pick.offset : draft.offset || 0;
      if (pick && this.unit.origin === '手动编写') this.unit.intro = this.referenceText();
      this.baseline = draft.baseline;
      this.teaching = draft.style;
      this.feedbackRows = draft.peer?.slice() || [];
      if (draft.reviewing) {
        if (draft.revisedIntro) {
          this.returnDraft = this.snapshot();
          this.unit.intro = draft.revisedIntro;
          this.unit.origin = draft.revisedOrigin || this.unit.origin;
          this.saved = '';
          this.trial = true;
          this.feedbackRows = [];
          this.ws.toast('修订已放入新草稿，原课堂保留。');
        }
        this.reset();
      } else this.view = '讲法';
      return;
    }
    if (this.ws.router.detail.startsWith('bank/')) {
      this.draft();
      this.setExample(this.ws.router.detail.slice(5));
      if (this.exampleKey) this.guide('讲法');
      return;
    }
    const note = this.ws.space.notes.find((n: Note) => n.id === this.ws.router.detail);
    if (note) {
      if (isLesson(note)) this.play(note);
      else this.draft(note);
    }
  }

  private exampleLabel(): string {
    const item = this.examples.find((ex: TopicExample) => ex.row.key === this.exampleKey);
    return item ? item.paper + ' · 第 ' + item.number + ' 题 · ' + questionName(item.row.type) : '例题题干';
  }

  private setExample(key: string): void {
    this.exampleKey = '';
    this.stemText = '';
    if (!key) return;
    try {
      this.stemText = exampleStem(this.ws.space, this.topic, key);
      this.exampleKey = key;
    } catch (e) { this.ws.fail(e as Error); }
  }

  private referenceText(): string {
    return selectedText(this.ws.space, this.citation, 6000, this.sourceStart);
  }

  private sourceOffset(): number {
    const t = current(this.ws.space).topics.find((v: Topic) => v.id === this.topic);
    return topicOffset(t, this.citation);
  }

  private useTopic(): void {
    this.support = undefined;
    this.sourceStart = this.sourceOffset();
    this.examples = topicExamples(this.ws.space, this.topic);
    this.setExample(this.examples.find((r: TopicExample) => r.remote && !r.row.stemImages?.length)?.row.key ||
      this.examples.find((r: TopicExample) => r.remote)?.row.key || '');
  }

  private mark(): string {
    return this.topic + '/' + this.citation + '/' + this.sourceStart + '/' + this.exampleKey + '/' +
      (this.support ? this.support.id + '/' + this.support.offset : '') + '/' + JSON.stringify(this.unit);
  }
  private edited(): boolean { return this.trial || ['编辑', '选课', '讲法'].includes(this.view) && this.baseline !== this.mark(); }
  private topicId(): string {
    return current(this.ws.space).topics.find((t: Topic) => belongsTo(t, this.ws.router.id))?.id || '';
  }

  private shelf(): void {
    this.setExample('');
    this.feedbackRows = [];
    this.view = '目录';
    this.returnDraft = '';
    this.guideOption = lessonGuide(this.ws.space, this.ws.today, this.topicId(), this.excerpt);
    this.trial = false;
    this.prepared = undefined;
    this.saved = '';
    this.ws.remember(this.excerpt ? 'excerpt/' + this.excerpt : '');
    this.ws.jump();
  }

  private leave(): void {
    if (this.edited()) this.ws.confirmLeave(() => this.shelf());
    else this.shelf();
  }

  private page(part: string): void {
    if (this.ws.prefs.motion) this.getUIContext().animateTo({duration: 180, curve: Curve.EaseOut}, () => { this.part = part; });
    else this.part = part;
    this.ws.jump();
  }

  private reset(): void {
    this.started = Date.now();
    this.step = 0;
    this.result = '';
    this.cardAdded = false;
    this.original = copy(this.unit);
    this.part = '讲解';
    this.view = '播放';
    this.ws.jump();
  }

  private play(n: Note): void {
    try {
      this.unit = loadLesson(n);
      this.topic = n.topic;
      this.citation = n.citation;
      this.support = n.support;
      this.sourceStart = n.sourceOffset || 0;
      this.examples = topicExamples(this.ws.space, this.topic);
      this.setExample(this.examples.some((ex: TopicExample) => ex.row.key === n.key) ? n.key : '');
      this.feedbackRows = n.peer?.slice() || [];
      this.saved = n.id;
      this.ws.remember(n.id);
      this.reset();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private example(curve: boolean): void {
    this.unit = curve ? curveLesson() : sampleLesson();
    this.topic = '';
    this.citation = '';
    this.support = undefined;
    this.sourceStart = 0;
    this.setExample('');
    this.examples = [];
    this.saved = '';
    this.reset();
  }

  private draft(note?: Note): void {
    try {
      const rec = lessonGuide(this.ws.space, this.ws.today, note ? note.topic : this.topicId(), note ? note.citation : this.excerpt);
      this.guideOption = rec;
      this.topic = note ? note.topic : rec.topic;
      this.feedbackRows = [];
      this.citation = note ? note.citation : rec.citation;
      this.support = undefined;
      this.useTopic();
      if (note) {
        this.sourceStart = note.sourceOffset || 0;
        this.setExample(this.examples.some((ex: TopicExample) => ex.row.key === note.key) ? note.key : '');
      }
      this.unit = guidedLesson(this.ws.space, rec, note);
      this.saved = '';
      this.returnDraft = '';
      this.baseline = this.mark();
      this.teaching = rec.style;
      this.explanation = note ? '从笔记开始' : rec.reason;
      this.customize = false;
      this.fromEditor = false;
      this.guide('选课');
      if (note && note.body.length > 6000) this.ws.toast('课堂讲解用了笔记前 6000 字，完整笔记仍保留。');
    } catch (e) { this.ws.fail(e as Error); }
  }

  private previousStep(): void {
    this.guide(this.fromEditor ? '编辑' : '选课');
  }

  private guide(to: string): void {
    this.getUIContext().getFocusController().clearFocus();
    if (this.ws.prefs.motion) this.getUIContext().animateTo({duration: 180, curve: Curve.EaseOut}, () => { this.view = to; });
    else this.view = to;
    this.ws.jump();
  }

  private closeSource(): void {
    this.choosingSource = false;
    this.ws.jump();
  }

  private sourceChosen(id: string): void {
    if (id !== this.citation) this.support = undefined;
    this.citation = id;
    this.sourceStart = this.sourceOffset();
    if (this.unit.origin !== '本机笔记') this.unit.intro = this.referenceText();
    this.closeSource();
  }

  private snapshot(): string {
    const prior: BeforeGeneration = {support: this.support, offset: this.sourceStart, key: this.exampleKey, topic: this.topic, citation: this.citation, unit: this.unit,
      saved: this.saved, trial: this.trial};
    return JSON.stringify(prior);
  }

  private rehearse(): void {
    try {
      const next = readingLesson(this.unit);
      this.returnDraft = this.snapshot();
      this.unit = next;
      this.saved = '';
      this.trial = true;
      this.reset();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private restoreInput(): void {
    if (!this.returnDraft) return;
    const apply = () => {
      const prior = JSON.parse(this.returnDraft) as BeforeGeneration;
      this.unit = prior.unit;
      this.topic = prior.topic;
      this.citation = prior.citation;
      this.support = prior.support;
      this.sourceStart = prior.offset;
      this.setExample(prior.key);
      this.returnDraft = '';
      this.trial = prior.trial;
      this.saved = prior.saved;
      this.previousStep();
    };
    this.ws.confirmLeave(apply);
  }

  private selectTopic(i: number): void {
    const t = current(this.ws.space).topics[i];
    if (!t || t.id === this.topic) return;
    const choose = () => {
      const rec = lessonGuide(this.ws.space, this.ws.today, t.id);
      this.guideOption = rec;
      this.topic = t.id;
      this.setExample('');
      this.teaching = rec.style;
      this.citation = rec.citation;
      this.useTopic();
      this.explanation = rec.reason;
      this.unit = guidedLesson(this.ws.space, rec);
      this.baseline = this.mark();
      this.customize = false;
    };
    if (this.edited() || this.unit.origin === '本机笔记') this.ws.confirmLeave(choose);
    else choose();
  }

  private edit(): void {
    if (!['编辑', '选课', '讲法'].includes(this.view) && !this.trial) this.baseline = this.mark();
    this.feedbackRows = [];
    this.view = '编辑';
    this.ws.jump();
  }

  private preview(): void {
    try {
      validateLesson(this.unit);
      if (this.edited()) {
        this.saved = '';
        this.trial = true;
      }
      this.reset();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private notes(lessons: boolean): Note[] {
    const key = this.query.trim().toLowerCase();
    const topic = current(this.ws.space).topics.find((t: Topic) => belongsTo(t, this.ws.router.id));
    return this.ws.space.notes.filter((n: Note) => isLesson(n) === lessons &&
      (!lessons || !topic || belongsTo(topic, n.topic)) && (!key || (n.title + n.body).toLowerCase().includes(key)));
  }

  private persist(complete: boolean): boolean {
    if (!this.ws.hasSpace()) return false;
    const currentNote = this.ws.space.notes.find((n: Note) => n.id === this.saved);
    let next = '';
    const ok = this.ws.commit((s: Space) => {
      const note = complete && currentNote ? currentNote : storeLesson(s, this.unit, this.topic, this.citation, this.exampleKey, this.sourceStart, this.support);
      if (!currentNote && this.feedbackRows.length) note.peer = this.feedbackRows.slice();
      if (complete) finishLesson(s, note, this.result, this.step, (Date.now() - this.started) / 1000, this.ws.today);
      next = note.id;
    }, complete ? '已记入课堂学习记录，不计为独立作答。' : '已保存为课堂笔记，可以离线重放。');
    if (ok) {
      this.saved = next;
      this.returnDraft = '';
      this.trial = false;
      this.baseline = this.mark();
      this.ws.remember(next);
      if (this.view === '编辑') this.reset();
    }
    return ok;
  }

  private card(): void {
    this.cardAdded = this.ws.commit((s: Space) => { lessonCard(s, this.unit, this.topic, this.citation, this.sourceStart); }, '已加入复习卡片。');
  }

  private annotate(): void {
    const n = newNote(this.topic, this.citation);
    if (this.sourceStart && this.citation) n.sourceOffset = this.sourceStart;
    n.title = '课堂笔记 · ' + this.unit.title;
    this.ws.pendingNote = n;
    this.ws.go('编辑笔记');
  }

  private completed(): boolean {
    return !!this.saved && this.ws.space.activity.some((a: Activity) =>
      a.kind === '互动课堂' && a.detail === this.saved && a.date === this.ws.today);
  }

  private lessonData(): RequestData {
    return lessonRequest(this.unit.title, this.unit.goal, authorizedText(this.ws.space, this.citation, 6000, this.sourceStart),
      this.teaching, exampleStem(this.ws.space, this.topic, this.exampleKey),
      supplementText(this.ws.space, this.citation, this.support));
  }

  private prepare(): void {
    try {
      requireModelAccess(this.ws.models);
      const p = provider(this.ws.models, 'AI 课程');
      if (!p) { this.ws.toast('请先在模型设置中选择 AI 课程连接。'); return; }
      const data = this.lessonData();
      requestBody(p, data);
      this.selected = p;
      this.prepared = data;
      this.getUIContext().getFocusController().clearFocus();
      this.ws.jump();
    } catch (e) { this.ws.fail(e as Error); }
  }

  private cancelPreview(): void {
    this.prepared = undefined;
    this.selected = undefined;
    this.ws.jump();
  }

  private send(p: ModelProfile, data: RequestData): void {
    if (this.ws.working) return;
    runModel(this.ws, '导师正在准备课堂', false, async (client: ModelProvider) => {
      requireThat(JSON.stringify(this.lessonData()) === JSON.stringify(data) &&
        provider(this.ws.models, 'AI 课程')?.id === p.id, '课堂依据或连接有变化，请重新预览。');
      const reply = await ask(this.ws, client, p.id, 'AI 课程', data);
      client.ensureActive();
      const lesson = generatedLesson(reply.text, reply.model || p.model);
      this.returnDraft = this.snapshot();
      this.feedbackRows = [];
      this.unit = lesson;
      this.saved = '';
      this.cancelPreview();
      this.trial = true;
      this.reset();
      this.ws.toast('已生成草案，请核对步骤和判断依据再保存。');
    });
  }

  @Builder
  PickLesson() {
    SectionTitle({title: '1 / 3　这节课学什么？', dark: this.dark})
    LineText({text: this.explanation + ' · 建议' + this.teaching, dark: this.dark, tone: 'accent'})
    if (current(this.ws.space).topics.length > 0) {
      DropChoice({title: '知识点', tag: 'lesson-topic', dark: this.dark,
        labels: current(this.ws.space).topics.map((t: Topic) => t.title),
        selected: current(this.ws.space).topics.findIndex((t: Topic) => t.id === this.topic),
        choose: (i: number) => this.selectTopic(i)})
    }
    Column({space: 9}) {
      SectionTitle({title: this.unit.title || '自定课名', action: this.customize ? '收起' : '调整', dark: this.dark,
        onAction: () => { this.customize = !this.customize; }})
      if (this.customize || !this.unit.title) {
        Field({title: '课堂名称', value: this.unit.title, max: 80, dark: this.dark, edit: (v: string) => { this.unit.title = v; }})
        Field({title: '学习目标', value: this.unit.goal, max: 350, dark: this.dark, edit: (v: string) => { this.unit.goal = v; }})
      } else {
        LineText({text: this.unit.goal || '围绕本节主题讲解并自测', dark: this.dark})
      }
    }.padding(18).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
    ItemRow({title: this.citation ? cite(this.ws.space, this.citation) : '参考原文 · 可选',
      subtitle: this.citation ? brief(this.referenceText(), 110) :
        this.guideOption?.candidate ? '找到相关片段，点此选择后才会附上' : '不附原文，可自行选择',
      value: this.citation ? '更换' : '选择', dark: this.dark, icon: $r('app.media.ic_book'),
      onTap: () => { this.choosingSource = true; this.ws.jump(); }})
    if (this.citation) {
      Action({label: '不附原文', kind: 'text', dark: this.dark, compact: true, onTap: () => this.sourceChosen('')})
    }
    if (this.unit.origin === '本机笔记') {
      LineText({text: '已带入笔记标题。手动编排保留笔记正文，AI 只使用上面选定的内容。', dark: this.dark})
    }
    Action({label: '下一步 · 选择讲法', tag: 'lesson-style', dark: this.dark,
      disabled: !this.unit.title.trim(), onTap: () => this.guide('讲法')})
    if (this.unit.intro.trim() && this.unit.title.trim() && this.unit.goal.trim()) {
      Action({label: '用已有内容试播自学课', kind: 'soft', tag: 'lesson-local', dark: this.dark, onTap: () => this.rehearse()})
    }
    Action({label: '自己编排课堂', kind: 'text', tag: 'lesson-manual', dark: this.dark, onTap: () => this.edit()})
  }

  @Builder
  StyleStep() {
    SectionTitle({title: '2 / 3　想怎么学？', dark: this.dark})
    LineText({text: this.unit.title + ' · ' + (this.citation ? cite(this.ws.space, this.citation) : '未附教材'), dark: this.dark})
    if (this.examples.length) {
      DropChoice({title: '本节例题', tag: 'lesson-example', dark: this.dark,
        labels: ['不附例题'].concat(this.examples.map((e: TopicExample) => e.paper + ' · 第 ' + e.number + ' 题')),
        selected: 1 + this.examples.findIndex((e: TopicExample) => e.row.key === this.exampleKey),
        choose: (i: number) => this.setExample(this.examples[i - 1]?.row.key || '')})
      if (this.stemText) { LineText({text: '只附题干 · ' + this.exampleLabel() + '\n' + this.stemText, dark: this.dark}) }
    }
    if (this.citation) {
      SupportPicker({ws: this.ws, topic: this.topic, primary: this.citation, link: this.support, dark: this.dark,
        choose: (item?: TextLink) => { this.support = item; }, search: () => {
          this.addingSupport = true;
          this.ws.go('查找依据', '互动课堂', this.unit.title + ' ' + (this.stemText || this.unit.goal));
        }})
    }
    Action({label: this.citation ? '更换主要原文' : '按本节内容查找教材', tag: 'lesson-retrieve', dark: this.dark, kind: 'soft',
      onTap: () => this.ws.go('查找依据', '互动课堂', this.unit.title + ' ' + (this.stemText || this.unit.goal))})
    LineText({text: this.unit.goal, dark: this.dark, tone: 'ink'})
    DropChoice({title: '讲法', tag: 'lesson-method', labels: TEACHING_STYLES, selected: TEACHING_STYLES.indexOf(this.teaching),
      dark: this.dark, choose: (i: number) => { this.teaching = TEACHING_STYLES[i]; }})
    LineText({text: '生成一节可重放的短课，包含讲解、演示和自测。保存前可以试播和修改。', dark: this.dark})
    ModelChoice({ws: this.ws, kind: 'AI 课程', dark: this.dark})
    Action({label: '预览生成请求', tag: 'lesson-generate', dark: this.dark,
      disabled: !provider(this.ws.models, 'AI 课程') || this.ws.models.paused, onTap: () => this.prepare()})
    Action({label: '上一步', kind: 'text', dark: this.dark, onTap: () => this.previousStep()})
  }

  @Builder
  Shelf() {
    Column({space: 12}) {
      Text(this.guideOption?.title || '把讲义变成一节课')
        .fontSize(this.wide ? 27 : 22).fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
      if (this.guideOption) {
        LineText({text: this.guideOption.reason + ' · 建议' + this.guideOption.style, dark: this.dark, tone: 'accent'})
        LineText({text: this.guideOption.goal, dark: this.dark})
        if (this.guideOption.citation) {
          LineText({text: cite(this.ws.space, this.guideOption.citation), dark: this.dark})
        }
      }
      if (!this.expanded && !this.ws.models.paused && provider(this.ws.models, 'AI 课程')) {
        Action({label: '按推荐预览生成请求', dark: this.dark, tag: 'lesson-quick', onTap: () => {
          this.draft();
          if (this.view === '选课') this.prepare();
        }})
      }
      Row({space: 10}) {
        Action({label: '新建课堂', dark: this.dark, tag: 'lesson-new', onTap: () => this.draft()}).layoutWeight(1)
        Action({label: '从笔记开始', kind: 'neutral', dark: this.dark, onTap: () => {
          this.expanded = !this.expanded; this.shown = 3; this.query = '';
        }}).layoutWeight(1)
      }.width('100%')
    }.padding(this.wide ? 28 : 20).width('100%').backgroundColor(pale(this.dark)).borderRadius(22)
      .alignItems(HorizontalAlign.Start)
    SectionTitle({title: this.expanded ? '选择一份笔记' : '已保存的课堂', action: this.expanded ? '返回课堂' : '',
      dark: this.dark, onAction: () => { this.expanded = false; this.query = ''; this.shown = 3; }})
    if (this.ws.space.notes.length > 8) {
      Field({value: this.query, hint: '搜索标题或内容', dark: this.dark, edit: (v: string) => { this.query = v; this.shown = 3; }})
    }
    if (!this.notes(!this.expanded).length) {
      LineText({text: this.expanded ? '暂无可用笔记。可以新建课堂并选择资料原文。' : '还没有匹配的课堂，先试试下面的演示。', dark: this.dark})
    }
    ForEach(this.notes(!this.expanded).slice(this.shown - 3, this.shown), (n: Note) => {
      ItemRow({title: n.title, subtitle: stamp(n.changed) + (n.topic ? ' · ' + topicTitle(this.ws.space, n.topic) : ''),
        dark: this.dark, value: this.expanded ? '选用' : '重放', icon: $r('app.media.ic_book'),
        onTap: () => { if (this.expanded) this.draft(n); else this.play(n); }})
    }, (n: Note) => n.id + n.changed)
    if (this.notes(!this.expanded).length > this.shown || this.shown > 3) {
      Action({label: this.notes(!this.expanded).length > this.shown ? '下一组' : '回到第一组', kind: 'text', dark: this.dark, onTap: () => { this.shown = this.notes(!this.expanded).length > this.shown ? this.shown + 3 : 3; }})
    }
    if (!this.expanded && !this.query && this.shown === 3) {
      SectionTitle({title: '动手试一试', dark: this.dark})
      Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween}) {
        ItemRow({title: '一组数据，两种中心', subtitle: '移动一个读数，比较平均数与中位数', dark: this.dark,
          tag: 'lesson-stats', icon: $r('app.media.ic_layers'), onTap: () => this.example(false)})
          .width(this.wide ? '49%' : '100%')
        ItemRow({title: '抛物线的开口和顶点', subtitle: '改变系数，观察函数图像', dark: this.dark,
          tag: 'lesson-curve', icon: $r('app.media.ic_review'), onTap: () => this.example(true)})
          .width(this.wide ? '49%' : '100%').margin({top: this.wide ? 0 : 10})
      }.width('100%')
    }
  }

  @Builder
  Introduction() {
    Column({space: 12}) {
      Text(this.unit.goal).fontSize(18).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
      if (this.unit.prior) { LineText({text: '预备知识　' + this.unit.prior, dark: this.dark}) }
      LineText({text: '看完演示并完成自测，即可记录本次学习。', dark: this.dark, tone: 'accent'})
    }.width('100%').padding(18).backgroundColor(pale(this.dark)).borderRadius(18).alignItems(HorizontalAlign.Start)
    ReviewText({content: this.unit.intro, dark: this.dark, textSize: this.wide ? 19 : 17})
    if (this.unit.formula) {
      ReviewText({content: this.unit.formula, dark: this.dark, textSize: 18})
        .width('100%').padding(16).backgroundColor(panel(this.dark)).borderRadius(18)
    }
    if (this.unit.comparison) {
      SectionTitle({title: '对比与辨析', dark: this.dark})
      ReviewText({content: this.unit.comparison, dark: this.dark, textSize: 16})
    }
    if (this.citation) {
      ItemRow({title: cite(this.ws.space, this.citation), subtitle: brief(this.referenceText(), 100),
        value: '查阅', dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => {
          const c = chunkOf(this.ws.space, this.citation);
          if (this.trial) this.ws.toast('请先保存课堂，再跳转到原文。');
          else if (c) this.ws.go('阅读资料', c.source, c.id, false, this.sourceStart);
        }})
    } else {
      LineText({text: '未提供参考资料，可在编辑中补充原文。', dark: this.dark, tone: 'warn'})
    }
    if (this.support) {
      ItemRow({title: '补充依据 · ' + cite(this.ws.space, this.support.id), tag: 'lesson-support',
        subtitle: brief(chunkOf(this.ws.space, this.support.id)?.text.slice(this.support.offset) || '', 92),
        value: '查阅', dark: this.dark, icon: $r('app.media.ic_book'), onTap: () => {
          if (!this.support) return;
          const c = chunkOf(this.ws.space, this.support.id);
          if (this.trial) this.ws.toast('请先保存课堂，再跳转到原文。');
          else if (c) this.ws.go('阅读资料', c.source, c.id, false, this.support.offset);
        }})
    }
    if (this.stemText) {
      LineText({text: this.exampleLabel() + '\n' + brief(this.stemText, 130), tone: 'accent', dark: this.dark})
    }
    if (this.unit.origin.startsWith('模型草案') || this.feedbackRows.length) {
      ItemRow({title: this.feedbackRows.length ? '复核意见 · ' + this.feedbackRows[0].status : '复核这节课',
        subtitle: this.feedbackRows[0]?.reason || '对照教材、例题和自测，先预览再发送', tag: 'lesson-peer',
        icon: $r('app.media.ic_review'), dark: this.dark, onTap: () => this.ws.go('协作复核', 'lesson')})
    }
    if (this.saved && this.topic) {
      Action({label: '按本节生成练习', kind: 'soft', tag: 'lesson-writing', dark: this.dark,
        onTap: () => this.ws.go('AI 出题', this.topic, 'lesson/' + this.saved)})
    }
    Action({label: '进入演示', dark: this.dark, tag: 'lesson-demo', onTap: () => this.page('演示')})
  }

  @Builder
  Demo() {
    Flex({wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween}) {
      if (graphDemo(this.unit.demo)) {
        LessonGraph({unit: $unit, dark: this.dark, wide: this.wide}).width(this.wide ? '49%' : '100%')
      }
      LessonSteps({unit: this.unit, dark: this.dark, wide: this.wide, motion: this.ws.prefs.motion, step: $step})
        .width(this.wide && graphDemo(this.unit.demo) ? '49%' : '100%')
        .margin({top: !this.wide && graphDemo(this.unit.demo) ? 12 : 0})
    }.width('100%')
    if (graphDemo(this.unit.demo)) {
      Action({label: '还原初始参数', kind: 'text', dark: this.dark, onTap: () => {
        if (this.original) this.unit = copy(this.original);
      }})
    }
    Action({label: '开始自测', dark: this.dark, tag: 'lesson-test', onTap: () => this.page('自测')})
  }

  @Builder
  Check() {
    Column({space: 14}) {
      ReviewText({content: this.unit.test, dark: this.dark, textSize: 18})
      if (this.completed() && passesLesson(this.unit, this.result, this.step)) {
        LineText({text: '本次回答 · ' + this.result, dark: this.dark})
      } else if (this.unit.answer === '自行核对') {
        Action({label: '对照答案', kind: 'soft', dark: this.dark, onTap: () => { this.result = '核对'; }})
      } else {
        Choice({options: ['正确', '错误'], selected: this.result, dark: this.dark, select: (v: string) => { this.result = v; }})
      }
      if (this.result) {
        if (this.unit.answer !== '自行核对') {
          Text(this.result === this.unit.answer ? '答对了' : '再想一想').fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor(this.result === this.unit.answer ? accent(this.dark) : warn(this.dark))
        }
        ReviewText({content: this.unit.explanation || this.unit.intro, dark: this.dark, textSize: 16})
        if (this.unit.answer === '自行核对' && this.result !== '自行核对') {
          Action({label: '我能独立复述', kind: 'soft', dark: this.dark,
            onTap: () => { this.result = '自行核对'; }})
        }
      }
    }.padding(18).borderRadius(20).width('100%').backgroundColor(panel(this.dark)).alignItems(HorizontalAlign.Start)
    if (this.step < lessonSteps(this.unit).length) {
      Action({label: '看完剩余 ' + (lessonSteps(this.unit).length - this.step) + ' 个步骤', kind: 'soft',
        dark: this.dark, onTap: () => this.page('演示')})
    }
    if (this.completed()) {
      Hint({text: '已完成本次课堂。课堂自测和正式练习分别记录。', dark: this.dark})
      if (this.topic && this.ws.hasPlan()) {
        PlanActions({ws: this.ws, dark: this.dark, topic: this.topic, lesson: this.saved})
      }
    } else {
      Action({label: this.saved ? '记录本次学习' : '保存课堂并记录学习', dark: this.dark, tag: 'lesson-complete',
        disabled: !passesLesson(this.unit, this.result, this.step), onTap: () => { this.persist(true); }})
    }
    if (this.cardAdded) {
      LineText({text: '自测已加入复习卡片', tone: 'accent', dark: this.dark})
    } else if (this.result) {
      Action({label: '将自测加入复习卡片', dark: this.dark, kind: 'soft', onTap: () => this.card()})
    }
    if (this.saved) {
      Row({space: 10}) {
        Action({label: '记笔记', dark: this.dark, kind: 'neutral', onTap: () => this.annotate()}).layoutWeight(1)
        if (this.topic && !(this.completed() && this.ws.hasPlan())) {
          Action({label: '配套练习', kind: 'soft', dark: this.dark,
            onTap: () => this.ws.compose('综合', '', this.topic)}).layoutWeight(1)
        }
      }.width('100%')
    }
  }

  @Builder
  Player() {
    Row({space: 10}) {
      Text(this.unit.title).fontSize(this.wide ? 26 : 22).fontWeight(FontWeight.Bold).layoutWeight(1).fontColor(ink(this.dark))
      if (this.part === '讲解') {
        Action({label: '编辑', kind: 'soft', compact: true, dark: this.dark, onTap: () => this.edit()})
      }
    }.width('100%')
    LineText({text: this.unit.origin + (this.topic ? ' · ' + topicTitle(this.ws.space, this.topic) : ''), dark: this.dark})
    Choice({options: ['讲解', '演示', '自测'], selected: this.part, dark: this.dark, select: (next: string) => this.page(next)})
    if (this.part === '讲解') { this.Introduction() }
    else if (this.part === '演示') { this.Demo() }
    else { this.Check() }
    if (!this.saved && this.part !== '演示') {
      Action({label: '保存在本机，稍后重放', dark: this.dark, kind: 'neutral', tag: 'lesson-save',
        onTap: () => { this.persist(false); }})
    }
    if (this.part === '讲解') {
      if (this.returnDraft) {
        Action({label: '恢复生成前的内容', kind: 'soft', dark: this.dark, tag: 'lesson-undo', onTap: () => this.restoreInput()})
      }
      Action({label: '返回课堂目录', kind: 'text', dark: this.dark, onTap: () => this.leave()})
    }
  }

  @Builder
  Confirm(p: ModelProfile, data: RequestData) {
    SectionTitle({title: '3 / 3　确认生成课堂', dark: this.dark})
    LineText({text: this.unit.title + ' · ' + this.teaching, dark: this.dark, tone: 'accent'})
    LineText({text: this.unit.goal, dark: this.dark, tone: 'ink'})
    if (this.citation) {
      LineText({text: cite(this.ws.space, this.citation) + '\n' + brief(this.referenceText(), 160), dark: this.dark})
    } else {
      LineText({text: '未附原文，生成后请自行核实。', dark: this.dark})
    }
    if (this.support) {
      LineText({text: '补充依据 · 最多 1600 字 · ' + cite(this.ws.space, this.support.id) + '\n' +
        brief(chunkOf(this.ws.space, this.support.id)?.text.slice(this.support.offset) || '', 120), dark: this.dark, tone: 'accent'})
    }
    if (this.exampleKey) {
      LineText({text: '将附例题题干 · 至多 400 字\n' + this.stemText, tone: 'accent', dark: this.dark})
      LineText({text: '不附选项、答案、解析和题图。请确认有权向模型提供此题干。', dark: this.dark})
    }
    LineText({text: requestSummary(p, data), dark: this.dark})
    Hint({text: '将发送课堂名称、目标、讲法及上方所选内容，主要原文最多 6000 字。服务商可能保留内容并收费。原有笔记、错题与诊断记录不会附加。', dark: this.dark, warning: true})
    PreviewData({requests: [data], dark: this.dark})
    Action({label: '确认发送', dark: this.dark, tag: 'lesson-send', onTap: () => this.send(p, data)})
    Action({label: '调整讲法或模型', dark: this.dark, kind: 'soft', onTap: () => {
      this.cancelPreview(); this.guide('讲法');
    }})
    Action({label: '返回修改', dark: this.dark, kind: 'neutral', onTap: () => { this.cancelPreview(); this.previousStep(); }})
  }

  build() {
    Column({space: 14}) {
      if (!this.ws.hasSpace()) {
        Hint({text: '请先创建学习空间或导入题库。', dark: this.dark})
        Action({label: '新建目标', dark: this.dark, onTap: () => this.ws.go('新建目标')})
      } else if (this.prepared && this.selected) {
        this.Confirm(this.selected, this.prepared)
      } else if (this.choosingSource) {
        TeachingSource({ws: this.ws, dark: this.dark, chosen: this.citation, suggestion: this.guideOption?.candidate || '',
          change: (id: string) => this.sourceChosen(id), close: () => this.closeSource()})
      } else if (this.view === '选课') {
        this.PickLesson()
      } else if (this.view === '讲法') {
        this.StyleStep()
      } else if (this.view === '编辑') {
        LessonEditor({ws: this.ws, unit: $unit, topic: $topic, citation: $citation, picking: $selectingMaterial, wide: this.wide, dark: this.dark,
          preview: () => this.preview(), save: () => { this.persist(false); }, onGenerate: () => { this.fromEditor = true; this.guide('讲法'); }})
      } else if (this.view === '播放') {
        this.Player()
      } else {
        this.Shelf()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
