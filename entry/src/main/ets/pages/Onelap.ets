import { BusinessError } from '@kit.BasicServicesKit'
import { http } from '@kit.NetworkKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { util } from '@kit.ArkTS'
import { Activity } from './Cloud'

interface ProfileData {
  nick_name?: string
  nickname?: string
  nickName?: string
  height?: number
  weight?: number
  height_cm?: number
  weight_kg?: number
}
interface ReplyData extends ProfileData, Activity {
  user?: ProfileData
  profile?: ProfileData
  userInfo?: ProfileData
  user_info?: ProfileData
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
  message?: string
  msg?: string
  code: number
  data?: ReplyData | ReplyData[]
  error?: string
}

export class Onelap {
  diagnostic: string = ''
  private failure(reason: string): Error {
    this.diagnostic = reason
    return new Error(reason)
  }
  private transportError(code: number): Error {
    let reason = '网络请求未完成，请检查手机网络'
    if (code === 201) reason = '应用缺少联网权限'
    if (code === 401) reason = '系统拒绝请求参数，请反馈此错误'
    if (code === 2300006 || code === 2300005) reason = '无法解析域名，请检查 DNS 或切换网络'
    if (code === 2300007) reason = '无法连接顽鹿服务器，请切换网络重试'
    if (code === 2300028) reason = '连接或读取超时，请稍后重试'
    if (code === 2300035 || code === 2300060 || code === 2300077) reason = '安全连接失败，请检查系统时间与网络证书'
    if (code === 2300047) reason = '接口要求跳转，已停止请求，请在顽鹿官网检查登录'
    return this.failure(reason + (Number.isInteger(code) ? '（系统 ' + code + '）' : ''))
  }
  private rejection(status: number, reply: Reply, login: boolean): Error {
    let msg = (String(reply.message || '') + ' ' + String(reply.msg || reply.error || '')).slice(0,512)
    let code = Number(reply.code)
    let tag = '（HTTP ' + status + (Number.isInteger(code) && Math.abs(code)<100000000 ? '，业务 ' + code : '') + '）'
    let reason = login ? '顽鹿未接受登录，暂无法判断账号密码是否正确' : '顽鹿未返回骑行数据'
    if (code===-2 || /风控|risk.control/i.test(msg)) reason = '顽鹿限制了本次访问，请暂停重试并在官网确认账号状态'
    else if (status >= 500) reason = '顽鹿服务暂时异常，请稍后重试'
    else if (status === 429 || /频繁|too many|限流/i.test(msg)) reason = '请求过于频繁，请稍后再试'
    else if (status >= 300 && status < 400) reason = '顽鹿要求跳转，请先在官网检查登录'
    else if (status === 404 || status === 405) reason = '顽鹿接口地址或请求方式可能已变更'
    else if (/验证码|安全验证|人机验证|captcha|verification code/i.test(msg)) reason = '需要额外验证，请在顽鹿官网完成验证'
    else if (/锁定|冻结|locked/i.test(msg)) reason = '账号受限，请在顽鹿官网处理'
    else if (login && /密码.{0,6}(错误|不正确|有误|不对|不匹配)|账[号户]不存在|用户不存在|wrong password|invalid (credentials|password)|incorrect password/i.test(msg)) {
      reason = '顽鹿提示账号或密码有误，请核对网页登录信息'
    } else if (!login && (status === 401 || code === 401)) reason = '登录会话无效，请退出后重新登录'
    else if (status === 403) reason = '顽鹿拒绝访问，请在官网检查账号验证要求'
    else if (status === 400 || status === 415 || status === 422) reason = '顽鹿未接受请求格式，请反馈错误码'
    return this.failure(reason + tag)
  }
  total: number = 0
  more: boolean = true
  nickname: string = ''
  stature: string = ''
  mass: string = ''
  private profile(data:ReplyData) {
    let p=data.user_info || data.userInfo || data.user || data.profile || data
    let nick=p.nickname || p.nick_name || p.nickName
    let h=Number(p.height_cm || p.height)
    let w=Number(p.weight_kg || p.weight)
    if (h>=0.5 && h<=2.6 && !p.height_cm) h*=100
    if (typeof nick==='string') this.nickname=nick.trim().slice(0,24)
    if (h>=50 && h<=260) this.stature=String(Math.round(h*10)/10)
    if (w>=10 && w<=500) this.mass=String(Math.round(w*10)/10)
  }
  private session: string = ''
  private active?: http.HttpRequest
  private generation: number = 0
  expired: boolean = false
  blocked: boolean = false
  private async timed(req:http.HttpRequest,url:string,options:http.HttpRequestOptions):Promise<http.HttpResponse> {
    let timer=-1
    let deadline=new Promise<http.HttpResponse>((resolve,reject)=>{
      timer=setTimeout(()=>{reject(new Error('timeout'))},25000)
    })
    try {
      return await Promise.race([req.request(url,options),deadline])
    } finally { clearTimeout(timer) }
  }
  clear() {
    this.nickname=''
    this.stature=''
    this.mass=''
    this.expired=false
    this.blocked=false
    this.generation++
    this.session = ''
    try { this.active?.destroy() } catch {}
    this.active = undefined
  }
  private async request(url: string, options: http.HttpRequestOptions): Promise<ReplyData> {
    this.diagnostic = ''
    let version = this.generation
    this.blocked=false
    let login = url === 'https://www.onelap.cn/api/login'
    let req = http.createHttp()
    this.active = req
    try {
      options.usingCache = false
      options.connectTimeout = 10000
      options.readTimeout = 18000
      options.maxRedirects = 0
      options.expectDataType = http.HttpDataType.STRING
      let res: http.HttpResponse
      try {
        res = await this.timed(req,url,options)
      } catch (err) {
        if (version!==this.generation) throw new Error()
        if ((err as Error).message==='timeout') throw this.transportError(2300028)
        throw this.transportError(Number((err as BusinessError).code))
      }
      if (version!==this.generation) throw new Error()
      let status = res.responseCode
      let result: Reply = {code:NaN}
      if (typeof res.result === 'string') {
        try {
          let parsed = JSON.parse(res.result.replace(/("(?:id|activity_id)"\s*:\s*)(\d{16,})(?=\s*[,}])/g,'$1"$2"')) as Reply
          if (parsed && typeof parsed === 'object') result = parsed
        } catch {}
      }
      let code=Number(result.code)
      this.blocked=status===429 || status===403 || code===403 || code===-2 || /风控|risk.control/i.test(String(result.msg || result.message || result.error || ''))
      if (!login && (status===401 || code===401)) {
        this.expired=true
        this.session=''
      }
      if (status !== 200 || ![0,200].includes(Number(result.code)) || !result.data) {
        if (status === 200 && !Number.isFinite(Number(result.code)) && !result.msg && !result.message) {
          throw this.failure('服务器已响应，但返回格式异常。请检查网络登录页或反馈接口变化（HTTP 200）')
        }
        throw this.rejection(status,result,login)
      }
      let data=result.data
      if (Array.isArray(data)) {
        if (!login || data.length!==1 || !data[0] || typeof data[0]!=='object') {
          throw this.failure(login?'顽鹿未返回唯一登录会话，请在官网检查账号验证要求':'骑行数据结构异常，请稍后重试')
        }
        return data[0]
      }
      return data
    } finally {
      if (this.active === req) {
        this.active = undefined
        try { req.destroy() } catch {}
      }
    }
  }
  async login(account: string, password: string) {
    this.clear()
    this.diagnostic = ''
    let generation = this.generation
    let timer=-1
    let deadline=new Promise<void>((resolve,reject)=>{
      timer=setTimeout(()=>{
        if (generation===this.generation) {
          this.clear()
          reject(this.failure('登录超过 30 秒，请切换网络后重试'))
        } else reject(new Error())
      },30000)
    })
    try {
      await Promise.race([this.authenticate(account,password,generation),deadline])
    } finally { clearTimeout(timer) }
  }
  private async authenticate(account:string,password:string,generation:number):Promise<void> {
    // Website compatibility only. Do not persist the digest or log requests.

    let digest = ''
    try {
      if (!canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) throw new Error()
      let md = cryptoFramework.createMd('MD5')
      await md.update({data:new util.TextEncoder().encodeInto(password)})
      let hash = (await md.digest()).data
      for (let part of hash) digest += part.toString(16).padStart(2,'0')
    } catch { throw this.failure('手机未能生成登录摘要，尚未向顽鹿发送请求') }
    if (generation!==this.generation) throw new Error()
    let boundary = '----RideProbe' + Date.now().toString(16)
    while (account.includes(boundary)) boundary += 'X'
    let body = '--' + boundary + '\r\nContent-Disposition: form-data; name="account"\r\n\r\n' + account.trim() +
      '\r\n--' + boundary + '\r\nContent-Disposition: form-data; name="password"\r\n\r\n' + digest +
      '\r\n--' + boundary + '--\r\n'
    let data = await this.request('https://www.onelap.cn/api/login',{
      method:http.RequestMethod.POST,
      header:{'Content-Type':'multipart/form-data; boundary=' + boundary,'Accept':'application/json'},
      extraData:body
    })
    if (generation!==this.generation) throw new Error()
    if (typeof data.token !== 'string' || !data.token.trim() || /[\r\n]/.test(data.token)) throw this.failure('顽鹿响应缺少会话令牌，请在官网检查验证要求')
    this.session = data.token.trim()
    this.profile(data)
  }
  async list(page: number): Promise<Activity[]> {
    if (!this.session) throw new Error()
    let data = await this.request('https://otm.onelap.cn/api/otm/ride_record/list',{
      method:http.RequestMethod.POST,
      header:{'Authorization':this.session,'Content-Type':'application/json','Accept':'application/json'},
      extraData:JSON.stringify({page:page,limit:50})
    })
    if (!Array.isArray(data.list)) throw this.failure('已登录，但响应中缺少骑行列表。请稍后重试。')
    this.total=Math.max(Number(data.total)||0,Number(data.count)||0,Number(data.pagination?.total)||0)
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
