import { DropChoice } from './DropChoice';
import { Recap, MistakeGroup, DayOutlook, DELAY_REASONS, Shift, recap, recordDelay, shiftPreview, applyShift } from '../domain/DailyCycle';
import { Workspace } from '../services/Workspace';
import { Space } from '../domain/Types';
import { dateKey, shortDay, proportion, messageOf } from '../domain/Common';
import { Action, ItemRow, LineText, Hint, SectionTitle, Choice, Metric, panel, accent, ink } from './Controls';

@Component
export struct DailyReview {
  @ObjectLink @Watch('sync') ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private day: Recap | undefined = undefined;
  @State private tab: string = '今天';
  @State private reason: string = '';
  @State private proposal: Shift | undefined = undefined;
  @State private error: string = '';
  @State private limit: number = 6;
  @State private causePage: number = 0;
  private source: Space | undefined = undefined;

  aboutToAppear(): void {
    const saved = this.ws.router.detail;
    if (['今天', '未来七天', '未完成'].includes(saved)) this.tab = saved;
    this.sync();
    this.ws.backHandler = () => {
      if (!this.proposal) return false;
      this.proposal = undefined;
      return true;
    };
  }

  private sync(): void {
    if (this.ws.router.page !== '每日回顾' || (this.source === this.ws.space && this.day?.day === this.ws.today)) return;
    this.source = this.ws.space;
    this.day = recap(this.ws.space, this.ws.today);
    this.reason = this.day.reason;
    this.resetPreview();
  }

  private resetPreview(): void {
    this.error = '';
    this.proposal = undefined;
    this.limit = 6;
    this.causePage = 0;
  }

  private selectPage(tab: string): void {
    this.tab = tab;
    this.ws.remember(tab);
    this.resetPreview();
    this.ws.jump();
  }

  private preview(): void {
    this.resetPreview();
    try { this.proposal = shiftPreview(this.ws.space, dateKey(), this.reason); }
    catch (e) { this.error = messageOf(e as Error); }
  }

  private apply(p: Shift): void {
    if (this.ws.commit((s: Space) => applyShift(s, p), '已顺延 ' + p.moved.length + ' 项，原计划可在历史版本中恢复')) {
      this.selectPage('未来七天');
    }
  }

  private record(): void {
    if (this.ws.commit((s: Space) => recordDelay(s, dateKey(), this.reason), '已记录原因，保持原日程')) this.selectPage('今天');
  }

  private describe(row: DayOutlook): string {
    const slot = row.slot;
    const descriptions: string[] = [];
    if (slot.questions) descriptions.push('复习 ' + slot.questions + ' 题');
    if (slot.cards) descriptions.push(slot.cards + ' 张卡片');
    if (row.tasks.length) descriptions.push(row.tasks[0].title + (row.tasks.length > 1 ? ' 等 ' + row.tasks.length + ' 项' : ''));
    return descriptions.join(' · ') || (slot.capacity ? '没有固定任务' : '休息日');
  }

  @Builder
  Day(row: DayOutlook) {
    Column({space: 6}) {
      Row({space: 10}) {
        Text(shortDay(row.slot.date)).fontSize(16).fontWeight(FontWeight.Medium).fontColor(ink(this.dark)).layoutWeight(1)
        Text(row.minutes + ' / ' + row.slot.capacity + ' 分钟').fontSize(14).fontColor(accent(this.dark))
      }.width('100%')
      LineText({text: this.describe(row), dark: this.dark})
      if (row.overflow) {
        LineText({text: '超出可用时间 ' + row.overflow + ' 分钟，可调整计划。', tone: 'warn', dark: this.dark})
      }
      if (row.slot.waitingQuestions || row.slot.waitingCards) {
        LineText({text: '留到下次复习 · ' + row.slot.waitingQuestions + ' 题 · ' + row.slot.waitingCards + ' 张卡片', dark: this.dark})
      }
    }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(17).alignItems(HorizontalAlign.Start)
  }

  @Builder
  Future(d: Recap) {
    SectionTitle({title: '明天', action: '打开周历', dark: this.dark,
      onAction: () => this.ws.go('学习计划', '', 'schedule/周历/' + d.outlook[1].slot.date + '/0')})
    this.Day(d.outlook[1])
    LineText({text: '已按当前到期日预留复习时间。假定每天按时复习，新的作答会改变后续安排。今天没做完的计划任务可在「未完成」中顺延。', dark: this.dark})
    SectionTitle({title: '接下来六天', action: '调整计划', dark: this.dark, onAction: () => this.ws.go('调整目标', 'replan')})
    ForEach(d.outlook.slice(2), (row: DayOutlook) => { this.Day(row) }, (row: DayOutlook) => row.slot.date)
  }

  @Builder
  Confirm(p: Shift) {
    SectionTitle({title: '将顺延 ' + p.moved.length + ' 项', action: '返回修改', dark: this.dark,
      onAction: () => { this.proposal = undefined; }})
    LineText({text: p.reason + ' · 保留已完成记录、练习进度与锁定日期。请核对受影响的后续任务。', dark: this.dark})
    Column({space: 12}) {
      ForEach(p.labels.slice(0, this.limit), (label: string) => {
        LineText({text: label, dark: this.dark, tone: 'ink'})
      }, (label: string, i: number) => String(i) + label)
    }.width('100%').padding(16).borderRadius(18).backgroundColor(panel(this.dark))
    if (this.limit < p.moved.length) {
      Action({label: '更多变动', dark: this.dark, kind: 'text', onTap: () => { this.limit += 12; }})
    }
    Action({label: '确认顺延', tag: 'accept-shift', dark: this.dark, onTap: () => this.apply(p)})
  }

