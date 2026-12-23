import assert from 'node:assert/strict'
import {materialStyle,dropTab} from '../entry/src/main/ets/pages/Navigation.ts'
assert.deepEqual([1,2,3,4,5].map(materialStyle),[4,3,2,1,0])
for (const width of [85,103.5,126]) {
  for (let from=0;from<3;from++) {
    for (let to=0;to<3;to++) {
      assert.equal(dropTab(from,(to-from+0.5)*width,width),to)
    }
  }
}
assert.equal(dropTab(0,600,110),2)
assert.equal(dropTab(2,-500,110),0)
assert.equal(dropTab(1,40,0),1)
console.log('Glass intensity and drag targets passed')
