import { fileIo as fs, fileUri } from '@kit.CoreFileKit'
import { http } from '@kit.NetworkKit'
import { Tile, MapFrame } from './Plot'

class Raster {
  src: string
  left: number
  top: number
  constructor(path:string,tile:Tile) {
    this.src=fileUri.getUriFromPath(path)
    this.left=tile.left
    this.top=tile.top
  }
}

async function tilePath(folder:string,tile:Tile):Promise<string> {
  let path=folder+'/osm-'+tile.key+'.png'
  if (fs.accessSync(path) && Date.now()-fs.statSync(path).mtime*1000 < 7*86400000) return path
  let req=http.createHttp()
  try {
    let result=await req.request(tile.url,{method:http.RequestMethod.GET,expectDataType:http.HttpDataType.ARRAY_BUFFER,
      header:{'User-Agent':'RideProbe/0.7 (+https://github.com/zhangyonggang76-star/RideProbe)'},
      readTimeout:9000,connectTimeout:6000,maxRedirects:0,maxLimit:1048576})
    if (result.responseCode!==200 || !(result.result instanceof ArrayBuffer) ||
      new DataView(result.result).getUint32(0)!==0x89504e47) throw new Error()
    let file=fs.openSync(path+'.part',fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
    try {
      if(fs.writeSync(file.fd,result.result)!==result.result.byteLength) throw new Error()
    } finally { fs.closeSync(file) }
    fs.renameSync(path+'.part',path)
    return path
  } finally { req.destroy() }
}

@Component
export struct TrackMap {
  samples: number[][] = []
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private frame: MapFrame = new MapFrame([],0,0)
  private generation: number = 0
  @State rasters: Raster[] = []
  @State status: string = '离线轨迹'
  @State loading: boolean = false
  aboutToDisappear() { this.generation++ }

  async load() {
    let context=this.getUIContext().getHostContext()
    if (!context || this.loading || !this.frame.tiles.length) return
    let gen=this.generation
    this.loading=true
    this.status='正在加载底图'
    this.rasters=[]
    try {
      for(let tile of this.frame.tiles) {
        let path=await tilePath(context.cacheDir,tile)
        if(gen!==this.generation) return
        this.rasters=this.rasters.concat([new Raster(path,tile)])
      }
      this.status='在线底图'
    } catch {
      if(gen===this.generation) { this.rasters=[]; this.status='底图不可用 · 离线轨迹' }
    } finally { if(gen===this.generation) this.loading=false }
  }
  paint() {
    this.generation++
    this.loading=false
    this.rasters=[]
    this.status='离线轨迹'
    let c=this.ctx
    this.frame=new MapFrame(this.samples,c.width,c.height)
    let points=this.frame.points
    c.clearRect(0,0,c.width,c.height)
    if(points.length<2) return
    c.lineCap='round'
    for(let pass=0;pass<2;pass++) {
      c.lineWidth=pass===0?7:4
      for(let i=1;i<points.length;i++) {
        let a=points[i-1]
        let b=points[i]
        if(a[3]!==b[3]) continue
        c.strokeStyle=pass===0?'#FFFFFF':b[2]<0?'#1765E5':b[2]<12?'#1984EB':b[2]<22?'#00AE85':b[2]<32?'#F39923':'#EE4B39'
        c.beginPath()
        c.moveTo(a[0],a[1])
        c.lineTo(b[0],b[1])
        c.stroke()
      }
    }
    for(let i of [0,points.length-1]) {
      let p=points[i]
      c.beginPath()
      c.arc(p[0],p[1],i===0?8:5,0,Math.PI*2)
      c.fillStyle=i===0?'#00A677':'#F54B36'
      c.fill()
      c.strokeStyle='#FFFFFF'
      c.lineWidth=2
      c.stroke()
    }
  }
  build() {
    Column() {
      Stack({alignContent:Alignment.TopStart}) {
        ForEach(this.rasters,(tile:Raster)=>{
          Image(tile.src).width(256).height(256).position({x:tile.left,y:tile.top})
        },(tile:Raster)=>tile.src+tile.left)
        Canvas(this.ctx).width('100%').height(226).onReady(()=>{this.paint()})
        if(this.rasters.length) {
          Text('© OpenStreetMap contributors · openstreetmap.org/copyright')
            .fontSize(10).fontColor('#233447').backgroundColor('#E6FFFFFF').padding(3).position({x:0,y:205})
        }
      }.width('100%').height(226).clip(true).backgroundColor('#E7EFF5')
      Row() {
        Text(this.status+'   ·   绿起红终').fontSize(12).fontColor('#415164').layoutWeight(1)
        Button('加载地图').fontSize(13).height(34).enabled(!this.loading).backgroundColor('#1464DC').fontColor(Color.White)
          .onClick(()=>{
            this.getUIContext().showAlertDialog({title:'加载 OpenStreetMap 底图？',
              message:'地图服务将获知你的网络地址和路线所在区域。仅请求当前视野的地图瓦片，不发送骑行文件或账号信息。',
              primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'加载',action:()=>{this.load()}}})
          })
      }.width('100%').padding(10).backgroundColor('#F3F7FC')
    }.width('100%').borderRadius(18).clip(true)
  }
}

@Component
export struct SparkLine {
  values:number[]=[]
  color:string='#1262EB'
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  paint() {
    let c=this.ctx
    let min=Math.min(...this.values)
    let max=Math.max(...this.values)
    c.clearRect(0,0,c.width,c.height)
    c.strokeStyle=this.color
    c.lineWidth=2
    c.beginPath()
    for(let i=0;i<this.values.length;i++) {
      let x=i*c.width/(this.values.length-1)
      let y=max===min?c.height/2:4+(max-this.values[i])*(c.height-8)/(max-min)
      if (i===0) c.moveTo(x,y)
      else c.lineTo(x,y)
    }
    c.stroke()
  }
  build() {
    Canvas(this.ctx).width('100%').height(86).onReady(()=>{this.paint()})
  }
}
