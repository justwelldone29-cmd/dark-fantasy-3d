import * as T from 'three'
import {random} from './grid.js'

export const steel=[61,67,65,3],iron=[113,71,45,3],ochre=[212,124,51,10],zinc=[144,148,135,3],
 stone=[136,132,117,1],pale=[188,180,158,11],slate=[78,80,74,1],tar=[62,66,61,14],
 glass=[42,63,69,4],black=[29,31,29,0],moss=[77,94,50,15],wood=[100,80,52,5],
 paint=[214,202,153,19],yellow=[209,153,55,19],red=[150,57,38,10]
export const TAU=Math.PI*2
export class Batch {
 constructor(){
   this.p=[];this.t=[];this.indices=[];this.uv=[];this.axes()
 }
 axes(x=0,y=0,angle=0){this.x=x;this.y=y;this.c=Math.cos(angle);this.s=Math.sin(angle)}
 vertex(x,y,z,color,u=0,v=0){
   this.p.push(this.x+this.c*x-this.s*y,this.y+this.s*x+this.c*y,z)
   this.t.push(color[0],color[1],color[2],color[3])
   this.uv.push(u,v)
 }
 quad(col,a,b,c,d,w=1,h=1){
   const n=this.p.length/3
   this.vertex(a[0],a[1],a[2],col)
   this.vertex(b[0],b[1],b[2],col,w,0)
   this.vertex(c[0],c[1],c[2],col,w,h)
   this.indices.push(n,n+1,n+2)
   if(d){
     this.vertex(d[0],d[1],d[2],col,0,h)
     this.indices.push(n,n+2,n+3)
   }
 }
 // Closed solids, including the underside of bridges and cornices.
 box(col,x,y,z,w,d,h){
   const l=x-w*.5,r=x+w*.5,a=y-d*.5,b=y+d*.5,t=z+h
   const n=this.p.length/3
   this.vertex(l,a,z,col);this.vertex(r,a,z,col);this.vertex(r,b,z,col);this.vertex(l,b,z,col)
   this.vertex(l,a,t,col);this.vertex(r,a,t,col);this.vertex(r,b,t,col);this.vertex(l,b,t,col)
   this.indices.push(n,n+1,n+5,n,n+5,n+4,n+1,n+2,n+6,n+1,n+6,n+5,n+2,n+3,n+7,n+2,n+7,n+6,
     n+3,n,n+4,n+3,n+4,n+7,n+4,n+5,n+6,n+4,n+6,n+7,n+2,n+1,n,n+3,n+2,n)
 }
 flat(col,x,y,z,w,d){
   this.quad(col,[x-w/2,y-d/2,z],[x+w/2,y-d/2,z],[x+w/2,y+d/2,z],[x-w/2,y+d/2,z])
 }
 rod(col,a,b,r,t=r,sides=4){
   const [x,y,z]=a,dx=b[0]-x,dy=b[1]-y,dz=b[2]-z
   const l=Math.hypot(dx,dy),len=Math.hypot(l,dz)||1
   const u=l?-dy/l:1,v=l?dx/l:0
   const first=this.p.length/3
   for(let j=0;j<sides;j++){
     const angle=TAU*(j+.5)/sides,cs=Math.cos(angle),sn=Math.sin(angle)/len
     const U=cs*u-sn*dz*v,V=cs*v+sn*dz*u,W=sn*l
     this.vertex(x+U*r,y+V*r,z+W*r,col)
     this.vertex(b[0]+U*t,b[1]+V*t,b[2]+W*t,col)
     const p=first+2*j,q=first+2*((j+1)%sides)
     this.indices.push(p,q,q+1,p,q+1,p+1)
     if(j>0&&j<sides-1)this.indices.push(first,q,p,first+1,p+1,q+1)
   }
 }
 cyl(col,x,y,z,r,h,sides=10,t=r){this.rod(col,[x,y,z],[x,y,z+h],r,t,sides)}
 mesh(mat,label){
   if(!this.p.length)return
   const g=new T.BufferGeometry()
   g.setAttribute('position',new T.Float32BufferAttribute(this.p,3))
   g.setAttribute('tint',new T.Uint8BufferAttribute(this.t,4,true))
   g.setAttribute('uv',new T.Float32BufferAttribute(this.uv,2))
   g.setIndex(this.indices);g.computeBoundingSphere()
   const obj=new T.Mesh(g,mat)
   obj.name=label
   obj.matrixAutoUpdate=false
   return obj
 }
}

