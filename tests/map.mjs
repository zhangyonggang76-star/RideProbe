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

const points=[[36.08,120.38],[36.16,120.49]]
for(const [w,h] of [[348,286],[380,754],[680,326]]){
  const fit=new MapFrame(points,w+96,h+96,undefined,48)
  assert(fit.points.every(([x,y])=>x>=68 && y>=68 && x<=w+28 && y<=h+28))
  for(const factor of [0.6,1.23,2.7]){
    const focus=new MapFrame(points,w,h,new Viewport(36.08,120.38,11))
    const x=focus.points[1][0], y=focus.points[1][1]
    const next=focus.anchored(x-w/2,y-h/2,factor)
    const after=new MapFrame(points,w,h,next)
    assert(Math.abs(after.points[1][0]-x)<2 && Math.abs(after.points[1][1]-y)<2)
    assert(Math.abs(next.zoom-11-Math.log2(factor))<0.00001)
  }
}
console.log('Embedded and full-screen bounds, overscan and anchored pinch passed')

import {places} from '../entry/src/main/ets/pages/LocalMap.ts'
const hits=places(bytes,Buffer.from('香港中路'),b=>Buffer.from(b).toString('utf8'))
assert(hits.some(h=>h.name==='香港中路'&& h.lon>120 && h.lon<121 && h.lat>36 && h.lat<37))
console.log('Offline street search passed')
