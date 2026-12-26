import { stripTypeScriptTypes } from 'node:module'
import { readFileSync, existsSync } from 'node:fs'
import assert from 'node:assert/strict'
const src = readFileSync(new URL('../entry/src/main/ets/pages/HuaweiMap.ets', import.meta.url),'utf8')
const helpers=src.slice(src.indexOf('function location'),src.indexOf('@Component'))+src.slice(src.indexOf('export interface PlaceHit'))
const calls=[]
const navi={async getCyclingRoutes(ctx,p){
  calls.push(p)
  return {routes:[{steps:[{roads:[{polyline:[p.origins[0],p.destination]}]}]}]}
}}
const site={async searchByText(){return {sites:[{}, {name:'测试', location:{latitude:36.01,longitude:120.02}}]}}}
const map={CoordinateType:{},convertCoordinateSync(a,b,p){return {latitude:p.latitude+.01,longitude:p.longitude+.02}}}
const {cyclePath,findPlaces}=new Function('navi','site','map','mapCommon',stripTypeScriptTypes(helpers.replaceAll('export ',''))+';return {cyclePath,findPlaces}')(navi,site,map,map)
const stops=['36,120','36.1,120.1','36.2,120.2']
assert.deepEqual(await cyclePath({},stops),stops.map(s=>s.split(',').map(x=>Number(x).toFixed(7)).join(',')))
assert.equal(calls.length,2)
assert.deepEqual(await findPlaces({},'测试'),[{name:'测试',lat:36,lon:120}])
navi.getCyclingRoutes=async()=>({routes:[]})
await assert.rejects(cyclePath({},stops))
for(const file of ['qingdao.rpmdata','roads.bin','places.tsv'])assert.equal(existsSync(new URL('../entry/src/main/resources/rawfile/'+file,import.meta.url)),false)
console.log('Huawei map, place search and multi-leg route mocks passed')
