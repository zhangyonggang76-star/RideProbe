import { systemShare } from '@kit.ShareKit'
import { fileUri } from '@kit.CoreFileKit'
import { uniformTypeDescriptor } from '@kit.ArkData'
import { Vault } from './Vault'
import autoFillManager from '@ohos.app.ability.autoFillManager'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { image } from '@kit.ImageKit'
import { RoadGraph } from './Routing'
import { roadPoint } from './RoadPoint'
import { GearReader } from './Gears'
import { RouteShelf, RouteData, writeRoute } from './RouteShelf'
import { TrackMap, SparkLine } from './RidePlot'
import { series, planSamples, Viewport } from './Plot'
import { materialStyle, dropTab } from './Navigation'
import { Onelap } from './Onelap'
import { summary, routePoints, routeXml } from './Cloud'
import { deviceInfo } from '@kit.BasicServicesKit'
import { ble, constant } from '@kit.ConnectivityKit'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { pasteboard } from '@kit.BasicServicesKit'
import { shortId, family, decode, allowed, channel, preview, infoValue } from './Values'

import { uiMaterial } from '@kit.ArkUI'

import { fileIo as fs, picker } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { analyze, RideDetail, Lap, clockTime, Ride, Stats, Week, Palette, filterPeriod, day, duration, validRide, fromFit, fromGpx } from './Rides'

@Observed
class Unit {
  id: string
  name: string
  status: string = '未连接'
  remembered: boolean = false
  busy: boolean = false
  online: boolean = false
  battery: string = '—'
  info: string = ''
  details: string = ''
  subscriptions: string = ''
  data04: string = ''
  events: string = ''
  gear: string = '—'
  calibration: string = '选定实际后拨档位后采样，至少采集 3 个不同档位，再回到首档复测。'
  sampling:boolean=false
  reader:GearReader=new GearReader()
  timeout:number=-1
  stale:number=-1
  count05: number = 0
  count06: number = 0
  constructor(id: string, name: string) {
    this.id = id
    this.name = name
  }
}

class Link {
  client: ble.GattClientDevice
  subscribed: Set<string> = new Set()
  timer: number = -1
  constructor(client: ble.GattClientDevice) { this.client = client }
}

function flags(p?: ble.GattProperties): string {
  if (!p) return '属性未知'
  let tags: string[] = []
  if (p.read) tags.push('读')
  if (p.write) tags.push('写')
  if (p.writeNoResponse) tags.push('无响应写')
  if (p.notify) tags.push('通知')
  if (p.indicate) tags.push('指示')
  if (p.authenticatedSignedWrite) tags.push('签名写')
  return tags.join(' · ') || '未标明'
}

function picture(name: string): Resource {
  if (family(name) === 'PES 电变') return $r('app.media.shift')
  if (family(name) === 'C506 SE 码表') return $r('app.media.meter')
  return $r('app.media.sensor')
}

function titleOf(name: string): string {
  if (family(name) === 'PES 电变') return 'Magene PES1'
  if (family(name) === 'C506 SE 码表') return 'Magene C506 SE'
  return name || '未命名设备'
}

@Component
struct DeviceSummary {
  @Consume tone: Palette
  @ObjectLink unit: Unit
  open: () => void = () => {}
  build() {
    Row({ space: 12 }) {
      Image(picture(this.unit.name)).width(66).height(82).objectFit(ImageFit.Contain)
      Column({ space: 7 }) {
        Text(titleOf(this.unit.name)).fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.tone.ink).maxLines(1)
        Text(this.unit.name || this.unit.id.slice(-5)).fontColor(this.tone.muted).fontSize(13)
        Row({ space: 12 }) {
          Text(this.unit.online ? '● 已连接' : this.unit.busy ? '连接中' : '○ 未连接')
            .fontColor(this.unit.online ? this.tone.blue : this.tone.muted).fontSize(14)
          if (this.unit.online) {
            Text('电量 ' + this.unit.battery).fontSize(14).fontColor(this.tone.ink)
          }
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text('›').fontSize(28).fontColor(this.tone.muted)
    }.width('100%').padding(16).backgroundColor(this.tone.card).borderRadius(22).onClick(this.open)
  }
}

@Component
struct RideDeviceCard {
  @Consume tone: Palette
  @ObjectLink unit: Unit
  @State expanded: boolean = false
  @State raw: boolean = false
  @State marked: string = ''
  @State chosenGear:number=1
  sampleGear() {
    let u=this.unit
    if(!u.online || u.sampling)return
    let reader=u.reader
    reader.begin(this.chosenGear,Date.now())
    u.sampling=true
    u.gear='—'
    u.calibration=reader.status
    u.timeout=setTimeout(()=>{
      if(u.reader!==reader)return
      reader.finish()
      u.sampling=false
      u.calibration=reader.status
    },15000)
  }
  openTool: (id:string)=>void = (id:string)=>{}
  mark: () => void = () => {}
  connect: () => void = () => {}
  disconnect: () => void = () => {}
  forget: () => void = () => {}
  refresh: () => void = () => {}
  @Builder
  field(label: string, value: string) {
    Row({ space: 10 }) {
      Text(label).fontSize(15).fontColor(this.tone.muted)
      Text(value || '—').fontSize(15).fontColor(this.tone.ink).layoutWeight(1).textAlign(TextAlign.End)
    }.width('100%').constraintSize({ minHeight: 39 })
  }
  @Builder
  pending(icon: string, title: string, color: string) {
    Column({ space: 6 }) {
      Text(icon).width(32).height(32).fontColor(Color.White).fontWeight(FontWeight.Bold)
        .textAlign(TextAlign.Center).borderRadius(16).backgroundColor(color)
      Text(title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.tone.ink)
      Text(title==='码表记录'?'导入 FIT 与云同步':title==='我的路线'?'创建与管理路线':title==='后拨微调'?'本机备注':'待支持').fontSize(12).fontColor(this.tone.muted)
    }.alignItems(HorizontalAlign.Start).padding(15).layoutWeight(1).backgroundColor(this.tone.card)
      .borderRadius(18).onClick(() => {
        if(title==='码表记录'){this.openTool('sync');return}
        if(title==='我的路线'){this.openTool('shelf');return}
        if(title==='后拨微调'){this.openTool('adjust');return}
        this.getUIContext().showAlertDialog({ title: title, message: '此功能尚未接入设备，当前不会修改任何设置。', confirm: { value: '知道了', action: () => {} } })
      })
  }
  build() {
    Column({ space: 13 }) {
      Row() {
        Column({ space: 9 }) {
          Text(titleOf(this.unit.name)).fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.tone.ink)
          Text(this.unit.name || '未命名设备').fontSize(14).fontColor(this.tone.muted)
          Text(this.unit.status).fontColor(this.unit.online ? this.tone.blue : this.tone.muted).fontSize(13)
          Text('电量  ' + this.unit.battery).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.tone.ink)
          if (this.unit.battery !== '—') {
            Progress({ value: parseInt(this.unit.battery), total: 100, type: ProgressType.Linear })
              .width('88%').color('#13B594').backgroundColor('#D5E3ED')
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Image(picture(this.unit.name)).width('38%').height(154).objectFit(ImageFit.Contain)
      }.width('100%').padding(6)
      Row({ space: 10 }) {
        if (this.unit.online || this.unit.busy) {
          Button('刷新信息').layoutWeight(1).backgroundColor(this.tone.blue).fontColor(this.tone.dark ? Color.Black : Color.White).enabled(!this.unit.busy).onClick(this.refresh)
          Button('断开连接').layoutWeight(1).backgroundColor(this.tone.card).fontColor(this.tone.ink).onClick(this.disconnect)
        } else {
          Button('重新连接').layoutWeight(1).backgroundColor(this.tone.blue).fontColor(this.tone.dark ? Color.Black : Color.White).onClick(this.connect)
          Button('移除设备').layoutWeight(1).backgroundColor(this.tone.card).fontColor('#B74842')
            .onClick(() => {
              this.getUIContext().showAlertDialog({ title: '移除设备？', message: '仅清除本机保存的设备记录。', primaryButton: { value: '取消', action: () => {} },
                secondaryButton: { value: '移除', action: this.forget } })
            })
        }
      }.width('100%')
      Column() {
        Text('设备信息').width('100%').fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.tone.ink).margin({ bottom: 6 })
        if (family(this.unit.name) === 'PES 电变') {
          Text('后拨档位   '+this.unit.gear+'   ·   校准估计').fontColor(this.tone.blue).fontSize(18).fontWeight(FontWeight.Bold).width('100%')
          if(this.unit.online) {
            Text(this.unit.calibration).fontSize(13).fontColor(this.tone.muted).width('100%').margin({top:10,bottom:10})
            Row({space:8}) {
              Button('减').height(36).width(50).enabled(!this.unit.sampling && this.chosenGear>1).onClick(()=>{this.chosenGear--})
              Text(String(this.chosenGear)).fontColor(this.tone.ink).fontSize(18)
              Button('加').height(36).width(50).enabled(!this.unit.sampling && this.chosenGear<13).onClick(()=>{this.chosenGear++})
              Button(this.unit.sampling?'采样中':'采样').layoutWeight(1).enabled(!this.unit.sampling).onClick(()=>{this.sampleGear()})
            }.width('100%')
            Button('重置校准').fontSize(13).enabled(!this.unit.sampling).fontColor(this.tone.blue).backgroundColor(this.tone.soft)
              .onClick(()=>{this.unit.reader=new GearReader();this.unit.gear='—';this.unit.calibration=this.unit.reader.status})
            Text('加减仅选择样本标签，不移动后拨。连接断开后校准清除。').fontSize(12).fontColor(this.tone.muted)
          }
        }
        this.field('厂商', infoValue(this.unit.info, '厂商'))
        this.field('型号', infoValue(this.unit.info, '型号'))
        this.field('固件版本', infoValue(this.unit.info, '固件'))
        this.field('硬件版本', infoValue(this.unit.info, '硬件'))
        this.field('软件版本', infoValue(this.unit.info, '软件'))
      }.padding(16).width('100%').backgroundColor(this.tone.card).borderRadius(18)
      if (family(this.unit.name) === 'C506 SE 码表') {
        Row({ space: 10 }) {
          this.pending('↗', '码表记录', this.tone.blue)
          this.pending('⌖', '我的路线', '#02B6A7')
        }.width('100%')
        Row({ space: 10 }) {
          this.pending('✉', '消息提醒', '#7661D7')
          this.pending('◎', 'AGNSS 辅助定位', '#E98C27')
        }.width('100%')
        Row({ space: 10 }) {
          this.pending('◫', '数据页设置', '#3985D3')
          this.pending('⚙', '骑行模式', '#18A678')
        }.width('100%')
      } else if (family(this.unit.name) === 'PES 电变') {
        Row({ space: 10 }) {
          this.pending('⇄', '变速模式', this.tone.blue)
          this.pending('±', '后拨微调', '#02B6A7')
        }.width('100%')
        Row({ space: 10 }) {
          this.pending('⌘', '按键设置', '#7661D7')
          this.pending('⚙', '齿比配置', '#E98C27')
        }.width('100%')
      }
      Column({ space: 12 }) {
        Row() {
          Text('蓝牙诊断').fontWeight(FontWeight.Medium).fontColor(this.tone.ink).layoutWeight(1)
          Text(this.expanded ? '收起  ∧' : '展开  ∨').fontSize(14).fontColor(this.tone.blue)
        }.width('100%').height(32).onClick(() => { this.expanded = !this.expanded })
        if (this.expanded) {
          Text(this.unit.subscriptions || '连接后查看订阅状态').fontColor(this.tone.muted).fontSize(13)
          if (this.unit.online) {
            this.field('通知次数', '05   ' + this.unit.count05 + '     /     06   ' + this.unit.count06)
            Row({ space: 8 }) {
              if (family(this.unit.name) === 'PES 电变') {
                Button('标记换挡').backgroundColor(this.tone.blue).fontColor(this.tone.dark ? Color.Black : Color.White).onClick(() => {
                  this.mark()
                  this.marked = '已标记 ' + new Date().toTimeString().slice(0, 8)
                })
              }
              Button(this.raw ? '隐藏数据' : '本机预览').backgroundColor(this.tone.soft).fontColor(this.tone.blue)
                .onClick(() => { this.raw = !this.raw })
            }
            if (this.marked) { Text(this.marked).fontSize(13).fontColor(this.tone.muted) }
            if (this.raw) {
              Text('原始数据可能含设备标识，请勿分享截图').fontSize(12).fontColor(this.tone.muted)
              Text(this.unit.data04 + '\n' + (this.unit.events || '尚未收到厂商通知')).fontSize(13).fontColor(this.tone.ink)
            }
          }
          Text(this.unit.details).fontSize(13).fontColor(this.tone.muted).lineHeight(20).copyOption(CopyOptions.LocalDevice)
        }
      }.padding(16).alignItems(HorizontalAlign.Start).width('100%').backgroundColor(this.tone.card).borderRadius(18)
    }.width('100%')
  }
}

@Entry
@Component
struct Index {
  @StorageLink('safeTop') topInset: number = 38
  @StorageLink('safeBottom') bottomInset: number = 22
  @State logged: boolean = false
  @State syncing: boolean = false
  @State syncText: string = ''
  @State autoPull: boolean = false
  @State loginName: string = ''
  @State secret: string = ''
  @State routeName:string=''
  private routeId:string=''
  private favorite:boolean=false
  @State planSize: number = 0

  @State planRevision:number=0
  @State fullMap:boolean=false
  private mapView?:Viewport
  private expandMap(view?:Viewport) {
    this.mapView=view
    this.fullMap=true
  }
  @State stops:string[]=[]
  @State modeStop:number=0
  @State routing:boolean=true
  private graph?:RoadGraph
  private async recalculate(stops:string[]) {
    if(this.loading) return
    if(stops.length>24){this.notice('途经点已满','一条路线最多可选 24 个位置。');return}
    this.loading=true
    try {
      let result=stops.slice()
      if(stops.length>1) {
        this.routeHint='正在沿道路规划…'
        let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
        if(!this.graph) this.graph=new RoadGraph(await ctx.resourceManager.getRawFileContent('roads.bin'))
        result=await this.graph.path(stops)
      }
      if(this.selected!=='plan') return
      this.stops=stops
      this.points=result
      this.reversePlan=false
      this.modeStop=stops.length<1?0:stops.length===1?1:2
      this.updatePlan()
      if(result.length>1) this.routeHint='已沿路规划 · '+(stops.length-2)+' 个途经点'
    } catch (err) {
      this.routeHint=(err as Error).message || '规划未完成，请重选位置'
      this.notice('规划未完成',this.routeHint)
    } finally {this.loading=false}
  }
  private addMapPoint(p:string) {
    if(this.routing) {
      let next=this.stops.slice()
      if(!next.length || !this.modeStop) next[0]=p
      else if(next.length===1 || this.modeStop===1) next[Math.max(1,next.length-1)]=p
      else next.splice(next.length-1,0,p)
      this.recalculate(next)
      return
    }
    if(this.points.length>=80000 || this.loading) return
    if(this.reversePlan) this.points.reverse()
    this.reversePlan=false
    if(this.points[this.points.length-1]!==p) this.points.push(p)
    this.updatePlan()
  }
  @State mapKey:number=0
  @State reversePlan: boolean = false
  @State adjustNote: string = ''
  @State adjusted: string = ''
  @State routeHint: string = ''

  private website:Onelap=new Onelap(true)
  @State gender:string=''
  @State birth:string=''
  @State extraSync:string=''
  private cloud: Onelap = new Onelap()
  private points: string[] = []
  private nav: TabsController = new TabsController()
  private lastAuto: number = 0

