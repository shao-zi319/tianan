import { reviewMessage } from '../model/Review';
import { SelectionAccessibility } from './SelectionAccessibility';
import { ReviewRequest, TEST_QUESTION } from '../services/ReviewApi';
import { ReviewProfile, ReviewConfig, prepareReviewConfig, saveReviewConfig, clearReviewConfig,
  DEEPSEEK_ENDPOINT, DEEPSEEK_FLASH, DEEPSEEK_PRO, useDeepSeekPreset } from '../services/ReviewConfig';

@Component
export struct ReviewSettings {
  accountId: string = '';
  @Prop dark: boolean = false;
  @Prop reviewNow: boolean = false;
  @Prop profile: ReviewProfile = { endpoint: '', model: '' };
  onSaved: (profile: ReviewProfile) => void = () => {};
  onClose: () => void = () => {};

  @State address: string = '';
  @State model: string = '';
  @State preset: boolean = true;
  @State deepSeekModel: string = DEEPSEEK_FLASH;
  @State keyInput: string = '';
  @State feedback: string = '';
  @State failed: boolean = false;
  @State saving: boolean = false;
  @State testing: boolean = false;
  @State confirming: boolean = false;
  private test: ReviewRequest | null = null;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.preset = useDeepSeekPreset(this.profile);
    if (this.preset) {
      this.deepSeekModel = this.profile.model || DEEPSEEK_FLASH;
    } else {
      this.address = this.profile.endpoint;
      this.model = this.profile.model;
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.cancelTest();
    this.keyInput = '';
  }

  private ink(): string { return this.dark ? '#F2F6F5' : '#152120'; }
  private sub(): string { return this.dark ? '#B0BFBB' : '#566864'; }
  private accent(): string { return this.dark ? '#82E3CB' : '#006F60'; }
  private red(): string { return this.dark ? '#FFAAA7' : '#AB2929'; }

  private edited(): void {
    this.confirming = false;
    this.feedback = '';
  }

  private draft(): Promise<ReviewConfig> {
    return prepareReviewConfig(this.accountId, this.preset ? DEEPSEEK_ENDPOINT : this.address,
      this.preset ? this.deepSeekModel : this.model, this.keyInput);
  }

  private selectProvider(preset: boolean): void {
    if (this.preset === preset) return;
    this.keyInput = '';
    this.preset = preset;
    this.edited();
  }

  private keyHint(): string {
    if (this.profile.endpoint && this.profile.endpoint === (this.preset ? DEEPSEEK_ENDPOINT : this.address)) {
      return '留空沿用已保存的密钥';
    }
    return this.preset ? '粘贴 DeepSeek API Key' : '仅保存在本机安全存储';
  }

  private cancelTest(): void {
    if (this.test) this.test.cancel();
    this.test = null;
    this.testing = false;
  }

  private async check(): Promise<void> {
    if (this.saving || this.testing) return;
    this.edited();
    this.testing = true;
    const test = new ReviewRequest(this.accountId);
    this.test = test;
    try {
      const config = await this.draft();
      if (test !== this.test) return;
      const result = await test.run(TEST_QUESTION, '2', config);
      if (test === this.test) {
        this.failed = result.verdict !== '正确';
        this.feedback = this.failed ? '接口已连接，但示例题判定异常，请核对模型。' : '连接成功，已识别示例题的审查结果。';
      }
    } catch (e) {
      if (test === this.test) {
        this.failed = true;
        this.feedback = reviewMessage(e as Error);
      }
    } finally {
      if (test === this.test) this.cancelTest();
    }
  }

  private async save(clear: boolean): Promise<void> {
    if (this.saving || this.testing) return;
    if (clear && !this.confirming) {
      this.confirming = true;
      this.feedback = '将移除当前账号在本机的接口配置和密钥。再次点击确认清除。';
      this.failed = true;
      return;
    }
    this.saving = true;
    try {
      if (clear) {
        await clearReviewConfig(this.accountId);
        if (this.mounted) this.onSaved({ endpoint: '', model: '' });
      } else {
        const config = await this.draft();
        if (!this.mounted) return;
        await saveReviewConfig(this.accountId, config);
        if (this.mounted) this.onSaved({ endpoint: config.endpoint, model: config.model });
      }
      this.keyInput = '';
    } catch (e) {
      this.failed = true;
      this.feedback = reviewMessage(e as Error);
    } finally {
      this.saving = false;
    }
  }

  @Builder
  Provider(label: string, preset: boolean) {
    Button(label, {type: ButtonType.Normal}).id(preset ? 'ai-deepseek' : 'ai-custom')
      .height(42).borderRadius(12).layoutWeight(1).fontSize(16)
      .fontColor(this.preset === preset ? this.accent() : this.sub())
      .backgroundColor(this.preset === preset ? (this.dark ? '#183B35' : '#DCF4EC') : Color.Transparent)
      .attributeModifier(new SelectionAccessibility(label, this.preset === preset))
      .onClick(() => { this.selectProvider(preset); })
  }

  @Builder
  ModelChoice(label: string, value: string) {
    Row({space: 8}) {
      Text(label).fontSize(16).fontWeight(FontWeight.Medium)
        .fontColor(this.deepSeekModel === value ? this.accent() : this.ink())
      if (this.deepSeekModel === value) { Text('✓').fontColor(this.accent()).fontSize(16) }
    }.layoutWeight(1).height(44).justifyContent(FlexAlign.Center).borderRadius(12)
      .border({width: 1, color: this.deepSeekModel === value ? this.accent() : this.dark ? '#414A49' : '#DCE3E1'})
      .id('ai-' + value).accessibilityGroup(true)
      .attributeModifier(new SelectionAccessibility(label, this.deepSeekModel === value))
      .onClick(() => { this.deepSeekModel = value; this.edited(); })
  }

