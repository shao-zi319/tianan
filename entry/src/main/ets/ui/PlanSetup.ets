import { Workspace } from '../services/Workspace';
import { draftPaperIds } from '../domain/PaperPlanning';
import { current } from '../domain/Types';
import { Preparation, preparation } from '../domain/Preparation';
import { Action, ItemRow, SectionTitle } from './Controls';

@Component
export struct PlanSetup {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private status: Preparation | undefined = undefined;

  private picks: string[] = [];

  aboutToAppear(): void {
    this.status = preparation(this.ws.space);
    this.picks = draftPaperIds(this.ws.space);
  }

  private resume(): void {
    if (current(this.ws.space).guideStep !== undefined) this.ws.go('调整目标', 'resume');
    else this.ws.go('新建目标', 'existing');
  }

  @Builder
  Draft(row: Preparation) {
    Column({space: 10}) {
      SectionTitle({title: '准备学习', dark: this.dark, action: '', onAction: () => this.resume()})
      if (row.resume) {
        ItemRow({title: '继续上次的 AI 规划', subtitle: '查看任务进度和待确认的建议', dark: this.dark,
          icon: $r('app.media.ic_plan'), onTap: () => this.ws.go('任务详情', row.resume)})
      }
      if (this.picks.length && !row.resume) {
        ItemRow({title: '按试卷在本机排期', subtitle: this.picks.length + ' 套可用 · 不向模型发送题目',
          icon: $r('app.media.ic_plan'), dark: this.dark, tag: 'setup-local-bank',
          onTap: () => this.ws.go('调整目标', 'paper-local', JSON.stringify(this.picks))})
      } else if (row.waiting && current(this.ws.space).origin === '远端选卷') {
        ItemRow({title: '核验题库 · ' + row.waiting + ' 题', subtitle: '核验后可以用于规划',
          icon: $r('app.media.ic_book'), dark: this.dark, tag: 'setup-verify', onTap: () => this.ws.go('逐题核验')})
      }
      ItemRow({title: row.files ? '课程资料 · ' + row.files + ' 份' : '添加课程资料',
        subtitle: row.files ? '可用 ' + row.readable + ' 份 · 查看原文或继续添加' : '导入教材、大纲或粘贴笔记，也可以稍后再加',
        dark: this.dark, icon: $r('app.media.ic_book'), tag: 'setup-source',
        onTap: () => this.ws.go(row.files ? '资料' : '添加资料')})
      Row({space: 10}) {
        if (!this.picks.length || row.resume) {
          Action({label: this.picks.length ? '重新用 AI 规划' : 'AI 规划', tag: 'setup-ai', kind: 'soft', dark: this.dark,
            onTap: () => this.ws.go('AI 规划')}).layoutWeight(1)
        }
        if (!row.resume) {
          Action({label: row.readable ? '按章节制定' : '手动制定', kind: 'neutral', dark: this.dark, tag: 'setup-manual',
            onTap: () => {
              if (row.readable) this.ws.go('调整目标', 'chapters');
              else this.resume();
            }}).layoutWeight(1)
        }
      }.width('100%')
    }.width('100%')
  }

  @Builder
  ProgressRow(row: Preparation) {
    Column({space: 9}) {
      ItemRow({title: row.waiting ? '核验新题 · ' + row.waiting + ' 题' : row.resume ? '继续上次的出题任务' :
        '补齐计划练习 · 缺 ' + row.gap + ' 题', icon: $r('app.media.ic_review'), dark: this.dark, tag: 'setup-queue',
        subtitle: row.waiting ? '对照原文逐题确认，通过后即可练习' : row.resume ? '已保留成功批次，核对剩余用量再继续' :
          row.ready + ' / ' + row.topics + ' 个知识点题量达标 · 可导入或按缺口出题',
        onTap: () => {
          if (row.waiting) this.ws.go('逐题核验');
          else if (row.resume) this.ws.go('任务详情', row.resume);
          else this.ws.go('题库建设');
        }})
    }.width('100%')
  }

  build() {
    Column() {
      if (this.status && this.status.next) {
        if (this.ws.space.state === '草稿') { this.Draft(this.status) }
        else { this.ProgressRow(this.status) }
      }
    }.width('100%').visibility(this.status?.next ? Visibility.Visible : Visibility.None)
  }
}
