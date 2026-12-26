// Passive, session-only calibration. Only previously labelled states are displayed.
class Candidate {
  id:string=''
  offset:number=0
  gears:Map<number,number>=new Map()
  value:number=0
  seen:number=0
}
class Capture {
  gear:number=0
  groups:Map<string,number[][]>=new Map()
}
export class GearReader {
  private samples:Capture[]=[]
  private active?:Capture
  private candidates:Candidate[]=[]
  private start:number=0
  status:string='对照码表，选定后拨实际档位后采样。至少采集 3 档，再回到首档复测。'
  get busy():boolean {return this.active!==undefined}
  begin(gear:number,now:number) {
    if(this.busy || gear<1 || gear>13) return
    this.active=new Capture()
    this.active.gear=gear
    this.received=0
    this.best=0
    this.start=now
    this.status='正在采样第 '+gear+' 档，请保持档位不变…'
  }
  private received:number=0
  private best:number=0
  get ready():boolean {return this.best>=4}
  finish() {
    let capture=this.active
    this.active=undefined
    if(!capture) return
    let valid=false
    capture.groups.forEach((rows:number[][])=>{if(rows.length>=2)valid=true})
    if(!valid) {this.status=this.received===0?'未收到电变通知，请唤醒电变并检查 05 / 06 订阅。':'收到 '+this.received+' 帧，未匹配同类帧。保持档位，重新采样。';return}
    this.samples.push(capture)
    if(this.samples.length>32) this.samples.shift()
    this.candidates=[]
    let gears=new Set<number>()
    for(let s of this.samples) gears.add(s.gear)
    let first=this.samples[0]
    if(gears.size<3 || !this.samples.some((s:Capture,i:number)=>i>=3 && s.gear===first.gear)) {
      this.status='已采集 '+gears.size+' 个档位。'+(gears.size<3?'请采集不同档位。':'请回到第 '+first.gear+' 档复测。')
      return
    }
    first.groups.forEach((rows:number[][],id:string)=>{
      for(let i=3;i<rows[0].length;i++) {
        let field=new Candidate()
        field.id=id
        field.offset=i
        let ok=true
        let values=new Set<number>()
        for(let s of this.samples) {
          let group=s.groups.get(id)
          if(!group || group.length<2) {ok=false;break}
          let value=group[0][i]
          if(group.some((r:number[])=>r[i]!==value) || (field.gears.has(value) && field.gears.get(value)!==s.gear)) {ok=false;break}
          field.gears.set(value,s.gear)
          values.add(value)
        }
        if(ok && values.size===gears.size) this.candidates.push(field)
      }
    })
    this.status=this.candidates.length?'已学习 '+gears.size+' 档，仅显示本次已校准的档位，请对照码表核验。':'未找到稳定且可复测的字段，请重置后重试。'
  }
  observe(buf:ArrayBuffer,now:number,channel:string='05') {
    let bytes=new Uint8Array(buf)
    if(this.active) this.received++
    if(bytes.length<4 || bytes.length>128) return
    let row:number[]=[]
    for(let b of bytes) row.push(b)
    let id=channel+'-'+row.length+'-'+row.slice(0,3).join('-')
    if(this.active && now>=this.start && now-this.start<=15000) {
      let group=this.active.groups.get(id)||new Array<number[]>()
      if(group.length<40 && (group.length>0 || this.active.groups.size<48)) {
        group.push(row)
        this.active.groups.set(id,group)
        this.best=Math.max(this.best,group.length)
        this.status='第 '+this.active.gear+' 档 · 已收 '+this.received+' 帧，同类 '+this.best+' 帧。保持档位不变。'
      }
    }
    for(let c of this.candidates) {
      if(c.id===id) {c.value=c.gears.get(row[c.offset])||0;c.seen=now}
    }
  }
  value(now:number):string {
    if(this.busy || !this.candidates.length) return '—'
    let gear=this.candidates[0].value
    return gear && this.candidates.every((c:Candidate)=>now-c.seen<5000 && c.value===gear)?String(gear):'—'
  }
}
