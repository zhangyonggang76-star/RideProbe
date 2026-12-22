export function channel(service: string, key: string): string {
  if (service === '180F' && key === '2A19') return '电量'
  const tail = '-0A4D-11E9-AB14-D663BD873D93'
  if (service !== '8CE5CC01' + tail) return ''
  for (let code of ['04', '05', '06']) {
    if (key === '8CE5CC' + code + tail) return code
  }
  return ''
}

export function preview(buffer: ArrayBuffer): string {
  let bytes = new Uint8Array(buffer)
  let parts: string[] = []
  for (let i = 0; i < Math.min(24, bytes.length); i++) {
    parts.push(bytes[i].toString(16).padStart(2, '0').toUpperCase())
  }
  return bytes.length + ' B  ' + parts.join(' ') + (bytes.length > 24 ? ' …' : '')
}

export function family(name: string): string {
  if (/^C506SE(_|$)/i.test(name)) return 'C506 SE 码表'
  if (/^PES1(_|$)/i.test(name)) return 'PES 电变'
  return '蓝牙设备'
}

export function shortId(raw: string): string {
  return raw.toUpperCase().replace(/^0000([0-9A-F]{4})-0000-1000-8000-00805F9B34FB$/, '$1')
}

export function allowed(service: string, key: string): boolean {
  if (service === '180F') return key === '2A19'
  return service === '180A' && ['2A29', '2A24', '2A26', '2A27', '2A28'].includes(key)
}

export function decode(key: string, buffer: ArrayBuffer): string {
  let bytes = new Uint8Array(buffer)
  if (key === '2A19') return bytes.length === 1 && bytes[0] <= 100 ? bytes[0] + '%' : ''
  let keys = ['2A29', '2A24', '2A26', '2A27', '2A28']
  let labels = ['厂商', '型号', '固件', '硬件', '软件']
  let i = keys.indexOf(key)
  if (i < 0) return ''
  let encoded = ''
  for (let b of bytes) {
    if (!b) break
    encoded += '%' + b.toString(16).padStart(2, '0')
  }
  try {
    let value = decodeURIComponent(encoded).replace(/[\x00-\x1F\x7F]/g, '').trim()
    return value ? labels[i] + '   ' + value : ''
  } catch { return '' }
}

export function infoValue(info: string, label: string): string {
  for (let line of info.split('\n')) {
    if (line.startsWith(label + '   ')) return line.slice(label.length).trim()
  }
  return ''
}
