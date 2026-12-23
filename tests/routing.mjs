import {RoadGraph} from '../entry/src/main/ets/pages/Routing.ts'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const g=new RoadGraph(readFileSync('entry/src/main/resources/rawfile/roads.bin'))
for(const stops of [['36.063,120.32','36.067,120.38'],['35.96,120.18','35.97,120.19','35.98,120.2']]){
 const path=await g.path(stops)
 assert(path.length>3)
 console.log('route vertices',path.length)
}
await assert.rejects(g.path(['0,0','36,120']))
