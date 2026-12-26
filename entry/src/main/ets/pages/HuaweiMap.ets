import { site, navi, MapComponent, map, mapCommon, petalMaps } from '@kit.MapKit'
import { common } from '@kit.AbilityKit'
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit'

export async function offlineManager(ctx:common.Context):Promise<void> {
  if(deviceInfo.apiAvailable('6.1.1(24)')) {
    await petalMaps.openMapOfflineDataManagement(ctx,{scenarios:'PHONE'})
  } else throw new Error()
}
function location(lat:number,lon:number):mapCommon.LatLng {
  let pos:mapCommon.LatLng={latitude:lat,longitude:lon}
  if(lat<17 || lat>54 || lon<73 || lon>135) return pos
  return map.convertCoordinateSync(mapCommon.CoordinateType.WGS84,mapCommon.CoordinateType.GCJ02,pos)
}
function gps(p:mapCommon.LatLng):string {
  let lat=p.latitude,lon=p.longitude
  for(let i=0;i<3;i++) {
    let projected=location(lat,lon)
    lat+=p.latitude-projected.latitude
    lon+=p.longitude-projected.longitude
  }
  return lat.toFixed(7)+','+lon.toFixed(7)
}
@Component
export struct HuaweiMap {
  readPoints:()=>number[][]=()=>[]
  select:(point:string)=>void=()=>{}
  fail:(code:number)=>void=()=>{}
  editing:boolean=false
  @Prop @Watch('redraw') revision:number=0
  @Prop @Watch('focusPlace') focus:string=''
  @Prop @Watch('center') requestCenter:number=0
  private controller?:map.MapComponentController
  private timeout:number=-1
  private alive:boolean=false
  private sequence:number=0
  private options:mapCommon.MapOptions={
    position:{target:{latitude:36.08,longitude:120.38},zoom:12},
    zoomControlsEnabled:true,scaleControlsEnabled:true,tiltGesturesEnabled:false,rotateGesturesEnabled:false
  }
  aboutToAppear() {
    this.alive=true
    this.timeout=setTimeout(()=>{if(this.alive)this.fail(-1)},20000)
  }
  aboutToDisappear() {
    this.alive=false
    clearTimeout(this.timeout)
    this.sequence++
    this.controller=undefined
  }
  private focusPlace() {
    if(!this.controller || !this.focus)return
    let xy=this.focus.split(',')
    try { this.controller.moveCamera(map.newCameraPosition({target:location(Number(xy[0]),Number(xy[1])),zoom:16})) }
    catch(e) {this.fail((e as BusinessError).code || 0)}
  }
  private center() {
    if(this.controller && this.editing) {
      try {this.select(gps(this.controller.getCameraPosition().target))} catch(e) {this.fail((e as BusinessError).code || 0)}
    }
  }
  private redraw() { this.renderLine(false) }
  private async renderLine(fit:boolean) {
    let c=this.controller
    if(!c || !this.alive)return
    let seq=++this.sequence
    try {
      c.clear()
      let points:mapCommon.LatLng[]=[]
      let north=-90,south=90,east=-180,west=180
      for(let row of this.readPoints()) {
        if(!(Math.abs(row[0])<=85 && Math.abs(row[1])<=180)) continue
        let pos=location(row[0],row[1])
        points.push(pos)
        north=Math.max(north,pos.latitude)
        south=Math.min(south,pos.latitude)
        east=Math.max(east,pos.longitude)
        west=Math.min(west,pos.longitude)
      }
      if(!points.length)return
      if(points.length>1) {
        await c.addPolyline({points:points,color:0xFF176BF5,width:8})
        if(seq!==this.sequence)return
      }
      await c.addMarker({position:points[0],title:'起点'})
      if(seq!==this.sequence)return
      if(points.length>1) await c.addMarker({position:points[points.length-1],title:'终点'})
      if(seq!==this.sequence || !fit)return
      if(east-west<0.00001 && north-south<0.00001) c.moveCamera(map.newCameraPosition({target:points[0],zoom:15}))
      else c.moveCamera(map.newLatLngBounds({southwest:{latitude:south-0.0001,longitude:west-0.0001},northeast:{latitude:north+0.0001,longitude:east+0.0001}},60))
    } catch(e) {if(this.alive)this.fail((e as BusinessError).code || 0)}
  }
  private connect=(err:BusinessError,controller:map.MapComponentController):void=>{
    if(!this.alive)return
    if((err && err.code) || !controller){this.fail(err?err.code:0);return}
    this.controller=controller
    try {
      let events=controller.getEventManager()
      events.on('error',(error:BusinessError)=>{
        if(this.alive && error && error.code) {
          clearTimeout(this.timeout)
          this.fail(error.code)
        }
      })
      events.on('mapLoad',()=>{
        clearTimeout(this.timeout)
        this.renderLine(true)
      })
      events.on('mapClick',(p:mapCommon.LatLng)=>{
        if(this.editing && this.alive) {
          try {this.select(gps(p))} catch(e) {this.fail((e as BusinessError).code || 0)}
        }
      })
    } catch(e) {this.fail((e as BusinessError).code || 0)}
  }
  build() {
    MapComponent({mapOptions:this.options,mapCallback:this.connect}).width('100%').height('100%')
  }
}

export interface PlaceHit { name:string; lat:number; lon:number }
export async function findPlaces(ctx:common.Context,q:string):Promise<PlaceHit[]> {
  let data=await site.searchByText(ctx,{query:q,pageSize:4,location:location(36.08,120.38)})
  let hits:PlaceHit[]=[]
  for(let item of data.sites || []) {
    if(!item.location || !item.name) continue
    let xy=gps(item.location).split(',')
    hits.push({name:item.name,lat:Number(xy[0]),lon:Number(xy[1])})
  }
  return hits
}
export async function cyclePath(ctx:common.Context,stops:string[]):Promise<string[]> {
  let line:string[]=[]
  for(let i=1;i<stops.length;i++) {
    let a=stops[i-1].split(','),b=stops[i].split(',')
    let start=location(Number(a[0]),Number(a[1])),end=location(Number(b[0]),Number(b[1]))
    let result=await navi.getCyclingRoutes(ctx,{origins:[{latitude:start.latitude,longitude:start.longitude}],
      destination:{latitude:end.latitude,longitude:end.longitude}})
    let before=line.length
    if(result.routes.length) {
      for(let step of result.routes[0].steps) {
        for(let road of step.roads) {
          for(let pt of road.polyline) {
            let xy=gps(pt)
            if(line[line.length-1]!==xy)line.push(xy)
          }
        }
      }
    }
    if(line.length===before || line.length<2) throw new Error('华为地图未返回第 '+i+' 段骑行路线，请更换选点。')
  }
  return line
}
