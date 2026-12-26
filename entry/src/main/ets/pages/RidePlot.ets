import { HuaweiMap, offlineManager } from './HuaweiMap'
import { common } from '@kit.AbilityKit'
import { petalMaps, mapCommon } from '@kit.MapKit'
import { Viewport } from './Plot'
import { findPlaces, PlaceHit } from './HuaweiMap'

@Component
export struct TrackMap {
  @State online:boolean=true
  @State status:string='华为地图'
  @State focusPoint:string=''
  @State centerRequest:number=0
  private fallback(code:number):void {
    this.online=false
    this.status=code===-1?'华为地图加载超时':code===1002600003?'华为地图鉴权失败 · 1002600003':'华为地图加载失败'+(code?' · '+code:'')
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
  @State query:string=''
  @State matches:PlaceHit[]=[]
  readPlan:()=>number[][]=()=>[]
  addPoint:(point:string)=>void=()=>{}
  @Prop revision:number=0
  async search() {
    let q=this.query.trim()
    if(!q)return
    this.status='搜索中…'
    try {
      let hits=await findPlaces(this.getUIContext().getHostContext() as common.UIAbilityContext,q)
      if(!this.online || q!==this.query.trim())return
      this.matches=hits
      this.status=hits.length?'华为地图':'未找到地点'
    } catch {this.status='华为地点搜索失败'}
  }
  build() {
    Column() {
      Row({space:5}) {
        Button('离线下载').fontSize(13).height(32).layoutWeight(1).padding(2)
          .backgroundColor('#E5EEFC').fontColor('#1759B8').onClick(()=>{this.manageMaps()})
        Button('花瓣地图').fontSize(13).height(32).layoutWeight(1).padding(2).backgroundColor('#E5EEFC').fontColor('#1759B8')
          .onClick(()=>{this.getUIContext().showAlertDialog({title:'打开花瓣地图？',message:'有轨迹时将起点和终点交给花瓣地图重新规划，不包含途经点。',
            primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'打开',action:()=>{this.petal()}}})})
      }.width('100%').padding(6).backgroundColor('#F3F7FC')
      Stack({alignContent:Alignment.TopStart}) {
        if(this.online) {
          HuaweiMap({editing:this.editing,readPoints:()=>this.editing?this.readPlan():this.samples,revision:this.revision,
            focus:this.focusPoint,requestCenter:this.centerRequest,select:(point:string)=>this.addPoint(point),fail:(code:number):void=>{this.fallback(code)}})
        } else {
          Column({space:12}) {
            Text(this.status).fontSize(16).fontColor('#19334C')
            Text('请检查网络、Map Kit 服务和应用签名。').fontSize(13).fontColor('#425769')
            Button('重新加载').onClick(()=>{this.status='华为地图';this.online=true})
          }.width('100%').height('100%').justifyContent(FlexAlign.Center)
        }
        if(this.editing && this.online) {
          Column({space:3}) {
            Row({space:5}) {
              TextInput({text:this.query,placeholder:'搜索道路或地名'}).maxLength(25).height(36).layoutWeight(1)
                .backgroundColor(Color.White).fontColor('#19334C').onSubmit(()=>{this.search()})
                .onChange((t:string)=>{this.query=t;this.matches=[];this.status='华为地图'})
              Button('搜索').height(36).fontSize(13).onClick(()=>{this.search()})
            }.width('100%')
            ForEach(this.matches,(hit:PlaceHit)=>{
              Text(hit.name).fontSize(14).fontColor('#183C5B').height(34).width('100%').padding({left:10})
                .backgroundColor(Color.White).borderRadius(8).onClick(()=>{
                  this.focusPoint=hit.lat+','+hit.lon+','+Date.now()

                  this.matches=[]
                  this.query=hit.name

                })
            },(hit:PlaceHit)=>hit.name+hit.lat+','+hit.lon)
          }.position({x:8,y:10}).width('calc(100% - 16vp)').zIndex(2)
        }
      }.width('100%').height(this.full?'100%':286).layoutWeight(this.full?1:0).clip(true).backgroundColor('#E7EFF5')
      Row({space:5}) {
        Text(this.status).fontSize(12).fontColor('#415164').layoutWeight(1).maxLines(2)
        if(this.editing) {
          Button('添加中心点').fontSize(13).height(36).padding({left:10,right:10})
            .backgroundColor('#1464DC').fontColor(Color.White).onClick(()=>{this.centerRequest++})
        }
        Button('青岛').fontSize(13).height(36).padding({left:10,right:10}).backgroundColor('#FFFFFF').fontColor('#1759B8')
          .onClick(()=>{this.focusPoint='36.08,120.38,'+Date.now()})
        Button(this.full?'退出':'全屏').height(36).fontSize(13).padding({left:10,right:10})
          .backgroundColor('#FFFFFF').fontColor('#1759B8').onClick(()=>{this.toggleFull(undefined)})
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
