import assert from 'node:assert/strict'
import {GearReader} from '../entry/src/main/ets/pages/Gears.ts'
import {webRide,recordPage,trustedPage,VISIBLE_ROWS,sameRide} from '../entry/src/main/ets/pages/WebRows.ts'
assert(!trustedPage('https://u.onelap.cn.invalid/recordPage'))
assert(!trustedPage('http://u.onelap.cn/recordPage'))
assert(recordPage('https://u.onelap.cn/recordPage?x=1'))
assert(!recordPage('https://u.onelap.cn/login'))
const fn=new Function('location','document','return '+VISIBLE_ROWS)
assert.equal(fn({origin:'https://u.onelap.cn',pathname:'/login'},{}),'[]')
const row='日期 2026-10-25 13:34:00|骑行名称 沿海骑行|距离 (km) 36.57|时长 02:02:32|累计爬升(m) 249'
const page=fn({origin:'https://u.onelap.cn',pathname:'/recordPage'},{querySelectorAll:()=>[],body:{innerText:row}})
const ride=webRide(JSON.parse(page)[0])
assert.equal(ride.km,36.57)
assert.equal(ride.climb,249)
assert.equal(ride.title,'沿海骑行')
assert.equal(Math.round(ride.minutes*60),7352)
assert(!webRide('2026-10-25 13:34:00 | 15 km/h'))
assert(!webRide('跑步 2026年10月25日 6km 00:40:00'))
assert(sameRide(ride,{...ride,id:'other',km:36.569}))
const g=new GearReader()
let time=10000
const packet=(v,c)=>new Uint8Array([139,244,34,1,c,0,v,236,89,0,0]).buffer
for(const gear of [3,4,5,3]){
  g.begin(gear,time)
  for(let i=0;i<5;i++)g.observe(packet(gear+10,i),time+i*900)
  g.finish()
  time+=6000
}
g.observe(packet(14,6),time)
assert.equal(g.value(time),'4')
assert.equal(g.value(time+6000),'—')
g.observe(packet(16,1),time)
assert.equal(g.value(time),'—')
console.log('Web origin guard, visible rows, metric parsing, duplicate detection and gear calibration passed')
