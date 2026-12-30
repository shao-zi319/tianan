import { topicOffset } from '../domain/SourcePositions';
import { topicExamples } from '../domain/PaperStudy';
import { BankExamples } from './BankExamples';
import { DropChoice } from './DropChoice';
import { PlanActions } from './PlanActions';
import { isLesson } from '../domain/Lesson';
import { Workspace } from '../services/Workspace';
import { current, Topic, Chunk, Note, ChatTurn, newNote, topicTitle, newTopic } from '../domain/Types';
import { chunkOf, cite, searchChunks } from '../domain/Library';
import { daily } from '../domain/Planner';
import { summarize, Mastery } from '../domain/Practice';
import { brief } from '../domain/Common';
import { ReviewText } from '../pages/ReviewText';
import { Action, Choice, ItemRow, LineText, SectionTitle, Hint, ink, dim, pale, accent, panel, edge, pressEffect } from './Controls';

// One topic drives the reader, tutor context and local practice. No request is made when switching panes.
@Component
export struct StudyDesk {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private widthVp: number = 0;
  @StorageLink('shoreDeskCatalog') private catalog: boolean = true;
  @StorageLink('shoreDeskSide') private side: boolean = true;
  @StorageLink('shoreDeskLeftwidth') private leftWidth: number = 220;
  @StorageLink('shoreDeskRightwidth') private rightWidth: number = 275;
  @State private view: string = '教材';
  @State private selected: Topic = newTopic();
  @State private sections: Chunk[] = [];
  @State private piece: number = 0;
  @State private notes: Note[] = [];
  @State private turns: ChatTurn[] = [];
  @State private rating: string = '';
  @State private pick: number = 0;
  @State private showNotes: boolean = false;
  @State private showHistory: boolean = false;
  private hasExamples: boolean = false;
  private preferred: string = '';
  private before: number = 0;
  private body: Scroller = new Scroller();
  private stats: Mastery[] = [];

  aboutToAppear(): void {
    const topics = current(this.ws.space).topics;
    if (!topics.length) return;
    const remembered = this.ws.router.detail.split('/');
    this.preferred = remembered[3] || '';
    const key = remembered[0] || this.ws.router.id || daily(this.ws.space, this.ws.today).focus[0];
    this.stats = summarize(this.ws.space);
    this.choose(topics.find((t: Topic) => t.id === key) || topics[0] || newTopic());
    const index = this.sections.findIndex((c: Chunk) => c.id === remembered[1]);
    if (index >= 0) this.piece = index;
    if (remembered[2] === '研习' || remembered[2] === '目录') this.view = remembered[2];
    this.showNotes = !!this.notes.length && remembered[4] === 'notes';
    this.showHistory = !!this.turns.length && remembered[4] === 'history';
    this.remember();
  }

  private remember(): void {
    this.ws.remember(this.selected.id + '/' + (this.sections[this.piece]?.id || '') + '/' + this.view + '/' + this.preferred +
      '/' + (this.showNotes ? 'notes' : this.showHistory ? 'history' : ''));
  }

  private choose(t: Topic): void {
    this.selected = t;
    this.showNotes = false;
    this.showHistory = false;
    const s = this.ws.space;
    this.hasExamples = topicExamples(s, t.id).length > 0;
    const rows: Chunk[] = [];
    const ids = [t.source].concat(t.extraSources || []);
    for (const id of ids) {
      if (!id) continue;
      const c = chunkOf(s, id);
      if (c) rows.push(c);
    }
    const matches = searchChunks(s, t.title, '', 8, true);
    this.sections = rows.concat(matches.filter((c: Chunk) => !ids.includes(c.id)));
    this.piece = 0;
    this.pick = Math.max(0, current(s).topics.findIndex((a: Topic) => a.id === t.id));
    this.notes = s.notes.filter((n: Note) => n.topic === t.id || !!t.aliasIds?.includes(n.topic))
      .sort((a: Note, b: Note) => b.changed - a.changed);
    this.turns = s.chats.filter((c: ChatTurn) => c.topic === t.id || !!t.aliasIds?.includes(c.topic)).slice().reverse();
    this.rating = this.stats.find((m: Mastery) => m.topic === t.id)?.label || '未诊断';
    this.view = '教材';
    this.remember();
    try { this.body.scrollTo({xOffset: 0, yOffset: 0}); } catch (_) {}
  }

  private changePane(index: number): void {
    this.getUIContext().animateTo({duration: this.ws.prefs.motion ? 200 : 0, curve: Curve.EaseOut}, () => {
      this.catalog = index === 0 || index === 1;
      this.side = index === 0 || index === 2;
    });
  }

