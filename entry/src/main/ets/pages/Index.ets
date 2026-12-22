import { ble, constant } from '@kit.ConnectivityKit'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { pasteboard } from '@kit.BasicServicesKit'
import { shortId, family, decode, allowed, channel, preview, infoValue } from './Values'

const blue = '#196BEE'
const ink = '#18283F'
const muted = '#566A80'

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
  @ObjectLink unit: Unit
  open: () => void = () => {}
  build() {
    Row({ space: 12 }) {
      Image(picture(this.unit.name)).width(66).height(82).objectFit(ImageFit.Contain)
      Column({ space: 7 }) {
        Text(titleOf(this.unit.name)).fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink).maxLines(1)
        Text(this.unit.name || this.unit.id.slice(-5)).fontColor(muted).fontSize(13)
        Row({ space: 12 }) {
          Text(this.unit.online ? '● 已连接' : this.unit.busy ? '连接中' : '○ 未连接')
            .fontColor(this.unit.online ? blue : muted).fontSize(14)
          if (this.unit.online) {
            Text('电量 ' + this.unit.battery).fontSize(14).fontColor(ink)
          }
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text('›').fontSize(28).fontColor(muted)
    }.width('100%').padding(16).backgroundColor('#F5FFFFFF').borderRadius(22).onClick(this.open)
  }
}

