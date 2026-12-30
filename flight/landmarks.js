import {steel,iron,ochre,zinc,stone,pale,slate,tar,glass,black,moss,wood,paint,yellow,red,TAU,tree,vines} from './geometry.js'
import {random} from './grid.js'

const oxide=[172,78,43,10],jade=[64,97,90,3],ivory=[216,204,164,1],olive=[81,88,60,3]
export function lamp(b,x,y,z,side=1){
 b.cyl(steel,x,y,z,.135,6.6,6,.067)
 b.rod(steel,[x,y,z+6.46],[x+side*1.35,y,z+7],.081)
 b.box(zinc,x+side*1.39,y,z+6.88,.8,.39,.2)
 b.box(pale,x+side*1.39,y,z+6.81,.72,.3,.07)
}
export function car(b,r,x,y,z,side=1){
 const c=[iron,olive,ivory,red,jade,steel,zinc][Math.floor(r(0,7))]
 const h=r(.91,1.22)
 b.box(black,x,y,z+.13,1.6,4,.28)
 b.box(c,x,y,z+.29,1.89,4.2,.56*h)
 b.box(steel,x,y+side*2.08,z+.29,1.82,.16,.17)
 b.box(c,x,y,z+.78*h,1.82,4.06,.12)
 const line=(u,v)=>[x+u*(v?.76:.91),y+side*((v?.95:1.41)*Math.sign(u||1)),z+(v?1.39:.85)*h]
 for(const k of [-1,1]){
   const a=line(k,0),d=line(k,1),p=[2*x-a[0],a[1],a[2]],q=[2*x-d[0],d[1],d[2]]
   b.quad(glass,a,p,q,d)
   b.quad(glass,a,[a[0],2*y-a[1],a[2]],[d[0],2*y-d[1],d[2]],d)
   b.rod(c,a,d,.058);b.rod(c,p,q,.055)
   b.box(c,x+k*.85,y,z+.84*h,.13,.106,.54*h)
   b.box(pale,x+k*.68,y+side*2.1,z+.59,.36,.065,.15)
   b.box(red,x+k*.65,y-side*2.1,z+.64,.4,.065,.14)
   for(const j of [-1,1])b.rod(black,[x+.71*k,y+1.32*j,z+.31],[x+1.01*k,y+1.32*j,z+.31],.336,.336,8)
 }
 b.box(c,x,y,z+1.37*h,1.55,2,.105)
 if(r()<.48)b.flat(moss,x-.09,y+.19,z+1.37*h+.11,1.13,1.24)
}

export function bridge(b,f,x,y,lod){
 b.axes(x,y);f.axes(x,y)
 const r=random(x,y,7)
 // Broken paint, diagonal wind bracing and a curved pair of suspension cables.
 const deck=t=>12.3-Math.max(0,Math.abs(t)-69)*11.96/72
 if(lod===0){
   for(const [a,d] of [[-141,-69],[-69,69],[69,141]]){
     const u=deck(a),v=deck(d)
     b.quad(tar,[-6.3,a,u],[6.3,a,u],[6.3,d,v],[-6.3,d,v])
     b.quad(slate,[-6.3,a,u-1.6],[6.3,a,u-1.6],[6.3,d,v-1.6],[-6.3,d,v-1.6])
     for(const k of [-1,1]){
       b.quad(iron,[6.3*k,a,u],[6.3*k,a,u-1.6],[6.3*k,d,v-1.6],[6.3*k,d,v])
       b.rod(zinc,[6.18*k,a,u+.24],[6.18*k,d,v+.24],.28)
       for(const off of [.095,4.88])b.rod(off<1?yellow:paint,[k*off,a,u+.015],[k*off,d,v+.015],.069)
     }
   }
   for(const side of [-1,1]){
     const t=side*55
     b.box(slate,0,t,-1,22,10,5.6)
     b.box(stone,0,t,4.6,21,9,.54)
     for(const k of [-1,1]){
       b.box(oxide,7.66*k,t,5,2.4,4.5,50)
       b.box(iron,k*7.66,t,55,2.68,4.8,1.2)
       b.box(ochre,k*7.66,t,56.2,1.63,2.82,.4)
       for(const m of [-1,1])b.box(red,k*7.66,t+2.25*m,5,1.6,.41,50)
       b.rod(iron,[k*6.01,side*129,deck(129)],[k*7.66,t,54.1],.41)
     }
     for(const z of [8.6,32,42,52]){
       b.box(oxide,0,t,z,14,3.8,1.6)
       for(const k of [-1,1]){
         b.box(iron,0,t,z+(k>0?1.52:0),14,4.1,.29)
         if(z>20&&z<50)b.rod(oxide,[-6.7*k,t,z+1.5],[6.7*k,t,z+10],.58)
       }
     }
     for(const u of [81,106]){
       b.box(slate,0,side*u,-1,11,2,deck(u)-.4)
     }
     const p=j=>[7.66*side,(j-12)*55/12,19.1+35*((j-12)/12)**2]
     for(let j=0;j<24;j++){
       const q=p(j)
       b.rod(iron,q,p(j+1),.29,.29,6)
       if(j)b.rod(steel,q,[6.17*side,q[1],12.2],.085)
     }
   }
 }
 if(lod===1){
   for(const k of [-1,1]){
     for(let t=-135;t<=135;t+=5){
       const x=6.07*k
       b.box(steel,x,t,deck(t)+.18,.1,.1,1.08)
       b.rod(steel,[x,t,deck(t)+1.2],[x,t+5,deck(t+5)+1.2],.09)
       if(t%20===0)lamp(b,x,t,deck(t),-k)
       if(Math.abs(t)<=65){
         b.box(iron,0,t,10.43,13.2,.56,.45)
         b.rod(ochre,[6.37*k,t,10.7],[6.37*k,t+5,12.23],.2)
         if(r()<.26)vines(f,r,x*1.065,t,12.5,r(2.5,7),r(2,8),k*Math.PI/2)
       }else{
         const a=[k*7.66,Math.sign(t)*55,54.1],h=54.1-(Math.abs(t)-55)*.67
         if(Math.abs(t)<129)b.rod(steel,[k*6.19,t,deck(t)],[a[0]-k*(Math.abs(t)-55)*.022,t,h],.076)
       }
     }
     for(const t of [-56,54]){
       for(let j=0;j<12;j++)b.box(iron,k*7.66,t,6+j*4,2.54,3.1,.25)
     }
   }
   for(let j=0;j<16;j++){
     const d=j%2?-1:1
     car(b,r,d*r(1.34,4.45),-60+j*7.61,12.33,d)
   }
   for(const t of [-48,-13,28,47])tree(b,f,r,-5.24,t,12.31,r(3.1,6.8))
 }
}