// Build the leaf and ivy cutouts once. Each branch has its own pitch, spread and colour.
export function leafTexture(){
 const canvas=document.createElement('canvas'),s=512
 canvas.width=s*2;canvas.height=s
 const c=canvas.getContext('2d'),r=random(315,4)
 function twig(x,y,u,v,w){
   c.lineWidth=w;c.lineCap='round';c.strokeStyle='#615d44'
   c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke()
 }
 function leaf(x,y,angle,d,b){
   c.save();c.translate(x,y);c.rotate(angle)
   c.fillStyle='rgb('+b+','+Math.floor(b*1.04)+','+Math.floor(b*.84)+')'
   c.beginPath();c.moveTo(0,0);c.bezierCurveTo(-d*.53,-d*.28,-d*.37,-d*.77,0,-d)
   c.bezierCurveTo(d*.51,-d*.54,d*.44,-d*.29,0,0);c.fill();c.restore()
 }
 for(let k=0;k<8;k++){
   const a=k*2.4,x=256+Math.cos(a)*r(78,115),y=228+Math.sin(a)*r(40,135)
   twig(248,447,x,y,6)
   for(let i=0;i<13;i++){
     const f=r(0,TAU),u=x+Math.sin(f)*r(28,92),v=y+Math.cos(f)*r(32,85)
     twig(x,y,u,v,2)
     for(let j=0;j<16;j++){
       const t=r(),off=r(-16,16)
       leaf(x*(1-t)+u*t+off,y*(1-t)+v*t+r(-15,15),r(-1.9,1.9),r(7,24),Math.floor(r(92,184)+.11*(410-v)))
     }
   }
 }
 c.translate(s,0)
 for(let k=0;k<36;k++){
   const len=r(.17,1)*490*(1-.48*Math.abs(k-18)/18)
   let x=38+k*12,y=r(-12,33)
   for(let i=0;i<len;i+=5){
     const u=x+r(-4,4)+Math.sin(i*.05+k)*1.6,v=y+5
     twig(x,y,u,v,2)
     leaf(x,y,Math.PI+r(-1.55,1.55),r(7,24),Math.floor(r(96,232)))
     x=u;y=v
   }
 }
 const tex=new T.CanvasTexture(canvas)
 tex.colorSpace=T.NoColorSpace
 return tex
}

export function tree(b,f,r,x,y,z,H,thin=false){
 if(f.plants)f.plants.push([0,f.x+x*f.c-y*f.s,f.y+x*f.s+y*f.c,z,H])
 const h=H*r(.42,.66),q=r(-.09,.09)*H,t=r(-.07,.07)*H,base=[x+q,y+t,z+h]
 if(!f.plants)b.rod(wood,[x,y,z-.18],base,H*.032,H*.014,5)
 const n=thin?5:10
 const green=r(.85,1.16)
 for(let a=0;a<n;a++){
   const ang=a*2.4,cs=Math.cos(ang),sn=Math.sin(ang)
   const R=H*(.11+.14*(1-a/n))*r(.6,1.18)
   const crown=[x+q+cs*R,y+t+sn*R,z+H*(.42+.46*a/n+r(-.06,.08))]
   const [u,v,w]=crown
   if(!f.plants&&(!thin||a%2===0))b.rod(wood,[x+q*.69,y+t*.69,z+h*.69],crown,H*.012,H*.003,3)
   const size=H*r(.17,.24)*(thin?1.26:1),light=green*(.81+.38*a/n)
   const col=[125*light,157*light,76*light,16]
   for(let k=0;k<(thin?2:3);k++){
     const l=ang+k*1.09,dx=Math.cos(l)*size,dy=Math.sin(l)*size,up=k===2?.32:.93
     const p=(a,b)=>[u+dx*a-dy*b*(1.16-up),v+dy*a+dx*b*(1.16-up),w+b*size*up]
     f.quad(col,p(-1,-1),p(1,-1),p(1,1),p(-1,1))
   }
 }
}
export function vines(f,r,x,y,z,w,h,angle=0){
 if(f.plants)f.plants.push([1,f.x+x*f.c-y*f.s,f.y+x*f.s+y*f.c,z,w,h,angle+Math.atan2(f.s,f.c)])
 const cs=Math.cos(angle),sn=Math.sin(angle)
 const p=(t,Z,off)=>[x+t*cs+off*sn,y+t*sn-off*cs,Z]
 const tint=r(.82,1.22)
 const leaf=[118*tint,151*tint,74*tint,17]
 const offset=r(-.14,.14)*w
 f.quad(leaf,p(offset-w*.44,z-h,.06),p(offset+w*.44,z-h,.06),p(w*.5,z,.23),p(-w*.5,z,.23))
 // Fold two separate tendrils around the sill to retain volume at grazing angles.
 for(const k of [-1,1]){
   const t=k*w*.26,q=.14*w
   f.quad(leaf,p(t-q,z-h*.6,.13),p(t+q,z-h*.76,.45),p(t+q,z+.12,.83),p(t-q,z+.2,.04))
 }
}