  @Builder
  Pending(d: Recap) {
    if (this.proposal) {
      this.Confirm(this.proposal)
    } else if (d.pending === 0) {
      Hint({text: '今天没有待顺延的学习与练习。剩余到期题和卡片会自动进入后续复习。', dark: this.dark})
      Action({label: '查看明日安排', dark: this.dark, onTap: () => this.selectPage('未来七天')})
    } else {
      SectionTitle({title: '还有 ' + d.pending + ' 项 · ' + d.pendingMinutes + ' 分钟', dark: this.dark})
      LineText({text: '选一个主要原因。顺延会从明天起找有空余时间的学习日，保留未交卷的进度。', dark: this.dark})
      if (!this.reason) {
        DropChoice({title: '主要原因', labels: DELAY_REASONS, selected: DELAY_REASONS.indexOf(this.reason),
          dark: this.dark, choose: (i: number) => { this.reason = DELAY_REASONS[i]; }})
      } else {
        ItemRow({title: this.reason, value: '更换原因', icon: $r('app.media.ic_clock'), dark: this.dark,
          onTap: () => { this.reason = ''; this.resetPreview(); }})
        if (this.error) {
          Hint({text: this.error, dark: this.dark, warning: true})
          Action({label: '调整时间与范围', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('调整目标', 'replan')})
        }
        Action({label: '预览顺延安排', tag: 'preview-shift', dark: this.dark, onTap: () => this.preview()})
        Action({label: '只记录原因', kind: 'text', dark: this.dark, onTap: () => this.record()})
      }
    }
  }

  @Builder
  Today(d: Recap) {
    SectionTitle({title: shortDay(d.day), action: '调整今天', dark: this.dark,
      onAction: () => this.ws.go('调整目标', 'today')})
    Column({space: 12}) {
      Row() {
        Metric({label: '已用分钟', value: String(d.spent), dark: this.dark}).layoutWeight(1)
        Metric({label: '完成任务', value: String(d.completed), dark: this.dark}).layoutWeight(1)
        Metric({label: '独立正确率', value: proportion(d.correct, d.independent), colorful: true, dark: this.dark}).layoutWeight(1)
      }.width('100%')
      LineText({text: '已交卷 · 独立正确 ' + d.correct + '/' + d.independent + ' · 使用辅助 ' + d.assisted + ' · 自评或待评 ' + d.self, dark: this.dark})
      LineText({text: '到期题已练 ' + d.reviewed + ' 道 · 记住 ' + d.remembered + ' 张卡片 · 明天再看 ' + d.again + ' 张', dark: this.dark})
      if (d.reason) { LineText({text: '已记录延误原因 · ' + d.reason, dark: this.dark}) }
    }.padding(17).width('100%').backgroundColor(panel(this.dark)).borderRadius(18)
    if (d.outlook[0].slot.questions) {
      ItemRow({title: '复习到期题', value: d.outlook[0].slot.questions + ' 题', dark: this.dark,
        icon: $r('app.media.ic_clock'), onTap: () => this.ws.compose('到期', '', '', d.outlook[0].slot.questions)})
    }
    if (d.outlook[0].slot.cards) {
      ItemRow({title: '复习记忆卡片', value: d.outlook[0].slot.cards + ' 张', dark: this.dark,
        icon: $r('app.media.ic_book'), onTap: () => this.ws.go('复习卡片', 'today', String(d.outlook[0].slot.cards))})
    }
    SectionTitle({title: '错题回顾', action: '复习队列', dark: this.dark, onAction: () => this.ws.go('复习队列')})
    LineText({text: '今天独立订正 ' + d.corrected + ' 题 · 今日错题中仍需巩固 ' + d.active + ' 题', dark: this.dark})
    ForEach(d.causes.slice(this.causePage, this.causePage + 2), (group: MistakeGroup) => {
      ItemRow({title: group.reason, subtitle: group.rows.length + ' 题 · 按当前版本重练，最多 10 题',
        value: '重练', kind: 'warn', dark: this.dark, icon: $r('app.media.ic_mistake'),
        onTap: () => this.ws.start(group.rows.slice(0, 10), '错题重练 · ' + group.reason, '刷题')})
    }, (group: MistakeGroup) => group.reason)
    if (d.causes.length > 2) {
      Action({label: this.causePage + 2 < d.causes.length ? '下一组错因' : '回到第一组', kind: 'text', dark: this.dark,
        onTap: () => { this.causePage = this.causePage + 2 < d.causes.length ? this.causePage + 2 : 0; }})
    }
  }

  build() {
    Column({space: 13}) {
      if (this.day && this.ws.space.state === '学习中') {
        Choice({options: ['今天', '未来七天', '未完成'], selected: this.tab, dark: this.dark, select: (value: string) => this.selectPage(value)})
        ForEach([this.tab + this.day.day], (key: string) => {
          Column({space: 13}) {
            if (this.day) {
              if (this.tab === '今天') { this.Today(this.day) }
              else if (this.tab === '未来七天') { this.Future(this.day) }
              else { this.Pending(this.day) }
            }
          }.width('100%').transition(this.ws.prefs.motion ? TransitionEffect.opacity(0)
            .combine(TransitionEffect.translate({y: 8})).animation({duration: 185, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
        }, (key: string) => key)
      } else {
        Hint({text: '恢复计划后可以查看每日回顾。', dark: this.dark})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
