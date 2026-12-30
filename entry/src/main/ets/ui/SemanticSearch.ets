import { Workspace } from '../services/Workspace';
import { previewVectors, executeVectors, VectorPreview } from '../services/VectorRunner';
import { Source } from '../domain/Types';
import { SourcePick, AIForm, SearchReference } from '../domain/AIForms';
import { cite, chunkOf } from '../domain/Library';
import { SemanticHit, VectorSearch, restoredHits, recommendedPicks, livePicks, togglePassage, vectorPlan, VectorBatch, VectorPiece, blankIndex } from '../domain/Embeddings';
import { provider, VECTOR_ROLE, roleProfiles, remaining, vectorFormat } from '../domain/Model';
import { brief, messageOf } from '../domain/Common';
import { DropChoice } from './DropChoice';
import { Action, ItemRow, Hint, Field, LineText, SectionTitle, panel } from './Controls';

@Component
export struct SemanticSearch {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private page: string = '查找';
  @State private query: string = '';
  @State private source: string = '';
  @State private preview: VectorPreview | undefined = undefined;
  @State private message: string = '';
  @State private failed: boolean = false;
  @State private count: number = 0;
  @State private total: number = 0;
  @State private dimension: number = 0;
  @State private allCount: number = 0;
  @State private calls: number = 0;
  @State private part: number = 0;
  @State private at: number = 0;
  @State private results: SemanticHit[] = [];
  @State private chosen: SourcePick[] = [];
  @State private showingPicks: boolean = false;
  @State private reading: SemanticHit | undefined = undefined;
  private docs: Source[] = [];
  private options: number[] = [1, 3, 5, 10];
  private origin: string = '';

  aboutToAppear(): void {
    this.docs = this.ws.space.sources.filter((f: Source) => !f.archived).reverse();
    this.origin = this.ws.router.id;
    const form = this.ws.router.form;
    this.query = (form?.query === undefined ? this.ws.router.detail : form.query).slice(0, 600).replace(/[\uD800-\uDBFF]$/, '');
    // A study task may draw on several textbooks. Library management starts with one specific version.
    const requested = form?.listing;
    const available = this.docs.some((f: Source) => f.id === requested);
    const removed = !!requested && !available;
    this.source = available && requested ? requested :
      (requested === '' || (!removed && this.origin) ? '' : this.docs[0]?.id || '');
    this.page = form?.mode === '索引' ? '索引' : '查找';
    this.refresh();
    if (this.origin === 'AI 规划') {
      this.chosen = livePicks(this.ws.space, form?.selections || this.ws.selectedPlanSources());
    }
    if (removed) {
      this.page = '查找';
      this.feedback('原来的资料已不可用。请重新核对资料范围。', true);
    } else if (form?.search && form.mode === '结果') {
      this.results = restoredHits(this.ws.space, this.source, form.search.results);
      this.at = Math.min(form.search.page, Math.floor(Math.max(0, this.results.length - 1) / 4) * 4);
      const id = form.search.reading;
      this.reading = this.results.find((h: SemanticHit) => h.chunk.id === id);
      this.page = '结果';
      this.feedback('已恢复上次检索结果 · 没有重复请求');
    }
    this.ws.captureForm = (): AIForm => {
      const draft: AIForm = {listing: this.source, query: this.query, mode: this.page, selections: this.chosen.slice()};
      if (this.page === '结果') {
        draft.search = {page: this.at, reading: this.reading?.chunk.id || '',
          results: this.results.map((h: SemanticHit): SearchReference => ({id: h.chunk.id, offset: h.offset,
            lexical: h.lexical, similarity: h.similarity}))};
      }
      return draft;
    };
    this.ws.backHandler = (): boolean => {
      if (this.showingPicks) { this.showingPicks = false; this.ws.jump(); return true; }
      if (this.reading) { this.reading = undefined; this.ws.jump(); return true; }
      if (this.preview) { this.preview = undefined; this.ws.jump(); return true; }
      if (this.page !== '查找') { this.move('查找'); return true; }
      return false;
    };
  }

