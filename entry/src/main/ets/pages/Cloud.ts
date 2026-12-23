export interface Activity {
  coasting_time?:number
  cal?:number
  FTP?:number
  NP?:number
  TSS?:number
  IF?:number
  avgHeart?:number
  maxHeart?:number
  avgPower?:number
  maxPower?:number
  avgCadence?:number
  maxCadence?:number
  avgSpeed?:number
  maxSpeed?:number
  totalWork?:number
  id?: string | number
  activity_id?: string
  fitUrl?: string
  fit_url?: string
  start_time?: string | number
  start_riding_time?: string | number
  created_at?: string | number
  name?: string
  title?: string
  total_distance?: number
  totalDistance?: number
  distance?: number
  distance_m?: number
  distance_km?: number
  total_time?: number
  totalTime?: number
  duration?: number
  time?: number
  duration_s?: number
  time_seconds?: number
  elevation?: number
  total_ascent?: number
  totalAscent?: number
  ascent?: number
}

export class Summary {
  id: string = ''
  title: string = ''
  km: number = 0
  date: string = ''
  climb: number = 0
  minutes: number = 0
  note: string = '顽鹿云端摘要'
}

function positive(fields: (number | undefined)[]): number {
  for (let field of fields) {
    let v = Number(field)
    if (Number.isFinite(v) && v>0) return v
  }
  return 0
}

export function summary(a: Activity): Summary | undefined {
  if (!a) return undefined
  let key = String(a.id || a.activity_id || '')
  if (!/^[A-Za-z0-9_-]{1,100}$/.test(key)) return undefined
  let raw = a.start_time || a.start_riding_time || a.created_at
  let epoch = Number(raw)
  if (!Number.isFinite(epoch)) epoch = Date.parse(String(raw))
  else if (epoch<100000000000) epoch *= 1000
  if (!Number.isFinite(epoch) || epoch < 946684800000 || epoch > Date.now()+86400000) return undefined
  let d = new Date(epoch)
  let r = new Summary()
  r.date = d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+'-'+String(d.getDate()).padStart(2,'0')
  r.id = 'ol_'+key
  r.title = String(a.name || a.title || '顽鹿骑行').trim().slice(0,50)
  let m = positive([a.total_distance,a.totalDistance,a.distance,a.distance_m]) || Number(a.distance_km)*1000
  let sec = positive([a.total_time,a.totalTime,a.time,a.duration,a.duration_s,a.time_seconds])
  if (!(m>0 && m<=50000000 && sec>0 && sec<=31536000)) return undefined
  r.km = Number((m/1000).toFixed(3))
  r.minutes = Number((sec/60).toFixed(3))
  r.climb = Math.round(positive([a.total_ascent,a.totalAscent,a.ascent,a.elevation]))
  return r
}

export function routePoints(xml: string): string[] {
  let pattern = /<(?:trkpt|rtept)\b([^>]*)>/gi
  let points: string[] = []
  let match = pattern.exec(xml)
  while (match) {
    let lat = /\blat\s*=\s*["']([-+\d.]+)["']/.exec(match[1])
    let lon = /\blon\s*=\s*["']([-+\d.]+)["']/.exec(match[1])
    if (!lat || !lon || !(Math.abs(Number(lat[1]))<=90 && Math.abs(Number(lon[1]))<=180)) throw new Error()
    points.push(Number(lat[1]).toFixed(7)+','+Number(lon[1]).toFixed(7))
    if (points.length>80000) throw new Error()
    match=pattern.exec(xml)
  }
  if (points.length<2) throw new Error()
  return points
}

export function routeXml(points: string[], reverse: boolean): string {
  let rows = reverse ? points.slice().reverse() : points
  return '<?xml version="1.0" encoding="UTF-8"?><gpx creator="RideProbe" version="1.1" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>RideProbe</name><trkseg>'+
    rows.map((p:string)=>'<trkpt lat="'+p.split(',')[0]+'" lon="'+p.split(',')[1]+'"/>').join('\n')+'</trkseg></trk></gpx>'
}
