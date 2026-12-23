import type { Ride } from './Rides'

export const RECORD_URL='https://u.onelap.cn/recordPage'

export function trustedPage(url:string):boolean {
  return /^https:\/\/(?:[a-z0-9-]+\.)*onelap\.cn(?:\/|$)/i.test(url)
}

export function recordPage(url:string):boolean {
  return /^https:\/\/(?:u|otm)\.onelap\.cn\/recordPage(?:[/?#]|$)/.test(url)
}

// Executed only on explicit import. Read rendered rows, never form controls or session storage.
export const VISIBLE_ROWS = '(() => {'+
  'if(!["https://u.onelap.cn","https://otm.onelap.cn"].includes(location.origin)||!/^\\/recordPage(\\/|$)/.test(location.pathname))return "[]";'+
  'const shown=e=>e&&e.getClientRects().length&&getComputedStyle(e).visibility==="visible";'+
  'const txt=e=>(e.innerText||"").trim().slice(0,120);'+
  'const result=[];const heads=Array.from(document.querySelectorAll("thead th,[role=columnheader]")).filter(shown).map(txt);'+
  'for(const row of document.querySelectorAll("tbody tr,[role=row],.el-table__row,.record-item,.record-card,.ride-item,li,article")){'+
  'if(!shown(row)||row.querySelector("input[type=password]"))continue;'+
  'let cells=Array.from(row.querySelectorAll("td,[role=cell],[role=gridcell]")).filter(shown);'+
  'let v=cells.length?cells.map((e,i)=>(heads[i]||"")+" "+txt(e)).join("|"):row.innerText;'+
  'if(v&&v.length<=1600&&/20[0-9]{2}[-年./]/.test(v))result.push(v);if(result.length>=100)break;}'+
  'if(!result.length){const body=document.body.innerText.slice(0,64000);for(const s of body.split(/(?=20[0-9]{2}[-年./][0-9]{1,2}[-月./])/)){if(s.length<1200&&/^20/.test(s))result.push(s);if(result.length>=100)break;}}'+
  'return JSON.stringify(result);})()'

export function webRide(text:string):Ride | undefined {
  if(!text || text.length>1600 || /跑步|游泳|步行|running|swimming|walking/i.test(text)) return undefined
  let row=text.replace(/[,，]/g,'').replace(/\s+/g,' ')
  let date=/\b(20\d{2})[-年./](\d{1,2})[-月./](\d{1,2})日?/.exec(row)
  if(!date || (row.match(/20\d{2}[-年./]\d{1,2}[-月./]/g)||[]).length>1) return undefined
  let day=date[1]+'-'+date[2].padStart(2,'0')+'-'+date[3].padStart(2,'0')
  let dist=/(\d+(?:\.\d+)?)\s*(?:km|公里|千米)(?!\s*[/／每a-z])/i.exec(row) ||
    /(?:距离|里程|distance)[^|\d]{0,14}(\d+(?:\.\d+)?)(?![\d.])/i.exec(row)
  let elapsed=/(?:时长|骑行时间|运动时间|duration)[^|\d]{0,14}(\d{1,3}):([0-5]\d):([0-5]\d)/i.exec(row)
  if(!elapsed) {
    let times=row.match(/\b\d{1,3}:[0-5]\d:[0-5]\d\b/g)
    if(times && times.length) {
      let last=times[times.length-1]
      if(times.length>1 || !row.includes(date[0]+' '+last)) elapsed=/(\d+):(\d\d):(\d\d)/.exec(last)
    }
  }
  let chinese=/(\d+)\s*(?:小时|时)\s*(\d+)\s*分(?:钟)?\s*(?:(\d+)\s*秒)?/.exec(row)
  if(!dist || (!elapsed && !chinese)) return undefined
  let parts=elapsed || chinese
  if(!parts) return undefined
  let seconds=Number(parts[1])*3600+Number(parts[2])*60+Number(parts[3]||0)
  let km=Number(dist[1])
  if(!(seconds>0 && km>0 && km*3600/seconds<180)) return undefined
  let elevation=/(?:累计爬升|爬升|总上升|ascent)[^|\d]{0,12}(\d+(?:\.\d+)?)/i.exec(row)
  let title=/(?:名称|标题|name)\s*[:：]?\s*([^|]{1,50})/i.exec(row)
  return {id:'web_'+day+'_'+Math.round(km*1000)+'_'+seconds,date:day,
    title:title?title[1].trim():'顽鹿骑行',minutes:Number((seconds/60).toFixed(3)),km:km,
    climb:elevation?Math.round(Number(elevation[1])):0,note:elevation?'顽鹿网页摘要':'顽鹿网页摘要 · 未识别爬升'}
}

export function sameRide(a:Ride,b:Ride):boolean {
  return a.id===b.id || (a.date===b.date && Math.abs(a.km-b.km)<0.011 && Math.abs(a.minutes-b.minutes)<0.02)
}
