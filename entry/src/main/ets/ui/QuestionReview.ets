import { Workspace } from '../services/Workspace';
import { runModel, ask } from '../services/ModelRunner';
import { ModelProvider } from '../services/ModelProvider';
import { Edition, Job } from '../domain/Types';
import { Question } from '../model/Quiz';
import { ModelProfile, remaining, provider, roleProfiles } from '../domain/Model';
import { safeText } from '../domain/PlanningAI';
import { inputEstimate } from '../domain/Protocol';
import { reviewRequest } from '../domain/LocalCatalog';
import { ReviewText } from '../pages/ReviewText';
import { PreviewData } from './AIControls';
import { Action, Choice, Hint, ItemRow, LineText, SectionTitle, panel } from './Controls';

@Component
export struct QuestionReview {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop previous: Edition;
  @Prop question: Question;
  @State private expanded: boolean = false;
  @State private selected: string = '';
  @State private includeSolution: boolean = false;
  @State private answer: string = '';
  @State private model: string = '';
  @State private reviewedSolution: boolean = false;

  opened: (value: boolean) => void = () => {};
  @State private sameModel: boolean = false;

  aboutToAppear(): void {
    this.selected = provider(this.ws.models, '题目复核')?.id || '';
  }

  private related(p: ModelProfile): boolean {
    const job = this.ws.space.jobs.find((j: Job) => j.paper === this.previous.paper);
    return p.model === this.previous.model || (!!job && (p.id === job.profile || p.model === job.model));
  }

  private async send(p: ModelProfile): Promise<void> {
    if (this.ws.working) return;
    const withSolution = this.includeSolution;
    const request = reviewRequest(this.question, withSolution);
    await runModel(this.ws, '正在复核本题', false, async (client: ModelProvider) => {
      const result = await ask(this.ws, client, p.id, '题目复核', request);
      client.ensureActive();
      this.answer = safeText(result.text, 12000);
      this.model = result.model || p.model;
      this.reviewedSolution = withSolution;
      this.sameModel = this.related(p) || this.model === this.previous.model;
      this.expanded = false;
      this.opened(false);
    });
  }

  @Builder
  Confirm(p: ModelProfile) {
    Choice({options: ['不看原答案', '对照答案与解析'], selected: this.includeSolution ? '对照答案与解析' : '不看原答案',
      dark: this.dark, select: (value: string) => { this.includeSolution = value === '对照答案与解析'; }})
    LineText({text: '接收方　' + p.endpoint + '\n模型　' + p.model + ' · 今日可用 ' + remaining(p) + ' 次' +
      '\n预计输入约 ' + inputEstimate(reviewRequest(this.question, this.includeSolution)) + ' tokens，最多输出 ' +
      Math.min(p.limit, 1200) + ' tokens。', dark: this.dark})
    Hint({text: (p.endpoint.startsWith('http://') ? 'HTTP 未加密。' : '') +
      (this.includeSolution ? '发送题型、题干、选项、答案和解析。' : '只发送题型、题干和选项。') +
      '不附带题图、资料和作答。服务商可能留存内容并收费。', dark: this.dark, warning: true})
    if (this.related(p)) {
      Hint({text: '与出题使用相同的连接或模型。再次解题可辅助检查，仍需本人核实。', dark: this.dark, warning: true})
    }
    PreviewData({requests: [reviewRequest(this.question, this.includeSolution)], dark: this.dark})
    Action({label: '确认发送 · 1 次复核请求', tag: 'review-question', dark: this.dark,
      disabled: !remaining(p) || this.ws.models.paused, onTap: () => { this.send(p); }})
  }

  build() {
    Column({space: 10}) {
      SectionTitle({title: '模型复核 · 可选', dark: this.dark, action: this.expanded ? '收起' : '选择模型',
        onAction: () => { this.expanded = !this.expanded; this.opened(this.expanded); }})
      if (this.expanded) {
        if (!roleProfiles(this.ws.models, '题目复核').length || this.ws.models.paused) {
          LineText({text: this.ws.models.paused ? '模型请求已暂停。' :
            '暂时没有可选连接。请在模型设置中添加模型，或直接人工核验。', dark: this.dark})
        } else {
          Select(roleProfiles(this.ws.models, '题目复核').map((p: ModelProfile): SelectOption => ({value: p.label})))
            .value(provider(this.ws.models, '', this.selected)?.label || '选择复核连接')
            .selected(roleProfiles(this.ws.models, '题目复核').findIndex((p: ModelProfile) => p.id === this.selected))
            .width('100%').height(46).backgroundColor(panel(this.dark)).optionWidth(OptionWidthMode.FIT_TRIGGER)
            .onSelect((i: number) => { this.selected = roleProfiles(this.ws.models, '题目复核')[i]?.id || ''; })
          ForEach(roleProfiles(this.ws.models, '题目复核').filter((p: ModelProfile) => p.id === this.selected), (p: ModelProfile) => {
            this.Confirm(p)
          }, (p: ModelProfile) => JSON.stringify(p))
        }
      }
      if (this.answer) {
        Column({space: 8}) {
          LineText({text: (this.reviewedSolution ? '对照答案与解析' : '不看原答案') + ' · ' + this.model,
            dark: this.dark, tone: 'accent'})
          if (this.sameModel) {
            Hint({text: '与出题使用相同的连接或模型，请结合原始资料核实。', dark: this.dark, warning: true})
          }
          ReviewText({content: this.answer, dark: this.dark, textSize: 16})
          LineText({text: '建议仅在本次预览中展示，未更改答案或核验状态。请自行核对后再保存。', dark: this.dark})
        }.width('100%').padding(14).backgroundColor(panel(this.dark)).borderRadius(16)
          .alignItems(HorizontalAlign.Start)
          .transition(this.ws.prefs.motion ? TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 6}))
            .animation({duration: 160, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
      }
    }.width('100%')
  }
}