  changeBars() {
    try {
      let ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      let win = ctx.windowStage.getMainWindowSync()

      win.setWindowSystemBarProperties({statusBarColor:'#00000000',navigationBarColor:'#00000000',
        statusBarContentColor:this.tone.dark?'#FFFFFF':'#17191E',navigationBarContentColor:this.tone.dark?'#FFFFFF':'#17191E'}).catch(()=>{})
    } catch {}
  }
  private vault:Vault=new Vault()
  @State private vaultNotice:string=''
  @State private intervalMinutes:number=15
  @State private lastSync:string=''
  @State private localAvatar:string=''
  @State private cloudAvatar:string=''
  @State private avatarFailed:boolean=false
  private syncTimer:number=-1
  private foreground:boolean=true
  private lastCheck:number=0
  private keepSession() {
    if(!this.logged || !this.active) return
    try {
      this.vault.save(this.cloud.tokens().concat(this.website.tokens()))
      this.vaultNotice=''
    } catch { this.vaultNotice='安全存储暂不可用，下次启动可能需要重新登录。' }
  }
  private restoreAccount() {
    this.cloud.rotated=()=>{this.keepSession()}
    this.website.rotated=()=>{this.keepSession()}
    try {
      let keys=this.vault.load()
      if(keys.length!==4) return
      this.cloud.restore(keys[0],keys[1])
      this.website.restore(keys[2],keys[3])
      this.logged=true
      this.syncText='已恢复会话，正在核对账号…'
      this.refreshAll()
    } catch {this.vaultNotice='暂时无法恢复会话，请解锁手机后重试。'}
  }
  private async refreshAll() {
    if(!this.active || !this.logged || this.syncing || this.saving || this.selected==='profile') return
    this.lastCheck=Date.now()
    this.syncing=true
    try {
      await this.cloud.userInfo()
      if(!this.active || !this.logged) return
      try {await this.website.userInfo()} catch {}
      if(!this.active || !this.logged) return
      this.gender=this.website.sex || this.cloud.sex
      this.birth=this.website.birthday || this.cloud.birthday
      this.cloudAvatar=this.website.avatar || this.cloud.avatar
      this.avatarFailed=false
      if(!this.profileLocal) {
        this.nick=this.website.nickname || this.cloud.nickname || this.nick
        this.mass=this.website.mass || this.cloud.mass || this.mass
        this.stature=this.website.stature || this.cloud.stature || this.stature
        this.persist()
      }
    } catch {
      if(!this.active) return
      let message=this.cloud.diagnostic || '资料更新失败，保留本机记录。'
      if(this.cloud.expired) this.signOut()
      if(this.cloud.blocked) this.pauseAuto()
      this.syncText=message
      return
    } finally { this.syncing=false }
    await this.pull(false)
  }
  private pauseAuto() {
    this.autoPull=false
    this.intervalMinutes=0
    this.persist()
  }
  private checkTime() {
    if(this.foreground && this.intervalMinutes>0 && Date.now()-this.lastCheck>=this.intervalMinutes*60000) this.refreshAll()
  }
  onPageShow() { this.foreground=true;this.checkTime() }
  onPageHide() { this.foreground=false }
  private profileLocal:boolean=false
  private avatarFile():string {
    let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
    return ctx.filesDir+'/local-avatar.jpg'
  }
  private readAvatar() {
    try {
      let file=this.avatarFile()
      if(!fs.accessSync(file)) return
      let f=fs.openSync(file,fs.OpenMode.READ_ONLY)
      try {
        let n=fs.statSync(f.fd).size
        if(n<=0 || n>524288)return
        let bytes=new ArrayBuffer(n)
        if(fs.readSync(f.fd,bytes)!==n)return
        this.localAvatar='data:image/jpeg;base64,'+new util.Base64Helper().encodeToStringSync(new Uint8Array(bytes))
      } finally {fs.closeSync(f)}
    } catch {this.localAvatar=''}
  }
  private resetAvatar() {
    try {
      let path=this.avatarFile()
      if(fs.accessSync(path))fs.unlinkSync(path)
      this.localAvatar=''
      this.avatarFailed=false
    } catch {this.notice('未清除头像','请稍后重试')}
  }
  private async chooseAvatar() {
    try {
      let result=await new photoAccessHelper.PhotoViewPicker().select({MIMEType:photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,maxSelectNumber:1})
      if(!result.photoUris.length || !this.active) return
      let file=await fs.open(result.photoUris[0],fs.OpenMode.READ_ONLY)
      try {
        let src=image.createImageSource(file.fd)
        try {
          let px=await src.createPixelMap({desiredSize:{width:256,height:256}})
          let packer=image.createImagePacker()
          try {
            let bytes=await packer.packToData(px,{format:'image/jpeg',quality:85})
            let path=this.avatarFile()
            let dest=fs.openSync(path+'.new',fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
            try { if(fs.writeSync(dest.fd,bytes)!==bytes.byteLength) throw new Error() }
            finally {fs.closeSync(dest)}
            fs.renameSync(path+'.new',path)
            this.readAvatar()
            this.avatarFailed=false
          } finally {await packer.release();await px.release()}
        } finally {await src.release()}
      } finally {await fs.close(file)}
    } catch {this.notice('头像未更换','请选择可读取的本机图片。')}
  }
  @Builder
  avatarView() {
    if((this.localAvatar || this.cloudAvatar) && !this.avatarFailed) {
      Image(this.localAvatar || this.cloudAvatar).width(62).height(62).borderRadius(31).objectFit(ImageFit.Cover)
        .onError(()=>{this.avatarFailed=true})
    } else {
      Text(this.logged && this.nick ? this.nick.slice(0,1) : '骑').fontSize(25).fontColor(Color.White).fontWeight(FontWeight.Bold)
        .width(62).height(62).textAlign(TextAlign.Center).backgroundColor(this.themeColor()).borderRadius(31)
    }
  }
  async signIn() {
    if (this.syncing || !this.loginName.trim() || !this.secret) return
    this.syncing=true
    this.syncText='正在登录顽鹿…'
    let pass=this.secret
    let account=this.loginName.trim()
    try {
      await this.cloud.login(account,pass)
      if (!this.active) return
      try {autoFillManager.requestAutoSave(this.getUIContext())} catch {}
      this.secret=''
      this.logged=true
      this.keepSession()
      this.extraSync=''
      this.gender=''
      this.birth=''
      this.syncText='正在读取个人资料…'
      try { await this.cloud.userInfo() } catch {}
      if(!this.active || !this.logged) return
      this.syncText='正在连接官网路线库…'
      try {
        await this.website.login(account,pass)
        try { await this.website.userInfo() } catch {}
      } catch {}
      pass=''
      if(!this.active || !this.logged) return
      this.gender=this.website.sex || this.cloud.sex
      this.birth=this.website.birthday || this.cloud.birthday
      this.keepSession()
      this.cloudAvatar=this.website.avatar || this.cloud.avatar
      this.avatarFailed=false
      this.profileLocal=false
      this.loginName=''
      this.nick=this.website.nickname || this.cloud.nickname || this.nick
      this.stature=this.website.stature || this.cloud.stature || this.stature
      this.mass=this.website.mass || this.cloud.mass || this.mass
      this.persist()
      this.syncText='已登录，准备读取骑行记录…'
    } catch { this.syncText=this.cloud.diagnostic || '登录未完成，请稍后重试。' }
    finally { this.secret='';this.syncing=false }
    if (this.active && this.logged) await this.pull(false,true)
  }
  signOut() {
    try {this.vault.forget();this.vaultNotice=''} catch {this.vaultNotice='安全存储清理失败，请解锁后重试。'}
    this.cloudAvatar=''
    this.lastSync=''
    this.website.clear()
    this.extraSync=''
    this.gender=''
    this.birth=''
    this.cloud.clear()
    this.logged=false
    this.autoPull=false
    this.syncText=''
    this.secret=''
    this.loginName=''
    this.lastAuto=0
    this.persist()
  }
  async pull(auto: boolean, first:boolean=false) {
    let book=this.book
    if (!this.logged || this.syncing) return
    if (!book || !this.ready || this.saving) {
      this.syncText='已登录，本机存储暂未就绪，请稍后点同步骑行记录。'
      return
    }
    if (auto && (!this.autoPull || Date.now()-this.lastAuto < 60000)) return
    this.lastCheck=Date.now()
    this.lastAuto=Date.now()
    this.syncing=true
    let prefix=first?'已登录 · ':auto?'连接后同步 · ':''
    let saved=0
    let added: Ride[]=[]
    let received=new Set<string>()
    let skipped=0
    let seen=new Set<string>()
    let processed=0
    let repairs=0
    let keys=new Set<string>()
    for (let r of this.rides) keys.add(r.id)
    try {
      let pending:string[]=[]
      for (let page=1;page<=20;page++) {
        this.syncText=prefix+'正在读取第 '+page+' 页，已保存 '+saved+' 条…'
        let batch=await this.cloud.list(page)
        if (!this.active || !this.logged) return
        let before=received.size
        processed+=batch.length
        for (let activity of batch) {
          if (!activity) { skipped++; continue }
          let id=String(activity.id || activity.activity_id || '')
          if(id && !received.has(id) && /^[A-Za-z0-9_-]{1,100}$/.test(id)) pending.push('ol_'+id)
          if (id) received.add(id)
          if (id && keys.has('ol_'+id)) { seen.add('ol_'+id); continue }
          let r=summary(activity)
          if (!r && activity && repairs<6 && !auto) {
            if (id && !keys.has('ol_'+id)) {
              repairs++
              try {
                let detail=await this.cloud.detail(id)
                let full=detail.ridingRecord || detail
                full.id=id
                full.start_time=activity.start_time || activity.start_riding_time || activity.created_at || full.start_time
                full.name=activity.name || full.name
                full.distance_km=full.distance_km || activity.distance_km
                full.distance_m=full.distance_m || activity.total_distance || activity.totalDistance || activity.distance || activity.distance_m
                full.time_seconds=full.time_seconds || activity.total_time || activity.totalTime || activity.time || activity.duration || activity.duration_s || activity.time_seconds
                r=summary(full)
              } catch {
                if (this.cloud.expired || this.cloud.blocked || !this.active || !this.logged) throw new Error()
                repairs=6
              }
            }
          }
          if (!r || !validRide(r)) { skipped++;continue }
          seen.add(r.id)
          if (keys.has(r.id)) continue
          keys.add(r.id)
          added.push(r)
        }
        if (!this.active || !this.logged) return
        if (this.saving) { this.syncText=prefix+'本地写入中，请稍后重试。'; return }
        if (added.length) {
          this.cloud.diagnostic=''
          for (let item of added) book.putSync(item.id,JSON.stringify(item))
          await book.flush()
          this.rides=this.sortRides(this.rides.concat(added))
          this.listRevision++
          saved+=added.length
          added=[]
        }
        if (!batch.length || !this.cloud.more || (this.cloud.total>0 && received.size>=this.cloud.total) ||
          (received.size===before && before>0) || auto || processed>=1000) break
      }
      this.filterData(0)
      await this.enrich(pending.filter((id:string)=>keys.has(id)),auto)
      if(!this.active || !this.logged)return
      this.lastSync=new Date().toLocaleString()
      this.syncText=prefix+(first?'登录同步完成':'同步完成')+' · 新增 '+saved+' 条，已存在 '+(seen.size-saved)+' 条，跳过 '+skipped+' 条'+
        (processed>=1000 && this.cloud.more?'。已达单次同步上限。':'')
    } catch {
      let reason=this.cloud.diagnostic || '同步中断，请检查网络和本机可用空间'
      if(this.cloud.blocked) {
        this.pauseAuto()
        reason='云端同步受限，已关闭连接后自动同步。本机地图与 FIT 导入可正常使用。'+reason
      }
      if (this.cloud.expired) { this.signOut(); prefix='' }
      this.syncText=prefix+reason+(saved?'，已保存 '+saved+' 条':'')
    } finally { this.syncing=false }
  }
  @Builder
  accountView() {
    Column({space:14}) {
      Text(this.logged?'顽鹿账号已登录':'顽鹿运动 · 实验性接入').fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.tone.ink).width('100%')
      if(this.vaultNotice){
        this.hint(this.vaultNotice)
        if(!this.logged) {
          Button('清除已保存的会话').enabled(!this.syncing).onClick(()=>{this.signOut()})
        }
      }
      if (!this.logged) {
        this.hint('仅使用自己的账号。此功能使用非官方适配的顽鹿网页接口。点击登录会通过 HTTPS 向 u.onelap.cn 发送账号及密码摘要。登录返回的昵称、身高和体重将更新本机资料。会话令牌由鸿蒙安全存储保护。密码可由系统密码保险箱保存，应用不保存密码。登录后自动保存原始 FIT（含位置和健康数据）、骑行详情和我的路线。退出后本机仍会保留。同步还会通过 HTTPS 向 www.onelap.cn 提交相同账号和密码摘要，读取官网资料及路线。')
        TextInput({text:this.loginName,placeholder:'顽鹿账号'}).type(InputType.USER_NAME).enableAutoFill(true).enabled(!this.syncing).fontColor(this.tone.ink).backgroundColor(this.tone.bg)
          .height(48).maxLength(160).onChange((v:string)=>{this.loginName=v})
        TextInput({text:this.secret,placeholder:'顽鹿密码'}).type(InputType.Password).enableAutoFill(true).enabled(!this.syncing).showPasswordIcon(true)
          .fontColor(this.tone.ink).backgroundColor(this.tone.bg).height(48).maxLength(256).onChange((v:string)=>{this.secret=v})
        Button(this.syncing?'正在登录…':'登录并同步').width('100%').backgroundColor(this.themeColor()).enabled(!this.syncing && !!this.loginName.trim() && !!this.secret)
          .onClick(()=>{this.signIn()})
      } else {
        this.hint('自动同步骑行摘要、可用的 FIT 详情和官网路线。手动同步最多读取 20 页（约 1,000 条）。摘要加入本机列表，退出登录后仍保留。')
        Button(this.syncing?'同步中…':'立即同步').width('100%').enabled(!this.syncing && !this.saving).backgroundColor(this.themeColor()).onClick(()=>{this.refreshAll()})
        this.hint('前台定时同步 · 资料、骑行与新增路线。上传需手动确认。')
        Row({space:4}) {
          ForEach([0,5,15,30],(m:number)=>{
            Button(m?m+' 分钟':'关闭').fontSize(12).layoutWeight(1).padding(2)
              .backgroundColor(this.intervalMinutes===m?this.tone.blue:this.tone.soft)
              .fontColor(this.intervalMinutes===m?Color.White:this.tone.ink)
              .onClick(()=>{this.intervalMinutes=m;this.persist()})
          })
        }.width('100%')
        if(this.lastSync){this.hint('上次完成 · '+this.lastSync)}
        Row() {
          Text('连接码表后同步最近 50 条').fontColor(this.tone.ink).fontSize(15).layoutWeight(1)
          Toggle({type:ToggleType.Switch,isOn:this.autoPull}).selectedColor(this.tone.blue).onChange((v:boolean)=>{this.autoPull=v;this.persist()})
        }.width('100%')
        this.hint('连接后读取云端，不会从码表存储中提取文件。记录按云端 ID 去重。')
        Button('退出账号').enabled(!this.syncing).fontColor(this.tone.blue).backgroundColor(this.tone.soft).onClick(()=>{this.signOut()})
      }
      Button('复制顽鹿运动记录网址').width('100%').fontColor(this.tone.blue).backgroundColor(this.tone.soft)
        .onClick(()=>{
          pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,'https://u.onelap.cn/recordPage'))
            .then(()=>{this.notice('网址已复制','请在浏览器打开，登录同一账号后查看训练平台的「运动记录」。')})
            .catch(()=>{this.notice('运动记录网址','https://u.onelap.cn/recordPage')})
        })
      if(this.extraSync){this.hint(this.extraSync)}
      if (this.syncText) {
        Text(this.syncText).fontSize(14).lineHeight(22).fontColor(this.tone.ink).width('100%')
      }
    }.padding(18).backgroundColor(this.tone.card).borderRadius(22)
  }
  private hasOriginal(id:string):boolean {
    try { return fs.accessSync(this.extraPath(id)+'.fit') } catch { return false }
  }
  private original(id:string):ArrayBuffer {
    let f=fs.openSync(this.extraPath(id)+'.fit',fs.OpenMode.READ_ONLY)
    try {
      let size=fs.statSync(f.fd).size
      if(size<14 || size>8388608) throw new Error()
      let data=new ArrayBuffer(size)
      if(fs.readSync(f.fd,data)!==size) throw new Error()
      return data
    } finally {fs.closeSync(f)}
  }
  private saveOriginal(id:string,data:ArrayBuffer) {
    let path=this.extraPath(id)+'.fit'
    let f=fs.openSync(path+'.new',fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
    try {
      if(fs.writeSync(f.fd,data)!==data.byteLength) throw new Error()
    } finally {fs.closeSync(f)}
    fs.renameSync(path+'.new',path)
  }
  private async enrich(ids:string[],auto:boolean) {
    let complete=0
    let failed=0
    for(let id of ids) {
      if(!this.logged || !this.active) return
      try {
        if(!this.hasOriginal(id) || !fs.accessSync(this.extraPath(id))) {
          this.syncText='同步骑行详情 '+(complete+failed+1)+' / '+ids.length
          let data=this.hasOriginal(id)?this.original(id):await this.cloud.fit(id.slice(3))
          if(!this.logged || !this.active) return
          let d=fromFit(data).detail
          if(!d) throw new Error()
          if(!this.hasOriginal(id)) this.saveOriginal(id,data)
          this.storeDetail(id,d)
          if(this.current.id===id) this.detail=d
        }
        let info=JSON.parse(fs.readTextSync(this.extraPath(id))) as RideDetail
        let row=this.rides.find((v:Ride)=>v.id===id)
        if(row && (!info.analyzed || info.coast<0)) {
          this.syncText='读取训练分析 '+(complete+failed+1)+' / '+ids.length
          let values=await this.cloud.statistics(id.slice(3))
          if(!this.logged || !this.active) return
          analyze(info,values)
          this.storeDetail(id,info)
        }
        if(row && info.ascent>0 && info.ascent!==row.climb && this.book) {
          row.climb=info.ascent
          this.book.putSync(id,JSON.stringify(row))
          await this.book.flush()
          this.rides=this.rides.slice()
          this.listRevision++
        }
        if(this.current.id===id) this.detail=info
        complete++
      } catch {
        if(this.cloud.blocked || this.cloud.expired) throw new Error()
        failed++
      }
    }
    this.extraSync='原始 FIT 与分析 '+complete+' / '+ids.length+(failed?' · '+failed+' 条待补齐':'')
    if(auto || !this.logged || !this.active) return
    this.syncText='正在同步我的路线…'
    try {
      let roads=await this.website.roads()
      let folder=(this.getUIContext().getHostContext() as common.UIAbilityContext).filesDir
      let count=0
      for(let row of roads) {
        if(!this.logged || !this.active) return
        let item=new RouteData()
        let nid=String(row.nid || '')
        if(!/^[0-9]{1,16}$/.test(nid)) continue
        item.id='00'+nid
        item.name=String(row.name || '顽鹿路线').slice(0,80)
        try {
          let path=folder+'/route_'+item.id+'.json'
          let old:RouteData|undefined=fs.accessSync(path)?JSON.parse(fs.readTextSync(path)) as RouteData:undefined
          if(!old || !old.coordinateVersion) {
            if(old) {
              item.name=old.name
              item.favorite=old.favorite
            }
            let steps=await this.website.road(nid)
            for(let step of steps) {
              for(let point of step.path) {
                let pair=roadPoint(Number(point.lat),Number(point.lng))
                if(item.points[item.points.length-1]!==pair) item.points.push(pair)
                if(item.points.length>80000) throw new Error()
              }
            }
            if(!this.logged || !this.active) return
            writeRoute(folder,item)
          }
          count++
        } catch { if(this.website.blocked || this.website.expired) break }
      }
      this.extraSync+=' · 路线 '+count+' / '+roads.length
    } catch { this.extraSync+=' · 官网路线未同步' }
  }
  async fetchRideTrack() {
    if(this.syncing || !this.logged || !this.current.id.startsWith('ol_')) return
    let id=this.current.id
    this.syncing=true
    try {
      let data=await this.cloud.fit(id.slice(3))
      if(!this.active || this.current.id!==id || this.selected!=='ride' || !this.logged) return
      if(data.byteLength>8388608) throw new Error()
      let detail=fromFit(data).detail
      if(!detail) throw new Error()
      this.saveOriginal(id,data)
      this.storeDetail(id,detail)
      this.detail=detail
      this.section=0
      this.scroller.scrollTo({xOffset:0,yOffset:0})
      if(!this.hasMap()) this.notice('已保存骑行详情','该文件没有可绘制的 GPS 轨迹。')
    } catch {
      if(this.active && this.current.id===id && this.selected==='ride') {
        let reason=this.cloud.diagnostic || '请检查云端是否提供有效的骑行 FIT 文件，也可以从本地补充。'
        if(this.cloud.expired) this.signOut()
        this.notice('未能读取轨迹',reason)
      }
    } finally { this.syncing=false }
  }
  async exportFit() {
    if (this.syncing || (!this.logged && !this.hasOriginal(this.current.id)) || !this.current.id.startsWith('ol_')) return
    this.syncing=true
    let ride=this.current
    try {
      let bytes=this.hasOriginal(ride.id)?this.original(ride.id):await this.cloud.fit(ride.id.slice(3))
      if (!this.active) return
      let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      let uris=await new picker.DocumentViewPicker(ctx).save({newFileNames:['RideProbe-'+ride.date+'.fit']})
      if (!uris.length) return
      let f=await fs.open(uris[0],fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
      try { if ((await fs.write(f.fd,bytes))!==bytes.byteLength) throw new Error() }
      finally { await fs.close(f) }
      this.notice('已保存 FIT','文件可能包含位置、心率和设备标识，请妥善保管。')
    } catch {this.notice('未导出','请检查登录状态和记录是否有原始 FIT 文件。')}
    finally {this.syncing=false}
  }
  private loadRoute(data:RouteData) {
    this.routeId=data.id
    this.routeName=data.name
    this.favorite=data.favorite
    this.stops=data.stops || []
    this.routing=!data.points.length || this.stops.length>1
    this.modeStop=this.stops.length>1?2:0
    this.points=data.points.slice()
    this.reversePlan=false
    this.mapKey++
    this.updatePlan()
    if(this.selected!=='plan')this.go('plan')
  }
  private keepPlan(copy:boolean) {
    if(this.points.length<2) return
    try {
      let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      let data=new RouteData()
      data.id=copy || !this.routeId ? String(Date.now()) : this.routeId
      data.name=this.routeName.trim() || '骑行路线 '+day(new Date())
      data.favorite=copy?false:this.favorite
      data.stops=this.stops.slice()
      data.points=this.reversePlan?this.points.slice().reverse():this.points.slice()
      writeRoute(ctx.filesDir,data)
      this.routeId=data.id
      this.routeName=data.name
      this.favorite=data.favorite
      this.routeHint='已保存到「我的路线」。'
    } catch {this.routeHint='保存失败，请检查本机存储。'}
  }
  @Builder
  newRoute() {
    this.hint('可在离线地图逐点创建，或导入 GPX。已有轨迹的骑行记录也可转为路线。')
    Column() {
      this.line('地图创建','华为地图与本地路网',()=>{this.loadRoute(new RouteData())})
      this.line('导入路书文件','GPX',()=>{this.openPlan()})
      this.line('骑行记录转路线','选择记录',()=>{this.filterData(0);this.root(1)})
      this.line('网页端创建','复制官网网址',()=>{
        pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,'https://www.onelap.cn/'))
          .then(()=>{this.notice('网址已复制','在顽鹿官网的「我的路线」中管理网页路线。')})
          .catch(()=>{this.notice('官网网址','https://www.onelap.cn/')})
      })
    }.backgroundColor(this.tone.card).borderRadius(20)
    if(this.routeHint){Text(this.routeHint).fontColor(this.tone.muted)}
  }
  async openPlan() {
    if (this.loading) return
    this.loading=true
    this.routeHint=''
    try {
      let ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      let files=await new picker.DocumentViewPicker(ctx).select({maxSelectNumber:1,fileSuffixFilters:['GPX|.gpx']})
      if (!files.length) return
      let f=await fs.open(files[0],fs.OpenMode.READ_ONLY)
      try {
        let n=(await fs.stat(f.fd)).size
        if (n<=0 || n>8388608) throw new Error()
        let buf=new ArrayBuffer(n)
        if ((await fs.read(f.fd,buf))!==n) throw new Error()
        let pts=routePoints(util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf)))
        if(this.selected!=='newRoute' && this.selected!=='plan')return
        let data=new RouteData()
        data.points=pts
        data.name='GPX 路线 '+day(new Date())
        this.loadRoute(data)
      } finally {await fs.close(f)}
    } catch { this.routeHint='未导入，请检查 GPX 文件大小及路线坐标。' }
    finally { this.loading=false }
  }
  private async sendPlan(xml:string) {
    if(!this.logged || this.syncing || this.loading || this.saving) return
    this.syncing=true
    this.loading=true
    this.routeHint='正在上传 GPX…'
    try {
      await this.website.uploadRoute(xml)
      this.routeHint='官网已接收。请在顽鹿运动「我的路线」核对，再发送至码表。'
    } catch { this.routeHint='未确认上传。请先在顽鹿官网核对路线，避免重复提交。也可导出 GPX 手动导入。' }
    finally {this.syncing=false;this.loading=false}
  }
  private async sharePlan() {
    if(this.loading || this.points.length<2) return
    this.loading=true
    try {
      let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      let path=ctx.cacheDir+'/RideProbe-'+Date.now()+'.gpx'
      let file=await fs.open(path,fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
      try {
        let data=new util.TextEncoder().encodeInto(routeXml(this.points,this.reversePlan))
        if(await fs.write(file.fd,data.buffer)!==data.byteLength) throw new Error()
      } finally {await fs.close(file)}
      let utd=uniformTypeDescriptor.getUniformDataTypeByFilenameExtension('.gpx')
      let shared=new systemShare.SharedData({utd:utd || 'general.file',uri:fileUri.getUriFromPath(path),title:this.routeName || '骑行路线'})
      await new systemShare.ShareController(shared).show(ctx,{})
      this.routeHint='请在接收应用确认导入，再选择 C506 SE 下发。'
    } catch { this.routeHint='未完成分享，可先导出 GPX 再由顽鹿运动导入。' }
    finally {this.loading=false}
  }
  async savePlan() {
    if (this.points.length<2 || this.loading) return
    this.loading=true
    try {
      let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      let files=await new picker.DocumentViewPicker(ctx).save({newFileNames:[this.reversePlan?'RideProbe-return.gpx':'RideProbe-route.gpx']})
      if (!files.length) return
      let f=await fs.open(files[0],fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
      try {
        let bytes=new util.TextEncoder().encodeInto(routeXml(this.points,this.reversePlan))
        if ((await fs.write(f.fd,bytes.buffer))!==bytes.byteLength) throw new Error()
        this.routeHint='文件已保存。请在顽鹿运动中导入该 GPX，再发送给码表。'
      } finally {await fs.close(f)}
    } catch {this.routeHint='导出未完成，请检查文件位置。'}
    finally {this.loading=false}
  }
  updatePlan() {
    this.planSize=this.points.length
    this.planRevision++
    this.routeHint=''
  }
  useRideTrack() {
    let pts:string[]=[]
    for (let p of this.detail.samples) {
      if(Math.abs(p[0])<=85.05 && Math.abs(p[1])<=180) pts.push(p[0].toFixed(7)+','+p[1].toFixed(7))
    }
    if(pts.length<2) return
    this.routeId=''
    this.routeName=this.current.title
    this.favorite=false
    this.stops=[]
    this.routing=false
    this.points=pts
    this.reversePlan=false
    this.updatePlan()
    this.mapKey++
    this.go('plan')
  }
  @Builder
  planView() {
    TextInput({text:this.routeName,placeholder:'路线名称'}).maxLength(48).fontColor(this.tone.ink)
      .backgroundColor(this.tone.card).onChange((value:string)=>{this.routeName=value})
    if(this.routing) {
      Row({space:6}) {
        ForEach(['起点','终点','途经点'],(label:string,i:number)=>{
          Button(label).layoutWeight(1).fontSize(14).enabled(!this.loading && this.stops.length>=i)
            .backgroundColor(i===this.modeStop?this.tone.blue:this.tone.card)
            .fontColor(i===this.modeStop?Color.White:this.tone.ink).onClick(()=>{this.modeStop=i})
        })
      }.width('100%')
      this.hint('点地图或搜索定位后添加。起终点选好后，再点地图可插入途经点。青岛离线路网仅供规划，请核对通行限制。')
    } else {this.hint('原轨迹模式 · 新增点按直线连接。清空后可沿路规划。')}
    ForEach([this.mapKey],(key:number)=>{
      TrackMap({editing:true,revision:this.planRevision,readPlan:()=>planSamples(this.points,this.reversePlan),
        toggleFull:(v:Viewport | undefined)=>{this.expandMap(v)},addPoint:(p:string)=>{this.addMapPoint(p)}})
    },(key:number)=>String(key))
    Column({space:12}) {
      if(this.routing && this.stops.length>0) {
        ForEach(this.stops,(pt:string,i:number)=>{
          Row({space:8}) {
            Text(i===0?'起点':i===this.stops.length-1?'终点':'途经 '+i).fontColor(this.tone.blue).fontSize(14)
            Text(pt.split(',').map((n:string)=>Number(n).toFixed(5)).join('  ')).fontColor(this.tone.muted).fontSize(13).layoutWeight(1)
            Button('移除').height(30).fontSize(12).backgroundColor(this.tone.soft).fontColor(this.tone.blue)
              .enabled(!this.loading).onClick(()=>{let next=this.stops.slice();next.splice(i,1);this.recalculate(next)})
          }.width('100%')
        },(pt:string,i:number)=>String(i)+pt+this.stops.length)
      }
      Text(this.planSize+' 个路线点  ·  绿起红终').fontColor(this.tone.ink).width('100%')
      Row({space:6}) {
        Button(this.stops.length>2?'撤销途经点':'撤销末点').fontSize(14).layoutWeight(1).enabled(this.planSize>0 && !this.loading).onClick(()=>{
          if(this.routing) {
            let next=this.stops.slice()
            next.splice(next.length>2?next.length-2:next.length-1,1)
            this.recalculate(next)
            return
          }
          if(this.reversePlan) this.points.shift()
          else this.points.pop()
          this.updatePlan()
        })
        Button('反向').fontSize(14).layoutWeight(1).enabled(this.planSize>1 && !this.loading).onClick(()=>{
          if(this.routing){this.recalculate(this.stops.slice().reverse());return}
          this.reversePlan=!this.reversePlan
          this.updatePlan()
        })
        Button('清空').fontSize(14).layoutWeight(1).enabled(this.planSize>0 && !this.loading).onClick(()=>{
          this.getUIContext().showAlertDialog({title:'清空当前路线？',message:'请先导出需要保留的路线。',
            primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'清空',action:()=>{
              this.stops=[];this.modeStop=0;this.routing=true;this.points=[];this.reversePlan=false;this.updatePlan()
            }}})
        })
      }.width('100%')
      Button('导入 GPX').width('100%').backgroundColor(this.tone.soft).fontColor(this.tone.blue).enabled(!this.loading)
        .onClick(()=>{
          if(!this.planSize) { this.openPlan(); return }
          this.getUIContext().showAlertDialog({title:'导入并替换当前路线？',message:'请先导出需要保留的路线。',
            primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'继续',action:()=>{this.openPlan()}}})
        })
      Row({space:8}) {
        Button('保存路线').layoutWeight(1).enabled(this.planSize>1 && !this.loading).onClick(()=>{this.keepPlan(false)})
        Button('另存为新路线').layoutWeight(1).enabled(this.planSize>1 && !this.loading).onClick(()=>{this.keepPlan(true)})
      }.width('100%')
      if(this.logged) {
        Button('上传 GPX 到顽鹿').width('100%').enabled(this.planSize>1 && !this.loading && !this.syncing && !this.saving)
          .onClick(()=>{
            let xml=routeXml(this.points,this.reversePlan)
            this.getUIContext().showAlertDialog({title:'上传至顽鹿官网？',message:'将当前路线的全部坐标发送至已登录的顽鹿账号。请在顽鹿运动中核对后再发送到码表。',
              primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'上传',action:()=>{this.sendPlan(xml)}}})
          })
      }
      Button('分享 GPX 到其他应用').width('100%').enabled(this.planSize>1 && !this.loading).onClick(()=>{this.sharePlan()})
      Button('导出路线 GPX').backgroundColor(this.themeColor()).width('100%').enabled(this.planSize>1 && !this.loading).onClick(()=>{this.savePlan()})
      if (this.routeHint) {Text(this.routeHint).fontColor(this.tone.muted).fontSize(14)}
    }.padding(14).backgroundColor(this.tone.card).borderRadius(20)
    this.hint('请在退出前保存路线。规划点会吸附到附近道路。离线数据可能缺少临时封路和转弯限制。导出为单段坐标轨迹，不保留时间、海拔或提示点。请核对通行条件，再通过顽鹿运动导入并发送至 C506 SE。')
  }
  @Builder
  adjustView() {
    Column({space:14}) {
      this.heading('PES 后拨调节记录')
      this.hint('这里记录你在官方应用中完成的调整，仅保存本机备注。不会向电变发送调节或换挡指令。')
      TextInput({text:this.adjustNote,placeholder:'记录调整前后的位置或骑行感受'}).maxLength(160)
        .fontColor(this.tone.ink).backgroundColor(this.tone.bg).height(52).onChange((s:string)=>{this.adjustNote=s})
      Button('保存本机备注').backgroundColor(this.themeColor()).onClick(()=>{
        try {
          if (!this.local) throw new Error()
          this.local.putSync('pesMemo',this.adjustNote)
          this.local.flush().then(()=>{this.adjusted='已保存至本机'}).catch(()=>{this.adjusted='保存失败'})
        } catch {this.adjusted='保存失败'}
      })
      this.hint(this.adjusted)
    }.padding(18).backgroundColor(this.tone.card).borderRadius(20)
  }

  @State units: Unit[] = []
  @State devices: ble.ScanResult[] = []
  @State scanning: boolean = false
  @State status: string = '唤醒码表和电变，再扫描并逐台连接。'
  @State logs: string[] = []

  @State selected: string = ''
  scroller: Scroller = new Scroller()
  @State copyState: string = ''
  links: Map<string, Link> = new Map()
  saved?: preferences.Preferences
  timer: number = -1
  active: boolean = false
  aboutToAppear() {
    this.active = true
    this.loadApp()
    if(this.ready)this.restoreAccount()
    this.syncTimer=setInterval(()=>{this.checkTime();if(this.watchFolder)this.batchImport(true)},30000)
    try {
      this.saved = preferences.getPreferencesSync(this.getUIContext().getHostContext() as common.UIAbilityContext, { name: 'ride_devices' })
      let ids = this.saved.getSync('ids', [] as string[]) as string[]
      for (let id of ids) {
        let item = new Unit(id, this.saved.getSync(id, '') as string)
        item.remembered = true
        this.units.push(item)
      }
    } catch { this.status = '本地设备列表不可用，请重新扫描。' }
  }
  save() {
    let db = this.saved
    if (!db) return
    try {
      db.clearSync()
      let ids: string[] = []
      for (let u of this.units) {
        if (!u.remembered) continue
        ids.push(u.id)
        db.putSync(u.id, u.name)
      }
      if (ids.length > 0) db.putSync('ids', ids)
      db.flush().catch(() => { this.status = '设备列表保存失败' })
    } catch { this.status = '设备列表保存失败' }
  }
  log(u: Unit, message: string) {
    this.logs = this.logs.slice(-119).concat([new Date().toTimeString().slice(0, 8) + '  ' + family(u.name) + '  ' + message])
    this.copyState = ''
  }
  async copyLog() {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,
        'RideProbe 0.10.0\n' + this.logs.join('\n')))
      this.copyState = '已复制，可粘贴到聊天中'
    } catch { this.copyState = '请长按日志复制' }
  }
  found = (batch: ble.ScanResult[]) => {
    if (!this.scanning) return
    for (let item of batch) {
      let i = this.devices.findIndex((it: ble.ScanResult) => it.deviceId === item.deviceId)
      if (i < 0) this.devices.push(item)
      else if (item.deviceName) this.devices[i] = item
    }
  }
  stop() {
    clearTimeout(this.timer)
    if (this.scanning) {
      this.scanning = false
      try { ble.stopBLEScan() } catch {}
      try { ble.off('BLEDeviceFind', this.found) } catch {}
    }
  }
  aboutToDisappear() {
    this.active = false
    clearInterval(this.syncTimer)
    this.cloud.clear()
    this.website.clear()
    this.secret=''
    this.stop()
    for (let u of this.units) this.close(u, '已断开')
  }
  async permit(): Promise<boolean> {
    try {
      let ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      let grant = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx, ['ohos.permission.ACCESS_BLUETOOTH'])
      if (grant.authResults[0] === 0) return this.active
    } catch {}
    this.status = '请在系统设置中允许蓝牙访问。'
    return false
  }
  async scan() {
    if (!await this.permit() || this.selected !== 'scan') return
    this.stop()
    this.devices = []
    try {
      this.scanning = true
      ble.on('BLEDeviceFind', this.found)
      ble.startBLEScan([{}])
      this.status = '扫描中 · 请选择自己的设备'
      this.timer = setTimeout(() => {
        this.stop()
        this.status = '扫描结束，发现 ' + this.devices.length + ' 台设备。'
      }, 15000)
    } catch {
      this.stop()
      this.status = '扫描失败，请检查蓝牙开关。'
    }
  }
  close(u: Unit, reason: string) {
    let link = this.links.get(u.id)
    if (link) {
      this.links.delete(u.id)
      clearTimeout(link.timer)
      try { link.client.off('BLEConnectionStateChange') } catch {}
      try { link.client.off('BLECharacteristicChange') } catch {}
      try { link.client.disconnect() } catch {}
      try { link.client.close() } catch {}
    }
    clearTimeout(u.timeout)
    clearTimeout(u.stale)
    u.sampling=false
    u.gear='—'
    u.reader=new GearReader()
    u.calibration=u.reader.status
    u.online = false
    u.subscriptions = ''
    u.data04 = ''
    u.events = ''
    u.count05 = 0
    u.count06 = 0
    u.busy = false
    u.status = reason
    u.battery = '—'
    u.info = ''
    this.log(u, reason)
  }
  async connect(id: string, name: string) {
    if (!await this.permit()) return
    if (this.links.has(id)) {
      this.go(id)
      return
    }
    this.stop()
    this.status = '可继续选择下方设备，或重新扫描。'
    let index = this.units.findIndex((x: Unit) => x.id === id)
    if (index < 0) {
      index = this.units.length
      this.units.push(new Unit(id, name))
    }
    let u = this.units[index]
    this.go(id)
    if (name) u.name = name
    u.status = '正在连接…'
    u.busy = true
    u.details = ''
    try {
      let link = new Link(ble.createGattClientDevice(id))
      this.links.set(id, link)
      link.client.on('BLECharacteristicChange', (ch: ble.BLECharacteristic) => {
        if (this.links.get(id) !== link || !u.online) return
        let code = channel(shortId(ch.serviceUuid), shortId(ch.characteristicUuid))
        if (code === '电量') {
          let value = decode('2A19', ch.characteristicValue)
          if (value) u.battery = value
          this.log(u, value ? '收到电量通知' : '电量通知无效')
        } else if (code === '05' || code === '06') {
          if(family(u.name)==='PES 电变') {
            u.reader.observe(ch.characteristicValue,Date.now(),code)
            if(u.sampling) {
              if(u.reader.ready) {
                clearTimeout(u.timeout)
                u.reader.finish()
                u.sampling=false
              }
              u.calibration=u.reader.status
            }
            let display=u.reader.value(Date.now())
            if(u.gear!==display)u.gear=display
            clearTimeout(u.stale)
            if(display!=='—')u.stale=setTimeout(()=>{u.gear='—'},5000)
          }
          if (code === '05') u.count05++
          else u.count06++
          let line = new Date().toTimeString().slice(0, 8) + '  ' + code + '  ' + preview(ch.characteristicValue)
          u.events = [line].concat(u.events ? u.events.split('\n') : []).slice(0, 6).join('\n')
          this.log(u, code + ' 通知 ' + ch.characteristicValue.byteLength + ' B')
        }
      })
      link.client.on('BLEConnectionStateChange', (s: ble.BLEConnectionChangeState) => {
        if (this.links.get(id) !== link) return
        if (s.state === constant.ProfileConnectionState.STATE_CONNECTED && !u.online) {
          clearTimeout(link.timer)
          u.online = true
          u.remembered = true
          this.log(u, '已连接')
          this.save()
          this.read(u, link)
          if (family(u.name)==='C506 SE 码表') this.pull(true)
        } else if (s.state === constant.ProfileConnectionState.STATE_DISCONNECTED) {
          this.close(u, '连接断开，请唤醒设备或重新扫描')
        }
      })
      link.timer = setTimeout(() => {
        if (this.links.get(id) === link) this.close(u, '连接超时，请重新扫描')
      }, 20000)
      link.client.connect()
    } catch { this.close(u, '连接失败，请检查蓝牙及设备占用') }
  }
  async read(u: Unit, link: Link) {
    u.busy = true
    u.status = '已连接 · 正在读取'
    u.battery = '—'
    u.info = ''
    link.timer = setTimeout(() => {
      if (this.links.get(u.id) === link) this.close(u, '读取超时，请重连')
    }, 30000)
    try {
      let services = await link.client.getServices()
      if (this.links.get(u.id) !== link) return
      let lines: string[] = []
      let info: string[] = []
      let queue: ble.BLECharacteristic[] = []
      let notify: ble.BLECharacteristic[] = []
      for (let service of services) {
        let sid = shortId(service.serviceUuid)
        lines.push('服务  ' + sid)
        for (let ch of service.characteristics) {
          let key = shortId(ch.characteristicUuid)
          let props = flags(ch.properties)
          lines.push(key + ' · ' + props)
          if (allowed(sid, key) && ch.properties?.read !== false) queue.push(ch)
          let code = channel(sid, key)
          if (code === '04' && ch.properties?.read) queue.push(ch)
          if (code && code !== '04' && ch.properties?.notify) notify.push(ch)
          if (sid === '8CE5CC01-0A4D-11E9-AB14-D663BD873D93' && /^8CE5CC0[456]-/.test(key)) {
            this.log(u, key.slice(0, 8) + ' ' + props)
          }
        }
      }
      u.details = lines.join('\n')
      this.log(u, services.length + ' 项服务')
      let failed = 0
      u.data04 = ''
      for (let ch of queue) {
        let key = shortId(ch.characteristicUuid)
        try {
          let result = await link.client.readCharacteristicValue(ch)
          if (this.links.get(u.id) !== link) return
          if (channel(shortId(ch.serviceUuid), key) === '04') {
            u.data04 = '04  ' + preview(result.characteristicValue)
            this.log(u, '04 读取 ' + result.characteristicValue.byteLength + ' B')
            continue
          }
          let value = decode(key, result.characteristicValue)
          if (!value) {
            failed++
            this.log(u, key + ' 数据无效')
          } else {
            if (key === '2A19') u.battery = value
            else info.push(value)
            this.log(u, key + ' 读取成功')
          }
        } catch {
          if (this.links.get(u.id) !== link) return
          failed++
          this.log(u, key + ' 读取失败')
        }
      }
      u.info = info.join('\n')
      let states: string[] = []
      for (let ch of notify) {
        let code = channel(shortId(ch.serviceUuid), shortId(ch.characteristicUuid))
        if (!link.subscribed.has(code)) {
          try {
            await link.client.setCharacteristicChangeNotification(ch, true)
            if (this.links.get(u.id) !== link) return
            link.subscribed.add(code)
            this.log(u, code + ' 订阅成功')
          } catch {
            if (this.links.get(u.id) !== link) return
            this.log(u, code + ' 订阅失败')
          }
        }
        states.push(code + (link.subscribed.has(code) ? ' 已订阅' : ' 失败'))
      }
      u.subscriptions = states.join('  ·  ') || '无可订阅通道'
      u.status = '已连接 · ' + services.length + ' 项服务' + (failed ? ' · ' + failed + ' 项读取失败' : '')
    } catch {
      if (this.links.get(u.id) !== link) return
      u.status = '已连接 · 服务发现失败，请刷新'
      this.log(u, '服务发现失败')
    } finally {
      clearTimeout(link.timer)
      if (this.links.get(u.id) === link) u.busy = false
    }
  }
  @Provide tone: Palette = new Palette(false,0)
  @StorageLink('systemNight') @Watch('recolor') night: boolean = false
  @State currentTab: number = 0
  private tabWidth: number = 0
  private dragId: number = -1
  private dragX: number = 0
  private dragY: number = 0

  private trackBar(index: number, event: TouchEvent) {
    if (event.type === TouchType.Cancel || event.touches.length > 1) {
      this.dragId = -1
      return
    }
    if (!event.changedTouches.length) return
    let finger = event.changedTouches[0]
    if (event.type === TouchType.Down) {
      this.dragId = finger.id
      this.dragX = finger.x
      this.dragY = finger.y
    } else if (event.type === TouchType.Up && this.dragId === finger.id) {
      this.dragId = -1
      let distance = Math.abs(finger.x - this.dragX)
      if (distance < 8 || distance < Math.abs(finger.y - this.dragY)) return
      let target = dropTab(index, finger.x, this.tabWidth)
      if (target !== this.currentTab) this.nav.changeIndex(target)
    }
  }
  @State mode: number = 0
  @State accent: number = 0
  @State glass: number = 3

  @State miles: boolean = false
  @State nativeGlass: boolean = false
  @State period: number = 0
  @State listRevision: number = 0
  @State section: number = 0
  @State detail: RideDetail = new RideDetail()
  private pendingFit?:ArrayBuffer
  private pendingDetail?: RideDetail
  private dataScroll: Scroller = new Scroller()

  private extraPath(id:string):string {
    let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
    if (!/^[A-Za-z0-9_-]+$/.test(id)) throw new Error()
    return ctx.filesDir+'/activity_'+id+'.json'
  }
  private storeDetail(id:string, d:RideDetail) {
    let path=this.extraPath(id)
    let file=fs.openSync(path+'.new',fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
    try {
      let raw=JSON.stringify(d)
      if(fs.writeSync(file.fd,raw)!==raw.length) throw new Error()
    } finally { fs.closeSync(file) }
    fs.renameSync(path+'.new',path)
  }
  private openRide(r:Ride) {
    this.current=r
    this.section=0
    this.detail=new RideDetail()
    try {
      let path=this.extraPath(r.id)
      if(fs.accessSync(path)) this.detail=JSON.parse(fs.readTextSync(path)) as RideDetail
    } catch { this.notice('详情读取失败','仍可查看摘要或重新补充 FIT 文件。') }
    this.go('ride')
  }
  private filterData(n:number) {
    this.period=n
    this.listRevision++
  }
  @State rides: Ride[] = []
  @State current: Ride = { id:'', title:'', date:'', minutes:0, climb:0, km:0, note:'' }
  @State nick: string = ''
  @State stature: string = ''
  @State mass: string = ''
  @State goal: string = '100'
  @State fields: string[] = []
  @State error: string = ''
  @State saving: boolean = false
  @State loading: boolean = false
  @State ready: boolean = false
  local?: preferences.Preferences
  book?: preferences.Preferences
  routes: string[] = []
  recolor() {
    this.tone = new Palette(this.mode === 2 || (this.mode === 0 && this.night), this.accent)
    this.changeBars()
  }
  loadApp() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      try { this.nativeGlass = uiMaterial.isImmersiveMaterialSupported() } catch {}
    }
    try {
      let ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      let db = preferences.getPreferencesSync(ctx, { name: 'ride_profile' })
      this.local = db
      this.adjustNote=db.getSync('pesMemo','') as string
      this.mode = db.getSync('mode',0) as number
      this.accent = db.getSync('accent',0) as number
      this.glass = db.getSync('glass',2) as number
      this.miles = db.getSync('miles',false) as boolean
      this.nick = db.getSync('nick','') as string
      this.stature = db.getSync('stature','') as string
      this.mass = db.getSync('mass','') as string
      this.readAvatar()
      this.intervalMinutes=db.getSync('intervalMinutes',15) as number
      this.autoPull=db.getSync('autoPull',false) as boolean
      this.profileLocal=db.getSync('profileLocal',false) as boolean
      this.goal = db.getSync('goal','100') as string
      this.recolor()
      let book = preferences.getPreferencesSync(ctx, {name:'ride_log_v1'})
      this.book = book
      let records = book.getAllSync()
      let list: Ride[] = []
      for (let key of Object.keys(records)) {
        let record = JSON.parse(book.getSync(key,'') as string) as Ride
        if (record.id === key) list.push(record)
      }
      this.rides = this.sortRides(list)
      this.listRevision++
      this.ready = true
    } catch { this.notice('读取失败','无法打开本机数据，请重新启动应用。') }
  }
  sortRides(rows: Ride[]): Ride[] {
    return rows.sort((a: Ride, b: Ride) => b.date.localeCompare(a.date) || b.id.localeCompare(a.id))
  }
  notice(title: string, message: string) {
    this.getUIContext().showAlertDialog({title:title,message:message,confirm:{value:'知道了',action:()=>{}}})
  }
  persist() {
    this.recolor()
    let db = this.local
    try {
      if (!db) throw new Error()
      db.putSync('mode',this.mode)
      db.putSync('accent',this.accent)
      db.putSync('glass',this.glass)
      db.putSync('miles',this.miles)
      db.putSync('nick',this.nick)
      db.putSync('stature',this.stature)
      db.putSync('mass',this.mass)
      db.putSync('goal',this.goal)
      db.putSync('intervalMinutes',this.intervalMinutes)
      db.putSync('autoPull',this.autoPull)
      db.putSync('profileLocal',this.profileLocal)
      db.flush().catch(()=>{this.notice('保存失败','请检查本机可用空间。')})
    } catch { this.notice('保存失败','个人设置未写入本机。') }
  }
  async writeRide(r: Ride, remove: boolean) {
    if (this.syncing) { this.notice('同步进行中','请等待同步结束后重试。'); return }
    if (this.saving || !this.ready || !this.book) return
    this.saving = true
    try {
      if (!remove && this.pendingFit) this.saveOriginal(r.id,this.pendingFit)
      if (!remove && this.pendingDetail) this.storeDetail(r.id,this.pendingDetail)
      if (remove) {
        let path=this.extraPath(r.id)
        if (fs.accessSync(path)) fs.unlinkSync(path)
        for(let ext of ['.fit','.fit.new','.new']) { if(fs.accessSync(path+ext)) fs.unlinkSync(path+ext) }
        this.book.deleteSync(r.id)
      }
      else this.book.putSync(r.id,JSON.stringify(r))
      await this.book.flush()
      let rows = this.rides.filter((v: Ride) => v.id !== r.id)
      if (!remove) rows.push(r)
      this.rides = this.sortRides(rows)
      this.pendingFit=undefined
      this.pendingDetail=undefined
      this.filterData(0)
      this.root(1)
      setTimeout(()=>{ if(this.currentTab===1) this.dataScroll.scrollEdge(Edge.Top) },64)
    } catch { this.notice('保存失败','请检查可用存储空间后重试。') }
    finally { this.saving = false }
  }
  startForm(r?: Ride) {
    this.pendingFit=undefined
    this.pendingDetail=r?.detail
    this.current = r || {id:'',title:'骑行',date:day(new Date()),minutes:0,km:0,climb:0,note:''}
    this.fields = [this.current.title,this.current.date,r ? String(r.km) : '',r ? String(r.minutes) : '',String(this.current.climb),this.current.note]
    this.go('form')
  }
  @State private watchFolder:string=''
  @State private folderStatus:string=''
  private imported:Set<string>=new Set()
  private async chooseFolder() {
    if(this.saving || this.syncing || this.loading) return
    if(this.watchFolder) {
      this.watchFolder=''
      this.folderStatus='已停止读取文件夹'
      this.imported.clear()
      return
    }
    try {
      let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      let folders=await new picker.DocumentViewPicker(ctx).select({maxSelectNumber:1,selectMode:picker.DocumentSelectMode.FOLDER})
      if(folders.length && this.active) {
        this.watchFolder=folders[0]
        this.imported.clear()
        await this.batchImport(true)
      }
    } catch { this.folderStatus='系统不支持目录选择，请使用批量导入。' }
  }
  private async batchImport(watch:boolean=false) {
    let db=this.book
    if(!db || !this.ready || this.loading || this.syncing || this.saving)return
    this.saving=true
    let added=0,skipped=0,failed=0
    try {
      let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      let files:string[]=[]
      if(watch) {
        let folder=this.watchFolder
        if(!folder || !this.foreground)return
        let names=await fs.listFile(folder)
        for(let name of names) {
          if(!/^[^/\\]+\.fit$/i.test(name))continue
          let file=folder.replace(/\/$/,'')+'/'+encodeURIComponent(name)
          if(!this.imported.has(file)) files.push(file)
          if(files.length>=50)break
        }
        if(!files.length && !this.folderStatus) this.folderStatus='正在监测 · 未发现新 FIT'
      } else {
        files=await new picker.DocumentViewPicker(ctx).select({maxSelectNumber:50,fileSuffixFilters:['FIT|.fit']})
      }
      if(!files.length)return
      for(let uri of files) {
        if(!this.active || (watch && !this.foreground)) break
        try {
          let f=await fs.open(uri,fs.OpenMode.READ_ONLY)
          let bytes:ArrayBuffer
          try {
            let size=(await fs.stat(f.fd)).size
            if(size<14 || size>8388608)throw new Error()
            bytes=new ArrayBuffer(size)
            if(await fs.read(f.fd,bytes)!==size) throw new Error()
          } finally {await fs.close(f)}
          let fit=fromFit(bytes)
          let d=fit.detail
          if(!d || !validRide(fit))throw new Error()
          let id='fit_'+String(d.started)
          if(this.rides.some((r:Ride)=>r.id===id || (r.date===fit.date && Math.abs(r.km-fit.km)<0.02 && Math.abs(r.minutes-fit.minutes)<0.05))) {
            skipped++
            if(watch)this.imported.add(uri)
            continue
          }
          let row:Ride={id:id,title:fit.title,date:fit.date,km:fit.km,minutes:fit.minutes,climb:fit.climb,note:''}
          this.storeDetail(id,d)
          this.saveOriginal(id,bytes)
          db.putSync(id,JSON.stringify(row))
          this.rides=this.rides.concat([row])
          if(watch)this.imported.add(uri)
          added++
        } catch {failed++}
      }
      await db.flush()
      this.rides=this.sortRides(this.rides.slice())
      this.filterData(0)
      if(watch) {
        this.folderStatus='正在监测 · 本批新增 '+added+'，重复 '+skipped+'，读取失败 '+failed
        if(failed && !added && !skipped) {
          this.folderStatus='无法读取所选目录内的 FIT，已停止。请尝试批量导入。'
          this.watchFolder=''
        }
        return
      }
      this.notice('码表记录导入','新增 '+added+' 条，疑似重复 '+skipped+' 条，失败 '+failed+' 条。原件仅保存在本机。')
    } catch {
      if(watch){this.watchFolder='';this.folderStatus='目录不可用，已停止监测。请重新选择或使用批量导入。';return}
      this.notice('未完成导入','请检查文件访问权限和本机空间。')}
    finally {this.saving=false}
  }
  async pickTrack(fit:boolean=false,patch:boolean=false) {
    if (this.loading) return
    this.loading = true
    try {
      let ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      let originalId=this.current.id
      let pick = new picker.DocumentViewPicker(ctx)
      let uris = await pick.select({maxSelectNumber:1,fileSuffixFilters:fit?['FIT|.fit']:['GPX|.gpx']})
      if (!uris.length || ((patch ? this.selected!=='ride' : this.selected !== 'add' && this.selected !== 'sync'))) return
      let file = await fs.open(uris[0],fs.OpenMode.READ_ONLY)
      let source:ArrayBuffer|undefined=undefined
      let parsed: Ride | undefined = undefined
      try {
        let size = (await fs.stat(file.fd)).size
        if (size > 8388608 || size <= 0) throw new Error()
        let data = new ArrayBuffer(size)
        let n = await fs.read(file.fd,data)
        if (n !== size) throw new Error()
        if(fit) source=data
        parsed = fit ? fromFit(data) : fromGpx(util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(data)))
      } finally { await fs.close(file) }
      if ((patch ? this.selected!=='ride' : this.selected !== 'add' && this.selected !== 'sync')) return
      if (!parsed) return
      let r = parsed
      if (patch) {
        if (originalId!==this.current.id || !r.detail) return
        if (r.date!==this.current.date || Math.abs(r.km-this.current.km)>0.1 || Math.abs(r.minutes-this.current.minutes)>1) {
          this.notice('文件不匹配','请选择同一天、里程与时长相符的原始骑行文件。')
          return
        }
        if(source && !originalId.startsWith('ol_')) this.saveOriginal(originalId,source)
        this.storeDetail(originalId,r.detail)
        this.detail=r.detail
        this.section=0
        this.notice('已补充详情','原记录的名称、备注和统计保持不变。')
        return
      }
      this.startForm(r)
      this.pendingFit=source
      if (this.rides.some((v: Ride)=>v.date===r.date && v.km===r.km && v.minutes===r.minutes)) {
        this.error = '已有同日、同里程、同时长记录，请确认是否重复。'
      }
    } catch { if(patch) {this.notice('补充失败','请检查 FIT 文件及本机存储空间。');return}
      this.error = fit ? '请选择 8 MB 以内、校验完整且含骑行摘要的 FIT。' : '请选择 8 MB 以内、包含时间和坐标的 GPX。' }
    finally { this.loading = false }
  }
  private async sendRide(id:string) {
    if(!this.logged || this.syncing || !this.local || id.startsWith('ol_')) return
    this.syncing=true
    try {
      let data=this.original(id)
      let r=fromFit(data)
      if(this.local.getSync('sent_'+id,false) || this.rides.some((v:Ride)=>v.id.startsWith('ol_') && v.date===r.date && Math.abs(v.km-r.km)<0.02)) {
        this.notice('可能重复','该记录已上传或云端有同日同里程的骑行，已停止上传。')
        return
      }
      await this.cloud.uploadFit(data)
      this.local.putSync('sent_'+id,true)
      await this.local.flush()
      this.notice('平台已接收','请在训练平台核对处理结果。')
    } catch { this.notice('未确认上传','请先到顽鹿训练平台检查是否已收到，避免重复提交。') }
    finally { this.syncing=false }
  }
  private async pushProfile(f:string[]) {
    if(this.syncing || !this.logged || this.saving) return
    this.syncing=true
    try {
      await this.website.updateProfile(f[0].trim(),Number(f[1]),Number(f[2]),f[4])
      this.profileLocal=false
      this.nick=this.website.nickname
      this.stature=this.website.stature
      this.mass=this.website.mass
      this.birth=this.website.birthday
      this.goal=f[3]
      this.persist()
      if(this.selected==='profile')this.back()
      this.notice('资料已同步','已回读官网资料并核对。')
    } catch {this.notice('资料更新未确认','请核对官网资料及身高、体重范围。未自动重试。')}
    finally {this.syncing=false}
  }
  submit(cloudWrite:boolean=false) {
    let f = this.fields
    if (this.selected === 'profile') {
      if (!f[0].trim() || (f[1] && !(Number(f[1]) >= 50 && Number(f[1]) <= 260)) ||
        (f[2] && !(Number(f[2]) >= 10 && Number(f[2]) <= 500)) || !(Number(f[3]) > 0 && Number(f[3]) <= 50000)) {
        this.error = '请填写昵称和月目标，并检查身高、体重是否合理。'
        return
      }
      if(cloudWrite) {
        let date=new Date(f[4]+'T12:00:00')
        if(!this.logged || !(Number(f[1])>=50 && Number(f[1])<=230 && Number(f[2])>=30 && Number(f[2])<=200) ||
          !Number.isFinite(date.getTime()) || day(date)!==f[4] || f[4]>day(new Date())) {
          this.error='请核对生日、身高（50–230 cm）和体重（30–200 kg）'
          return
        }
        let draft=f.slice()
        this.getUIContext().showAlertDialog({title:'同步到顽鹿官网？',message:'更新昵称、身高、体重和生日。月目标仅保存在本机。',
          primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'同步',action:()=>{this.pushProfile(draft)}}})
        return
      }
      this.profileLocal=true
      this.nick = f[0].trim()
      this.stature = f[1].trim()
      this.mass = f[2].trim()
      this.goal = f[3]
      this.persist()
      this.back()
      return
    }
    let r: Ride = { id:this.current.id || String(Date.now()),title:f[0].trim(),date:f[1].trim(),km:Number(f[2]),minutes:Number(f[3]),climb:Number(f[4]),note:f[5].trim() }
    if (!validRide(r)) {
      this.error = '请检查标题、日期、正数里程和时长。爬升请填非负整数。'
      return
    }
    this.writeRide(r,false)
  }
  root(index: number) {
    this.stop()
    this.routes = []
    this.nav.changeIndex(index)
    this.currentTab = index
    this.selected = ''
    this.error = ''
  }
  go(id: string) {
    this.stop()
    if (id === '') { this.root(this.currentTab); return }
    if (id !== this.selected) this.routes.push(this.selected)
    this.error = ''
    this.selected = id
    if (this.selected) { setTimeout(()=>{if(this.selected)this.scroller.scrollTo({xOffset:0,yOffset:0})},32) }
  }
  back() {
    if (this.saving) return
    if (this.selected==='account') this.secret=''
    this.stop()
    this.error = ''
    this.selected = this.routes.pop() || ''
    if (this.selected) { setTimeout(()=>{if(this.selected)this.scroller.scrollTo({xOffset:0,yOffset:0})},32) }
  }
  onBackPress(): boolean {
    if(this.fullMap){this.fullMap=false;return true}
    if (!this.selected) return false
    this.back()
    return true
  }
  dist(km: number): string { return (km * (this.miles ? 0.621371192 : 1)).toFixed(2) }
  unit(): string { return this.miles ? 'mi' : 'km' }
  themeColor(): string { return new Palette(false,this.accent).blue }
  activeTitle(): string {
    if (!this.selected) return ['首页','骑行数据','我的'][this.currentTab]
    if (this.selected==='shelf') return '我的路线'
    if (this.selected==='newRoute') return '新建路线'
    if (this.selected==='plan') return '编辑路线'
    if (this.selected==='adjust') return '调节记录'
    let keys = ['settings','profile','account','about','privacy','add','form','ride','sync','help']
    let titles = ['软件设置','个人资料','账号与登录','关于骑行助手','隐私与存储','添加骑行','骑行记录','骑行详情','数据同步','使用帮助']
    let i = keys.indexOf(this.selected)
    return i >= 0 ? titles[i] : this.pageTitle()
  }
  pageTitle(): string {
    if (!this.selected) return '我的设备'
    if (this.selected === 'scan') return '添加设备'
    if (this.selected === 'logs') return '连接日志'
    let u = this.units.find((item: Unit) => item.id === this.selected)
    if (!u) return '设备详情'
    let type = family(u.name)
    return type === 'PES 电变' ? '电变设置' : type === 'C506 SE 码表' ? '码表设置' : '设备详情'
  }

  @Builder
  heading(label: string) {
    Text(label).fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.tone.ink).width('100%')
  }
  @Builder
  hint(label: string) {
    Text(label).fontSize(14).lineHeight(22).fontColor(this.tone.muted).width('100%')
  }
  iconFor(label:string):Resource {
    if (label.includes('资料') || label.includes('登录')) return $r('app.media.navme')
    if (label.includes('设备') || label.includes('路线')) return $r('app.media.navhome')
    if (label.includes('数据') || label.includes('同步') || label.includes('导入')) return $r('app.media.navdata')
    return $r('app.media.settings')
  }
  @Builder
  line(label: string, value: string, action: () => void) {
    Row({space:10}) {
      Image(this.iconFor(label)).width(18).height(18).fillColor(this.tone.ink)
      Text(label).fontColor(this.tone.ink).fontSize(16).layoutWeight(1)
      Text(value).fontColor(this.tone.muted).fontSize(14).maxLines(1)
      Text('›').fontSize(23).fontColor(this.tone.muted)
    }.padding({left:16,right:16}).height(54).width('100%').onClick(action)
    Divider().color(this.tone.dark?'#16FFFFFF':'#09000000').margin({left:44,right:16})
  }
  @Builder
  metric(label: string, v: string) {
    Column({space:6}) {
      Text(v).fontColor(this.tone.ink).fontSize(18).fontWeight(FontWeight.Bold).maxLines(1)
        .minFontSize(11).maxFontSize(18)
      Text(label).fontColor(this.tone.muted).fontSize(12)
    }.layoutWeight(1)
  }
  @Builder
  hero(total: Stats, label: string) {
    Stack({alignContent:Alignment.Start}) {
      Image($r('app.media.ridge')).width('100%').height(148).objectFit(ImageFit.Cover)
      Column({space:9}) {
        Text(label + '  /  ' + this.unit()).fontSize(14).fontColor('#ECFFFFFF')
        Text(this.dist(total.km)).fontSize(40).fontWeight(FontWeight.Bold).fontColor(Color.White)
        Text(duration(total.minutes) + '   ·   爬升 ' + total.climb + ' m').fontColor(Color.White).fontSize(14)
      }.alignItems(HorizontalAlign.Start).padding(20)
    }.width('100%').borderRadius(24).clip(true).linearGradient({angle:120,colors:[[this.themeColor(),0],['#172E53',1]]})
  }
  @Builder
  goalBar(km: number) {
    Column({space:12}) {
      Row() {
        Text('本月目标').fontColor(this.tone.ink).fontWeight(FontWeight.Medium).layoutWeight(1)
        Text(this.dist(km) + ' / ' + this.dist(Number(this.goal)) + ' ' + this.unit()).fontColor(this.tone.blue).fontSize(13)
      }.width('100%')
      Progress({value:Math.min(100,km*100/Number(this.goal)),total:100,type:ProgressType.Linear})
        .color(this.tone.blue).backgroundColor(this.tone.soft).width('100%').style({strokeWidth:8})
    }.padding(18).backgroundColor(this.tone.card).borderRadius(20).onClick(()=>{this.editProfile()})
  }
  @Builder
  statsPanel(rows: Ride[], totals: Stats) {
    this.hero(totals, ['累计里程','本周里程','本月里程','年度里程'][this.period])
    Row() {
      this.metric('骑行次数', String(rows.length))
      this.metric('均速 ' + this.unit() + '/h', this.dist(totals.speed))
      this.metric('最远 ' + this.unit(),this.dist(totals.longest))
    }.width('100%').padding(18).backgroundColor(this.tone.card).borderRadius(20)
    this.heading('骑行记录')
    if (!rows.length) {
      Column({space:12}) {
        Text('暂无骑行记录').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.tone.ink)
        Text('手动补录或导入 FIT、GPX 文件').fontColor(this.tone.muted).fontSize(14)
        Button('添加骑行').backgroundColor(this.themeColor()).onClick(()=>{this.go('add')})
      }.width('100%').padding(28).backgroundColor(this.tone.card).borderRadius(22)
    }
    ForEach(rows, (r: Ride) => {
      Column({space:10}) {
        Row({space:8}) {
          Text(r.title).fontColor(this.tone.ink).fontSize(17).fontWeight(FontWeight.Bold).layoutWeight(1).maxLines(1)
          Text(r.date + '   ›').fontSize(13).fontColor(this.tone.muted)
        }.width('100%')
        Text(this.dist(r.km) + ' ' + this.unit()).fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.tone.blue)
        Text(duration(r.minutes) + '    ·    ' + this.dist(r.km * 60 / r.minutes) + ' ' + this.unit() + '/h    ·    ↑ ' + r.climb + ' m')
          .fontColor(this.tone.muted).fontSize(13)
      }.alignItems(HorizontalAlign.Start).width('100%').padding(17).backgroundColor(this.tone.card).borderRadius(20)
        .onClick(()=>{this.openRide(r)})
    },(r: Ride)=>r.id)
  }
  @Builder
  choices(items: string[], index: number, change: (n:number)=>void) {
    Row({space:3}) {
      ForEach(items,(label:string,i:number)=>{
        Text(label).fontSize(14).height(36).layoutWeight(1).textAlign(TextAlign.Center)
          .fontColor(index===i ? Color.White : this.tone.muted).borderRadius(18)
          .backgroundColor(index===i ? this.themeColor() : Color.Transparent)
          .onClick(()=>{ change(i) })
      },(label:string)=>label+index)
    }.padding(4).width('100%').backgroundColor(this.tone.card).borderRadius(24)
  }
  @Builder
  dataView() {
    Row({space:3}) {
      ForEach(['全部','本周','本月','本年'],(label:string,i:number)=>{
        Button(label).height(38).layoutWeight(1).fontSize(14)
          .fontColor(this.period===i?Color.White:this.tone.muted)
          .backgroundColor(this.period===i?this.themeColor():Color.Transparent)
          .onClick(()=>{this.filterData(i)})
      },(label:string)=>label)
    }.padding(4).width('100%').backgroundColor(this.tone.card).borderRadius(24)
    ForEach([String(this.listRevision)+'-'+this.period+'-'+this.miles],(revision:string)=>{
      this.periodStats(filterPeriod(this.rides,this.period,new Date()))
    },(key:string)=>key)
  }
  @Builder
  periodStats(rows:Ride[]) {
    this.statsPanel(rows,new Stats(rows))
  }
  private recorded(n:number):string { return n>0?String(n):'—' }
  private hasMap():boolean {
    return this.detail.samples.filter((p:number[])=>Math.abs(p[0])<=85.05 && Math.abs(p[1])<=180).length>1
  }
  private best():string[] {
    let result:string[]=[]
    let prev=this.rides.filter((r:Ride)=>r.id!==this.current.id && r.date<=this.current.date)
    if(!prev.length) return result
    if(prev.every((r:Ride)=>r.km<this.current.km)) result.push('最远里程   '+this.dist(this.current.km)+' '+this.unit())
    if(prev.every((r:Ride)=>r.minutes<this.current.minutes)) result.push('最长骑行   '+clockTime(this.current.minutes*60))
    if(prev.every((r:Ride)=>r.climb<this.current.climb)) result.push('最高爬升   '+this.current.climb+' m')
    if(prev.every((r:Ride)=>r.km/r.minutes<this.current.km/this.current.minutes)) result.push('最快均速   '+this.dist(this.detail.average || this.current.km*60/this.current.minutes)+' '+this.unit()+'/h')
    return result
  }
  @Builder
  overview() {
    if(this.hasMap()) {
      TrackMap({samples:this.detail.samples,toggleFull:(v:Viewport | undefined)=>{this.expandMap(v)}})
      Button('用这条轨迹制作路线').width('100%').backgroundColor(this.tone.card).fontColor(this.tone.blue)
        .onClick(()=>{
          if(!this.planSize) { this.useRideTrack();return }
          this.getUIContext().showAlertDialog({title:'替换当前路线？',message:'使用本次骑行的采样轨迹创建新路线。',
            primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'替换',action:()=>{this.useRideTrack()}}})
        })
      this.hint('速度由慢到快   蓝 · 绿 · 橙 · 红   /   无速度时为蓝色')
    }
    Column({space:17}) {
      Row() {
        Column({space:6}) {
          Text(this.nick || '骑行者').fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.tone.ink).maxLines(1)
          Text(this.current.date+(this.detail.started?'  '+new Date(this.detail.started).toTimeString().slice(0,5):''))
            .fontSize(12).fontColor(this.tone.muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text(this.dist(this.current.km)).fontSize(32).fontWeight(FontWeight.Bold).fontColor(this.tone.ink)
        Text(' '+this.unit()).fontColor(this.tone.muted)
      }.width('100%')
      Divider().color(this.tone.soft)
      Row() {
        this.metric('最高速度 '+this.unit()+'/h',this.detail.topSpeed?this.dist(this.detail.topSpeed):'—')
        this.metric('骑行时长',this.detail.coast>=0?clockTime(this.detail.elapsed-this.detail.coast):clockTime(this.current.minutes*60))
        this.metric('消耗 kcal',this.recorded(this.detail.calories))
      }.width('100%')
      Row() {
        this.metric('均速 '+this.unit()+'/h',this.dist(this.detail.average || this.current.km*60/this.current.minutes))
        this.metric('总时长',this.detail.elapsed?clockTime(this.detail.elapsed):'—')
        this.metric('爬升 m',String(this.current.climb))
      }.width('100%')
      Row() {
        this.metric('平均功率 AP · W',this.detail.analyzed?String(Math.round(this.detail.watts)):this.recorded(this.detail.watts))
        this.metric('平均心率 bpm',this.recorded(this.detail.hr))
        this.metric('平均踏频 rpm',this.detail.analyzed?String(Math.round(this.detail.cadence)):this.recorded(this.detail.cadence))
      }.width('100%')
    }.padding(16).width('100%').backgroundColor(this.tone.card).borderRadius(20)
    if(this.detail.analyzed) {
      Column({space:16}) {
        this.heading('行程与训练负荷')
        Row() {
          this.metric('滑行时长',this.detail.coast>=0?clockTime(this.detail.coast):'—')
          this.metric('滑行占比',this.detail.coast>=0 && this.detail.elapsed?Math.round(this.detail.coast*100/this.detail.elapsed)+'%':'—')
          this.metric('计时时长',this.detail.timer?clockTime(this.detail.timer):'—')
        }.width('100%')
        Row() {
          this.metric('负荷 TSS',this.detail.stress>=0?String(Math.round(this.detail.stress)):'—')
          this.metric('强度 IF',this.detail.intensity>=0?this.detail.intensity.toFixed(2):'—')
          this.metric('做功 kJ',this.detail.work>=0?String(Math.round(this.detail.work)):'—')
        }.width('100%')
        Row() {
          this.metric('NP · W',String(Math.round(this.detail.powerNP)))
          this.metric('FTP · W',this.recorded(this.detail.ftp))
          this.metric('效率 W/bpm',this.detail.hr?(this.detail.powerNP/this.detail.hr).toFixed(2):'—')
        }.width('100%')
        this.hint('骑行时长按总时长减滑行统计。没有传感器采样时，平台功率统计可能为 0。')
      }.padding(16).width('100%').backgroundColor(this.tone.card).borderRadius(20)
    }
    if(this.best().length) {
      Column({space:14}) {
        this.heading('本次最佳')
        ForEach(this.best(),(label:string)=>{
          Text('↑   '+label).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.tone.blue).width('100%')
        },(label:string)=>label)
        this.hint('与本机截至当日的其他骑行记录比较')
      }.padding(18).width('100%').backgroundColor(this.tone.card).borderRadius(20)
    }
  }
  @Builder
  chart(name:string,values:number[],color:string) {
    if(values.length>=2) {
      Column({space:10}) {
        this.heading(name)
        SparkLine({values:values,color:color})
        this.hint('最低 '+Math.min(...values).toFixed(1)+'    ·    最高 '+Math.max(...values).toFixed(1))
      }.width('100%').padding(16).backgroundColor(this.tone.card).borderRadius(18)
    }
  }
  @Builder
  rideView() {
    this.heading(this.current.title)
    Row({space:2}) {
      ForEach(['概览','详情','图表','计圈'],(title:string,i:number)=>{
        Button(title).fontSize(14).height(36).layoutWeight(1)
          .fontColor(this.section===i?Color.White:this.tone.muted)
          .backgroundColor(this.section===i?this.themeColor():Color.Transparent)
          .onClick(()=>{this.section=i})
      },(title:string)=>title)
    }.padding(4).width('100%').backgroundColor(this.tone.card).borderRadius(22)
    if(this.section===0) {
      this.overview()
      if (this.current.note) { this.hint(this.current.note) }
    } else if(this.section===1) {
      Column({space:18}) {
        this.heading('速度与海拔')
        Row() {
          this.metric('里程 '+this.unit(),this.dist(this.current.km))
          this.metric('爬升 m',String(this.current.climb))
          this.metric('下降 m',this.recorded(this.detail.descent))
        }.width('100%')
        Row() {
          this.metric('均速 '+this.unit()+'/h',this.dist(this.detail.average || this.current.km*60/this.current.minutes))
          this.metric('最高 '+this.unit()+'/h',this.detail.topSpeed?this.dist(this.detail.topSpeed):'—')
          this.metric('暂停时间',this.detail.elapsed?clockTime(Math.max(0,this.detail.elapsed-(this.detail.timer || this.current.minutes*60))):'—')
        }.width('100%')
        this.heading('心率与踏频')
        Row() {
          this.metric('平均心率 bpm',this.recorded(this.detail.hr))
          this.metric('最大心率 bpm',this.recorded(this.detail.maxHr))
        }.width('100%')
        Row() {
          this.metric('平均踏频 rpm',this.detail.analyzed?String(Math.round(this.detail.cadence)):this.recorded(this.detail.cadence))
          this.metric('最大踏频 rpm',this.recorded(this.detail.maxCadence))
        }.width('100%')
        this.heading('功率')
        Row() {
          this.metric('平均 W',this.recorded(this.detail.watts))
          this.metric('最大 W',this.recorded(this.detail.maxWatts))
          this.metric('标准化 W',this.recorded(this.detail.powerNP))
        }.width('100%')
        this.hint('— 表示未取得该指标。旧版摘要可用原 FIT 文件补充。')
      }.padding(16).width('100%').backgroundColor(this.tone.card).borderRadius(20)
    } else if(this.section===2) {
      if (this.detail.samples.some((p:number[])=>p[2]>=0 || p[3]>-9999 || p[4]>0 || p[5]>0 || p[6]>0)) {
        this.hint('按采样顺序展示，跳过无效点，曲线范围以采样值为准。')
        this.chart('速度 · '+this.unit()+'/h',series(this.detail.samples,2,this.miles),'#1B88EE')
        this.chart('海拔 · m',series(this.detail.samples,3),'#08A783')
        this.chart('心率 · bpm',series(this.detail.samples,4),'#E24B5F')
        this.chart('踏频 · rpm',series(this.detail.samples,5),'#F09830')
        this.chart('功率 · W',series(this.detail.samples,6),'#8964E8')
      } else { this.hint('暂无曲线数据，可用原 FIT 文件补充。') }
    } else {
      if(!this.detail.laps.length) { this.hint('本次记录没有可用的计圈数据。') }
      ForEach(this.detail.laps,(lap:Lap,i:number)=>{
        Column({space:10}) {
          this.heading('第 '+(i+1)+' 圈   ·   '+this.dist(lap.km)+' '+this.unit())
          this.hint(clockTime(lap.seconds)+'   ·   '+this.dist(lap.km*3600/lap.seconds)+' '+this.unit()+'/h')
          this.hint('心率 '+this.recorded(lap.hr)+' bpm    ·    功率 '+this.recorded(lap.watts)+' W')
        }.padding(16).backgroundColor(this.tone.card).borderRadius(18).width('100%')
      },(lap:Lap,i:number)=>String(i))
    }
    if (!this.detail.started) {
      Button('补充 FIT 详情').width('100%').fontColor(this.tone.blue).backgroundColor(this.tone.card)
        .enabled(!this.loading).onClick(()=>{this.pickTrack(true,true)})
    }
    if (this.current.id.startsWith('ol_')) {
      if(!this.detail.started && this.logged) {
        Button('从云端加载轨迹与指标').width('100%').backgroundColor(this.themeColor()).enabled(!this.syncing)
          .onClick(()=>{this.fetchRideTrack()})
        this.hint('读取这条记录的 FIT，在本机保存采样坐标和运动指标。')
      }
      Button(this.hasOriginal(this.current.id)?'导出本机原始 FIT':this.logged?'导出云端原始 FIT':'登录后导出 FIT').width('100%').fontColor(this.tone.blue)
        .backgroundColor(this.tone.card).enabled(!this.syncing).onClick(()=>{if(this.logged || this.hasOriginal(this.current.id))this.exportFit();else this.go('account')})
      this.hint('导出的原始文件可能包含位置或心率数据。本机编辑和删除不会修改云端记录。')
    }
    if(!this.current.id.startsWith('ol_') && this.hasOriginal(this.current.id)) {
      Button(this.logged?'上传原始 FIT 到顽鹿':'登录后上传 FIT').width('100%').enabled(!this.syncing)
        .onClick(()=>{
          if(!this.logged){this.go('account');return}
          let id=this.current.id
          this.getUIContext().showAlertDialog({title:'上传这次骑行？',message:'将原始 FIT（包括轨迹、健康数据及设备信息）发送到当前顽鹿训练账号。不会上传本机编辑内容。',
            primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'上传',action:()=>{this.sendRide(id)}}})
        })
    }
    Button('编辑记录').width('100%').backgroundColor(this.themeColor()).onClick(()=>{this.startForm(this.current)})
    Button('删除记录').enabled(!this.saving).fontColor('#E44C5F').backgroundColor(this.tone.card).onClick(()=>{
      this.getUIContext().showAlertDialog({title:'删除这次骑行？',message:'本机记录删除后无法恢复。',
        primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'删除',action:()=>{this.writeRide(this.current,true)}}})
    })
  }
  editProfile() {
    this.fields=[this.nick || '骑行者',this.stature,this.mass,this.goal,this.birth]
    this.go('profile')
  }
  @Builder
  inputRow(i:number, label:string, tip:string, numeric:boolean, limit:number) {
    Column({space:6}) {
      Text(label).fontColor(this.tone.muted).fontSize(13)
      TextInput({text:this.fields[i],placeholder:tip}).width('100%').fontSize(16).type(numeric?InputType.NUMBER_DECIMAL:InputType.Normal)
        .height(46).fontColor(this.tone.ink).placeholderColor(this.tone.muted).backgroundColor(this.tone.card)
        .borderRadius(14).maxLength(limit).onChange((v:string)=>{this.fields[i]=v;this.error=''})
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  formView() {
    if (this.selected==='profile') {
      Row({space:8}) {
        this.avatarView()
        Button('换头像').fontSize(14).onClick(()=>{this.chooseAvatar()})
        if(this.localAvatar){Button('恢复默认').fontSize(13).onClick(()=>{this.resetAvatar()})}
      }.width('100%')
      this.hint('优先显示本机选择的图片。未选择时使用顽鹿返回的可用头像或昵称首字。')
      this.inputRow(0,'昵称','请输入昵称',false,24)
      this.inputRow(1,'身高 / cm','选填',true,6)
      this.inputRow(2,'体重 / kg','选填',true,6)
      this.inputRow(3,'每月里程目标 / km','100',true,7)
      if(this.logged) {
        this.inputRow(4,'生日 · 仅随官网同步更新','YYYY-MM-DD',false,10)
        Button('保存并同步到顽鹿').width('100%').enabled(!this.syncing && !this.saving).onClick(()=>{this.submit(true)})
      }
      this.hint('本机保存仅更新昵称、身高、体重与月目标。官网同步需登录。')
    } else {
      this.inputRow(0,'骑行名称','例如 周末骑行',false,50)
      this.inputRow(1,'日期','YYYY-MM-DD',false,10)
      this.inputRow(2,'里程 / km','请输入公里数',true,10)
      this.inputRow(3,'时长 / 分钟','请输入分钟数',true,8)
      this.inputRow(4,'累计爬升 / m','0',true,6)
      this.inputRow(5,'备注','选填',false,300)
    }
    if (this.error) { Text(this.error).fontColor('#DB5346').fontSize(14) }
    Button(this.saving?'保存中…':this.selected==='profile'?'仅保存到本机':'保存').width('100%').height(48).backgroundColor(this.themeColor()).enabled(!this.saving && !this.syncing)
      .onClick(()=>{this.submit()})
  }
  @Builder
  meView() {
    Row({space:16}) {
      this.avatarView()
      Column({space:6}) {
        Text(this.logged?(this.nick || '顽鹿骑行者'):'登录顽鹿账号').fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.tone.ink).maxLines(1)
        Text(this.logged?'已登录   ·   管理账号与同步':'登录后同步骑行与个人资料').fontSize(13).fontColor(this.tone.muted)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text('›').fontSize(26).fontColor(this.tone.muted)
    }.padding(18).width('100%').backgroundColor(this.tone.card).borderRadius(22).onClick(()=>{this.go('account')})
    Row() {
      this.metric('身高 cm',this.stature || '—')
      this.metric('体重 kg',this.mass || '—')
      this.metric('月目标 '+this.unit(),this.dist(Number(this.goal)))
    }.padding(18).width('100%').backgroundColor(this.tone.card).borderRadius(20).onClick(()=>{this.editProfile()})
    this.hint('   设备与账号')
    Column() {
      if(this.logged && (this.gender || this.birth)) {
        this.line('性别与生日',(this.gender || '—')+'  '+(this.birth || '—'),()=>{this.go('account')})
      }
      this.line('个人资料',this.nick || '编辑',()=>{this.editProfile()})
      this.line('我的设备',String(this.units.length),()=>{this.root(0)})
      this.line('数据同步',this.intervalMinutes?'前台每 '+this.intervalMinutes+' 分钟':'定时关闭',()=>{this.go('sync')})
      this.line('我的路线','官网与本机',()=>{this.go('shelf')})
    }.backgroundColor(this.tone.card).borderRadius(20)
    this.goalBar(new Stats(filterPeriod(this.rides,2,new Date())).km)
    this.hint('   偏好与支持')
    Column() {
      this.line('软件设置','',()=>{this.go('settings')})
      this.line('隐私与存储','',()=>{this.go('privacy')})
      this.line('使用帮助','',()=>{this.go('help')})
      this.line('关于骑行助手','v0.10.0',()=>{this.go('about')})
    }.backgroundColor(this.tone.card).borderRadius(20)
  }
  async exportData() {
    if (!this.rides.length) { this.notice('暂无数据','添加骑行后即可导出。'); return }
    try {
      let ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      let files = await new picker.DocumentViewPicker(ctx).save({newFileNames:['RideProbe-'+day(new Date())+'.json']})
      if (!files.length) return
      let file = await fs.open(files[0],fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC)
      try {
        let raw = new util.TextEncoder().encodeInto(JSON.stringify(this.rides,null,2))
        let n = await fs.write(file.fd,raw.buffer)
        if (n !== raw.byteLength) throw new Error()
      } finally { await fs.close(file) }
      this.notice('已导出','已保存骑行摘要和备注，不包含身体资料。')
    } catch { this.notice('导出未完成','已取消或无法写入所选位置。') }
  }
  @Builder
  settingsView() {
    this.heading('外观模式')
    this.choices(['跟随系统','日间','夜间'],this.mode,(n:number)=>{this.mode=n; this.persist()})
    Column({space:14}) {
      this.heading('主题颜色')
      Row() {
        ForEach(['海蓝','松绿','鸢紫','日落','莓红'],(name:string,i:number)=>{
          Column({space:6}) {
            Text(i===this.accent?'✓':'').fontColor(Color.White).fontSize(20).textAlign(TextAlign.Center)
              .width(35).height(35).borderRadius(18).backgroundColor(new Palette(false,i).blue)
            Text(name).fontSize(12).fontColor(this.tone.muted)
          }.layoutWeight(1).onClick(()=>{this.accent=i; this.persist()})
        },(label:string)=>label)
      }.width('100%')
    }.padding(18).backgroundColor(this.tone.card).borderRadius(20)
    Column({space:12}) {
      Row() {
        Text('沉浸光感').fontWeight(FontWeight.Bold).fontSize(17).fontColor(this.tone.ink).layoutWeight(1)
        Text(['关闭','极轻','轻盈','标准','浓厚','最强'][this.glass]).fontColor(this.tone.blue)
      }.width('100%')
      Slider({value:this.glass,min:0,max:5,step:1}).showSteps(true).selectedColor(this.tone.blue)
        .onChange((v:number,stage:SliderChangeMode)=>{this.glass=Math.round(v); if(stage!==SliderChangeMode.Moving)this.persist()})
      this.hint(this.glass===0?'已关闭透明材质':this.nativeGlass?'系统沉浸光感 · 折射和光影由系统渲染':'系统未提供沉浸材质，使用标准底栏')
      Stack() {
        Image($r('app.media.ridge')).width('100%').height(92).backgroundColor(this.themeColor()).borderRadius(16)
        Stack() { this.dock() }.width('100%').hitTestBehavior(HitTestMode.None)
      }.width('100%')
    }.width('100%').padding(16).backgroundColor(this.tone.card).borderRadius(20)
    this.heading('显示单位')
    this.choices(['公里 km','英里 mi'],this.miles?1:0,(n:number)=>{this.miles=n===1;this.persist()})
    Column() {
      this.line('隐私与存储','',()=>{this.go('privacy')})
      this.line('导出骑行数据','JSON',()=>{this.exportData()})
      this.line('恢复默认外观','',()=>{this.mode=0;this.accent=0;this.glass=3;this.persist()})
    }.backgroundColor(this.tone.card).borderRadius(20)
  }
  @Builder
  extras() {
    if (this.selected==='account') {
      this.accountView()
    } else if (this.selected==='add' || this.selected==='sync') {
      Column() {
        this.line('手动添加','填写骑行摘要',()=>{this.startForm()})
        this.line('导入 GPX',this.loading?'读取中…':'选择文件',()=>{this.pickTrack()})
        this.line('顽鹿云端同步',this.logged?'已登录':'登录',()=>{this.go('account')})
        this.line('我的路线','官网与本机',()=>{this.go('shelf')})
        if(canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection')) {
          this.line('前台自动导入 FIT',this.watchFolder?'停止监测':'选择记录文件夹',()=>{this.chooseFolder()})
        }
        this.line('批量导入码表记录',this.saving?'导入中…':'选择多个 FIT',()=>{this.batchImport()})
        this.line('导入 FIT',this.loading?'读取中…':'选择骑行文件',()=>{this.pickTrack(true)})
        this.line('导出骑行数据','JSON',()=>{this.exportData()})
      }.backgroundColor(this.tone.card).borderRadius(20)
      if(this.folderStatus){this.hint(this.folderStatus)}
      if(canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection')) {
        this.hint('选择文件夹即导入其中的 FIT，并在本次前台运行期间每 30 秒检查新增文件。只读当前目录，不会自动上传。')
      }
      this.hint('批量导入会直接保存选中的 FIT，最多 50 份，每份最大 8 MB。可选手机已可访问的码表文件；蓝牙连接后可同步已上传的云端记录，暂不直接读取码表存储。')
      if (this.error) { Text(this.error).fontColor('#D55343') }
    } else if (this.selected==='privacy') {
      this.heading('本机存储')
      this.hint('应用将本机路线、个人资料、骑行摘要、偏好设置和已连接设备标识保存在本机。从顽鹿同步账号与运动记录，确认后向顽鹿上传 FIT、GPX 或所选资料，退出账号后清除安全存储中的会话令牌。FIT 和 GPX 采样坐标、运动指标保存在本机，删除记录会移除详情。青岛底图随应用安装。切换华为地图将联网加载可视区域，跳转花瓣地图导航会传递起终点。导出的 JSON 包含备注，请妥善保管。')
      this.hint('移除设备不会删除骑行记录。卸载应用可能丢失本机记录，请提前导出。')
      Column() {
        this.line('清空本次连接日志',String(this.logs.length)+' 条',()=>{this.logs=[];this.copyState=''})
        this.line('清除本机个人资料','',()=>{this.getUIContext().showAlertDialog({title:'清除本机个人资料？',message:'清除昵称、身高、体重，重置月目标。保留设备和骑行记录。',
          primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'清除',action:()=>{this.nick='';this.resetAvatar();this.mass='';this.stature='';this.goal='100';this.fields=[];this.persist();this.back()}}})})
      }.backgroundColor(this.tone.card).borderRadius(20)
    } else if (this.selected==='help') {
      this.heading('连接设备')
      this.hint('打开蓝牙并唤醒设备，在首页点加号。若设备被其他应用占用，请先断开再扫描。点卡片查看信息和诊断。')
      this.heading('骑行数据')
      this.hint('在数据页点加号手动录入或导入 FIT 或 GPX。周统计从周一开始。平均速度按总里程除以总时长计算。')
      this.heading('电变档位')
      this.hint('蓝牙通知计数不代表档位。换挡标记仅记录时间，不会发送变速指令。')
    } else {
      Image($r('app.media.bike')).width(76).height(76).borderRadius(20)
      Text('RideProbe  0.10.0').fontSize(22).fontColor(this.tone.ink).fontWeight(FontWeight.Bold)
      this.hint('独立开发的鸿蒙骑行助手，与迈金和顽鹿无官方关联。')
      this.line('使用帮助','',()=>{this.go('help')})
      this.line('隐私与存储','',()=>{this.go('privacy')})
    }
  }
  @Builder
  dockItem(index:number, name:string, icon:Resource) {
    Column({space:3}) {
      Image(icon).width(23).height(23).fillColor(this.currentTab===index?this.tone.blue:this.tone.muted)
      Text(name).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.currentTab===index?this.tone.blue:this.tone.muted)
    }.layoutWeight(1).height(54).justifyContent(FlexAlign.Center).borderRadius(28)
      .backgroundColor(this.currentTab===index?this.tone.soft:Color.Transparent)
      .onClick(()=>{this.root(index)})
  }
  @Builder
  tabsContent() {
    this.dockItem(0,'首页',$r('app.media.navhome'))
    this.dockItem(1,'数据',$r('app.media.navdata'))
    this.dockItem(2,'我的',$r('app.media.navme'))
  }
  @Builder
  dock() {
    if (this.nativeGlass && this.glass > 0) {
      if (deviceInfo.apiAvailable('26.0.0')) {
      Row() { this.tabsContent() }
        .width('89%').constraintSize({maxWidth:480}).height(66).padding(6).borderRadius(34)
        .systemMaterial(new uiMaterial.ImmersiveMaterial({style:materialStyle(this.glass),interactive:true,applyShadow:true,
          materialColor:this.tone.dark?'#79202C3A':'#85FFFFFF',lightEffect:{color:this.tone.blue}}))
      }
    } else {
      Row() { this.tabsContent() }
        .width('89%').constraintSize({maxWidth:480}).height(66).padding(6).borderRadius(34)
        .backgroundEffect({radius:(6-this.glass)*10,color:this.glass===0?this.tone.card:(this.tone.dark?'#DB1D2837':'#DEFFFFFF')})
        .border({width:1,color:this.tone.dark?'#40FFFFFF':'#F0FFFFFF'}).shadow({radius:18,color:'#20132C49',offsetY:5})
    }
  }
  @Builder
  weekView(week: Week) {
    Column({space:12}) {
      Row() {
        Text('本周里程').fontWeight(FontWeight.Bold).fontColor(this.tone.ink).layoutWeight(1)
        Text(this.dist(week.km)+' '+this.unit()+'   ›').fontColor(this.tone.blue).fontSize(14)
      }.width('100%')
      Row() {
        ForEach(['一','二','三','四','五','六','日'],(label:string,i:number)=>{
          Column({space:7}) {
            Stack({alignContent:Alignment.Bottom}) {
              Column().width(15).height(52).borderRadius(8).backgroundColor(this.tone.soft)
              Column().width(15).height(week.values[i]===0?0:Math.max(5,52*week.values[i]/week.peak))
                .borderRadius(8).backgroundColor(this.tone.blue)
            }
            Text(label).fontSize(12).fontColor(this.tone.muted)
          }.layoutWeight(1).accessibilityText('周'+label+' '+this.dist(week.values[i])+this.unit())
        },(label:string,i:number)=>label+week.values[i]+'-'+week.peak)
      }.width('100%')
    }.width('100%').padding(16).borderRadius(20).backgroundColor(this.tone.card)
      .onClick(()=>{this.filterData(1);this.root(1)})
  }

  @Builder
  homeContent() {
    Stack({alignContent:Alignment.BottomStart}) {
      Image($r('app.media.ridge')).width('100%').height(228).objectFit(ImageFit.Cover)
      Column({space:4}) {
        Text('本月骑行   /   '+this.unit()).fontColor('#CED3DA').fontSize(13)
        Text(this.dist(new Stats(filterPeriod(this.rides,2,new Date())).km)).fontColor(Color.White).fontSize(35).fontWeight(FontWeight.Bold)
        Text('查看骑行数据   ›').fontColor('#DFE5ED').fontSize(13)
      }.alignItems(HorizontalAlign.Start).padding(18)
    }.width('100%').borderRadius(23).clip(true).backgroundColor('#101217').onClick(()=>{this.filterData(2);this.root(1)})
    Row({space:10}) {
      Button('我的路线').backgroundColor(this.tone.card).fontColor(this.tone.ink).layoutWeight(1).onClick(()=>{this.go('shelf')})
      Button('同步记录').backgroundColor(this.tone.card).fontColor(this.tone.ink).layoutWeight(1).onClick(()=>{this.go('account')})
      Button('添加设备').backgroundColor(this.themeColor()).fontColor(Color.White).layoutWeight(1).onClick(()=>{this.go('scan');this.scan()})
    }.width('100%')
    if(this.syncText){Text(this.syncText).fontSize(14).fontColor(this.tone.ink).width('100%')}
    this.heading('我的设备')
            if (!this.units.length) {
              Column({ space: 14 }) {
                Row() {
                  Image($r('app.media.meter')).width(104).height(128)
                  Image($r('app.media.shift')).width(104).height(128)
                }
                Text('连接你的骑行设备').fontSize(21).fontColor(this.tone.ink).fontWeight(FontWeight.Bold)
                Text('唤醒码表、电变或传感器，开启手机蓝牙。').fontColor(this.tone.muted).fontSize(14)
              }.padding(24).width('100%').backgroundColor(this.tone.card).borderRadius(22)
            }
            ForEach(this.units, (u: Unit) => {
              DeviceSummary({ unit: u, open: () => { this.go(u.id) } })
            }, (u: Unit) => u.id)
            this.weekView(new Week(this.rides,new Date()))
            Button('查看连接日志  ›').fontSize(15).backgroundColor(Color.Transparent).fontColor(this.tone.muted)
              .onClick(() => { this.go('logs') })


  }
  @Builder
  tabLabel(index:number, title:string, icon:Resource) {
    Column({space:2}) {
      Image(icon).width(22).height(22).fillColor(index===this.currentTab?this.tone.blue:this.tone.ink)
        .scale({x:index===this.currentTab?1.08:1,y:index===this.currentTab?1.08:1}).animation({duration:220,curve:Curve.EaseOut})
      Text(title).fontSize(11).fontWeight(index===this.currentTab?FontWeight.Bold:FontWeight.Medium)
        .fontColor(index===this.currentTab?this.tone.blue:this.tone.ink)
    }.justifyContent(FlexAlign.Center).width('100%').height('100%')
      .onAreaChange((oldArea: Area, area: Area) => { this.tabWidth = Number(area.width) })
      .onTouch((event: TouchEvent) => { this.trackBar(index, event) })
  }
  @Builder
  mainPage(i:number) {
    Scroll(i===1?this.dataScroll:undefined) {
      Column({space:13}) {
        Row() {
          Text(['首页','骑行数据','我的'][i]).fontSize(29).fontWeight(FontWeight.Bold).fontColor(this.tone.ink).layoutWeight(1)
          if (i===2) {
            Image($r('app.media.settings')).fillColor(this.tone.ink).width(41).height(41).padding(9)
              .backgroundColor(this.tone.card).borderRadius(22).accessibilityText('软件设置').onClick(()=>{this.go('settings')})
          } else {
            Image(i===0?$r('app.media.search_device'):$r('app.media.new_ride')).width(42).height(42).padding(9).fillColor(this.tone.ink).backgroundColor(this.tone.card).borderRadius(21)
              .accessibilityText(i===0?'添加设备':'添加骑行')
              .onClick(()=>{if(i===0){this.go('scan');this.scan()}else this.go('add')})
          }
        }.padding({left:3,right:3,bottom:6}).width('100%')
        if (i===0) { this.homeContent() }
        else if (i===1) { this.dataView() }
        else { this.meView() }
      }.padding({left:16,right:16,top:this.topInset+12,bottom:this.bottomInset+98}).width('100%').constraintSize({maxWidth:680})
    }.height('100%').width('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }
  @Builder
  pages() {
    TabContent() { this.mainPage(0) }.tabBar(this.tabLabel(0,'首页',$r('app.media.navhome')))
    TabContent() { this.mainPage(1) }.tabBar(this.tabLabel(1,'数据',$r('app.media.navdata')))
    TabContent() { this.mainPage(2) }.tabBar(this.tabLabel(2,'我的',$r('app.media.navme')))
  }
  @Builder
  navigationView() {
    if (this.nativeGlass && this.glass>0) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        Tabs({barPosition:BarPosition.End,controller:this.nav,index:this.currentTab}) { this.pages() }
          .vertical(false).barOverlap(true).barMode(BarMode.Fixed).barHeight(56)
          .barFloatingStyle({barSideMargin:26,barBottomMargin:Math.max(this.bottomInset+3,15),
            maskColor:Color.Transparent,maskHeight:0,adaptToHandedness:false,
            systemMaterial:new uiMaterial.ImmersiveMaterial({style:materialStyle(this.glass),applyShadow:true,
              interactive:true,lightEffect:{color:this.tone.blue}})})
          .scrollable(true).animationDuration(340).edgeEffect(EdgeEffect.Spring)
          .onChange((n:number)=>{this.currentTab=n}).width('100%').height('100%')
      }
    } else {
      Tabs({barPosition:BarPosition.End,controller:this.nav,index:this.currentTab}) { this.pages() }
        .vertical(false).barOverlap(true).barMode(BarMode.Fixed).barHeight(56).barBackgroundColor(this.tone.card)
        .scrollable(true).animationDuration(340).edgeEffect(EdgeEffect.Spring)
        .onChange((n:number)=>{this.currentTab=n}).width('100%').height('100%').padding({bottom:this.bottomInset})
    }
  }
  build() {
    Stack({alignContent:Alignment.Top}) {
      this.navigationView()
      if (this.selected) {
        Column() {
          Row() {
            Button('‹').height(40).width(40).fontSize(32).backgroundColor(Color.Transparent).fontColor(this.tone.ink)
              .accessibilityText('返回').onClick(()=>{this.back()})
            Text(this.activeTitle()).layoutWeight(1).fontSize(19).textAlign(TextAlign.Center)
              .fontWeight(FontWeight.Bold).fontColor(this.tone.ink)
            Row().width(40)
          }.width('100%').padding({top:this.topInset+5,left:12,right:12,bottom:9})
          Scroll(this.scroller) {
            Column({space:14}) {
          if(this.selected==='shelf') {
            RouteShelf({open:(r:RouteData)=>{this.loadRoute(r)},draft:this.planSize>0,
              newPlan:()=>{this.routeHint='';this.go('newRoute')},resume:()=>{this.go('plan')}})
          } else if(this.selected==='newRoute') { this.newRoute() }
          else if (this.selected==='plan') { this.planView() }
          else if (this.selected==='adjust') { this.adjustView() }
          else if (this.selected==='settings') {this.settingsView()
          } else if (this.selected==='form' || this.selected==='profile') {
            this.formView()
          } else if (this.selected==='ride') {
            this.rideView()
          } else if (['about','account','privacy','sync','help','add'].includes(this.selected)) {
            this.extras()
          } else if (this.selected === 'logs') {
            Button('复制脱敏日志').backgroundColor(this.tone.blue).fontColor(this.tone.dark ? Color.Black : Color.White).enabled(this.logs.length > 0)
              .onClick(() => { this.copyLog() })
            if (this.copyState) { Text(this.copyState).fontColor(this.tone.blue) }
            Text(this.logs.join('\n') || '尚无记录').fontColor(this.tone.ink).fontSize(13).lineHeight(21)
              .width('100%').padding(16).backgroundColor(this.tone.card).borderRadius(18).copyOption(CopyOptions.LocalDevice)
          } else if (this.selected === 'scan') {
            Text(this.status).fontSize(15).fontColor(this.tone.muted)
            Button(this.scanning ? '停止扫描' : '重新扫描').width('100%').backgroundColor(this.tone.blue).fontColor(this.tone.dark ? Color.Black : Color.White)
              .onClick(() => {
                if (this.scanning) { this.stop(); this.status = '已停止扫描' }
                else this.scan()
              })
            ForEach(this.devices, (item: ble.ScanResult) => {
              Row({ space: 10 }) {
                Image(picture(item.deviceName)).width(40).height(46)
                Column({ space: 5 }) {
                  Text(item.deviceName || '未命名设备').fontColor(this.tone.ink).fontSize(16)
                  Text('尾号 ' + item.deviceId.slice(-5)).fontColor(this.tone.muted).fontSize(13)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(item.rssi + ' dBm  ›').fontColor(this.tone.blue).fontSize(13)
              }.width('100%').padding(16).backgroundColor(this.tone.card).borderRadius(16)
              .onClick(() => { this.connect(item.deviceId, item.deviceName) })
            }, (item: ble.ScanResult) => item.deviceId + item.deviceName + item.rssi)
          } else {
            ForEach(this.units, (u: Unit) => {
              if (u.id === this.selected) {
                RideDeviceCard({ unit: u, openTool:(id:string)=>{this.go(id)},
                  mark: () => { this.log(u, '手动标记换挡 05=' + u.count05 + ' 06=' + u.count06) },
                  connect: () => { this.connect(u.id, u.name) },
                  disconnect: () => { this.close(u, '已主动断开') },
                  refresh: () => {
                    let link = this.links.get(u.id)
                    if (link && !u.busy && u.online) this.read(u, link)
                  },
                  forget: () => {
                    this.go('')
                    this.units = this.units.filter((x: Unit) => x.id !== u.id)
                    this.save()
                  }
                })
              }
            }, (u: Unit) => u.id)
            Button('查看连接日志  ›').backgroundColor(this.tone.card).fontColor(this.tone.blue)
              .onClick(() => { this.go('logs') })
          }


            }.padding({top:6,left:16,right:16,bottom:this.bottomInset+28}).width('100%').constraintSize({maxWidth:680})
          }.layoutWeight(1).width('100%').align(Alignment.Top)
        }.width('100%').height('100%').backgroundColor(this.tone.bg)
          .transition(TransitionEffect.move(TransitionEdge.END).combine(TransitionEffect.opacity(0.7)).animation({duration:300,curve:Curve.EaseOut}))
      }

      if(this.fullMap) {
        Column() {
          TrackMap({full:true,initialView:this.mapView,editing:this.selected==='plan',samples:this.detail.samples,
            revision:this.planRevision,readPlan:()=>planSamples(this.points,this.reversePlan),
            addPoint:(p:string)=>{this.addMapPoint(p)},toggleFull:()=>{this.fullMap=false}})
        }.width('100%').height('100%').padding({top:this.topInset,bottom:this.bottomInset})
          .backgroundColor(this.tone.bg)
          .transition(TransitionEffect.opacity(0).animation({duration:180}))
      }
    }.width('100%').height('100%').backgroundColor(this.tone.bg)
      .expandSafeArea([SafeAreaType.SYSTEM,SafeAreaType.CUTOUT],[SafeAreaEdge.TOP,SafeAreaEdge.BOTTOM])
  }
}
