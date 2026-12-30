import { Workspace } from '../services/Workspace';
import { Activity, Session, Space, Task } from '../domain/Types';
import { markLearned } from '../domain/Planner';
import { resumeFor, topicActions, TopicActions } from '../domain/StudyFlow';
import { dateKey } from '../domain/Common';
import { Action, ItemRow, LineText } from './Controls';

// The same frozen session can be resumed from the calendar, lesson, desk or daily list.
export function openPlanTask(ws: Workspace, task: Task, empty: boolean = false): void {
  const session = resumeFor(ws.space, task.id);
  if (session) ws.go('答题', session);
  else if (task.kind === '学习') ws.go('学习任务', task.topic, task.id);
  else if (empty) ws.go('题库建设', task.topic);
  else ws.compose('专项', '', task.topic, task.count, ws.space.state === '学习中' ? task.id : '');
}

export function reviewPlanTask(ws: Workspace, task: Task): void {
  const session = task.kind === '练习' ? ws.space.activity.find((a: Activity) => a.task === task.id)?.detail : '';
  if (session && ws.space.sessions.some((r: Session) => r.id === session && r.finished > 0)) ws.go('学习复盘', session);
  else ws.go('知识点详情', task.topic);
}

@Component
export struct PlanActions {
  @ObjectLink @Watch('synchronize') ws: Workspace;
  @Prop dark: boolean = false;
  @Prop @Watch('choose') topic: string;
  @Prop task: string = '';
  @Prop compact: boolean = false;
  @Prop lesson: string = '';
  @State private path: TopicActions = {topic: '', ready: 0, resume: '', label: '', cards: 0};
  @State private completed: boolean = false;
  private prior: Space | undefined = undefined;
  private day: string = '';

  aboutToAppear(): void { this.choose(); }

  private synchronize(): void {
    if (this.ws.space !== this.prior || this.day !== this.ws.today) this.refresh();
  }

  private choose(): void {
    this.completed = false;
    this.refresh();
  }

  private refresh(): void {
    this.prior = this.ws.space;
    this.day = this.ws.today;
    this.path = topicActions(this.ws.space, this.topic, this.day, this.task, this.lesson);
  }

  private finish(): void {
    const task = this.path.learning;
    const receipt = this.path.classroom?.id || '';
    if (!task || this.completed) return;
    if (this.ws.commit((s: Space) => markLearned(s, task, dateKey(), receipt), '已记录这项学习任务')) {
      this.completed = true;
      this.refresh();
    }
  }

  private practice(): void {
    const p = this.path;
    if (p.practice) openPlanTask(this.ws, p.practice, !p.ready);
    else if (p.ready) this.ws.compose('专项', '', p.topic, Math.min(500, p.ready));
    else this.ws.go('题库建设', p.topic);
  }

  @Builder
  Next(task: Task) {
    ItemRow({title: '下一项 · ' + task.title, subtitle: task.kind + ' · ' + task.minutes + ' 分钟',
      dark: this.dark, icon: $r('app.media.ic_plan'), tag: 'next-plan-task', onTap: () => openPlanTask(this.ws, task)})
  }

  build() {
    Column({space: 10}) {
      if (this.path.learning && !this.completed) {
        if (this.path.classroom) {
          LineText({text: '课堂已记录 ' + this.path.classroom.minutes + ' 分钟。确认后完成这一项学习，时长只记一次。', dark: this.dark})
        }
        Action({label: this.path.classroom ? '计入本节学习任务' :
          '确认完成本次学习 · ' + this.path.learning.minutes + ' 分钟', dark: this.dark, tag: 'learned',
          onTap: () => this.finish()})
      } else if (this.completed) {
        LineText({text: '✓ 已完成本次学习', tone: 'accent', dark: this.dark})
      }
      if (this.path.practice && !this.path.resume && this.path.ready < this.path.practice.count) {
        LineText({text: '本项还需 ' + this.path.practice.count + ' 题，待补 ' +
          (this.path.practice.count - this.path.ready) + ' 题。', dark: this.dark, tone: 'warn'})
      }
      if (this.path.topic) {
        Action({label: this.path.label, tag: 'plan-practice', dark: this.dark,
          kind: this.path.learning && !this.completed ? 'soft' : 'primary', onTap: () => this.practice()})
      }
      if (!this.compact && this.path.cards && this.ws.hasPlan()) {
        Action({label: '复习本节卡片 · ' + this.path.cards + ' 张', tag: 'plan-topic-cards',
          dark: this.dark, kind: 'soft', onTap: () => this.ws.go('复习卡片', 'topic', this.path.topic)})
      }
      if (this.completed && this.path.next) { this.Next(this.path.next) }
      if (this.completed && !this.compact) {
        Action({label: '查看今日计划', kind: 'text', dark: this.dark, onTap: () => this.ws.go('计划')})
      }
    }.width('100%')
  }
}
