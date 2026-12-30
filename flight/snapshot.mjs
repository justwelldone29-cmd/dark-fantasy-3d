// Fixed, editable copy of the central districts for Blender (the browser streams indefinitely).
import fs from 'node:fs'
import {generate} from './extension.js'
import {Batch} from './geometry.js'
import {landmarks} from './landmarks.js'
import {stops,random} from './grid.js'

const folder=new URL('./cache/',import.meta.url)
fs.mkdirSync(folder,{recursive:true})
const handle=fs.openSync(new URL('districts.bin',folder),'w')
const parts=[],plants=[]
const tri=values=>fs.writeSync(handle,Buffer.from(values.buffer,values.byteOffset,values.byteLength))
const windowTints=[[37,55,53,4],[33,43,43,4],[44,64,69,4],[28,37,42,4],[18,26,28,4],[35,52,54,4],[50,68,72,4],[26,37,41,4],[21,23,19,0]]
function write(name,b){
 if(!b.indices.length)return
 parts.push([name,b.p.length/3,b.indices.length/3])
 tri(new Float32Array(b.p));tri(new Uint32Array(b.indices))
 const colors=new Uint8Array(b.indices.length/3*4)
 for(let t=0;t<b.indices.length;t+=3){
   const start=b.indices[t]*4
   for(let j=0;j<4;j++)colors[t/3*4+j]=b.t[start+j]
 }
 tri(colors)
}
function windows(b,i,j){
 // Convert the WebGL material's window bays to individual panes in Blender.
 const g=new Batch(),r=random(i,j,104)
 for(let t=0;t<b.indices.length;t+=3){
   const a=b.indices[t],kind=b.t[a*4+3]
   if(kind<20)continue
   const x=b.p[a*3],y=b.p[a*3+1],z=b.p[a*3+2],N=b.uv[2*a+2],M=b.uv[2*a+5]
   const dx=(b.p[a*3+3]-x)/N,dy=(b.p[a*3+4]-y)/N,dz=(b.p[a*3+8]-z)/M
   const gap=[.195,.14,.031,.021,.074][kind-20],lintel=[.194,.125,.094,.036,.19][kind-20]
   const p=(u,v)=>[x+dx*u+dy*.018,y+dy*u-dx*.018,z+dz*v]
   for(let u=0;u<N;u++)for(let v=0;v<M;v++){
     const tint=windowTints[Math.floor(r(0,9))]
     g.quad(tint,p(u+gap,v+lintel),p(u+1-gap,v+lintel),p(u+1-gap,v+1-lintel),p(u+gap,v+1-lintel))
   }
   t+=3
 }
 return g
}
for(const [k,[,,,draw]] of landmarks.entries()){
 const b=new Batch(),f=new Batch();f.plants=plants
 draw(b,f,0);draw(b,f,1)
 write(['Причалы','Колесо обозрения','Грузовой порт','Эстакада'][k],b)
}
for(let a=-4;a<=4;a++)for(let d=-4;d<=4;d++){
 const i=a*2,j=d*2
 const name='Квартал '+a+' · '+d
 for(let level=0;level<3;level++){
   if(level===2&&(Math.abs(a)>2||Math.abs(d)>2))continue
   if(level===1&&(Math.abs(a)>3||Math.abs(d)>3))continue
   const {b}=generate(i,j,2,level,plants)
   write(name+[' • дома',' • крыши',' • улицы'][level],b)
   if(!level)write(name+' • окна',windows(b,i,j))
 }
}
fs.closeSync(handle)
fs.writeFileSync(new URL('districts.json',folder),JSON.stringify({parts,plants,stops}))
console.log(parts.length,'meshes,',parts.reduce((s,p)=>s+p[2],0),'faces,',plants.length,'plants')
