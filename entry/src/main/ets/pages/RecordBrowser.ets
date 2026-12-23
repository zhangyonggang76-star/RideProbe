import { webview } from '@kit.ArkWeb'
import { fileIo as fs } from '@kit.CoreFileKit'
import { RECORD_URL, VISIBLE_ROWS, recordPage, trustedPage, webRide } from './WebRows'
import { Ride, validRide, fromFit } from './Rides'

@Component
export struct RecordBrowser {
  private controller:webview.WebviewController=new webview.WebviewController()
  private downloads:webview.WebDownloadDelegate=new webview.WebDownloadDelegate()
  private path:string=''
  private disposed:boolean=false
  @State busy:boolean=false
  @State note:string='请在顽鹿官方网页登录，打开运动记录后导入当前页。也可在网页选择导出单条 FIT。'
  @State candidates:Ride[]=[]
  @State host:string='u.onelap.cn'
  persistRows:(rows:Ride[])=>Promise<string>=async()=>{return ''}
  closePage:()=>void=()=>{}

  cleanup() {
    if(this.path) {
      try { if(fs.accessSync(this.path)) fs.unlinkSync(this.path) } catch {}
      this.path=''
    }
  }
  aboutToDisappear() {this.disposed=true;this.cleanup()}
  setup() {
    this.disposed=false
    try {
      this.downloads.onBeforeDownload((item:webview.WebDownloadItem)=>{
        try {
          let ctx=this.getUIContext().getHostContext()
          if(!ctx || this.busy || this.disposed || !recordPage(this.controller.getUrl()) ||
            !item.getSuggestedFileName().toLowerCase().endsWith('.fit')) {
            item.cancel()
            this.note='仅支持运动记录页导出的单条 FIT。也可点「读取本页」。'
            return
          }
          this.path=ctx.cacheDir+'/ride-web-'+Date.now()+'.fit'
          this.busy=true
          this.note='正在读取网页导出的 FIT…'
          item.start(this.path)
        } catch {this.cleanup(); this.busy=false; this.note='无法开始导入 FIT。'}
      })
      this.downloads.onDownloadUpdated((item:webview.WebDownloadItem)=>{
        if(this.disposed || item.getReceivedBytes()>8388608) item.cancel()
      })
      this.downloads.onDownloadFailed(()=>{
        this.busy=false
        this.cleanup()
        this.note='下载未完成，支持 8 MB 以内的 FIT。'
      })
      this.downloads.onDownloadFinish((item:webview.WebDownloadItem)=>{
        try {
          if(this.disposed || !this.path || item.getFullPath()!==this.path) throw new Error()
          let size=fs.statSync(this.path).size
          if(size>8388608 || size<14) throw new Error()
          let file=fs.openSync(this.path,fs.OpenMode.READ_ONLY)
          let data=new ArrayBuffer(size)
          try {if(fs.readSync(file.fd,data)!==size) throw new Error()} finally {fs.closeSync(file)}
          let r=fromFit(data)
          if(!validRide(r)) throw new Error()
          this.candidates=[r]
          this.note='FIT 含运动指标，可能包含定位信息。确认后保存在本机。'
        } catch { this.note='未能解析该 FIT，请检查文件。' }
        finally {this.cleanup();this.busy=false}
      })
      this.controller.setDownloadDelegate(this.downloads)
    } catch {this.note='请在运动记录页点「读取本页」。当前系统未能启用 FIT 下载。'}
  }
  async scan() {
    if(this.busy) return
    this.busy=true
    try {
      if(!recordPage(this.controller.getUrl())) {this.note='请先登录，并回到「运动记录」列表。';return}
      let raw=await this.controller.runJavaScript(VISIBLE_ROWS)
      if(this.disposed || !recordPage(this.controller.getUrl()) || raw.length>400000) return
      if(raw.startsWith('"')) raw=JSON.parse(raw) as string
      let lines=JSON.parse(raw) as string[]
      if(!Array.isArray(lines)) throw new Error()
      let rows:Ride[]=[]
      for(let line of lines.slice(0,100)) {
        if(typeof line!=='string') continue
        const r=webRide(line)
        if(r && validRide(r) && !rows.some((a:Ride)=>a.id===r.id)) rows.push(r)
      }
      this.candidates=rows
      this.note=rows.length?'请核对日期、里程和时长，点记录可排除。':'未识别到完整记录。请显示日期、距离和时长列，或在网页导出 FIT。'
    } catch {this.note='本页无法解析，请打开运动记录列表后重试。'}
    finally {this.busy=false}
  }
  async save() {
    this.busy=true
    try {
      this.note=await this.persistRows(this.candidates)
      this.candidates=[]
    } catch {this.note='保存未完成，请稍后重试。'}
    finally {this.busy=false}
  }
  build() {
    Column({space:8}) {
      Row({space:8}) {
        Button('关闭').enabled(!this.busy).onClick(()=>{this.closePage()})
        Text(this.host).layoutWeight(1).fontSize(13).fontColor('#17212F').textAlign(TextAlign.Center)
        Button('运动记录').enabled(!this.busy).onClick(()=>{this.controller.loadUrl(RECORD_URL)})
      }.width('100%').padding({left:10,right:10})
      Stack() {
        Web({src:RECORD_URL,controller:this.controller,incognitoMode:true})
          .width('100%').height('100%').javaScriptAccess(true).domStorageAccess(true)
          .fileAccess(false).geolocationAccess(false).zoomAccess(true)
          .onControllerAttached(()=>{this.setup()})
          .onOverrideUrlLoading((req:WebResourceRequest)=>{return req.isMainFrame() && !trustedPage(req.getRequestUrl())})
          .onPageBegin((event)=>{if(event) this.host=trustedPage(event.url)?event.url.split('/')[2]:'顽鹿运动'})
        if(this.candidates.length) {
          Column({space:10}) {
            Text('导入预览 · '+this.candidates.length+' 条').fontSize(20).fontWeight(FontWeight.Bold).fontColor('#17212F')
            List({space:8}) {
              ForEach(this.candidates,(r:Ride)=>{
                ListItem() {
                  Column({space:5}) {
                    Text(r.date+'   '+r.title).fontSize(15).fontColor('#17212F').maxLines(1)
                    Text(r.km.toFixed(2)+' km   ·   '+r.minutes.toFixed(1)+' 分钟   ·   移除').fontSize(14).fontColor('#1C62C5')
                  }.padding(12).width('100%').backgroundColor('#EFF4FC').borderRadius(14)
                    .onClick(()=>{if(!this.busy)this.candidates=this.candidates.filter((a:Ride)=>a.id!==r.id)})
                }
              },(r:Ride)=>r.id)
            }.layoutWeight(1).width('100%')
          }.width('100%').height('100%').padding(14).backgroundColor(Color.White)
        }
      }.width('100%').layoutWeight(1)
      Text(this.note).fontColor('#344359').fontSize(13).width('100%').padding({left:12,right:12})
      Row({space:8}) {
        if(this.candidates.length) {
          Button('取消').enabled(!this.busy).onClick(()=>{this.candidates=[];this.note='已取消导入'})
          Button('确认导入').enabled(!this.busy).layoutWeight(1).onClick(()=>{this.save()})
        } else {
          Button('读取本页').enabled(!this.busy).layoutWeight(1).onClick(()=>{this.scan()})
        }
      }.width('100%').padding({left:12,right:12})
    }.width('100%').height('100%').backgroundColor('#F5F7FA')
  }
}
