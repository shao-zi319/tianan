import { DropChoice } from './DropChoice';
import { Workspace } from '../services/Workspace';
import { Lesson, DEMOS, CHECKS, graphDemo } from '../domain/Lesson';
import { current, Topic } from '../domain/Types';
import { cite, chunkOf } from '../domain/Library';
import { TopicPicker } from './BankImport';
import { TeachingSource } from './TeachingSource';
import { LessonGraph } from './LessonGraph';
import { Action, SectionTitle, LineText, Field, Choice, Hint } from './Controls';

@Component
export struct LessonEditor {
  @ObjectLink ws: Workspace;
  @Link unit: Lesson;
  @Link citation: string;
  @Link topic: string;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private tab: string = '讲解';
  @State private chooseTopic: boolean = false;
  @Link picking: boolean;
  preview: () => void = () => {};
  onGenerate: () => void = () => {};
  save: () => void = () => {};

  private changeDemo(name: string): void {
    this.unit.demo = name;
    if (name === '数据图') this.unit.x = 10;
    else if (Math.abs(this.unit.x) > 4) this.unit.x = 1;
  }

  private openTab(tab: string): void {
    this.getUIContext().getFocusController().clearFocus();
    if (this.ws.prefs.motion) this.getUIContext().animateTo({duration: 160, curve: Curve.EaseOut}, () => { this.tab = tab; });
    else this.tab = tab;
    this.ws.jump();
  }

  private appendSource(): void {
    const text = chunkOf(this.ws.space, this.citation)?.text || '';
    const all = this.unit.intro.trim() ? this.unit.intro + '\n\n' + text : text;
    if (text && this.unit.intro.trim().endsWith(text.trim())) { this.ws.toast('讲解末尾已有这段原文。'); return; }
    if (all.length > 6000) { this.ws.toast('讲解最多 6000 字，请缩短正文再插入。'); return; }
    this.unit.intro = all;
  }

  @Builder
  Basics() {
    Field({title: '课堂名称', value: this.unit.title, hint: '这节课要学什么？', max: 80, dark: this.dark,
      edit: (v: string) => { this.unit.title = v; }})
    Field({title: '学习目标', value: this.unit.goal, hint: '学完后能做什么？', max: 350, dark: this.dark,
      edit: (v: string) => { this.unit.goal = v; }})
    if (current(this.ws.space).topics.length) {
      SectionTitle({title: '关联知识点', action: this.chooseTopic ? '收起' : '选择', dark: this.dark,
        onAction: () => { this.chooseTopic = !this.chooseTopic; }})
      if (this.chooseTopic) {
        TopicPicker({options: current(this.ws.space).topics, chosen: [this.topic], multiple: false, dark: this.dark,
          change: (ids: string[]) => { this.topic = ids[0] || ''; }})
      } else {
        LineText({text: current(this.ws.space).topics.find((t: Topic) => t.id === this.topic)?.title || '可选',
          dark: this.dark})
      }
    }
    Action({label: '让导师起草整节课', kind: 'soft', dark: this.dark, tag: 'lesson-generate', onTap: this.onGenerate})
    LineText({text: '可在资料页选择原文。仅发送课名、目标、讲法与选段。', dark: this.dark, scaleVp: 13})
  }

  @Builder
  Material() {
    if (this.citation) {
      LineText({text: cite(this.ws.space, this.citation), dark: this.dark, tone: 'accent'})
      LineText({text: chunkOf(this.ws.space, this.citation)?.text.slice(0, 280) || '没有可用原文', dark: this.dark})
      Action({label: '插入原文到讲解末尾', compact: true, kind: 'soft', dark: this.dark, onTap: () => this.appendSource()})
    }
    Action({label: this.citation ? '更换或解除原文' : '选择参考原文', kind: 'neutral', dark: this.dark,
      onTap: () => { this.picking = true; this.ws.jump(); }})
  }

