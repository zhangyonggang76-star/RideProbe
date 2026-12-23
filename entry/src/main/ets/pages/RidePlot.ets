import { util } from '@kit.ArkTS'
import { MapFrame, Viewport } from './Plot'
import { drawLocal, MapPen } from './LocalMap'

class MapLabel {
  name:string=''
  x:number=0
  y:number=0
  place:boolean=false
}

class LocalPen implements MapPen {
  c:CanvasRenderingContext2D
  labels:MapLabel[]=[]
  decoder:util.TextDecoder=util.TextDecoder.create('utf-8')
  colors:string[]=['','#C6E5C2','#ACDDF6','#86C8ED','#65B6DC','#CFD5D8','#FFFFFF','#FFFFFF','#FFD684','#F7AF6B']
  widths:number[]=[0,0,0,1.6,2,1,2.6,3.2,3.6,4]
  factor:number
  constructor(canvas:CanvasRenderingContext2D,z:number) {
    this.c=canvas
    this.factor=Math.max(0.35,Math.min(1.7,1+(z-14)*0.17))
  }
  path(kind:number,points:number[]) {
    let c=this.c
    c.beginPath()
    c.moveTo(points[0],points[1])
    for(let i=2;i<points.length;i+=2) c.lineTo(points[i],points[i+1])
    if(kind<=2) {
      c.closePath()
      c.fillStyle=this.colors[kind]
      c.fill()
    } else {
      c.strokeStyle=this.colors[kind]
      c.lineWidth=this.widths[kind]*this.factor
      c.stroke()
    }
  }
  label(bytes:Uint8Array,x:number,y:number,place:boolean) {
    if(x<20 || y<12 || x>this.c.width-20 || y>this.c.height-26 || (!place && this.labels.length>120)) return
    let label=new MapLabel()
    label.name=this.decoder.decodeToString(bytes)
    label.x=x
    label.y=y
    label.place=place
    this.labels.push(label)
  }
  finish() {
    let used:MapLabel[]=[]
    let c=this.c
    c.save()
    c.textAlign='center'
    for(let a of this.labels.reverse()) {
      if(used.some((b:MapLabel)=>a.name===b.name || (Math.abs(a.y-b.y)<21 && Math.abs(a.x-b.x)<12+6*(a.name.length+b.name.length)))) continue
      used.push(a)
      c.font=a.place?'bold 12px sans-serif':'11px sans-serif'
      c.lineWidth=3
      c.strokeStyle='#FCFCFC'
      c.strokeText(a.name,a.x,a.y)
      c.fillStyle=a.place?'#32465C':'#637788'
      c.fillText(a.name,a.x,a.y)
    }
    c.restore()
  }
}

@Component
export struct TrackMap {
  samples: number[][] = []
  editing:boolean=false
  readPlan:()=>number[][]=()=>[]
  addPoint:(point:string)=>void=()=>{}
  @Prop @Watch('refreshPlan') revision:number=0
  private view?:Viewport
  private ready:boolean=false
  private local?:Uint8Array
  @State zoom:number=4

  refreshPlan() {
    if(this.ready) this.paint()
  }
  shift(x:number,y:number,step:number) {
    this.view=this.frame.move(x,y,step)
    this.paint()
  }
  addCenter() {
    let p=this.frame.move(0,0,0)
    this.addPoint(p.lat.toFixed(7)+','+p.lon.toFixed(7))
  }
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private frame: MapFrame = new MapFrame([],0,0)
  @State status:string='正在读取本机地图'
  @State scaleText:string=''
  private disposed:boolean=false
  aboutToAppear() {
    this.disposed=false
    this.readMap()
  }
  aboutToDisappear() { this.disposed=true; this.ready=false; this.local=undefined }
  async readMap() {
    try {
      let context=this.getUIContext().getHostContext()
      if(!context) throw new Error()
      let bytes=await context.resourceManager.getRawFileContent('qingdao.rpmdata')
      if(this.disposed) return
      this.local=bytes
      if(this.ready) this.paint()
    } catch { this.status='未能读取离线地图' }
  }
  paint() {
    let c=this.ctx
    this.ready=true
    this.frame=new MapFrame(this.editing?this.readPlan():this.samples,c.width,c.height,this.view)
    this.zoom=this.frame.zoom
    let center=this.frame.move(0,0,0)
    let meters=156543.034*Math.cos(center.lat*Math.PI/180)/2**this.zoom
    let size=10**Math.floor(Math.log10(meters*75))
    let distance=meters*75>=size*5?size*5:meters*75>=size*2?size*2:size
    this.scaleText=distance>=1000?distance/1000+' km':distance+' m'
    let points=this.frame.points
    c.clearRect(0,0,c.width,c.height)
    c.fillStyle='#EAEDEF'
    c.fillRect(0,0,c.width,c.height)
    c.lineCap='round'
    c.lineJoin='round'
    if(this.local) {
      try {
        let pen=new LocalPen(c,this.zoom)
        let count=drawLocal(this.local,this.zoom,this.frame.originX,this.frame.originY,c.width,c.height,pen)
        pen.finish()
        this.status=count?'青岛及周边 · 离线':this.zoom<6?'请放大查看离线地图':'当前视野无离线要素'
      } catch { this.status='离线数据读取失败' }
    }
    c.fillStyle='#415164'
    c.fillRect(10,235,distance/meters,2)
    c.font='11px sans-serif'
    c.fillText(this.scaleText,10,231)
    if(!points.length) return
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
    for(let i of (points.length===1?[0]:[0,points.length-1])) {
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
        Canvas(this.ctx).width('100%').height(260).onReady(()=>{this.paint()})
          .priorityGesture(PanGesture({distance:8}).onActionEnd((e:GestureEvent)=>{this.shift(e.offsetX,e.offsetY,0)}))
        if(this.editing) {
          Text('⊕').fontSize(28).fontColor('#112D48').width(32).height(32).textAlign(TextAlign.Center)
            .backgroundColor('#BFFFFFFF').borderRadius(16).position({x:'50%',y:130}).translate({x:-16,y:-16})
            .hitTestBehavior(HitTestMode.None)
        }
        Text('© OpenStreetMap contributors · openstreetmap.org/copyright')
            .fontSize(10).fontColor('#233447').backgroundColor('#E6FFFFFF').padding(3).position({x:0,y:239})
      }.width('100%').height(260).clip(true).backgroundColor('#E7EFF5')
      Row() {
        Button('−').width(36).height(36).enabled(this.zoom>2).onClick(()=>{this.shift(0,0,-1)})
        Button('＋').width(36).height(36).margin({left:6}).enabled(this.zoom<18).onClick(()=>{this.shift(0,0,1)})
        Button('全览').height(36).fontSize(13).margin({left:6}).onClick(()=>{this.view=undefined;this.paint()})
        if(this.editing) {
          Button('添加中心点').fontSize(13).height(36).margin({left:6}).layoutWeight(1).onClick(()=>{this.addCenter()})
        }
      }.width('100%').padding(8).backgroundColor('#F3F7FC')
      Row() {
        Text(this.status+' · '+this.zoom+' 级').fontSize(12).fontColor('#415164').layoutWeight(1)
        Button('青岛').fontSize(13).height(34).backgroundColor('#1464DC').fontColor(Color.White)
          .onClick(()=>{this.view=new Viewport(36.08,120.38,12);this.paint()})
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
