import {core,lot,STEP,crossing,mod,stops} from './grid.js'
const pins=[[0,0,0],[1,-38,129],[4,-32,-160],[5,-256,-67],[6,278,-95],[7,231,96]]
export function makeAtlas(get,position,heading,turned,onOpen,jump,warp){
 const map=get('atlas'),surface=get('mapView'),g=surface.getContext('2d')
 let cx=0,cy=0,scale=1,width,height,drag
 const labels=pins.map(([n,x,y])=>{
   const el=document.createElement('button')
   el.className='pin';el.textContent=stops[n][0];el.onclick=()=>jump(n)
   get('markers').appendChild(el)
   return {x,y,el}
 })
 function local(e){
   const b=surface.getBoundingClientRect()
   return turned()?[e.clientY-b.top,b.right-e.clientX]:[e.clientX-b.left,e.clientY-b.top]
 }
 function paint(){
   if(!map.open)return
   width=surface.clientWidth;height=surface.clientHeight
   const dpr=Math.min(2,devicePixelRatio)
   const W=Math.round(width*dpr),H=Math.round(height*dpr)
   if(surface.width!==W||surface.height!==H){surface.width=W;surface.height=H}
   g.setTransform(dpr,0,0,dpr,0,0)
   g.fillStyle='#15313a';g.fillRect(0,0,width,height)
   const dx=width*.5-cx*scale,dy=height*.5+cy*scale
   g.save();g.translate(dx,dy);g.scale(scale,-scale)
   function box(x,y,w,d,color,a=0){
     g.save();g.translate(x,y);if(a)g.rotate(a)
     g.fillStyle=color;g.fillRect(-w/2,-d/2,w,d);g.restore()
   }
   function block({x,y,w,d,h,angle}){
     box(x+3,y-3,w,d,'#243636',angle)
     box(x,y,w,d,h>75?'#909884':h>42?'#717f70':'#596e62',angle)
     if(scale>.57)box(x,y,w*.64,d*.67,'#26393740',angle)
   }
   const X=Math.ceil(width/(2*STEP*scale))+1,Y=Math.ceil(height/(2*STEP*scale))+1
   const I=Math.round(cx/STEP),J=Math.round(cy/STEP)
   for(let i=I-X;i<=I+X;i++)for(let j=J-Y;j<=J+Y;j++){
     const {x,y,land,buildings}=lot(i,j)
     if(land==='water'||land==='old')continue
     box(x,y,64.5,64.5,'#243536')
     box(x,y,52,52,land==='grove'||land==='wheel'?'#466242':'#43564d')
     for(const o of buildings)block(o)
   }
   for(const o of core){box(o.x,o.y,o.w+6,o.d+6,'#43564d',o.angle);block(o)}
   for(let i=I-X;i<=I+X;i++)for(let j=J-Y-2;j<=J+Y+2;j++){
     if(crossing(i)&&mod(j+2,19)===0){
       box(i*64-32,j*64-32,11,245,'#a89970')
       for(const k of [-55,55])box(i*64-32,j*64-32+k,21,9,'#e1ba76')
     }
   }
   box(246,96,301,7,'#ad9b75');box(279,-119,68,14,'#897760')
   box(7,65,57,4,'#c59a60',.15)
   g.lineWidth=1/scale;g.strokeStyle='#e7e6bd13'
   g.beginPath()
   for(let i=I-X;i<=I+X;i++)if(i%2===0){g.moveTo(i*64-32,(J-Y)*64);g.lineTo(i*64-32,(J+Y)*64)}
   for(let j=J-Y;j<=J+Y;j++)if(j%2===0){g.moveTo((I-X)*64,j*64-32);g.lineTo((I+X)*64,j*64-32)}
   g.stroke();g.restore()
   const px=dx+position.x*scale,py=dy-position.y*scale
   for(const {x,y,el} of labels){
     const x1=dx+x*scale,y1=dy-y*scale
     el.hidden=x1<0||y1<0||x1>width||y1>height
     el.style.left=x1+'px';el.style.top=(y1+(Math.abs(y1-py)<18&&Math.abs(x1-px)<48?30:0))+'px'
   }
   g.save();g.translate(px,py);g.rotate(heading())
   const color=g.createRadialGradient(0,0,4,0,0,74)
   color.addColorStop(0,'#ffb44fb0');color.addColorStop(1,'#ffb44f00')
   g.fillStyle=color;g.beginPath();g.moveTo(0,0);g.arc(0,0,74,-2.36,-.78);g.fill()
   g.beginPath();g.moveTo(0,-12);g.lineTo(-8,8);g.lineTo(0,4);g.lineTo(8,8);g.closePath()
   g.fillStyle='#ffc66d';g.lineWidth=2;g.strokeStyle='#14231f';g.stroke();g.fill()
   g.restore()
   const step=scale<.5?200:scale>1.3?50:100
   g.font='600 11px system-ui';g.fillStyle='#e5e9d8'
   g.fillText(step+' м',18,height-24)
   g.fillRect(18,height-18,step*scale,2)
 }
 function center(){
   cx=position.x;cy=position.y
   scale=Math.min(surface.clientWidth/825,surface.clientHeight/522)
   paint()
 }
 function toggle(){
   if(map.open){map.close();return}
   onOpen();map.showModal();center()
 }
 function zoom(mult){scale=Math.max(.31,Math.min(3.2,scale*mult));paint()}
 get('zoomIn').onclick=()=>zoom(1.48)
 get('zoomOut').onclick=()=>zoom(1/1.48)
 get('locate').onclick=center
 get('closeMap').onclick=()=>map.close()
 get('openMap').onclick=toggle
 map.addEventListener('close',()=>{drag=null})
 map.addEventListener('click',e=>{if(e.target===map)map.close()})
 surface.onwheel=e=>{e.preventDefault();zoom(e.deltaY<0?1.18:1/1.18)}
 surface.onpointerdown=e=>{
   if(drag||e.button!==0)return
   const [x,y]=local(e)
   drag={x,y,cx,cy,id:e.pointerId}
   surface.setPointerCapture(e.pointerId)
 }
 surface.onpointermove=e=>{
   if(drag?.id!==e.pointerId)return
   const [x,y]=local(e)
   if(!drag.moved&&Math.hypot(x-drag.x,y-drag.y)<6)return
   drag.moved=true
   cx=drag.cx-(x-drag.x)/scale;cy=drag.cy+(y-drag.y)/scale
   paint()
 }
 surface.onpointerup=e=>{
   if(drag?.id!==e.pointerId)return
   if(!drag.moved){
     const x=cx+(drag.x-width/2)/scale,y=cy-(drag.y-height/2)/scale
     warp(x,y)
   }
   drag=null
 }
 surface.onpointercancel=surface.onlostpointercapture=()=>{drag=null}
 new ResizeObserver(()=>{drag=null;paint()}).observe(surface)
 return {toggle}
}
