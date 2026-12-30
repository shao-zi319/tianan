import { Goal, DayOverride } from '../domain/Types';
import { WEEK, copy, dateKey, plusDays, validDay, shortDay, messageOf } from '../domain/Common';
import { dayOverride, validateGoal } from '../domain/Planner';
import { weekMinutes } from '../domain/GoalGuide';
import { Action, Choice, Field, ItemRow, LineText, SectionTitle, canvas, dim, ink, panel } from './Controls';

const TIMES: string[] = ['轻松', '稳步', '专注', '自定'];
const WEEKDAY: number[] = [20, 45, 60];
const WEEKEND: number[] = [30, 60, 90];
const DEADLINES: string[] = ['不限期', '7 天', '30 天', '90 天', '选日期'];
const DURATIONS: number[] = [0, 7, 30, 90];

@Component
export struct GoalRhythm {
  @Link goal: Goal;
  @Link day: string;
  @Link special: number;
  @Link mode: string;
  @State private leaveOffset: number = 0;
  @Prop motion: boolean = true;
  @Prop dark: boolean = false;
  @State editing: boolean = false;
  notice: (text: string) => void = () => {};

  private preset(): string {
    const index = WEEKDAY.findIndex((minutes: number, i: number) =>
      minutes === this.goal.weekdays && WEEKEND[i] === this.goal.weekends);
    return index < 0 || this.editing ? TIMES[3] : TIMES[index];
  }

  private deadline(): string {
    if (!this.goal.deadline) return DEADLINES[0];
    const index = DURATIONS.findIndex((days: number) =>
      days > 0 && plusDays(dateKey(), days - 1) === this.goal.deadline);
    return index < 0 ? DEADLINES[4] : DEADLINES[index];
  }

  private pick(leave: boolean): void {
    const d = leave ? this.day : this.goal.deadline;
    const value = validDay(d) && d >= dateKey() ? d : plusDays(dateKey(), leave ? 0 : 29);
    this.getUIContext().showDatePickerDialog({
      selected: new Date(Number(value.slice(0, 4)), Number(value.slice(5, 7)) - 1, Number(value.slice(8, 10))),
      start: new Date(), end: new Date(2199, 11, 31),
      onDateAccept: (ans: Date) => {
        if (leave) this.day = dateKey(ans.getTime());
        else this.goal.deadline = dateKey(ans.getTime());
      }
    });
  }

  private temporary(): void {
    try {
      const next = copy(this.goal);
      dayOverride(next, this.day, this.special);
      validateGoal(next);
      this.goal = next;
      this.notice('已调整 ' + shortDay(this.day) + '，确认计划后生效。');
    } catch (e) { this.notice(messageOf(e as Error)); }
  }

  private toggleDay(i: number): void {
    this.goal.days = this.goal.days.includes(i) ?
      this.goal.days.filter((n: number) => n !== i) : this.goal.days.concat([i]);
  }

  @Builder
  Calendar() {
    Choice({options: DEADLINES, selected: this.deadline(), dark: this.dark, select: (label: string) => {
      const i = DEADLINES.indexOf(label);
      if (i === 4) { this.pick(false); return; }
      this.goal.deadline = i === 0 ? '' : plusDays(dateKey(), DURATIONS[i] - 1);
    }})
    if (this.goal.deadline) {
      ItemRow({title: this.goal.deadline, tag: 'goal-date', value: '修改日期', dark: this.dark,
        subtitle: this.goal.deadline < dateKey() ? '日期已过，请调整' : '当天也可以学习',
        icon: $r('app.media.ic_clock'), onTap: () => this.pick(false)})
    } else {
      LineText({text: '暂不设截止日，先安排未来 90 天。', dark: this.dark})
    }
  }

  @Builder
  Routine() {
    SectionTitle({title: '每次留多少时间？', dark: this.dark})
    Choice({options: TIMES, selected: this.preset(), dark: this.dark, select: (v: string) => {
      const i = TIMES.indexOf(v);
      this.editing = i === 3;
      if (this.editing) return;
      this.goal.weekdays = WEEKDAY[i];
      this.goal.weekends = WEEKEND[i];
    }})
    if (this.preset() === TIMES[3]) {
      Row({space: 12}) {
        Field({title: '工作日（分钟）', value: String(this.goal.weekdays), numeric: true, max: 3,
          dark: this.dark, edit: (x: string) => { this.goal.weekdays = Number(x); }}).layoutWeight(1)
        Field({title: '周末（分钟）', value: String(this.goal.weekends), numeric: true, max: 3,
          dark: this.dark, edit: (x: string) => { this.goal.weekends = Number(x); }}).layoutWeight(1)
      }.width('100%')
    } else {
      LineText({text: '工作日 ' + this.goal.weekdays + ' 分钟，周末 ' + this.goal.weekends + ' 分钟。', dark: this.dark})
    }
  }

