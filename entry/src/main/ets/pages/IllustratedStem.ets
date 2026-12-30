import { deviceInfo } from '@kit.BasicServicesKit';
import { Question, StemImage } from '../model/Quiz';
import { stemBlocks, StemBlock } from '../model/Feedback';
import { pictureUri } from '../services/StemMedia';
import { ReviewText } from './ReviewText';

@Component
export struct StemPicture {
  @Prop asset: StemImage;
  @State expanded: boolean = false;
  @State zoomFactor: number = 1;
  @State startZoom: number = 1;

  private axes(): ScrollDirection {
    if (deviceInfo.sdkApiVersion >= 20) return ScrollDirection.FREE;
    return ScrollDirection.Free;
  }

  @Builder
  Viewer() {
    Stack({alignContent: Alignment.TopEnd}) {
      Scroll() {
        Image(pictureUri(this.asset)).width((100 * this.zoomFactor) + '%').aspectRatio(this.asset.width / this.asset.height)
          .objectFit(ImageFit.Contain).backgroundColor(Color.White)
          .gesture(PinchGesture().onActionStart(() => { this.startZoom = this.zoomFactor; })
            .onActionUpdate((event: GestureEvent) => { this.zoomFactor = Math.max(1, Math.min(5, this.startZoom * event.scale)); }))
          .onClick(() => { this.zoomFactor = this.zoomFactor === 1 ? 2 : 1; })
      }.scrollable(this.axes()).width('100%').height('100%')
      Button('关闭').margin(18).backgroundColor('#007666').onClick(() => { this.expanded = false; })
    }.width('100%').height('100%').backgroundColor('#111516')
  }

  build() {
    Image(pictureUri(this.asset)).width('100%').aspectRatio(this.asset.width / this.asset.height)
      .constraintSize({maxHeight: 350, minHeight: 58}).objectFit(ImageFit.Contain)
      .backgroundColor(Color.White).borderRadius(10)
      .accessibilityText((this.asset.alt || '题干图片') + '，点击放大')
      .onClick(() => { this.zoomFactor = 1; this.expanded = true; })
      .bindContentCover($$this.expanded, this.Viewer())
  }
}

@Component
export struct IllustratedStem {
  @Prop question: Question;
  @Prop dark: boolean = false;
  @Prop textSize: number = 17;
  build() {
    Column({space: 10}) {
      ForEach(stemBlocks(this.question), (block: StemBlock) => {
        if (block.asset) {
          StemPicture({asset: block.asset})
        } else {
          ReviewText({content: block.text, dark: this.dark, textSize: this.textSize, medium: true})
        }
      }, (block: StemBlock, i: number) => i + '-' + (block.asset?.id || block.text))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
