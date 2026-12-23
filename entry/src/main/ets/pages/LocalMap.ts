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
