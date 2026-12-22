import { UIAbility, Configuration, ConfigurationConstant } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export default class EntryAbility extends UIAbility {
  private main?: window.Window
  onConfigurationUpdate(config: Configuration) {
    if (config.colorMode !== undefined) {
      AppStorage.setOrCreate('systemNight', config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK)
    }
  }
  private insets = () => {
    let w = this.main
    if (!w) return
    try {
      let top = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height
      let cut = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT).topRect.height
      let bottom = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height
      AppStorage.setOrCreate('safeTop',w.getUIContext().px2vp(Math.max(top,cut)))
      AppStorage.setOrCreate('safeBottom',w.getUIContext().px2vp(bottom))
    } catch {}
  }
  async onWindowStageCreate(stage: window.WindowStage) {
    this.onConfigurationUpdate(this.context.config)
    try {
      this.main = stage.getMainWindowSync()
      await this.main.setWindowLayoutFullScreen(true)

      this.main.on('avoidAreaChange',this.insets)
    } catch {}
    try { await stage.loadContent('pages/Index') } catch { console.error('页面加载失败') }
    this.insets()
  }
  onWindowStageDestroy() {
    try { this.main?.off('avoidAreaChange',this.insets) } catch {}
    this.main = undefined
  }
}
