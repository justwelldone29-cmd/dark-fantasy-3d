import {lot,core,STEP,mod,river,crossing,random} from './grid.js'
import {Batch,steel,iron,ochre,zinc,stone,pale,slate,tar,glass,black,moss,wood,paint,yellow,red,TAU,tree,vines} from './geometry.js'
import {car,lamp,landmarks,bridge} from './landmarks.js'

const palette=[[168,126,104],[162,154,132],[117,136,135],[119,133,141],[179,175,149]]
const trim=[iron,pale,steel,zinc,stone]
const sides=[0,Math.PI/2,Math.PI,-Math.PI/2]
const signs=[[132,52,29,10],[64,104,101,3],[206,139,62,10],[96,110,82,3]]
function atFace(b,f,o,j){
 const a=o.angle+sides[j],depth=(j%2?o.w:o.d)/2
 const x=o.x+Math.sin(a)*depth,y=o.y-Math.cos(a)*depth
 b.axes(x,y,a);f.axes(x,y,a)
 return j%2?o.d:o.w
}
function vents(b,r,w,d,h){
 for(let k=0;k<3;k++){
   const x=(k-1)*2.65,y=d*.32
   b.box(zinc,x,y,h,2.1,2.32,1.42)
   b.cyl(steel,x,y,h+1.42,.79,.18,12)
   for(let p=0;p<4;p++)b.box(black,x,y+1.18,h+.36+p*.24,1.81,.06,.116)
 }
 for(let k=0;k<2;k++)b.box(steel,-w*.22,0,h+.25+k*.38,.23,d*.72,.17)
 if(r()>.44){
   b.box(iron,-w*.22,-d*.29,h,2.36,2.34,2.76)
   b.cyl(steel,-w*.22,-d*.29,h+2.76,.66,1.22)
 }
}
function tank(b,x,y,z){
 for(const a of [-1,1])for(const d of [-1,1]){
   b.box(iron,x+a*1.52,y+d*1.52,z,.23,.23,3.8)
   b.rod(steel,[x+a*1.52,y+d*1.52,z],[x-a*1.52,y+d*1.52,z+3.68],.097)
 }
 b.cyl(iron,x,y,z+3.69,2.8,.29,14)
 b.cyl(wood,x,y,z+3.98,2.5,5.1,14)
 for(let i=0;i<5;i++)b.cyl(steel,x,y,z+4.22+i*1.14,2.56,.092,14)
 b.cyl(iron,x,y,z+9,2.84,1.56,14,.13)
}
function entrance(b,f,r,w,h){
 const u=r(-.16,.16)*w
 b.box(slate,u,-.27,.53,7.64,.6,3.7)
 b.box(glass,u,-.61,.62,6.64,.11,3.38)
 for(let i=-2;i<=2;i++)b.box(zinc,u+1.59*i,-.69,.62,.107,.115,3.45)
 const fabric=signs[Math.floor(r(0,4))]
 b.box(fabric,u,-1.34,3.72,8.35,2.87,.46)
 for(const k of [-1,1]){
   b.box(iron,u+3.8*k,-2.36,.47,.165,.185,3.34)
   b.box(fabric,u+3.8*k,-2.36,.47,.36,.33,.41)
 }
 vines(f,r,u+1.2,-2.78,4.14,4.61,2.46)
 for(let i=0;i<9;i++){
   const x=(r()>.5?1:-1)*r(.19,.46)*w
   b.box(r()>.5?stone:iron,x,r(-2.39,-1.28),.53,r(.18,.63),r(.21,.41),r(.1,.42))
 }
 if(h>15&&w>20){
   const x=u+(u>0?-7:7)
   b.box(iron,x,-.74,4.57,1.52,1.62,6.39)
   for(let k=0;k<6;k++)b.box(ochre,x,-1.57,5.1+k*.93,.91,.08,.51)
 }
}
function escape(b,r,w,height,floor){
 const x=r(-.24,.24)*w
 for(let k=1;k<Math.min(11,Math.floor(height/floor));k++){
   const z=k*floor+.67
   if(r()<.1)continue
   b.box(iron,x,-1.02,z,5.42,1.94,.18)
   for(let i=-3;i<=3;i++)b.box(steel,x+i*.876,-1.95,z+.18,.05,.05,1)
   b.box(steel,x,-1.95,z+1.163,5.45,.09,.078)
   for(const t of [-1.4,-.54])b.rod(iron,[x-1.75,t,z],[x+1.75,t,z+floor],.112)
   for(let j=0;j<10;j++)b.box(steel,x-1.75+j*.35,-.96,z+floor*j*.1,.33,.98,.088)
 }
}
function building(b,f,o,level,seed){
 const {w,d,x,y,h,n,angle,kind,floor,step}=o
 const r=random(seed,o.n,171)
 const tint=r(.78,1.16)
 const cladding=[...palette[kind].map(v=>v*tint),20+kind],rail=trim[kind]
 const tiers=step? [Math.floor(n*.61),n-Math.floor(n*.61)] : [n]
 const roof=r()
 const lightWell=r()>.5
 let z=.64
 for(let t=0;t<tiers.length;t++){
   const width=w*(t?.74:1),depth=d*(t?.74:1),floors=tiers[t],end=z+floors*floor
   b.axes(x,y,angle);f.axes(x,y,angle)
   if(level===0){
     b.box(rail,0,0,end-.2,width+.51,depth+.51,.52)
     b.flat(slate,0,0,end+.34,width-.36,depth-.36)
   }else if(level===1){
     for(const k of [-1,1]){
       b.box(rail,0,k*depth/2,end+.31,width,.29,.69)
       b.box(rail,k*width/2,0,end+.31,.29,depth,.69)
     }
     if(Math.min(width,depth)>21&&t===tiers.length-1){
       if(roof<.33)tank(b,width*.22,-depth*.19,end+.33)
       if(roof>.54){
         b.box(moss,width*.29,0,end+.34,4.28,depth*.7,.19)
         for(let j=0;j<4;j++)tree(b,f,r,width*.29,r(-.34,.34)*depth,end+.45,r(3.2,9),true)
       }
     }
   }else if(t===tiers.length-1)vents(b,r,width,depth,end+.36)
   for(let j=0;j<4;j++){
     const span=atFace(b,f,{x,y,w:width,d:depth,angle},j)
     const cols=Math.ceil(span/[2.57,3.05,2.42,1.95,3.34][kind]),unit=span/cols,a=-span/2
     if(level===0){
       b.quad(cladding,[a,0,z],[a+span,0,z],[a+span,0,end],[a,0,end],cols,floors)
     }else if(level===1){
       const gap=kind===2?3:kind===3?4:kind===1?2:5
       for(let p=0;p<cols;p+=gap)b.box(rail,a+unit*p,0,z,kind===1?.43:.22,.46,end-z+.57)
       for(let i=1;i<floors;i+=kind===2?2:5)b.box(rail,0,-.09,z+i*floor-.18,span+.27,.48,.29)
       for(let k=0;k<Math.ceil(span/9);k++){
         const X=r(-.39,.39)*span,Z=k<2?end+1:z+floor*Math.floor(r(2,floors))
         vines(f,r,X,-.35,Z,r(4,11),r(4.5,Math.min(20,Z+3)))
       }
       if(kind===4 && j%2===0){
         for(let p=1;p<floors;p++){
           const v=z+p*floor+.16
           b.box(stone,0,-.88,v,span*.7,1.8,.22)
           b.box(steel,0,-1.75,v+1.12,span*.7,.12,.124)
           b.box(glass,0,-1.73,v+.25,span*.69,.046,.83)
           if((p+j)%4===1)vines(f,r,span*.18,-1.74,v+1,4.33,4)
         }
       }
       if(!t&&r()>.45){
         const u=r(-.32,.32)*span,v=z+floor*Math.floor(r(1,floors))
         b.box(steel,u,-.55,v-.22,5.41,1.26,.4)
         tree(b,f,r,u,-1.08,v,r(3,6.1),true)
       }
     }else{
       for(let p=0;p<Math.min(12,floors);p++){
         if(kind!==3&&p%5!==1)b.box(rail,0,-.07,z+p*floor+.07,span,.36,.124)
         if(r()<.64){
           const u=a+(Math.floor(r(0,cols))+.49)*unit,v=z+p*floor+.46
           b.box(zinc,u,-.41,v,1.15,.84,.68)
           b.box(steel,u,-.85,v+.08,.98,.07,.45)
         }
       }
       if(!t&&(j===0||j===2))entrance(b,f,r,span,h)
       if(!t&&j===3&&kind<2)escape(b,r,span,h,floor)
     }
   }
   z=end
 }
 b.axes(x,y,angle)
 if(level===0){
   const rw=w*(step?.74:1),rd=d*(step?.74:1)
   const H=roof>.75?6:3.64
   b.box(stone,-rw*.118,-.06*rd,h+.32,rw*.356,rd*.32,H)
   b.box(steel,-rw*.118,-.06*rd,h+H+.22,rw*.38,rd*.353,.38)
   if(n>=8&&roof<.198){
     // A partially stripped frame above the plant floor.
     const rows=2+Math.floor(roof*9)
     for(let k=-2;k<=2;k++)for(let q of [-1,1]){
       const u=rw*k*.2,v=q*rd*.4
       b.box(slate,u,v,h+.3,.71,.67,rows*floor+r(-1,2))
       for(let j=1;j<=rows;j++){
         const Z=h+j*floor
         if(k<2&&!(j===rows&&k>=1))b.box(stone,u+.1*rw,v,Z,.2*rw,.56,.57)
         if(k%2===0&&q===1)b.box(iron,u,0,Z,.43,.8*rd,.54)
       }
     }
     b.box(slate,0,0,h+floor,rw*.84,rd*.84,.51)
     b.box(steel,-rw*.14,0,h+floor*2,rw*.53,rd*.84,.34)
   }
   if(lightWell){
     if(n>=19){
       b.box(rail,-rw*.118,-.06*rd,h+H+.6,rw*.237,rd*.26,5)
       b.cyl(rail,-rw*.118,-.06*rd,h+H+5.6,2.71,7.35,8,.35)
     }
     b.cyl(steel,-rw*.118,-.06*rd,h+H+.59,.19,n>=19?24:8,5,.066)
   }
 }
}
function original(b,f,o,k,level){
 const r=random(311,k,1)
 const {x,y,w,d,h,angle}=o
 b.axes(x,y,angle);f.axes(x,y,angle)
 // Small, separately rotated quays leave the original flooded avenue intact.
 if(level===0){
   b.box(slate,0,0,-.55,w+5.45,d+5.6,1.04)
   b.box(stone,0,0,.49,w+5.65,d+5.73,.14)
   return
 }
 if(k>=14&&level===1){
   for(const j of [-1,1]){
     b.box(steel,0,j*(d*.5-.2),h+.16,w,.45,.77)
     b.box(steel,j*(w*.5-.2),0,h+.16,.45,d,.77)
   }
   b.flat(slate,0,0,h+.36,w-.85,d-.85)
   for(let j=0;j<4;j++)tree(b,f,r,r(-w*.4,w*.4),-d*.39,h+.39,r(3,8),true)
 }
 for(let j=0;j<4;j++){
   const span=atFace(b,f,o,j)
   if(level===1){
     if(j===2||j===(x<0?3:1)||k>=14){
       for(let u=0;u<Math.max(3,span*h/420);u++){
         const Z=u<2?h+.4:3.63*Math.floor(r(2,h/3.63))
         vines(f,r,r(-.39,.39)*span,-.5,Z,r(5.2,11),r(6,16))
       }
     }
     if(k!==0&&r()<.86)tree(b,f,r,r(-.4,.4)*span,-2.24,.52,r(5.6,14),true)
   }else{
     if(j===2&&k!==0)entrance(b,f,r,span,h)
     if(j===3&&k%3===0)escape(b,r,span,h,3.63)
     if(j%2===0)lamp(b,span*.41,-2.26,.57)
     for(let q=0;q<7;q++){
       const u=r(-.49,.49)*span
       b.box(moss,u,-2.44,.55,r(.7,3),r(.62,.95),r(.05,.35))
       vines(f,r,u,-2.91,.73,r(1,4),1.2)
     }
   }
 }
}
function district(b,f,i,j,level){
 const tile=lot(i,j),{land,x,y,buildings}=tile,r=random(i,j,47+level)
 b.axes(x,y);f.axes(x,y)
 if(land==='water'){
   if(mod(j+2,19)===0&&crossing(i))bridge(b,f,x-32,y-32,level)
   return
 }
 if(land==='old')return
 if(!level){
   b.box(tar,0,0,-.55,64,64,.86)
   b.box(stone,0,0,.31,51.25,51.25,.25)
   b.box(land==='grove'?moss:slate,0,0,.56,48.69,48.69,.08)
   if(land==='town'&&buildings.length>0){
     b.flat(moss,0,0,.65,47.78,47.78)
   }
 }else if(level===1){
   const garden=land==='grove'||land==='wheel'
   if(land!=='port'){
     for(let k=0;k<(garden?19:5);k++){
       const t=k%4,q=r(-22.8,22.8)
       const u=(t<2?q:(t===2?22:-22)),v=(t>=2?q:(t===0?22:-22))
       tree(b,f,r,land==='grove'?r(-23,23):u,land==='grove'?r(-23,23):v,.53,r(garden?8:5,garden?21:15),true)
     }
   }
   for(const a of [0,Math.PI/2]){
     b.axes(x,y,a)
     if((a===0&&river(j-1))||(a>0&&river(j)))continue
     for(let k=-3;k<=3;k++){
       if(r()>.12)b.flat(yellow,1.36+k*7.2,-31.79,.335,3.8,.155)
     }
     b.flat(paint,0,-26.46,.337,50.77,.16)
     for(let k=0;k<6;k++)b.flat(paint,23.91,-26.3-.94*k,.332,3.46,.46)
     b.axes(x,y,a+Math.PI)
     b.flat(paint,0,-26.46,.337,50.77,.16)
     for(let k=0;k<6;k++)b.flat(paint,-23.91,-26.3-.94*k,.332,3.46,.46)
   }
 }else{
   for(let q=0;q<4;q++){
     b.axes(x,y,sides[q]);f.axes(x,y,sides[q])
     const shore=q===1&&river(j-1)||q===3&&river(j+1)
     const ramp=(q===0&&crossing(i)||q===2&&crossing(i+1))&&(river(j-1)||river(j+1))
     if(!ramp&&!shore){
       lamp(b,-25.15,-18,.57,-1)
       if(r()<.73)car(b,r,-r(27.4,29.3),r(-14,14),.32,r()<.5?1:-1)
       if(q===0||q===2){
         // Remains of a signal mast with corroded street-name boards.
         b.cyl(steel,-24.99,24.3,.56,.141,5.93,6)
         b.rod(steel,[-24.99,24.3,6.46],[-30.5,24.3,6.46],.121)
         b.box(black,-29.54,24.3,5.1,.56,.48,1.39)
         for(let t=0;t<3;t++)b.rod([[43,92,77,3],ochre,red][t],[-29.54,24.51,5.37+.4*t],[-29.54,24.59,5.37+.4*t],.148,.148,7)
         b.box(signs[1],-25.98,24.34,3.39,2.66,.102,.54)
         b.box(paint,-25.99,24.28,3.63,2.39,.02,.073)
       }
       if(r()<.27){
         b.box(stone,-29.05,16,.31,5.21,.82,.74)
         for(let t=-3;t<=3;t++)b.box(t%2?yellow:black,-29.05+.73*t,16,1.05,.73,.68,.26)
       }
     }
     for(let n=0;n<10;n++){
       const y=r(-23,23),w=r(.52,1.15),s=r(.57,3.92)
       b.box(moss,-24.86,y,.56,w,s,r(.02,.17))
       if(n%2===0)tree(b,f,r,-24.89,y,.57,r(1.34,3.2),true)
     }
     for(let l=0;l<6;l++){
       const x=r(-27,-24.6),y=r(-24,24)
       b.box(r()>.27?stone:iron,x,y,x< -25.62?.31:.57,r(.22,.74),r(.21,1.21),r(.08,.38))
     }
   }
 }
 buildings.forEach((o,k)=>building(b,f,o,level,(i*219+j*137)*2+k))
}
export function generate(sx,sy,width,level,plants){
 const b=new Batch(),f=new Batch()
 f.plants=plants
 for(let i=sx;i<sx+width;i++)for(let j=sy;j<sy+width;j++)district(b,f,i,j,level)
 core.forEach((o,k)=>{
   const i=Math.round(o.x/STEP),j=Math.round(o.y/STEP)
   if(i>=sx&&i<sx+width&&j>=sy&&j<sy+width)original(b,f,o,k,level)
 })
 return {b,f}
}

