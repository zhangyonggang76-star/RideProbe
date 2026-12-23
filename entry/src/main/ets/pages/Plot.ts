export class Tile {
  url: string
  key: string
  left: number
  top: number
  constructor(z: number,x: number,y: number,left: number,top: number) {
    this.left=left
    this.top=top
    this.key=z+'-'+x+'-'+y
    this.url='https://tile.openstreetmap.org/'+z+'/'+x+'/'+y+'.png'
  }
}

export class Viewport {
  lat:number
  lon:number
  zoom:number
  constructor(lat:number,lon:number,zoom:number) {this.lat=lat;this.lon=lon;this.zoom=zoom}
}
export function planSamples(points:string[],reverse:boolean):number[][] {
  let rows:number[][]=[]
  let stride=Math.max(1,Math.ceil(points.length/2000))
  for(let i=0;i<points.length;i++) {
    if(i%stride!==0 && i!==points.length-1) continue
    let p=points[i].split(',')
    rows.push([Number(p[0]),Number(p[1]),-1,0,0,0,0,0])
  }
  return reverse?rows.reverse():rows
}
export class MapFrame {
  private centerX:number=0.5
  private centerY:number=0.5
  zoom:number=4
  move(dx:number,dy:number,step:number):Viewport {
    let scale=256*2**this.zoom
    let x=this.centerX-dx/scale
    let y=Math.max(0.001,Math.min(0.999,this.centerY-dy/scale))
    return new Viewport(Math.atan(Math.sinh(Math.PI*(1-2*y)))*180/Math.PI,
      (x-Math.floor(x))*360-180,Math.min(18,Math.max(2,this.zoom+step)))
  }
  points: number[][] = []
  tiles: Tile[] = []
  constructor(samples:number[][],width:number,height:number,view?:Viewport) {
    let west=2,east=-2,north=2,south=-2
    for (let row of samples) {
      if (Math.abs(row[0])>85.05 || Math.abs(row[1])>180) continue
      let x=(row[1]+180)/360
      let y=(1-Math.asinh(Math.tan(row[0]*Math.PI/180))/Math.PI)/2
      if (this.points.length) x+=Math.round(this.points[this.points.length-1][0]-x)
      this.points.push([x,y,row[2],row[7]])
      west=Math.min(x,west)
      east=Math.max(x,east)
      north=Math.min(y,north)
      south=Math.max(y,south)
    }
    if (width<60 || height<60) return
    if(samples.length && !this.points.length) return
    if(!this.points.length && !view) view=new Viewport(35,105,4)
    let fit=Math.min((width-44)/Math.max(east-west,1e-8),(height-44)/Math.max(south-north,1e-8))
    let z=Math.max(0,Math.min(17,Math.floor(Math.log2(fit/256))))
    this.centerX=(west+east)/2
    this.centerY=(north+south)/2
    if(this.points.length===1) z=14
    if(view) {
      z=view.zoom
      this.centerX=(view.lon+180)/360
      this.centerY=(1-Math.asinh(Math.tan(view.lat*Math.PI/180))/Math.PI)/2
      if(this.points.length) this.centerX+=Math.round(this.points[0][0]-this.centerX)
    }
    this.zoom=z
    let count=2**z
    let scale=count*256
    let x0=Math.round(this.centerX*scale-width/2)
    let y0=Math.round(this.centerY*scale-height/2)
    for(let p of this.points) {
      p[0]=p[0]*scale-x0
      p[1]=p[1]*scale-y0
    }
    for(let x=Math.floor(x0/256);x*256<x0+width;x++) {
      for(let y=Math.floor(y0/256);y*256<y0+height;y++) {
        if (y>=0 && y<count) this.tiles.push(new Tile(z,(x%count+count)%count,y,x*256-x0,y*256-y0))
      }
    }
  }
}

export function series(samples:number[][],key:number,miles:boolean=false):number[] {
  let result:number[]=[]
  for (let row of samples) {
    if (row[key]>(key===3?-9999:-1)) result.push(row[key]*(key===2 && miles?0.621371192:1))
  }
  return result
}
