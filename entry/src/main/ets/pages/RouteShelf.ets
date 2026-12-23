import { fileIo as fs } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { MapFrame } from './Plot'
import { Palette } from './Rides'

export class RouteData {
  id:string=''
  name:string=''
  coordinateVersion:number=1
  stops:string[]=[]
  favorite:boolean=false
  points:string[]=[]
}
export function writeRoute(folder:string,data:RouteData) {
  if(!/^\d+$/.test(data.id) || data.points.length<2) throw new Error()
  let path=folder+'/route_'+data.id+'.json'
  let file=fs.openSync(path+'.new',fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
  try {
    let raw=new util.TextEncoder().encodeInto(JSON.stringify(data))
    if(fs.writeSync(file.fd,raw.buffer)!==raw.byteLength) throw new Error()
  } finally {fs.closeSync(file)}
  fs.renameSync(path+'.new',path)
}
class Preview {
  id:string=''
  name:string=''
  favorite:boolean=false
  km:number=0
  points:number[][]=[]
  constructor(data:RouteData) {
    this.id=data.id
    this.name=data.name
    this.favorite=data.favorite
    let prev:number[]=[]
    let stride=Math.ceil(data.points.length/240)
    let f=Math.PI/180
    for(let i=0;i<data.points.length;i++) {
      let pair=data.points[i].split(',')
      let p=[Number(pair[0]),Number(pair[1])]
      if(prev.length) {
        let a=Math.sin((p[0]-prev[0])*f/2)**2+Math.cos(prev[0]*f)*Math.cos(p[0]*f)*Math.sin((p[1]-prev[1])*f/2)**2
        this.km+=12742*Math.asin(Math.sqrt(Math.min(1,a)))
      }
      if(i%stride===0 || i===data.points.length-1) this.points.push(p)
      prev=p
    }
  }
}
@Component
struct RouteLine {
  points:number[][]=[]
  private c:CanvasRenderingContext2D=new CanvasRenderingContext2D(new RenderingContextSettings(true))
  draw() {
    let c=this.c
    let pts=new MapFrame(this.points,c.width,c.height).points
    if(!pts.length)return
    c.beginPath()
    c.moveTo(pts[0][0],pts[0][1])
    for(let p of pts) c.lineTo(p[0],p[1])
    c.lineWidth=3
    c.strokeStyle='#2075F5'
    c.stroke()
    for(let i of [0,pts.length-1]) {
      c.fillStyle=i===0?'#0AA981':'#F05B40'
      c.beginPath()
      c.arc(pts[i][0],pts[i][1],5,0,2*Math.PI)
      c.fill()
    }
  }
  build() {
    Canvas(this.c).width('100%').height(130).backgroundColor('#EAF3FC').borderRadius(13).onReady(()=>{this.draw()})
  }
}
@Component
export struct RouteShelf {
  @Consume tone:Palette
  @State favorites:boolean=false
  @State rows:Preview[]=[]
  @State status:string=''
  private folder:string=''
  open:(data:RouteData)=>void=()=>{}
  newPlan:()=>void=()=>{}
  resume:()=>void=()=>{}
  draft:boolean=false
  read(id:string):RouteData {
    if(!/^\d+$/.test(id)) throw new Error()
    let data=JSON.parse(fs.readTextSync(this.folder+'/route_'+id+'.json')) as RouteData
    if(data.id!==id || data.points.length<2) throw new Error()
    return data
  }
  aboutToAppear() {
    let ctx=this.getUIContext().getHostContext()
    if(!ctx)return
    this.folder=ctx.filesDir
    this.load()
  }
  async load() {
    try {
      let names=(await fs.listFile(this.folder)).filter((name:string)=>/^route_\d+\.json$/.test(name)).sort().reverse()
      let rows:Preview[]=[]
      for(let name of names) {
        try { rows.push(new Preview(this.read(name.slice(6,-5)))) } catch {this.status='部分路线读取失败'}
      }
      this.rows=rows
    } catch {this.status='读取本机路线失败'}
  }
  change(id:string,remove:boolean) {
    try {
      let data=this.read(id)
      if(remove) fs.unlinkSync(this.folder+'/route_'+id+'.json')
      else {data.favorite=!data.favorite;writeRoute(this.folder,data)}
      this.load()
    } catch {this.status='操作未完成，请检查本机存储。'}
  }
  build() {
    Column({space:12}) {
      Row({space:8}) {
        Button('我创建的').layoutWeight(1).fontColor(!this.favorites?Color.White:this.tone.ink)
          .backgroundColor(!this.favorites?'#1966DB':this.tone.card).onClick(()=>{this.favorites=false})
        Button('我收藏的').layoutWeight(1).fontColor(this.favorites?Color.White:this.tone.ink)
          .backgroundColor(this.favorites?'#1966DB':this.tone.card).onClick(()=>{this.favorites=true})
      }
      Button('＋ 创建路线').width('100%').backgroundColor('#1966DB').fontColor(Color.White).onClick(this.newPlan)
      if(this.draft) {Button('继续编辑上次路线').width('100%').onClick(this.resume)}
      if(this.status) {Text(this.status).fontColor(this.tone.muted)}
      if(!this.rows.some((r:Preview)=>!this.favorites||r.favorite)) {
        Text(this.favorites?'还没有收藏的路线':'还没有本机路线').padding(24).fontColor(this.tone.muted)
      }
      ForEach(this.rows.filter((r:Preview)=>!this.favorites||r.favorite),(r:Preview)=>{
        Column({space:10}) {
          Row() {
            Text(r.name).fontColor(this.tone.ink).fontWeight(FontWeight.Bold).fontSize(17).layoutWeight(1).maxLines(2)
            Text(r.km.toFixed(2)+' km').fontColor(this.tone.blue).fontSize(15)
          }
          RouteLine({points:r.points})
          Row({space:8}) {
            Button(r.favorite?'取消收藏':'收藏').fontSize(14).onClick(()=>{this.change(r.id,false)})
            Button('删除').fontSize(14).backgroundColor(this.tone.soft).fontColor('#D95050').onClick(()=>{
              this.getUIContext().showAlertDialog({title:'删除这条本机路线？',message:r.name,primaryButton:{value:'取消',action:()=>{}},
                secondaryButton:{value:'删除',action:()=>{this.change(r.id,true)}}})
            })
            Button('查看路线').fontSize(14).layoutWeight(1).onClick(()=>{
              try {this.open(this.read(r.id))} catch {this.status='无法打开此路线'}
            })
          }
        }.width('100%').padding(14).backgroundColor(this.tone.card).borderRadius(20)
      },(r:Preview)=>r.id+'-'+r.favorite)
    }.width('100%')
  }
}
