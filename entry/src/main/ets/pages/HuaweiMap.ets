import { MapComponent, map, mapCommon, petalMaps } from '@kit.MapKit'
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
  fail:()=>void=()=>{}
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
    this.timeout=setTimeout(()=>{if(this.alive)this.fail()},15000)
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
    catch {this.fail()}
  }
  private center() {
    if(this.controller && this.editing) {
      try {this.select(gps(this.controller.getCameraPosition().target))} catch {this.fail()}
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
    } catch {if(this.alive)this.fail()}
  }
  private connect=(err:BusinessError,controller:map.MapComponentController):void=>{
    if(!this.alive)return
    if(err || !controller){this.fail();return}
    this.controller=controller
    try {
      let events=controller.getEventManager()
      events.on('mapLoad',()=>{
        clearTimeout(this.timeout)
        this.renderLine(true)
      })
      events.on('mapClick',(p:mapCommon.LatLng)=>{
        if(this.editing && this.alive) {
          try {this.select(gps(p))} catch {this.fail()}
        }
      })
    } catch {this.fail()}
  }
  build() {
    MapComponent({mapOptions:this.options,mapCallback:this.connect}).width('100%').height('100%')
  }
}