  private expand(notes: boolean): void {
    this.getUIContext().animateTo({duration: this.ws.prefs.motion ? 180 : 0, curve: Curve.EaseOut}, () => {
      this.showNotes = notes && !this.showNotes;
      this.showHistory = !notes && !this.showHistory;
    });
    this.remember();
  }

  private movePiece(step: number): void {
    const next = this.piece + step;
    if (next < 0 || next >= this.sections.length) return;
    this.piece = next;
    this.remember();
    this.body.scrollTo({xOffset: 0, yOffset: 0});
  }

  private tools(): MenuElement[] {
    const entries: MenuElement[] = [];
    const c = this.sections[this.piece];
    if (c) entries.push({value: '定位原文', action: () => this.ws.go('阅读资料', c.source, c.id, false, topicOffset(this.selected, c.id))});
    if (c && this.hasExamples) entries.push({value: '查看配套例题', action: () => this.ws.go('本节例题', this.selected.id)});
    if (this.piece > 0) entries.push({value: '上一段', action: () => this.movePiece(-1)});
    if (this.piece + 1 < this.sections.length) entries.push({value: '下一段', action: () => this.movePiece(1)});
    if (!c) entries.push({value: '添加资料', action: () => this.ws.go('添加资料')});
    if (this.pick + 1 < current(this.ws.space).topics.length) {
      entries.push({value: '下一节', action: () => this.choose(current(this.ws.space).topics[this.pick + 1])});
    }
    if (this.ws.hasPlan()) {
      if (this.notes.some((n: Note) => n.card)) {
        entries.push({value: '复习本节卡片', action: () => this.ws.go('复习卡片', 'topic', this.selected.id)});
      }
      entries.push({value: '查看今日计划', action: () => this.ws.go('计划')});
    }
    entries.push({value: '资料库', action: () => this.ws.go('资料')});
    if (this.pick > 0) entries.push({value: '上一节', action: () => this.choose(current(this.ws.space).topics[this.pick - 1])});
    if (this.selected.requires.length + entries.length > 9) {
      entries.push({value: '查看前置知识', action: () => this.ws.go('知识点详情', this.selected.id)});
      return entries;
    }
    for (const id of this.selected.requires) {
      entries.push({value: '前置 · ' + topicTitle(this.ws.space, id), action: () => this.ws.go('知识点详情', id)});
    }
    return entries;
  }

  private openNote(n: Note): void {
    if (isLesson(n)) this.ws.go('互动课堂', this.selected.id, n.id);
    else this.ws.go('编辑笔记', n.id);
  }

  private sideOptions(): string[] {
    const options = ['导师与笔记'];
    if (this.notes.length) options.push('笔记与课堂 · ' + this.notes.length);
    if (this.turns.length) options.push('提问记录 · ' + this.turns.length);
    return options;
  }

