import assert from 'node:assert/strict'
import {GearReader} from '../entry/src/main/ets/pages/Gears.ts'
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
console.log('Gear calibration passed')

const slow=new GearReader()
const alt=(gear,counter)=>new Uint8Array([10,11,12,counter,gear+40,1,0,0]).buffer
for(const gear of [3,4,5,3]){
  slow.begin(gear,time)
  slow.observe(alt(gear,1),time+100,'06')
  slow.observe(alt(gear,2),time+12700,'06')
  slow.finish()
  time+=16000
}
slow.observe(alt(5,3),time,'05')
assert.equal(slow.value(time),'—')
slow.observe(alt(5,3),time,'06')
assert.equal(slow.value(time),'5')
slow.begin(5,time)
slow.finish()
assert.match(slow.status,/未收到/)
console.log('Slow 06 samples, non-11-byte frames and channel separation passed')
