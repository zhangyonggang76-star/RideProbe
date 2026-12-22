import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
export default class EntryAbility extends UIAbility {
  async onWindowStageCreate(stage: window.WindowStage) {
    try { await stage.loadContent('pages/Index') } catch (e) { console.error(String(e)) }
  }
}