function wheel(b,f,lod){
 const r=random(84,58,9)
 b.axes(-256,-67,.55);f.axes(-256,-67,.55)
 const p=(a,r,y)=>[Math.cos(a)*r,y,Math.sin(a)*r+29]
 if(lod===0){
   b.box(stone,0,0,.4,32,22,1.38)
   b.box(iron,0,0,1.78,31,20,.38)
   b.rod(iron,[0,-6,29],[0,6,29],1.53,1.53,12)
   for(const k of [-1,1]){
     for(const u of [-1,1])b.rod(oxide,[14*u,9*k,1.8],[0,3.6*k,29],1.1,.65,6)
     b.rod(ochre,[0,3.4*k,29],[0,4.1*k,29],3.2,3.2,18)
     for(let i=0;i<36;i++){
       const a=TAU*i/36,d=TAU*(i+1)/36
       const q=(ang,R)=>p(ang,R,k*2.06)
       b.rod(red,q(a,24),q(d,24),.32)
       b.rod(ochre,q(a,21.8),q(d,21.8),.19)
       b.rod(iron,q(a,24),q(d,21.8),.15)
       b.rod(ochre,q(a,1),q(a,22),.112)
       if(i%3===0)b.rod(iron,q(a,3),q(d,24),.11)
     }
   }
   for(let i=0;i<36;i++){
     const a=TAU*i/36,[x,,z]=p(a,24,0)
     b.rod(steel,p(a,24,-2.16),p(a,24,2.16),.15)
     if(i%2||i===6||i===24)continue
     const c=[oxide,jade,ochre][i%3]
     b.box(c,x,0,z-3.48,2.16,3,1)
     b.box(glass,x,0,z-2.48,2.05,2.87,1.28)
     b.box(c,x,0,z-1.2,2.45,3.14,.28)
     for(const k of [-1,1])b.rod(steel,[x,k*1.46,z],[x,k*1.46,z-.98],.11)
   }
 }
 if(lod===1){
   for(const k of [-1,1]){
     for(let i=0;i<16;i++){
       const [x,y,z]=p(i*TAU/16,23.2,2.21*k)
       if(r()<.55)vines(f,r,x,y,z,3.8,r(3,10),k<0?0:Math.PI)
     }
     for(let j=0;j<5;j++)tree(b,f,r,k*r(12,21),r(-21,21),.6,r(7,16))
     for(let j=0;j<4;j++){
       const x=j*8-12,y=k*18
       b.box([jade,oxide,slate][j%3],x,y,.6,6,3.8,2.65)
       b.box(black,x,y-k*1.93,1.58,5.43,.1,1.4)
       for(let l=0;l<9;l++)b.box(l%2?ivory:red,x+(l-4)*.79,y,3.2,.79,5.2,.42)
       vines(f,r,x,y-2.6,3.62,5,r(2,4))
     }
   }
 }
}

