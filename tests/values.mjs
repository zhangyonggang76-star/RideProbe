import assert from 'node:assert/strict'
import { shortId, family, decode, allowed } from '../entry/src/main/ets/pages/Values.ts'
const buf = (...bytes) => new Uint8Array(bytes).buffer
assert.equal(family('PES1_12345'), 'PES 电变')
assert.equal(family('C506SE_12345'), 'C506 SE 码表')
assert.equal(family('secret'), '蓝牙设备')
assert.equal(shortId('00002a19-0000-1000-8000-00805f9b34fb'), '2A19')
assert.equal(shortId('00002a19-0000-1000-8000-00805f9b34fc').length, 36)
assert(allowed('180F','2A19'))
assert(allowed('180A','2A26'))
assert(!allowed('180A','2A25'))
assert(!allowed('180A','2A19'))
assert(!allowed('8CE5CC01','2A19'))
assert.equal(decode('2A19',buf(0)), '0%')
assert.equal(decode('2A19',buf(100)), '100%')
for (const b of [buf(),buf(255),buf(101),buf(2,0)]) assert.equal(decode('2A19',b), '')
assert.equal(decode('2A26',new TextEncoder().encode('版本1.2\0test').buffer), '固件   版本1.2')
assert.equal(decode('2A26',buf(255)), '')
assert.equal(decode('2A25',buf(65)), '')
import { channel, preview } from '../entry/src/main/ets/pages/Values.ts'
const suffix = '-0A4D-11E9-AB14-D663BD873D93'
const svc = '8CE5CC01' + suffix
for (const k of ['04','05','06']) assert.equal(channel(svc, '8CE5CC' + k + suffix), k)
assert.equal(channel('180F','2A19'),'电量')
assert.equal(channel('180A','2A19'),'')
assert.equal(channel(svc,'8CE5CC05' + suffix + '0'),'')
assert.equal(channel('180F','8CE5CC05' + suffix),'')
assert.equal(channel(svc,'8CE5CC07' + suffix),'')
assert.equal(preview(buf(0,15,255)), '3 B  00 0F FF')
assert(!preview(new ArrayBuffer(24)).includes('…'))
assert(preview(new ArrayBuffer(25)).endsWith('…'))
console.log('30 checks passed')
