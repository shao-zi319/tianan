import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

// Return false only if neither page could replace the current one.
export async function loadHome(stage: window.WindowStage): Promise<boolean> {
  try {
    await stage.loadContent('pages/Index');
    return true;
  } catch (error) {
    hilog.error(0x0000, 'Tianan', 'Home load failed, code %{public}d', (error as BusinessError)?.code ?? -1);
    if (AppStorage.get<window.WindowStage>('mainStage') !== stage) return false;
    try {
      await stage.loadContent('pages/StartupError');
      return true;
    } catch (fallbackError) {
      hilog.error(0x0000, 'Tianan', 'Recovery page failed, code %{public}d', (fallbackError as BusinessError)?.code ?? -1);
      return false;
    }
  }
}