function harbour(b,f,lod){
 const r=random(182,197,1)
 b.axes(284,-93);f.axes(284,-93)
 if(lod===0){
   b.box(slate,0,1,-1.6,130,13,3.1)
   b.box(stone,0,1,1.5,131,13.5,.57)
   for(const u of [-28,18]){
     for(const k of [-1,1]){
       for(const d of [-1,1]){
         b.rod(ochre,[u+7*k,5*d,2],[u+4*k,3*d,16],.9,.7)
         b.box(steel,u+7*k,5*d,2,3,2,2)
       }
       b.rod(ochre,[u+2*k,5,16],[u+2*k,-1,40],.51)
       b.rod(ochre,[u+2*k,-7,16],[u+2*k,-1,40],.46)
       b.rod(steel,[u+2*k,-1,40],[u+2*k,13,18],.157)
       b.rod(steel,[u+2*k,-1,40],[u+2*k,-34,27],.134)
       b.rod(steel,[u+2*k,-1,40],[u+2*k,-15,22],.134)
       for(const j of [0,2])b.rod(ochre,[u+2*k,14,16+j],[u+2*k,-36,25+j],.28)
       const p=(i,t)=>[u+2*k,14-2.5*i,16+.45*i+t]
       for(let j=0;j<20;j++){
         b.rod(oxide,p(j,0),p(j+1,2),.139)
         b.rod(iron,p(j,0),p(j,2),.118)
         if(k>0)b.rod(ochre,p(j,0),[u-2,14-2.5*j,16+.45*j],.18)
       }
       b.rod(steel,[u+k,-29,24],[u+.44*k,-29,10],.071)
     }
     b.box(steel,u,0,14.4,12,17,1.75)
     b.box(ochre,u,-.8,39.6,5.1,2.4,1.3)
     b.box(jade,u,9,16,6.5,8,4.2)
     b.box(ochre,u-4,-6,16,4.2,4,4)
     b.box(glass,u-4,-8.1,17.4,3.7,.3,1.85)
     b.box(iron,u,-29,9.3,1.5,1.35,1.35)
   }
   b.box(iron,-5,-26,-.5,68,14,3.36)
   b.box(steel,-5,-26,2.86,68,14,.62)
   b.box(ivory,21,-26,3.48,9,12,6)
   b.box(glass,21,-26,8.48,9.35,12.4,2)
   b.box(ivory,21,-26,10.48,10,13,.44)
   b.cyl(oxide,26,-26,3.48,1.5,10)
   b.cyl(black,26,-26,13.48,1.56,1.21)
   for(let i=0;i<5;i++)for(let j=0;j<4;j++){
     for(let k=0;k<2;k++)if(k===0||r()>.5)b.box([iron,oxide,zinc,jade,olive][Math.floor(r(0,5))],-33+10.3*i,-31+3.03*j,3.48+2.69*k,10.15,2.89,2.65)
   }
   for(let i=0;i<7;i++){
     const x=-48+i*16
     for(let j=0;j<5;j++)for(let k=0;k<2;k++){
       if(k===1&&r()<.4)continue
       b.box([iron,jade,red,olive,ochre,ivory][Math.floor(r(0,6))],x,15+j*6.4,.62+k*2.7,12.04,2.75,2.67)
     }
   }
 }
 if(lod===1){
   for(let i=-16;i<=16;i++){
     b.cyl(iron,i*3.92,-4.7,2.07,.23,.54)
     b.box(i%2?yellow:black,i*3.92,-5.78,1.51,3.91,.13,.56)
     if(i%4===0)lamp(b,i*3.92,6.5,2.07)
     if(r()<.28)vines(f,r,i*3.9,-5.8,2,4,2.9)
   }
   for(let k=0;k<13;k++)tree(b,f,r,r(-57,57),r(9,43),.6,r(5.2,14))
 }
}

