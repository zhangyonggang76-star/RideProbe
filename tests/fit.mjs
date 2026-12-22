import {fromFit} from '../entry/src/main/ets/pages/Rides.ts'
import assert from 'node:assert/strict'
function fixture(little=true,sport=2) {
  const packet=Buffer.alloc(12+21+16+2)
  packet[0]=12
  packet[1]=0x10
  packet.writeUInt32LE(37,4)
  packet.write('.FIT',8)
  packet.set([0x40,0,little?0:1,little?18:0,little?0:18,5,2,4,134,5,1,0,8,4,134,9,4,134,22,2,132],12)
  const v=new DataView(packet.buffer,packet.byteOffset)
  v.setUint32(34,1100000000,little)
  packet[38]=sport
  v.setUint32(39,5400000,little)
  v.setUint32(43,3150000,little)
  v.setUint16(47,354,little)
  let c=0
  for (let byte of packet.subarray(0,49)) {
    c^=byte
    for(let k=0;k<8;k++) c=c&1?(c>>>1)^0xa001:c>>>1
  }
  v.setUint16(49,c,true)
  return packet.buffer
}
for(const little of [true,false]) {
  const raw=fixture(little)
  const r=fromFit(raw)
  assert.equal(r.km,31.5)
  assert.equal(r.minutes,90)
  assert.equal(r.climb,354)
  assert.throws(()=>fromFit(raw.slice(0,46)))
  new Uint8Array(raw)[42]^=1
  assert.throws(()=>fromFit(raw))
}
assert.throws(()=>fromFit(fixture(true,1)))
console.log('FIT session summary, byte order, truncation, checksum and sport checks passed')
