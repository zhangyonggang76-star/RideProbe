import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {drawLocal} from '../entry/src/main/ets/pages/LocalMap.ts'
import {MapFrame,Viewport} from '../entry/src/main/ets/pages/Plot.ts'
const bytes=readFileSync(new URL('../entry/src/main/resources/rawfile/qingdao.rpmdata',import.meta.url))
function render(lat,lon,z){
  const frame=new MapFrame([],340,260,new Viewport(lat,lon,z))
  let roads=0,names=0
  const count=drawLocal(bytes,z,frame.originX,frame.originY,340,260,{
    path(k,pts){assert(pts.length>=4 && pts.every(Number.isFinite)); if(k>=5) roads++},
    label(raw){assert(!Buffer.from(raw).toString('utf8').includes('�'));names++}
  })
  console.log(lat,lon,z,count,roads,names)
  return roads
}
for(const [lat,lon] of [[36.065,120.38],[36.106,120.47],[35.96,120.18],[36.31,120.4],[36.27,120.01]]) {
  for (const zoom of [11,14,16]) assert(render(lat,lon,zoom)>0)
}
assert.equal(render(31.23,121.47,14),0)
assert.throws(()=>drawLocal(bytes.subarray(0,60),12,0,0,340,260,{}))
console.log('Qingdao offline vector map and coverage tests passed')
