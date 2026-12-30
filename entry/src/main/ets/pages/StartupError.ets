import { window } from '@kit.ArkUI';
import { loadHome } from '../entryability/Startup';

@Entry
@Component
struct StartupError {
  @State loading: boolean = false;

  build() {
    Column({space: 18}) {
      Text('首页加载失败').fontSize(22).fontWeight(FontWeight.Medium)
      Text('请重试。如果仍然无法打开，请重新启动题岸。').fontSize(15).textAlign(TextAlign.Center)
      Button(this.loading ? '正在加载…' : '重新加载').enabled(!this.loading)
        .onClick(async () => {
          const stage = AppStorage.get<window.WindowStage>('mainStage');
          if (!stage || this.loading) return;
          this.loading = true;
          if (!await loadHome(stage)) this.loading = false;
        })
    }.width('100%').height('100%').justifyContent(FlexAlign.Center).padding(32)
  }
}
