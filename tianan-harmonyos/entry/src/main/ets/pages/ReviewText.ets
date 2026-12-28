import { webview } from '@kit.ArkWeb';
import { hasQuestionMarkup } from '../model/Feedback';

@Component
export struct ReviewText {
  @Prop @Watch('refresh') content: string = '';
  @Prop @Watch('refresh') dark: boolean = false;
  @Prop @Watch('refresh') textSize: number = 15;
  @Prop @Watch('refresh') tone: string = '';
  @Prop @Watch('refresh') medium: boolean = false;
  @State measured: number = 0;
  private controller: webview.WebviewController = new webview.WebviewController();
  private ready: boolean = false;
  private revision: number = 0;

  private async refresh(): Promise<void> {
    const generation = ++this.revision;
    if (!hasQuestionMarkup(this.content)) {
      this.ready = false;
      this.measured = 0;
      return;
    }
    if (!this.ready) return;
    try {
      const height = await this.controller.runJavaScript('paint(' + JSON.stringify(this.content) + ',' + this.dark +
        ',' + this.textSize + ',' + JSON.stringify(this.tone) + ',' + this.medium + ')');
      if (generation !== this.revision) return;
      this.measured = Number(height) || 0;
      // Font metrics can change after the first layout.
      setTimeout(async () => {
        if (generation !== this.revision || !this.ready) return;
        try {
          const updated = await this.controller.runJavaScript('document.getElementById("content").offsetHeight');
          if (generation === this.revision && Number(updated) > 0) this.measured = Number(updated);
        } catch (_) {}
      }, 250);
    } catch (_) {
      if (generation === this.revision) this.measured = 0;
    }
  }

  aboutToDisappear(): void {
    this.ready = false;
    this.revision++;
  }

  build() {
    Column() {
      if (this.measured === 0) {
        Text(this.content).fontSize(this.textSize).lineHeight(Math.round(this.textSize * 1.57))
          .fontWeight(this.medium ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.tone || (this.dark ? '#EDF5F3' : '#192A27'))
          .copyOption(CopyOptions.InApp).width('100%')
      }
      if (hasQuestionMarkup(this.content)) {
        Web({src: $rawfile('review.html'), controller: this.controller})
          .width('100%').height(this.measured > 0 ? this.measured + 4 : 1)
          .backgroundColor(Color.Transparent).blockNetwork(true).domStorageAccess(false)
          .onAreaChange((before: Area, after: Area) => {
            if (before.width !== after.width && this.ready) this.refresh();
          })
          .onPageEnd(() => { this.ready = true; this.refresh(); })
      }
    }.width('100%')
  }
}
