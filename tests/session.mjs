import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'

const source = readFileSync(new URL('../entry/src/main/ets/pages/Onelap.ets', import.meta.url), 'utf8')
const code = stripTypeScriptTypes(source.replace(/^import .+$/gm, '').replace('export class', 'class'))
const requests = []
const replies = [
  '{"code":0,"data":{"token":"mock-session"}}',
  '{"code":200,"data":{"list":[{"id":9876543210123456789}],"pagination":{"total":51,"has_more":false}}}',
  '{"code":401,"data":{}}'
]
let destroyed = 0
const http = {
  RequestMethod: { POST:'POST' }, HttpDataType:{ STRING:'text' },
  createHttp: () => ({
    async request(url, options) {
      requests.push({url, options})
      return {responseCode:200, result:replies.shift()}
    },
    destroy() { destroyed++ }
  })
}
const crypto = {createMd: () => ({async update() {}, async digest(){ return {data:[0,10,255]} }})}
const Client = new Function('http','cryptoFramework','util','canIUse', code+'\nreturn Onelap')(
  http,crypto,{TextEncoder:class {encodeInto(s){return new TextEncoder().encode(s)}}},()=>true)
const client = new Client()
await assert.rejects(client.list(1))
await client.login('fixture','local-test')
assert.equal(requests[0].url,'https://www.onelap.cn/api/login')
assert.equal(requests[0].options.multiFormDataList[1].data,'000aff')
assert.equal((await client.list(2))[0].id,'9876543210123456789')
assert.equal(client.total,51)
assert.equal(client.more,false)
assert.equal(requests[1].options.header.Authorization,'mock-session')
assert.deepEqual(JSON.parse(requests[1].options.extraData), {page:2,limit:50})
await assert.rejects(client.detail('../bad'))
await assert.rejects(client.list(3))
client.clear()
await assert.rejects(client.list(1))
assert.equal(requests.length,3)
assert.equal(destroyed,3)
assert.ok(requests.every(r=>r.options.maxRedirects===0 && r.options.usingCache===false))
console.log('Mock login, pagination, ID precision, error handling and logout passed')
