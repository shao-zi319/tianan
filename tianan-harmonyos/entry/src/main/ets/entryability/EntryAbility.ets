import { Configuration, ConfigurationConstant, UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { loadHome } from './Startup';

export default class EntryAbility extends UIAbility {
  onConfigurationUpdate(config: Configuration): void {
    this.publishColor(config);
  }

  private publishColor(config: Configuration): void {
    if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
      config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      AppStorage.setOrCreate('tiananDark', config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    }
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    this.publishColor(this.context.config);
    AppStorage.setOrCreate('tiananContext', this.context);
    AppStorage.setOrCreate('mainStage', stage);
    loadHome(stage);
  }
}

