import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Question } from '../model/Quiz';
import { Review, ReviewError, parseCompletion, parseExplanationCompletion, reviewBody, explanationBody } from '../model/Review';
import { ReviewConfig, ReviewProfile, readReviewConfig } from './ReviewConfig';
import { PaperMaterial, paperBody, completionContent } from '../model/Review';
import { PendingShort, gradingBody, parseGrading } from '../model/Review';

function httpProblem(status: number): string {
  if (status === 402) return '请检查模型服务商账户余额和可用额度。';
  if (status === 401 || status === 403) return '验证失败，请检查 API 密钥和模型访问权限。';
  if (status === 429) return '调用过于频繁或额度不足，请稍后重试或检查账户额度。';
  if (status === 408 || status === 504) return '请求超时，请稍后重试。';
  if (status >= 300 && status < 400) return '接口要求重定向，请填写最终的接口地址。';
  if (status >= 500) return '模型服务暂时不可用，请稍后重试。';
  return '请求失败（HTTP ' + status + '），请检查接口地址和模型名称。';
}

// One session per request so editing or cancelling a single answer never affects other questions.
export class ReviewRequest {
  private session: rcp.Session | null = null;
  private cancelled: boolean = false;
  private accountId: string;

  constructor(accountId: string) {
    this.accountId = accountId;
  }

  cancel(): void {
    this.cancelled = true;
    if (this.session) {
      try { this.session.cancel(); } catch (_) {}
    }
  }

  async run(q: Question, answer: string, draft?: ReviewConfig, explain: boolean = false, image: string = ''): Promise<Review> {
    const config = draft || await readReviewConfig(this.accountId);
    if (!config) throw new ReviewError('请先配置 AI 审查接口。');
    if (this.cancelled) throw new ReviewError('已取消审查。');
    const body = explain ? explanationBody(config.model, q, answer) : reviewBody(config.model, q, answer, image);
    const text = await this.send(config, body, !!image);
    const review = explain ? parseExplanationCompletion(text) : parseCompletion(text);
    if (config.key.length >= 8 && (review.reason.includes(config.key) || review.suggestion.includes(config.key))) {
      throw new ReviewError('接口返回了敏感内容，已隐藏回复。请检查服务配置并更换密钥。');
    }
    return review;
  }

  async gradeShorts(pending: PendingShort[]): Promise<string[]> {
    if (!pending.length) return [];
    const config = await readReviewConfig(this.accountId);
    if (!config || this.cancelled) return [];
    // Keep typed answers independent of the provider's support for image input.
    const results = pending.map((): string => '无法判断');
    const typed = pending.filter((item: PendingShort) => !item.image);
    const ink = pending.filter((item: PendingShort) => !!item.image);
    const groups: PendingShort[][] = typed.length ? [typed] : [];
    for (let i = 0; i < ink.length; i += 6) groups.push(ink.slice(i, i + 6));
    for (const group of groups) {
      if (this.cancelled) break;
      try {
        const text = await this.send(config, gradingBody(config.model, group), !!group[0].image);
        const grades = parseGrading(text, group.length);
        group.forEach((item: PendingShort, i: number) => { results[pending.indexOf(item)] = grades[i]; });
      } catch (_) {
        // Keep completed groups. Never retry a failed request at submission.
        break;
      }
    }
    return results;
  }

  async generatePaper(materials: PaperMaterial[], profile: ReviewProfile): Promise<string> {
    const config = await readReviewConfig(this.accountId);
    if (!config || config.endpoint !== profile.endpoint || config.model !== profile.model) {
      throw new ReviewError('请核对 AI 配置后再上传。');
    }
    if (this.cancelled) throw new ReviewError('已取消制卷。');
    const response = await this.send(config, paperBody(config.model, materials), false, true);
    const markdown = completionContent(response, 2097152).trim();
    if (config.key.length >= 8 && markdown.includes(config.key)) {
      throw new ReviewError('接口返回了敏感内容，未保存。请更换密钥。');
    }
    if (markdown.startsWith('无法制卷')) throw new ReviewError('材料不完整或题目无法识别，请补充清晰的试卷和答案。');
    return markdown;
  }

  private async send(config: ReviewConfig, body: string, hasImages: boolean = false, paper: boolean = false): Promise<string> {
    try {
      const session = rcp.createSession({
        headers: {
          'content-type': 'application/json', 'accept': 'application/json',
          'authorization': 'Bearer ' + config.key, 'cache-control': 'no-store'
        },
        requestConfiguration: {
          transfer: { autoRedirect: false, timeout: { connectMs: 10000, transferMs: paper ? 180000 : 60000 } }
        }
      });
      this.session = session;
      const response = await session.post(config.endpoint, body);
      if (this.cancelled) throw new ReviewError('已取消审查。');
      if (paper && [400, 413, 415, 422].includes(response.statusCode)) {
        throw new ReviewError('模型未接受材料，请减少页数、改用文本或选择支持该格式的接口。');
      }
      if (hasImages && [400, 413, 415, 422].includes(response.statusCode)) {
        throw new ReviewError('接口未接受手写图片，请检查模型是否支持图片输入及图片大小限制。');
      }
      if (response.statusCode !== 200) throw new ReviewError(httpProblem(response.statusCode));
      if (response.body && response.body.byteLength > (paper ? 2097152 : 262144)) throw new ReviewError('接口响应过大，请检查模型设置。');
      return response.toString() || '';
    } catch (e) {
      if (e instanceof ReviewError) throw e;
      const code = (e as BusinessError).code;
      if (code === 1007900028) throw new ReviewError(paper ? '制卷超时，请减少材料后重试。' : '审查超时，请稍后重试。');
      if (code === 1007900035 || code === 1007900060) throw new ReviewError('无法建立安全连接，请核对服务地址与证书。');
      throw new ReviewError('无法连接模型服务，请检查网络和接口地址。');
    } finally {
      if (this.session) this.session.close();
      this.session = null;
    }
  }
}

export const TEST_QUESTION: Question = {
  id: 'check', type: 'short', stem: '请回答一加一等于多少。', options: [], answer: [], analysis: '',
  reference: '2', answerSource: 'platform'
};
