// Baidu geographic coordinates -> GCJ-02 -> approximate WGS84.
export function roadPoint(lat:number,lon:number):string {
  if(!(Math.abs(lat)<=90 && Math.abs(lon)<=180)) throw new Error()
  const pi=Math.PI
  const a=lon-0.0065,b=lat-0.006
  const z=Math.sqrt(a*a+b*b)-0.00002*Math.sin(b*pi*3000/180)
  const theta=Math.atan2(b,a)-0.000003*Math.cos(a*pi*3000/180)
  const lng=z*Math.cos(theta),phi=z*Math.sin(theta)
  const x=lng-105,y=phi-35
  const waves=(20*Math.sin(6*x*pi)+20*Math.sin(2*x*pi))*2/3
  let dy=-100+2*x+3*y+0.2*y*y+0.1*x*y+0.2*Math.sqrt(Math.abs(x))+waves
  let dx=300+x+2*y+0.1*x*x+0.1*x*y+0.1*Math.sqrt(Math.abs(x))+waves
  dy+=(20*Math.sin(y*pi)+40*Math.sin(y*pi/3)+160*Math.sin(y*pi/12)+320*Math.sin(y*pi/30))*2/3
  dx+=(20*Math.sin(x*pi)+40*Math.sin(x*pi/3)+150*Math.sin(x*pi/12)+300*Math.sin(x*pi/30))*2/3
  const rad=phi*pi/180
  const k=1-0.006693421622965943*Math.sin(rad)**2
  dy*=180*k*Math.sqrt(k)/(6335552.717*pi)
  dx*=180*Math.sqrt(k)/(6378245*Math.cos(rad)*pi)
  return (phi-dy).toFixed(7)+','+(lng-dx).toFixed(7)
}
