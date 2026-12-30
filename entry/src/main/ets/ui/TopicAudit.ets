import { DropChoice } from './DropChoice';
import { Workspace } from '../services/Workspace';
import { Metric, ItemRow, LineText, Choice, Hint, Action, SectionTitle, panel } from './Controls';
import { Topic, current, DIFFICULTY } from '../domain/Types';
import { Coverage } from '../domain/Bank';
import { listTerms, outlineTopics, similarNames } from '../domain/TopicMap';
import { Mastery } from '../domain/Practice';

interface OutlineAudit {
  label: string;
  topic: string;
  mapped: string;
  status: string;
}

@Component
export struct TopicAudit {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop rows: Coverage[] = [];
  @Prop evidence: Mastery[] = [];
  @State filterName: string = '大纲';
  @State shown: number = 0;
  private filters: string[] = ['大纲', '待补资料', '无题', '题量不足', '前置待验证'];
  @State entries: OutlineAudit[] = [];
  @State duplicates: string[] = [];
  @State list: Coverage[] = [];
  private pending = new Set<string>();

  aboutToAppear(): void {
    const version = current(this.ws.space);
    this.duplicates = similarNames(version.topics);
    this.pending = new Set<string>(this.evidence.filter((m: Mastery) =>
      !['稳定掌握', '初步掌握'].includes(m.label)).map((m: Mastery) => m.topic));
    this.entries = listTerms(version.goal.scope).map((item: string): OutlineAudit => {
      const topics = outlineTopics(version.topics, item);
      const ids = new Set<string>(topics.map((t: Topic) => t.id));
      const linked = this.rows.filter((row: Coverage) => ids.has(row.topic.id));
      const status = linked.length ? (linked.some((row: Coverage) => row.sources > 0) ? '有资料' : '待补资料') +
        ' · ' + (linked.some((row: Coverage) => row.ready > 0) ? '有练习' : '待出题') : '未覆盖';
      return {label: item, topic: topics.length === 1 ? topics[0].id : '',
        mapped: topics.map((t: Topic) => t.title).join('、'), status: status};
    });
    this.refresh();
  }

  private refresh(): void {
    this.shown = 0;
    this.list = this.rows.filter((r: Coverage) => {
      if (this.filterName === '待补资料') return !r.sources;
      if (this.filterName === '无题') return !r.ready;
      if (this.filterName === '题量不足') return r.gap > 0;
      if (this.filterName === '前置待验证') return r.topic.requires.some((id: string) => this.pending.has(id));
      return false;
    });
  }

  private why(r: Coverage): string {
    if (this.filterName === '前置待验证') return '有 ' +
      r.topic.requires.filter((id: string) => this.pending.has(id)).length + ' 个前置知识点尚未独立验证';
    if (this.filterName === '题量不足') {
      const gaps = DIFFICULTY.map((label: string, i: number) => {
        const gap = (r.topic.minima || []).reduce((sum: number, n: number, j: number) =>
          j % 3 === i ? sum + Math.max(0, n - r.cells[j]) : sum, 0);
        return gap ? label + '缺 ' + gap + ' 题' : '';
      }).filter((text: string) => !!text);
      return gaps.length ? gaps.join(' · ') : '还需 ' + r.gap + ' 道可用练习';
    }
    return r.ready + ' 题可练 · ' + r.pending + ' 题未启用 · ' + r.sources + ' 处引用';
  }

  private open(row: OutlineAudit): void {
    if (row.topic) this.ws.go('知识点详情', row.topic);
    else if (row.mapped) this.ws.go('调整目标', 'map');
    else if (row.label.length > 160) this.ws.go('调整目标', 'scope');
    else this.ws.go('调整目标', 'outline', row.label);
  }

  build() {
    Column({space: 12}) {
      Row() {
        Metric({label: '未对应大纲', value: this.entries.length ? String(this.entries.filter((e: OutlineAudit) =>
          !e.mapped).length) : '—', dark: this.dark}).layoutWeight(1)
        Metric({label: '无资料', value: String(this.rows.filter((r: Coverage) => !r.sources).length),
          dark: this.dark}).layoutWeight(1)
        Metric({label: '无题', value: String(this.rows.filter((r: Coverage) => !r.ready).length),
          dark: this.dark}).layoutWeight(1)
      }.width('100%').padding(13).backgroundColor(panel(this.dark)).borderRadius(18)
      if (this.duplicates.length) {
        Hint({text: '以下名称很相似，建议核对是否为同一概念。\n' + this.duplicates.join('\n'),
          warning: true, dark: this.dark})
      }
      DropChoice({title: '检查项', labels: this.filters, selected: this.filters.indexOf(this.filterName), dark: this.dark,
        choose: (i: number) => { this.filterName = this.filters[i]; this.refresh(); }})
      if (this.filterName === '大纲') {
        SectionTitle({title: '范围与知识点', action: '调整范围', dark: this.dark, onAction: () => this.ws.go('调整目标', 'scope')})
        LineText({text: this.entries.length ? '同名或手动关联的条目视为已对应。点开未覆盖项，可先添加到草稿。' :
          '在目标的学习范围中填写大纲，每行一项，也可以用顿号分隔。', dark: this.dark})
        ForEach(this.entries.slice(this.shown, this.shown + 3), (e: OutlineAudit) => {
          ItemRow({title: e.label, subtitle: e.mapped || (e.label.length <= 160 ? '添加对应知识点' : '请拆分成更短的条目'),
            showIcon: false, dark: this.dark, value: e.status, onTap: () => this.open(e)})
        }, (e: OutlineAudit) => e.label)
      } else {
        if (!this.list.length) {
          LineText({text: '当前筛选没有待处理的知识点。', dark: this.dark})
        }
        ForEach(this.list.slice(this.shown, this.shown + 3), (r: Coverage) => {
          ItemRow({title: r.topic.title, subtitle: this.why(r), showIcon: false, dark: this.dark,
            onTap: () => this.ws.go('知识点详情', r.topic.id)})
        }, (r: Coverage) => this.filterName + r.topic.id)
      }
      if ((this.filterName === '大纲' ? this.entries.length : this.list.length) > 3) {
        Row({space: 8}) {
          Action({label: '上一页', kind: 'soft', dark: this.dark, disabled: !this.shown,
            onTap: () => { this.shown -= 3; this.ws.jump(); }}).layoutWeight(1)
          Action({label: '下一页', kind: 'soft', dark: this.dark,
            disabled: this.shown + 3 >= (this.filterName === '大纲' ? this.entries.length : this.list.length),
            onTap: () => { this.shown += 3; this.ws.jump(); }}).layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
