export interface Ride {
  id: string
  date: string
  title: string
  km: number
  minutes: number
  climb: number
  note: string
}

export function day(d: Date): string {
  return d.getFullYear() + '-' + String(d.getMonth()+1).padStart(2,'0') + '-' + String(d.getDate()).padStart(2,'0')
}

export function validRide(r: Ride): boolean {
  let d = new Date(r.date + 'T12:00:00')
  return /^\d{4}-\d{2}-\d{2}$/.test(r.date) && day(d) === r.date && r.date <= day(new Date()) &&
    r.km > 0 && r.km <= 50000 && r.minutes > 0 && r.minutes <= 525600 &&
    r.climb >= 0 && r.climb <= 500000 && Number.isInteger(r.climb) &&
    r.title.trim().length > 0 && r.title.length <= 50 && r.note.length <= 300
}

export function filterPeriod(list: Ride[], period: number, now: Date): Ride[] {
  if (period === 0) return list
  let start = new Date(now.getTime())
  if (period === 1) start.setDate(now.getDate() - (now.getDay()+6)%7)
  if (period === 2) start.setDate(1)
  if (period === 3) start.setMonth(0,1)
  let min = day(start)
  let max = day(now)
  return list.filter((r: Ride) => r.date >= min && r.date <= max)
}

export class Stats {
  km: number = 0
  minutes: number = 0
  climb: number = 0
  longest: number = 0
  speed: number = 0
  constructor(list: Ride[]) {
    for (let r of list) {
      this.km += r.km
      this.minutes += r.minutes
      this.climb += r.climb
      this.longest = Math.max(r.km, this.longest)
    }
    if (this.minutes > 0) this.speed = this.km * 60 / this.minutes
  }
}

export function duration(min: number): string {
  let m = Math.round(min)
  return Math.floor(m / 60) + '时' + String(m%60).padStart(2,'0') + '分'
}

function distance(a: number, b: number, x: number, y: number): number {
  let f = Math.PI / 180
  let h = Math.sin((a-x)*f/2)**2 + Math.cos(a*f)*Math.cos(x*f)*Math.sin((b-y)*f/2)**2
  return 12742 * Math.asin(Math.sqrt(Math.min(1,h)))
}

// Only store the summary. Track segments are never joined across a recording gap.
export function fromGpx(xml: string): Ride {
  let km = 0
  let climb = 0
  let ms = 0
  let first = -1
  let hasHeight = false
  let segments = xml.match(/<trkseg\b[^>]*>[\s\S]*?<\/trkseg>/gi)
  if (!segments) throw new Error('需要含轨迹段的 GPX 文件')
  for (let seg of segments) {
    let pattern = /<trkpt\b([^>]*)>([\s\S]*?)<\/trkpt>/gi
    let point = pattern.exec(seg)
    let last = -1
    let x = 0
    let y = 0
    let z = NaN
    while (point) {
      let lat = /\blat=["']([^"']+)["']/.exec(point[1])
      let lon = /\blon=["']([^"']+)["']/.exec(point[1])
      let time = /<time>([^<]+)<\/time>/i.exec(point[2])
      let ele = /<ele>([^<]+)<\/ele>/i.exec(point[2])
      if (!lat || !lon || !time) throw new Error('轨迹缺少时间或坐标')
      let a = Number(lat[1])
      let b = Number(lon[1])
      let t = Date.parse(time[1].trim())
      let e = ele ? Number(ele[1]) : NaN
      if (!(Math.abs(a)<=90 && Math.abs(b)<=180 && t>=0 && t>=last)) throw new Error('轨迹无效')
      if (first < 0) first = t
      if (last >= 0) {
        km += distance(a,b,x,y)
        ms += t-last
        if (Number.isFinite(e) && Number.isFinite(z)) {
          hasHeight = true
          climb += Math.max(0,e-z)
        }
      }
      last=t
      x=a
      y=b
      z=e
      point=pattern.exec(seg)
    }
  }
  if (!(km>0 && ms>0)) throw new Error('没有完整的骑行轨迹')
  return { id: String(Date.now()), date: day(new Date(first)), title: 'GPX 骑行', km: Number(km.toFixed(2)),
    minutes: Math.max(1,Math.round(ms/60000)), climb: Math.round(climb),
    note: hasHeight ? 'GPX 导入 · 按轨迹段计时，含停留时间。爬升为海拔差累加估算。' : 'GPX 导入 · 缺少海拔，爬升暂记为 0。' }
}

export class Palette {
  ink: string = '#18283F'
  muted: string = '#586B81'
  card: string = '#FFFFFF'
  bg: string = '#F2F5FA'
  tint: string = '#E8F2FF'
  blue: string = '#176AE7'
  soft: string = '#EAF2FF'
  dark: boolean = false
  constructor(dark: boolean, accent: number) {
    this.dark = dark
    this.blue = (dark ? ['#74ACFF','#40D6BF','#B29DFF','#FF986B','#FF84A6'] :
      ['#1467DD','#007D71','#7552D5','#C14F18','#C33668'])[accent]
    if (dark) {
      this.ink = '#EFF5FF'
      this.muted = '#A6B6CB'
      this.card = '#19232F'
      this.bg = '#0C121C'
    }
    this.tint = (dark ? '#38' : '#25') + this.blue.slice(1)
    this.soft = (dark ? '#30' : '#19') + this.blue.slice(1)
  }
}

export class Week {
  values: number[] = [0,0,0,0,0,0,0]
  peak: number = 0
  km: number = 0
  constructor(rows: Ride[], now: Date) {
    for (let r of filterPeriod(rows,1,now)) {
      let n = (new Date(r.date+'T12:00:00').getDay()+6)%7
      this.values[n] += r.km
      this.km += r.km
      this.peak = Math.max(this.values[n],this.peak)
    }
  }
}
