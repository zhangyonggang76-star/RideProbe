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