  @Builder
  Explain() {
    Field({title: '前置知识 · 可选', value: this.unit.prior, max: 500, dark: this.dark,
      edit: (v: string) => { this.unit.prior = v; }})
    Field({title: '概念讲解', value: this.unit.intro, hint: '贴入讲义或写下概念，支持 Markdown', max: 6000,
      lines: 6, dark: this.dark, edit: (v: string) => { this.unit.intro = v; }})
    Field({title: '公式 · 可选', value: this.unit.formula, hint: '用 $…$ 或 $$…$$ 包围 LaTeX 公式', max: 1500,
      lines: 2, dark: this.dark, edit: (v: string) => { this.unit.formula = v; }})
    Field({title: '对比与辨析 · 可选', value: this.unit.comparison, max: 1800,
      lines: 3, dark: this.dark, edit: (v: string) => { this.unit.comparison = v; }})
  }

  @Builder
  Demo() {
    SectionTitle({title: '演示方式', dark: this.dark})
    DropChoice({title: '类型', labels: DEMOS, selected: DEMOS.indexOf(this.unit.demo),
      dark: this.dark, choose: (i: number) => this.changeDemo(DEMOS[i])})
    if (graphDemo(this.unit.demo)) {
      LessonGraph({unit: $unit, dark: this.dark, wide: this.wide})
      LineText({text: '保存时将使用上方的初始参数。', dark: this.dark})
    }
  }

  @Builder
  Steps() {
    Field({title: '例题或观察任务', value: this.unit.example, max: 2500, lines: 3, dark: this.dark,
      edit: (v: string) => { this.unit.example = v; }})
    Field({title: '提示', value: this.unit.hint, max: 1000, lines: 2, dark: this.dark,
      edit: (v: string) => { this.unit.hint = v; }})
    Field({title: '逐步揭示 · 每行一个步骤', value: this.unit.steps, max: 6000, lines: 6,
      hint: this.unit.demo === '对照表' ? '每行按“概念｜特点”的格式填写' : '流程、概念图和表格至少两行，最多 16 行',
      dark: this.dark, edit: (v: string) => { this.unit.steps = v; }})
  }

  @Builder
  Assessment() {
    Field({title: '自测题', value: this.unit.test, max: 1500, lines: 3, dark: this.dark,
      edit: (v: string) => { this.unit.test = v; }})
    Choice({options: CHECKS, selected: this.unit.answer, dark: this.dark,
      select: (v: string) => { this.unit.answer = v; }})
    Field({title: this.unit.answer === '自行核对' ? '参考答案 · 留空时使用讲解' : '判断依据',
      value: this.unit.explanation, max: 2200, lines: 4, dark: this.dark,
      edit: (v: string) => { this.unit.explanation = v; }})
    Hint({text: '学习者要看完演示并答对判断题，或对照答案完成自评。结果只计入课堂记录。', dark: this.dark})
  }

  build() {
    Column({space: 14}) {
      if (this.picking) {
        TeachingSource({ws: this.ws, dark: this.dark, chosen: this.citation,
          change: (id: string) => { this.citation = id; this.picking = false; this.ws.jump(); },
          close: () => { this.picking = false; this.ws.jump(); }})
      } else {
        SectionTitle({title: '编辑课堂', action: '试播', dark: this.dark, onAction: this.preview})
        DropChoice({title: '编辑内容', labels: ['课题', '资料', '讲解', '演示', '步骤', '自测'],
          selected: ['课题', '资料', '讲解', '演示', '步骤', '自测'].indexOf(this.tab), dark: this.dark,
          choose: (i: number) => this.openTab(['课题', '资料', '讲解', '演示', '步骤', '自测'][i])})
        if (this.tab === '课题') { this.Basics() }
        else if (this.tab === '资料') { this.Material() }
        else if (this.tab === '讲解') { this.Explain() }
        else if (this.tab === '演示') { this.Demo() }
        else if (this.tab === '步骤') { this.Steps() }
        else { this.Assessment() }
        if (this.tab !== '自测') {
          Action({label: '下一步', dark: this.dark,
            onTap: () => this.openTab(this.tab === '课题' ? '资料' : this.tab === '资料' ? '讲解' : this.tab === '讲解' ? '演示' : this.tab === '演示' ? '步骤' : '自测')})
        }
        Action({label: '另存为本地课堂', dark: this.dark, kind: this.tab === '自测' ? 'primary' : 'soft', onTap: this.save})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
