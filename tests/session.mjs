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
      const reply=replies.shift()
      if (reply instanceof Error) throw reply
      return typeof reply==='string' ? {responseCode:200,result:reply} : reply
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
const {header,extraData}=requests[0].options
const boundary=header['Content-Type'].split('boundary=')[1]
assert.ok(boundary)
assert.equal(extraData,'--'+boundary+'\r\nContent-Disposition: form-data; name="account"\r\n\r\nfixture\r\n--'+boundary+'\r\nContent-Disposition: form-data; name="password"\r\n\r\n000aff\r\n--'+boundary+'--\r\n')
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
for (const [reply,expected] of [
  [Object.assign(new Error('private'),{code:2300028}), /超时.*2300028/],
  [Object.assign(new Error('private'),{code:2300006}), /DNS/],
  [Object.assign(new Error('private'),{code:2300060}), /证书/],
  [{responseCode:503,result:'private'},/服务暂时异常/],
  [{responseCode:401,result:'{}'},/暂无法判断/],
  [{responseCode:429,result:'{}'},/频繁/],
  ['{"code":4001,"msg":"账号或密码错误 private"}',/账号或密码有误.*4001/],
  ['{"code":4100,"message":"需要验证码"}',/额外验证/],
  ['<html>private</html>',/格式异常/],
  ['{"code":0,"data":{}}',/缺少会话/]
]) {
  replies.push(reply)
  await assert.rejects(client.login('fixture','local-test'),expected)
  assert.doesNotMatch(client.diagnostic,/private|fixture|local-test/)
  await assert.rejects(client.list(1))
}
console.log('Login failure diagnostics passed')
replies.push('{"code":200,"data":{"token":"test","user_info":{"nick_name":"骑友","height":1.78,"weight":65.5}}}')
await client.login('fixture','local-test')
assert.deepEqual([client.nickname,client.stature,client.mass],['骑友','178','65.5'])
client.clear()
assert.equal(client.mass,'')
replies.push('{"code":200,"data":{"token":"test","height":999,"weight":0}}')
await client.login('fixture','local-test')
assert.equal(client.mass+client.stature,'')
console.log('Profile fields, unit conversion and missing values passed')
