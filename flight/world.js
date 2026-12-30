import * as T from 'three'
import {gunzipSync} from 'fflate'
import {outskirts} from './extension'
import {skyFn,vertexShader,fragmentShader,mirrorShader,leafDepth} from './shaders'
import {leafTexture,Batch,slate} from './geometry.js'
import {core,mod} from './grid.js'

function unpack(scene,bytes,material){
 const binary=gunzipSync(bytes)
 const n=new DataView(binary.buffer,binary.byteOffset,4).getUint32(0,true)
 const records=JSON.parse(new TextDecoder().decode(binary.subarray(4,n+4)))
 let offset=n+4
 const dynamic=[]
 for(const [name,count,nind,low,step,transforms] of records) {
    const xyz=new Float32Array(count*3), tint=new Uint8Array(count*4)
    const p=new Uint16Array(binary.buffer,offset+binary.byteOffset,count*3)
    offset+=count*6
    for(let i=0;i<count;i++){
      for(let j=0;j<3;j++)xyz[i*3+j]=low[j]+step[j]*p[j*count+i]
      for(let j=0;j<4;j++)tint[i*4+j]=binary[offset+j*count+i]
    }
    offset+=count*4
    const ix=new Uint16Array(binary.buffer,binary.byteOffset+offset,nind).slice()
    offset+=nind*2
    if(name.startsWith('Beyond the river')||name==='High water')continue
    const g=new T.BufferGeometry()
    g.setAttribute('position',new T.BufferAttribute(xyz,3))
    g.setAttribute('tint',new T.BufferAttribute(tint,4,true))
    g.setIndex(new T.BufferAttribute(ix,1))
    let obj
    if(transforms.length>1){
      obj=new T.InstancedMesh(g,material,transforms.length)
      const mats=transforms.map(a=>new T.Matrix4().fromArray(a))
      mats.forEach((m,i)=>obj.setMatrixAt(i,m))
      obj.frustumCulled=false
      g.computeBoundingSphere()
      const bounds=mats.map(m=>g.boundingSphere.clone().applyMatrix4(m))
      dynamic.push({obj,mats,bounds})
    }else{
      obj=new T.Mesh(g,material)
      obj.matrix.fromArray(transforms[0])
      obj.matrixAutoUpdate=false
      if(/Bentgrass|Pioneer clumps|Roof scree|Conduit|Fireweed|Understory|litter/.test(name))obj.userData.roof=true
    }
    obj.name=name
    scene.add(obj)
 }
 return dynamic
}
function unbase(x){
  const decoded=atob(x),bytes=new Uint8Array(decoded.length)
  for(let i=0;i<decoded.length;i++)bytes[i]=decoded.charCodeAt(i)
  return bytes
}
export async function makeWorld(canvas,assets){
 const renderer=new T.WebGLRenderer({canvas,alpha:false,antialias:true,powerPreference:'high-performance'})
 const scene=new T.Scene(),camera=new T.PerspectiveCamera(54,1,.09,1400)
 camera.up.set(0,0,1)
 const loader=new T.TextureLoader()
 const uniforms={}
 await Promise.all(['sky','concrete','moss','wall','brick','rust','lime','bark'].map(async name=>{
   const tex=await loader.loadAsync('data:image/jpeg;base64,'+assets[name])
   tex.wrapS=T.RepeatWrapping
   tex.wrapT=(name=='sky'?T.ClampToEdgeWrapping:T.RepeatWrapping)
   tex.anisotropy=2
   uniforms[name]={value:tex}
 }))
 uniforms.canopy={value:leafTexture()}
 const cityMat=new T.ShaderMaterial({uniforms,vertexShader,fragmentShader,side:T.DoubleSide})
 const cull=unpack(scene,unbase(assets.data),cityMat)
 const leafMat=new T.ShaderMaterial({uniforms,vertexShader,fragmentShader,defines:{CUTOUT:1},side:T.DoubleSide})
 const stream=outskirts(scene,cityMat,leafMat)
 const waterGeo=new T.PlaneGeometry(2300,2300)
 waterGeo.setAttribute('tint',new T.Uint8BufferAttribute(Array(4).fill([18,37,42,8]).flat(),4,true))
 const water=new T.Mesh(waterGeo,cityMat)
 water.name='Waterline'
 scene.add(water)
 const size=Math.min(renderer.capabilities.maxTextureSize,2048)
 const shadow=new T.WebGLRenderTarget(size,size)
 shadow.depthTexture=new T.DepthTexture(size,size,T.UnsignedIntType)
 const sun=new T.OrthographicCamera(-227,227,227,-227,1,930)
 const target=new T.Vector3(1e8,1e8,36)
 sun.up.set(0,0,1)
 uniforms.sunView={value:new T.Matrix4()}
 uniforms.sm={value:shadow.depthTexture}
 uniforms.span={value:size}
 const depth=new T.MeshBasicMaterial({side:T.DoubleSide,colorWrite:false})
 const alphaDepth=new T.ShaderMaterial({uniforms:{canopy:uniforms.canopy},vertexShader,fragmentShader:leafDepth,side:T.DoubleSide,colorWrite:false})
 const mirror=new T.PerspectiveCamera(54,1,.13,315)
 mirror.up.set(0,0,-1)
 mirror.layers.set(2)
 const reflection=new T.WebGLRenderTarget(384,192)
 const wetMat=new T.ShaderMaterial({vertexShader,fragmentShader:mirrorShader,side:T.DoubleSide})
 uniforms.mirrorView={value:new T.Matrix4()}
 uniforms.reflection={value:reflection.texture}
 uniforms.waterMix={value:0}
 const proxy=new Batch()
 for(const o of core){
   proxy.axes(o.x,o.y,o.angle)
   proxy.box(slate,0,0,.05,o.w,o.d,o.h)
 }
 proxy.axes(-30,128,-.23);proxy.box(slate,0,0,29,34,32,49)
 const proxyMesh=proxy.mesh(wetMat,'Old town • reflection')
 proxyMesh.layers.set(2)
 scene.add(proxyMesh)
 const background=new T.Mesh(new T.SphereGeometry(1140,48,32),new T.ShaderMaterial({
   side:T.BackSide,depthWrite:false,uniforms:{sky:uniforms.sky},
   vertexShader:'varying vec3 D;void main(){D=position;gl_Position=projectionMatrix*viewMatrix*vec4(cameraPosition+position,1.);}',
   fragmentShader:skyFn+' varying vec3 D; void main(){gl_FragColor=vec4(env(D),1.);}'
 }))
 background.frustumCulled=false
 background.renderOrder=10
 scene.add(background)
 const frustum=new T.Frustum(),vp=new T.Matrix4()
 const close=scene.children.filter(m=>m.userData.roof)
 function quality(q){
   const w=canvas.clientWidth,h=canvas.clientHeight
   if(!w||!h)return
   const maxPixels=w<1100?830000:2080000
   const ratio=Math.min(devicePixelRatio,2.1,Math.sqrt(maxPixels/(w*h)))*q
   camera.aspect=w/h
   camera.fov=Math.max(52,Math.min(83,2*Math.atan(.92/camera.aspect)*180/Math.PI))
   camera.updateProjectionMatrix()
   const width=Math.round(w*ratio),height=Math.round(h*ratio)
   if(canvas.width!==width||canvas.height!==height)renderer.setSize(width,height,false)
 }
 quality(1)
 const focus=new T.Vector3()
 const original=scene.children.filter(m=>m!==water&&m!==background&&!m.isInstancedMesh)
 for(const m of original){
   if(m===proxyMesh||m.name.startsWith('Landmark'))continue
   if(!m.geometry.boundingSphere)m.geometry.computeBoundingSphere()
   m.userData.bounds=m.geometry.boundingSphere.clone().applyMatrix4(m.matrix)
 }
 function updateLights(pos){
   if(Math.hypot(pos.x-target.x,pos.y-target.y)<82)return
   // Cache the local sun depth map until the player reaches the next neighbourhood.
   target.set(Math.round(pos.x/48)*48,Math.round(pos.y/48)*48,36)
   sun.position.set(.760,-.355,.545).multiplyScalar(448).add(target)
   sun.lookAt(target)
   sun.updateMatrixWorld()
   uniforms.sunView.value.multiplyMatrices(sun.projectionMatrix,sun.matrixWorldInverse)
   const saved=[]
   water.visible=background.visible=false
   for(const node of scene.children){
     if(!node.visible||node===proxyMesh)continue
     saved.push([node,node.material])
     node.material=node.material===leafMat?alphaDepth:depth
   }
   for(const {obj,mats} of cull){
     obj.count=mats.length
     obj.visible=true
     mats.forEach((m,i)=>obj.setMatrixAt(i,m))
     obj.instanceMatrix.needsUpdate=true
     obj.material=depth
   }
   renderer.setRenderTarget(shadow)
   renderer.render(scene,sun)
   renderer.setRenderTarget(null)
   for(const [node,mat] of saved)node.material=mat
   for(const {obj} of cull)obj.material=cityMat
   water.visible=background.visible=true
 }
 function reflect(pos,pitch){
   const bank=mod(pos.y+160+608,1216)-608
   const riverDistance=Math.abs(bank)
   const strength=Math.min(1,(188-riverDistance)/55,(143-riverDistance*focus.y*Math.sign(bank))/54,(104-pos.z)/36,(.55-pitch)*6)
   uniforms.waterMix.value=Math.max(0,strength)
   if(strength<=0)return
   mirror.position.set(pos.x,pos.y,.08-pos.z)
   mirror.fov=camera.fov;mirror.aspect=camera.aspect
   mirror.updateProjectionMatrix()
   mirror.lookAt(pos.x+focus.x,pos.y+focus.y,.08-pos.z-focus.z)
   mirror.updateMatrixWorld()
   uniforms.mirrorView.value.multiplyMatrices(mirror.projectionMatrix,mirror.matrixWorldInverse)
   scene.overrideMaterial=wetMat
   renderer.setClearColor(0,0)
   renderer.setRenderTarget(reflection)
   renderer.render(scene,mirror)
   renderer.setRenderTarget(null)
   renderer.setClearColor(0,1)
   scene.overrideMaterial=null
 }
 function draw(pos,yaw,pitch){
   stream(pos.x,pos.y)
   water.position.set(pos.x,pos.y,.04)
   camera.position.set(pos.x,pos.y,pos.z)
   for(const m of original){
     const bound=m.userData.bounds
     if(bound)m.visible=camera.position.distanceTo(bound.center)<bound.radius+810
   }
   for(const m of close)m.visible=Math.hypot(pos.x,pos.y-8,pos.z-30)<62
   updateLights(pos)
   focus.set(Math.sin(yaw)*Math.cos(pitch),Math.cos(yaw)*Math.cos(pitch),Math.sin(pitch))
   reflect(pos,pitch)
   camera.lookAt(focus.add(camera.position))
   camera.updateMatrixWorld()
   frustum.setFromProjectionMatrix(vp.multiplyMatrices(camera.projectionMatrix,camera.matrixWorldInverse))
   for(const {obj,mats,bounds} of cull){
     let count=0
     for(let j=0;j<bounds.length;j++){
       if(!frustum.intersectsSphere(bounds[j]))continue
       if(camera.position.distanceTo(bounds[j].center)>165+7*bounds[j].radius)continue
       obj.setMatrixAt(count++,mats[j])
     }
     obj.instanceMatrix.needsUpdate=true
     obj.count=count
     obj.visible=count>0
   }
   renderer.render(scene,camera)
 }
 return {draw,quality}
}
