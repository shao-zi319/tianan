import { CheckIn, Plan, Session, Space, ROUTINES, activePlan, topicTitle } from '../domain/Types';
import { RecapPreview, previewRoutine, applyRoutine, recapState } from '../domain/RecapSchedule';
import { daily, isCheckInSession } from '../domain/Planner';
import { reflection, summaryNote } from '../domain/StudyFlow';
import { selection } from '../domain/Practice';
import { shortDay } from '../domain/Common';
import { Workspace } from '../services/Workspace';
import { Action, LineText, SectionTitle, Hint, panel, ink, accent } from './Controls';
import { DropChoice } from './DropChoice';

@Component
export struct RecapSchedule {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private proposed: RecapPreview | undefined = undefined;
  @State private selected: number = 0;
  @State private startAt: number = 0;
  @State private upcoming: CheckIn[] = [];
  @State private explanation: string = '';
  @State private canWrite: boolean = false;
  @State private testLabel: string = '';
  @State private unfinished: string = '';
  private limit: number = 4;

  aboutToAppear(): void {
    this.reload();
    this.ws.backHandler = () => {
      if (!this.proposed) return false;
      this.reload();
      return true;
    };
  }

  private reload(): void {
    this.proposed = undefined;
    const plan = activePlan(this.ws.space);
    this.selected = ROUTINES.indexOf(plan?.routine || ROUTINES[0]);
    this.list(plan);
    this.ws.jump();
  }

  private list(plan?: Plan): void {
    this.startAt = 0;
    const day = this.ws.today;
    this.upcoming = (plan?.checkins || []).filter((r: CheckIn) => r.date >= day);
    this.explanation = '';
    this.canWrite = false;
    this.testLabel = '';
    this.unfinished = '';
    if (!this.upcoming.length || this.upcoming[0].date !== day || this.proposed) return;
    const a = daily(this.ws.space, day);
    const f = reflection(this.ws.space, a, day);
    this.canWrite = !!f.minutes;
    this.testLabel = f.test;
    const event = this.upcoming.find((r: CheckIn) => !r.topic && r.date === day);
    if (event && !a.paused) {
      this.unfinished = this.ws.space.sessions.find((r: Session) => !r.finished && isCheckInSession(r, event.kind))?.id || '';
    }
    if (!this.canWrite && !this.testLabel && !this.unfinished && this.upcoming.some((r: CheckIn) => r.date === day && recapState(this.ws.space, r, day) !== '已完成')) {
      this.explanation = a.paused ? '恢复学习后再检查今天的日程。' : a.tasks.length ?
        '先完成今天的学习，再按剩余时间复习。' : '本次暂不可用。请检查是否有已学内容、足够的已核验题、未交的测验和剩余时间。';
    }
  }

  private change(i: number): void {
    try {
      this.proposed = previewRoutine(this.ws.space, ROUTINES[i], this.ws.today);
      this.selected = i;
      this.list(this.proposed.plan);
      this.ws.jump();
    } catch (err) { this.ws.fail(err as Error); }
  }

  private save(proposal: RecapPreview): void {
    if (this.ws.commit((s: Space) => applyRoutine(s, proposal), '复习日程已更新，原计划保留在历史版本。')) this.reload();
  }

  private runToday(writing: boolean): void {
    const day = this.ws.today;
    const f = reflection(this.ws.space, daily(this.ws.space, day), day);
    if (writing && f.minutes) {
      this.ws.pendingNote = summaryNote(this.ws.space, f.topic, day);
      this.ws.go('编辑笔记', '', 'summary/' + day);
    } else if (!writing && f.test) {
      const criteria = selection(f.test, f.count);
      criteria.selected = f.keys.slice();
      this.ws.criteria = criteria;
      this.ws.go('组卷', '', String(f.limit));
    } else this.reload();
  }

  build() {
    Column({space: 14}) {
      SectionTitle({title: this.proposed ? '预览新安排' : '复习怎么安排？', action: '历史版本',
        dark: this.dark, onAction: () => this.ws.go('计划版本')})
      DropChoice({title: '复习安排', tag: 'routine-select', labels: ROUTINES, selected: this.selected,
        dark: this.dark, choose: (i: number) => this.change(i)})
      LineText({text: this.selected === 0 ? '根据当天进度推荐小结和测验，临近考试时可做限时模拟。' :
        '有余量的学习日留 5 分钟写小结。每周最后一个时间充裕的学习日安排' +
        (this.selected === 1 ? '阶段测验，最多 5 题。' : '限时模拟，最多 15 题。'), dark: this.dark, tone: 'ink'})
      LineText({text: '优先保留到期复习和正式任务。小结与测验均为选做，出卷时只用已学范围内的可练题。', dark: this.dark})
      if (this.selected > 0) {
        SectionTitle({title: '从今天起 · ' + this.upcoming.length + ' 项', dark: this.dark,
          action: this.proposed ? '' : '重新计算', onAction: () => this.change(this.selected)})
        if (!this.upcoming.length) {
          Hint({text: '当前期限内暂无可用时段。可增加学习时间，或选择灵活推荐。', dark: this.dark})
        }
        ForEach(this.upcoming.slice(this.startAt, this.startAt + this.limit), (r: CheckIn) => {
          Row({space: 10}) {
            Column({space: 6}) {
              Text(shortDay(r.date) + ' · ' + r.kind).fontSize(17).fontColor(ink(this.dark)).fontWeight(FontWeight.Medium)
              LineText({text: r.minutes + ' 分钟 · ' + (r.topic ? topicTitle(this.ws.space, r.topic) :
                '最多 ' + r.minutes / 2 + ' 题'), dark: this.dark})
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text(recapState(this.ws.space, r, this.ws.today)).fontSize(14).fontColor(accent(this.dark))
          }.padding(16).width('100%').backgroundColor(panel(this.dark)).borderRadius(16)
        }, (r: CheckIn) => r.date + r.kind + r.topic + r.minutes + this.ws.space.planId)
        if (this.upcoming.length > this.limit) {
          Row({space: 10}) {
            Action({label: '上一页', kind: 'soft', compact: true, dark: this.dark, disabled: !this.startAt,
              onTap: () => { this.startAt = Math.max(0, this.startAt - this.limit); }})
            Text((this.startAt / this.limit + 1) + ' / ' + Math.ceil(this.upcoming.length / this.limit))
              .fontColor(ink(this.dark)).textAlign(TextAlign.Center).layoutWeight(1)
            Action({label: '下一页', kind: 'soft', compact: true, dark: this.dark, disabled: this.startAt + this.limit >= this.upcoming.length,
              onTap: () => { this.startAt += this.limit; }})
          }.width('100%')
        }
      }
      if (this.proposed) {
        Action({label: '确认更新日程', tag: 'routine-apply', dark: this.dark,
          onTap: () => { if (this.proposed) this.save(this.proposed); }})
        Action({label: '保留原安排', kind: 'text', dark: this.dark, onTap: () => this.reload()})
      } else {
        if (this.explanation) { LineText({text: this.explanation, dark: this.dark}) }
        if (this.canWrite) {
          Action({label: '写今日小结', dark: this.dark, tag: 'routine-note', onTap: () => this.runToday(true)})
        }
        if (this.testLabel) {
          Action({label: '开始' + this.testLabel, dark: this.dark, tag: 'routine-start', onTap: () => this.runToday(false)})
        } else if (this.unfinished) {
          Action({label: '继续未完成的测验', dark: this.dark, onTap: () => this.ws.go('答题', this.unfinished)})
        }
        Action({label: '查看今日计划', kind: 'soft', dark: this.dark, onTap: () => this.ws.go('计划')})
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
