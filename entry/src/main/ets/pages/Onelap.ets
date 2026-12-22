import { http } from '@kit.NetworkKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { util } from '@kit.ArkTS'
import { Activity } from './Cloud'

interface ReplyData {
  token?: string
  list?: Activity[]
  total?: number
  count?: number
  pagination?: Pagination
  fitUrl?: string
  fit_url?: string
  ridingRecord?: Activity
}
interface Pagination {
  total?: number
  has_more?: boolean
}
interface Reply {
  code: number
  data?: ReplyData
}

export class Onelap {
  total: number = 0
  more: boolean = true
  private session: string = ''
  private active?: http.HttpRequest
  private generation: number = 0
  clear() {
    this.generation++
    this.session = ''
    this.active?.destroy()
    this.active = undefined
  }
  private async request(url: string, options: http.HttpRequestOptions): Promise<ReplyData> {
    let req = http.createHttp()
    this.active = req
    try {
      options.usingCache = false
      options.connectTimeout = 10000
      options.readTimeout = 18000
      options.maxRedirects = 0
      options.expectDataType = http.HttpDataType.STRING
      let res = await req.request(url,options)
      if (res.responseCode !== 200 || typeof res.result !== 'string') throw new Error()
      let result = JSON.parse(res.result.replace(/("(?:id|activity_id)"\s*:\s*)(\d{16,})(?=\s*[,}])/g,'$1"$2"')) as Reply
      if (![0,200].includes(Number(result.code)) || !result.data) throw new Error()
      return result.data
    } catch {
      throw new Error('顽鹿请求失败')
    } finally {
      if (this.active === req) {
        this.active = undefined
        req.destroy()
      }
    }
  }
  async login(account: string, password: string) {
    this.clear()
    let generation = this.generation
    // Website compatibility only. Do not persist the digest or log requests.

    let digest = ''
    try {
    if (canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) {
    let md = cryptoFramework.createMd('MD5')
    await md.update({data:new util.TextEncoder().encodeInto(password)})
    let hash = (await md.digest()).data
    for (let part of hash) digest += part.toString(16).padStart(2,'0')
    } else { throw new Error() }
    } catch { throw new Error('无法处理登录请求') }
    if (generation!==this.generation) throw new Error()
    let data = await this.request('https://www.onelap.cn/api/login',{
      method:http.RequestMethod.POST,
      header:{'Content-Type':'multipart/form-data','Accept':'application/json'},
      multiFormDataList:[{name:'account',contentType:'text/plain',data:account},
        {name:'password',contentType:'text/plain',data:digest}]
    })
    if (generation!==this.generation || typeof data.token !== 'string' || !data.token.trim()) throw new Error()
    this.session = data.token.trim()
  }
  async list(page: number): Promise<Activity[]> {
    if (!this.session) throw new Error()
    let data = await this.request('https://otm.onelap.cn/api/otm/ride_record/list',{
      method:http.RequestMethod.POST,
      header:{'Authorization':this.session,'Content-Type':'application/json','Accept':'application/json'},
      extraData:JSON.stringify({page:page,limit:50})
    })
    if (!Array.isArray(data.list)) throw new Error()
    this.total=Number(data.total || data.count || data.pagination?.total || 0)
    this.more=data.pagination?.has_more !== false
    return data.list
  }
  async detail(id:string): Promise<ReplyData> {
    if (!this.session || !/^[A-Za-z0-9_-]{1,100}$/.test(id)) throw new Error()
    return this.request('https://otm.onelap.cn/api/otm/ride_record/analysis/'+id,{
      method:http.RequestMethod.GET,header:{'Authorization':this.session,'Accept':'application/json'}})
  }
  async fit(id:string): Promise<ArrayBuffer> {
    let data = await this.detail(id)
    let reference = data.fitUrl || data.fit_url || data.ridingRecord?.fitUrl || data.ridingRecord?.fit_url
    if (!reference || typeof reference!=='string' || !this.session) throw new Error()
    let req=http.createHttp()
    this.active=req
    try {
      let code= new util.Base64Helper().encodeToStringSync(new util.TextEncoder().encodeInto(reference))
      let res=await req.request('https://otm.onelap.cn/api/otm/ride_record/analysis/fit_content/'+encodeURIComponent(code),
        {method:http.RequestMethod.GET,header:{'Authorization':this.session,'Accept':'application/octet-stream'},
          expectDataType:http.HttpDataType.ARRAY_BUFFER,usingCache:false,maxRedirects:0,readTimeout:30000,connectTimeout:10000})
      if(res.responseCode!==200 || !(res.result instanceof ArrayBuffer)) throw new Error()
      let bytes=new Uint8Array(res.result)
      if(bytes.length<14 || bytes[8]!==46 || bytes[9]!==70 || bytes[10]!==73 || bytes[11]!==84) throw new Error()
      if (bytes[0]<12 || bytes[0]+new DataView(res.result).getUint32(4,true)+2>bytes.length) throw new Error()
      return res.result
    } catch { throw new Error('未获取有效 FIT 文件') }
    finally { if(this.active===req){this.active=undefined;req.destroy()} }
  }
}
