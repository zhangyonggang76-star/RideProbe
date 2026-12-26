import { HuaweiMap, offlineManager } from './HuaweiMap'
import { common } from '@kit.AbilityKit'
import { petalMaps, mapCommon } from '@kit.MapKit'
import { util } from '@kit.ArkTS'
import { MapFrame, Viewport } from './Plot'
import { drawLocal, MapPen, PlaceHit, places } from './LocalMap'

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
  @StorageLink('rideOnlineMap') online:boolean=false
  @State focusPoint:string=''
  @State centerRequest:number=0
  private fallback():void {
    if(!this.online || this.disposed) return
    this.online=false
    this.getUIContext().getPromptAction().showToast({message:'华为地图未加载，请检查联网与应用地图授权。已恢复离线底图。'})
  }
  private async manageMaps() {
    try {
      await offlineManager(this.getUIContext().getHostContext() as common.UIAbilityContext)
    } catch {this.getUIContext().getPromptAction().showToast({message:'请在花瓣地图的离线地图管理中下载城市地图。'})}
  }
  private async petal() {
    let ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
    try {
      let rows=(this.editing?this.readPlan():this.samples).filter((r:number[])=>Math.abs(r[0])<=85 && Math.abs(r[1])<=180)
      if(rows.length<2) {await petalMaps.openMapHomePage(ctx);return}
      let a=rows[0],b=rows[rows.length-1]
      await petalMaps.openMapRoutePlan(ctx,{originPosition:{latitude:a[0],longitude:a[1]},
        destinationPosition:{latitude:b[0],longitude:b[1]},vehicleType:petalMaps.VehicleType.CYCLING,
        coordinateType:mapCommon.CoordinateType.WGS84})
    } catch {this.getUIContext().getPromptAction().showToast({message:'未能打开花瓣地图，请确认已安装可用版本。'})}
  }
  samples: number[][] = []
  editing:boolean=false
  full:boolean=false
  initialView?:Viewport
  toggleFull:(view:Viewport | undefined)=>void=()=>{}
  @State dx:number=0
  @State dy:number=0
  @State magnification:number=1
  @State query:string=''
  @State matches:PlaceHit[]=[]
  private names:string[]=[]
  search() {
    if(!this.local || !this.query.trim()) return
    let decoder=util.TextDecoder.create('utf-8')
    try {
      this.matches=places(this.local,new util.TextEncoder().encodeInto(this.query.trim()),(b:Uint8Array)=>decoder.decodeToString(b))
      let hits:PlaceHit[]=[]
      for(let line of this.names) {
        if(!line.includes(this.query.trim())) continue
        let fields=line.split('\t')
        if(fields.length!==3 || !fields[0].includes(this.query.trim())) continue
        hits.push({name:fields[0],lat:Number(fields[1]),lon:Number(fields[2])})
        if(hits.length===3) break
      }
      this.matches=hits.concat(this.matches).slice(0,4)
      if(!this.matches.length) this.status='未找到对应地名'
    } catch {this.status='离线搜索失败'}
  }
  private pinching:boolean=false
  private anchorX:number=0
  private anchorY:number=0

  resetTransform() {
    this.dx=0
    this.dy=0
    this.magnification=1
    this.pinching=false
  }
  startPinch(e:GestureEvent) {
    this.resetTransform()
    this.pinching=true
    this.anchorX=e.pinchCenterX-(this.ctx.width-96)/2
    this.anchorY=e.pinchCenterY-(this.ctx.height-96)/2
  }
  scaleMap(e:GestureEvent) {
    if(!this.pinching || !(e.scale>0)) return
    this.magnification=Math.max(2**(2-this.zoom),Math.min(2**(18-this.zoom),e.scale))
    this.dx=this.anchorX*(1-this.magnification)
    this.dy=this.anchorY*(1-this.magnification)
  }
  finishPinch() {
    if(!this.pinching) return
    this.view=this.frame.anchored(this.anchorX,this.anchorY,this.magnification)
    this.resetTransform()
    this.paint()
  }
  pan(e:GestureEvent) {
    if(this.pinching) return
    this.dx=e.offsetX
    this.dy=e.offsetY
  }
  finishPan() {
    if(this.pinching) return
    let x=this.dx
    let y=this.dy
    this.resetTransform()
    if(x || y) this.shift(x,y,0)
  }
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
    if(this.online){this.centerRequest++;return}
    let p=this.frame.move(0,0,0)
    this.addPoint(p.lat.toFixed(7)+','+p.lon.toFixed(7))
  }
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private frame: MapFrame = new MapFrame([],0,0)
  @State status:string='正在读取本机地图'
  @State scaleText:string=''
  @State ruler:number=0
  private disposed:boolean=false
  aboutToAppear() {
    this.disposed=false
    this.view=this.initialView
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
      if(this.editing) {
        let placesFile=await context.resourceManager.getRawFileContent('places.tsv')
        this.names=util.TextDecoder.create('utf-8').decodeToString(placesFile).split('\n')
      }
      if(this.ready) this.paint()
    } catch { this.status='未能读取离线地图' }
  }
  paint() {
    let c=this.ctx
    this.ready=true
    this.frame=new MapFrame(this.editing?this.readPlan():this.samples,c.width,c.height,this.view,48)
    this.zoom=this.frame.zoom
    let center=this.frame.move(0,0,0)
    let meters=156543.034*Math.cos(center.lat*Math.PI/180)/2**this.zoom
    let size=10**Math.floor(Math.log10(meters*75))
    let distance=meters*75>=size*5?size*5:meters*75>=size*2?size*2:size
    this.ruler=distance/meters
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
  @Builder
  mapButton(icon:Resource,title:string,enabled:boolean,action:()=>void) {
    Button({type:ButtonType.Normal}) {
      Image(icon).width(23).height(23).objectFit(ImageFit.Contain)
    }.width(40).height(40).padding(0).borderRadius(13).backgroundColor('#F9FFFFFF')
      .accessibilityText(title).enabled(enabled).onClick(action)
  }
  build() {
    Column() {
      Row({space:5}) {
        Button(this.online?'切回本地':'华为地图').fontSize(13).height(32).layoutWeight(1).padding(2)
          .backgroundColor('#1767DF').onClick(()=>{this.online=!this.online})
        Button('离线下载').fontSize(13).height(32).layoutWeight(1).padding(2)
          .backgroundColor('#E5EEFC').fontColor('#1759B8').onClick(()=>{this.manageMaps()})
        Button('花瓣地图').fontSize(13).height(32).layoutWeight(1).padding(2).backgroundColor('#E5EEFC').fontColor('#1759B8')
          .onClick(()=>{this.getUIContext().showAlertDialog({title:'打开花瓣地图？',message:'有轨迹时将起点和终点交给花瓣地图重新规划，不包含途经点。',
            primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'打开',action:()=>{this.petal()}}})})
      }.width('100%').padding(6).backgroundColor('#F3F7FC')
      Stack({alignContent:Alignment.TopStart}) {
        if(this.online) {
          HuaweiMap({editing:this.editing,readPoints:()=>this.editing?this.readPlan():this.samples,revision:this.revision,
            focus:this.focusPoint,requestCenter:this.centerRequest,select:(point:string)=>this.addPoint(point),fail:():void=>{this.fallback()}})
        } else {
        Stack({alignContent:Alignment.Center}) {
          Canvas(this.ctx).width('calc(100% + 96vp)').height('calc(100% + 96vp)')
            .onReady(()=>{this.paint()})
            .scale({x:this.magnification,y:this.magnification})
            .translate({x:this.dx,y:this.dy})
        }.width('100%').height('100%').clip(true)
          .priorityGesture(GestureGroup(GestureMode.Parallel,
            TapGesture({count:1,fingers:1}).onAction((event:GestureEvent)=>{
              if(!this.editing || !event.fingerList.length) return
              let f=event.fingerList[0]
              let p=this.frame.move((this.ctx.width-96)/2-f.localX,(this.ctx.height-96)/2-f.localY,0)
              this.addPoint(p.lat.toFixed(7)+','+p.lon.toFixed(7))
            }),
            PanGesture({fingers:1,distance:3})
              .onActionUpdate((e:GestureEvent)=>{this.pan(e)})
              .onActionEnd(()=>{this.finishPan()})
              .onActionCancel(()=>{if(!this.pinching)this.resetTransform()}),
            PinchGesture({fingers:2,distance:3})
              .onActionStart((e:GestureEvent)=>{this.startPinch(e)})
              .onActionUpdate((e:GestureEvent)=>{this.scaleMap(e)})
              .onActionEnd(()=>{this.finishPinch()})
              .onActionCancel(()=>{this.resetTransform()})
          ))
        }
        if(this.editing) {
          Column({space:3}) {
            Row({space:5}) {
              TextInput({text:this.query,placeholder:'搜索道路或地名'}).maxLength(25).height(36).layoutWeight(1)
                .backgroundColor(Color.White).fontColor('#19334C').onSubmit(()=>{this.search()})
                .onChange((t:string)=>{this.query=t;this.matches=[]})
              Button('搜索').height(36).fontSize(13).onClick(()=>{this.search()})
            }.width('100%')
            ForEach(this.matches,(hit:PlaceHit)=>{
              Text(hit.name).fontSize(14).fontColor('#183C5B').height(34).width('100%').padding({left:10})
                .backgroundColor(Color.White).borderRadius(8).onClick(()=>{
                  this.focusPoint=hit.lat+','+hit.lon+','+Date.now()
                  this.view=new Viewport(hit.lat,hit.lon,15)
                  this.matches=[]
                  this.query=hit.name
                  this.paint()
                })
            },(hit:PlaceHit)=>hit.name+hit.lat+','+hit.lon)
          }.position({x:8,y:10}).width('calc(100% - 68vp)').zIndex(2)
          Image($r('app.media.map_center')).width(28).height(28).backgroundColor('#DCFFFFFF').borderRadius(14)
            .position({x:'50%',y:'50%'}).translate({x:-14,y:-14}).hitTestBehavior(HitTestMode.None)
        }
        if(!this.online) {
        Column({space:6}) {
          this.mapButton(this.full?$r('app.media.map_collapse'):$r('app.media.map_expand'),
            this.full?'退出全屏':'全屏地图',true,()=>{this.toggleFull(this.view)})
          this.mapButton($r('app.media.map_plus'),'放大',this.zoom<18,()=>{this.shift(0,0,1)})
          this.mapButton($r('app.media.map_minus'),'缩小',this.zoom>2,()=>{this.shift(0,0,-1)})
          this.mapButton($r('app.media.map_center'),'路线居中',true,()=>{this.view=undefined;this.paint()})
        }.position({x:'100%',y:10}).translate({x:-50})
        Column({space:2}) {
          Text(this.scaleText).fontSize(10).fontColor('#243949')
          Row().width(this.ruler).height(2).backgroundColor('#243949')
        }.backgroundColor('#DFFFFFFF').padding(4).borderRadius(5)
          .position({x:8,y:'100%'}).translate({y:-48}).hitTestBehavior(HitTestMode.None)
        Text('© OpenStreetMap contributors · openstreetmap.org/copyright')
          .fontSize(10).fontColor('#233447').backgroundColor('#E6FFFFFF').padding(3)
          .position({x:0,y:'100%'}).translate({y:-19}).hitTestBehavior(HitTestMode.None)
        }
      }.width('100%').height(this.full?'100%':286).layoutWeight(this.full?1:0).clip(true).backgroundColor('#E7EFF5')
      Row({space:5}) {
        Text(this.online?'华为地图':this.status).fontSize(12).fontColor('#415164').layoutWeight(1).maxLines(2)
        if(this.editing) {
          Button('添加中心点').fontSize(13).height(36).padding({left:10,right:10})
            .backgroundColor('#1464DC').fontColor(Color.White).onClick(()=>{this.addCenter()})
        }
        Button('青岛').fontSize(13).height(36).padding({left:10,right:10}).backgroundColor('#FFFFFF').fontColor('#1759B8')
          .onClick(()=>{this.focusPoint='36.08,120.38,'+Date.now();this.view=new Viewport(36.08,120.38,12);this.paint()})
        Button(this.full?'退出':'全屏').height(36).fontSize(13).padding({left:10,right:10})
          .backgroundColor('#FFFFFF').fontColor('#1759B8').onClick(()=>{this.toggleFull(this.view)})
      }.width('100%').padding(8).backgroundColor('#F3F7FC')
    }.width('100%').height(this.full?'100%':382).borderRadius(this.full?0:18).clip(true)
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
