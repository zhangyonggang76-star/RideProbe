import assert from 'node:assert/strict'
import {summary, routePoints, routeXml} from '../entry/src/main/ets/pages/Cloud.ts'
const base={id:'abc-123',start_time:1704067200,total_distance:15600,total_time:1800,total_ascent:180}
const r=summary(base)
assert.equal(r.km,15.6)
assert.equal(r.minutes,30)
assert.equal(r.climb,180)
assert.equal(r.id,'ol_abc-123')
assert.equal(summary({...base,start_time:1704067200000}).date,r.date)
assert.equal(summary({...base,total_distance:0,distance_km:7}).km,7)
assert.equal(summary({...base,total_time:null,duration_s:720}).minutes,12)
for(const p of [{id:''},{id:'../'},{total_time:0},{start_time:'bad'},{total_distance:-1}]) assert.equal(summary({...base,...p}),undefined)
const pts=routePoints('<gpx><rte><rtept lat="23.02" lon="113"/><rtept lon="120" lat="31.5"/></rte></gpx>')
assert.equal(pts.length,2)
assert.deepEqual(routePoints(routeXml(pts,false)),pts)
assert.deepEqual(routePoints(routeXml(pts,true)),pts.slice().reverse())
assert.throws(()=>routePoints('<gpx/>'))
assert.throws(()=>routePoints('<rtept lat="91" lon="119"/><rtept lat="0" lon="1"/>'))
console.log('Cloud summaries and route round trips passed')