function metro(b,f,lod){
 b.axes(96,96);f.axes(96,96)
 const r=random(43,13)
 if(lod===0){
   for(let i=0;i<16;i++){
     const x=20*i
     b.box(stone,x,0,-.8,2,3.4,10.4)
     b.box(slate,x,0,8.7,3.4,8.67,1.4)
     if(i===11||i===12||i===15)continue
     b.box(stone,x+10,0,10,20,8.2,1.1)
     for(const k of [-1,1]){
       b.box(iron,x+10,k*3.95,10.46,20,.24,.92)
       for(const t of [-1,1])b.box(steel,x+10,k*1.73+.77*t,11.1,20,.15,.23)
     }
   }
   for(let j=0;j<6;j++){
     const x=61+j*18.6,y=1.74
     b.box(steel,x,y,11.32,16.9,2.63,.69)
     b.box(jade,x,y,12,18,3.11,1.27)
     b.box(ochre,x,y,13.27,18,3.14,.25)
     b.box(glass,x,y,13.52,17.97,3.09,1.24)
     b.box(ivory,x,y,14.76,18,3.14,.45)
     b.box(zinc,x,y,15.2,17.86,2.8,.29)
     for(let k=-5;k<=5;k++)b.box(ivory,x+k*1.77,y,13.5,.25,3.14,1.32)
     for(const u of [-6.19,0,6.19]){
       b.box(steel,x+u,y,12.02,1.5,3.18,2.77)
       for(const a of [-1,1])b.box(glass,x+u+a*.33,y,13.45,.54,3.2,.96)
     }
   }
   for(const k of [-1,1]){
     b.rod(iron,[220,k*4,10.2],[233,k*4,2.9],.48)
     b.rod(iron,[260,k*4,10.2],[248,k*4,7],.36)
   }
   b.quad(stone,[220,-4,11],[233,-4,2.9],[233,4,2.9],[220,4,11])
   b.quad(stone,[260,-4,11],[248,-4,7],[248,4,7],[260,4,11])
 }
 if(lod===1){
   for(let i=0;i<22;i++){
     const x=i*10+2
     for(const k of [-1,1]){
       if(r()<.43)vines(f,r,x,k*4.11,11.41,r(4,11),r(3.1,11),k<0?0:Math.PI)
       if(i%2===0){
         b.box(iron,x,k*3.8,11,.16,.16,8.3)
         b.box(steel,x,k*1.9,19,.17,4.15,.22)
       }
       if(i<21)b.box(steel,x+5,k*1.67,18.75,10,.065,.065)
     }
     if(i>=6&&i<=15)vines(f,r,x,3.32,15.44,r(3.5,8),r(3,6),Math.PI)
     if(i%4===0)tree(b,f,r,x,-2.3,11.12,r(3,6))
   }
   for(let i=0;i<220;i++)b.box(woodColor,i,0,11.1,.24,6.6,.1)
 }
}
const woodColor=[84,63,45,5]
export const landmarks=[[0,155,227,floodplain],[-256,-67,50,wheel],[284,-105,85,harbour],[246,96,164,metro]]

// The flooded old centre has narrow boardwalks and small remnants of higher ground.
export function floodplain(b,f,lod){
 const r=random(0,51,2)
 if(lod===0){
   for(const [x,y,a,l] of [[-71,62,.038,138],[80,68,-.043,126],[28,181,.018,87],[-87,209,Math.PI*.48,110],[3,290,Math.PI*.465,170]]){
     b.axes(x,y,a)
     b.box(iron,0,0,.24,3.8,l,.49)
     b.box(wood,0,0,.73,3.96,l,.16)
     for(let q=-l*.5+1;q<l*.5;q+=5){
       for(const k of [-1,1])b.cyl(wood,1.96*k,q,-1,.18,2.4,6)
       if(q+5<l*.5&&r()>.29)b.box(steel,-1.96,q+2.5,1.31,.1,5.2,.11)
     }
   }
 }else{
   for(const [x,y,a,l] of [[-71,62,.038,138],[80,68,-.043,126],[28,181,.018,87],[-87,209,Math.PI*.48,110],[3,290,Math.PI*.465,170]]){
     b.axes(x,y,a);f.axes(x,y,a)
     for(let q=-l*.5+1;q<l*.5;q+=5){
       if(r()<.24)lamp(b,1.78,q,.9,-1)
       if(r()<.33)b.box(moss,1.4,q,.88,1.1,3.4,.09)
       if(r()<.15)tree(b,f,r,-1.6,q,.72,r(3.1,6.1),true)
     }
   }
   for(const [x,y] of [[-90,57],[-104,104],[0,142],[72,213],[-101,261],[97,310],[2,343],[-131,181],[51,121]]){
     b.axes(x,y);f.axes(x,y)
     for(let k=0;k<11;k++){
       const u=r(-9,9),v=r(-8,8),R=r(3.1,6.2),h=r(.3,1.6)
       b.cyl(slate,u,v,-1,R,h+1,7,R*.79)
       b.cyl(moss,u,v,h-.05,R*.82,.28,7,R*.63)
       tree(b,f,r,u,v,h+.19,r(5.2,17),true)
     }
   }
   for(const [x,y,a] of [[-6,21,-.5],[4,53,.13],[-5,74,-.68],[61,108,.91],[81,189,.39],[-82,83,.06]]){
     b.axes(x,y,a);f.axes(x,y,a)
     car(b,r,0,0,-r(.15,.55))
     lamp(b,-3,3,-.48)
     for(let j=0;j<4;j++)b.cyl(moss,r(-5,5),r(-5,5),.03,r(.29,.83),r(.02,.17),7)
   }
 }
}
