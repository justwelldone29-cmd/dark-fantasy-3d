import {makeWorld} from './world.js'
import {stops,lot,core,STEP} from './grid.js'
import {makeAtlas} from './atlas.js'
const $=id=>document.getElementById(id)
const canvas=$('city'),guide=$('guide'),pad=$('pad'),thumb=$('stick'),hint=$('hint')
const d2r=Math.PI/180
const clamp=(v,lo,hi)=>Math.max(lo,Math.min(hi,v))
const keys=new Set(),holds=new Map()
let stickId=null,lookId=null,x0=0,y0=0,mx=0,my=0,yaw=0,pitch=0,dirty=true
let quality=1,frames=0,elapsed=0,world
const position={x:0,y:0,z:31.2},velocity={x:0,y:0,z:0}
const atlas=$('atlas')
let boost=0
const touch=matchMedia('(pointer:coarse)').matches || navigator.maxTouchPoints>0
let turned=false
function resize(){
  const root=document.documentElement
  const rotate=touch&&innerHeight>innerWidth
  const width=rotate?innerHeight:innerWidth,height=rotate?innerWidth:innerHeight
  if(turned!==rotate)clearInputs()
  turned=rotate
  root.classList.toggle('turned',turned)
  root.classList.toggle('narrow',width<=740)
  root.classList.toggle('short',height<=520)
  root.style.setProperty('--view-w',width+'px')
  root.style.setProperty('--view-h',height+'px')
  world?.quality(quality)
  dirty=true
}
// Undo the clockwise screen rotation before applying gestures to the camera or stick.
function viewDelta(dx,dy){return turned?[dy,-dx]:[dx,dy]}
function clearInputs(){
  stickId=null;lookId=null;mx=my=0
  velocity.x=velocity.y=velocity.z=0
  boost=0;thumb.style.transform='';pad.classList.remove('active','fast')
  holds.clear();keys.clear()
  $('up').classList.remove('active');$('down').classList.remove('active')
  dirty=true
}
function jump(n){
  clearInputs()
  let [,x,y,z,a,b]=stops[n]
  if(!n&&canvas.clientHeight>canvas.clientWidth*1.12){y=-9;z=35.1;a=-5;b=6}
  Object.assign(position,{x,y,z})
  yaw=a*d2r;pitch=b*d2r
  if(guide.open)guide.close()
  if(atlas.open)atlas.close()
  dirty=true
}
function interact(){hint.classList.add('fade')}
const map=makeAtlas($,position,()=>yaw,()=>turned,()=>{clearInputs();interact()},jump,(x,y)=>{
  clearInputs()
  // Place the eye above any roof, tower or bridge under the selected point.
  const buildings=lot(Math.round(x/STEP),Math.round(y/STEP)).buildings
  let z=74
  for(const o of core.concat(buildings)){
    const c=Math.cos(o.angle),s=Math.sin(o.angle),dx=x-o.x,dy=y-o.y
    if(Math.abs(dx*c+dy*s)<o.w/2+3&&Math.abs(dy*c-dx*s)<o.d/2+3)z=Math.max(z,o.h+34)
  }
  if(Math.abs(x+30)<38&&Math.abs(y-129)<28)z=Math.max(111,z)
  Object.assign(position,{x,y,z})
  pitch=-.39
  atlas.close();dirty=true
})
function vector(e){
  const area=pad.getBoundingClientRect(),radius=area.width*.32
  const [dx,dy]=viewDelta(e.clientX-area.left-area.width/2,e.clientY-area.top-area.height/2)
  const scale=Math.max(radius,Math.hypot(dx,dy))
  boost=clamp((scale/radius-1.44)/.7,0,1)
  pad.classList.toggle('fast',boost>.06)
  mx=dx/scale;my=-dy/scale
  thumb.style.transform='translate('+mx*radius+'px,'+(-my*radius)+'px)'
}
function capture(node,start,move,release){
  node.addEventListener('pointerdown',e=>{
    if(e.button!==0||guide.open||atlas.open||!world)return
    e.preventDefault();interact()
    if(start(e)!==false)node.setPointerCapture(e.pointerId)
  })
  if(move)node.addEventListener('pointermove',move)
  for(const name of ['pointerup','pointercancel','lostpointercapture'])node.addEventListener(name,release)
}
capture(pad,e=>{
  if(stickId!=null)return false
  stickId=e.pointerId;pad.classList.add('active');vector(e)
},e=>{if(stickId===e.pointerId)vector(e)},e=>{
  if(stickId!==e.pointerId)return
  stickId=null;mx=my=boost=0;pad.classList.remove('active','fast');thumb.style.transform=''
})
capture(canvas,e=>{
  if(lookId!==null)return false
  lookId=e.pointerId;x0=e.clientX;y0=e.clientY
},e=>{
  if(lookId!==e.pointerId)return
  const factor=2.2/Math.max(480,Math.min(900,canvas.clientWidth))
  const [dx,dy]=viewDelta(e.clientX-x0,e.clientY-y0)
  yaw+=dx*factor
  pitch=clamp(pitch-dy*factor,-1.535,1.535)
  dirty=true;x0=e.clientX;y0=e.clientY
},e=>{if(e.pointerId===lookId)lookId=null})
for(const [id,dir] of [['up',1],['down',-1]]){
  const node=$(id)
  capture(node,e=>{
    holds.set(e.pointerId,dir);node.classList.add('active')
    // A quick tap also has an effect when the display is running at low FPS.
    velocity.z=dir*3.1;dirty=true
  },null,e=>{
    holds.delete(e.pointerId)
    if(!Array.from(holds.values()).includes(dir))node.classList.remove('active')
  })
}
document.addEventListener('contextmenu',e=>e.preventDefault())
document.addEventListener('gesturestart',e=>e.preventDefault())
window.addEventListener('blur',clearInputs)
document.addEventListener('visibilitychange',clearInputs)
window.addEventListener('keydown',e=>{
  if(guide.open||e.altKey||e.ctrlKey||e.metaKey)return
  if(e.code==='KeyM'&&!e.repeat&&world){e.preventDefault();map.toggle();return}
  if(atlas.open)return
  if(['KeyW','KeyS','KeyA','KeyD','KeyE','KeyQ','ShiftLeft','ShiftRight','ArrowUp','ArrowDown','ArrowLeft','ArrowRight','Space'].includes(e.code)){
    e.preventDefault();interact();keys.add(e.code)
  }
  if(e.code=='KeyR')jump(0)
  if(/^Digit[1-8]$/.test(e.code))jump(+e.code.slice(5)-1)
})
window.addEventListener('keyup',e=>keys.delete(e.code))
$('reset').onclick=()=>{interact();jump(0)}
$('about').onclick=()=>{clearInputs();interact();guide.showModal()}
$('closeHelp').onclick=()=>guide.close()
guide.onclick=e=>{if(e.target===guide){const r=guide.getBoundingClientRect();if(e.clientY<r.top||e.clientY>r.bottom||e.clientX<r.left||e.clientX>r.right)guide.close()}}
for(const b of document.querySelectorAll('[data-place]'))b.onclick=()=>jump(+b.dataset.place)
const fs=$('fullscreen')
const inFullscreen=()=>document.fullscreenElement||document.webkitFullscreenElement
if(!document.fullscreenEnabled&&!document.webkitFullscreenEnabled)fs.hidden=true
fs.onclick=async()=>{
  clearInputs()
  try{
    if(inFullscreen())await (document.exitFullscreen||document.webkitExitFullscreen).call(document)
    else {
      await (document.documentElement.requestFullscreen||document.documentElement.webkitRequestFullscreen).call(document.documentElement)
      // The rotated layout stays active if the browser cannot lock orientation.
      if(touch)try{await screen.orientation?.lock?.('landscape')}catch{}
    }
  }catch{fs.hidden=true}
}
const tape=$('tape')
for(let i=-2;i<=10;i++){
 const span=document.createElement('span')
 span.textContent=['С','СВ','В','ЮВ','Ю','ЮЗ','З','СЗ'][(i+8)%8]
 tape.appendChild(span)
}
function updateHUD(){
  const az=(yaw/d2r%360+360)%360
  tape.style.transform='translateX('+(-225-az*2)+'px)'
  $('height').textContent=Math.round(position.z)
  $('velocity').textContent=Math.round(Math.hypot(velocity.x,velocity.y,velocity.z)*3.6)
}
let time=0
function tick(now){
  requestAnimationFrame(tick)
  let dt=clamp((now-time)/1000,.001,.083)
  const frameTime=now-time
  time=now
  if(guide.open||atlas.open||document.hidden)return
  const has=k=>+keys.has(k)
  const turn=has('ArrowRight')-has('ArrowLeft'),rise=has('ArrowUp')-has('ArrowDown')
  if(turn||rise){yaw+=turn*dt*1.65;pitch=clamp(pitch+rise*dt*1.35,-1.535,1.535);dirty=true}
  const sx=mx+has('KeyD')-has('KeyA'),sy=my+has('KeyW')-has('KeyS')
  const h=Array.from(holds.values()).reduce((a,v)=>a+v,0)+has('KeyE')+has('Space')-has('KeyQ')
  const s=Math.hypot(sx,sy),mag=clamp((s-.045)/.955,0,1)
  const speed=(has('ShiftLeft')||has('ShiftRight')?42:15+boost*27)*mag**1.48/Math.max(.001,s)
  const wantX=(Math.cos(yaw)*sx+Math.sin(yaw)*sy)*speed
  const wantY=(-Math.sin(yaw)*sx+Math.cos(yaw)*sy)*speed
  const wantZ=clamp(h,-1,1)*(11+Math.min(position.z/8,12))
  let moving=false
  for(const [k,target,lower,upper] of [['x',wantX,-Infinity,Infinity],['y',wantY,-Infinity,Infinity],['z',wantZ,1,340]]){
    const value=velocity[k]
    let next=value+(target-value)*(1-Math.exp(-dt*(target?8:14)))
    if(Math.abs(next)<.027&&target===0)next=0
    const to=clamp(position[k]+next*dt,lower,upper)
    if(to!==position[k])moving=true
    if(to===lower||to===upper)next=0
    if(next!==value)dirty=true
    position[k]=to;velocity[k]=next
  }
  if(moving||dirty){
    if(moving&&frameTime<420&&frameTime>3){
      elapsed+=frameTime;frames++
      if(frames>=18){
        if(elapsed/frames>44&&quality>.57){quality=Math.max(.56,quality*.81);world.quality(quality)}
        frames=0;elapsed=0
      }
    }
    updateHUD()
    world.draw(position,yaw,pitch)
    dirty=false
  }
}
resize()
window.addEventListener('resize',resize)
window.visualViewport?.addEventListener('resize',resize)
screen.orientation?.addEventListener?.('change',()=>{clearInputs();resize()})
for(const name of ['fullscreenchange','webkitfullscreenchange'])document.addEventListener(name,()=>{
  if(touch&&!inFullscreen())try{screen.orientation?.unlock?.()}catch{}
  resize()
})
canvas.onwebglcontextlost=e=>{e.preventDefault();failure('Графика приостановлена. Перезагрузите город.')}
$('retry').onclick=()=>location.reload()
function failure(message){
  $('status').textContent=message
  $('load').classList.remove('done');$('track').hidden=true;$('retry').hidden=false
}
async function start(){
 try{
   jump(0)
   world=await makeWorld(canvas,resources)
   for(const k of Object.keys(resources))delete resources[k]
   tick(performance.now())
   $('load').classList.add('done')
   hint.querySelector('span').textContent=touch?'Веди пальцем, чтобы осмотреться':'WASD — полёт · Тяни мышью для обзора'
   setTimeout(interact,5600)
 }catch(e){console.error(e);failure('Нужен браузер с WebGL 2. Откройте страницу в Safari или Chrome.')}
}
requestAnimationFrame(()=>requestAnimationFrame(start))
