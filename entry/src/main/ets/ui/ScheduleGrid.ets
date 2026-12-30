import { Workspace } from '../services/Workspace';
import { Space, Task } from '../domain/Types';
import { calendarCells, reschedule, MonthCell } from '../domain/Schedule';
import { plusDays, shortDay } from '../domain/Common';
import { Action, Hint, LineText, accent, panel, ink, pale, dim, layer, pressEffect } from './Controls';

@Component
export struct ScheduleGrid {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop tasks: Task[] = [];
  @Prop completed: string[] = [];
  @Prop monthDate: string;
  @State private target: string = '';
  @State private hoverDate: string = '';
  @State private picking: string = '';
  @State private month: string = '';
  @State private cells: MonthCell[] = [];
  private draggedId: string = '';
  private labels: string[] = ['一', '二', '三', '四', '五', '六', '日'];
  open: (task: Task) => void = () => {};
  changed: (date: string) => void = () => {};
  viewed: (date: string) => void = () => {};

  aboutToAppear(): void { this.show(this.monthDate); }

  private show(day: string): void {
    if (this.target && this.target !== day) this.viewed(day);
    this.target = day;
    if (this.month === day.slice(0, 7)) return;
    this.month = day.slice(0, 7);
    this.cells = calendarCells(this.ws.space, day);
  }

  private select(day: string): void {
    if (this.picking) this.preview(this.picking, day);
    else this.show(day);
  }

  private preview(id: string, day: string): void {
    try {
      const plan = reschedule(this.ws.space, id, day);
      const prior = this.ws.space.planId;
      this.getUIContext().showAlertDialog({title: '确认移动任务？', message: plan.reason + '\n其他任务保持原位，可在历史版本中撤销。',
        primaryButton: {value: '取消', action: () => {}},
        secondaryButton: {value: '确认改期', action: () => {
          if (this.ws.space.planId !== prior) { this.ws.toast('计划已变化，请重新选择。'); return; }
          if (this.ws.commit((s: Space) => {
            const next = reschedule(s, id, day);
            s.planId = next.id;
            s.plans.push(next);
          }, '已调整任务日期')) {
            this.picking = '';
            this.month = '';
            this.show(day);
            this.changed(day);
          }
        }}});
    } catch (e) { this.ws.fail(e as Error); }
  }

  private balance(c: MonthCell): string {
    if (c.left) return c.left + '分';
    if (c.done) return '完成';
    return c.budget ? '' : '休';
  }

  @Builder
  Cell(c: MonthCell) {
    Column({space: 2}) {
      Text(c.label).fontSize(15).maxFontScale(1.25)
        .fontColor(this.target === c.date ? accent(this.dark) : ink(this.dark))
        .fontWeight(c.date === this.ws.today || this.target === c.date ? FontWeight.Bold : FontWeight.Regular)
      Text(this.balance(c)).fontSize(11).maxFontScale(1.15).maxLines(1)
        .fontColor(c.count ? accent(this.dark) : dim(this.dark))
    }.justifyContent(FlexAlign.Center).height(52).layoutWeight(1).borderRadius(12)
      .backgroundColor(this.hoverDate === c.date || this.target === c.date ? pale(this.dark) :
        c.left ? layer(this.dark) : Color.Transparent)
      .border({width: this.hoverDate === c.date || this.target === c.date ? 1 : 0, color: accent(this.dark), radius: 12})
      .opacity(c.date.startsWith(this.month) ? 1 : 0.46).clickEffect(pressEffect(this.ws.prefs.motion))
      .accessibilityGroup(true).accessibilityText(shortDay(c.date) + '，剩余 ' + c.left + ' 分钟')
      .id('day-' + c.date).onClick(() => this.select(c.date))
      .onDragEnter(() => { if (this.draggedId) this.hoverDate = c.date; })
      .onDragLeave(() => { if (this.hoverDate === c.date) this.hoverDate = ''; })
      .onDrop(() => {
        if (this.draggedId) this.preview(this.draggedId, c.date);
        this.hoverDate = '';
        this.draggedId = '';
      })
  }

