import { webview } from '@kit.ArkWeb';
import { InlineRun, inlineBlock, InlineBlock, TableRow } from '../model/InlineText';
import { brief } from '../domain/Common';

@Component
export struct ReviewText {
  @Prop @Watch('changeContent') content: string = '';
  @Prop @Watch('refresh') dark: boolean = false;
  @Prop @Watch('refresh') textSize: number = 15;
  @Prop @Watch('refresh') tone: string = '';
  @Prop @Watch('refresh') medium: boolean = false;
  @Prop selectable: boolean = true;
  @State measured: number = 0;
  @State nativeBlock: InlineBlock | undefined = undefined;
  @State fallback: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();
  private ready: boolean = false;
  private revision: number = 0;
  private timer: number = -1;

  aboutToAppear(): void { this.changeContent(); }

  private changeContent(): void {
    this.nativeBlock = inlineBlock(this.content);
    this.measured = 0;
    this.fallback = false;
    if (this.timer >= 0) clearTimeout(this.timer);
    if (this.nativeBlock) {
      this.ready = false;
      this.revision++;
      return;
    }
    this.timer = setTimeout(() => { if (!this.measured) this.fallback = true; }, 3000);
    this.refresh();
  }

  private async refresh(): Promise<void> {
    const generation = ++this.revision;
    if (this.nativeBlock || !this.ready) return;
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
      if (generation === this.revision) { this.measured = 0; this.fallback = true; }
    }
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) clearTimeout(this.timer);
    this.ready = false;
    this.revision++;
  }

  private color(): string { return this.tone || (this.dark ? '#EDF5F3' : '#192A27'); }

  @Builder
  Direct(block: InlineBlock) {
    if (block.runs.length) {
      Text() {
        ForEach(block.runs, (run: InlineRun) => {
          Span(run.text).fontWeight(run.bold ? FontWeight.Bold : this.medium ? FontWeight.Medium : FontWeight.Normal)
        }, (run: InlineRun, i: number) => i + '/' + run.bold + '/' + run.text)
      }.fontSize(this.textSize).lineHeight(Math.round(this.textSize * 1.57))
        .fontColor(this.color()).copyOption(this.selectable ? CopyOptions.InApp : CopyOptions.None).width('100%')
        .hitTestBehavior(this.selectable ? HitTestMode.Default : HitTestMode.None)
    }
    if (block.rows.length) {
      Column() {
        ForEach(block.rows, (row: TableRow) => {
          Row() {
            ForEach(row.cells, (cell: string, i: number) => {
              Text(cell).layoutWeight(1).padding({left: 9, right: 9, top: 8, bottom: 8})
                .fontSize(Math.max(13, this.textSize - 2)).fontColor(this.color())
                .fontWeight(row.header ? FontWeight.Medium : FontWeight.Normal)
                .textAlign(block.alignment[i] === 'center' ? TextAlign.Center :
                  block.alignment[i] === 'end' ? TextAlign.End : TextAlign.Start)
            }, (cell: string, i: number) => i + cell)
          }.width('100%').backgroundColor(row.header ? (this.dark ? '#334640' : '#E6F1EE') : Color.Transparent)
            .border({width: {bottom: 0.5}, color: this.dark ? '#445752' : '#DAE7E2'})
        }, (row: TableRow, i: number) => i + '/' + row.cells.join('|') + '/' + block.alignment.join())
      }.width('100%').borderRadius(12).border({radius: 12, width: 0.5, color: this.dark ? '#445752' : '#DAE7E2'}).clip(true)
        .margin({top: block.runs.length ? 12 : 0, bottom: 5})
    }
  }

  build() {
    Column() {
      if (this.nativeBlock) {
        this.Direct(this.nativeBlock)
      } else {
        if (this.measured === 0) {
          Text(this.fallback ? this.content : brief(this.content, 120)).fontSize(this.textSize)
            .lineHeight(Math.round(this.textSize * 1.57)).fontWeight(this.medium ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.color()).copyOption(this.selectable ? CopyOptions.InApp : CopyOptions.None).width('100%')
        .hitTestBehavior(this.selectable ? HitTestMode.Default : HitTestMode.None)
        }
        Web({src: $rawfile('review.html'), controller: this.controller})
          .width('100%').height(this.measured > 0 ? this.measured + 4 : 1)
          .hitTestBehavior(this.selectable ? HitTestMode.Default : HitTestMode.None)
          .backgroundColor(Color.Transparent).blockNetwork(true).domStorageAccess(false).fileAccess(false)
          .onAreaChange((before: Area, after: Area) => {
            if (before.width !== after.width && this.ready) this.refresh();
          })
          .onPageEnd(() => { this.ready = true; this.refresh(); })
      }
    }.width('100%')
  }
}
