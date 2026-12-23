// Compact directed adjacency lists, coordinates in microdegrees, costs in decimetres.
export class RoadGraph {
  data:Int32Array
  n:number
  base:number
  constructor(bytes:Uint8Array) {
    this.data=new Int32Array(bytes.buffer,bytes.byteOffset,bytes.length/4)
    this.n=this.data[0]
    this.base=4+3*this.n
    if(this.n<1 || this.base+2*this.data[this.base-1]!==this.data.length) throw new Error('路网数据损坏')
  }
  async near(point:string):Promise<number> {
    let p=point.split(','),a=Number(p[0])*1e6,b=Number(p[1])*1e6
    let best=350*350,id=-1,d=this.data
    for(let j=0;j<this.n;j++) {
      if(j%120000===119999) await new Promise<void>(resolve=>setTimeout(resolve,1))
      let y=(d[1+3*j]-a)*0.111
      if(y*y>best) continue
      let x=(d[2+3*j]-b)*0.09
      if(x*x+y*y<best && d[3+j*3]<d[6+j*3]) {best=x*x+y*y;id=j}
    }
    if(id<0) throw new Error('附近 350 米内没有可用骑行道路，请靠近道路选点')
    return id
  }
  async path(points:string[]):Promise<string[]> {
    if(points.length<2) return points.slice()
    let out:string[]=[],a=await this.near(points[0])
    for(let i=1;i<points.length;i++) {
      let b=await this.near(points[i])
      if(a===b) throw new Error('相邻两点太近，请重新选点')
      let ids=await this.find(a,b)
      for(let j=i===1?0:1;j<ids.length;j++) {
        let k=ids[j]*3
        out.push(this.data[k+1]/1e6+','+this.data[k+2]/1e6)
      }
      if(out.length>80000) throw new Error('路线过长，请分段规划')
      a=b
    }
    return out
  }
  async find(start:number,end:number):Promise<number[]> {
    let d=this.data,dist=new Float64Array(this.n).fill(Infinity),prev=new Int32Array(this.n)
    let done=new Uint8Array(this.n),heap:number[]=[start],scores:number[]=[0]
    let a=d[end*3+1],b=d[end*3+2],count=0
    dist[start]=0
    while(heap.length) {
      if(++count%8000===0) await new Promise<void>(resolve=>setTimeout(resolve,1))
      let u=heap[0],last=heap[heap.length-1],score=scores[scores.length-1]
      heap.pop();scores.pop()
      if(heap.length) {
        let i=0
        while(2*i+1<heap.length) {
          let j=2*i+1
          if(j+1<heap.length && scores[j+1]<scores[j]) j++
          if(scores[j]>=score) break
          heap[i]=heap[j];scores[i]=scores[j];i=j
        }
        heap[i]=last;scores[i]=score
      }
      if(done[u]) continue
      if(u===end) {
        let ids:number[]=[end]
        while(u!==start){u=prev[u];ids.push(u)}
        return ids.reverse()
      }
      done[u]=1
      for(let j=d[u*3+3];j<d[u*3+6];j++) {
        let k=this.base+2*j,v=d[k],g=dist[u]+d[k+1]
        if(done[v] || g>=dist[v]) continue
        dist[v]=g;prev[v]=u
        let f=g+Math.hypot(d[v*3+1]-a,(d[v*3+2]-b)*0.8)
        let i=heap.length
        heap.push(v);scores.push(f)
        while(i>0) {
          let parent=(i-1)>>1
          if(scores[parent]<=f) break
          heap[i]=heap[parent];scores[i]=scores[parent];i=parent
        }
        heap[i]=v;scores[i]=f
      }
    }
    throw new Error('道路不连通，请换到邻近路口重试')
  }
}