@Component
struct RideDeviceCard {
  @ObjectLink unit: Unit
  @State expanded: boolean = false
  @State raw: boolean = false
  @State marked: string = ''
  mark: () => void = () => {}
  connect: () => void = () => {}
  disconnect: () => void = () => {}
  forget: () => void = () => {}
  refresh: () => void = () => {}
  @Builder
  field(label: string, value: string) {
    Row({ space: 10 }) {
      Text(label).fontSize(15).fontColor(muted)
      Text(value || '—').fontSize(15).fontColor(ink).layoutWeight(1).textAlign(TextAlign.End)
    }.width('100%').constraintSize({ minHeight: 39 })
  }
  @Builder
  pending(icon: string, title: string, color: string) {
    Column({ space: 6 }) {
      Text(icon).width(32).height(32).fontColor(Color.White).fontWeight(FontWeight.Bold)
        .textAlign(TextAlign.Center).borderRadius(16).backgroundColor(color)
      Text(title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(ink)
      Text('待支持').fontSize(12).fontColor(muted)
    }.alignItems(HorizontalAlign.Start).padding(15).layoutWeight(1).backgroundColor(Color.White)
      .borderRadius(18).onClick(() => {
        this.getUIContext().showAlertDialog({ title: title, message: '此功能尚未接入设备，当前不会修改任何设置。', confirm: { value: '知道了', action: () => {} } })
      })
  }
  build() {
    Column({ space: 13 }) {
      Row() {
        Column({ space: 9 }) {
          Text(titleOf(this.unit.name)).fontSize(22).fontWeight(FontWeight.Bold).fontColor(ink)
          Text(this.unit.name || '未命名设备').fontSize(14).fontColor(muted)
          Text(this.unit.status).fontColor(this.unit.online ? blue : muted).fontSize(13)
          Text('电量  ' + this.unit.battery).fontSize(17).fontWeight(FontWeight.Medium).fontColor(ink)
          if (this.unit.battery !== '—') {
            Progress({ value: parseInt(this.unit.battery), total: 100, type: ProgressType.Linear })
              .width('88%').color('#13B594').backgroundColor('#D5E3ED')
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Image(picture(this.unit.name)).width('38%').height(154).objectFit(ImageFit.Contain)
      }.width('100%').padding(6)
      Row({ space: 10 }) {
        if (this.unit.online || this.unit.busy) {
          Button('刷新信息').layoutWeight(1).backgroundColor(blue).enabled(!this.unit.busy).onClick(this.refresh)
          Button('断开连接').layoutWeight(1).backgroundColor(Color.White).fontColor(ink).onClick(this.disconnect)
        } else {
          Button('重新连接').layoutWeight(1).backgroundColor(blue).onClick(this.connect)
          Button('移除设备').layoutWeight(1).backgroundColor(Color.White).fontColor('#B74842')
            .onClick(() => {
              this.getUIContext().showAlertDialog({ title: '移除设备？', message: '仅清除本机保存的设备记录。', primaryButton: { value: '取消', action: () => {} },
                secondaryButton: { value: '移除', action: this.forget } })
            })
        }
      }.width('100%')
      Column() {
        Text('设备信息').width('100%').fontSize(17).fontWeight(FontWeight.Bold).fontColor(ink).margin({ bottom: 6 })
        if (family(this.unit.name) === 'PES 电变') {
          this.field('当前档位', '暂未识别')
        }
        this.field('厂商', infoValue(this.unit.info, '厂商'))
        this.field('型号', infoValue(this.unit.info, '型号'))
        this.field('固件版本', infoValue(this.unit.info, '固件'))
        this.field('硬件版本', infoValue(this.unit.info, '硬件'))
        this.field('软件版本', infoValue(this.unit.info, '软件'))
      }.padding(16).width('100%').backgroundColor(Color.White).borderRadius(18)
      if (family(this.unit.name) === 'C506 SE 码表') {
        Row({ space: 10 }) {
          this.pending('↗', '快速导航', blue)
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
          this.pending('⇄', '变速模式', blue)
          this.pending('±', '后拨微调', '#02B6A7')
        }.width('100%')
        Row({ space: 10 }) {
          this.pending('⌘', '按键设置', '#7661D7')
          this.pending('⚙', '齿比配置', '#E98C27')
        }.width('100%')
      }
      Column({ space: 12 }) {
        Row() {
          Text('蓝牙诊断').fontWeight(FontWeight.Medium).fontColor(ink).layoutWeight(1)
          Text(this.expanded ? '收起  ∧' : '展开  ∨').fontSize(14).fontColor(blue)
        }.width('100%').height(32).onClick(() => { this.expanded = !this.expanded })
        if (this.expanded) {
          Text(this.unit.subscriptions || '连接后查看订阅状态').fontColor(muted).fontSize(13)
          if (this.unit.online) {
            this.field('通知次数', '05   ' + this.unit.count05 + '     /     06   ' + this.unit.count06)
            Row({ space: 8 }) {
              if (family(this.unit.name) === 'PES 电变') {
                Button('标记换挡').backgroundColor(blue).onClick(() => {
                  this.mark()
                  this.marked = '已标记 ' + new Date().toTimeString().slice(0, 8)
                })
              }
              Button(this.raw ? '隐藏数据' : '本机预览').backgroundColor('#EDF4FF').fontColor(blue)
                .onClick(() => { this.raw = !this.raw })
            }
            if (this.marked) { Text(this.marked).fontSize(13).fontColor(muted) }
            if (this.raw) {
              Text('原始数据可能含设备标识，请勿分享截图').fontSize(12).fontColor('#905919')
              Text(this.unit.data04 + '\n' + (this.unit.events || '尚未收到厂商通知')).fontSize(13).fontColor(ink)
            }
          }
          Text(this.unit.details).fontSize(13).fontColor(muted).lineHeight(20).copyOption(CopyOptions.LocalDevice)
        }
      }.padding(16).alignItems(HorizontalAlign.Start).width('100%').backgroundColor(Color.White).borderRadius(18)
    }.width('100%')
  }
}

@Entry
@Component
struct Index {
  @State units: Unit[] = []
  @State devices: ble.ScanResult[] = []
  @State scanning: boolean = false
  @State status: string = '唤醒码表和电变，再扫描并逐台连接。'
  @State logs: string[] = []
  previous: string = ''
  @State selected: string = ''
  scroller: Scroller = new Scroller()
  @State copyState: string = ''
  links: Map<string, Link> = new Map()
  saved?: preferences.Preferences
  timer: number = -1
  active: boolean = false
  aboutToAppear() {
    this.active = true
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
        'RideProbe 0.4\n' + this.logs.join('\n')))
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
  go(id: string) {
    this.stop()
    this.previous = id === 'logs' ? this.selected : ''
    this.selected = id
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 })
  }
  onBackPress(): boolean {
    if (!this.selected) return false
    this.go(this.previous)
    return true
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
  build() {
    Column() {
      Row() {
        if (this.selected) {
          Button('‹').height(40).width(40).fontSize(32).backgroundColor(Color.Transparent).fontColor(ink)
            .accessibilityText('返回').onClick(() => { this.go(this.previous) })
        }
        Text(this.pageTitle()).layoutWeight(1).fontSize(this.selected ? 20 : 27)
          .textAlign(this.selected ? TextAlign.Center : TextAlign.Start).fontWeight(FontWeight.Bold).fontColor(ink)
        if (!this.selected) {
          Button('＋').fontSize(24).width(40).height(40).backgroundColor(blue).accessibilityText('添加设备')
            .onClick(() => { this.go('scan'); this.scan() })
        } else {
          Blank().width(40)
        }
      }.width('100%').padding({ top: 48, left: 18, right: 18, bottom: 14 })
      Scroll(this.scroller) {
        Column({ space: 14 }) {
          if (!this.selected) {
            if (!this.units.length) {
              Column({ space: 14 }) {
                Row() {
                  Image($r('app.media.meter')).width(104).height(128)
                  Image($r('app.media.shift')).width(104).height(128)
                }
                Text('连接你的骑行设备').fontSize(21).fontColor(ink).fontWeight(FontWeight.Bold)
                Text('唤醒码表、电变或传感器，开启手机蓝牙。').fontColor(muted).fontSize(14)
              }.padding(24).width('100%').backgroundColor('#CCFFFFFF').borderRadius(22)
            }
            ForEach(this.units, (u: Unit) => {
              DeviceSummary({ unit: u, open: () => { this.go(u.id) } })
            }, (u: Unit) => u.id)
            Button('＋  添加设备').backgroundColor(Color.White).fontColor(blue).height(54).width('100%')
              .onClick(() => { this.go('scan'); this.scan() })
            Button('查看连接日志  ›').fontSize(15).backgroundColor(Color.Transparent).fontColor(muted)
              .onClick(() => { this.go('logs') })
            Text('RideProbe   /   0.4.0').fontSize(12).fontColor(muted)
          } else if (this.selected === 'logs') {
            Button('复制脱敏日志').backgroundColor(blue).enabled(this.logs.length > 0)
              .onClick(() => { this.copyLog() })
            if (this.copyState) { Text(this.copyState).fontColor(blue) }
            Text(this.logs.join('\n') || '尚无记录').fontColor(ink).fontSize(13).lineHeight(21)
              .width('100%').padding(16).backgroundColor(Color.White).borderRadius(18).copyOption(CopyOptions.LocalDevice)
          } else if (this.selected === 'scan') {
            Text(this.status).fontSize(15).fontColor(muted)
            Button(this.scanning ? '停止扫描' : '重新扫描').width('100%').backgroundColor(blue)
              .onClick(() => {
                if (this.scanning) { this.stop(); this.status = '已停止扫描' }
                else this.scan()
              })
            ForEach(this.devices, (item: ble.ScanResult) => {
              Row({ space: 10 }) {
                Image(picture(item.deviceName)).width(40).height(46)
                Column({ space: 5 }) {
                  Text(item.deviceName || '未命名设备').fontColor(ink).fontSize(16)
                  Text('尾号 ' + item.deviceId.slice(-5)).fontColor(muted).fontSize(13)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(item.rssi + ' dBm  ›').fontColor(blue).fontSize(13)
              }.width('100%').padding(16).backgroundColor(Color.White).borderRadius(16)
              .onClick(() => { this.connect(item.deviceId, item.deviceName) })
            }, (item: ble.ScanResult) => item.deviceId + item.deviceName + item.rssi)
          } else {
            ForEach(this.units, (u: Unit) => {
              if (u.id === this.selected) {
                RideDeviceCard({ unit: u,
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
            Button('查看连接日志  ›').backgroundColor(Color.White).fontColor(blue)
              .onClick(() => { this.go('logs') })
          }
        }.padding({ top: 8, left: 16, right: 16, bottom: 48 }).width('100%')
      }.layoutWeight(1).align(Alignment.Top).width('100%')
    }.width('100%').height('100%').linearGradient({ angle: 180, colors: [['#DDF1FF', 0], ['#EDF9FB', 0.24], ['#F4F6FA', 0.46]] })
  }
}
