import { ble, constant } from '@kit.ConnectivityKit'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'

@Entry
@Component
struct Index {
  @State devices: ble.ScanResult[] = []
  @State status: string = '唤醒码表、后拨或踏频器，然后开始扫描。'
  @State details: string = ''
  @State scanning: boolean = false
  client?: ble.GattClientDevice
  timer: number = -1
  found = (batch: ble.ScanResult[]) => {
    for (let item of batch) {
      let i = this.devices.findIndex((it: ble.ScanResult) => it.deviceId === item.deviceId)
      if (i < 0) this.devices.push(item)
      else if (item.deviceName) this.devices[i] = item
    }
  }
  stop() {
    clearTimeout(this.timer)
    if (this.scanning) {
      try { ble.stopBLEScan() } catch {}
      try { ble.off('BLEDeviceFind', this.found) } catch {}
      this.scanning = false
    }
  }
  release() {
    let c = this.client
    this.client = undefined
    if (c) {
      try { c.off('BLEConnectionStateChange') } catch {}
      try { c.disconnect() } catch {}
      try { c.close() } catch {}
    }
  }
  aboutToDisappear() {
    this.stop()
    this.release()
  }
  async scan() {
    this.stop()
    this.release()
    this.details = ''
    this.devices = []
    try {
      let ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      let grant = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx, ['ohos.permission.ACCESS_BLUETOOTH'])
      if (grant.authResults[0] !== 0) {
        this.status = '请在系统设置中允许蓝牙访问。'
        return
      }
      ble.on('BLEDeviceFind', this.found)
      this.scanning = true
      ble.startBLEScan([{}])
      this.status = '正在查找附近设备，点选自己的设备查看服务。'
      this.timer = setTimeout(() => {
        this.stop()
        this.status = '扫描结束，发现 ' + this.devices.length + ' 台设备。'
      }, 15000)
    } catch (e) {
      this.stop()
      this.status = '扫描失败，请检查蓝牙开关及权限。' + String(e)
    }
  }
  inspect(item: ble.ScanResult) {
    this.stop()
    this.release()
    this.details = ''
    this.status = '正在连接 ' + (item.deviceName || item.deviceId)
    try {
      let c = ble.createGattClientDevice(item.deviceId)
      this.client = c
      c.on('BLEConnectionStateChange', async (s: ble.BLEConnectionChangeState) => {
        if (this.client !== c) return
        if (s.state === constant.ProfileConnectionState.STATE_CONNECTED) {
          try {
            let list = await c.getServices()
            if (this.client !== c) return
            let lines: string[] = []
            for (let svc of list) {
              lines.push('服务  ' + svc.serviceUuid)
              for (let ch of svc.characteristics) lines.push('    ' + ch.characteristicUuid)
            }
            this.details = lines.join('\n')
            this.status = (item.deviceName || item.deviceId) + ' · ' + list.length + ' 项服务，已断开'
          } catch {
            if (this.client !== c) return
            this.status = '无法读取服务。'
          }
          this.release()
        } else if (s.state === constant.ProfileConnectionState.STATE_DISCONNECTED) {
          this.status = '连接已断开，请检查设备是否被其他应用占用。'
          this.release()
        }
      })
      c.connect()
      this.timer = setTimeout(() => {
        if (this.client === c) {
          this.release()
          this.status = '连接超时，请唤醒设备后重试。'
        }
      }, 20000)
    } catch (e) {
      this.release()
      this.status = '连接失败 ' + String(e)
    }
  }
  build() {
    Column({ space: 14 }) {
      Text('骑行助手').fontSize(30).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
      Text('蓝牙检测   /   只读模式').fontColor('#A7F4BC').fontSize(15)
      Text(this.status).fontColor('#D1E7E3').fontSize(16)
      Button(this.scanning ? '停止扫描' : '扫描附近设备').width('100%').backgroundColor('#A7F4BC').fontColor('#10312F')
        .onClick(() => {
          if (this.scanning) {
            this.stop()
            this.status = '已停止扫描'
          } else this.scan()
        })
      List({ space: 8 }) {
        if (this.details.length > 0) {
          ListItem() { Text(this.details).fontColor('#FFFFFF').fontSize(13).copyOption(CopyOptions.LocalDevice) }
        }
        ForEach(this.devices, (item: ble.ScanResult) => {
          ListItem() {
            Column({ space: 6 }) {
              Text(item.deviceName || '未命名设备').fontColor('#FFFFFF').fontSize(18)
              Text(item.deviceId + '    ' + item.rssi + ' dBm').fontColor('#A1C3BD').fontSize(14)
            }.width('100%').alignItems(HorizontalAlign.Start).padding(16).backgroundColor('#183F3D').borderRadius(16)
          }.onClick(() => this.inspect(item))
        }, (item: ble.ScanResult) => item.deviceId + item.deviceName)
      }.layoutWeight(1).width('100%')
    }.padding({ top: 58, left: 20, right: 20, bottom: 32 }).alignItems(HorizontalAlign.Start)
    .width('100%').height('100%').backgroundColor('#0B2928')
  }
}
