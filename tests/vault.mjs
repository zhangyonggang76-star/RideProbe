import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
const src=readFileSync('entry/src/main/ets/pages/Vault.ets','utf8')
const data=new Map()
let stop=false
const alias=q=>new TextDecoder().decode(q.get(1))
const mock={
  Tag:{ALIAS:1,SECRET:2,SYNC_TYPE:3,ACCESSIBILITY:4,CONFLICT_RESOLUTION:5,RETURN_TYPE:6},
  ReturnType:{ALL:0},SyncType:{NEVER:0},Accessibility:{DEVICE_UNLOCKED:2},ConflictResolution:{OVERWRITE:0},
  ErrorCode:{NOT_FOUND:24000002},
  querySync(q){return data.has(alias(q))?[data.get(alias(q))]:[]},
  addSync(q){
    if(stop && alias(q).endsWith('1'))throw new Error('interrupted')
    assert(q.get(2).length<=1024)
    assert.equal(q.get(4),2)
    assert.equal(q.get(3),0)
    data.set(alias(q),q)
  },
  removeSync(q){data.delete(alias(q))}
}
const util={TextEncoder:class{encodeInto(x){return new TextEncoder().encode(x)}},TextDecoder:{create:()=>({decodeToString:x=>new TextDecoder().decode(x)})}}
const Vault=new Function('asset','util',stripTypeScriptTypes(src.replace(/^import .*$/gm,'').replace('export class','class'))+';return Vault')(mock,util)
const first=new Vault()
assert.deepEqual(first.load(),[])
const a=['A'.repeat(905),'B'.repeat(900),'C','D']
first.save(a)
const second=new Vault()
assert.deepEqual(second.load(),a)
stop=true
assert.throws(()=>second.save(['Z'.repeat(999),'new','','']))
assert.deepEqual(new Vault().load(),a)
stop=false
second.save(['Q','R','',''])
assert.deepEqual(new Vault().load(),['Q','R','',''])
second.forget()
assert.deepEqual(new Vault().load(),[])
assert.equal(data.size,0)
console.log('Session restart, interrupted rotation, logout and per-device storage checks passed')
