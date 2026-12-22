import { UIAbility, Configuration, ConfigurationConstant } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
export default class EntryAbility extends UIAbility {
  onConfigurationUpdate(config: Configuration) {
    if (config.colorMode !== undefined) {
      AppStorage.setOrCreate('systemNight', config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK)
    }
  }
  async onWindowStageCreate(stage: window.WindowStage) {
    this.onConfigurationUpdate(this.context.config)
    try { await stage.loadContent('pages/Index') } catch (e) { console.error(String(e)) }
  }
}