  @Builder
  DividerGrip(left: boolean) {
    Column() {
      Row().width(4).height(44).borderRadius(2).backgroundColor(dim(this.dark)).opacity(0.38)
    }.width(20).height('100%').justifyContent(FlexAlign.Center)
      .accessibilityText(left ? '拖动调整目录宽度' : '拖动调整研习栏宽度')
      .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 3})
        .onActionStart(() => { this.before = left ? this.leftWidth : this.rightWidth; })
        .onActionUpdate((evt: GestureEvent) => {
          const max = this.widthVp * (left ? 0.26 : 0.31);
          if (left) this.leftWidth = Math.min(max, Math.max(155, this.before + evt.offsetX));
          else this.rightWidth = Math.min(max, Math.max(200, this.before - evt.offsetX));
        }))
  }

  @Builder
  Contents() {
    Scroll() {
      Column({space: 6}) {
        Text(this.ws.space.title).width('100%').fontWeight(FontWeight.Bold).fontColor(ink(this.dark))
          .fontSize(18).padding(8)
        if (current(this.ws.space).topics.length > 2) {
          DropChoice({tag: 'desk-catalog', dark: this.dark, selected: this.pick,
            labels: current(this.ws.space).topics.map((t: Topic, i: number) => (i + 1) + ' · ' + t.module + ' · ' + t.title),
            choose: (i: number) => this.choose(current(this.ws.space).topics[i])})
        }
        if (current(this.ws.space).topics.length > 2) {
          Text(this.selected.module).fontSize(13).fontColor(dim(this.dark)).padding(8).width('100%')
          Text(this.selected.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor(accent(this.dark)).padding(8).width('100%')
          if (this.pick + 1 < current(this.ws.space).topics.length) {
            LineText({text: '下一节 · ' + current(this.ws.space).topics[this.pick + 1].title, dark: this.dark})
          }
        } else {
          ForEach(current(this.ws.space).topics, (t: Topic, i: number) => {
            Text(t.module).fontSize(13).fontColor(dim(this.dark)).padding(8).width('100%')
            if (t.id === this.selected.id) {
              Text((i + 1) + '  ' + t.title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(accent(this.dark))
                .padding(12).width('100%').borderRadius(13).backgroundColor(pale(this.dark))
            } else {
              Text((i + 1) + '  ' + t.title).fontSize(15).fontColor(ink(this.dark))
                .padding(12).width('100%').constraintSize({minHeight: 46}).borderRadius(13)
                .clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.choose(t))
            }
          }, (t: Topic) => t.id)
        }
      }.width('100%').padding(10).alignItems(HorizontalAlign.Start)
    }.height('100%').width(this.widthVp >= 910 ? Math.min(this.leftWidth, this.widthVp * 0.26) : '100%')
      .align(Alignment.TopStart).backgroundColor(panel(this.dark)).borderRadius(20)
  }

  @Builder
  Material(c: Chunk) {
    LineText({text: (this.selected.source === c.id || this.selected.extraSources?.includes(c.id) ?
      '关联原文 · ' : '本机检索 · ') + cite(this.ws.space, c.id), dark: this.dark, tone: 'accent'})
    if (topicOffset(this.selected, c.id)) {
      LineText({text: '从第 ' + (topicOffset(this.selected, c.id) + 1) + ' 字起 · 阅读工具可定位完整原文', dark: this.dark})
    }
    ReviewText({content: c.text.slice(topicOffset(this.selected, c.id)), dark: this.dark, textSize: 18})
  }

  @Builder
  Reader() {
    Scroll(this.body) {
      Column({space: 16}) {
        Row({space: 8}) {
          Text(this.selected.module + ' · ' + this.rating +
            (this.sections.length > 1 ? ' · ' + (this.piece + 1) + '/' + this.sections.length + ' 段' : ''))
            .layoutWeight(1).fontSize(14).fontColor(accent(this.dark))
          Text('阅读工具  ▾').id('desk-tools').fontSize(14).fontWeight(FontWeight.Medium)
            .padding({left: 12, right: 12}).height(40).borderRadius(12).fontColor(accent(this.dark))
            .backgroundColor(pale(this.dark)).clickEffect(pressEffect(this.ws.prefs.motion))
            .bindMenu(this.tools())
        }.width('100%')
        Text(this.selected.title).fontSize(25).fontWeight(FontWeight.Bold).fontColor(ink(this.dark)).width('100%')
        if (this.selected.objective) { LineText({text: this.selected.objective, dark: this.dark, scaleVp: 16}) }
        if (this.selected.requires.length) {
          LineText({text: '前置知识 · ' + this.selected.requires.map((id: string) => topicTitle(this.ws.space, id)).join('、') +
            '（阅读工具中查看）', dark: this.dark})
        }
        Divider().color(edge(this.dark))
        if (this.sections.length) {
          ForEach(this.sections.slice(this.piece, this.piece + 1), (v: Chunk) => {
            this.Material(v)
          }, (v: Chunk) => this.selected.id + ':' + v.id)
        } else {
          ForEach([this.selected.id], (id: string) => {
            BankExamples({ws: this.ws, dark: this.dark, topic: id, reader: true})
          }, (id: string) => id)
        }
        Action({label: '互动课堂', dark: this.dark, kind: 'soft', onTap: () =>
          this.ws.go('互动课堂', this.selected.id, this.sections.length ? 'excerpt/' + this.sections[this.piece].id : '')})
        ForEach([this.selected.id], (id: string) => {
          PlanActions({ws: this.ws, dark: this.dark, compact: true, topic: id, task: id === this.ws.router.id ? this.preferred : ''})
        }, (id: string) => id)
        if (this.widthVp < 910 && this.pick + 1 < current(this.ws.space).topics.length) {
          Action({label: '下一节  →', dark: this.dark, kind: 'text', onTap: () => this.choose(current(this.ws.space).topics[this.pick + 1])})
        }
      }.width('100%').padding(20).alignItems(HorizontalAlign.Start)
    }.height('100%').align(Alignment.TopStart).backgroundColor(panel(this.dark)).borderRadius(20)
  }

  @Builder
  Study() {
    Scroll() {
      Column({space: 10}) {
        if (this.notes.length || this.turns.length) {
          DropChoice({tag: 'desk-study', labels: this.sideOptions(), selected: this.showNotes ? 1 : this.showHistory ? this.sideOptions().length - 1 : 0,
            dark: this.dark, choose: (i: number) => {
              if (i === 0) { if (this.showHistory || this.showNotes) this.expand(this.showNotes); }
              else if (i === 1 && this.notes.length) { if (!this.showNotes) this.expand(true); }
              else if (!this.showHistory) this.expand(false);
            }})
        }
        if (this.showHistory) {
          DropChoice({tag: 'desk-history', dark: this.dark, selected: -1,
            labels: this.turns.map((c: ChatTurn) => brief(c.prompt, 40)),
            choose: (i: number) => {
              const c = this.turns[i];
              this.ws.tutorSession = ''; this.ws.tutorAnswer = '';
              this.ws.tutor('分步讲解', c.topic, c.citation, c.key, c.thread);
            }})
          LineText({text: '最近的回答 · ' + brief(this.turns[0]?.answer || '', 180), dark: this.dark})
        } else if (this.showNotes) {
          DropChoice({tag: 'desk-notes', dark: this.dark, selected: -1,
            labels: this.notes.map((n: Note) => n.title + (isLesson(n) ? ' · 重放' : '')),
            choose: (i: number) => this.openNote(this.notes[i])})
          if (this.notes.length) {
            ItemRow({title: this.notes[0].title, subtitle: isLesson(this.notes[0]) ? '最近保存 · 重放互动课堂' : brief(this.notes[0].body, 70),
              showIcon: false, flat: true, dark: this.dark, onTap: () => this.openNote(this.notes[0])})
          }
        } else {
          SectionTitle({title: 'AI 导师', dark: this.dark})
          LineText({text: this.sections.length ? '可带上正在读的这一段，预览后再发送。' : '未选择资料，可先写下自己的问题。', dark: this.dark})
          Action({label: this.sections.length ? '依据本段提问' : '向导师提问', kind: 'soft', dark: this.dark,
            onTap: () => this.ws.tutor(this.sections.length ? '依据资料' : '分步讲解', this.selected.id, this.sections[this.piece]?.id || '')})
          Divider().color(edge(this.dark))
          SectionTitle({title: '本节笔记', action: '新建', dark: this.dark, onAction: () => {
            const note = newNote(this.selected.id, this.sections[this.piece]?.id || '');
            note.sourceOffset = topicOffset(this.selected, note.citation);
            this.ws.pendingNote = note;
            this.ws.go('编辑笔记');
          }})
          LineText({text: this.notes.length ? '已保存 ' + this.notes.length + ' 篇，切换上方菜单可查看。' :
            '把不易理解的地方记下来，之后可以制成复习卡。', dark: this.dark})
        }
      }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
    }.height('100%').width(this.widthVp >= 910 ? Math.min(this.rightWidth, this.widthVp * 0.31) : '100%')
      .align(Alignment.TopStart).backgroundColor(panel(this.dark)).borderRadius(20)
  }

  build() {
    Column({space: 12}) {
      if (!current(this.ws.space).topics.length) {
        Hint({text: '先在目标里选好学习内容，就能在这里阅读、提问和练习。', dark: this.dark})
        Action({label: '继续设置目标', dark: this.dark, onTap: () => {
          if (current(this.ws.space).guideStep !== undefined) this.ws.go('调整目标', 'resume');
          else this.ws.go('新建目标', 'existing');
        }})
      } else if (this.widthVp >= 910) {
        Row({space: 10}) {
          Text('第 ' + (this.pick + 1) + ' / ' + current(this.ws.space).topics.length + ' 节')
            .fontSize(15).fontColor(dim(this.dark))
          Blank()
          Column() {
            DropChoice({tag: 'desk-layout', labels: ['三栏阅读', '目录与教材', '教材与研习', '专注阅读'],
              dark: this.dark, selected: (this.catalog ? 0 : 2) + (this.side ? 0 : 1),
              choose: (i: number) => this.changePane(i)})
          }.width(176)
        }.width('100%')
        Row() {
          if (this.catalog) { this.Contents(); this.DividerGrip(true) }
          Column() { this.Reader() }.height('100%').layoutWeight(1)
          if (this.side) { this.DividerGrip(false); this.Study() }
        }.width('100%').layoutWeight(1)
      } else {
        Choice({options: ['目录', '教材', '研习'], selected: this.view, dark: this.dark,
          select: (v: string) => { this.view = v; this.remember(); }})
        Column() {
          if (this.view === '目录') { this.Contents() }
          else if (this.view === '研习') { this.Study() }
          else { this.Reader() }
        }.width('100%').layoutWeight(1)
      }
    }.width('100%').height('100%').onAreaChange((old: Area, now: Area) => { this.widthVp = Number(now.width); })
  }
}