  @Builder
  Days() {
    SectionTitle({title: '哪几天方便学？', dark: this.dark,
      action: this.goal.days.length === 7 ? '只学工作日' : '每天都学',
      onAction: () => { this.goal.days = this.goal.days.length === 7 ? [0, 1, 2, 3, 4] : [0, 1, 2, 3, 4, 5, 6]; }})
    Row({space: 5}) {
      ForEach(WEEK, (w: string, i: number) => {
        Text(w).layoutWeight(1).height(44).textAlign(TextAlign.Center).fontWeight(FontWeight.Medium).fontSize(15)
          .fontColor(this.goal.days.includes(i) ? canvas(this.dark) : dim(this.dark))
          .backgroundColor(this.goal.days.includes(i) ? ink(this.dark) : panel(this.dark)).borderRadius(13)
          .animation({duration: this.motion ? 145 : 0, curve: Curve.EaseOut})
          .accessibilityText('星期' + w + (this.goal.days.includes(i) ? '学习' : '休息')).id('goal-day-' + i)
          .onClick(() => this.toggleDay(i))
      })
    }.width('100%')
    LineText({text: '预留 ' + this.goal.reserve + '% 机动时间后，平常每周可以学 ' +
      Math.max(0, weekMinutes(this.goal)) + ' 分钟。', tone: 'accent', dark: this.dark})
  }

  @Builder
  Leave() {
    SectionTitle({title: '临时改期或请假', dark: this.dark})
    ItemRow({title: shortDay(this.day), subtitle: this.day, value: '换一天',
      icon: $r('app.media.ic_clock'), dark: this.dark, onTap: () => this.pick(true)})
    Row({space: 12}) {
      Field({value: String(this.special), hint: '可用分钟', dark: this.dark, numeric: true, max: 3,
        edit: (x: string) => { this.special = Number(x); }}).layoutWeight(2)
      Action({label: this.special ? '改为 ' + this.special + ' 分钟' : '当天休息', dark: this.dark, kind: 'soft',
        onTap: () => this.temporary()}).layoutWeight(3)
    }.width('100%')
    if (this.goal.overrides.length > 2) {
      SectionTitle({title: '另有安排 · ' + this.goal.overrides.length + ' 天', dark: this.dark,
        action: this.leaveOffset + 2 < this.goal.overrides.length ? '下一页' : '回到开头',
        onAction: () => { this.leaveOffset = this.leaveOffset + 2 < this.goal.overrides.length ? this.leaveOffset + 2 : 0; }})
    }
    ForEach(this.goal.overrides.slice(this.leaveOffset, this.leaveOffset + 2), (o: DayOverride) => {
      ItemRow({title: o.date + ' · ' + (o.minutes ? o.minutes + ' 分钟' : '休息'), value: '撤销', arrow: false,
        showIcon: false, dark: this.dark, onTap: () => { dayOverride(this.goal, o.date, -1); this.leaveOffset = 0; }})
    }, (o: DayOverride) => o.date + '-' + o.minutes)
    Row({space: 12}) {
      Field({title: '机动时间（%）', value: String(this.goal.reserve), numeric: true, max: 2, dark: this.dark,
        edit: (x: string) => { this.goal.reserve = Number(x); }}).layoutWeight(1)
      Field({title: '最短时段（分钟）', value: String(this.goal.minTask), numeric: true, max: 2, dark: this.dark,
        edit: (x: string) => { this.goal.minTask = Number(x); }}).layoutWeight(1)
    }.width('100%')
  }

  build() {
    Column({space: 13}) {
      if (!this.mode) {
        ItemRow({title: '目标日期', value: this.goal.deadline || '不限期', dark: this.dark, tag: 'goal-deadline',
          subtitle: this.goal.deadline ? this.goal.deadline < dateKey() ? '日期已过，请调整' : '含截止日当天' : '先安排未来 90 天',
          icon: $r('app.media.ic_clock'), onTap: () => { this.mode = '日期'; }})
        ItemRow({title: '每天学多久？', value: this.preset(), dark: this.dark, tag: 'goal-minutes',
          subtitle: '工作日 ' + this.goal.weekdays + ' 分钟，周末 ' + this.goal.weekends + ' 分钟',
          icon: $r('app.media.ic_book'), onTap: () => { this.mode = '时长'; }})
        ItemRow({title: '每周学习日', value: this.goal.days.length + ' 天', dark: this.dark, tag: 'goal-week',
          subtitle: this.goal.days.length === 7 ? '每天都学' : WEEK.filter((w: string, i: number) =>
            this.goal.days.includes(i)).join('、') || '请选择学习日', onTap: () => { this.mode = '学习日'; }})
        ItemRow({title: '临时请假与微调', value: this.goal.overrides.length ? this.goal.overrides.length + ' 天' : '',
          subtitle: '预留 ' + this.goal.reserve + '% 机动时间，每段至少 ' + this.goal.minTask + ' 分钟',
          icon: $r('app.media.ic_settings'), dark: this.dark, onTap: () => { this.mode = '微调'; }})
        LineText({text: '按这个节奏，平常每周可以学 ' + weekMinutes(this.goal) + ' 分钟。', tone: 'accent', dark: this.dark})
      } else {
        if (this.mode === '日期') { this.Calendar() }
        else if (this.mode === '时长') { this.Routine() }
        else if (this.mode === '学习日') { this.Days() }
        else { this.Leave() }
        Action({label: '选好了', tag: 'goal-timing-done', dark: this.dark, onTap: () => { this.mode = ''; }})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
