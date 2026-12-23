import type { Activity } from './Cloud'
export interface Ride {
  id: string
  date: string
  title: string
  km: number
  minutes: number
  climb: number
  note: string
  detail?: RideDetail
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

// Keep segments separate on the map.
export function fromGpx(xml: string): Ride {
  let track = new Sampler()
  let detail = new RideDetail()
  let segment = 0
  let km = 0
  let climb = 0
  let ms = 0
  let first = -1
  let hasHeight = false
  let segments = xml.match(/<trkseg\b[^>]*>[\s\S]*?<\/trkseg>/gi)
  if (!segments) throw new Error('需要含轨迹段的 GPX 文件')
  for (let seg of segments) {
    segment++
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
      let pace = last>=0 && t>last ? Number((distance(a,b,x,y)*3600000/(t-last)).toFixed(2)) : -1
      track.add([a,b,pace,Number.isFinite(e)?e:-9999,-1,-1,-1,segment])
      last=t
      x=a
      y=b
      z=e
      point=pattern.exec(seg)
    }
  }
  if (!(km>0 && ms>0)) throw new Error('没有完整的骑行轨迹')
  detail.started=first
  detail.samples=track.finish()
  return { detail:detail, id: String(Date.now()), date: day(new Date(first)), title: 'GPX 骑行', km: Number(km.toFixed(2)),
    minutes: Math.max(1,Math.round(ms/60000)), climb: Math.round(climb),
    note: hasHeight ? 'GPX 导入 · 按轨迹段计时，含停留时间。爬升为海拔差累加估算。' : 'GPX 导入 · 缺少海拔，爬升暂记为 0。' }
}

