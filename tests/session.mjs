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
      const reply=await replies.shift()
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
assert.equal(requests[0].url,'https://u.onelap.cn/api/login')
const {header,extraData}=requests[0].options
assert.equal(header['Content-Type'],'application/json')
assert.deepEqual(JSON.parse(extraData),{account:'fixture',password:'000aff'})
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

import {summary} from '../entry/src/main/ets/pages/Cloud.ts'
import {validRide} from '../entry/src/main/ets/pages/Rides.ts'
const view=readFileSync(new URL('../entry/src/main/ets/pages/Index.ets',import.meta.url),'utf8')
const methods=view.slice(view.indexOf('  async signIn()'),view.indexOf('  @Builder',view.indexOf('  async pull(')))
const View=new Function('summary','validRide',stripTypeScriptTypes('class View {\n'+methods+'\n}')+';return View')(summary,validRide)
const db=new Map()
const app=Object.assign(new View(),{vault:{forget(){}},keepSession(){},pauseAuto(){},filterData(){},active:true,ready:true,loginName:'fixture',secret:'local-test',
  website:{async login(){},async userInfo(){},clear(){}},async enrich(ids){this.enriched=ids},cloud:client,rides:[],listRevision:0,sortRides:rows=>rows,persist(){},
  book:{putSync:(id,raw)=>db.set(id,JSON.parse(raw)),async flush(){}}})
const first={id:'ride1',start_time:1704067200,total_distance:12000,total_time:1800}
const page=(list,more)=>JSON.stringify({code:200,data:{list,pagination:{has_more:more}}})
const auth=JSON.stringify({code:0,data:[{token:'array-fixture',user_info:{nickname:'测试骑友'}}]})
const profileReply=JSON.stringify({code:200,data:{userinfo:{nickname:'测试骑友',height:175,weight:70,sex:1,birthday:'2000-01-01'}}})
replies.push(auth,profileReply,page([first],false))
await app.signIn()
assert.equal(app.logged,true)
assert.equal(app.nick,'测试骑友')
assert.equal(app.syncing,false)
assert.equal(requests.at(-1).options.header.Authorization,'array-fixture')
assert.equal(db.get('ol_ride1').km,12)
assert.match(app.syncText,/登录同步完成/)
assert.equal(app.gender,'男')
assert.equal(app.birth,'2000-01-01')
assert.deepEqual(app.enriched,['ol_ride1'])
replies.push(page([first],true),page([{...first,id:'ride2',total_time:0}],true),
  '{"code":200,"data":{"ridingRecord":{"id":999,"total_time":1200}}}',{responseCode:503,result:'{}'})
await app.pull(false)
assert.equal(db.size,2)
assert.equal(db.get('ol_ride2').minutes,20)
assert.match(app.syncText,/已保存 1 条/)
assert.equal(app.rides.length,2)
replies.push('{"code":401,"data":{}}')
await app.pull(false)
assert.equal(app.logged,false)
assert.match(app.syncText,/重新登录/)
for(const data of [[],[{}],[{token:'a'},{token:'b'}]]){
  replies.push(JSON.stringify({code:0,data}))
  await assert.rejects(client.login('fixture','local-test'))
}
const originalTimeout=globalThis.setTimeout
try {
  globalThis.setTimeout=(fn,ms)=>originalTimeout(fn,ms===25000?5:100)
  replies.push(new Promise(()=>{}))
  await assert.rejects(client.login('fixture','local-test'),/超时/)
  await assert.rejects(client.list(1))
} finally {globalThis.setTimeout=originalTimeout}
assert.equal(replies.length,0)
console.log('Array login, first sync, dedup, detail merge, partial save, expiry and timeout passed')

const loginWithRefresh={responseCode:200,header:{'set-cookie':[
  'shared=sample; Domain=.onelap.cn; Path=/; Secure; HttpOnly',
  'local=sample; Path=/; Secure',
  'private=secret; Domain=invalid.example; Path=/',
  'expired=sample; Domain=onelap.cn; Max-Age=0; Path=/']},
  result:'{"code":0,"data":[{"token":"initial","refresh_token":"renew"}]}'}
replies.push(loginWithRefresh,{responseCode:401,result:'{"code":401}'},
  '{"code":200,"data":{"token":"updated"}}',page([first],false))
await client.login('fixture','local-test')
assert.equal((await client.list(1)).length,1)
const [attempt,renewed,retry]=requests.slice(-3)
assert.equal(attempt.options.header.Cookie,'shared=sample; local=sample')
assert.equal(renewed.url,'https://u.onelap.cn/api/token')
assert.equal(renewed.options.header.Cookie,'shared=sample; local=sample')
assert.deepEqual(JSON.parse(renewed.options.extraData),{token:'renew',from:'web',to:'web'})
assert.equal(retry.options.header.Authorization,'updated')
assert.equal(attempt.url,'https://u.onelap.cn/api/otm/ride_record/list')
const prior=requests.length
replies.push({responseCode:403,result:'{"code":403,"msg":"风控"}'})
await assert.rejects(client.list(1),/限制/)
assert.equal(requests.length,prior+1)
client.clear()
replies.push(auth,page([],false))
await client.login('fixture','local-test')
await client.list(1)
assert.equal(requests.at(-1).options.header.Cookie,undefined)
console.log('Scoped cookies, session refresh, refusal and logout passed')

