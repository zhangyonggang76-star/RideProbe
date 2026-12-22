import { ble, constant } from '@kit.ConnectivityKit'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { pasteboard } from '@kit.BasicServicesKit'
import { shortId, family, decode, allowed, channel, preview } from './Values'

const mint = '#9DECC0'
const muted = '#ACCCC5'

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

@Component
struct RideDeviceCard {
  @ObjectLink unit: Unit
  @State expanded: boolean = false
  @State raw: boolean = false
  mark: () => void = () => {}
  connect: () => void = () => {}
  disconnect: () => void = () => {}
  forget: () => void = () => {}
  refresh: () => void = () => {}
  build() {
    Column({ space: 10 }) {
      Row() {
        Column({ space: 5 }) {
          Text(family(this.unit.name)).fontColor(mint).fontSize(13)
          Text(this.unit.name || '未命名设备').fontColor(Color.White).fontSize(19).maxLines(2)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Column({ space: 3 }) {
          Text(this.unit.battery).fontSize(25).fontWeight(FontWeight.Bold).fontColor(mint)
          Text('设备电量').fontColor(muted).fontSize(12)
        }
      }.width('100%')
      Text(this.unit.status).fontSize(14).fontColor(this.unit.online ? mint : muted)
      if (this.unit.online && this.unit.subscriptions) {
        Text(this.unit.subscriptions).fontColor(muted).fontSize(13)
        if (this.unit.data04 || this.unit.subscriptions.includes('05') || this.unit.subscriptions.includes('06')) {
          Column({ space: 8 }) {
            Text('通知次数     05   ' + this.unit.count05 + '       06   ' + this.unit.count06).fontColor(mint)
            Row({ space: 8 }) {
              Button('标记换挡').onClick(this.mark).backgroundColor('#23695A')
              Button(this.raw ? '隐藏数据' : '本机预览').onClick(() => { this.raw = !this.raw }).backgroundColor('#315551')
            }
            if (this.raw) {
              Text('原始数据可能含设备标识，请勿分享截图').fontSize(12).fontColor('#F2D28C')
              Text(this.unit.data04 + '\n' + (this.unit.events || '尚未收到厂商通知')).fontSize(13).fontColor(muted)
            }
          }.padding(12).backgroundColor('#0B2928').width('100%').borderRadius(14).alignItems(HorizontalAlign.Start)
        }
      }
      if (this.unit.info) {
        Text(this.unit.info).fontColor(Color.White).fontSize(14).lineHeight(22)
      }
      Row({ space: 8 }) {
        if (this.unit.online || this.unit.busy) {
          Button('断开').onClick(this.disconnect).backgroundColor('#315551')
          Button('刷新').onClick(this.refresh).enabled(!this.unit.busy).backgroundColor('#23695A')
        } else {
          Button('重连').onClick(this.connect).backgroundColor('#23695A')
          Button('移除').onClick(this.forget).backgroundColor('#315551')
        }
        if (this.unit.details) {
          Button(this.expanded ? '收起' : '服务详情').backgroundColor('#315551')
            .onClick(() => { this.expanded = !this.expanded })
        }
      }
      if (this.expanded && this.unit.details) {
        Text(this.unit.details).fontSize(13).fontColor(muted).lineHeight(20).copyOption(CopyOptions.LocalDevice)
      }
    }.padding(16).width('100%').borderRadius(20).alignItems(HorizontalAlign.Start).backgroundColor('#163C38')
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
  @State showLog: boolean = false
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
        'RideProbe 0.3\n' + this.logs.join('\n')))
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
    if (!await this.permit()) return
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
      this.status = '设备已在我的设备列表中连接或连接中。'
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
  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('骑行助手   /   0.3').fontColor(mint).fontSize(14)
        Text('我的设备').fontWeight(FontWeight.Bold).fontSize(32).fontColor(Color.White)
        ForEach(this.units, (u: Unit) => {
          RideDeviceCard({ unit: u,
            mark: () => {
              this.log(u, '手动标记换挡 05=' + u.count05 + ' 06=' + u.count06)
              this.status = '已标记 ' + new Date().toTimeString().slice(0, 8) + ' · 未发送换挡指令'
            },
            connect: () => { this.connect(u.id, u.name) },
            disconnect: () => { this.close(u, '已主动断开') },
            refresh: () => {
              let link = this.links.get(u.id)
              if (link && !u.busy && u.online) this.read(u, link)
            },
            forget: () => {
              this.units = this.units.filter((x: Unit) => x.id !== u.id)
              this.save()
            }
          })
        }, (u: Unit) => u.id)
        Text(this.status).fontColor(muted).fontSize(15)
        Button(this.scanning ? '停止扫描' : '扫描附近设备').width('100%').backgroundColor(mint).fontColor('#10312F')
          .onClick(() => {
            if (this.scanning) {
              this.stop()
              this.status = '已停止扫描'
            } else this.scan()
          })
        Row({ space: 12 }) {
          Button(this.showLog ? '收起日志' : '查看日志').backgroundColor('#23504B')
            .onClick(() => { this.showLog = !this.showLog })
          Button('复制脱敏日志').backgroundColor('#23504B').enabled(this.logs.length > 0)
            .onClick(() => { this.copyLog() })
        }
        if (this.copyState) { Text(this.copyState).fontColor(mint) }
        if (this.showLog) {
          Text(this.logs.join('\n') || '尚无记录').fontColor(muted).fontSize(13).copyOption(CopyOptions.LocalDevice)
        }
        if (this.devices.length > 0) {
          Text('附近设备').fontColor(Color.White).fontSize(19)
        }
        ForEach(this.devices, (item: ble.ScanResult) => {
          Row({ space: 8 }) {
            Column({ space: 4 }) {
              Text(item.deviceName || '未命名设备').fontColor(Color.White).fontSize(16)
              Text('尾号 ' + item.deviceId.slice(-5)).fontColor(muted).fontSize(13)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Text(item.rssi + ' dBm').fontColor(muted).fontSize(13)
          }.width('100%').padding(16).backgroundColor('#163C38').borderRadius(16)
          .onClick(() => { this.connect(item.deviceId, item.deviceName) })
        }, (item: ble.ScanResult) => item.deviceId + item.deviceName + item.rssi)
      }.padding({ top: 56, left: 20, right: 20, bottom: 42 }).alignItems(HorizontalAlign.Start).width('100%')
    }.align(Alignment.Top).height('100%').backgroundColor('#0B2928')
  }
}
