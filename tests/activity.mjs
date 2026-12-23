import assert from 'node:assert/strict'
import {fromFit,clockTime,filterPeriod,Stats,fromGpx} from '../entry/src/main/ets/pages/Rides.ts'
import {MapFrame,series} from '../entry/src/main/ets/pages/Plot.ts'
const chunks=[]
function messages(local,type,fields,rows){
  chunks.push(Buffer.from([64+local,0,0,type,0,fields.length,...fields.flat()]))
  for(const row of rows){
    const raw=Buffer.alloc(fields.reduce((a,f)=>a+f[1],1))
    raw[0]=local
    let p=1
    for(const [i,[,size,format]] of fields.entries()){
      if(format===133) raw.writeIntLE(row[i],p,size)
      else raw.writeUIntLE(row[i],p,size)
      p+=size
    }
    chunks.push(raw)
  }
}
const coord=n=>Math.round(n*2147483648/180)
messages(0,20,[[0,4,133],[1,4,133],[6,2,132],[2,2,132],[3,1,2],[4,1,2],[7,2,132]],
 [[coord(36),coord(-120),5000,2800,142,88,166],[coord(36.02),coord(-119.96),6000,2790,148,0,0],
 [coord(36.05),coord(-119.92),65535,65535,255,255,65535]])
messages(1,19,[[8,4,134],[9,4,134],[15,1,2],[19,2,132]],[[3600000,1700000,139,175]])
messages(2,18,[[2,4,134],[5,1,0],[8,4,134],[7,4,134],[9,4,134],[22,2,132],[11,2,132],[15,2,132],[16,1,2],[18,1,2],[20,2,132],[34,2,132]],
 [[1100000000,2,7352000,10825000,3656900,249,1472,13778,149,86,175,186]])
const packet=Buffer.concat([Buffer.alloc(12),...chunks,Buffer.alloc(2)])
packet[0]=12
packet.writeUInt32LE(packet.length-14,4)
packet.write('.FIT',8)
let c=0
for(let byte of packet.subarray(0,-2)){
  c^=byte
  for(let k=0;k<8;k++) c=c&1?(c>>>1)^0xa001:c>>>1
}
packet.writeUInt16LE(c,packet.length-2)
const r=fromFit(packet.buffer.slice(packet.byteOffset,packet.byteOffset+packet.length))
const d=r.detail
assert.equal(clockTime(r.minutes*60),'02:02:32')
assert.equal(clockTime(d.elapsed),'03:00:25')
assert.deepEqual([r.km,r.climb,d.calories,d.hr,d.watts,d.cadence,d.topSpeed,d.powerNP],[36.569,249,1472,149,175,86,49.6,186])
assert.equal(d.laps[0].km,17)
assert.deepEqual(series(d.samples,6),[166,0])
assert.deepEqual(series(d.samples,3),[60,58])
assert.deepEqual(series(d.samples,2),[18,21.6])
assert.equal(d.samples[0][1],-120)
const frame=new MapFrame(d.samples,336,226)
assert(frame.points.every(([x,y])=>x>=20 && x<=316 && y>=20 && y<=206))
assert(frame.tiles.length>0 && frame.tiles.length<=6)
assert(new MapFrame([[999,999]],330,226).tiles.length===0)
const now=new Date(2026,9,28)
const list=[{...r,date:'2026-10-25'},{...r,date:'2026-10-27'},{...r,date:'2026-09-27'},{...r,date:'2025-11-01'}]
assert.deepEqual([0,1,2,3,0].map(p=>filterPeriod(list,p,now).length),[4,1,2,3,4])
assert.equal(new Stats(filterPeriod(list,1,now)).km,36.569)
console.log('FIT details, GPS projection, zero vs missing values, lap, graphs and period filters passed')

import {planSamples} from '../entry/src/main/ets/pages/Plot.ts'
const draft=planSamples(['36.1000000,120.5000000','36.1010000,120.5010000'],true)
assert.equal(draft[0][0],36.101)
const plan=new MapFrame(draft,340,260)
const view=plan.move(0,0,1)
assert(Math.abs(view.lat-36.1005)<0.00001)
assert.equal(view.zoom,Math.min(18,plan.zoom+1))
assert(plan.move(20,0,0).lon<view.lon)
assert(new MapFrame([],340,260).tiles.length>0)
assert.equal(new MapFrame([draft[0]],340,260).points.length,1)
console.log('Map view, draft points, direction and zoom passed')