// Generic 403 is not a refresh challenge. A second page must not duplicate the first.
replies.push(loginWithRefresh,{responseCode:403,result:'{"code":403}'})
await client.login('fixture','local-test')
const baseline=requests.length
await assert.rejects(client.list(1),/403/)
assert.equal(requests.length,baseline+1)
assert.equal(client.blocked,true)
client.clear()
const third={...first,id:'ride3'}
const fourth={...first,id:'ride4'}
replies.push(auth,profileReply,page([first,third],true),page([third,fourth],false))
app.loginName='fixture'
app.secret='local-test'
await app.signIn()
assert.equal(db.size,4)
assert.deepEqual(app.enriched,['ol_ride1','ol_ride3','ol_ride4'])
replies.push(page([first,third],true),page([third,fourth],false))
await app.pull(false)
assert.equal(db.size,4)
assert.equal(app.rides.length,4)
assert.equal(JSON.parse(requests.at(-1).options.extraData).page,2)
assert.equal(replies.length,0)
console.log('403 stop and multi-page repeat sync passed')

const website=new Client(true)
replies.push(auth,JSON.stringify({code:200,data:{user_name:'测试',sex:0,height:163,weight:56,birthday:'1990-06-02'}}),
  JSON.stringify({code:200,data:[{nid:42,name:'test'}]}),
  JSON.stringify({code:200,data:{steps:[{path:[{lng:120,lat:36}]}]}}))
await website.login('fixture','local-test')
assert.equal(requests.at(-1).url,'https://www.onelap.cn/api/login')
assert.match(requests.at(-1).options.header['Content-Type'],/multipart/)
await website.userInfo()
assert.equal(website.nickname,'测试')
assert.equal(website.sex,'女')
assert.equal(website.birthday,'1990-06-02')
assert.equal((await website.roads())[0].nid,42)
assert.equal((await website.road('42'))[0].path.length,1)
assert.equal(requests.at(-1).url,'https://www.onelap.cn/api/road/detail/42')
await assert.rejects(website.road('../'))
website.clear()
await assert.rejects(website.roads())
import {roadPoint} from '../entry/src/main/ets/pages/RoadPoint.ts'
const [lat,lng]=roadPoint(39.915,116.404).split(',').map(Number)
assert.ok(Math.abs(lat-39.9073)<0.0002 && Math.abs(lng-116.3914)<0.0002)
assert.throws(()=>roadPoint(NaN,0))
console.log('Website profile, route list and BD-09 conversion passed')

import {analyze,RideDetail} from '../entry/src/main/ets/pages/Rides.ts'
const record={time:1800,totalTime:2000,cal:450,TSS:21.8,NP:0,FTP:180,avgSpeed:20,elevation:72,IF:0,avgHeart:110}
replies.push(auth,JSON.stringify({code:200,data:{ridingRecord:record}}),JSON.stringify({code:200,data:{coasting_time:300}}))
await client.login('fixture','local-test')
const info=new RideDetail()
analyze(info,await client.statistics('test'))
assert.deepEqual([info.elapsed-info.coast,info.ascent,info.intensity,info.calories,info.stress],[1700,72,0,450,21.8])
assert.equal(JSON.parse(requests.at(-1).options.extraData).end_time,2000)
replies.push(auth,'{"code":200}',profileReply)
await website.login('fixture','local-test')
await website.updateProfile('测试骑友',175,70,'2000-01-01')
assert.match(requests.at(-2).url,/changeinfo$/)
assert.match(requests.at(-1).url,/userinfo$/)
const testRoute='<gpx><trkpt lat="1" lon="2"/></gpx>'
await assert.rejects(client.uploadRoute(testRoute))
replies.push('{"code":200}')
await website.uploadRoute(testRoute)
assert.match(requests.at(-1).url,/www[.]onelap[.]cn[/]api[/]road[/]upload[/]gpx$/)
assert.match(requests.at(-1).options.extraData,/name="gpx"/)
assert.ok(requests.at(-1).options.extraData.includes(testRoute))
const fit=new Uint8Array(32)
fit.set([46,70,73,84],8)
replies.push('{"code":200}')
await client.uploadFit(fit.buffer)
assert.match(requests.at(-1).url,/upload[/]fit$/)
assert.match(new TextDecoder().decode(requests.at(-1).options.extraData),/name="jilu"/)
console.log('Cloud analysis, profile update with readback and FIT upload mocks passed')

const restart=new Client()
restart.restore('saved','rotate')
let rotated=0
restart.rotated=()=>rotated++
replies.push({responseCode:401,result:'{"code":401}'},'{"code":200,"data":{"token":"new","refresh_token":"new-refresh"}}',page([],false))
await restart.list(1)
assert.equal(rotated,1)
assert.deepEqual(restart.tokens(),['new','new-refresh'])
replies.push('{"code":200,"data":{"avatar":"https://img.onelap.cn/avatar.png"}}')
await restart.userInfo()
assert.match(restart.avatar,/img.onelap.cn/)
restart.clear()
assert.deepEqual(restart.tokens(),['',''])
assert.equal(restart.avatar,'')
restart.restore('saved','rotate')
replies.push('{"code":200,"data":{"avatar":"https://onelap.cn.invalid/avatar.png"}}')
await restart.userInfo()
assert.equal(restart.avatar,'')
console.log('Restored account refresh and avatar origin checks passed')