export class Palette {
  ink: string = '#16171B'
  muted: string = '#666970'
  card: string = '#FFFFFF'
  bg: string = '#F2F3F5'
  tint: string = '#E8F2FF'
  blue: string = '#176AE7'
  soft: string = '#EAF2FF'
  dark: boolean = false
  constructor(dark: boolean, accent: number) {
    this.dark = dark
    this.blue = (dark ? ['#74ACFF','#40D6BF','#B29DFF','#FF986B','#FF84A6'] :
      ['#0958F5','#007D71','#7552D5','#C14F18','#C33668'])[accent]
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

class FitLayout {
  message: number = 0
  little: boolean = true
  length: number = 0
  offsets: Map<number,number> = new Map()
  sizes: Map<number,number> = new Map()
}

function fitNumber(view: DataView, start: number, layout: FitLayout, key: number, missing:number=0): number {
  let offset = layout.offsets.get(key)
  if (offset === undefined) return missing
  let pos = start + offset
  switch(layout.sizes.get(key)) {
    case 1: return view.getUint8(pos)===255 ? missing : view.getUint8(pos)
    case 2: return view.getUint16(pos,layout.little)===65535 ? missing : view.getUint16(pos,layout.little)
    case 4: return view.getUint32(pos,layout.little)===4294967295 ? missing : view.getUint32(pos,layout.little)
    default: return missing
  }
}

export interface Lap {
  km: number
  seconds: number
  hr: number
  watts: number
}

export class RideDetail {
  coast:number=-1
  timer:number=0
  average:number=0
  stress:number=-1
  intensity:number=-1
  ftp:number=0
  work:number=-1
  ascent:number=-1
  analyzed:boolean=false
  started: number = 0
  elapsed: number = 0
  topSpeed: number = 0
  calories: number = 0
  hr: number = 0
  maxHr: number = 0
  cadence: number = 0
  maxCadence: number = 0
  watts: number = 0
  maxWatts: number = 0
  descent: number = 0
  powerNP: number = 0
  laps: Lap[] = []
  // Latitude, longitude, speed (km/h), height (m), bpm, rpm, watts, segment.
  samples: number[][] = []
}

class Sampler {
  rows: number[][] = []
  stride: number = 1
  count: number = 0
  last: number[] = []
  add(row: number[]) {
    this.last = row
    if (this.count++ % this.stride !== 0) return
    this.rows.push(row)
    if (this.rows.length >= 1600) {
      this.rows = this.rows.filter((v:number[],i:number)=>i%2===0)
      this.stride *= 2
    }
  }
  finish(): number[][] {
    if (this.count && (this.count-1)%this.stride!==0) this.rows.push(this.last)
    return this.rows
  }
}

export function clockTime(seconds:number):string {
  let n = Math.round(seconds)
  return String(Math.floor(n/3600)).padStart(2,'0')+':'+String(Math.floor(n/60)%60).padStart(2,'0')+':'+String(n%60).padStart(2,'0')
}

function coordinate(v:DataView, i:number, def:FitLayout, key:number):number {
  let offset=def.offsets.get(key)
  if (offset===undefined || def.sizes.get(key)!==4) return 999
  let n=v.getInt32(i+offset,def.little)
  return n===2147483647?999:Number((n*180/2147483648).toFixed(6))
}

function speed(raw:number):number {
  return Number((raw*0.0036).toFixed(2))
}

export function fromFit(data: ArrayBuffer): Ride {
  let v=new DataView(data)
  if (data.byteLength<14 || v.getUint32(8)!==0x2e464954) throw new Error('FIT header')
  let i=v.getUint8(0)
  let end=i+v.getUint32(4,true)
  if (i<12 || end+2>data.byteLength) throw new Error('FIT length')
  let crc=0
  for (let j=0;j<end+2;j++) {
    crc^=v.getUint8(j)
    for (let b=0;b<8;b++) crc=(crc&1)!==0 ? (crc>>>1)^0xa001 : crc>>>1
  }
  if (crc!==0) throw new Error('FIT checksum')
  let layouts=new Map<number,FitLayout>()
  let timestamp=0
  let distance=0
  let durationMs=0
  let ascent=0
  let track=new Sampler()
  let detail=new RideDetail()
  let sessions=0
  let hasOtherSport=false
  while (i<end) {
    let tag=v.getUint8(i++)
    let compressed=(tag&128)!==0
    let id=compressed ? (tag>>5)&3 : tag&15
    if (!compressed && (tag&64)!==0) {
      let def=new FitLayout()
      i++
      def.little=v.getUint8(i++)===0
      def.message=v.getUint16(i,def.little)
      i+=2
      let fields=v.getUint8(i++)
      for (let k=0;k<fields;k++) {
        let key=v.getUint8(i)
        let length=v.getUint8(i+1)
        def.offsets.set(key,def.length)
        def.sizes.set(key,length)
        def.length+=length
        i+=3
      }
      if ((tag&32)!==0) {
        let dev=v.getUint8(i++)
        for (let k=0;k<dev;k++) {
          def.length+=v.getUint8(i+1)
          i+=3
        }
      }
      layouts.set(id,def)
    } else {
      let def=layouts.get(id)
      if (!def || i+def.length>end) throw new Error('Incomplete record')
      if (def.message===20) {
        let alt=fitNumber(v,i,def,78,fitNumber(v,i,def,2,-1))
        let sp=fitNumber(v,i,def,73,fitNumber(v,i,def,6,-1))
        let lat=coordinate(v,i,def,0)
        let lon=coordinate(v,i,def,1)
        track.add([lat,lon,sp>=0?speed(sp):-1,alt>=0?alt/5-500:-9999,fitNumber(v,i,def,3,-1),
          fitNumber(v,i,def,4,-1),fitNumber(v,i,def,7,-1),0])
      }
      if (def.message===19 && detail.laps.length<500) {
        let seconds=(fitNumber(v,i,def,8)||fitNumber(v,i,def,7))/1000
        if (seconds>0) detail.laps.push({km:fitNumber(v,i,def,9)/100000,seconds:seconds,
          hr:fitNumber(v,i,def,15),watts:fitNumber(v,i,def,19)})
      }
      if (def.message===18 && fitNumber(v,i,def,5)!==2) hasOtherSport=true
      if (def.message===18 && fitNumber(v,i,def,5)===2) {
        sessions++
        detail.elapsed+=fitNumber(v,i,def,7)/1000
        detail.calories+=fitNumber(v,i,def,11)
        detail.topSpeed=Math.max(detail.topSpeed,speed(fitNumber(v,i,def,125)||fitNumber(v,i,def,15)))
        detail.hr=fitNumber(v,i,def,16)
        detail.maxHr=Math.max(detail.maxHr,fitNumber(v,i,def,17))
        detail.cadence=fitNumber(v,i,def,18)
        detail.maxCadence=Math.max(detail.maxCadence,fitNumber(v,i,def,19))
        detail.watts=fitNumber(v,i,def,20)
        detail.maxWatts=Math.max(detail.maxWatts,fitNumber(v,i,def,21))
        detail.descent+=fitNumber(v,i,def,23)
        detail.powerNP=fitNumber(v,i,def,34)
        let start=fitNumber(v,i,def,2)
        if (start>0 && (!timestamp || start<timestamp)) timestamp=start
        distance+=fitNumber(v,i,def,9)
        durationMs+=fitNumber(v,i,def,8) || fitNumber(v,i,def,7)
        ascent+=fitNumber(v,i,def,22)
      }
      i+=def.length
    }
  }
  if (i!==end || !timestamp || !distance || !durationMs) throw new Error('Missing cycling session')
  detail.ascent=ascent
  detail.started=(timestamp+631065600)*1000
  if (sessions>1) detail.hr=detail.watts=detail.cadence=detail.powerNP=0
  if (hasOtherSport) detail.laps=[]
  else detail.samples=track.finish()
  return {detail:detail,id:String(Date.now()),date:day(new Date(detail.started)),title:'FIT 骑行',
    km:Number((distance/100000).toFixed(3)),minutes:Number((durationMs/60000).toFixed(3)),climb:ascent,
    note:''}
}

export function analyze(d:RideDetail,r:Activity):void {
  d.elapsed=Number(r.totalTime || r.total_time)||d.elapsed
  d.timer=Number(r.time)||0
  d.coast=r.coasting_time==null?-1:Number(r.coasting_time)
  d.ascent=Math.round(Number(r.elevation || r.total_ascent)||Math.max(0,d.ascent || 0))
  d.hr=Number(r.avgHeart)||d.hr
  d.maxHr=Number(r.maxHeart)||d.maxHr
  d.average=Number(r.avgSpeed)||0
  d.topSpeed=Number(r.maxSpeed)||d.topSpeed
  d.watts=Number(r.avgPower)||d.watts
  d.maxWatts=Number(r.maxPower)||d.maxWatts
  d.cadence=Number(r.avgCadence)||d.cadence
  d.maxCadence=Number(r.maxCadence)||d.maxCadence
  d.calories=Math.round(Number(r.cal)||d.calories)
  d.powerNP=Number(r.NP)||d.powerNP
  d.ftp=Number(r.FTP)||0
  d.intensity=r.IF!=null?Number(r.IF):d.ftp>0?d.powerNP/d.ftp:-1
  d.stress=r.TSS!=null?Number(r.TSS):-1
  d.work=r.totalWork!=null?Number(r.totalWork):-1
  d.analyzed=true
}