  private move(next: string): void {
    this.getUIContext().getFocusController().clearFocus();
    const apply = (): void => { this.page = next; this.reading = undefined; this.preview = undefined; };
    if (this.ws.prefs.motion) this.getUIContext().animateTo({duration: 180, curve: Curve.EaseOut}, apply);
    else apply();
    this.ws.jump();
  }

  private feedback(text: string = '', failed: boolean = false): void {
    this.message = text;
    this.failed = failed;
  }

  private refresh(): void {
    try {
      const p = provider(this.ws.models, VECTOR_ROLE);
      const index = p ? this.ws.vectorState() : blankIndex();
      this.allCount = index.ready.size;
      const plan = vectorPlan(this.ws.space, this.source, index, p?.context || 16384, 0);
      this.count = plan.ready;
      this.total = plan.total;
      this.dimension = index.dimension;
    } catch (e) {
      this.feedback(messageOf(e as Error), true);
      this.allCount = -1;
      this.dimension = 0;
      this.total = 0;
      this.count = 0;
    }
  }

  private local(): void {
    this.results = new VectorSearch(this.ws.space, this.source, this.query).results();
    this.at = 0;
    this.feedback('本机文字匹配 · 未发送请求');
    this.move('结果');
  }

  private prepare(search: boolean): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
      this.preview = previewVectors(this.ws, this.source, search ? this.query.trim() : '', this.options[this.calls]);
      this.part = 0;
      this.feedback();
      this.ws.jump();
    } catch (e) {
      if (search) this.local();
      this.feedback(messageOf(e as Error) + (search ? ' 已退回本机文字搜索。' : ''), true);
    }
  }

  private async execute(): Promise<void> {
    const request = this.preview;
    if (!request || this.ws.working) return;
    await executeVectors(this.ws, request, (hits: SemanticHit[]) => {
      this.results = hits;
      this.at = 0;
    }, (text: string, failed: boolean) => this.feedback(text, failed));
    this.refresh();
    this.move(request.query ? '结果' : this.count === this.total ? '查找' : '索引');
  }

  private clear(): void {
    const space = this.ws.space.id;
    const scope = this.source;
    const file = this.docs.find((f: Source) => f.id === scope);
    if (scope && !file) { this.feedback('资料已变更，请重新选择。', true); return; }
    const detail = file ? file.name + ' · v' + file.version + '\n仅清理这一份，保留其他资料的索引。' :
      '本空间所有资料的向量索引都会清除。';
    this.getUIContext().showAlertDialog({title: file ? '清空这份资料的向量？' : '清空本空间的全部向量？',
      message: detail + '原文、原题和引用都会保留。之后可分批重建，可能重新计费。',
      primaryButton: {value: '取消', action: () => {}}, secondaryButton: {value: '清空索引', action: () => {
        if (space !== this.ws.space.id || scope !== this.source || this.ws.working) return;
        try {
          this.ws.clearVectors(scope);
          this.feedback(file ? '已清空这份资料的索引。' : '已清空本空间索引。');
          this.refresh();
        } catch (e) { this.feedback(messageOf(e as Error), true); }
      }}});
  }

  private picked(hit: SemanticHit): boolean {
    return this.chosen.some((x: SourcePick) => x.id === hit.chunk.id && x.offset === hit.offset);
  }

  private otherPosition(hit: SemanticHit): boolean {
    return this.chosen.some((x: SourcePick) => x.id === hit.chunk.id && x.offset !== hit.offset);
  }

  private choose(hit: SemanticHit): void {
    const pick: SourcePick = { id: hit.chunk.id, offset: hit.offset };
    if (this.origin !== 'AI 规划') {
      this.ws.returnSources([pick]);
      return;
    }
    try { this.chosen = togglePassage(this.chosen, pick); }
    catch (e) { this.ws.fail(e as Error); return; }
    this.reading = undefined;
    this.ws.jump();
  }

  private info(hit: SemanticHit): string {
    return (hit.similarity < 0 ? '文字匹配' : (hit.lexical ? '文字与向量' : '向量') +
      ' · 余弦 ' + hit.similarity.toFixed(2)) + ' · ' + cite(this.ws.space, hit.chunk.id);
  }

  private coverage(): string {
    const p = provider(this.ws.models, VECTOR_ROLE);
    if (this.allCount < 0) return '索引异常。可在设置中打开「本地诊断」检查，或清空选定范围后重建。';
    if (!p) return '本机文字搜索可用。可单独添加向量模型，查找用词不同的相关段落。';
    return vectorFormat(p) + '\n' + p.model + (this.dimension ? ' · ' + this.dimension + ' 维' : '') + '\n当前范围已索引 ' +
      this.count + ' / ' + this.total + ' 段 · 今日剩余 ' + remaining(p) + ' 次请求';
  }

  private canUse(): boolean { return !this.ws.models.paused && !!provider(this.ws.models, VECTOR_ROLE); }

  @Builder
  Scope() {
    if (this.docs.length > 1) {
      DropChoice({title: '资料范围', tag: 'vector-source', dark: this.dark,
        labels: ['当前空间全部资料'].concat(this.docs.map((f: Source) => f.name + ' · v' + f.version)),
        selected: 1 + this.docs.findIndex((f: Source) => f.id === this.source),
        choose: (i: number) => {
          this.source = this.docs[i - 1]?.id || '';
          this.feedback();
          this.refresh();
        }})
    } else if (this.docs.length) {
      LineText({text: this.docs[0].name + ' · v' + this.docs[0].version, tone: 'accent', dark: this.dark})
    }
  }

  @Builder
  Search() {
    if (this.chosen.length) {
      SectionTitle({title: '已选 ' + this.chosen.length + ' 段 · 可以接着查', dark: this.dark, action: '核对所选',
        onAction: () => { this.showingPicks = true; this.ws.jump(); }})
    }
    SectionTitle({title: this.origin ? '为 ' + this.origin + ' 找原文' : '查找相关原文', action: '导入资料',
      dark: this.dark, onAction: () => this.ws.go('添加资料', '', 'goal')})
    if (!this.docs.length) {
      Hint({text: '先导入教材或大纲。导入只在本机完成，返回后可以选择用哪些段落。', dark: this.dark})
    } else {
      this.Scope()
      Field({title: '检索内容', hint: '输入问题、关键词或题干', value: this.query, lines: 3, max: 600,
        tag: 'vector-query', dark: this.dark, edit: (v: string) => { this.query = v; this.feedback(); }})
      if (this.ws.models.paused) {
        Hint({text: '模型请求已暂停，仍可在本机搜索。', dark: this.dark})
      }
      if (this.canUse() && this.count) {
        Action({label: '预览混合检索请求', tag: 'vector-search', dark: this.dark, disabled: !this.query.trim(),
          onTap: () => this.prepare(true)})
      }
      Action({label: '仅在本机搜索', tag: 'vector-local', kind: this.canUse() && this.count ? 'soft' : 'primary',
        disabled: !this.query.trim(), dark: this.dark, onTap: () => this.local()})
      ItemRow({title: '向量索引', subtitle: this.coverage(), value: this.count ? '管理' : '建立',
        dark: this.dark, tag: 'vector-manage', onTap: () => { this.feedback(); this.move('索引'); }})
      LineText({text: '仅查找本空间未归档的资料。向量查询只发送上方可编辑的文字，原文由本机匹配。无联网资料来源。', dark: this.dark})
    }
  }

  @Builder
  IndexOptions() {
    SectionTitle({title: '向量索引', action: '返回查找', dark: this.dark, onAction: () => this.move('查找')})
    this.Scope()
    LineText({text: this.coverage(), dark: this.dark, tone: 'accent'})
    if (!this.source && this.docs.length > 1) {
      LineText({text: '范围为 ' + this.docs.length + ' 份资料。只想给一本教材建索引时，请在上方选择具体版本。', dark: this.dark})
    }
    if (!roleProfiles(this.ws.models, VECTOR_ROLE).length) {
      Action({label: '添加向量连接', dark: this.dark, tag: 'vector-connect',
        onTap: () => this.ws.go('添加模型', VECTOR_ROLE)})
    } else if (this.canUse() && this.total > this.count) {
      DropChoice({title: '本次最多', tag: 'vector-calls', labels: this.options.map((n: number) => n + ' 批'),
        selected: this.calls, dark: this.dark, choose: (i: number) => { this.calls = i; }})
      Action({label: this.count ? '预览继续建立' : '预览建立索引', dark: this.dark, tag: 'vector-build',
        onTap: () => this.prepare(false)})
    } else if (!this.total && this.canUse() && this.allCount >= 0) {
      Hint({text: '没有可用文字。图片或扫描件请先识别、校订。', dark: this.dark})
    } else if (this.canUse() && this.allCount >= 0) {
      Action({label: '索引已完成，返回查找', dark: this.dark, onTap: () => this.move('查找')})
    }
    Action({label: '模型设置', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('模型设置')})
    LineText({text: '每段最多 600 字。长段落自动拆分。可在连接的高级设置中减少每批段数。只处理未完成的片段，切换模型后需手动重建。向量仅保存在本机，不写入空间备份。', dark: this.dark})
    if (this.allCount < 0 || (this.source ? this.count > 0 : this.allCount > 0)) {
      Action({label: this.source ? '清空这份资料的索引' : '清空本空间索引', tag: 'vector-clear', kind: 'text', dark: this.dark, onTap: () => this.clear()})
    }
  }

  @Builder
  Confirm(request: VectorPreview) {
    SectionTitle({title: request.query ? '确认查询内容' : '确认索引范围', action: '返回修改', dark: this.dark,
      onAction: () => { this.preview = undefined; this.ws.jump(); }})
    Hint({text: request.details, dark: this.dark, warning: request.model.endpoint.startsWith('http://')})
    if (request.query) {
      LineText({text: request.query, tone: 'ink', dark: this.dark, scaleVp: 16})
    } else {
      LineText({text: (request.source ? '选定的资料' : '当前空间全部资料') + ' · 本次 ' + request.plan.count +
        ' 段。下方可逐批检查将发给模型的正文，确认后按顺序发送。', dark: this.dark})
      if (request.plan.batches.length > 1) {
        DropChoice({title: '查看正文', dark: this.dark, selected: this.part,
          labels: request.plan.batches.map((b: VectorBatch, i: number) => '第 ' + (i + 1) + ' 批 · ' + b.pieces.length + ' 段'),
          choose: (i: number) => { this.part = i; }})
      }
    }
    Action({label: request.query ? '确认查询' : '确认发送 ' + request.plan.batches.length + ' 批', dark: this.dark,
      tag: 'vector-confirm', onTap: () => { this.execute(); }})
    if (!request.query) {
      ForEach(request.plan.batches[this.part].pieces, (piece: VectorPiece) => {
        Column({space: 8}) {
          LineText({text: cite(this.ws.space, piece.id) + (piece.offset ? ' · 从第 ' + (piece.offset + 1) + ' 字起' : ''),
            dark: this.dark, tone: 'accent'})
          LineText({text: piece.text, tone: 'ink', dark: this.dark, scaleVp: 16})
        }.padding(15).borderRadius(18).width('100%').backgroundColor(panel(this.dark))
      }, (piece: VectorPiece) => piece.id + '/' + piece.offset)
    }
  }

  @Builder
  Detail(hit: SemanticHit) {
    SectionTitle({title: '核对原文', action: '返回结果', dark: this.dark,
      onAction: () => { this.reading = undefined; this.ws.jump(); }})
    LineText({text: this.info(hit), tone: 'accent', dark: this.dark})
    LineText({text: (hit.offset ? '…' : '') + hit.chunk.text.slice(hit.offset, hit.offset + 1500) +
      (hit.chunk.text.length > hit.offset + 1500 ? '…' : ''), tone: 'ink', scaleVp: 17, dark: this.dark})
    if (this.origin) {
      Action({label: this.picked(hit) ? '取消选择' : this.otherPosition(hit) ? '改用本段的这个位置' :
        this.origin === 'AI 规划' ? '选中这段' : '将这段用于' + this.origin,
        dark: this.dark, tag: 'vector-choose', onTap: () => this.choose(hit)})
    }
    Action({label: '打开原件与上下文', kind: 'soft', dark: this.dark,
      onTap: () => this.ws.go('阅读资料', hit.chunk.source, hit.chunk.id, false, hit.offset)})
  }

  @Builder
  Results() {
    SectionTitle({title: this.results.length ? '相关段落 · ' + this.results.length : '没有匹配资料', action: '调整查询',
      dark: this.dark, onAction: () => { this.feedback(); this.move('查找'); }})
    if (!this.results.length) {
      LineText({text: '可以缩短关键词、切换资料，或先补齐索引。没有自动添加任何引用。', dark: this.dark})
    }
    if (this.origin === 'AI 规划' && (this.results.length || this.chosen.length)) {
      Action({label: this.chosen.length ? '带回规划 · ' + this.chosen.length + ' 段' :
        '选用推荐的 ' + recommendedPicks(this.results).length + ' 段', tag: 'vector-apply', dark: this.dark, onTap: () =>
        this.ws.returnSources(this.chosen.length ? this.chosen.slice() : recommendedPicks(this.results))})
      if (this.chosen.length) {
        SectionTitle({title: '可换关键词继续找 · 最多 6 段', action: '核对所选', dark: this.dark,
          onAction: () => { this.showingPicks = true; this.ws.jump(); }})
      } else {
        LineText({text: '推荐会跳过重复正文和仅换数字的同类例题。可逐段选择，带回后再预览确认。', dark: this.dark})
      }
    }
    ForEach(this.results.slice(this.at, this.at + 4), (hit: SemanticHit, index: number) => {
      ItemRow({title: brief(hit.chunk.text.slice(hit.offset), 88), subtitle: this.info(hit), dark: this.dark,
        value: this.picked(hit) ? '已选' : this.otherPosition(hit) ? '另一位置' : '查看', showIcon: false, tag: 'vector-result-' + index,
        onTap: () => { this.reading = hit; this.ws.jump(); }})
    }, (hit: SemanticHit) => hit.chunk.id + '/' + this.picked(hit) + '/' + this.otherPosition(hit))
    if (this.results.length > 4) {
      Row({space: 10}) {
        Action({label: '上一页', disabled: !this.at, dark: this.dark, kind: 'soft',
          onTap: () => { this.at -= 4; this.ws.jump(); }}).layoutWeight(1)
        Action({label: '下一页', disabled: this.at + 4 >= this.results.length, dark: this.dark, kind: 'soft',
          onTap: () => { this.at += 4; this.ws.jump(); }}).layoutWeight(1)
      }.width('100%')
    }
    if (this.results.length) {
      LineText({text: '相似度仅用于排序，请结合上下文判断是否适用。', dark: this.dark})
    }
  }

  @Builder
  Selection() {
    SectionTitle({title: '已选 ' + this.chosen.length + ' / 6 段', action: '继续查找', dark: this.dark,
      onAction: () => { this.showingPicks = false; this.ws.jump(); }})
    ForEach(this.chosen, (p: SourcePick) => {
      ItemRow({title: brief(chunkOf(this.ws.space, p.id)?.text.slice(p.offset) || '', 78),
        subtitle: cite(this.ws.space, p.id), value: '移除', dark: this.dark, showIcon: false,
        onTap: () => {
          this.chosen = this.chosen.filter((item: SourcePick) => item.id !== p.id);
          if (!this.chosen.length) this.showingPicks = false;
        }})
    }, (p: SourcePick) => p.id)
    LineText({text: '带回后会按此顺序更新规划依据。第一段为主要原文，预览确认后才发送。', dark: this.dark})
    Action({label: '带回规划', dark: this.dark, tag: 'vector-selection', onTap: () => this.ws.returnSources(this.chosen.slice())})
  }

  build() {
    Column({space: 14}) {
      if (this.message && !this.preview && !this.reading) {
        Hint({text: this.message, warning: this.failed, dark: this.dark})
      }
      if (this.showingPicks) {
        this.Selection()
      } else if (this.reading) {
        this.Detail(this.reading)
      } else if (this.preview) {
        this.Confirm(this.preview)
      } else if (this.page === '结果') {
        this.Results()
      } else if (this.page === '索引') {
        this.IndexOptions()
      } else {
        this.Search()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