  @Builder
  Field(label: string, id: string, hint: string, value: string, change: (text: string) => void) {
    Column({space: 8}) {
      Text(label).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.ink())
      TextInput({placeholder: hint, text: value}).id(id).accessibilityText(label)
        .enableAutoFill(false)
        .fontSize(15).fontColor(this.ink()).placeholderColor(this.sub())
        .caretColor(this.accent()).backgroundColor(this.dark ? '#252B2C' : '#EFF3F2')
        .height(46).borderRadius(13).padding({left: 13, right: 13})
        .onChange((text: string) => { change(text); this.edited(); })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Scroll() {
      Column({space: 14}) {
        Row() {
          Text('AI 审查').fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.ink()).layoutWeight(1)
          Button('取消', {type: ButtonType.Normal}).id('ai-close').fontSize(16).height(44)
            .backgroundColor(Color.Transparent).fontColor(this.sub()).enabled(!this.saving)
            .onClick(() => { this.cancelTest(); this.onClose(); })
        }.width('100%')
        Row({space: 4}) {
          this.Provider('DeepSeek', true)
          this.Provider('自定义接口', false)
        }.width('100%').padding(4).borderRadius(16).backgroundColor(this.dark ? '#252B2C' : '#EFF3F2')
          .enabled(!this.saving && !this.testing)
        Column({space: 15}) {
          if (this.preset) {
            Text('选择模型').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.ink())
            Row({space: 10}) {
              this.ModelChoice('Flash', DEEPSEEK_FLASH)
              this.ModelChoice('Pro', DEEPSEEK_PRO)
            }.width('100%')
            Text('api.deepseek.com  ·  ' + this.deepSeekModel).fontSize(13).fontColor(this.sub()).margin({top: -6})
          } else {
            this.Field('接口地址', 'ai-endpoint', 'https://api.example.com/v1', this.address,
              (text: string) => {
                if (this.address !== text) this.keyInput = '';
                this.address = text;
              })
            Text('支持兼容 OpenAI Chat Completions 的基础地址或完整接口地址。')
              .fontSize(13).lineHeight(19).fontColor(this.sub()).margin({top: -8})
            this.Field('模型名称', 'ai-model', '填写服务商提供的模型 ID', this.model,
              (text: string) => { this.model = text; })
          }
          Column({space: 8}) {
            Row() {
              Text('API 密钥').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.ink())
              Blank()
              if (this.preset) {
                Hyperlink('https://platform.deepseek.com/api_keys', '获取 API Key ↗')
                  .color(this.accent()).id('ai-key-link')
              }
            }.width('100%')
            TextInput({placeholder: this.keyHint(), text: this.keyInput}).id('ai-key').accessibilityText('API 密钥')
              .type(InputType.Password).showPasswordIcon(false).enableAutoFill(false)
              .fontSize(15).fontColor(this.ink()).placeholderColor(this.sub()).caretColor(this.accent())
              .backgroundColor(this.dark ? '#252B2C' : '#EFF3F2').height(46).borderRadius(13)
              .onChange((text: string) => { this.keyInput = text; this.edited(); })
            Text('密钥仅保存在本机，填写时无需加 Bearer。').fontSize(13).fontColor(this.sub())
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.padding(16).borderRadius(20).width('100%').alignItems(HorizontalAlign.Start)
          .backgroundColor(this.dark ? '#1E2425' : '#FFFFFF').enabled(!this.saving && !this.testing)
        Text('题库上传也使用此配置，点击上传后发送所选材料。手动审查只发送本题。确认交卷时分批发送已答且未判定的简答题、作答和可用参考答案。手写答案和试卷照片需图片模型。测试只发送示例题。调用可能产生费用。')
          .fontColor(this.sub()).fontSize(14).lineHeight(22)
        if (this.feedback) {
          Text(this.feedback).id('ai-feedback').fontColor(this.failed ? this.red() : this.accent())
            .fontSize(14).lineHeight(21)
        }
        Row({space: 10}) {
          Button(this.testing ? '取消测试' : '测试连接', {type: ButtonType.Normal}).id('ai-test')
            .fontSize(16).height(48).layoutWeight(1).borderRadius(14)
            .fontColor(this.accent()).backgroundColor(this.dark ? '#183B35' : '#DCF4EC')
            .enabled(!this.saving).onClick(() => { if (this.testing) this.cancelTest(); else this.check(); })
          Button(this.saving ? '保存中…' : this.reviewNow ? '保存并审查' : '保存配置', {type: ButtonType.Normal})
            .id('ai-save').fontSize(16).height(48).layoutWeight(1.3).borderRadius(14)
            .fontColor(this.dark ? '#101516' : '#F9FBFA').backgroundColor(this.ink())
            .enabled(!this.testing && !this.saving).onClick(() => { this.save(false); })
        }.width('100%')
        if (this.profile.endpoint) {
          Button(this.confirming ? '确认清除' : '清除配置', {type: ButtonType.Normal}).id('ai-clear')
            .width('100%').height(44).fontSize(15).fontColor(this.red()).backgroundColor(Color.Transparent)
            .enabled(!this.testing && !this.saving).onClick(() => { this.save(true); })
        }
      }.width('100%').constraintSize({maxWidth: 650}).alignItems(HorizontalAlign.Start)
        .padding({left: 20, right: 20, top: 4, bottom: 28})
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }
}
