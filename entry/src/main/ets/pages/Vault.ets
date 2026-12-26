import { BusinessError } from '@kit.BasicServicesKit'
import asset from '@ohos.security.asset'
import { util } from '@kit.ArkTS'

function queryFor(alias:string):asset.AssetMap {
  let query:asset.AssetMap=new Map()
  query.set(asset.Tag.ALIAS,new util.TextEncoder().encodeInto('rideprobe.v1.'+alias))
  return query
}
function read(alias:string):string {
  let q=queryFor(alias)
  q.set(asset.Tag.RETURN_TYPE,asset.ReturnType.ALL)
  try {
    let results=asset.querySync(q)
    if(!results.length) return ''
    return util.TextDecoder.create('utf-8').decodeToString(results[0].get(asset.Tag.SECRET) as Uint8Array)
  } catch(e) {
    if((e as BusinessError).code===asset.ErrorCode.NOT_FOUND) return ''
    throw new Error('安全存储暂不可用')
  }
}
function write(alias:string,value:string) {
  let q=queryFor(alias)
  q.set(asset.Tag.SECRET,new util.TextEncoder().encodeInto(value))
  q.set(asset.Tag.SYNC_TYPE,asset.SyncType.NEVER)
  q.set(asset.Tag.ACCESSIBILITY,asset.Accessibility.DEVICE_UNLOCKED)
  q.set(asset.Tag.CONFLICT_RESOLUTION,asset.ConflictResolution.OVERWRITE)
  asset.addSync(q)
}
function drop(alias:string) {
  try {asset.removeSync(queryFor(alias))} catch(e) {
    if((e as BusinessError).code!==asset.ErrorCode.NOT_FOUND) throw new Error('会话删除失败')
  }
}
export class Vault {
  private last:string=''
  load():string[] {
    let marker=read('active')
    if(!/^[ab][1-9]$/.test(marker)) return []
    let raw=''
    for(let i=0;i<Number(marker[1]);i++) raw+=read(marker[0]+i)
    let parts=JSON.parse(raw) as string[]
    if(!Array.isArray(parts) || parts.length!==4 || !parts[0] ||
      parts.some((s:string)=>typeof s!=='string'||/[\r\n]/.test(s))) throw new Error()
    this.last=raw
    return parts
  }
  save(tokens:string[]) {
    let raw=JSON.stringify(tokens)
    if(raw===this.last) return
    if(!tokens[0] || !/^[\x20-\x7e]+$/.test(raw) || raw.length>8100) throw new Error()
    let old=read('active')
    let slot=old.startsWith('a')?'b':'a'
    let count=Math.ceil(raw.length/900)
    for(let i=0;i<count;i++) write(slot+i,raw.slice(i*900,(i+1)*900))
    write('active',slot+count)
    this.last=raw
    if(/^[ab][1-9]$/.test(old)) for(let i=0;i<Number(old[1]);i++) drop(old[0]+i)
  }
  forget() {
    this.last=''
    drop('active')
    for(let key of ['a','b']) for(let i=0;i<9;i++) drop(key+i)
  }
}