// A small moving set of sectors. Each level adds detail to the same building,
// so crossing a loading boundary never replaces its silhouette or footprint.
const bands=[
 {width:4,range:820,extent:158},
 {width:2,range:306,extent:142},
 {width:1,range:108,extent:12}
]
export function outskirts(scene,material,leaves){
 const loaded=new Map()
 const add=(b,f,name)=>{
   const list=[b.mesh(material,name),f.mesh(leaves,name+' • foliage')].filter(Boolean)
   for(const m of list){
     if(name.startsWith('District 0:')||name.endsWith(' 0'))m.layers.enable(2)
     scene.add(m)
   }
   return list
 }
 const fixed=[]
 for(const [x,y,radius,draw] of landmarks){
   for(const level of [0,1]){
     const b=new Batch(),f=new Batch()
     draw(b,f,level)
     fixed.push({x,y,radius:radius+(level?365:860),list:add(b,f,'Landmark '+x+' '+level)})
   }
 }
 let lastX=Infinity,lastY=Infinity
 function update(x,y){
   if(Math.hypot(x-lastX,y-lastY)<9)return false
   lastX=x;lastY=y
   for(const s of fixed)for(const m of s.list)m.visible=Math.hypot(s.x-x,s.y-y)<s.radius
   const missing=new Set(loaded.keys())
   for(const [level,{width,range,extent}] of bands.entries()){
     const size=width*STEP,limit=range+extent
     const ox=Math.floor((x+32)/size),oy=Math.floor((y+32)/size),steps=Math.ceil(limit/size)
     for(let a=ox-steps;a<=ox+steps;a++)for(let d=oy-steps;d<=oy+steps;d++){
       const dx=Math.max(0,Math.abs(a*size+size*.5-32-x)-size*.5)
       const dy=Math.max(0,Math.abs(d*size+size*.5-32-y)-size*.5)
       const dist=Math.hypot(dx,dy)
       const key=level+':'+a+':'+d
       if(dist>limit+40)continue
       if(loaded.has(key)){missing.delete(key);continue}
       if(dist>limit)continue
       const {b,f}=generate(a*width,d*width,width,level)
       loaded.set(key,add(b,f,'District '+key))
     }
   }
   for(const key of missing){
     for(const m of loaded.get(key)){scene.remove(m);m.geometry.dispose()}
     loaded.delete(key)
   }
   return true
 }
 return update
}
