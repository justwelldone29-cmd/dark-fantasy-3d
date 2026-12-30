import test from 'node:test'
import assert from 'node:assert/strict'
import * as T from 'three'
import {lot,core,STEP,river,stops} from '../grid.js'
import {generate,outskirts} from '../extension.js'
import {landmarks} from '../landmarks.js'
import {Batch} from '../geometry.js'

function validate(b){
 const n=b.p.length/3
 assert.equal(b.uv.length,2*n)
 assert.equal(b.t.length,4*n)
 assert.equal(b.indices.length%3,0)
 assert(b.p.every(Number.isFinite)&&b.uv.every(Number.isFinite))
 assert(b.indices.every(i=>Number.isInteger(i)&&i>=0&&i<n))
 assert(b.t.every(x=>Number.isFinite(x)&&x>=0&&x<=255))
}

test('landmark structures have complete surfaces, UVs and valid indices',()=>{
 for(const [,,,build] of landmarks)for(const level of [0,1]){
   const b=new Batch(),f=new Batch()
   build(b,f,level)
   validate(b);validate(f)
   assert(b.indices.length>0)
 }
 for(const level of [0,1,2]){
   for(const [x,y] of [[-1,-3],[3,4],[-14,-19],[0,0],[53,-17]]){
     const {b,f}=generate(x,y,2,level)
     validate(b);validate(f)
   }
 }
})

test('district plan matches the floodplain and preserves every arrival point',()=>{
 for(let i=-25;i<=25;i++)for(let j=-25;j<=25;j++){
   const a=lot(i,j)
   assert.deepEqual(a,lot(i,j))
   if(river(j))assert.equal(a.land,'water')
   for(const o of a.buildings){
     assert(o.h>0&&o.w>0&&o.d>0)
     assert(Math.abs(o.x-a.x)+o.w/2<STEP/2)
     assert(Math.abs(o.y-a.y)+o.d/2<STEP/2)
   }
 }
 for(const [name,x,y,z] of stops){
   const {buildings}=lot(Math.round(x/STEP),Math.round(y/STEP))
   for(const o of core.concat(buildings)){
     const c=Math.cos(o.angle),s=Math.sin(o.angle),dx=x-o.x,dy=y-o.y
     assert(z>o.h||Math.abs(dx*c+dy*s)>o.w/2||Math.abs(dy*c-dx*s)>o.d/2,name)
   }
 }
})

test('crossing multiple kilometres in all directions releases old sectors and restores the original streets',()=>{
 const scene=new T.Scene(),stream=outskirts(scene,{},{}),before=new Map()
 assert(stream(0,0))
 assert(!stream(1,1))
 let disposed=0
 for(const m of scene.children)if(m.name.startsWith('District')){
   const g=m.geometry
   before.set(m.name,[g.index.count,...g.attributes.position.array.slice(-12)])
   g.addEventListener('dispose',()=>disposed++)
 }
 for(const [x,y] of [[3700,0],[0,5260],[-4600,0],[0,-4120],[0,0]]){
   assert(stream(x,y))
   assert(scene.children.length<340)
   assert(scene.children.some(m=>m.name.startsWith('District')&&m.geometry.boundingSphere.distanceToPoint(new T.Vector3(x,y,5))<50))
 }
 assert.equal(disposed,before.size)
 for(const m of scene.children)if(m.name.startsWith('District')){
   const g=m.geometry
   assert.deepEqual([g.index.count,...g.attributes.position.array.slice(-12)],before.get(m.name))
   before.delete(m.name)
 }
 assert.equal(before.size,0)
})