  @Builder
  Scheduled(t: Task) {
    Row({space: 8}) {
      Column({space: 6}) {
        Text(t.kind + ' · ' + t.title).fontSize(16).fontColor(ink(this.dark)).fontWeight(FontWeight.Medium)
        Text(t.minutes + ' 分钟' + (t.count ? ' · ' + t.count + ' 题' : '') +
          (t.locked ? ' · 固定' : '')).fontSize(14).fontColor(dim(this.dark))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start).onClick(() => this.open(t))
      if (this.completed.includes(t.id)) {
        Text(t.kind === '练习' ? '已完成 · 复盘' : '已完成').fontColor(accent(this.dark)).fontSize(14)
          .padding(7).clickEffect(pressEffect(this.ws.prefs.motion)).onClick(() => this.open(t))
      } else if (!t.locked && this.ws.space.state === '学习中') {
        Button('改期', {type: ButtonType.Normal}).height(44).borderRadius(12)
          .backgroundColor(pale(this.dark)).fontColor(accent(this.dark)).fontSize(14)
          .onClick(() => { this.picking = t.id; })
          .onDragStart((): DragItemInfo => { this.draggedId = t.id; const drag: DragItemInfo = {extraInfo: 'schedule'}; return drag; })
          .onDragEnd(() => { this.draggedId = ''; this.hoverDate = ''; })
      }
    }.padding(14).width('100%').borderRadius(16).backgroundColor(panel(this.dark))
  }

  build() {
    Column({space: 10}) {
      Row({space: 6}) {
        Action({label: '上月', compact: true, kind: 'neutral', dark: this.dark,
          onTap: () => this.show(plusDays(this.month + '-01', -1))})
        Text(this.month).textAlign(TextAlign.Center).layoutWeight(1).fontSize(17).fontColor(ink(this.dark))
          .fontWeight(FontWeight.Bold).onClick(() => this.show(this.ws.today)).accessibilityText('回到今天')
        Action({label: '下月', compact: true, kind: 'neutral', dark: this.dark,
          onTap: () => this.show(plusDays(this.month + '-01', 32).slice(0, 8) + '01')})
      }.width('100%')
      Column({space: 4}) {
        Row({space: 3}) {
          ForEach(this.labels, (l: string) => {
            Text(l).layoutWeight(1).fontSize(13).textAlign(TextAlign.Center).fontColor(dim(this.dark)).height(28)
          }, (l: string) => l)
        }.width('100%')
        ForEach(this.cells.filter((c: MonthCell, i: number) => i % 7 === 0), (m: MonthCell, i: number) => {
          Row({space: 3}) {
            ForEach(this.cells.slice(i * 7, i * 7 + 7), (c: MonthCell) => {
              this.Cell(c)
            }, (c: MonthCell) => c.date + '-' + c.left + '-' + c.done)
          }.width('100%')
        }, (m: MonthCell) => this.month + m.date + this.ws.space.planId)
      }.padding(8).width('100%').backgroundColor(panel(this.dark)).borderRadius(20)
      if (this.picking) {
        Row({space: 10}) {
          LineText({text: '点选要移到的日期，可跨月。', dark: this.dark, tone: 'accent'}).layoutWeight(1)
          Action({label: '取消改期', compact: true, kind: 'soft', dark: this.dark, onTap: () => { this.picking = ''; }})
        }.width('100%')
      } else {
        LineText({text: '数字为剩余任务分钟数。可点「改期」再选日期，也可长按拖到日期。', scaleVp: 13, dark: this.dark})
      }
      LineText({text: shortDay(this.target) + (this.target === this.ws.today ? ' · 今天' : ''), dark: this.dark, tone: 'accent'})
      if (!this.tasks.some((t: Task) => t.date === this.target)) { Hint({text: '当天暂无日程。', dark: this.dark}) }
      ForEach(this.tasks.filter((t: Task) => t.date === this.target), (t: Task) => {
        this.Scheduled(t)
      }, (t: Task) => t.id + t.date)
    }.width('100%')
  }
}
