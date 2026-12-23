// Read-only vector pack. Coordinates are world pixels at zoom 18.
export interface MapPen {
  path(kind:number, points:number[]):void
  label(bytes:Uint8Array, x:number, y:number, place:boolean):void
}

export function drawLocal(bytes:Uint8Array,zoom:number,x0:number,y0:number,width:number,height:number,pen:MapPen):number {
  let v=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength)
  if(v.getUint32(0)!==0x52504d31) throw new Error('Unknown map')
  let pos=4
  let scale=2**(zoom-18)
  let drawn=0
  while(pos<v.byteLength) {
    let kind=v.getUint8(pos)
    let minZoom=v.getUint8(pos+1)
    let wide=v.getUint16(pos+2,true)===1
    let left=v.getUint32(pos+4,true)*scale-x0
    let top=v.getUint32(pos+8,true)*scale-y0
    let right=v.getUint32(pos+12,true)*scale-x0
    let bottom=v.getUint32(pos+16,true)*scale-y0
    let end=pos+24+v.getUint32(pos+20,true)
    if(end>v.byteLength) throw new Error('Incomplete map')
    pos+=24
    if(zoom<minZoom || left>width+20 || right< -20 || top>height+20 || bottom< -20) {
      pos=end
      continue
    }
    while(pos<end) {
      let count=v.getUint16(pos,true)
      let n=v.getUint8(pos+2)
      pos+=3
      let start=pos
      pos+=n
      let points:number[]=[]
      let xMin=Infinity,yMin=Infinity,xMax=-Infinity,yMax=-Infinity
      for(let i=0;i<count;i++) {
        let x=left+(wide?v.getUint32(pos,true):v.getUint16(pos,true))*scale
        let y=top+(wide?v.getUint32(pos+4,true):v.getUint16(pos+2,true))*scale
        pos+=wide?8:4
        if(i>0 && i<count-1 && Math.abs(x-points[points.length-2])+Math.abs(y-points[points.length-1])<1.3) continue
        xMin=Math.min(xMin,x)
        xMax=Math.max(xMax,x)
        yMin=Math.min(yMin,y)
        yMax=Math.max(yMax,y)
        points.push(x,y)
      }
      if(xMin>width || yMin>height || xMax<0 || yMax<0) continue
      if(kind!==10 && xMax-xMin+yMax-yMin<0.65) continue
      if(kind!==10) pen.path(kind,points)
      drawn++
      if(n && (kind===10 || (zoom>=13 && xMax-xMin+yMax-yMin>45))) {
        let mid=Math.floor(points.length/4)*2
        pen.label(bytes.subarray(start,start+n),points[mid],points[mid+1],kind===10)
      }
    }
  }
  return drawn
}

export interface PlaceHit {
  name:string
  lat:number
  lon:number
}

// Search the embedded name bytes without creating road geometry or making network calls.
export function places(bytes:Uint8Array,query:Uint8Array,decode:(s:Uint8Array)=>string):PlaceHit[] {
  let out:PlaceHit[]=[]
  if (!query.length) return out
  let view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength)
  if(view.getUint32(0)!==0x52504d31) throw new Error('Invalid region')
  let names=new Set<string>()
  let p=4
  while(p<bytes.length) {
    let end=p+24+view.getUint32(p+20,true)
    if(end>bytes.length) throw new Error('Incomplete region')
    if(bytes[p]<6) { p=end;continue }
    let wide=view.getUint16(p+2,true)===1
    let x0=view.getUint32(p+4,true)
    let y0=view.getUint32(p+8,true)
    let stride=wide?8:4
    p+=24
    while(p<end) {
      let count=view.getUint16(p,true)
      let size=bytes[p+2]
      let start=p+3
      let mid=start+size+Math.floor(count/2)*stride
      p=start+size+count*stride
      if(!count || size<query.length)continue
      let match=false
      for(let i=start;i<=start+size-query.length;i++) {
        let j=0
        while(j<query.length && query[j]===bytes[i+j])j++
        if(j===query.length){match=true;break}
      }
      if(!match)continue
      let name=decode(bytes.subarray(start,start+size))
      if(names.has(name))continue
      names.add(name)
      let x=(x0+(wide?view.getUint32(mid,true):view.getUint16(mid,true)))/67108864
      let y=(y0+(wide?view.getUint32(mid+4,true):view.getUint16(mid+2,true)))/67108864
      let hit:PlaceHit={name:name,lat:Math.atan(Math.sinh(Math.PI*(1-2*y)))*180/Math.PI,lon:x*360-180}
      if(size===query.length)out.unshift(hit)
      else if(out.length<5)out.push(hit)
    }
  }
  return out.slice(0,5)
}
